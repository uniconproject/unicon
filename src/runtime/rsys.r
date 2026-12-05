/*
 * File: rsys.r
 *  Contents: [flushrec], [getrec], getstrg, host, longread, [putrec], putstr
 */

#ifdef PosixFns
#ifndef SOCKET_ERROR
#define SOCKET_ERROR -1
#endif
/*
 * Descriptor under a socket file, also for a TLS one.
 */
static int sock_fileno(dptr file)
{
#if HAVE_LIBSSL
   if (BlkD(*file, File)->status & Fs_Encrypt)
      return SSL_get_fd(BlkD(*file, File)->fd.ssl);
#endif                                  /* LIBSSL */
   return (int)BlkD(*file, File)->fd.fd;
}

static int sock_nonblocking(int fd)
{
#ifndef NT
   int flags = fcntl(fd, F_GETFL, 0);
   return flags != -1 && (flags & O_NONBLOCK);
#else                                   /* NT */
   return 0;
#endif                                  /* NT */
}

/*
 * A non-blocking socket has no more bytes yet.  Keep the n bytes of
 * the unfinished line in buf for the next read and report EAGAIN.
 * Without memory to keep them, hand them over now instead.
 */
static int sock_wait_line(int fd, char *buf, int n)
{
   if (!sock_pend_unread(fd, buf, n))
      return n;
   set_syserrortext(EAGAIN);
   return -3;
}

/*
 * A socket error came after n bytes of a line were in hand.  Keep them
 * for the next read and report the error.  The error text was set
 * first and may have been allocated in the string region, so the bytes
 * cannot be handed over as a piece: the caller appends a piece to the
 * string it is building, and that string no longer ends the region.
 */
static int sock_fail_line(int fd, char *buf, int n)
{
   if (n > 0)
      sock_pend_unread(fd, buf, n);
   return -3;
}

/*
 * sock_putback - a caller that gathers a line from several
 * sock_getstrg() pieces got -3, either because a non-blocking socket
 * had no more bytes yet or because of a socket error.  Give back the n
 * bytes it already holds, so the next read starts with them instead of
 * losing them.
 */
void sock_putback(dptr file, char *s, word n)
{
   CURTSTATE();
#if HAVE_LIBSSH
   if (BlkD(*file, File)->status & Fs_SSH)
      return;                           /* ssh_getstrg keeps its own */
#endif                                  /* HAVE_LIBSSH */
   if (n > 0)
      sock_pend_unread(sock_fileno(file), s, (int)n);
}

#if HAVE_LIBSSL
/*
 * Did SSL call result r end the stream?  A close_notify, or a peer that
 * closed without one, which OpenSSL reports as a syscall error with
 * errno 0.  Asked before setting the error text, so that ending a line
 * at EOF allocates nothing.
 */
static int ssl_eof(SSL *ssl, int r)
{
   int err = SSL_get_error(ssl, r);
   return err == SSL_ERROR_ZERO_RETURN ||
      (err == SSL_ERROR_SYSCALL && errno == 0);
}
#endif                                  /* LIBSSL */

/*
 * sock_getstrg - read a line into buf from socket.  At most maxi
 * characters are read.  Returns the length read, counting the newline
 * if one was read; -1 if EOF, and -3 if a socket error occurs.
 *
 * On a non-blocking socket an unfinished line is taken off the socket
 * and kept (sock_pend_unread) until its newline or EOF arrives; the
 * read fails with EAGAIN meanwhile.  Taking the bytes, rather than
 * leaving them queued, lets a TLS line span records, and lets the
 * bytes reach the reader when the peer closes before a newline.  A
 * socket error keeps them too, so the error is reported first and the
 * bytes are not lost.
 */
int sock_getstrg(register char *buf, int maxi, dptr file)
   {
   int r, i, p, fd;
   char *nl;
#if HAVE_LIBSSL
   SSL *ssl = NULL;
   int err;
#endif                                  /* LIBSSL */

#if HAVE_LIBSSH
   if (BlkD(*file, File)->status & Fs_SSH)
      return ssh_getstrg(buf, maxi, BlkD(*file, File)->fd.sshf);
#endif                                  /* HAVE_LIBSSH */

#if HAVE_LIBSSL
   if (BlkD(*file, File)->status & Fs_Encrypt)
      ssl = BlkD(*file, File)->fd.ssl;
#endif                                  /* LIBSSL */
   fd = sock_fileno(file);

   /* Start with the kept part of an unfinished line, if any. */
   p = sock_pend_take(fd, buf, maxi, 1);
   if (p > 0 && (buf[p-1] == '\n' || p == maxi))
      return p;

   for (;;) {
      /*
       * Peek first, so that bytes past the newline stay queued.
       */
#if HAVE_LIBSSL
      if (ssl != NULL) {
         r = SSL_peek(ssl, buf + p, maxi - p);
         if (r <= 0) {
            if (p > 0 && ssl_eof(ssl, r))
               return p;                /* EOF: hand over what is left */
            err = set_ssl_connection_errortext(ssl, r);
            if (err == SSL_ERROR_ZERO_RETURN)
               return -1;
            if (err == SSL_ERROR_WANT_READ || err == SSL_ERROR_WANT_WRITE) {
               if (p > 0)
                  return sock_wait_line(fd, buf, p);
               set_syserrortext(EAGAIN);
               }
            return sock_fail_line(fd, buf, p);
            }
         }
      else
#endif                                  /* LIBSSL */
      if ((r = recv((SOCKET)fd, buf + p, maxi - p, MSG_PEEK)) == SOCKET_ERROR) {
#if NT
         if (WSAGetLastError() == WSAESHUTDOWN)
            return p > 0 ? p : -1;
         set_errortext(1040); /* could use WSAGetLastError() to do better */
#else                                   /* NT */
         if (errno == EAGAIN || errno == EWOULDBLOCK) {
            if (p > 0)
               return sock_wait_line(fd, buf, p);
            set_syserrortext(EAGAIN);
            return -3;
            }
         set_syserrortext(errno);
#endif                                  /* NT */
         return sock_fail_line(fd, buf, p);
         }
      else if (r == 0)
         return p > 0 ? p : -1;         /* EOF: hand over what is left */

      if ((nl = memchr(buf + p, '\n', r)) != NULL)
         i = nl - (buf + p) + 1;        /* include the newline */
      else
         i = r;

      /*
       * Now take those bytes off the socket.
       */
#if HAVE_LIBSSL
      if (ssl != NULL) {
         r = ossl_read(ssl, buf + p, i);
         if (r <= 0) {
            if (p > 0 && ssl_eof(ssl, r))
               return p;
            if (set_ssl_connection_errortext(ssl, r) == SSL_ERROR_ZERO_RETURN)
               return -1;
            return sock_fail_line(fd, buf, p);
            }
         }
      else
#endif                                  /* LIBSSL */
      if ((r = recv((SOCKET)fd, buf + p, i, 0)) == SOCKET_ERROR) {
#if NT
         if (WSAGetLastError() == WSAESHUTDOWN)
            return p > 0 ? p : -1;
#endif                                  /* NT */
         set_errortext(1040);
         return sock_fail_line(fd, buf, p);
         }
      else if (r == 0)
         return p > 0 ? p : -1;
      p += r;

      /*
       * A blocking socket returns the piece; the caller reads on.  A
       * non-blocking one looks again: more may be queued (a TLS line
       * can span records), or the peer may have closed.
       */
      if (buf[p-1] == '\n' || p == maxi || !sock_nonblocking(fd))
         return p;
      }
   }
#endif                                  /* NT */

#if NT
#if !defined(NTGCC)
#define pclose _pclose
#endif                                  /* !NTGCC */
#endif                                  /* NT */

#if NT
#define GetcLine(fd) fgetc(fd)
#define LockLine(fd)
#define UnlockLine(fd)
#else                                   /* NT */
#define GetcLine(fd) getc_unlocked(fd)
#define LockLine(fd) flockfile(fd)
#define UnlockLine(fd) funlockfile(fd)
#endif                                  /* NT */

/*
 * getstrg - read a line into buf from file *file.  At most maxi characters
 *  are read.  getstrg returns the length of the line, not counting the
 *  newline.  Returns -1 if EOF and -2 if length was limited by maxi.
 *  Discards \r before \n in translated mode.  [[ Needs ferror() check. ]]
 */
int getstrg(register char *buf, int maxi, dptr file)
   {
   register int c, l;
   int untrans, rv;
#if NT
   int ntpipe, pipeclosed = 0;
#endif                                  /* NT */
   FILE *fd = BlkD(*file,File)->fd.fp;

#if defined(PosixFns) && !defined(Concurrent)
   /*
    * Think about doing a thread-safe implementation,
    * so Concurrent uses this logic.
    */
   static char savedbuf[BUFSIZ];
   static int nsaved = 0;
#endif                                  /* PosixFns */

#ifdef Messaging
   if (BlkD(*file,File)->status & Fs_Messaging) {
      struct MFile* mf = (struct MFile *)fd;

      if (strcmp(mf->tp->uri.scheme, "pop") == 0) {
         return -1;
         }

      if (MFIN(mf, WRITING)) {
         Mstartreading(mf);
         }
      if (!MFIN(mf, READING)) {
         return -1;
         }
      l = tp_readln(mf->tp, buf, maxi);
      if (l <= 0) {
         /*
          * End of file.  The connection is left for close() to tear
          * down: freeing it here would leave mf->tp dangling for every
          * later operation on the file (another read, reads, key,
          * select, subscripting, ...).
          */
         return -1;
         }
      if (buf[l-1] == '\n') {
         l--;
         }
      else if ((buf[l-1] == '\0') && (l==maxi)) {
         return -2;
         }
      if ((l > 0) && (!(BlkD(*file,File)->status & Fs_Untrans)) &&
          (buf[l-1] == '\r')) {
         l--;
         }
      return l;
      }
#endif                                  /* Messaging */

#ifdef XWindows
   wflushall();
#endif                                  /* XWindows */
#if NT
   if (BlkD(*file,File)->status & Fs_Pipe) {
      if (feof(fd) || (fgets(buf, maxi, fd) == NULL)) {
         pclose(fd);
         BlkD(*file,File)->status = Fs_Pipe;
         return -1;
         }
      l = strlen(buf);
      if (l>0 && buf[l-1] == '\n') l--;
      if (l>0 && buf[l-1] == '\r' && (BlkD(*file,File)->status & Fs_Untrans) == 0) l--;
      if (feof(fd)) {
         pclose(fd);
         BlkD(*file,File)->status = 0;
         }
      return l;
      }
#endif                                  /* NT */

   l = 0;

#if defined(PosixFns) && !defined(Concurrent)
   /* If there are saved chars in the static buffer, use those */
   if (nsaved > 0) {
      strncpy(buf, savedbuf, nsaved);
      l = nsaved;
      buf += l;
   }
#endif                                  /* PosixFns */

   untrans = (BlkD(*file,File)->status & Fs_Untrans);
#if NT
   ntpipe = (BlkD(*file,File)->status & Fs_Pipe);
#endif                                  /* NT */

   /*
    * Only C stdio runs in this loop, so count out once for the whole line
    * rather than around every character.  The file block is in the block
    * heap, which a collection may move while this thread is counted out,
    * so it is not touched again until the thread has counted back in
    * (done:), and then only through file.
    */
   DEC_NARTHREADS;
   /*
    * Lock the stream once for the line and read it with getc_unlocked,
    * rather than have fgetc take and release the lock for every
    * character.  ungetc below takes the same (recursive) lock.  The lock
    * is released before counting back in: counting in can wait out a
    * collection, and a thread that is counted in may be waiting for
    * this stream (a write to the same file), which the collection would
    * then wait for in turn.
    */
   LockLine(fd);

   while (1) {

#ifdef Graphics
      /* insert non-blocking read/code to service windows here */
#endif                                  /* Graphics */

#if NT
      if (ntpipe) {
         if (feof(fd)) {
            pclose(fd);
            pipeclosed = 1;
            rv = (l>0) ? 1 : -1;
            goto done;
            }
         }
#endif                                  /* NT */
      errno = 0;
      if ((c = GetcLine(fd)) == '\n')   /* \n terminates line */
         break;

      if (c == '\r' && untrans == 0) {
         /* \r terminates line in translated mode */
#if NT
   if (ntpipe) {
      if (feof(fd)) {
         pclose(fd);
         pipeclosed = 1;
         rv = (l>0) ? 1 : -1;
         goto done;
         }
      }
#endif                                  /* NT */
         if ((c = GetcLine(fd)) != '\n') /* consume following \n */
             ungetc(c, fd);             /* (put back if not \n) */
         break;
         }
#if NT
   if (ntpipe) {
      if (feof(fd)) {
         pclose(fd);
         pipeclosed = 1;
         rv = (l>0) ? 1 : -1;
         goto done;
         }
      }
#endif                                  /* NT */
      if (c == EOF) {
#if NT
         if (ntpipe) {
            pclose(fd);
            pipeclosed = 1;
            }
#endif                                  /* NT */

#ifdef PosixFns
         /*
          * If errno is EAGAIN, we will not return any chars just yet.
          */
         if (errno == EAGAIN
#if !NT
            || errno == EWOULDBLOCK
#endif
         ) {
            rv = -1;
            goto done;
         }
#endif                                  /* PosixFns */

         if (l > 0) {
#if defined(PosixFns) && !defined(Concurrent)
            /* Clear the saved chars buffer */
            nsaved = 0;
#endif                                  /* PosixFns && !Concurrent */
            rv = l;
            goto done;
            }
         else {
            rv = -1;
            goto done;
            }
         }
      if (++l > maxi) {
         ungetc(c, fd);
#if defined(PosixFns) && !defined(Concurrent)
         /* Clear the saved chars buffer */
         nsaved = 0;
#endif                                  /* PosixFns && !Concurrent */
         rv = -2;
         goto done;
         }
#if defined(PosixFns) && !defined(Concurrent)
      savedbuf[nsaved++] = c;
#endif                                  /* PosixFns && !Concurrent */
      *buf++ = c;
      }

#if defined(PosixFns) && !defined(Concurrent)
   /* We can clear the saved static buffer */
   nsaved = 0;
#endif                                  /* PosixFns && !Concurrent */
   rv = l;

done:
   UnlockLine(fd);
   INC_NARTHREADS_CONTROLLED;
#if NT
   if (pipeclosed)
      BlkD(*file,File)->status = 0;
#endif                                  /* NT */
   return rv;
   }

/*
 * iconhost - return some sort of host name into the buffer pointed at
 *  by hostname.  This code accommodates several different host name
 *  fetching schemes.
 */
void iconhost(char *hostname)
   {

#ifdef HostStr
   /*
    * The string constant HostStr contains the host name.
    */
   strcpy(hostname,HostStr);
#elif VMS                               /* HostStr */
   /*
    * VMS has its own special logic.
    */
   char *h, hbuf[256];
   if ((getenv_r("ICON_HOST", hbuf, 255)) && (getenv_r("SYS$NODE", hbuf, 255)))
      h = "VAX/VMS";
    else
      h=hbuf;
   strcpy(hostname,h);
#else                                   /* HostStr */
   {
   /*
    * Use the uname system call.  (POSIX)
    */
   struct utsname utsn;
   uname(&utsn);
   strcpy(hostname,utsn.nodename);
   }
#endif                                  /* HostStr */

   }

/*
 * Read a long string in shorter parts. (Standard read may not handle
 *  long strings.)
 */
word longread(char *s, int width,  word len, FILE *fd)
{
   tended char *ts = s;
   word tally = 0;
   word n = 0;

#if NT
   /*
    * Under NT, ftell() used in Icon where() returns bad answers
    * after a wlongread().  We work around it here by fseeking after fread.
    */
   word pos = ftell(fd);
#endif                                  /* NT */

#ifdef XWindows
   if (isatty(fileno(fd))) wflushall();
#endif                                  /* XWindows */

   while (len > 0) {
      n = fread(ts, width, (int)((len < MaxIn) ? len : MaxIn), fd);
      if (n <= 0) {
#if NT
         fseek(fd, pos + tally, SEEK_SET);
#endif                                  /* NT */
         return tally;
         }
      tally += n;
      ts += n;
      len -= n;
      }
#if NT
   fseek(fd, pos + tally, SEEK_SET);
#endif                                  /* NT */
   return tally;
   }


#if HAVE_LIBZ
/*
 * Read a long string in shorter parts from a compressed file.
 * (Standard read may not handle long strings.)
 */
word gzlongread(char *s, int width, word len, FILE *fd)
{
   tended char *ts = s;
   word tally = 0;
   word n = 0;

#ifdef NT_FIXFTELL
   /*
    * Under NT, ftell() used in Icon where() returns bad answers
    * after a wlongread().  We work around it here by fseeking after fread.
    *
    * Update (Feb/2017): This seems to have the opposite effect on newer
    * systems, i.e. it breaks ftell rather than fixing it.
    * We are keeping it under a special symbol and will only
    * be turned on if it is asked for explicitly.
    */
   word pos = ftell(fd);
#endif                                  /* NT_FIXFTELL */

#if defined(XWindows) && !defined(MacOS)
   if (isatty(fileno(fd))) wflushall();
#endif                                  /* XWindows && !MacOS */

   while (len > 0) {
      n = gzread((gzFile)fd,ts, width * ((int)((len < MaxIn) ? len : MaxIn)));
      if (n <= 0) {
#ifdef NT_FIXFTELL
         gzseek((gzFile)fd, pos + tally, SEEK_SET);
#endif                                  /* NT_FIXFTELL */
         return tally;
         }
      tally += n;
      ts += n;
      len -= n;
      }
#ifdef NT_FIXFTELL
   gzseek((gzFile)fd, pos + tally, SEEK_SET);
#endif                                  /* NT_FIXFTELL */
   return tally;
   }

#endif                                  /* HAVE_LIBZ */



/*
 * Print string referenced by descriptor d. Note, d must not move during
 *   a garbage collection.
 */

int putstr(register FILE *f, dptr d)
   {
   register char *s;
   register word l;
   l = StrLen(*d);
   if (l == 0)
      return  Succeeded;
   s = StrLoc(*d);

   if (checkOpenConsole(f, s)) return Succeeded;

#if VMS
   /*
    * This is to get around a bug in VMS C's fwrite routine.
    */
   {
      int i;
      for (i = 0; i < l; i++)
         if (putc(s[i], f) == EOF)
            break;
      if (i == l)
         return Succeeded;
      else
         return Failed;
   }
#else                                   /* VMS */
   if (longwrite(s,l,f) < 0)
      return Failed;
   else
      return Succeeded;
#endif                                  /* VMS */
   }

/*
 * Wait for input to become available on fd, with timeout of t ms.
 */
int iselect(int fd, int t)
   {

#ifdef PosixFns
   struct timeval tv;
   fd_set fds;
   tv.tv_sec = t/1000;
   tv.tv_usec = (t % 1000) * 1000;
   FD_ZERO(&fds);
   FD_SET(fd, &fds);
   return select(fd+1, &fds, NULL, NULL, &tv);
#else                                   /* PosixFns */
   return -1;
#endif                                  /* PosixFns */

   }

/*
 * idelay(n) - delay for n milliseconds
 */
int idelay(int n)
   {
   if (n == 0) return Succeeded; /* delay < 0 = no delay */
#ifdef Concurrent
   if (n < 0){  /* delay < 0 = block the current thread */
      CURTSTATE();
      DEC_NARTHREADS;
      sem_wait(curtstate->c->semp);             /* block this thread */
      INC_NARTHREADS_CONTROLLED;
      return Succeeded;
      }
#endif                                  /* Concurrent */

/*
 * The following code is operating-system dependent [@fsys.01].
 */
#if VMS
   delay_vms(n);
   return Succeeded;
#endif                                  /* VMS */

#if UNIX
   {
   struct timeval t;
#if defined(KbhitPoll) || defined(KbhitIoctl)
   struct pollfd fd_stdin;
   fd_stdin.fd = fileno(stdin);
   fd_stdin.events = POLLIN;
   poll(&fd_stdin, 1, n);
#else                                   /* KbhitPoll || KbhitIoctl */
   t.tv_sec = n / 1000;
   t.tv_usec = (n % 1000) * 1000;
   DEC_NARTHREADS;
   select(1, NULL, NULL, NULL, &t);
   INC_NARTHREADS_CONTROLLED;
#endif                                  /* KbhitPoll || KbhitIoctl */
   return Succeeded;
   }
#endif                                  /* UNIX */

#if MSDOS
#if NT
   DEC_NARTHREADS;
   Sleep(n);
   INC_NARTHREADS_CONTROLLED;
   return Succeeded;
#else                                   /* NT */
   return Failed;
#endif                                  /* NT */
#endif                                  /* MSDOS */

#if PORT || MVS || VM
   return Failed;
#endif                                  /* PORT || ... */

   /*
    * End of operating-system dependent code.
    */
   }

#ifdef Network

/*
 * parsing the url, separate scheme, host, port, path parts
 * the function calling it allocate space for variables scheme,
 * host, port, and path.
*/

void parse_url(char *url, char *scheme, char *host, char *port, char *path)
{
   char *slash, *colon;
   char *delim;
   char turl[MAXPATHLEN]; /* MAXPATHLEN = 1024 in sys/param.h */
   char *t;
   int NOHOST = 0;

   /* All operations on turl so as not to mess contents of url */

   strcpy(turl, url);

   delim = "://";

   if ((colon = strstr(turl, delim)) == NULL) {
      if ( *turl == '/' ) {
         strcpy(scheme, "file");
         NOHOST = 1;
         t = turl + 1;
      }
      else {
         strcpy(scheme, "http");
         t = turl;
      }
   }
   else {
      *colon = '\0';
      strcpy(scheme, turl);
      if ( strcasecmp(scheme, "file") == 0 )
         NOHOST = 1;
      t = colon + strlen(delim);
   }

   /* Now t points to the beginning of host name */

   if ((slash = strchr(t, '/')) == NULL) {
      /* If there isn't even one slash, the path must be empty */
      if ( NOHOST == 0 ) {
         strcpy(host, t);
         strcpy(path, "/");
      }
      else {
         host = NULL;
         strcpy(path, "/");
         strcat(path, t);
      }
   }
   else {
      if ( NOHOST == 0 ) {
         strcpy(path, slash);
         *slash = '\0'; /* Terminate host name */
         strcpy(host, t);
      }
      else {
         strcpy(path, "/");
         strcat(path, t);
         host = NULL;
      }
   }

   /* Check if the hostname includes ":portnumber" at the end */

   if ( NOHOST == 0 ) {
      if ((colon = strchr(host, ':')) == NULL)
         strcpy(port, "http");
      else {
         *colon = '\0';
         if (isdigit(colon[1]))
           strcpy(port, colon + 1);
         else {
            /*
             * : with no number following (site:/file) denotes the default port
             */
            strcpy(scheme, "http");
            }
      }
   }
}

void myhandler(int i)
{
fprintf(stderr, "I am handling things by not handling them\n");
}

/*
 * urlopen opens a local file or a remote file depending on the url input.
 * It checks the http_proxy environment variable. If it is set, then sending
 * the request to the proxy server for the remote file, otherwise, only support
 * sending the http request to the remote http server for retrieving the file
 * at the remote site.
 */

int urlopen(char *url, int flag, struct netfd *retval)
{
   char request[MAXPATHLEN + 35];
   char scheme[50], host[MAXPATHLEN], path[MAXPATHLEN];
   char *proxy, proxybuf[256];
   char* port[MAXPATHLEN];
   int s, rv;
   int file_flag = 0;
   struct addrinfo *res0, *res;

   if ( strncasecmp(url, "file:", 5) == 0 )
      file_flag = 1;
   if (getenv_r("http_proxy", proxybuf, 255)==0)
      proxy=proxybuf;
   else
      proxy=NULL;

   if (proxy == NULL || file_flag ) {
      parse_url(url, scheme, host, port, path);

#ifdef DEBUG
      fprintf(stderr, "URL scheme = %s\n", scheme);
      fprintf(stderr, "URL host = %s\n", host);
      fprintf(stderr, "URL port = %s\n", port);
      fprintf(stderr, "URL path = %s\n", path);
#endif

      if (strcasecmp(scheme, "http") != 0 && strcasecmp(scheme, "file") != 0) {
         fprintf(stderr, "httpget cannot operate on %s URLs without a proxy\n", scheme);
         return -1;
      }
   }
   else {
      parse_url(proxy, scheme, host, port, path);
   }

   if ( strcasecmp(scheme, "file") != 0 ) {
      /* Find out the IP address */
      res0 = uni_getaddrinfo(host, port, SOCK_T_STREAM, AF_INET);
      if (!res0)
        return NULL;

      s = -1;
      for (res = res0; res; res = res->ai_next) {
        s = socket(res->ai_family, res->ai_socktype,
                   res->ai_protocol);
        if (s >= 0)
          break;  /* okay we got one */
      }

      if (s < 0) {
        // failed to create a socket to any of the resloved names
        freeaddrinfo(res0);
        set_syserrortext(errno);
        return -3;
      }

      signal(SIGALRM, myhandler);
      alarm(5);
      if (connect(s, res->ai_addr, res->ai_addrlen) == -1) {
         alarm(0);
         if (errno != EINTR) { /* if not just a timeout, print an error */
            freeaddrinfo(res0);
            set_syserrortext(errno);
            //perror("httpget: connect()");
            }
         close(s);
         s = -1;
         return -4;
      }
      alarm(0);

      if (proxy) {
         if ( flag == BODY_ONLY ) sprintf(request, "GET %s\r\n", url);
         else if ( flag == HEADER_ONLY )
            sprintf(request, "HEAD %s HTTP/1.0\r\n", url);
      }
      else {
         if ( flag == BODY_ONLY ) sprintf(request, "GET %s\r\n", path);
         else if ( flag == HEADER_ONLY )
            sprintf(request, "HEAD %s HTTP/1.0\r\n", path);
      }

      strcat(request, "Accept: */*\r\n\r\n");

      write(s, request, strlen(request));

      retval->flag = HTTP_FLAG;
   }
   else {
      if ( (s = open(path, O_RDONLY)) == -1 ) {
         fprintf(stderr, "file open error: %s\n", strerror(errno));
         return -5;
      }
      retval->flag = FILE_FLAG;
   }

   retval->s = s;

   return 0; /* success */
}


/*
 * netopen calls urlopen and change the file descriptor or socket ID into
 * the FILE *.
*/

FILE * netopen(char *url, char *type)
{
   struct netfd temp;
   FILE *fp;
   int retval;

   if ( (retval = urlopen(url, BODY_ONLY, &temp)) < 0 ) {
      fprintf(stderr, "netopen: urlopen(%s) failed with error code: %d\n", url,
                  retval);
      return NULL;
   }

   fp = fdopen(temp.s, type);
   return (fp);
}

/*
 * Open the socket for the host specified in the url using the port specified
 * or using 80 as default. Return FILE * associated with the opened socket ID.
*/

FILE *socketopen(char *url, char *type)
{
   FILE *fp;
   char *host, *colon, *port;
   char turl[MAXPATHLEN];
   int s;
   struct addrinfo *res0, *res;

   strcpy(turl, url);

/* parsing the url to get host name and port number */

   if ( (colon = strchr(turl, ':')) != NULL ) {
      *colon = '\0';
      host = colon + 1;
   }
   else {
      fprintf(stderr, "no host name specified\n");
      return NULL;
   }

   if ( (colon = strchr(host, ':')) != NULL ) {
      *colon = '\0';
      port = colon + 1;
   }
   else
      port = "http";

   /* Find out the IP address */
   res0 = uni_getaddrinfo(host, port, SOCK_T_STREAM, AF_INET);
   if (!res0)
     return NULL;

   s = -1;
   for (res = res0; res; res = res->ai_next) {
     s = socket(res->ai_family, res->ai_socktype,
                res->ai_protocol);
     if (s >= 0)
       break;  /* okay we got one */
   }

   if (s < 0) {
     // failed to create a socket to any of the resloved names
     freeaddrinfo(res0);
     set_syserrortext(errno);
     return NULL;
   }


   if (connect(s, res->ai_addr, res->ai_addrlen) == -1) {
      freeaddrinfo(res0);
      set_syserrortext(errno);
      return NULL;
   }

   freeaddrinfo(res0);
   fp = fdopen(s, "r+");

   return (fp);
}


/*
 *  parse the http header information
*/

void parse_token (char *s, struct http_stat *buf)
{
   char *tmp;

   tmp = strchr(s, ':');

   if (tmp == NULL) {
      return;
      }
   *tmp++ = '\0'; /* past : */
   if (isspace(*tmp)) tmp++; /* past space past : */
   if (tmp[strlen(tmp)-1] == '\015') /* truncate trailing carriage return */
      tmp[strlen(tmp)-1] = '\0';

   if ( strcasecmp (s, "server") == 0 ) {
      buf->server = strdup(tmp);
      }
   else if ( strcasecmp(s, "location") == 0 )
      buf->location = strdup(tmp);
   else if ( strcasecmp(s, "content-type") == 0 )
      buf->type = strdup(tmp);
   else if ( strcasecmp(s, "date") == 0 )
      buf->date = strdup(tmp);
   else if ( strcasecmp(s, "last-modified") == 0 )
      buf->last_mod = strdup(tmp);
   else if ( strcasecmp(s, "expires") == 0 )
      buf->exp_date = strdup(tmp);
   else if ( strcasecmp(s, "content-length") == 0 )
      buf->length = atoi(tmp);
   else
      {};
/*  fprintf(stderr, "This info is not collected: %s\n", s);     */
}

/*
 * parsing the status line of the http return header.
*/

void parse_statline ( char *s, struct http_stat *buf)
{
   char *tmp;
   int scode;

   tmp = strchr (s, ' ');
   tmp ++;
   scode = atoi (tmp);

   switch ( scode ) {
      case 200:
         buf->scode = OK;
         break;
      case 201:
        buf->scode = CREATED;
        break;
      case 202:
         buf->scode = ACCEPTED;
         break;
      case 204:
         buf->scode = NOCONTENT;
         break;
      case 301:
         buf->scode = MV_PERM;
         break;
      case 302:
         buf->scode = MV_TEMP;
         break;
      case 304:
         buf->scode = NOT_MOD;
         break;
      case 400:
         buf->scode = BAD;
         break;
      case 401:
         buf->scode = UNAUTH;
         break;
      case 403:
         buf->scode = FORB;
         break;
      case 404:
         buf->scode = NOTFOUND;
         break;
      case 500:
         buf->scode = SERERROR;
         break;
      case 501:
         buf->scode = NOT_IMPL;
         break;
      case 502:
         buf->scode = BADGATE;
         break;
      case 503:
         buf->scode = UNAVAIL;
         break;
      default:
         printf("Not valid code\n");
         break;
   }
}

/*
     Upon successful completion a value of 0 is returned.  Other-
     wise, a negative value is returned and errno is set to indicate
     the error.
*/

int hstat (int sd, struct http_stat *buf )
{
   char temp[BUFLEN+1];
   int  bytes;
   char *str = NULL;
   char *ptr;

   /* initialize buf structure */

   buf->location = NULL;
   buf->server = NULL;
   buf->type = NULL;
   buf->date = NULL;
   buf->last_mod = NULL;
   buf->exp_date = NULL;
   buf->length = 0;

/* read in whole header and store it in a buffer pointed by str. */

   while ((bytes = read(sd, temp, BUFLEN)) != 0) {
      temp[bytes] = '\0';
      if ( str == NULL ) {
         if ( (str = malloc(bytes) ) == NULL ) {
            fprintf(stderr, "malloc fail: %s \n", strerror(errno));
            return -1;
         }
         strcat (str, temp);
      }
      else {
         if ( (str = realloc (str, strlen(str)+bytes+1) ) == NULL ) {
            fprintf(stderr, "realloc fail: %s \n", strerror(errno));
            return -2;
         }
         strcat (str, temp);
      }
   }

/* parse the buffer pointed by str, line by line using the delimiter '\n' */

   if ( (ptr = strtok (str, "\n") )== NULL ) {
      /* fprintf(stderr, "empty header, %d bytes\n", bytes); */
      return  -3;
   }
   else
      parse_statline (ptr, buf);

   while ( (ptr = strtok (NULL, "\n")) != NULL )
      parse_token (ptr, buf);

   free(str);
   return 0;
}

/*
     Upon successful completion a value of 0 is returned.  Other-
     wise, a value of -1 is returned and errno is set to indicate
     the error. The file status information is saved in the structure
     buf.
*/

int netstatus (char *url, struct netstat *buf)
{
   struct netfd temp;
   int retval;
   int rel;

   if ( (rel = urlopen(url, HEADER_ONLY, &temp)) < 0 ) {
      fprintf(stderr, "netstatus: urlopen(%s) failed with return value: %d\n",
                url, rel) ;
      return -1;
   }

   switch (temp.flag) {
      case FILE_FLAG:
         buf->flag = FILE_FLAG;
         retval = fstat (temp.s, &(buf->u.fbuf) );
         break;

      case HTTP_FLAG:
         buf->flag = HTTP_FLAG;
         retval = hstat (temp.s, &(buf->u.hbuf) );
         break;
   }

   close (temp.s);
   return retval;
}
#endif                                  /* Network */

#if NT
struct b_cons *LstTmpFiles;
void closetmpfiles()
{
   while (LstTmpFiles) {
      struct b_file *fp = Blk(LstTmpFiles->data,File);
      if (fp->status & (Fs_Read | Fs_Write)) {
         fclose(fp->fd.fp);
         fp->status = 0;
         }
      remove(StrLoc(fp->fname));
      LstTmpFiles = (struct b_cons *)(LstTmpFiles->next);
      }
}

/*
 * tmpfile() from Mingw32 no longer works under Vista.
 */
FILE *mstmpfile()
{
   char *temp;
   FILE *f;

   if ((temp = _tempnam(NULL, "uni")) == NULL)
      return NULL;

   if ((f = fopen(temp, "w+b")) == NULL) {
      free(temp);
      return NULL;
      }
   free(temp);
   return f;
}
#endif                                  /* NT */

// FIXME: This is no longer needed on Windows with recent APIs
#ifdef DROPNTGCC
/* libc replacement functions for win32.

Copyright (C) 1992, 93 Free Software Foundation, Inc.

This library is free software; you can redistribute it and/or
modify it under the terms of the GNU Library General Public
License as published by the Free Software Foundation; either
version 2 of the License, or (at your option) any later version.

This library is distributed in the hope that it will be useful,
but WITHOUT ANY WARRANTY; without even the implied warranty of
MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the GNU
Library General Public License for more details.

You should have received a copy of the GNU Library General Public
License along with this library; if not, write to the Free Software
Foundation, Inc., 59 Temple Place - Suite 330, Boston, MA 02111-1307, USA.  */

/*
  This does make sense only under WIN32.
  Functions:
    - popen() rewritten
    - pclose() rewritten
    - stat() wrapper for _stat(), removing trailing slashes
  */

struct _popen_elt {
  FILE *f;                      /* File stream returned */
  HANDLE hp;                    /* Handle of associated process */
  struct _popen_elt *next;      /* Next list element */
};

static struct _popen_elt _z = { NULL, 0, &_z };
static struct _popen_elt *_popen_list = &_z;

FILE *popen (const char* cmd, const char *mode)
{
  STARTUPINFO si;
  PROCESS_INFORMATION pi;
  SECURITY_ATTRIBUTES sa = { sizeof(SECURITY_ATTRIBUTES), NULL, TRUE };
  FILE *f = NULL;
  int fno, i;
  HANDLE child_in, child_out;
  HANDLE father_in, father_out;
  HANDLE father_in_dup, father_out_dup;
  HANDLE current_in, current_out;
  HANDLE current_pid;
  int binary_mode;
  char *new_cmd, *app_name = NULL;
  char *p, *q;
  struct _popen_elt *new_process;
  char pname[PATH_MAX], *fp;
  char *suffixes[] = { ".bat", ".cmd", ".com", ".exe", NULL };
  char **s;
  int go_on;

  /*
   * Look for the application name along the PATH,
   * and decide to prepend "%COMSPEC% /c " or not to the command line.
   * Do nothing for the moment.
   */

  /* Another way to do that would be to try CreateProcess first without
     invoking cmd, and look at the error code. If it fails because of
     command not found, try to prepend "cmd /c" to the cmd line.
     */

  /* Look for the application name */
  for (p = (char *)cmd; *p && isspace(*p); p++);
  if (*p == '"') {
    q = ++p;
    while(*p && *p != '"') p++;
    if (*p == '\0') {
      fprintf(stderr, "popen: malformed command (\" not terminated)\n");
      return NULL;
    }
  }
  else
    for (q = p; *p && !isspace(*p); p++);
  /* q points to the beginning of appname, p to the last + 1 char */
  if ((app_name = malloc(p - q + 1)) == NULL) {
    fprintf(stderr, "xpopen: malloc(app_name) failed.\n");
    return NULL;
  }
  strncpy(app_name, q, p - q );
  app_name[p - q] = '\0';
  pname[0] = '\0';

  /* Looking for appname on the path */
  for (s = suffixes, go_on = 1; go_on; *s++) {
    if (SearchPath(NULL,        /* Address of search path */
                   app_name,    /* Address of filename */
                   *s,          /* Address of extension */
                   PATH_MAX,    /* Size of destination buffer */
                   pname,       /* Address of destination buffer */
                   &fp)         /* File part of app_name */
      != 0) {
      new_cmd = strdup(cmd);
      free(app_name);
      app_name = strdup(pname);
      break;
    }
    go_on = (*s != NULL);
  }
  if (go_on == 0) {
    /* the app_name was not found */
    char tmpbuf[256];
    int tmpsize;
    if (getenv_r("COMSPEC", tmpbuf, 255)==0)
      tmpsize=strlen(tmpbuf);
    else
      tmpsize=0;

    new_cmd = malloc(tmpsize+4+strlen(cmd)+1);
    sprintf(new_cmd, "%s /c %s",tmpbuf, cmd);
    free(app_name);
    app_name = NULL;
  }
  else {
  }

  current_in = GetStdHandle(STD_INPUT_HANDLE);
  current_out = GetStdHandle(STD_OUTPUT_HANDLE);
  current_pid = GetCurrentProcess();
  ZeroMemory( &si, sizeof(STARTUPINFO) );
  si.cb = sizeof(STARTUPINFO);
  si.dwFlags = STARTF_USESTDHANDLES | STARTF_USESHOWWINDOW;
  si.wShowWindow = SW_HIDE;

  if (strchr(mode, 'b'))
    binary_mode = _O_BINARY;
  else
    binary_mode = _O_TEXT;

  /* Opening the pipe for writing */
  if (strchr(mode, 'w')) {
    binary_mode |= _O_WRONLY;
    if (CreatePipe(&child_in, &father_out, &sa, 0) == FALSE) {
      return NULL;
    }
    si.hStdInput = child_in;
    si.hStdOutput = GetStdHandle(STD_OUTPUT_HANDLE);
    si.hStdError = GetStdHandle(STD_ERROR_HANDLE);

    if (DuplicateHandle(current_pid, father_out,
                        current_pid, &father_out_dup,
                        0, FALSE, DUPLICATE_SAME_ACCESS) == FALSE) {
      return NULL;
    }
    CloseHandle(father_out);
    fno = _open_osfhandle((word)father_out_dup, binary_mode);
    f = _fdopen(fno, mode);
    i = setvbuf( f, NULL, _IONBF, 0 );
  }
  /* Opening the pipe for reading */
  else if (strchr(mode, 'r')) {
    binary_mode |= _O_RDONLY;
    if (CreatePipe(&father_in, &child_out, &sa, 0) == FALSE) {
      return NULL;
    }
    si.hStdInput = GetStdHandle(STD_INPUT_HANDLE);
    si.hStdOutput = child_out;
    si.hStdError = GetStdHandle(STD_ERROR_HANDLE);
    if (DuplicateHandle(current_pid, father_in,
                        current_pid, &father_in_dup,
                        0, FALSE, DUPLICATE_SAME_ACCESS) == FALSE) {
      fprintf(stderr, "popen: error DuplicateHandle father_in\n");
      return NULL;
    }
    CloseHandle(father_in);
    fno = _open_osfhandle((word)father_in_dup, binary_mode);
    f = _fdopen(fno, mode);
    i = setvbuf( f, NULL, _IONBF, 0 );
  }
  else {
    return NULL;
  }

  /* creating child process */
  if (CreateProcess(app_name,   /* pointer to name of executable module */
                    new_cmd,    /* pointer to command line string */
                    NULL,       /* pointer to process security attributes */
                    NULL,       /* pointer to thread security attributes */
                    TRUE,       /* handle inheritance flag */
                    CREATE_NEW_CONSOLE,         /* creation flags */
                    NULL,       /* pointer to environment */
                    NULL,       /* pointer to current directory */
                    &si,        /* pointer to STARTUPINFO */
                    &pi         /* pointer to PROCESS_INFORMATION */
                  ) == FALSE) {
    return NULL;
  }

   /* Only the process handle is needed */
  if (CloseHandle(pi.hThread) == FALSE) {
    fprintf(stderr, "popen: error closing thread handle\n");
    return NULL;
  }

  if (new_cmd) free(new_cmd);
  if (app_name) free(app_name);

#if 0
  /* This does not seem to make sense for console apps */
  while (1) {
    i = WaitForInputIdle(pi.hProcess, 5); /* Wait 5ms  */
    if (i == 0xFFFFFFFF) {
      fprintf(stderr, "popen: process can't initialize\n");
      return NULL;
    }
    else if (i == WAIT_TIMEOUT)
      fprintf(stderr, "popen: warning, process still not initialized\n");
    else
      break;
  }
#endif

  /* Add the pair (f, pi.hProcess) to the list */
  if ((new_process = malloc(sizeof(struct _popen_elt))) == NULL) {
    fprintf (stderr, "popen: malloc(new_process) error\n");
    return NULL;
  }
  /* Saving the FILE * pointer, access key for retrieving the process
     handle later on */
  new_process->f = f;
  /* Closing the unnecessary part of the pipe */
  if (strchr(mode, 'r')) {
    CloseHandle(child_out);
  }
  else if (strchr(mode, 'w')) {
    CloseHandle(child_in);
  }
  /* Saving the process handle */
  new_process->hp = pi.hProcess;
  /* Linking it to the list of popen() processes */
  new_process->next = _popen_list;
  _popen_list = new_process;

  return f;

}

#if defined(OLD_NTGCC) && (__GNUC__ < 3)
int pclose (FILE * f)
{
  struct _popen_elt *p, *q;
  long exit_code;

  /* Look for f is the access key in the linked list */
  for (q = NULL, p = _popen_list;
       p != &_z && p->f != f;
       q = p, p = p->next);

  if (p == &_z) {
    fprintf(stderr, "pclose: error, file not found.");
    return -1;
  }

  /* Closing the FILE pointer */
  fclose(f);

  /* Waiting for the process to terminate */
  if (WaitForSingleObject(p->hp, INFINITE) != WAIT_OBJECT_0) {
    fprintf(stderr, "pclose: error, process still active\n");
    return -1;
  }

  /* retrieving the exit code */
  if (GetExitCodeProcess(p->hp, &exit_code) == 0) {
    fprintf(stderr, "pclose: can't get process exit code\n");
    return -1;
  }

  /* Closing the process handle, this will cause the system to
     remove the process from memory */
  if (CloseHandle(p->hp) == FALSE) {
    fprintf(stderr, "pclose: error closing process handle\n");
    return -1;
  }

  /* remove the elt from the list */
  if (q != NULL)
    q->next = p->next;
  else
    _popen_list = p->next;
  free(p);

  return exit_code;
}
#endif                                  /* defined(OLD_NTGCC) && (__GNUC__ < 3) */
#endif

#ifdef PseudoPty
void ptclose(struct ptstruct *ptStruct)
{
   int status;
   if (ptStruct == NULL)
      return;  /* structure is NULL, nothing to do */

#if NT
   CloseHandle(ptStruct->master_read);
   CloseHandle(ptStruct->master_write);
#else                                   /* NT */
   /* close the master and slave file descriptors */
   if (ptStruct->master_fd >= 0)
      close(ptStruct->master_fd);
   if (ptStruct->slave_fd >= 0)
      close(ptStruct->slave_fd);
   /*
    * Terminate the child process, if there is one.  ptopen() fails before
    * it forks with slave_pid at -1, and kill() of 0 or -1 would kill this
    * process's whole group, or every process it may signal.
    */
   if (ptStruct->slave_pid > 0) {
      waitpid(ptStruct->slave_pid,&status,WNOHANG);
      kill(ptStruct->slave_pid,SIGKILL);
      }
#endif                                  /* NT */
   /* free the space allocated for the structure */
   free(ptStruct);
   return;
}

#define EXITERROR(P) { ptclose(P); return NULL; }

struct ptstruct *ptopen(char *command)
{
   char **av;
#if defined(MacOS) || defined(FreeBSD) || defined(OpenBSD)
   char *tmps;
#endif                                  /* MacOS || FreeBSD */
#if NT
   HANDLE hOutputReadMaster,hOutputRead,hOutputWrite;
   HANDLE hInputWriteMaster,hInputRead,hInputWrite;
   HANDLE hIOTmp;
   HANDLE hStdIn = NULL;
   SECURITY_ATTRIBUTES sa;
   PROCESS_INFORMATION pi;
   STARTUPINFO si;
#endif                                  /* NT */

   /* allocating new ptstruct */
   struct ptstruct *newPtStruct =
      (struct ptstruct *)malloc(sizeof(struct ptstruct));
   if (newPtStruct == NULL) {
      EXITERROR(newPtStruct);
      }
   strcpy(newPtStruct->slave_command, command);
#if !NT
   /* nothing is open and there is no child yet, for ptclose() */
   newPtStruct->master_fd = newPtStruct->slave_fd = -1;
   newPtStruct->slave_pid = -1;
#endif                                  /* !NT */

   CmdParamToArgv(command, &av, 0);
   /*
    * Maybe need to conduct a path search for av[0], augment
    * command string with path if found; fail if not found.
    */

#if NT
   /* Set up the security attributes struct. */
   sa.nLength= sizeof(SECURITY_ATTRIBUTES);
   sa.lpSecurityDescriptor = NULL;
   sa.bInheritHandle = TRUE;

   /* Create the child output pipe */
   if(!CreatePipe(&newPtStruct->master_read,&hOutputWrite,&sa,0)) {
      EXITERROR(newPtStruct);
      }

   if (!CreatePipe(&hInputRead,&newPtStruct->master_write,&sa,0)) {
      EXITERROR(newPtStruct);
      }

   /* Set up the start up info struct. */
   ZeroMemory(&si,sizeof(STARTUPINFO));
   si.cb = sizeof(STARTUPINFO);
   si.dwFlags = STARTF_USESTDHANDLES;
   si.hStdOutput = hOutputWrite;
   si.hStdInput  = hInputRead;
   si.hStdError  = hOutputWrite;

   /* Launch the process that you want to redirect */
   if (!CreateProcess(NULL,newPtStruct->slave_command,NULL,NULL,TRUE,
                      CREATE_NEW_CONSOLE,NULL,NULL,&si,&pi)) {
      EXITERROR(newPtStruct);
      }

   /* Set global child process handle to cause threads to exit. */
   newPtStruct->slave_pid = pi.hProcess;

#else                                   /* NT */

  /* open master pty file descriptor */
#ifdef SUN
   if((newPtStruct->master_fd=open("/dev/ptmx",O_RDWR|O_NONBLOCK)) == -1) {
      EXITERROR(newPtStruct);
      }
#else                                   /* SUN */
   /*
    * FreeBSD's posix_openpt() takes only O_RDWR, O_NOCTTY and O_CLOEXEC,
    * and fails with EINVAL for O_NONBLOCK, so that is set afterwards.
    */
   if((newPtStruct->master_fd=posix_openpt(O_RDWR)) == -1) {
      EXITERROR(newPtStruct);
      }
   {
   int flags = fcntl(newPtStruct->master_fd, F_GETFL);
   if (flags == -1 ||
       fcntl(newPtStruct->master_fd, F_SETFL, flags | O_NONBLOCK) == -1) {
      EXITERROR(newPtStruct);
      }
   }
#endif                                  /* SUN */

   /* change permissions of slave pty to correspond with the master pty */
   if(grantpt(newPtStruct->master_fd) == -1) {
      EXITERROR(newPtStruct);
      }

   /* unlock the slave pty file descriptor before opening it */
   if(unlockpt(newPtStruct->master_fd) == -1) {
      EXITERROR(newPtStruct);
      }

   /*
    * determine the filename of the slave pty associated with
    * the already opened master pty
    */
#ifdef SUN
   if(ttyname_r(newPtStruct->master_fd,newPtStruct->slave_filename,
                      sizeof(newPtStruct->slave_filename)) != 0) {
#else                                   /* SUN */
#if defined(MacOS) || defined(FreeBSD) || defined(OpenBSD)
   if (((tmps = ptsname(newPtStruct->master_fd)) == NULL) ||
      (strlen(tmps) > sizeof(newPtStruct->slave_filename)-1) ||
      (!strcpy(newPtStruct->slave_filename, tmps))){
#else                                   /* MacOS || FreeBSD */
   if(ptsname_r(newPtStruct->master_fd,newPtStruct->slave_filename,
                sizeof(newPtStruct->slave_filename)) != 0) {
#endif                                  /* MacOS || FreeBSD */
#endif                                  /* SUN */
      EXITERROR(newPtStruct);
      }

   /* finally open the slave pty file descriptor */
   if((newPtStruct->slave_fd=open(newPtStruct->slave_filename,
                                  O_RDWR)) == -1) {
      EXITERROR(newPtStruct);
      }

   /* try forking the slave process ... */
   if ((newPtStruct->slave_pid = fork()) == -1) {
      EXITERROR(newPtStruct);
      }
   else if(newPtStruct->slave_pid == 0) {
      /*
       * The child: if it cannot run the command it must exit, not return
       * to go on running the program beside its parent.
       */
      /* create a session id and make this process the process group leader */
      if(setsid() == -1) /* was setpgid */
         _exit(127);
      /*
       * dup standard file descriptors to be associated with pseudo terminal */
      if(dup2(newPtStruct->slave_fd,0) == -1 ||
         dup2(newPtStruct->slave_fd,1) == -1 ||
         dup2(newPtStruct->slave_fd,2) == -1)
         _exit(127);

      /* attempt to execute the command slave process */
      execve(av[0], av, NULL);
      _exit(127);
      }
#endif                                  /* NT */

  return newPtStruct;
#undef EXITERROR

}

/*
 * ptgetstrt() - pseudo-pty getstr with timeout.  Actually, read() does not
 * have a timeout, not sure this should either. I guess timeout is optional.
 * Returns -1 for various (unfortunate) errors: bad parameters, bad
 * master file descriptor, no bytes read ...  probably needs finer-grained
 * error reporting.
 */
int ptgetstrt(char *buffer, const int bufsiz, struct ptstruct *ptStruct,
              unsigned long waittime, int longread)
   {
   int tot_bytes_read=0, wait_fd, i=0, ret=0, premstop=0;
#if NT
   long bytes_read=0;
#else
   int bytes_read=0;
   fd_set rd_set;
   struct timeval timeout, *timeoutp = NULL;
#endif

   if(buffer == NULL || ptStruct == NULL) {
      return -1;
      }

#if !NT

   /* clear the buffer */
   memset(buffer, '\0', bufsiz);

   if (!longread) {
      timeout.tv_sec  = waittime / 1000000L;
      timeout.tv_usec = waittime % 1000000L;
      timeoutp = &timeout;
      }

   /* set the wait file descriptor for use with select */
   wait_fd = ptStruct->master_fd+1;

   /* set file descriptor sets for reading with select */
   FD_ZERO(&rd_set);
   if (ptStruct->master_fd > -1) {
      FD_SET(ptStruct->master_fd,&rd_set);
      }
   else {
      return -1;
      }

  /*
   * if select returns without any errors and
   * if the characters are available to read from input ...
   */
#endif                                  /* NT */

#if NT
   /* clear the buffer */
   ZeroMemory(buffer,bufsiz);
   if(WaitForSingleObject(ptStruct->master_read,waittime) != WAIT_FAILED) {
#else                                   /* NT */

   if((ret=select(wait_fd,&rd_set,NULL,NULL,timeoutp)) > 0
      && FD_ISSET(ptStruct->master_fd,&rd_set) ) {

#endif                                  /* NT */

      while(!premstop && tot_bytes_read < bufsiz) {

         /*
          * Read a byte. See if we have a newline.  Probably needs to
          * be rewritten to try for multiple bytes.
          */
#if NT
         if ((ret=ReadFile(ptStruct->master_read,&buffer[i],1,
                          &bytes_read,NULL)) != 0) {
#else                                   /* NT */
         if ((bytes_read=read(ptStruct->master_fd,&buffer[i],1)) > 0) {
#endif                                  /* NT */

             if(!longread && buffer[i] == '\n') {
                if (buffer[i-1] == '\r') {
                   tot_bytes_read--;
                   }
                premstop=1;
                }
             tot_bytes_read += bytes_read;
             i++;

#if NT
#else                                   /* NT */
             FD_ZERO(&rd_set);
             FD_SET(ptStruct->master_fd,&rd_set);
#endif                                  /* NT */

             } /* if bytes read */
         else {
#if NT
            /*
             * Handle ReadFile() != 0 here. Use GetLastError().
             * Do we ever retry? Is ERROR_IO_PENDING possible?
             */
            break;
#else                                   /* NT */
            /*
             * Negative read() is an error; 0 just means wait for more.
             * But even if negative, we might just need to try again.
             */
            if ((bytes_read < 0) && (errno != EAGAIN)) {
               /* non-continuing error */
               break;
               }
            usleep(5000);
            continue;
#endif                                  /* NT */
            }
         } /* while */
         } /* if we had input before timeout */
#if NT
      else ret = -1;
      if (ret == 0)
         ret = -1;
#else                                   /* NT */
else {
   }
#endif                                  /* NT */


   /* if some bytes were read than return the number read */
   if (tot_bytes_read > 0) {
      if(!longread && premstop) tot_bytes_read--;
      return tot_bytes_read;
      }
  /* else if no bytes were read at all than return an error code */
   else if (tot_bytes_read == 0) {
      return -1;
      }
   /* else return the value returned by select */
   return ret;
   }

int ptgetstr(char *buffer, const int bufsiz, struct ptstruct *ptStruct, struct timeval *timeout)
{
   return ptgetstrt(buffer, bufsiz, ptStruct, 10000000, 0);
#if 0
  presumably subsumed above
  fd_set rd_set;
  int bytes_read=0, ret=0, wait_fd, i=0, sel_ret;

  if(buffer == NULL | ptStruct == NULL | timeout == NULL)
    return -1;

  /* set the wait file descriptor for use with select */
  wait_fd = ptStruct->master_fd+1;

  /* clear the buffer */
  memset(buffer,0,sizeof(buffer));

  /* set file descriptor sets for reading with select */
  FD_ZERO(&rd_set);
  if(ptStruct->master_fd > -1)
    FD_SET(ptStruct->master_fd,&rd_set);
  else
    return -1;
  /* if select returns without any errors then ... */
  /* if the characters are availabe to read from input ... */
  while((sel_ret=select(wait_fd,&rd_set,NULL,NULL,timeout)) > 0
        && FD_ISSET(ptStruct->master_fd,&rd_set)
        && bytes_read < bufsiz
        && (ret=read(ptStruct->master_fd,&buffer[i],1)) > 0) {
        bytes_read += ret;
        i++;
        FD_ZERO(&rd_set);
        FD_SET(ptStruct->master_fd,&rd_set);
  }
  if(bytes_read > 0) {
    return bytes_read;
  } else if(bytes_read == 0 && !FD_ISSET(ptStruct->master_fd,&rd_set)) {
    return -1;
  }
  return sel_ret;
#endif
}

int ptlongread(char *buffer, const int nelem, struct ptstruct *ptStruct)
{
   return ptgetstrt(buffer, nelem, ptStruct, 0, 1);
#if 0
  fd_set rd_set;
  int bytes_read=0, ret=0, wait_fd, i=0;

  /*   size_t max_read_bytes=sizeof(char)*256; */
  /* if ptystruct pointer is NULL than return with error code */
  if(ptStruct == NULL)
    return -1;

  /* set the wait file descriptor for use with select */
  wait_fd = ptStruct->master_fd+1;

  /* clear the buffer */
  memset(buffer,0,sizeof(buffer));

  /* set file descriptor sets for reading with select */
  FD_ZERO(&rd_set);
  if(ptStruct->master_fd > -1)
    FD_SET(ptStruct->master_fd,&rd_set);

  /* if select returns without any errors then ... */
  if(select(wait_fd,&rd_set,NULL,NULL,NULL) > 0) {
    /* if the characters are availabe to read from input ... */
    if(FD_ISSET(ptStruct->master_fd,&rd_set)) {
      /* read all the characters until  */
      /* 1) none are available */
      /* 2) the maximum buffer size has been reached */
      /* 3) a newline has been read */
      while((ret=read(ptStruct->master_fd,&buffer[i],1)) > 0
            && (bytes_read+=ret) < nelem)
        i++;

      /* if there was an error then return an error code */
      if( ret < 0)
        ret = -1; /* -1 indicates error reading from slave */
      else
        ret = bytes_read;
    } else {
      /* select timed out */
      ret = -2;
    }
  } else
    ret = -1; /* error occurred from select */
  return ret;
#endif
}

int ptputstr(struct ptstruct *ptStruct, char *buffer, int bufsize)
{
   long bytes_written;
   int ret=0, sel_ret;

   if (ptStruct == NULL || buffer == NULL || bufsize < 1)
      return -1;

#if NT
   if ( (WaitForSingleObject(ptStruct->master_write,0) == WAIT_FAILED) ||
       (!WriteFile(ptStruct->master_write,buffer,bufsize,&bytes_written,NULL)))
      ret = -1;
   else
      ret = bytes_written;
#else                                   /* NT */

   {
   fd_set wd_set;
   struct timeval timeout;

   timeout.tv_sec=0L;
   timeout.tv_usec=0L;

   /* set file descriptors for writing with select */
   FD_ZERO(&wd_set);
   if(ptStruct->master_fd > -1)
      FD_SET(ptStruct->master_fd,&wd_set);
   else
      return -3; /* invalid output file descriptor - return error */

   if ((sel_ret=select(ptStruct->master_fd+1,NULL,&wd_set,NULL,&timeout)) > 0){
      /* if the file descriptor is ready to write to ... */
      if(FD_ISSET(ptStruct->master_fd,&wd_set)) {
         if((bytes_written=write(ptStruct->master_fd,buffer,bufsize)) < 0)
            ret = -1; /* -1 indicates error writing to file descriptor */
         else
            ret=bytes_written;
         }
      else {
         /* select timed out */
         ret = 0; /* was -2 */
         }
      }
   else {
      ret = sel_ret; /* return value returned by select */
      }
   }

#endif                                  /* NT */
  return ret;
}

int ptputc(char c, struct ptstruct *ptStruct)
{
   return ptputstr(ptStruct, &c, 1);
}

int ptflush(struct ptstruct *ptStruct)
{
#if 0
   /* not implemented; not sure if this gobbledy gook does anything */
  fd_set rd_set;
  char temp_read;
  int wait_fd = ptStruct->slave_fd+1;
  FD_ZERO(&rd_set);
  FD_SET(ptStruct->slave_fd,&rd_set);
  if(select(wait_fd,&rd_set,NULL,NULL,NULL) > 0) {
    if(FD_ISSET(ptStruct->slave_fd,&rd_set)) {
      while(read(ptStruct->slave_fd,&temp_read,sizeof(temp_read)) > 0);
      return 0;
    } else {
      return -2;
    }
  }
#endif
  return -1;
}

#endif                                  /* PseudoPty */

FILE *finredir, *fouredir, *ferredir;

#ifdef Graphics
/*
 * Under Graphics builds, primarily wicon[tx], the use of < or > on a
 * command line overrides default behavior of using a console window.
 */
void detectRedirection()
{
#if defined(NTGCC) && (WordBits==32)
#passthru #if (__GNUC__==4) && (__GNUC_MINOR__>7)
#passthru #define stat _stat64i32
#passthru #endif
#endif                                  /* NTGCC && WordBits==32*/
   struct stat sb;
   /*
    * Look at the standard file handles and attempt to detect
    * redirection.
    */
   if (fstat(fileno(stdin), &sb) == 0) {
      if (sb.st_mode & S_IFCHR) {               /* stdin is a device */
         }
      if (sb.st_mode & S_IFREG) {               /* stdin is a regular file */
         }
      /* stdin is of size sb.st_size */
      if (sb.st_size > 0) {
         ConsoleFlags |= StdInRedirect;
         }
      }
   else {                                       /* unable to identify stdin */
      }

   if (fstat(fileno(stdout), &sb) == 0) {
      if (sb.st_mode & S_IFCHR) {               /* stdout is a device */
         }
      if (sb.st_mode & S_IFREG) {               /* stdout is a regular file */
         }
      /* stdout is of size sb.st_size */
      if (sb.st_size == 0)
         ConsoleFlags |= StdOutRedirect;
      }
   else {                                       /* unable to identify stdout */
     }
}
#endif                                  /* Graphics */

/*
 * CmdParamToArgv() - convert a command line to an argv array.  Return argc.
 * Called for both input processing (e.g. in WinMain()) and in output
 * (e.g. in mswinsystem()).  Behavior differs in that output does not
 * remove double quotes from quoted arguments, otherwise receiving process
 * (if a win32 process) would lose quotedness.
 *
 * NT quote and FINDFIRST wildcard expansion match unicon_win32_* in mlocal.c
 * (unicon_win32_cmdline_to_argv); this routine adds Graphics-related < > redirection.
 */
int CmdParamToArgv(char *s, char ***avp, int dequote)
{
   char tmp[MaxPath];
   char *t=salloc(s), *t2=t;
   int rv=0;

   *avp = malloc(2 * sizeof(char *));
   (*avp)[rv] = NULL;

#ifdef Graphics
   if (dequote)
      detectRedirection();
#endif                                  /* Graphics */

   while (*t2) {
      while (*t2 && isspace(*t2)) t2++;
      switch (*t2) {
         case '\0': break;
#ifdef Graphics
         /*
          * perform file redirection; this is for MS Windows
          * and other situations where Wiconx is launched from
          * a shell that does not process < and > characters.
          */
         case '<': case '>': {
            FILE *f;
            char c, buf[128], *t3;
            if (dequote == 0) goto skipredirect;
            c = *t2++;
            while (*t2 && isspace(*t2)) t2++;
            t3 = buf;
            while (*t2 && !isspace(*t2)) *t3++ = *t2++;
            *t3 = '\0';
            if (c == '<')
               f = fopen(buf, "r");
            else
               f = fopen(buf, "w");
            if (f == NULL) {
               fprintf(stderr, "system error: unable to redirect i/o");
               c_exit(-1);
               }
            if (c == '<') {
               finredir = f;
               ConsoleFlags |= StdInRedirect;
               }
            else {
               fouredir = f;
               ConsoleFlags |= StdOutRedirect;
               }
            break;
            }
#endif                                  /* Graphics */
         case '"': {
            char *t3, c = '\0';
            if (dequote) t3 = ++t2;                     /* skip " */
            else t3 = t2++;

            while (*t2 && (*t2 != '"')) t2++;
            if (*t2 && !dequote) t2++;
            if ((c = *t2)) {
               *t2++ = '\0';
               }
            *avp = realloc(*avp, (rv + 2) * sizeof (char *));
            (*avp)[rv++] = salloc(t3);
            (*avp)[rv] = NULL;
            if(!dequote && c) *--t2 = c;

            break;
            }
         default: {
#if NT
            FINDDATA_T fd;
#endif                                  /* NT */
            char *t3;
#ifdef Graphics
skipredirect:
#endif                                  /* Graphics */
            t3 = t2;
            while (*t2 && !isspace(*t2)) t2++;
            if (*t2)
               *t2++ = '\0';
            strcpy(tmp, t3);

#if NT
            if (!strcmp(tmp, ">") || !FINDFIRST(tmp, &fd)) {
#endif


               *avp = realloc(*avp, (rv + 2) * sizeof (char *));
               (*avp)[rv++] = salloc(t3);
               (*avp)[rv] = NULL;
#if NT
               }
            else {
               char dir[MaxPath];
               int end;
               strcpy(dir, t3);
               do {
                  end = strlen(dir)-1;
                  while (end >= 0 && dir[end] != '\\' && dir[end] != '/' &&
                        dir[end] != ':') {
                     dir[end] = '\0';
                     end--;
                     }
                  strcat(dir, FILENAME(&fd));
                  *avp = realloc(*avp, (rv + 2) * sizeof (char *));
                  (*avp)[rv++] = salloc(dir);
                  (*avp)[rv] = NULL;
                  } while (FINDNEXT(&fd));
               FINDCLOSE(&fd);
               }
#endif                                  /* NT */
            break;
            }
         }
      }
   free(t);
   return rv;
}

#if defined(HAVE_LIBPTHREAD) && (defined(Concurrent) || defined(PthreadCoswitch))

#ifndef SUN
/* from netbsd.org, under the BSD license  */
pthread_rwlock_t __environ_lock;
#endif

extern char **environ;
char *
__findenv(const char *name, int *offset);

int getenv_r(const char *name, char *buf, size_t len)
{
        int offset;
        char *result;
        int rv = -1;

        pthread_rwlock_rdlock(&__environ_lock);
        result = __findenv(name, &offset);
        if (result == NULL) {
                errno = ENOENT;
                goto out;
        }
        if (strlen(result) >= len) {
                errno = ERANGE;
                goto out;
           }
        strncpy(buf, result, len);
        rv = 0;
out:
        pthread_rwlock_unlock(&__environ_lock);
        return rv;
}

/*
 * __findenv --
 *      Returns pointer to value associated with name, if any, else NULL.
 *      Sets offset to be the offset of the name/value combination in the
 *      environmental array, for use by setenv(3) and unsetenv(3).
 *      Explicitly removes '=' in argument name.
 *
 *      This routine *should* be a static; don't use it.
 */
char *
__findenv(const char *name, int *offset)
{
        size_t len;
        const char *np;
        char **p, *c;

        if (name == NULL || environ == NULL)
                return NULL;
        for (np = name; *np && *np != '='; ++np)
                continue;
        len = np - name;
        for (p = environ; (c = *p) != NULL; ++p)
                if (strncmp(c, name, len) == 0 && c[len] == '=') {
                        *offset = p - environ;
                        return c + len + 1;
                }
        *offset = p - environ;
        return NULL;
}

#else
int
getenv_r(const char *name, char *buf, size_t len)
{
   char *buf2 = getenv(name);
   if (buf2) {
      if (strlen(buf2) >= len) {
         errno = ERANGE;
         return -1;
         }
      errno = 0;
      strcpy(buf, buf2);
      return 0;
      }
   else {
      errno = ENOENT;
      return -1;
      }
}

#endif                                  /* HAVE_LIBPTHREAD */

#ifdef MSWindows
int mswinsystem(char *s)
{
   int i, rv, j, background = 0;
   char *s2, **argv, cmd[256], prefixed[384];
   int argc;

   if (s == NULL) return -1;
   for(i=0; ((s[i] == ' ') || (s[i] == '\t')) ;i++) ;
   if (s[i] == '\0') return -1;

   s2 = strdup(s + i);
   if (s2 == NULL) return -1;

   for(j=strlen(s2)-1; j > 0 && (s2[j] == ' ' || s2[j] == '\t'); j--)
      s2[j] = '\0';

   /*
    * if it is a "background task", launch using WinExec.
    */
   if ((j>0) && (s2[j] == '&')) {
      s2[j] = '\0';
      while (s2[--j] == ' ') s2[j] = '\0';

      i = WinExec(s2, SW_SHOW);
      if ( i >= 32 ) return 0;
      return -1;
      }

   /* getenv_r returns 0 on success; route shell redirection through cmd.exe */
   if (strchr(s, '>')) {
      if (getenv_r("SystemRoot", prefixed, 384) == 0)
         strcat(prefixed, "\\System32\\");
      else
         prefixed[0] = '\0';
      strcat(prefixed, "cmd /C "); strcat(prefixed, s);
      s = prefixed;
      }


   /*
    * launch using spawnvp
    * and wait for _P_WAIT.  _P_WAIT's semantics do not seem to actually
    * work some of the time; the program is launched but we don't wait for it.
    * CmdParamToArgv() is called so as leave quoted arguments quoted, but
    * spawnvp's command name argument (redundant with argv[0]) must not
    * be quoted.
    */
      argc = CmdParamToArgv(s, &argv, 0);
      if (argv[0][0] == '\"') strcpy(cmd, argv[0]+1);
        else strcpy(cmd, argv[0]);
      if (cmd[strlen(cmd)-1] == '\"') cmd[strlen(cmd)-1] = '\0';

      rv = _spawnvp(_P_WAIT, cmd, (const char* const*) argv);
      for(i=0; i<argc; i++) free(argv[i]);
      free(argv);
      return rv;
}
#endif                                  /* MSWindows */

#if NT && defined(PosixFns)
/*
 * Winsock select() only accepts SOCKETs.  CRT-backed files (&input,
 * pipes, regular files) are waited on separately via WaitFor /
 * PeekNamedPipe, matching the Win32 PTY select path.
 */
int win_crt_selectable(unsigned int status)
{
   if (!(status & Fs_Read))
      return 0;
   if (status & (Fs_Socket | Fs_Directory
#ifdef Messaging
                 | Fs_Messaging
#endif                                  /* Messaging */
#ifdef Graphics
                 | Fs_Window
#endif                                  /* Graphics */
#ifdef PseudoPty
                 | Fs_Pty
#endif                                  /* PseudoPty */
#ifdef Dbm
                 | Fs_Dbm
#endif                                  /* Dbm */
#ifdef ISQL
                 | Fs_ODBC
#endif                                  /* ISQL */
#if HAVE_LIBSSH
                 | Fs_SSH
#endif                                  /* HAVE_LIBSSH */
#if HAVE_LIBZ
                 | Fs_Compress
#endif                                  /* HAVE_LIBZ */
#ifdef HAVE_VOICE
                 | Fs_Voice
#endif                                  /* HAVE_VOICE */
                 ))
      return 0;
   return 1;
}

/*
 * Non-zero if a CRT-backed file has input ready (or EOF).
 */
int win_crt_pending(struct b_file *fp)
{
   HANDLE h;
   DWORD n, ftype;
   FILE *f;

   if (fp == NULL || !(fp->status & Fs_Read))
      return 0;
   f = fp->fd.fp;
   if (f == NULL)
      return 0;
   if (feof(f))
      return 1;
   h = (HANDLE)_get_osfhandle(_fileno(f));
   if (h == INVALID_HANDLE_VALUE || h == (HANDLE)-1)
      return 0;
   ftype = GetFileType(h);
   if (ftype == FILE_TYPE_DISK)
      return 1;                         /* regular file: always readable */
   if (ftype == FILE_TYPE_PIPE) {
      if (PeekNamedPipe(h, NULL, 0, NULL, &n, NULL))
         return n > 0;
      return 1;                         /* broken/closed pipe => EOF ready */
      }
   /* console or other character device */
   return WaitForSingleObject(h, 0) == WAIT_OBJECT_0;
}

/*
 * Return a list of CRT files from lcs that are ready, or NULL.
 */
struct b_list *findactivecrt(struct b_list *lcs)
{
   word i, j;
   tended union block *ep;
   tended struct descrip d;

   if (lcs == NULL || lcs->size == 0)
      return NULL;
   d = nulldesc;
   ep = (union block *)(lcs->listhead);
   for ( ; BlkType(ep) == T_Lelem; ep = ep->Lelem.listnext) {
      for (i = 0; i < ep->Lelem.nused; i++) {
         struct b_file *fp;
         int status;
         j = ep->Lelem.first + i;
         if (j >= ep->Lelem.nslots)
            j -= ep->Lelem.nslots;
         if (!is:file(ep->Lelem.lslots[j]))
            continue;
         status = BlkD(ep->Lelem.lslots[j], File)->status;
         if (!win_crt_selectable(status))
            continue;
         fp = BlkD(ep->Lelem.lslots[j], File);
         if (win_crt_pending(fp)) {
            if (is:null(d)) {
               BlkLoc(d) = (union block *)alclist(0, MinListSlots);
               d.dword = D_List;
               }
            c_put(&d, &(ep->Lelem.lslots[j]));
            }
         }
      }
   if (is:null(d))
      return NULL;
   return (struct b_list *)BlkLoc(d);
}

/*
 * Put console fd into raw (or restored sane) input mode for Attrib(f,"tty=").
 * Returns 0 on success, -1 if fd is not a console or the call fails.
 */
int win_console_set_raw(int fd, int raw)
{
   static DWORD saved_in = 0, saved_out = 0;
   static int have_saved = 0;
   static int saved_fd = -1;
   HANDLE hin, hout;
   DWORD mode;

   if (fd < 0)
      return -1;
   hin = (HANDLE)_get_osfhandle(fd);
   if (hin == NULL || hin == INVALID_HANDLE_VALUE || hin == (HANDLE)-1)
      return -1;
   hout = GetStdHandle(STD_OUTPUT_HANDLE);
   if (raw) {
      if (!GetConsoleMode(hin, &mode))
         return -1;
      if (!have_saved || saved_fd != fd) {
         saved_in = mode;
         saved_out = 0;
         if (hout != NULL && hout != INVALID_HANDLE_VALUE &&
             GetConsoleMode(hout, &mode))
            saved_out = mode;
         have_saved = 1;
         saved_fd = fd;
         }
      mode = saved_in;
      mode &= ~(ENABLE_ECHO_INPUT | ENABLE_LINE_INPUT | ENABLE_PROCESSED_INPUT);
      if (!SetConsoleMode(hin, mode))
         return -1;
      if (hout != NULL && hout != INVALID_HANDLE_VALUE &&
          GetConsoleMode(hout, &mode)) {
         mode |= ENABLE_PROCESSED_OUTPUT;
#ifdef ENABLE_VIRTUAL_TERMINAL_PROCESSING
         mode |= ENABLE_VIRTUAL_TERMINAL_PROCESSING;
#endif
         SetConsoleMode(hout, mode);
         }
      return 0;
      }
   if (!have_saved || saved_fd != fd)
      return 0;
   if (!SetConsoleMode(hin, saved_in))
      return -1;
   if (hout != NULL && hout != INVALID_HANDLE_VALUE && saved_out != 0)
      SetConsoleMode(hout, saved_out);
   have_saved = 0;
   saved_fd = -1;
   return 0;
}
#endif                                  /* NT && PosixFns */

#if UNIX && defined(PosixFns)
/*
 * Save/restore termios on fd for Attrib(f, "tty=raw"|"tty=sane").
 * "sane" restores the mode saved at the last "raw" on that fd, or
 * applies cooked defaults if nothing was saved.
 */
int unix_tty_set_raw(int fd, int raw)
{
   static struct termios saved;
   static int have_saved = 0;
   static int saved_fd = -1;
   struct termios tty;

   if (fd < 0 || !isatty(fd))
      return -1;
   if (raw) {
      if (tcgetattr(fd, &tty) < 0)
         return -1;
      if (!have_saved || saved_fd != fd) {
         saved = tty;
         have_saved = 1;
         saved_fd = fd;
         }
      tty.c_lflag &= ~(ICANON | ECHO | ECHOE | ECHOK | ECHONL | ISIG | IEXTEN);
      tty.c_iflag &= ~(IXON | IXOFF | ICRNL | INLCR | IGNCR);
      tty.c_oflag &= ~(OPOST);
      tty.c_cc[VMIN] = 1;
      tty.c_cc[VTIME] = 0;
      return tcsetattr(fd, TCSANOW, &tty) < 0 ? -1 : 0;
      }
   if (have_saved && saved_fd == fd) {
      if (tcsetattr(fd, TCSANOW, &saved) < 0)
         return -1;
      have_saved = 0;
      saved_fd = -1;
      return 0;
      }
   if (tcgetattr(fd, &tty) < 0)
      return -1;
   tty.c_lflag |= (ICANON | ECHO | ISIG);
   tty.c_iflag |= ICRNL;
   tty.c_oflag |= OPOST;
#ifdef ONLCR
   tty.c_oflag |= ONLCR;
#endif                                  /* ONLCR */
   return tcsetattr(fd, TCSANOW, &tty) < 0 ? -1 : 0;
}
#endif                                  /* UNIX && PosixFns */
