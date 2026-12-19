/*
 * errmsg.r -- err_msg, irunerr, drunerr
 */

extern struct errtab errtab[];          /* error numbers and messages */

char *logopt;                            /* Log option destination */
int err_tracing = 0;                     /* flag: printing a traceback */

/*
 * Built-in assert (preproce.icn) raises runerr(219, payload, ...) where
 * payload is a marker byte and the condition text; assert_payload() adds
 * the values of a failed comparison after US and the label after RS.  A 219 without a marker (a plain runerr(219, x) in user code) is
 * reported like any other run-time error.  In __test__ mode the marker is
 * GS and the file and line of the assert, ended by US, come before the
 * condition: the failure is recorded and runerr fails.
 */
#define AssertMarker    28            /* FS: leading byte => assert */
#define AssertTestMarker 29           /* GS: leading byte => assert, test */
#define AssertRunerrSep 30            /* RS: delimiter after expr */
#define AssertWhereSep  31            /* US: ends the location in a test,
                                         * and starts the values of a
                                         * failed comparison */
#define AssertPrefix    "assertion failed: "

static FILE *assert_log = NULL;       /* failures recorded in test mode */
static word assert_failures = 0;      /* number of them */
static word assert_logged = 0;        /* number of them in assert_log */
static volatile int assert_closed = 0;/* set once the summary is written */
#if UNIX
static pid_t assert_pid;              /* process that owns assert_log */
#endif                                  /* UNIX */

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
 * Succeeds if v is the payload of a built-in assert in test mode.
 */
static int is_assert_test_payload(dptr v)
{
   if (!is:string(*v) || StrLen(*v) == 0)
      return 0;
   return (unsigned char)StrLoc(*v)[0] == AssertTestMarker;
}

/*
 * Write "assertion failed: <expr>[ (<values>)][, <label>]" for an assert
 * payload to f.  A test payload starts with "[file:line] ".  The values
 * of a failed comparison follow US in the expression part.  Used on the
 * fatal path, where other threads may be stopped, so it must not
 * allocate.
 */
static void assert_put_text(FILE *f, dptr v)
{
   char *s = StrLoc(*v) + 1;
   word len = StrLen(*v) - 1, j = 0;
   int inexpr = 1, invals = 0, inlabel = 0;

   if ((unsigned char)StrLoc(*v)[0] == AssertTestMarker) {
      putc('[', f);
      for (; j < len && (unsigned char)s[j] != AssertWhereSep; j++)
         putc(s[j], f);
      fputs("] ", f);
      j++;
      }
   fputs(AssertPrefix, f);
   for (; j < len; j++) {
      if (inexpr && (unsigned char)s[j] == AssertWhereSep) {
         fputs(" (", f);
         invals = 1;
         }
      else if (!inlabel && (unsigned char)s[j] == AssertRunerrSep) {
         if (invals)
            putc(')', f);
         invals = inexpr = 0;
         inlabel = 1;
         fputs(", ", f);
         }
      else
         putc(s[j], f);
      }
   if (invals)
      putc(')', f);
}

/*
 * The image of d, cut to 80 characters, in *res.  Fails if it cannot
 * allocate.
 */
static int assert_image(dptr d, dptr res)
{
   if (getimage(d, res) == RunError)
      return 0;
   if (StrLen(*res) > 80) {
      char *t = alcstr(NULL, 80);
      if (t == NULL)
         return 0;
      memcpy(t, StrLoc(*res), 77);
      memcpy(t + 77, "...", 3);
      StrLoc(*res) = t;
      StrLen(*res) = 80;
      }
   return 1;
}

/*
 * A built-in assert calls runerr(219, payload[, label[, op, text, v]])
 * (see preproce.icn).  Put in *res the payload with the values of a
 * failed comparison and the label added: "image1 op image2" after US,
 * unless it reads the same as text, and after RS the label, if it
 * converts to a nonempty string.  v is the list of the two operands, or
 * &null if they were not both produced.  The conversions are made here,
 * not in the expansion, so that a local such as string or image in the
 * procedure cannot change them.  If memory runs out, *res is the payload.
 */
void assert_payload(int n, dptr x, dptr res)
{
   tended struct descrip lbl, a, b, ia, ib, vals;
   struct b_list *lp;
   struct b_lelem *ep;
   word len;
   char *p;

   *res = x[0];
   if (n < 2 || !(is_assert_payload(&x[0]) || is_assert_test_payload(&x[0])))
      return;
   lbl = nulldesc;
   if (!is:null(x[1]) && (!cnv_str(&x[1], &lbl) || StrLen(lbl) == 0))
      lbl = nulldesc;
   vals = nulldesc;
   if (n >= 5 && is:string(x[2]) && is:string(x[3]) && is:list(x[4])) {
      lp = BlkD(x[4], List);
      ep = (struct b_lelem *)lp->listhead;
      if (lp->size == 2 && BlkType(lp->listhead) == T_Lelem &&
          ep->nused >= 2 && ep->first + 1 < ep->nslots) {
         a = ep->lslots[ep->first];
         b = ep->lslots[ep->first + 1];
         if (assert_image(&a, &ia) && assert_image(&b, &ib)) {
            len = StrLen(ia) + StrLen(x[2]) + StrLen(ib) + 2;
            if ((p = alcstr(NULL, len)) != NULL) {
               StrLoc(vals) = p;
               StrLen(vals) = len;
               memcpy(p, StrLoc(ia), StrLen(ia));
               p += StrLen(ia);
               *p++ = ' ';
               memcpy(p, StrLoc(x[2]), StrLen(x[2]));
               p += StrLen(x[2]);
               *p++ = ' ';
               memcpy(p, StrLoc(ib), StrLen(ib));
               if (StrLen(vals) == StrLen(x[3]) &&
                   !memcmp(StrLoc(vals), StrLoc(x[3]), StrLen(vals)))
                  vals = nulldesc;
               }
            }
         }
      }
   if (is:null(lbl) && is:null(vals))
      return;
   len = StrLen(x[0]);
   if (!is:null(vals))
      len += StrLen(vals) + 1;
   if (!is:null(lbl))
      len += StrLen(lbl) + 1;
   if ((p = alcstr(NULL, len)) == NULL)
      return;
   StrLoc(*res) = p;
   StrLen(*res) = len;
   memcpy(p, StrLoc(x[0]), StrLen(x[0]));
   p += StrLen(x[0]);
   if (!is:null(vals)) {
      *p++ = AssertWhereSep;
      memcpy(p, StrLoc(vals), StrLen(vals));
      p += StrLen(vals);
      }
   if (!is:null(lbl)) {
      *p++ = AssertRunerrSep;
      memcpy(p, StrLoc(lbl), StrLen(lbl));
      }
}

/*
 * Open the file that holds the failures until the program ends.  It is
 * removed when it is closed, and a program started by system() or
 * open(..., "p") does not inherit it.
 */
static FILE *assert_open_log(void)
{
   FILE *f;
#if NT
   char *temp;
   if ((temp = _tempnam(NULL, "uni")) == NULL)
      return NULL;
   f = fopen(temp, "w+bTD");
   free(temp);
#else                                   /* NT */
   f = tmpfile();
#endif                                  /* NT */
#if UNIX && defined(FD_CLOEXEC)
   if (f != NULL)
      fcntl(fileno(f), F_SETFD, fcntl(fileno(f), F_GETFD) | FD_CLOEXEC);
#endif                                  /* UNIX && FD_CLOEXEC */
   return f;
}

/*
 * A process made by fork() starts with no recorded failures: those
 * before the fork belong to the parent, which lists them.  assert_log
 * holds no buffered output (assert_record flushes it), so closing the
 * inherited copy writes nothing to the parent's file.
 */
static void assert_forget_parent(void)
{
#if UNIX
   if ((assert_failures > 0 || assert_log != NULL) &&
       assert_pid != getpid()) {
      if (assert_log != NULL)
         fclose(assert_log);
      assert_log = NULL;
      assert_failures = assert_logged = 0;
      }
#endif                                  /* UNIX */
}

/*
 * Report a failed assert in test mode on stderr, and record it with its
 * traceback for the summary assert_summary() writes when the program
 * ends.  The frames are left as they are: the program goes on.  Once the
 * summary is written, a thread that still gets here records nothing.
 */
#if COMPILER
static void assert_record(dptr v, char *opname, int opkind, int nargs,
                          dptr args)
#else                                   /* COMPILER */
static void assert_record(dptr v)
#endif                                  /* COMPILER */
{
   CURTSTATE_AND_CE();

   MUTEX_LOCKID_CONTROLLED(MTX_ASSERT);
   if (assert_closed) {
      MUTEX_UNLOCKID(MTX_ASSERT);
      return;
      }
   assert_forget_parent();
   fflush(stdout);
   assert_put_text(stderr, v);
   putc('\n', stderr);
   fflush(stderr);
   if (assert_log == NULL) {
      assert_log = assert_open_log();
#if UNIX
      assert_pid = getpid();
#endif                                  /* UNIX */
      }
   if (assert_log != NULL) {
      if (assert_logged > 0)
         putc('\n', assert_log);
      assert_put_text(assert_log, v);
      putc('\n', assert_log);
      if (debug_info && pfp != NULL) {
         fprintf(assert_log, "Traceback:\n");
#if COMPILER
         assert_tracebk(assert_log, pfp, glbl_argp, opname, opkind, nargs,
                        args);
#else                                   /* COMPILER */
         assert_tracebk(assert_log, pfp, glbl_argp);
#endif                                  /* COMPILER */
         }
      fflush(assert_log);
      assert_logged++;
      }
   assert_failures++;
   MUTEX_UNLOCKID(MTX_ASSERT);
}

/*
 * When the program ends, list the asserts that failed in test mode, each
 * with its traceback, and make the exit status a failure.  Called by
 * c_exit() after the other threads are told to stop.  A thread that was
 * waiting for MTX_ASSERT can still take it, so wait for the lock, but
 * not forever: after a run-time error, a thread that holds it may be
 * stopped for good, and then it writes nothing more.
 */
void assert_summary(int *status)
{
   char buf[BUFSIZ];
   size_t n;
   int busy = 0;
#ifdef Concurrent
   int tries;
#endif                                  /* Concurrent */

   assert_closed = 1;
#ifdef Concurrent
   for (tries = 0; tries < 1000; tries++) {
      MUTEX_TRYLOCKID(MTX_ASSERT, busy);
      if (!busy)
         break;
      usleep(1000);
      }
#endif                                  /* Concurrent */

   assert_forget_parent();
   if (assert_failures == 0) {
      if (!busy)
         MUTEX_UNLOCKID(MTX_ASSERT);
      return;
      }
   fflush(stdout);
   fprintf(stderr, "\n%ld assertion%s failed:\n", (long)assert_failures,
           assert_failures == 1 ? "" : "s");
   if (assert_log != NULL) {
      rewind(assert_log);
      while ((n = fread(buf, 1, sizeof(buf), assert_log)) > 0)
         fwrite(buf, 1, n, stderr);
      fclose(assert_log);
      assert_log = NULL;
      }
   fflush(stderr);
   assert_failures = assert_logged = 0;
   if (!busy)
      MUTEX_UNLOCKID(MTX_ASSERT);
   if (*status == EXIT_SUCCESS)
      *status = EXIT_FAILURE;
}

/*
 * When an assert failure is converted to expression failure (&error), or
 * recorded in test mode, set &errortext to "assertion failed: <expr>[,
 * <label>]" and &errorvalue to the "<expr>[, <label>]" part of it.  In
 * test mode &errortext starts with "[file:line] ", as the report does.
 * Returns 0 if allocation fails, leaving both as they were.
 */
static int assert_set_keywords(void)
{
   char *s, *p, *newtxt;
   word len, j, nsep, outlen, start, loclen, plen = sizeof(AssertPrefix) - 1;
   int inexpr, invals, inlabel = 0;

   CURTSTATE();

   if (!is:string(k_errorvalue) || StrLen(k_errorvalue) == 0)
      return 0;
   len = StrLen(k_errorvalue) - 1;
   s = StrLoc(k_errorvalue) + 1;
   /*
    * A test payload has the file and line first, ended by US.  They
    * become "[file:line] " in front of the prefix.
    */
   start = loclen = 0;
   if ((unsigned char)StrLoc(k_errorvalue)[0] == AssertTestMarker) {
      while (start < len && (unsigned char)s[start] != AssertWhereSep)
         start++;
      loclen = start + 3;
      if (start < len)
         start++;
      }
   /*
    * Count separators before allocating. Each one grows by a byte when it
    * becomes ", ", and the whole payload is kept, however long the label.
    */
   nsep = 0;
   inexpr = 1;
   for (j = start; j < len; j++) {
      if (inexpr && (unsigned char)s[j] == AssertWhereSep) {
         nsep += 2;                     /* " (" and ")" */
         inexpr = 0;
         }
      else if ((unsigned char)s[j] == AssertRunerrSep) {
         nsep++;
         break;                         /* the label follows as it is */
         }
      }
   if (nsep > len + 2 || len > (MaxStrLen - plen - 5) / 2)
      return 0;
   outlen = loclen + plen + (len - start) + nsep;
   newtxt = alcstr(NULL, outlen);
   if (newtxt == NULL)
      return 0;
   /* alcstr may have collected, so take the payload pointer again. */
   s = StrLoc(k_errorvalue) + 1;
   p = newtxt;
   if (loclen > 0) {
      *p++ = '[';
      memcpy(p, s, loclen - 3);
      p += loclen - 3;
      *p++ = ']';
      *p++ = ' ';
      }
   memcpy(p, AssertPrefix, plen);
   p += plen;
   inexpr = 1;
   invals = 0;
   for (j = start; j < len; j++) {
      if (inexpr && (unsigned char)s[j] == AssertWhereSep) {
         *p++ = ' ';
         *p++ = '(';
         invals = 1;
         }
      else if (!inlabel && (unsigned char)s[j] == AssertRunerrSep) {
         if (invals)
            *p++ = ')';
         invals = inexpr = 0;
         inlabel = 1;
         *p++ = ',';
         *p++ = ' ';
         }
      else
         *p++ = s[j];
      }
   if (invals)
      *p++ = ')';
   StrLoc(k_errortext) = newtxt;
   StrLen(k_errortext) = outlen;
   StrLoc(k_errorvalue) = newtxt + loclen + plen;
   StrLen(k_errorvalue) = outlen - loclen - plen;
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
      StrLen(k_errortext) = n;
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
   k_errornumber = i;
   IntVal(amperErrno) = 0;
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
   IntVal(amperErrno) = 0;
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
   if (ern != 0) {                  /* a system error replaces a run-time error */
      k_errornumber = 0;
      have_errval = 0;
      }
   if ((StrLoc(k_errortext) = alc_strerror(ern)) != NULL)
      StrLen(k_errortext) = strlen(StrLoc(k_errortext));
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
   int valtext = 0;
   int assert_fmt = 0;

#ifdef Messaging
   int saveerrno = errno;
#endif                                  /* Messaging */
   CURTSTATE_AND_CE();

   /*
    * A failed assert in test mode is recorded, and runerr() fails.  As
    * when &error converts it, &errornumber is 219 and &errortext and
    * &errorvalue describe it, so a test runner can tell that a test
    * failed, also from an assert in a procedure the test called.
    */
   if (n == 219 && v != NULL && is_assert_test_payload(v)) {
#if COMPILER
      assert_record(v, opname, opkind, nargs, args);
#else                                   /* COMPILER */
      assert_record(v);
#endif                                  /* COMPILER */
      k_errornumber = 219;
      k_errorvalue = *v;
      have_errval = 1;
      IntVal(amperErrno) = 0;
      if (!assert_set_keywords())
         MakeStr("assertion failed", 16, &k_errortext);
      EVVal((word)k_errornumber, E_Error);
      return;
      }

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
