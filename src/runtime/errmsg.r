/*
 * errmsg.r -- err_msg, irunerr, drunerr
 */

extern struct errtab errtab[];          /* error numbers and messages */

char *logopt;                            /* Log option destination */
int err_tracing = 0;                     /* flag: printing a traceback */

/*
 * set &errornumber and &errortext to a given (run-time error) number
 */
void set_errortext(int i)
{
   register struct errtab *p;
   CURTSTATE();
   k_errornumber = i;
   IntVal(amperErrno) = 0;          /* keep &errno in step */
   MakeStr("", 0, &k_errortext);
   for (p = errtab; p->err_no > 0; p++)
      if (p->err_no == i) {
         MakeStr(p->errmsg,strlen(p->errmsg),&k_errortext);
         break;
         }
}


/*
 * set &errornumber and &errortext to a given (run-time error) number
 */
void set_errortext_with_val(int i, char* errval)
{
   register struct errtab *p;
   CURTSTATE();
   k_errornumber = i;
   IntVal(amperErrno) = 0;          /* keep &errno in step */

   if (errval != NULL) {
     int buflen = strlen(errval);
     if ((StrLoc(k_errorvalue) = alcstr(NULL, buflen)) != NULL) {
       strcpy(StrLoc(k_errorvalue), errval);
       have_errval = 1;
       SetStrLen(k_errorvalue, buflen);
     }
   }

   MakeStr("", 0, &k_errortext);
   for (p = errtab; p->err_no > 0; p++)
      if (p->err_no == i) {
         MakeStr(p->errmsg,strlen(p->errmsg),&k_errortext);
         break;
         }
}

/*
 * set &errornumber to i and &errortext to its message, a colon and
 * detail (for instance the reply a server gave).  Trailing line ends
 * and blanks in detail are dropped; a missing or empty detail gives
 * the plain message.
 */
void set_errortext_detail(int i, char *detail)
{
   register struct errtab *p;
   char buf[512];
   int n;
   CURTSTATE();

   set_errortext(i);
   if (detail == NULL)
      return;
   while (*detail == ' ' || *detail == '\t')
      detail++;
   if (*detail == '\0' || *detail == '\r' || *detail == '\n')
      return;
   for (p = errtab; p->err_no > 0; p++)
      if (p->err_no == i)
         break;
   n = snprintf(buf, sizeof(buf), "%s: %s",
                p->err_no > 0 ? p->errmsg : "error", detail);
   if (n < 0)
      return;
   if (n >= (int)sizeof(buf))
      n = sizeof(buf) - 1;
   while (n > 0 && strchr(" \t\r\n", buf[n-1]) != NULL)
      n--;
   if ((StrLoc(k_errortext) = alcstr(buf, n)) != NULL)
      SetStrLen(k_errortext, n);
   else
      set_errortext(i);
}

/*
 * set &errornumber to i, &errno to ern and &errortext to i's message, a
 * colon and the system's text for ern; ern 0 gives the plain message.
 */
void set_errortext_errno(int i, int ern)
{
   char buf[256];
   int n;
   CURTSTATE();

   if (ern == 0) {
      set_errortext(i);
      return;
      }
   set_syserrortext(ern);
   n = StrLen(k_errortext);
   if (n >= (int)sizeof(buf))
      n = sizeof(buf) - 1;
   memcpy(buf, StrLoc(k_errortext), n);
   buf[n] = '\0';
   set_errortext_detail(i, buf);
   IntVal(amperErrno) = ern;
}

#ifdef HAVE_GETADDRINFO
/*
 * set &errornumber and &errortext based on error values from getaddrinfo() and getnameinfo().
 */
void set_gaierrortext(int i)
{
   int buflen;
   char buf[512];
   CURTSTATE();
#ifdef Messaging
   Mwait_end();                         /* libtp calls this too */
#endif                                  /* Messaging */
   k_errornumber = i;
   IntVal(amperErrno) = 0;
   snprintf(buf, 511, "%s", gai_strerror(i));
   buf[511] = 0;
   buflen = strlen(buf);
   if ((StrLoc(k_errortext) = alcstr(buf, buflen)) != NULL) {
     SetStrLen(k_errortext, buflen);
   }
}
#endif                          /* HAVE_GETADDRINFO */

#if HAVE_LIBSSH
/*
 * set &errornumber and &errortext from a libssh session error.
 * err is one of the 132x SSH error codes from the errtab above,
 * used as &errornumber and as the fallback message when the
 * session has no error string of its own.
 */
void set_ssh_errortext(ssh_session sess, int err)
{
   int buflen;
   char *buf = NULL;
   CURTSTATE();

   k_errornumber = err;
   IntVal(amperErrno) = 0;
   if (sess != NULL)
      buf = (char *) ssh_get_error(sess);
   if (buf == NULL || *buf == '\0') {
      set_errortext(err);
      return;
   }
   buflen = strlen(buf);
   if ((StrLoc(k_errortext) = alcstr(buf, buflen)) != NULL)
      SetStrLen(k_errortext, buflen);
}
#endif                          /* HAVE_LIBSSH */

/*
 * set &errno and &errortext based on a system call failure that set errno.
 * TODO: avoid allocations in most cases.
 */
void set_syserrortext(int ern)
{
   CURTSTATE();
   IntVal(amperErrno) = ern;
   if (ern != 0) {                  /* a system error replaces a run-time error */
      k_errornumber = 0;
      have_errval = 0;
      }
   if ((StrLoc(k_errortext) = alc_strerror(ern)) != NULL)
      SetStrLen(k_errortext, strlen(StrLoc(k_errortext)));
   else
      k_errortext = emptystr;           /* no room for the message */
}

#if HAVE_LIBZ
/*
 * set &errno and &errortext based on a libz error.
 */
void set_gzerrortext(gzFile f)
{
   int ern, slen;
   const char *s = gzerror(f, &ern);
   CURTSTATE();
   slen = strlen(s);
   IntVal(amperErrno) = 214;
   k_errornumber = 0;
   have_errval = 0;
   if ((StrLoc(k_errortext) = alcstr(NULL, slen)) != NULL) {
      strcpy(StrLoc(k_errortext), s);
      SetStrLen(k_errortext, slen);
      }
}

/*
 * As set_gzerrortext(), if f is at an end where its data was cut off,
 * which cutoff says when an earlier read saw it.
 */
void set_gzeoferrortext(gzFile f, word cutoff)
{
   int ern;
   if (gzeof(f)) {
      gzerror(f, &ern);
      if (ern < 0)
         set_gzerrortext(f);
      else if (cutoff) {
         CURTSTATE();
         IntVal(amperErrno) = 214;
         k_errornumber = 0;
         have_errval = 0;
         StrLoc(k_errortext) = "unexpected end of file";
         SetStrLen(k_errortext, strlen(StrLoc(k_errortext)));
         }
      }
}

/*
 * gz_getline() - read a line of the compressed file *fdp into *d, without
 * its newline.  Returns 1, or 0 at the end of the file or for an error,
 * with &errortext set if there is one, or -1 if there is no room for the
 * line.  The file is locked for the whole line, so that threads that read
 * it get whole lines.
 */
int gz_getline(dptr fdp, dptr d)
{
   gzFile f = (gzFile)BlkD(*fdp, File)->fd.fp;
   char local[MaxReadStr], *buf = local, *p;
   long n = 0, size = sizeof(local), start, end;
   int rc = 1;
#ifdef Concurrent
   word mtx = BlkD(*fdp, File)->mutexid;

   MUTEX_LOCKID_CONTROLLED(mtx);
#endif                                  /* Concurrent */
   DEC_NARTHREADS;
   while (!gzeof(f)) {
      start = (long)gztell(f);
      if (gzgets(f, buf + n, (int)(size - n)) == Z_NULL)
         break;
      /*
       * The length is what the position moved by: a line may hold zero
       * bytes, which strlen() would stop at.
       */
      end = (long)gztell(f);
      n += (start >= 0 && end >= start) ? end - start : (long)strlen(buf + n);
      if (n == 0 || buf[n - 1] == '\n' || n < size - 1)
         break;
      if (size > MaxInt / 2 ||
          (p = (buf == local) ? malloc(size * 2) : realloc(buf, size * 2)) == NULL) {
         rc = -1;
         break;
         }
      if (buf == local)
         memcpy(p, buf, n);
      buf = p;
      size *= 2;
      }
   INC_NARTHREADS_CONTROLLED;
   if (n == 0) {
      /*
       * gzeof() is only true once a read has run into the end of the
       * file, so after a file's last newline this is where its end is
       * found.  That is not an error.
       */
      rc = 0;
      if (gzeof(f))
         set_gzeoferrortext(f,
                            LOAD_FLAGS(BlkD(*fdp, File)->status) & Fs_CutOff);
      else
         set_gzerrortext(f);
      }
#ifdef Concurrent
   MUTEX_UNLOCKID(mtx);
#endif                                  /* Concurrent */
   if (rc == 1) {
      if (buf[n - 1] == '\n')
         n--;
      if ((p = alcstr(buf, n)) == NULL)
         rc = -1;
      else
         MakeStr(p, n, d);
      }
   if (buf != local)
      free(buf);
   return rc;
}
#endif                                  /* HAVE_LIBZ */

/*
 * use_error - use up one of the errors that &error still converts, if any.
 *  The threads of a program share the count: each error takes one, and the
 *  last one is taken once.
 */
static int use_error(void)
{
#if defined(Concurrent) && defined(HAVE_ATOMIC_BUILTINS)
   word n = __atomic_load_n(&IntVal(kywd_err), __ATOMIC_RELAXED);

   while (n != 0)
      if (__atomic_compare_exchange_n(&IntVal(kywd_err), &n, n - 1, 0,
                                      __ATOMIC_RELAXED, __ATOMIC_RELAXED))
         return 1;
   return 0;
#else                                   /* Concurrent && HAVE_ATOMIC_BUILTINS */
   if (IntVal(kywd_err) == 0)
      return 0;
   IntVal(kywd_err)--;
   return 1;
#endif                                  /* Concurrent && HAVE_ATOMIC_BUILTINS */
}

#if COMPILER
static void err_report(int n, dptr v, char *opname, int opkind,
                       int nargs, dptr args);

/*
 * err_msg - print run-time error message, performing trace back if required.
 *  This function underlies the rtt runerr() construct.
 */
void err_msg(int n, dptr v)
{
   err_report(n, v, NULL, 0, 0, NULL);
}

/*
 * err_op - err_msg for an error in an operation of the run-time library
 *  that has its arguments in args: the traceback ends with the offending
 *  expression, as the interpreter's does. opname is the operator's symbol
 *  (opkind 'O') or the function's name (opkind 'F').
 */
void err_op(int n, dptr v, char *opname, int opkind, int nargs, dptr args)
{
   err_report(n, v, opname, opkind, nargs, args);
}

static void err_report(int n, dptr v, char *opname, int opkind,
                       int nargs, dptr args)
#else                                   /* COMPILER */
/*
 * err_msg - print run-time error message, performing trace back if required.
 *  This function underlies the rtt runerr() construct.
 */
void err_msg(int n, dptr v)
#endif                                  /* COMPILER */
{
   register struct errtab *p;
   char *lfile = NULL;
   int converts;                        /* &error turns it into failure */
   FILE *logfptr = NULL;
   int valtext = 0;
#ifdef UniconLibrary
   int stopped = 0;                     /* the threads were suspended */
   /*
    * fatalerr() in a library call: the error is not converted, and
    * &error, which other threads may be changing, is not read.
    */
   int noconv = embed_noconv();
#endif                                  /* UniconLibrary */

#ifdef Messaging
   int saveerrno = errno;
#endif                                  /* Messaging */
   CURTSTATE_AND_CE();

   /*
    * A negative error number with a string offending value says that
    * the string also serves as &errortext, in place of the table's
    * message.
    */
   if (n < 0 && v != NULL && Qual(*v)) {
      n = -n;
      valtext = 1;
      }

   if (logopt != NULL)
      logfptr = fopen(logopt, "a");
   else if (((lfile = getenv("ULOG")) != NULL) && (lfile[0] != '\0')) {
      logfptr = fopen(lfile, "a");
      }
   if (n == 0) {
      k_errornumber = t_errornumber;
      k_errorvalue = t_errorvalue;
      have_errval = t_have_val;
      if (t_errornumber < 0 && have_errval && Qual(k_errorvalue)) {
         k_errornumber = -t_errornumber;
         valtext = 1;
         }
      }
   else {
      k_errornumber = n;
      if (v == NULL) {
         k_errorvalue = nulldesc;
         have_errval = 0;
         }
      else {
         k_errorvalue = *v;
         have_errval = 1;
         }
      }
   /* Keep &errno in step; error 1200 refers to it. */
   if (k_errornumber != 1200)
      IntVal(amperErrno) = 0;

   MakeStr("", 0, &k_errortext);
   if (valtext)
      k_errortext = k_errorvalue;
   else for (p = errtab; p->err_no > 0; p++)
      if (p->err_no == k_errornumber) {
         MakeStr(p->errmsg,strlen(p->errmsg),&k_errortext);
         break;
         }

   EVVal((word)k_errornumber,E_Error);

   converts = err_conv &&
#ifdef UniconLibrary
              /*
               * &error converts an error in a host's call of a built-in
               * or an operator, with no procedure frame, too.
               */
              !noconv && (pfp != NULL || embed_in_call()) &&
#else                                   /* UniconLibrary */
              pfp != NULL &&
#endif                                  /* UniconLibrary */
              use_error();

#ifdef Concurrent
   /*
    * Force all of the threads to stop before proceeding with the runtime
    * error, unless it is converted to failure, or goes back to a host
    * that called the library without a report: the program goes on.
    */
#if !ConcurrentCOMPILER
   if (is:null(curpstate->eventmask))
#endif                                  /* ConcurrentCOMPILER */
      if (!converts
#ifdef UniconLibrary
          && !embed_quiet()
#endif                                  /* UniconLibrary */
         ) {
         SUSPEND_THREADS();
#ifdef UniconLibrary
         stopped = 1;
#endif                                  /* UniconLibrary */
         }
#endif                                  /* Concurrent */

   if (converts) {
      if (logfptr != NULL)
         fclose(logfptr);
      return;
      }

#ifndef UniconLibrary
   /*
    * The library returns errors to the caller; no loaded program's
    * parent waits on this, and host threads would race on it.
    */
   if (rt_status == RTSTATUS_NORMAL)
      rt_status = RTSTATUS_RUNERROR;
#endif                                  /* UniconLibrary */

   if (pfp != NULL) {
#ifdef UniconLibrary
      embed_error(logfptr, stopped); /* may return to the host */
#endif                                  /* UniconLibrary */
      fprintf(stderr, "\nRun-time error %d\n", k_errornumber);
#if COMPILER
      if (line_info)
         fprintf(stderr, "File %s; Line %d\n", file_name, line_num);
#else                                   /* COMPILER */
      fprintf(stderr, "File %s; Line %ld\n", findfile(ipc.opnd),
         (long)findline(ipc.opnd));
#endif                                  /* COMPILER */
      }
#ifdef UniconLibrary
   else if (embed_error(logfptr, stopped))  /* a host's call, not startup */
      fprintf(stderr, "\nRun-time error %d\n", k_errornumber);
#endif                                  /* UniconLibrary */
   else
      fprintf(stderr, "\nRun-time error %d in startup code\n", n);
   fprintf(stderr, "%.*s\n", (int)StrLen(k_errortext), StrLoc(k_errortext));

   if (have_errval) {
      fprintf(stderr, "offending value: ");
      outimage(stderr, &k_errorvalue, 0);
      putc('\n', stderr);
      }
#if !COMPILER
   lacks_note(stderr, k_errornumber);
#endif                                  /* !COMPILER */

#ifdef Messaging
   if (saveerrno != 0 && k_errornumber >= 1000) {
      fprintf(stderr, "system error (errno %d): \"%s\"\n",
              saveerrno, strerror(saveerrno));
      }
#endif                                  /* Messaging */

   if (!debug_info) {
      if (logfptr != NULL)
         fclose(logfptr);
      c_exit(EXIT_FAILURE);
      }

   if (pfp == NULL) {           /* skip if start-up problem */
      if (logfptr != NULL)
         fclose(logfptr);
      if (dodump)
         abort();
      c_exit(EXIT_FAILURE);
      }

   err_tracing = 1;                     /* segvtrap() must not start over */
   fprintf(stderr, "Traceback:\n");

   if (logfptr != NULL) {
      fprintf(logfptr, "Run-time error %d\n", k_errornumber);
#if COMPILER
      if (line_info)
         fprintf(logfptr, "File %s; Line %d\n", file_name, line_num);
#else                                   /* COMPILER */
      fprintf(logfptr, "File %s; Line %ld\n", findfile(ipc.opnd),
              (long)findline(ipc.opnd));
#endif                                  /* COMPILER */
      fprintf(logfptr, "%.*s\n", (int)StrLen(k_errortext),
              StrLoc(k_errortext));
      if (have_errval) {
         fprintf(logfptr, "offending value: ");
         outimage(logfptr, &k_errorvalue, 0);
         putc('\n', logfptr);
         }
#if !COMPILER
      lacks_note(logfptr, k_errornumber);
#endif                                  /* !COMPILER */
      fprintf(logfptr, "Traceback:\n");
     }

   tracebk(pfp, glbl_argp, logfptr);
#if COMPILER
   if (opname != NULL) {
      optrace(stderr, opname, opkind, nargs, args);
      if (logfptr != NULL)
         optrace(logfptr, opname, opkind, nargs, args);
      }
#endif                                  /* COMPILER */
   if (logopt != NULL)
     fprintf(stderr, "Complete error traceback written to %s\n\n", logopt);
   else if (lfile != NULL && lfile[0] != '\0' )
     fprintf(stderr, "Complete error traceback written to %s\n\n", lfile);

   fflush(stderr);
   if (logfptr != NULL)
      fclose(logfptr);

   if (dodump)
      abort();

   c_exit(EXIT_FAILURE);
}

/*
 * irunerr - print an error message when the offending value is a C_integer
 *  rather than a descriptor.
 */
void irunerr(int n, C_integer v)
   {
   CURTSTATE();
   t_errornumber = n;
   IntVal(t_errorvalue) = v;
   t_errorvalue.dword = D_Integer;
   t_have_val = 1;
   err_msg(0,NULL);
   }

/*
 * drunerr - print an error message when the offending value is a C double
 *  rather than a descriptor.
 */
void drunerr(int n, double v)
   {
   CURTSTATE();

#ifdef DescriptorDouble
   t_errornumber = n;
   t_errorvalue.vword.realval = v;
   t_errorvalue.dword = D_Real;
   t_have_val = 1;
#else                                   /* DescriptorDouble */
   {
   union block *bp;
   bp = (union block *)alcreal(v);
   if (bp != NULL) {
      t_errornumber = n;
      BlkLoc(t_errorvalue) = bp;
      t_errorvalue.dword = D_Real;
      t_have_val = 1;
      }
   }
#endif                                  /* DescriptorDouble */
   err_msg(0,NULL);
   }
