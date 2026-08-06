/*
 * errmsg.r -- err_msg, irunerr, drunerr
 */

extern struct errtab errtab[];          /* error numbers and messages */

char *logopt;                            /* Log option destination */
int err_tracing = 0;                     /* flag: printing a traceback */

/*
 * Built-in assert (preproce.icn) raises runerr(219, payload) where payload
 * is a marker byte, the condition text, and optionally RS and the
 * label.  A 219 without a marker (a plain runerr(219, x) in user code) is
 * reported like any other run-time error.
 */
#define AssertMarker    28            /* FS: leading byte => assert */
#define AssertRunerrSep 30            /* RS: delimiter after expr */
#define AssertPrefix    "assertion failed: "

/*
 * Succeeds if v is the payload of a built-in assert.
 */
static int is_assert_payload(dptr v)
{
   unsigned char c;
   if (!is:string(*v) || StrLen(*v) == 0)
      return 0;
   c = (unsigned char)StrLoc(*v)[0];
   return c == AssertMarker;
}

/*
 * Write "assertion failed: <expr>[, <label>]" for an assert payload to f.
 * Used on the fatal path, where other threads may be stopped, so it must
 * not allocate.
 */
static void assert_put_text(FILE *f, dptr v)
{
   char *s = StrLoc(*v) + 1;
   word len = StrLen(*v) - 1, j;

   fputs(AssertPrefix, f);
   for (j = 0; j < len; j++) {
      if ((unsigned char)s[j] == AssertRunerrSep)
         fputs(", ", f);
      else
         putc(s[j], f);
      }
}

/*
 * When an assert failure is converted to expression failure (&error),
 * set &errortext to "assertion failed: <expr>[, <label>]" and &errorvalue
 * to the "<expr>[, <label>]" part of it.  Returns 0 if allocation fails,
 * leaving both as they were.
 */
static int assert_set_keywords(void)
{
   char *s, *p, *newtxt;
   word len, j, nsep, outlen, plen = sizeof(AssertPrefix) - 1;

   CURTSTATE();

   if (!is:string(k_errorvalue) || StrLen(k_errorvalue) == 0)
      return 0;
   len = StrLen(k_errorvalue) - 1;
   /*
    * Count separators before allocating. Each one grows by a byte when it
    * becomes ", ", and the whole payload is kept: a fixed buffer used to
    * drop the tail of a long label.
    */
   nsep = 0;
   s = StrLoc(k_errorvalue) + 1;
   for (j = 0; j < len; j++)
      if ((unsigned char)s[j] == AssertRunerrSep)
         nsep++;
   if (nsep > len || len > (MaxStrLen - plen) / 2)
      return 0;
   outlen = plen + len + nsep;
   newtxt = alcstr(NULL, outlen);
   if (newtxt == NULL)
      return 0;
   /* alcstr may have collected, so take the payload pointer again. */
   s = StrLoc(k_errorvalue) + 1;
   p = newtxt;
   memcpy(p, AssertPrefix, plen);
   p += plen;
   for (j = 0; j < len; j++) {
      if ((unsigned char)s[j] == AssertRunerrSep) {
         *p++ = ',';
         *p++ = ' ';
         }
      else
         *p++ = s[j];
      }
   StrLoc(k_errortext) = newtxt;
   StrLen(k_errortext) = outlen;
   StrLoc(k_errorvalue) = newtxt + plen;
   StrLen(k_errorvalue) = outlen - plen;
   return 1;
}

/*
 * set &errornumber and &errortext to a given (run-time error) number
 */
void set_errortext(int i)
{
   register struct errtab *p;
   CURTSTATE();
   k_errornumber = i;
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

   if (errval != NULL) {
     int buflen = strlen(errval);
     if ((StrLoc(k_errorvalue) = alcstr(NULL, buflen)) != NULL) {
       strcpy(StrLoc(k_errorvalue), errval);
       have_errval = 1;
       StrLen(k_errorvalue) = buflen;
     }
   }

   MakeStr("", 0, &k_errortext);
   for (p = errtab; p->err_no > 0; p++)
      if (p->err_no == i) {
         MakeStr(p->errmsg,strlen(p->errmsg),&k_errortext);
         break;
         }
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
   k_errornumber = i;
   snprintf(buf, 511, "%s", gai_strerror(i));
   buf[511] = 0;
   buflen = strlen(buf);
   if ((StrLoc(k_errortext) = alcstr(buf, buflen)) != NULL) {
     StrLen(k_errortext) = buflen;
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
   if (sess != NULL)
      buf = (char *) ssh_get_error(sess);
   if (buf == NULL || *buf == '\0') {
      set_errortext(err);
      return;
   }
   buflen = strlen(buf);
   if ((StrLoc(k_errortext) = alcstr(buf, buflen)) != NULL)
      StrLen(k_errortext) = buflen;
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
   if ((StrLoc(k_errortext) = alc_strerror(ern)) != NULL) {
      StrLen(k_errortext) = strlen(StrLoc(k_errortext));
      }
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
   if ((StrLoc(k_errortext) = alcstr(NULL, slen)) != NULL) {
      strcpy(StrLoc(k_errortext), s);
      StrLen(k_errortext) = slen;
      }
}
#endif                                  /* HAVE_LIBZ */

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
   FILE *logfptr = NULL;
   int assert_fmt = 0;

#ifdef Messaging
   int saveerrno = errno;
#endif                                  /* Messaging */
   CURTSTATE_AND_CE();

   if (rt_status == RTSTATUS_NORMAL)
      rt_status = RTSTATUS_RUNERROR;

#ifdef Concurrent
   /*
    * Force all of the threads to stop before proceeding with the runtime
    * error, unless it is converted to failure: nothing resumes them then.
    */
#if !ConcurrentCOMPILER
   if (is:null(curpstate->eventmask))
#endif                                  /* ConcurrentCOMPILER */
      if (IntVal(kywd_err) == 0 || !err_conv)
         SUSPEND_THREADS();
#endif                                  /* Concurrent */

   if (logopt != NULL)
      logfptr = fopen(logopt, "a");
   else if (((lfile = getenv("ULOG")) != NULL) && (lfile[0] != '\0')) {
      logfptr = fopen(lfile, "a");
      }
   if (n == 0) {
      k_errornumber = t_errornumber;
      k_errorvalue = t_errorvalue;
      have_errval = t_have_val;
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

   MakeStr("", 0, &k_errortext);
   for (p = errtab; p->err_no > 0; p++)
      if (p->err_no == k_errornumber) {
         MakeStr(p->errmsg,strlen(p->errmsg),&k_errortext);
         break;
         }

   if (k_errornumber == 219 && have_errval && is_assert_payload(&k_errorvalue))
      assert_fmt = 1;

   EVVal((word)k_errornumber,E_Error);

   if (pfp != NULL) {
      if (IntVal(kywd_err) == 0 || !err_conv) {
         /* Assertion failures: "[file:line] assertion failed: ...", no banner. */
         if (assert_fmt) {
#if COMPILER
            if (line_info)
               fprintf(stderr, "[%s:%d] ", file_name, line_num);
#else                                   /* COMPILER */
            fprintf(stderr, "[%s:%ld] ", findfile(ipc.opnd),
               (long)findline(ipc.opnd));
#endif                                  /* COMPILER */
            assert_put_text(stderr, &k_errorvalue);
            putc('\n', stderr);
            }
         else {
            fprintf(stderr, "\nRun-time error %d\n", k_errornumber);
#if COMPILER
            if (line_info)
               fprintf(stderr, "File %s; Line %d\n", file_name, line_num);
#else                                   /* COMPILER */
            fprintf(stderr, "File %s; Line %ld\n", findfile(ipc.opnd),
               (long)findline(ipc.opnd));
#endif                                  /* COMPILER */
            }
         }
      else {
         if (assert_fmt)
            (void)assert_set_keywords();
         IntVal(kywd_err)--;
         if (logfptr != NULL)
            fclose(logfptr);
         return;
         }
      }
   else
      fprintf(stderr, "\nRun-time error %d in startup code\n", n);
   if (!assert_fmt) {
      fprintf(stderr, "%.*s\n", (int)StrLen(k_errortext), StrLoc(k_errortext));
      if (have_errval) {
         fprintf(stderr, "offending value: ");
         outimage(stderr, &k_errorvalue, 0);
         putc('\n', stderr);
         }
      }

#ifdef Messaging
   if (saveerrno != 0 && k_errornumber >= 1000) {
      fprintf(stderr, "system error (errno %d): \"%s\"\n",
              saveerrno, strerror(saveerrno));
      }
#endif                                  /* Messaging */

   if (!debug_info)
      c_exit(EXIT_FAILURE);

   if (pfp == NULL) {           /* skip if start-up problem */
      if (dodump)
         abort();
      c_exit(EXIT_FAILURE);
      }

   err_tracing = 1;                     /* segvtrap() must not start over */
   fprintf(stderr, "Traceback:\n");

   if (logfptr != NULL) {
      if (assert_fmt) {
#if COMPILER
         if (line_info)
            fprintf(logfptr, "[%s:%d] ", file_name, line_num);
#else                                   /* COMPILER */
         fprintf(logfptr, "[%s:%ld] ", findfile(ipc.opnd),
                 (long)findline(ipc.opnd));
#endif                                  /* COMPILER */
         assert_put_text(logfptr, &k_errorvalue);
         putc('\n', logfptr);
         }
      else {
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
         }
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
