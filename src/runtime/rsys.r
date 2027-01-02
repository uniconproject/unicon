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
         r = ossl_peek(ssl, buf + p, maxi - p);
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
         if (errno == EINTR)
            continue;                   /* a signal came first */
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
#else                                   /* NT */
         if (errno == EINTR)
            continue;                   /* peek again */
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
#define GetcLine(fd) _fgetc_nolock(fd)
#define LockLine(fd) _lock_file(fd)
#define UnlockLine(fd) _unlock_file(fd)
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

#if defined(XWindows) || defined(SDLGraphics)
   wflushall();
#endif                                  /* XWindows || SDLGraphics */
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

   /*
    * Only C stdio runs in this loop, so count out once for the whole line
    * rather than around every character.  The file block is in the block
    * heap, which a collection may move while this thread is counted out,
    * so it is not touched again until the thread has counted back in
    * (done:), and then only through file.
    */
   DEC_NARTHREADS;
   /*
    * Lock the stream once for the line and read it with GetcLine(),
    * rather than have fgetc take and release the lock for every
    * character.  ungetc below takes the same (recursive) lock.  The lock
    * is released before counting back in: counting in can wait out a
    * collection, and a thread that is counted in may be waiting for
    * this stream (a write to the same file), which the collection would
    * then wait for in turn.
    */
   LockLine(fd);
   errno = 0;                           /* looked at only after an EOF */

   while (1) {

#ifdef Graphics
      /* insert non-blocking read/code to service windows here */
#endif                                  /* Graphics */

      if ((c = GetcLine(fd)) == '\n')   /* \n terminates line */
         break;

      if (c == '\r' && untrans == 0) {
         /* \r terminates line in translated mode */
         do {                           /* consume following \n */
            errno = 0;
            c = GetcLine(fd);
            if (c == EOF && errno == EINTR && ferror(fd))
               clearerr(fd);            /* a signal broke in: again */
            else
               break;
            } while (1);
#if NT
         if (c == '\r') {
            /*
             * "\r\n" written to a translated file is "\r\r\n" there, and
             * one line end still.
             */
            if ((c = GetcLine(fd)) != '\n') {
               if (c != EOF)
                  ungetc(c, fd);
               if (ungetc('\r', fd) == EOF)
                  fseek(fd, -1L, SEEK_CUR);
               }
            break;
            }
#endif                                  /* NT */
         if (c != '\n')
             ungetc(c, fd);             /* (put back if not \n) */
         break;
         }
      if (c == EOF && errno == EINTR && ferror(fd)) {
         clearerr(fd);                  /* a signal broke in: read again */
         errno = 0;
         continue;
         }
      if (c == EOF) {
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

#if NT
/*
 * Is C file descriptor n a file on disk?
 */
static int on_disk(int n)
{
   HANDLE h;

   return n >= 0 && (h = (HANDLE)_get_osfhandle(n)) != INVALID_HANDLE_VALUE &&
      (GetFileType(h) & ~FILE_TYPE_REMOTE) == FILE_TYPE_DISK;
}

/*
 * Turn "\r\n" into "\n" in the n characters at s, which were just read
 * from fd, and return how many are left.  Only a file on disk is read
 * untranslated; the C library has done it for others.
 */
static word drop_cr(char *s, word n, FILE *fd)
{
   char *p, *q, *end = s + n;
   int c;

   if ((p = q = memchr(s, '\r', n)) == NULL || !on_disk(_fileno(fd)))
      return n;
   for (; p < end; p++) {
      if (*p == '\r') {
         if (p + 1 < end) {
            if (p[1] == '\n')
               continue;
            }
         else if ((c = getc(fd)) == '\n') {     /* the next one in the file */
            *q++ = '\n';
            break;
            }
         else if (c != EOF)
            ungetc(c, fd);
         }
      *q++ = *p;
      }
   return q - s;
}

/*
 * nt_fd_drop_cr(s, n, fd) - the same for characters that read() got.
 */
word nt_fd_drop_cr(char *s, word n, int fd)
{
   char *p, *q, *end = s + n;
   char c;

   if ((p = q = memchr(s, '\r', n)) == NULL || !on_disk(fd))
      return n;
   for (; p < end; p++) {
      if (*p == '\r') {
         if (p + 1 < end) {
            if (p[1] == '\n')
               continue;
            }
         else if (read(fd, &c, 1) == 1) {       /* the next one in the file */
            if (c == '\n')
               *p = '\n';
            else
               _lseeki64(fd, -1, SEEK_CUR);
            }
         }
      *q++ = *p;
      }
   return q - s;
}

/*
 * If fd is a file on disk, have the C library read it untranslated.
 * read() and reads() turn "\r\n" into "\n" themselves, and ftell() is
 * right only for such a stream: it takes a "\n" of a translated one for
 * two bytes, whatever the line ends of the file are.
 */
void nt_read_binary(FILE *fd)
{
   if (on_disk(_fileno(fd)))
      _setmode(_fileno(fd), _O_BINARY);
}

/*
 * Before file f is read (reading is 1) or written or sought (0): a file
 * that is open for both is read untranslated too, while the C library
 * turns "\n" into "\r\n" in what is written.  Fs_Reading tells which of
 * the two modes the file is in.
 */
void nt_file_mode(struct b_file *f, int reading)
{
   FILE *fd = f->fd.fp;

   if ((f->status & (Fs_Read | Fs_Write | Fs_Pipe | Fs_Untrans)) !=
       (Fs_Read | Fs_Write) ||
       ((f->status & Fs_Reading) != 0) == reading || !file_is_stdio(f))
      return;
   if (reading) {
      fflush(fd);                       /* written in text mode still */
      nt_read_binary(fd);
      }
   else {
      fseek(fd, 0L, SEEK_CUR);          /* drop what was read ahead */
      _setmode(_fileno(fd), _O_TEXT);
      UNSET_FLAG_ATOMIC(f->status, Fs_Reading);
      }
}

/*
 * Call with 1 before the C library starts a program, and with 0 after
 * that: it gives the program the mode of file 0, which is to be as it
 * was before nt_read_binary().
 */
void nt_child_stdin(int start)
{
   if (!(k_input.status & Fs_Read) || (k_input.status & Fs_Untrans))
      return;
   if (start)
      _setmode(0, _O_TEXT);
   else
      nt_read_binary(stdin);
}
#endif                                  /* NT */

/*
 * Read a long string in shorter parts. (Standard read may not handle
 *  long strings.)  On Windows, trans says to turn "\r\n" into "\n".
 */
word longread(char *s, int width,  word len, FILE *fd, int trans)
{
   tended char *ts = s;
   word tally = 0;
   word n = 0;

#if defined(XWindows) || defined(SDLGraphics)
   if (isatty(fileno(fd))) wflushall();
#endif                                  /* XWindows || SDLGraphics */

   while (len > 0) {
      errno = 0;
      n = fread(ts, width, (int)((len < MaxIn) ? len : MaxIn), fd);
      /*
       * A signal broke into the read.  Haiku does not restart it, even
       * with SA_RESTART, so read again as other systems do.
       */
      if (errno == EINTR && ferror(fd)) {
         clearerr(fd);
         if (n <= 0)
            continue;
         }
      if (n <= 0)
         return tally;
#if NT
      if (trans)
         n = drop_cr(ts, n, fd);
#endif                                  /* NT */
      tally += n;
      ts += n;
      len -= n;
      }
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



#if NT
#define MaxTextBlock 262144
#define MinTextBlock 4096       /* a shorter string is left to fwrite() */

/*
 * text_write(f, s, n) - write a long string to a file on disk that is in
 *  text mode.  The C library turns "\n" into "\r\n" in pieces of a few
 *  kilobytes and writes each by itself; this writes up to MaxTextBlock
 *  at a time.
 *  Returns Succeeded, Failed, or -1 when fwrite() is to do it.
 */
static int text_write(FILE *f, char *s, word n)
{
   int fd = _fileno(f), rv = Succeeded;
   word len, used, size;
   char *buf, *nl;

   if (!on_disk(fd))
      return -1;
#ifdef Concurrent
   /* a program started by another thread takes over the mode of these */
   if (fd <= 2 && is_concurrent)
      return -1;
#endif                                  /* Concurrent */
   size = n + n / 8 + 16;               /* room for some "\r" */
   if (size > MaxTextBlock)
      size = MaxTextBlock;
   if ((buf = malloc(size)) == NULL)
      return -1;

   _lock_file(f);
   if (fflush(f) != 0)
      rv = Failed;
   else {
      int mode = _setmode(fd, _O_BINARY);

      if (mode != _O_TEXT)
         rv = -1;
      else
         while (n > 0 && rv == Succeeded) {
            for (used = 0; n > 0 && used < size - 1; ) {
               len = size - 1 - used;
               if (len > n)
                  len = n;
               if ((nl = memchr(s, '\n', len)) != NULL)
                  len = nl - s;
               memcpy(buf + used, s, len);
               used += len;
               s += len;
               n -= len;
               if (nl != NULL) {
                  buf[used++] = '\r';
                  buf[used++] = '\n';
                  s++;
                  n--;
                  }
               }
            if (_write(fd, buf, (unsigned)used) != used)
               rv = Failed;
            }
      if (mode != -1)
         _setmode(fd, mode);
      }
   _unlock_file(f);
   free(buf);
   return rv;
}
#endif                                  /* NT */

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
#if NT
   if (l >= MinTextBlock) {
      int rv = text_write(f, s, l);
      if (rv != -1)
         return rv;
      }
#endif                                  /* NT */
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

#if NT
#ifndef CREATE_WAITABLE_TIMER_HIGH_RESOLUTION
#define CREATE_WAITABLE_TIMER_HIGH_RESOLUTION 0x00000002
#endif                                  /* CREATE_WAITABLE_TIMER_HIGH_RESOLUTION */

/*
 * nt_sleep(n) - wait for n milliseconds.  Sleep() wakes up at a tick of
 * the system's clock, which is up to 16 ms late.  A high-resolution timer
 * (Windows 10 version 1803 and later) is at most about half a millisecond
 * late.
 */
static void nt_sleep(int n)
   {
   HANDLE t;
   LARGE_INTEGER due;

   t = CreateWaitableTimerExW(NULL, NULL,
                              CREATE_WAITABLE_TIMER_HIGH_RESOLUTION,
                              TIMER_ALL_ACCESS);
   due.QuadPart = -(long long)n * 10000;  /* from now, in 100 ns */
   if (t == NULL || !SetWaitableTimer(t, &due, 0, NULL, NULL, FALSE) ||
       WaitForSingleObject(t, INFINITE) != WAIT_OBJECT_0)
      Sleep(n);
   if (t != NULL)
      CloseHandle(t);
   }
#endif                                  /* NT */

/*
 * idelay(n) - delay for n milliseconds
 */
int idelay(int n)
   {
   if (n == 0) return Succeeded; /* delay < 0 = no delay */
#ifdef Concurrent
   if (n < 0){  /* delay < 0 = block the current thread */
      CURTSTATE();
      needsem(curtstate->c);
      DEC_NARTHREADS;
      SEM_WAIT(curtstate->c->semp);     /* block this thread */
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
   nt_sleep(n);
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

/*
 * file_is_stdio(fl) - nonzero if the file's fd is a C FILE, which is what
 *  ftell(), fseek() and fflush() need.  For the other kinds of file fd
 *  holds a descriptor number or a pointer to something else entirely,
 *  and handing that to stdio is a wild pointer dereference.
 */
int file_is_stdio(struct b_file *fl)
{
   word status = fl->status;

   /* a console's standard streams are FILEs even when tagged Fs_Window */
   if (fl->fd.fp == stdin || fl->fd.fp == stdout || fl->fd.fp == stderr)
      return 1;

   if (status & (Fs_Directory | Fs_Window3D
#ifdef Graphics
                 | Fs_Window
#endif                                  /* Graphics */
#ifdef Dbm
                 | Fs_Dbm
#endif                                  /* Dbm */
#ifdef PosixFns
                 | Fs_Socket
#if HAVE_LIBSSL
                 | Fs_Encrypt | Fs_Crypto
#endif                                  /* HAVE_LIBSSL */
#if HAVE_LIBSSH
                 | Fs_SSH
#endif                                  /* HAVE_LIBSSH */
#endif                                  /* PosixFns */
#ifdef ISQL
                 | Fs_ODBC
#endif                                  /* ISQL */
#ifdef Messaging
                 | Fs_Messaging
#endif                                  /* Messaging */
#if HAVE_LIBZ
                 | Fs_Compress
#endif                                  /* HAVE_LIBZ */
#ifdef HAVE_VOICE
                 | Fs_Voice
#endif                                  /* HAVE_VOICE */
#ifdef PseudoPty
                 | Fs_Pty
#endif                                  /* PseudoPty */
                 ))
      return 0;
   return 1;
}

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

#host #ifdef __ANDROID__
/*
 * Android's tmpfile() uses a directory that apps cannot write to.
 * Create the file in $TMPDIR and unlink it at once.
 */
FILE *mstmpfile()
{
   char *dir, *temp;
   int fd;
   FILE *f;

   if ((dir = getenv("TMPDIR")) == NULL || *dir == '\0')
      dir = "/data/local/tmp";
   if ((temp = malloc(strlen(dir) + sizeof("/uniXXXXXX"))) == NULL)
      return NULL;
   sprintf(temp, "%s/uniXXXXXX", dir);
   if ((fd = mkstemp(temp)) == -1) {
      free(temp);
      return NULL;
      }
   unlink(temp);
   free(temp);
   if ((f = fdopen(fd, "w+b")) == NULL)
      close(fd);
   return f;
}
#host #endif                            /* __ANDROID__ */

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
   /* the command sees the end of its input */
   if (ptStruct->master_read != NULL)
      CloseHandle(ptStruct->master_read);
   if (ptStruct->master_write != NULL)
      CloseHandle(ptStruct->master_write);
   if (ptStruct->slave_pid != NULL)
      CloseHandle(ptStruct->slave_pid);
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
#if defined(MacOS) || defined(FreeBSD) || defined(OpenBSD)
   char *tmps;
#endif                                  /* MacOS || FreeBSD */
#if NT
   HANDLE hOutputWrite, hInputRead;
   int started;
   SECURITY_ATTRIBUTES sa;
   PROCESS_INFORMATION pi;
   STARTUPINFO si;
#else                                   /* NT */
   char **av;
   int ac;
#endif                                  /* NT */

   /* allocating new ptstruct */
   struct ptstruct *newPtStruct =
      (struct ptstruct *)malloc(sizeof(struct ptstruct));
   if (newPtStruct == NULL) {
      EXITERROR(newPtStruct);
      }
#if !NT
   /* nothing is open and there is no child yet, for ptclose() */
   newPtStruct->master_fd = newPtStruct->slave_fd = -1;
   newPtStruct->slave_pid = -1;
#endif                                  /* !NT */

#if NT
   newPtStruct->master_read = newPtStruct->master_write = NULL;
   newPtStruct->slave_pid = NULL;

   /* Set up the security attributes struct. */
   sa.nLength= sizeof(SECURITY_ATTRIBUTES);
   sa.lpSecurityDescriptor = NULL;
   sa.bInheritHandle = TRUE;

   /* Create the child output pipe */
   if(!CreatePipe(&newPtStruct->master_read,&hOutputWrite,&sa,0)) {
      EXITERROR(newPtStruct);
      }

   if (!CreatePipe(&hInputRead,&newPtStruct->master_write,&sa,0)) {
      CloseHandle(hOutputWrite);
      EXITERROR(newPtStruct);
      }

   /*
    * No child is to hold this program's ends of the pipes: the command's
    * input ends when this program closes it.
    */
   SetHandleInformation(newPtStruct->master_read, HANDLE_FLAG_INHERIT, 0);
   SetHandleInformation(newPtStruct->master_write, HANDLE_FLAG_INHERIT, 0);

   /* Set up the start up info struct. */
   ZeroMemory(&si,sizeof(STARTUPINFO));
   si.cb = sizeof(STARTUPINFO);
   si.dwFlags = STARTF_USESTDHANDLES;
   si.hStdOutput = hOutputWrite;
   si.hStdInput  = hInputRead;
   si.hStdError  = hOutputWrite;

   /* Launch the process that you want to redirect */
   started = CreateProcess(NULL,command,NULL,NULL,TRUE,
                           CREATE_NEW_CONSOLE,NULL,NULL,&si,&pi);
   /*
    * Only the command keeps its ends open, so that once it is gone a
    * read ends instead of waiting for more.
    */
   CloseHandle(hOutputWrite);
   CloseHandle(hInputRead);
   if (!started) {
      EXITERROR(newPtStruct);
      }
   CloseHandle(pi.hThread);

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

   /*
    * No child is to hold the master: the command's terminal hangs up
    * when this program closes it.
    */
   fcntl(newPtStruct->master_fd, F_SETFD, FD_CLOEXEC);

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

   /*
    * finally open the slave pty file descriptor.  It is not to be this
    * process's controlling terminal, and where a first open would make
    * it one, Haiku refuses the open to a process that does not lead its
    * session.
    */
   if((newPtStruct->slave_fd=open(newPtStruct->slave_filename,
                                  O_RDWR | O_NOCTTY)) == -1) {
      EXITERROR(newPtStruct);
      }

   ac = CmdParamToArgv(command, &av, 0);

   /* try forking the slave process ... */
   if ((newPtStruct->slave_pid = fork()) == -1) {
      while (--ac >= 0)
         free(av[ac]);
      free(av);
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
       * Make the pseudo terminal the session's controlling terminal, so
       * that ^C and the like signal the command and /dev/tty opens.  Where
       * there is no TIOCSCTTY, the first open of a terminal does it.  #host
       * leaves the test to the C compiler: rtt does not know the macro.
       */
#host #ifdef TIOCSCTTY
      if (ioctl(newPtStruct->slave_fd, TIOCSCTTY, 0) == -1)
#host #endif                            /* TIOCSCTTY */
         {
         int fd = open(newPtStruct->slave_filename, O_RDWR);
         if (fd > 2)
            close(fd);
         }
      /*
       * dup standard file descriptors to be associated with pseudo terminal */
      if(dup2(newPtStruct->slave_fd,0) == -1 ||
         dup2(newPtStruct->slave_fd,1) == -1 ||
         dup2(newPtStruct->slave_fd,2) == -1)
         _exit(127);
      if (newPtStruct->slave_fd > 2)
         close(newPtStruct->slave_fd);
      /* the keys work even where this program ignores their signals */
      signal(SIGINT, SIG_DFL);
      signal(SIGQUIT, SIG_DFL);
      signal(SIGTSTP, SIG_DFL);

      /*
       * Run the command as a shell would: found on the PATH, with this
       * program's environment.  A bare name not on the PATH still runs
       * from the current directory, as it did before the PATH search.
       */
      execvp(av[0], av);
      if (strchr(av[0], '/') == NULL)
         execv(av[0], av);
      _exit(127);
      }
   while (--ac >= 0)
      free(av[ac]);
   free(av);
   /*
    * Only the child keeps the slave open, so that once it is gone a
    * read of the master ends instead of waiting for more.
    */
   close(newPtStruct->slave_fd);
   newPtStruct->slave_fd = -1;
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
   /*
    * Clear the buffer.  ReadFile() waits for input.  The handle of a pipe
    * is no object to wait on: it isn't signaled when input arrives, nor
    * when the command ends.
    */
   ZeroMemory(buffer,bufsiz);
   {
#else                                   /* NT */

   /*
    * select() is never restarted after a signal; wait again for the
    * time that is left.
    */
   {
   long long deadline = sock_now_ms() + (long long)(waittime / 1000);
   for (;;) {
      ret = select(wait_fd,&rd_set,NULL,NULL,timeoutp);
      if (ret >= 0 || errno != EINTR)
         break;
      FD_ZERO(&rd_set);
      FD_SET(ptStruct->master_fd,&rd_set);
      if (timeoutp != NULL) {
         long long left = deadline - sock_now_ms();
         if (left < 0)
            left = 0;
         timeout.tv_sec  = left / 1000;
         timeout.tv_usec = (left % 1000) * 1000;
         }
      }
   }

   if (ret > 0 && FD_ISSET(ptStruct->master_fd,&rd_set) ) {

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
             * EAGAIN means wait for more.  0, or EIO on Linux, means the
             * command has ended and closed its end of the pty.
             */
            if (bytes_read == 0 || (errno != EAGAIN && errno != EINTR)) {
               break;
               }
            if (errno == EAGAIN)
               usleep(5000);
            continue;
#endif                                  /* NT */
            }
         } /* while */
         } /* if we had input before timeout */
#if NT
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

/*
 * ptputstr() - write a string to a pseudo-pty.  Returns the number of
 * bytes that the terminal took, which is less than bufsize where the
 * command does not read them, or -1 for an error, with errno set except
 * on NT.
 */
int ptputstr(struct ptstruct *ptStruct, char *buffer, int bufsize)
{
#if NT
   DWORD bytes_written;

   if (ptStruct == NULL || buffer == NULL || bufsize < 0)
      return -1;
   if (bufsize == 0)
      return 0;
   if ( (WaitForSingleObject(ptStruct->master_write,0) == WAIT_FAILED) ||
       (!WriteFile(ptStruct->master_write,buffer,bufsize,&bytes_written,NULL)))
      return -1;
   return (int)bytes_written;
#else                                   /* NT */
   int total = 0, n;

   if (ptStruct == NULL || buffer == NULL || bufsize < 0 ||
       ptStruct->master_fd < 0) {
      errno = EBADF;
      return -1;
      }
   /*
    * The descriptor does not block.  Waiting for room could last forever:
    * the command may itself wait for this program to read its output.
    */
   while (total < bufsize) {
      n = write(ptStruct->master_fd, buffer + total, bufsize - total);
      if (n < 0 && errno == EINTR)
         continue;
      if (n < 0 && total == 0 && errno != EAGAIN && errno != EWOULDBLOCK)
         return -1;
      if (n <= 0)
         break;
      total += n;
      }
   return total;
#endif                                  /* NT */
}

/*
 * pt_write() - write a string to a pseudo-pty for write() and the like.
 * Returns 0, or -1 with &errortext set if not all of it was written.
 */
int pt_write(struct ptstruct *ptStruct, char *buffer, word n)
{
   char detail[80];
   int rc;

   rc = ptputstr(ptStruct, buffer, (int)n);
   if (rc == n)
      return 0;
   if (rc < 0) {
#if NT
      set_errortext(214);
#else                                   /* NT */
      set_errortext_errno(214, errno);
#endif                                  /* NT */
      return -1;
      }
   snprintf(detail, sizeof(detail), "%d of %ld bytes written", rc, (long)n);
   set_errortext_detail(214, detail);
   return -1;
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
 * (if a win32 process) would lose quotedness.  Input takes \" and "" in
 * a quoted argument for a quote, as the startup code of C programs does.
 *
 * NT quote and FINDFIRST wildcard expansion match unicon_win32_* in mlocal.c
 * (unicon_win32_cmdline_to_argv); this routine adds Graphics-related < > redirection.
 */
int CmdParamToArgv(char *s, char ***avp, int dequote)
{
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
            char c, *t3;
            if (dequote == 0) goto skipredirect;
            c = *t2++;
            while (*t2 && isspace(*t2)) t2++;
            t3 = t2;
            while (*t2 && !isspace(*t2)) t2++;
            if (*t2)
               *t2++ = '\0';
            if (c == '<')
               f = fopen(t3, "r");
            else
               f = fopen(t3, "w");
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
            if (dequote) {
               char *p;
               t3 = p = ++t2;                   /* skip " */
               while (*t2) {
                  int n = 0;                    /* backslashes */
                  while (t2[n] == '\\') n++;
                  if (t2[n] != '"') {
                     while (n-- > 0) *p++ = *t2++;
                     if (*t2) *p++ = *t2++;
                     continue;
                     }
                  t2 += n;
                  for ( ; n > 1; n -= 2) *p++ = '\\';
                  if (n == 0 && t2[1] != '"') {
                     t2++;                      /* the closing quote */
                     break;
                     }
                  *p++ = '"';
                  t2 += n == 0 ? 2 : 1;
                  }
               *p = '\0';
               }
            else {
               t3 = t2++;
               while (*t2 && (*t2 != '"')) t2++;
               if (*t2) t2++;
               if ((c = *t2))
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

#if NT
            /* a word too long for a path names no files */
            if (!strcmp(t3, ">") || strlen(t3) >= MaxPath ||
                !FINDFIRST(t3, &fd)) {
#endif


               *avp = realloc(*avp, (rv + 2) * sizeof (char *));
               (*avp)[rv++] = salloc(t3);
               (*avp)[rv] = NULL;
#if NT
               }
            else {
               char dir[2 * MaxPath];   /* a directory and a file's name */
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

#if defined(MSWindows) || defined(SDLWindows)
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

      nt_child_stdin(1);
      rv = _spawnvp(_P_WAIT, cmd, (const char* const*) argv);
      nt_child_stdin(0);
      for(i=0; i<argc; i++) free(argv[i]);
      free(argv);
      return rv;
}
#endif                                  /* MSWindows || SDLWindows */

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
   tended struct descrip d, f;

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
            f = ep->Lelem.lslots[j];
            c_put(&d, &f);
            }
         }
      }
   if (is:null(d))
      return NULL;
   return (struct b_list *)BlkLoc(d);
}

#ifdef PseudoPty
/*
 * Return a list of the ptys from lps that have input waiting, or NULL.
 */
struct b_list *findactivepty(struct b_list *lps)
{
   word i, j;
   tended union block *ep;
   tended struct descrip d, f;

   if (lps == NULL || lps->size == 0)
      return NULL;
   d = nulldesc;
   ep = (union block *)(lps->listhead);
   for ( ; BlkType(ep) == T_Lelem; ep = ep->Lelem.listnext) {
      for (i = 0; i < ep->Lelem.nused; i++) {
         struct b_file *fp;
         DWORD n;
         j = ep->Lelem.first + i;
         if (j >= ep->Lelem.nslots)
            j -= ep->Lelem.nslots;
         if (!is:file(ep->Lelem.lslots[j]))
            continue;
         fp = BlkD(ep->Lelem.lslots[j], File);
         /* a pty that is closed has neither of these */
         if ((fp->status & (Fs_Pty | Fs_Read)) != (Fs_Pty | Fs_Read))
            continue;
         /* a pty whose command is gone can be read: the read ends at once */
         if (!PeekNamedPipe(fp->fd.pt->master_read, NULL, 0, NULL, &n, NULL) ||
             n > 0) {
            if (is:null(d)) {
               BlkLoc(d) = (union block *)alclist(0, MinListSlots);
               d.dword = D_List;
               }
            f = ep->Lelem.lslots[j];
            c_put(&d, &f);
            }
         }
      }
   if (is:null(d))
      return NULL;
   return (struct b_list *)BlkLoc(d);
}
#endif                                  /* PseudoPty */

/* the console modes from before the last "tty=raw", see tty_restore() */
static DWORD saved_in = 0, saved_out = 0;
static int have_saved = 0;
static int saved_fd = -1;

/*
 * Put console fd into raw (or restored sane) input mode for Attrib(f,"tty=").
 * Returns 0 on success, -1 if fd is not a console or the call fails.
 */
int win_console_set_raw(int fd, int raw)
{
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

/*
 * tty_restore() - undo "tty=raw" as the program exits.
 */
void tty_restore(void)
{
   if (have_saved)
      win_console_set_raw(saved_fd, 0);
}
#endif                                  /* NT && PosixFns */

#if UNIX && defined(PosixFns)
/* the terminal mode from before the last "tty=raw", see tty_restore() */
static struct termios saved;
static int have_saved = 0;
static int saved_fd = -1;
static pid_t saved_pid;                 /* the process that changed it */

/*
 * Save/restore termios on fd for Attrib(f, "tty=raw"|"tty=sane").
 * "sane" restores the mode saved at the last "raw" on that fd, or
 * applies cooked defaults if nothing was saved.
 */
int unix_tty_set_raw(int fd, int raw)
{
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
      saved_pid = getpid();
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
#host #ifdef ONLCR
   tty.c_oflag |= ONLCR;
#host #endif                            /* ONLCR */
   return tcsetattr(fd, TCSANOW, &tty) < 0 ? -1 : 0;
}

/*
 * tty_restore() - undo "tty=raw" as the program exits: at its end, by
 * exit() or stop(), or after a run-time error.
 * A forked child leaves the terminal to its parent, and a program in the
 * background leaves it to the one in the foreground: tcsetattr() would
 * stop it.
 */
void tty_restore(void)
{
   pid_t pgrp;

   if (!have_saved || saved_pid != getpid())
      return;
   pgrp = tcgetpgrp(saved_fd);          /* -1 if not this session's */
   if (pgrp == -1 || pgrp == getpgrp())
      unix_tty_set_raw(saved_fd, 0);
}
#endif                                  /* UNIX && PosixFns */
