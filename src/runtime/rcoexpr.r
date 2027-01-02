/*
 * File: rcoexpr.r -- co_init, co_chng
 */


/*
 * Function to call after switching stacks. If NULL, call interp().
 */
#if !ConcurrentCOMPILER
static continuation coexpr_fnc;
#endif                                  /* ConcurrentCOMPILER */

#ifdef Concurrent
void tlschain_add(struct threadstate *tstate, struct b_coexpr *cp);
void tlschain_unlink(struct threadstate *tstate);
void tlschain_remove(struct threadstate *tstate);
void tlschain_reap(void);
static void release_thread_tstate(struct b_coexpr *cp);

/*
 * A thread returns or fails to the thread that made it, which may be
 *  running a co-expression of its own at the time.
 */
#define THREAD_RETURNS(ccp, typ)                                        \
   (IS_TS_THREAD((ccp)->status) && ((typ) == A_Coret || (typ) == A_Cofail))

#ifdef MultiProgram
#define SAME_PROGRAM(ncp, ccp) ((ncp)->program == (ccp)->program)
#else                                   /* MultiProgram */
#define SAME_PROGRAM(ncp, ccp) 1
#endif                                  /* MultiProgram */

#define TRANSFER_KLEVEL(ncp, ccp) do {                                  \
    if (IS_TS_SYNC(ncp->status) && SAME_PROGRAM(ncp, ccp)) {            \
       if (ncp->tstate)                                                 \
          ncp->tstate->K_level = ccp->tstate->K_level;                  \
       else                                                             \
          ncp->tmplevel =  ccp->tstate->K_level;                        \
        }                                                               \
} while (0)
#else                                   /* Concurrent  */
#define THREAD_RETURNS(ccp, typ) 0
#define TRANSFER_KLEVEL(ncp, ccp)
#endif                                  /* Concurrent  */

#ifdef PthreadCoswitch
int pthreadcoswitch(struct b_coexpr *old, struct b_coexpr *new, word ostat, word nstat);
#endif                                  /* PthreadCoswitch */

/*
 * co_init - use the contents of the refresh block to initialize the
 *  co-expression.
 */
void co_init(struct b_coexpr *sblkp)
{
#ifndef CoExpr
   syserr("co_init() called, but co-expressions not implemented");
#else                                   /* CoExpr */
   register dptr dp, dsp;
   int na, nl, i;
#if COMPILER
   int nt;
#else
   register word *newsp;
#endif                                  /* COMPILER */
   /*
    * Get pointer to refresh block.
    */
   struct b_refresh *rblkp = (struct b_refresh *)BlkLoc(sblkp->freshblk);
   CURTSTATE_AND_CE();

#if COMPILER
   na = rblkp->nargs;                /* number of arguments */
   nl = rblkp->nlocals;              /* number of locals */
   nt = rblkp->ntemps;               /* number of temporaries */

   /*
    * The C stack must be aligned on the correct boundary. For up-growing
    *  stacks, the C stack starts after the initial procedure frame of
    *  the co-expression block. For down-growing stacks, the C stack starts
    *  at the last word of the co-expression block.
    */
  {
   word stack_strt;
#ifdef UpStack
   int frame_size;
   frame_size = sizeof(struct p_frame) + sizeof(struct descrip) * (nl + na +
      nt - 1) + rblkp->wrk_size;
   stack_strt = (word)((char *)&sblkp->pf + frame_size + StackAlign*WordSize);
#else                                   /* UpStack */
   stack_strt = (word)((char *)sblkp + stksize - WordSize);
#endif                                  /* UpStack */
   sblkp->cstate[0] = stack_strt & ~(WordSize * StackAlign - 1);

#ifndef UpStack
   /*
    * The C stack grows down toward the initial procedure frame, with no
    *  guard page between them.  Procedures check against this limit, which
    *  leaves room for the error traceback; see CStackCheck().
    */
   {
   char *lo = (char *)&sblkp->pf + sizeof(struct p_frame) +
      sizeof(struct descrip) * (nl + na + nt) + rblkp->wrk_size;
   char *hi = (char *)sblkp->cstate[0];
   sblkp->es_cslimit = NULL;
   if (lo < hi)
      sblkp->es_cslimit = lo + Min(CStackPeril, (hi - lo) / 4);
   }
#endif                                  /* UpStack */

   sblkp->es_argp = &sblkp->pf.t.d[nl + nt];   /* args follow temporaries */
   }

#else                                   /* COMPILER */

   na = (rblkp->pfmkr).pf_nargs + 1; /* number of arguments */
   nl = (int)rblkp->nlocals;         /* number of locals */

   /*
    * The interpreter stack starts at word after co-expression stack block.
    *  C stack starts at end of stack region on machines with down-growing C
    *  stacks and somewhere in the middle of the region.
    *
    * The C stack is aligned on a doubleword boundary.  For up-growing
    *  stacks, the C stack starts in the middle of the stack portion
    *  of the static block.  For down-growing stacks, the C stack starts
    *  at the last word of the static block.
    */

   newsp = (word *)((char *)sblkp + sizeof(struct b_coexpr));

#ifdef UpStack
   sblkp->cstate[0] =
      ((word)((char *)sblkp + (stksize - sizeof(*sblkp))/2)
         &~((word)WordSize*StackAlign-1));
#else                                   /* UpStack */
   sblkp->cstate[0] =
        ((word)((char *)sblkp + stksize - WordSize)
           &~((word)WordSize*StackAlign-1));
#endif                                  /* UpStack */

   sblkp->es_argp = (dptr)newsp;  /* args are first thing on stack */
   /*
    * The limits of the interpreter stack are needed by the overflow check
    * whether or not StackCheck is defined.
    */
   sblkp->es_stack = newsp;
   sblkp->es_stackend = (word *)
      ((word)((char *)sblkp + (stksize - sizeof(*sblkp))/2)
         &~((word)WordSize*StackAlign-1));
#endif                                  /* COMPILER */

   /*
    * Copy arguments onto new stack.
    */
   dsp = sblkp->es_argp;
   dp = rblkp->elems;
   for (i = 1; i <=  na; i++)
      *dsp++ = *dp++;

   /*
    * Set up state variables and initialize procedure frame.
    */
#if COMPILER
   sblkp->es_pfp = &sblkp->pf;
   sblkp->es_tend = &sblkp->pf.t;
   sblkp->pf.old_pfp = NULL;
   sblkp->pf.rslt = NULL;
   sblkp->pf.succ_cont = NULL;
#ifdef PatternType
   sblkp->pf.pattern_cache = NULL;
#endif                                  /* PatternType */
   sblkp->pf.t.previous = NULL;
   sblkp->pf.t.num = nl + na + nt;
   sblkp->es_actstk = NULL;
#else                                   /* COMPILER */
   *((struct pf_marker *)dsp) = rblkp->pfmkr;
   sblkp->es_pfp = (struct pf_marker *)dsp;
#ifdef PatternType
   /*
    * The marker is a copy of the creator's, made when the co-expression
    * was created.  Its pattern cache resolves patterns against the
    * creator's locals, not the copies below, and it may be shared with
    * another thread, so start with an empty cache.
    */
   sblkp->es_pfp->pattern_cache = NULL;
#endif                                  /* PatternType */
   sblkp->es_tend = NULL;
   dsp = (dptr)((word *)dsp + Vwsizeof(*pfp));
   sblkp->es_ipc.opnd = rblkp->ep;
   sblkp->es_gfp = 0;
   sblkp->es_efp = 0;
   sblkp->es_ilevel = 0;
#endif                                  /* COMPILER */
   sblkp->tvalloc = NULL;

   /*
    * Copy locals into the co-expression.
    */
#if COMPILER
   dsp = sblkp->pf.t.d;
#endif                                  /* COMPILER */
   for (i = 1; i <= nl; i++)
      *dsp++ = *dp++;

#if COMPILER
   /*
    * Initialize temporary variables.
    */
   for (i = 1; i <= nt; i++)
      *dsp++ = nulldesc;
#else                                   /* COMPILER */
   /*
    * Push two null descriptors on the stack.
    */
   *dsp++ = nulldesc;
   *dsp++ = nulldesc;

   sblkp->es_sp = (word *)dsp - 1;
#endif                                  /* COMPILER */

#endif                                  /* CoExpr */
   }

/*
 * co_chng - high-level co-expression context switch.
 */
int co_chng(struct b_coexpr *ncp,
            struct descrip *valloc, /* location of value being transmitted */
            struct descrip *rsltloc,/* location to put result */
            int swtch_typ,          /* A_Coact, A_Coret, A_Cofail, or A_MTEvent */
            int first)
{
#ifndef CoExpr
   syserr("co_chng() called, but co-expressions not implemented");
#else                                   /* CoExpr */

   register struct b_coexpr *ccp;
   CURTSTATE_AND_CE();


   ccp = BlkD(k_current, Coexpr);

#if !defined(NativeCoswitch) && defined(PthreadCoswitch)
   /*
    * We don't have Native co-expressions. If this is the first
    * activation for ncp create a thread for it.
    */
   if (first == 0) {
      unsigned long spin;
      size_t want;
      /*
       * The thread's stack is the co-expression's C stack.  Ask for the
       * co-expression size (COEXPSIZE), rounded up to 64K, a multiple of
       * any page size.  THREAD_CREATE raises that to PTHREAD_STACK_MIN
       * when the platform requires more.  Leaving the size unset used the
       * pthread default, 8MB on Linux, and a finished thread keeps that
       * mapping until it is joined.  A few hundred of those do not fit in
       * a 32-bit address space.
       */
      want = ((size_t)stksize + 0xFFFF) & ~(size_t)0xFFFF;
      /* nctramp() sets &level too, maybe after the switch below does */
      TRANSFER_KLEVEL(ncp, ccp);
      CREATE_CE_THREAD(ncp, want, "co_chng()");
      for (spin = 0; ncp->tstate == NULL; spin++) {
         if (spin > 60000000UL)
            syserr("co_chng: ncp->tstate not set (thread init failed?)");
         usleep(1);
         }
      }
#endif                                  /* !defined(NativeCoswitch) && defined(PthreadCoswitch) */

#if !COMPILER
#ifdef MultiProgram
   switch(swtch_typ) {
      /*
       * A_MTEvent does not generate an event.
       */
      case A_MTEvent:
         break;
      case A_Coact:
         EVValX(ncp,E_Coact);
         if (!is:null(curpstate->eventmask) && ncp->program == curpstate) {
            curpstate->parent->eventsource.dword = D_Coexpr;
            BlkLoc(curpstate->parent->eventsource) = (union block *)ncp;
            }
#ifdef Concurrent
         /* a thread that activates &main leaves it its own level */
         if (!YIELDS_TO_MAIN(ccp, ncp, swtch_typ))
#endif                                  /* Concurrent */
         TRANSFER_KLEVEL(ncp, ccp);
         break;
      case A_Coret:
         EVValX(ncp,E_Coret);
         if (!is:null(curpstate->eventmask) && ncp->program == curpstate) {
            curpstate->parent->eventsource.dword = D_Coexpr;
            BlkLoc(curpstate->parent->eventsource) = (union block *)ncp;
            }
         if (!THREAD_RETURNS(ccp, swtch_typ))
            TRANSFER_KLEVEL(ncp, ccp);
         break;
      case A_Cofail:
         EVValX(ncp,E_Cofail);
         if (!is:null(curpstate->eventmask) && ncp->program == curpstate) {
            curpstate->parent->eventsource.dword = D_Coexpr;
            BlkLoc(curpstate->parent->eventsource) = (union block *)ncp;
            }
         if (!THREAD_RETURNS(ccp, swtch_typ))
            TRANSFER_KLEVEL(ncp, ccp);
         break;
      }
#endif                                  /* MultiProgram */
#elif defined(Concurrent) && !defined(NativeCoswitch)
   if (!YIELDS_TO_MAIN(ccp, ncp, swtch_typ) && !THREAD_RETURNS(ccp, swtch_typ))
      TRANSFER_KLEVEL(ncp, ccp);
#endif                                  /* COMPILER */

   /*
    * A co-expression that activates itself has nowhere to switch to: the
    * value it transmits is its result.  Going on would leave tvalloc on a
    * result location that is gone once the caller returns or, for a
    * co-expression with queues, put the value in its own outbox.
    */
   if (ncp == ccp && (swtch_typ == A_Coact
#ifdef MultiProgram
       || swtch_typ == A_MTEvent
#endif                                  /* MultiProgram */
       )) {
      if (valloc != NULL) {
#if !COMPILER
         if (Var(*valloc))
            retderef(valloc, (word *)glbl_argp, sp);
#endif                                  /* COMPILER */
         if (rsltloc != NULL && rsltloc != valloc)
            *rsltloc = *valloc;
         }
      return A_Coact;
      }

   /*
    * Determine if we need to transmit a value.
    */
   if (valloc != NULL) {

#if !COMPILER
      /*
       * Determine if we need to dereference the transmitted value.
       */
      if (Var(*valloc))
         retderef(valloc, (word *)glbl_argp, sp);
#endif                                  /* COMPILER */

#ifdef Concurrent
      if (THREAD_RETURNS(ccp, swtch_typ) ||
          (IS_TS_ASYNC(ccp->status) && IS_TS_ASYNC(LOAD_FLAGS(ncp->status))) ||
          YIELDS_TO_MAIN(ccp, ncp, swtch_typ)) {
      /*
       * The CE thread is genereating a new value, it should go into the outbox.
       * ccp is the "k_current" CE. k_current is used to avoid invalid ccp
       * because of GC.
       */
         struct b_list *hp;
         if (!CE_QUEUES(ccp))
            fatalerr(307, NULL);
         MUTEX_LOCKBLK_CONTROLLED(BlkD(ccp->outbox, List), "co_chng(): list mutex");
         hp = BlkD(BlkD(k_current,Coexpr)->outbox, List);
         if (hp->size>=hp->max){
            hp->full++;
            while (hp->size>=hp->max){
               CV_SIGNAL_EMPTYBLK(hp);
               CV_WAIT_FULLBLK(hp);
               hp = BlkD(BlkD(k_current,Coexpr)->outbox, List);
               }
            hp->full--;
            }
         c_put(&(BlkD(k_current,Coexpr)->outbox), valloc);
         CV_SIGNAL_EMPTYBLK(BlkD(BlkD(k_current,Coexpr)->outbox, List));
         MUTEX_UNLOCKBLK(BlkD(BlkD(k_current,Coexpr)->outbox, List), "co_chng(): list mutex");
         if (IS_TS_THREAD(ccp->status) &&
            (swtch_typ == A_Coret || swtch_typ == A_Cofail)){
            /*
             * On return or fail, the thread is done and should exit
             */
         #ifdef CoClean
             coclean(ccp);
         #endif                         /* CoClean */
            }
         /* the thread goes on, and the value is the result of its x @ C */
         if (rsltloc != NULL && rsltloc != valloc)
            *rsltloc = *valloc;
         return A_Continue;
      }
      else
#endif                                  /* Concurrent */
         if (ncp->tvalloc != NULL)
            *ncp->tvalloc = *valloc;
      }

#ifdef Concurrent
   /*
    * exit if this is a returning/failing thread.
    * May want to check/fix thread  activator initialization
    * depending on desired join semantics.
    * coclean calls pthread_exit() in this case.
    */
   if (IS_TS_THREAD(ccp->status) &&
#ifdef SoftThreads
       !IS_TS_SOFTTHREAD(ccp->status) &&
#endif                                  /* SoftThreads */
      (swtch_typ == A_Coret || swtch_typ == A_Cofail)){
      #ifdef CoClean
         coclean(ccp);
      #endif                            /* CoClean */
      }
#endif                                  /* Concurrent */

   ncp->tvalloc = NULL;
   ccp->tvalloc = rsltloc;

#if COMPILER
   if (line_info) {
      ccp->file_name = file_name;
      ccp->line_num = line_num;
      file_name = ncp->file_name;
      line_num = ncp->line_num;
      }

   if (debug_info)
#endif                                  /* !COMPILER */
   {
      if (k_trace
      #ifdef MultiProgram
         &&  (swtch_typ != A_MTEvent)
      #endif                                    /* MultiProgram */
         )
         cotrace(ccp, ncp, swtch_typ, valloc);
    }

   /*
    * Save state of current co-expression.
    * & Establish state for new co-expression.
    */
   ccp->es_argp = glbl_argp;

#ifdef Concurrent

#if !COMPILER
   if (ccp->program == ncp->program)
#endif
      if (!IS_TS_ATTACHED(ncp->status)){
         curtstate->c = ncp;
         ncp->tstate = curtstate;
         }
#else                                   /* Concurrent */
   ccp->es_pfp = pfp;
   ccp->es_tend = tend;

   pfp = ncp->es_pfp;
   tend = ncp->es_tend;

#if !COMPILER
   ccp->es_efp = efp;
   ccp->es_gfp = gfp;
   ccp->es_ipc = ipc;
   ccp->es_oldipc = oldipc; /* To be used when the found line is zero*/
   ccp->es_sp = sp;
   ccp->es_ilevel = ilevel;

   efp = ncp->es_efp;
   gfp = ncp->es_gfp;
   ipc = ncp->es_ipc;
   sp = ncp->es_sp;
   ilevel = ncp->es_ilevel;
#endif                                  /* !COMPILER */
#endif                                  /* Concurrent */

#if !COMPILER
   /*
    * Enter the program of the co-expression being activated, and the
    * thread state that the program has, if this posix thread goes on as
    * that co-expression.  One with a posix thread of its own is in its
    * program already.
    */
#ifdef Concurrent
#ifdef NativeCoswitch
   if (ccp->program != ncp->program && !IS_TS_ATTACHED(ncp->status)) {
      curtstate = ncp->tstate;
      TSTATE_SET(curtstate);
      if (!is_concurrent)
         global_curtstate = curtstate;
      ENTERPSTATE(ncp->program);
      }
#endif                                  /* NativeCoswitch */
#else                                   /* Concurrent */
   ENTERPSTATE(ncp->program);
#endif                                  /* Concurrent */
#endif                                  /* !COMPILER */

#if defined(PthreadCoswitch) && !defined(NativeCoswitch) && \
    (!COMPILER || ConcurrentCOMPILER)
   /*
    * Each co-expression has its own posix thread, and with it its own
    * thread state.
    */
#ifdef MultiProgram
   (curtstate->Threadblk ? curtstate->Threadblk->tstate :
                           &roottstate)->Running = ncp->program;
#endif                                  /* MultiProgram */
   curtstate = ncp->tstate;
#ifdef Concurrent
   /* once threads run, each one finds its state in thread-local storage */
   if (!is_concurrent)
#endif                                  /* Concurrent */
      global_curtstate = ncp->tstate;
#endif                                  /* PthreadCoswitch && ... */

#ifdef Concurrent
#ifdef NativeCoswitch
   if (!IS_TS_ATTACHED(ncp->status)){
    glbl_argp = ncp->es_argp;
    BlkLoc(k_current) = (union block *)ncp;
   }
   #if COMPILER || ConcurrentCOMPILER
   coexpr_fnc = ncp->fnc;
   #endif                               /* COMPILER && !ConcurrentCOMPILER */
#endif                                  /* NativeCoswitch */
#else                                   /* Concurrent */
    glbl_argp = ncp->es_argp;
    BlkLoc(k_current) = (union block *)ncp;
   #if COMPILER && !ConcurrentCOMPILER
   /* ConcurrentCOMPILER moved this into the nctramp trampoline? */
   coexpr_fnc = ncp->fnc;
   #endif                               /* COMPILER && !ConcurrentCOMPILER */
#endif                                  /* Concurrent */

#ifdef MultiProgram
   /*
    * From here on out, A_MTEvent looks like a A_Coact.
    */
   if (swtch_typ == A_MTEvent)
      swtch_typ = A_Coact;
#endif                                  /* MultiProgram */

   ncp->coexp_act = swtch_typ;

#if defined(Concurrent) && defined(PthreadCoswitch)
   /* the co-expression runs for this thread, also in a state of its own */
   if (ccp->tstate && ncp->tstate && ccp->tstate != ncp->tstate)
      ncp->tstate->Threadblk = ccp->tstate->Threadblk;
#endif                                  /* Concurrent && PthreadCoswitch */

   /*
    *  Transfer the Async status
    */
   SET_FLAG_ATOMIC(ncp->status, Ts_Async);
   UNSET_FLAG_ATOMIC(ccp->status, Ts_Async);
   /*
    * Time to switch context to the new co-expression.
    * the type of switch depends on whether the new co-expression
    * has its own attached thread or not.
    */

    MUTEX_LOCKBLK(ncp, "lock co-expression");

#ifdef PthreadCoswitch
   if (IS_TS_ATTACHED(ncp->status)) {
      MUTEX_UNLOCKBLK(ncp, "lock co-expression");
#ifndef NativeCoswitch
      /*
       * With pthreadcoswitch each co-expression has its own tstate,
       * so &subject/&pos/&random must be transferred explicitly.  With native
       * coswitch the tstate is shared and this is unnecessary.
       * K_level (&level) is not among them: TRANSFER_KLEVEL assigned it
       * above, or not, depending on the kind of switch.
       * Kywd_err (&error) and Kywd_trc (&trace) live in progstate.  Mirror the rest
       * of the keyword/scanner TLS that native coswitch shares through one tstate.
       * Only within a program: native coswitch gives each program its own
       * tstate (see ENTERPSTATE above), so &subject etc. stay apart.
       */
      if (ccp->tstate && ncp->tstate && ccp->tstate != ncp->tstate
#ifdef MultiProgram
          && ccp->program == ncp->program
#endif                                  /* MultiProgram */
          ) {
         struct threadstate *const from = ccp->tstate;
         struct threadstate *const to = ncp->tstate;
         to->ksub = from->ksub;
         to->Kywd_pos = from->Kywd_pos;
         to->Kywd_ran = from->Kywd_ran;
         to->Rng_engine = from->Rng_engine;
         to->Rng_lcg = from->Rng_lcg;
         to->K_errornumber = from->K_errornumber;
         to->K_errortext = from->K_errortext;
         to->K_errorvalue = from->K_errorvalue;
         to->Have_errval = from->Have_errval;
         to->T_errornumber = from->T_errornumber;
         to->T_have_val = from->T_have_val;
         to->T_errorvalue = from->T_errorvalue;
#ifdef PatternType
         to->K_patindex = from->K_patindex;
#endif                                  /* PatternType */
         }
#else                                   /* NativeCoswitch */
      needsem(ccp);
      needsem(ncp);
#endif                                  /* NativeCoswitch */
      pthreadcoswitch(ccp, ncp, ccp->status, ncp->status );
      }
   else
#endif                                  /* PthreadCoswitch */
   {
      /*
       * with native coswitch, the OS-level thread is reattaching
       * to the new co-expression and will be no longer attached
       * to the current co-expression
       */
      SET_FLAG_ATOMIC(ncp->status, Ts_Attached);
      MUTEX_UNLOCKBLK(ncp, "lock co-expression");
      UNSET_FLAG_ATOMIC(ccp->status, Ts_Attached);
#ifdef NativeCoswitch
      coswitch(ccp->cstate, ncp->cstate, first);
#else                                   /* NativeCoswitch */
      /*
       * This should never happen: if pthread and coswitch are not available
       * we would not have coexpressions in the first place,
       * but just to make it clear:
       */
       syserr("coswitch() is required but not implemented");
#endif                                  /* NativeCoswitch */
   }

   /*
    * Beware!  Native co-expression switches may not save all registers,
    * they might only preserve enough to immediate return.  Local variables
    * like ccp might not be correct after the coswitch.  We used to dodge
    * this by using the global, k_current, but that's not global anymore.
    */
#ifdef PthreadCoswitch
   curtstate =  global_curtstate ? global_curtstate : TSTATE_GET();
#endif                                  /* PthreadCoswitch */

#if COMPILER
   /*
    * This co-expression goes on where it was.  When it has a posix thread
    * of its own, the others could not set these for it.
    */
   if (line_info) {
      file_name = BlkD(k_current,Coexpr)->file_name;
      line_num = BlkD(k_current,Coexpr)->line_num;
      }
#endif                                  /* COMPILER */

   return BlkD(k_current,Coexpr)->coexp_act;

#endif                                  /* CoExpr */
   }

#ifdef CoExpr
/*
 * new_context - determine what function to call to execute the new
 *  co-expression; this completes the context switch.
 */
void new_context(int fsig, dptr cargp)
   {
   continuation cf;
   CURTSTATVAR();

   //SYNC_GLOBAL_CURTSTATE();

   if (coexpr_fnc != NULL) {
      cf = coexpr_fnc;
      coexpr_fnc = NULL;
      (*cf)();
      }
   else
#if COMPILER
      syserr("new_context() called with no coexpr_fnc defined");
#else                                   /* COMPILER */
#ifdef TSTATARG
      interp(fsig, cargp, CURTSTATARG);
#else                                    /* TSTATARG */
      interp(fsig, cargp);
#endif                                   /* TSTATARG */
#endif                                  /* COMPILER */
   }
#else                                   /* CoExpr */
/* dummy new_context if co-expressions aren't supported */
void new_context(fsig,cargp)
int fsig;
dptr cargp;
   {
   syserr("new_context() called, but co-expressions not implemented");
   }
#endif                                  /* CoExpr */


#ifdef PthreadCoswitch
/*
 * pthreads.c -- Icon context switch code using POSIX threads and semaphores
 *
 * This code implements co-expression context switching on any system that
 * provides POSIX threads and semaphores.  It requires Icon 9.4.1 or later
 * built with "#define CoClean" in order to free threads and semaphores when
 * co-expressions are collected.  It is typically much slower when called
 * than platform-specific custom code, but of course it is much more portable,
 * and it is typically used infrequently.
 *
 * Unnamed semaphores are used unless NamedSemaphores is defined.
 * This is systems that do not have unnamed semaphores such as Mac OS.
 */

#if 0
static int pco_inited = 0;              /* has first-time initialization been done? */
#endif

/*
 * coswitch(old, new, first) -- switch contexts.
 */

int pthreadcoswitch(struct b_coexpr *old, struct b_coexpr *new, word ostat, word nstat)
{
#ifdef Graphics3D
   u3d_handoff(new->glbaton);           /* its OpenGL context goes along */
#endif                                  /* Graphics3D */
   sem_post(new->semp);                 /* unblock the new thread */
   SEM_WAIT(old->semp);                 /* block this thread */

   if (old->alive<1) {
      pthread_exit(NULL);               /* if unblocked because unwanted */
      }
#ifdef Graphics3D
   u3d_takeover(old->glbaton);
#endif                                  /* Graphics3D */

   //SYNC_GLOBAL_CURTSTATE();

   return 0;                            /* else return to continue running */
   }

/*
 * coclean(old) -- clean up co-expression state before freeing.
 */
void coclean(struct b_coexpr *cp) {
  struct region *strregion=NULL, *blkregion=NULL;
  int had_thread = 0;

#ifdef Concurrent
  if (cp->tstate){
    strregion = cp->tstate->Curstring;
    blkregion = cp->tstate->Curblock;
  }
#endif                  /* Concurrent */

  if (!IS_TS_THREAD(cp->status) || cp->alive==-1){
    CURTSTATE();

#ifdef Concurrent
      if (cp == curtstate->c) {
         /*
         * If the thread is cleaning itself, exit, what about tls chain?
         */
         cp->alive = -1;         /* signal thread to exit */
         cp->have_thread = 0;
   #ifndef NO_COEXPR_SEMAPHORE_FIX
         if (cp->semp) {SEM_CLOSE(cp->semp); cp->semp = NULL;}
   #endif                  /* NO_COEXPR_SEMAPHORE_FIX */
         pthread_exit(0);
      }
#ifdef MultiProgram
      else if (cp == rootpstate.Mainhead)
         return;                /* a loaded program's &main has id 1 too */
#else                                   /* MultiProgram */
      else if (cp->id == 1 && cp->id == curtstate->c->id)
         return;
#endif                                  /* MultiProgram */
#endif                  /* Concurrent */

    cp->alive = -1;         /* signal thread to exit */
    if (cp->have_thread){
      /* a thread that already exited closed its semaphore */
      if (cp->semp)
         sem_post(cp->semp);    /* unblock it */
      THREAD_JOIN(cp->thread, NULL);    /* wait for thread to exit */
      cp->alive = -2;           /* mark it as joined */
      cp->have_thread = 0;
      had_thread = 1;           /* still return its private heaps below */
    }
    if (!IS_TS_THREAD(cp->status)) {
#ifndef NO_COEXPR_SEMAPHORE_FIX
      if (cp->semp) {SEM_CLOSE(cp->semp); cp->semp = NULL;}
#endif                  /* NO_COEXPR_SEMAPHORE_FIX */
#ifdef Concurrent
#ifdef PthreadCoswitch
      if (cp->tstate) {
         if (had_thread) {
            /*
             * Pthread coswitch: dedicated thread was joined above; only the GC
             * thread runs here (sweep path); mutators are stopped.
             * No public-heap mutex for swap2publicheap — same stop-the-world
             * invariant as elsewhere (e.g. rmemmgt.r notes only GC touches the
             * TLS chain during collection).
             */
            if (CHECK_FLAG(cp->status, Ts_Posix) && blkregion) {
               swap2publicheap(blkregion, NULL, &public_blockregion);
               swap2publicheap(strregion, NULL, &public_stringregion);
               }
            tlschain_remove(cp->tstate);
            }
         else {
            /*
             * Native coswitch: tstate is shared (curtstate) across coexprs.
             * Do not tlschain_remove/free; only drop the back-pointer.
             */
            if (cp->tstate->c == cp)
               cp->tstate->c = NULL;
            }
         cp->tstate = NULL;
         }
#endif                                  /* PthreadCoswitch */
#endif                  /* Concurrent */
      return;
    }

  }
  else if (cp->alive==1) { /* the current thread is done, called this to exit */
    /* give up the heaps owned by the thread */
#ifdef Concurrent
    if (blkregion){
      MUTEX_LOCKID_CONTROLLED(MTX_PUBLICBLKHEAP);
      swap2publicheap(blkregion, NULL,  &public_blockregion);
      MUTEX_UNLOCKID(MTX_PUBLICBLKHEAP);

      MUTEX_LOCKID_CONTROLLED(MTX_PUBLICSTRHEAP);
      swap2publicheap(strregion, NULL,  &public_stringregion);
      MUTEX_UNLOCKID(MTX_PUBLICSTRHEAP);
    }
#endif                  /* Concurrent */
    /*
     * Mark the thread dead and wake everyone waiting on its queues.  This
     * must happen under each queue's mutex: a receiver checks alive and
     * then waits while holding it, so an unlocked store-and-signal can
     * fall between the two and the wakeup is lost for good.  Broadcast,
     * since every waiter must see that no more values are coming.
     */
    {
    int hasq;
#if defined(HAVE_ATOMIC_BUILTINS)
    hasq = CE_QUEUES_READY(cp);
#else                                   /* HAVE_ATOMIC_BUILTINS */
    /* CE_QUEUES_READY() is always false here; look under the lock */
    MUTEX_LOCKID_CONTROLLED(MTX_CEQUEUES);
    hasq = (cp->cequeue.dword == D_List);
    MUTEX_UNLOCKID(MTX_CEQUEUES);
#endif                                  /* HAVE_ATOMIC_BUILTINS */
    if (!hasq)
       cp->alive = -8;  /* no queues, so no one waits on them */
    else {
    struct b_list *qp;

    qp = BlkD(cp->outbox, List);
    MUTEX_LOCKBLK_CONTROLLED(qp, "coclean(): outbox mutex");
    qp = BlkD(cp->outbox, List);   /* may have moved while we waited */
    cp->alive = -8;
    pthread_cond_broadcast(condvars[qp->cvempty]);
    MUTEX_UNLOCKBLK(qp, "coclean(): outbox mutex");

    qp = BlkD(cp->inbox, List);
    MUTEX_LOCKBLK_CONTROLLED(qp, "coclean(): inbox mutex");
    qp = BlkD(cp->inbox, List);
    pthread_cond_broadcast(condvars[qp->cvfull]);
    MUTEX_UNLOCKBLK(qp, "coclean(): inbox mutex");
    }
    }

    /*
     * Leave the TLS chain.  The collector marks every tstate on it as a
     * root, including K_current, so a finished thread left there kept its
     * co-expression, stacks and queues alive forever and was re-marked by
     * every later collection.  The tstate memory itself stays: other
     * co-expressions this thread activated may still point at it.  It is
     * freed when this co-expression is collected; see
     * release_thread_tstate().
     */
    if (cp->tstate) {
       MUTEX_LOCKID(MTX_TLS_CHAIN);
       MUTEX_LOCKID(MTX_STRINGTOTAL);
       MUTEX_LOCKID(MTX_BLOCKTOTAL);
       tlschain_unlink(cp->tstate);
       MUTEX_UNLOCKID(MTX_BLOCKTOTAL);
       MUTEX_UNLOCKID(MTX_STRINGTOTAL);
       MUTEX_UNLOCKID(MTX_TLS_CHAIN);
       }

    /*
     * Finish with the co-expression block while still counted in: once
     * counted out, a collection may sweep it and join this thread.  The
     * semaphore stays open until then: signal() may still post to it.
     */
    /*
     * The tended chain (and, in compiled code, the procedure frames) live
     * on this thread's C stack, which goes away with the thread.  Drop
     * them so that a collection that reaches the co-expression later
     * does not follow them.
     */
    cp->es_tend = NULL;
#if COMPILER
    cp->es_pfp = NULL;
#endif                                  /* COMPILER */
    cp->alive = -1;
    DEC_NARTHREADS;
    pthread_exit(NULL);
  }


#ifndef NO_COEXPR_SEMAPHORE_FIX
  if (cp->semp) {
    SEM_CLOSE(cp->semp);    /* close/destroy associated semaphore */
    cp->semp = NULL;
  }
#else
  SEM_CLOSE(cp->semp);    /* close/destroy associated semaphore */
#endif                  /* NO_COEXPR_SEMAPHORE_FIX */
#ifdef Concurrent
  /*
   * A thread's co-expression is being collected; only the collector is
   * running.
   */
  release_thread_tstate(cp);
#endif                  /* Concurrent */

  return;
}

/*
 * makesem(cp) -- initialize semaphore in co-expression.
 */
void makesem(struct b_coexpr *cp) {
   #ifdef NamedSemaphores               /* if cannot use unnamed semaphores */
      char name[50];
      sprintf(name, "i%ld-%ld.sem", (long)getpid(), (long) cp->id);
      cp->semp = sem_open(name, O_CREAT, S_IRUSR | S_IWUSR, 0);
      if (cp->semp == (sem_t *)SEM_FAILED)
         handle_thread_error(errno, FUNC_SEM_OPEN, "make_sem():cannot create semaphore");
      sem_unlink(name);
   #else                                /* NamedSemaphores */
      if (sem_init(&cp->sema, 0, 0) == -1)
         handle_thread_error(errno, FUNC_SEM_INIT, "make_sem():cannot init semaphore");
      cp->semp = &cp->sema;
   #endif                               /* NamedSemaphores */
   }

/*
 * needsem(cp) -- make the semaphore of co-expression cp unless it has one.
 *  Only a thread waits on one, so a co-expression gets it with its thread,
 *  or when it has to wait or be woken as a thread is.
 */
void needsem(struct b_coexpr *cp)
{
   MUTEX_LOCKBLK(cp, "needsem(): co-expression mutex");
   if (cp->semp == NULL)
      makesem(cp);
   MUTEX_UNLOCKBLK(cp, "needsem(): co-expression mutex");
}

#ifdef Concurrent
pthread_key_t tstate_key;
struct threadstate * alloc_tstate()
{
   struct threadstate *ts = malloc(sizeof(struct threadstate));
   if (ts == NULL) syserr("alloc_tstate(): Out of memory");
   return ts;
}
#endif                                  /* Concurrent */

/*
 * nctramp() -- trampoline for calling new_context(0,0).
 */
void *nctramp(void *arg)
{
   struct b_coexpr *ce = (struct b_coexpr *) arg;
#if UNIX
   segv_thread_init(NULL, 0);           /* signal stack for segvtrap() */
#endif                                  /* UNIX */
#ifdef Concurrent
/*   sigset_t mask; */

    struct threadstate *curtstate;
    curtstate = (ce->tstate ? ce->tstate : alloc_tstate());
#ifdef MultiProgram
    curtstate->pstate = ce->program;
#endif                                  /* MultiProgram */
    TSTATE_SET(curtstate);

  /*
   * Mask all allowed signals, the main thread takes care of them
   */

/*  sigfillset(&mask);
  pthread_sigmask(SIG_BLOCK, &mask, NULL);
*/
   curtstate->c = ce;

#if ConcurrentCOMPILER
     coexpr_fnc = ce->fnc;
#endif                                  /* ConcurrentCOMPILER */

   if (ce->isProghead)                  /* initprogram() did the rest */
      curtstate->tid = pthread_self();
   else
      init_threadstate(curtstate);
   tlschain_add(curtstate, ce);
   rng_inherit(curtstate, ce);          /* the creator's engine, if any */
#host #ifdef PTHREAD_CANCEL_ENABLE
   pthread_setcancelstate(PTHREAD_CANCEL_ENABLE, NULL);
#host #endif                            /* PTHREAD_CANCEL_ENABLE */

   k_level = ce->tmplevel;
   if (ce->title != T_Coexpr) {
      fprintf(stderr, "warning ce title is %ld\n", (long)ce->title);
      }
#if 0
   pfp = ce->es_pfp;
   efp = ce->es_efp;
   gfp = ce->es_gfp;
   tend = ce->es_tend;
   ipc = ce->es_ipc;
   ilevel = ce->es_ilevel;
   sp = ce->es_sp;
#endif

#if !COMPILER
   stack = ce->es_stack;
   stackend = ce->es_stackend;
#endif                                  /* !COMPILER */
   glbl_argp = ce->es_argp;
   k_current.dword = D_Coexpr;
   BlkLoc(k_current) = (union block *)ce;

#if COMPILER
   init_threadheap(curtstate, ce->ini_blksize, ce->ini_ssize);
#else
   if (!ce->isProghead)
      init_threadheap(curtstate, ce->ini_blksize, ce->ini_ssize, NULL);
#endif

#endif                                  /* Concurrent */
   SEM_WAIT(ce->semp);                  /* wait for signal */
#ifdef Graphics3D
   u3d_takeover(ce->glbaton);
#endif                                  /* Graphics3D */
#ifdef Concurrent
   /* a co-expression with its own OS thread gets this from co_chng() */
   if (IS_TS_THREAD(ce->status))
      curtstate->Threadblk = ce;
#endif                                  /* Concurrent */
   new_context(0, 0);                   /* call new_context; will not return */
   syserr("new_context returned to nctramp");
   return NULL;
   }
#endif                                  /* PthreadCoswitch */

#ifdef Concurrent

pthread_mutexattr_t rmtx_attr;  /* recursive mutex attr ready to be used */
pthread_t TCthread;
AtomicInt thread_call;
AtomicInt NARthreads;
pthread_cond_t cond_tc;

#ifndef NamedSemaphores
sem_t sem_tc;
#endif /* NamedSemaphores */

/*
 * sem_tcp points to sem_tc on non Mac systems and to the return
 * from sem_open() on Macs
 */
sem_t *sem_tcp;


pthread_cond_t **condvars;
word* condvarsmtxs;
word maxcondvars;
word ncondvars;

pthread_mutex_t **mutexes[MutexChunks];
word maxmutexes;
AtomicWord nmutexes;                    /* bounds-checked without MTX_MUTEXES */

void init_threads()
{
   int i;

#if HAVE_LIBSSL
   /*
    * Keep OpenSSL from tearing itself down in an atexit() handler.  A
    * program may end while another thread is still in a TLS handshake
    * (a server finishing SSL_accept() after its client has gone), and
    * that thread then takes a lock OPENSSL_cleanup() has already freed:
    * a SIGSEGV after the program's output is done.  This must be the
    * first OpenSSL call; the process exits anyway.
    */
#host #ifdef OPENSSL_INIT_NO_ATEXIT
   OPENSSL_init_crypto(OPENSSL_INIT_NO_ATEXIT, NULL);
#host #endif
#endif                                  /* HAVE_LIBSSL */

   pthread_mutexattr_init(&rmtx_attr);
   pthread_mutexattr_settype(&rmtx_attr,PTHREAD_MUTEX_RECURSIVE);
#if !ConcurrentCOMPILER
   rootpstate.mutexid_stringtotal = MTX_STRINGTOTAL;
   rootpstate.mutexid_blocktotal = MTX_BLOCKTOTAL;
#else
   mutexid_stringtotal = MTX_STRINGTOTAL;
   mutexid_blocktotal = MTX_BLOCKTOTAL;
#endif                                 /* ConcurrentCOMPILER */

   CV_INIT(&cond_tc, "init_threads()");

#ifdef NamedSemaphores
   /* Mac OS X has sem_init(), so it is POSIX compliant.
    * Unfortunately, POSIX compliance does not mean it must work, just be there.
    * On OS X, sem_init() always fails, so we use named semaphores instead.
    */
   {
   char name[50];
   sprintf(name, "gc%ld.sem", (long)getpid());
   sem_tcp = sem_open(name, O_CREAT, S_IRUSR | S_IWUSR, 1);
   if (sem_tcp == (sem_t *)SEM_FAILED)
      handle_thread_error(errno, FUNC_SEM_OPEN,
                          "thread_init():cannot create GC semaphore");

   /* There's not much we can do if sem_unlink fails, so ignore return value */
   (void) sem_unlink(name);
   }
#else
   sem_tcp = &sem_tc;
   if (0 != sem_init(sem_tcp, 0, 1))
      handle_thread_error(errno, FUNC_SEM_INIT,
                          "thread_init():cannot init GC semaphore");
#endif /* NamedSemaphores */

   maxmutexes = MutexChunkSize;
   mutexes[0] = malloc(maxmutexes * sizeof(pthread_mutex_t *));
   if (mutexes[0]==NULL) syserr("init_threads(): out of memory for mutexes!");

   ncondvars = 0;
   maxcondvars = 10*1024;
   condvars = malloc(maxcondvars * sizeof(pthread_cond_t *));
   condvarsmtxs = malloc(maxcondvars * WordSize);
   if (condvars==NULL || condvarsmtxs==NULL)
      syserr("init_threads(): out of memory for condition variables!");

   nmutexes = NUM_STATIC_MUTEXES;

   for(i=0; i<NUM_STATIC_MUTEXES-1; i++)
      if (i != MTX_XCOLORS)
         MUTEX_INITID(i, NULL);

   /* recursive mutexes: X11 display colors, initial clause */
   MUTEX_INITID( MTX_XCOLORS, &rmtx_attr);
   MUTEX_INITID( MTX_INITIAL, &rmtx_attr);
}

void clean_threads()
{
   /*
    * Make sure that mutexes, thread stuff are initialized before cleaning
    * them. If not, just return; this might happen if iconx is called with
    * no args, for example.
    */

  /*
 * IMPORTANT NOTICE:
 * Disable mutex/condvars clean up for now. Leave this to the OS.
 * Some code/libraries think this should be alive, even though we
 * are doing this at exit time.
 *
 * update ON March 28, 2017: clean cond_tc/sem_tcp was commented out as well
 * destorying these while other threads still waiting on them leaves
 * the system ins a state of "limbo" causing it to hang in some cases
 */


  #if 0
   {
        int i;

   pthread_cond_destroy(&cond_tc);

   if (sem_tcp)
      SEM_CLOSE(sem_tcp);               /* close/destroy TC semaphore */

   /*  keep MTX_SEGVTRAP_N alive        */
   for(i=1; i<nmutexes; i++){
      pthread_mutex_destroy(MUTEXID(i));
      free(MUTEXID(i));
      }

   pthread_mutexattr_destroy(&rmtx_attr);

   for(i=0; i<ncondvars; i++){
      pthread_cond_destroy(condvars[i]);
      free(condvars[i]);
      }

   free(condvars);
   free(condvarsmtxs);
   }
#endif
}

/*
 * before_threads() - what has to be done before the first thread starts.
 *
 * Haiku's C library loads a library of its own when a program first uses
 * a time function, as OpenSSL does to check a certificate.  exit() in
 * R1 beta 6 does not wait for a thread that is loading a library, and
 * runs the end of the half loaded one: error 302.  Load it now.
 */
void before_threads(void)
{
#host #ifdef __HAIKU__
   static int done = 0;

   if (!done) {
      done = 1;                 /* the first call has no other thread */
      tzset();
      }
#host #endif
}

/*
 * halt_thread() - stop the calling thread while another ends the program.
 * It counts out and sleeps until the process exits.
 */
static void halt_thread(void)
{
   DEC_NARTHREADS;
   while (1)
      usleep(10000);
}

/*
 * Function thread_control() governs when to run and when to stop threads.
 * Called by any place in the runtime system when it needs to stop all the
 * threads, notably garbage collection and runtime errors.  Not yet
 * implemented: ability to stop/resume individual threads.
 *
 * Legal values for the parameter (action) are:
 *   0==put this thread to sleep
 *   1==wakeup all
 *   2==stop all threads
 *   3==kill all threads
 */
void thread_control(int action)
{
   static int tc_queue=0;        /* how many threads are waiting for TC */
   /*
    * A collection clears this, and c_exit() publishes TC_KILLALLTHREADS.
    * Both stores take MTX_COND_TC.  The variable is atomic because
    * TC_ANSWERCALL reads it without that mutex, after it has seen
    * thread_call.
    */
   static AtomicInt action_in_progress=TC_NONE;
   // The co-expression of the thread who is in control; the &main of each
   // loaded program has the same id
   static AtomicWord master_thread = 0;  /* read unlocked on entry */
   static pthread_t exiting;     /* in c_exit(); set under MTX_COND_TC */
#ifdef GC_TIMING_TUNING
/* timing for GC, for testing and performance tuning */
   struct timeval    tp;
   static word t_init=0;
   static word first_thread=0;
   static word thrd_t=0;
   static word lastgc_t=0;
   static word gc_count=-5;
   static word tot = 0;
   static word tot_lastgc=0;
   static word tot_gcwait=0;
   word tmp;
#endif

   CURTSTATE();

   switch (action){
      case TC_ANSWERCALL:{
         /*---------------------------------*/
         /*
          * Acquire the store of thread_call, so the action published
          * before it is visible.  A load rather than a fence, which
          * ThreadSanitizer would not see.
          */
         (void) ATOMIC_LOAD_ACQUIRE(thread_call);
         switch (ATOMIC_LOAD_ACQUIRE(action_in_progress)){
            case TC_KILLALLTHREADS:{
               halt_thread();
               break;
               }
            default:{
               /*
                *  Check to see if it is necessary to do GC for the current thread.
                *  Hopefully we will force GC to happen if that is the case.
                */
               if ((curtblock->end - curtblock->free) /
                   (double) (curtblock->end - curtblock->base) < 0.09) {
                  if (!reserve(Blocks, curtblock->end - curtblock->free + 100))
                     fprintf(stderr, " Disaster! in thread_control. \n");
                  return;
                  }


               /* The thread that gets here should block and wait for TC to finish. */

               /*
                * Lock MUTEX_COND_TC mutex and wait on the condition variable cond_gc.
                * note that pthread_cond_wait will block the thread and will automatically
                * and atomically unlock mutex while it waits.
                */

               /*
                * Count out before taking MTX_COND_TC, not inside it: the
                * thread ending the collection holds MTX_NARTHREADS when it
                * takes MTX_COND_TC.  If the collection ends in between,
                * thread_call is already clear and there is no wait.
                */
               MUTEX_LOCKID(MTX_NARTHREADS);
               NARthreads--;
               MUTEX_UNLOCKID(MTX_NARTHREADS);
               MUTEX_LOCKID(MTX_COND_TC);
               CV_WAIT_ON_EXPR(ATOMIC_LOAD(thread_call), &cond_tc, MTX_COND_TC);
               MUTEX_UNLOCKID(MTX_COND_TC);

               /*
                * wake up call received! TC is over. increment NARthread
                * and go back to work
                */

               INC_NARTHREADS_CONTROLLED;
               return;

               } /* default */
            } /* switch (action_in_progress)  */
         break;
         /*---------------------------------*/
         }
      case TC_WAKEUPCALL:{
         if (tc_queue){  /* Other threads are waiting for TC to take control */

            /* lock MUTEX_COND_TC mutex and wait on the condition variable
             * cond_gc.
             * note that pthread_cond_wait will block the thread and will
             * automatically and atomically unlock the mutex while it is
             * blocking the thread.
             */

            MUTEX_UNLOCKID(MTX_NARTHREADS);
            MUTEX_UNLOCKID(MTX_THREADCONTROL);

            MUTEX_LOCKID(MTX_COND_TC);
            /* wake up another TCthread and go to sleep */
            sem_post(sem_tcp);

            CV_WAIT_ON_EXPR(ATOMIC_LOAD(thread_call), &cond_tc, MTX_COND_TC);

            MUTEX_UNLOCKID(MTX_COND_TC);

            /* Another TC thread just woke me up!
             * TC is over. Increment NARthreads and return.
             */
            MUTEX_LOCKID(MTX_NARTHREADS);
            NARthreads++;
            MUTEX_UNLOCKID(MTX_NARTHREADS);
            return;
            }
         /*
          * GC is over, reset GCthread and wakeup all threads.
          * reset (post) sem_gc to be ready for the next GC round
          */

         /*
          * Clear the call under MTX_COND_TC: the threads answering it test
          * thread_call and wait on cond_tc while holding that mutex, so
          * clearing it unlocked could fall between a thread's test and its
          * wait, and the broadcast below would be lost.
          */
         MUTEX_LOCKID(MTX_COND_TC);
         /*
          * c_exit() may already have published TC_KILLALLTHREADS under
          * this same mutex.  Clearing the call or the action then would
          * undo the shutdown.
          */
         if (ATOMIC_LOAD(action_in_progress) != TC_KILLALLTHREADS) {
            ATOMIC_STORE_SC(thread_call, 0);
            ATOMIC_STORE(action_in_progress, TC_NONE);
            }
         MUTEX_UNLOCKID(MTX_COND_TC);
         NARthreads++;
         sem_post(sem_tcp);
         MUTEX_UNLOCKID(MTX_NARTHREADS);
         MUTEX_UNLOCKID(MTX_THREADCONTROL);

#ifdef GC_TIMING_TUNING
/* timing for GC, for testing and performance tuning */

        gettimeofday(&tp, NULL);
        tmp =  tp.tv_sec * 1000000 + tp.tv_usec-t_init;
        if (gc_count>0){
           tot += tmp;
           printf("========total GC time (ms):%d   av=%d\n", tmp/1000,
                                    tot/1000/gc_count);
           }
        else
           printf("========total GC time (ms):%d\n", tmp/1000);

        t_init = 0;
        first_thread=0;
#endif

         ATOMIC_STORE(master_thread, 0);

         /* broadcast a wakeup call to all threads waiting on cond_tc */
         pthread_cond_broadcast(&cond_tc);

         return;
         }
      case TC_STOPALLTHREADS:{

        /*
         * First make sure this thread is not requesting this
         * in the middle of another request made by the same thread.
         * typically this happens if something went bad like
         * a segfault in the middle of an ongoing GC.
         * If this is the case, we can safely return.
         */
        if (ATOMIC_LOAD(master_thread) == (word)curtstate->c)
          return;

         /*
          * If there is a pending TC request, then block/sleep.
          * Make sure we do not start a GC in the middle of starting
          * a new Async thread. Precaution to avoid problems.
          */

         MUTEX_LOCKID(MTX_NARTHREADS);
         NARthreads--;
         tc_queue++;
         MUTEX_UNLOCKID(MTX_NARTHREADS);

         /* Allow only one thread to pass at a time!! */
         SEM_WAIT(sem_tcp);

#ifdef GC_TIMING_TUNING
/* timing for GC, for testing and performance tuning */

     if (t_init==0){
        first_thread=1;
         gc_count++;

        gettimeofday(&tp, NULL);
        thrd_t = t_init = tp.tv_sec * 1000000 + tp.tv_usec;

        if (lastgc_t!=0){

           if (gc_count>0){
              tot_lastgc+=thrd_t-lastgc_t;
              printf("+++++++++++++\ntime (ms) since last GC: %d    av=%d\n***********\n",
                                  (t_init-lastgc_t)/1000, tot_lastgc/1000/gc_count);
              }
           else
              printf("+++++++++++++\ntime (ms) since last GC: %d\n***********\n",
                                  (t_init-lastgc_t)/1000);
          }

         lastgc_t=t_init;

        }
#endif

         /* If another TCthread just woke me up, ensure that he is gone to sleep already! */
         MUTEX_LOCKID(MTX_COND_TC);
         MUTEX_UNLOCKID(MTX_COND_TC);

         MUTEX_LOCKID(MTX_THREADCONTROL);

         TCthread = pthread_self();
         ATOMIC_STORE_SC(thread_call, 1);
         /*
          * NARthreads should reach and stay at zero during TC.  The load
          * pairs with DEC_NARTHREADS_BASIC: once a thread's decrement is
          * seen, everything it wrote before counting out is visible.
          */
         while (1) {
            MUTEX_LOCKID(MTX_NARTHREADS);
            if (ATOMIC_LOAD_SC(NARthreads) <= 0) break;  /* unlock MTX_NARTHREADS after GC*/
            MUTEX_UNLOCKID(MTX_NARTHREADS);
            usleep(50);
            }

#ifdef GC_TIMING_TUNING
/* timing for GC, for testing and performance tuning */
        gettimeofday(&tp, NULL);
        tmp = tp.tv_sec * 1000000 + tp.tv_usec;
        if (gc_count>0 && first_thread){
           tot_gcwait +=tmp-t_init;
           first_thread=0;
           printf("@@@SUSPEND TIME: time (microsec) I waited to start GC=%d     Av=%d \n",
                        tmp-thrd_t, tot_gcwait/gc_count);
           }
           else
           printf("SAME GC Cycle:time (microsec) I waited to start GC=%d\n", tmp-thrd_t);
        thrd_t = tmp;
#endif


         /*
          * Now it is safe to proceed with TC with only the current thread running
          */
         tc_queue--;
         ATOMIC_STORE(master_thread, (word)curtstate->c);
         return;
         }
      case TC_KILLALLTHREADS:{
         /*
          * Wait until only this thread is running.  Publish the action
          * before the call, under the mutex a collection holds while it
          * clears both.  A thread that sees the call reads the action
          * after an acquire load in TC_ANSWERCALL, and must not see
          * TC_NONE and park as if for a collection.
          */
         MUTEX_LOCKID(MTX_COND_TC);
         if (ATOMIC_LOAD(action_in_progress) == TC_KILLALLTHREADS &&
             !pthread_equal(exiting, pthread_self())) {
            /*
             * Another thread is ending the program and waits for this one
             * to stop.
             */
            MUTEX_UNLOCKID(MTX_COND_TC);
            halt_thread();
            }
         exiting = pthread_self();
         ATOMIC_STORE_RELEASE(action_in_progress, action);
         ATOMIC_STORE_SC(thread_call, 1);
         MUTEX_UNLOCKID(MTX_COND_TC);
         while (1) {
            if (ATOMIC_LOAD_SC(NARthreads) <= 1) break;
            usleep(50);
            }

         /*action_in_progress = TC_NONE;*/
         ATOMIC_STORE(master_thread, (word)curtstate->c);
         return;
         }
      default:{

      }  /* switch (action) */
     }

  return;
}

#ifdef DEBUG
#if !ConcurrentCOMPILER
void howmanyblock()
{
  int i=0;
  struct region *rp;

  printf("here is what I have:\n");
  rp = curpstate->stringregion;
  while (rp){ i++;   rp = rp->Gnext; }
  rp = curpstate->stringregion->Gprev;
  while (rp){ i++;   rp = rp->Gprev; }
  printf(" Global string= %d\n", i);

  rp = curpstate->stringregion;
  i=0;
  while (rp){ i++; rp = rp->next;}
  rp = curpstate->stringregion->prev;
  while (rp){ i++;   rp = rp->prev; }

  printf(" local string= %d\n", i);

  rp = curpstate->blockregion;
  i=0;
  while (rp){i++; rp = rp->Gnext;}
  rp = curpstate->blockregion->Gprev;
  while (rp){ i++;   rp = rp->Gprev; }

  printf(" Global block= %d\n", i);

  rp = curpstate->blockregion;
  i=0;
  while (rp){i++; rp = rp->next; }
  rp = curpstate->blockregion->prev;
  while (rp){ i++;   rp = rp->prev; }

  printf(" local block= %d\n", i);
}
#endif                                /* ConcurrentCOMPILER */
#endif                                /* DEBUG */

#ifdef HAVE_C11_ATOMICS
/*
 * Count the calling thread back in without locking if no collection has
 * been requested.  Returns 0 if the caller must take the locked path.
 *
 * The collector stores thread_call and then reads NARthreads; this
 * increments NARthreads and then reads thread_call.  With all four
 * operations sequentially consistent, at least one side sees the other:
 * either the collector counts this thread and waits for it to reach a
 * safepoint and answer the call, or this thread sees the call, takes its
 * increment back, and waits out the collection on MTX_THREADCONTROL.
 */
int narthreads_inc_fast(void)
{
   if (ATOMIC_LOAD_SC(thread_call))
      return 0;
   ATOMIC_ADD_SC(NARthreads, 1);
   if (!ATOMIC_LOAD_SC(thread_call))
      return 1;
   ATOMIC_ADD_SC(NARthreads, -1);
   return 0;
}
#endif                                  /* HAVE_C11_ATOMICS */

void tlschain_add(struct threadstate *tstate, struct b_coexpr *cp)
{
/*TODO: Fixme: roottstate should be replaced with the current
 * program root tstate, ie. tstate->pstate->tstate
 * GC should know about this change as well
 */
   MUTEX_LOCKID(MTX_TLS_CHAIN);
   tstate->prev = roottstate.prev;
   tstate->next = NULL;
   roottstate.prev->next = tstate;
   roottstate.prev = tstate;
   if (cp){
      cp->tstate = tstate;
      tstate->c = cp;
      }
   else
      tstate->c = NULL;

   MUTEX_UNLOCKID(MTX_TLS_CHAIN);
}

/*
 * Take tstate off the TLS chain and fold its allocation totals into the
 * program's.  Safe to call on a tstate that is already off the chain.
 * Assumes MTX_TLS_CHAIN (and the totals mutexes) are held if needed; the
 * collector, running alone, doesn't need them.
 */
void tlschain_unlink(struct threadstate *tstate)
{
   if (!tstate || !tstate->prev) return;

   tstate->prev->next = tstate->next;
   if (tstate->next)
      tstate->next->prev = tstate->prev;
   else
      roottstate.prev = tstate->prev;   /* tlschain_add() appends here */
   tstate->prev = tstate->next = NULL;
#if ConcurrentCOMPILER
   /* ConcurrentCOMPILER has tstate but no pstate */
   dead_stringtotal += tstate->stringtotal;
   dead_blocktotal += tstate->blocktotal;
#else                                   /* ConcurrentCOMPILER */
   rootpstate.stringtotal += tstate->stringtotal;
   rootpstate.blocktotal += tstate->blocktotal;
#endif                                  /* ConcurrentCOMPILER */
   tstate->stringtotal = tstate->blocktotal = 0;
}

#if ConcurrentCOMPILER
static pthread_cond_t init_done_cv = PTHREAD_COND_INITIALIZER;

/*
 * init_begin - should the caller run the initial clause c?  It does if
 *  nobody has run it.  A recursive call skips it; any other thread waits
 *  until the thread running it is done.  MTX_INITIAL is taken CONTROLLED
 *  and waiting counts the thread out, so a collection can go on.
 */
int init_begin(struct init_clause *c)
{
   CURTSTATE_AND_CE();

   MUTEX_LOCKID_CONTROLLED_ALWAYS(MTX_INITIAL);
   for (;;) {
      if (c->done) {
         MUTEX_UNLOCKID_ALWAYS(MTX_INITIAL);
         return 0;
         }
      if (c->owner == NULL)
         break;
      if (c->owner == curtstate) {      /* recursion: skip it */
         MUTEX_UNLOCKID_ALWAYS(MTX_INITIAL);
         return 0;
         }
      DEC_NARTHREADS;
      pthread_cond_wait(&init_done_cv, MUTEXID(MTX_INITIAL));
      INC_NARTHREADS_CONTROLLED;
      }
   c->owner = curtstate;
   c->frame = pfp;
   MUTEX_UNLOCKID_ALWAYS(MTX_INITIAL);
   return 1;
}

/*
 * init_end - the initial clause c is done, or its owner left the frame
 *  by return, fail or suspend: wake the threads waiting for it.
 */
void init_end(struct init_clause *c)
{
   CURTSTATE();

   MUTEX_LOCKID_CONTROLLED_ALWAYS(MTX_INITIAL);
   c->done = 1;
   c->owner = NULL;
   c->frame = NULL;
   pthread_cond_broadcast(&init_done_cv);
   MUTEX_UNLOCKID_ALWAYS(MTX_INITIAL);
}
#endif                                  /* ConcurrentCOMPILER */

static struct threadstate *tstate_dead;   /* removed, not yet freed */

void tlschain_remove(struct threadstate *tstate)
{
   if (!tstate || !tstate->prev) return;

   tlschain_unlink(tstate);
   if (tstate->c && tstate->c->isProghead) return;

   /*
    * Only the collector removes a tstate, and the descriptors it marked
    *  in this tstate are still adjusted after the sweep, so free it once
    *  the collection is over (tlschain_reap()).
    */
   tstate->next = tstate_dead;
   tstate_dead = tstate;
}

/*
 * Free the thread states that tlschain_remove() took off the chain.
 */
void tlschain_reap(void)
{
   struct threadstate *t;

   while ((t = tstate_dead) != NULL) {
      tstate_dead = t->next;
      free(t);
      }
}

/*
 * Release the tstate of a thread whose co-expression cp is being
 * collected.  Only the collector is running and the thread has been
 * joined or has exited.  Co-expressions the thread activated took its
 * tstate (co_chng()); clear those references before freeing it.  A
 * thread exits through coclean(), which already gave its heaps to the
 * public lists and left the TLS chain; a tstate still on the chain did
 * not, so do both here.
 */
static void release_thread_tstate(struct b_coexpr *cp)
{
   struct threadstate *ts = cp->tstate;
   struct b_coexpr *ce;

   if (!ts) return;
   cp->tstate = NULL;

   if (ts->prev) {
      if (ts->Curblock)
         swap2publicheap(ts->Curblock, NULL, &public_blockregion);
      if (ts->Curstring)
         swap2publicheap(ts->Curstring, NULL, &public_stringregion);
      tlschain_unlink(ts);
      }

   for (ce = stklist; ce; ce = ce->nextstk)
      if (ce->tstate == ts)
         ce->tstate = NULL;

   if (!cp->isProghead)                 /* a loaded program's is part of it */
      free(ts);
}

/*
 * reuse_region - search region chain for a region having at least nbytes available
 * updated Mar 8 2017: Relax the requirements to only require the region size
 *                     to be >= nbytes but not necessarily nbytes/4 >= freebytes.
 *                     The rationale is that some of that memory could be reclaimed
 *                     after doing a garbage collection.
 */
static struct region *reuse_region(word nbytes, int region)
{
  struct region *curr, **pubregion, *pick=NULL;
  word freebytes = nbytes / 4;
  int mtx_id;

  if (region == Strings){
    mtx_id = MTX_PUBLICSTRHEAP;
    MUTEX_LOCKID_CONTROLLED(mtx_id);
    pubregion = &public_stringregion;
  }
  else{
    mtx_id = MTX_PUBLICBLKHEAP;
    MUTEX_LOCKID_CONTROLLED(mtx_id);
    pubregion = &public_blockregion;
  }

  for (curr = *pubregion; curr; curr = curr->Tnext) {
    if (curr->size >= nbytes) {
      // find a region that is big enough
      if (!pick)
        pick = curr;
      if (RegionFree(curr) >= freebytes) {
        // if the region has "enough" free memory just take it
        // and end the search
        pick = curr;
        break;
        }
      else if (RegionFree(pick) < RegionFree(curr))
        // if this region has more free memory, switch to it
        pick = curr;
      }
    }

  if (pick){
    if (pick->Tprev)
      pick->Tprev->Tnext = pick->Tnext;
    else
      *pubregion = pick->Tnext;

    if (pick->Tnext)
      pick->Tnext->Tprev = pick->Tprev;

    pick->Tnext= NULL;
    pick->Tprev = NULL;
  }

  MUTEX_UNLOCKID(mtx_id);
  return pick;
}

/*
 * Initialize separate heaps for (concurrent) threads.
 * At present, PthreadCoswitch probably uses this for Pthread coexpressions.
 *
 * There are now two cases to consider: threadheap for a new thread in the
 * current program, and threadheap for a newly loaded program.  Called from
 * nctramp() you are a new thread in the current program.  Called from
 * initprogram() in init.r, you are a newly loaded program (newp).
 *
 *
 */
#if COMPILER
void init_threadheap(struct threadstate *ts, word blksiz, word strsiz)
#else
void init_threadheap(struct threadstate *ts, word blksiz, word strsiz,
                     struct progstate *newp)
#endif
{
   struct region *rp;

#if !COMPILER
   if (newp == NULL) newp = curpstate;
#endif
   /*
    *  new string and block region should be allocated.
    */

   if (strsiz <  MinStrSpace)
      strsiz = MinStrSpace;
   if (blksiz <  MinAbrSize)
      blksiz = MinAbrSize;

   if((rp = reuse_region(strsiz, Strings)) != 0){
      ts->Curstring = rp;
      }
   else if ((rp = newregion(MinStrSpace, strsiz, Strings)) != 0) {
      MUTEX_LOCKID_CONTROLLED(MTX_STRHEAP);

#if COMPILER
      rp->prev = curstring;
      rp->next = curstring->next;
      if (curstring->next) curstring->next->prev = rp;
      curstring->next = rp;
#else
      /* attach rp after program's string region on prev/next */
      if (newp->stringregion) {
         rp->prev = newp->stringregion;
         rp->next = newp->stringregion->next;
         if (newp->stringregion->next)
            newp->stringregion->next->prev = rp;
         newp->stringregion->next = rp;
         }
      else
         newp->stringregion = rp;
#endif

      /* attach rp after curstring on Gprev/Gnext. */
      rp->Gprev = curstring;
      rp->Gnext = curstring->Gnext;
      if (curstring->Gnext) curstring->Gnext->Gprev = rp;
      curstring->Gnext = rp;

      MUTEX_UNLOCKID(MTX_STRHEAP);
      ts->Curstring = rp;
      }
    else
      syserr(" init_threadheap: insufficient memory for string region");

   if((rp = reuse_region(blksiz, Blocks)) != 0) {
      ts->Curblock = rp;
      }
   else if ((rp = newregion(MinAbrSize, blksiz, Blocks)) != 0) {
      MUTEX_LOCKID_CONTROLLED(MTX_BLKHEAP);

#if COMPILER
      rp->prev = curblock;
      rp->next = curblock->next;
      if (curblock->next) curblock->next->prev = rp;
      curblock->next = rp;
#else
      /* attach rp after program's block region on prev/next */
      if (newp->blockregion) {
         rp->prev = newp->blockregion;
         rp->next = newp->blockregion->next;
         if (newp->blockregion->next)
            newp->blockregion->next->prev = rp;
         newp->blockregion->next = rp;
         }
      else
         newp->blockregion = rp;
#endif

      /* attach rp after curblock on Gprev/Gnext. */
      rp->Gprev = curblock;
      rp->Gnext = curblock->Gnext;
      if (curblock->Gnext) curblock->Gnext->Gprev = rp;
      curblock->Gnext = rp;

      MUTEX_UNLOCKID(MTX_BLKHEAP);
      ts->Curblock = rp;
      }
    else
      syserr(" init_threadheap: insufficient memory for block region");
}

#endif                                  /* Concurrent */


#if HAVE_LIBPTHREAD

/*
 *  pthread errors handler
 */
void handle_thread_error(int val, int func, char* msg)
{
  if (!msg) msg = "";

   switch(func) {
   case FUNC_MUTEX_LOCK:
   case FUNC_MUTEX_TRYLOCK:
   case FUNC_MUTEX_UNLOCK:
      fprintf(stderr, "\nLock/Unlock mutex error-%s: ", msg);
      switch(val) {
         case EINVAL:
            fatalerr(180, NULL);
            break;
         case EBUSY:
            /* EBUSY is handled somewhere else, we shouldn't get here */
            return;
         }
      break;

   case FUNC_MUTEX_INIT:
      fprintf(stderr, "\nInit mutex error-%s: ", msg);
      break;

   case FUNC_MUTEX_DESTROY:
      fprintf(stderr, "\nDestroy mutex error-%s:", msg);
      switch(val) {
         case EBUSY:
/*          fprintf(stderr, "The implementation has detected an attempt to destroy the object referenced by mutex while it is locked or referenced (for example, while being used in a pthread_cond_wait() or pthread_cond_timedwait()) by another thread.");
*/
            return;
         default:
            fprintf(stderr, " pthread function error!\n ");
            return;
         }

   case FUNC_THREAD_JOIN:
      fprintf(stderr, "\nThread join error-%s:", msg);
      break;

   case FUNC_THREAD_CREATE:
      fprintf(stderr, "\nThread create error-%s:", msg);
      switch(val) {
         case EAGAIN:
            fprintf(stderr, "Insufficient resources to create another thread, or a system imposed limit on the number of threads was encountered.\n");
#if 0
            {
            struct rlimit rlim;
            getrlimit(RLIMIT_NPROC, &rlim);
            fprintf(stderr," Soft Limit: %u\n Hard Limit: %u\n",
               (unsigned int) rlim.rlim_cur, (unsigned int) rlim.rlim_max);
            }
#endif
            break;
         }
      break;

   case FUNC_COND_INIT:
         fprintf(stderr, "cond init error-%s\n ", msg);
         break;

   case FUNC_SEM_OPEN:
      fprintf(stderr, "sem open error-%s\n ", msg);
      break;

   case FUNC_SEM_INIT:
      fprintf(stderr, "sem init error-%s\n ", msg);
      break;

   default:
      fprintf(stderr, "\npthread function error-%s !\n", msg);
      break;
      }

      fprintf(stderr, "%s\n", strerror(val));
      syserr("");
      return;
}
#endif                                  /* HAVE_LIBPTHREAD */
