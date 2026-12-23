/*
 * lcode.c -- linker routines to parse .u1 files and produce icode.
 */

#include "link.h"
#include "tproto.h"
#include "tglobals.h"
#include "opcode.h"
#include "keyword.h"
#include "../h/version.h"
#include "../h/header.h"

struct unref {
   word name;
   int num;
   struct unref *next;
   } *unreffirst;

/*
 *  This needs fixing ...
 */
#undef CsetPtr
#define CsetPtr(b,c)    ((c) + (((b)&0377) >> LogIntBits))

/*
 * Prototypes.
 */

static void     align           (void);
static void     backpatch       (int lab);
static void     clearlab        (void);
static void     flushcode       (void);
static void     intout          (int oint);
static void     lemit           (int op,char *name);
static void     lemitcon        (int k);
static void     chkconst        (int k);
static void     lemitin         (int op,word offset,word n,char *name);
static word     uniquallen      (struct centry *cp);
static void     lemitint        (int op,word i,char *name);
static void     lemitl          (int op,int lab,char *name);
static void     lemitn          (int op,word n,char *name);
static void     lemitproc       (word name,int nargs,int ndyn,int nstat,int fstat);
static void     lemitr          (int op,word loc,char *name);
static void     opndalign       (void);
static void     outblock        (char *addr,int count);
static void     setfile         (void);
static void     wordout         (word oword);

#ifdef FieldTableCompression
static void     charout         (unsigned char oint);
static void     shortout        (short oint);
#endif                                  /* FieldTableCompression */

#ifdef DeBugLinker
   static void  dumpblock       (char *addr,int count);
#endif                                  /* DeBugLinker */

#if MSDOS
   extern long fileOffsetOfStuffThatGoesInICX;
   /* defined in Globals.h, set in link.c, used below */
#endif                                  /* MSDOS */

#if MVS
   extern char *routname;
#endif                                  /* MVS */

word pc = 0;            /* simulated program counter */

#define outword(n)      wordout((word)(n))
#define outop(n)        intout((int)(n))
#define outchar(n)      charout((unsigned char)(n))
#define outshort(n)     shortout((short)(n))
#define CodeCheck(n) if ((word)codep + (n) > (word)((word)codeb + maxcode))\
                     codeb = (char *) trealloc(codeb, &codep, &maxcode, 1,\
                       (n), "code buffer");

/*
 * gencode - read .u1 file, resolve variable references, and generate icode.
 *  Basic process is to read each line in the file and take some action
 *  as dictated by the opcode.  This action sometimes involves parsing
 *  of arguments and usually culminates in the call of the appropriate
 *  lemit* routine.
 */
void gencode()
   {
   register int op, k, lab;
   int j, nargs = 0, flags, implicit = 0;
   char *name, *synt;
   word id, procname = -1;
   struct centry *cp;
   struct gentry *gp = NULL;
   struct fentry *fp;
   union xval gg;

   while ((op = getopc(&name)) != EOF) {
      switch (op) {

         /* Ternary operators. */

         case Op_Toby:
         case Op_Sect:

         /* Binary operators. */

         case Op_Asgn:
         case Op_Cat:
         case Op_Diff:
         case Op_Div:
         case Op_Eqv:
         case Op_Inter:
         case Op_Lconcat:
         case Op_Lexeq:
         case Op_Lexge:
         case Op_Lexgt:
         case Op_Lexle:
         case Op_Lexlt:
         case Op_Lexne:
         case Op_Minus:
         case Op_Mod:
         case Op_Mult:
         case Op_Neqv:
         case Op_Numeq:
         case Op_Numge:
         case Op_Numgt:
         case Op_Numle:
         case Op_Numlt:
         case Op_Numne:
         case Op_Plus:
         case Op_Power:
         case Op_Rasgn:
         case Op_Rswap:
         case Op_Subsc:
         case Op_Swap:
         case Op_Unions:
      case Op_Snd:
      case Op_SndBk:
      case Op_Rcv:
      case Op_RcvBk:

         /* Unary operators. */

         case Op_Bang:
         case Op_Compl:
         case Op_Neg:
         case Op_Nonnull:
         case Op_Null:
         case Op_Number:
         case Op_Random:
         case Op_Refresh:
         case Op_Size:
         case Op_Tabmat:
         case Op_Value:

         /* Instructions. */

         case Op_Bscan:
         case Op_Ccase:
         case Op_Coact:
         case Op_Cofail:
         case Op_Coret:
         case Op_Dup:
         case Op_Efail:
         case Op_Eret:
         case Op_Escan:
         case Op_Esusp:
         case Op_Limit:
         case Op_Lsusp:
         case Op_Pfail:
         case Op_Pnull:
         case Op_Pop:
         case Op_Pret:
         case Op_Psusp:
         case Op_Push1:
         case Op_Pushn1:
         case Op_Sdup:
            newline();
            lemit(op, name);
            break;

         case Op_EInit:
            lab = getlab();
            newline();
            lemitl(op, lab, name);
            break;

         case Op_Chfail:
         case Op_Create:
         case Op_Goto:
         case Op_Init:
            lab = getlab();
            newline();
            lemitl(op, lab, name);
            break;

         case Op_Cset:
         case Op_Real:
            k = getdec();
            newline();
            chkconst(k);
            lemitr(op, lctable[k].c_pc, name);
            break;

         case Op_Field:
         case Op_Vfield:
            id = getid();
            newline();
            fp = flocate(id);
            if (fp != NULL)
               lemitn(op, (word)(fp->f_fid-1), name);
            else {
               /* append it to field table */
               struct unref *p;
               for(p = unreffirst; p != NULL; p = p->next){
                  if (!strcmp(lsspace+p->name, lsspace+id)) break;
                  }
               if (p == NULL) {
                  /* add new unreferenced field */
                  p = malloc(sizeof (struct unref));
                  p->name = id;
                  p->num = ((unreffirst!=NULL)?(unreffirst->num - 1) : -1);
                  p->next = unreffirst;
                  unreffirst = p;
                  }
               lemitn(op, (word) p->num, name);
               }
            break;


         case Op_Int: {
            word i;
            k = getdec();
            newline();
            chkconst(k);
            cp = &lctable[k];
            /*
             * Check to see if a large integers has been converted to a string.
             *  If so, generate the code for +s.
             */
            if (cp->c_flag & F_StrLit) {
               lemit(Op_Pnull,"pnull");
               lemitin(Op_Str, cp->c_val.sval, uniquallen(cp), "str");
               lemit(Op_Number,"number");
               break;
               }
            i = (word)cp->c_val.ival;
            lemitint(op, i, name);
            break;
            }


         case Op_Invoke:
            k = getdec();
            newline();
            if (k == -1)
               lemit(Op_Apply,"apply");
            else
               lemitn(op, (word)k, name);
            break;

         case Op_Keywd:
            id = getstr();
            newline();
            k = klookup(&lsspace[id]);
            switch (k) {
               case 0:
                  lfatal(&lsspace[id],"invalid keyword");
                  break;
               case K_FAIL:
                  lemit(Op_Efail,"efail");
                  break;
               case K_NULL:
                  lemit(Op_Pnull,"pnull");
                  break;
               default:
               lemitn(op, (word)k, name);
            }
            break;

         case Op_Llist:
            k = getdec();
            newline();
            lemitn(op, (word)k, name);
            break;

         case Op_Lab:
            lab = getlab();
            newline();

#ifdef DeBugLinker
            if (Dflag)
               fprintf(dbgfile, "L%d:\n", lab);
#endif                                  /* DeBugLinker */
            backpatch(lab);
            break;

         case Op_Line:
            /*
             * Line number change.
             *  All the interesting stuff happens in Op_Synt now.
             */
            lineno = getdec();

            /*
             * Could generate an Op_Line for monitoring, but don't anymore:
             *
             * lemitn(op, (word)lineno, name);
             */

            newline();


#ifdef LineCodes
   #ifndef EventMon
            lemit(Op_Noop,"noop");
   #endif                               /* EventMon */
#endif                                  /* LineCodes */

            break;

         case Op_Colm:
            /*
             * Column number change.
             *  All the interesting stuff happens in Op_Synt now.
             */

            colmno = getdec();
            newline();
            break;

         case Op_Synt:
            /*
             * Syntax code change. Adds an entry to the line number table
             * for the current <line, column, syntax code> tuple.
             */

            getsynt(&synt);
            if (lnfree >= &lntable[nsize])
                lntable = (struct ipc_line *)trealloc(lntable, &lnfree, &nsize,
                           sizeof(struct ipc_line), 1, "line number table");
            lnfree->ipc_saved = pc;
            /* shift as unsigned: a large column overflows a signed int */
            lnfree->line = (int)(((unsigned)colmno << 21) +
                                 ((unsigned)SyntCode(synt) << 16) +
                                 (unsigned)(lineno > 65535 ? 65535 : lineno));
            lnfree++;
            break;

         case Op_Mark:
            lab = getlab();
            newline();
            lemitl(op, lab, name);
            break;

         case Op_Mark0:
            lemit(op, name);
            break;

         case Op_Str:
            k = getdec();
            newline();
            chkconst(k);
            cp = &lctable[k];
            lemitin(op, cp->c_val.sval, uniquallen(cp), name);
            break;

         case Op_Tally:
            k = getdec();
            newline();
            lemitn(op, (word)k, name);
            break;

         case Op_Unmark:
            lemit(Op_Unmark, name);
            break;

         case Op_Var:
            k = getdec();
            newline();
            if (k < 0 || k > nlocal)
               quit("bad variable index in ucode");
            flags = lltable[k].l_flag;
            if (flags & F_Global)
               lemitn(Op_Global, (word)(lltable[k].l_val.global->g_index),
                  "global");
            else if (flags & F_Static)
               lemitn(Op_Static, (word)(lltable[k].l_val.staticid-1), "static");
            else if (flags & F_Argument)
               lemitn(Op_Arg, (word)(lltable[k].l_val.offset-1), "arg");
            else
               lemitn(Op_Local, (word)(lltable[k].l_val.offset-1), "local");
            break;

         /* Declarations. */

         case Op_Proc:
            getstr();
            newline();
            procname = putident(strlen(&lsspace[lsfree]) + 1, 0);
            if (procname >= 0 && (gp = glocate(procname)) != NULL) {
               /*
                * Initialize for wanted procedure.
                */
               locinit();
               clearlab();
               lineno = 0;
               implicit = gp->g_flag & F_ImpError;
               nargs = gp->g_nargs;
               align();
#ifdef DeBugLinker
               if (Dflag)
                  fprintf(dbgfile, "\n# procedure %s\n", &lsspace[lsfree]);
#endif                                  /* DeBugLinker */
               }
            else {
               /*
                * Skip unreferenced procedure.
                */
               while ((op = getopc(&name)) != EOF && op != Op_End)
                  if (op == Op_Filen)
                     setfile();         /* handle filename op while skipping */
                  else
                     newline();         /* ignore everything else */
               }
            break;

         case Op_Local:
            k = getdec();
            flags = getoct();
            id = getid();
            if (procname < 0)
               quit("local declaration outside a procedure in ucode");
            putlocal(k, id, flags, implicit, procname);
            break;

         case Op_Con:
            k = getdec();
            flags = getoct();
            if (flags & F_IntLit) {
               {
               word m;
               word s_indx;

               j = getdec();            /* number of characters in integer */
               m = getint(j,&s_indx);   /* convert if possible */
               if (m < 0) {             /* negative indicates integer too big */
                  gg.sval = s_indx;     /* convert to a string */
                  putconst(k, F_StrLit, j, pc, &gg);
                  }
               else {                   /* integers is small enough */
                  gg.ival = m;
                  putconst(k, flags, 0, pc, &gg);
                  }
               }
               }
            else if (flags & F_RealLit) {
               gg.rval = getreal();
               putconst(k, flags, 0, pc, &gg);
               }
            else if (flags & F_StrLit) {
               j = getdec();
               gg.sval = getstrlit(j);
               putconst(k, flags, j, pc, &gg);
               }
            else if (flags & F_CsetLit) {
               j = getdec();
               gg.sval = getstrlit(j);
               putconst(k, flags, j, pc, &gg);
               }
            else
               fprintf(stderr, "gencode: illegal constant\n");
            newline();
            chkconst(k);
            lemitcon(k);
            break;

         case Op_Filen:
            setfile();
            break;

         case Op_Declend:
            newline();
            if (gp == NULL)
               quit("declend outside a procedure in ucode");
            gp->g_pc = pc;
            lemitproc(procname, nargs, dynoff, lstatics-static1, static1);
            break;

         case Op_End:
            newline();
            flushcode();
            break;

         default:
#ifdef ConsoleWindow
            if (flog != NULL)
               fprintf(flog, "gencode: illegal opcode(%d): %s\n", op, name);
#endif                                  /* ConsoleWindow */
            fprintf(stderr, "gencode: illegal opcode(%d): %s\n", op, name);
            newline();
         }
      }
   }

/*
 * setfile - handle Op_Filen.
 */
static void setfile()
   {
   if (fnmfree >= &fnmtbl[fnmsize])
      fnmtbl = (struct ipc_fname *) trealloc(fnmtbl, &fnmfree,
         &fnmsize, sizeof(struct ipc_fname), 1, "file name table");

   fnmfree->ipc_saved = pc;
   fnmfree->fname = getrest();
   fnmfree++;
   newline();
   }

/*
 *  lemit - emit opcode.
 *  lemitl - emit opcode with reference to program label.
 *      for a description of the chaining and backpatching for labels.
 *  lemitn - emit opcode with integer argument.
 *  lemitr - emit opcode with pc-relative reference.
 *  lemitin - emit opcode with reference to identifier table & integer argument.
 *  lemitint - emit word opcode with integer argument.
 *  lemitcon - emit constant table entry.
 *  lemitproc - emit procedure block.
 *
 * The lemit* routines call out* routines to effect the "outputting" of icode.
 *  Note that the majority of the code for the lemit* routines is for debugging
 *  purposes.
 */
static void lemit(int op, char *name)
   {

#ifdef DeBugLinker
   if (Dflag)
      fprintf(dbgfile, "%ld:\t%d\t\t\t\t# %s\n", (long)pc, op, name);
#endif                                  /* DeBugLinker */

   outop(op);
   }

static void lemitl(int op, int lab, char *name)
   {
#ifdef DeBugLinker
   if (Dflag)
      fprintf(dbgfile, "%ld:\t%d\tL%d\t\t\t# %s\n", (long)pc, op, lab, name);
#endif                                  /* DeBugLinker */

   if (lab < 0)
      quit("bad label in ucode");
   if ((unsigned int)lab >= maxlabels)
      labels  = (word *) trealloc(labels, NULL, &maxlabels, sizeof(word),
         lab - (int)maxlabels + 1, "labels");
   outop(op);
   opndalign();
   if (labels[lab] <= 0) {              /* forward reference */
      outword(labels[lab]);
      labels[lab] = WordSize - pc;      /* add to front of reference chain */
      }
   else                                 /* output relative offset */
     outword(labels[lab] - (pc + WordSize));
   }

static void lemitn(int op, word n, char *name)
   {
#ifdef DeBugLinker
   if (Dflag)
      fprintf(dbgfile, "%ld:\t%d\t%ld\t\t\t# %s\n", (long)pc, op, (long)n,
         name);
#endif                                  /* DeBugLinker */

   outop(op);
   opndalign();
   outword(n);
   }


static void lemitr(int op, word loc, char *name)
   {
#ifdef DeBugLinker
   word opc = pc;
#endif                                  /* DeBugLinker */

   outop(op);
   opndalign();
   loc -= pc + WordSize;

#ifdef DeBugLinker
   if (Dflag) {
      if (loc >= 0)
         fprintf(dbgfile, "%ld:\t%d\t*+%ld\t\t\t# %s\n",(long) opc, op,
            (long)loc, name);
      else
         fprintf(dbgfile, "%ld:\t%d\t*-%ld\t\t\t# %s\n",(long) opc, op,
            (long)-loc, name);
      }
#endif                                  /* DeBugLinker */

   outword(loc);
   }

/*
 * uniquallen - Unicode: compute the length operand for a string
 *  literal's Op_Str, with F_UniQual baked in if the literal was found to
 *  contain non-ASCII bytes at translate time (tsym.c putlit). With the
 *  feature off (ICONT_F_UniQual undefined), this is exactly cp->c_length,
 *  unchanged -- the #ifdef here is fine unlike the ones in the runtime's
 *  .r files, since lcode.c is plain C compiled normally, not passed
 *  through RTT's separate preprocessing pass.
 */
static word uniquallen(struct centry *cp)
   {
   word len = (word)cp->c_length;
#ifdef ICONT_F_UniQual
   if (cp->c_flag & F_UniQualLit)
      len |= ICONT_F_UniQual;
#endif                                  /* ICONT_F_UniQual */
   return len;
   }

static void lemitin(int op, word offset, word n, char *name)
   {
#ifdef DeBugLinker
   if (Dflag)
      fprintf(dbgfile, "%ld:\t%d\t%ld,S+%ld\t\t\t# %s\n", (long)pc, op, (long)n,
         (long)offset, name);
#endif                                  /* DeBugLinker */

   outop(op);
   opndalign();
   outword(n);
   outword(offset);
   }

/*
 * lemitint can have some pitfalls.  outword is used to output the
 *  integer and this is picked up in the interpreter as the second
 *  word of a short integer.  The integer value output must be
 *  the same size as what the interpreter expects.  See op_int and op_intx
 *  in interp.s
 */
static void lemitint(int op, word i, char *name)
   {
#ifdef DeBugLinker
   if (Dflag)
      fprintf(dbgfile,"%ld:\t%d\t%ld\t\t\t# %s\n",(long)pc,op,(word)i,name);
#endif                                  /* DeBugLinker */

   outop(op);
   opndalign();
   outword(i);
   }

#ifdef UniconUnicode
/*
 * lutf8_width - length of the well-formed UTF-8 sequence at p (n bytes
 *  left), or 1 if there is none there.
 */
static int lutf8_width(unsigned char *p, word n)
   {
   unsigned char c = p[0];
   int w, k;

   if (c < 0xC2 || c > 0xF4)
      return 1;
   w = c < 0xE0 ? 2 : c < 0xF0 ? 3 : 4;
   if (n < w)
      return 1;
   for (k = 1; k < w; k++)
      if ((p[k] & 0xC0) != 0x80)
         return 1;
   if ((c == 0xE0 && p[1] < 0xA0) ||    /* overlong */
       (c == 0xED && p[1] > 0x9F) ||    /* surrogate */
       (c == 0xF0 && p[1] < 0x90) ||    /* overlong */
       (c == 0xF4 && p[1] > 0x8F))      /* above U+10FFFF */
      return 1;
   return w;
   }

/*
 * lutf8_has_multi - does s (n bytes) hold a well-formed multi-byte
 *  UTF-8 sequence?
 */
static int lutf8_has_multi(unsigned char *s, word n)
   {
   word i;
   for (i = 0; i < n; i++)
      if (s[i] >= 0xC2 && lutf8_width(s + i, n - i) > 1)
         return 1;
   return 0;
   }

static int lcpcmp(const void *a, const void *b)
   {
   unsigned int x = *(const unsigned int *)a, y = *(const unsigned int *)b;
   return (x > y) - (x < y);
   }
#endif                                  /* UniconUnicode */

static void lemitcon(register int k)
   {
   register int i, j;
   register char *s;
   int csbuf[CsetSize];
   union {
      char ovly[1];  /* Array used to overlay l and f on a bytewise basis. */
      word l;
      double f;
      } x;

   if (lctable[k].c_flag & F_RealLit) {

#ifdef Double
/* access real values one word at a time */
      {  int *rp, *rq;
         rp = (int *) &(x.f);
         rq = (int *) &(lctable[k].c_val.rval);
         *rp++ = *rq++;
         *rp    = *rq;
      }
#else                                   /* Double */
      x.f = lctable[k].c_val.rval;
#endif                                  /* Double */

#ifdef DeBugLinker
      if (Dflag) {
         fprintf(dbgfile, "%ld:\t%d\t\t\t\t# real(%g)", (long)pc, T_Real, x.f);
         dumpblock(x.ovly,sizeof(double));
         }
#endif                                  /* DeBugLinker */

      outword(T_Real);

#ifdef Double
   #if WordBits != 64
      /* fill out real block with an empty word */
      outword(0);
      #ifdef DeBugLinker
         if (Dflag)
            fprintf(dbgfile,"\t0\t\t\t\t\t# padding\n");
      #endif                            /* DeBugLinker */
   #endif                               /* WordBits != 64 */
#endif                                  /* Double */

      outblock(x.ovly,sizeof(double));
      }
   else if (lctable[k].c_flag & F_CsetLit) {
#ifdef UniconUnicode
      unsigned int *cps = NULL, cstag = 0;
      word ncps = 0, nr = 0;
#endif                                  /* UniconUnicode */
      for (i = 0; i < CsetSize; i++)
         csbuf[i] = 0;
      s = &lsspace[lctable[k].c_val.sval];
      i = lctable[k].c_length;
#ifdef UniconUnicode
      /*
       * A literal holding a well-formed multi-byte UTF-8 sequence is
       *  read as codepoints, stray bytes by their byte value, and
       *  becomes a tagged cset: 0-255 in the bitmap, the rest as
       *  ranges. Any other literal is a byte cset, as before, and so
       *  is every literal translated with -b (no F_UniQualLit).
       */
      if ((lctable[k].c_flag & F_UniQualLit) &&
          lutf8_has_multi((unsigned char *)s, i)) {
         unsigned char *u = (unsigned char *)s;
         unsigned int cp;
         int w;
         cps = (unsigned int *)alloc(i * sizeof(unsigned int) + 1);
         cstag = 1;                     /* Cs_Uni */
         while (i > 0) {
            w = lutf8_width(u, i);
            if (w > 1) {
               cp = u[0] & (0x7F >> w);
               for (j = 1; j < w; j++)
                  cp = (cp << 6) | (u[j] & 0x3F);
               }
            else
               cp = u[0];
            if (cp < 256)
               Setb(cp, csbuf);
            else
               cps[ncps++] = cp;
            u += w;
            i -= w;
            }
         qsort(cps, ncps, sizeof(unsigned int), lcpcmp);
         for (i = 0; i < ncps; i++)
            if (i == 0 || cps[i] > cps[i - 1] + 1)
               nr++;
         }
      else
#endif                                  /* UniconUnicode */
      while (i--) {
         Setb(ToAscii(*s), csbuf);
         s++;
         }
      j = 0;
      for (i = 0; i < 256; i++) {
         if (Testb(i, csbuf))
           j++;
         }
#ifdef UniconUnicode
      for (i = 0; i < ncps; i++)
         if (i == 0 || cps[i] != cps[i - 1])
            j++;
#endif                                  /* UniconUnicode */

#ifdef DeBugLinker
      if (Dflag) {
         fprintf(dbgfile, "%ld:\t%d\n",(long) pc, T_Cset);
         fprintf(dbgfile, "\t%d\n",j);
         }
#endif                                  /* DeBugLinker */

      outword(T_Cset);
#ifdef UniconUnicode
      {
      /*
       * Variable-size cset block: header with the block size, the
       * bitmap, then tag, range count and the ranges (at least one
       * slot, zero when unused).
       */
      unsigned int cshead[2], csr[2];
      word slots = nr > 1 ? nr : 1, n;
      cshead[0] = cstag;
      cshead[1] = (unsigned int)nr;
      outword(3 * sizeof(word) + sizeof(csbuf) + sizeof(cshead) +
              slots * sizeof(csr));
      outword(j);                  /* cset size */
      outblock((char *)csbuf,sizeof(csbuf));
      outblock((char *)cshead,sizeof(cshead));
      n = 0;
      for (i = 0; i < ncps; i++) {
         if (i == 0 || cps[i] > cps[i - 1] + 1) {
            if (i > 0)
               outblock((char *)csr,sizeof(csr));
            csr[0] = cps[i];
            n++;
            }
         csr[1] = cps[i];
         }
      if (n == 0)
         csr[0] = csr[1] = 0;
      outblock((char *)csr,sizeof(csr));
      if (cps != NULL)
         free(cps);
      }
#else                                   /* UniconUnicode */
      outword(j);                  /* cset size */
      outblock((char *)csbuf,sizeof(csbuf));
#endif                                  /* UniconUnicode */

#ifdef DeBugLinker
      if (Dflag)
         dumpblock((char *)csbuf,CsetSize);
#endif                                  /* DeBugLinker */

      }
   }

static void lemitproc(word name, int nargs, int ndyn, int nstat, int fstat)
   {
   register int i;
   register char *p;
   word s_indx;
   int size;
   /*
    * FncBlockSize = sizeof(BasicFncBlock) +
    *  sizeof(descrip)*(# of args + # of dynamics + # of statics).
    */
   size = (9*WordSize) + (2*WordSize) * (abs(nargs)+ndyn+nstat);
   p = &lsspace[name];
#ifdef DeBugLinker
   if (Dflag) {
      fprintf(dbgfile, "%ld:\t%d\n", (long)pc, T_Proc); /* type code */
      fprintf(dbgfile, "\t%d\n", size);                 /* size of block */
      fprintf(dbgfile, "\tZ+%ld\n",(long)(pc+size));    /* entry point */
      fprintf(dbgfile, "\t%d\n", nargs);                /* # arguments */
      fprintf(dbgfile, "\t%d\n", ndyn);                 /* # dynamic locals */
      fprintf(dbgfile, "\t%d\n", nstat);                /* # static locals */
      fprintf(dbgfile, "\t%d\n", fstat);                /* first static */
      fprintf(dbgfile, "\t%d\tS+%ld\t\t\t# %s\n",       /* name of procedure */
         (int)strlen(p), (long)(name), p);
      }
#endif                                  /* DeBugLinker */

   outword(T_Proc);
   outword(size);
   outword(pc + size - 2*WordSize); /* Have to allow for the two words
                                        that we've already output. */
   outword(nargs);
   outword(ndyn);
   outword(nstat);
   outword(fstat);
   outword(strlen(p));          /* procedure name: length & offset */
   outword(name);

   /*
    * Output string descriptors for argument names by looping through
    *  all locals, and picking out those with F_Argument set.
    */
   for (i = 0; i <= nlocal; i++) {
      if (lltable[i].l_flag & F_Argument) {
         s_indx = lltable[i].l_name;
         p = &lsspace[s_indx];

#ifdef DeBugLinker
         if (Dflag)
            fprintf(dbgfile, "\t%d\tS+%ld\t\t\t# %s\n", (int)strlen(p),
               (long)s_indx, p);
#endif                                  /* DeBugLinker */

         outword(strlen(p));
         outword(s_indx);
         }
      }

   /*
    * Output string descriptors for local variable names.
    */
   for (i = 0; i <= nlocal; i++) {
      if (lltable[i].l_flag & F_Dynamic) {
         s_indx = lltable[i].l_name;
         p = &lsspace[s_indx];

#ifdef DeBugLinker
         if (Dflag)
            fprintf(dbgfile, "\t%d\tS+%ld\t\t\t# %s\n", (int)strlen(p),
               (long)s_indx, p);
#endif                                  /* DeBugLinker */

         outword(strlen(p));
         outword(s_indx);
         }
      }

   /*
    * Output string descriptors for static variable names.
    */
   for (i = 0; i <= nlocal; i++) {
      if (lltable[i].l_flag & F_Static) {
         s_indx = lltable[i].l_name;
         p = &lsspace[s_indx];

#ifdef DeBugLinker
         if (Dflag)
            fprintf(dbgfile, "\t%d\tS+%ld\t\t\t# %s\n", (int)strlen(p),
               (long)s_indx, p);
#endif                                  /* DeBugLinker */

         outword(strlen(p));
         outword(s_indx);
         }
      }
   }

#ifdef OVLD
/*
 * This table contains the method names that allow us to do operator
 * overloading.  These method names map to opcodes which correspond to the
 * operators we are overloading.
 *
 * The second array is used to map the opcodes directly to the field number
 * corresponding to the method.
 */


static char *op2funcmap[] = {
   NULL,
   NULL,
   "__bang__",  /*unary ! operator*/
   "__cat__",   /*binary || operator*/
   "__compl__", /* unary ~ operator */
   "__diff__",  /* binary -- operator*/
   "__div__",   /*binary / operator */
   "__eqv__",   /*binary == operator*/
   "__inter__", /*binary ** operator*/
   "__lcat__",  /*binary ||| list concat */
   "__lexeq__", /*binary == operator*/
   "__lexge__", /*binary >>= operator*/
   "__lexgt__", /*binary >> operator*/
   "__lexle__", /*binary <<= operator*/
   "__lexlt__", /*binary << operator*/
   "__lexne__", /*binary ~== operator*/
   "__minus__", /*binary -  operator*/
   "__mod__",   /*binary % operator*/
   "__mult__",  /*binary * operator*/
   "__neg__",   /* unary - operator */
   "__neqv__",  /*binary ~=== operator*/
   NULL,
   NULL,
   "__number__",  /* unary + operator */
   "__numeq__", /*binary = operator*/
   "__numge__", /*binary >= operator*/
   "__numgt__", /*binary > operator*/
   "__numle__", /*binary <= operator*/
   "__numlt__", /*binary < operator*/
   "__numne__", /*binary ~= operator*/
   "__add__",   /*binary + operator*/
   "__powr__",  /*binary ^ operator*/
   "__random__",/* unary ? operator */
   NULL,        /* reversible assignment, overload not supported */
        NULL,   /* receive, overload not supported */
        NULL,   /* receivebk, overload not supported. */
   "__refresh__", /* unary ^ operator */
   NULL,        /* reversible swap, overload not supported */
   "__sect__",  /* section [] operator */
        NULL,   /* send */
        NULL,   /* sendbk */
   "__size__", /* unary * operator */
   "__subsc__", /* ternary [i:j] operator*/
   NULL,        /* swap, overload not supported */
   "__tabmat__", /* unary = operator */
   "__toby__", /* ternary  to i by j "operator" */
   "__union__", /*binary ++ operator*/
   NULL,         /* "value", probably unary . operator */
   NULL,
   NULL,
   NULL,
   NULL,
   NULL,
   NULL,
   NULL,
   NULL,
   NULL,
   NULL,
   NULL,
   NULL,
   NULL,
   NULL
   }; /* op2funcmap */

#define NUMOPCODES (sizeof(op2funcmap)/sizeof(char *))

static int op2fieldnum[NUMOPCODES];

/*
 if the fieldname is one of our special methods which overload operators
 then set the fieldnum in the op2fieldnum table
*/
void setovldfieldid(struct fentry * f)
{
  int i;
  char *f_name = &lsspace[f->f_name];
#ifdef OVLD_DEBUG
  fprintf(stdout,"Field Name =%s\tField ID = %d\n",f_name,f->f_fid);
#endif
  for ( i = 0; i < NUMOPCODES; i++)
    {
      char *name =  op2funcmap[i];
      if ( (name != NULL) && (0 == strcmp(name, f_name)))
        {
#ifdef OVLD_DEBUG
          fprintf(stdout,"*found* Method Name =%s\tField ID = %d\n",f_name,f->f_fid);
#endif
          op2fieldnum[i] = f->f_fid - 1;
        }
    }
}
#endif                                  /* OVLD */

/*
 * gentables - generate interpreter code for global, static,
 *  identifier, and record tables, and built-in procedure blocks.
 */

void gentables()
   {
   register int i;
   register char *s;
   register struct gentry *gp;
   struct fentry *fp;
   struct rentry *rp;
   struct header hdr;
   int found__m=0;
#ifdef NativeObjects
   char classname[1000]={0};
#endif                                  /* NativeObjects */

#if MVS
   FILE *toutfile;              /* temporary file for icode output */
#endif                                  /* MVS */

   /*
    * Output record constructor procedure blocks.
    */
   align();
   hdr.Records = pc;

#ifdef OVLD
   /*
    * Initialize the array of opcodes to fieldnums to -1
    */
   for( i = 0; i < NUMOPCODES; i++) {
      op2fieldnum[i] = -1;
      }

   /*
    * For opcodes that might actually get overloaded, fill in their field #.
    */
   for (fp = lffirst; fp != NULL; fp = fp->f_nextentry) {
      setovldfieldid(fp);
      }
#endif                                  /* OVLD */

#ifdef DeBugLinker
   if (Dflag) {
      fprintf(dbgfile,"\n\n# global tables\n");
      fprintf(dbgfile,"\n%ld:\t%d\t\t\t\t# record blocks\n",(long)pc,nrecords);
      }
#endif                                  /* DeBugLinker */

   outword(nrecords);
   for (gp = lgfirst; gp != NULL; gp = gp->g_next) {
      if ((gp->g_flag & F_Record) && gp->g_procid > 0) {
         s = &lsspace[gp->g_name];
         gp->g_pc = pc;

   /*
    * When __m is present in a record, it is assumed
    * to be a class and hence its ndynam is changed to -3.
    */
   found__m=0;
   i=gp->g_nargs-1;

   for (fp = lffirst; fp != NULL; fp = fp->f_nextentry) {
      for (rp = fp->f_rlist; rp!= NULL; rp=rp->r_link) {
        if (rp->r_gp == gp) {
            if(0==strcmp("__m",&lsspace[fp->f_name]))
               found__m=1;
         }
      }
    }

#ifdef DeBugLinker
    if (Dflag) {
      fprintf(dbgfile, "%ld:\n", pc);
      fprintf(dbgfile, "\t%d\n", T_Proc);
      fprintf(dbgfile, "\t%d\n", RkBlkSize(gp));
      fprintf(dbgfile, "\t_mkrec\n");
      fprintf(dbgfile, "\t%d\n", gp->g_nargs);
      fprintf(dbgfile, "\t%d\n", found__m ? -3 : -2);
      fprintf(dbgfile, "\t%d\n", gp->g_procid);
      fprintf(dbgfile, "\t1\n");
      fprintf(dbgfile, "\t%d\tS+%ld\t\t\t# %s\n", (int)strlen(s),
              (long)gp->g_name, s);
      }
#endif                                  /* DeBugLinker */

   outword(T_Proc);                     /* type code */
   outword(RkBlkSize(gp));
   outword(0);                          /* entry point (filled in by interp)*/
   outword(gp->g_nargs);                /* number of fields */
   if(!found__m) {
      outword(-2);                      /* record constructor indicator */
      }
   else {
      outword(-3);                      /* class method vector indicator */
      }
   outword(gp->g_procid);               /* record id */
   outword(1);                          /* serial number */
   outword(strlen(s));                  /* name of record: size and offset */
   outword(gp->g_name);

         for (i=0;i<gp->g_nargs;i++) {  /* field names (filled in by interp) */
#ifdef DeBugLinker
            int foundit = 0;
#endif                                  /* DeBugLinker */
            /*
             * Find the field list entry corresponding to field i in
             * record gp, then write out a descriptor for it.
             */
            for (fp = lffirst; fp != NULL; fp = fp->f_nextentry) {
               for (rp = fp->f_rlist; rp!= NULL; rp=rp->r_link) {
                  if (rp->r_gp == gp && rp->r_fnum == i) {
#ifdef DeBugLinker
                     if (foundit) {
                        /*
                         * This internal error should never occur
                         */
                        fprintf(stderr,"found rec %d field %d already!!\n",
                                gp->g_procid, i);
                        fflush(stderr);
                        exit(1);
                        }
                     if (Dflag)
                        fprintf(dbgfile, "\t%d\tS+%ld\t\t\t# %s\n",
                           (int)strlen(&lsspace[fp->f_name]),
                           fp->f_name, &lsspace[fp->f_name]);
                     foundit++;
#endif                                  /* DeBugLinker */
                     outword(strlen(&lsspace[fp->f_name]));
                     outword(fp->f_name);
                     goto FOUNDIT;
                     }
                  }
               }
#ifdef DeBugLinker
            if (!foundit) {
               /*
                * This internal error should never occur
                */
               fprintf(stderr,"never found rec %d field %d!!\n",
                       gp->g_procid,i);
               fflush(stderr);
               exit(1);
               }
#endif                                  /* DeBugLinker */
         FOUNDIT: /* skipped out of the two inner for-loops */
            ;
            }
         }
      }

#ifdef NativeObjects
   /*
    * Change all __m to -1.
    */

   for(fp = lffirst; fp != NULL; fp = fp->f_nextentry) {
      s = &lsspace[fp->f_name];
      if(0 == strcmp(s,"__m")) {
         for(rp = fp->f_rlist;rp != NULL;rp = rp->r_link)
              rp->r_fnum=-1;

         break;
      }
   }
#endif                                  /* NativeObjects */

   /*
    * Output record/field table.
    */
#ifndef FieldTableCompression
   hdr.Ftab = pc;
   #ifdef DeBugLinker
      if (Dflag)
         fprintf(dbgfile, "\n%ld:\t\t\t\t\t# record/field table\n", (long)pc);
   #endif                               /* DeBugLinker */
#else                                   /* FieldTableCompression */
   hdr.Fo = pc;
   /*
    * Compute the field width required for this binary;
    * it is determined by the maximum # of fields in any one record.
    */
   {
   long ct = 0;
   for (gp = lgfirst; gp != NULL; gp = gp->g_next) {
      if ((gp->g_flag & F_Record) && gp->g_procid > 0) {
         if (gp->g_nargs > ct) ct=gp->g_nargs;
         }
      }
   if (ct > 65535L) hdr.FtabWidth = 4;
   else if (ct > 254) hdr.FtabWidth = 2; /* 255 is (not present) */
   else hdr.FtabWidth = 1;
   }


{
   int counter = 0, f_num, first, begin, end, entries;
   int *f_fo, *f_row, *f_tabp;

   char *f_bm;
   int pointer, first_avail = 0, inserted, bytes;

   /* Find out how many field names there are. */
   hdr.Nfields = 0;
   for (fp = lffirst; fp != NULL; fp = fp->f_nextentry)
      hdr.Nfields++;

   entries = hdr.Nfields * nrecords / 4 + 1;
   f_tabp = malloc (entries * sizeof (int));
   for (i = 0; i < entries; i++)
      f_tabp[i] = -1;
   f_fo = malloc (hdr.Nfields * sizeof (int));

   bytes = nrecords / 8;
   if (nrecords % 8 != 0)
      bytes++;
   f_bm = calloc (hdr.Nfields, bytes);

   f_row = malloc (nrecords * sizeof (int));

   f_num = 0;
#endif                                  /* FieldTableCompression */

   for (fp = lffirst; fp != NULL; fp = fp->f_nextentry) {

#ifndef FieldTableCompression
   #ifdef DeBugLinker
      if (Dflag)
         fprintf(dbgfile, "%ld:\t\t\t\t\t# %s\n", (long)pc,
            &lsspace[fp->f_name]);
   #endif                               /* DeBugLinker */
#endif                                  /* FieldTableCompression */

      rp = fp->f_rlist;

#ifdef FieldTableCompression
      first = 1;
      for (i = 0; i < nrecords; i++) {
#else                                   /* FieldTableCompression */
      for (i = 1; i <= nrecords; i++) {
#endif                                  /* FieldTableCompression */

         while (rp != NULL && rp->r_gp->g_procid < 0)
            rp = rp->r_link;            /* skip unreferenced constructor */

#ifdef FieldTableCompression
         if (rp != NULL && rp->r_gp->g_procid == i + 1) {
            if (first) {
               first = 0;
               begin = end = i;
            }
            else
               end = i;

            f_row[i] = rp->r_fnum;
#else                                   /* FieldTableCompression */
         if (rp != NULL && rp->r_gp->g_procid == i) {

#ifdef DeBugLinker
            if (Dflag)
                fprintf(dbgfile, "\t%d\n", rp->r_fnum);
#endif                                  /* DeBugLinker */

            outop(rp->r_fnum);
#endif                                  /* FieldTableCompression */

            rp = rp->r_link;
            }
         else {

#ifdef FieldTableCompression
            f_row[i] = -1;
#else                                   /* FieldTableCompression */
   #ifdef DeBugLinker
            if (Dflag)
                fprintf(dbgfile, "\t-1\n");
   #endif                                       /* DeBugLinker */
            outop(-1);
#endif                                  /* FieldTableCompression */

         }

#ifndef FieldTableCompression
   #ifdef DeBugLinker
         if (Dflag && (i == nrecords || (i & 03) == 0))
            putc('\n', dbgfile);
   #endif                                       /* DeBugLinker */
#endif                                  /* FieldTableCompression */

      }

#ifdef FieldTableCompression
      inserted = 0;
      /*
       * to avoid a negative field table offset, pointer must be >= begin
       */
      pointer = (first_avail > begin) ? first_avail : begin;
      while (!inserted) {
         inserted = 1;
         for (i = begin; i <= end; i++) {
            if (pointer + (end - begin) >= entries) {
               int j;
               int old_entries = entries;
               entries *= 2;
               f_tabp = realloc (f_tabp, entries * sizeof (int));
               for (j = old_entries; j < entries; j++)
                  f_tabp[j] = -1;
            }
            if (f_row[i] != -1)
               if (f_tabp[pointer + (i - begin)] != -1) {
                  inserted = 0;
                  break;
               }
         }
         pointer++;
      }
      pointer--;

      /* Create bitmap */
      for (i = 0; i < nrecords; i++) {
         int index = f_num * bytes + i / 8;
                                /* Picks out byte within bitmap row */

         if (f_row[i] != -1) {
            f_bm[index] |= 01;
            }
         if (i % 8 != 7)
            f_bm [index] <<= 1;
         }
      if (nrecords%8)
         f_bm[(f_num + 1) * bytes - 1] <<= 7 - (nrecords % 8);

      f_fo[f_num++] = pointer - begin;
      /* So that f_fo[] points to the first bit */

      for (i = begin; i <= end; i++)
         if (f_row[i] != -1)
            f_tabp[pointer + (i - begin)] = f_row[i];
      if (pointer + (end - begin) >= counter)
         counter = pointer + (end - begin + 1);
      while ((f_tabp[first_avail] != -1) && (first_avail <= counter))
         first_avail++;
#endif                                  /* FieldTableCompression */

   }

#ifdef FieldTableCompression
   /* Write out the arrays. */
   #ifdef DeBugLinker
      if (Dflag)
         fprintf (dbgfile, "\n%ld:\t\t\t\t\t# field offset array\n", (long)pc);
   #endif                                       /* DeBugLinker */

      /*
       * Compute largest value stored in fo array
       */
   { word maxfo = 0;
   for (i = 0; i < hdr.Nfields; i++) {
      if (f_fo[i] > maxfo) maxfo = f_fo[i];
      }
   if (maxfo < 254)
      hdr.FoffWidth = 1;
   else if (maxfo < 65535L)
      hdr.FoffWidth = 2;
   else
      hdr.FoffWidth = 4;
     }

   for (i = 0; i < hdr.Nfields; i++) {
#ifdef DeBugLinker
      if (Dflag)
         fprintf (dbgfile, "\t%d\n", f_fo[i]);
#endif                                  /* DeBugLinker */
      if (hdr.FoffWidth == 1) {
         outchar(f_fo[i]);
         }
      else if (hdr.FoffWidth == 2)
         outshort(f_fo[i]);
      else
      outop (f_fo[i]);
      }

#ifdef DeBugLinker
   if (Dflag)
      fprintf (dbgfile, "\n%ld:\t\t\t\t\t# Bit maps array\n", (long)pc);
#endif                                  /* DeBugLinker */
   for (i = 0; i < hdr.Nfields; i++) {
#ifdef DeBugLinker
      if (Dflag) {
         int ct, index = i * bytes;
         unsigned char this_bit = 0200;

         fprintf (dbgfile, "\t");
         for (ct = 0; ct < nrecords; ct++) {
            if ((f_bm[index] | this_bit) == f_bm[index])
               fprintf (dbgfile, "1");
            else
               fprintf (dbgfile, "0");

            if (ct % 8 == 7) {
               fprintf (dbgfile, " ");
               index++;
               this_bit = 0200;
               }
            else
               this_bit >>= 1;
            }
         fprintf (dbgfile, "\n");
         }
#endif                                  /* DeBugLinker */
      for (pointer = i * bytes; pointer < (i + 1) * bytes; pointer++) {
         outchar (f_bm[pointer]);
         }
      }

   align();

#ifdef DeBugLinker
   if (Dflag)
      fprintf (dbgfile, "\n%ld:\t\t\t\t\t# record/field array\n", (long)pc);
#endif                                  /* DeBugLinker */
   hdr.Ftab = pc;
   for (i = 0; i < counter; i++) {
#ifdef DeBugLinker
      if (Dflag)
         fprintf (dbgfile, "\t%d\t%d\n", i, f_tabp[i]);
#endif                                  /* DeBugLinker */
      if (hdr.FtabWidth == 1)
         outchar(f_tabp[i]);
      else if (hdr.FtabWidth == 2)
         outshort(f_tabp[i]);
      else
      outop (f_tabp[i]);
   }

   /* Free memory allocated by Jigsaw. */
   free (f_fo);
   free (f_bm);
   free (f_tabp);
   free (f_row);
}

#endif                                  /* FieldTableCompression */

   /*
    * Output descriptors for field names.
    */
   align();
   hdr.Fnames = pc;
   for (fp = lffirst; fp != NULL; fp = fp->f_nextentry) {
      s = &lsspace[fp->f_name];

#ifdef DeBugLinker
      if (Dflag)
         fprintf(dbgfile, "%ld:\t%d\tS+%ld\t\t\t# %s\n",
            (long)pc, (int)strlen(s), (long)fp->f_name, s);
#endif                                  /* DeBugLinker */

      outword(strlen(s));      /* name of field: length & offset */
      outword(fp->f_name);
   }
      {
         struct unref *p;
         for(p=unreffirst; p!=NULL; p=p->next) {
            /* writing out extra fname for lsspace+p->name */
            outword(strlen(lsspace+p->name));
            outword(p->name);
            }
         }

   /*
    * Output global variable descriptors.
    */
   hdr.Globals = pc;
   for (gp = lgfirst; gp != NULL; gp = gp->g_next) {
      if (gp->g_flag & F_Builtin) {             /* function */

#ifdef DeBugLinker
         if (Dflag)
            fprintf(dbgfile, "%ld:\t%06lo\t%d\t\t\t# %s\n",
                (long)pc, (long)D_Proc, -gp->g_procid, &lsspace[gp->g_name]);
#endif                                  /* DeBugLinker */

         outword(D_Proc);
         outword(-gp->g_procid);
         }
      else if (gp->g_flag & F_Proc) {           /* Icon procedure */

#ifdef DeBugLinker
         if (Dflag)
            fprintf(dbgfile, "%ld:\t%06lo\tZ+%ld\t\t\t# %s\n",
                (long)pc,(long)D_Proc, (long)gp->g_pc, &lsspace[gp->g_name]);
#endif                                  /* DeBugLinker */

         outword(D_Proc);
         outword(gp->g_pc);
         }
      else if (gp->g_flag & F_Record) {         /* record constructor */

#ifdef DeBugLinker
         if (Dflag)
            fprintf(dbgfile, "%ld:\t%06lo\tZ+%ld\t\t\t# %s\n",
                (long)pc, (long)D_Proc, (long)gp->g_pc, &lsspace[gp->g_name]);
#endif                                  /* DeBugLinker */

         outword(D_Proc);
         outword(gp->g_pc);
         }
      else {                                    /* simple global variable */

#ifdef DeBugLinker
         if (Dflag)
            fprintf(dbgfile, "%ld:\t%06lo\t0\t\t\t# %s\n",(long)pc,
               (long)D_Null, &lsspace[gp->g_name]);
#endif                                  /* DeBugLinker */

         outword(D_Null);
         outword(0);
         }
      }

   /*
    * Output descriptors for global variable names.
    */
   hdr.Gnames = pc;
   for (gp = lgfirst; gp != NULL; gp = gp->g_next) {

#ifdef DeBugLinker
      if (Dflag)
         fprintf(dbgfile, "%ld:\t%d\tS+%ld\t\t\t# %s\n",
            (long)pc, (int)strlen(&lsspace[gp->g_name]), (long)(gp->g_name),
               &lsspace[gp->g_name]);
#endif                                  /* DeBugLinker */

      outword(strlen(&lsspace[gp->g_name]));
      outword(gp->g_name);
      }

   /*
    * Output a null descriptor for each static variable.
    */
   hdr.Statics = pc;
   for (i = lstatics; i > 0; i--) {

#ifdef DeBugLinker
      if (Dflag)
         fprintf(dbgfile, "%ld:\t0\t0\n", (long)pc);
#endif                                  /* DeBugLinker */

      outword(D_Null);
      outword(0);
      }
   flushcode();

   /*
    * Output the string constant table and the two tables associating icode
    *  locations with source program locations.  Note that the calls to write
    *  really do all the work.
    */

   hdr.Filenms = pc;
   if (longwrite((char *)fnmtbl, (long)((char *)fnmfree - (char *)fnmtbl),
      outfile) < 0)
         quit("cannot write icode file");

#ifdef DeBugLinker
   if (Dflag) {
      int k = 0;
      struct ipc_fname *ptr;
      for (ptr = fnmtbl; ptr < fnmfree; ptr++) {
         fprintf(dbgfile, "%ld:\t%03d\tS+%03d\t\t\t# %s\n",
            (long)(pc + k), ptr->ipc_saved, ptr->fname, &lsspace[ptr->fname]);
         k = k + 8;
         }
      putc('\n', dbgfile);
      }

#endif                                  /* DeBugLinker */

   pc += (char *)fnmfree - (char *)fnmtbl;

   hdr.linenums = pc;
   if (longwrite((char *)lntable, (long)((char *)lnfree - (char *)lntable),
      outfile) < 0)
         quit("cannot write icode file");

#ifdef DeBugLinker
   if (Dflag) {
      int k = 0;
      struct ipc_line *ptr;
      for (ptr = lntable; ptr < lnfree; ptr++) {
         fprintf(dbgfile, "%ld:\t%03d\t%03d\n", (long)(pc + k),
            ptr->ipc_saved, ptr->line);
         k = k + 8;
         }
      putc('\n', dbgfile);
      }

#endif                                  /* DeBugLinker */

   pc += (char *)lnfree - (char *)lntable;

   hdr.Strcons = pc;
#ifdef DeBugLinker
   if (Dflag) {
      int c, j, k;
      j = k = 0;
      for (s = lsspace; s < &lsspace[lsfree]; ) {
         fprintf(dbgfile, "%ld:\t%03o", (long)(pc + k), *s++ & 0377);
         k = k + 8;
         for (i = 7; i > 0; i--) {
            if (s >= &lsspace[lsfree])
               fprintf(dbgfile,"    ");
            else
               fprintf(dbgfile, " %03o", *s++ & 0377);
            }
         fprintf(dbgfile, "   ");
         for (i = 0; i < 8; i++)
            if (j < lsfree) {
               c = lsspace[j++];
               putc(isprint(c & 0377) ? c : ' ', dbgfile);
               }
         putc('\n', dbgfile);
         }
      }

#endif                                  /* DeBugLinker */


   if (longwrite(lsspace, (long)lsfree, outfile) < 0)
         quit("cannot write icode file");

   pc += lsfree;

#ifdef OVLD
   /*
    * write out the op2fieldnum map
    */
   hdr.OPTab = pc;
#ifdef OVLD_DEBUG
   fprintf(stdout, "#OPcode = %d\n", NUMOPCODES);
   for ( i = 0; i < NUMOPCODES; i++) {
      fprintf(stdout, "OPcode[%d] = %d\n", i, op2fieldnum[i]);
      }
#endif
   /*
    * The pc += and longwrite() are faster than calling outop() repeatedly
    * in a loop, but are we sure it is 32-vs.-64-bit correct?
    */
   pc += NUMOPCODES * sizeof(int);
   if (longwrite((char *)op2fieldnum, (long) (NUMOPCODES) * (sizeof(int)), outfile) < 0)
         quit("cannot write icode file");


#endif                                  /* OVLD */

   /*
    * Output icode file header.
    */
   hdr.hsize = pc;
   strcpy((char *)hdr.config,IVersion);
   hdr.trace = trace;


#ifdef DeBugLinker
   if (Dflag) {
      fprintf(dbgfile, "\n");
      fprintf(dbgfile, "size:    %ld\n", (long)hdr.hsize);
      fprintf(dbgfile, "trace:   %ld\n", (long)hdr.trace);
      fprintf(dbgfile, "records: %ld\n", (long)hdr.Records);
      fprintf(dbgfile, "ftab:    %ld\n", (long)hdr.Ftab);
      fprintf(dbgfile, "fnames:  %ld\n", (long)hdr.Fnames);
      fprintf(dbgfile, "globals: %ld\n", (long)hdr.Globals);
      fprintf(dbgfile, "gnames:  %ld\n", (long)hdr.Gnames);
      fprintf(dbgfile, "statics: %ld\n", (long)hdr.Statics);
      fprintf(dbgfile, "strcons:   %ld\n", (long)hdr.Strcons);
      fprintf(dbgfile, "filenms:   %ld\n", (long)hdr.Filenms);
      fprintf(dbgfile, "linenums:   %ld\n", (long)hdr.linenums);
      fprintf(dbgfile, "config:   %s\n", hdr.config);
      }
#endif                                  /* DeBugLinker */

#ifdef Header
   fseek(outfile, hdrsize, 0);
#else                                   /* Header */
   #if MVS
      /*
       * This kind of backpatching cannot work on a PDS member, and that's
       *  probably where the code is going.  So the code goes out first to
       *  a temporary file, and then copied to the real icode file after
       *  the header is written.
       */
      fseek(outfile, sizeof(hdr), SEEK_SET);
      toutfile = outfile;
      outfile = fopen(routname, WriteBinary);
      if (outfile == NULL)
         quitf("cannot create %s",routname);
   #else
      #if MSDOS
         fseek(outfile, fileOffsetOfStuffThatGoesInICX, 0);
      #else                             /* MSDOS */
         fseek(outfile, 0L, 0);
      #endif                            /* MSDOS */
   #endif                               /* MVS */
#endif                                  /* Header */

   if (longwrite((char *)&hdr, (long)sizeof(hdr), outfile) < 0)
      quit("cannot write icode file");

#if MVS
   {
      char *allelse = malloc(hdr.hsize);
      if (hdr.hsize != fread(allelse, 1, hdr.hsize, toutfile) ||
          longwrite(allelse, hdr.hsize, outfile) < 0)
            quit("cannot write icode file");
      free(allelse);
      fclose(toutfile);
   }
#endif                                  /* MVS */

   if (verbose >= 2) {
      word tsize = sizeof(hdr) + hdr.hsize;
#ifdef Header
      fprintf(stderr, "  bootstrap  %7ld\n", hdrsize);
      tsize += hdrsize;
#endif                                  /* Header */
      fprintf(stderr, "  header     %7ld\n", (long)sizeof(hdr));
      fprintf(stderr, "  procedures %7ld\n", (long)hdr.Records);
      fprintf(stderr, "  records    %7ld\n", (long)(hdr.Ftab - hdr.Records));
      fprintf(stderr, "  fields     %7ld\n", (long)(hdr.Globals - hdr.Ftab));
      fprintf(stderr, "  globals    %7ld\n", (long)(hdr.Statics - hdr.Globals));
      fprintf(stderr, "  statics    %7ld\n", (long)(hdr.Filenms - hdr.Statics));
      fprintf(stderr, "  linenums   %7ld\n", (long)(hdr.Strcons - hdr.Filenms));
      fprintf(stderr, "  strings    %7ld\n", (long)(hdr.hsize - hdr.Strcons));
      fprintf(stderr, "  total      %7ld\n", (long)tsize);
      }
   }

/*
 * align() outputs zeroes as padding until pc is a multiple of WordSize.
 */
static void align()
   {
   static word x = 0;

   if (pc % WordSize != 0)
      outblock((char *)&x, (int)(WordSize - (pc % WordSize)));
   }

/*
 * opndalign() is called between an int opcode and an operand that needs
 *  to be word-aligned.  If pc is not a multiple of WordSize it outputs a
 *  Noop as padding, which the interpreter skips when it fetches the
 *  operand (GetWord) and so never executes.
 */
static void opndalign()
   {
   if (pc % WordSize != 0)
      lemit(Op_Noop, "noop [pad]");
   }

/*
 * intout(i) outputs i as an int that is used by the runtime system
 *  IntBits/ByteBits bytes must be moved from &word[0] to &codep[0].
 */
 static void intout(int oint)
   {
   int i;
   union {
      int i;
      char c[IntBits/ByteBits];
      } u;

   CodeCheck(IntBits/ByteBits);
   u.i = oint;

   for (i = 0; i < IntBits/ByteBits; i++)
      codep[i] = u.c[i];

   codep += IntBits/ByteBits;
   pc += IntBits/ByteBits;
   }

#ifdef FieldTableCompression
/*
 * charout(i) outputs i as an unsigned char that is used by the runtime system
 */
static void charout(unsigned char ochar)
   {
   CodeCheck(1);
   *codep++ = (unsigned char)ochar;
   pc++;
   }
/*
 * shortout(i) outputs i as a short that is used by the runtime system
 *  IntBits/ByteBits bytes must be moved from &word[0] to &codep[0].
 */
static void shortout(short oint)
   {
   int i;
   union {
      short i;
      char c[2];
      } u;

   CodeCheck(2);
   u.i = oint;

   for (i = 0; i < 2; i++)
      codep[i] = u.c[i];

   codep += 2;
   pc += 2;
   }
#endif                                  /* FieldTableCompression */


/*
 * wordout(i) outputs i as a word that is used by the runtime system
 *  WordSize bytes must be moved from &oword[0] to &codep[0].
 */
 static void wordout(word oword)
   {
   int i;
   union {
        word i;
        char c[WordSize];
        } u;

   CodeCheck(WordSize);
   u.i = oword;

   for (i = 0; i < WordSize; i++)
      codep[i] = u.c[i];

   codep += WordSize;
   pc += WordSize;
   }

/*
 * outblock(a,i) output i bytes starting at address a.
 */
 static void outblock(char *addr, int count)
   {
   CodeCheck(count);
   pc += count;
   while (count--)
      *codep++ = *addr++;
   }

#ifdef DeBugLinker
/*
 * dumpblock(a,i) dump contents of i bytes at address a, used only
 *  in conjunction with -L.
 */
 static void dumpblock(char *addr, int count)
   {
   int i;
   for (i = 0; i < count; i++) {
      if ((i & 7) == 0)
         fprintf(dbgfile,"\n\t");
      fprintf(dbgfile," %03o",(0377 & (unsigned)addr[i]));
      }
   putc('\n',dbgfile);
   }
#endif                                  /* DeBugLinker */

/*
 * flushcode - write buffered code to the output file.
 */
static void flushcode()
   {
   if (codep > codeb)
      if (longwrite(codeb, DiffPtrs(codep,codeb), outfile) < 0)
         quit("cannot write icode file");
   codep = codeb;
   }

/*
 * chkconst - check a constant table index read from a ucode file.
 */
static void chkconst(int k)
   {
   if (k < 0 || k > nconst)
      quit("bad constant index in ucode");
   }

/*
 * clearlab - clear label table to all zeroes.
 */
static void clearlab()
   {
   register int i;

   for (i = 0; i < maxlabels; i++)
      labels[i] = 0;
   }

/*
 * backpatch - fill in all forward references to lab.
 */
 static void backpatch(int lab)
   {
   word p, r;
   char *q;
   char *cp, *cr;
   register int j;

   if (lab < 0)
      quit("bad label in ucode");
   if ((unsigned int)lab >= maxlabels)
      labels  = (word *) trealloc(labels, NULL, &maxlabels, sizeof(word),
         lab - (int)maxlabels + 1, "labels");

   p = labels[lab];
   if (p > 0)
      quit("multiply defined label in ucode");
   while (p < 0) {              /* follow reference chain */
      r = pc - (WordSize - p);  /* compute relative offset */
      q = codep - (pc + p);     /* point to word with address */
      /* the chain must stay within the code generated so far */
      if (q < codeb || q + WordSize > codep)
         quit("bad label reference in ucode");
      cp = (char *) &p;         /* address of integer p       */
      cr = (char *) &r;         /* address of integer r       */
      for (j = 0; j < WordSize; j++) {    /* move bytes from word pointed to */
         *cp++ = *q;                      /* by q to p, and move bytes from */
         *q++ = *cr++;                    /* r to word pointed to by q */
         }                      /* moves integers at arbitrary addresses */
      }
   labels[lab] = pc;
   }

#ifdef DeBugLinker
void idump(char *s)           /* dump code region */
   {
   int *c;

   fprintf(stderr,"\ndump of code region %s:\n",s);
   for (c = (int *)codeb; c < (int *)codep; c++)
       fprintf(stderr,"%ld: %d\n",(long)c, (int)*c);
   fflush(stderr);
   }
#endif                                  /* DeBugLinker */
