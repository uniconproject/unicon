/*
 * Prototypes for run-time functions.
 */

/*
 * Prototypes common to the compiler and interpreter.
 */
void            EVInit          (void);
int             activate        (dptr val, struct b_coexpr *ncp, dptr result);
word            add             (word a,word b,int *over_flowp);
void            addmem  (struct b_set *ps,struct b_selem *pe, union block **pl);
struct astkblk  *alcactiv       (void);
#ifdef MultiProgram
struct b_cset   *alccset_0      (void);
struct b_cset   *alccset_1      (void);
#ifdef UniconUnicode
struct b_cset   *alccset_n_0    (word n);
struct b_cset   *alccset_n_1    (word n);
#endif                                  /* UniconUnicode */
#undef alcfile
struct b_file   *alcfile        (FILE *fd,int status,dptr name);
#define alcfile (curpstate->Alcfile)
struct b_file   *alcfile_1      (FILE *fd,int status,dptr name);
union block     *alchash_0      (int tcode);
union block     *alchash_1      (int tcode);
struct b_slots  *alcsegment_0   (word nslots);
struct b_slots  *alcsegment_1   (word nslots);
#undef alclist_raw
struct b_list   *alclist_raw    (uword size, uword nslots);
#define alclist_raw (curpstate->Alclist_raw)
struct b_list   *alclist_raw_1  (uword size, uword nslots);
struct b_list   *alclist_0      (uword size, uword nslots);
struct b_list   *alclist_1      (uword size, uword nslots);
struct b_lelem  *alclstb_0      (uword nslots,uword first,uword nused);
struct b_lelem  *alclstb_1      (uword nslots,uword first,uword nused);
#undef alcreal
struct b_real   *alcreal        (double val);
#define alcreal (curpstate->Alcreal)
struct b_real   *alcreal_1      (double val);
struct b_selem  *alcselem_0     (dptr mbr,uword hn);
struct b_selem  *alcselem_1     (dptr mbr,uword hn);
#undef alcstr
char            *alcstr (char   *s,word slen);
#define alcstr (curpstate->Alcstr)
char            *alcstr_1       (char   *s,word slen);
struct b_telem  *alctelem_0     (void);
struct b_telem  *alctelem_1     (void);
struct b_tvtbl  *alctvtbl_0     (dptr tbl,dptr ref,uword hashnum);
struct b_tvtbl  *alctvtbl_1     (dptr tbl,dptr ref,uword hashnum);
struct b_tvmonitored  *alctvmonitored   (dptr tv, word ipc_in);
void assign_event_functions(struct progstate *p, struct descrip cs);
int invaluemask(struct progstate *p, int evcode, struct descrip *val);
#ifdef PatternType
struct b_pattern        *alcpattern_0 (word size);
struct b_pattern        *alcpattern_1 (word size);
#if COMPILER
struct b_pelem  *alcpelem_0     (word);
struct b_pelem  *alcpelem_1     (word);
#else                                   /* COMPILER */
struct b_pelem  *alcpelem_0     (word, word *);
struct b_pelem  *alcpelem_1     (word, word *);
#endif                                  /* COMPILER */
#endif                                  /* PatternType */
#else                                   /* MultiProgram */
struct b_cset   *alccset        (void);
#ifdef UniconUnicode
struct b_cset   *alccset_n      (word n);
#endif                                  /* UniconUnicode */
struct b_file   *alcfile        (FILE *fd,int status,dptr name);
union block     *alchash        (int tcode);
struct b_slots  *alcsegment     (word nslots);
struct b_list   *alclist_raw    (uword size, uword nslots);
struct b_list   *alclist        (uword size, uword nslots);
struct b_lelem  *alclstb        (uword nslots,uword first,uword nused);
struct b_real   *alcreal        (double val);
struct b_selem  *alcselem       (dptr mbr,uword hn);
char            *alcstr         (char   *s,word slen);
struct b_telem  *alctelem       (void);
struct b_tvtbl  *alctvtbl       (dptr tbl,dptr ref,uword hashnum);
#ifdef PatternType
struct b_pattern        *alcpattern     (word size);
#if COMPILER
struct b_pelem  *alcpelem(word pattern_code);
#else                                   /* COMPILER */
struct b_pelem  *alcpelem(word pattern_code, word *origin_ipc);
#endif                                  /* COMPILER */
#endif                                  /* PatternType */
#endif                                  /* MultiProgram */
#ifdef Concurrent
struct b_file   *alcfile_shared (FILE *fd,int status,dptr name,word mutexid);
#endif                                  /* Concurrent */
#ifdef Arrays
struct b_list   *alclisthdr     (uword size, union block *bptr);
#endif                                  /* Arrays */

char            *alc_strerror   (int);
void             set_errortext  (int i);
void             set_syserrortext(int ern);
#if HAVE_LIBZ
void             set_gzerrortext(gzFile f);
void             set_gzeoferrortext(gzFile f, word cutoff);
int              gz_getline(dptr fdp, dptr d);
#endif                                  /* HAVE_LIBZ */

struct b_cons   *alccons        (union block *);

int             anycmp          (dptr dp1,dptr dp2);
int             anycmpBase      (dptr dp1,dptr dp2,int sortType);
#ifdef Arrays
int             arraytolist     (struct descrip *arr);
int             array_asgn      (dptr dest, const dptr src);
int             cplist2realarray(dptr dp, dptr dp2, word i, word j,
                                 word how);
#endif                                  /* Arrays */
int             bfunc           (void);
struct b_proc   *bi_strprc      (dptr s, C_integer arity);
#if __clang__ || __GNUC__
/* Stop clang and gcc from warning "control may reach end of non-void function" when calling this function */
void            c_exit          (int i)  __attribute__ ((noreturn,nothrow));
#else
void            c_exit          (int i);
#endif /* __clang__ */
int             c_get           (struct b_list *hp, struct descrip *res);
void            c_put           (struct descrip *l, struct descrip *val);
int             c_traverse      (struct b_list *hp, struct descrip *res, int position);
int             c_inserttable   (union block **pbp, int n, dptr x);
int             c_insertset     (union block **pps, dptr pd);
struct b_record *class_oprec    (char *s, word len);
int             CmdParamToArgv  (char *s, char ***avp, int dequote);
int             cnv_c_dbl       (dptr s, double *d);
int             cnv_c_int       (dptr s, C_integer *d);
int             cnv_c_str       (dptr s, dptr d);
#ifdef MultiProgram
int             cnv_cset_0      (dptr s, dptr d);
int             cnv_cset_1      (dptr s, dptr d);
#else
int             cnv_cset        (dptr s, dptr d);
#endif                                  /* MultiProgram */
int             cnv_ec_int      (dptr s, C_integer *d);
int             cnv_eint        (dptr s, dptr d);
int             cnv_list        (dptr s, dptr d);
#ifdef MultiProgram
#undef cnv_int
int             cnv_int         (dptr s, dptr d);
#define cnv_int (curpstate->Cnvint)
int             cnv_int_1       (dptr s, dptr d);
#undef cnv_real
int             cnv_real        (dptr s, dptr d);
#define cnv_real (curpstate->Cnvreal)
int             cnv_real_1      (dptr s, dptr d);
#undef cnv_str
int             cnv_str (dptr s, dptr d);
#define cnv_str (curpstate->Cnvstr)
int             cnv_str_1       (dptr s, dptr d);
int             cnv_tcset_0     (struct b_cset *cbuf, dptr s, dptr d);
int             cnv_tcset_1     (struct b_cset *cbuf, dptr s, dptr d);
int             cnv_tstr_0      (char *sbuf, dptr s, dptr d);
int             cnv_tstr_1      (char *sbuf, dptr s, dptr d);
#else                                   /* MultiProgram */
int             cnv_int         (dptr s, dptr d);
int             cnv_real        (dptr s, dptr d);
int             cnv_str         (dptr s, dptr d);
int             cnv_tcset       (struct b_cset *cbuf, dptr s, dptr d);
int             cnv_tstr        (char *sbuf, dptr s, dptr d);
#endif                                  /* MultiProgram */
#ifdef PatternType
struct b_pelem * Alternate(struct b_pelem * L,struct b_pelem * R);
struct b_pelem * Arbno_Simple(struct b_pelem *pe);
struct b_pelem *Bracket(struct b_pelem *E,struct b_pelem * P,
                            struct b_pelem * A);
#ifdef MultiProgram
int             cnv_pattern_0(dptr s, dptr p);
int             cnv_pattern_1(dptr s, dptr p);
#else                                   /* MultiProgram */
int             cnv_pattern(dptr s, dptr p);
#endif                                  /* MultiProgram */
struct b_pelem *Concat          (struct b_pelem * L, struct b_pelem *R, int Incr );
struct b_pelem *Copy            (struct b_pelem * P);

union block *pattern_make(int stck_size, struct b_pelem * pnext,
                          int pattern_code, int index, struct descrip param);
union block *pelem_make(struct b_pelem * pnext, int pattern_code,
                        int index, struct descrip param);

dptr            bi_pat          (int what);
int             arg_image       (struct descrip arg, int pcode, int type,
                                   dptr result);
int             construct_image (dptr left, dptr s, dptr r, dptr result);

struct b_pattern * breakx_make(struct b_pelem * B);
int pattern_image(union block *pe, int prev_index, dptr result,
                  int peCount, int pe_index, int stop_index);
#endif                                  /* PatternType */
int             co_chng         (struct b_coexpr *ncp, struct descrip *valloc,
                                   struct descrip *rsltloc,
                                   int swtch_typ, int first);
void            co_init         (struct b_coexpr *sblkp);
void            coacttrace      (struct b_coexpr *ccp,struct b_coexpr *ncp);
void            cofailtrace     (struct b_coexpr *ccp,struct b_coexpr *ncp);
void            corettrace      (struct b_coexpr *ccp,struct b_coexpr *ncp);
int             coswitch        (word *old, word *new, int first);
int             cphash          (dptr dp1, dptr dp2, word n, int tcode);
#ifdef MultiProgram
int             cplist_0        (dptr dp1,dptr dp2,word i,word j);
int             cplist_1        (dptr dp1,dptr dp2,word i,word j);
#ifdef Arrays
int             cprealarray_0   (dptr dp1,dptr dp2,word i,word j);
int             cpintarray_0    (dptr dp1,dptr dp2,word i,word j);
int             cprealarray_1   (dptr dp1,dptr dp2,word i,word j);
int             cpintarray_1    (dptr dp1,dptr dp2,word i,word j);
struct descrip listtoarray(dptr l);
#endif                                  /* Arrays */
int             cpset_0         (dptr dp1,dptr dp2,word size);
int             cpset_1         (dptr dp1,dptr dp2,word size);
int             cptable_0       (dptr dp1,dptr dp2,word size);
int             cptable_1       (dptr dp1,dptr dp2,word size);
void            EVStrAlc_0      (word n);
void            EVStrAlc_1      (word n);
#else                                   /* MultiProgram */
int             cplist          (dptr dp1,dptr dp2,word i,word j);
int             cpset           (dptr dp1,dptr dp2,word size);
int             cptable         (dptr dp1,dptr dp2,word size);
#ifdef Arrays
int             cprealarray     (dptr dp1,dptr dp2,word i,word j);
int             cpintarray      (dptr dp1,dptr dp2,word i,word j);
struct descrip listtoarray(dptr l);
#endif                                  /* Arrays */
#endif                                  /* MultiProgram */
void            cpslots         (dptr dp1,dptr slotptr,word i, word j);
int             csetcmp         (unsigned int *cs1,unsigned int *cs2);
int             cssize          (dptr dp);
#ifdef UniconUnicode
int             cs_cmp          (struct b_cset *b1, struct b_cset *b2);
int             cs_compl        (dptr x, dptr d);
int             cs_equal        (struct b_cset *b1, struct b_cset *b2);
int             cs_from_str     (dptr s, struct b_cset *cbuf, dptr d);
int             cs_hi_member    (struct b_cset *b, unsigned int cp);
int             cs_nth          (struct b_cset *b, word k, unsigned int *cp);
int             cs_setop        (dptr x, dptr y, int op, dptr d);
int             cs_test_wide    (const unsigned char *p, int w,
                                 struct b_cset *b);
int             cs_tostr        (dptr c, char *sbuf, dptr d);
int             cs_bytes        (dptr c, dptr d);
int             cs_unicode      (dptr c, dptr d);
#endif                                  /* UniconUnicode */
word            cvpos           (word pos, word len);
void            datainit        (void);
#ifdef MultiProgram
void            deallocate_0    (union block *bp);
void            deallocate_1    (union block *bp);
#else                                   /* MultiProgram */
void            deallocate      (union block *bp);
#endif                                  /* MultiProgram */
int             def_c_dbl       (dptr s, double df, double * d);
int             def_c_int       (dptr s, C_integer df, C_integer * d);
int             def_c_str       (dptr s, char * df, dptr d);
int             def_cset        (dptr s, struct b_cset * df, dptr d);
int             def_ec_int      (dptr s, C_integer df, C_integer * d);
int             def_eint        (dptr s, C_integer df, dptr d);
int             def_int         (dptr s, C_integer df, dptr d);
int             def_real        (dptr s, double df, dptr d);
int             def_str         (dptr s, dptr df, dptr d);
int             def_tcset (struct b_cset *cbuf,dptr s,struct b_cset *df,dptr d);
int             def_tstr        (char *sbuf, dptr s, dptr df, dptr d);
word            div3            (word a,word b, int *over_flowp);
int             doasgn          (dptr dp1,dptr dp2);
int             doimage         (int c,int q);
int             dp_pnmcmp       (struct pstrnm *pne,dptr dp);
void            drunerr         (int n, double v);
void            dumpact         (struct b_coexpr *ce);
struct b_proc * dynrecord       (dptr s, dptr fields, int n);
void            env_int (char *name,word *variable,int non_neg, uword limit);
int             equiv           (dptr dp1,dptr dp2);
int             err             (void);
void            err_msg         (int n, dptr v);
#if COMPILER
void            err_op          (int n, dptr v, char *opname, int opkind,
                                 int nargs, dptr args);
void            optrace         (FILE *f, char *opname, int opkind,
                                 int nargs, dptr args);
#endif                                  /* COMPILER */
void            error           (char *s1, char *s2);
#if __clang__ || __GNUC__
/* Stop clang and gcc from warning "control may reach end of non-void function" when calling this function */
void            fatalerr        (int n,dptr v) __attribute__ ((noreturn,nothrow));
#else
void            fatalerr        (int n,dptr v);
#endif /* __clang__ || __GNUC__ */
int             findcol         (word *ipc_in);
char            *findfile       (word *ipc_in);
#ifdef MultiProgram
char            *findfile_p     (word *ipc_in, struct progstate *);
#endif                                  /* MultiProgram */
int             findipc         (int line);
word            * findoldipc    (struct b_coexpr *ce, int level);
int             findline        (word *ipc_in);
#ifdef MultiProgram
int             findline_p      (word *ipc_in, struct progstate *);
#endif                                  /* MultiProgram */
int             findloc         (word *ipc_in);
int             findsyntax      (word *ipc_in);
int             fldlookup       (struct b_record *rec, const char * const fld);
#if COMPILER
int             view_fldlookup  (struct b_record **rp, const char * const fld);
int             view_self       (dptr dp);
#endif                                  /* COMPILER */
void            fpetrap         (void);

int             getenv_r        (const char *name, char *buf, size_t len);
int             getvar          (char *s,dptr vp);

int             getkeyword      (char *s, dptr vp);

int             get_CCompiler   (char *s);
int             get_num_cpu_cores();
uword           hash            (dptr dp);
union block     **hchain        (union block *pb,uword hn);
union block     *hgfirst        (union block *bp, struct hgstate *state);
union block     *hgnext         (union block*b,struct hgstate*s,union block *e);
int             hitsyntax       (word *ipc_in);
union block     *hmake          (int tcode,word nslots,word nelem);
void            icon_init       (char *name, int *argcp, char *argv[]);
void            iconhost        (char *hostname);
int             idelay          (int n);
#ifdef MultiProgram
#ifdef TSTATARG
int             interp_0        (int fsig,dptr cargp, struct threadstate *curtstate);
int             interp_1        (int fsig,dptr cargp, struct threadstate *curtstate);
#else                                    /* TSTATARG */
int             interp_0        (int fsig,dptr cargp);
int             interp_1        (int fsig,dptr cargp);
#endif                                   /* TSTATARG */
#else                                   /* MultiProgram */
int             interp          (int fsig,dptr cargp);
#endif                                  /* MultiProgram */
#ifdef PatternType
#ifdef MultiProgram
int             internal_match_0(char * pat_sub, int Length, int Pat_S,
                                 struct descrip op, struct b_pelem * pattern,
                                 int *Start, int *Stop, int initial_cursor,
                                 int Anchored_Mode);
int             internal_match_1(char * pat_sub, int Length, int Pat_S,
                                 struct descrip op, struct b_pelem * pattern,
                                 int *Start, int *Stop, int initial_cursor,
                                 int Anchored_Mode);
#else                                   /* MultiProgram */
int             internal_match  (char * pat_sub, int Length, int Pat_S,
                                 struct descrip op, struct b_pelem * pattern,
                                 int *Start, int *Stop, int initial_cursor,
                                 int Anchored_Mode);
#endif                                  /* MultiProgram */
#endif                                  /* PatternType */
void            inttrap         (void);
void            irunerr         (int n, C_integer v);
int             iselect         (int fd, int t);
int             is_in_a_block_region(char *block);
int             Kascii          (dptr cargp);
int             Kcset           (dptr cargp);
int             Kdigits         (dptr cargp);
int             Klcase          (dptr cargp);
int             Kletters        (dptr cargp);
int             Kucase          (dptr cargp);
int             lexcmp          (dptr dp1,dptr dp2);
word            longread        (char *s,int width, word len,FILE *fname);
#if HAVE_LIBZ
word            gzlongread      (char *s,int width, word len,FILE *fd);
#endif                                  /* HAVE_LIBZ */
#ifdef FAttrib
#if UNIX
char *  make_mode               (mode_t st_mode);
#endif                                  /* UNIX */
#if MSDOS
char *  make_mode               (unsigned short st_mode);
#ifndef NTGCC
int     strcasecmp              (char *s1, char *s2);
int     strncasecmp             (char *s1, char *s2, int n);
#endif                                  /* NTGCC */
#endif                                  /* MSDOS */
#endif                                  /* FAttrib */
union block     **memb          (union block *pb,dptr x,uword hn, int *res);
void            mksubs          (dptr var,dptr val,word i,word j, dptr result);
word            mod3            (word a,word b, int *over_flowp);
word            mul             (word a,word b, int *over_flowp);
word            neg             (word a, int *over_flowp);
void            new_context     (int fsig, dptr cargp); /* w/o CoExpr: a stub*/
int             numcmp          (dptr dp1,dptr dp2,dptr dp3);
void            openlog         (char *p);
void            outimage        (FILE *f,dptr dp,int noimage);
#ifdef PatternType

union block     *pattern_make_pelem     (int stck_size, struct b_pelem * pe);
#endif                                  /* PatternType */
struct b_coexpr *popact         (struct b_coexpr *ce);
unsigned long long memorysize(int);
unsigned long long physicalmemorysize();
word            prescan         (dptr d);
int             pstrnmcmp       (struct pstrnm *a,struct pstrnm *b);
#ifdef PseudoPty
void ptclose(struct ptstruct *ptStruct);
struct ptstruct *ptopen(char *command);
int ptgetstrt(char *buffer, const int bufsiz, struct ptstruct *ptStruct,
              unsigned long waittime, int longread);
int ptgetstr(char *buffer, const int bufsiz, struct ptstruct *ptStruct,
             struct timeval *timeout);
int ptlongread(char *buffer, const int nelem, struct ptstruct *ptStruct);
int ptputstr(struct ptstruct *ptStruct, char *buffer, int bufsize);
int pt_write(struct ptstruct *ptStruct, char *buffer, word n);
int ptflush(struct ptstruct *ptStruct);
#ifdef MSWindows
struct b_list *findactivepty(struct b_list *lps);
#endif                                  /* MSWindows */

/*
 * System pty prototypes missing from standard includes due to XOPEN_SOURCE
 * issues, resulting in compiler warnings, at least on Linux. Of course,
 * just providing our own prototypes for library functions may cause problems
 * on other platforms; we may need to fix this or put it under an ifdef.
 */
int grantpt(int);
int unlockpt(int);
int posix_openpt(int);
int ptsname_r(int, char *, size_t);
#endif                                  /* PseudoPty */
int             pushact         (struct b_coexpr *ce, struct b_coexpr *actvtr);
int             putstr          (FILE *f,dptr d);
char            *qsearch        (char *key, char *base, int nel, int width,
                                   int (*cmp)());
int             qtos            (dptr dp,char *sbuf);
int              radix          (int sign, register int r, register char *s,
                                 register char *end_s, union numeric *result);
#ifdef PatternType
struct b_pelem  *ResolvePattern (struct b_pattern *pat);
#endif                                  /* PatternType */
#ifdef MultiProgram
char            *reserve_0      (int region, word nbytes);
char            *reserve_1      (int region, word nbytes);
#else                                   /* MultiProgram */
char            *reserve        (int region, word nbytes);
#endif                                  /* MultiProgram */
void            retderef                (dptr valp, word *low, word *high);
#if !NT
void rusage2rec(struct rusage *usg, struct descrip *dp, struct b_record **rp);
#endif                                  /* NT */
#if UNIX
#define SegvAltStackSize (128 * 1024)   /* segvtrap() signal stack size */
void            segvtrap        (int sig, siginfo_t *si, void *uc);
#if COMPILER
void            fpath_add       (char *dir);
void            refpath_set     (char *dir);
#endif                                  /* COMPILER */
void            segv_thread_init(char *altstack, int ismain);
int             cstack_peril    (char *mark);
/*
 * interp() need not call cstack_peril() for a C stack address in
 * [cstack_safe_lo, cstack_safe_hi).  Haiku has no __thread variables
 * (see cstack_here() in init.r): there both stay NULL, so it always
 * does.
 */
#ifdef __HAIKU__
extern char *cstack_safe_lo, *cstack_safe_hi;
#else                                   /* __HAIKU__ */
extern __thread char *cstack_safe_lo, *cstack_safe_hi;
#endif                                  /* __HAIKU__ */
#else                                   /* UNIX */
void            segvtrap        (void);
#endif                                  /* UNIX */
void            stkdump         (int);
word            sub             (word a,word b, int *over_flowp);
#if __clang__ || __GNUC__
/* Stop clang and gcc from warning "control may reach end of non-void function" when calling this function */
void            syserr          (char *s) __attribute__ ((noreturn,nothrow));
#else
void            syserr          (char *s);
#endif /* __clang__ || __GNUC__ */
struct b_coexpr *topact         (struct b_coexpr *ce);
void            xmfree          (void);
void            init_main_frame (void);
#ifdef UniconLibrary
/*
 * The run-time system built as libunicon, called by a host program
 *  (src/libunicon).
 */
extern int      embed_signals;
extern int      embed_fatal;
extern int      embed_past_header;
int             embed_error     (FILE *log, int stopped);
int             embed_in_call   (void);
int             embed_fatalerr  (void);
int             embed_noconv    (void);
void            embed_trap      (int sig, int on);
void            *embed_callmem  (size_t n);
void            embed_callfree  (void *p);
int             init_mark       (void);
void            init_abandon    (struct threadstate *owner, int mark);
void            trap_abandon    (int sig);
int             embed_quiet     (void);
int             embed_startup_error(char *s1, char *s2);
void            embed_exit      (int status);
void            embed_each_value(void (*f)(dptr));
#endif                                  /* UniconLibrary */
#ifdef NativeObjects
void            init_class_methods(void);
#endif                                  /* NativeObjects */
#ifdef MultiProgram
   void resolve                 (struct progstate *pstate);
   void lacks_note              (FILE *f, int n);
   struct progstate *findicode  (word *opnd);
   void         newprogram      (struct progstate *pstate);
   struct b_coexpr *loadicode   (char *name, C_integer bs, C_integer ss,
                                 C_integer stk);
   void actparent (int eventcode);
   void mmrefresh               (void);
   int mt_activate   (dptr tvalp, dptr rslt, struct b_coexpr *ncp);
   struct progstate *findprogramforblock(union block *p);
   void EVVariable(dptr dx, int eventcode);
#else                                   /* MultiProgram */
   void resolve                 (void);
   void lacks_note              (FILE *f, int n);
#endif                                  /* MultiProgram */

#ifdef ExternalFunctions
   dptr extcall                 (dptr x, int nargs, int *signal);
#endif                                  /* ExternalFunctions */

#ifdef LargeInts
#ifdef MultiProgram
   struct b_bignum *alcbignum_0 (word n);
   struct b_bignum *alcbignum_1 (word n);
#else                                   /* MultiProgram */
   struct b_bignum *alcbignum   (word n);
#endif                                  /* MultiProgram */
   word         bigradix        (int sign, int r, char *s, char *x,
                                                   union numeric *result);
int             bigtoreal       (dptr da, double *result);
   int          realtobig       (dptr da, dptr dx);
   int          bigtos          (dptr da, dptr dx);
   void         bigprint        (FILE *f, dptr da);
   int          cpbignum        (dptr da, dptr db);
   int          bigadd          (dptr da, dptr db, dptr dx);
   int          big_int_op      (int op, C_integer x, C_integer y, dptr r);
   int          bigsub          (dptr da, dptr db, dptr dx);
   int          bigmul          (dptr da, dptr db, dptr dx);
   int          bigdiv          (dptr da, dptr db, dptr dx);
   int          bigmod          (dptr da, dptr db, dptr dx);
   int          bigneg          (dptr da, dptr dx);
   int          bigpow          (dptr da, dptr db, dptr dx);
   int          bigpowri        (double a, dptr db, dptr drslt);
   int          bigand          (dptr da, dptr db, dptr dx);
   int          bigor           (dptr da, dptr db, dptr dx);
   int          bigxor          (dptr da, dptr db, dptr dx);
   int          bigshift        (dptr da, dptr db, dptr dx);
   word         bigcmp          (dptr da, dptr db);
   int          bigrand         (dptr da, dptr dx);
#endif                                  /* LargeInts */

   int dup2(int h1, int h2);

void checkpollevent();
void detectRedirection();

int checkOpenConsole( FILE *w, char *s );

#ifdef MSWindows
   #ifdef FAttrib
      #if MSDOS
         char *make_mode(unsigned short st_mode);
         #ifndef NTGCC
         int strcasecmp(char *s1, char *s2);
         int strncasecmp(char *s1, char *s2, int n);
         #endif                         /* NTGCC */
      #endif                            /* MSDOS */
   #endif                               /* FAttrib */
#endif                                  /* MSWindows */

#if defined(Graphics) || defined(PosixFns)
   struct b_list *findactivewindow(struct b_list *);
   char *si_i2s         (siptr sip, int i);
   int  si_s2i          (siptr sip, char *s);
#endif                                  /* Graphics || PosixFns */

#ifdef Graphics
   /*
    * portable graphics routines in rwindow.r and rwinrsc.r
    */
   wcp  alc_context     (wbp w);
   wbp  alc_wbinding    (void);
   void winrsc_lock     (void);
   void winrsc_unlock   (void);
   wsp  alc_winstate    (void);
   int  atobool         (char *s);
   void c_push          (dptr l,dptr val);  /* in fstruct.r */
   int  docircles       (wbp w, int argc, dptr argv, int fill);
   void drawCurve       (wbp w, XPoint *p, int n);
   char *evquesub       (wbp w, int i);
   void genCurve        (wbp w, XPoint *p, int n, void (*h)());
   void genCurve(wbp w, XPoint *p, int n, void (*helper)        (wbp, XPoint [], int));
   void curveLister     (wbp w, XPoint *thepoints, int n);
   wsp  getactivewindow (void);
   int  getpattern      (wbp w, char *answer);
   char *getselection   (wbp w, int clip, long *n);
   void gotorc          (wbp w,int r,int c);
   void gotoxy          (wbp w, int x, int y);
   void palfree         (void);
   struct palentry *palsetup(int p);
   int  palnum          (dptr d);
   int  parsecolor      (wbp w, char *s, long *r, long *g, long *b, long *a);
   int  parsefont       (char *s, char *fam, int *sty, int *sz, int *tp);
   int  parsegeometry   (char *buf, SHORT *x, SHORT *y, SHORT *w, SHORT *h);
   int  parsepattern    (char *s, int len, int *w, int *nbits, C_integer *bits);
   void qevent          (wsp ws, dptr e, int x, int y, uword t, long f);
   void qtouch          (wsp ws, dptr e, struct touchinfo *ti, uword t,
                         long f);
   int  touch_event     (wsp ws, struct touchinfo *ti, int what, uword t,
                         long f, unsigned long now);
   int  touch_due       (wsp ws, unsigned long now);
   void touch_act       (wsp ws, unsigned long now);
   void touch_lost      (wsp ws, int finger);
   void touch_pinch     (wsp ws, struct touchinfo *ti, uword t, long f);
   void touch_free      (wsp ws);
   int  touch_list      (wbp w, dptr d);
   int  key_canonical   (dptr k);
   void key_name        (int c, dptr d);
   int  keys_down       (wbp w, int *codes, int max);
   int  touch_last      (struct touchinfo *ti, dptr made, dptr d);
   double touch_ppmm    (wsp ws);
   int  evq_get         (wsp ws, dptr d, struct touchinfo *ti);
   void evq_put         (wsp ws, dptr d, int n);
#ifdef Graphics3D
   void evq_picking     (wsp ws, int on);
#endif                                  /* Graphics3D */
   int  release_window  (dptr d);

   int readBMP          (char *filename, int p, struct imgdata *imd);
   int readGIF          (char *fname, int p, struct imgdata *d);

   int readImage        (char *filename, int p, struct imgdata *imd);
   void linearpal       (wbp w, struct palentry *e);
   int imgtorgb         (wbp w, int *x, int *y, struct imgdata *imd);
   int coerceimg        (wbp w, struct imgdata *imd, int p);
   int writeImage       (wbp w, char *filename, int x, int y, int width, int height);
   int  rectargs        (wbp w, int argc, dptr argv, int i,
                           word *px, word *py, word *pw, word *ph);
   char *rgbkey         (int p, double r, double g, double b);

   int  setrgbmode      (wbp w, char *s);
   int  setselection    (wbp w, dptr val, int clip);
   int  setsize         (wbp w, char *s);
   char *latin1_utf8    (const char *s, long len, long *n);
   char *to_latin1      (const char *s, long len, long *n);
   char *to_utf8        (const char *s, long len, long *n);
   int  udraw_ascii     (const char *s, int n);
   int  ulcmp           (pointer p1, pointer p2);
   int  wattrib         (wbp w, char *s, long len, dptr answer, char *abuf,
                          int abuflen);
   void wattrib_drop    (char *s, long len, dptr d, char *buf);
   int  wgetche         (wbp w, dptr res);
   int  wgetchne        (wbp w, dptr res);
   int  wgetevent       (wbp w, dptr res, int t);
   int  wgetstrg        (char *s, long maxlen, FILE *f);
   void wgoto           (wbp w, int row, int col);
   int  wlongread       (char *s, int elsize, int nelem, FILE *f);
   void wputstr         (wbp w, char *s, int len);
   int  writeGIF        (wbp w, char *filename,
                          int x, int y, int width, int height);
   int  writeBMP        (wbp w, char *filename,
                          int x, int y, int width, int height);
   int  xyrowcol        (dptr dx);
   void set_lasteventwin(dptr d);
   void bind_window     (wbp w, wsp ws);
   void bind_context    (wbp w, wcp wc);

   /*
    * graphics implementation routines supplied for each platform
    * (excluding those defined as macros for X-windows)
    */
   int  SetPattern      (wbp w, char *name, int len);
   int  SetPatternBits  (wbp w, int width, C_integer *bits, int nbits);
   int  allowresize     (wbp w, int on);
   int  setfullscreen   (wbp w, int on);
   int  blimage         (wbp w, int x, int y, int wd, int h,
                          int ch, unsigned char *s, word len);
   char child_window_stuff(wbp w, wbp wp, int child_window);
   char child_window_generic(wbp w, wbp wp, int child_window);
   wcp  clone_context   (wbp w);
   int  copyArea        (wbp w,wbp w2,int x,int y,int wd,int h,int x2,int y2);
   int  do_config       (wbp w, int status);
   int  dumpimage       (wbp w, char *filename, unsigned int x, unsigned int y,
                           unsigned int width, unsigned int height);
   void eraseArea       (wbp w, int x, int y, int width, int height);
   void fillrectangles  (wbp w, XRectangle *recs, int nrecs);
   void free_binding    (wbp w);
   void hold_binding    (wbp w);
   void free_context    (wcp wc);
   void free_mutable    (wbp w, int mute_index);
   int  free_window     (wsp ws);
   void freecolor       (wbp w, char *s);
   int  get_mutable_name (wbp w, int mute_index, char *buf, int n);
   void getbg           (wbp w, char *answer);
   void getcanvas       (wbp w, char *s);
   int  getdefault      (wbp w, char *prog, char *opt, char *answer);
   void getdisplay      (wbp w, char *answer);
   void getdrawop       (wbp w, char *answer);
   void getfg           (wbp w, char *answer);
   void getfntnam       (wbp w, char *answer, int n);
   void geticonic       (wbp w, char *answer);
   int  geticonpos      (wbp w, char *s);
   int  getimstr        (wbp w, int x, int y, int width, int hgt,
                          struct palentry ptbl[DMAXCOLORS], unsigned char *data);
   int  getimstr24      (wbp w, int xx, int yy, int width, int hgt,
                          unsigned char *d);
   void getlinestyle    (wbp w, char *answer);
   int  getpixel_init   (wbp w, struct imgmem *imem);
   int  getpixel_term   (wbp w, struct imgmem *imem);
   int  getpixel        (wbp w,int x,int y,long *rv,char *s,struct imgmem *im);
   void getpointername  (wbp w, char *answer);
   int  getpos          (wbp w);
   int  getvisual       (wbp w, char *answer);
   char *color_name     (char *s, long r, long g, long b, char *buf, size_t n);
   int  isetbg          (wbp w, int bg);
   int  isetfg          (wbp w, int fg);
   void linkfiletowindow(wbp w, struct b_file *fl);
   int  lowerWindow     (wbp w);
   int  mutable_color   (wbp w, dptr argv, int ac, int *retval);
   char my_wmap         (wbp w);
   int  nativecolor     (wbp w, char *s, long *r, long *g, long *b);

   /* Exclude those functions defined as macros */
   int pollevent        (void);
#ifndef MSWindows
      void wflush       (wbp w);
#endif

   int  query_keys      (wbp w, int *codes, int max);
   int  query_pointer   (wbp w, XPoint *pp);
   int  query_rootpointer (XPoint *pp);
   int  raiseWindow     (wbp w);
   int  readimage       (wbp w, char *filename, int x, int y, int *status);
   int  rebind          (wbp w, wbp w2);
   int  set_mutable     (wbp w, int i, char *s);
   int  set_mutable_name (wbp w, int mute_index, char *s);
   int  setbg           (wbp w, char *s);
   int  setcanvas       (wbp w, char *s);
   void setclip         (wbp w);
   int  setcursor       (wbp w, int on);
   int  setdisplay      (wbp w, char *s);
   int  setdrawop       (wbp w, char *val);
   int  setfg           (wbp w, char *s);
   int  setfillstyle    (wbp w, char *s);
   int  setfont         (wbp w, char **s);
   int  setgamma        (wbp w, double gamma);
   int  setgeometry     (wbp w, char *geo);
   int  setheight       (wbp w, SHORT new_height);
   int  seticonicstate  (wbp w, char *s);
   int  seticonlabel    (wbp w, char *val);
   int  seticonpos      (wbp w, char *s);
   int  setimage        (wbp w, char *val);
   int  setinputmask    (wbp w, char *val);
   int  setleading      (wbp w, int i);
   int  setlinestyle    (wbp w, char *s);
   int  setlinewidth    (wbp w, LONG linewid);
   int  setpointer      (wbp w, char *val);
   int  setwidth        (wbp w, SHORT new_width);
   int  setwindowlabel  (wbp w, char *val);
   int  strimage        (wbp w, int x, int y, int width, int height,
                           struct palentry *e, unsigned char *s,
                           word len, int on_icon);
   void toggle_fgbg     (wbp w);
   int  walert          (wbp w, int volume);
   void warpPointer     (wbp w, int x, int y);
   int  wclose          (wbp w);
#ifndef MSWindows
   void wflush          (wbp w);
#endif
   int  wgetq           (wbp w, dptr res, int t,
                         struct touchinfo *ti);
   void charkey         (int c, dptr d);
   FILE *wopen          (char *nm, struct b_list *hp, dptr attr, int n, int *e, int is_3d);
#ifdef Graphics3D
   FILE *wopengl        (char *nm, struct b_list *hp, dptr attr, int n,int *e);
#endif                                  /* Graphics3D */

   int  wputc           (int ci, wbp w);
#if HAVE_LIBPNG
   int writePNG(wbp w, char *filename, int x, int y, int width, int height);
#endif                                  /* HAVE_LIBJPEG */
#if HAVE_LIBJPEG
   int writeJPEG(wbp w, char *filename, int x, int y, int width, int height);
#endif                                  /* HAVE_LIBJPEG */
   void wsync           (wbp w);
   void xdis            (wbp w, char *s, int n);

   #ifdef ConsoleWindow
      FILE* OpenConsole         (void);
      int   Consolefprintf      (FILE *file, const char *format, ...);
      int   Consoleputc         (int c, FILE *file);
      int   Consolefflush       (FILE *file);
   #endif                               /* ConsoleWindow */

   #ifdef XWindows
      /*
       * Implementation routines specific to X-Windows
       */
      void      unsetclip               (wbp w);
      void      moveWindow              (wbp w, int x, int y);
      int       moveResizeWindow        (wbp w, int x, int y, int wd, int h);
      int       resetfg                 (wbp w);
      int       setfgrgb                (wbp w, int r, int g, int b);
      int       setbgrgb                (wbp w, int r, int g, int b);

      XColor    xcolor                  (wbp w, LinearColor clr);
      LinearColor lcolor                (wbp w, XColor color);
      int       pixmap_open             (wbp w, dptr attribs, int argc);
      int       pixmap_init             (wbp w);
      int       remap                   (wbp w, int x, int y);
      int       seticonimage            (wbp w, dptr dp);
      void      makeIcon                (wbp w, int x, int y);
      int       translate_key_event     (XKeyEvent *k1, char *s, KeySym *k2);
      int       keysym_char     (KeySym k);
      int       xkeys_down      (Display *d, Window w, int *codes, int max);
      int       handle_misc             (wdp display, wbp w);
      int       wait_destroyed          (wsp ws);
      wdp       alc_display             (char *s);
      void      free_display            (wdp wd);
      wdp       next_display            (wdp wd);
      int       xdpi                    (wbp w);
      wfp       alc_font                (wbp w, char **s);
      wfp       tryfont                 (wbp w, char *s, int use_xft);
      int       alc_rgb                 (wbp w, char *s, unsigned int r,
                                           unsigned int g, unsigned int b,
                                           int is_iconcolor);
      int       alc_rgb2                (wbp w, char *s, unsigned int r,
                                           unsigned int g, unsigned int b);
      unsigned long truecolor_pixel     (wbp w, unsigned long r,
                                           unsigned long g, unsigned long b);
      int       alc_centry              (wdp wd);
      int       buckinsert              (wdp wd, wclrp wc);
      int       buckdelete              (wdp wd, wclrp wc);
      void      free_oldpix             (wsp ws);
      int       ensure_wcolor           (int *numColors, int *sizColors,
                                           int **theColors, int limit);
      int       alc_color               (wbp w, char *s);
      void      xcolors_lock            (void);
      void      xcolors_unlock          (void);
      void      copy_colors             (wbp w1, wbp w2);
      void      free_xcolor             (wbp w, unsigned long c);
      void      free_xcolors            (wbp w, int extent);
      void      free_ws_xcolors         (wsp ws, wcp wc, int extent);
      int       go_virtual              (wbp w);
      int       resizePixmap            (wbp w, int width, int height);
      void      wflushall               (void);
      void      postcursor              (wbp);
      void      scrubcursor             (wbp);
      int       utf8width               (wbp w, char *s, int n);
      void      utf8core                (wbp w, int x, int y, char *s, int n);
#ifdef HAVE_LIBXFT
      void      utf8xft                 (wbp w, XftColor *c, int x, int y,
                                         char *s, int n);
      int       latin1width             (wbp w, char *s, int n);
      void      xft_init                (void);
      int       setaa                   (wbp w, char *val);
      void      drawstrng               (wbp w, int x, int y, char *str, int slen);
      int       textwidth               (wbp w, char *s, int n);
      void      ensure_xftdraw          (wbp w);
      char     *convert_spec            (char *s);
      void      xft_fit_fixed           (Display *dpy, int scr);
      XftFont  *xft_open                (Display *dpy, int scr, char *name);
      void      xft_trim_cell           (Display *dpy, XftFont *f, char *name,
                                         int *asc, int *desc, int *lift);
      int       xft_maxwidth            (Display *dpy, XftFont *f, int core);
      int       xft_core                (char *name);
#endif                                  /* HAVE_LIBXFT */

   #endif                               /* XWindows */

   #ifdef SDLGraphics
      /*
       * Implementation routines specific to the SDL backend
       */
      struct ucgc *sdl_gc       (wbp w);
      int       sdl_displaysize (int which);
      int       sdl_dpi         (wbp w);
      void      sdl_safearea    (wbp w, int *x, int *y, int *wd, int *ht);
      int       sdl_delay       (int n);
      wdp       alc_display     (char *s);
      void      free_display    (wdp wd);
      void      unsetclip       (wbp w);
      int       resizePixmap    (wbp w, int width, int height);
      int       moveResizeWindow(wbp w, int x, int y, int wd, int h);
      int       seticonimage    (wbp w, dptr dp);
      void      wflushall       (void);
      void      sdl_wflush      (wbp w);
      void      sdl_wsync       (wbp w);
      struct ucanvas *sdl_pix   (wsp ws);
      void      drawarcs        (wbp w, XArc *arcs, int narcs);
      void      drawlines       (wbp w, XPoint *points, int npoints);
      void      drawpoints      (wbp w, XPoint *points, int npoints);
      void      drawrectangles  (wbp w, XRectangle *recs, int nrecs);
      void      drawsegments    (wbp w, XSegment *segs, int nsegs);
      void      drawstrng       (wbp w, int x, int y, char *s, int slen);
      void      fillarcs        (wbp w, XArc *arcs, int narcs);
      void      fillpolygon     (wbp w, XPoint *pts, int npts);
      #ifdef Graphics3D
         void   sdl_gl_swap     (wbp w);
      #endif                            /* Graphics3D */
   #endif                               /* SDLGraphics */

   int setglXVisual(wdp wd);
   char *displayattr(dptr attr, int n, char *buf, size_t size);
   #if defined(Graphics3D) && HAVE_LIBGL && defined(XWindows)
      GLXContext newglxcontext(wdp wd);
      void freepbuffer(wsp ws);
   #endif                               /* Graphics3D && HAVE_LIBGL */

   #ifdef Graphics3D
      int init_3dcanvas(wbp  w);
      int setlook(wbp w, struct b_record *rp);
      int setfog(wbp w, struct b_record *rp);
      int fillsettings(struct b_record *rp, int effect);
      void resetlooks(wbp w);
      int drawparticles(wbp w, struct b_record *rp);
      int drawmodel(wbp w, struct b_record *rp);
      int modelanimation(char *file, int i, char **name, double *length);
      int bonepoint(dptr model, dptr name, double *p);
      int modelbone(char *file, int i, char **name);
      int modelbounds(char *file, double *b);
      int modelmat(char *file, int i, char **name);
      int modelplace(dptr model, dptr name, double *place);
      int modelrate(char *file, double *rate);
      int applyeffect(wbp w, struct b_record *rp);
      int drawskybox(wbp w, struct b_record *rp);
      int setskybox(wbp w, struct b_record *rp);
      int applyshadows(wbp w, struct b_record *rp);
      int add_3dfont(char *fname, int fsize, char ftype);
      int drawpoly(wbp w, double* v, int num, int type, int dim);
      int drawstrng3d(wbp w, double x, double y, double z, char *s);
      int fileimage(wbp w, char* filename);
      int getlight(wbp w, int light, char* buf, int size);
      int getmaterials(wbp w, char* buf);
      void gldisplaypal(wbp w, struct palentry *e);
      void getmeshmode(wbp w, char *answer);
      char *gettexcoords(wbp w);
      void gettexmode(wbp w, char *abuf, dptr answer);
      int gettexture(wbp w, dptr dp);
      int imagestr(wbp w, char* str);
      int init_3dcontext(wbp w);
      void dlist_put(wbp w, dptr f);
      void dlist_section(wbp w, word n);
      void reset_3dattrs(wbp w);
#ifdef HAVE_LIBGL
      int init_texnames(wcp wc);
#endif
      void makecurrent(wbp w);
      void u3d_handoff(void **baton);
      void u3d_takeover(void **baton);
      int make_enough_texture_space(wdp wc);
      int pushmatrix_rd(wbp w, dptr f);
      int redraw3D(wbp w);
      void gl_view_extent(wbp w, int width, int height, double *r, double *t);
      int release_3d_resources(wbp w);
#if (defined(XWindows) || defined(MSWindows)) && HAVE_LIBGL
      void free_3d_context(wsp ws);
#endif
      int rotate(wbp w, dptr argv, int i, dptr f);
      int scale(wbp w, dptr argv, int i, dptr f);
      int section_length(wbp w);
      int setdim(wbp w, char* s);
      int seteye(wbp w, char *s);
      int seteyedir(wbp w, char *s);
      int seteyepos(wbp w, char *s);
      int seteyeup(wbp w, char *s);
      int setfov(wbp w, char* s);
      int setresolution(wbp w, char* s);
      int setlight(wbp w, char* s, int light);
      int setcolors(wbp w, dptr args, int nargs, dptr f);
      int setlinewidth3D(wbp w, LONG linewid);
      int setmaterials(wbp w, char* s);
      int setmatrixmode(char *s);
      int setmeshmode(wbp w, char* s);
      int setnormode(wbp w, char* s);
      int setrings(wbp w, char *s);
      int setselectionmode(wbp w, char* s);
      int setlayer(wbp w, C_integer n);
      int setoverlay(wbp w, char *s);
      int istexture(dptr d);
      int texbinding(dptr d, wbp *wp, int *hp);
      int checksection(wbp w, dptr sec);
      long u3d_findsection(wbp w, struct b_record *mark);
      int u3d_begincopy(struct u3d_copy *save, double x, double y, double z,
                        word id);
      void u3d_endcopy(struct u3d_copy *save);
      int u3d_incopy(void);
      int overshape(wbp w, dptr argv, int argc, char *name, dptr f);
      int drawovershape(wbp w, int shape, double *v);
      int drawovercurve(wbp w, struct b_list *hp);
      int overcurve(wbp w, dptr argv, int argc, dptr f);
      int overtext(wbp w, char *s, double *width, double *ascent,
                   double *descent);
      int u3d_overpoly(wbp w, double *a, int n, int type, int box);
      double u3d_overscale(void);
      int u3d_textextent(char *s, char *fontfile, int index, int size,
                         int style,
                         double *width, double *ascent, double *descent);
      void showdraw3d(wbp w);
      int setslices(wbp w, char *s);
      int settexcoords(wbp w, char* s);
      int settexmode(wbp w, char* s);
      int settexfilter(wbp w, char* s);
      int settexture(wbp w, char* str, int len, struct descrip *f, int curtex,
                     int is_init);
      wfp srch_3dfont(char *fname, int fsize, char ftype);
      int mkfont3d(wbp w, char *s);
      int TexDrawLine(wbp w, int texhandle, int x1, int y1, int x2, int y2);
      int TexDrawRect(wbp w, int texhandle, int x, int y, int width, int height);
      int TexFillRect(wbp w, int texhandle, int x, int y, int width, int height,
                     int isfg);
      int TexDrawPoint(wbp w, int texhandle, int x, int y);
      int TexReadImage(wbp w, int texhandle, int x, int y,struct imgdata *imd);
      int TexCopyArea(wbp w, wbp w2, int texhandle, int x, int y, int width,
                      int height, int xt, int yt, int width2, int height2);
      int copyareaTexToTex(wbp w, int texhandle, int dest_texhandle,
                     int x, int y, int width, int height, int xt, int yt);
      int texwindow2D(wbp w, wbp w2d);
      int texwindow3D(wbp w1, wbp w2);
      int translate(wbp w, dptr argv, int i, dptr f);
      int traversefunctionlist(wbp w);
      int create3Dlisthdr(dptr dp, char *strname, word size);

      int identitymatrix();
      int setautogen(wbp w, int i);
      int create3Dcontext(wbp w);
      void initializeviewport(int w, int h);
      int destroycontext(wbp w);
      int copytextures(wcp wc1, wcp wc2);
      void swapbuffers(wbp w, int flush);
      void erasetocolor(int r,int g,int b);
      void bindtexture(wbp w, int texturehandle);
      void applymatrix(wbp w, double a[]);
      int create_display_list(wbp w, int size);
      /* the shader-based renderer, r3dfront.ri */
      int u3d_init(void);
      void u3d_makecurrent(wbp w);
      int u3d_drawing(wbp w);
      void u3d_nocurrent(void);
      void *u3d_current(void);
      void u3d_resume(void *st);
      void u3d_ensure(wbp w);
      void u3d_free(wbp w);
      void u3d_unbind(wbp w);
      void u3d_drop(struct u3d_state **slot);
      int u3d_initcanvas(wbp w);
      void u3d_resize(wbp w, int width, int height);
      int u3d_redraw(wbp w);
      int u3d_pick(wbp w, unsigned int *buf, int size);
      void u3d_pushname(unsigned int name);
      void u3d_popname(void);
      void u3d_matrixmode(int projection);
      void u3d_loadidentity(void);
      void u3d_translate(double x, double y, double z);
      void u3d_rotate(double angle, double x, double y, double z);
      void u3d_scale(double x, double y, double z);
      void u3d_multmatrix(double *a);
      int u3d_pushmatrix(void);
      int u3d_popmatrix(void);
      void u3d_defaultmaterial(struct u3d_material *m);
      void u3d_material(wbp w, int what, float *color);
      void u3d_shininess(wbp w, double shine);
      void u3d_getmaterial(wbp w, float *amb, float *diff, float *spec,
                           float *emis, float *shine);
      void u3d_lighton(int n, int on);
      void u3d_light(int n, int what, float *v);
      void u3d_getlight(int n, float *pos, float *amb, float *diff,
                        float *spec, float *shape);
      void u3d_bindtexture(unsigned int name);
      int u3d_picking(void);
      void u3d_sphere(double radius, double x, double y, double z,
                      int slices, int rings, int gen);
      void u3d_cube(double length, double x, double y, double z, int gen);
      void u3d_cylinder(double radius1, double radius2, double height,
                        double x, double y, double z,
                        int slices, int rings, int gen);
      void u3d_disk(double radius1, double radius2, double angle1,
                    double angle2, double x, double y, double z,
                    int slices, int rings, int gen);
      void u3d_torus(double radius1, double radius2,
                     double x, double y, double z,
                     int slices, int rings, int gen);
      int u3d_drawpoly(wbp w, double *v, int num, int type, int dim);
      int u3d_drawstring(double x, double y, double z, char *s,
                         char *fontfile, int index, int size, int style);
   #endif                                  /* Graphics3D */

   #ifdef MSWindows
      wdp       alc_display     (char *s);
      /*
       * Implementation routines specific to MS Windows
       */
      int playmedia             (wbp w, char *s);
      char *nativecolordialog   (wbp w,long r,long g, long b,char *s);
      int nativefontdialog      (wbp w, char *buf, int flags, int fheight,char*colr);
      char *nativeselectdialog  (wbp w,struct b_list *,char *s);
      char *nativefiledialog    (wbp w, char *s1, char *s2, char *s3,
                                 char *s4, int i, int j, int k);
      HFONT mkfont              (char *s);
      int sysTextWidth          (wbp w, char *s, int n);
      int sysFontHeight         (wbp w);
      void UpdateCursorPos      (wsp ws, wcp wc);
      LRESULT_CALLBACK WndProc  (HWND, UINT, WPARAM, LPARAM);
      HDC CreateWinDC           (wbp);
      HDC CreatePixDC           (wbp, HDC);
      #if defined(Graphics3D) && HAVE_LIBGL
      HGLRC newwglcontext       (HDC hdc);
      void wglcoreinit          (void);
      #endif                    /* Graphics3D && HAVE_LIBGL */
      HBITMAP loadimage (wbp wb, char *filename, unsigned int *width,
                        unsigned int *height, int atorigin, int *status);
      void wfreersc();
      int getdepth(wbp w);
      HBITMAP CreateBitmapFromData(char *data);
      int resizePixmap(wbp w, int width, int height);
      int textWidth(wbp w, char *s, int n);
      int       seticonimage            (wbp w, dptr dp);
      int devicecaps(wbp w, int i);
      void fillarcs(wbp wb, XArc *arcs, int narcs);
      void drawarcs(wbp wb, XArc *arcs, int narcs);
      void drawlines(wbinding *wb, XPoint *points, int npoints);
      void drawpoints(wbinding *wb, XPoint *points, int npoints);
      void drawrectangles(wbp wb, XRectangle *recs, int nrecs);
      void fillpolygon(wbp w, XPoint *pts, int npts);
      void drawsegments(wbinding *wb, XSegment *segs, int nsegs);
      void drawstrng(wbinding *wb, int x, int y, char *s, int slen);
      void unsetclip(wbp w);

      void makebutton(wsp ws, childcontrol *cc, char *s);
      void makescrollbar(wsp ws, childcontrol *cc, char *s, int i1, int i2);
      int nativemenubar(wbp w, int total, int argc, dptr argv, int warg, dptr d);
      void makeeditregion(wbp w, childcontrol *cc, char *s);
      void cleareditregion(childcontrol *cc);
      void copyeditregion(childcontrol *cc);
      void cuteditregion(childcontrol *cc);
      void pasteeditregion(childcontrol *cc);
      int undoeditregion(childcontrol *cc);
      int modifiededitregion(childcontrol *cc);
      int setmodifiededitregion(childcontrol *cc, int i);
      void geteditregion(childcontrol *cc, dptr d);
      void seteditregion(childcontrol *cc, char *s2);
      void movechild(childcontrol *cc,
                     C_integer x, C_integer y, C_integer width, C_integer height);
      int setchildfont(childcontrol *cc, char *fontname);
      void setfocusonchild(wsp ws, childcontrol *cc, int width, int height);
      void setchildselection(wsp ws, childcontrol *cc, int x, int y);
      void getchildselection(wsp ws, childcontrol *cc, word *x, word *y);
      int sysScrollWidth();

      void waitkey(FILE *w);

      void closelog();

#endif                          /* MSWindows */

#ifdef SDLWindows
      /* the console window of the GUI build */
      void waitkey(FILE *w);
      void closelog();
      int playmedia             (wbp w, char *s);
#endif                          /* SDLWindows */

#endif                                  /* Graphics */

/* Used by system() on Windows with or without the graphics subsystem. */
#if defined(MSWindows) || defined(SDLWindows)
int mswinsystem(char *s);
#endif                                  /* MSWindows || SDLWindows */

#ifdef Audio
int AudioMixer(char * cmd);
#endif                                  /* Audio */
#ifdef UAudio
struct uaudio_sound;
int audioattr(dptr d, struct uaudio_sound *a, int *which);
int audiosamples(dptr dp, float **pcm, word *n);
int soundattrib(C_integer n, int argc, dptr argv, dptr result);
#ifdef Graphics3D
void audioeye(wbp w);
#endif                                  /* Graphics3D */
#endif                                  /* UAudio */

/*
 * Prototypes for the run-time system.
 */

struct b_external *alcextrnl    (int n);
#ifdef MultiProgram
struct b_record *alcrecd_0      (int nflds,union block *recptr);
struct b_record *alcrecd_1      (int nflds,union block *recptr);
struct b_tvsubs *alcsubs_0      (word len,word pos,dptr var);
struct b_tvsubs *alcsubs_1      (word len,word pos,dptr var);
#else                                   /* MultiProgram */
struct b_record *alcrecd        (int nflds,union block *recptr);
struct b_tvsubs *alcsubs        (word len,word pos,dptr var);
#endif                                  /* MultiProgram */
int     bfunc           (void);
dptr    calliconproc    (struct descrip proc, dptr args, int nargs);
dptr    calliconproc_into (struct descrip proc, dptr args, int nargs,
                          dptr result);
long    ckadd           (long i, long j);
long    ckmul           (long i, long j);
long    cksub           (long i, long j);
void    cmd_line        (int argc, char **argv, dptr rslt);
struct b_coexpr *create (continuation fnc,struct b_proc *p,int ntmp,int wksz);
int     collect         (int region);
#ifdef CoClean
void coclean(struct b_coexpr *cp);
#endif
void    cotrace         (struct b_coexpr *ccp, struct b_coexpr *ncp,
                           int swtch_typ, dptr valloc);
#ifdef MultiProgram
void    deref_0         (dptr dp1, dptr dp2);
void    deref_0_slow    (dptr dp1, dptr dp2);
void    deref_1         (dptr dp1, dptr dp2);
#else                                   /* MultiProgram */
void    deref           (dptr dp1, dptr dp2);
void    deref_slow      (dptr dp1, dptr dp2);
#endif                                  /* MultiProgram */
void    envset          (void);
int     eq              (dptr dp1,dptr dp2);
int     fixtrap         (void);
int     get_name        (dptr dp1, dptr dp2);
int     getch           (void);
int     getche          (void);
double  getdbl          (dptr dp);
int     getimage        (dptr dp1, dptr dp2);
int     getstrg         (char *buf, int maxi, dptr file);
int     file_is_stdio   (struct b_file *fl);
void    hgrow           (union block *bp);
void    hshrink         (union block *bp);
int     rng_real        (double *dp);
int     rng_index       (word n, word *ip);
int     rng_assign      (struct descrip y);
int     rng_kywd_asgn   (dptr x, struct descrip y);
int     rng_save        (dptr x, dptr eng, word *lcg, word *kr);
void    rng_undo        (dptr eng, word lcg, word kr);
int     rng_swap_kywd   (dptr x, struct descrip dy, dptr y, struct descrip dx);
int     rng_peek        (dptr x, dptr y, dptr rv);
#ifdef Concurrent
void    rng_handoff     (struct b_coexpr *cp);
void    rng_inherit     (struct threadstate *ts, struct b_coexpr *cp);
#endif                                  /* Concurrent */
C_integer iipow         (C_integer n1, C_integer n2, int *over_flowp);
void    init            (char *name, int *argcp, char *argv[], int trc_init);
int     kbhit           (void);
int     nthcmp          (dptr d1,dptr d2);
void    nxttab          (C_integer *col, dptr *tablst, dptr endlst,
                           C_integer *last, C_integer *interval);
#ifdef UniconUnicode
int     uq_has_high     (dptr s);
int     uq_map          (dptr s1, dptr s2, dptr s3, dptr result);
int     uq_map_tagged   (dptr s1, dptr s2, dptr s3, dptr result);
int     uq_pad          (dptr s1, dptr s2, word a, word b, word n,
                           dptr result);
void    uq_substr       (dptr s, word from, word cnt, dptr result);
word    uq_count        (dptr s);
word    uq_size         (dptr s);
word    uq_seek_pos     (dptr s, word cp);
void    uq_section      (dptr s, word cp, word n, dptr d);
void    uq_seek_note    (dptr s, word cp, word b);
#if COMPILER
word    uq_move         (C_integer i, dptr d);
word    uq_tab          (C_integer i, dptr d);
word    uq_any          (dptr c, dptr s, dptr i, dptr j, word cnv_i);
word    uq_many         (dptr c, dptr s, dptr i, dptr j, word cnv_i);
#endif                                  /* COMPILER */
word    uq_seek_next    (dptr s, word cp, word n, word start);
void    uq_sec_note     (dptr s, word b, word len, word n);
word    uq_sec_count    (dptr s, word b, word len);
void    uq_tvlen        (dptr tv, word n);
#endif                                  /* UniconUnicode */
int     order           (dptr dp, int sortType);
int     pathFind        (char target[], char buf[], int n);
int     printable       (int c);
int     ripow           (double r, C_integer n, dptr rslt);
void    rtos            (double n,dptr dp,char *s);
int     sig_rsm         (void);
struct b_proc *strprc   (dptr s, C_integer arity);
#if COMPILER
struct b_proc *frame_proc(dptr ce, word i);
#endif                                  /* COMPILER */
int     subs_asgn       (dptr dest, const dptr src);
int     tvmonitored_asgn(dptr dest, const dptr src);
int     trcmp3          (struct dpair *dp1,struct dpair *dp2);
int     trefcmp         (dptr d1,dptr d2);
int     tvalcmp         (dptr d1,dptr d2);
int     tvcmp4          (struct dpair *dp1,struct dpair *dp2);
int     tvtbl_asgn      (dptr dest, const dptr src);
void    varargs         (dptr argp, int nargs, dptr rslt);

#ifdef MultiProgram
   struct b_coexpr *alccoexp (long icodesize, long stacksize);
#else                                   /* MultiProgram */
   struct b_coexpr *alccoexp (void);
#endif                                  /* MultiProgram */

dptr rec_structinate(dptr dp, char *name, int nfields, char *a[]);

#ifdef Messaging
struct MFile* Mopen(URI* puri, dptr attr, int nattr, int shortreq, int status);
int Mclose(struct MFile* mf);
int Mpop_delete(struct MFile* mf, unsigned int msgnum);
int Mpop_retrieve(struct MFile* mf, char* msgarg, dptr result);
void Mstartreading(struct MFile* mf);
ssize_t Mwrite(struct MFile *mf, char *s, word n);
#endif                                  /* Messaging */

#ifdef PosixFns
#if NT
FILE *mstmpfile();
void closetmpfiles();
int is_internal(char *s);
int StartupWinSocket(void);
void stat2rec                   (struct _stat *st, dptr dp, struct b_record **rp);
dptr make_pwd_nt                (char *name, C_integer uid, C_integer gid, dptr result);
#else                                   /* NT */
void stat2rec                   (struct stat *st, dptr dp, struct b_record **rp);
dptr make_pwd                   (struct passwd *pw, dptr result);
dptr make_group                 (struct group *pw, dptr result);
#endif                                  /* NT */

dptr rec_structor               (char *s);
dptr rec_structor3d             (char *type);
int sock_connect                (char *s, int sock_type, int timeout, int af_fam, dptr attr, int nattr);
int apply_sock_attrs            (int s, int prebind, dptr attr, int nattr,
                                 char *autojoin, char *autosource,
                                 int join_only);
int sattrib                     (int s, char *str, long len, dptr answer,
                                 char *abuf);
int sock_peek                   (int fd, char *name, dptr rv);
int attrib_sock_fd              (dptr f, int *status);
#ifdef UniconUnicode
int attrib_yesno                (char *v, word vlen);
int attrib_unicode              (dptr f, int on);
#endif                                  /* UniconUnicode */
char *sock_peek_field           (int fd, int i);
int sock_peek_key_nth           (int fd, int i, dptr key);

#define FILEPEEK_OK     1
#define FILEPEEK_FAIL   0
#define FILEPEEK_ERR   -1
#define FILEPEEK_GONE  -2       /* the handle was closed meanwhile */

struct filepeek_field {
   char *name;
   int (*get)(void *h, dptr rv);
};

int filepeek_yes                (int truth, dptr rv);
int filepeek_lookup             (const struct filepeek_field *tab, void *h,
                                 char *name, dptr rv, int unknown_err);
int filepeek_key_nth            (void *h, int i,
                                 int (*peek)(void *, char *, dptr),
                                 char *(*field)(void *, int),
                                 dptr key);
int filepeek_key_nth_tab        (const struct filepeek_field *tab, void *h,
                                 int i, dptr key);
int filepeek_snapshot           (const struct filepeek_field *tab, void *h,
                                 dptr rv);
char *filepeek_field_tab        (const struct filepeek_field *tab, int i);
int filepeek_alclist            (dptr rv);
int filepeek_list_putstr        (dptr lst, char *s, word n);
int filepeek_csv_list           (char *csv, dptr rv);
int sock_attrs_af               (dptr attr, int nattr);
int is_sock_attr                (char *name);
int open_timeout_attr         (dptr attr, int n, C_integer *t, int err);
int sock_getstrg                (char *buf, int maxi, dptr file);
int sock_pend_take              (int fd, char *buf, int maxi, int line);
int sock_pend_unread            (int fd, char *s, int n);
int sock_pend_has               (int fd);
int file_input_pending          (struct b_file *fp);
int tls_input_buffered          (dptr f);
void sock_putback               (dptr file, char *s, word n);
int getmodefd                   (int fd, char *mode);
int getmodenam                  (char *path, char *mode);
int get_uid                     (char *name);
int get_gid                     (char *name);
#if !NT
dptr make_pwd                   (struct passwd *pw, dptr result);
dptr make_group                 (struct group *pw, dptr result);
#endif                                  /* NT */

dptr make_host                  (struct hostent *pw, dptr result);

dptr make_host_from_addrinfo(char *name, struct addrinfo *inforesult, dptr result);
struct addrinfo *uni_getaddrinfo(char* addr, char* p, int sock_type, int family);
char *sock_unbracket            (char *host, char *buf, int buflen);
int ip_version                  (const char *src);
void            set_gaierrortext(int i);

dptr make_serv                  (struct servent *pw, dptr result);
int sock_listen                 (char *s, int sock_type, int keep_listener,
                                 int af_fam, dptr attr, int nattr);
void sock_close                 (int fd);
int sock_pin                    (int fd, uword gen);
void sock_release               (int fd);
int sock_purge                  (int fd);
void sock_unclaim               (int fd, uword gen);
uword sock_listener_gen         (int fd);
word  sock_shared_mutex          (int fd, word mtx);
uword sock_file_gen             (void);
int sock_name                   (int sock, char* addr, char* addrbuf, int bufsize);
int sock_me                     (int sock, char* addrbuf, int bufsize);
int sock_send                   (char* addr, char* msg, int msglen, int af_fam);
int sock_recv                   (int f, struct b_record **rp, int nb,
                                 word mtx);
int sock_wait_readable          (int s, int timeout);
int sock_connect_blocking       (int s, struct sockaddr *sa, int len);
long long sock_now_ms           (void);
word sock_write                 (int f, char *s, word n);
#define WriteCopySize 1024      /* longer strings are copied to the C heap */
#define MaxSend 0x40000000      /* the most that one send() is given */
char *write_copy                (char *buf, char *s, word n);
char *write_hold                (char *buf, char *s, word n);
void write_release              (char *buf, char *p);
int pipe_write                  (FILE *fp, char *s, word n);
int file_flush                  (FILE *fp, word status);
word fd_write                   (int fd, char *s, word n);
struct descrip register_sig     (int sig, struct descrip handler);
void signal_dispatcher          (int sig);
void trap_dispatch              (int sig);
void run_pending_traps          (void);
int  trap_is_pending            (void);
#if UNIX
int read_wait                   (dptr f, int raw, long *limit);
int write_wait                  (dptr f);
void run_waiting_traps          (void);
#endif                                  /* UNIX */
int get_fd                      (struct descrip, unsigned int errmask);
dptr u_read                     (dptr f, int n, int fstatus, dptr d);
char *sh_command                (char *s);
void free_margv                 (char **v);
void dup_fds                    (dptr d_stdin, dptr d_stdout, dptr d_stderr);
int set_if_selectable           (struct descrip *f, fd_set *fdsp, int *n);
void post_if_ready              (dptr ldp, dptr f, fd_set *fdsp);
#if NT
int win_crt_selectable          (unsigned int status);
int win_crt_pending             (struct b_file *fp);
word win_std_handle             (dptr d);
struct b_list *findactivecrt    (struct b_list *lcs);
int win_console_set_raw         (int fd, int raw);
#endif                                  /* NT */
#if UNIX
int unix_tty_set_raw            (int fd, int raw);
#endif                                  /* UNIX */
#if NT || UNIX
void tty_restore                (void);
#endif                                  /* NT || UNIX */
#endif                                  /* PosixFns */

#if COMPILER

   struct b_refresh *alcrefresh (int na, int nl, int nt, int wk_sz);
   int  apply                   (dptr, dptr, dptr, continuation);
   int  apply_self              (dptr, dptr, dptr, dptr, continuation);
   void atrace                  (void);
   void ctrace                  (void);
   void dynrec_start_set        (word);
   void failtrace               (void);
   void initalloc               (void);
   int  invoke                  (int n, dptr args, dptr rslt, continuation c);
   void rtrace                  (void);
   void strace                  (void);
   void tracebk                 (struct p_frame *lcl_pfp, dptr argp, FILE *fd);
   int  xdisp                   (struct p_frame *fp, dptr dp, int n, FILE *f);

#else                                   /* COMPILER */

#ifdef MultiProgram
   struct b_refresh *alcrefresh_0(word *e, int nl, int nt);
   struct b_refresh *alcrefresh_1(word *e, int nl, int nt);
#else                                   /* MultiProgram */
   struct b_refresh *alcrefresh (word *e, int nl, int nt);
#endif                                  /* MultiProgram */
   void atrace                  (dptr dp);
   void ctrace                  (dptr dp, int nargs, dptr arg);
   void failtrace               (dptr dp);
#ifdef Concurrent
   int  invoke                  (int nargs, dptr *cargs, int *n,
                                 struct threadstate *curtstate);
#else                                   /* Concurrent */
   int  invoke                  (int nargs, dptr *cargs, int *n);
#endif                                  /* Concurrent */
   void rtrace                  (dptr dp, dptr rval);
   void strace                  (dptr dp, dptr rval);
   void tracebk                 (struct pf_marker *lcl_pfp, dptr argp, FILE *fd);
   int  xdisp                   (struct pf_marker *fp, dptr dp, int n, FILE *f);

   #define Fargs dptr cargp
   int  Obscan                  (int nargs, Fargs);
   int  Ocreate                 (word *entryp, Fargs);
   int  Oescan                  (int nargs, Fargs);
   int  Ofield                  (int nargs, Fargs);
   int  Omkrec                  (int nargs, Fargs);
   int  Olimit                  (int nargs, Fargs);
   int  Ollist                  (int nargs, Fargs);

   #ifdef MultiProgram
      void      initalloc       (word codesize, struct progstate *p);
   #else                                /* MultiProgram */
      void      initalloc       (word codesize);
   #endif                               /* MultiProgram */

#endif                                  /* COMPILER */

/* dynamic records */
struct b_proc *dynrecord(dptr s, dptr fields, int n);

#ifdef ISQL
FILE   *isql_open (char *, dptr, dptr, dptr);
int     dbclose(struct ISQLFile *);
struct ISQLFile *isql_stmt(struct ISQLFile *);
int     dbfetch(struct ISQLFile *, dptr);
void    odbcerror               (struct ISQLFile *fp, int errornum);
void    qalloc                  (struct ISQLFile *f, long n); /* query space alloc */
#endif                                  /* ISQL */

#ifdef DebugHeap
void heaperr(char *msg, union block *p, int t);
#endif                                  /* DebugHeap */

/*
 * Declared in uffi.h, which files that only see these prototypes, such
 * as the console library's, do not include.
 */
struct uffi_type;
struct uffi_sig;
union uffi_value;

int ffi_int(struct uffi_type *t, dptr dp, union uffi_value *v);
int ffi_mkint(struct uffi_type *t, union uffi_value *v, dptr dp);
int ffi_mkreal(double r, dptr dp);
int ffi_realfits(struct uffi_type *t, double r);
int ffi_elem(struct uffi_type *t, char *buf, word i, dptr dp);
void ffi_putelem(struct uffi_type *t, char *buf, word i, union uffi_value *v);
void ffi_getelem(struct uffi_type *t, char *buf, word i, union uffi_value *v);

#ifdef LoadFunc
int makefunc    (dptr d, char *name, int (*func)());
void *loadfunc_lib(char *filename);
void *loadfunc_find(char *filename, char *funcname, int callinit);
void icall_leave_runtime(void);
void icall_enter_runtime(void);
#ifdef HAVE_LIBFFI
int ffi_dispatch(struct uffi_sig *sig, int argc, dptr argv);
int ffi_inplace(struct uffi_type *t, dptr dp);
int ffi_inplaceblk(struct uffi_type *t, union block *hp);
int ffi_copyin(struct uffi_type *t, dptr dp, char **bufp);
int ffi_copyback(struct uffi_type *t, dptr dp, char *buf, word nbuf);
int ffi_ptrarg(struct uffi_type *t, dptr dp, union uffi_value *v);
int ffi_vararg(dptr dp, struct uffi_type *t, int *named);
#endif                                  /* HAVE_LIBFFI */
#endif                                  /* LoadFunc */

#ifdef Arrays
union block *alcarray(word t, word kind, uword n, int offheap);
uword arraybytes(word t, word kind, uword n);
struct b_intarray *alcintarray(uword n);
struct b_realarray *alcrealarray(uword n);
word offheapreserve(word nbytes);
int offheap_has(char *blk);
int offheap_held(char *blk);
int offheap_hold(char *blk, int delta);
void offheap_sweep(void);
void arr_type(union block *bp, struct uffi_type *t);
int cptypedarray(dptr dp, void *buf, int isreal);
int arr_get(union block *bp, word i, dptr dp);
int arr_set(union block *bp, word i, dptr dp);
int arr_section(dptr dp1, dptr dp2, word i, word j);
int arr_native(dptr dp);
#endif                                  /* Arrays */

#ifdef PthreadCoswitch
void makesem(struct b_coexpr *cp);
void *nctramp(void *arg);
void handle_thread_error(int val, int func, char* msg);
#endif                                  /* PthreadCoswitch */

void init_threadstate(struct threadstate *ts);

#ifdef Concurrent
struct threadstate *get_tstate();
void thread_control(int action);
#ifdef SerialBatches
word serial_batch(void *ctr, int isatomic);
#endif                                  /* SerialBatches */
#ifdef HAVE_C11_ATOMICS
int narthreads_inc_fast(void);
#endif                                  /* HAVE_C11_ATOMICS */
void clean_threads();
void before_threads(void);
void init_threads();
int msg_receive( dptr dccp, dptr dncp, dptr msg, int timeout);
int msg_send( dptr dccp, dptr dncp, dptr msg, int timeout);
word get_mutex( pthread_mutexattr_t *mattr);
word get_cv(word mtx);
int unlock_mutexid(word mtx);
void mutex_taken(word mtx);
void mutex_released(word mtx);
int mutex_held(word mtx);
word set_queue_limit(dptr lp, word n);
#if COMPILER
void init_threadheap(struct threadstate *ts, word blksiz, word strsiz);
int init_begin(struct init_clause *c);
void init_end(struct init_clause *c);
#else                                   /* COMPILER */
void init_threadheap(struct threadstate *ts, word blksiz, word strsiz,
                        struct progstate *newp);
#endif                                  /* COMPILER */
int alcce_queues(struct b_coexpr *ep);
int ce_queues(struct b_coexpr *ep);
void ce_noqueues(struct b_coexpr *ep);
struct region *swap2publicheap(struct region * curr_private,
                               struct region * curr_public,
                               struct region ** p_public);
#endif                                  /* Concurrent */

struct region *newregion(word nbytes, word stdsize, int region);
void    openregion      (struct region *rp, word nbytes);
word    regionroom      (struct region *rp);
#ifdef Concurrent
word    threadroom      (struct region *rp);
#endif                                  /* Concurrent */
int allocblkregion(struct region *br);


#ifdef MultiProgram
void init_sighandlers(struct progstate *pstate);
#else                                   /* MultiProgram */
void init_sighandlers();
#endif                                  /* MultiProgram */

#if UNIX && defined(HAVE_WORKING_VFORK)
void push_filepid(int pid, FILE *fp, word status);
#endif                            /* UNIX && defined(HAVE_WORKING_VFORK */

#ifdef DescripAmpAllocated
int bigaddi      (dptr da, word i, dptr dx);
int bigsubi      (dptr da, word i, dptr dx);
int checkTypeInt (dptr da1, dptr da2, word n );
#endif                                  /* DescripAmpAllocated */

char * getenv_var(const char *name);

/* defined unguarded in errmsg.r; used by socket and SSL attribute code */
void set_errortext_with_val(int i, char* errval);
void set_errortext_detail(int i, char *detail);
void set_errortext_errno(int i, int ern);

int   open_mode_letters_ok(char *m, word len, int status, int sftp);

#if HAVE_LIBSSL
#define TLS_SERVER 1
#define TLS_CLIENT 2
#define DTLS_SERVER 3
#define DTLS_CLIENT 4

SSL_CTX* create_ssl_context(dptr attr, int n, int type, int do_verify);
int is_ssl_attr(char *name);
int set_ssl_connection_errortext(SSL *ssl, int err);
void set_ssl_handshake_errortext(SSL *ssl, int err);
void set_ssl_context_errortext(int err, char* errtext);
int ssl_dtls_accept(SSL *ssl, int fd, long ms);
int ssl_dtls_connect(SSL *ssl, int fd, long ms);
int ssl_load_ca_store(SSL_CTX *ctx, const char *uri);
int sock_udp_connect_saved(int fd);
/*
 * SSL_* wrappers that stop a peer reset from raising SIGPIPE and killing
 * the process before the call can return an error.
 */
int ossl_connect(SSL *ssl);
int ossl_accept(SSL *ssl);
int ossl_handshake(SSL *ssl, int server, long ms);
#define TLS_HANDSHAKE_LIMIT 30000  /* ms a TLS or DTLS open() waits for a handshake by default */
int ossl_shutdown(SSL *ssl);
int ossl_read(SSL *ssl, void *buf, int num);
int ossl_peek(SSL *ssl, void *buf, int num);
int ossl_write(SSL *ssl, const void *buf, int num);
int ssl_write(SSL *ssl, char *s, word n);
void tls_set_servername(SSL *ssl, char *fname);
int tls_set_verify_host(SSL *ssl, char *fname);

struct CryptoFile *crypto_open_material(dptr target, int israw, dptr attr,
                                        int nattr, int *rc);
int   crypto_write   (struct CryptoFile *cf, char *buf, word len);
int   crypto_read    (struct CryptoFile *cf, char **bufp, word *lenp);
int   crypto_rand_open (struct CryptoFile *cf, char *name, char *prov);
int   crypto_rand_fill (struct CryptoFile *cf, unsigned char *p, word n);
int   crypto_rand_skip (struct CryptoFile *cf, word n);
int   crypto_rand_hold (struct CryptoFile *cf, struct CryptoFile *src, int only);
int   crypto_rand_start (struct CryptoFile *cf);
int   crypto_rand_entropy (struct CryptoFile *cf, char *s, word n);
int   crypto_rand_reseed (struct CryptoFile *cf, char *s, word n);
int   crypto_rand_engine (dptr f, struct CryptoFile **cfp);
int   crypto_rand_word (struct CryptoFile *cf, uword *wp);
int   crypto_rand_words (struct CryptoFile *cf, uword *wp, int n);
int   crypto_rand_real (struct CryptoFile *cf, double *dp);
int   crypto_rand_state (struct CryptoFile *cf, word *vp);
int   crypto_rand_seed_int (struct CryptoFile *cf, word v);
int   crypto_rand_seedable (struct CryptoFile *cf);
int   crypto_rand_seed_bytes (struct CryptoFile *cf, char *s, word n);
int   crypto_rand_seed_str (struct CryptoFile *cf, char *s, word n);
void  crypto_rand_follow (struct CryptoFile *cf);
int   crypto_reads   (struct CryptoFile *cf, word maxlen,
                      char **bufp, word *lenp);
int   crypto_close   (struct CryptoFile *cf);
void  cryptofile_free    (struct CryptoFile *cf);
int   crypto_setattr (struct CryptoFile *cf, char *name, char *val, word vlen);
int   crypto_merge   (struct CryptoFile *cf, char *name, char *val);
int   crypto_borrow  (struct CryptoFile *op, struct CryptoFile *src);
int   crypto_borrow_handle(struct CryptoFile *op, dptr d);
int   crypto_check_material(struct CryptoFile *cf);
char *crypto_handle_name(struct CryptoFile *cf);
char *crypto_privkey_pem(struct CryptoFile *cf, size_t *lenp);
char *crypto_rolename(struct CryptoFile *cf);
int   crypto_peek(struct CryptoFile *cf, char *name, dptr rv);
char *crypto_peek_field(struct CryptoFile *cf, int i);
int   crypto_peek_key_nth(struct CryptoFile *cf, int i, dptr key);
int   tls_peek_is_field(char *name);
int   tls_peek(struct b_file *fl, char *name, dptr rv);
char *tls_peek_field(struct b_file *fl, int i);
int   tls_peek_key_nth(struct b_file *fl, int i, dptr key);
#endif                                  /* HAVE_LIBSSL */

#ifdef NT
void sock_discard_unread(int fd);
#endif                                  /* NT */

#if HAVE_LIBSSH
void set_ssh_errortext(ssh_session sess, int err);
struct SSHfile *create_ssh_session(char *fnamestr, dptr attr, int n, int do_verify,
                                   int ssh_cmd, int ssh_sftp);
struct SSHfile *create_ssh_channel(struct SSHfile *sf, dptr attr, int n);
void ssh_close_file(struct SSHfile *sshf);
word ssh_file_write(struct SSHfile *sshf, char *s, word n);
int ssh_getstrg(char *buf, int maxi, struct SSHfile *sshf);
int ssh_pump(struct SSHfile *sshf, int block, int want);
int ssh_pump_timed(struct SSHfile *sshf, int timeout, int want);
int ssh_chan_read(struct SSHfile *sshf, char *buf, int n, int block);
uword ssh_sftp_tell(struct SSHfile *sshf);
int ssh_sftp_seek(struct SSHfile *sshf, uword pos);
int ssh_file_pending(struct b_file *fp);
void ssh_drain_stderr(struct SSHfile *sshf, dptr d);
int  ssh_peek(struct SSHfile *sshf, char *name, dptr rv);
int  ssh_pty_dim(char *val, C_integer *out);
char *ssh_peek_field(struct SSHfile *sshf, int i);
int  ssh_peek_key_nth(struct SSHfile *sshf, int i, dptr key);
struct SSHfile *create_sftp_file(struct SSHfile *sf, dptr attr, int n,
                                 int status, int *isdir, int as_owner);
int ssh_sftp_readdir(struct SSHfile *sshf, char *buf, int maxi);
int ssh_sftp_stat_rec(struct SSHfile *sf, char *path, int use_fstat,
                      struct descrip *dp, struct b_record **rp);
int ssh_sftp_unlink(struct SSHfile *sf, char *path);
int ssh_sftp_rename(struct SSHfile *sf, char *from, char *to);
#endif                                  /* HAVE_LIBSSH */

#ifdef GenericBSD
/* in common/save.c */
int wrtexec(int ef);
#endif                                  /* GenericBSD */
