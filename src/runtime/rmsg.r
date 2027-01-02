/*
 * File: rmsg.r
 *  Contents: [csicmp], [Maddtoheader], Mclose, [Mexcept], [Mhttp],
 *  Mopen, [Mpop], Mpop_delete, [Mpop_freelist], [Mpop_newlist],
 *  [Msmtp], [Mstartreading], [Mwashs], [si_cs2i]
 */

/**********************************************************************\
* rmsg.r: Support code for messaging extensions.                       *
* -------------------------------------------------------------------- *
*      (c) Copyright 2000 by Steve Lumos. All rights reserved.         *
\**********************************************************************/
#ifdef Messaging
#if !defined(Concurrent) && !defined(MultiProgram)
/*
 * A build without threads or program states has no thread state; this one
 * holds the state of a messaging call.
 */
static struct threadstate msgtstate;
struct threadstate *curtstate = &msgtstate;
#endif                                  /* !Concurrent && !MultiProgram */

/*
 * libtp reports an error by a call of Mexcept(), which may leave the
 * library with longjmp().  Threads use messaging files at once, so the
 * state of the call is in the thread's state.
 */
int *Merror_here(void)
{
   CURTSTATE();
   return &curtstate->M_error;
}

int *Mconnerrno_here(void)
{
   CURTSTATE();
   return &curtstate->M_connerrno;
}

/*
 * A collection waits for every thread that is counted in, so a thread is
 * counted out while libtp connects or waits for the server's bytes.  It
 * is counted in again before libtp calls Mexcept() or
 * set_gaierrortext(), which use the heap and may not return to libtp.
 */
static void Mwait_begin(void)
{
   CURTSTATE();
   curtstate->M_waiting = 1;
   DEC_NARTHREADS;
}

void Mwait_end(void)
{
   CURTSTATE();
   if (curtstate->M_waiting) {
      curtstate->M_waiting = 0;
      INC_NARTHREADS_CONTROLLED;
      }
}

/*
 * Mwrite() - tp_write() of a string in the heap.
 */
ssize_t Mwrite(struct MFile *mf, char *s, word n)
{
   char buf[WriteCopySize], *p;
   ssize_t rc;

   if ((p = write_copy(buf, s, n)) == NULL)
      return tp_write(mf->tp, s, n);
   Mwait_begin();
   rc = tp_write(mf->tp, p, n);
   Mwait_end();
   if (p != buf)
      free(p);
   return rc;
}

/* The discipline whose functions disc started with. */
static Tpdisc_t *Mbase(Tpdisc_t *disc)
{
#ifdef HAVE_LIBSSL
   if (disc->writef == TpdSSL->writef)
      return TpdSSL;
#endif                                  /* HAVE_LIBSSL */
   return TpdUnix;
}

static int Mconnect(URI *puri, Tpdisc_t *disc)
{
   int rc;

   Mwait_begin();
   rc = Mbase(disc)->connectf(puri, disc);
   Mwait_end();
   return rc;
}

static ssize_t Mread(void *buf, size_t n, Tpdisc_t *disc)
{
   ssize_t rc;

   Mwait_begin();
   rc = Mbase(disc)->readf(buf, n, disc);
   Mwait_end();
   return rc;
}

static ssize_t Mreadln(void *buf, size_t n, Tpdisc_t *disc)
{
   ssize_t rc;

   Mwait_begin();
   rc = Mbase(disc)->readlnf(buf, n, disc);
   Mwait_end();
   return rc;
}

/* Size of header array */
#define HDRSIZE 8192

/*
 * Adding a timeout to open() is a practical requirement.
 * Not implemented yet.
 */
int M_open_timeout;

#if NT
extern int StartupWinSocket(void);
#endif                                  /* NT */

const char* DEFAULT_USER_AGENT = "User-Agent: Unicon Messaging/13.0";

char *Maddtoheader(char header[HDRSIZE], const char* s, int slen, int* nleft);
char *Mattrtoheader(char header[HDRSIZE], int *nleft, char *s,
                    char *name, size_t namesize);
void Mhttp(struct MFile* mf, dptr attr, int nattr);
void Mpop(struct MFile* mf, dptr attr, int nattr);
int Mpop_newlist(struct MFile* mf, unsigned n);
void Msmtp(struct MFile* mf, dptr attr, int nattr);
char *Mwashs(char* dest, char* s, size_t n);
int si_cs2i(siptr sip, char* s);
stringint headers[];

extern char *_tpastrcpy(char *s, Tpdisc_t *disc);
extern void _tpssl_setparam(Tpdisc_t *disc, int val);
extern int unixexcept(int type, void *obj, Tpdisc_t *disc);

/* Use the same function for handling real libtp exceptions and also
 * internal exceptions.  In the latter case, disc == NULL. */
int Mexcept(int e, void* obj, Tpdisc_t* disc)
{
   int rc, waiting;
#if NT
   int err = WSAGetLastError();
#else                                   /* NT */
   int err = errno;
#endif                                  /* NT */
   CURTSTATE();

   waiting = curtstate->M_waiting;
   Mwait_end();
#if NT
   WSASetLastError(err);
#else                                   /* NT */
   errno = err;
#endif                                  /* NT */

#ifdef MDEBUG
   fprintf(stderr, "Mexcept: %d\n", e); fflush(stderr);
#endif


   if (e == TP_ESERVER)
      set_errortext_detail(1212, (char *)obj);
#if !NT
   /* Windows sockets report through WSAGetLastError(), not errno. */
   if (e == TP_ECONNECT || e == TP_EWRITE)
      Mconnerrno = errno;
#endif                                  /* !NT */

   if (disc == NULL) {
      Merror = e;
      rc = (-1);
      }
   else {
      rc = unixexcept(e, obj, disc);
      }

   if (curtstate->M_exceptbuf != NULL &&
       (rc == TP_RETURNERROR || disc == NULL)) {
      longjmp(*(jmp_buf *)curtstate->M_exceptbuf, e);
      }
   if (waiting)
      Mwait_begin();
   return rc;
}

struct MFile* Mopen(URI* puri, dptr attr, int nattr, int shortreq,
                    int status)
{
   Tp_t* tp;
   Tpdisc_t* disc;
   Tpmethod_t* meth;
   Tprequest_t req;
   struct MFile* mfile;
   int exception;
   jmp_buf exceptbuf;
   CURTSTATE();

#if (UNIX || NT)
#ifdef HAVE_LIBSSL
   if (strcasecmp(puri->scheme, "https") == 0) {
      disc = tp_newdisc(TpdSSL);
      _tpssl_setparam(disc, status & Fs_Verify);
      }
   else
#endif                                  /* HAVE_LIBSSL */
      disc = tp_newdisc(TpdUnix);

#else
#error Systems other than Unix/Windows not supported yet
#endif                                  /* UNIX */

#if NT
   if (!StartupWinSocket()) return NULL;
#endif                                  /*NT*/

   disc->exceptf = Mexcept;
   disc->connectf = Mconnect;
   disc->readf = Mread;
   disc->readlnf = Mreadln;

   Merror = 0;
   Mconnerrno = 0;
   curtstate->M_exceptbuf = &exceptbuf;
   if ((exception = setjmp(exceptbuf)) != 0) {
      Merror = exception;
      curtstate->M_exceptbuf = NULL;
      return NULL;
      }

   if ((strcasecmp(puri->scheme, "http")  == 0) ||
      ( strcasecmp(puri->scheme, "https") == 0)) {
      meth = TpmHTTP;
      }
   else if (strcasecmp(puri->scheme, "finger") == 0) {
      meth = TpmFinger;
      }
   else if (strcasecmp(puri->scheme, "mailto") == 0) {
      meth = TpmSMTP;
      }
   else if (strcasecmp(puri->scheme, "pop") == 0) {
      meth = TpmPOP;
      }
   else {
      curtstate->M_exceptbuf = NULL;
      return NULL;
      }

   tp = tp_new(puri, meth, disc);
   mfile = (struct MFile*)disc->memf(sizeof(struct MFile), disc);
   if (tp == NULL || mfile == NULL) {
      Mexcept(1200, NULL, NULL);
      return NULL;
      }
   memset(mfile, 0, sizeof(struct MFile));
   mfile->flags = shortreq;
   mfile->tp = tp;
   mfile->resp = NULL;
   MFSTATE(mfile, CONNECTING);

   if (meth == TpmHTTP) {
      Mhttp(mfile, attr, nattr);
      }
   else if (meth == TpmPOP) {
      Mpop(mfile, attr, nattr);
      }
   else if (meth == TpmSMTP) {
      Msmtp(mfile, attr, nattr);
      }
   else {
      req.type = GET;
      req.header = NULL;
      mfile->resp = tp_sendreq(tp, &req);
      MFENTER(mfile, READING);
      }

   curtstate->M_exceptbuf = NULL;
   return mfile;
}

void Mhttp(struct MFile* mf, dptr attr, int nattr)
{
   int i, l;
   tended char *s;
   char *colon;
   char buf[4096];
   char header[HDRSIZE];

   int need_user_agent = 1;
   int need_host = 1;
   int need_connection = 1;
   int hleft = HDRSIZE;
   int method = 0;

   Tprequest_t req;

   /* Default request method */
   if (mf->flags) {
      req.type = HEAD;
      }
   else {
      req.type = GET;
      }

   /* Parse attributes into the header */
   header[0] = '\0';
   for (i=0; i<nattr; i++) {
      if (!cnv:C_string(attr[i], s)) {
         abort();
         }
      /*
       * method=VERB names the request method; it is not a header.
       */
      if (strncasecmp(s, "method=", 7) == 0) {
         if (strcasecmp(s + 7, "GET") == 0) method = GET;
         else if (strcasecmp(s + 7, "HEAD") == 0) method = HEAD;
         else if (strcasecmp(s + 7, "POST") == 0) method = POST;
         else if (strcasecmp(s + 7, "PUT") == 0) method = PUT;
         else {
            Mexcept(1207, NULL, NULL);
            return;
            }
         continue;
         }
      colon = Mattrtoheader(header, &hleft, s, buf, sizeof(buf));
      if (colon == NULL) {
         Mexcept(1207, NULL, NULL);
         return;
         }
      switch (si_cs2i(headers, buf))
         {
            case -1:
#ifdef MDEBUG
               fprintf(stderr, "Unknown header, passing through: %s\n", s);
               fflush(stderr);
#endif /* MDEBUG */
               break;

            case H_CONTENT_TYPE:
               if (strstr(colon, "form")) {
                  req.type = POST;
                  }
               else {
                  req.type = PUT;
                  }
               break;

            case H_HOST:
               need_host = 0;
               break;

            case H_USER_AGENT:
               need_user_agent = 0;
               break;

            case H_CONNECTION:
               need_connection = 0;
               break;
            }
      }

   /* Add standard fields */
   if (need_user_agent) {
      Maddtoheader(header, DEFAULT_USER_AGENT,
                   strlen(DEFAULT_USER_AGENT), &hleft);
      Maddtoheader(header, "\r\n", 2, &hleft);
      }

   if (need_host) {
      Maddtoheader(header, "Host: ", 6, &hleft);
      Maddtoheader(header, mf->tp->uri.host, strlen(mf->tp->uri.host), &hleft);
      /* if the user set the port explicitly then add it to the header */
      if (mf->tp->uri.is_explicit_port != 0 ){
         Maddtoheader(header, ":", 1, &hleft);
         l = snprintf(buf, sizeof(buf), "%d", mf->tp->uri.port);
         Maddtoheader(header, buf, l, &hleft);
         }
      Maddtoheader(header, "\r\n", 2, &hleft);
      }

   /*
    * One request per connection: the body ends when the server closes
    * it, as with HTTP/1.0.
    */
   if (need_connection) {
      Maddtoheader(header, "Connection: close\r\n", 19, &hleft);
      }

   if (method)
      req.type = method;

   if (hleft == 0) {                    /* the header did not fit */
      Mexcept(1207, NULL, NULL);
      return;
      }
   req.header = header;

   tp_begin(mf->tp, &req);

   MFSTATE(mf, CONNECTED | WRITING);
}

void Mpop(struct MFile* mf, dptr attr, int nattr)
{
   Tprequest_t req = {0};
   unsigned int nmsg;

   req.type = STAT;
   mf->resp = tp_sendreq(mf->tp, &req);
   if (mf->resp == NULL) {
      Mexcept(TP_EREAD, NULL, NULL);
      return;
      }
   if (mf->resp->sc != 200 || mf->resp->msg == NULL ||
       sscanf(mf->resp->msg, "%*s %u %*d", &nmsg) < 1) {
      set_errortext_detail(1212, mf->resp->msg);
      Mexcept(1212, NULL, NULL);
      return;
      }
   if (nmsg == 0) {
      return;
      }
   if (Mpop_newlist(mf, nmsg) < 0) {
      Mexcept(1200, NULL, NULL);
      }
   MFSTATE(mf, CONNECTED | READING);
   return;
}

int Mpop_delete(struct MFile* mf, unsigned int msgnum)
{
   struct Mpoplist* mplCurrent;
   unsigned int i, svrnum;
   unsigned char buf[100];
   Tprequest_t req = { DELE, NULL, NULL };
   Tpdisc_t* disc = mf->tp->disc;

   if (mf->data == NULL) {
      return -1;
      }
   if (strcmp(mf->tp->uri.scheme, "pop") != 0) {
      return -1;
      }

   mplCurrent = (struct Mpoplist*)mf->data;
   for (i=0; i<msgnum; i++) {
      mplCurrent = mplCurrent->next;
      if (mplCurrent->msgnum == 0) {
         return -1;
         }
      }
   svrnum = mplCurrent->msgnum;
   req.args = (char *)buf;
   snprintf(req.args, sizeof(buf), "%u", svrnum);
   if (mf->resp != NULL) {
      tp_freeresp(mf->tp, mf->resp);
      }
   mf->resp = tp_sendreq(mf->tp, &req);
   if (mf->resp != NULL && mf->resp->sc < 300) {
      /* Delete from the list */
      mplCurrent->prev->next = mplCurrent->next;
      mplCurrent->next->prev = mplCurrent->prev;
      disc->freef(mplCurrent, disc);
      return 1;
      }
   else {
      return -1;
      }
}

/*
 * Retrieve message msgarg (a message number, in decimal) from a POP
 * mailbox into *result, a string allocated in the string region.
 * Returns 1 on success, 0 if the server has no such message, -1 if the
 * server's reply cannot be used, and -2 if memory runs out.
 *
 * Everything the server says is checked: the message size it reports
 * decides how much string space is allocated and how many bytes are
 * read into it, so it must be a sane, non-negative number, and the
 * string is only as long as what actually arrived.
 */
int Mpop_retrieve(struct MFile* mf, char* msgarg, dptr result)
{
   Tprequest_t req = { LIST, NULL, NULL };
   char buf[100], arg[24];
   long int msglen;
   long int n;
   char *p, *body;

   /* the argument is sent to the server: digits only */
   if (msgarg == NULL || *msgarg == '\0') {
      return 0;
      }
   for (p = msgarg; *p; p++) {
      if (*p < '0' || *p > '9') {
         return 0;
         }
      }
   if (p - msgarg >= (int)sizeof(arg)) {
      return 0;
      }

   /* a collection during a request may move msgarg */
   strcpy(arg, msgarg);
   req.args = arg;
   if (mf->resp != NULL) {
      tp_freeresp(mf->tp, mf->resp);
      mf->resp = NULL;
      }
   mf->resp = tp_sendreq(mf->tp, &req);
   if (mf->resp == NULL || mf->resp->sc != 200) {
      return 0;
      }
   if (mf->resp->msg == NULL ||
       sscanf(mf->resp->msg, "%*s %*d %ld", &msglen) < 1 ||
       msglen < 0) {
      return -1;
      }
   tp_freeresp(mf->tp, mf->resp);
   mf->resp = NULL;

   req.type = RETR;
   mf->resp = tp_sendreq(mf->tp, &req);
   if (mf->resp == NULL || mf->resp->sc != 200) {
      return -1;
      }

   if ((body = malloc(msglen > 0 ? msglen : 1)) == NULL) {
      return -2;
      }
   n = (msglen > 0) ? tp_read(mf->tp, body, (size_t)msglen) : 0;
   /*
    * A short count is EOF, not a complete body.  get() deletes the
    * message when this returns success, so a partial message must fail.
    */
   if (n < 0 || (msglen > 0 && n != msglen)) {
      free(body);
      return -1;
      }
   p = alcstr(body, n);
   free(body);
   if (p == NULL) {
      return -2;
      }
   MakeStr(p, n, result);

   /* The message ends at a line of a single dot.  EOF is not that line. */
   do {
      n = tp_readln(mf->tp, buf, sizeof(buf));
      } while (n > 0 && buf[0] != '.');
   if (n <= 0)
      return -1;

   return 1;
}

void Mpop_freelist(struct MFile* mf)
{
   Tpdisc_t* disc = mf->tp->disc;
   struct Mpoplist* mplHead;
   struct Mpoplist* mplCurrent;

   if (mf->data == NULL) {
      return;
      }
   if (strcmp(mf->tp->uri.scheme, "pop") != 0) {
      return;
      }

   mplHead = (struct Mpoplist*)mf->data;
   mplCurrent = mplHead->next;
   while (mplCurrent != mplHead) {
      struct Mpoplist* mplTemp = mplCurrent->next;
      disc->freef(mplCurrent, disc);
      mplCurrent = mplTemp;
      }
   disc->freef(mf->data, disc);
   mf->data = NULL;
}

int Mpop_newlist(struct MFile* mf, unsigned n)
{
   struct Mpoplist* mplCurrent;
   struct Mpoplist* mplHead;
   Tpdisc_t* disc = mf->tp->disc;
   unsigned i;

   if (n <= 0) {
      return -1;
      }

   /* Initialize the list */
   mf->data = (void *)disc->memf(sizeof(struct Mpoplist), disc);
   mplHead = (struct Mpoplist *)(mf->data);
   if (mplHead == NULL) {
      return -1;
      }
   mplHead->msgnum = 0;
   mplHead->next = mplHead;
   mplHead->prev = mplHead;
   mplCurrent = mplHead;

   for (i=1; i<=n; i++) {
      struct Mpoplist* mplNew;
      mplNew = (struct Mpoplist*)disc->memf(sizeof(struct Mpoplist), disc);
      if (mplNew == NULL) {
         /* out of memory: give back what was built of the list */
         Mpop_freelist(mf);
         return -1;
         }
      mplNew->msgnum = i;
      mplNew->next = mplHead;
      mplNew->prev = mplCurrent;
      mplCurrent->next = mplNew;
      mplCurrent = mplNew;
      }
   return n;
}

/*
 * The SMTP server refused a command: open() fails with 1212 and the
 * server's reply in &errortext.
 */
static void Mrefuse(struct MFile* mf, Tpresponse_t* resp)
{
   char buf[512];

   snprintf(buf, sizeof(buf), "%d %s", resp->sc,
            resp->msg ? resp->msg : "");
   set_errortext_detail(1212, buf);
   tp_freeresp(mf->tp, resp);
   Mclose(mf);
   Mexcept(1212, NULL, NULL);
}

/*
 * Send one SMTP command and return the server's reply.  A server that
 * hangs up instead of replying gets the open() failed with TP_EREAD.
 */
static Tpresponse_t *Msmtpreq(struct MFile* mf, Tprequest_t *req)
{
   Tpresponse_t* resp = tp_sendreq(mf->tp, req);

   if (resp == NULL || resp->sc >= TP_ERRCODE) {
      if (resp != NULL)
         tp_freeresp(mf->tp, resp);
      Mclose(mf);
      Mexcept(TP_EREAD, NULL, NULL);
      }
   return resp;
}

void Msmtp(struct MFile* mf, dptr attr, int nattr)
{
   tended char *s;
   char smtpserver[1024] = { 0 };
   char useraddr[1024] = { 0 };
   char *at, *colon, *p;
   char buf[4096];
   char header[HDRSIZE];
   int hleft;
   int i, port = 25;
   char *ev;
   Tprequest_t req;
   Tpresponse_t* resp;

   int need_from = 1;

   /*
    * getenv_var() and not getenv_r(): on MS Windows only the former
    * sees what the program gave setenv().
    */
   if ((ev = getenv_var("UNICON_SMTPSERVER")) != NULL) {
      strncat(smtpserver, ev, sizeof(smtpserver)-1);
      smtpserver[sizeof(smtpserver)-1] = '\0';
      free(ev);
      }
   else {
#ifdef HAVE_GETHOSTNAME
      /* neither call is required to NUL-terminate a truncated name */
      if (gethostname(smtpserver, sizeof(smtpserver)-1) >= 0) {
         smtpserver[sizeof(smtpserver)-1] = '\0';
#ifdef HAVE_GETDOMAINNAME
         /* Linux gives "(none)" when no domain is set. */
         if (strchr(smtpserver, '.') == NULL &&
             getdomainname(buf, sizeof(buf)-1) >= 0) {
            buf[sizeof(buf)-1] = '\0';
            if (buf[0] != '\0' && strcmp(buf, "(none)") != 0) {
               /* add the domain only if the whole name fits */
               size_t used = strlen(smtpserver), dlen = strlen(buf);
               if (used + 1 + dlen < sizeof(smtpserver)) {
                  smtpserver[used] = '.';
                  memcpy(smtpserver + used + 1, buf, dlen + 1);
                  }
               }
            }
#endif                                  /* HAVE_GETDOMAINNAME */
         goto got_smtpserver;
         }
#endif /* HAVE_GETHOSTNAME */
      Mexcept(1209, NULL, NULL);
      return;
      }

#ifdef HAVE_GETHOSTNAME
 got_smtpserver:
 #endif /* HAVE_GETHOSTNAME */

   /*
    * The server may carry a port: host:port or [address]:port.  An
    * IPv6 address without brackets has more than one colon, and no port.
    */
   p = strrchr(smtpserver, ':');
   if (p != NULL && p[1] != '\0' && strspn(p+1, "0123456789") == strlen(p+1)
       && (strchr(smtpserver, ':') == p || (smtpserver[0] == '[' && p[-1] == ']'))) {
      if (strlen(p+1) > 5 || (port = atoi(p+1)) > 65535) {
         set_gaierrortext(EAI_SERVICE);
         Mexcept(TP_EHOST, NULL, NULL);
         return;
         }
      *p = '\0';
      }
   if (smtpserver[0] == '[' && (p = strchr(smtpserver, ']')) != NULL && p[1] == '\0') {
      *p = '\0';
      memmove(smtpserver, smtpserver+1, strlen(smtpserver));
      }

   if ((ev = getenv_var("UNICON_USERADDRESS")) != NULL) {
      strncat(useraddr, ev, sizeof(useraddr)-1);
      useraddr[sizeof(useraddr)-1] = '\0';
      free(ev);
      }
   else {
#if defined(HAVE_GETUID) && defined(HAVE_GETPWUID)
      struct passwd* pw, pwbuf;
      char buf[1024];
      /* success with pw == NULL means "no such user", not an entry */
      if(getpwuid_r(getuid(), &pwbuf, buf, 1024, &pw)==0 && pw != NULL){
         snprintf(useraddr, sizeof(useraddr), "%s@%s",
                  pw->pw_name, smtpserver);
         goto got_useraddr;
         }
#endif
      Mexcept(1210, NULL, NULL);
      return;
      }

#if defined(HAVE_GETUID) && defined(HAVE_GETPWUID)
 got_useraddr:
#endif

   mf->tp->uri.host = _tpastrcpy(smtpserver, mf->tp->disc);
   mf->tp->uri.port = port;

   at = strchr(useraddr, '@');
   if (!at) {
      Mexcept(1210, NULL, NULL);
      return;
      }

   req.type = HELO;
   req.args = at+1;
   req.header = NULL;

   resp = Msmtpreq(mf, &req);
   switch (resp->sc) {
      case 250: /* OK */
         break;

      case 501: /* Argument syntax error */
      case 502: /* Command not implemented */
      case 504: /* Command parameter not implemented */
         Mrefuse(mf, resp);
         return;

      case 421: /* Service not available, closing transmission channel */
         Mrefuse(mf, resp);
         return;

      default:
         if (resp->sc >= 400) {
            Mrefuse(mf, resp);
            return;
            }
         fprintf(stderr, "Msmtp: unrecognized response to HELO: %d\n",
                 resp->sc);
      }

   tp_freeresp(mf->tp, resp);
   req.type = MAIL;
   req.args = useraddr;
   resp = Msmtpreq(mf, &req);
   switch (resp->sc) {
      case 250: /* success */
         break;

      case 451: /* Requested action aborted: local error in processing */
      case 452: /* Requested action not taken: insufficient system storage */
      case 552: /* Requested mail action aborted: exceeded storage allocation */
         Mrefuse(mf, resp);
         return;

      case 500: /* Syntax error, command unrecognized */
      case 501: /* Syntax error in parameters or arguments */
         Mrefuse(mf, resp);
         return;

      case 421:
         Mrefuse(mf, resp);
         return;

      default:
         if (resp->sc >= 400) {
            Mrefuse(mf, resp);
            return;
            }
         fprintf(stderr, "Msmtp: unrecognized response to MAIL: %d\n",
                 resp->sc);
      }

   tp_freeresp(mf->tp, resp);
   req.type = RCPT;
   req.args = mf->tp->uri.path;
   resp = Msmtpreq(mf, &req);
   switch (resp->sc) {
      case 250: /* OK */
      case 251: /* User not local; will forward to <forward-path> */
         break;

      case 450: /* Requested mail action not taken: mailbox unavailable */
      case 451: /* Requested action aborted: local error in processing */
      case 452: /* Requested action not taken: insufficient system storage */
      case 550: /* Syntax error, command unrecognized */
      case 551: /* User not local; please try <forward-path> */
      case 552: /* Requested mail action aborted: exceeded storage allocation */
      case 553: /* Requested action not taken: mailbox name not allowed */
         Mrefuse(mf, resp);
         return;

      case 500: /* Syntax error, command unrecognized */
      case 501: /* Syntax error in parameters or arguments */
      case 503: /* Bad sequence of commands */
         Mrefuse(mf, resp);
         return;

      case 421:
         Mrefuse(mf, resp);
         return;

      default:
         if (resp->sc >= 400) {
            Mrefuse(mf, resp);
            return;
            }
         fprintf(stderr, "Msmtp: unrecognized response to MAIL: %d\n",
                 resp->sc);
      }

   tp_freeresp(mf->tp, resp);
   req.type = DATA;
   req.args = NULL;

   /* Parse attributes into the header */
   header[0] = '\0';
   hleft = HDRSIZE;
   for (i=0; i<nattr; i++) {
      if (!cnv:C_string(attr[i], s)) {
         abort();
         }
      colon = Mattrtoheader(header, &hleft, s, buf, sizeof(buf));
      if (colon == NULL) {
         Mexcept(1207, NULL, NULL);
         return;
         }
      if (si_cs2i(headers, buf) == H_FROM) {
         need_from = 0;
         }
      }

   /* Add standard fields */
   if (need_from) {
      Maddtoheader(header, "From: ", 6, &hleft);
      Maddtoheader(header, useraddr, strlen(useraddr), &hleft);
      Maddtoheader(header, "\r\n", 2, &hleft);
      }

   Maddtoheader(header, "\r\n", 2, &hleft);
   if (hleft == 0) {                    /* the header did not fit */
      Mexcept(1207, NULL, NULL);
      return;
      }
   req.header = header;
   tp_begin(mf->tp, &req);
   MFSTATE(mf, CONNECTED | WRITING);
}

void Mstartreading(struct MFile* mf)
{
   int exception;
   jmp_buf exceptbuf;
   CURTSTATE();

   if (MFIN(mf, READING)) {
      return;
      }

   Merror = 0;
   curtstate->M_exceptbuf = &exceptbuf;
   if ((exception = setjmp(exceptbuf)) != 0) {
      Merror = exception;
      curtstate->M_exceptbuf = NULL;
      return;
      }

   mf->resp = tp_end(mf->tp);
   MFLEAVE(mf, WRITING);
   MFENTER(mf, READING);
   curtstate->M_exceptbuf = NULL;
   return;
}

int Mclose(struct MFile* mf)
{
  if (mf->state != CLOSED) { /* duh, skip this part if already closed */

    /* Make sure the request is closed */
    if (MFIN(mf, WRITING)) {
      Mstartreading(mf);
      }
    if (strcmp(mf->tp->uri.scheme, "pop") == 0) {
      Mpop_freelist(mf);
      }

    tp_freeresp(mf->tp, mf->resp);
    tp_free(mf->tp);
    }

   free(mf);
   return 1;
}

/* Remove whitespace, null-terminate, and return in dest */
char *Mwashs(char* dest, char* s, size_t n)
{
   static const char *ws = " \t";
   int i;
   char *p = (char *)dest;

   for (i=0; i<n; i++) {
      if (strchr(ws, s[i]) == NULL) {
         *p++ = s[i];
         }
      }
   *p = '\0';

   return dest;
}

/*
 * Append the attribute s, of the form "Name: value", to the header as
 * one header line.  The name with its whitespace removed is left in
 * name[] (truncated to fit) for the caller to look up.  Returns a
 * pointer to the value within s, or NULL if s has no colon.  The value
 * is sent as the program gave it; what goes in a header is its business.
 */
char *Mattrtoheader(char header[HDRSIZE], int *nleft, char *s,
                    char *name, size_t namesize)
{
   char *colon, *value;
   size_t nlen;

   if ((colon = strchr(s, ':')) == NULL)
      return NULL;

   nlen = colon - s;
   Mwashs(name, s, (nlen < namesize) ? nlen : namesize - 1);

   value = colon + 1;
   while (*value == ' ' || *value == '\t')   /* Skip leading whitespace */
      value++;

   Maddtoheader(header, s, (nlen < HDRSIZE) ? (int)nlen : HDRSIZE, nleft);
   Maddtoheader(header, ": ", 2, nleft);
   nlen = strlen(value);
   Maddtoheader(header, value, (nlen < HDRSIZE) ? (int)nlen : HDRSIZE, nleft);
   Maddtoheader(header, "\r\n", 2, nleft);
   return value;
}

/*
 * Append slen bytes of s to the header.  If they do not fit, nothing
 * more is added and *nleft becomes 0, which the caller reports.
 */
char *Maddtoheader(char header[HDRSIZE], const char* s, int slen, int* nleft)
{
   if (slen < 0) return header;
   if (slen >= *nleft) {
      *nleft = 0;
      return header;
      }

   memcpy(&header[HDRSIZE - *nleft], s, slen);
   *nleft -= slen;
   header[HDRSIZE - *nleft] = '\0';
   return header;
}

stringint headers[] = {
   { 0,              NUMHEADERS     },
   { "connection",   H_CONNECTION   },
   { "content-type", H_CONTENT_TYPE },
   { "from",         H_FROM         },
   { "host",         H_HOST         },
   { "location",     H_LOCATION     },
   { "to",           H_TO           },
   { "user-agent",   H_USER_AGENT   }
};

/*
 * Like si_s2i but not case-sensitive
 */
static int csicmp(siptr sip1, siptr sip2)
{
   return strcasecmp(sip1->s, sip2->s);
}

int si_cs2i(siptr sip, char *s)
{
   stringint key;
   siptr p;
   key.s = s;

   p = (siptr)qsearch((char *)&key,(char *)(sip+1),sip[0].i,sizeof(key),csicmp);
   if (p) return p->i;
   return -1;
}
#else                                   /* Messaging */
static int nomessaging;         /* avoid empty module */
#endif                                  /* Messaging */
