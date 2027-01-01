#if !COMPILER
/*
 * File: interp.r
 *  The interpreter proper.
 */

#include "../h/opdefs.h"

extern fptr fncentry[];
extern word istart[4]; extern int mterm;

#if MSDOS
   static union {
      pointer stkadr;
      word stkint;
   } stkword;
#endif                          /* MSDOS */

#ifdef OVLD
extern int *OpTab;
#endif

/*
 * Prototypes for static functions.
 */
#if E_Prem || E_Erem
static struct ef_marker *vanq_bound (struct ef_marker *efp_v,
                                      struct gf_marker *gfp_v);
static void vanq_proc (struct ef_marker *efp_v, struct gf_marker *gfp_v);
#endif                                  /* E_Prem || E_Erem */

/*
 * The following code is operating-system dependent [@interp.01]. Declarations.
 */

#if PORT
Deliberate Syntax Error
#endif                                  /* PORT */

#if MSDOS || MVS || UNIX || VM || VMS
   /* nothing needed */
#endif                                  /* MSDOS|| ... */

/*
 * End of operating-system specific code.
 */

#ifndef MultiProgram
word lastop;                    /* Last operator evaluated */
#endif                                  /* MultiProgram */

/*
 * A rewritten opcode is published with a release fence before a plain
 * store, and read with a plain load (and an acquire fence where the
 * operand is used; AbsOperandFence).  ThreadSanitizer does not model
 * fences, so in its builds the fetch is an acquire load and the store a
 * release store, which is what the fences stand for.  PutInstr publishes
 * in every build, so these are not under Concurrent.
 */
/*
 * An opcode is an int and its operands are words.  Where a word is wider
 * than an int the linker keeps operands word-aligned by following the
 * opcode with an Op_Noop when it has to (opndalign() in lcode.c), so
 * every word that is rewritten at run time stays aligned.  GetWord steps
 * over that padding by rounding the ipc up to a word boundary; the Noop
 * is not executed.  OpBefore(p) is the address of the opcode whose first
 * operand is at p.  No opcode with an operand is an Op_Noop, so a Noop
 * just before the operand is padding and the opcode is the int before it.
 * Icode that pads before the opcode instead (older icode files, and the
 * little the runtime system builds itself) works unchanged: its operands
 * directly follow their opcodes, and its Noops are executed.
 */
#if WordBits == IntBits
#define AlignIpc()
#define OpBefore(p) ((p) - 1)
#else                                   /* WordBits == IntBits */
#begdef AlignIpc()
   (ripc.opnd = (word *)(((uword)ripc.opnd + WordSize - 1) & -(uword)WordSize))
#enddef
#define OpBefore(p) ((p)[-1] == Op_Noop ? (p) - 2 : (p) - 1)
#endif                                  /* WordBits == IntBits */

#ifdef ThreadSanitizer
#define GetOp (word)__atomic_load_n(ripc.op++, __ATOMIC_ACQUIRE)
#define PeekOp (word)__atomic_load_n(ripc.op, __ATOMIC_ACQUIRE)
#define PublishOp(p, x) __atomic_store_n((p), (x), __ATOMIC_RELEASE)
#else                                   /* ThreadSanitizer */
#define GetOp (word)(*ripc.op++)
#define PeekOp (word)(*ripc.op)
#define PublishOp(p, x) do { ATOMIC_FENCE_RELEASE(); *(p) = (x); } while (0)
#endif                                  /* ThreadSanitizer */

/*
 * Is op an assignment, or one of its adaptive forms?
 */
#define IsAsgn(op) ((op) == Op_Asgn || ((op) >= Op_Asgn_G && (op) <= Op_Asgn_VU))

/*
 * Istate variables.
 */

#ifndef Concurrent
struct pf_marker *pfp = NULL;   /* Procedure frame pointer */
struct ef_marker *efp;          /* Expression frame pointer */
struct gf_marker *gfp;          /* Generator frame pointer */
inst ipc;                       /* Interpreter program counter */
inst oldipc;                    /* the previous ripc, fix returned line zero */
word *sp = NULL;                /* Stack pointer */
int ilevel;
#ifndef StackCheck
word *stack;                            /* Interpreter stack */
word *stackend;                         /* End of interpreter stack */
#endif                                  /* StackCheck */
#else                                   /* Concurrent */
/*
 * initial clauses in progress.  A clause is compiled as
 *
 *    L0: init L2 ; mark L1 ; body ; unmark ; L1: einit L0 ; L2:
 *
 * where init's operand is a relative offset to L2, like goto's.  The
 * first thread to reach a clause runs its body; the same thread reaching
 * it again (recursion) skips it, as in Icon; other threads wait until it
 * is done.  It is done at einit or when the owning procedure frame
 * returns, fails or suspends out of the body; either way the init is
 * rewritten into an agoto to L2.  MTX_INITIAL protects the list but is
 * not held while a body runs, so clauses of different procedures no
 * longer serialize.
 */
struct init_site {
   word *after;                         /* just past the init's operand */
   struct threadstate *owner;           /* thread running the body */
   struct pf_marker *frame;             /* its procedure frame */
#ifdef UniconLibrary
   int serial;                          /* init_serial when it started */
#endif                                  /* UniconLibrary */
   struct init_site *next;
   };
static struct init_site *init_sites;    /* protected by MTX_INITIAL */
static AtomicInt init_running;          /* how many; read without the lock */
#ifdef UniconLibrary
static AtomicInt init_serial;           /* clauses started; see init_mark() */
#endif                                  /* UniconLibrary */
static pthread_cond_t init_done_cv = PTHREAD_COND_INITIALIZER;

/*
 * Rewrite the init whose operand ends at after into "agoto L2", the same
 * rewrite Op_Goto does to itself (PutInstr): operand, fence, opcode.
 */
static void init_rewrite(word *after)
{
   inst at;
   word target = (word)after + after[-1];

   at.opnd = after - 1;
   at.opnd[0] = target;
   PublishOp(OpBefore(at.op), Op_Agoto);
}

/*
 * Finish the clause owned by (owner, frame), if any: rewrite its init,
 * drop it from the list and wake the threads waiting for it.  Called
 * with MTX_INITIAL held.  Returns 1 if there was one.
 */
static int init_finish(struct threadstate *owner, struct pf_marker *frame)
{
   struct init_site **isp, *site;

   for (isp = &init_sites; (site = *isp) != NULL; isp = &site->next)
      if (site->owner == owner && site->frame == frame) {
         init_rewrite(site->after);
         *isp = site->next;
         free(site);
         init_running--;
         pthread_cond_broadcast(&init_done_cv);
         return 1;
         }
   return 0;
}

/*
 * A procedure frame is being left by return, fail or suspend; finish an
 * initial clause it left without reaching einit.  The unlocked test is
 * enough for the owner, which made its own increment.
 *
 * MTX_INITIAL is always taken CONTROLLED: a thread can hold it while it
 * waits out a collection, and a thread blocking on it plainly would keep
 * the collector waiting.  Waiting counts the thread out, so the stack
 * pointer is synced first for the collector.
 */
#define InitFrameExit(owner, frame) do { \
   if (ATOMIC_LOAD(init_running)) { \
      ExInterp_sp; \
      init_leave(owner, frame); \
      } \
   } while (0)
#endif                                  /* Concurrent */

#if HAVE_PROFIL && E_Tick
extern union {                  /* clock ticker -- keep in sync w/ fmonitor.r */
   unsigned short s[16];        /* 16 counters */
   unsigned long l[8];          /* 8 longs are easier to check */
} ticker;
extern unsigned long oldtick;   /* previous sum of the two longs */
#endif                                  /* HAVE_PROFIL && E_Tick */

#if E_Tick && !HAVE_PROFIL
/*
 * Without profil(), the instrumented interpreter reads the clock itself
 * and reports a Tick event for every TickMs milliseconds of processor
 * time.  After a tick it looks at the clock at the next poll, and then
 * after twice as many polls each time, up to TickGap.  So a program that
 * spends its time in calls of built-in functions, with few polls in a
 * tick, has its ticks too.
 */
#define TickGap 1024
#define TickMs 10
#endif                                  /* E_Tick && !HAVE_PROFIL */


#ifndef MultiProgram
struct descrip value_tmp;       /* list argument to Op_Apply */
#endif                                  /* MultiProgram */

#ifndef Concurrent
struct descrip eret_tmp;        /* eret value during unwinding */
#endif                                  /* Concurrent */

#ifndef MultiProgram
dptr xargp;
word xnargs;
dptr field_argp;                        /* see comment in imisc.r/Ofield() */
#endif                                  /* MultiProgram */

/*
 * Macros for use inside the main loop of the interpreter.
 */

#define E_Misc    -1
#define E_Operator 0
#define E_Function 1

/*
 * Setup_Op sets things up for a call to the C function for an operator.
 * Failure, return, and removal of an operator read lastev and lastdesc,
 * so those are saved when any of those events is enabled.  Only the
 * call event itself is emitted when e is enabled.
 */
#begdef Setup_Op(nargs, e, efail, eret, erem)
#ifdef MultiProgram
#if e || efail || eret || erem
   lastev = E_Operator;
   value_tmp.dword = D_Proc;
   value_tmp.vword.bptr = (union block *)&op_tbl[lastop - 1];
   lastdesc = value_tmp;
#if e
   InterpEVValD(&value_tmp, e);
   /*
   EVValDEx(&value_tmp, e, word mylastop, mylastop=lastop, lastop=mylastop);
   */
#endif                                  /* e */
   value_tmp = nulldesc;
#endif                                  /* e || efail || eret || erem */
#endif                                  /* MultiProgram */
   rargp = (dptr)(rsp - 1) - nargs;
   xargp = rargp;
   ExInterp_sp;
#enddef                                 /* Setup_Op */

/*
 * Setup_Arg sets things up for a call to the C function.
 *  It is the same as Setup_Op, except the latter is used only
 *  operators.
 */
#begdef Setup_Arg(nargs)
#ifdef MultiProgram
   lastev = E_Misc;
#endif                                  /* MultiProgram */
   rargp = (dptr)(rsp - 1) - nargs;
   xargp = rargp;
   ExInterp_sp;
#enddef                                 /* Setup_Arg */

#begdef Call_Cond(e)
if ((signal = ((int (*)(dptr))*(optab[lastop]))(rargp), ripc = IPC_MEM, signal) == A_Resume) {
     InterpEVValD(&lastdesc, e);
     goto efail_noev;
   }
   rsp = (word *) rargp + 1;
#ifdef MultiProgram
   goto return_term;
#else                                   /* MultiProgram */
   break;
#endif                                  /* MultiProgram */
#enddef                                 /* Call_Cond */

#begdef HandleOVLD(numargs)
#ifdef OVLD
{
  struct descrip x;
  int fieldnum;

  fieldnum = OpTab[lastop];
#ifdef OVLD_DEBUG
  fprintf(stdout,"LastOp = %d\tFieldNum=%d\n",lastop, fieldnum);
#endif
  if ( fieldnum != -1) {
    deref(&rargp[1],&x);
#ifdef OVLD_DEBUG
    fprintf(stdout, "Try overload\n");
#endif
    if (is:record(x)) {
      register word fnum;
      struct b_record *rp;
      register union block *bptr;
      int nfields, i;
      struct b_record *rp2;
      struct descrip md;
      int found = 0;
      rp =  (struct b_record *) BlkLoc(x);
      bptr = rp->recdesc;
      nfields = bptr->Proc.nfields;
#ifdef OVLD_DEBUG
      fprintf(stdout, "x is a record\n");
#endif
      /*
        Check if our record is a class ( has a method vector)
      */
      for( i = 0; i < nfields;i++) {
        if (!strcmp(StrLoc(bptr->Proc.lnames[i]), "__m")) {
          found = 1;
          break;
        }
      }/* for ... nfields */
      if (found) {
        md = rp->fields[i];
        if (is:record(md)) {
          rp2 = (struct b_record *)BlkLoc(md);
#ifdef OVLD_DEBUG
          fprintf(stdout, " x has method vector\n");
#endif
          /*
            Now that we have a method vector we check if it contains the specified field
          */

#ifdef FieldTableCompression
#define FO(i) ((foffwidth==1)?(focp[i]&255L):((foffwidth==2)?(fosp[i]&65535L):fo[i]))
#define FTAB(i) ((ftabwidth==1)?(ftabcp[i]&255L):((ftabwidth==2)?(ftabsp[i]&65535L):ftabp[i]))

          if (rp2->recdesc->Proc.recnum == -1)
            syserr("dynamic classes not supported yet\n");

          fnum = FTAB(FO(fieldnum) + (rp2->recdesc->Proc.recnum - 1));

          /*
           * Check the bitmap for this entry.  If it fails, it converts our
           * nice field offset number into -1 (empty/invalid for our row).
           */
          {
            int bytes, index;
            unsigned char this_bit = 0200;

            bytes = *records >> 3;
            if ((*records & 07) != 0)
              bytes++;
            index = IntVal(Arg2) * bytes + (rp2->recdesc->Proc.recnum - 1) / 8;
            this_bit = this_bit >> (rp2->recdesc->Proc.recnum - 1) % 8;
            if ((bm[index] | this_bit) != bm[index]) {
              fnum = -1;
            }
            else { /* bitmap passes test on __m.field */
            }
          }
#else                                   /* FieldTableCompression */
#ifdef OVLD_DEBUG
          printf("interp, fieldnum is still %d, recnum %d\n",
                 fieldnum, rp2->recdesc->Proc.recnum); fflush(stdout);
#endif
          fnum = ftabp[fieldnum * *records + rp2->recdesc->Proc.recnum - 1];
#ifdef OVLD_DEBUG
          fprintf(stdout,"Resolving method fnum = %d\n" , fnum);
#endif
#endif                                  /* FieldTableCompression */
          if ( fnum >= 0)
            {
#ifdef OVLD_DEBUG
              fprintf(stdout, "x has the overloaded method\n");
#endif
              rargp[0] = (rp2->fields[fnum]);
              args = numargs;
              goto invokej;
            }
        }/*if is:record(md)*/
      }/*if found == 1*/
    }/*if is record x*/
  }/*if fieldnum != -1*/
#ifdef OVLD_DEBUG
  fprintf(stdout, "%s\n", "No overloading occured");
#endif
}
#else
#endif
#enddef

/*
 * Fast paths for the arithmetic and numeric comparison operators.
 *  In the uninstrumented interpreter, when both operands are small
 *  integers (or reals stored in the descriptor, or one of each), do the
 *  operation here instead of calling the C operator.  Anything else,
 *  including integer overflow, a real result that overflows, and
 *  operands that are trapped variables or array elements, goes the
 *  usual way.  The fast paths never allocate or fail with an error.
 *  They are not used while an event mask is installed.  A monitor can
 *  ask for E_Deref without switching to the instrumented interpreter,
 *  and these paths would read variables without calling deref().
 */
#begdef FastOperands()
            dptr ap = (dptr)(rsp - 1) - 2;
            struct descrip lx, ly;
            lx = ap[1]; ly = ap[2];
            if (Var(lx) && !(lx.dword & F_Typecode) && Offset(lx) == 0)
               lx = *VarLoc(lx);
            if (Var(ly) && !(ly.dword & F_Typecode) && Offset(ly) == 0)
               ly = *VarLoc(ly);
#enddef

#begdef SlowBinOp(e, efail, eret, erem)
            Setup_Op(2, e, efail, eret, erem);
            HandleOVLD(2);
            DerefArg(1);
            DerefArg(2);
            Call_Cond(efail);
#enddef

#ifdef DescriptorDouble
/*
 * Reals, and an integer with a real.  Two reals are tested first, as
 *  the most common case; for one of each, the integer is converted to
 *  a double, as cnv:C_double does in arith_case's C_double case.
 */
#define FastMixed(x, y) (((x).dword == D_Real && (y).dword == D_Integer) || \
                         ((x).dword == D_Integer && (y).dword == D_Real))
#define FastDbl(d) ((d).dword == D_Real ? RealVal(d) : (double)IntVal(d))

#begdef FastRealResult(r)
               if (!isinf(r)) {
                  ap[0].dword = D_Real;
                  RealVal(ap[0]) = r;
                  rsp = (word *)ap + 1;
                  break;
                  }
#enddef

#begdef FastRealArith(c_op)
            else if (lx.dword == D_Real && ly.dword == D_Real) {
               double r = RealVal(lx) c_op RealVal(ly);
               FastRealResult(r)
               }
            else if (FastMixed(lx, ly)) {
               double r = FastDbl(lx) c_op FastDbl(ly);
               FastRealResult(r)
               }
#enddef

/*
 * A comparison returns y; with one operand an integer, y converted to
 *  a real, as NumComp does.
 */
#begdef FastRealComp(c_op)
            else if (lx.dword == D_Real && ly.dword == D_Real) {
               if (RealVal(lx) c_op RealVal(ly)) {
                  ap[0] = ly;
                  rsp = (word *)ap + 1;
                  break;
                  }
               goto efail_noev;
               }
            else if (FastMixed(lx, ly)) {
               double b = FastDbl(ly);
               if (FastDbl(lx) c_op b) {
                  ap[0].dword = D_Real;
                  RealVal(ap[0]) = b;
                  rsp = (word *)ap + 1;
                  break;
                  }
               goto efail_noev;
               }
#enddef

/*
 * Real division: a zero divisor and an infinite result are errors,
 *  left to the operator.
 */
#begdef FastRealDiv()
            else if ((lx.dword == D_Real && ly.dword == D_Real) || FastMixed(lx, ly)) {
               double b = FastDbl(ly);
               if (b != 0.0) {
                  double r = FastDbl(lx) / b;
                  FastRealResult(r)
                  }
               }
#enddef
#else                                   /* DescriptorDouble */
#define FastRealArith(c_op)
#define FastRealComp(c_op)
#define FastRealDiv()
#endif                                  /* DescriptorDouble */

#begdef FastArith(op, c_op)
#ifdef MultiProgram
            if (curpstate->eventmask.dword == D_Null)
#endif                                  /* MultiProgram */
            {
            FastOperands();
            if (lx.dword == D_Integer && ly.dword == D_Integer) {
               word r;
#ifdef HAVE_BUILTIN_OVERFLOW
               if (!__builtin_ ## op ## _overflow(IntVal(lx), IntVal(ly), &r)) {
#else                                   /* HAVE_BUILTIN_OVERFLOW */
               int over_flow;
               r = op(IntVal(lx), IntVal(ly), &over_flow);
               if (!over_flow) {
#endif                                  /* HAVE_BUILTIN_OVERFLOW */
                  ap[0].dword = D_Integer;
                  IntVal(ap[0]) = r;
                  rsp = (word *)ap + 1;
                  break;
                  }
               }
            FastRealArith(c_op)
            if (lx.dword == D_Tvtbl)
               goto aug_table_op;
            }
#enddef

#begdef FastComp(c_op)
#ifdef MultiProgram
            if (curpstate->eventmask.dword == D_Null)
#endif                                  /* MultiProgram */
            {
            FastOperands();
            if (lx.dword == D_Integer && ly.dword == D_Integer) {
               if (IntVal(lx) c_op IntVal(ly)) {
                  ap[0] = ly;
                  rsp = (word *)ap + 1;
                  break;
                  }
               goto efail_noev;
               }
            FastRealComp(c_op)
            }
#enddef

/*
 * Integer / and %: C's / and % truncate toward zero, as div3 and mod3
 *  do.  A zero divisor (an error) and MinLong / -1 (an overflow, to a
 *  large integer) are left to the operator, and % by -1 too, since
 *  MinLong % -1 is undefined in C.
 */
#begdef FastDiv()
#ifdef MultiProgram
            if (curpstate->eventmask.dword == D_Null)
#endif                                  /* MultiProgram */
            {
            FastOperands();
            if (lx.dword == D_Integer && ly.dword == D_Integer) {
               if (IntVal(ly) != 0 &&
                   !(IntVal(ly) == -1 && IntVal(lx) == MinLong)) {
                  ap[0].dword = D_Integer;
                  IntVal(ap[0]) = IntVal(lx) / IntVal(ly);
                  rsp = (word *)ap + 1;
                  break;
                  }
               }
            FastRealDiv()
            if (lx.dword == D_Tvtbl)
               goto aug_table_op;
            }
#enddef

#begdef FastMod()
#ifdef MultiProgram
            if (curpstate->eventmask.dword == D_Null)
#endif                                  /* MultiProgram */
            {
            FastOperands();
            if (lx.dword == D_Integer && ly.dword == D_Integer &&
                IntVal(ly) != 0 && IntVal(ly) != -1) {
               ap[0].dword = D_Integer;
               IntVal(ap[0]) = IntVal(lx) % IntVal(ly);
               rsp = (word *)ap + 1;
               break;
               }
            if (lx.dword == D_Tvtbl) {
               /*
                * t[k] op:= y, for a table t, from every arithmetic
                *  operator: aug_table() looks the element up once, to read
                *  and assign it.  The operator is followed by Op_Asgn, whose
                *  first operand is the variable that Op_Dup copied to
                *  ap[1]; nothing runs between the two.  For a key that t
                *  does not have, Op_Asgn adds it.
                */
aug_table_op:
               if (IsAsgn(PeekOp)) {
                  dptr ap = (dptr)(rsp - 1) - 2;
                  int done = aug_table(ap, (int)lastop);
                  if (done == AugStored) {
                     ripc.op++;
                     ap[-2] = ap[-1];
                     rsp = (word *)(ap - 2) + 1;
                     break;
                     }
                  if (done == AugComputed) {
                     rsp = (word *)ap + 1;
                     break;
                     }
                  }
               }
            }
#enddef


/*
 * Adaptive operations: the forms of an operation for one kind of operands.
 *
 * The first time an operation runs, the uninstrumented interpreter looks
 *  at its operands and writes the opcode of the matching form over the
 *  operation's opcode in the icode.  A form tests that its operands are
 *  still of its kind.  When they are not, or the result is one the form
 *  does not make (an overflow, an error), the operation becomes its _G
 *  form, which takes any operands and is not rewritten again, and goes the
 *  general way.
 *
 * A rewrite is one aligned store of an int, and every form of an operation
 *  gives the same result for the same operands, so threads that run the
 *  same icode need no lock: whichever form a thread fetches is right.  The
 *  operands of the operation are not rewritten.
 *
 * lastop names the operation for tracebacks and events, so a form puts the
 *  ordinary opcode there before anything that can fail with an error.  A
 *  form that succeeds leaves its own opcode in lastop; whatever reads
 *  lastop outside the loop takes OrdinaryOp() of it.  The instrumented
 *  interpreter runs, and reports, the ordinary operation.
 *
 * A joined form does the next instruction too and steps over it.  That one
 *  stays in the icode as it was, for a jump to it and for the instrumented
 *  interpreter, which runs the two one by one.
 */
int adaptive_ops[] = {
   Op_Plus, Op_Minus, Op_Mult, Op_Div, Op_Mod,
   Op_Numeq, Op_Numne, Op_Numlt, Op_Numle, Op_Numgt, Op_Numge,
   Op_Asgn, Op_Lexeq, Op_Invoke, Op_Pnull, Op_Pnull
   };

#ifdef AdaptiveOps
/*
 * Write form over the opcode just fetched.  No operand has been fetched yet.
 */
#define Adapt(form) PublishOp(ripc.op - 1, (form))

/*
 * As the other fast paths, the forms do not take the place of an operation
 *  while an event mask is installed.  _D only calls deref() first, as the
 *  operation itself does, and needs no test.
 */
#ifdef MultiProgram
#define NoEvents (curpstate->eventmask.dword == D_Null)
#else                                   /* MultiProgram */
#define NoEvents 1
#endif                                  /* MultiProgram */

/*
 * x := the value of operand n, a value of type d_type or a simple variable
 *  that has one; otherwise go to other.
 */
#begdef OperandOfType(x, n, d_type, val, other)
            if (ap[n].dword == d_type)
               x = val(ap[n]);
            else if (ap[n].dword == D_Var && VarLoc(ap[n])->dword == d_type)
               x = val(*VarLoc(ap[n]));
            else
               goto other;
#enddef

/*
 * The result of a form for numbers: r, of type d_type.
 */
#begdef FormResult(d_type, val, r)
               {
               ap[0].dword = d_type;
               val(ap[0]) = r;
               rsp = (word *)ap + 1;
               break;
               }
#enddef

/*
 * What each form does with its operands x and y.  Falling out of one leaves
 *  the operation to the general code: a result that overflows, an error.
 */
#ifdef HAVE_BUILTIN_OVERFLOW
#begdef IntArith(op)
            if (!__builtin_ ## op ## _overflow(x, y, &x))
               FormResult(D_Integer, IntVal, x)
#enddef
#else                                   /* HAVE_BUILTIN_OVERFLOW */
#begdef IntArith(op)
            {
            int over_flow;
            x = op(x, y, &over_flow);
            if (!over_flow)
               FormResult(D_Integer, IntVal, x)
            }
#enddef
#endif                                  /* HAVE_BUILTIN_OVERFLOW */
#begdef IntDiv()
            if (y != 0 && !(y == -1 && x == MinLong))
               FormResult(D_Integer, IntVal, x / y)
#enddef
#begdef IntMod()
            if (y != 0 && y != -1)
               FormResult(D_Integer, IntVal, x % y)
#enddef
#begdef IntComp(c_op)
            if (x c_op y)
               FormResult(D_Integer, IntVal, y)
            goto efail_noev;
#enddef
#begdef RealArith(c_op)
            x = x c_op y;
            if (!isinf(x))
               FormResult(D_Real, RealVal, x)
#enddef
#begdef RealDiv()
            if (y != 0.0) {
               x = x / y;
               if (!isinf(x))
                  FormResult(D_Real, RealVal, x)
               }
#enddef
#begdef RealComp(c_op)
            if (x c_op y)
               FormResult(D_Real, RealVal, y)
            goto efail_noev;
#enddef

/*
 * Operands that are elements, fields or trapped variables: dereference
 *  them in place as the operator does, and go on as with values.
 */
#begdef FormDeref(op)
            lastop = op;
            rargp = (dptr)(rsp - 1) - 2;
            xargp = rargp;
            ExInterp_sp;
            DerefArg(1);
            DerefArg(2);
#enddef

/*
 * The forms of a numeric operator, before its general code.  This and the
 *  other ...Forms macros are used where e_ocall is not set, only in the
 *  uninstrumented interpreter; an #if in one of them would not see e_ocall.
 */
#begdef NumericForms(op, int_form, real_form, aug)
            {
            FastOperands();
            if (lx.dword == D_Integer && ly.dword == D_Integer)
               Adapt(Op_ ## op ## _I);
#ifdef DescriptorDouble
            else if (lx.dword == D_Real && ly.dword == D_Real)
               Adapt(Op_ ## op ## _R);
#endif                                  /* DescriptorDouble */
            else if (aug && lx.dword == D_Tvtbl && IsAsgn(PeekOp))
               Adapt(Op_ ## op ## _G);  /* for aug_table() */
            else if (Var(lx) || Var(ly))
               Adapt(Op_ ## op ## _D);
            else
               Adapt(Op_ ## op ## _G);
            }
            goto L_ ## op;

         case Op_ ## op ## _I:
            if (NoEvents) {
            dptr ap = (dptr)(rsp - 1) - 2;
            word x, y;
            OperandOfType(x, 1, D_Integer, IntVal, L_other_ ## op)
            OperandOfType(y, 2, D_Integer, IntVal, L_other_ ## op)
            int_form
            }
            goto L_other_ ## op;

         real_form

L_other_ ## op:
            Adapt(Op_ ## op ## _G);
            lastop = Op_ ## op;
            goto L_ ## op;

         case Op_ ## op ## _D:
            FormDeref(Op_ ## op)
            goto L_ ## op;

         case Op_ ## op ## _G:
            lastop = Op_ ## op;
L_ ## op:
#enddef

#ifdef DescriptorDouble
#begdef RealForm(op, form)
         case Op_ ## op ## _R:
            if (NoEvents) {
            dptr ap = (dptr)(rsp - 1) - 2;
            double x, y;
            OperandOfType(x, 1, D_Real, RealVal, L_other_ ## op)
            OperandOfType(y, 2, D_Real, RealVal, L_other_ ## op)
            form
            }
            goto L_other_ ## op;
#enddef
#else                                   /* DescriptorDouble */
#define RealForm(op, form)
#endif                                  /* DescriptorDouble */

/*
 * The forms of assignment: of a value to a simple variable, alone or as the
 *  end of a bounded expression (Op_Asgn_VU), and of anything
 *  to a list element or a record field.  The elements of arrays are left to
 *  the operator, which may have to convert the value or the array.
 */
#define IsElement(d) (Var(d) && !((d).dword & F_Typecode) && Offset(d) != 0 && \
                      (BlkType(BlkLoc(d)) == T_Lelem || \
                       BlkType(BlkLoc(d)) == T_Record))
#begdef AsgnForms()
            {
            dptr ap = (dptr)(rsp - 1) - 2;
            if (ap[1].dword == D_Var && !Var(ap[2])) {
               if (PeekOp == Op_Unmark)
                  Adapt(Op_Asgn_VU);
               else
                  Adapt(Op_Asgn_V);
               }
            else if (IsElement(ap[1]))
               Adapt(Op_Asgn_E);
            else
               Adapt(Op_Asgn_G);
            }
            goto L_Asgn;

         case Op_Asgn_V: {
            dptr ap = (dptr)(rsp - 1) - 2;
            if (ap[1].dword == D_Var && !Var(ap[2]) && NoEvents) {
               *VarLoc(ap[1]) = ap[2];
               ap[0] = ap[1];
               rsp = (word *)ap + 1;
               break;
               }
            }
            goto L_other_Asgn;

         case Op_Asgn_VU: {
            dptr ap = (dptr)(rsp - 1) - 2;
            if (ap[1].dword == D_Var && !Var(ap[2]) && NoEvents) {
               *VarLoc(ap[1]) = ap[2];
               ripc.op++;               /* the Op_Unmark, */
               goto L_Unmark;           /*  which drops the result */
               }
            }
            goto L_other_Asgn;

         case Op_Asgn_E: {
            dptr ap = (dptr)(rsp - 1) - 2;
            if (IsElement(ap[1]) && NoEvents) {
               if (Var(ap[2])) {
                  lastop = Op_Asgn;
                  xargp = ap;
                  ExInterp_sp;
                  deref(&ap[2], &ap[2]);
                  }
               *(dptr)((word *)VarLoc(ap[1]) + Offset(ap[1])) = ap[2];
               ap[0] = ap[1];
               rsp = (word *)ap + 1;
               break;
               }
            }

L_other_Asgn:
            Adapt(Op_Asgn_G);
         case Op_Asgn_G:
            lastop = Op_Asgn;
L_Asgn:
#enddef

/*
 * The forms of Op_Pnull, which makes room for the result of an operator:
 *  most often the next instruction pushes the first operand, a variable, or
 *  the null of another operator.  A global that is still an index (Op_Global)
 *  is waited for: its first execution makes it an Op_Aglobal.  The operand of
 *  Op_Aglobal has to be visible to whoever sees the form written here, hence
 *  the fence before it is written.
 */
#begdef PnullForms()
            {
            word next = PeekOp;
            if (next == Op_Local)
               Adapt(Op_Pnull_Local);
            else if (next == Op_Arg)
               Adapt(Op_Pnull_Arg);
            else if (next == Op_Aglobal) {
               AbsOperandFence();
               Adapt(Op_Pnull_Aglobal);
               }
            else if (OrdinaryOp(next) == Op_Pnull)
               Adapt(Op_Pnull_Pnull);
            else if (next != Op_Global)
               Adapt(Op_Pnull_G);
            }
            PushNull;
            break;

         case Op_Pnull_Local:
            PushNull;
            ripc.op++;
            PushVal(D_Var);
            PushAVal(&pfp->pf_locals[GetWord]);
            break;

         case Op_Pnull_Arg:
            PushNull;
            ripc.op++;
            PushVal(D_Var);
            PushAVal(&glbl_argp[GetWord + 1]);
            break;

         case Op_Pnull_Aglobal:
            AbsOperandFence();
            PushNull;
            ripc.op++;
            PushVal(D_Var);
            PushAVal(GetWord);
            break;

         case Op_Pnull_Pnull:
            PushNull;
            ripc.op++;
            PushNull;
            break;

         case Op_Pnull_G:
#enddef

/*
 * The form of == for two strings.  It is tried where an operand has to be
 *  dereferenced to see what it is.
 */
#begdef LexeqForms()
            {
            FastOperands();
            if ((Qual(lx) || Var(lx)) && (Qual(ly) || Var(ly)))
               Adapt(Op_Lexeq_S);
            else
               Adapt(Op_Lexeq_G);
            }
            goto L_Lexeq;

         case Op_Lexeq_S:
            if (NoEvents) {
            dptr ap = (dptr)(rsp - 1) - 2;
            if (Var(ap[1]) || Var(ap[2])) {
               FormDeref(Op_Lexeq)
               }
            if (Qual(ap[1]) && Qual(ap[2])) {
               if (StrLen(ap[1]) == StrLen(ap[2]) &&
                   memcmp(StrLoc(ap[1]), StrLoc(ap[2]), StrLen(ap[2])) == 0) {
                  ap[0] = ap[2];
                  rsp = (word *)ap + 1;
                  break;
                  }
               goto efail_noev;
               }
            }
            Adapt(Op_Lexeq_G);
         case Op_Lexeq_G:
            lastop = Op_Lexeq;
L_Lexeq:
#enddef

/*
 * A call with n arguments of what is at ap[0], from a form of Op_Invoke:
 *  make ap[0] the procedure bp, dereference the arguments and give it as
 *  many as it has parameters, as invoke() does.
 */
#begdef FormArgs(bp, ap, n)
            {
            word i;

            lastop = Op_Invoke;
            ap[0].dword = D_Proc;
            BlkLoc(ap[0]) = bp;
            xargp = ap;
            xnargs = n;
            for (i = 1; i <= n; i++)
               if (Var(ap[i])) {
                  if (ap[i].dword == D_Var)
                     ap[i] = *VarLoc(ap[i]);
                  else {
                     ExInterp_sp;
                     deref(&ap[i], &ap[i]);
                     }
                  }
            bp = BlkLoc(ap[0]);
            i = bp->Proc.nparam;
            if (n > i)
               rsp -= (n - i) * 2;
            else if (n < i) {
               if (EvalStackOverflow(rsp, (i - n) * sizeof(struct descrip))) {
                  ExInterp_sp;
                  fatalerr(301, NULL);
                  }
               for (; n < i; n++)
                  PushNull;
               }
            xnargs = i;
            }
#enddef

/*
 * bp := the procedure that operand d of Op_Invoke has, or NULL.  A variable
 *  is copied before it is tested, since another thread may assign it.
 */
#begdef CalleeOf(bp, d)
            {
            struct descrip callee;
            callee = d;
            if (callee.dword == D_Var)
               callee = *VarLoc(callee);
            bp = (callee.dword == D_Proc) ? BlkLoc(callee) : NULL;
            }
#enddef
#define FixedFunction(bp) ((bp)->Proc.ndynam == -1 && \
                           (bp)->Proc.nparam >= 0 && (bp)->Proc.nstatic >= 0)
#define FixedProcedure(bp) ((bp)->Proc.ndynam >= 0 && \
                            (bp)->Proc.nparam >= 0 && (bp)->Proc.nstatic >= 0)

/*
 * In o.m(args), Op_Field leaves the method, marked, below the object that
 *  Op_Invoke has as its operand 0.  Make the method the callee, with the
 *  object as its first argument, as invoke() does.
 */
#begdef MethodCallee(bp, ap, n)
            if (bp == NULL && ap[0].dword == D_Record &&
                ap[-1].dword == (D_Proc | F_Method)) {
               ap--;
               n++;
               bp = BlkLoc(ap[0]);
               }
#enddef

/*
 * The forms of a call: of a function and of a procedure, each with a fixed
 *  number of parameters.  A method is a procedure here.  Variable
 *  argument lists, constructors, strings, integers and co-expressions are
 *  left to invoke().
 */
#begdef InvokeForms()
            {
            inst at = ripc;             /* the operand may be padded */
            word n = GetWord;
            dptr ap = (dptr)(rsp - 1) - n;
            union block *bp;

            CalleeOf(bp, ap[0])
            ripc = at;
#ifndef FncTrace
            if (bp != NULL && FixedFunction(bp))
               Adapt(Op_Invoke_F);
            else
#endif                                  /* FncTrace */
               {
               MethodCallee(bp, ap, n)
               if (bp != NULL && FixedProcedure(bp))
                  Adapt(Op_Invoke_P);
               else
                  Adapt(Op_Invoke_G);
               }
            }
            goto L_Invoke;

#ifndef FncTrace
         case Op_Invoke_F: {
            inst at = ripc;
            word n = GetWord;
            dptr ap = (dptr)(rsp - 1) - n;
            union block *bp;

            CalleeOf(bp, ap[0])
            if (bp == NULL || !FixedFunction(bp) || !NoEvents) {
               ripc = at;
               goto L_other_Invoke;
               }
            FormArgs(bp, ap, n)
            rargp = ap;
            ExInterp_sp;
#ifdef Polling
            pollctr >>= 1;
            if (!pollctr) {
               pollctr = pollevent();
               if (pollctr == -1) fatalerr(141, NULL);
               }
#endif                                  /* Polling */
            signal = (*(bp->Proc.entryp.ccode.p1d))(rargp);
            goto C_rtn_term;
            }
#endif                                  /* FncTrace */

         case Op_Invoke_P: {
            inst at = ripc;
            word n = GetWord;
            dptr ap = (dptr)(rsp - 1) - n;
            union block *bp;
            struct pf_marker *newpfp;

            CalleeOf(bp, ap[0])
            MethodCallee(bp, ap, n)
            if (bp == NULL || !FixedProcedure(bp) || !NoEvents) {
               ripc = at;
               goto L_other_Invoke;
               }
            FormArgs(bp, ap, n)

            /*
             * The procedure frame, as invoke() makes it.
             */
            if (EvalStackOverflow(rsp, Vwsizeof(struct pf_marker) *
                     sizeof(word) + bp->Proc.ndynam * sizeof(struct descrip))) {
               ExInterp_sp;
               fatalerr(301, NULL);
               }
            newpfp = (struct pf_marker *)(rsp + 1);
            newpfp->pf_nargs = bp->Proc.nparam;
            newpfp->pf_argp = glbl_argp;
            newpfp->pf_pfp = pfp;
            newpfp->pf_ilevel = ilevel;
            newpfp->pf_scan = NULL;
#ifdef PatternType
            newpfp->pattern_cache = NULL;
#endif                                  /* PatternType */
            newpfp->pf_ipc = ripc;
            newpfp->pf_gfp = gfp;
            newpfp->pf_efp = efp;
            glbl_argp = ap;
            if (k_trace) {
               ExInterp_sp;
               pfp = newpfp;
               k_trace--;
               ctrace(&(bp->Proc.pname), (int)bp->Proc.nparam, &ap[1]);
               }
            pfp = newpfp;
            rsp += Vwsizeof(*newpfp);
            ripc.opnd = (word *)bp->Proc.entryp.icode;
            efp = 0;
            gfp = 0;
            for (n = bp->Proc.ndynam; n > 0; n--)
               PushNull;
            k_level++;
            continue;                   /* poll */
            }

L_other_Invoke:
            Adapt(Op_Invoke_G);
         case Op_Invoke_G:
            lastop = Op_Invoke;
L_Invoke:
#enddef
#else                                   /* AdaptiveOps */
#define NumericForms(op, int_form, real_form, aug)
#define AsgnForms()
#define LexeqForms()
#define InvokeForms()
#define PnullForms()
#endif                                  /* AdaptiveOps */

/*
 * x.y, for a record x of the current program whose type was declared:
 *  the field as a variable, or the method y of an object, without calling
 *  Ofield().  A method that is not invoked (method_only) is the result
 *  alone; one that is gets the object above it as its self, as Ofield()
 *  plants it.  Everything else is left to Ofield(): the records of other
 *  programs, types made while the program runs, fields that x does not
 *  have, and the methods of a superclass.
 */
#begdef FastField(method_only)
#ifdef MultiProgram
            if (curpstate->eventmask.dword == D_Null)
#endif                                  /* MultiProgram */
            {
            dptr ap = (dptr)(rsp - 1) - 1;
            struct descrip lx;
            AlignIpc();
            lx = ap[1];
            if (Var(lx) && !(lx.dword & F_Typecode)) {
               if (Offset(lx) == 0)
                  lx = *VarLoc(lx);
               else if (BlkType(BlkLoc(lx)) == T_Record ||
                        BlkType(BlkLoc(lx)) == T_Lelem)
                  lx = *(dptr)((word *)VarLoc(lx) + Offset(lx));
               }
            if (lx.dword == D_Record) {
               struct b_record *rp = BlkD(lx, Record);
               word i = fieldindex(rp->recdesc, *ripc.opnd);
               if (i >= 0) {
                  VarLoc(ap[0]) = (dptr)rp;
                  ap[0].dword = D_Var + ((word *)&rp->fields[i] - (word *)rp);
                  ripc.opnd++;
                  rsp = (word *)ap + 1;
                  break;
                  }
               if (i == -1 && rp->recdesc->Proc.ndynam == -3) {
                  struct descrip mv;
                  mv = rp->fields[MethodVector(rp->recdesc)];
                  if (is:record(mv) &&
                      (i = fieldindex(BlkD(mv, Record)->recdesc,
                                      *ripc.opnd)) >= 0 &&
                      is:proc(BlkD(mv, Record)->fields[i])) {
                     ap[0] = BlkD(mv, Record)->fields[i];
                     ripc.opnd++;
                     if (method_only)
                        rsp = (word *)ap + 1;
                     else {
                        ap[0].dword |= F_Method;
                        /* the object itself, if x is its superclass's view */
                        if (strcmp(StrLoc(rp->recdesc->Proc.lnames[0]),
                                   "__s") == 0)
                           ap[1] = rp->fields[0];
                        else
                           ap[1] = lx;
                        }
                     break;
                     }
                  }
               }
            }
#enddef

/*
 * Where a class instance has its method vector: in fields[1], or as its
 *  procedure block says.
 */
#ifdef NativeObjects
#define MethodVector(rd) ((rd)->Proc.nparam)
#else                                   /* NativeObjects */
#define MethodVector(rd) 1
#endif                                  /* NativeObjects */

/*
 * fieldindex(rd, n) - which field of the records of constructor rd has field
 *  number n: from 0, or -1 if they have none of that name, or -2 if the
 *  field table of the current program does not say.
 */
static word fieldindex(union block *rd, word n)
   {
   word r = rd->Proc.recnum - 1, i;
#ifndef MultiProgram
   extern int *ftabp;
   #ifdef FieldTableCompression
      extern int *fo;
      extern unsigned char *focp;
      extern unsigned short *fosp;
      extern char *bm;
   #endif                               /* FieldTableCompression */
   extern word *records;
#endif                                  /* MultiProgram */

   if (n < 0 || r < 0)
      return -2;
#ifdef MultiProgram
   if (!InRange(records, rd, ftabp))
      return -2;                        /* of another program, or built in */
#endif                                  /* MultiProgram */
#ifdef FieldTableCompression
   /* the bitmap has a bit for each record type that has the field */
   if (!(bm[n * ((*records + 7) >> 3) + (r >> 3)] & (0200 >> (r & 7))))
      return -1;
   i = (foffwidth == 1) ? focp[n] : (foffwidth == 2) ? (fosp[n] & 65535) : fo[n];
   i += r;
   i = (ftabwidth == 1) ? ftabcp[i] :
       (ftabwidth == 2) ? (ftabsp[i] & 65535) : ftabp[i];
   if (ftabwidth == 1 && i == 255)
      return -2;
#else                                   /* FieldTableCompression */
   i = ftabp[n * *records + r];
#endif                                  /* FieldTableCompression */
   return i;
   }

/*
 * Call_Gen - Call a generator. A C routine associated with the
 *  current opcode is called. When it terminates, control is
 *  passed to C_rtn_term to deal with the termination condition appropriately.
 */
#begdef Call_Gen
   signal = ((int (*)(dptr))*(optab[lastop]))(rargp);
   ripc = IPC_MEM;
   goto C_rtn_term;
#enddef                                 /* Call_Gen */

/*
 * GetWord fetches the next icode word.  PutWord(x) stores x at the current
 * icode word.
 */
#if WordBits == IntBits
#define GetWord (*ripc.opnd++)
#else                                   /* WordBits == IntBits */
#define GetWord (AlignIpc(), *ripc.opnd++)
#endif                                  /* WordBits == IntBits */
#define PutWord(x) ripc.opnd[-1] = (x)
#define PutOp(x) ripc.op[-1] = (x)

/*
 * "Semi-atomic" (thread-safe?) self-modifying instruction rewrite.
 * This is written for a VM bytecode with one opcode and two words
 * (a descriptor), such as Op_Str, in which the second word and the
 * opcode are to be rewritten.
 * Self-modifying bytecodes with another signature (not an int opcode
 * followed by two words), if any, will require a different macro.
 * Called after the ipc has been advanced past the entire instruction,
 * within a mutex on the offset-based bytecode. To avoid a race
 * condition on the pointer-based bytecode, the macro may not write
 * the new opcode until after the offset has been converted to a pointer.
 */
/*
 * Another thread may fetch the new opcode without the mutex, so the
 * operand must be visible before it: a release fence between the two
 * stores, paired with an acquire fence where the absolute opcodes read
 * their operand (AbsOperandFence).  On x86 these only constrain the
 * compiler; on weakly ordered CPUs (ARM64, POWER) they are required.
 */
#ifdef Concurrent
#define AbsOperandFence() ATOMIC_FENCE_ACQUIRE()
#else                                   /* Concurrent */
#define AbsOperandFence()
#endif                                  /* Concurrent */

#if WordBits == IntBits
#begdef PutInstr(x,y,op_offset)
   do { ripc.opnd[-1] = (y); PublishOp(&ripc.op[-1-op_offset], (x)); } while(0)
#enddef
#else if WordBits == IntBits*2
#begdef PutInstr(x,y,op_offset)
   do { ripc.opnd[-1] = (y);
        PublishOp(OpBefore(&ripc.op[-2*op_offset]), (x)); } while(0)
#enddef
#else
deliberate syntax error
#endif

/*
 * What the threads build does rarely is kept out of interp(): the first
 * run of an opcode that rewrites itself, initial clauses, and answering
 * a collection.  Inline among the hot opcodes it makes gcc lay the loop
 * out worse, and every program pays for it; a profile-guided build moves
 * it out by itself.  gcc also takes a call to a cold function as the
 * unlikely way of a branch.  The C stack check and the bad opcode error
 * are kept out the same way in every build.
 */
#passthru #if defined(__GNUC__)
#passthru #define ColdCode __attribute__((cold, noinline))
#passthru #else
#passthru #define ColdCode
#passthru #endif
#passthru #if defined(__GNUC__)
#passthru #define OutOfLine __attribute__((noinline))
#passthru #else
#passthru #define OutOfLine
#passthru #endif
#passthru static void cstack_check(char *mark) ColdCode;
#passthru static void bad_opcode(word op) ColdCode;
/*
 * What is not rare is kept out without being compiled as cold code.
 */

#ifdef MultiProgram
/*
 * ordinary_op - OrdinaryOp() for the instrumented interpreter.  In line,
 *  it makes gcc repeat much of the loop.
 */
#passthru static word ordinary_op(word op) OutOfLine;
static word ordinary_op(word op)
   {
   return OrdinaryOp(op);
   }
#endif                                  /* MultiProgram */

#ifdef UniconUnicode
/*
 * The work on tagged strings is kept out of line too.
 */
#passthru static void uq_lit_count(word *lenp, unsigned char *s) ColdCode;
#ifdef InlineGenerators
#passthru static void uq_step_str(dptr ap) OutOfLine;
#passthru static int uq_step_subs(dptr ap, char *s, word len) OutOfLine;
#endif                                  /* InlineGenerators */
#endif                                  /* UniconUnicode */

#passthru static int aug_table(dptr ap, int op) OutOfLine;

/*
 * The results of aug_table().
 */
#define AugSlow     0           /* the operator and Op_Asgn do the work */
#define AugComputed 1           /* ap[0] is the result, for Op_Asgn */
#define AugStored   2           /* the element has its new value */

/*
 * aug_table - do t[k] op:= y with one lookup of k.  ap[1] is the trapped
 *  variable t[k] and ap[2] is y; ap[-1] is the variable that Op_Asgn will
 *  assign to, and differs from ap[1] if the assignment is not part of an
 *  augmented one.  Only arithmetic that the interpreter's fast paths do
 *  is done here: it does not allocate or fail, so the element found
 *  stays where it is.  Otherwise the value that was looked up replaces
 *  ap[1], for the operator.  A shared table is left to deref() and
 *  Oasgn(), which lock it, and so are DBM files.
 */
static int aug_table(dptr ap, int op)
   {
   struct b_tvtbl *tv = BlkD(ap[1], Tvtbl);
   union block *tp = tv->clink;
   union block **slot;
   struct descrip x, y, r;
   int found;

   if (!EqlDesc(ap[-1], ap[1]))
      return AugSlow;
   y = ap[2];
   if (Var(y) && !(y.dword & F_Typecode) && Offset(y) == 0)
      y = *VarLoc(y);
   if (y.dword != D_Integer
#ifdef DescriptorDouble
       && y.dword != D_Real
#endif                                  /* DescriptorDouble */
       )
      return AugSlow;
   if (BlkType(tp) != T_Table)
      return AugSlow;
#ifdef Concurrent
   if (tp->Table.shared)
      return AugSlow;
#endif                                  /* Concurrent */

   slot = memb(tp, &tv->tref, tv->hashnum, &found);
   x = found ? (*slot)->Telem.tval : tp->Table.defvalue;

   if (x.dword == D_Integer && y.dword == D_Integer) {
      word i = IntVal(x), j = IntVal(y), n;
#ifndef HAVE_BUILTIN_OVERFLOW
      int over_flow;
#endif                                  /* HAVE_BUILTIN_OVERFLOW */
      switch (op) {
#ifdef HAVE_BUILTIN_OVERFLOW
         case Op_Plus:
            if (__builtin_add_overflow(i, j, &n))
               goto slow;
            break;
         case Op_Minus:
            if (__builtin_sub_overflow(i, j, &n))
               goto slow;
            break;
         case Op_Mult:
            if (__builtin_mul_overflow(i, j, &n))
               goto slow;
            break;
#else                                   /* HAVE_BUILTIN_OVERFLOW */
         case Op_Plus:
            n = add(i, j, &over_flow);
            if (over_flow)
               goto slow;
            break;
         case Op_Minus:
            n = sub(i, j, &over_flow);
            if (over_flow)
               goto slow;
            break;
         case Op_Mult:
            n = mul(i, j, &over_flow);
            if (over_flow)
               goto slow;
            break;
#endif                                  /* HAVE_BUILTIN_OVERFLOW */
         case Op_Div:
            if (j == 0 || (j == -1 && i == MinLong))
               goto slow;
            n = i / j;
            break;
         case Op_Mod:
            if (j == 0 || j == -1)
               goto slow;
            n = i % j;
            break;
         default:
            goto slow;
         }
      r.dword = D_Integer;
      IntVal(r) = n;
      }
#ifdef DescriptorDouble
   else if ((x.dword == D_Real || x.dword == D_Integer) && op != Op_Mod) {
      double a = FastDbl(x), b = FastDbl(y), d;
      switch (op) {
         case Op_Plus:  d = a + b; break;
         case Op_Minus: d = a - b; break;
         case Op_Mult:  d = a * b; break;
         case Op_Div:
            if (b == 0.0)
               goto slow;
            d = a / b;
            break;
         default:
            goto slow;
         }
      if (isinf(d))
         goto slow;
      r.dword = D_Real;
      RealVal(r) = d;
      }
#endif                                  /* DescriptorDouble */
   else
      goto slow;

   if (found) {
      (*slot)->Telem.tval = r;
      return AugStored;
      }
   ap[0] = r;
   return AugComputed;

slow:
   ap[1] = x;
   return AugSlow;
   }

#ifdef UniconUnicode
/*
 * uq_lit_count - a tagged string literal has no codepoint count yet;
 *  count it once and write the count into its length word *lenp, so
 *  every later push of the literal (Op_Astr) carries it and *s, s[i]
 *  and the functions that read the count do not walk the string. Op_Str
 *  calls it on the literal's first execution, before the rewrite to
 *  Op_Astr publishes the word.
 */
static void uq_lit_count(word *lenp, unsigned char *s)
   {
   word uq_ncps;

   if (CpCountMax > 0 && (*lenp & F_UniQual) && (*lenp & CpCountMask) == 0) {
      uq_scan(s, *lenp & ByteLenMask, &uq_ncps);
      if (uq_ncps > 0 && (uword)uq_ncps <= CpCountMax)
         *lenp = (word)(((uword)*lenp & ~CpCountMask) |
            (((uword)uq_ncps << CpCountShift) & CpCountMask));
      }
   }

#ifdef InlineGenerators
/*
 * uq_step_str - Step_Str for a tagged string that has characters left.
 *  ap[2] is the byte offset of the next character; a multi-byte one is
 *  pointed into, tagged with count 1 as s[i] gives it.
 */
static void uq_step_str(dptr ap)
   {
   word i = IntVal(ap[2]);
   word w = uq_char_width((unsigned char *)StrLoc(ap[1]) + i,
                          StrLen(ap[1]) - i);

   IntVal(ap[2]) = i + w;
   SetStrLen(ap[0], w);
   if (w == 1)
      StrLoc(ap[0]) = (char *)&allchars[FromAscii(StrLoc(ap[1])[i]) & 0xFF];
   else {
      StrLoc(ap[0]) = StrLoc(ap[1]) + i;
      SetUniQual(ap[0]);
      SetCpCount(ap[0], 1);
      }
   }

/*
 * uq_step_subs - Step_Subs for a tagged string of len bytes at s: the
 *  block of its character number ap[2] goes into ap[0].  Returns 0 past
 *  the end of the string.
 */
static int uq_step_subs(dptr ap, char *s, word len)
   {
   word b = uq_seek_cp((unsigned char *)s, len, IntVal(ap[2]) - 1);

   if (b >= len)
      return 0;
   BlkLoc(ap[0]) = (union block *)alcsubs(
      (word)uq_char_width((unsigned char *)s + b, len - b), b + 1, &ap[1]);
   return 1;
   }
#endif                                  /* InlineGenerators */
#endif                                  /* UniconUnicode */

/*
 * The C stack checks of interp(), for a call that is not well inside the
 * system stack of its thread.
 *
 * Suspension re-enters interp() on the C stack.  A native
 * co-expression's C stack grows down toward its evaluation stack in
 * the same block, with no guard page between them, so stop before
 * they meet, leaving room for the error traceback.  Only the
 * process &main uses the system stack.  A program started by load()
 * has its own &main in a co-expression block, so it is checked too.
 */
static void cstack_check(char *mark)
{
   struct b_coexpr *cecs;
   int onblock;
   CURTSTATE();

   /*
    * A co-expression that is neither &main nor a thread runs, with a
    *  native switch, on the C stack in its own block.  The block can lie
    *  just below this thread's system stack, whose check would then take
    *  it for that stack running out.
    */
   cecs = BlkD(k_current,Coexpr);
#ifdef MultiProgram
   onblock = cecs != rootpstate.Mainhead && !IS_TS_THREAD(cecs->status);
#else                                   /* MultiProgram */
   onblock = BlkLoc(k_current) != BlkLoc(k_main) &&
             !IS_TS_THREAD(cecs->status);
#endif                                  /* MultiProgram */
   if (onblock) {
      char *lo = (char *)cecs->es_stack, *hi = (char *)cecs->es_stackend;
      if (lo < hi && mark > lo &&
          mark < hi + Min(CStackPeril, (hi - lo) / 4)) {
         print_cstack(NULL, NULL);
         fatalerr(308, NULL);
         }
      }

#if UNIX
#if defined(PthreadCoswitch) && !defined(NativeCoswitch)
   onblock = 0;                 /* every co-expression has a system stack */
#endif                                  /* PthreadCoswitch && !NativeCoswitch */
   /*
    * &main and threads run on a system stack that has a guard page.
    * Stop while fatalerr() still has room; segvtrap() is the backstop
    * when this check does not see the stack.
    */
   if (!onblock) {
      int cerr;

      if ((cerr = cstack_peril(mark)) != 0) {
         print_cstack(NULL, NULL);
         fatalerr(cerr, NULL);
         }
      }
#endif                                  /* UNIX */
}

static void bad_opcode(word op)
{
   char buf[50];

   sprintf(buf, "unimplemented opcode: %ld (0x%08x)\n",
      (long)op, (unsigned int)op);
   syserr(buf);
}

#ifdef Concurrent
#passthru static void rel_to_abs(inst at, int op) ColdCode;
#passthru static word *init_enter(inst at, struct threadstate *curtstate, struct pf_marker *frame) ColdCode;
#passthru static void init_leave(struct threadstate *owner, struct pf_marker *frame) ColdCode;
#passthru static void answer_call(void) ColdCode;

/*
 * Rewrite the opcode op before at, whose operand is an offset or an
 * index, into its absolute twin, as the build without threads does in
 * place, unless another thread already has.  at is the ipc just past the
 * opcode.  The caller then goes on to the absolute opcode, which fetches
 * the rewritten operand.  op is passed in, not read from the icode: the
 * icode may be rewritten until the mutex is held.
 */
static void rel_to_abs(inst at, int op)
{
   inst ripc = at;                      /* for GetWord and PutInstr */
   int aop;
   word mtx, opnd;

   switch (op) {
      case Op_Cset:   aop = Op_Acset;   mtx = MTX_OP_ACSET;   break;
      case Op_Real:   aop = Op_Areal;   mtx = MTX_OP_AREAL;   break;
      case Op_Str:    aop = Op_Astr;    mtx = MTX_OP_ASTR;    break;
      case Op_Global: aop = Op_Aglobal; mtx = MTX_OP_AGLOBAL; break;
      case Op_Static: aop = Op_Astatic; mtx = MTX_OP_ASTATIC; break;
      case Op_Mark:   aop = Op_Amark;   mtx = MTX_OP_AMARK;   break;
      case Op_Goto:   aop = Op_Agoto;   mtx = MTX_OP_AGOTO;   break;
      default:        syserr("rel_to_abs: not a self-rewriting opcode");
      }

   MUTEX_LOCKID(mtx);
   if (ripc.op[-1] == aop) {            /* another thread rewrote it */
      MUTEX_UNLOCKID(mtx);
      return;
      }

   switch (op) {
      case Op_Cset:
      case Op_Mark:
      case Op_Goto:
         opnd = GetWord;
         opnd += (word)ripc.opnd;
         PutInstr(aop, opnd, 1);
         break;

      case Op_Real:
         opnd = GetWord;
         opnd += (word)ripc.opnd;
#ifdef DescriptorDouble
         /*
          * Now it is a pointer, but we want it to be the actual double.
          * Fetch the bit pattern needed.  Beware of fetching as real and
          * casting to word (int); it will change the value.
          */
         opnd = ((dptr)opnd)->vword.integr;
#endif                                  /* DescriptorDouble */
         PutInstr(aop, opnd, 1);
         break;

      case Op_Str:
         opnd = GetWord;                /* the length stays */
#ifdef MultiProgram
         /*
          * if the current procedure is not within the current program
          * state, then lookup the program state of the current procedure,
          * and use its globals instead of the current program state.
          */
         if (!InRange(code, ripc.opnd, endcode)) {
            struct progstate *p = findicode(ripc.opnd);
            opnd = (word)(p->Strcons + GetWord);
            }
         else
#endif                                  /* MultiProgram */
            opnd = (word)strcons + GetWord;
#ifdef UniconUnicode
         uq_lit_count(&ripc.opnd[-2], (unsigned char *)opnd);
#endif                                  /* UniconUnicode */
         PutInstr(aop, opnd, 2);
         break;

      case Op_Global:
      case Op_Static:
         opnd = GetWord;
#ifdef MultiProgram
         /*
          * if the current procedure is not within the current program
          * state, then lookup the program state of the current procedure,
          * and use its variables instead of the current program state.
          */
         if (!InRange(code, ripc.opnd, endcode)) {
            struct progstate *p = findicode(ripc.opnd);
            opnd = (word)(op == Op_Global ? &p->Globals[opnd] :
                                            &p->Statics[opnd]);
            }
         else
#endif                                  /* MultiProgram */
            opnd = (word)(op == Op_Global ? &globals[opnd] : &statics[opnd]);
         PutInstr(aop, opnd, 1);
         break;
      }

   MUTEX_UNLOCKID(mtx);
}

/*
 * Op_Init.  at is the ipc at its operand, word-aligned.  Returns where to
 * go on: into the body if no thread has started the clause, past the
 * clause if this thread is running it already (recursion), or NULL if it
 * is done and the init has become an agoto.  Waits while another thread
 * runs it.
 */
static word *init_enter(inst at, struct threadstate *curtstate,
                        struct pf_marker *frame)
{
   struct init_site *site;
   int *initop = OpBefore(at.op);
   word *after = at.opnd + 1;

   MUTEX_LOCKID_CONTROLLED_ALWAYS(MTX_INITIAL);
   for (;;) {
      if (*initop == Op_Agoto) {        /* done */
         MUTEX_UNLOCKID_ALWAYS(MTX_INITIAL);
         return NULL;
         }
      for (site = init_sites; site && site->after != after; site = site->next)
         ;
      if (site == NULL)                  /* not started: run it */
         break;
      if (site->owner == curtstate) {    /* recursion: skip it */
         MUTEX_UNLOCKID_ALWAYS(MTX_INITIAL);
         return (word *)((word)after + after[-1]);
         }
      /* another thread is running it; wait until it is done */
      DEC_NARTHREADS;
      pthread_cond_wait(&init_done_cv, MUTEXID(MTX_INITIAL));
      INC_NARTHREADS_CONTROLLED;
      }

   if ((site = malloc(sizeof(struct init_site))) == NULL) {
      MUTEX_UNLOCKID_ALWAYS(MTX_INITIAL);
      syserr("interp: out of memory for initial clause");
      }
   site->after = after;
   site->owner = curtstate;
   site->frame = frame;
#ifdef UniconLibrary
   site->serial = ++init_serial;
#endif                                  /* UniconLibrary */
   site->next = init_sites;
   init_sites = site;
   init_running++;
   MUTEX_UNLOCKID_ALWAYS(MTX_INITIAL);
   return after;                        /* run the body */
}

/*
 * Finish the clause owned by (owner, frame), if any; see init_finish().
 */
static void init_leave(struct threadstate *owner, struct pf_marker *frame)
{
   MUTEX_LOCKID_CONTROLLED_ALWAYS(MTX_INITIAL);
   init_finish(owner, frame);
   MUTEX_UNLOCKID_ALWAYS(MTX_INITIAL);
}

#ifdef UniconLibrary
/*
 * init_mark - a mark for init_abandon(): the clauses that the calling
 *  thread starts from now on are later than it.
 */
int init_mark(void)
{
   return ATOMIC_LOAD(init_serial);
}

/*
 * init_abandon - an error or exit() took the thread owner back to the
 *  boundary of a library call, which took mark when it began.  The
 *  clauses the thread started since then and did not finish are owned
 *  by procedure frames that are gone, or that belong to a co-expression
 *  the call left where it stopped.  Finish them as a return out of the
 *  body does: the clause is done, and the threads waiting for it go on.
 *  A clause the thread started before mark is owned by a frame below
 *  the boundary, which is still running it.
 */
void init_abandon(struct threadstate *owner, int mark)
{
   struct init_site **isp, *site;

   if (!ATOMIC_LOAD(init_running))
      return;
   MUTEX_LOCKID_CONTROLLED_ALWAYS(MTX_INITIAL);
   isp = &init_sites;
   while ((site = *isp) != NULL) {
      if (site->owner == owner && site->serial - mark > 0) {
         init_rewrite(site->after);
         *isp = site->next;
         free(site);
         init_running--;
         pthread_cond_broadcast(&init_done_cv);
         }
      else
         isp = &site->next;
      }
   MUTEX_UNLOCKID_ALWAYS(MTX_INITIAL);
}
#endif                                  /* UniconLibrary */

/*
 * Another thread wants a collection (or the like): wait it out.
 */
static void answer_call(void)
{
   thread_control(TC_ANSWERCALL);
}
#endif                                  /* Concurrent */

/*
 * InterpPoll polls for window events every so often.  It is done where
 * every loop passes: backward branches are Op_Agoto (Op_Goto rewrites
 * itself on first use), and every, repeated alternation and the other
 * failure-driven loops go through efail to resume interpreted code.
 * Recursion that ends does one or the other at each level.
 */
#if defined(LineCodes) && defined(Polling)
#begdef InterpPoll()
   if (!pollctr--) {
      ExInterp_sp;
      pollctr = pollevent();
      EntInterp_sp;
      if (pollctr == -1) fatalerr(141, NULL);
      }
#enddef
#else                                   /* LineCodes && Polling */
#define InterpPoll()
#endif                                  /* LineCodes && Polling */

/*
 * DerefArg(n) dereferences the nth argument.
 */
#define DerefArg(n)   Deref(rargp[n])
#define DerefArg2Proto(d) if (Var(d)) { ExInterp_sp; deref(&(d), &(d)); }

/*
 * For the sake of efficiency, the stack pointer is kept in a register
 *  variable, rsp, in the interpreter loop.  Since this variable is
 *  only accessible inside the loop, and the global variable sp is used
 *  for the stack pointer elsewhere, rsp must be stored into sp when
 *  the context of the loop is left and conversely, rsp must be loaded
 *  from sp when the loop is reentered.  The macros ExInterp_sp and
 *  EntInterp_sp, respectively, handle these operations.  They also
 *  save and restore the program counter: the loop keeps it in ripc,
 *  and IPC_MEM is where the rest of the runtime reads it.
 *  lastop is still a candidate for the same treatment.
 */

/*
 * ipc is the global program counter without threads, and
 * curtstate_ce->es_ipc when threads are enabled.  ripc is the
 * copy the loop keeps in a register.
 */
#define IPC_MEM ipc
#define ExInterp_sp     sp = rsp; IPC_MEM = ripc;
#define EntInterp_sp    rsp = sp; ripc = IPC_MEM;

/*
 * Suspension copies the stack region [first,last] to the top of the stack,
 * followed by at most a descriptor.  Deep chains of suspended generators
 * grow the stack this way without any procedure being invoked.
 */
#define SuspStackCheck(first, last) \
   if (EvalStackOverflow(rsp, ((char *)(last) - (char *)(first)) + \
                         WordSize + sizeof(struct descrip))) { \
      ExInterp_sp; \
      fatalerr(301, NULL); \
      }

/*
 * Susp_Frame - a built-in operation is suspending the value in argp[0].
 *  Create a generator frame of the given type on top of the stack and
 *  copy to above it the part of the stack the operation was called from,
 *  ending with that value.
 */
#begdef Susp_Frame(gtype, argp)
      newgfp = (struct gf_marker *)(rsp + 1);
      newgfp->gf_gentype = gtype;
      newgfp->gf_gfp = gfp;
      newgfp->gf_efp = efp;
      newgfp->gf_ipc = ripc;
      rsp += Wsizeof(struct gf_smallmarker);

      /*
       * Region extends from first word after the marker for the generator
       *  or expression frame enclosing the call to the now-suspending
       *  routine to the first argument of the routine.
       */
      if (gfp != 0) {
         if (gfp->gf_gentype == G_Psusp)
            firstwd = (word *)gfp + Wsizeof(*gfp);
         else
            firstwd = (word *)gfp + Wsizeof(struct gf_smallmarker);
         }
      else
         firstwd = (word *)efp + Wsizeof(*efp);
      lastwd = (word *)argp + 1;

      /*
       * Copy the portion of the stack with endpoints firstwd and lastwd
       *  (inclusive) to the top of the stack.
       */
      SuspStackCheck(firstwd, lastwd);
      for (wd = firstwd; wd <= lastwd; wd++)
         *++rsp = *wd;
      gfp = newgfp;
#enddef                                 /* Susp_Frame */

/*
 * Resusp_Frame - a generator stepped by the interpreter suspends again.
 *  Its generator frame marker at resgfp is as it was, so only the copy
 *  of the stack above it is made again; it takes the room it took before.
 */
#begdef Resusp_Frame(resgfp, argp)
      rsp = (word *)resgfp + Wsizeof(struct gf_smallmarker) - 1;
      if (gfp != 0) {
         if (gfp->gf_gentype == G_Psusp)
            firstwd = (word *)gfp + Wsizeof(*gfp);
         else
            firstwd = (word *)gfp + Wsizeof(struct gf_smallmarker);
         }
      else
         firstwd = (word *)efp + Wsizeof(*efp);
      lastwd = (word *)argp + 1;
      for (wd = firstwd; wd <= lastwd; wd++)
         *++rsp = *wd;
      gfp = (struct gf_marker *)resgfp;
#enddef                                 /* Resusp_Frame */

#ifdef InlineGenerators
/*
 * Built-in generators stepped by the interpreter, with
 *  InlineGenerators (on unless configure --disable-inline-generators).
 *
 * The commonest built-in generators are not called as C functions that
 *  suspend by calling interp().  The uninstrumented interpreter keeps
 *  their state in their arguments on the stack, under a generator frame
 *  of their own type (G_Itoby, G_Ilist, G_Iarray, G_Istr, G_Isubs), and computes
 *  the next value where the failure that resumes them is handled.  They
 *  hold no C frame and are not counted in ilevel, like the generator
 *  frames of alternation.  Like the fast paths for arithmetic, this is
 *  not used while an event mask is installed; the instrumented
 *  interpreter only finishes the generators that were begun before,
 *  and reports no events for them.
 *
 * Each Step macro puts the next value in ap[0], or does fail if there is
 *  none.  The state, in argument descriptors that the collector sees:
 *    i to j by k   ap[1] the last value, ap[2] the limit, ap[3] the step
 *    !L            ap[1] the list element block, ap[2] the next index in it
 *    !L, an array  ap[1] the array block, ap[2] the next index, ap[3] the
 *                  size; ap[3] is pushed for this
 *    !s            ap[1] the string, ap[2] the next index, from 0
 *    !s, variable  ap[1] the variable, ap[2] the last position
 */
#begdef Step_Toby(ap, first, fail)
   {
   word r_v = IntVal(ap[1]);
   if (!first) {
#ifdef HAVE_BUILTIN_OVERFLOW
      if (__builtin_add_overflow(r_v, IntVal(ap[3]), &r_v))
         fail;
#else                                   /* HAVE_BUILTIN_OVERFLOW */
      int over_flow;
      r_v = add(r_v, IntVal(ap[3]), &over_flow);
      if (over_flow)
         fail;
#endif                                  /* HAVE_BUILTIN_OVERFLOW */
      }
   if (IntVal(ap[3]) > 0 ? r_v > IntVal(ap[2]) : r_v < IntVal(ap[2]))
      fail;
   IntVal(ap[1]) = r_v;
   ap[0].dword = D_Integer;
   IntVal(ap[0]) = r_v;
   }
#enddef                                 /* Step_Toby */

#begdef Step_List(ap, fail)
   {
   union block *r_ep = BlkLoc(ap[1]);
   word r_i = IntVal(ap[2]), r_j;
   while (r_i >= r_ep->Lelem.nused) {
      r_ep = r_ep->Lelem.listnext;
      r_i = 0;
      if (BlkType(r_ep) != T_Lelem)
         fail;
      }
   r_j = r_ep->Lelem.first + r_i;
   if (r_j >= r_ep->Lelem.nslots)
      r_j -= r_ep->Lelem.nslots;
   BlkLoc(ap[1]) = r_ep;
   IntVal(ap[2]) = r_i + 1;
   ap[0].dword = D_Var + ((word *)&r_ep->Lelem.lslots[r_j] - (word *)r_ep);
   VarLoc(ap[0]) = (dptr)r_ep;
   }
#enddef                                 /* Step_List */

#ifdef Arrays
#begdef Step_Array(ap, fail)
   {
   union block *r_ep = BlkLoc(ap[1]);
   word r_i = IntVal(ap[2]);
   if (r_i >= IntVal(ap[3]))
      fail;
   IntVal(ap[2]) = r_i + 1;
   if (ArrKind(r_ep) != 0)              /* C element type: index past header */
      ap[0].dword = D_Var + ArrFirst(r_ep) + r_i;
   else if (BlkType(r_ep) == T_Intarray)
      ap[0].dword = D_Var + ((word *)&r_ep->Intarray.a[r_i] - (word *)r_ep);
   else
      ap[0].dword = D_Var + ((word *)&r_ep->Realarray.a[r_i] - (word *)r_ep);
   VarLoc(ap[0]) = (dptr)r_ep;
   }
#enddef                                 /* Step_Array */
#endif                                  /* Arrays */

#begdef Step_Str(ap, fail)
   {
   word r_i = IntVal(ap[2]);
   if (r_i >= StrLen(ap[1]))
      fail;
#ifdef UniconUnicode
   if (IsUniQual(ap[1]))
      uq_step_str(ap);
   else
#endif                                  /* UniconUnicode */
   {
   IntVal(ap[2]) = r_i + 1;
   SetStrLen(ap[0], 1);
   StrLoc(ap[0]) = (char *)&allchars[FromAscii(StrLoc(ap[1])[r_i]) & 0xFF];
   }
   }
#enddef                                 /* Step_Str */

#begdef Step_Subs(ap, fail)
   {
   struct descrip r_d;
   word r_i = IntVal(ap[2]) + 1;
   r_d = *VarLoc(ap[1]);
   if (!Qual(r_d)) {
      ExInterp_sp;
      lastop = Op_Bang;                 /* for the traceback */
      xargp = ap;
      err_msg(103, &r_d);
      fail;
      }
   IntVal(ap[2]) = r_i;
#ifdef UniconUnicode
   /*
    * ap[2] counts characters.  The fast path starts only on an untagged
    *  string, where characters are bytes; a tagged value assigned during
    *  the iteration is sought from its start.
    */
   if (IsUniQual(r_d)) {
      ExInterp_sp;
      if (!uq_step_subs(ap, StrLoc(r_d), StrLen(r_d)))
         fail;
      }
   else
#endif                                  /* UniconUnicode */
   {
   if (r_i > StrLen(r_d))
      fail;
   ExInterp_sp;
   BlkLoc(ap[0]) = (union block *)alcsubs((word)1, r_i, &ap[1]);
   }
   if (BlkLoc(ap[0]) == NULL) {
      err_msg(307, NULL);
      fail;
      }
   ap[0].dword = D_Tvsubs;
   }
#enddef                                 /* Step_Subs */
#endif                                  /* InlineGenerators */

/*#define ExInterp_ipc  ipc = ripc;
#define EntInterp_ipc   ripc = ripc;

#define ExInterp_lastop rlastop = lastop;
#define EntInterp_lastop        lastop = rlastop;
*/
/*
 * Inside the interpreter loop, PushDesc, PushNull, PushAVal, and
 *  PushVal use rsp instead of sp for efficiency.
 */

#undef PushDesc
#undef PushNull
#undef PushVal
#undef PushAVal
#define PushDesc(d)   {*++rsp=((d).dword); *++rsp=((d).vword.integr);}
#define PushNull   {*++rsp = D_Null; *++rsp = 0;}
#define PushVal(v)   {*++rsp = (word)(v);}

/*
 * The following code is operating-system dependent [@interp.02].  Define
 *  PushAVal for computers that store longs and pointers differently.
 */

#if PORT
#define PushAVal(x) PushVal(x)
Deliberate Syntax Error
#endif                                  /* PORT */

#if MVS || UNIX || VM || VMS
#define PushAVal(x) PushVal(x)
#endif                                  /* MSDOS || ... */

#if MSDOS
#define PushAVal(x) {rsp++; \
                       stkword.stkadr = (char *)(x); \
                       *rsp = stkword.stkint; \
                       }
#endif                                  /* MSDOS */

/*
 * End of operating-system specific code.
 */

#begdef interp_macro(interp_x,e_intcall,e_stack,e_fsusp,e_osusp,e_bsusp, e_ocall,e_ofail,e_tick,e_line,e_loc,e_opcode,e_fcall,e_prem,e_erem,e_intret, e_psusp,e_ssusp,e_pret,e_efail,e_sresum,e_fresum,e_oresum,e_eresum,e_presum, e_pfail,e_ffail,e_frem,e_orem,e_fret,e_oret,e_literal,e_operand,e_syntax, e_cstack)

/*
 * The main loop of the interpreter.
 */
#ifdef TSTATARG
int interp_x(int fsig,dptr cargp, struct threadstate *curtstate)
#else                                    /* TSTATARG */
int interp_x(int fsig,dptr cargp)
#endif                                   /* TSTATARG */
   {
   register word opnd;
   register word rop;                   /* opcode being dispatched */
   register word *rsp;
   register dptr rargp;
   register struct ef_marker *newefp;
   register struct gf_marker *newgfp;
   register word *wd;
   register word *firstwd, *lastwd;
   word *oldsp;
   int type, signal, args;
   extern int (*optab[])();
   extern int (*keytab[])();
   extern int nkeytab;
   struct b_proc *bproc;
#ifdef MultiProgram
   int lastev = E_Misc;
   struct descrip lastdesc = nulldesc;
#endif                                  /* MultiProgram */

#ifdef TallyOpt
   extern word tallybin[];
#endif                                  /* TallyOpt */
   char cstack_mark;                    /* locates this C stack frame */

#ifdef Concurrent
/*
 * TSTATARG doesn't take a CURTSTATE because it is a passed parameter.
 */
#ifndef TSTATARG
    CURTSTATE_AND_CE();
#endif                                  /* TSTATARG */
#endif                                  /* Concurrent */
   inst ripc = IPC_MEM;                 /* PROTO: ipc kept in a register */

   /*
    * Suspension re-enters interp() on the C stack.  Well inside the
    * system stack of its thread nothing has to be checked: that stack is
    * never a co-expression's.  Anywhere else see cstack_check().
    */
#if UNIX
   if (&cstack_mark < cstack_safe_lo || &cstack_mark >= cstack_safe_hi)
      cstack_check(&cstack_mark);
#else                                   /* UNIX */
   cstack_check(&cstack_mark);
#endif                                  /* UNIX */

#if e_intcall
   EVVal(fsig, e_intcall);
#endif                                  /* e_intcall */
#if e_cstack
#ifdef StackCheck
   EVVal(DiffPtrs(sp, BlkD(k_current,Coexpr)->es_stack), e_cstack);
#else                                   /* StackCheck */
   EVVal(DiffPtrs(sp, stack), e_cstack);
#endif                                  /* StackCheck */
#endif                                  /* e_cstack */

#ifdef Polling
   if (!pollctr--) {
      pollctr = pollevent();
      if (pollctr == -1) fatalerr(141, NULL);
      }
#endif                                  /* Polling */

   ilevel++;

   EntInterp_sp;

   switch (fsig) {
   case G_Csusp: case G_Fsusp: case G_Osusp:
#if e_fsusp || e_osusp || e_bsusp
      /*
       * The suspended value is only looked at to report it.
       */
      value_tmp = cargp[0];
      Deref0(value_tmp);
      if (fsig == G_Fsusp) {
         InterpEVValD(&value_tmp, e_fsusp);
         }
      else if (fsig == G_Osusp) {
         InterpEVValD(&value_tmp, e_osusp);
         }
      else {
         InterpEVValD(&value_tmp, e_bsusp);
         }
#endif                                  /* e_fsusp || e_osusp || e_bsusp */
      /*
       * variable() looks at value_tmp for the operator a monitored
       *  program is stopped in, so leave no stale one behind.
       */
      value_tmp = nulldesc;

      oldsp = rsp;

      /*
       * Create the generator frame.
       */
      Susp_Frame(fsig, cargp);
      }
/*
 * Top of the interpreter loop.
 */

   for (;;) {

#ifdef SoftThreads
  if (curtstate->sthrd_size>0){
     if (curtstate->c->sthrd_tick-- <= 10){
        struct b_coexpr *ncp;
        ncp = curtstate->sthrds[curtstate->sthrd_cur];
        ncp->sthrd_tick = SOFT_THREADS_TSLICE; /* give the new thread a "slice" */
        curtstate->sthrds[curtstate->sthrd_cur] = curtstate->c;
        curtstate->sthrd_cur = (curtstate->sthrd_cur + 1) % curtstate->sthrd_size;
        ExInterp_sp;
        if (ncp->es_actstk == NULL){ /* this shouldn't be the case */
             Protect(ncp->es_actstk = alcactiv(), err_msg(0,NULL));
             if (pushact(ncp, curtstate->owner) == RunError)
                err_msg(183, NULL);
             co_chng(ncp, NULL, NULL, A_Coschedule, 0);
        }
        else
           co_chng(ncp, NULL, NULL, A_Coschedule, 1);

        SYNC_CURTSTATE_CE();
        EntInterp_sp;
        }
     }
#endif                                  /* SoftThreads */

#ifdef MultiProgram
      /*
       * One load covers a signal the child could not handle, a trapped
       * signal whose handler is waiting and, in the uninstrumented
       * interpreter, a request to switch to interp_1.  thread_call is
       * tested on its own later in the loop.
       */
      {
      int pending = ATOMIC_LOAD_ACQUIRE(curpstate->attention);
#if e_line || e_loc
      /* Already instrumented.  ATTN_INTERP stays set for the session. */
      pending &= ATTN_SIGNAL | ATTN_TRAP;
#endif                                  /* e_line || e_loc */
      if (pending) {
#ifdef PosixFns
         /*
          * Run the handlers of trapped signals here, between
          * instructions, rather than in the OS signal handler.
          */
         if (pending & ATTN_TRAP) {
            ExInterp_sp;
            run_pending_traps();
            EntInterp_sp;
            }
#endif                                  /* PosixFns */
         /*
          * Report E_Signal to the parent, with the signal name.
          */
         if (pending & ATTN_SIGNAL) {
            int sig = ATOMIC_LOAD(curpstate->signal);
            if (sig > 0) {
               struct descrip val;
               StrLoc(val) = si_i2s(signalnames, sig);
               SetStrLen(val, strlen(StrLoc(val)));
               InterpEVValD(&val,E_Signal);
               ATOMIC_STORE(curpstate->signal, 0);
               }
            ATOMIC_AND(curpstate->attention, ~ATTN_SIGNAL);
            /* A signal that landed after the clear still has to be seen. */
            if (ATOMIC_LOAD(curpstate->signal) > 0)
               ATOMIC_OR(curpstate->attention, ATTN_SIGNAL);
            }
#if e_line || e_loc
#else                                   /* e_line || e_loc */
         /*
          * Uninstrumented, but monitoring is now on.  Interp is stored
          * before the bit, so a set bit means interp_1 unless monitoring
          * has since been turned off.
          */
         if (curpstate->Interp == interp_1) {
            ilevel--;
            ExInterp_sp;
#ifdef TSTATARG
            return interp_1(0, cargp, CURTSTATARG);
#else                                    /* TSTATARG */
            return interp_1(0, cargp);
#endif                                   /* TSTATARG */
            }
#endif                                  /* e_line || e_loc */
         }
      }

#if e_tick && !HAVE_PROFIL
      if (--curpstate->Tick_polls <= 0) {
         if (!is:null(curpstate->eventmask) &&
             Testb((word)ToAscii(E_Tick), curpstate->eventmask)) {
            long now = millisec();
            if (curpstate->Tick_time < 0)
               curpstate->Tick_time = now;
            if (now - curpstate->Tick_time >= TickMs) {
               word nticks = (now - curpstate->Tick_time) / TickMs;
               InterpEVVal(nticks, e_tick);
               /* what the monitor does with a tick brings no other */
               curpstate->Tick_time = millisec();
               curpstate->Tick_gap = 1;
               }
            else if (curpstate->Tick_gap < TickGap)
               curpstate->Tick_gap *= 2;
            }
         else {
            curpstate->Tick_time = -1;
            curpstate->Tick_gap = TickGap;
            }
         curpstate->Tick_polls = curpstate->Tick_gap;
         }
#endif                                  /* e_tick && !HAVE_PROFIL */
#elif defined(PosixFns)                 /* MultiProgram */
      if (ATOMIC_LOAD_ACQUIRE(traps_attention)) {
         ExInterp_sp;
         run_pending_traps();
         EntInterp_sp;
         }
#endif                                  /* MultiProgram */

#ifdef Concurrent
      /* If there is a pending GC request, then block/sleep*/
      if (ATOMIC_LOAD(thread_call)){
        ExInterp_sp;
        answer_call();
        /*EntInterp_sp;*/
        }
#endif                                  /* Concurrent */

/*
 * Opcodes that cannot make a loop by themselves come back here and skip
 * the polls above.  Every loop passes through a goto, a failure, an
 * invocation or a call to C, and those go to the top of the loop.
 */
dispatch_nopoll:

#if HAVE_PROFIL && e_tick
      if (ticker.l[0] + ticker.l[1] + ticker.l[2] + ticker.l[3] +
          ticker.l[4] + ticker.l[5] + ticker.l[6] + ticker.l[7] != oldtick) {
         /*
          * Record a Tick event reflecting a clock advance.
          *
          *  The interpreter main loop has detected a change in the
          *  profile counters. This means that the system clock has
          *  ticked.  Record an event and update the records.
          */
         word sum, nticks;
         ExInterp_sp;
         oldtick = ticker.l[0] + ticker.l[1];
         sum = ticker.s[0] + ticker.s[1] + ticker.s[2] + ticker.s[3];
         nticks = sum - oldsum;
         EVVal(nticks, e_tick);
         oldsum = sum;
         EntInterp_sp;
         }
#endif                                  /* HAVE_PROFIL && e_tick */

#if e_line || e_loc
   /*
    * Location change events are generated by checking to see if the opcode
    *  has changed indices in the "line number" (now line + column) table;
    *  "straight line" forward code does not require a binary search to find
    *  the new location; instead, a pointer is simply incremented.
    *  Further optimization here is planned.
    */
   if (!is:null(curpstate->eventmask) && (
#if e_loc
       Testb((word)ToAscii(E_Loc), curpstate->eventmask)
#if e_line
         ||
#endif                                  /* e_line */
#endif                                  /* e_loc */
#if e_line
       Testb((word)ToAscii(E_Line), curpstate->eventmask)
#endif                                  /* e_line */
       )) {

      if (InRange(code, ripc.opnd, endcode)) {
        uword ipc_offset = DiffPtrs((char *)ripc.opnd, (char *)code);
        uword size;
        word temp_no;
        if (!current_line_ptr ||
            current_line_ptr->ipc_saved > ipc_offset ||
            current_line_ptr[1].ipc_saved <= ipc_offset) {
#if defined(LineCodes) && defined(Polling)
            if (!pollctr--) {
               ExInterp_sp;
               pollctr = pollevent();
               EntInterp_sp;
               if (pollctr == -1) fatalerr(141, NULL);
               }
#endif                                  /* LineCodes && Polling */

            if(current_line_ptr &&
               current_line_ptr + 2 < elines &&
               current_line_ptr[1].ipc_saved < ipc_offset &&
               ipc_offset < current_line_ptr[2].ipc_saved) {
               current_line_ptr ++;
               }
            else {
               current_line_ptr = ilines;
               size = DiffPtrs((char *)elines, (char *)ilines) /
                  sizeof(struct ipc_line);
               while (size > 1) {
                  if (ipc_offset >= current_line_ptr[size>>1].ipc_saved) {
                     current_line_ptr = &current_line_ptr[size>>1];
                     size -= (size >> 1);
                     }
                  else {
                     size >>= 1;
                     }
                  }
               }
            line_num = current_line_ptr->line;
            temp_no = line_num & 65535;
            if ((lastline & 65535) != temp_no) {
#if e_line
               if (Testb((word)ToAscii(E_Line), curpstate->eventmask))
                     if (temp_no)
                        InterpEVVal(temp_no, e_line);
#endif
               }
            if (lastline != line_num) {
               lastline = line_num;
#if e_loc
               if (Testb((word)ToAscii(E_Loc), curpstate->eventmask) &&
                   current_line_ptr->line >> 16)
                  InterpEVVal(current_line_ptr->line, e_loc);
#endif
               }
            }
        }
      }
#endif                                  /* E_Line || E_Loc */

      rop = GetOp;              /* Instruction fetch */
#if e_ocall
      rop = ordinary_op(rop);
#endif                                  /* e_ocall */
      lastop = rop;

#ifdef StackPic
      ExInterp_sp;
      stkdump((int)lastop);
      EntInterp_sp;
#endif                                  /* StackPic */

/*
 * The following code is operating-system dependent [@interp.03].  Check
 *  for external event.
 */
#if PORT
Deliberate Syntax Error
#endif                                  /* PORT */

#if MSDOS || MVS || UNIX || VM || VMS
   /* nothing to do */
#endif                                  /* MSDOS || ... */

/*
 * End of operating-system specific code.
 */

#if e_opcode
      EVValEx(lastop,E_Opcode,word mylastop,mylastop=lastop,lastop=mylastop);
#endif                                  /* E_Opcode */


      switch ((int)rop) {            /*
                                 * Switch on opcode.  The cases are
                                 * organized roughly by functionality
                                 * to make it easier to find things.
                                 * For some C compilers, there may be
                                 * an advantage to arranging them by
                                 * likelihood of selection.
                                 */

                                /* ---Constant construction--- */

         case Op_Cset:          /* cset */
#ifdef Concurrent
            rel_to_abs(ripc, Op_Cset);
            goto L_acset;
#else                                   /*Concurrent*/
            PutOp(Op_Acset);
            PushVal(D_Cset);
            opnd = GetWord;
            opnd += (word)ripc.opnd;
            PutWord(opnd);
            PushAVal(opnd);
            InterpEVValD((dptr)(rsp-1), e_literal);
            break;
#endif                                  /*Concurrent*/

         case Op_Acset:         /* cset, absolute address */
            AbsOperandFence();
#ifdef Concurrent
L_acset:
#endif                                  /*Concurrent*/
            PushVal(D_Cset);
            PushAVal(GetWord);
            InterpEVValD((dptr)(rsp-1), e_literal);
            break;

         case Op_Int:           /* integer */
            PushVal(D_Integer);
            PushVal(GetWord);
            InterpEVValD((dptr)(rsp-1), e_literal);
            break;

         case Op_Real:          /* real */
#ifdef Concurrent
            rel_to_abs(ripc, Op_Real);
            goto L_areal;
#else                                   /*Concurrent*/
            PutOp(Op_Areal);
            PushVal(D_Real);
            opnd = GetWord;
            opnd += (word)ripc.opnd;
#ifdef DescriptorDouble
            /*
             * Now it is a pointer, but we want it to be the actual double.
             * Fetch the bit pattern needed.  Beware of fetching as real and
             * casting to word (int); it will change the value.
             */
            opnd = ((dptr)opnd)->vword.integr;
            PushVal( opnd );
#else
            PushAVal(opnd);
#endif                                  /* DescriptorDouble */
            PutWord(opnd);
            InterpEVValD((dptr)(rsp-1), e_literal);
            break;
#endif                                  /*Concurrent*/

         case Op_Areal:         /* real, absolute address */
            AbsOperandFence();
#ifdef Concurrent
L_areal:
#endif                                  /*Concurrent*/
            PushVal(D_Real);
#ifdef DescriptorDouble
            PushVal(GetWord);
#else                                   /* DescriptorDouble */
            PushAVal(GetWord);
#endif                                  /* DescriptorDouble */
            InterpEVValD((dptr)(rsp-1), e_literal);
            break;

         case Op_Str:           /* string */
#ifdef Concurrent
            rel_to_abs(ripc, Op_Str);
            goto L_astr;
#else                                   /*Concurrent*/
            PutOp(Op_Astr);
            PushVal(GetWord)

#ifdef MultiProgram
            /*
             * if the current procedure is not within the current program
             * state, then lookup the program state of the current procedure,
             * and use its globals instead of the current program state.
             */
            if (!InRange(code, ripc.opnd, endcode)) {
               struct progstate *p = findicode(ripc.opnd);
               opnd = (word)(p->Strcons + GetWord);
               }
            else
#endif                                  /* MultiProgram */
          opnd = (word)strcons + GetWord;

            /*
             * Unicode: icont (uniquallen(), lcode.c) encodes F_UniQual
             * into this literal's length word, so the tag needs no scan
             * here, and an untagged (ASCII) literal costs nothing extra.
             * A tagged literal has no codepoint count yet; uq_lit_count
             * counts it once, on this first execution, before the
             * rewrite to Op_Astr.
             */
#ifdef UniconUnicode
            uq_lit_count(&ripc.opnd[-2], (unsigned char *)opnd);
            *rsp = ripc.opnd[-2];
#endif                                  /* UniconUnicode */
            PutWord(opnd);
            PushAVal(opnd);
            InterpEVValD((dptr)(rsp-1), e_literal);
            break;
#endif                                  /*Concurrent*/

         case Op_Astr:          /* string, absolute address */
            AbsOperandFence();
#ifdef Concurrent
L_astr:
#endif                                  /*Concurrent*/
            PushVal(GetWord);
            PushAVal(GetWord);
            InterpEVValD((dptr)(rsp-1), e_literal);
            break;

                                /* ---Variable construction--- */

         case Op_Arg:           /* argument */
            PushVal(D_Var);
            PushAVal(&glbl_argp[GetWord + 1]);
            break;

         case Op_Global:        /* global */
#ifdef Concurrent
            rel_to_abs(ripc, Op_Global);
            goto L_aglobal;
#else                                   /*Concurrent*/
            PutOp(Op_Aglobal);
            PushVal(D_Var);
            opnd = GetWord;
#ifdef MultiProgram
            /*
             * if the current procedure is not within the current program
             * state, then lookup the program state of the current procedure,
             * and use its globals instead of the current program state.
             */
            if (!InRange(code, ripc.opnd, endcode)) {
               struct progstate *p = findicode(ripc.opnd);
               PushAVal(&(p->Globals[opnd]));
               PutWord((word)&(p->Globals[opnd]));
               }
            else
#endif                                  /* MultiProgram */
            {
            PushAVal(&globals[opnd]);
            PutWord((word)&globals[opnd]);
            }
            break;
#endif                                  /*Concurrent*/

         case Op_Aglobal:       /* global, absolute address */
            AbsOperandFence();
#ifdef Concurrent
L_aglobal:
#endif                                  /*Concurrent*/
            PushVal(D_Var);
            PushAVal(GetWord);
            break;

         case Op_Local:         /* local */
            PushVal(D_Var);
            PushAVal(&pfp->pf_locals[GetWord]);
            break;

         case Op_Static:        /* static */
#ifdef Concurrent
            rel_to_abs(ripc, Op_Static);
            goto L_astatic;
#else                                   /*Concurrent*/
            PutOp(Op_Astatic);
            PushVal(D_Var);
            opnd = GetWord;
#ifdef MultiProgram
            /*
             * if the current procedure is not within the current program
             * state, then lookup the program state of the current procedure,
             * and use its statics instead of the current program state.
             */
            if (!InRange(code, ripc.opnd, endcode)) {
               struct progstate *p = findicode(ripc.opnd);
               PushAVal(&(p->Statics[opnd]));
               PutWord((word)&(p->Statics[opnd]));
               }
            else
#endif                                  /* MultiProgram */
            {
            PushAVal(&statics[opnd]);
            PutWord((word)&statics[opnd]);
            }
            break;
#endif                                  /*Concurrent*/

         case Op_Astatic:       /* static, absolute address */
            AbsOperandFence();
#ifdef Concurrent
L_astatic:
#endif                                  /*Concurrent*/
            PushVal(D_Var);
            PushAVal(GetWord);
            break;


                                /* ---Operators--- */

                                /* Unary operators */

         case Op_Compl:         /* ~e */
         case Op_Neg:           /* -e */
         case Op_Number:        /* +e */
         case Op_Refresh:       /* ^e */
         case Op_Size:          /* *e */
            Setup_Op(1, e_ocall, e_ofail, e_oret, e_orem);
            HandleOVLD(1);
            DerefArg(1);
            Call_Cond(e_ofail);

         case Op_Value:         /* .e */
            Setup_Op(1, e_ocall, e_ofail, e_oret, e_orem);
            DerefArg(1);
            Call_Cond(e_ofail);

         case Op_Nonnull:       /* \e */
         case Op_Null:          /* /e */
            Setup_Op(1, e_ocall, e_ofail, e_oret, e_orem);
            Call_Cond(e_ofail);

         case Op_Random:        /* ?e */
            PushNull;
            Setup_Op(2, e_ocall, e_ofail, e_oret, e_orem)
            HandleOVLD(1);
            Call_Cond(e_ofail)

                                /* Generative unary operators */

         case Op_Tabmat:        /* =e */
            Setup_Op(1, e_ocall, e_ofail, e_oret, e_orem);
            HandleOVLD(1);
            DerefArg(1);
            Call_Gen;

         case Op_Bang:          /* !e */
            PushNull;
#ifdef InlineGenerators
#if !e_ocall
#ifdef MultiProgram
            if (curpstate->eventmask.dword == D_Null)
#endif                                  /* MultiProgram */
            {
            /*
             * Step a list that is not an array, a string value, and the
             *  string in a simple variable here; see Step_List.
             */
            dptr ap = (dptr)(rsp - 1) - 2;
            struct descrip lx;
            lx = ap[1];
            if (Var(lx) && !(lx.dword & F_Typecode) && Offset(lx) == 0) {
               lx = *VarLoc(lx);
#ifdef UniconUnicode
               if (Qual(lx) && !IsUniQual(lx)) {
#else                                   /* UniconUnicode */
               if (Qual(lx)) {
#endif                                  /* UniconUnicode */
                  ap[2].dword = D_Integer;
                  IntVal(ap[2]) = 0;
                  Step_Subs(ap, goto efail_noev);
                  Susp_Frame(G_Isubs, ap);
                  break;
                  }
               }
            else if (Qual(lx)) {
               ap[2].dword = D_Integer;
               IntVal(ap[2]) = 0;
               Step_Str(ap, goto efail_noev);
               Susp_Frame(G_Istr, ap);
               break;
               }
            if (lx.dword == D_List) {
               union block *ep = BlkLoc(lx)->List.listhead;
               ap[2].dword = D_Integer;
               IntVal(ap[2]) = 0;
               if (BlkType(ep) == T_Lelem) {
                  ap[1].dword = D_Lelem;
                  BlkLoc(ap[1]) = ep;
                  Step_List(ap, goto efail_noev);
                  Susp_Frame(G_Ilist, ap);
                  break;
                  }
#ifdef Arrays
               else {
                  ap[1].dword = (BlkType(ep) == T_Intarray) ?
                     D_Intarray : D_Realarray;
                  BlkLoc(ap[1]) = ep;
                  PushVal(D_Integer);
                  PushVal(BlkLoc(lx)->List.size);
                  Step_Array(ap, goto efail_noev);
                  Susp_Frame(G_Iarray, ap);
                  break;
                  }
#endif                                  /* Arrays */
               }
            }
#endif                                  /* !e_ocall */
#endif                                  /* InlineGenerators */
            Setup_Op(2, e_ocall, e_ofail, e_oret, e_orem);
            HandleOVLD(1);
            Call_Gen;

                                /* Binary operators */

         case Op_Cat:           /* e1 || e2 */
         case Op_Diff:          /* e1 -- e2 */
         case Op_Inter:         /* e1 ** e2 */
         case Op_Lconcat:       /* e1 ||| e2 */
         case Op_Power:         /* e1 ^ e2 */
         case Op_Unions:        /* e1 ++ e2 */
         case Op_Eqv:           /* e1 === e2 */
         case Op_Lexge:         /* e1 >>= e2 */
         case Op_Lexgt:         /* e1 >> e2 */
         case Op_Lexle:         /* e1 <<= e2 */
         case Op_Lexlt:         /* e1 << e2 */
         case Op_Lexne:         /* e1 ~== e2 */
         case Op_Neqv:          /* e1 ~=== e2 */
            Setup_Op(2, e_ocall, e_ofail, e_oret, e_orem);
            HandleOVLD(2);
            DerefArg(1);
            DerefArg(2);
            Call_Cond(e_ofail);

         case Op_Lexeq:         /* e1 == e2 */
#if !e_ocall
            LexeqForms()
#endif                                  /* !e_ocall */
            Setup_Op(2, e_ocall, e_ofail, e_oret, e_orem);
            HandleOVLD(2);
            DerefArg(1);
            DerefArg(2);
            Call_Cond(e_ofail);

         case Op_Plus:          /* e1 + e2 */
#if !e_ocall
            NumericForms(Plus, IntArith(add), RealForm(Plus, RealArith(+)), 1)
            FastArith(add, +)
#endif                                  /* !e_ocall */
            SlowBinOp(e_ocall, e_ofail, e_oret, e_orem);
         case Op_Minus:         /* e1 - e2 */
#if !e_ocall
            NumericForms(Minus, IntArith(sub), RealForm(Minus, RealArith(-)), 1)
            FastArith(sub, -)
#endif                                  /* !e_ocall */
            SlowBinOp(e_ocall, e_ofail, e_oret, e_orem);
         case Op_Mult:          /* e1 * e2 */
#if !e_ocall
            NumericForms(Mult, IntArith(mul), RealForm(Mult, RealArith(*)), 1)
            FastArith(mul, *)
#endif                                  /* !e_ocall */
            SlowBinOp(e_ocall, e_ofail, e_oret, e_orem);
         case Op_Div:           /* e1 / e2 */
#if !e_ocall
            NumericForms(Div, IntDiv(), RealForm(Div, RealDiv()), 1)
            FastDiv()
#endif                                  /* !e_ocall */
            SlowBinOp(e_ocall, e_ofail, e_oret, e_orem);
         case Op_Mod:           /* e1 % e2 */
#if !e_ocall
            NumericForms(Mod, IntMod(), , 1)
            FastMod()
#endif                                  /* !e_ocall */
            SlowBinOp(e_ocall, e_ofail, e_oret, e_orem);
         case Op_Numeq:         /* e1 = e2 */
#if !e_ocall
            NumericForms(Numeq, IntComp(==), RealForm(Numeq, RealComp(==)), 0)
            FastComp(==)
#endif                                  /* !e_ocall */
            SlowBinOp(e_ocall, e_ofail, e_oret, e_orem);
         case Op_Numne:         /* e1 ~= e2 */
#if !e_ocall
            NumericForms(Numne, IntComp(!=), RealForm(Numne, RealComp(!=)), 0)
            FastComp(!=)
#endif                                  /* !e_ocall */
            SlowBinOp(e_ocall, e_ofail, e_oret, e_orem);
         case Op_Numlt:         /* e1 < e2 */
#if !e_ocall
            NumericForms(Numlt, IntComp(<), RealForm(Numlt, RealComp(<)), 0)
            FastComp(<)
#endif                                  /* !e_ocall */
            SlowBinOp(e_ocall, e_ofail, e_oret, e_orem);
         case Op_Numle:         /* e1 <= e2 */
#if !e_ocall
            NumericForms(Numle, IntComp(<=), RealForm(Numle, RealComp(<=)), 0)
            FastComp(<=)
#endif                                  /* !e_ocall */
            SlowBinOp(e_ocall, e_ofail, e_oret, e_orem);
         case Op_Numgt:         /* e1 > e2 */
#if !e_ocall
            NumericForms(Numgt, IntComp(>), RealForm(Numgt, RealComp(>)), 0)
            FastComp(>)
#endif                                  /* !e_ocall */
            SlowBinOp(e_ocall, e_ofail, e_oret, e_orem);
         case Op_Numge:         /* e1 >= e2 */
#if !e_ocall
            NumericForms(Numge, IntComp(>=), RealForm(Numge, RealComp(>=)), 0)
            FastComp(>=)
#endif                                  /* !e_ocall */
            SlowBinOp(e_ocall, e_ofail, e_oret, e_orem);

         case Op_Rcv:           /* e1 <@ e2 */
         case Op_RcvBk:         /* e1 <<@ e2 */
         case Op_Snd:           /* e1 @> e2 */
         case Op_SndBk:         /* e1 @>> e2 */
            Setup_Op(2, e_ocall, e_ofail, e_oret, e_orem);
            DerefArg(1);
            DerefArg(2);
            Call_Cond(e_ofail);

         case Op_Asgn:          /* e1 := e2 */
#if !e_ocall
            AsgnForms()
#endif                                  /* !e_ocall */
#if !e_ocall
            {
            /* PROTO: plain variable := value, without calling Oasgn */
            dptr ap = (dptr)(rsp - 1) - 2;
            if (Var(ap[1]) && !(ap[1].dword & F_Typecode) &&
                Offset(ap[1]) == 0
#ifdef MultiProgram
                && curpstate->eventmask.dword == D_Null
#endif                                  /* MultiProgram */
                ) {
               DerefArg2Proto(ap[2]);
               *VarLoc(ap[1]) = ap[2];
               ap[0] = ap[1];
               rsp = (word *)ap + 1;
               break;
               }
            }
#endif
            Setup_Op(2, e_ocall, e_ofail, e_oret, e_orem);
            Call_Cond(e_ofail);

         case Op_Swap:          /* e1 :=: e2 */
            PushNull;
            Setup_Op(3, e_ocall, e_ofail, e_oret, e_orem);
            Call_Cond(e_ofail);

         case Op_Subsc:         /* e1[e2] */
#if !e_ocall
            {
            /*
             * PROTO: an unshared list or array subscripted by an in-range
             *  integer, without calling Osubsc.  Mirrors the list case of
             *  subsc in oref.r; everything else falls through to it.
             */
            dptr ap = (dptr)(rsp - 1) - 2;
            struct descrip lx, ly;
            lx = ap[1]; ly = ap[2];
            if (Var(lx) && !(lx.dword & F_Typecode) && Offset(lx) == 0)
               lx = *VarLoc(lx);
            if (Var(ly) && !(ly.dword & F_Typecode) && Offset(ly) == 0)
               ly = *VarLoc(ly);
            if (lx.dword == D_List && ly.dword == D_Integer
#ifdef MultiProgram
                && curpstate->eventmask.dword == D_Null
#endif                                  /* MultiProgram */
#ifdef Concurrent
                && !BlkD(lx, List)->shared
#endif                                  /* Concurrent */
                ) {
               struct b_list *lp = BlkD(lx, List);
               word i = IntVal(ly), size = lp->size;
               if (i <= 0)
                  i += size + 1;
               if (i >= 1 && i <= size) {
                  union block *bp = lp->listhead;
                  word *ep;
#ifdef Arrays
                  if (lp->listtail == NULL) {
                     if (ArrKind(bp) != 0)
                        ep = (word *)bp + ArrFirst(bp) + i-1;
                     else if (BlkType(bp) == T_Realarray)
                        ep = (word *)&((struct b_realarray *)bp)->a[i-1];
                     else
                        ep = (word *)&((struct b_intarray *)bp)->a[i-1];
                     }
                  else
#endif                                  /* Arrays */
                     {
                     word j = 1;
                     while (i >= j + bp->Lelem.nused) {
                        j += bp->Lelem.nused;
                        bp = bp->Lelem.listnext;
                        }
                     i += bp->Lelem.first - j;
                     if (i >= bp->Lelem.nslots)
                        i -= bp->Lelem.nslots;
                     ep = (word *)&bp->Lelem.lslots[i];
                     }
                  ap[0].vword.descptr = (dptr)bp;
                  ap[0].dword = D_Var + (ep - (word *)bp);
                  rsp = (word *)ap + 1;
                  break;
                  }
               }
            }
#endif
            PushNull;
            Setup_Op(3, e_ocall, e_ofail, e_oret, e_orem);
            HandleOVLD(2);
            Call_Cond(e_ofail);
                                /* Generative binary operators */

         case Op_Rasgn:         /* e1 <- e2 */
            Setup_Op(2, e_ocall, e_ofail, e_oret, e_orem);
            Call_Gen;

         case Op_Rswap:         /* e1 <-> e2 */
            PushNull;
            Setup_Op(3, e_ocall, e_ofail, e_oret, e_orem);
            Call_Gen;

                                /* Conditional ternary operators */

         case Op_Sect:          /* e1[e2:e3] */
            PushNull;
            Setup_Op(4, e_ocall, e_ofail, e_oret, e_orem);
            HandleOVLD(4);
            Call_Cond(e_ofail);
                                /* Generative ternary operators */

         case Op_Toby:          /* e1 to e2 by e3 */
#ifdef InlineGenerators
#if !e_ocall
#ifdef MultiProgram
            if (curpstate->eventmask.dword == D_Null)
#endif                                  /* MultiProgram */
            {
            /*
             * Step small integers here; see Step_Toby.
             */
            dptr ap = (dptr)(rsp - 1) - 3;
            struct descrip lx, ly, lz;
            lx = ap[1]; ly = ap[2]; lz = ap[3];
            if (Var(lx) && !(lx.dword & F_Typecode) && Offset(lx) == 0)
               lx = *VarLoc(lx);
            if (Var(ly) && !(ly.dword & F_Typecode) && Offset(ly) == 0)
               ly = *VarLoc(ly);
            if (Var(lz) && !(lz.dword & F_Typecode) && Offset(lz) == 0)
               lz = *VarLoc(lz);
            if (lx.dword == D_Integer && ly.dword == D_Integer &&
                lz.dword == D_Integer && IntVal(lz) != 0) {
               ap[1] = lx; ap[2] = ly; ap[3] = lz;
               Step_Toby(ap, 1, goto efail_noev);
               Susp_Frame(G_Itoby, ap);
               break;
               }
            }
#endif                                  /* !e_ocall */
#endif                                  /* InlineGenerators */
            Setup_Op(3, e_ocall, e_ofail, e_oret, e_orem);
            HandleOVLD(3);
            DerefArg(1);
            DerefArg(2);
            DerefArg(3);
            Call_Gen;

         case Op_Noop:          /* no-op */
            InterpPoll();
            break;


         case Op_Colm:          /* source column number */
            {
#if e_loc
            word loc;
            column = GetWord;
            loc = column;
            loc <<= (WordBits >> 1);    /* column in high-order part */
            loc += line_num;
            InterpEVVal(loc, E_Loc);
#endif                                  /* E_Loc */

            break;
            }

         case Op_Line:          /* source line number */
            InterpPoll();
            line_num = GetWord;
#ifdef MultiProgram
            lastline = line_num;
#endif                                  /* MultiProgram */
            break;

                                /* ---String Scanning--- */

         case Op_Bscan:         /* prepare for scanning */
            PushDesc(k_subject);
            PushVal(D_Integer);
            PushVal(k_pos);
            Setup_Arg(2);

            signal = Obscan(2,rargp);

            goto C_rtn_term;

         case Op_Escan:         /* exit from scanning */
            Setup_Arg(1);

            signal = Oescan(1,rargp);

            goto C_rtn_term;

                                /* ---Other Language Operations--- */

         case Op_Apply: {       /* apply, a.k.a. binary bang */
            union block *bp;
            int i, j;

            value_tmp = *(dptr)(rsp - 1);       /* argument */
            Deref(value_tmp);
            switch (Type(value_tmp)) {
               case T_List: {
                  rsp -= 2;                             /* pop it off */
                  bp = BlkLoc(value_tmp);
                  args = (int)Blk(bp,List)->size;

                  /*
                   * Make a stab at catching interpreter stack overflow.
                   * This does not detect C stack overflow.
                   */
                  if (EvalStackOverflow(rsp, args * sizeof(struct descrip))) {
                     ExInterp_sp;
                     fatalerr(301, NULL);
                     }

#ifdef Arrays
                  /*
                   * The elements of an array with a C element type are
                   * made into values (some allocate) in a list first.
                   */
                  if (!Blk(bp,List)->listtail &&
                      ArrKind(Blk(bp,List)->listhead) != 0) {
                     ExInterp_sp;
                     if (arr_native(&value_tmp) == RunError) {
                        xargp = (dptr)(rsp - 1);
                        err_msg(0, NULL);
                        goto efail;
                        }
                     EntInterp_sp;
                     bp = BlkLoc(value_tmp);
                     }
                  if(Blk(bp,List)->listtail) {
#endif                                  /* Arrays */
                  for (bp = Blk(bp,List)->listhead; BlkType(bp) == T_Lelem;
                       bp = Blk(bp,Lelem)->listnext) {
                     for (i = 0; i < Blk(bp,Lelem)->nused; i++) {
                        j = bp->Lelem.first + i;
                        if (j >= bp->Lelem.nslots)
                           j -= bp->Lelem.nslots;
                        PushDesc(bp->Lelem.lslots[j]);
                        }
                     }
#ifdef Arrays
                  }
                  else {
                     bp = Blk(bp,List)->listhead;
                     if (bp->Intarray.title==T_Intarray) {
                        for (i = 0; i < args; i++) {
                           PushVal(D_Integer);
                           PushVal(bp->Intarray.a[i]);
                           }
                        }
                     else { /* not list or an intarray, must be a realarray */
#ifndef DescriptorDouble
                        reserve(Blocks, args * sizeof(struct b_real));
                        bp = BlkLoc(value_tmp)->List.listhead;
#endif
                        for (i = 0; i < args; i++) {
                           PushVal(D_Real);
#ifdef DescriptorDouble
                           PushVal(*(word *)(bp->Realarray.a+i));
#else
                           PushAVal(alcreal(bp->Realarray.a[i]));
#endif
                           }
                        }
                     }
#endif                                  /* Arrays */

                  goto invokej;
                  }

               case T_Record: {
                  rsp -= 2;             /* pop it off */
                  bp = (union block *)BlkD(value_tmp, Record);
                  args = Blk(bp->Record.recdesc,Proc)->nfields;
                  for (i = 0; i < args; i++) {
                     PushDesc(bp->Record.fields[i]);
                     }
                  goto invokej;
                  }

               default: {               /* illegal type for invocation */
                  xargp = (dptr)(rsp - 3);
                  ExInterp_sp;
                  err_msg(126, &value_tmp);
                  goto efail;
                  }
               }
            }

         case Op_Invoke:        /* invoke */
#if !e_ocall
            InvokeForms()
#endif                                  /* !e_ocall */
            {
            args = (int)GetWord;
invokej:
            {
            int nargs;
            dptr carg;

            ExInterp_sp;
#if e_stack
            EVVal(DiffPtrs(sp, BlkD(k_current,Coexpr)->es_stack), e_stack);
#endif

#ifdef Concurrent
            type = invoke(args, &carg, &nargs, curtstate);
#else                                   /* Concurrent */
            type = invoke(args, &carg, &nargs);
#endif                                  /* Concurrent */
            EntInterp_sp;

            if (type == I_Fail)
               goto efail_noev;
            if (type == I_Continue)
               continue;                   /* poll */
            else {

               rargp = carg;            /* valid only for Vararg or Builtin */

#ifdef Polling
               /*
                * Do polling here
                */
               pollctr >>= 1;
               if (!pollctr) {
                  ExInterp_sp;
                  pollctr = pollevent();
                  EntInterp_sp;
                  if (pollctr == -1) fatalerr(141, NULL);
                  }
#endif                                  /* Polling */

#ifdef MultiProgram
               lastev = E_Function;
               lastdesc = *rargp;
               InterpEVValD(rargp, e_fcall);
#endif                                  /* MultiProgram */

               bproc = BlkD(*rargp, Proc);

               /* ExInterp not needed since no change since last EntInterp */
               if (type == I_Vararg) {
#ifdef FncTrace
                  signal = (*(bproc->entryp.ccode.p3idd))(nargs, rargp, &(procs->pname));
#else                                   /* FncTrace */
                  signal = (*(bproc->entryp.ccode.p2id))(nargs,rargp);
#endif                                  /* FncTrace */

                  }
               else
                  {
#ifdef FncTrace
                  signal = ((*(bproc->entryp.ccode.p2dd)))(rargp, &(bproc->pname));
#else                                   /* FncTrace */
                  signal = ((*(bproc->entryp.ccode.p1d)))(rargp);
#endif                                  /* FncTrace */
                  }
               ripc = IPC_MEM;          /* PROTO */

#ifdef FncTrace
               if (k_ftrace) {
                  k_ftrace--;
                  if (signal == A_Failure)
                     failtrace(&(bproc->pname));
                  else
                     rtrace(&(bproc->pname),rargp);
                  }
#endif                                  /* FncTrace */

               goto C_rtn_term;
               }
            }
            continue;                   /* poll */
            }

         case Op_Keywd:         /* keyword */

            PushNull;
            opnd = GetWord;
            Setup_Arg(0);

            if (opnd <= 0 || opnd >= nkeytab) {
               err_msg(134, NULL);      /* a later version's */
               goto efail;
               }
            signal = ((int (*)(dptr))*(keytab[(int)opnd]))(rargp);
            ripc = IPC_MEM;
            goto C_rtn_term;

         case Op_Llist:         /* construct list */
            opnd = GetWord;

#ifdef MultiProgram
            value_tmp.dword = D_Proc;
            value_tmp.vword.bptr = (union block *)&mt_llist;
            lastev = E_Operator;
            lastdesc = value_tmp;
            InterpEVValD(&value_tmp, e_ocall);
            rargp = (dptr)(rsp - 1) - opnd;
            xargp = rargp;
            ExInterp_sp;
#else                                   /* MultiProgram */
            Setup_Arg(opnd);
#endif                                  /* MultiProgram */

            {
            int i;
            for (i=1;i<=opnd;i++)
               DerefArg(i);
            }

            signal = Ollist((int)opnd,rargp);

            value_tmp = nulldesc;

            goto C_rtn_term;

                                /* ---Marking and Unmarking--- */

         case Op_Mark:          /* create expression frame marker */
#ifdef Concurrent
            rel_to_abs(ripc, Op_Mark);
            goto L_amark;
#else                                   /*Concurrent*/
            PutOp(Op_Amark);
            opnd = GetWord;
            opnd += (word)ripc.opnd;
            PutWord(opnd);
            newefp = (struct ef_marker *)(rsp + 1);
            newefp->ef_failure.opnd = (word *)opnd;
            goto mark;
#endif                                  /*Concurrent*/

         case Op_Amark:         /* mark with absolute fipc */
            AbsOperandFence();
#ifdef Concurrent
L_amark:
#endif                                  /*Concurrent*/
            newefp = (struct ef_marker *)(rsp + 1);
            newefp->ef_failure.opnd = (word *)GetWord;
#ifndef Concurrent
mark:
#endif                                  /*Concurrent*/
            newefp->ef_gfp = gfp;
            newefp->ef_efp = efp;
            newefp->ef_ilevel = ilevel;
            InterpEVValS((word *) ripc.opnd, e_syntax);/* -new- */
            rsp += Wsizeof(*efp);
            efp = newefp;
            gfp = 0;
            InterpEVVal(newefp->ef_failure.opnd, e_operand);
            break;

         case Op_Mark0:         /* create expression frame with 0 ipl */
mark0:
            newefp = (struct ef_marker *)(rsp + 1);
            newefp->ef_failure.opnd = 0;
            newefp->ef_gfp = gfp;
            newefp->ef_efp = efp;
            newefp->ef_ilevel = ilevel;
            InterpEVValS((word *) ripc.opnd, e_syntax);/* -new- */
            rsp += Wsizeof(*efp);
            efp = newefp;
            gfp = 0;
            InterpEVVal(newefp->ef_failure.opnd, e_operand);
            break;

         case Op_Unmark:        /* remove expression frame */
#ifdef AdaptiveOps
#if !e_ocall
L_Unmark:
#endif                                  /* !e_ocall */
#endif                                  /* AdaptiveOps */

#if e_prem || e_erem
            ExInterp_sp;
            vanq_bound(efp, gfp);
            EntInterp_sp;
#endif                                  /* E_Prem || E_Erem */

            gfp = efp->ef_gfp;
            rsp = (word *)efp - 1;

            /*
             * Remove any suspended C generators.
             */
Unmark_uw:
            /* the unmark just fetched: an opcode is an int, not a word */
            InterpEVValS((word *)(ripc.op - 1), e_syntax);
            if (efp->ef_ilevel < ilevel) {
               --ilevel;
               ExInterp_sp;
               EVVal(A_Unmark_uw, e_intret);
#ifdef StackCheck
               EVVal(DiffPtrs(sp, BlkD(k_current,Coexpr)->es_stack), e_cstack);
#else                                   /* StackCheck */
               EVVal(DiffPtrs(sp, stack), e_cstack);
#endif                                  /* StackCheck */
               return A_Unmark_uw;
               }

            efp = efp->ef_efp;
            break;

                                /* ---Suspensions--- */

         case Op_Esusp: {       /* suspend from expression */

            /*
             * Create the generator frame.
             */
            oldsp = rsp;
            newgfp = (struct gf_marker *)(rsp + 1);
            newgfp->gf_gentype = G_Esusp;
            newgfp->gf_gfp = gfp;
            newgfp->gf_efp = efp;
            newgfp->gf_ipc = ripc;
            gfp = newgfp;
            rsp += Wsizeof(struct gf_smallmarker);

            /*
             * Region extends from first word after enclosing generator or
             *  expression frame marker to marker for current expression frame.
             */
            if (efp->ef_gfp != 0) {
               newgfp = (struct gf_marker *)(efp->ef_gfp);
               if (newgfp->gf_gentype == G_Psusp)
                  firstwd = (word *)efp->ef_gfp + Wsizeof(*gfp);
               else
                  firstwd = (word *)efp->ef_gfp +
                     Wsizeof(struct gf_smallmarker);
                }
            else
               firstwd = (word *)efp->ef_efp + Wsizeof(*efp);
            lastwd = (word *)efp - 1;
            efp = efp->ef_efp;

            /*
             * Copy the portion of the stack with endpoints firstwd and lastwd
             *  (inclusive) to the top of the stack.
             */
            SuspStackCheck(firstwd, lastwd);
            for (wd = firstwd; wd <= lastwd; wd++)
               *++rsp = *wd;
            PushVal(oldsp[-1]);
            PushVal(oldsp[0]);
            break;
            }

         case Op_Lsusp: {       /* suspend from limitation */
            struct descrip sval;

            /*
             * The limit counter is contained in the descriptor immediately
             *  prior to the current expression frame.  lval is established
             *  as a pointer to this descriptor.
             */
            dptr lval = (dptr)((word *)efp - 2);

            /*
             * Decrement the limit counter and check it.
             */
            if (--IntVal(*lval) > 0) {
               /*
                * The limit has not been reached, set up stack.
                */

               sval = *(dptr)(rsp - 1); /* save result */

               /*
                * Region extends from first word after enclosing generator or
                *  expression frame marker to the limit counter just prior to
                *  to the current expression frame marker.
                */
               if (efp->ef_gfp != 0) {
                  newgfp = (struct gf_marker *)(efp->ef_gfp);
                  if (newgfp->gf_gentype == G_Psusp)
                     firstwd = (word *)efp->ef_gfp + Wsizeof(*gfp);
                  else
                     firstwd = (word *)efp->ef_gfp +
                        Wsizeof(struct gf_smallmarker);
                  }
               else
                  firstwd = (word *)efp->ef_efp + Wsizeof(*efp);
               lastwd = (word *)efp - 3;
               if (gfp == 0)
                  gfp = efp->ef_gfp;
               efp = efp->ef_efp;

               /*
                * Copy the portion of the stack with endpoints firstwd and lastwd
                *  (inclusive) to the top of the stack.
                */
               rsp -= 2;                /* overwrite result */
               SuspStackCheck(firstwd, lastwd);
               for (wd = firstwd; wd <= lastwd; wd++)
                  *++rsp = *wd;
               PushDesc(sval);          /* push saved result */
               }
            else {
               /*
                * Otherwise, the limit has been reached.  Instead of
                *  suspending, remove the current expression frame and
                *  replace the limit counter with the value on top of
                *  the stack (which would have been suspended had the
                *  limit not been reached).
                */
               *lval = *(dptr)(rsp - 1);

#if e_prem || e_erem
               ExInterp_sp;
               vanq_bound(efp, gfp);
               EntInterp_sp;
#endif                                  /* E_Prem || E_Erem */

               gfp = efp->ef_gfp;

               /*
                * Since an expression frame is being removed, inactive
                *  C generators contained therein are deactivated.
                */
Lsusp_uw:
               if (efp->ef_ilevel < ilevel) {
                  --ilevel;
                  ExInterp_sp;
                  EVVal(A_Lsusp_uw, e_intret);
#ifdef StackCheck
                  EVVal(DiffPtrs(sp, BlkD(k_current,Coexpr)->es_stack), e_cstack);
#else                                   /* StackCheck */
                  EVVal(DiffPtrs(sp, stack), e_cstack);
#endif                                  /* StackCheck */
                  return A_Lsusp_uw;
                  }
               rsp = (word *)efp - 1;
               efp = efp->ef_efp;
               }
            break;
            }

         case Op_Psusp: {       /* suspend from procedure */

            /*
             * An Icon procedure is suspending a value.  Determine if the
             *  value being suspended should be dereferenced and if so,
             *  dereference it. If tracing is on, strace is called
             *  to generate a message.  Appropriate values are
             *  restored from the procedure frame of the suspending procedure.
             */

            struct descrip tmp;
            dptr svalp;
            struct b_proc *sproc;
#ifdef Concurrent
            InitFrameExit(curtstate, pfp);      /* left an initial clause? */
#endif                                  /* Concurrent */

#if e_psusp
            value_tmp = *(dptr)(rsp - 1);       /* argument */
            Deref0(value_tmp);
            InterpEVValD(&value_tmp, e_psusp);
#endif                                  /* E_Psusp */

            svalp = (dptr)(rsp - 1);
            if (Var(*svalp)) {
               ExInterp_sp;
               retderef(svalp, (word *)glbl_argp, sp);
               EntInterp_sp;
               }

            /*
             * Create the generator frame.
             */
            oldsp = rsp;
            newgfp = (struct gf_marker *)(rsp + 1);
            newgfp->gf_gentype = G_Psusp;
            newgfp->gf_gfp = gfp;
            newgfp->gf_efp = efp;
            newgfp->gf_ipc = ripc;
            newgfp->gf_argp = glbl_argp;
            newgfp->gf_pfp = pfp;
            gfp = newgfp;
            rsp += Wsizeof(*gfp);

            /*
             * Region extends from first word after the marker for the
             *  generator or expression frame enclosing the call to the
             *  now-suspending procedure to Arg0 of the procedure.
             */
            if (pfp->pf_gfp != 0) {
               newgfp = (struct gf_marker *)(pfp->pf_gfp);
               if (newgfp->gf_gentype == G_Psusp)
                  firstwd = (word *)pfp->pf_gfp + Wsizeof(*gfp);
               else
                  firstwd = (word *)pfp->pf_gfp +
                     Wsizeof(struct gf_smallmarker);
               }
            else
               firstwd = (word *)pfp->pf_efp + Wsizeof(*efp);
            lastwd = (word *)glbl_argp - 1;
               efp = efp->ef_efp;

            /*
             * Copy the portion of the stack with endpoints firstwd and lastwd
             *  (inclusive) to the top of the stack.
             */
            SuspStackCheck(firstwd, lastwd);
            for (wd = firstwd; wd <= lastwd; wd++)
               *++rsp = *wd;
            PushVal(oldsp[-1]);
            PushVal(oldsp[0]);
            --k_level;
            if (k_trace) {
               k_trace--;
               sproc = BlkD(*glbl_argp, Proc);
               ExInterp_sp;
               strace(&(sproc->pname), svalp);
               EntInterp_sp;
               }

            /*
             * If the scanning environment for this procedure call is in
             *  a saved state, switch environments.
             */
            if (pfp->pf_scan != NULL) {
               InterpEVValD(&k_subject, e_ssusp);
               tmp = k_subject;
               k_subject = *pfp->pf_scan;
               *pfp->pf_scan = tmp;

               tmp = *(pfp->pf_scan + 1);
               IntVal(*(pfp->pf_scan + 1)) = k_pos;
               k_pos = IntVal(tmp);
               }

            efp = pfp->pf_efp;
            ripc = pfp->pf_ipc;
            glbl_argp = pfp->pf_argp;
            pfp = pfp->pf_pfp;
            value_tmp = nulldesc;
            continue;                   /* poll */
            }

                                /* ---Returns--- */

         case Op_Eret: {        /* return from expression */
            /*
             * Op_Eret removes the current expression frame, leaving the
             *  original top of stack value on top.
             */
            /*
             * Save current top of stack value in global temporary (no
             *  danger of reentry).
             */
            eret_tmp = *(dptr)&rsp[-1];
            gfp = efp->ef_gfp;
Eret_uw:
            /*
             * Since an expression frame is being removed, inactive
             *  C generators contained therein are deactivated.
             */
            if (efp->ef_ilevel < ilevel) {
               --ilevel;
               ExInterp_sp;
               EVVal(A_Eret_uw, e_intret);
#ifdef StackCheck
               EVVal(DiffPtrs(sp, BlkD(k_current,Coexpr)->es_stack), e_cstack);
#else                                   /* StackCheck */
               EVVal(DiffPtrs(sp, stack), e_cstack);
#endif                                  /* StackCheck */
               return A_Eret_uw;
               }
            rsp = (word *)efp - 1;
            efp = efp->ef_efp;
            PushDesc(eret_tmp);
            eret_tmp = nulldesc;
            break;
            }


         case Op_Pret: {        /* return from procedure */
            /*
             * An Icon procedure is returning a value.  Determine if the
             *  value being returned should be dereferenced and if so,
             *  dereference it.  If tracing is on, rtrace is called to
             *  generate a message.  Inactive generators created after
             *  the activation of the procedure are deactivated.  Appropriate
             *  values are restored from the procedure frame.
             */
            struct b_proc *rproc;
            rproc = BlkD(*glbl_argp, Proc);
#ifdef Concurrent
            InitFrameExit(curtstate, pfp);      /* left an initial clause? */
#endif                                  /* Concurrent */
#if e_prem || e_erem
            ExInterp_sp;
            vanq_proc(efp, gfp);
            EntInterp_sp;
#endif                                  /* E_Prem || E_Erem */


#if e_pret
            /*
             * originally was InterpEVValD(argp,E_Pret) here.
             * InterpEVValD(glbl_argp,E_Pret) would give the
             * procedure as the event value; want actual return value.
             *
             * We do the E_Pret, using the return value in value_tmp,
             * prior to replacing the procedure ref (in glbl_argp)
             * with the return value.
             */
            value_tmp = *(dptr)(rsp - 1);       /* argument */
            Deref0(value_tmp);
            InterpEVValD(&value_tmp, E_Pret);
#endif


#ifdef MultiProgram
            /*
             * Store the procedure we are returning from, it may
             * be useful in the E_Deref event in the retderef().
             */
            value_tmp = *glbl_argp;
#endif                                  /* MultiProgram */
            *glbl_argp = *(dptr)(rsp - 1);

            if (Var(*glbl_argp)) {
               ExInterp_sp;
               retderef(glbl_argp, (word *)glbl_argp, sp);
               EntInterp_sp;
               }

            --k_level;
            if (k_trace) {
               k_trace--;
               ExInterp_sp;
               rtrace(&(rproc->pname), glbl_argp);
               EntInterp_sp;
               }
Pret_uw:
            if (pfp->pf_ilevel < ilevel) {
               --ilevel;
               ExInterp_sp;

               EVVal(A_Pret_uw, e_intret);
#ifdef StackCheck
               EVVal(DiffPtrs(sp, BlkD(k_current,Coexpr)->es_stack), e_cstack);
#else                                   /* StackCheck */
               EVVal(DiffPtrs(sp, stack), e_cstack);
#endif                                  /* StackCheck */
               return A_Pret_uw;
               }

            rsp = (word *)glbl_argp + 1;
            efp = pfp->pf_efp;
            gfp = pfp->pf_gfp;
            ripc = pfp->pf_ipc;
            glbl_argp = pfp->pf_argp;
            pfp = pfp->pf_pfp;
            value_tmp = nulldesc;

            /*
             * Had moved E_Pret (via value_tmp) here for awhile,
             * but don't we get duplicate E_Pret's due to unwinding here?
             */

            continue;                   /* poll */
            }

                                /* ---Failures--- */

         case Op_Efail:
efail:
            InterpEVVal((word)-1, e_efail);
efail_noev:
            /*
             * Failure has occurred in the current expression frame.
             */
            if (gfp == 0) {
               /*
                * There are no suspended generators to resume.
                *  Remove the current expression frame, restoring
                *  values.
                *
                * If the failure ipc is 0, propagate failure to the
                *  enclosing frame by branching back to efail.
                *  This happens, for example, in looping control
                *  structures that fail when complete.
                */

              if (efp == 0) {
                 continue;                   /* poll */
                 }

               oldipc = ripc;            /* fixing the line zero return */
               ripc = efp->ef_failure;
               gfp = efp->ef_gfp;
               rsp = (word *)efp - 1;
               efp = efp->ef_efp;

               if (ripc.op == 0)
                  goto efail;

               /* the opcode before the failure label, an int back */
               if (pfp != NULL &&  sp != rsp)
                  InterpEVValS((word *)(ripc.op - 1), e_syntax);

               InterpPoll();
               continue;                   /* poll */
               }

            else {
               /*
                * There is a generator that can be resumed.  Make
                *  the stack adjustments and then switch on the
                *  type of the generator frame marker.
                */
               struct descrip tmp;
               register struct gf_marker *resgfp = gfp;

               type = (int)resgfp->gf_gentype;

               if (type == G_Psusp) {
                  glbl_argp = resgfp->gf_argp;
                  if (k_trace) {        /* procedure tracing */
                     k_trace--;
                     ExInterp_sp;
                     atrace(&(BlkD(*glbl_argp, Proc)->pname));
                     EntInterp_sp;
                     }
                  }
               ripc = resgfp->gf_ipc;
               efp = resgfp->gf_efp;
               gfp = resgfp->gf_gfp;
               rsp = (word *)resgfp - 1;
               if (type == G_Psusp) {
                  pfp = resgfp->gf_pfp;

                  /*
                   * If the scanning environment for this procedure call is
                   *  supposed to be in a saved state, switch environments.
                   */
                  if (pfp->pf_scan != NULL) {
                     tmp = k_subject;
                     k_subject = *pfp->pf_scan;
                     *pfp->pf_scan = tmp;

                     tmp = *(pfp->pf_scan + 1);
                     IntVal(*(pfp->pf_scan + 1)) = k_pos;
                     k_pos = IntVal(tmp);
                     InterpEVValD(&k_subject, e_sresum);
                     }

                  ++k_level;            /* adjust procedure level */
                  }

               switch (type) {
                  case G_Fsusp:
                     ExInterp_sp;
                     EVVal((word)0, e_fresum);
                     --ilevel;
                     EVVal(A_Resume, e_intret);
#ifdef StackCheck
                     EVVal(DiffPtrs(sp, BlkD(k_current,Coexpr)->es_stack), e_cstack);
#else                                   /* StackCheck */
                     EVVal(DiffPtrs(sp, stack), e_cstack);
#endif                                  /* StackCheck */
                     return A_Resume;

                  case G_Osusp:
                     ExInterp_sp;
                     EVVal((word)0, e_oresum);
                     --ilevel;
                     EVVal(A_Resume, e_intret);
#ifdef StackCheck
                     EVVal(DiffPtrs(sp, BlkD(k_current,Coexpr)->es_stack), e_cstack);
#else                                   /* StackCheck */
                     EVVal(DiffPtrs(sp, stack), e_cstack);
#endif                                  /* StackCheck */
                     return A_Resume;

                  case G_Csusp:
                     ExInterp_sp;
                     EVVal((word)0, e_eresum);
                     --ilevel;
                     EVVal(A_Resume, e_intret);
#ifdef StackCheck
                     EVVal(DiffPtrs(sp, BlkD(k_current,Coexpr)->es_stack), e_cstack);
#else                                   /* StackCheck */
                     EVVal(DiffPtrs(sp, stack), e_cstack);
#endif                                  /* StackCheck */
                     return A_Resume;

#ifdef InlineGenerators
                  case G_Itoby: {
                     dptr ap = (dptr)(rsp - 1) - 3;
                     Step_Toby(ap, 0, goto efail_noev);
                     Resusp_Frame(resgfp, ap);
                     break;
                     }

                  case G_Ilist: {
                     dptr ap = (dptr)(rsp - 1) - 2;
                     Step_List(ap, goto efail_noev);
                     Resusp_Frame(resgfp, ap);
                     break;
                     }

#ifdef Arrays
                  case G_Iarray: {
                     dptr ap = (dptr)(rsp - 1) - 3;
                     Step_Array(ap, goto efail_noev);
                     Resusp_Frame(resgfp, ap);
                     break;
                     }
#endif                                  /* Arrays */

                  case G_Istr: {
                     dptr ap = (dptr)(rsp - 1) - 2;
                     Step_Str(ap, goto efail_noev);
                     Resusp_Frame(resgfp, ap);
                     break;
                     }

                  case G_Isubs: {
                     dptr ap = (dptr)(rsp - 1) - 2;
                     Step_Subs(ap, goto efail_noev);
                     Resusp_Frame(resgfp, ap);
                     break;
                     }
#endif                                  /* InlineGenerators */

                  case G_Esusp:
                     InterpEVVal((word)0, e_eresum);
                     goto efail_noev;

                  case G_Psusp:         /* resuming a procedure */
                     InterpEVValD(glbl_argp, e_presum);
                     break;
                  }

               InterpPoll();
               continue;                   /* poll */
               }

         case Op_Pfail: {       /* fail from procedure */
#ifdef Concurrent
            InitFrameExit(curtstate, pfp);      /* left an initial clause? */
#endif                                  /* Concurrent */

#if e_pfail || e_prem || e_erem
            ExInterp_sp;
#if e_prem || e_erem
            vanq_proc(efp, gfp);
#endif                                  /* E_Prem || E_Erem */
            EVValD(glbl_argp, e_pfail);
            EntInterp_sp;
#endif                                  /* E_Pfail || E_Prem || E_Erem */

            /*
             * An Icon procedure is failing.  Generate tracing message if
             *  tracing is on.  Deactivate inactive C generators created
             *  after activation of the procedure.  Appropriate values
             *  are restored from the procedure frame.
             */

            --k_level;
            if (k_trace) {
               k_trace--;
               ExInterp_sp;
               failtrace(&(BlkD(*glbl_argp, Proc)->pname));
               EntInterp_sp;
               }
Pfail_uw:

            if (pfp->pf_ilevel < ilevel) {
               --ilevel;
               ExInterp_sp;
               EVVal(A_Pfail_uw, e_intret);
#ifdef StackCheck
               EVVal(DiffPtrs(sp, BlkD(k_current,Coexpr)->es_stack), e_cstack);
#else                                   /* StackCheck */
               EVVal(DiffPtrs(sp, stack), e_cstack);
#endif                                  /* StackCheck */
               return A_Pfail_uw;
               }
            efp = pfp->pf_efp;
            gfp = pfp->pf_gfp;
            ripc = pfp->pf_ipc;
            glbl_argp = pfp->pf_argp;
            pfp = pfp->pf_pfp;

            goto efail_noev;
            }
                                /* ---Odds and Ends--- */

         case Op_Ccase:         /* case clause */
            PushNull;
            PushVal(((word *)efp)[-2]);
            PushVal(((word *)efp)[-1]);
            break;

         case Op_Chfail:        /* change failure ripc */
            opnd = GetWord;
            opnd += (word)ripc.opnd;
            efp->ef_failure.opnd = (word *)opnd;
            break;

         case Op_Dup:           /* duplicate descriptor */
            PushNull;
            rsp[1] = rsp[-3];
            rsp[2] = rsp[-2];
            rsp += 2;
            break;

         case Op_Field:         /* e1.e2 */
#if !e_ocall
            FastField(0)
#endif                                  /* !e_ocall */
            PushVal(D_Integer);
            PushVal(GetWord);
            Setup_Arg(2);

ExInterp_sp;
            signal = Ofield(2,rargp);
            rargp = field_argp;
EntInterp_sp;

            goto C_rtn_term;

         case Op_Vfield:        /* e1.e2 not invoked */
#if !e_ocall
            FastField(1)
#endif                                  /* !e_ocall */
            PushVal(D_Integer);
            PushVal(GetWord);
            Setup_Arg(2);

ExInterp_sp;
            signal = Ofield(2,rargp);
            /*
             * For a method, Ofield() planted the object above it for a
             *  call.  The value is the method alone: the result goes in
             *  rargp[0], and the object above it is popped with the rest.
             */
            if (field_argp != rargp)
               rargp[0].dword &= ~F_Method;
EntInterp_sp;

            goto C_rtn_term;

         case Op_Goto:          /* goto */

#ifdef Concurrent
            rel_to_abs(ripc, Op_Goto);
            goto L_agoto;
#else                                   /*Concurrent*/
            PutOp(Op_Agoto);
            opnd = GetWord;
            opnd += (word)ripc.opnd;
            PutWord(opnd);
            ripc.opnd = (word *)opnd;
            continue;                   /* poll */
#endif                                  /*Concurrent*/

         case Op_Agoto:         /* goto absolute address */
            AbsOperandFence();
#ifdef Concurrent
L_agoto:
#endif                                  /*Concurrent*/
            InterpPoll();
            opnd = GetWord;
            ripc.opnd = (word *)opnd;
            continue;                   /* poll */

         case Op_Init:          /* initial */
#ifdef Concurrent
            AlignIpc();
            ExInterp_sp;                        /* may wait counted out */
            if ((opnd = (word)init_enter(ripc, curtstate, pfp)) == 0)
               goto L_agoto;                    /* done */
            ripc.opnd = (word *)opnd;
#else                                   /*Concurrent*/
            PutOp(Op_Goto);
            opnd = GetWord;                     /* skip the operand */
#endif                                  /*Concurrent*/
            continue;                   /* poll */

         case Op_EInit:
            /* no-op on non-concurrent VM's, but still have to skip operand */
            opnd = GetWord;
#ifdef Concurrent
            /*
             * The body is done.  Its clause was already finished if the body
             * suspended out of this frame earlier and was resumed.
             */
            ExInterp_sp;                        /* may wait counted out */
            init_leave(curtstate, pfp);
#endif                                  /* Concurrent */
            break;

         case Op_Limit:         /* limit */
            Setup_Arg(0);

            if (Olimit(0,rargp) == A_Resume) {

               /*
                * limit has failed here; could generate an event for it,
                *  but not an Ofail since limit is not an operator and
                *  no Ocall was ever generated for it.
                */
               goto efail_noev;
               }
            else {
               /*
                * limit has returned here; could generate an event for it,
                *  but not an Oret since limit is not an operator and
                *  no Ocall was ever generated for it.
                */
               rsp = (word *) rargp + 1;
               }
            goto mark0;

#ifdef TallyOpt
         case Op_Tally:         /* tally */
            tallybin[GetWord]++;
            break;
#endif                                  /* TallyOpt */

         case Op_Pnull:         /* push null descriptor */
#if !e_ocall
            PnullForms()
#endif                                  /* !e_ocall */
            PushNull;
            break;

         case Op_Pop:           /* pop descriptor */
            rsp -= 2;
            break;

         case Op_Push1:         /* push integer 1 */
            PushVal(D_Integer);
            PushVal(1);
            break;

         case Op_Pushn1:        /* push integer -1 */
            PushVal(D_Integer);
            PushVal(-1);
            break;

         case Op_Sdup:          /* duplicate descriptor */
            rsp += 2;
            rsp[-1] = rsp[-3];
            rsp[0] = rsp[-2];
            break;

                                        /* --- calling Icon from C --- */
#ifdef PosixFns
         case Op_Copyd:         /* Copy a descriptor from off efp */
            opnd = GetWord;
            rsp += 2;
            opnd *= 2;
            rsp[-1] = *((word *)efp + opnd);
            rsp[0] = *((word *)efp + opnd + 1);
            break;

         case Op_Trapret:
            ilevel--;
            ExInterp_sp;
            return A_Trapret;

         case Op_Trapfail:
            ilevel--;
            ExInterp_sp;
            return A_Trapfail;
#endif                                  /* PosixFns */

                                        /* ---Co-expressions--- */

         case Op_Create:        /* create */

#ifdef CoExpr
            PushNull;
            Setup_Arg(0);
            opnd = GetWord;
            opnd += (word)ripc.opnd;
            IPC_MEM = ripc;             /* PROTO */

            signal = Ocreate((word *)opnd, rargp);

            goto C_rtn_term;
#else                                   /* CoExpr */
            ExInterp_sp;
            err_msg(401, NULL);
            goto efail;
#endif                                  /* CoExpr */

         case Op_Coact: {       /* @e */


#ifndef CoExpr
            ExInterp_sp;
            err_msg(401, NULL);
            goto efail;
#else                                        /* CoExpr */
            struct b_coexpr *ncp;
            dptr dp;

            ExInterp_sp;
            dp = (dptr)(sp - 1);
            xargp = dp - 2;

            Deref(*dp);

#ifdef Concurrent
            if (is:null(*dp)){
               signal = activate((dptr)(sp - 3), NULL, (dptr)(sp - 3));
               SYNC_CURTSTATE_CE();
               }
            else
#endif                                  /* Concurrent */
            if (is:coexpr(*dp)) {
               ncp = BlkD(*dp, Coexpr);
               signal = activate((dptr)(sp - 3), ncp, (dptr)(sp - 3));
               SYNC_CURTSTATE_CE();
               }
            else{
               err_msg(118, dp);
               goto efail;
               }

            EntInterp_sp;

            if (signal == A_Resume)
               goto efail_noev;
            else
               rsp -= 2;
#endif                                  /* CoExpr */
            continue;                   /* poll */
            }

         case Op_Coret: {       /* return from co-expression */

#ifndef CoExpr
            syserr("co-expression return, but co-expressions not implemented");
#else                                        /* CoExpr */
            struct b_coexpr *ncp;

            ExInterp_sp;
            ncp = popact(BlkD(k_current, Coexpr));

            ++BlkLoc(k_current)->Coexpr.size;
            co_chng(ncp, (dptr)&sp[-1], NULL, A_Coret, 1);
            SYNC_CURTSTATE_CE();
            EntInterp_sp;
#endif                                  /* CoExpr */
            continue;                   /* poll */

            }

         case Op_Cofail: {      /* fail from co-expression */

#ifndef CoExpr
            syserr("co-expression failure, but co-expressions not implemented");
#else                                        /* CoExpr */
            struct b_coexpr *ncp;

            ExInterp_sp;
            ncp = popact(BlkD(k_current, Coexpr));

            /*
             *  if this is a main co-expression failing to its parent
             *  (monitoring) program, generate an E_Exit event.
             */
#ifdef MultiProgram
            if (curpstate->parent == ncp->program) {
               EVVal(0, E_Exit);
               }
#endif                                  /* MultiProgram */

            co_chng(ncp, NULL, NULL, A_Cofail, 1);
            SYNC_CURTSTATE_CE();
            EntInterp_sp;
#endif                                  /* CoExpr */
            continue;                   /* poll */

            }
         case Op_Quit:          /* quit */


            goto interp_quit;


         default:
            bad_opcode(lastop);
         }
         goto dispatch_nopoll;

C_rtn_term:
         EntInterp_sp;

         switch (signal) {

            case A_Resume:
#ifdef MultiProgram
            if (lastev == E_Function) {
               InterpEVValD(&lastdesc, e_ffail);
               lastev = E_Misc;
               }
            else if (lastev == E_Operator) {
               InterpEVValD(&lastdesc, e_ofail);
               lastev = E_Misc;
               }
#endif                                  /* MultiProgram */
               goto efail_noev;

            case A_Unmark_uw:           /* unwind for unmark */
#ifdef MultiProgram
               if (lastev == E_Function) {
                  InterpEVValD(&lastdesc, e_frem);
                  lastev = E_Misc;
                  }
               else if (lastev == E_Operator) {
                  InterpEVValD(&lastdesc, e_orem);
                  lastev = E_Misc;
                  }
#endif                                  /* MultiProgram */
               goto Unmark_uw;
#ifdef MultiProgram
               /* unreachable, but good to silence silence compiler wwarning */
               (void) lastdesc;  /* silence "not used" compiler warning */
#endif                                  /* MultiProgram */

            case A_Lsusp_uw:            /* unwind for lsusp */
#ifdef MultiProgram
               if (lastev == E_Function) {
                  InterpEVValD(&lastdesc, e_frem);
                  lastev = E_Misc;
                  }
               else if (lastev == E_Operator) {
                  InterpEVValD(&lastdesc, e_orem);
                  lastev = E_Misc;
                  }
#endif                                  /* MultiProgram */
               goto Lsusp_uw;

            case A_Eret_uw:             /* unwind for eret */
#ifdef MultiProgram
               if (lastev == E_Function) {
                  InterpEVValD(&lastdesc, e_frem);
                  lastev = E_Misc;
                  }
               else if (lastev == E_Operator) {
                  InterpEVValD(&lastdesc, e_orem);
                  lastev = E_Misc;
                  }
#endif                                  /* MultiProgram */
               goto Eret_uw;

            case A_Pret_uw:             /* unwind for pret */
#ifdef MultiProgram
               if (lastev == E_Function) {
                  InterpEVValD(&lastdesc, e_frem);
                  lastev = E_Misc;
                  }
               else if (lastev == E_Operator) {
                  InterpEVValD(&lastdesc, e_orem);
                  lastev = E_Misc;
                  }
#endif                                  /* MultiProgram */
               goto Pret_uw;

            case A_Pfail_uw:            /* unwind for pfail */
#ifdef MultiProgram
               if (lastev == E_Function) {
                  InterpEVValD(&lastdesc, e_frem);
                  lastev = E_Misc;
                  }
               else if (lastev == E_Operator) {
                  InterpEVValD(&lastdesc, e_orem);
                  lastev = E_Misc;
                  }
#endif                                  /* MultiProgram */
               goto Pfail_uw;
            }

         rsp = (word *)rargp + 1;       /* set rsp to result */

#ifdef MultiProgram
return_term:
#if e_fret || e_oret
         if (lastev == E_Function) {
#if e_fret
            value_tmp = *(dptr)(rsp - 1);       /* argument */
            Deref0(value_tmp);
            InterpEVValD(&value_tmp, e_fret);
#endif                                  /* E_Fret */
            lastev = E_Misc;
            }
         else if (lastev == E_Operator) {
#if e_oret
            value_tmp = *(dptr)(rsp - 1);       /* argument */
            Deref0(value_tmp);
            InterpEVValD(&value_tmp, e_oret);
#endif                                  /* E_Oret */
            lastev = E_Misc;

            value_tmp = nulldesc;
            }
#endif                                  /* e_fret || e_oret */
#endif                                  /* MultiProgram */

         continue;
         }

interp_quit:
   --ilevel;
   if (ilevel != 0)
      syserr("interp: termination with inactive generators.");

   /*NOTREACHED*/
   return 0;    /* avoid gcc warning */
   }
#enddef

#ifdef MultiProgram
#if defined(Concurrent) && !defined(HAVE_TLS)
/*
 * The interpreter has the thread's state at hand, and looks at the program
 * before each instruction.
 */
#undef curpstate
#define curpstate  (curtstate->pstate)
#define ProgramInTstate
#endif                                  /* Concurrent && !HAVE_TLS */
/*
 * When all event codes are zero, interp_macro sets the value of the
 * variable lastdesc but never uses it (because the invocations of
 * RealEVValD, which do use the variable, are elided by the preprocessor).
 */
#pragma GCC diagnostic push
#pragma GCC diagnostic ignored "-Wunused-but-set-variable"
interp_macro(interp_0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0)
#pragma GCC diagnostic pop
interp_macro(interp_1,E_Intcall,E_Stack,E_Fsusp,E_Osusp,E_Bsusp,E_Ocall,E_Ofail,E_Tick, E_Line,E_Loc,E_Opcode,E_Fcall,E_Prem,E_Erem,E_Intret,E_Psusp,E_Ssusp,E_Pret,E_Efail, E_Sresum,E_Fresum,E_Oresum,E_Eresum,E_Presum,E_Pfail,E_Ffail,E_Frem,E_Orem,E_Fret, E_Oret,E_Literal,E_Operand,E_Syntax,E_Cstack)
#ifdef ProgramInTstate
#undef curpstate
#define curpstate  CURPSTATE_LOOKUP
#endif                                  /* ProgramInTstate */
#else                                   /* MultiProgram */
#pragma GCC diagnostic push
#pragma GCC diagnostic ignored "-Wunused-but-set-variable"
interp_macro(interp,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0)
#pragma GCC diagnostic pop
#endif                                  /* MultiProgram */


#ifdef StackPic
/*
 * The following code is operating-system dependent [@interp.04].
 *  Diagnostic stack pictures for debugging/monitoring.
 */

#if PORT
Deliberate Syntax Error
#endif                                  /* PORT */

#if MVS || VM || VMS
   /* not included */
#endif                                  /* MVS || ... */

#if DEBUG_INTERP
void stkdump(op)
   int op;
   {
   word *stk;
   word *i;
   CURTSTATE_AND_CE();
   stk = (word *)BlkLoc(k_current);
   stk += Wsizeof(struct b_coexpr);
   fprintf(stderr,">  stack:  %.8x\n", (word)stk);
   fprintf(stderr,">  sp:     %.8x\n", (word)sp);
   fprintf(stderr,">  pfp:    %.8x\n", (word)pfp);
   fprintf(stderr,">  efp:    %.8x\n", (word)efp);
   fprintf(stderr,">  gfp:    %.8x\n", (word)gfp);
   fprintf(stderr,">  ipc:    %.8x\n", (word)ipc.op);
   fprintf(stderr,">  argp:   %.8x\n", (word)glbl_argp);
   fprintf(stderr,">  ilevel: %.8x\n", (word)ilevel);
   fprintf(stderr,">  op:     %d\n",    (int)op);
   for (i = stk; i <= (word *)sp; i++)
      fprintf(stderr,"> %.8x\n",(word)*i);
   fprintf(stderr,"> ----------\n");
   fflush(stderr);
   }
#endif                                  /* DEBUG_INTERP */

#if MSDOS
#if MICROSOFT || TURBO
void stkdump(op)
   int op;
   {
   word far *stk;
   word far *i;
   CURTSTATE_AND_CE();
   stk = (word far *)BlkLoc(k_current);
   stk += Wsizeof(struct b_coexpr);
   fprintf(stderr,">  stack:  %08lx\n", (word)stk);
   fprintf(stderr,">  sp:     %08lx\n", (word)sp);
   fprintf(stderr,">  pfp:    %08lx\n", (word)pfp);
   fprintf(stderr,">  efp:    %08lx\n", (word)efp);
   fprintf(stderr,">  gfp:    %08lx\n", (word)gfp);
   fprintf(stderr,">  ipc:    %08lx\n", (word)ipc.op);
   fprintf(stderr,">  argp:   %08lx\n", (word)glbl_argp);
   fprintf(stderr,">  ilevel: %08lx\n", (word)ilevel);
   fprintf(stderr,">  op:     %d\n",    (int)op);
   for (i = stk; i <= (word far *)sp; i++)
      fprintf(stderr,"> %08lx\n",(word)*i);
   fprintf(stderr,"> ----------\n");
   fflush(stderr);
   }
#endif                                  /* MICROSOFT || TURBO ... */
#endif                                  /* MSDOS */

#if UNIX || VMS
void stkdump(op)
   int op;
   {
   word *i;
   CURTSTATE_AND_CE();
   fprintf(stderr,"\001stack: %lx\n",(long)(stack + Wsizeof(struct b_coexpr)));
   fprintf(stderr,"\001pfp: %lx\n",(long)pfp);
   fprintf(stderr,"\001efp: %lx\n",(long)efp);
   fprintf(stderr,"\001gfp: %lx\n",(long)gfp);
   fprintf(stderr,"\001ipc: %lx\n",(long)ipc.op);
   fprintf(stderr,"\001argp: %lx\n",(long)glbl_argp);
   fprintf(stderr,"\001ilevel: %lx\n",(long)ilevel);
   fprintf(stderr,"\001op: \%d\n",(int)op);
   for (i = stack + Wsizeof(struct b_coexpr); i <= sp; i++)
      fprintf(stderr,"\001%lx\n",*i);
   fprintf(stderr,"\001----------\n");
   fflush(stderr);
   }
#endif                                  /* UNIX || VMS */

/*
 * End of operating-system specific code.
 */
#endif                                  /* StackPic */

#if E_Prem || E_Erem
/*
 * vanq_proc - monitor the removal of suspended operations from within
 *   a procedure.
 */
static void vanq_proc(struct ef_marker *efp_v, struct gf_marker *gfp_v)
   {

   if (is:null(curpstate->eventmask))
      return;

   /*
    * Go through all the bounded expression of the procedure.
    */
   while ((efp_v = vanq_bound(efp_v, gfp_v)) != NULL) {
      gfp_v = efp_v->ef_gfp;
      efp_v = efp_v->ef_efp;
      }
   }

/*
 * vanq_bound - monitor the removal of suspended operations from
 *   the current bounded expression and return the expression frame
 *   pointer for the bounded expression.
 */
static struct ef_marker *vanq_bound(struct ef_marker *efp_v, struct gf_marker *gfp_v)
   {

   if (is:null(curpstate->eventmask))
      return efp_v;

   while (gfp_v != 0) {         /* note removal of suspended operations */
      switch ((int)gfp_v->gf_gentype) {
         case G_Psusp:
            EVValD(gfp_v->gf_argp, E_Prem);
            break;
         /* G_Fsusp and G_Osusp handled in-line during unwinding */
         case G_Esusp:
            EVVal((word)0, E_Erem);
            break;
         }

      if (((int)gfp_v->gf_gentype) == G_Psusp) {
         vanq_proc(gfp_v->gf_efp, gfp_v->gf_gfp);
         efp_v = gfp_v->gf_pfp->pf_efp;           /* efp before the call */
         gfp_v = gfp_v->gf_pfp->pf_gfp;           /* gfp before the call */
         }
      else {
         efp_v = gfp_v->gf_efp;
         gfp_v = gfp_v->gf_gfp;
         }
      }

   return efp_v;
   }
#endif                                  /* E_Prem || E_Erem */

#ifdef MultiProgram
/*
 * activate some other co-expression from an arbitrary point in
 * the interpreter.
 */
int mt_activate(dptr tvalp, dptr rslt, register struct b_coexpr *ncp)
{
   register struct b_coexpr *ccp;
   int first, rv;
   dptr savedtvalloc = NULL;
   CURTSTATE();

   ccp = BlkD(k_current, Coexpr);

   /*
    * Set activator in new co-expression.
    */
   if (ncp->es_actstk == NULL) {
      Protect(ncp->es_actstk = alcactiv(), { err_msg(0, NULL); exit(1); });
      /*
       * If no one ever explicitly activates this co-expression, fail to
       * the implicit activator.
       */
      ncp->es_actstk->arec[0].activator = ccp;
      first = 0;
      }
   else
      first = 1;

   if (ccp->tvalloc) {
     if (InRange(blkbase,ccp->tvalloc,blkfree)) {
       fprintf(stderr,
               "Multiprogram garbage collection disaster in mt_activate()!\n");
       fflush(stderr);
       exit(1);
     }
     savedtvalloc = ccp->tvalloc;
   }

   ccp->program->Kywd_time_out = millisec();

   rv = co_chng(ncp, tvalp, rslt, A_MTEvent, first);

   ccp->program->Kywd_time_elsewhere +=
      millisec() - ccp->program->Kywd_time_out;

   if ((savedtvalloc != NULL) && (savedtvalloc != ccp->tvalloc)) {
#if 0
      fprintf(stderr,"averted co-expression disaster in activate\n");
#endif
      ccp->tvalloc = savedtvalloc;
      }

   /*
    * flush any accumulated ticks
    */
#if HAVE_PROFIL && E_Tick
   if (ticker.l[0] + ticker.l[1] + ticker.l[2] + ticker.l[3] +
       ticker.l[4] + ticker.l[5] + ticker.l[6] + ticker.l[7] != oldtick) {
      word sum /*, nticks */;

      oldtick = ticker.l[0] + ticker.l[1] + ticker.l[2] + ticker.l[3] +
       ticker.l[4] + ticker.l[5] + ticker.l[6] + ticker.l[7];
      sum = ticker.s[0] + ticker.s[1] + ticker.s[2] + ticker.s[3] +
         ticker.s[4] + ticker.s[5] + ticker.s[6] + ticker.s[7] +
            ticker.s[8] + ticker.s[9] + ticker.s[10] + ticker.s[11] +
               ticker.s[12] + ticker.s[13] + ticker.s[14] + ticker.s[15];
      /* nticks = sum - oldsum; */
      oldsum = sum;
      }
#endif                                  /* HAVE_PROFIL && E_Tick */

   return rv;
}


/*
 * activate the "&parent" co-expression from anywhere, if there is one
 */
void actparent(int event)
   {
   struct progstate *parent = curpstate->parent;

   curpstate->eventcount.vword.integr++;
   MakeStr((char *)&allchars[FromAscii(event)&0xFF], 1, &parent->eventcode);
   mt_activate(&(parent->eventcode), NULL,
               (struct b_coexpr *)curpstate->parent->Mainhead);
   }
#endif                                  /* MultiProgram */
#endif                                  /* !COMPILER */
