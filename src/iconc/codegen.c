/*
 * codegen.c - routines to write out C code.
 */


/*
 * Nowhere in the iconc/ directory do we define COMPILER, it is a runtime
 * system symbol. But, our interpretation of what features are enabled in
 * h/config.h (notably Concurrent) is influenced by whether we think we
 * are COMPILER.  Define it here, so we get correct settings e.g. for
 * Concurrent, used in var_dcls() below.
 */
#define COMPILER 1

#include "../h/gsupport.h"
#include "ctrans.h"
#include "cglobals.h"
#include "csym.h"
#include "ccode.h"
#include "ctree.h"
#include "cproto.h"
extern char *refpath;

#ifndef LoopThreshold
#define LoopThreshold 7
#endif                                  /* LoopThreshold */

/*
 * MinOne - arrays sizes must be at least 1.
 */
#define MinOne(n) ((n) > 0 ? (n) : 1)

/*
 * ChkSeqNum - make sure a label has been given a sequence number.
 */
#define ChkSeqNum(x) if ((x)->SeqNum == 0) (x)->SeqNum = ++lbl_seq_num

/*
 * ChkBound - for a given procedure, signals that transfer control to a
 *  bounding label all use the same signal number.
 */
#define ChkBound(x) (((x)->LabFlg & Bounding) ? bound_sig : (x))

/*
 * When a switch statement for signal handling is optimized, there
 *  are three possible forms of default clauses.
 */
#define DfltNone    0   /* no default clause */
#define DfltBrk     1   /* default is just a break */
#define DfltRetSig  2   /* default is to return the signal from the call */

/*
 * Prototypes for static functions.
 */
static int     arg_nms   (struct lentry *lptr, int prt);
static void bi_proc   (char *name, struct implement *ip);
static void chkforgn  (int outer);
static int     dyn_nms   (struct lentry *lptr, int prt);
static void fldnames  (struct fldname *fields);
static void fnc_blk   (struct gentry *gptr);
static void frame     (int outer);
static void gen_disam(void *, void *);
static void good_clsg (struct code *call, int outer);
static void initpblk  (FILE *f, int c, char *prefix, char *name,
                           int nquals, int nparam, int ndynam, int nstatic,
                           int frststat);
static char  *is_builtin (struct gentry *gptr);
static void proc_blk  (struct gentry *gptr, int init_glbl);
static void prt_ary   (struct code *cd, int outer);
static void prt_cond  (struct code *cond);
static void prt_cont  (struct c_fnc *cont);
static void prt_var   (struct lentry *var, int outer);
static void prtcall   (struct code *call, int outer);
static void prtcode   (struct code *cd, int outer);
static void prtpccall (int outer);
static void rec_blk   (struct gentry *gptr, int init_glbl);
static void refpath_string (char *sub);
static void smpl_clsg (struct code *call, int outer);
static void stat_nms  (struct lentry *lptr, int prt);
static void val_loc   (struct val_loc *rslt, int outer);
#ifdef UniconUnicode
static int  uni_cset_blk (struct centry *cptr);
static int  uni_str_lit  (struct centry *lit, long *ncpsp);
#endif                                  /* UniconUnicode */

static int n_stat = -1;         /* number of static variables */

/*
 * var_dcls - produce declarations necessary to implement variables
 *  and to initialize globals and statics: procedure blocks, procedure
 *  frames, record blocks, declarations for globals and statics, the
 *  C main program.
 */
void var_dcls()
   {
   register int i;
   register struct gentry *gptr;
   struct gentry *gbl_main = NULL;
   struct pentry *prc_main;
   int n_glob = 0;
   int n_disp = -1;
   int pass;
   int flag;
   int init_glbl;
   int first;
   char *pfx;

   /*
    * Output initialized array of descriptors for globals.
    */
   fprintf(codefile, "\nstatic struct {word dword; union block *vword;}");
   fprintf(codefile, " init_globals[NGlobals] = {\n");
   prc_main = NULL;
   /*
    * The globals that display() leaves out, as the interpreter does, go
    *  last: built-in functions that are globals only for string
    *  invocation, and records the run-time system needs.
    */
   for (pass = 0; pass < 2; pass++)
   for (i = 0; i < GHSize; i++)
      for (gptr = ghash[i]; gptr != NULL; gptr = gptr->blink) {
         if (gptr->no_display != pass)
            continue;
         if (pass == 1 && n_disp < 0)
            n_disp = n_glob;
         flag = gptr->flag & ~(F_Global | F_StrInv | F_Object | F_DrctInv);
         if (strcmp(gptr->name, "main") == 0 && (gptr->flag & F_Proc)) {
            /*
             * Remember main procedure.
             */
            gbl_main = gptr;
            prc_main = gbl_main->val.proc;
            }
         if (flag == 0) {
            /*
             * Ordinary variable.
             */
            gptr->index = n_glob++;
            fprintf(codefile, "   {D_Null},\n");
            }
         else {
            /*
             * Procedure, function, or record constructor. If the variable
             *  has not been optimized away, initialize the it to reference
             *  the procedure block.
             */
            if (flag & F_SmplInv) {
               init_glbl = 0;
               flag &= ~(uword)F_SmplInv;
               }
            else {
               init_glbl = 1;
               gptr->index = n_glob++;
               fprintf(codefile, "   {D_Proc, ");
               }
            switch (flag) {
               case F_Proc:
                  proc_blk(gptr, init_glbl);
                  break;
               case F_Builtin:
                  if (init_glbl)
                     fnc_blk(gptr);
                  break;
               case F_Record:
                  rec_blk(gptr, init_glbl);
               }
            }
         }
   if (n_glob == 0)
      fprintf(codefile, "   {D_Null} /* place holder */\n");
   fprintf(codefile, "   };\n");

   if (prc_main == NULL) {
      nfatal(NULL, "main procedure missing", NULL);
      return;
      }

   /*
    * Output array of descriptors initialized to the names of the
    *  global variables that have not been optimized away.
    */
   if (n_glob == 0)
      fprintf(codefile, "\nstruct sdescrip init_gnames[1];\n");
   else {
      fprintf(codefile, "\nstruct sdescrip init_gnames[NGlobals] = {\n");
      for (pass = 0; pass < 2; pass++)
      for (i = 0; i < GHSize; i++)
         for (gptr = ghash[i]; gptr != NULL; gptr = gptr->blink)
            if (gptr->no_display == pass && !(gptr->flag & F_SmplInv))
               fprintf(codefile, "   {%d, \"%s\"},\n",
                       (int)strlen(gptr->name), gptr->name);
      fprintf(codefile, "   };\n");
      }

   /*
    * Output array of pointers to builtin functions that correspond to
    *  names of the global variables.
    */
   if (n_glob == 0)
      fprintf(codefile, "\nstruct b_proc *builtins[1];\n");
   else {
      fprintf(codefile, "\nstruct b_proc *builtins[NGlobals] = {\n");
      for (pass = 0; pass < 2; pass++)
      for (i = 0; i < GHSize; i++)
         for (gptr = ghash[i]; gptr != NULL; gptr = gptr->blink)
            if (gptr->no_display == pass && !(gptr->flag & F_SmplInv)) {
               /*
                * Need to output *something* to stay in step with other arrays.
                */
               if ((pfx = is_builtin(gptr)) != NULL) {
                  fprintf(codefile, "   (struct b_proc *)&BF%c%c_%s,\n",
                     pfx[0], pfx[1], gptr->name);
                  }
               else
                  fprintf(codefile, "   0,\n");
               }
      fprintf(codefile, "   };\n");
      }

   /*
    * Output C main function that initializes the run-time system and
    *  calls the main procedure.
    */
   fprintf(codefile, "\n");
   fprintf(codefile, "int main(argc, argv)\n");
   fprintf(codefile, "int argc;\n");
   fprintf(codefile, "char **argv;\n");
   fprintf(codefile, "   {\n");

   /*
    *  If the main procedure requires a command-line argument list, we
    *  need a place to construct the Icon argument list.
    */
   if (prc_main->nargs != 0 || !(gbl_main->flag & F_SmplInv)) {
      fprintf(codefile, "   struct {\n");
      fprintf(codefile, "      struct tend_desc *previous;\n");
      fprintf(codefile, "      int num;\n");
      fprintf(codefile, "      struct descrip arg_lst;\n");
      fprintf(codefile, "      } t;\n");
      fprintf(codefile, "\n");
      }

   /*
    * Produce code to initialize run-time system variables. Some depend
    *  on compiler options.
    */
/* mdw */ fprintf(codefile, "   dynrec_start_set(DYNREC_START);\n");
   fprintf(codefile, "   op_tbl = (struct b_proc *)init_op_tbl;\n");
   fprintf(codefile, "   globals = (dptr)init_globals;\n");
   fprintf(codefile, "   eglobals = &globals[%d];\n", n_glob);
   fprintf(codefile, "   gnames = (dptr)init_gnames;\n");
   fprintf(codefile, "   egnames = &gnames[%d];\n", n_glob);
   fprintf(codefile, "   estatics = &statics[%d];\n", n_stat + 1);
   if (debug_info)
      fprintf(codefile, "   debug_info = 1;\n");
   else
      fprintf(codefile, "   debug_info = 0;\n");
   if (line_info) {
      fprintf(codefile, "   line_info = 1;\n");
      fprintf(codefile, "   file_name = \"\";\n");
      fprintf(codefile, "   line_num = 0;\n");
      }
   else
      fprintf(codefile, "   line_info = 0;\n");
   if (err_conv)
      fprintf(codefile, "   err_conv = 1;\n");
   else
      fprintf(codefile, "   err_conv = 0;\n");
   if (largeints)
      fprintf(codefile, "   largeints = 1;\n");
   else
      fprintf(codefile, "   largeints = 0;\n");
   fprintf(codefile, "   typinfer = %d;\n", do_typinfer ? 1 : 0);

#ifdef Concurrent
     fprintf(codefile, "   struct b_coexpr *curtstate_ce;\n");
     fprintf(codefile, "   struct threadstate *curtstate;\n");
     fprintf(codefile, "   pthread_key_create(&tstate_key, NULL);\n");
     fprintf(codefile, "   init_threads();\n");
     fprintf(codefile, "   global_curtstate = &roottstate;\n");
     fprintf(codefile, "\n");
#endif                                  /* Concurrent */

   /*
    * Produce code to call the routine to initialize the runtime system.
    */
   if (trace)
      fprintf(codefile, "   init(*argv, &argc, argv, -1);\n");
   else
      fprintf(codefile, "   init(*argv, &argc, argv, 0);\n");

   /*
    * loadfunc() libraries shipped with Unicon, such as libcfunc.so, are in
    *  its bin directory.  The interpreter adds the directory of iconx to
    *  FPATH; a compiled program adds the bin directory of the Unicon that
    *  compiled it.  It is told where that Unicon is as well, to find the
    *  data files, such as the 3D fonts, that the interpreter finds from
    *  the location of iconx.
    */
   if (refpath != NULL && *refpath != '\0') {
      fprintf(codefile, "#if UNIX\n");
      fprintf(codefile, "   fpath_add(");
      refpath_string("bin");
      fprintf(codefile, ");\n");
      fprintf(codefile, "   refpath_set(");
      refpath_string("");
      fprintf(codefile, ");\n");
      fprintf(codefile, "#endif\t\t\t\t\t/* UNIX */\n");
      }

#ifdef Concurrent
     fprintf(codefile, "   curtstate = &roottstate;\n");
     fprintf(codefile, "   curtstate_ce = curtstate->c;\n");
#endif                                  /* Concurrent */

   fprintf(codefile, "\n");

   /*
    * If the main procedure requires an argument list (perhaps because
    *  it uses standard, rather than tailored calling conventions),
    *  set up the argument list.
    */
   if (prc_main->nargs != 0 || !(gbl_main->flag & F_SmplInv)) {
      fprintf(codefile, "   t.arg_lst = nulldesc;\n");
      fprintf(codefile, "   t.num = 1;\n");
      fprintf(codefile, "   t.previous = NULL;\n");
      fprintf(codefile, "   tend = (struct tend_desc *)&t;\n");
      if (prc_main->nargs == 0)
         fprintf(codefile,
            "   /* main() takes no arguments: construct no list */\n");
      else
         fprintf(codefile, "   cmd_line(argc, argv, &t.arg_lst);\n");
      fprintf(codefile, "\n");
      }
   else
      fprintf(codefile, "   tend = NULL;\n");

   if (gbl_main->flag & F_SmplInv) {
      /*
       * procedure main only has a simplified implementation if it
       *  takes either 0 or 1 argument.
       */
      first = 1;
      if (prc_main->nargs == 0)
         fprintf(codefile, "   P%s_main(", prc_main->prefix);
      else {
         fprintf(codefile, "   P%s_main(&t.arg_lst", prc_main->prefix);
         first = 0;
         }
      if (prc_main->ret_flag & (DoesRet | DoesSusp)) {
         if (!first)
            fprintf(codefile, ", ");
         fprintf(codefile, "&trashcan");
         first = 0;
         }
      if (prc_main->ret_flag & DoesSusp)
         fprintf(codefile, ", (continuation)NULL");
      fprintf(codefile, ");\n");
      }
   else /* the main procedure uses standard calling conventions */
      fprintf(codefile,
         "   P%s_main(1, &t.arg_lst, &trashcan, (continuation)NULL);\n",
         prc_main->prefix);
   fprintf(codefile, "   \n");
   fprintf(codefile, "   c_exit(EXIT_SUCCESS);\n");
   fprintf(codefile, "   }\n");

   /*
    * Output to header file definitions related to global and static
    *  variables.
    */
   fprintf(inclfile, "\n");
   if (n_glob == 0) {
      fprintf(inclfile, "#define NGlobals 1\n");
      data_def("int n_globals");
      fprintf(inclfile, "int n_globals = 0;\n");
      }
   else {
      fprintf(inclfile, "#define NGlobals %d\n", n_glob);
      data_def("int n_globals");
      fprintf(inclfile, "int n_globals = NGlobals;\n");
      }
   data_end();
   /*
    * display() shows the globals before the ones it leaves out.
    */
   if (n_disp < 0)
      n_disp = n_glob;
   data_def("int n_dispglobals");
   fprintf(inclfile, "int n_dispglobals = %d;\n", n_disp);
   data_end();
   ++n_stat;
   fprintf(inclfile, "\n");
   data_def("int n_statics");
   fprintf(inclfile, "int n_statics = %d;\n", n_stat);
   data_end();
   data_def("struct descrip statics[%d]", MinOne(n_stat));
   fprintf(inclfile, "struct descrip statics[%d]", MinOne(n_stat));
   if (n_stat > 0)  {
      fprintf(inclfile, " = {\n");
      for (i = 0; i < n_stat; ++i)
         fprintf(inclfile, "   {D_Null},\n");
      fprintf(inclfile, "   };\n");
      }
   else
      fprintf(inclfile, ";\n");
   data_end();
   }

/*
 * data_def - start the definition of a C variable. When the C is split
 *  into several files, the header declares the variable, and what is
 *  written to inclfile goes to the data file until data_end().
 */
static FILE *hdrfile = NULL;

void data_def(char *fmt, ...)
   {
   va_list ap;

   if (!c_split)
      return;
   fprintf(inclfile, "IcExtern(");
   va_start(ap, fmt);
   vfprintf(inclfile, fmt, ap);
   va_end(ap);
   fprintf(inclfile, ");\n");
   hdrfile = inclfile;
   inclfile = datafile;
   }

/*
 * data_end - end a definition started by data_def().
 */
void data_end()
   {
   if (c_split && hdrfile != NULL) {
      inclfile = hdrfile;
      hdrfile = NULL;
      }
   }

/*
 * proc_blk - create procedure block and initialize global variable, also
 *   compute offsets for local procedure variables.
 */
static
void
proc_blk(struct gentry *gptr, int init_glbl)
{
   int nquals;
   struct pentry *p;
   register char *name;

   name = gptr->name;
   p = gptr->val.proc;

   /*
    * If we don't initialize a global variable for this procedure, we
    *  need only compute offsets for variables.
    */
   if (init_glbl) {
      fprintf(codefile, "(union block *)&BP%s_%s},\n", p->prefix, name);
      nquals = 1 + Abs(p->nargs) + p->ndynam + p->nstatic;
      fprintf(inclfile, "\n");
      fprintf(inclfile, "%s int P%s_%s (int r_nargs, dptr r_args,",
         c_link, p->prefix, name);
      fprintf(inclfile, "dptr r_rslt, continuation r_s_cont);\n");
      data_def("B_IProc(%d) BP%s_%s", nquals, p->prefix, name);
      initpblk(inclfile, 'P', p->prefix, name, nquals, p->nargs, p->ndynam,
         p->nstatic, n_stat + 1);
      fprintf(inclfile, "\n   {%d, \"%s\"},\n", (int)strlen(name), name);
      }
   arg_nms(p->args, init_glbl);
   p->tnd_loc = dyn_nms(p->dynams, init_glbl);
   stat_nms(p->statics, init_glbl);
   if (init_glbl) {
      fprintf(inclfile, "   }};\n");
      data_end();
      }
}

/*
 * refpath_string - output the C string for the directory sub of the
 *  Unicon that is compiling this program, with a "/" after the path of
 *  that Unicon.
 */
static void refpath_string(char *sub)
   {
   char *s;

   putc('"', codefile);
   for (s = refpath; *s; s++) {
      if (*s == '\\' || *s == '"')
         putc('\\', codefile);
      putc(*s, codefile);
      }
   if (refpath[strlen(refpath) - 1] != '/')
      putc('/', codefile);
   fprintf(codefile, "%s\"", sub);
   }

/*
 * arg_nms - compute offsets of arguments and, if needed, output the
 *  initializer for a descriptor for the argument name.
 */
static int arg_nms(struct lentry *lptr, int prt)
   {
   register int n;

   if (lptr == NULL)
      return 0;
   n = arg_nms(lptr->next, prt);
   lptr->val.index = n;
   if (prt)
      fprintf(inclfile, "   {%d, \"%s\"},\n",
              (int)strlen(lptr->name), lptr->name);
   return n + 1;
   }

/*
 * dyn_nms - compute offsets of dynamic locals and, if needed, output the
 *  initializer for a descriptor for the variable name.
 */
static int dyn_nms(struct lentry *lptr, int prt)
   {
   register int n;

   if (lptr == NULL)
      return 0;
   n = dyn_nms(lptr->next, prt);
   lptr->val.index = n;
   if (prt)
      fprintf(inclfile, "   {%d, \"%s\"},\n",
              (int)strlen(lptr->name), lptr->name);
   return n + 1;
   }

/*
 * stat_nams - compute offsets of static locals and, if needed, output the
 *  initializer for a descriptor for the variable name.
 */
static void stat_nms(struct lentry *lptr, int prt)
   {
   if (lptr == NULL)
      return;
   stat_nms(lptr->next, prt);
   lptr->val.index = ++n_stat;
   if (prt)
      fprintf(inclfile, "   {%d, \"%s\"},\n",
              (int)strlen(lptr->name), lptr->name);
   }

/*
 * is_builtin - check if a global names or hides a builtin, returning prefix.
 *  If it hides one, we must also generate the prototype and block here.
 */
static char *is_builtin(struct gentry *gptr)
   {
   struct implement *iptr;

   if (!(gptr->flag & F_StrInv))        /* if not eligible for string invoc */
      return 0;
   if (gptr->flag & F_Builtin)          /* if global *is* a builtin */
      return gptr->val.builtin->prefix;
   iptr = db_ilkup(gptr->name, bhash);
   if (iptr == NULL)                    /* if no builtin by this name */
      return NULL;
   bi_proc(gptr->name, iptr);           /* output prototype and proc block */
   return iptr->prefix;
   }

/*
 * fnc_blk - output vword of descriptor for a built-in function and its
 *   procedure block.
 */
static void fnc_blk(struct gentry *gptr)
   {
   struct implement *iptr;
   char *name, *pfx;

   name = gptr->name;
   iptr = gptr->val.builtin;
   pfx = iptr->prefix;
   /*
    * output prototype and procedure block to inclfile.
    */
   bi_proc(name, iptr);
   /*
    * vword of descriptor references the procedure block.
    */
   fprintf(codefile, "(union block *)&BF%c%c_%s}, \n", pfx[0], pfx[1], name);
   }

/*
 * bi_proc - output prototype and procedure block for builtin function.
 */
static void bi_proc(char *name, struct implement *ip)
   {
   int nargs;
   char prefix[3];

   prefix[0] = ip->prefix[0];
   prefix[1] = ip->prefix[1];
   prefix[2] = '\0';
   nargs = ip->nargs;
   if (nargs > 0 && ip->arg_flgs[nargs - 1] & VarPrm)
      nargs = -nargs;
   fprintf(inclfile, "\n");
   implproto(ip);
   data_def("B_IProc(1) BF%s_%s", prefix, name);
   initpblk(inclfile, 'F', prefix, name, 1, nargs, -1, 0, 0);
   fprintf(inclfile, "{%d, \"%s\"}}};\n", (int)strlen(name), name);
   data_end();
   }

/*
 * rec_blk - if needed, output vword of descriptor for a record
 *   constructor and output its procedure block.
 */
static void rec_blk(struct gentry *gptr, int init_glbl)
   {
   struct rentry *r;
   register char *name;
   int nfields;

   name = gptr->name;
   r = gptr->val.rec;
   nfields = r->nfields;

   /*
    * If the variable is not optimized away, output vword of descriptor.
    */
   if (init_glbl)
      fprintf(codefile, "(union block *)&BR%s_%s},\n", r->prefix, name);

   fprintf(inclfile, "\n");
   /*
    * Prototype for C function implementing constructor. If no optimizations
    *   have been performed on the variable, the standard calling conventions
    *   are used and we need a continuation parameter.
    */
   fprintf(inclfile,
      "%s int R%s_%s (int r_nargs, dptr r_args, dptr r_rslt",
      c_link, r->prefix, name);
   if (init_glbl)
      fprintf(inclfile, ", continuation r_s_cont");
   fprintf(inclfile, ");\n");

   /*
    * Procedure block, including record name and field names.
    */
   data_def("B_IProc(%d) BR%s_%s", nfields + 1, r->prefix, name);
   initpblk(inclfile, 'R', r->prefix, name, nfields + 1, nfields, -2,
      r->rec_num, 1);
   fprintf(inclfile, "\n   {%d, \"%s\"},\n", (int)strlen(name), name);
   fldnames(r->fields);
   fprintf(inclfile, "   }};\n");
   data_end();
   }


/*
 * fldnames - output the initializer for a descriptor for the field name.
 */
static void fldnames(struct fldname *fields)
   {
   register char *name;

   if (fields == NULL)
      return;
   fldnames(fields->next);
   name = fields->name;
   fprintf(inclfile, "   {%d, \"%s\"},\n", (int)strlen(name), name);
   }

/*
 * implproto - print prototype for function implementing a run-time operation.
 */
void implproto(struct implement *ip)
   {
   if (ip->iconc_flgs & ProtoPrint)
      return;    /* only print prototype once */
   fprintf(inclfile, "int %c%c%c_%s ", ip->oper_typ, ip->prefix[0],
       ip->prefix[1], ip->name);
   fprintf(inclfile, "(int r_nargs, dptr r_args, dptr r_rslt, ");
   fprintf(inclfile,"continuation r_s_cont);\n");
   ip->iconc_flgs |= ProtoPrint;
   }

#ifdef UniconUnicode
/*
 * uni_str_lit - does a string literal hold a non-ASCII byte? If so,
 *  *ncpsp gets its character count.
 */
static int uni_str_lit(struct centry *lit, long *ncpsp)
   {
   unsigned char *b;
   int i, n, tagged = 0;

   b = lit_bytes(lit->image, lit->length, &n);
   for (i = 0; i < n; i++)
      if (b[i] >= 0x80) {
         tagged = 1;
         break;
         }
   if (tagged)
      *ncpsp = utf8_lit_count(b, n);
   free(b);
   return tagged;
   }

static int cpcmp(const void *a, const void *b)
   {
   unsigned int x = *(const unsigned int *)a, y = *(const unsigned int *)b;
   return (x > y) - (x < y);
   }

/*
 * uni_cset_blk - a cset literal holding a well-formed multi-byte UTF-8
 *  sequence is read as codepoints, stray bytes by their byte value, as
 *  icont reads it: write its tagged block, with codepoints 0-255 in the
 *  bitmap and the rest as ranges, and return 1. Return 0 for any other
 *  literal, which is a byte cset.
 */
static int uni_cset_blk(struct centry *cptr)
   {
   unsigned char *b, *u;
   unsigned int *cps, bits[256 / 32], cp;
   int i, j, n, w, multi = 0;
   long ncps = 0, nr = 0, size = 0;

   b = lit_bytes(cptr->image, cptr->length, &n);
   for (i = 0; i < n; i++)
      if (b[i] >= 0xC2 && utf8_lit_width(b + i, n - i) > 1) {
         multi = 1;
         break;
         }
   if (!multi) {
      free(b);
      return 0;
      }

   for (i = 0; i < 256 / 32; i++)
      bits[i] = 0;
   cps = (unsigned int *)alloc((unsigned int)(n * sizeof(unsigned int) + 1));
   for (u = b, i = n; i > 0; u += w, i -= w) {
      w = utf8_lit_width(u, i);
      if (w > 1) {
         cp = u[0] & (0x7F >> w);
         for (j = 1; j < w; j++)
            cp = (cp << 6) | (u[j] & 0x3F);
         }
      else
         cp = u[0];
      if (cp < 256)
         bits[cp / 32] |= (unsigned int)1 << (cp % 32);
      else
         cps[ncps++] = cp;
      }
   qsort(cps, ncps, sizeof(unsigned int), cpcmp);

   for (i = 0; i < 256; i++)
      if (bits[i / 32] & ((unsigned int)1 << (i % 32)))
         size++;
   for (i = 0; i < ncps; i++)
      if (i == 0 || cps[i] != cps[i - 1]) {
         size++;
         if (i == 0 || cps[i] > cps[i - 1] + 1)
            nr++;
         }

   /*
    * The block has the layout of struct b_cset with room for nr ranges.
    */
   /*
    * No commas in the type: data_def() passes it to the IcExtern macro.
    */
#define UniCsetType "struct {word title; word blksize; word size; " \
   "unsigned int bits[CsetSize]; unsigned int tag; unsigned int nranges; " \
   "struct b_csrange range[%ld];} BDC%s"
   data_def(UniCsetType, nr > 1 ? nr : 1, cptr->prefix);
   fprintf(inclfile, UniCsetType, nr > 1 ? nr : 1, cptr->prefix);
   fprintf(inclfile, " = {T_Cset, sizeof(BDC%s), %ld,\n",
      cptr->prefix, size);
   fprintf(inclfile, "   {");
   for (i = 0; i < 256 / 32; i++)
      fprintf(inclfile, "%s0x%xU", i ? "," : "", bits[i]);
   fprintf(inclfile, "},\n   Cs_Uni, %ld, {", nr);
   for (i = 0; i < ncps; i++) {
      if (i == 0 || cps[i] > cps[i - 1] + 1)
         fprintf(inclfile, "%s{%uU,", i ? "}," : "", cps[i]);
      if (i == ncps - 1 || cps[i + 1] > cps[i] + 1)
         fprintf(inclfile, "%uU", cps[i]);
      }
   if (ncps > 0)
      fprintf(inclfile, "}");
   else
      fprintf(inclfile, "{0,0}");
   fprintf(inclfile, "}};\n");
   data_end();
#undef UniCsetType
   free(cps);
   free(b);
   return 1;
   }
#endif                                  /* UniconUnicode */

/*
 * const_blks - output blocks for cset and real constants.
 */
void const_blks()
   {
   register int i;
   register struct centry *cptr;

   fprintf(inclfile, "\n");
   for (i = 0; i < CHSize; i++)
      for (cptr = chash[i]; cptr != NULL; cptr = cptr->blink) {
         switch (cptr->flag) {
            case F_CsetLit:
               nxt_pre(cptr->prefix, pre, PrfxSz);
               cptr->prefix[PrfxSz] = '\0';
#ifdef UniconUnicode
               if (!bytelits && uni_cset_blk(cptr))
                  break;
#endif                                  /* UniconUnicode */
               data_def("struct b_cset BDC%s", cptr->prefix);
               fprintf(inclfile, "struct b_cset BDC%s = ", cptr->prefix);
               cset_init(inclfile, cptr->u.cset);
               data_end();
               break;
            case F_RealLit:
               nxt_pre(cptr->prefix, pre, PrfxSz);
               cptr->prefix[PrfxSz] = '\0';
#ifdef DescriptorDouble
               data_def("double BDR%s", cptr->prefix);
               fprintf(inclfile, "double BDR%s = %s;\n",
                   cptr->prefix, cptr->image);
#else                                   /* DescriptorDouble */
               data_def("struct b_real BDR%s", cptr->prefix);
               fprintf(inclfile, "struct b_real BDR%s = {T_Real, %s};\n",
                   cptr->prefix, cptr->image);
#endif                                  /* DescriptorDouble */
               data_end();
               break;
            }
         }
   }

/*
 * reccnstr - output record constructors.
 */
void recconstr(struct rentry *r)
   {
   int optim;
   int nfields;
   register char *name;

   if (unicon_mode == UM_Ambig)
      gen_disam(inclfile, codefile);

   if (r == NULL)
      return;
   recconstr(r->next);
   c_newpart();

   name = r->name;
   nfields = r->nfields;

   /*
    * Does this record constructor use optimized calling conventions?
    */
   optim = glookup(name)->flag & F_SmplInv;

   fprintf(codefile, "\n");
   fprintf(codefile, "%s int R%s_%s(r_nargs, r_args, r_rslt", c_link,
      r->prefix, name);
   if (!optim)
      fprintf(codefile, ", r_s_cont");  /* continuation is passed */
   fprintf(codefile, ")\n");
   fprintf(codefile, "int r_nargs;\n");
   fprintf(codefile, "dptr r_args;\n");
   fprintf(codefile, "dptr r_rslt;\n");
   if (!optim)
      fprintf(codefile, "continuation r_s_cont;\n");
   fprintf(codefile, "   {\n");
   fprintf(codefile, "   register int i;\n");
   fprintf(codefile, "   register struct b_record *rp;\n");
   fprintf(codefile, "   CURTSTATE();\n");
   fprintf(codefile, "\n");
   fprintf(codefile, "   rp = alcrecd(%d, (union block *)&BR%s_%s);\n",
      nfields, r->prefix, name);
   fprintf(codefile, "   if (rp == NULL) {\n");
   fprintf(codefile, "      err_msg(307, NULL);\n");
   if (err_conv)
      fprintf(codefile, "      return A_Resume;\n");
   fprintf(codefile, "      }\n");
   fprintf(codefile, "   for (i = %d; i >= 0; i--)\n", nfields - 1);
   fprintf(codefile, "      if (i < r_nargs)\n");
   fprintf(codefile, "         DerefAny(&r_args[i], &rp->fields[i]);\n");
   fprintf(codefile, "      else\n");
   fprintf(codefile, "         rp->fields[i] = nulldesc;\n");
   fprintf(codefile, "   r_rslt->vword.bptr = (union block *)rp;\n");
   fprintf(codefile, "   r_rslt->dword = D_Record;\n");
   fprintf(codefile, "   return A_Continue;\n");
   fprintf(codefile, "   }\n");
   }

/*
 * outerfnc - output code for the outer function implementing a procedure.
 */
void
outerfnc(struct c_fnc *fnc, int reachable)
{
   char *prefix;
   char *name;
   char *cnt_var;
   char *sep;
   int ntend;
   int first_arg;
   int nparms;
   int optim; /* optimized interface: no arg list adjustment */
   int ret_flag;
#ifdef OptimizeLoop
   int i;
#endif                                  /* OptimizeLoop */

   prefix = cur_proc->prefix;
   name = cur_proc->name;
   ntend = cur_proc->tnd_loc + num_tmp;
   ChkPrefix(fnc->prefix);
   optim = glookup(name)->flag & F_SmplInv;
   nparms = Abs(cur_proc->nargs);
   ret_flag = cur_proc->ret_flag;

   /*
    * The state of the initial clause, which its continuations use too.
    */
   if (Type(Tree1(cur_proc->tree)) != N_Empty)
      fprintf(c_split ? codefile : inclfile,
         "static struct init_clause IC%s;\n", prefix);

   fprintf(codefile, "\n");
   if (optim) {
      /*
       * Arg list adjustment and dereferencing are done at call site.
       *  Use simplified interface. Output both function header and
       *  prototype.
       */
      sep = "";
      fprintf(inclfile, "%s int P%s_%s (", c_link, prefix, name);
      fprintf(codefile, "%s int P%s_%s(", c_link, prefix, name);
      if (nparms != 0) {
         fprintf(inclfile, "dptr r_args");
         fprintf(codefile, "r_args");
         sep = ", ";
         }
      if (ret_flag & (DoesRet | DoesSusp)) {
         fprintf(inclfile, "%sdptr r_rslt", sep);
         fprintf(codefile, "%sr_rslt", sep);
         sep = ", ";
         }
      if (ret_flag & DoesSusp) {
         fprintf(inclfile, "%scontinuation r_s_cont", sep);
         fprintf(codefile, "%sr_s_cont", sep);
         sep = ", ";
         }
      if (*sep == '\0')
         fprintf(inclfile, "void");
      fprintf(inclfile, ");\n");
      fprintf(codefile, ")\n");
      if (nparms != 0)
         fprintf(codefile, "dptr r_args;\n");
      if (ret_flag & (DoesRet | DoesSusp))
         fprintf(codefile, "dptr r_rslt;\n");
      if (ret_flag & DoesSusp)
         fprintf(codefile, "continuation r_s_cont;\n");
      }
   else {
      /*
       * General invocation interface. Output function header; prototype has
       *  already been produced.
       */
      fprintf(codefile,
         "%s int P%s_%s(r_nargs, r_args, r_rslt, r_s_cont)\n", c_link,
         prefix, name);
      fprintf(codefile, "int r_nargs;\n");
      fprintf(codefile, "dptr r_args;\n");
      fprintf(codefile, "dptr r_rslt;\n");
      fprintf(codefile, "continuation r_s_cont;\n");
      }

   fprintf(codefile, "{\n");
   fprintf(codefile, "   struct PF%s_%s r_f;\n", prefix, name);
   fprintf(codefile, "   register int r_signal;\n");
   fprintf(codefile, "   int i;\n");
#ifdef OptimizeLoop
   if ((ntend > 0) && (ntend < LoopThreshold))
      fprintf(codefile, "   register dptr p;\n");
#endif                                          /* OptimizeLoop */
   fprintf(codefile, "\n");
   fprintf(codefile, "   CURTSTATE_AND_CE();\n");
   fprintf(codefile, "   CStackCheck(&r_f);\n");
   fprintf(codefile, "   r_f.old_pfp = pfp;\n");
   fprintf(codefile, "   pfp = (struct p_frame *)&r_f;\n");
   fprintf(codefile, "   r_f.old_argp = glbl_argp;\n");
   if (!optim || ret_flag & (DoesRet | DoesSusp))
      fprintf(codefile, "   r_f.rslt = r_rslt;\n");
   else
      fprintf(codefile, "   r_f.rslt = NULL;\n");
   if (!optim || ret_flag & DoesSusp)
      fprintf(codefile, "   r_f.succ_cont = r_s_cont;\n");
   else
      fprintf(codefile, "   r_f.succ_cont = NULL;\n");
   fprintf(codefile, "#ifdef PatternType\n");
   fprintf(codefile, "   r_f.pattern_cache = NULL;\n");
   fprintf(codefile, "#endif\n");
   fprintf(codefile, "\n");
#ifdef OptimizeLoop
   if (ntend > 0)  {
      if (ntend < LoopThreshold) {
         fprintf(codefile, "   p = r_f.t.d;\n");
         for (i=0; i < ntend ;i++)
            fprintf(codefile, "   *p++ = nulldesc;\n");
         }
      else {
         fprintf(codefile, "   for (i = 0; i < %d; ++i)\n", ntend);
         fprintf(codefile, "      r_f.t.d[i] = nulldesc;\n");
      }
   }
#else                                   /* OptimizeLoop */
   fprintf(codefile, "   for (i = 0; i < %d; ++i)\n", ntend);
   fprintf(codefile, "      r_f.t.d[i] = nulldesc;\n");
#endif                                  /* OptimizeLoop */
   if (optim) {
      /*
       * Dereferencing and argument list adjustment is done at the call
       *  site. There is not much to do here.
       */
      if (nparms == 0)
         fprintf(codefile, "   glbl_argp = NULL;\n");
      else
         fprintf(codefile, "   glbl_argp = r_args;\n");
      }
   else {
      /*
       * Dereferencing and argument list adjustment must be done by
       *  the procedure itself.
       */
      first_arg = ntend;
      ntend += nparms;
      if (cur_proc->nargs < 0) {
         /*
          * varargs - construct a list into the last argument.
          */
         nparms -= 1;
         if (nparms == 0)
            cnt_var = "r_nargs";
         else {
            fprintf(codefile, "   i = r_nargs - %d;\n", nparms);
            cnt_var = "i";
            }
         fprintf(codefile,"   if (%s <= 0)\n", cnt_var);
         fprintf(codefile,"       varargs(NULL, 0, &r_f.t.d[%d]);\n",
            first_arg + nparms);
         fprintf(codefile,"   else\n");
         fprintf(codefile,
            "       varargs(&r_args[%d], %s, &r_f.t.d[%d]);\n", nparms,
            cnt_var, first_arg + nparms);
         }
      if (nparms > 0) {
         /*
          * Output code to dereference argument or supply default null
          *  value.
          */
#ifdef OptimizeLoop
         if (nparms == 2)  {
            fprintf(codefile, "   if (r_nargs > 0) {\n");
            fprintf(codefile, "      DerefAny(&r_args[0], &r_f.t.d[0]);\n");
            fprintf(codefile, "      if (r_nargs > 1)\n");
            fprintf(codefile, "         DerefAny(&r_args[1], &r_f.t.d[1]);\n");
            fprintf(codefile, "      else\n");
            fprintf(codefile, "         r_f.t.d[1].dword = D_Null;\n");
            fprintf(codefile, "   }\n");
            fprintf(codefile, "   else  {\n");
            fprintf(codefile, "      r_f.t.d[0].dword = D_Null;\n");
            fprintf(codefile, "      r_f.t.d[1].dword = D_Null;\n");
            fprintf(codefile, "   }\n");
         }
         else {
            fprintf(codefile, "   for (i = 0; i < r_nargs ; ++i)\n");
            if (first_arg != 0)
               fprintf(codefile, "      DerefAny(&r_args[i], &r_f.t.d[i + %d]);\n",  first_arg);
            else
               fprintf(codefile, "      DerefAny(&r_args[i], &r_f.t.d[i]);\n");
            fprintf(codefile, "   for( ; i < %d ; ++i)\n", nparms);
            if (first_arg != 0)
               fprintf(codefile, "      r_f.t.d[i + %d] = nulldesc;\n", first_arg);
            else
               fprintf(codefile, "      r_f.t.d[i] = nulldesc;\n");
         }
#else                                   /* OptimizeLoop */
         fprintf(codefile, "   for (i = 0; i < %d; ++i)\n", nparms);
         fprintf(codefile, "      if (i < r_nargs)\n");
         fprintf(codefile,
            "         DerefAny(&r_args[i], &r_f.t.d[i + %d]);\n",
            first_arg);
         fprintf(codefile, "      else\n");
         fprintf(codefile, "         r_f.t.d[i + %d] = nulldesc;\n",
            first_arg);
#endif                                  /* OptimizeLoop */
         }
      fprintf(codefile, "   glbl_argp = &r_f.t.d[%d];\n", first_arg);
      }
   fprintf(codefile, "   r_f.t.num = %d;\n", ntend);
   fprintf(codefile, "   r_f.t.previous = tend;\n");
   fprintf(codefile, "   tend = (struct tend_desc *)&r_f.t;\n");
   if (line_info) {
      fprintf(codefile, "   r_f.debug.old_line = line_num;\n");
      fprintf(codefile, "   r_f.debug.old_fname = file_name;\n");
      }
   if (debug_info) {
      fprintf(codefile, "   r_f.debug.proc = (struct b_proc *)&BP%s_%s;\n",
         prefix, name);
      fprintf(codefile, "   if (k_trace) ctrace();\n");
      fprintf(codefile, "   ++k_level;\n\n");
      }
   fprintf(codefile, "\n");

   /*
    * Output definition for procedure frame.
    */
   prt_frame(prefix, ntend, num_itmp, num_dtmp, num_sbuf, num_cbuf);

   /*
    * Output code to implement procedure body.
    */
   prtcode(&(fnc->cd), 1);
   if (!reachable) {
      /*
       * Type inference found no call of this procedure, so it has no
       *  body.  Stop with a clear message if a call that inference did
       *  not see happens anyway, rather than return with the frame set.
       */
      fprintf(codefile,"   /*\n");
      fprintf(codefile,"    * unreachable function.\n");
      fprintf(codefile,"    */\n");
      fprintf(codefile,"   syserr(\"procedure %s was called, but iconc found "
         "no call of it\");\n", name);
      fprintf(codefile,"   return A_Resume;\n");
      }
   fprintf(codefile, "   }\n");
}

/*
 * prt_fnc - output C function that implements a continuation.
 */
void prt_fnc(struct c_fnc *fnc)
   {
   struct code *sig;
   char *name;
   char *prefix;

   if (fnc->flag & CF_SigOnly) {
      /*
       * This function only returns a signal. A shared function is used in
       *  its place. Make sure that function has been printed.
       */
      sig = fnc->cd.next->SigRef->sig;
      if (sig->cd_id != C_Resume) {
         sig = ChkBound(sig);
         if (!(sig->LabFlg & FncPrtd)) {
            ChkSeqNum(sig);
            fprintf(inclfile, "%s int sig_%d (void);\n",
               c_link, sig->SeqNum);

            fprintf(codefile, "\n");
            fprintf(codefile, "%s int sig_%d()\n", c_link, sig->SeqNum);
            fprintf(codefile, "   {\n");
            fprintf(codefile, "   return %d; /* %s */\n", sig->SeqNum,
               sig->Desc);
            fprintf(codefile, "   }\n");
            sig->LabFlg |= FncPrtd;
            }
         }
      }
   else {
      ChkPrefix(fnc->prefix);
      prefix = fnc->prefix;
      name = cur_proc->name;

      fprintf(inclfile, "%s int P%s_%s (void);\n", c_link, prefix, name);

      fprintf(codefile, "\n");
      fprintf(codefile, "%s int P%s_%s()\n", c_link, prefix, name);
      fprintf(codefile, "   {\n");
      if (fnc->flag & CF_Coexpr)
         fprintf(codefile, "#ifdef CoExpr\n");

      prefix = fnc->frm_prfx;

      fprintf(codefile, "   register int r_signal;\n");
      fprintf(codefile, "   register struct PF%s_%s *r_pfp;\n", prefix, name);
      fprintf(codefile, "   CURTSTATE_AND_CE();\n");
      fprintf(codefile, "\n");
      fprintf(codefile, "   r_pfp  = (struct PF%s_%s *)pfp;\n", prefix, name);
      fprintf(codefile, "   (void)r_pfp;\n");     /* not every body uses it */
      prtcode(&(fnc->cd), 0);
      if (fnc->flag & CF_Coexpr) {
         fprintf(codefile, "#else\t\t\t\t\t/* CoExpr */\n");
         fprintf(codefile, "   fatalerr(401, NULL);\n");
         fprintf(codefile, "#endif\t\t\t\t\t/* CoExpr */\n");
         }
      fprintf(codefile, "   }\n");
      }
   }

/*
 * prt_frame - output the definition for a procedure frame.
 */
void prt_frame(char *prefix, int ntend, int n_itmp, int n_dtmp, int n_sbuf, int n_cbuf)
   {
   int i;

   /*
    * Output standard part of procedure frame including tended
    *  descriptors.
     */
   fprintf(inclfile, "\n");
   fprintf(inclfile, "struct PF%s_%s {\n", prefix, cur_proc->name);
   fprintf(inclfile, "   struct p_frame *old_pfp;\n");
   fprintf(inclfile, "   dptr old_argp;\n");
   fprintf(inclfile, "   dptr rslt;\n");
   fprintf(inclfile, "   continuation succ_cont;\n");
   fprintf(inclfile, "#ifdef PatternType\n");
   fprintf(inclfile, "   struct b_table *pattern_cache;\n");
   fprintf(inclfile, "#endif\n");
   fprintf(inclfile, "   struct {\n");
   fprintf(inclfile, "      struct tend_desc *previous;\n");
   fprintf(inclfile, "      int num;\n");
   fprintf(inclfile, "      struct descrip d[%d];\n", MinOne(ntend));
   fprintf(inclfile, "      } t;\n");

   if (line_info) {       /* must be true if debug_info is true */
      fprintf(inclfile, "   struct debug debug;\n");
      }

   /*
    * Output declarations for the integer, double, string buffer,
    *  and cset buffer work areas of the frame.
    */
   for (i = 0; i < n_itmp; ++i)
      fprintf(inclfile, "   word i%d;\n", i);
   for (i = 0; i < n_dtmp; ++i)
      fprintf(inclfile, "   double d%d;\n", i);
   if (n_sbuf > 0)
      fprintf(inclfile, "   char sbuf[%d][MaxCvtLen];", n_sbuf);
   if (n_cbuf > 0)
      fprintf(inclfile, "   struct b_cset cbuf[%d];", n_cbuf);
   fprintf(inclfile, "   };\n");
   }

/*
 * prtcode - print a list of C code.
 */
static void prtcode(struct code *cd, int outer)
   {
   struct lentry *var;
   struct centry *lit;
   struct code *sig;
   int n;
#ifdef UniconUnicode
   long ncps;
#endif                                  /* UniconUnicode */

   for ( ; cd != NULL; cd = cd->next) {
      switch (cd->cd_id) {
         case C_Null:
            break;

         case C_NamedVar:
            /*
             * Construct a reference to a named variable in a result
             *  location.
             */
            var = cd->NamedVar;
            fprintf(codefile, "   ");
            val_loc(cd->Rslt, outer);
            fprintf(codefile, ".dword = D_Var;\n");
            fprintf(codefile, "   ");
            val_loc(cd->Rslt, outer);
            fprintf(codefile, ".vword.descptr = &");
            prt_var(var, outer);
            fprintf(codefile, ";\n");
            break;

         case C_CallSig:
            /*
             * Call to C function that returns a signal along with signal
             *   handling code.
             */
            if (opt_sgnl)
               good_clsg(cd, outer);
            else
               smpl_clsg(cd, outer);
            break;

         case C_RetSig:
            /*
             * Return a signal.
             */
            sig = cd->SigRef->sig;
            if (sig->cd_id == C_Resume)
               fprintf(codefile, "   return A_Resume;\n");
            else {
               sig = ChkBound(sig);
               ChkSeqNum(sig);
               fprintf(codefile, "   return %d; /* %s */\n", sig->SeqNum,
                  sig->Desc);
               }
            break;

         case C_Goto:
            /*
             * goto label.
             */
            ChkSeqNum(cd->Lbl);
            fprintf(codefile, "   goto L%d /* %s */;\n", cd->Lbl->SeqNum,
               cd->Lbl->Desc);
            break;

         case C_Label:
            /*
             * numbered label.
             */
            if (cd->RefCnt > 0) {
               ChkSeqNum(cd);
               fprintf(codefile, "L%d: ; /* %s */\n", cd->SeqNum, cd->Desc);
               }
            break;

         case C_Lit:
            /*
             * Assign literal value to a result location.
             */
            lit = cd->Literal;
            fprintf(codefile, "   ");
            val_loc(cd->Rslt, outer);
            switch (lit->flag) {
               case F_CsetLit:
                  fprintf(codefile, ".dword = D_Cset;\n");
                  fprintf(codefile, "   ");
                  val_loc(cd->Rslt, outer);
                  fprintf(codefile, ".vword.bptr = (union block *)&BDC%s;\n",
                     lit->prefix);
                  break;
               case F_IntLit:
                  if (lit->u.intgr == -1) {
                     /*
                      * Large integer literal - output string and convert
                      *  to integer.
                      */
                     fprintf(codefile, ".vword.sptr = \"%s\";\n", lit->image);
                     fprintf(codefile, "   ");
                     val_loc(cd->Rslt, outer);
                     fprintf(codefile, ".dword = %d;\n",
                             (int)strlen(lit->image));
                     fprintf(codefile, "   cnv_int(&");
                     val_loc(cd->Rslt, outer);
                     fprintf(codefile, ", &");
                     val_loc(cd->Rslt, outer);
                     fprintf(codefile, ");\n");
                     }
                  else {
                     /*
                      * Ordinary integer literal.
                      */
                     fprintf(codefile, ".dword = D_Integer;\n");
                     fprintf(codefile, "   ");
                     val_loc(cd->Rslt, outer);
                     fprintf(codefile, ".vword.integr = %ld;\n", lit->u.intgr);
                     }
                  break;
               case F_RealLit:
                  fprintf(codefile, ".dword = D_Real;\n");
                  fprintf(codefile, "   ");
                  val_loc(cd->Rslt, outer);
#ifdef DescriptorDouble
                  fprintf(codefile, ".vword.realval = *(double *)&BDR%s;\n",
                     lit->prefix);
#else                                   /* DescriptorDouble */
                  fprintf(codefile, ".vword.bptr = (union block *)&BDR%s;\n",
                     lit->prefix);
#endif                                  /* DescriptorDouble */
                  break;
               case F_StrLit:
                  fprintf(codefile, ".vword.sptr = ");
                  if (lit->length ==  0) {
                     /*
                      * Placing an empty string at the end of the string region
                      *  allows some concatenation optimizations at run time.
                      */
                     fprintf(codefile, "strfree;\n");
                     n = 0;
                     }
                  else {
                     fprintf(codefile, "\"");
                     n = prt_i_str(codefile, lit->image, lit->length);
                     fprintf(codefile, "\";\n");
                     }
                  fprintf(codefile, "   ");
                  val_loc(cd->Rslt, outer);
                  fprintf(codefile, ".dword = %d", n);
#ifdef UniconUnicode
                  if (!bytelits && n > 0 && uni_str_lit(lit, &ncps)) {
                     /*
                      * A literal with a non-ASCII byte is tagged, with its
                      *  character count, as icont tags it.
                      */
                     fprintf(codefile, " | F_UniQual;\n");
                     fprintf(codefile, "   SetCpCount(");
                     val_loc(cd->Rslt, outer);
                     fprintf(codefile, ", %ld);\n", ncps);
                     }
                  else
#endif                                  /* UniconUnicode */
                     fprintf(codefile, ";\n");
                  break;
               }
            break;

         case C_PFail:
            /*
             * Procedure failure - this code occurs once near the end of
             *  the procedure.
             */
            if (Type(Tree1(cur_proc->tree)) != N_Empty)
               fprintf(codefile, "   InitLeave(IC%s);\n", cur_proc->prefix);
            if (debug_info) {
               fprintf(codefile, "   --k_level;\n");
               fprintf(codefile, "   if (k_trace) failtrace();\n");
               }
            fprintf(codefile, "   tend = r_f.t.previous;\n");
            fprintf(codefile, "   pfp = r_f.old_pfp;\n");
            fprintf(codefile, "   glbl_argp = r_f.old_argp;\n");
            if (line_info) {
               fprintf(codefile, "   line_num = r_f.debug.old_line;\n");
               fprintf(codefile, "   file_name = r_f.debug.old_fname;\n");
               }
            fprintf(codefile, "   return A_Resume;\n");
            break;

         case C_PRet:
            /*
             * Procedure return - this code occurs once near the end of
             *  the procedure.
             */
            if (Type(Tree1(cur_proc->tree)) != N_Empty)
               fprintf(codefile, "   InitLeave(IC%s);\n", cur_proc->prefix);
            if (debug_info) {
               fprintf(codefile, "   --k_level;\n");
               fprintf(codefile, "   if (k_trace) rtrace();\n");
               }
            fprintf(codefile, "   tend = r_f.t.previous;\n");
            fprintf(codefile, "   pfp = r_f.old_pfp;\n");
            fprintf(codefile, "   glbl_argp = r_f.old_argp;\n");
            if (line_info) {
               fprintf(codefile, "   line_num = r_f.debug.old_line;\n");
               fprintf(codefile, "   file_name = r_f.debug.old_fname;\n");
               }
            fprintf(codefile, "   return A_Continue;\n");
            break;

         case C_PSusp:
            /*
             * Procedure suspend - call success continuation.  A clause
             *  that the body suspends out of is finished, as in the
             *  interpreter.
             */
            if (Type(Tree1(cur_proc->tree)) != N_Empty)
               fprintf(codefile, "   InitLeave(IC%s);\n", cur_proc->prefix);
            prtpccall(outer);
            break;

         case C_Break:
            fprintf(codefile, "   break;\n");
            break;

         case C_If:
            /*
             * C if statement.
             */
            fprintf(codefile, "   if (");
            prt_ary(cd->Cond, outer);
            fprintf(codefile, ")\n   ");
            prtcode(cd->ThenStmt, outer);
            break;

         case C_CdAry:
            /*
             * Array of code fragments.
             */
            fprintf(codefile, "   ");
            prt_ary(cd, outer);
            fprintf(codefile, "\n");
            break;

         case C_LBrack:
            fprintf(codefile, "   {\n");
            break;

         case C_RBrack:
            fprintf(codefile, "   }\n");
            break;

         case C_Create:
            /*
             * Code to create a co-expression and assign it to a result
             *  location.
             */
            fprintf(codefile, "   ");
            val_loc(cd->Rslt, outer);
            fprintf(codefile , ".vword.bptr = (union block *)create(");
            prt_cont(cd->Cont);
            fprintf(codefile,
               ", (struct b_proc *)&BP%s_%s, %d, sizeof(word) * %d);\n",
               cur_proc->prefix, cur_proc->name, cd->NTemps, cd->WrkSize);
            fprintf(codefile, "   ");
            val_loc(cd->Rslt, outer);
            fprintf(codefile, ".dword = D_Coexpr;\n");
            break;

         case C_SrcLoc:
            /*
             * Update file name and line number information.
             */
            if (cd->FileName != NULL) {
               fprintf(codefile, "   file_name = \"");
               prt_i_str(codefile, cd->FileName, strlen(cd->FileName));
               fprintf(codefile, "\";\n");
               }
            if (cd->LineNum != 0)
               fprintf(codefile, "   line_num = %d;\n", cd->LineNum);
            break;
         }
      }
   }

/*
 * prt_var - output C code to reference an Icon named variable.
 */
static void prt_var(struct lentry *var, int outer)
   {
   switch (var->flag) {
      case F_Global:
         fprintf(codefile, "globals[%d]", var->val.global->index);
         break;
      case F_Static:
         fprintf(codefile, "statics[%d]", var->val.index);
         break;
      case F_Dynamic:
         frame(outer);
         fprintf(codefile, ".t.d[%d]", var->val.index);
         break;
      case F_Argument:
         fprintf(codefile, "glbl_argp[%d]", var->val.index);
         }

   /*
    * Include an identifying comment.
    */
   fprintf(codefile, " /* %s */", var->name);
   }

/*
 * prt_ary - print an array of code fragments.
 */
static void prt_ary(struct code *cd, int outer)
   {
   int i;

   for (i = 0; cd->ElemTyp(i) != A_End; ++i)
      switch (cd->ElemTyp(i)) {
         case A_Str:
            /*
             * Simple C code in a string.
             */
            fprintf(codefile, "%s", cd->Str(i));
            break;
         case A_ValLoc:
            /*
             * Value location (usually variable of some sort).
             */
            val_loc(cd->ValLoc(i), outer);
            break;
         case A_Intgr:
            /*
             * Integer.
             */
            fprintf(codefile, "%d", cd->Intgr(i));
            break;
         case A_ProcCont:
            /*
             * Current procedure call's success continuation.
             */
            if (outer)
               fprintf(codefile, "r_s_cont");
            else
               fprintf(codefile, "r_pfp->succ_cont");
            break;
         case A_SBuf:
            /*
             * One of the string buffers.
             */
            frame(outer);
            fprintf(codefile, ".sbuf[%d]", cd->Intgr(i));
            break;
         case A_CBuf:
            /*
             * One of the cset buffers.
             */
            fprintf(codefile, "&(");
            frame(outer);
            fprintf(codefile, ".cbuf[%d])", cd->Intgr(i));
            break;
         case A_Ary:
            /*
             * A subarray of code fragments.
             */
            prt_ary(cd->Array(i), outer);
            break;
         }
   }

/*
 * frame - access to the procedure frame. Access directly from outer function,
 *   but access through r_pfp from a continuation.
 */
static void frame(int outer)
   {
   if (outer)
      fprintf(codefile, "r_f");
   else
      fprintf(codefile, "(*r_pfp)");
   }

/*
 * prtpccall - print procedure continuation call.
 */
static void prtpccall(int outer)
   {
   int first_arg;
   int optim; /* optimized interface: no arg list adjustment */

   first_arg = cur_proc->tnd_loc + num_tmp;
   optim = glookup(cur_proc->name)->flag & F_SmplInv;

   /*
    * The only signal to be handled in this procedure is
    *  resumption, the rest must be passed on.
    */
   if (cur_proc->nargs != 0 && optim && !outer) {
      fprintf(codefile, "   {\n");
      fprintf(codefile, "   dptr r_argp_sav;\n");
      fprintf(codefile, "\n");
      fprintf(codefile, "   r_argp_sav = glbl_argp;\n");
      }
   if (debug_info) {
      fprintf(codefile, "   --k_level;\n");
      fprintf(codefile, "   if (k_trace) strace();\n");
      }
   fprintf(codefile, "   pfp = ");
   frame(outer);
   fprintf(codefile, ".old_pfp;\n");
   fprintf(codefile, "   glbl_argp = ");
   frame(outer);
   fprintf(codefile, ".old_argp;\n");
   if (line_info) {
      fprintf(codefile, "   line_num = ");
      frame(outer);
      fprintf(codefile, ".debug.old_line;\n");
      fprintf(codefile, "   file_name = ");
      frame(outer);
      fprintf(codefile , ".debug.old_fname;\n");
      }
   fprintf(codefile, "   r_signal = (*");
   if (outer)
      fprintf(codefile, "r_s_cont)();\n");
   else
      fprintf(codefile, "r_pfp->succ_cont)();\n");
   fprintf(codefile, "   if (r_signal != A_Resume) {\n");
   if (outer)
      fprintf(codefile, "      tend = r_f.t.previous;\n");
   fprintf(codefile, "      return r_signal;\n");
   fprintf(codefile, "      }\n");
   fprintf(codefile, "   pfp = (struct p_frame *)&");
   frame(outer);
   fprintf(codefile, ";\n");
   if (cur_proc->nargs == 0)
      fprintf(codefile, "   glbl_argp = NULL;\n");
   else {
      if (optim) {
         if (outer)
            fprintf(codefile, "   glbl_argp = r_args;\n");
         else
            fprintf(codefile, "   glbl_argp = r_argp_sav;\n");
         }
      else {
         fprintf(codefile, "   glbl_argp = &");
         if (outer)
            fprintf(codefile, "r_f.");
         else
            fprintf(codefile, "r_pfp->");
         fprintf(codefile, "t.d[%d];\n", first_arg);
         }
      }
   if (debug_info) {
      fprintf(codefile, "   if (k_trace) atrace();\n");
      fprintf(codefile, "   ++k_level;\n");
      }
   if (cur_proc->nargs != 0 && optim && !outer)
      fprintf(codefile, "   }\n");
   }

/*
 * smpl_clsg - print call and signal handling code, but nothing fancy.
 */
static void smpl_clsg(struct code *call, int outer)
   {
   struct sig_act *sa;

   fprintf(codefile, "   r_signal = ");
   prtcall(call, outer);
   fprintf(codefile, ";\n");
   if (call->Flags & ForeignSig)
       chkforgn(outer);
   fprintf(codefile, "   switch (r_signal) {\n");
   for (sa = call->SigActs; sa != NULL; sa = sa->next) {
      fprintf(codefile, "      case ");
      prt_cond(sa->sig);
      fprintf(codefile, ":\n      ");
      prtcode(sa->cd, outer);
      }
   fprintf(codefile, "      }\n");
   }

/*
 * chkforgn - produce code to see if the current signal belongs to a
 *   procedure higher up the call chain and pass it along if it does.
 */
static void chkforgn(int outer)
   {
   fprintf(codefile, "   if (pfp != (struct p_frame *)");
   if (outer) {
      fprintf(codefile, "&r_f) {\n");
      fprintf(codefile, "      tend = r_f.t.previous;\n");
      }
   else
      fprintf(codefile, "r_pfp) {\n");
   fprintf(codefile, "      return r_signal;\n");
   fprintf(codefile, "      }\n");
   }

/*
 * good_clsg - print call and signal handling code and do a good job.
 */
static void good_clsg(struct code *call, int outer)
   {
   struct sig_act *sa, *sa1, *nxt_sa;
   int ncases;   /* the number of cases - each may have multiple case labels */
   int ncaselbl; /* the number of case labels */
   int nbreak;   /* the number of cases that just break out of the switch */
   int nretsig;  /* the number of cases that just pass along signal */
   int sig_var;
   int dflt;
   struct code *cond;
   struct code *then_cd;

   /*
    * Decide whether to use "break;", "return r_signal;", or nothing as
    *  the default case.
    */
   nretsig = 0;
   nbreak = 0;
   for (sa = call->SigActs; sa != NULL; sa = sa->next) {
      if (sa->cd->cd_id == C_RetSig && sa->sig == sa->cd->SigRef->sig) {
         /*
          * The action returns the same signal detected by this case.
          */
         ++nretsig;
         }
      else if (sa->cd->cd_id == C_Break) {
         cond = sa->sig;   /* if there is only one break, we may want this */
         ++nbreak;
         }
      }
   dflt = DfltNone;
   ncases = 0;
   if (nbreak > 0 && nbreak >= nretsig)  {
      /*
       * There are at least as many "break;"s as "return r_signal;"s, so
       *  use "break;" for default clause.
       */
      dflt = DfltBrk;
      ncases = 1;
      }
   else if (nretsig > 1) {
      /*
       * There is more than one case that returns the same signal it
       *  detects and there are more of them than "break;"s, to make
       *  "return r_signal;" the default clause.
       */
      dflt = DfltRetSig;
      ncases = 1;
      }

   /*
    * Gather case labels together for each case, ignoring cases that
    *  fall under the default. This involves constructing a new
    *  improved call->SigActs list.
    */
   ncaselbl = ncases;
   sa = call->SigActs;
   call->SigActs = NULL;
   for ( ; sa != NULL; sa = nxt_sa) {
      nxt_sa = sa->next;
      /*
       * See if we have already found a case with the same action.
       */
      sa1 = call->SigActs;
      switch (sa->cd->cd_id) {
         case C_Break:
            if (dflt == DfltBrk)
               continue;
            while (sa1 != NULL && sa1->cd->cd_id != C_Break)
               sa1 = sa1->next;
            break;
         case C_RetSig:
            if (dflt == DfltRetSig && sa->cd->SigRef->sig == sa->sig)
               continue;
            while (sa1 != NULL && (sa1->cd->cd_id != C_RetSig ||
                sa1->cd->SigRef->sig != sa->cd->SigRef->sig))
               sa1 = sa1->next;
            break;
         default: /* C_Goto */
            while (sa1 != NULL && (sa1->cd->cd_id != C_Goto ||
                sa1->cd->Lbl != sa->cd->Lbl))
               sa1 = sa1->next;
            break;
            }
      ++ncaselbl;
      if (sa1 == NULL) {
         /*
          * First time we have seen this action, create a new case.
          */
         ++ncases;
         sa->next = call->SigActs;
         call->SigActs = sa;
         }
      else {
         /*
          * We can share the action of another case label.
          */
         sa->shar_act = sa1->shar_act;
         sa1->shar_act = sa;
         }
      }

   /*
    * If we might receive a "foreign" signal that belongs to a procedure
    *  further down the call chain, put the signal in "r_signal" then
    *  check for this condition.
    */
   sig_var = 0;
   if (call->Flags & ForeignSig) {
      fprintf(codefile, "   r_signal = ");
      prtcall(call, outer);
      fprintf(codefile, ";\n");
      chkforgn(outer);
      sig_var = 1;
      }

   /*
    * Determine the best way to handle the signal returned from the call.
    */
   if (ncases == 0) {
      /*
       * Any further signal checking has been optimized away. Execution
       *  just falls through to subsequent code. If the call has not
       *  been done, do it.
       */
      if (!sig_var) {
         fprintf(codefile, "   ");
         prtcall(call, outer);
         fprintf(codefile, ";\n");
         }
      }
   else if (ncases == 1) {
      if (dflt == DfltRetSig || ncaselbl == nretsig) {
         /*
          * All this call does is pass the signal on. See if we have
          *  done the call yet.
          */
         if (sig_var)
            fprintf(codefile, "   return r_signal;");
         else {
            fprintf(codefile, "   return ");
            prtcall(call, outer);
            fprintf(codefile, ";\n");
            }
         }
      else {
         /*
          * We know what to do without looking at the signal. Make sure
          *  we have done the call. If the action is not simply  "break"
          *  out signal checking, execute it.
          */
         if (!sig_var) {
            fprintf(codefile, "   ");
            prtcall(call, outer);
            fprintf(codefile, ";\n");
            }
         if (dflt != DfltBrk)
            prtcode(call->SigActs->cd, outer);
         }
      }
   else {
      /*
       * We have at least two cases. If we have a default action of returning
       *  the signal without looking at it, make sure it is in "r_signal".
       */
      if (!sig_var && dflt == DfltRetSig) {
         fprintf(codefile, "   r_signal = ");
         prtcall(call, outer);
         fprintf(codefile, ";\n");
         sig_var = 1;
         }

      if (ncaselbl == 2) {
         /*
          * We can use an if statement. If we need the signal in "r_signal",
          *  it is already there.
          */
         fprintf(codefile, "   if (");
         if (sig_var)
            fprintf(codefile, "r_signal");
         else
            prtcall(call, outer);

         cond = call->SigActs->sig;
         then_cd = call->SigActs->cd;

         /*
          * If the "then" clause is a no-op ("break;" from a switch),
          *  prepare to eliminate it by reversing the test in the
          *  condition.
          */
         if (then_cd->cd_id == C_Break)
            fprintf(codefile, " != ");
         else
            fprintf(codefile, " == ");

         prt_cond(cond);
         fprintf(codefile, ")\n   ");

         if (then_cd->cd_id == C_Break) {
            /*
             * We have reversed the test, so we need to use the default
             *  code. However, because a "break;" exists and it is not
             *  default, "return r_signal;" must be the default.
             */
            fprintf(codefile, "   return r_signal;\n");
            }
         else {
            /*
             * Print the "then" clause and determine what the "else" clause
             *  is.
             */
            prtcode(then_cd, outer);
            if (call->SigActs->next != NULL) {
               fprintf(codefile, "   else\n   ");
               prtcode(call->SigActs->next->cd, outer);
               }
            else if (dflt == DfltRetSig) {
               fprintf(codefile, "   else\n");
               fprintf(codefile, "       return r_signal;\n");
               }
            }
         }
      else if (ncases == 2 && nbreak == 1) {
         /*
          * We can use an if-then statement with a negated test. Note,
          *  the non-break case is not "return r_signal" or we would have
          *  ncaselbl = 2, making the last test true. This also means that
          *  break is the default (the break condition was saved).
          */
         fprintf(codefile, "   if (");
         if (sig_var)
            fprintf(codefile, "r_signal");
         else
            prtcall(call, outer);
         fprintf(codefile, " != ");
         prt_cond(cond);
         fprintf(codefile, ") {\n   ");
         prtcode(call->SigActs->cd, outer);
         fprintf(codefile, "      }\n");
         }
      else {
         /*
          * We must use a full case statement. If we need the signal in
          *  "r_signal", it is already there.
          */
         fprintf(codefile, "   switch (");
         if (sig_var)
            fprintf(codefile, "r_signal");
         else
            prtcall(call, outer);
         fprintf(codefile, ") {\n");

         /*
          * Print the cases
          */
         for (sa = call->SigActs; sa != NULL; sa = sa->next) {
            for (sa1 = sa; sa1 != NULL; sa1 = sa1->shar_act) {
               fprintf(codefile, "      case ");
               prt_cond(sa1->sig);
               fprintf(codefile, ":\n");
               }
            fprintf(codefile, "      ");
            prtcode(sa->cd, outer);
            }

         /*
          * If we have a default action and it is not break, print it.
          */
         if (dflt == DfltRetSig) {
            fprintf(codefile, "      default:\n");
            fprintf(codefile, "         return r_signal;\n");
            }

         fprintf(codefile, "      }\n");
         }
      }
   }

/*
 * prtcall - print call.
 */
static void prtcall(struct code *call, int outer)
   {
   /*
    * Either the operation or the continuation may be missing, but not
    *  both.
    */
   if (call->OperName == NULL) {
      prt_cont(call->Cont);
      fprintf(codefile, "()");
      }
   else {
      fprintf(codefile, "%s(", call->OperName);
      if (call->ArgLst != NULL)
         prt_ary(call->ArgLst, outer);
      if (call->Cont == NULL) {
         if (call->Flags & NeedCont) {
            /*
             * The operation requires a continuation argument even though
             *  this call does not include one, pass the NULL pointer.
             */
            if (call->ArgLst != NULL)
               fprintf(codefile, ", ");
            fprintf(codefile, "(continuation)NULL");
            }
         }
      else {
         /*
          * Pass the success continuation.
          */
         if (call->ArgLst != NULL)
            fprintf(codefile, ", ");
         prt_cont(call->Cont);
         }
      fprintf(codefile, ")");
      }
   }

/*
 * prt_cont - print the name of a continuation.
 */
static void prt_cont(struct c_fnc *cont)
   {
   struct code *sig;

   if (cont->flag & CF_SigOnly) {
      /*
       * This continuation only returns a signal. All continuations
       *  returning the same signal are implemented by the same C function.
       */
      sig = cont->cd.next->SigRef->sig;
      if (sig->cd_id == C_Resume)
         fprintf(codefile, "sig_rsm");
      else {
         sig = ChkBound(sig);
         ChkSeqNum(sig);
         fprintf(codefile, "sig_%d", sig->SeqNum);
         }
      }
   else {
      /*
       * Regular continuation.
       */
      ChkPrefix(cont->prefix);
      fprintf(codefile, "P%s_%s", cont->prefix, cur_proc->name);
      }
   }

/*
 * val_loc - output code referencing a value location (usually variable of
 *  some sort).
 */
static void val_loc(struct val_loc *loc, int outer)
   {
   /*
    * See if we need to cast a block pointer to a specific block type
    *  or if we need to take the address of a location.
    */
   if (loc->mod_access == M_BlkPtr && loc->blk_name != NULL)
      fprintf(codefile, "(*(struct %s **)&", loc->blk_name);
   if (loc->mod_access == M_Addr)
      fprintf(codefile, "(&");

   switch (loc->loc_type) {
      case V_Ignore:
         fprintf(codefile, "trashcan");
         break;
      case V_Temp:
         /*
          * Temporary descriptor variable.
          */
         frame(outer);
         fprintf(codefile, ".t.d[%d]", cur_proc->tnd_loc + loc->u.tmp);
         break;
      case V_ITemp:
         /*
          * Temporary C integer variable.
          */
         frame(outer);
         fprintf(codefile, ".i%d", loc->u.tmp);
         break;
      case V_DTemp:
         /*
          * Temporary C double variable.
          */
         frame(outer);
         fprintf(codefile, ".d%d", loc->u.tmp);
         break;
      case V_Const:
         /*
          * Integer constant (used for size of variable part of arg list).
          */
         fprintf(codefile, "%d", loc->u.int_const);
         break;
      case V_NamedVar:
         /*
          * Icon named variable.
          */
         prt_var(loc->u.nvar, outer);
         break;
      case V_CVar:
         /*
          * C variable from in-line code.
          */
         fprintf(codefile, "%s", loc->u.name);
         break;
      case V_PRslt:
         /*
          * Procedure result location.
          */
         if (!outer)
            fprintf(codefile, "(*r_pfp->rslt)");
         else
            fprintf(codefile, "(*r_rslt)");
         break;
       }

   /*
    * See if we are accessing the vword of a descriptor.
    */
   switch (loc->mod_access) {
      case M_CharPtr:
         fprintf(codefile, ".vword.sptr");
         break;
      case M_BlkPtr:
         fprintf(codefile, ".vword.bptr");
         if (loc->blk_name != NULL)
            fprintf(codefile, ")");
         break;
      case M_CInt:
         fprintf(codefile, ".vword.integr");
         break;
      case M_Addr:
         fprintf(codefile, ")");
         break;
      }
   }

/*
 * prt_cond - print a condition (signal number).
 */
static void prt_cond(struct code *cond)
   {
   if (cond == &resume)
      fprintf(codefile, "A_Resume");
   else if (cond == &contin)
      fprintf(codefile, "A_Continue");
   else if (cond == &fallthru)
      fprintf(codefile, "A_FallThru");
   else {
      cond = ChkBound(cond);
      ChkSeqNum(cond);
      fprintf(codefile, "%d /* %s */", cond->SeqNum, cond->Desc);
      }
   }

/*
 * initpblk - write a procedure block along with initialization up to the
 *   the array of qualifiers.
 */
static void initpblk(FILE *f,      /* output file */
                     int c,        /* distinguishes procedures, functions, record constructors */
                     char* prefix, /* prefix for name */
                     char *name,   /* name of routine */
                     int nquals,   /* number of qualifiers at end of block */
                     int nparam,   /* number of parameters */
                     int ndynam,   /* number of dynamic locals or function/record indicator */
                     int nstatic,  /* number of static locals or record number */
                     int frststat) /* index into static array of first static local */
   {
   fprintf(f, "B_IProc(%d) B%c%s_%s = ", nquals, c, prefix, name);
   fprintf(f, "{T_Proc, %d, %c%s_%s, %d, %d, %d, %d, {", 9 + 2 * nquals, c,
      prefix, name, nparam, ndynam, nstatic, frststat);
   }

/*
 * gen_disam: Prints the is_obj disambiguation routine in the C file.
 * This routine is called only if ambiguous code is detected in the input.
 */
static
void
gen_disam(void * hfile, void * cfile)
{
   static int first_time = 1;
   int nrecs = rec_lst ? rec_lst->rec_num + 1 : 1;

   if (!first_time)
      return;
   first_time = 0;
   fprintf(hfile, "\n");
   fprintf(hfile, "%s int is_obj(struct descrip d);\n", c_link);
   fprintf(cfile, "\n");
   fprintf(cfile, "%s\nint\nis_obj(d)\n   struct descrip d;\n", c_link);
   fprintf(cfile, "{\n");
   fprintf(cfile, "   int len;\n\n");
   fprintf(cfile, "   if (d.dword != D_Record)\n");
   fprintf(cfile, "      return 0;\n");
   /*
    * A class instance is a record named for its class and "__state";
    *  see rec_is_obj().
    */
   fprintf(cfile, "   d = ((struct b_record *)BlkLoc(d))->recdesc->Proc.recname;\n");
   fprintf(cfile, "   if ((len = StrLen(d)) <= 7)\n");
   fprintf(cfile, "      return 0;\n");
   fprintf(cfile, "   return strncmp(StrLoc(d) + len - 7, \"__state\", 7) == 0;\n");
   fprintf(cfile, "}\n");
   /*
    * is_self - is_obj() of a receiver argument, which may still be
    *  a variable.  An invocation tests its receiver again with this,
    *  since its arguments may have been evaluated in a continuation.
    *  A receiver that is a view of an object as its superclass (see
    *  __view()) is replaced by the object, which is self.
    */
   fprintf(hfile, "%s int is_self(dptr dp);\n", c_link);
   fprintf(cfile, "\n");
   fprintf(cfile, "%s\nint\nis_self(dp)\n   dptr dp;\n", c_link);
   fprintf(cfile, "{\n");
   fprintf(cfile, "   struct descrip v;\n\n");
   fprintf(cfile, "   deref(dp, &v);\n");
   fprintf(cfile, "   return is_obj(v) || view_self(dp);\n");
   fprintf(cfile, "}\n");
   /*
    * is_method - is the callee of x.m(args) a method of the receiver x,
    *  which is then self?  The callee is a variable: the field of a
    *  class's methods record, or the field m of x itself, which is
    *  called without self.
    */
   fprintf(hfile, "%s int is_method(dptr callee, dptr dp);\n", c_link);
   fprintf(cfile, "\n");
   fprintf(cfile, "%s\nint\nis_method(callee, dp)\n   dptr callee, dp;\n",
      c_link);
   fprintf(cfile, "{\n");
   fprintf(cfile, "   struct descrip r;\n\n");
   fprintf(cfile, "   if (Var(*callee) && !(callee->dword & F_Typecode) &&\n");
   fprintf(cfile, "       Offset(*callee) != 0) {\n");
   fprintf(cfile, "      r.dword = D_Record;\n");
   fprintf(cfile, "      BlkLoc(r) = (union block *)VarLoc(*callee);\n");
   fprintf(cfile, "      if (is_obj(r))\n");
   fprintf(cfile, "         return 0;\n");
   fprintf(cfile, "      }\n");
   fprintf(cfile, "   return is_self(dp);\n");
   fprintf(cfile, "}\n");
   /*
    * vtbl_of - the vector table (<class>__oprec) of a class instance,
    *  found by name as oprec() does.  A call of a method that type
    *  inference did not see comes here each time, so where the table of
    *  a class is, one more than its index in globals, is kept in at.
    */
   fprintf(hfile, "%s struct b_record *vtbl_of(struct descrip d);\n",
      c_link);
   fprintf(cfile, "\n");
   fprintf(cfile, "%s\nstruct b_record *\nvtbl_of(d)\n   struct descrip d;\n",
      c_link);
   fprintf(cfile, "{\n");
   fprintf(cfile, "   char *s;\n");
   fprintf(cfile, "   word len, i, n, r;\n");
   fprintf(cfile, "   static int at[%d];\n", nrecs);
   fprintf(cfile, "   CURTSTATE();\n\n");
   fprintf(cfile, "   if (!is_obj(d))\n");
   fprintf(cfile, "      return NULL;\n");
   fprintf(cfile, "   r = ((struct b_record *)BlkLoc(d))->recdesc->Proc.recnum;\n");
   fprintf(cfile, "   if (r >= 0 && r < %d && at[r] != 0) {\n", nrecs);
   fprintf(cfile, "      i = at[r] - 1;\n");
   fprintf(cfile, "      goto found;\n");
   fprintf(cfile, "      }\n");
   fprintf(cfile, "   d = ((struct b_record *)BlkLoc(d))->recdesc->Proc.recname;\n");
   fprintf(cfile, "   s = StrLoc(d);\n");
   fprintf(cfile, "   len = StrLen(d) - 7;\n");
   fprintf(cfile, "   n = egnames - gnames;\n");
   fprintf(cfile, "   for (i = 0; i < n; i++)\n");
   fprintf(cfile, "      if (StrLen(gnames[i]) == len + 7 &&\n");
   fprintf(cfile, "          strncmp(StrLoc(gnames[i]), s, len) == 0 &&\n");
   fprintf(cfile, "          strncmp(StrLoc(gnames[i]) + len, \"__oprec\", 7) == 0)\n");
   fprintf(cfile, "         break;\n");
   fprintf(cfile, "   if (i == n)\n");
   fprintf(cfile, "      return NULL;\n");
   fprintf(cfile, "   if (r >= 0 && r < %d)\n", nrecs);
   fprintf(cfile, "      at[r] = i + 1;\n");
   fprintf(cfile, "found:\n");
   fprintf(cfile, "   if (globals[i].dword != D_Record)\n");
   fprintf(cfile, "      return NULL;\n");
   fprintf(cfile, "   return (struct b_record *)BlkLoc(globals[i]);\n");
   fprintf(cfile, "}\n");
}

