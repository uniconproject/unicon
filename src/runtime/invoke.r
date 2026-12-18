/*
 * invoke.r - contains invoke, apply
 */

#if COMPILER

/*
 * invoke - perform general invocation on a value.
 */
int invoke(int nargs, dptr args, dptr rslt, continuation succ_cont)
   {
   tended struct descrip callee;
   struct b_proc *proc;
   C_integer n;

   /*
    * remove the operation being called from the argument list.
    */
   deref(&args[0], &callee);
   ++args;
   nargs -= 1;

   if (is:proc(callee))
      return (*BlkD(callee, Proc)->ccode.p4iddc)(nargs, args, rslt, succ_cont);
   else if (cnv:C_integer(callee, n)) {
      if (n <= 0)
         n += nargs + 1;
      if (n <= 0 || n > nargs)
         return A_Resume;
      *rslt = args[n - 1];
      return A_Continue;
      }
   else if (cnv:string(callee, callee)) {
      proc = strprc(&callee, (C_integer)nargs);
      if (proc == NULL)
         RunErr(106, &callee);
      return (*(proc)->ccode.p4iddc)(nargs, args, rslt, succ_cont);
      }
   else if (is:coexpr(callee)) {
      /*
       * C(args) activates C, transmitting the list of the arguments.
       */
      tended struct b_list *hp;
      tended struct descrip lst, v;
      int i;

      /*
       * deref() can wait for a shared table's lock, and a collection can
       *  run while it waits, so the slots start as &null and each value
       *  goes through a tended descriptor.
       */
      Protect(hp = alclist(nargs, nargs), RunErr(0, NULL));
      for (i = 0; i < nargs; i++) {
         deref(&args[i], &v);
         Blk(hp->listhead, Lelem)->lslots[i] = v;
         }
      lst.dword = D_List;
      BlkLoc(lst) = (union block *)hp;
      if (activate(&lst, BlkD(callee, Coexpr), rslt) == A_Resume)
         return A_Resume;
      return A_Continue;
      }
   else if (is:record(callee)) { /* possible future support for culling */
      RunErr(106, &callee);
      }
   else {
      RunErr(106, &callee);
      }
   }


/*
 * rec_named_end - succeed if d is a record whose type name ends in sfx.
 */
static int rec_named_end(dptr d, char *sfx)
   {
   struct descrip nm;
   word n = strlen(sfx);

   if (d->dword != D_Record)
      return 0;
   nm = BlkD(*d, Record)->recdesc->Proc.recname;
   return StrLen(nm) > n && strncmp(StrLoc(nm) + StrLen(nm) - n, sfx, n) == 0;
   }

static int do_apply(dptr callee, dptr self, dptr strct, dptr rslt,
                    continuation succ_cont);

/*
 * apply - implement binary bang. Construct an argument list for
 *   invoke() from the callee and the list it is applied to.
 */
int apply(dptr callee, dptr strct, dptr rslt, continuation succ_cont)
   {
   return do_apply(callee, NULL, strct, rslt, succ_cont);
   }

/*
 * apply_self - x.m ! L.  When x is a class instance and x.m is one of
 *  its methods, x is passed as self ahead of the arguments in L, as
 *  the interpreter does.  x.m is then a field of the class's methods
 *  record, or the method's procedure itself; a field of the instance
 *  is not a method.
 */
int apply_self(dptr callee, dptr strct, dptr rslt, dptr self,
               continuation succ_cont)
   {
   struct descrip s;

   deref(self, &s);
   view_self(&s);            /* a view passes the object it is a view of */
   if (rec_named_end(&s, "__state")) {
      if (Var(*callee) && !(callee->dword & F_Typecode) &&
          Offset(*callee) != 0) {
         struct descrip r;

         r.dword = D_Record;
         BlkLoc(r) = (union block *)VarLoc(*callee);
         if (rec_named_end(&r, "__methods"))
            return do_apply(callee, &s, strct, rslt, succ_cont);
         }
      else
         return do_apply(callee, &s, strct, rslt, succ_cont);
      }
   return do_apply(callee, NULL, strct, rslt, succ_cont);
   }

static int do_apply(dptr callee, dptr self, dptr strct, dptr rslt,
                    continuation succ_cont)
   {
   tended struct descrip dstrct;
   struct tend_desc *tnd_args;  /* place to tend arguments to invoke() */
   union block *ep;
   int nargs;
   int nself = (self != NULL);
   word i, j;
   word indx;
   int signal;

   deref(strct, &dstrct);

   switch (Type(dstrct)) {

      case T_List: {
         /*
          * Copy the arguments from the list into an tended array of descriptors.
          */
         nargs = BlkD(dstrct, List)->size + 1 + nself;
         tnd_args = (struct tend_desc *)malloc((msize)(sizeof(struct tend_desc)
            + (nargs - 1) * sizeof(struct descrip)));
         if (tnd_args == NULL)
            RunErr(305, NULL);

         tnd_args->d[0] = *callee;
         indx = 1;
         if (self)
            tnd_args->d[indx++] = *self;
#ifdef Arrays
         ep = BlkD(dstrct, List)->listhead;
         if (BlkD(dstrct, List)->listtail == NULL && ep &&
             (BlkType(ep) == T_Intarray || BlkType(ep) == T_Realarray)) {
            /*
             * An array: make each element's value, which may allocate,
             *  so tend the arguments first.
             */
            word n = BlkD(dstrct, List)->size;
            for (i = indx; i < nargs; i++)
               tnd_args->d[i] = nulldesc;
            tnd_args->num = nargs;
            tnd_args->previous = tend;
            tend = tnd_args;
            for (i = 0; i < n; i++)
               if ((signal = arr_get(BlkD(dstrct, List)->listhead, i,
                                     &tnd_args->d[indx++])) != 0) {
                  tend = tnd_args->previous;
                  free(tnd_args);
                  RunErr(signal, &dstrct);
                  }
            signal = invoke(indx, tnd_args->d, rslt, succ_cont);
            tend = tnd_args->previous;
            free(tnd_args);
            return signal;
            }
#endif                                  /* Arrays */
         for (ep = BlkD(dstrct, List)->listhead;
              BlkType(ep) == T_Lelem;
              ep = Blk(ep,Lelem)->listnext) {
            for (i = 0; i < Blk(ep,Lelem)->nused; i++) {
               j = ep->Lelem.first + i;
               if (j >= ep->Lelem.nslots)
                  j -= ep->Lelem.nslots;
               tnd_args->d[indx++] = ep->Lelem.lslots[j];
               }
            }
         tnd_args->num = nargs;
         tnd_args->previous = tend;
         tend = tnd_args;
         signal = invoke(indx, tnd_args->d, rslt, succ_cont);
         tend = tnd_args->previous;
         free(tnd_args);
         return signal;
         }
      case T_Record: {
         /*
          * Copy the arguments from the record into an tended array
          * of descriptors.
          */
         nargs = BlkLoc(dstrct)->Record.recdesc->Proc.nfields;
         tnd_args = (struct tend_desc *)malloc((msize)(sizeof(struct tend_desc)
            + (nargs + nself) * sizeof(struct descrip)));
         if (tnd_args == NULL)
            RunErr(305, NULL);

         tnd_args->d[0] = *callee;
         indx = 1;
         if (self)
            tnd_args->d[indx++] = *self;
         ep = BlkLoc(dstrct);
         for (i = 0; i < nargs; i++)
            tnd_args->d[indx++] = ep->Record.fields[i];
         tnd_args->num = indx;
         tnd_args->previous = tend;
         tend = tnd_args;
         signal = invoke(indx, tnd_args->d, rslt, succ_cont);
         tend = tnd_args->previous;
         free(tnd_args);
         return signal;
         }
      default: {
         RunErr(126, &dstrct);
         }
      }
   }

#else                                   /* COMPILER */

#if E_Ecall
#include "../h/opdefs.h"                /* for Op_Invoke eventvalue */
#endif                                  /* E_Ecall */


/*
 * is_method_below -- succeed if the descriptor below the object being
 *  invoked at argp[0] is a method Ofield() planted for o.m(args).
 *  The mark is cleared before the method is called.  An ordinary
 *  procedure, even one whose first parameter is named self, has no mark.
 */
static int is_method_below(dptr argp)
{
   if ((argp[-1].dword & ~F_Method) != D_Proc)
      return 0;
   if (!(argp[-1].dword & F_Method))
      return 0;
   argp[-1].dword &= ~F_Method;
   return 1;
}

/*
 * args_to_list -- replace the lelems arguments from llargp[0] on with a
 *  list of them in llargp[0], keeping llargp[-1], which Ollist() writes
 *  its result over.  A function of its own so that invoke() needs no
 *  tended local: one would cost a tend frame on every call.
 */
static void args_to_list(int lelems, dptr llargp)
{
   tended struct descrip arg_sv;

   arg_sv = llargp[-1];
   Ollist(lelems, &llargp[-1]);
   llargp[0] = llargp[-1];
   llargp[-1] = arg_sv;
}

/*
 * invoke -- Perform setup for invocation.  With threads, the interpreter
 *  passes in its thread state rather than invoke() looking it up.
 */
#ifdef Concurrent
int invoke(int nargs, dptr *cargp, int *n, struct threadstate *curtstate)
#else                                   /* Concurrent */
int invoke(int nargs, dptr *cargp, int *n)
#endif                                  /* Concurrent */
{
   register struct pf_marker *newpfp;
   register dptr newargp;
   register word *newsp;
   register word i;
   struct b_proc *proc;
   int nparam;
#ifdef Concurrent
   CURTSTATE_CE();
#endif                                  /* Concurrent */

   newsp = sp;
   /*
    * Point newargp at Arg0 and dereference it.
    */
   newargp = (dptr )(sp - 1) - nargs;

   xnargs = nargs;
   xargp = newargp;

   Deref(newargp[0]);

   /*
    * See what course the invocation is to take.
    */
   if (newargp->dword != D_Proc) {
      C_integer tmp;
      /*
       * Arg0 is not a procedure.
       */

      if (cnv:C_integer(newargp[0], tmp)) {
         MakeInt(tmp,&newargp[0]);

         /*
          * Arg0 is an integer, select result.
          */
         i = cvpos(IntVal(newargp[0]), (word)nargs);
         if (i == CvtFail || i > nargs)
            return I_Fail;

         newargp[0] = newargp[i];

         sp = (word *)newargp + 1;
         return I_Continue;
         }
      else if (newargp->dword == D_Coexpr) {
         /*
          * Arg0 is a co-expression, start by dereferencing the
          *   parameters.
          */
         int result;
         int lelems;
         dptr llargp;

         for (i = 1; i <= nargs; i++)
            Deref(newargp[i]);

         /*
          * Convert argument list to a List
          */
         lelems = nargs;
         llargp = &newargp[1];
         args_to_list(lelems, llargp);

         /*
          * Activate the coexpression.
          */
         result = activate(&llargp[0], BlkD(newargp[0], Coexpr), &llargp[-1]);
         sp = (word *)newargp+1;
         if (result == A_Resume) return I_Fail;
         return I_Continue;
         }
      else {
         struct b_proc *tmp;
         /*
          * See if Arg0 can be converted to a string that names a procedure
          *  or operator.  If not, generate run-time error 106.
          */
         if (!cnv:tmp_string(newargp[0],newargp[0]) ||
             ((tmp = strprc(newargp, (C_integer)nargs)) == NULL)) {

            if(is:record(newargp[0])) {
               struct b_record *rp = BlkD(newargp[0], Record);
               union block *bp = rp->recdesc;
               if ((Blk(bp,Proc)->ndynam == -3) ||
                   (!strcmp(StrLoc(Blk(bp,Proc)->lnames[0]), "__s")) ||
                   (!strcmp(StrLoc(Blk(bp,Proc)->lnames[0]), "__m")) ||
                   (!strcmp(StrLoc(Blk(bp,Proc)->lnames[
                                    Blk(bp,Proc)->nfields-1]), "__m"))) {
                  /*
                   * It's an object.  For a method call o.m(args), Ofield()
                   * leaves the method below the object it inserted as the
                   * method's self argument, so invoke the method instead.
                   * Anything else (an object value called directly) is an
                   * error; the slot below is then unrelated to the call.
                   */
                  if (is_method_below(newargp))
#ifdef Concurrent
                     return invoke(nargs+1, cargp, n, curtstate);
#else                                   /* Concurrent */
                     return invoke(nargs+1, cargp, n);
#endif                                  /* Concurrent */
                  }
               }

            err_msg(106, newargp);
            return I_Fail;
            }
         BlkLoc(newargp[0]) = (union block *)tmp;
         newargp[0].dword = D_Proc;
         }
      }

   /*
    * newargp[0] is now a descriptor suitable for invocation.  Dereference
    *  the supplied arguments.
    */

   proc = BlkD(newargp[0], Proc);
   if (proc->nstatic >= 0)      /* if negative, don't reference arguments */
      for (i = 1; i <= nargs; i++)
         Deref(newargp[i]);

   /*
    * Adjust the argument list to conform to what the routine being invoked
    *  expects (proc->nparam).  If nparam is less than 0, the number of
    *  arguments is variable. For functions (ndynam = -1) with a
    *  variable number of arguments, nothing need be done.  For Icon procedures
    *  with a variable number of arguments, arguments beyond abs(nparam) are
    *  put in a list which becomes the last argument.  For fix argument
    *  routines, if too many arguments were supplied, adjusting the stack
    *  pointer is all that is necessary. If too few arguments were supplied,
    *  null descriptors are pushed for each missing argument.
    */

   proc = BlkD(newargp[0], Proc);
   nparam = (int)proc->nparam;
   if (nparam >= 0) {
      if (nargs > nparam)
         newsp -= (nargs - nparam) * 2;
      else if (nargs < nparam) {
         i = nparam - nargs;
         /*
          * Each missing argument is one descriptor.  Check before the
          * writes: the frame check below runs only after this loop.
          */
         if (EvalStackOverflow(newsp, (word)i * sizeof(struct descrip)))
            fatalerr(301, NULL);
         while (i--) {
            *++newsp = D_Null;
            *++newsp = 0;
            }
         }
      nargs = nparam;
      xnargs = nargs;
      }
   else {
      if (proc->ndynam >= 0) { /* this is a procedure */
         int lelems, absnparam = abs(nparam);
         dptr llargp;

         if (nargs < absnparam - 1) {
            i = absnparam - 1 - nargs;
            if (EvalStackOverflow(newsp, (word)i * sizeof(struct descrip)))
               fatalerr(301, NULL);
            while (i--) {
               *++newsp = D_Null;
               *++newsp = 0;
               }
            nargs = absnparam - 1;
            }

         lelems = nargs - (absnparam - 1);
         llargp = &newargp[absnparam];
         args_to_list(lelems, llargp);
         /*
          *  Reload proc pointer in case Ollist triggered a garbage collection.
          */
         proc = BlkD(newargp[0], Proc);
         newsp = (word *)llargp + 1;
         nargs = absnparam;
         }
      }

   if (proc->ndynam < 0) {
      /*
       * A function is being invoked, so nothing else here needs to be done.
       */

      if (nargs < abs(nparam) - 1) {
         i = abs(nparam) - 1 - nargs;
         if (EvalStackOverflow(newsp, (word)i * sizeof(struct descrip)))
            fatalerr(301, NULL);
         while (i--) {
            *++newsp = D_Null;
            *++newsp = 0;
            }
         nargs = abs(nparam) - 1;
         }

      *n = nargs;
      *cargp = newargp;
      sp = newsp;

      EVVal((word)Op_Invoke,E_Ecall);

      if ((nparam < 0) || (proc->ndynam == -2) || (proc->ndynam == -3))
         return I_Vararg;
      else
         return I_Builtin;
      }

   /*
    * Catch interpreter stack overflow before building the procedure frame
    * and pushing the dynamic locals.  This does not detect C stack overflow.
    */
   if (EvalStackOverflow(newsp, Vwsizeof(struct pf_marker) * sizeof(word) +
                         proc->ndynam * sizeof(struct descrip)))
      fatalerr(301, NULL);

   /*
    * Build the procedure frame.
    */
   newpfp = (struct pf_marker *)(newsp + 1);
   newpfp->pf_nargs = nargs;
   newpfp->pf_argp = glbl_argp;
   newpfp->pf_pfp = pfp;
   newpfp->pf_ilevel = ilevel;
   newpfp->pf_scan = NULL;
#ifdef PatternType
   newpfp->pattern_cache = NULL;
#endif                                  /* PatternType */

   newpfp->pf_ipc = ipc;
   newpfp->pf_gfp = gfp;
   newpfp->pf_efp = efp;

   glbl_argp = newargp;
   pfp = newpfp;
   newsp += Vwsizeof(*pfp);

   /*
    * If tracing is on, use ctrace to generate a message.
    */
   if (k_trace) {
      k_trace--;
      ctrace(&(proc->pname), nargs, &newargp[1]);
      }

   /*
    * Point ipc at the icode entry point of the procedure being invoked.
    */
   ipc.opnd = (word *)proc->entryp.icode;

   efp = 0;
   gfp = 0;

   /*
    * Push a null descriptor on the stack for each dynamic local.
    */
   for (i = proc->ndynam; i > 0; i--) {
      *++newsp = D_Null;
      *++newsp = 0;
      }
   sp = newsp;
   k_level++;

   EVValD(newargp, E_Pcall);

   return I_Continue;
}

#endif                                  /* COMPILER */
