/*
 * embed.c -- the run-time system as a library: the functions declared
 *  in unicon.h.
 *
 * The library holds one program.  Its values reach the host as handles,
 * slots in a table the garbage collector marks, so a value stays alive
 * and its handle stays valid while the host holds it.
 *
 * A host thread counts as a thread of the program only while it is in
 * a library call; between calls it is counted out (RtoutHost), as a
 * thread is during a blocking system call, so the program's own threads
 * and garbage collections never wait for it.  A host thread that the
 * runtime has not seen gets a thread state and an evaluation stack of
 * its own on its first call.
 *
 * Each call sets up a boundary (setjmp).  A run-time error that is not
 * converted to failure, or a call of exit() or stop(), returns to the
 * boundary through the hooks embed_error() and embed_exit(), which
 * err_msg() and c_exit() call in this build.
 */

#define COMPILER 0
#include "../h/rt.h"

#define UNICON_BUILDING_LIBRARY
#include "unicon.h"

extern int mterm;
extern int set_up;
void tlschain_add(struct threadstate *tstate, struct b_coexpr *cp);
void tlschain_unlink(struct threadstate *tstate);

int embed_signals = 0;          /* install the runtime's signal handlers */
int embed_fatal = 0;            /* a system error: end the process */
int embed_past_header = 0;      /* loading went past the icode header */

/*
 * Library state.
 */
#define LibNone   0             /* before unicon_init() */
#define LibReady  1             /* runtime started, no program yet */
#define LibLoaded 2             /* a program is loaded */
#define LibBroken 3             /* loading failed part way */

static int lib_state = LibNone;
static int lib_quiet = 0;
static char *lib_progname = "unicon";
static pthread_mutex_t lib_mutex = PTHREAD_MUTEX_INITIALIZER;
static pthread_key_t et_key;

/*
 * The program, as the host sees it.
 */
struct unicon_progstate {
   char *path;
   };
static struct unicon_progstate the_program;

/*
 * Handles.  The table grows in chunks that never move, so a handle's
 * address stays fixed.  Slots in use are marked by the collector
 * (embed_each_value()); a slot's text fields are C copies made on
 * request.
 */
struct unicon_handle {
   struct descrip d;            /* the value */
   char *str;                   /* unicon_getstring() text, or NULL */
   size_t len;
   char *img;                   /* unicon_image() text, or NULL */
   char *typ;                   /* unicon_type() text, or NULL */
   struct oldtext *old;         /* replaced texts, kept until release */
   struct unicon_handle *next;  /* next free slot */
   int used;
   };

/*
 * A text given to the host stays valid until its handle is released,
 * so a text that a later read replaces is kept here until then.
 */
struct oldtext {
   struct oldtext *next;
   char *s;
   };

#define HandleChunk 256
struct handle_chunk {
   struct handle_chunk *next;
   struct unicon_handle h[HandleChunk];
   };

static struct handle_chunk *chunks;
static struct unicon_handle *free_handles;
static pthread_mutex_t handle_mutex = PTHREAD_MUTEX_INITIALIZER;

/*
 * Per host thread.
 */
struct embed_thread {
   struct threadstate *ts;      /* its thread state, once it has one */
   struct b_coexpr *ce;         /* the block embed_attach() made, or NULL */
   jmp_buf *boundary;           /* innermost call's boundary, or NULL */
   int depth;                   /* nested library calls */
   int inerror;                 /* an error is ending the call */
   int suspended;               /* ... and err_msg() stopped the threads */
   int status;                  /* outcome of the last call */
   int errnum;
   char *errtext;
   struct unicon_handle *errval;
   int exitstatus;
   };

/*
 * The registers of the thread's evaluation, saved at a boundary.
 */
struct embed_regs {
   struct b_coexpr *r_ce;
   struct descrip r_kcur;
   struct tend_desc *r_tend;
   struct pf_marker *r_pfp;
   struct ef_marker *r_efp;
   struct gf_marker *r_gfp;
   inst r_ipc, r_oldipc;
   word r_ilevel;
   word *r_sp;
   int r_lastop;
   word *r_stack, *r_stackend;
   dptr r_glbl_argp, r_xargp, r_field_argp;
   int r_xnargs;
   word r_klevel;
   word r_kpos;
   };

static void set_status(struct embed_thread *et, int status, int errnum,
                       char *text);

/*
 * embed_thread_get - this host thread's record, made on first use.
 */
static struct embed_thread *embed_thread_get(void)
   {
   struct embed_thread *et = pthread_getspecific(et_key);
   if (et == NULL) {
      et = calloc(1, sizeof(*et));
      if (et == NULL)
         return NULL;
      pthread_setspecific(et_key, et);
      }
   return et;
   }

/*
 * new_handle - a handle for *dp.  The thread must be in the runtime.
 */
static struct unicon_handle *new_handle(dptr dp)
   {
   struct unicon_handle *h;
   int i;

   pthread_mutex_lock(&handle_mutex);
   if (free_handles == NULL) {
      struct handle_chunk *c = calloc(1, sizeof(struct handle_chunk));
      if (c == NULL) {
         pthread_mutex_unlock(&handle_mutex);
         return NULL;
         }
      for (i = HandleChunk - 1; i >= 0; i--) {
         c->h[i].next = free_handles;
         free_handles = &c->h[i];
         }
      c->next = chunks;
      chunks = c;
      }
   h = free_handles;
   free_handles = h->next;
   h->d = *dp;
   h->str = h->img = h->typ = NULL;
   h->old = NULL;
   h->len = 0;
   h->next = NULL;
   h->used = 1;
   pthread_mutex_unlock(&handle_mutex);
   return h;
   }

static void free_handle(struct unicon_handle *h)
   {
   pthread_mutex_lock(&handle_mutex);
   if (h->used) {
      free(h->str);
      free(h->img);
      free(h->typ);
      while (h->old != NULL) {
         struct oldtext *o = h->old;
         h->old = o->next;
         free(o->s);
         free(o);
         }
      h->str = h->img = h->typ = NULL;
      h->d = nulldesc;
      h->used = 0;
      h->next = free_handles;
      free_handles = h;
      }
   pthread_mutex_unlock(&handle_mutex);
   }

/*
 * keep_text - make s, of len bytes, the text in *slot of h, and return
 *  the text the host gets.  An equal text already there is kept, and s
 *  freed; a different one stays valid until h is released.  *lenslot,
 *  if given, holds the slot's length; else the slot's text has no NUL.
 */
static char *keep_text(struct unicon_handle *h, char **slot, size_t *lenslot,
                       char *s, size_t len)
   {
   char *rv;
   struct oldtext *o;
   size_t oldlen = 0;

   pthread_mutex_lock(&handle_mutex);
   if (*slot != NULL)
      oldlen = (lenslot != NULL) ? *lenslot : strlen(*slot);
   if (*slot != NULL && oldlen == len && !memcmp(*slot, s, len)) {
      free(s);
      rv = *slot;
      }
   else {
      if (*slot != NULL) {
         if ((o = malloc(sizeof(*o))) != NULL) {
            o->s = *slot;
            o->next = h->old;
            h->old = o;
            }
         /* else the old text is lost, but stays valid */
         }
      *slot = rv = s;
      if (lenslot != NULL)
         *lenslot = len;
      }
   pthread_mutex_unlock(&handle_mutex);
   return rv;
   }

/*
 * embed_each_value - apply f to every value a handle holds.  The
 *  collector calls this with every other thread counted out.
 */
void embed_each_value(void (*f)(dptr))
   {
   struct handle_chunk *c;
   int i;

   for (c = chunks; c != NULL; c = c->next)
      for (i = 0; i < HandleChunk; i++)
         if (c->h[i].used)
            (*f)(&c->h[i].d);
   }

/*
 * embed_attach - give a host thread the runtime has not seen a thread
 *  state, with an evaluation stack and heap regions of its own.  The
 *  evaluation stack is as large as &main's, since the thread runs on its
 *  own C stack.  The thread is counted out when this returns.
 */
static struct threadstate *embed_attach(struct embed_thread *et)
   {
   struct threadstate *ts;
   struct b_coexpr *ce;
   word size;
   unsigned long avail;

   INC_NARTHREADS_CONTROLLED;
   ts = calloc(1, sizeof(struct threadstate));
   ce = calloc(1, sizeof(struct b_coexpr) + (msize)mstksize);
   if (ts == NULL || ce == NULL) {
      free(ts);
      free(ce);
      DEC_NARTHREADS;
      return NULL;
      }

   TSTATE_SET(ts);
   init_threadstate(ts);
   ts->c = ce;
#ifdef MultiProgram
   ts->pstate = curpstate;
#endif                                  /* MultiProgram */

   ce->title = T_Coexpr;
   SERIAL_LOCK(MTX_COEXP_SER);
   ce->id = NEXT_SERIAL(coexp_ser);
   SERIAL_UNLOCK(MTX_COEXP_SER);
   ce->status = Ts_Thread | Ts_Attached | Ts_Async;
   ce->Lastop = 0;
   ce_noqueues(ce);
   ce->program = curpstate;
   ce->es_tend = NULL;
   ce->es_actstk = NULL;
   ce->thread = pthread_self();
   ce->alive = 1;
   ce->have_thread = 1;

   /*
    * Initial heap regions as alccoexp() sizes them for a new thread.
    */
   avail = memorysize(1);
   size = avail * 0.005;
   if (size < MinAbrSize)
      size = MinAbrSize;
   ce->ini_blksize = size;
   ce->ini_ssize = (size < MinStrSpace) ? MinStrSpace : size;

   /*
    * The evaluation stack follows the block, as in a co-expression.
    */
   ce->es_stack = (word *)(ce + 1);
   ce->es_stackend = (word *)
      ((word)((char *)(ce + 1) + mstksize) &~((word)WordSize*StackAlign-1));
   ce->es_argp = NULL;

   init_threadheap(ts, ce->ini_blksize, ce->ini_ssize, NULL);

   {
   CURTSTATE_AND_CE();
   stack = ce->es_stack;
   stackend = ce->es_stackend;
   glbl_argp = NULL;
   k_current.dword = D_Coexpr;
   BlkLoc(k_current) = (union block *)ce;
   k_level = 0;

   /*
    * The base frame, as &main has: failure there reaches an Op_Quit.
    */
   sp = stack;
   efp = (struct ef_marker *)sp;
   efp->ef_failure.op = &mterm;
   efp->ef_gfp = 0;
   efp->ef_efp = 0;
   efp->ef_ilevel = 1;
   sp += Wsizeof(*efp) - 1;
   gfp = 0;
   pfp = 0;
   ilevel = 0;
   ipc.opnd = NULL;
   tend = NULL;
   }

   tlschain_add(ts, ce);
   MUTEX_LOCKID(MTX_STKLIST);
   ce->nextstk = stklist;
   stklist = ce;
   MUTEX_UNLOCKID(MTX_STKLIST);

#if UNIX
   segv_thread_init(NULL, 0);           /* this thread's C stack bounds */
#endif                                  /* UNIX */

   ts->Rtout = RtoutHost;
   et->ce = ce;
   DEC_NARTHREADS;
   return ts;
   }

/*
 * embed_detach - the end of a host thread: free its record, and give
 *  back what embed_attach() gave it.  Its heap regions go to the public
 *  lists and it leaves the TLS chain, as a thread of the program does
 *  when it ends; its co-expression block and thread state are freed
 *  when a collection finds the block unused.
 */
static void embed_detach(void *p)
   {
   struct embed_thread *et = p;
   struct threadstate *ts = et->ts;

   if (et->ce != NULL && ts != NULL && et->depth == 0) {
      struct b_coexpr *ce = et->ce;
      TSTATE_SET(ts);
      {
      CURTSTATE();
      INC_NARTHREADS_CONTROLLED;
      ts->Rtout = 0;
      if (ts->Curblock != NULL) {
         MUTEX_LOCKID_CONTROLLED(MTX_PUBLICBLKHEAP);
         swap2publicheap(ts->Curblock, NULL, &public_blockregion);
         MUTEX_UNLOCKID(MTX_PUBLICBLKHEAP);
         }
      if (ts->Curstring != NULL) {
         MUTEX_LOCKID_CONTROLLED(MTX_PUBLICSTRHEAP);
         swap2publicheap(ts->Curstring, NULL, &public_stringregion);
         MUTEX_UNLOCKID(MTX_PUBLICSTRHEAP);
         }
      if (et->errval != NULL) {
         free_handle(et->errval);
         et->errval = NULL;
         }
      MUTEX_LOCKID(MTX_TLS_CHAIN);
      MUTEX_LOCKID(MTX_STRINGTOTAL);
      MUTEX_LOCKID(MTX_BLOCKTOTAL);
      tlschain_unlink(ts);
      MUTEX_UNLOCKID(MTX_BLOCKTOTAL);
      MUTEX_UNLOCKID(MTX_STRINGTOTAL);
      MUTEX_UNLOCKID(MTX_TLS_CHAIN);
      ce->es_tend = NULL;
      ce->have_thread = 0;
      ce->alive = -1;
      DEC_NARTHREADS;
      }
      TSTATE_SET(NULL);
      }
   free(et->errtext);
   free(et);
   }

/*
 * embed_enter - start a library call on this thread: make sure it has a
 *  thread state and count it into the runtime.  Returns the thread's
 *  earlier Rtout, for embed_leave(), or -1 if the call cannot be made.
 */
static int embed_enter(struct embed_thread **etp)
   {
   struct embed_thread *et;
   struct threadstate *ts;
   int rtout;

   if (lib_state != LibLoaded) {
      /* wait for a load under way */
      pthread_mutex_lock(&lib_mutex);
      pthread_mutex_unlock(&lib_mutex);
      }
   if (lib_state != LibLoaded) {
      /* before unicon_init() there is no record to report in */
      if (lib_state != LibNone && (et = embed_thread_get()) != NULL) {
         *etp = et;
         set_status(et, UNICON_ERROR, 0, (lib_state == LibBroken) ?
                    "the program failed to load" : "no program is loaded");
         }
      return -1;
      }
   if ((et = embed_thread_get()) == NULL)
      return -1;
   *etp = et;

   if (et->ts == NULL) {
      /*
       * A thread of the program (a C function it called is calling
       * back) already has a state.
       */
      if ((ts = TSTATE_GET()) == NULL && (ts = embed_attach(et)) == NULL) {
         set_status(et, UNICON_ERROR, 305, "cannot attach thread");
         return -1;
         }
      et->ts = ts;
      }
   ts = et->ts;
   rtout = ts->Rtout;
   if (rtout != 0) {
      INC_NARTHREADS_CONTROLLED;
      ts->Rtout = 0;
      }
   return rtout;
   }

/*
 * embed_leave - end a library call: count the thread out again if it
 *  was out before.
 */
static void embed_leave(struct embed_thread *et, int rtout)
   {
   if (rtout != 0) {
      et->ts->Rtout = rtout;
      DEC_NARTHREADS;
      }
   }

static void save_regs(struct embed_regs *r)
   {
   CURTSTATE_AND_CE();
   r->r_ce = curtstate_ce;
   r->r_kcur = k_current;
   r->r_tend = tend;
   r->r_pfp = pfp;
   r->r_efp = efp;
   r->r_gfp = gfp;
   r->r_ipc = ipc;
   r->r_oldipc = oldipc;
   r->r_ilevel = ilevel;
   r->r_sp = sp;
   r->r_lastop = lastop;
   r->r_stack = stack;
   r->r_stackend = stackend;
   r->r_glbl_argp = glbl_argp;
   r->r_xargp = xargp;
   r->r_xnargs = xnargs;
   r->r_field_argp = field_argp;
   r->r_klevel = k_level;
   r->r_kpos = k_pos;
   }

/*
 * restore_regs - after an error or exit ended a call, put the thread's
 *  evaluation back where the call started.  A co-expression the call
 *  was running is left where the error stopped it.
 */
static void restore_regs(struct embed_regs *r)
   {
   struct threadstate *curtstate = TSTATE_GET();
   struct b_coexpr *curtstate_ce;

   curtstate->c = r->r_ce;
   curtstate_ce = r->r_ce;
   k_current = r->r_kcur;
   tend = r->r_tend;
   pfp = r->r_pfp;
   efp = r->r_efp;
   gfp = r->r_gfp;
   ipc = r->r_ipc;
   oldipc = r->r_oldipc;
   ilevel = r->r_ilevel;
   sp = r->r_sp;
   lastop = r->r_lastop;
   stack = r->r_stack;
   stackend = r->r_stackend;
   glbl_argp = r->r_glbl_argp;
   xargp = r->r_xargp;
   xnargs = r->r_xnargs;
   field_argp = r->r_field_argp;
   k_level = r->r_klevel;
   k_pos = r->r_kpos;
   err_tracing = 0;
   }

static void set_status(struct embed_thread *et, int status, int errnum,
                       char *text)
   {
   et->status = status;
   et->errnum = errnum;
   free(et->errtext);
   et->errtext = (text != NULL) ? strdup(text) : NULL;
   if (et->errval != NULL) {
      free_handle(et->errval);
      et->errval = NULL;
      }
   et->exitstatus = 0;
   }

/*
 * embed_error - called by err_msg() before it reports an error that
 *  ends the program.  In a library call it records the error, and
 *  returns to the call's boundary unless errors are to be printed; then
 *  it returns 1, and embed_exit() returns to the boundary once the
 *  report is printed.  Outside a library call it returns 0.  log, the
 *  error log err_msg() opened, is closed before a return to the boundary.
 */
int embed_error(FILE *log)
   {
   struct embed_thread *et;

   if (lib_state == LibNone || embed_fatal)
      return 0;
   et = pthread_getspecific(et_key);
   if (et == NULL || et->boundary == NULL)
      return 0;
   if (!et->inerror) {
      struct threadstate *curtstate = TSTATE_GET();
      char *text = NULL;

      et->inerror = 1;
#ifdef MultiProgram
      et->suspended = (curpstate->eventmask.dword == D_Null);
#else                                   /* MultiProgram */
      et->suspended = 1;
#endif                                  /* MultiProgram */
      if (curtstate != NULL && (text = malloc(StrLen(k_errortext) + 1))) {
         memcpy(text, StrLoc(k_errortext), StrLen(k_errortext));
         text[StrLen(k_errortext)] = '\0';
         }
      set_status(et, UNICON_ERROR,
                 (curtstate != NULL) ? k_errornumber : 0, NULL);
      et->errtext = text;
      if (curtstate != NULL && et->ts != NULL && have_errval)
         et->errval = new_handle(&k_errorvalue);
      }
   if (lib_quiet) {
      if (log != NULL)
         fclose(log);
      longjmp(*et->boundary, 1);
      }
   return 1;
   }

/*
 * embed_quiet - are errors in the current load or call kept from
 *  stderr?
 */
int embed_quiet(void)
   {
   struct embed_thread *et;

   if (lib_state == LibNone || embed_fatal || !lib_quiet)
      return 0;
   et = pthread_getspecific(et_key);
   return et != NULL && et->boundary != NULL;
   }

/*
 * embed_startup_error - called by error() for an error in loading the
 *  program: record its text as the load's outcome.  Returns 1 if the
 *  message is not to be printed.
 */
int embed_startup_error(char *s1, char *s2)
   {
   struct embed_thread *et;
   char *text;
   size_t n;

   if (lib_state == LibNone || embed_fatal)
      return 0;
   et = pthread_getspecific(et_key);
   if (et == NULL || et->boundary == NULL)
      return 0;
   if (!et->inerror) {
      n = (s1 ? strlen(s1) + 2 : 0) + strlen(s2) + 1;
      if ((text = malloc(n)) != NULL)
         snprintf(text, n, "%s%s%s", s1 ? s1 : "", s1 ? ": " : "", s2);
      set_status(et, UNICON_ERROR, 0, NULL);
      et->errtext = text;
      et->inerror = 1;
      }
   return lib_quiet;
   }

/*
 * embed_exit - called by c_exit().  In a library call, return to the
 *  call's boundary; the call's outcome is the error being reported, or
 *  else UNICON_EXIT with the exit status.  Outside a library call, and
 *  after a system error, return and let the process end.
 */
void embed_exit(int status)
   {
   struct embed_thread *et;

   if (lib_state == LibNone || embed_fatal)
      return;
   et = pthread_getspecific(et_key);
   if (et == NULL || et->boundary == NULL)
      return;
   if (!et->inerror) {
      set_status(et, UNICON_EXIT, 0, NULL);
      et->exitstatus = status;
      }
   fflush(stdout);
   longjmp(*et->boundary, 1);
   }

/*
 * unicon_init - start the runtime.
 */
UNICON_API int unicon_init(const unicon_options *opts)
   {
   int rv = UNICON_OK;

   pthread_mutex_lock(&lib_mutex);
   if (lib_state == LibNone) {
      if (opts != NULL) {
         lib_quiet = opts->quiet;
         embed_signals = opts->signals;
         if (opts->progname != NULL)
            lib_progname = strdup(opts->progname);
         }
      if (pthread_key_create(&et_key, embed_detach) != 0 ||
          pthread_key_create(&tstate_key, NULL) != 0)
         rv = UNICON_ERROR;
      else {
         rt_status = RTSTATUS_NORMAL;
         init_threads();
         global_curtstate = &roottstate;
#if HAVE_LIBSSL
#ifdef OPENSSL_INIT_NO_ATEXIT
         OPENSSL_init_crypto(OPENSSL_INIT_NO_ATEXIT, NULL);
#endif
#endif                                  /* HAVE_LIBSSL */
         lib_state = LibReady;
         }
      }
   pthread_mutex_unlock(&lib_mutex);
   return rv;
   }

/*
 * unicon_close - nothing to do: the runtime stays until the process
 *  ends.  Handles stay valid.
 */
UNICON_API void unicon_close(void)
   {
   }

/*
 * unicon_load - load the icode file at path as the library's program.
 */
UNICON_API unicon_program unicon_load(const char *path)
   {
   static char *argv[3];
   int argc = 2;
   jmp_buf jb;
   struct embed_thread *et;
   FILE *f;

   if (lib_state == LibNone && unicon_init(NULL) != UNICON_OK)
      return NULL;
   if ((et = embed_thread_get()) == NULL)
      return NULL;

   pthread_mutex_lock(&lib_mutex);
   if (lib_state != LibReady) {
      pthread_mutex_unlock(&lib_mutex);
      set_status(et, UNICON_ERROR, 0, (lib_state == LibLoaded) ?
                 "a program is already loaded" :
                 "the program failed to load");
      return NULL;
      }
   if (path == NULL || (f = fopen(path, "rb")) == NULL) {
      pthread_mutex_unlock(&lib_mutex);
      set_status(et, UNICON_ERROR, 0, "cannot open icode file");
      return NULL;
      }
   fclose(f);

   the_program.path = strdup(path);
   argv[0] = lib_progname;
   argv[1] = the_program.path;
   argv[2] = NULL;
   set_status(et, UNICON_OK, 0, NULL);
   et->inerror = 0;
   et->boundary = &jb;
   embed_past_header = 0;
   if (setjmp(jb) != 0) {
      /*
       * An error in the icode, or out of memory, while loading.  Before
       * the header is read nothing is set up, and another file may be
       * loaded; after that the runtime is part way set up.
       */
      et->boundary = NULL;
      et->inerror = 0;
      et->suspended = 0;
      if (et->status == UNICON_EXIT) {
         et->status = UNICON_ERROR;
         if (et->errtext == NULL)
            et->errtext = strdup("cannot load icode file");
         }
      if (embed_past_header)
         lib_state = LibBroken;
      else {
         free(the_program.path);
         the_program.path = NULL;
         }
      pthread_mutex_unlock(&lib_mutex);
      return NULL;
      }

   icon_init(argv[1], &argc, argv);
   {
   struct threadstate *curtstate = &roottstate;
   struct b_coexpr *curtstate_ce = curtstate->c;
   TSTATE_SET(curtstate);
#ifdef Messaging
   errno = 0;
#endif                                  /* Messaging */
#ifdef NativeObjects
   init_class_methods();
#endif                                  /* NativeObjects */
   init_main_frame();
   glbl_argp = NULL;
   (void)curtstate_ce;
   }
   set_up = 1;
   et->boundary = NULL;
   et->ts = &roottstate;

   /*
    * Host threads come and go between calls, so the runtime keeps its
    * thread bookkeeping on from the start.  This thread is counted out
    * until its first call.
    */
   TURN_ON_CONCURRENT();
   roottstate.Rtout = RtoutHost;
   DEC_NARTHREADS;

   lib_state = LibLoaded;
   pthread_mutex_unlock(&lib_mutex);
   return &the_program;
   }

/*
 * unicon_load_memory - load icode held in memory, by way of a
 *  temporary file.
 */
UNICON_API unicon_program unicon_load_memory(const void *icode, size_t size)
   {
   char name[64];
   unicon_program p;
   struct embed_thread *et;
   FILE *f;
   int fd;
   char *tmp = getenv("TMPDIR");

   if (lib_state == LibNone && unicon_init(NULL) != UNICON_OK)
      return NULL;
   if ((et = embed_thread_get()) == NULL)
      return NULL;
   if (tmp == NULL || strlen(tmp) > sizeof(name) - 20)
      tmp = "/tmp";
   snprintf(name, sizeof(name), "%s/uniconXXXXXX", tmp);
   if ((fd = mkstemp(name)) < 0) {
      set_status(et, UNICON_ERROR, 0, "cannot write temporary icode file");
      return NULL;
      }
   if ((f = fdopen(fd, "wb")) == NULL) {
      close(fd);
      unlink(name);
      set_status(et, UNICON_ERROR, 0, "cannot write temporary icode file");
      return NULL;
      }
   if (fwrite(icode, 1, size, f) != size) {
      fclose(f);
      unlink(name);
      set_status(et, UNICON_ERROR, 0, "cannot write temporary icode file");
      return NULL;
      }
   fclose(f);
   p = unicon_load(name);
   unlink(name);
   return p;
   }

/*
 * embed_invoke - the body of every call that runs Unicon code: invoke
 *  the value of hproc with the values of the nargs handles in hargs, or,
 *  when hproc is NULL, the operator or function named opname.  A NULL
 *  handle is &null.  The result, dereferenced, goes to a new handle in
 *  *result.  The handles' values are read only once the thread is in the
 *  runtime, where no collection is moving them.
 */
static int embed_invoke(struct unicon_handle *hproc, char *opname, int arity,
                        const unicon_value *hargs, int nargs,
                        struct unicon_handle **result)
   {
   struct embed_thread *et = NULL;
   struct embed_regs regs;
   jmp_buf jb;
   jmp_buf *volatile outer;
   volatile int rtout;
   volatile int status = UNICON_FAIL;
   struct unicon_handle *volatile res = NULL;
   struct descrip buf[16];
   dptr volatile args = buf;
   struct {
      struct tend_desc *previous;
      int num;
      struct descrip d[3];
      } tv;
   int i;

   if (result != NULL)
      *result = NULL;
   if (nargs < 0 || (nargs > 0 && hargs == NULL))
      nargs = 0;
   if ((rtout = embed_enter(&et)) < 0)
      return UNICON_ERROR;
   if (nargs > 16 &&
       (args = malloc(nargs * sizeof(struct descrip))) == NULL) {
      set_status(et, UNICON_ERROR, 305, "out of memory");
      embed_leave(et, rtout);
      return UNICON_ERROR;
      }
   /*
    * The copies need no tending: the handles keep the values, and
    * calliconproc() puts them on the evaluation stack before anything
    * is allocated.
    */
   for (i = 0; i < nargs; i++)
      args[i] = (hargs[i] != NULL) ? hargs[i]->d : nulldesc;

   outer = et->boundary;
   save_regs(&regs);
   set_status(et, UNICON_OK, 0, NULL);
   et->inerror = 0;
   et->boundary = &jb;
   et->depth++;

   /*
    * tv.d[2] holds &subject, which an error leaves where the scanning
    * stopped; restore_regs() leaves tend where it was before this.
    */
   {
   CURTSTATE_AND_CE();
   tv.d[0] = tv.d[1] = nulldesc;
   tv.d[2] = k_subject;
   tv.num = 3;
   tv.previous = tend;
   tend = (struct tend_desc *)&tv;
   }

   if (setjmp(jb) == 0) {
      CURTSTATE_AND_CE();
      dptr rp;

      if (hproc == NULL) {
         struct descrip name;
         struct b_proc *bp;
         StrLoc(name) = opname;
         StrLen(name) = strlen(opname);
         if ((bp = bi_strprc(&name, arity)) == NULL)
            fatalerr(106, &name);
         tv.d[0].dword = D_Proc;
         BlkLoc(tv.d[0]) = (union block *)bp;
         }
      else {
         tv.d[0] = hproc->d;
         /*
          * An operator is the one with as many operands as there are
          * arguments: unicon_proc(p, "-") serves -x and x - y.
          */
         if (tv.d[0].dword == D_Proc) {
            struct b_proc *bp = (struct b_proc *)BlkLoc(tv.d[0]);
            if (bp->nparam != nargs && bp->nparam != -1 &&
                StrLen(bp->pname) > 0 && !isalpha(*StrLoc(bp->pname))) {
               struct b_proc *op = bi_strprc(&bp->pname, nargs);
               if (op != NULL)
                  BlkLoc(tv.d[0]) = (union block *)op;
               }
            }
         }

      /*
       * The arguments go on the evaluation stack, two words each.
       */
      if (sp + (nargs + 1) * 2 + 64 > stackend)
         fatalerr(301, NULL);

      rp = calliconproc_into(tv.d[0], args, nargs, &tv.d[1]);
      if (rp != NULL) {
         deref(&tv.d[1], &tv.d[1]);
         status = UNICON_OK;
         if (result != NULL && (res = new_handle(&tv.d[1])) == NULL)
            fatalerr(305, NULL);
         }
      else
         status = UNICON_FAIL;
      tend = tv.previous;
      /*
       * A nested call may have left its outcome in the record.
       */
      set_status(et, status, 0, NULL);
      }
   else {
      restore_regs(&regs);
      {
      CURTSTATE();
      k_subject = tv.d[2];
      }
      status = et->status;
      et->ts->Rtout = 0;                /* in, as at the start */
      if (et->suspended) {
         /*
          * err_msg() stopped the other threads to report the error.
          */
         et->suspended = 0;
         RESUME_THREADS();
         }
      }

   et->depth--;
   et->boundary = outer;
   et->inerror = 0;
   et->status = status;
   embed_leave(et, rtout);
   if (args != buf)
      free(args);
   if (result != NULL)
      *result = res;
   return status;
   }

/*
 * values - copy n handles' values into dp; a NULL handle is &null.  The
 *  thread must be in the runtime.
 */
static void values(const unicon_value *hv, int n, dptr dp)
   {
   int i;
   for (i = 0; i < n; i++)
      dp[i] = (hv[i] != NULL) ? hv[i]->d : nulldesc;
   }

UNICON_API int unicon_call(unicon_value proc, const unicon_value *args,
                           int nargs, unicon_value *result)
   {
   static struct unicon_handle nullproc = { {D_Null} };
   return embed_invoke((proc != NULL) ? proc : &nullproc, NULL, 0,
                       args, nargs, result);
   }

/*
 * lookup - the value of the global name, or of the built-in function
 *  name when there is no such global.
 */
static unicon_value lookup(const char *name, int procs_only)
   {
   struct embed_thread *et = NULL;
   struct unicon_handle *h = NULL;
   struct descrip d;
   int rtout, i;

   if ((rtout = embed_enter(&et)) < 0)
      return NULL;
   {
   CURTSTATE();
   size_t len = strlen(name);
   d = nulldesc;
   for (i = 0; i < n_globals; i++)
      if (StrLen(gnames[i]) == len && !strncmp(StrLoc(gnames[i]), name, len)) {
         d = globals[i];
         break;
         }
   if (i == n_globals) {
      struct descrip s;
      struct b_proc *bp;
      StrLoc(s) = (char *)name;
      StrLen(s) = len;
      if ((bp = bi_strprc(&s, 1)) != NULL ||
          (bp = bi_strprc(&s, 2)) != NULL ||
          (bp = bi_strprc(&s, 3)) != NULL) {
         d.dword = D_Proc;
         BlkLoc(d) = (union block *)bp;
         }
      else
         i = -1;
      }
   if (i >= 0 && (!procs_only || d.dword == D_Proc))
      h = new_handle(&d);
   if (h == NULL)
      set_status(et, UNICON_FAIL, 0, NULL);
   }
   embed_leave(et, rtout);
   return h;
   }

UNICON_API unicon_value unicon_proc(unicon_program prog, const char *name)
   {
   (void)prog;
   return (name != NULL) ? lookup(name, 1) : NULL;
   }

UNICON_API unicon_value unicon_global(unicon_program prog, const char *name)
   {
   (void)prog;
   return (name != NULL) ? lookup(name, 0) : NULL;
   }

/*
 * make - a handle for a value built by kind: 0 &null, 1 integer,
 *  2 real, 3 string, 4 list, 5 copy.
 */
static unicon_value make(int kind, long long i, double r, const char *s,
                         size_t len, const unicon_value *items, int n)
   {
   struct embed_thread *et = NULL;
   struct unicon_handle *h = NULL;
   int rtout;

   if ((rtout = embed_enter(&et)) < 0)
      return NULL;
   {
   CURTSTATE_AND_CE();
   struct {
      struct tend_desc *previous;
      int num;
      struct descrip d[1];
      } tv;
   tv.d[0] = nulldesc;
   tv.num = 1;
   tv.previous = tend;
   tend = (struct tend_desc *)&tv;

   switch (kind) {
      case 1:
         if (i >= MinLong && i <= MaxLong)
            MakeInt((word)i, &tv.d[0]);
         else {
            char buf[32];
            struct descrip str;
            snprintf(buf, sizeof(buf), "%lld", i);
            StrLoc(str) = buf;
            StrLen(str) = strlen(buf);
            if (!cnv_int(&str, &tv.d[0]))
               tv.d[0] = nulldesc;
            }
         break;
      case 2:
         MakeRealAlc(r, &tv.d[0]);
         break;
      case 3: {
         char *p = alcstr((char *)s, (word)len);
         if (p != NULL) {
            StrLoc(tv.d[0]) = p;
            StrLen(tv.d[0]) = len;
            }
         break;
         }
      case 4: {
         struct b_list *hp;
         word nslots = (n > 0) ? n : MinListSlots;
         if ((hp = alclist_raw(n, nslots)) != NULL) {
            values(items, n, hp->listhead->Lelem.lslots);
            tv.d[0].dword = D_List;
            BlkLoc(tv.d[0]) = (union block *)hp;
            }
         break;
         }
      case 5:
         if (items[0] != NULL)
            tv.d[0] = items[0]->d;
         break;
      }
   if (kind == 0 || kind == 5 || tv.d[0].dword != D_Null)
      h = new_handle(&tv.d[0]);
   tend = tv.previous;
   if (h == NULL)
      set_status(et, UNICON_ERROR, 305, "out of memory");
   }
   embed_leave(et, rtout);
   return h;
   }

UNICON_API unicon_value unicon_null(void)
   {
   return make(0, 0, 0.0, NULL, 0, NULL, 0);
   }

UNICON_API unicon_value unicon_int(long long i)
   {
   return make(1, i, 0.0, NULL, 0, NULL, 0);
   }

UNICON_API unicon_value unicon_real(double r)
   {
   return make(2, 0, r, NULL, 0, NULL, 0);
   }

UNICON_API unicon_value unicon_string(const char *s)
   {
   return make(3, 0, 0.0, s ? s : "", s ? strlen(s) : 0, NULL, 0);
   }

UNICON_API unicon_value unicon_stringn(const char *s, size_t len)
   {
   return make(3, 0, 0.0, s ? s : "", s ? len : 0, NULL, 0);
   }

UNICON_API unicon_value unicon_list(const unicon_value *items, int n)
   {
   if (n < 0 || (n > 0 && items == NULL))
      n = 0;
   return make(4, 0, 0.0, NULL, 0, items, n);
   }

UNICON_API unicon_value unicon_copy(unicon_value v)
   {
   return make(5, 0, 0.0, NULL, 0, &v, 1);
   }

UNICON_API int unicon_isnull(unicon_value v)
   {
   return v == NULL || v->d.dword == D_Null;
   }

/*
 * convert - convert v to a C integer (kind 1), real (2) or string (3).
 */
static int convert(unicon_value v, int kind, long long *ip, double *rp,
                   const char **tp, size_t *lp)
   {
   struct embed_thread *et = NULL;
   int rtout, ok = 0;

   if (v == NULL)
      return 0;
   if ((rtout = embed_enter(&et)) < 0)
      return 0;
   {
   CURTSTATE_AND_CE();
   struct {
      struct tend_desc *previous;
      int num;
      struct descrip d[1];
      } tv;
   tv.num = 1;
   tv.previous = tend;
   tv.d[0] = nulldesc;
   tend = (struct tend_desc *)&tv;

   switch (kind) {
      case 1: {
         C_integer i;
         if (cnv_c_int(&v->d, &i)) {
            *ip = i;
            ok = 1;
            }
         break;
         }
      case 2:
         ok = cnv_c_dbl(&v->d, rp);
         break;
      case 3:
         if (cnv_str(&v->d, &tv.d[0])) {
            char *s = malloc(StrLen(tv.d[0]) + 1);
            if (s != NULL) {
               size_t n = StrLen(tv.d[0]);
               memcpy(s, StrLoc(tv.d[0]), n);
               s[n] = '\0';
               *tp = keep_text(v, &v->str, &v->len, s, n);
               *lp = n;
               ok = 1;
               }
            }
         break;
      }
   tend = tv.previous;
   if (!ok)
      set_status(et, UNICON_FAIL, 0, NULL);
   }
   embed_leave(et, rtout);
   return ok;
   }

UNICON_API int unicon_getint(unicon_value v, long long *i)
   {
   long long x;
   if (!convert(v, 1, &x, NULL, NULL, NULL))
      return 0;
   if (i != NULL)
      *i = x;
   return 1;
   }

UNICON_API int unicon_getreal(unicon_value v, double *r)
   {
   double x;
   if (!convert(v, 2, NULL, &x, NULL, NULL))
      return 0;
   if (r != NULL)
      *r = x;
   return 1;
   }

UNICON_API const char *unicon_getstring(unicon_value v, size_t *len)
   {
   const char *s = NULL;
   size_t n = 0;
   if (!convert(v, 3, NULL, NULL, &s, &n))
      return NULL;
   if (len != NULL)
      *len = n;
   return s;
   }

/*
 * invoke_keep - call the built-in operator or function opname as
 *  embed_invoke() does, for a function of unicon.h that reads a value;
 *  when the call succeeds, the outcome of the thread's last call stays
 *  as it was.
 */
static int invoke_keep(char *opname, int arity, const unicon_value *args,
                       int nargs, struct unicon_handle **result)
   {
   struct embed_thread *et = (lib_state == LibLoaded) ?
      pthread_getspecific(et_key) : NULL;
   int st, status = 0, errnum = 0, exitstatus = 0;
   char *errtext = NULL;
   struct unicon_handle *errval = NULL;

   if (et != NULL) {
      status = et->status;
      errnum = et->errnum;
      exitstatus = et->exitstatus;
      errtext = et->errtext;
      errval = et->errval;
      et->errtext = NULL;
      et->errval = NULL;
      }
   st = embed_invoke(NULL, opname, arity, args, nargs, result);
   if (et != NULL) {
      if (st == UNICON_OK) {
         set_status(et, status, errnum, NULL);
         et->errtext = errtext;
         et->errval = errval;
         et->exitstatus = exitstatus;
         }
      else {
         free(errtext);
         unicon_release(errval);
         }
      }
   return st;
   }

/*
 * text - apply the function fname to v and keep the resulting string
 *  in *slot of v's handle.
 */
static const char *text(unicon_value v, char *fname, char **slot)
   {
   struct unicon_handle *r = NULL;
   const char *t = NULL;
   size_t n = 0;
   char *s = NULL;

   if (v == NULL)
      return NULL;
   if (invoke_keep(fname, 1, &v, 1, &r) != UNICON_OK)
      return NULL;
   if (convert(r, 3, NULL, NULL, &t, &n)) {
      s = r->str;
      r->str = NULL;
      }
   unicon_release(r);
   if (s != NULL)
      return keep_text(v, slot, NULL, s, strlen(s));
   return NULL;
   }

UNICON_API const char *unicon_type(unicon_value v)
   {
   return v ? text(v, "type", &v->typ) : "null";
   }

UNICON_API const char *unicon_image(unicon_value v)
   {
   return v ? text(v, "image", &v->img) : "&null";
   }

UNICON_API long long unicon_size(unicon_value v)
   {
   struct unicon_handle *r = NULL;
   long long n = -1;

   if (invoke_keep("*", 1, &v, 1, &r) == UNICON_OK)
      if (!unicon_getint(r, &n))
         n = -1;
   unicon_release(r);
   return n;
   }

UNICON_API unicon_value unicon_subscript(unicon_value v, unicon_value key)
   {
   unicon_value args[2];
   struct unicon_handle *r = NULL;

   args[0] = v;
   args[1] = key;
   invoke_keep("[]", 2, args, 2, &r);
   return r;
   }

UNICON_API unicon_value unicon_index(unicon_value v, long long i)
   {
   unicon_value k = unicon_int(i);
   unicon_value r = unicon_subscript(v, k);
   unicon_release(k);
   return r;
   }

/*
 * unicon_release - give back a handle.  The handle's value may then be
 *  collected.
 */
UNICON_API void unicon_release(unicon_value v)
   {
   struct embed_thread *et = NULL;
   int rtout;

   if (v == NULL)
      return;
   /*
    * In the runtime, so that no collection is marking the table.
    */
   if ((rtout = embed_enter(&et)) < 0)
      return;
   free_handle(v);
   embed_leave(et, rtout);
   }

UNICON_API int unicon_status(void)
   {
   struct embed_thread *et = (lib_state != LibNone) ?
      pthread_getspecific(et_key) : NULL;
   if (lib_state == LibNone)
      return UNICON_ERROR;
   return et ? et->status : UNICON_OK;
   }

UNICON_API int unicon_errornumber(void)
   {
   struct embed_thread *et = (lib_state != LibNone) ?
      pthread_getspecific(et_key) : NULL;
   return et ? et->errnum : 0;
   }

UNICON_API const char *unicon_errortext(void)
   {
   struct embed_thread *et = (lib_state != LibNone) ?
      pthread_getspecific(et_key) : NULL;
   if (lib_state == LibNone)
      return "no program is loaded";
   return (et && et->errtext) ? et->errtext : "";
   }

/*
 * unicon_errorvalue - a new handle for the offending value; the
 *  outcome of the last call stays as it is.
 */
UNICON_API unicon_value unicon_errorvalue(void)
   {
   struct embed_thread *et = NULL;
   struct unicon_handle *h;
   int rtout;

   if (lib_state != LibLoaded ||
       (et = pthread_getspecific(et_key)) == NULL || et->errval == NULL)
      return NULL;
   if ((rtout = embed_enter(&et)) < 0)
      return NULL;
   h = new_handle(&et->errval->d);
   embed_leave(et, rtout);
   return h;
   }

UNICON_API int unicon_exitstatus(void)
   {
   struct embed_thread *et = (lib_state != LibNone) ?
      pthread_getspecific(et_key) : NULL;
   return et ? et->exitstatus : 0;
   }
