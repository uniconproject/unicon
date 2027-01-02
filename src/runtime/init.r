/*
 * File: init.r
 * Initialization, termination, and such.
 * Contents: readhdr, init/icon_init, envset, env_err, env_int,
 *  fpe_trap, inttrap, segvtrap, error, syserr, c_exit, err,
 *  fatalerr, pstrnmcmp, datainit, [loadicode]
 */

#if !COMPILER
#include "../h/header.h"

static FILE * readhdr   (char *name, struct header *hdr);
#endif                                  /* !COMPILER */

/*
 * Prototypes.
 */
static word unicon_getrandom(void);
static void     env_err         (char *msg, char *name, char *val);
#if UNIX
static void install_cstack_signals(void);

/*
 * &main's alternate signal stack for segvtrap().  Static, so that on
 * macOS it lands in __DATA,__bss.  The macOS linker gives a large
 * external zero-filled array in __DATA,__common an alignment that
 * grows with its size, and 128 KB gets more than a segment allows.
 */
static char main_segv_altstack[SegvAltStackSize];
#endif                                  /* UNIX */

/*
 * A host program that embeds the run-time system as a library keeps its
 * own signal handlers and process limits unless it asks for Unicon's.
 */
#ifdef UniconLibrary
#define ProcessWide embed_signals
#else                                   /* UniconLibrary */
#define ProcessWide 1
#endif                                  /* UniconLibrary */
FILE            *pathOpen       (char *fname, char *mode);

/*
 * The following code is operating-system dependent [@init.01].  Declarations
 *   that are system-dependent.
 */

#if PORT
   /* probably needs something more */
Deliberate Syntax Error
#endif                                  /* PORT */

#if MVS || VM || UNIX || VMS
   /* nothing needed */
#endif                                  /* MVS ... VMS */

/*
 * End of operating-system specific code.
 */

char *prog_name;                        /* name of icode file */
TRuntime_Status rt_status;

#if !COMPILER
#passthru #define OpDef(p,n,s,u) int Cat(O,p) (dptr cargp);
#passthru #include "../h/odefs.h"
#passthru #undef OpDef

/*
 * External declarations for operator blocks.
 */

#passthru #define OpDef(f,nargs,sname,underef)\
        {\
        T_Proc,\
        Vsizeof(struct b_proc),\
        Cat(O,f),\
        nargs,\
        -1,\
        underef,\
        0,\
        {{sizeof(sname)-1,sname}}},
#rawc static B_IProc(2) init_op_tbl[] = {
#passthru #include "../h/odefs.h"
#rawc   };
#undef OpDef
#endif                                  /* !COMPILER */

/*
 * A number of important variables follow.
 */

int line_info;                          /* flag: line information is available */
int versioncheck_only;                  /* flag: check version and exit */
/*
 * Source file and line number for the current execution point.  Threads of
 *  a compiled program each have their own, but not on Haiku: see
 *  cstack_here().
 */
#if ConcurrentCOMPILER
#host #ifndef __HAIKU__
__thread char *file_name = "";
__thread int line_num = 0;
#host #else
char *file_name = "";
int line_num = 0;
#host #endif
#else                                   /* ConcurrentCOMPILER */
char *file_name = NULL;
#ifndef MultiProgram
int line_num = 0;
#endif                                  /* MultiProgram */
#endif                                  /* ConcurrentCOMPILER */
struct b_proc *op_tbl;                  /* operators available for string invocation */

extern struct errtab errtab[];          /* error numbers and messages */

/*
 * Soft limit requested for the main C stack at startup (64-bit hosts only);
 * a lower hard limit takes precedence.  Linux does not ask for the full
 * amount: glibc reads RLIMIT_STACK while it is starting and uses that as
 * the default size of a thread stack, and 1GB at exec makes that fail.
 * By the time this runs, that value has already been read, so a later
 * raise only lets the main stack grow.
 */
#ifndef MainCStackWanted
#define MainCStackWanted 1073741824UL      /* 1GB */
#endif                                  /* MainCStackWanted */
/*
 * Enough for deep suspended builtins on a small default stack.
 * qemu-user does not honor this: it maps the guest stack once, at
 * startup, and setrlimit(RLIMIT_STACK) returns success without moving
 * that mapping.  QEMU_STACK_SIZE is what enlarges it.
 */
#ifndef MainCStackFloor
#define MainCStackFloor (128UL << 20)      /* 128MB */
#endif                                  /* MainCStackFloor */

word mstksize = MStackSize;             /* initial size of main stack */
word stksize = StackSize;               /* co-expression stack size */

int runtime_status;

#ifndef MultiProgram
#if !ConcurrentCOMPILER
int k_level = 0;                        /* &level */
#ifdef PatternType
int k_patindex = 0;
#endif                                  /* PatternType */
#endif                                  /* ConcurrentCOMPILER */
struct descrip k_main;                  /* &main */
#endif                                  /* MultiProgram */

int set_up = 0;                         /* set-up switch */
char *currend = NULL;                   /* current end of memory region */
word qualsize = QualLstSize;            /* size of quallist for fixed regions */

word memcushion = RegionCushion;        /* memory region cushion factor */
word memgrowth = RegionGrowth;          /* memory region growth factor */
word strroom = RegionStart;             /* least room in a string region */
word blkroom = RegionStart;             /* least room in a block region */
word memlive = RegionLive;              /* room as a percentage of live data */
word memmore = RegionMore;              /* most room beyond half the live data */

uword stattotal = 0;                    /* cumulative total static allocatn. */
#if !(defined(MultiProgram) || ConcurrentCOMPILER)
uword strtotal = 0;                     /* cumulative total string allocatn. */
uword blktotal = 0;                     /* cumulative total block allocation */
#endif                                  /* !(MultiProgram|ConcurrentCOMPILER) */

int dodump;                             /* if nonzero, core dump on error */
int noerrbuf;                           /* if nonzero, do not buffer stderr */

#ifndef Concurrent
struct descrip maps2;                   /* second cached argument of map */
struct descrip maps3;                   /* third cached argument of map */
#ifdef UniconUnicode
struct descrip uqpos_str;               /* string of the last uq_seek_pos() */
struct descrip uqlen_str;               /* string of the last uq_size() */
word uqlen_n;                           /* its codepoint count */
word uqpos_n = -1;                      /* its codepoint count, or -1 */
word uqpos_cp, uqpos_b;                 /* codepoint and byte offset found */
word uqsec_b, uqsec_len = -1, uqsec_n;  /* a section of it: see uq_sec_note() */
#endif                                  /* UniconUnicode */
#endif /* Concurrent */

#if !(defined(MultiProgram) || ConcurrentCOMPILER)
struct descrip k_current;               /* current expression stack pointer */
int k_errornumber = 0;                  /* &errornumber */
struct descrip k_errortext = {0,(word)""};      /* &errortext */
struct descrip k_errorvalue;            /* &errorvalue */
int have_errval = 0;                    /* &errorvalue has legal value */
int t_errornumber = 0;                  /* tentative k_errornumber value */
int t_have_val = 0;                     /* tentative have_errval flag */
struct descrip t_errorvalue;            /* tentative k_errorvalue value */
#endif                                  /* !(MultiProgram|ConcurrentCOMPILER) */

struct b_coexpr *stklist;       /* base of co-expression block list */

#ifndef Concurrent /* or never? */
struct tend_desc *tend = NULL;  /* chain of tended descriptors */
#endif                                  /* Concurrent */

struct region rootstring, rootblock;

#ifndef MultiProgram
#if !ConcurrentCOMPILER
dptr glbl_argp = NULL;          /* argument pointer */
#endif                                  /* ConcurrentCOMPILER */
dptr globals, eglobals;                 /* pointer to global variables */
dptr gnames, egnames;                   /* pointer to global variable names */
dptr estatics;                          /* pointer to end of static variables */

struct region *curstring, *curblock;
#endif                                  /* MultiProgram */

#if defined(MultiProgram) || ConcurrentCOMPILER

#ifdef Concurrent
     int is_concurrent = 0;
     struct threadstate *global_curtstate;
#ifdef HAVE_TLS
     __thread struct threadstate *tls_curtstate;
#endif                                  /* HAVE_TLS */
     /* regions that no thread has, for the threads of all programs */
     struct region *public_stringregion;
     struct region *public_blockregion;
      struct threadstate roottstate;
#else                                   /* Concurrent */
      struct threadstate roottstate;
      struct threadstate *curtstate;
#endif                                  /* Concurrent */
#endif                                  /* MultiProgram || ConcurrentCOMPILER */

#if COMPILER
#if !ConcurrentCOMPILER
struct p_frame *pfp = NULL;     /* procedure frame pointer */
#endif                                  /* ConcurrentCOMPILER */

int debug_info;                         /* flag: is debugging info available */
int err_conv;                           /* flag: is error conversion supported */
int largeints;                          /* flag: large integers are supported */
int typinfer;                           /* flag: compiled with type inference */

struct b_coexpr *mainhead;              /* &main */

#else                                   /* COMPILER */

int debug_info=1;                       /* flag: debugging information IS available */
int err_conv=1;                         /* flag: error conversion IS supported */

int op_tbl_sz = (sizeof(init_op_tbl) / sizeof(struct b_proc));

#ifndef MaxHeader
#define MaxHeader MaxHdr
#endif                                  /* MaxHeader */

#ifdef OVLD
 int *OpTab;                            /* pointer to op2fieldnum table */
#endif
#endif                                  /* COMPILER  */

#if defined(MultiProgram) || ConcurrentCOMPILER
#if ConcurrentCOMPILER
/*
 * Globals for ConcurrentCOMPILER
 */
word mutexid_stringtotal;
word mutexid_blocktotal;
uword dead_stringtotal;                 /* allocations of threads that ended */
uword dead_blocktotal;
#else                                   /* ConcurrentCOMPILER */
struct progstate rootpstate;
#ifndef Concurrent
struct progstate *curpstate = &rootpstate;
#else                                   /* Concurrent */
#ifdef HAVE_TLS
__thread struct progstate *tls_curpstate = &rootpstate;
#else                                   /* HAVE_TLS */
/*
 * curpstate_at - where the calling thread's program is kept (curpstate).
 */
struct progstate **curpstate_at(void)
   {
   static struct progstate *root = &rootpstate;
   struct threadstate *ts = TSTATE_GET();

   return ts != NULL ? &ts->pstate : &root;
   }
#endif                                  /* HAVE_TLS */
#endif                                  /* Concurrent */
#endif                                  /* ConcurrentCOMPILER */
#endif                                  /* MultiProgram */

#ifndef MultiProgram

struct b_coexpr *mainhead;              /* &main */

char *code;                             /* interpreter code buffer */
char *endcode;                          /* end of interpreter code buffer */
word *records;                          /* pointer to record procedure blocks */

int *ftabp;                             /* pointer to record/field table */
#ifdef FieldTableCompression
word ftabwidth;                         /* field table entry width */
word foffwidth;                         /* field offset entry width */
unsigned char *ftabcp, *focp;           /* pointers to record/field table */
unsigned short *ftabsp, *fosp;          /* pointers to record/field table */

int *fo;                                /* field offset (row in field table) */
char *bm;                               /* bitmap array of valid field bits */
#endif                                  /* FieldTableCompression */

dptr fnames, efnames;                   /* pointer to field names */
#if !COMPILER
/* in generated code */
dptr statics;                           /* pointer to static variables */
#endif                                  /* !COMPILER */
char *strcons;                          /* pointer to string constant table */
struct ipc_fname *filenms, *efilenms;   /* pointer to ipc/file name table */
struct ipc_line *ilines, *elines;       /* pointer to ipc/line number table */
#endif                                  /* MultiProgram */

#ifdef TallyOpt
word tallybin[16];                      /* counters for tallying */
int tallyopt = 0;                       /* want tally results output? */
#endif                                  /* TallyOpt */

#ifdef ExecImages
int dumped = 0;                         /* non-zero if reloaded from dump */
#endif                                  /* ExecImages */

#ifdef MultipleRuns
extern AtomicWord coexp_ser;
extern AtomicWord list_ser;
extern AtomicWord intern_list_ser;
extern AtomicWord set_ser;
extern AtomicWord table_ser;
extern int first_time;
#endif                                  /* MultipleRuns */

#if NT
    WSADATA wsaData;
#endif

int num_cpu_cores;

/*
 * report the number of CPU cores available in hardware, 0 if unknown.
 */
int get_num_cpu_cores() {
#if NT
   char sbuf[MaxCvtLen+1];
    if ((getenv_r("NUMBER_OF_PROCESSORS", sbuf, MaxCvtLen) != 0)
     || (*sbuf == '\0'))
      return 0;
    return atoi(sbuf);

/*    SYSTEM_INFO sysinfo;
    GetSystemInfo(&sysinfo);
    return sysinfo.dwNumberOfProcessors;
*/
#elif MACOS
    int nm[2];
    size_t len = 4;
    uint32_t count;

    nm[0] = CTL_HW; nm[1] = HW_AVAILCPU;
    sysctl(nm, 2, &count, &len, NULL, 0);

    if(count < 1) {
        nm[1] = HW_NCPU;
        sysctl(nm, 2, &count, &len, NULL, 0);
        if(count < 1) { count = 1; }
    }
    return count;
#elif defined(HAVE_SYSCONF)
    return sysconf(_SC_NPROCESSORS_ONLN);
#else
    return 0;
#endif
}

#if !COMPILER

int fdgets(int fd, char *buf, size_t count)
{
   int i, rrv;
   char *temp=buf;

   for (i=0;i<count;i++) {
      if ((rrv = read(fd,temp,1)) == -1) {
         return -1;
         }
      else if (rrv==0)  /* end of file */
         break;
      if (*temp=='\n') { /* new line */
         i++;
         break;
         }
      temp++;
      }
   buf[i]='\0';
   return i;
}

int dgetc(int fd)
{
   int rv;
   unsigned char c;
   rv = read(fd,&c,1);
   if (rv == -1)
      return -1;
   else if (rv == 0) return EOF;
   else {
      return c;
      }
}

/*
 * Find the sentinel string within an icode file.
 * Could replace this with a high powered string search.
 */
int superstr(char *needle, char *haystack, int n)
{
   int len = strlen(needle);
   int i;
   for(i=0; i<n-len; i++) {
      if (('\n' == haystack[i]) &&
          (needle[0] == haystack[i+1]) && (needle[1] == haystack[i+2])) {
         if ((strncmp(haystack+i+1,needle,len) == 0) &&
#if UNIX
             (haystack[i+1+len] == '\n')
#else
             (haystack[i+1+len] == '\015')
#endif
             ) {
            return i+1;
            }
         }
      }
   return -1;
}

char *filebuffer;       /* malloced copy of icode file */
char *precode;          /* pointer to start of code within filebuffer */
static word precode_len = -1; /* bytes of the file from precode on, if known */

/*
 * Open the icode file and read the header.
 * Used by icon_init() as well as MultiProgram's loadicode().
 * Note that if the icode is compressed, the FILE* returned may require gdzread().
 */
static FILE *readhdr(char *name, struct header *hdr)
   {
   int n;
   char tname[MaxPath];
   int fdname = -1;

   tname[0] = '\0';

   if (!name)
      error(name, "No interpreter file supplied");

   /*
    * Try adding the suffix if the file name doesn't end in it.
    */
   n = strlen(name);

#if MSDOS
   /* already has .exe extension */
   if (n >= 4 && !stricmp(".exe", name + n - 4)) {

      fdname = pathOpenHandle(name, ReadBinary);
      strcpy(tname, name);
         /*
          * ixhdr's code for calling iconx from an .exe passes iconx the
          * full path of the .exe, so using pathOpen() seems redundant &
          * potentially inefficient. However, pathOpen() first checks for a
          * complete path, & if one is present, doesn't search Path; & since
          * MS-DOS has a limited line length, it'd be possible for ixhdr
          * to check whether the full path will fit, & if not, use only the
          * name. The only price for this additional robustness would be
          * the time pathOpen() spends checking for a path, which is trivial.
          */
      }
   else {
#endif                                  /* MSDOS */

   if ((n <= 4) || (strcmp(IcodeSuffix, name + n - 4) != 0)) {
     if ((int)strlen(name) + 5 > sizeof(tname))
        error(name, "icode file name too long");
      strcpy(tname,name);
      strcat(tname,IcodeSuffix);

#if MSDOS
      fdname = pathOpenHandle(tname,ReadBinary);        /* try to find path */
#else                                   /* MSDOS */
      fdname = open(tname,O_RDONLY);
#endif                                  /* MSDOS */

#if NT
      /*
       * tried appending .exe, now try .bat or .cmd
       */
      if (fdname == -1) {
         strcpy(tname,name);
         if (strcmp(".bat", name + n - 4))
            strcat(tname,".bat");
         fdname = pathOpenHandle(tname, ReadBinary);
         if (fdname == -1) {
            strcpy(tname,name);
            if (strcmp(".cmd", name + n - 4))
               strcat(tname,".cmd");
            fdname = pathOpenHandle(tname, ReadBinary);
            }
         }
#endif                                  /* NT */

      }

   if (fdname == -1) {                  /* try the name as given */
      if (n >= sizeof(tname))
         error(name, "icode file name too long");
      strcpy(tname, name);

#if MSDOS
      fdname = pathOpenHandle(name, ReadBinary);
#else                                   /* MSDOS */
      fdname = open(name, O_RDONLY);
#endif                                  /* MSDOS */
      }

#if MSDOS
      } /* end if (n >= 4 && !stricmp(".exe", name + n - 4)) */
#endif                                  /* MSDOS */

   if (fdname == -1)
      return NULL;

   {
   static char errmsg[] = "can't read interpreter file header";

#ifdef Header

#ifdef ShellHeader
   /*
    * Room for any path: tname can be MaxPath long, and so can the
    * current directory that pathFind() starts from.
    */
   char pathbuf[MaxPath];
   int offset;
   struct stat sbuf;
   int rv;
   FILE *ftmp;

   if ((rv = pathFind(tname, pathbuf, sizeof(pathbuf))) == 0)
     error(name, errmsg);
   if (stat(pathbuf, &sbuf) != 0)
     error(name, errmsg);

   ftmp = fopen(pathbuf,"rb");

   filebuffer = malloc(sbuf.st_size + 2);
   if (ftmp == NULL)
     error(name, errmsg);
   if (fread(filebuffer, 1, sbuf.st_size, ftmp) <= 0)
     error(name, errmsg);

   fclose(ftmp);
#if UNIX
   offset = superstr("[executable Icon binary follows]",filebuffer,sbuf.st_size);
#else
   offset = superstr("rem [executable Icon binary follows]",filebuffer,sbuf.st_size);
#endif
   if (offset == -1) {
      error(name, errmsg);
      }

#if UNIX
   if (strncmp(filebuffer+offset, "[executable Icon binary follows]", 32)) {
#else
   if (strncmp(filebuffer+offset, "rem [executable Icon binary follows]", 36)) {
#endif
      error(name, "internal confusion over sentinel string");
      }
#if UNIX
   offset += 33; /* skip over string + ^j */
#else
   offset += 38; /* skip over string + ^m + ^j */
#endif

   if (lseek(fdname, offset, SEEK_SET) == (off_t)-1) error(name, errmsg);
   while ((n = dgetc(fdname)) != EOF && n != '\f') {    /* read thru \f\n\0 */
      if ((n != ' ') && (n != '\n') && (n != '\015')) {
         error(name, "bad file format (unexpected chars) after sentinel string");
         }
      offset++;
      }
   if ((n=dgetc(fdname)) != '\n') {
      error(name, "bad file format (missing newline) after sentinel string");
      }
   if ((n=dgetc(fdname)) != '\0') {
      error(name, "bad file format (missing NUL) after sentinel string");
      }
   offset += 3; /* \f\n\0 */
   precode = filebuffer + offset + sizeof(*hdr);
   precode_len = (word)sbuf.st_size - (word)offset - (word)sizeof(*hdr);

#else                                   /* ShellHeader */
#if HAVE_LIBZ
deliberate syntax errror
#endif                                  /* HAVE_LIBZ */
   if (fseek(fname, (long)MaxHeader, 0) == -1)
      error(name, errmsg);
#endif                                  /* ShellHeader */
#endif                                  /* Header */

   if (read(fdname,(char *)hdr, sizeof(*hdr)) != sizeof(*hdr))
      error(name, errmsg);
   }

   /*
    * Make sure the version number of the icode matches the interpreter version.
    * The string must equal IVersion or IVersion || "Z".  Icode of the
    * previous versions (IPrevVersion, IPrevVersion2) is also accepted;
    * see version.h.
    * One of those versions has to match.  An empty string or a bare "Z"
    * does not.
    */
   {
   char *v = (char *)hdr->config;
   if (strncmp(v, IVersion, strlen(IVersion)) == 0)
      v += strlen(IVersion);
   else if (strncmp(v, IPrevVersion, strlen(IPrevVersion)) == 0)
      v += strlen(IPrevVersion);
   else if (strncmp(v, IPrevVersion2, strlen(IPrevVersion2)) == 0)
      v += strlen(IPrevVersion2);
   else
      v = NULL;
   if (v == NULL || (*v && strcmp(v, "Z"))) {
#ifdef UniconLibrary
      if (!embed_quiet())
#endif                                  /* UniconLibrary */
      {
      fprintf(stderr,"icode version mismatch in %s\n", name);
      /* the version need not be terminated within config */
      fprintf(stderr,"\ticode version: %.*s\n", (int)sizeof(hdr->config),
              (char *)hdr->config);
      fprintf(stderr,"\texpected version: %s\n",IVersion);
      }
      close(fdname);
      if (versioncheck_only) exit(-1);
      error(name, "cannot run");
      }
   }

   /*
    * Stop if we were only asked to do a version check.
    * All this code should modified to handle icode load() failure gracefully.
    */
   if (versioncheck_only) exit(0);

   /*
    * The rest of the header says how many bytes of code and data follow
    * and where each part of the program starts within them.  The parts
    * come in a fixed order.  Refuse a header that puts one outside the
    * program, or says the program is longer than what is left of an
    * uncompressed file: a damaged or truncated file is better reported
    * than run.
    */
   if (hdr->hsize <= 0 ||
       hdr->Records < 0 || hdr->Records > hdr->Ftab ||
       hdr->Ftab > hdr->Fnames || hdr->Fnames > hdr->Globals ||
       hdr->Globals > hdr->Gnames || hdr->Gnames > hdr->Statics ||
       hdr->Statics > hdr->Filenms || hdr->Filenms > hdr->linenums ||
       hdr->linenums > hdr->Strcons || hdr->Strcons > hdr->hsize ||
       (precode_len >= 0 && strchr((char *)(hdr->config), 'Z') == NULL &&
        hdr->hsize > precode_len)) {
      close(fdname);
      error(name, "bad icode file: damaged header");
      }

   /*
    * if version says to decompress, call gzdopen and read interpretable code
    * using gzread, else... call fdopen.
    */

#if HAVE_LIBZ
   if ((strchr((char *)(hdr->config), 'Z'))!=NULL) { /* to decompress */
      return (FILE *)gzdopen(fdname,"rb");
      }
   else
#endif                                  /* HAVE_LIBZ  */
      return fdopen(fdname,"rb");
   }
#endif                                  /* !COMPILER */


/*
 * init/icon_init - initialize memory and prepare for Icon execution.
 */
#if !COMPILER
   struct header hdr;
#endif                                  /* !COMPILER */

#ifdef HELPER_THREAD
   pthread_t helper_thread;
   int shutdown_helper_thread;

int helper_thread_pollevent();

void * helper_thread_work(void * data){
   int i=0;
   while (!shutdown_helper_thread){
      usleep(1000000);
      printf("i=%d\n", i++);
      helper_thread_pollevent();
      }
}

void init_helper_thread(){
   int i;
   if (pthread_create(&helper_thread, NULL, helper_thread_work, (void *)&i) != 0)
         syserr("cannot create helper thread");

}
#endif                                  /* HELPER_THREAD */



void init_threadstate( struct threadstate *ts)
{
#ifdef Concurrent
   ts->tid = pthread_self();
   ts->Pollctr=0;
   ts->Threadblk=NULL;
#if defined(MultiProgram) && !defined(NativeCoswitch)
   ts->Running=NULL;
#endif                                  /* MultiProgram && !NativeCoswitch */
   ts->Rtout=0;
#ifdef SerialBatches
   {
   int i;
   for (i = 0; i < SER_SLOTS; i++) {
      ts->Ser_key[i] = NULL;
      ts->Ser_next[i] = ts->Ser_end[i] = 0;
      }
   }
#endif                                  /* SerialBatches */

   /* used in fmath.r, log() */
   ts->Lastbase=0.0;

   /* used in fstr.r, map() */
   ts->Maps2 = nulldesc;
   ts->Maps3 = nulldesc;
#ifdef UniconUnicode
   ts->Uqpos_str = nulldesc;
   ts->Uqlen_str = nulldesc;
   ts->Uqlen_n = 0;
   ts->Uqpos_n = -1;
   ts->Uqpos_cp = ts->Uqpos_b = 0;
   ts->Uqsec_b = ts->Uqsec_n = 0;
   ts->Uqsec_len = -1;
#endif                                  /* UniconUnicode */

#ifdef PosixFns
   ts->Nsaved=0;
#endif                                  /* PosixFns */
#else
#if !COMPILER
   ts->Lastop = 0;
#endif                                  /* !COMPILER */
#endif                                  /* Concurrent */

   ts->Glbl_argp = NULL;
   ts->Eret_tmp = nulldesc;
#if !COMPILER
   ts->Value_tmp = nulldesc;
#endif                                  /* !COMPILER */

   MakeInt(1, &(ts->Kywd_pos));
   MakeStr("", 0, &ts->ksub);

   ts->Kywd_ran = zerodesc;
   IntVal(ts->Kywd_ran) = unicon_getrandom();
   ts->Rng_engine = nulldesc;          /* rng_inherit() may install one */
   ts->Rng_lcg = 0;
   ts->K_errornumber = 0;
   ts->K_level = 0;
   ts->T_errornumber = 0;
   ts->Have_errval = 0;
   ts->T_have_val = 0;
   ts->K_errortext = emptystr;
#ifdef Messaging
   ts->M_exceptbuf = NULL;
   ts->M_error = ts->M_connerrno = ts->M_waiting = 0;
#endif                                  /* Messaging */
   ts->K_errorvalue = nulldesc;
   ts->T_errorvalue = nulldesc;
#ifdef PosixFns
   ts->AmperErrno = zerodesc;
#endif                                  /* PosixFns */

#ifdef PatternType
   ts->K_patindex = 0;
#endif                                  /* PatternType */

#if !COMPILER
   ts->Xargp = NULL;
   ts->Xnargs = 0;

#if 0
   ts->c->es_ipc.opnd = NULL;
   ts->c->es_efp=NULL;          /* Expression frame pointer */
   ts->c->es_gfp=NULL;          /* Generator frame pointer */
   ts->c->es_pfp=NULL;          /* procedure frame pointer */
   ts->c->es_sp = NULL;         /* Stack pointer */
   ts->c->es_ilevel=0;          /* Depth of recursion in interp() */
#endif

#ifndef StackCheck
   ts->Stack=NULL;              /* Interpreter stack */
   ts->Stackend=NULL;           /* End of interpreter stack */
#endif                                  /* StackCheck */


#endif                                  /* !COMPILER */

   ts->Line_num = ts->Column = ts->Lastline = ts->Lastcol = 0;

/*   ts->c->es_tend = NULL; */

#ifdef Concurrent
   ts->Curstring = NULL;
   ts->Curblock = NULL;
   ts->stringtotal=0;
   ts->blocktotal=0;

#ifdef SoftThreads
  ts->sthrd_size = 0;
  ts->sthrd_tick = 0;
  ts->sthrd_cur = 0;
  ts->owner = ts->c ; /* the co-expression where the thread spawned */
#endif                          /* LW_Threads */

#endif                                  /* Concurrent */
}

#ifdef MultiProgram
void init_progstate(struct progstate *pstate);
#endif                                  /* MutliThread */

#if COMPILER
 void init(char *name, int *argcp, char *argv[], int trc_init)
#else                                   /* COMPILER */
   void icon_init(char *name, int *argcp, char *argv[])
#endif                                  /* COMPILER */
   {
#if !COMPILER
   FILE *fname = 0;
#endif                                  /* COMPILER */
#ifdef Concurrent
    struct threadstate *curtstate;
#endif                                  /* Concurrent */

   prog_name = name;                    /* Set icode file name */

#if defined(HAVE_LIBPTHREAD) && (defined(Concurrent) || defined(PthreadCoswitch)) && !defined(SUN)
   pthread_rwlock_init(&__environ_lock, NULL);
#endif                                  /*HAVE_LIBPTHREAD && !SUN */

   num_cpu_cores = get_num_cpu_cores();

#if COMPILER && !defined(Concurrent)
   curstring = &rootstring;
   curblock  = &rootblock;
   /*
    * A zeroed descriptor is an empty string, not &null.  trap()
    * returns the previous handler, so the slots have to start null.
    * The other builds do this from the branch below.
    */
   init_sighandlers();
#else                                   /* COMPILER && !Concurrent */

#ifdef MultiProgram

   /*
    * initialize root pstate
    */
   roottstate.pstate = &rootpstate;
   curpstate = &rootpstate;
   rootpstate.next = NULL;
   init_progstate(curpstate);
#endif                                  /* MultiProgram */

#if defined(MultiProgram) || ConcurrentCOMPILER
   curtstate = &roottstate;
#ifdef MultiProgram
   rootpstate.tstate = curtstate;
#endif                                  /* MultiProgram */
   init_threadstate(curtstate);

#ifdef Concurrent
   TSTATE_SET(curtstate);
#endif                                  /* Concurrent */

#ifdef MultiProgram
   MakeStr(prog_name, strlen(prog_name), &rootpstate.Kywd_prog);

   rootpstate.Kywd_time_elsewhere = 0;
   rootpstate.Kywd_time_out = 0;
   rootpstate.stringregion = &rootstring;
   rootpstate.blockregion = &rootblock;
#endif                                 /* MultiProgram */
#endif                                  /* COMPILER && !Concurrent */

#ifdef Concurrent

   global_curtstate = curtstate;

       /*
        * The heaps for root are handled differently (allocated already).
        * This replaces a call to init_threadheap(curtstate, , ,)
        */
   curtstate->Curstring = &rootstring;
   curtstate->Curblock = &rootblock;

   rootstring.Tnext=NULL;
   rootstring.Tprev=NULL;
   rootblock.Tnext=NULL;
   rootblock.Tprev=NULL;

   public_stringregion = NULL;
   public_blockregion = NULL;
#endif                                  /* Concurrent */

#ifndef MultiProgram
   curstring = &rootstring;
   curblock  = &rootblock;
   init_sighandlers();
#endif                                  /* MultiProgram */

#if !COMPILER
   op_tbl = (struct b_proc*)init_op_tbl;
#endif                                  /* !COMPILER */

#endif                                  /* COMPILER && !Concurrent */

   rootstring.size = MaxStrSpace;
   rootblock.size  = MaxAbrSize;

   /*
    * Set default string and block regions to 2% of available memory,
    *  but no more than MaxDefaultRegion: a program that needs more
    *  gets new regions as it goes, and one that does not is spared
    *  touching pages it never needed.
    * Set the default interpreter stack size to (2%/4) of available memory.
    */
   { unsigned long long l, twopercent, region;
     if ((l = memorysize(1))) {
        twopercent = l * 2 / 100;
        region = twopercent < MaxDefaultRegion ? twopercent : MaxDefaultRegion;
        if (rootstring.size < region) rootstring.size = region;
        if (rootblock.size < region) rootblock.size = region;
        if (mstksize < (twopercent / 4) / WordSize) {
           mstksize = (twopercent / 4) / WordSize;
           }
        if (stksize < (twopercent / 100) / WordSize) {
           stksize = (twopercent / 100) / WordSize;
           }
        }
   }

#ifdef Double
   if (sizeof(struct size_dbl) != sizeof(double))
      syserr("Icon configuration does not handle double alignment");
#endif                                  /* Double */

   /*
    * Catch floating-point traps and memory faults.
    */

/*
 * The following code is operating-system dependent [@init.02].  Set traps.
 */

#if PORT
   /* probably needs something */
Deliberate Syntax Error
#endif                                  /* PORT */

#if MSDOS
#if MICROSOFT || TURBO
   signal(SIGFPE, SigFncCast fpetrap);
#endif                                  /* MICROSOFT || TURBO */
#endif                                  /* MSDOS */

#if defined(HAVE_GETRLIMIT) && defined(HAVE_SETRLIMIT) && (WordBits == 64)
   /*
    * Every suspended builtin or operator keeps a C frame live, so the C
    * stack, not the evaluation stack, limits how deeply generators nest.
    * Raise the soft limit for the main C stack and let the kernel grow
    * it on demand.  Linux stops at MainCStackFloor; see MainCStackWanted.
    */
   if (ProcessWide) {
      struct rlimit rl;
      unsigned long want = MainCStackWanted;
      /*
       * rtt parses both sides of a #host test, so want is declared once
       * and Linux only replaces the value.
       */
#host #if defined(__linux__)
      want = MainCStackFloor;
#host #endif                            /* __linux__ */
      if (getrlimit(RLIMIT_STACK, &rl) == 0 &&
          rl.rlim_cur != RLIM_INFINITY && rl.rlim_cur < want) {
         if (rl.rlim_max != RLIM_INFINITY && want > rl.rlim_max) {
            struct rlimit up = rl;
            up.rlim_cur = up.rlim_max = want;
            if (setrlimit(RLIMIT_STACK, &up) == 0)
               want = 0;                /* already applied */
            else
               want = rl.rlim_max;
            }
         if (want != 0 && want > rl.rlim_cur) {
            rl.rlim_cur = want;
            (void)setrlimit(RLIMIT_STACK, &rl);
            }
         }
      }
#endif                                  /* HAVE_GETRLIMIT && HAVE_SETRLIMIT */

#if UNIX
   {
   /*
    * Run segvtrap() on an alternate signal stack, so that it can still
    * report a C stack overflow.  The handler is process-wide and is
    * installed once, for &main.  A worker only gives itself an
    * alternate stack; installing again would replace trap() or the
    * SIG_DFL that ICONCORE asked for.
    */
   segv_thread_init(main_segv_altstack, 1);
   }
   if (ProcessWide)
      signal(SIGFPE, SigFncCast fpetrap);
#elif VMS
   signal(SIGSEGV, SigFncCast segvtrap);
   signal(SIGFPE, SigFncCast fpetrap);
#endif                                  /* UNIX || VMS */

/*
 * End of operating-system specific code.
 */

#if !COMPILER
#ifdef ExecImages
   /*
    * If reloading from a dumped out executable, skip most of init and
    *  just set up the buffer for stderr and do the timing initializations.
    */
   if (dumped)
      goto btinit;
#endif                                  /* ExecImages */
#endif                                  /* COMPILER */

   /*
    * Initialize data that can't be initialized statically.
    */

   datainit();

#if COMPILER
   IntVal(kywd_trc) = trc_init;
#endif                                  /* COMPILER */

#if !COMPILER
   fname = readhdr(name,&hdr);
   if (fname == NULL) {
      error(name, "cannot open interpreter file");
      }
#ifdef UniconLibrary
   embed_past_header = 1;               /* a failure now is not undone */
#endif                                  /* UniconLibrary */

   MakeInt(hdr.trace, &(kywd_trc));

#endif                                  /* COMPILER */

   /*
    * Examine the environment and make appropriate settings.    [[I?]]
    */
   envset();

   /*
    * Convert stack sizes from words to bytes.
    */

   stksize *= WordSize;
   mstksize *= WordSize;

   /*
    * Allocate memory for various regions.
    */
#if COMPILER
   initalloc();
#else                                   /* COMPILER */
#ifdef MultiProgram
   initalloc(hdr.hsize,&rootpstate);
#else                                   /* MultiProgram */
   initalloc(hdr.hsize);
#endif                                  /* MultiProgram */
#endif                                  /* COMPILER */

#if !COMPILER
   /*
    * Establish pointers to icode data regions.         [[I?]]
    */
   endcode = code + hdr.Records;
#ifdef OVLD
    OpTab = (int *)(code + hdr.OPTab);
#endif
   records = (word *)endcode;
   ftabp = (int *)(code + hdr.Ftab);
#ifdef FieldTableCompression
   fo = (int *)(code + hdr.Fo);
   focp = (unsigned char *)(fo);
   fosp = (unsigned short *)(fo);
   if (hdr.FoffWidth == 1) {
      bm = (char *)(focp + hdr.Nfields);
      }
   else if (hdr.FoffWidth == 2) {
      bm = (char *)(fosp + hdr.Nfields);
      }
   else
      bm = (char *)(fo + hdr.Nfields);

   ftabwidth = hdr.FtabWidth;
   foffwidth = hdr.FoffWidth;
   ftabcp = (unsigned char *)(code + hdr.Ftab);
   ftabsp = (unsigned short *)(code + hdr.Ftab);
#endif                                  /* FieldTableCompression */
   fnames = (dptr)(code + hdr.Fnames);
   globals = efnames = (dptr)(code + hdr.Globals);
   gnames = eglobals = (dptr)(code + hdr.Gnames);
   statics = egnames = (dptr)(code + hdr.Statics);
   estatics = (dptr)(code + hdr.Filenms);
   filenms = (struct ipc_fname *)estatics;
   efilenms = (struct ipc_fname *)(code + hdr.linenums);
   ilines = (struct ipc_line *)efilenms;
   elines = (struct ipc_line *)(code + hdr.Strcons);
   strcons = (char *)elines;
   n_globals = eglobals - globals;
   n_statics = estatics - statics;
#endif                                  /* COMPILER */

   /*
    * Allocate stack and initialize &main.
    */

#if COMPILER
   mainhead = (struct b_coexpr *)malloc((msize)sizeof(struct b_coexpr));
#else                                   /* COMPILER */
#ifdef StackCheck
   mainhead = (struct b_coexpr *)malloc((msize)mstksize);
#else                                   /* StackCheck */
   stack = (word *)malloc((msize)mstksize);
   mainhead = (struct b_coexpr *)stack;
#endif                                  /* StackCheck */
#endif                                  /* COMPILER */

   if (mainhead == NULL)
#if COMPILER
      err_msg(305, NULL);
#else                                   /* COMPILER */
      fatalerr(303, NULL);
#endif                                  /* COMPILER */

   mainhead->title = T_Coexpr;
   mainhead->size = 1;                  /* pretend main() does an activation */
   mainhead->id = 1;
   mainhead->nextstk = NULL;
   mainhead->es_tend = NULL;
   mainhead->tvalloc = NULL;
   mainhead->freshblk = nulldesc;       /* &main has no refresh block. */
   mainhead->tvalloc = NULL;
#if COMPILER
   mainhead->es_cslimit = NULL;         /* the system stack has a guard */
#endif                                  /* COMPILER */
#if !COMPILER
   /*
    * With threads, the interpreter registers (sp, pfp, ...) are these
    * fields, and the block comes from malloc().  Clear them: sp stays
    * NULL until the interpreter starts, which tells collect() that
    * initialization is not complete, and allocations before then (the
    * co-expression queues below, say) can call it.
    */
   mainhead->es_sp = NULL;
   mainhead->es_pfp = NULL;
   mainhead->es_efp = NULL;
   mainhead->es_gfp = NULL;
   mainhead->es_ipc.opnd = NULL;
   mainhead->es_ilevel = 0;
#endif                                  /* !COMPILER */
#ifdef StackCheck
   mainhead->es_stack = (word *)(mainhead+1);
#endif                                  /* StackCheck */
                                        /*  This really is a bug. */
#ifdef MultiProgram
   mainhead->program = &rootpstate;
#endif                                  /* MultiProgram */
#if defined(MultiProgram) || ConcurrentCOMPILER
   curtstate->c=mainhead;
#ifdef SoftThreads
   curtstate->owner=mainhead;
   curtstate->c->sthrd_tick = SOFT_THREADS_TSLICE;
#endif                                  /* SoftThreads */
#endif                                  /* MultiProgram || ConcurrentCOMPILER */
#if COMPILER
   mainhead->es_pfp = NULL;
   mainhead->file_name = "";
   mainhead->line_num = 0;
#endif                                  /* COMPILER */

#ifdef CoExpr
   Protect(mainhead->es_actstk = alcactiv(), fatalerr(0,NULL));
   pushact(mainhead, mainhead);
#endif                                  /* CoExpr */

   /*
    * Point &main at the co-expression block for the main procedure and set
    *  k_current, the pointer to the current co-expression, to &main.
    */
   k_main.dword = D_Coexpr;
   BlkLoc(k_main) = (union block *) mainhead;
   k_current = k_main;
   mainhead->status = Ts_Main | Ts_Attached | Ts_Async;

#ifdef Concurrent
   ATOMIC_STORE(thread_call, 0);  /* The thread who requested a GC */
   NARthreads=1;        /* Number of Async Running threads*/

   if (alcce_queues(mainhead) == Failed)
      fatalerr(307, NULL);
#endif                                  /* Concurrent */


#ifdef PthreadCoswitch
/*
 * Allocate a struct context   for the main co-expression.
 */
{
   makesem(mainhead);
   mainhead->thread = pthread_self();
   mainhead->alive = 1;
#ifdef Graphics3D
   mainhead->glbaton[0] = NULL;
#endif                                  /* Graphics3D */
#ifdef Concurrent
   /*
    * This is the first node in the chain. It will be always the first.
    * New nodes will be added to the end of the chain, setting roottstate.prev
    * to point to the last node will make it easy to add at the end. The chain
    * is circular in one direction, backward, but not forward.
    * No need to lock TLS chain since only main is running.
    */
   roottstate.prev = &roottstate;
   roottstate.next = NULL;
   mainhead->isProghead = 1;
   mainhead->tstate = &roottstate;
#endif                                  /* Concurrent */
}
#endif                                  /* PthreadCoswitch */

#if !COMPILER
   /*
    * Read the interpretable code and data into memory.
    */
   if ((strchr((char *)(hdr.config), 'Z'))!=NULL) { /* to decompress */
#if HAVE_LIBZ
      word cbread;
      if ((cbread = gzlongread(code, sizeof(char), (long)hdr.hsize, fname)) !=
           hdr.hsize) {
         fprintf(stderr,"Tried to read %ld bytes of code, got %ld\n",
                (long)hdr.hsize,(long)cbread);
         error(name, "bad icode file");
         }
      gzclose((gzFile)fname);
#else                                   /* HAVE_LIBZ */
      error(name, "this VM can't read compressed icode");
#endif                                  /* HAVE_LIBZ */
      }
   /* Don't need to decompress */
   else  {
      memmove(code, precode, hdr.hsize);
      free(filebuffer);
      fclose(fname);
      }
#endif                                  /* !COMPILER */

   /*
    * Initialize the event monitoring system, if configured.
    */

#ifdef MultiProgram
   EVInit();
#endif                                  /* MultiProgram */

/* this is the end of yonggang's compressed icode else-branch ! */

   /*
    * Check command line for redirected standard I/O.
    *  Assign a channel to the terminal if KeyboardFncs are enabled on VMS.
    */

#if VMS
   redirect(argcp, argv, 0);
#ifdef KeyboardFncs
   assign_channel_to_terminal();
#endif                                  /* KeyboardFncs */
#endif                                  /* VMS */

#if !COMPILER
   /*
    * Resolve references from icode to run-time system.
    */
#ifdef MultiProgram
   resolve(NULL);
#else                                   /* MultiProgram */
   resolve();
#endif                                  /* MultiProgram */
#endif                                  /* COMPILER */

#if !COMPILER
#ifdef ExecImages
btinit:
#endif                                  /* ExecImages */

   {
#define LONGEST_DR_NUM 16
   struct descrip stubarr[2];
   dr_arrays = calloc(LONGEST_DR_NUM, sizeof (struct b_proc *));
   if (dr_arrays == NULL)
      fatalerr(305, NULL);

   longest_dr = LONGEST_DR_NUM;

   MakeStr("__s", 3, &(stubarr[0]));
   MakeStr("__m", 3, &(stubarr[1]));
   stubrec = dynrecord(&emptystr, stubarr, 2);
   stubrec->ndynam = -3; /* oh, let's pretend we're an object */
   }

#endif                                  /* COMPILER */

/*
 * The following code is operating-system dependent [@init.03].  Allocate and
 *  assign a buffer to stderr if possible.
 */

#if PORT
   /* probably nothing */
Deliberate Syntax Error
#endif                                  /* PORT */

#if UNIX || VMS
   if (!ProcessWide)
      ;                                 /* the host's stderr stands */
   else if (noerrbuf)
      setbuf(stderr, NULL);
   else {
      char *buf;

      buf = (char *)malloc((msize)BUFSIZ);
      if (buf == NULL)
         fatalerr(305, NULL);
      setbuf(stderr, buf);
      }
#endif                                  /* UNIX || VMS */

#if MSDOS
   if (noerrbuf)
      setbuf(stderr, NULL);
   else {
#ifndef MSWindows
      char *buf = (char *)malloc((msize)BUFSIZ);
      if (buf == NULL)
         fatalerr(305, NULL);
      setbuf(stderr, buf);
#endif                                  /* MSWindows */
      }
#endif                                  /* MSDOS */

/*
 * End of operating-system specific code.
 */

#ifdef HELPER_THREAD
   init_helper_thread();
#endif                                  /* HELPER_THREAD */

#if NT && (WINVER>=0x0501)
{
    WORD wVersionRequested;
    int err;

    /* Use the MAKEWORD(lowbyte, highbyte) macro declared in Windef.h */
    wVersionRequested = MAKEWORD(2, 2);

    err = WSAStartup(wVersionRequested, &wsaData);
    if (err != 0) {
        /* Tell the user that we could not find a usable */
        /* Winsock DLL.                                  */
        fprintf(stderr, "WSAStartup failed with error: %d\n", err);
    }

    /*
     * Confirm that the WinSock DLL supports 2.2.
     * Note that if the DLL supports versions greater
     * than 2.2 in addition to 2.2, it will still return
     * 2.2 in wVersion since that is the version we
     * requested.
     */

    if (LOBYTE(wsaData.wVersion) != 2 || HIBYTE(wsaData.wVersion) != 2) {
       /* We could not find a usable WinSock DLL */
        fprintf(stderr, "Could not find a usable version of Winsock.dll\n");
        WSACleanup();
    }

/* The Winsock DLL is acceptable. Proceed to use it. */
}

#endif                          /* NT && WINVER<=0x0501 */

   /*
    * Start timing execution.
    */
   millisec();
   }

/*
 * Service routines related to getting things started.
 */

/*
 * Check for environment variables that Icon uses and set system
 *  values as is appropriate.  This is probably done once and pre-threads,
 *  but go ahead and use getenv_r() to allow for reinitialization.
 */
void envset()
   {
   char sbuf[MaxCvtLen+1];
   uword set;
   CURTSTATE();

   if (getenv_r("NOERRBUF", sbuf, MaxCvtLen) == 0)
      noerrbuf++;
   env_int(TRACE, &k_trace, 0, (uword)0);
   env_int(COEXPSIZE, &stksize, 1, (uword)MaxUnsigned);
   env_int("IXSTART", &strroom, 1, (uword)MaxBlock);
   if (strroom < MinAbrSize)
      strroom = MinAbrSize;
   blkroom = strroom;

   /*
    * A region whose size is set here is used whole from the start.
    */
   set = MaxUnsigned;
   env_int(STRSIZE, (word *)&set, 1, (uword)MaxBlock);
   if (set != MaxUnsigned)
      ssize = set;
   if (set != MaxUnsigned && (uword)strroom < set)
      strroom = set;
   set = MaxUnsigned;
   env_int(HEAPSIZE, (word *)&set, 1, (uword)MaxBlock);
#ifndef BSD_4_4_LITE
   env_int(BLOCKSIZE, (word *)&set, 1, (uword)MaxBlock);        /* synonym */
#endif                                  /* BSD_4_4_LITE */
   env_int(BLKSIZE, (word *)&set, 1, (uword)MaxBlock);  /* synonym */
   if (set != MaxUnsigned)
      abrsize = set;
   if (set != MaxUnsigned && (uword)blkroom < set)
      blkroom = set;
   env_int(MSTKSIZE, &mstksize, 1, (uword)MaxUnsigned);
   env_int(QLSIZE, &qualsize, 1, (uword)MaxBlock);
   env_int("IXCUSHION", &memcushion, 1, (uword)100);    /* max 100 % */
   env_int("IXGROWTH", &memgrowth, 1, (uword)10000);    /* max 100x growth */
   env_int("IXLIVE", &memlive, 1, (uword)10000);        /* max 100x live data */
   env_int("IXMORE", &memmore, 1, (uword)MaxBlock);

#ifdef VerifyHeap
   env_int("VRFY", &vrfy, 0, (uword)0); /* Bit significant verify flags */
   env_int("VRFYOP", &vrfyOpCtrl, 0, (uword)0); /* Bit significant verify flags */
#endif                  /* VerifyHeap */

/*
 * The following code is operating-system dependent [@init.04].  Check any
 *  system-dependent environment variables.
 */

#if PORT
   /* nothing to do */
Deliberate Syntax Error
#endif                                  /* PORT */

#if MSDOS || MVS || UNIX || VM || VMS
   /* nothing to do */
#endif                                  /* MSDOS || ... */

/*
 * End of operating-system specific code.
 */

   if ((getenv_r(ICONCORE, sbuf, MaxCvtLen) == 0) && (sbuf[0] != '\0')) {

/*
 * The following code is operating-system dependent [@init.05].  Set trap to
 *  give dump on abnormal termination if ICONCORE is set.
 */

#if PORT
   /* can't handle */
Deliberate Syntax Error
#endif                                  /* PORT */

#if MSDOS
#if TURBO
      signal(SIGFPE, SIG_DFL);
#endif                                  /* TURBO */
#endif                                  /* MSDOS */

#if MVS || VM
      /* Really nothing to do. */
#endif                                  /* MVS || VM */

#if UNIX || VMS
      if (ProcessWide)
         signal(SIGSEGV, SIG_DFL);
#host #if defined(__APPLE__) || defined(__FreeBSD__)
      /*
       * The guard page is SIGBUS on macOS and on FreeBSD, and that
       * handler was installed before ICONCORE was read.  Restore the
       * default for it too, or a stack overflow still skips the core.
       */
      if (ProcessWide)
         signal(SIGBUS, SIG_DFL);
#host #endif
#endif                                  /* UNIX || VMS */

/*
 * End of operating-system specific code.
 */
      dodump++;
      }
   }

/*
 * env_err - print an error mesage about the value of an environment
 *  variable.
 */
static void env_err(char *msg, char *name, char *val)
{
   char msg_buf[100];

   strncpy(msg_buf, msg, 99);
   strncat(msg_buf, ": ", 99 - (int)strlen(msg_buf));
   strncat(msg_buf, name, 99 - (int)strlen(msg_buf));
   strncat(msg_buf, "=", 99 - (int)strlen(msg_buf));
   strncat(msg_buf, val, 99 - (int)strlen(msg_buf));
   error("", msg_buf);
}

/*
 * env_int - get the value of an integer-valued environment variable.
 */
void env_int(char *name, word *variable, int non_neg, uword limit)
{
   char *value, *s, sbuf[MaxCvtLen+1];
   register uword n = 0;
   register uword d;
   int sign = 1;

   if ((getenv_r(name, sbuf, MaxCvtLen) != 0) || (*sbuf == '\0'))
      return;

   value = s = sbuf;
   if (*s == '-') {
      if (non_neg)
         env_err("environment variable out of range", name, value);
      sign = -1;
      ++s;
      }
   else if (*s == '+')
      ++s;
   while (isdigit(*s)) {
      d = *s++ - '0';
      /*
       * See if 10 * n + d > limit, but do it so there can be no overflow.
       */
      if ((d > (uword)(limit / 10 - n) * 10 + limit % 10) && (limit > 0))
         env_err("environment variable out of range", name, value);
      n = n * 10 + d;
      }
   if (*s != '\0')
      env_err("environment variable not numeric", name, value);
   *variable = sign * n;
}

/*
 * Termination routines.
 */

/*
 * Produce run-time error 204 on floating-point traps.
 */

void fpetrap()
   {
   fatalerr(204, NULL);
   }

/*
 * Produce run-time error 320 on ^C interrupts. Not used at present,
 *  since malfunction may occur during traceback.
 */
void inttrap()
   {
   fatalerr(320, NULL);
   }

/*
 * Produce run-time error 302 on segmentation faults.
 */
#if UNIX
/*
 * Catch the signal a stack guard raises, on an alternate stack.
 * macOS and FreeBSD report that guard as SIGBUS, not SIGSEGV.  Called only for
 * &main, and only at startup: the action is process-wide, so a worker
 * must not install it again.  trap() may have registered its own
 * handler, and ICONCORE sets SIG_DFL so the kernel writes a core.
 * Putting segvtrap() back would drop either of those.
 */
static void install_cstack_signals(void)
   {
   struct sigaction sa;

   if (dodump)
      return;
   memset(&sa, 0, sizeof(sa));
   sa.sa_sigaction = segvtrap;
   sa.sa_flags = SA_SIGINFO | SA_ONSTACK;
   sigemptyset(&sa.sa_mask);
   sigaction(SIGSEGV, &sa, NULL);
#host #if defined(__APPLE__) || defined(__FreeBSD__)
   /*
    * A thread that runs off its stack is delivered SIGBUS on macOS and
    * on FreeBSD, not SIGSEGV.  rtt does not define those macros, so the
    * C compiler must see this test: otherwise the handler is omitted
    * and the guard page is an uncaught bus error.
    */
   sigaction(SIGBUS, &sa, NULL);
#host #endif
   }

/*
 * C stack overflow detection.  Running off the end of a thread's C
 * stack raises SIGSEGV, or SIGBUS on macOS, and that signal cannot be
 * handled on the same stack, so every
 * interpreter thread gives segvtrap() an alternate signal stack, and
 * records roughly where its C stack starts.  A fault address just below
 * that start, within the stack size limit, is reported as a stack
 * overflow instead of a memory violation.
 *
 * fatalerr() is not async-signal-safe, and the frame that armed the
 * handler does not stay on the stack, so a stack overflow is reported
 * from the handler with write() and _exit().  interp() usually stops
 * first, via cstack_peril(), while the C stack can still run fatalerr().
 */
struct cstack_info {
   char *top;                           /* near the start of this C stack */
   char *lo;                            /* low end of this C stack, if known */
   int is_main;                         /* non-zero in the &main thread */
   };
/*
 * A C stack address in [cstack_safe_lo, cstack_safe_hi) is above the
 * headroom cstack_peril() keeps, so interp() need not call it there.
 * Both are NULL while the stack's low end is unknown.
 */
#host #ifndef __HAIKU__
__thread char *cstack_safe_lo;
__thread char *cstack_safe_hi;
static __thread struct cstack_info cstack_tls;

static struct cstack_info *cstack_here(void)
   {
   return &cstack_tls;
   }
#host #else
/*
 * Haiku (R1 beta 6): once a process has about 720 threads, a new
 * thread's first use of a __thread variable never returns, and with it
 * everything that waits for the thread.  Nothing else in a threaded
 * build uses one there, so a thread's record is kept under a key
 * instead.  &main, and a thread with no record, use the static one.
 * The safe range is never set, so interp() makes the full check, as
 * it does on macOS.
 */
char *cstack_safe_lo;
char *cstack_safe_hi;
static struct cstack_info cstack_main;
#ifdef Concurrent
static pthread_key_t cstack_key;
static int cstack_key_made;
#endif                                  /* Concurrent */

static struct cstack_info *cstack_here(void)
   {
#ifdef Concurrent
   struct cstack_info *p;
   if (cstack_key_made && (p = pthread_getspecific(cstack_key)) != NULL)
      return p;
#endif                                  /* Concurrent */
   return &cstack_main;
   }
#host #endif

#ifdef Concurrent
static pthread_key_t segv_altstack_key;

/*
 * Thread exit: stop using the signal stack, then free it.
 */
static void segv_altstack_free(void *p)
   {
   stack_t ss;
   memset(&ss, 0, sizeof(ss));
   ss.ss_flags = SS_DISABLE;
   sigaltstack(&ss, NULL);
   free(p);
   }
#endif                                  /* Concurrent */

/*
 * Give the calling thread an alternate signal stack for segvtrap().
 * &main passes a static buffer; other threads pass NULL and get one
 * from malloc(), freed when the thread exits.  The buffer is not placed
 * on the thread's own C stack, which may be small (see spawn()).
 */
void segv_thread_init(char *altstack, int ismain)
   {
   stack_t ss;
   char here;
   struct cstack_info *cs;
   char *stack_hi = NULL;               /* high end of this C stack, if known */

   /*
    * Only &main installs the process-wide handler.  Every thread still
    * needs its own alternate stack, which is what makes segvtrap()
    * runnable when this thread's C stack is exhausted.
    */
   if (ismain && ProcessWide)
      install_cstack_signals();
#host #ifdef __HAIKU__
#ifdef Concurrent
   if (ismain) {
      if (pthread_key_create(&cstack_key, free) == 0)
         cstack_key_made = 1;
      }
   else {
      /*
       * Without a record of its own a thread must not write &main's.
       * It then goes without the checks, and without a signal stack.
       */
      struct cstack_info *p;
      if (!cstack_key_made || (p = calloc(1, sizeof(*p))) == NULL)
         return;
      if (pthread_setspecific(cstack_key, p) != 0) {
         free(p);
         return;
         }
      }
#endif                                  /* Concurrent */
#host #endif
   cs = cstack_here();
   cs->top = &here;
   cs->lo = NULL;
   cs->is_main = ismain;
#host #ifndef __HAIKU__
   cstack_safe_lo = cstack_safe_hi = NULL;
#host #endif
#ifdef Concurrent
   /*
    * spawn() may give this thread a C stack that is not RLIMIT_STACK.
    * The low address is the base of that mapping; the guard page sits
    * just below it.
    */
   {
      void *addr = NULL;
      size_t sz = 0;
#host #if defined(__linux__)
      {
      pthread_attr_t attr;
      extern int pthread_getattr_np(pthread_t, pthread_attr_t *);
      if (pthread_getattr_np(pthread_self(), &attr) == 0) {
         pthread_attr_getstack(&attr, &addr, &sz);
         pthread_attr_destroy(&attr);
         }
      }
#host #endif
#host #if defined(__FreeBSD__)
      {
      pthread_attr_t attr;
      extern int pthread_attr_get_np(pthread_t, pthread_attr_t *);
      /*
       * dst must already be a live attributes object.  An uninitialized
       * one is a wild pointer on current FreeBSD; get_np then writes
       * through it and the thread dies with no error text.
       */
      if (pthread_attr_init(&attr) == 0) {
         if (pthread_attr_get_np(pthread_self(), &attr) == 0)
            pthread_attr_getstack(&attr, &addr, &sz);
         pthread_attr_destroy(&attr);
         }
      }
#host #endif
#host #ifdef __APPLE__
      {
         char *hi = pthread_get_stackaddr_np(pthread_self());
         sz = pthread_get_stacksize_np(pthread_self());
         if (hi != NULL && sz > 0)
            addr = hi - sz;
         /*
          * &here is below the high end.  The real top keeps a fault in
          * this mapping from looking like it is above the stack.
          */
         if (hi != NULL && (cs->top == NULL || hi > cs->top))
            cs->top = hi;
      }
#host #endif
      if (addr != NULL && sz > 0) {
         cs->lo = (char *)addr;
         stack_hi = (char *)addr + sz;
         }
   }
#endif                                  /* Concurrent */
   /*
    * &main's stack grows up to RLIMIT_STACK.  &here is below the high
    * end, so a base computed from the rlimit is a little low;
    * cstack_peril() still stops above the guard when startup has used
    * less than CStackPeril.  pthread_getattr_np() on musl reports only
    * the pages mapped so far, which at startup is far above that limit.
    * Keeping that snapshot makes a deep call, such as the translator
    * walking a class tree, look like a stack overflow, so a mapping
    * above the rlimit base is replaced by the rlimit base.  A mapping
    * that extends below the rlimit is the stack that was really given
    * out: qemu-user maps its whole guest stack at startup and ignores
    * setrlimit(RLIMIT_STACK).  A worker thread's size is not
    * RLIMIT_STACK, so its recorded base is left alone.  An unlimited
    * main stack has no base worth trusting.  An embedding host may load
    * the program from any of its threads, so there the mapping stands.
    */
   if (ismain && ProcessWide) {
      struct rlimit rl;
      char *mapped = cs->lo;
      char *rlim_lo = NULL;

      if (getrlimit(RLIMIT_STACK, &rl) == 0 &&
          rl.rlim_cur != RLIM_INFINITY &&
          rl.rlim_cur < ((uword)1 << 30) &&
          (uword)rl.rlim_cur < (uword)cs->top)
         rlim_lo = cs->top - (uword)rl.rlim_cur;
      if (rlim_lo == NULL)
         cs->lo = NULL;
      else if (mapped != NULL && mapped < rlim_lo)
         cs->lo = mapped;
      else
         cs->lo = rlim_lo;
      }
   /*
    * The same headroom as cstack_peril(), which stays the full check
    * below it and on a co-expression's stack.  On macOS cstack_peril()
    * also asks the thread for its stack, whose low end can be above the
    * one recorded here for &main, so macOS always makes the full check.
    */
#host #if !defined(__APPLE__) && !defined(__HAIKU__)
   if (cs->lo != NULL && cs->lo < cs->top) {
      uword margin = CStackPeril;
      if (margin > (uword)(cs->top - cs->lo) / 4)
         margin = (uword)(cs->top - cs->lo) / 4;
      cstack_safe_lo = cs->lo + margin;
      /*
       * &here is below the frames of the calls that led here.  Where the
       * high end of the stack is known, calls to interp() from those
       * frames need no full check either.
       */
      cstack_safe_hi = (stack_hi > cs->top) ? stack_hi : cs->top;
      }
#host #endif
   if (!ProcessWide)
      return;                           /* the host's signal stacks stand */
#ifdef Concurrent
   if (ismain)
      pthread_key_create(&segv_altstack_key, segv_altstack_free);
   if (altstack == NULL) {
      if ((altstack = malloc(SegvAltStackSize)) == NULL)
         return;
      pthread_setspecific(segv_altstack_key, altstack);
      }
#endif                                  /* Concurrent */
   if (altstack == NULL)
      return;
   ss.ss_sp = altstack;
   ss.ss_size = SegvAltStackSize;
   ss.ss_flags = 0;
   sigaltstack(&ss, NULL);
   }

static int is_cstack_fault(void *addr)
   {
   struct rlimit rl;
   uword lim = (uword)1 << 30;
   char *a = (char *)addr;
   struct cstack_info *cs = cstack_here();

   if (cs->top == NULL || a == NULL || a >= cs->top)
      return 0;
   /*
    * A recorded mapping is the stack this thread actually received,
    * plus the guard page just below it.  Anything still unknown falls
    * back to the process limit.
    */
   if (cs->lo != NULL && cs->lo < cs->top)
      return (uword)(cs->top - a) <=
             (uword)(cs->top - cs->lo) + 1024 * 1024;
   if (getrlimit(RLIMIT_STACK, &rl) == 0 && rl.rlim_cur != RLIM_INFINITY &&
       rl.rlim_cur < lim)
      lim = rl.rlim_cur;
   return (uword)(cs->top - a) <= lim + 1024 * 1024;
   }

/*
 * Non-zero when mark is within the headroom above the low end of this
 * thread's C stack: 301 in &main, 308 in any other thread.  A mark
 * outside [lo, top) is a co-expression stack, which interp() checks
 * separately.  The headroom is at most a quarter of the stack, so a
 * spawn() stack of 64KB can still run.
 */
int cstack_peril(char *mark)
   {
   struct cstack_info *cs = cstack_here();
   char *lo = cs->lo;
   char *top = cs->top;
   uword size, margin;

#host #if defined(__APPLE__) && defined(Concurrent)
   /*
    * Ask this thread for its stack.  rtt does not define __APPLE__, so
    * this stays in the generated C for the compiler to keep or drop.
    * A guard page on macOS is SIGBUS, and it is an uncaught bus error
    * if the overflow is not reported before that page.
    */
   {
      char *hi = pthread_get_stackaddr_np(pthread_self());
      size_t sz = pthread_get_stacksize_np(pthread_self());
      extern int pthread_main_np(void);
      if (hi != NULL && sz > 0 && mark < hi) {
         char *plo = hi - sz;
         size_t pmargin = CStackPeril;
         if (pmargin > sz / 4)
            pmargin = sz / 4;
         if (mark >= plo && (size_t)(mark - plo) < pmargin)
            return pthread_main_np() ? 301 : 308;
         }
   }
#host #endif

   if (lo == NULL || top == NULL || mark == NULL || mark >= top)
      return 0;
   /*
    * A recorded base can sit a little below the guard.  Crossing it is
    * still this stack running out.
    */
   if (mark < lo)
      return ((uword)(lo - mark) < ((uword)1 << 20)) ?
         (cs->is_main ? 301 : 308) : 0;
   size = (uword)(top - lo);
   margin = CStackPeril;
   if (margin > size / 4)
      margin = size / 4;
   if ((uword)(mark - lo) >= margin)
      return 0;
   return cs->is_main ? 301 : 308;
   }

#if COMPILER
/*
 * fpath_add - append dir to FPATH, where pathload() looks for loadfunc()
 *  libraries.  A compiled program calls it with the bin directory of the
 *  Unicon that compiled it, as the interpreter adds the directory of iconx.
 */
void fpath_add(char *dir)
   {
   char *p = getenv("FPATH");
   char *buf = malloc((p ? strlen(p) : 1) + strlen(dir) + 8);

   if (buf == NULL)
      return;
   sprintf(buf, "FPATH=%s %s", (p ? p : "."), dir);
   putenv(buf);                         /* buf is part of the environment */
   }

/*
 * refpath_set - note where the Unicon that compiled this program is, a
 *  path that ends in "/".  Its data files, such as the 3D fonts in
 *  dat/fonts, are there: the build tree of an iconc that was run in
 *  place, the library directory of an installed one.  The interpreter
 *  starts from the location of iconx; a compiled program has no iconx.
 */
char *iconc_refpath = NULL;

void refpath_set(char *dir)
   {
   iconc_refpath = dir;
   }
#endif                                  /* COMPILER */

/*
 * Last resort from segvtrap(), when there is no safe stack to report
 * from.  write() and _exit() are async-signal-safe; fatalerr() is not.
 */
static void cstack_abort(int errnum)
   {
   /*
    * ICONCORE asked for a core.  abort() is async-signal-safe, and
    * the default SIGABRT action writes one.  _exit() would drop it.
    */
   if (dodump)
      abort();
   if (errnum == 301) {
      static const char msg[] = "\nRun-time error 301\n";
      if (write(STDERR_FILENO, msg, sizeof msg - 1) < 0)
         _exit(EXIT_FAILURE);
      }
   else if (errnum == 302) {
      static const char msg[] = "\nRun-time error 302\n";
      if (write(STDERR_FILENO, msg, sizeof msg - 1) < 0)
         _exit(EXIT_FAILURE);
      }
   else {
      static const char msg[] = "\nRun-time error 308\n";
      if (write(STDERR_FILENO, msg, sizeof msg - 1) < 0)
         _exit(EXIT_FAILURE);
      }
   _exit(EXIT_FAILURE);
   }
#endif                                  /* UNIX */

/*
 * Produce run-time error 302 on segmentation faults, or 301/308 if the
 * fault is a C stack overflow in &main or in another thread.
 */
#if UNIX
void segvtrap(int sig, siginfo_t *si, void *uc)
#else                                   /* UNIX */
void segvtrap()
#endif                                  /* UNIX */
   {
   static int n = 0;
   int errnum = 302;

#if UNIX
   /*
    * A fault while a run-time error's traceback is printed, such as the
    * rest of an overflowing stack running out: the error is reported
    * already, and fatalerr() would wait for threads that err_msg() has
    * stopped.
    */
   if (err_tracing) {
      static const char msg[] = "[Traceback failed]\n";
      if (dodump)
         abort();
      if (write(STDERR_FILENO, msg, sizeof msg - 1) < 0)
         _exit(EXIT_FAILURE);
      _exit(EXIT_FAILURE);
      }
   if (si != NULL && is_cstack_fault(si->si_addr))
      cstack_abort(cstack_here()->is_main ? 301 : 308);
#host #if defined(__APPLE__) || defined(__FreeBSD__)
   /*
    * Stack overflow is SIGBUS.  The address is not always in the
    * recorded mapping, and fatalerr() does not fit on the alternate
    * stack.  A second fault is delivered with this signal blocked, so
    * the process dies with "Bus error".  Report the overflow unless
    * the address is clearly somewhere else.
    */
   if (sig == SIGBUS) {
      if (si != NULL && si->si_addr != NULL && cstack_here()->top != NULL &&
          !is_cstack_fault(si->si_addr))
         cstack_abort(302);
      cstack_abort(cstack_here()->is_main ? 301 : 308);
      }
#host #endif
#ifdef Concurrent
   /*
    * A thread the run-time system did not start, such as a renderer
    * thread of a graphics library, has no thread state, and fatalerr()
    * needs one.  Show where the thread was in C and stop here.
    */
   if (TSTATE_GET() == NULL) {
      print_cstack(si != NULL ? si->si_addr : NULL, uc);
      cstack_abort(302);
      }
#endif                                  /* Concurrent */
#endif                                  /* UNIX */

   MUTEX_LOCKID_CONTROLLED(MTX_SEGVTRAP_N);
   if (n != 0) {                        /* only try traceback once */
      fprintf(stderr, "[Traceback failed]\n");
      MUTEX_UNLOCKID(MTX_SEGVTRAP_N);
      exit(1);
      }
   n++;

#if UNIX
   /*
    * With no Unicon frame, the report says only "in startup code": the
    * fault was before main() was called or after it returned.  Show
    * where it was in C.  On Haiku, show it for every fault: a thread
    * may be stopped there by a signal anywhere in the run-time system.
    */
   {
   CURTSTATE_AND_CE();
#host #ifndef __HAIKU__
   if (pfp == NULL)
#host #endif
      print_cstack(si != NULL ? si->si_addr : NULL, uc);
   }
#endif                                  /* UNIX */

   fatalerr(errnum, NULL);
   MUTEX_UNLOCKID(MTX_SEGVTRAP_N);
   }

#ifdef Concurrent
int is_startup_error;
#endif                                  /* Concurrent */

/*
 * error - print error message from s1 and s2; used only in startup code.
 */
void error(char *s1, char *s2)
   {

#ifdef UniconLibrary
   if (embed_startup_error(s1, s2))
      ;                                 /* recorded for the host */
   else
#endif                                  /* UniconLibrary */
   if (!s1)
      fprintf(stderr, "error in startup code\n%s\n", s2);
   else
      fprintf(stderr, "error in startup code\n%s: %s\n", s1, s2);

   fflush(stderr);

#ifdef Concurrent
   is_startup_error = 1;
#endif                                  /* Concurrent */
   if (dodump)
      abort();
   c_exit(EXIT_FAILURE);
   }


/*
 * syserrn - call syserr, but first call perror(s2)
 */
void syserrn(char *s, char *s2)
{
   perror(s2);
   syserr(s);
}

/*
 * syserr - print s as a system error.
 */
void syserr(char *s)
   {
   CURTSTATE_AND_CE();

   fprintf(stderr, "System error");
   if (pfp == NULL)
      fprintf(stderr, " in startup code");
   else {
#if COMPILER
      if (line_info)
         fprintf(stderr, " at line %d in %s", line_num, file_name);
#else                                   /* COMPILER */
      fprintf(stderr, " at line %ld in %s", (long)findline(ipc.opnd),
         findfile(ipc.opnd));
#endif                                  /* COMPILER */
      }
  fprintf(stderr, "\n%s\n", s);

   fflush(stderr);
   if (dodump)
      abort();
#ifdef UniconLibrary
   embed_fatal = 1;                     /* the state is not to be trusted */
#endif                                  /* UniconLibrary */
   c_exit(EXIT_FAILURE);
   }

#if UNIX && defined(HAVE_WORKING_VFORK)
void clear_all_filepids();
#endif

/*
 * c_exit(i) - flush all buffers and exit with status i.
 */
void c_exit(int i)
{

#ifdef ConsoleWindow
#ifdef ScrollingConsoleWin
   char *msg = "Click the \"x\" to close console...";
#else                                   /* ScrollingConsoleWin */
   char *msg = "Strike any key to close console...";
#endif                                  /* ScrollingConsoleWin */
#endif                                  /* ConsoleWindow */

   CURTSTATE_AND_CE();

#ifdef UniconLibrary
   embed_exit(i);                       /* returns outside an embedded call */
#endif                                  /* UniconLibrary */

#if E_Exit
   if (curpstate != NULL)
      EVVal((word)i, E_Exit);
#endif                                  /* E_Exit */
#ifdef MultiProgram
   /*
    * A loaded program is calling c_exit.  Usually this will be due to a
    * runtime error.  Maybe we should just quit now.
    */
   if (curpstate != NULL && curpstate->parent != NULL
       && rt_status == RTSTATUS_NORMAL) {
      struct descrip dummy;
      /*
       * Give parent/EvGet() one cofail; bail if they come back.
       * Used to infinite loop a cofail to the parent here.
       */
      co_chng(parentce(curpstate), NULL, &dummy, A_Cofail, 1);
      }
#endif                                  /* MultiProgram */

#ifdef Concurrent
       /*
        * make sure no other thread is running, we are about to do
        * some cleanup and free memory so it wont be safe to leave
        * any other thread running after this point.
        */
        if (!is_startup_error)
           thread_control(TC_KILLALLTHREADS);
#endif                                  /* Concurrent */

#if (NT || UNIX) && defined(PosixFns)
   tty_restore();
#endif                                  /* (NT || UNIX) && PosixFns */

#if UNIX && defined(HAVE_WORKING_VFORK)
   clear_all_filepids();
#endif

#ifdef UAudio
   uaudio_exit();
#endif                                  /* UAudio */

#ifdef TallyOpt
   {
   int j;

   if (tallyopt) {
      fprintf(stderr,"tallies: ");
      for (j=0; j<16; j++)
         fprintf(stderr," %ld", (long)tallybin[j]);
         fprintf(stderr,"\n");
         }
      }
#endif                                  /* TallyOpt */

   if (k_dump && set_up) {
      fprintf(stderr,"\nTermination dump:\n\n");
      fflush(stderr);
       fprintf(stderr,"co-expression #%ld(%ld)\n",
         (long)BlkD(k_current,Coexpr)->id,
         (long)BlkD(k_current,Coexpr)->size);
      fflush(stderr);
      xdisp(pfp,glbl_argp,k_level,stderr);
      }

#ifdef ConsoleWindow
   /*
    * if the console was used for anything, pause it
    */
   closelog();
   if (ConsoleBinding) {
      char label[256], tossanswer[256];
      struct descrip answer;

      wputstr((wbp)ConsoleBinding, msg, strlen(msg));

      strcpy(tossanswer, "label=");
      strncpy(tossanswer+6, StrLoc(kywd_prog), StrLen(kywd_prog));
      tossanswer[ 6 + StrLen(kywd_prog) ] = '\0';
      strcat(tossanswer, " - execution terminated");
      wattrib((wbp)ConsoleBinding, tossanswer, strlen(tossanswer),
              &answer, tossanswer, sizeof tossanswer);
      waitkey(ConsoleBinding);
      }
/* undo the #define exit c_exit */
#undef exit
#passthru #undef exit

#endif                                  /* ConsoleWindow */

#if defined(MultipleRuns)
   /*
    * Free allocated memory so application can continue.
    */
   xmfree();
#endif                                  /* MultipleRuns */

#if MSDOS /* add others who need to free their resources here */
#ifdef ISQL
   /*
    * close ODBC connections left open
    */
   while (isqlfiles != NULL) {
      dbclose(isqlfiles);
      }
   if (ISQLEnv!=NULL) {
      SQLFreeEnv(ISQLEnv);  /* release ODBC environment */
      }
#endif                                  /* ISQL */
   /*
    * free dynamic record types
    */
#ifdef MultiProgram
   if (curpstate && dr_arrays) {
#else                                   /* MultiProgram */
   if (dr_arrays) {
#endif                                  /* MultiProgram */
      int i, j;
      struct b_proc_list *bpelem, *to_free;
      for(i=0;i<longest_dr;i++) {
         if (dr_arrays[i] != NULL) {
            for(bpelem = dr_arrays[i]; bpelem; ) {
               free(StrLoc(bpelem->this->recname));
               for(j=0;j<bpelem->this->nparam;j++)
                  free(StrLoc(bpelem->this->lnames[j]));
               free(bpelem->this);
               to_free = bpelem;
               bpelem = bpelem->next;
               free(to_free);
               }
            }
         }
      free(dr_arrays);
      }
#endif

#ifdef MSWindows
#ifdef Graphics
   PostQuitMessage(0);
   while (wstates != NULL) pollevent();
#endif                                  /* Graphics  */
#endif                                  /* MSWindows */

#if NT
   if (LstTmpFiles) closetmpfiles();
   if (LOBYTE(wsaData.wVersion) >= 2 || HIBYTE(wsaData.wVersion) >= 2)
      WSACleanup();
#endif

#if TURBO
   flushall();
   _exit(i);
#else                                   /* TURBO */
#ifdef Concurrent
     clean_threads();
    /*pthread_exit(EXIT_SUCCESS);*/
#endif
   exit(i);
#endif                                  /* TURBO */

}


/*
 * err() is called if an erroneous situation occurs in the virtual
 *  machine code.  It is typed as int to avoid declaration problems
 *  elsewhere.
 */
int err()
{
   syserr("call to 'err'\n");
   return 1;            /* unreachable; make compilers happy */
}

/*
 * fatalerr - disable error conversion and call run-time error routine.
 */
 void fatalerr(int n, dptr v)
   {
#ifdef UniconLibrary
   /*
    * In a library call the program goes on, and its other threads
    * share &error: err_msg() is told by embed_noconv() instead.
    */
   if (!embed_fatalerr())
#endif                                  /* UniconLibrary */
   IntVal(kywd_err) = 0;
   err_msg(n, v);
   c_exit(0);           /* unreachable; but makes clang happy */
   }

/*
 * pstrnmcmp - compare names in two pstrnm structs; used for qsort.
 */
 int pstrnmcmp(struct pstrnm *a, struct pstrnm *b)
{
  return strcmp(a->pstrep, b->pstrep);
}

static word unicon_getrandom(void)
{
#ifndef NoRandomize
/*
 * Set the random number seed randomly.
 * This code attempts to use the same algorithm as in ipl/procs/random.icn
 *   &random := map("sSmMhH", "Hh:Mm:Ss", &clock) +
 *    map("YyXxMmDd", "YyXx/Mm/Dd", &date) + &time + 1009 * ncalls
 */
   static AtomicInt ncalls = 0;
   word krandom;
   time_t t;
   struct tm *ct;
#if defined(Concurrent) && !NT
   struct tm ctstruct;
#endif                                  /* Concurrent */

   /*
    * Prefer the operating system's entropy source.  The generator keeps
    * only 31 bits (see rng_step() in rmisc.r), so a wider seed adds
    * nothing.  The mask also keeps &random non-negative, as it has
    * always been.
    */
   if (os_entropy(&krandom, sizeof(krandom)) == 0)
      return (word)((uword)krandom & 0x7FFFFFFFL);

   /*
    * No OS entropy: fall back to the time-based seed.
    */
   time(&t);

/*
 * Use localtime_r if appropriate. It is missing on some Windows compilers,
 * and Windows localtime() was claimed thread-safe by somebody on the
 * internet, so it must be true.
 */
#if defined(Concurrent) && !NT
   ct = localtime_r(&t, &ctstruct);
#else                                   /* Concurrent */
   ct = localtime(&t);
#endif                                  /* Concurrent */

   if (ct == NULL) return 0;
   /* map &clock */
   krandom = ((ct->tm_sec % 10)*10+ct->tm_sec/10)*10+
       ((ct->tm_min % 10)*10+ct->tm_min/10)*10+
       ((ct->tm_hour % 10)*10+ct->tm_hour/10);
   /* + map &date */
   krandom += (((1900+ct->tm_year)*100+ct->tm_mon)*100)+ct->tm_mday ;
#if NT
#define getpid _getpid
#endif
   krandom += getpid();

   /* + map &time */

   krandom += millisec() + 1009 * (ATOMIC_ADD(ncalls, 1) + 1);
   return krandom;
#else                                   /* NoRandomize */
   return 0;
#endif                                  /* NoRandomize */
}

/*
 * datainit - initialize some global variables.
 */
void datainit()
   {
#ifdef MSWindows
   extern FILE *finredir, *fouredir, *ferredir;
#endif                                  /* MSWindows */
   CURTSTATE();

   /*
    * Initializations that cannot be performed statically (at least for
    * some compilers).                                  [[I?]]
    */

#ifdef MultiProgram
   k_errout.title = T_File;
   k_input.title = T_File;
   k_output.title = T_File;
#endif                                  /* MultiProgram */

#ifdef Concurrent
   /*
    * Each standard file needs a mutex of its own.  Left at 0 they would
    * all share one, and a thread writing &output would wait for a lock
    * taken on &errout.
    */
   k_errout.mutexid = get_mutex(&rmtx_attr);
   k_input.mutexid = get_mutex(&rmtx_attr);
   k_output.mutexid = get_mutex(&rmtx_attr);
#endif                                  /* Concurrent */

#ifdef MSWindows
   if (ferredir != NULL)
      k_errout.fd.fp = ferredir;
   else
#endif                                  /* MSWindows */
   k_errout.fd.fp = stderr;
   MakeStr("&errout", 7, &k_errout.fname);
#ifdef ConsoleWindow
   if (!(ConsoleFlags & StdErrRedirect))
      k_errout.status = Fs_Write | Fs_Window;
   else
#endif                                  /* Console Window */
      k_errout.status = Fs_Write;

#ifdef MSWindows
   if (finredir != NULL)
      k_input.fd.fp = finredir;
   else
#endif                                  /* MSWindows */
   if (k_input.fd.fp == NULL)
      k_input.fd.fp = stdin;
#if NT
   nt_read_binary(k_input.fd.fp);
#endif                                  /* NT */
   MakeStr("&input", 6, &k_input.fname);
#ifdef ConsoleWindow
   if (!(ConsoleFlags & StdInRedirect))
      k_input.status = Fs_Read | Fs_Window;
   else
#endif                                  /* Console Window */
      k_input.status = Fs_Read;

#ifdef MSWindows
   if (fouredir != NULL)
      k_output.fd.fp = fouredir;
   else
#endif                                  /* MSWindows */
   if (k_output.fd.fp == NULL)
      k_output.fd.fp = stdout;
   MakeStr("&output", 7, &k_output.fname);
#ifdef ConsoleWindow
   if (!(ConsoleFlags & StdOutRedirect))
      k_output.status = Fs_Write | Fs_Window;
   else
#endif                                  /* Console Window */
      k_output.status = Fs_Write;

   IntVal(kywd_pos) = 1;
   IntVal(kywd_ran) = unicon_getrandom();

   MakeStr(prog_name, strlen(prog_name), &kywd_prog);
   MakeStr("", 0, &k_subject);

   MakeStr(" ", 1, &blank);
   MakeStr("", 0, &emptystr);
   BlkLoc(nullptr) = (union block *)NULL;
   MakeStr("abcdefghijklmnopqrstuvwxyz", 26, &lcase);
   MakeStr("r", 1, &letr);
   IntVal(nulldesc) = 0;
   k_errorvalue = nulldesc;
   IntVal(onedesc) = 1;
   MakeStr("ABCDEFGHIJKLMNOPQRSTUVWXYZ", 26, &ucase);
   IntVal(zerodesc) = 0;

#ifdef MultiProgram
   /*
    *  Initialization needed for event monitoring
    */
   Kcset(&csetdesc);
#ifdef DescriptorDouble
   rzerodesc.vword.realval = 0.0;
#else                                   /* DescriptorDouble */
   BlkLoc(rzerodesc) = (union block *)&realzero;
#endif                                  /* DescriptorDouble */
#endif                                  /* MultiProgram */

#ifndef Concurrent
   maps2 = nulldesc;
   maps3 = nulldesc;
#endif /* Concurrent */

#if !COMPILER
   qsort((char *)pntab, pnsize, sizeof(struct pstrnm),
         (QSortFncCast)pstrnmcmp);

#ifdef MultipleRuns
   /*
    * Initializations required for repeated program runs
    */
                                        /* In this module:      */
   k_level = 0;                         /* &level */
   k_patindex = 0;
   k_errornumber = 0;                   /* &errornumber */
   k_errortext = emptystr;                      /* &errortext */
   currend = NULL;                      /* current end of memory region */
   mstksize = MStackSize;               /* initial size of main stack */
   stksize = StackSize;                 /* co-expression stack size */
   ssize = MaxStrSpace;                 /* initial string space size (bytes) */
   abrsize = MaxAbrSize;                /* initial size of allocated block
                                             region (bytes) */
   qualsize = QualLstSize;              /* size of quallist for fixed regions */

   dodump = 0;                          /* produce dump on error */

#ifdef ExecImages
   dumped = 0;                          /* This is a dumped image. */
#endif                                  /* ExecImages */

                                        /* In module interp.r:  */
   pfp = 0;                             /* Procedure frame pointer */
   sp = NULL;                           /* Stack pointer */

                                        /* In module rmemmgt.r: */
   coexp_ser = 2;
   list_ser = 1;
   intern_list_ser = -1;
   set_ser = 1;
   table_ser = 1;

   coll_stat = 0;
   coll_str = 0;
   coll_blk = 0;
   coll_tot = 0;

                                        /* In module time.c: */
   first_time = 1;

#endif                                  /* MultipleRuns */
#endif                                  /* COMPILER */

   }

#ifdef MultiProgram

void init_progstate(struct progstate *pstate){

   init_sighandlers(pstate);

   pstate->parent= NULL;
   pstate->parentdesc= nulldesc;

   pstate->valuemask= nulldesc;
   pstate->eventmask= nulldesc;
   pstate->eventcount = zerodesc;
   pstate->eventcode= nulldesc;
   pstate->eventval = nulldesc;
   pstate->eventsource = nulldesc;

   pstate->Kywd_err = zerodesc;
   pstate->Lacks = NULL;

#ifdef Graphics
   pstate->AmperX = zerodesc;
   pstate->AmperY = zerodesc;
   pstate->AmperRow = zerodesc;
   pstate->AmperCol = zerodesc;
   pstate->AmperInterval = zerodesc;
   pstate->LastEventWin = nulldesc;
   pstate->Kywd_xwin[XKey_Window] = nulldesc;
#endif                                  /* Graphics */

   pstate->Coexp_ser = 2;
   pstate->List_ser = 1;
   pstate->Intern_list_ser = -1;
#ifdef PatternType
   pstate->Pat_ser = 1;
#endif                                  /* PatternType */
   pstate->Set_ser = 1;
   pstate->Table_ser = 1;

#passthru #undef cnv_int
#passthru #undef cnv_real
#passthru #undef cnv_str
#passthru #undef alcfile
#passthru #undef alcreal
#passthru #undef alcstr
#passthru #undef alclist_raw

#ifdef PatternType
   pstate->Alcpattern = alcpattern_0;
   pstate->Alcpelem = alcpelem_0;
   pstate->Cnvpattern = cnv_pattern_0;
   pstate->Internalmatch = internal_match_0;
#endif                                  /* PatternType */

#ifdef Arrays
   pstate->Cprealarray = cprealarray_0;
   pstate->Cpintarray = cpintarray_0;
#endif                                  /* Arrays */

   pstate->Cplist = cplist_0;
   pstate->Cpset = cpset_0;
   pstate->Cptable = cptable_0;
   pstate->EVstralc = EVStrAlc_0;
   pstate->Interp = interp_0;
   ATOMIC_STORE(pstate->attention, 0);
#if !HAVE_PROFIL
   pstate->Tick_polls = pstate->Tick_gap = 1;
   pstate->Tick_time = -1;
#endif                                  /* !HAVE_PROFIL */
   pstate->Cnvcset = cnv_cset_0;
   pstate->Cnvint = cnv_int;
   pstate->Cnvreal = cnv_real;
   pstate->Cnvstr = cnv_str;
   pstate->Cnvtcset = cnv_tcset_0;
   pstate->Cnvtstr = cnv_tstr_0;
   pstate->Deref = deref_0;
#ifdef LargeInts
   pstate->Alcbignum = alcbignum_0;
#endif                                  /* LargeInts */
   pstate->Alccset = alccset_0;
#ifdef UniconUnicode
   pstate->Alccset_n = alccset_n_0;
#endif                                  /* UniconUnicode */
   pstate->Alcfile = alcfile;
   pstate->Alchash = alchash_0;
   pstate->Alcsegment = alcsegment_0;
   pstate->Alclist_raw = alclist_raw;
   pstate->Alclist = alclist_0;
   pstate->Alclstb = alclstb_0;
#ifndef DescriptorDouble
   pstate->Alcreal = alcreal;
#endif                                  /* DescriptorDouble */
   pstate->Alcrecd = alcrecd_0;
   pstate->Alcrefresh = alcrefresh_0;
   pstate->Alcselem = alcselem_0;
   pstate->Alcstr = alcstr;
   pstate->Alcsubs = alcsubs_0;
   pstate->Alctelem = alctelem_0;
   pstate->Alctvtbl = alctvtbl_0;
   pstate->Deallocate = deallocate_0;
   pstate->Reserve = reserve_0;
}

/*
 * Initialize a loaded program.  Unicon programs will have an
 * interesting icodesize; non-Unicon programs will send a fake
 * icodesize (nonzero, perhaps good if longword-aligned) to alccoexp.
 */
struct b_coexpr *initprogram(word icodesize, word stacksize,
                             word stringsiz, word blocksiz)
{
   struct b_coexpr *coexp = alccoexp(icodesize, stacksize);
   struct progstate *pstate = NULL;
   struct threadstate *tstate = NULL;

   if (coexp == NULL) return NULL;
   pstate = coexp->program;
   tstate = pstate->tstate;
   tstate->c = coexp;
   tstate->pstate = pstate;
   tstate->Stack = (word *)((char *)(tstate+1) + icodesize);
   tstate->Stackend = (word *)(((char *)(tstate->Stack)) + (stacksize/2));

   coexp->es_stack = tstate->Stack;
   coexp->es_stackend = tstate->Stackend;

   /*
    * Initialize values.
    */
   pstate->hsize = icodesize;

   init_progstate(pstate);

   init_threadstate(tstate);
   pstate->Kywd_time_elsewhere = millisec();
   pstate->Kywd_time_out = 0;
   pstate->Mainhead= ((struct b_coexpr *)pstate)-1;
   pstate->K_main.dword = D_Coexpr;
   BlkLoc(pstate->K_main) = (union block *) pstate->Mainhead;

   {
   int idr;
   pstate->Dr_arrays = calloc(LONGEST_DR_NUM, sizeof (struct b_proc *));
   if (pstate->Dr_arrays == NULL)
      fatalerr(305, NULL);
   for(idr=0; idr<LONGEST_DR_NUM; idr++)
      pstate->Dr_arrays[idr]=NULL;
   pstate->Longest_dr = LONGEST_DR_NUM;
   }

   pstate->stringtotal = pstate->blocktotal =
   pstate->colltot     = pstate->collstat   =
   pstate->collstr     = pstate->collblk    = 0;

#ifdef Concurrent
   init_threadheap(tstate, blocksiz, stringsiz, pstate);
   pstate->stringregion = tstate->Curstring;
   pstate->blockregion  = tstate->Curblock;
#else
   pstate->stringregion = (struct region *)malloc(sizeof(struct region));
   pstate->blockregion  = (struct region *)malloc(sizeof(struct region));
   pstate->stringregion->size = stringsiz;
   pstate->blockregion->size = blocksiz;

   /*
    * the local program region list starts out with this region only
    */
   pstate->stringregion->prev = NULL;
   pstate->blockregion->prev = NULL;
   pstate->stringregion->next = NULL;
   pstate->blockregion->next = NULL;

   /*
    * the global region list links this region after curpstate's
    */
   pstate->stringregion->Gprev = curpstate->stringregion;
   pstate->blockregion->Gprev = curpstate->blockregion;
   pstate->stringregion->Gnext = curpstate->stringregion->Gnext;
   pstate->blockregion->Gnext = curpstate->blockregion->Gnext;
   if (curpstate->stringregion->Gnext)
      curpstate->stringregion->Gnext->Gprev = pstate->stringregion;
   curpstate->stringregion->Gnext = pstate->stringregion;
   if (curpstate->blockregion->Gnext)
      curpstate->blockregion->Gnext->Gprev = pstate->blockregion;
   curpstate->blockregion->Gnext = pstate->blockregion;

   initalloc(0, pstate);
#endif                                  /* Concurrent */

   return coexp;
}

/*
 * Given a pointer into icode, tell which program it came from.
 * At present this is a linear search of loaded programs in a
 * link list. For performance scalability, the link list should
 * be replaced by a sorted array so this routine can use binary search.
 */
struct progstate * findicode(word *opnd)
{
   struct progstate *p = NULL;

   for (p = &rootpstate; p != NULL; p = PROGRAM_NEXT(p)) {
      if (InRange(p->Code, opnd, p->Ecode)) {
         return p;
         }
      }
   syserr("unidentified inter-program icode\n");
   return p; /* avoid spurious warning message */
}

/*
 * loadicode - initialize memory particular to a given icode file
 */
struct b_coexpr
*loadicode(char *name, C_integer bs, C_integer ss, C_integer stk)
   {
   struct b_coexpr *coexp;
   struct progstate *pstate;
   struct header hdr;
   FILE *fname = NULL;

   /*
    * open the icode file and read the header
    */
   fname = readhdr(name,&hdr);
   if (fname == NULL)
       return NULL;

   /*
    * Allocate memory for icode, the struct that describes it, and the
    * memory regions as follows.
    *
    * ----------------------
    * | struct b_coexpr    |
    * ----------------------
    * | struct progstate   |
    * -  -  -  -  -  -  -  -
    * | struct threadstate |
    * ----------------------
    * | icode              |
    * ----------------------
    * | stack              |
    * ----------------------
    */
   Protect(coexp = initprogram(hdr.hsize, stk, ss, bs),
    {fprintf(stderr,"can't malloc new icode region\n");c_exit(EXIT_FAILURE);});

   pstate = coexp->program;
   pstate->tstate->K_current.dword = D_Coexpr;
   BlkLoc(pstate->tstate->K_current) = (union block *)coexp;

   MakeInt(hdr.trace, &(pstate->Kywd_trc));

   /*
    * might want to override from TRACE environment variable here.
    */

   /*
    * Establish pointers to icode data regions.         [[I?]]
    */
   pstate->Code    = ((char *)(pstate + 1));
   pstate->Ecode    = (char *)(pstate->Code + hdr.Records);
   pstate->Records = (word *)(pstate->Code + hdr.Records);
   pstate->Ftabp   = (int *)(pstate->Code + hdr.Ftab);
#ifdef FieldTableCompression
   pstate->Fo = (int *)(pstate->Code + hdr.Fo);
   pstate->Focp =   (unsigned char *)(pstate->Fo);
   pstate->Fosp =   (unsigned short *)(pstate->Fo);
   pstate->Foffwidth = hdr.FoffWidth;
   if (hdr.FoffWidth == 1) {
      pstate->Bm = (char *)(pstate->Focp + hdr.Nfields);
      }
   else if (hdr.FoffWidth == 2) {
      pstate->Bm = (char *)(pstate->Fosp + hdr.Nfields);
      }
   else
      pstate->Bm = (char *)(pstate->Fo + hdr.Nfields);
   pstate->Ftabwidth= hdr.FtabWidth;
   pstate->Foffwidth = hdr.FoffWidth;
   pstate->Ftabcp   = (unsigned char *)(pstate->Code + hdr.Ftab);
   pstate->Ftabsp   = (unsigned short *)(pstate->Code + hdr.Ftab);
#endif                                  /* FieldTableCompression */
   pstate->Fnames  = (dptr)(pstate->Code + hdr.Fnames);
   pstate->Globals = pstate->Efnames = (dptr)(pstate->Code + hdr.Globals);
   pstate->Gnames  = pstate->Eglobals = (dptr)(pstate->Code + hdr.Gnames);
   pstate->NGlobals = pstate->Eglobals - pstate->Globals;
   pstate->Statics = pstate->Egnames = (dptr)(pstate->Code + hdr.Statics);
   pstate->Estatics = (dptr)(pstate->Code + hdr.Filenms);
   pstate->NStatics = pstate->Estatics - pstate->Statics;
   pstate->Filenms = (struct ipc_fname *)(pstate->Estatics);
   pstate->Efilenms = (struct ipc_fname *)(pstate->Code + hdr.linenums);
   pstate->Ilines = (struct ipc_line *)(pstate->Efilenms);
   pstate->Elines = (struct ipc_line *)(pstate->Code + hdr.Strcons);
   pstate->Strcons = (char *)(pstate->Elines);

   /*
    * Read the interpretable code and data into memory.
    */

   if ((strchr((char *)(hdr.config), 'Z'))!=NULL) { /* to decompress */
#if HAVE_LIBZ
      word cbread;
      if ((cbread = gzlongread(pstate->Code, sizeof(char), (long)hdr.hsize, fname))
           != hdr.hsize) {
         fprintf(stderr,"Tried to read %ld bytes of code, got %ld\n",
                (long)hdr.hsize,(long)cbread);
         error(name, "can't read interpreter code");
         }
      gzclose((gzFile)fname);
#else                                   /* HAVE_LIBZ */
        error(name, "this VM can't read compressed icode");
#endif                                  /* HAVE_LIBZ */
      }
   /* Don't need to decompress */
   else  {
      memmove(pstate->Code, precode, hdr.hsize);
      free(filebuffer);
      fclose(fname);
      }

   /*
    * Resolve references from icode to run-time system.
    * The first program has this done in icon_init after
    * initializing the event monitoring system.
    */
   resolve(pstate);

   return coexp;
   }

/*
 * To which program does arbitrary icode address p belong?
 *
 * For now, walk through the co-expression block list, looking for
 * programs that way.  Needs to be optimized; at the very least it
 * would be easy to build a sorted array of the programs' addresses
 * and do binary search.
 */
struct progstate *findprogramforblock(union block *p)
{
   struct b_coexpr *ce;
   struct progstate *tmpp;
   extern struct b_proc *stubrec;
   MUTEX_LOCKID(MTX_STKLIST);
   ce = stklist;
   while (ce != NULL) {
      tmpp = ce->program;
      if (InRange(tmpp->Code, p, tmpp->Elines)) {
         MUTEX_UNLOCKID(MTX_STKLIST);
         return tmpp;
         }
      ce = ce->nextstk;
      }
   MUTEX_UNLOCKID(MTX_STKLIST);
   return NULL;
}

#endif                                  /* MultiProgram */
