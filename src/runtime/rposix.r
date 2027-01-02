/*
 * Copyright 1997-2001 Shamim Mohamed.
 *
 * Modification and redistribution is permitted as long as this (and any
 * other) copyright notices are kept intact. If you make any changes,
 * please add a short note here with your name and what changes were
 * made.
 *
 * $Id: rposix.r,v 1.47 2011-01-05 21:36:22 jeffery Exp $
 */

#ifdef PosixFns

#include "../h/opdefs.h"

/*
 * A null pointer gives the empty string: Android leaves some passwd
 * fields null.
 */
#define String(d, s) do {                            \
      char *str_s = (s);                             \
      if (str_s == NULL) str_s = "";                 \
      int len = strlen(str_s);                       \
      StrLoc(d) = alcstr(str_s, len);                \
      SetStrLen(d, len);                             \
} while (0)

/*
 * Close a socket without clobbering errno.  On Windows, SOCKET handles
 * must be released with closesocket(); plain close() fails with EBADF
 * and would overwrite a more specific error (e.g. bad socket attribute).
 * Also drop per-fd metadata (UDP/raw destination addrinfo).
 */
static void sock_release_fd_meta(int fd);
static void sock_meta_free(int fd);
static void sock_pend_free(int fd);
static void sock_meta_set_proto(int fd, int proto);
static void sock_meta_join(int fd, char *grp, char *src);
static void sock_meta_leave(int fd, char *grp, char *src);

void sock_close(int fd)
{
   int hold = errno;
   sock_release_fd_meta(fd);
#if NT
   /*
    * Windows resets the connection if the socket is closed with unread
    * data, and the peer then loses data it has not read.  Discard what
    * is already here; nothing more is waited for.
    */
   sock_discard_unread(fd);
   closesocket(fd);
#else                                   /* NT */
   close(fd);
#endif                                  /* NT */
   errno = hold;
}

/* Padding for machines that have opcodes smaller than words */
#if IntBits != WordBits
#define ipad(wp)  do *(wp).op++ = Op_Noop; while (0)
#else
#define ipad(wp)  do ; while (0)
#endif

/* Signal definitions */
#passthru #if !defined(SIGABRT)
#passthru #define SIGABRT 0
#passthru #endif
#passthru #if !defined(SIGALRM)
#passthru #define SIGALRM 0
#passthru #endif
#passthru #if !defined(SIGBREAK)
#passthru #define SIGBREAK 0
#passthru #endif
#passthru #if !defined(SIGBUS)
#passthru #define SIGBUS 0
#passthru #endif
#passthru #if !defined(SIGCHLD)
#passthru #define SIGCHLD 0
#passthru #endif
#passthru #if !defined(SIGCLD)
#passthru #define SIGCLD 0
#passthru #endif
#passthru #if !defined(SIGCONT)
#passthru #define SIGCONT 0
#passthru #endif
#passthru #if !defined(SIGEMT)
#passthru #define SIGEMT 0
#passthru #endif
#passthru #if !defined(SIGFPE)
#passthru #define SIGFPE 0
#passthru #endif
#passthru #if !defined(SIGFREEZE)
#passthru #define SIGFREEZE 0
#passthru #endif
#passthru #if !defined(SIGHUP)
#passthru #define SIGHUP 0
#passthru #endif
#passthru #if !defined(SIGILL)
#passthru #define SIGILL 0
#passthru #endif
#passthru #if !defined(SIGINT)
#passthru #define SIGINT 0
#passthru #endif
#passthru #if !defined(SIGIO)
#passthru #define SIGIO 0
#passthru #endif
#passthru #if !defined(SIGIOT)
#passthru #define SIGIOT 0
#passthru #endif
#passthru #if !defined(SIGKILL)
#passthru #define SIGKILL 0
#passthru #endif
#passthru #if !defined(SIGLOST)
#passthru #define SIGLOST 0
#passthru #endif
#passthru #if !defined(SIGLWP)
#passthru #define SIGLWP 0
#passthru #endif
#passthru #if !defined(SIGPIPE)
#passthru #define SIGPIPE 0
#passthru #endif
#passthru #if !defined(SIGPOLL)
#passthru #define SIGPOLL 0
#passthru #endif
#passthru #if !defined(SIGPROF)
#passthru #define SIGPROF 0
#passthru #endif
#passthru #if !defined(SIGPWR)
#passthru #define SIGPWR 0
#passthru #endif
#passthru #if !defined(SIGQUIT)
#passthru #define SIGQUIT 0
#passthru #endif
#passthru #if !defined(SIGSEGV)
#passthru #define SIGSEGV 0
#passthru #endif
#passthru #if !defined(SIGSTOP)
#passthru #define SIGSTOP 0
#passthru #endif
#passthru #if !defined(SIGSYS)
#passthru #define SIGSYS 0
#passthru #endif
#passthru #if !defined(SIGTERM)
#passthru #define SIGTERM 0
#passthru #endif
#passthru #if !defined(SIGTHAW)
#passthru #define SIGTHAW 0
#passthru #endif
#passthru #if !defined(SIGTRAP)
#passthru #define SIGTRAP 0
#passthru #endif
#passthru #if !defined(SIGTSTP)
#passthru #define SIGTSTP 0
#passthru #endif
#passthru #if !defined(SIGTTIN)
#passthru #define SIGTTIN 0
#passthru #endif
#passthru #if !defined(SIGTTOU)
#passthru #define SIGTTOU 0
#passthru #endif
#passthru #if !defined(SIGURG)
#passthru #define SIGURG 0
#passthru #endif
#passthru #if !defined(SIGUSR1)
#passthru #define SIGUSR1 0
#passthru #endif
#passthru #if !defined(SIGUSR2)
#passthru #define SIGUSR2 0
#passthru #endif
#passthru #if !defined(SIGVTALRM)
#passthru #define SIGVTALRM 0
#passthru #endif
#passthru #if !defined(SIGWAITING)
#passthru #define SIGWAITING 0
#passthru #endif
#passthru #if !defined(SIGWINCH)
#passthru #define SIGWINCH 0
#passthru #endif
#passthru #if !defined(SIGXCPU)
#passthru #define SIGXCPU 0
#passthru #endif
#passthru #if !defined(SIGXFSZ)
#passthru #define SIGXFSZ 0
#passthru #endif

stringint signalnames[] = {
   { 0,                 40 },
   { "SIGABRT",         SIGABRT },
   { "SIGALRM",         SIGALRM },
   { "SIGBREAK",        SIGBREAK },
   { "SIGBUS",          SIGBUS },
   { "SIGCHLD",         SIGCHLD },
   { "SIGCLD",          SIGCLD },
   { "SIGCONT",         SIGCONT },
   { "SIGEMT",          SIGEMT },
   { "SIGFPE",          SIGFPE },
   { "SIGFREEZE",       SIGFREEZE },
   { "SIGHUP",          SIGHUP },
   { "SIGILL",          SIGILL },
   { "SIGINT",          SIGINT },
   { "SIGIO",           SIGIO },
   { "SIGIOT",          SIGIOT },
   { "SIGKILL",         SIGKILL },
   { "SIGLOST",         SIGLOST },
   { "SIGLWP",          SIGLWP },
   { "SIGPIPE",         SIGPIPE },
   { "SIGPOLL",         SIGPOLL },
   { "SIGPROF",         SIGPROF },
   { "SIGPWR",          SIGPWR },
   { "SIGQUIT",         SIGQUIT },
   { "SIGSEGV",         SIGSEGV },
   { "SIGSTOP",         SIGSTOP },
   { "SIGSYS",          SIGSYS },
   { "SIGTERM",         SIGTERM },
   { "SIGTHAW",         SIGTHAW },
   { "SIGTRAP",         SIGTRAP },
   { "SIGTSTP",         SIGTSTP },
   { "SIGTTIN",         SIGTTIN },
   { "SIGTTOU",         SIGTTOU },
   { "SIGURG",          SIGURG },
   { "SIGUSR1",         SIGUSR1 },
   { "SIGUSR2",         SIGUSR2 },
   { "SIGVTALRM",       SIGVTALRM },
   { "SIGWAITING",      SIGWAITING },
   { "SIGWINCH",        SIGWINCH },
   { "SIGXCPU",         SIGXCPU },
   { "SIGXFSZ",         SIGXFSZ },
};

#if NT
WORD wVersionRequested = MAKEWORD( 2, 0 );
extern WSADATA wsaData;
int werr;
int WINSOCK_INITIAL=0;

int StartupWinSocket(void)
{
   if (!WINSOCK_INITIAL) {
      if(WSAStartup(wVersionRequested, &wsaData)!= 0){
         fprintf(stderr, "can't startup windows sockets\n");
         return 0;
         }
      WINSOCK_INITIAL = 1;
      }
   return 1;
}

int CleanupWinSocket(void)
{
   if (WSACleanup()==SOCKET_ERROR) {
      fprintf(stderr, "cannot cleanup windows sockets\n");
      return 0;
      }
   WINSOCK_INITIAL = 0;
   return 1;
}
#endif                                  /* NT */

/*
 * get_fd() - get file descriptor
 * From a file value, obtain the UNIX file descriptor.
 */
int get_fd(struct descrip file, unsigned int errmask)
{
   int status;

   status = BlkD(file,File)->status;
   /* Check it's opened for reading, or it's a window */
   if ((status & Fs_Directory)
#ifdef Dbm
       || (status & Fs_Dbm)
#endif
       )
     return -1;

#ifdef Graphics
   if (status & Fs_Window) {
     if (!(status & Fs_Read)) {
        return -1;
        }
#ifdef XWindows
     return XConnectionNumber(BlkD(file,File)->fd.wb->
                              window->display->display);
#else                                   /* XWindows */
     return -1;
#endif                                  /* XWindows */
     }
#endif                                  /* Graphics */

#ifdef PseudoPty
   if (status & Fs_Pty) {
#if NT
      return -1;
#else                                   /* NT */
      return BlkD(file,File)->fd.pt->master_fd;
#endif                                  /* NT */
      }
#endif                                  /* PseudoPty */

   if (errmask && !(status & errmask))
      return -2;

#if NT
#define fileno _fileno
#endif                                  /* NT */

#if HAVE_LIBSSH
   if (status & Fs_SSH) {
      struct SSHfile *sshf = BlkD(file,File)->fd.sshf;
      if (sshf == NULL || sshf->closed || sshf->sess == NULL)
         return -1;
      return ssh_get_fd(sshf->sess);
      }
#endif                                  /* HAVE_LIBSSH */

   if (status & Fs_Socket) {
#if HAVE_LIBSSL
      if(status & Fs_Encrypt)
         return SSL_get_fd(BlkD(file,File)->fd.ssl);
      else
#endif                                  /* LIBSSL */
         return BlkD(file,File)->fd.fd;
      }

   if (status & Fs_Messaging)
      return tp_fileno(BlkD(file,File)->fd.mf->tp);

   return fileno(BlkD(file,File)->fd.fp);
}

#if HAVE_LIBSSH
/*
 * ssh_file_pending() - 1 if an SSH file already has stdout (or EOF)
 * waiting.  Used by select() so we do not hang when libssh buffered
 * the banner/prompt during open().  Only stdout matters here: stream
 * reads() do not consume stderr/exit queue chunks, so a nonempty
 * qhead alone must not make select() claim the file is readable.
 */
int ssh_file_pending(struct b_file *fp)
{
   struct SSHfile *sshf;
   int ready;

   if (fp == NULL || !(fp->status & Fs_SSH))
      return 0;
#ifdef Concurrent
   /*
    * A thread that holds the file is reading it: leave the check to
    * the descriptor rather than wait for that read.  Not waiting also
    * keeps fp in place: no collection can move it meanwhile.
    */
   {
   int busy;
   MUTEX_TRYLOCKID(fp->mutexid, busy);
   if (busy)
      return 0;
   }
#endif                                  /* Concurrent */
   /* fetched under the lock: a close() in another thread frees it */
   sshf = (fp->status & Fs_SSH) ? fp->fd.sshf : NULL;
   ready = 0;
   if (sshf != NULL && !sshf->closed) {
      if (!sshf->nl_pending && sshf->q_stdout == 0 &&
          (sshf->chan != NULL || sshf->sfile != NULL))
         ssh_pump(sshf, 0, 1);          /* want stdout for reads()/select */
      ready = (sshf->nl_pending || sshf->q_stdout > 0 || sshf->eof_seen);
      }
#ifdef Concurrent
   MUTEX_UNLOCKID(fp->mutexid);
#endif                                  /* Concurrent */
   return ready;
}
#endif                                  /* HAVE_LIBSSH */

#if HAVE_LIBSSL
/*
 * Does OpenSSL hold input for ssl that the descriptor shows nothing
 * for?  SSL_pending() counts only processed bytes.  A DTLS datagram
 * can carry more whole records than one read processes; TLS input may
 * hold part of a record, which a read would wait to complete.
 */
static int tls_ssl_pending(SSL *ssl)
{
#host #if OPENSSL_VERSION_NUMBER >= 0x10101000L && !defined(LIBRESSL_VERSION_NUMBER)
   if (SSL_is_dtls(ssl))
      return SSL_has_pending(ssl);
#host #endif
   return SSL_pending(ssl) > 0;
}
#endif                                  /* HAVE_LIBSSL */

/*
 * Has OpenSSL already decrypted bytes for this TLS socket?  Its
 * descriptor shows nothing for them.  The caller holds the file's lock
 * (u_read()).
 */
int tls_input_buffered(dptr f)
{
#if HAVE_LIBSSL
   struct b_file *fp = BlkD(*f, File);
   if ((fp->status & Fs_Socket) && (fp->status & Fs_Encrypt) &&
       fp->fd.ssl != NULL && tls_ssl_pending(fp->fd.ssl))
      return 1;
#endif                                  /* HAVE_LIBSSL */
   return 0;
}

/*
 * file_input_pending() - 1 if a file has input that select() cannot
 * see on its descriptor: bytes libssh has queued, or bytes OpenSSL has
 * already decrypted (a record holds more than a read() took).  The
 * start of a line a socket read kept for later is not new input, so
 * select() still waits for more bytes on the descriptor.
 */
int file_input_pending(struct b_file *fp)
{
   if (fp == NULL)
      return 0;
#if HAVE_LIBSSH
   if (fp->status & Fs_SSH)
      return ssh_file_pending(fp);
#endif                                  /* HAVE_LIBSSH */
#if HAVE_LIBSSL
   if ((fp->status & Fs_Socket) && (fp->status & Fs_Encrypt) &&
       !(fp->status & Fs_Listen) && fp->fd.ssl != NULL) {
      int pending;
#ifdef Concurrent
      /*
       * A thread that holds the file is reading it: leave the check to
       * the descriptor rather than wait for that read.
       */
      int busy;
      MUTEX_TRYLOCKID(fp->mutexid, busy);
      if (busy)
         return 0;
#endif                                  /* Concurrent */
      /* close() in another thread may have freed it meanwhile */
      pending = ((fp->status & Fs_Encrypt) && fp->fd.ssl != NULL &&
                 tls_ssl_pending(fp->fd.ssl));
#ifdef Concurrent
      MUTEX_UNLOCKID(fp->mutexid);
#endif                                  /* Concurrent */
      return pending;
      }
#endif                                  /* HAVE_LIBSSL */
   return 0;
}

int get_uid(char *name)
{
#if NT
   return -1;
#else                                   /* NT */
   struct passwd *pw, pwbuf;
   char buf[1024];
   if ((getpwnam_r(name, &pwbuf, buf, 1024, &pw)!=0) || (pw == NULL))
      return -1;
   return pw->pw_uid;
#endif                                  /* NT */
}

int get_gid(char *name)
{
#if NT
   return -1;
#else                                   /* NT */
   struct group *gr, grbuf;
   char buf[4096];
   if ((getgrnam_r(name, &grbuf, buf, 4096, &gr)!=0) || (gr == NULL))
      return -1;
   return gr->gr_gid;
#endif                                  /* NT */
}

static int newmode(char *mode, int oldmode)
{
   int i;

   /* The pattern is [ugoa]*[+-=][rwxRWXstugo]* */
   int which = 0, do_umask;
   char *p = mode, *q, op;
   char *fields = "ogua";
   int retmode = oldmode & 07777;

   /* Special case: if mode is of the pattern rwxrwxrwx (with some dashes)
    * then it's ok too.
    *
    * A little extra hook: if there's a leading -ldcb|s i.e. it came
    * directly from stat(), then we allow that.
    */
   do {
      char allperms[10];
      int cmode;
      int highbits = 0;
      int mlen;

      mlen = strlen(mode);
      if (mlen != 9 && (mlen != 10 || !strchr("-ldcb|s", mode[0])))
         break;

      if (mlen == 10)
         /* We know there's a leading char we're not interested in */
         mode++;

      strcpy(allperms, "rwxrwxrwx");

      if (mode[2] == 's' || mode[2] == 'S') {
          highbits |= 1;
          if (mode[2] == 's')
              mode[2] = 'x';
          else
              mode[2] = '-';
      }
      highbits <<= 1;
      if (mode[5] == 's' || mode[5] == 'S') {
          highbits |= 1;
          if (mode[5] == 's')
              mode[5] = 'x';
          else
              mode[5] = '-';
      }
      highbits <<= 1;
      if (mode[8] == 't' || mode[8] == 'T') {
          highbits |= 1;
          if (mode[8] == 't')
              mode[8] = 'x';
          else
              mode[8] = '-';
      }

      cmode = 0;
      for(i = 0; i < 9; i++) {
         cmode = cmode << 1;
         if (mode[i] == '-') {
            cmode |= 1;
         } else if (mode[i] != allperms[i]) {
            cmode = -1;
            break;
         }
      }
      if (cmode < 0)
         break;
      cmode |= highbits << 9;
      return cmode;
   } while(0);

   while ((q = strchr(fields, *p))) {
      if (!*p)
         return -2;
      if (*p == 'a')
         which = 7;
      else
         which |= 1 << (q - fields);
      p++;
   }
   if (!strchr("+=-", *p))
      return -2;

   if ((do_umask = (which == 0)))
      which = 7;

   op = *p++;

   /* We have: which field(s) in "which", an operator in "op" */

   if (op == '=') {
      for(i = 0; i < 3; i++)
        if (which & (1 << i)) {
            retmode &= ~(7 << (i*3));
            retmode &= ~(1 << (i + 9));
        }
      op = '+';
   }

   while (*p) {
      int value = 0;
      switch (*p++) {
      case 'r': value = 4; break;
      case 'w': value = 2; break;
      case 'x': value = 1; break;
      case 'R': if (oldmode & 0444) value = 4; break;
      case 'W': if (oldmode & 0222) value = 2; break;
      case 'X': if (oldmode & 0111) value = 1; break;
      case 'u': value = (oldmode & 0700) >> 6; break;
      case 'g': value = (oldmode & 0070) >> 3; break;
      case 'o': value = oldmode & 0007; break;
      case 's':
         if (which & 4)
            value = 04000;
         if (which & 2)
            value |= 02000;
         retmode |= value;
         continue;
      case 't':
         if (which & 1)
            retmode |= 01000;
         continue;
      default:
         return -2;
      }

      for(i = 0; i < 3; i++) {
         int nvalue;
         if (which & (1 << i)) {
            if (do_umask) {
#if NT
               int u = _umask(0);
               _umask(u);
#else                                   /* NT */
               int u = umask(0);
               umask(u);
#endif                                  /* NT */
               nvalue = value & ~u;
            } else
               nvalue = value;
            switch (op) {
            case '-': retmode &= ~nvalue; break;
            case '+': retmode |= nvalue; break;
            }
         }
         value = (value << 3);
      }
   }

   if (*p)
     /* Extra chars */
      return -2;

   return retmode;
}


int getmodefd(int fd, char *mode)
{
#if defined(NTGCC) && (WordBits==32)
#passthru #if (__GNUC__==4) && (__GNUC_MINOR__>7)
#passthru #define stat _stat64i32
#passthru #endif
#endif                                  /* NTGCC && WordBits==32*/
   struct stat st;
   if (fstat(fd, &st) < 0)
      return -1;
   return newmode(mode, st.st_mode);
}

int getmodenam(char *path, char *mode)
{
   struct stat st;
   if (path) {
     if (stat(path, &st) < 0)
        return -1;
     return newmode(mode, st.st_mode);
   } else
     return newmode(mode, 0);
}



/*
 * Create a record of type posix_struct
 * (defined in posix.icn because it's too painful for iconc if we
 * add a new record type here) and initialise the fields with the
 * fields from the struct stat.  Because this allocates memory that
 * may trigger a garbage collection, the pointer parameters dp and rp
 * should point at tended variables.
 */
void stat2rec(
#if NT
              struct _stat *st, 
#else                                   /* NT */
              struct stat *st,
#endif                                  /* NT */
              struct descrip *dp, struct b_record **rp)
{
   int i;
   char mode[12], *user = NULL, *group = NULL;
#if !NT
   struct passwd *pw = NULL, pwbuf;
   struct group *gr = NULL, grbuf;
#endif                                  /* !NT */
   char buf[4096];

   dp->dword = D_Record;
   dp->vword.bptr = (union block *)(*rp);

   for (i = 0; i < 13; i++)
     (*rp)->fields[i].dword = D_Integer;

   IntVal((*rp)->fields[0]) = (word)st->st_dev;
   IntVal((*rp)->fields[1]) = (word)st->st_ino;
   IntVal((*rp)->fields[3]) = (word)st->st_nlink;
   IntVal((*rp)->fields[6]) = (word)st->st_rdev;
   IntVal((*rp)->fields[7]) = (word)st->st_size;
   IntVal((*rp)->fields[8]) = (word)st->st_atime;
   IntVal((*rp)->fields[9]) = (word)st->st_mtime;
   IntVal((*rp)->fields[10]) = (word)st->st_ctime;
#if NT
   IntVal((*rp)->fields[11]) = (word)0;
   IntVal((*rp)->fields[12]) = (word)0;
#else
   IntVal((*rp)->fields[11]) = (word)st->st_blksize;
   IntVal((*rp)->fields[12]) = (word)st->st_blocks;
#endif

   (*rp)->fields[13] = nulldesc;

   strcpy(mode, "----------");
#if NT
   if (st->st_mode & _S_IFREG) mode[0] = '-';
   else if (st->st_mode & _S_IFDIR) mode[0] = 'd';
   else if (st->st_mode & _S_IFCHR) mode[0] = 'c';
   else if (st->st_mode & _S_IFMT) mode[0] = 'm';

   if (st->st_mode & S_IREAD) mode[1] = mode[4] = mode[7] = 'r';
   if (st->st_mode & S_IWRITE) mode[2] = mode[5] = mode[8] = 'w';
   if (st->st_mode & S_IEXEC) mode[3] = mode[6] = mode[9] = 'x';
#else                                   /* NT */
   if (S_ISLNK(st->st_mode)) mode[0] = 'l';
   else if (S_ISREG(st->st_mode)) mode[0] = '-';
   else if (S_ISDIR(st->st_mode)) mode[0] = 'd';
   else if (S_ISCHR(st->st_mode)) mode[0] = 'c';
   else if (S_ISBLK(st->st_mode)) mode[0] = 'b';
   else if (S_ISFIFO(st->st_mode)) mode[0] = '|';
   else if (S_ISSOCK(st->st_mode)) mode[0] = 's';

   if (S_IRUSR & st->st_mode) mode[1] = 'r';
   if (S_IWUSR & st->st_mode) mode[2] = 'w';
   if (S_IXUSR & st->st_mode) mode[3] = 'x';
   if (S_IRGRP & st->st_mode) mode[4] = 'r';
   if (S_IWGRP & st->st_mode) mode[5] = 'w';
   if (S_IXGRP & st->st_mode) mode[6] = 'x';
   if (S_IROTH & st->st_mode) mode[7] = 'r';
   if (S_IWOTH & st->st_mode) mode[8] = 'w';
   if (S_IXOTH & st->st_mode) mode[9] = 'x';

   if (S_ISUID & st->st_mode) mode[3] = (mode[3] == 'x') ? 's' : 'S';
   if (S_ISGID & st->st_mode) mode[6] = (mode[6] == 'x') ? 's' : 'S';
   if (S_ISVTX & st->st_mode) mode[9] = (mode[9] == 'x') ? 't' : 'T';
#endif                                  /* NT */

   StrLoc((*rp)->fields[2]) = alcstr(mode, 10);
   SetStrLen((*rp)->fields[2], 10);

#if NT
   (*rp)->fields[4] = (*rp)->fields[5] = emptystr;
#else                                   /* NT */
   /*
    * If we can get the user name, use it. Otherwise use the user id #.
    * getpwuid_r's interface is a fair bit different than getpwuid!
    * It returns 0 whether or not the entry is found, but we could be
    * checking for a non-zero return value that would indicate an Error.
    */
   getpwuid_r(st->st_uid, &pwbuf, buf, 4096, &pw);
   if(pw == 0){
      sprintf(mode, "%d", st->st_uid);
      user = mode;
      }
   else {
      user = pw->pw_name;
      }
   StrLoc((*rp)->fields[4]) = alcstr(user, strlen(user));
   SetStrLen((*rp)->fields[4], strlen(user));

   getgrgid_r(st->st_gid, &grbuf, buf, 4096, &gr);
   if (gr == 0){
      sprintf(mode, "%d", st->st_gid);
      group = mode;
      }
   else {
      group = gr->gr_name;
      }
   StrLoc((*rp)->fields[5]) = alcstr(group, strlen(group));
   SetStrLen((*rp)->fields[5], strlen(group));
#endif                                  /* NT */

}

#if !NT
/*
 * Create a record of type posix_rusage
 * (defined in posix.icn because it's too painful for iconc if we
 * add a new record type here) and initialise the fields with the
 * fields from the struct rusage.  Because this allocates memory that
 * may trigger a garbage collection, the pointer parameters dp and rp
 * should point at tended variables.
 */
void rusage2rec(struct rusage *usg, struct descrip *dp, struct b_record **rp)
{
   int i;
   tended struct b_record *utime_rp, *stime_rp;
   dptr timeval_constr;

   /*
    * Initialize fields 0 and 1 to posix_timeval records.
    */
   if (!(timeval_constr = rec_structor("posix_timeval")))
      syserr("failed to create posix record constructor");
   Protect(utime_rp = alcrecd(2, BlkLoc(*timeval_constr)),syserr("allocation"));
   Protect(stime_rp = alcrecd(2, BlkLoc(*timeval_constr)),syserr("allocation"));

   dp->dword = D_Record;
   dp->vword.bptr = (union block *)(*rp);
   (*rp)->fields[0].dword = D_Record;
   (*rp)->fields[0].vword.bptr = (union block *)utime_rp;
   (*rp)->fields[1].dword = D_Record;
   (*rp)->fields[1].vword.bptr = (union block *)stime_rp;
   MakeInt(usg->ru_utime.tv_sec, &(utime_rp->fields[0]));
   MakeInt(usg->ru_utime.tv_usec, &(utime_rp->fields[1]));
   MakeInt(usg->ru_stime.tv_sec, &(stime_rp->fields[0]));
   MakeInt(usg->ru_stime.tv_usec, &(stime_rp->fields[1]));

   /*
    * The rest of the rusage are (long) integers.
    */
   for (i = 2; i < 9; i++)
     (*rp)->fields[i].dword = D_Integer;

   IntVal((*rp)->fields[2]) = (word)usg->ru_maxrss;
   IntVal((*rp)->fields[3]) = (word)usg->ru_minflt;
   IntVal((*rp)->fields[4]) = (word)usg->ru_majflt;
   IntVal((*rp)->fields[5]) = (word)usg->ru_inblock;
   IntVal((*rp)->fields[6]) = (word)usg->ru_oublock;
   IntVal((*rp)->fields[7]) = (word)usg->ru_nvcsw;
   IntVal((*rp)->fields[8]) = (word)usg->ru_nivcsw;
}
#endif                                          /* NT */

struct descrip posix_lock = {D_Null};
struct descrip posix_timeval = {D_Null};
struct descrip posix_rusage = {D_Null};
struct descrip posix_stat = {D_Null};
struct descrip posix_message = {D_Null};
struct descrip posix_passwd = {D_Null};
struct descrip posix_group = {D_Null};
struct descrip posix_servent = {D_Null};
struct descrip posix_hostent = {D_Null};

/*
 * Build the constructor for record type name, with the n field names in
 * fldnames, and publish it in *dp.  Two threads can ask for the same type
 * before either has published it.  Build it outside the caller's hold
 * of MTX_DR_TBL: dynrecord() takes that lock itself.  Then publish *dp
 * under the lock.  Readers check *dp under the lock too, so a thread
 * that finds it set also sees its block.  Returns NULL if dynrecord()
 * fails.
 */
static dptr posix_structor(dptr dp, char *name, char **fldnames, int n)
{
   int i, built;
   struct descrip s;
   struct descrip fields[14];
   struct b_proc *bp;

   MUTEX_LOCKID(MTX_DR_TBL);
   built = !is:null(*dp);
   MUTEX_UNLOCKID(MTX_DR_TBL);
   if (!built) {
      AsgnCStr(s, name);
      for (i = 0; i < n; i++)
         AsgnCStr(fields[i], fldnames[i]);
      bp = (struct b_proc *)dynrecord(&s, fields, n);
      MUTEX_LOCKID(MTX_DR_TBL);
      if (is:null(*dp) && bp != NULL) {
         dp->vword.bptr = (union block *)bp;
         dp->dword = D_Proc;
         }
      built = !is:null(*dp);
      MUTEX_UNLOCKID(MTX_DR_TBL);
      }
   return built ? dp : NULL;
}

static char *posix_lock_fields[] = { "value", "pid" };
static char *posix_message_fields[PMSG_NFIELDS] = {
   "addr", "msg", "saddr", "daddr", "ttl", "proto", "sport", "dport", "type" };
static char *posix_servent_fields[] = { "name", "aliases", "port", "proto" };
static char *posix_hostent_fields[] = { "name", "aliases", "addresses" };
static char *posix_timeval_fields[] = { "sec", "usec" };
static char *posix_rusage_fields[] = { "utime", "stime", "maxrss", "minflt",
   "majflt", "inblock", "oublock", "nvcsw", "nivcsw" };
static char *posix_group_fields[] = { "name", "passwd", "gid", "members" };
static char *posix_passwd_fields[] = { "name", "passwd", "uid", "gid",
   "gecos", "dir", "shell" };
static char *posix_stat_fields[] = { "dev", "ino", "mode", "nlink", "uid",
   "gid", "rdev", "size", "atime", "mtime", "ctime", "blksize", "blocks",
   "symlink" };

dptr rec_structor(char *name)
{
   int i;
   struct descrip s;

   if (!strcmp(name, "posix_lock"))
      return posix_structor(&posix_lock, "posix_lock",
                            posix_lock_fields, ElemCount(posix_lock_fields));
   else if (!strcmp(name, "posix_message"))
      return posix_structor(&posix_message, "posix_message",
                            posix_message_fields,
                            ElemCount(posix_message_fields));
   else if (!strcmp(name, "posix_servent"))
      return posix_structor(&posix_servent, "posix_servent",
                            posix_servent_fields,
                            ElemCount(posix_servent_fields));
   else if (!strcmp(name, "posix_hostent"))
      return posix_structor(&posix_hostent, "posix_hostent",
                            posix_hostent_fields,
                            ElemCount(posix_hostent_fields));
   else if (!strcmp(name, "posix_timeval"))
      return posix_structor(&posix_timeval, "posix_timeval",
                            posix_timeval_fields,
                            ElemCount(posix_timeval_fields));
   else if (!strcmp(name, "posix_rusage"))
      return posix_structor(&posix_rusage, "posix_rusage",
                            posix_rusage_fields,
                            ElemCount(posix_rusage_fields));
   else if (!strcmp(name, "posix_group"))
      return posix_structor(&posix_group, "posix_group",
                            posix_group_fields, ElemCount(posix_group_fields));
   else if (!strcmp(name, "posix_passwd"))
      return posix_structor(&posix_passwd, "posix_passwd",
                            posix_passwd_fields,
                            ElemCount(posix_passwd_fields));
   else if (!strcmp(name, "posix_stat"))
      return posix_structor(&posix_stat, "posix_stat",
                            posix_stat_fields, ElemCount(posix_stat_fields));

   /*
    * called rec_structor on something else ?! try globals...
    */
   MakeStr(name, strlen(name), &s);
   for (i = 0; i < n_globals; ++i)
      if (eq(&s, &gnames[i])) {
         if (is:proc(globals[i]))
            return &globals[i];
         else
            return 0;
         }

   return 0;
}

/*
 * Sockets
 *
 * IMPORTANT NOTE: IPv6 (AF_INET6) is NOT implemented.
 *
 * There are two routines that are provided (via open()) - connect (for a
 * client) and listen (for servers).
 *
 * Four procedures are not required for starting a TCP server, we combine
 * them. The standard BSD way of doing it is:
 *
 *   s = socket(INET|UNIX, SOCK_STREAM, 0);
 *   bind(s, address);
 *   listen(s, n);
 *   while (fd = accept(s, &fromaddress)) { fork/exec; close(fd); }
 *
 * We combine all these into a single "listen" facility. One small wrinkle
 * is that in the usual scenario, bind and listen as well as socket
 * construction are only done once and accept is called repeatedly. We have
 * to keep track of whether this is the first time this address has been
 * open()ed and if so, construct a socket and do the bind/listen. (This
 * approach is not 100% equivalent to the BSD method, but who ever writes
 * servers that create multiple (different) sockets to listen on the same
 * address?)
 *
 * As for address family to be used, we guess that from the address - if it
 * contains a ':' (host:port) then it is an AF_INET socket; otherwise an
 * AF_UNIX socket. For AF_INET sockets, a missing 'host' component implies a
 * connection is to be made to the same machine. In the case of a listening
 * socket, a missing 'host' means listen on every interface available (i.e.
 * INADDR_ANY) otherwise it specifies the interface to listen on. It is an
 * error for this interface to not be on the local host (obviously).
 *
 * For clients, the setup is much simpler; just create the socket and call
 * connect, which returns an fd. We do both in the one procedure "connect".
 *
 * UDP is just simpler - no listen or accept, only bind for sock_listen;
 * and for sock_connect it's basically the same except that it must be
 * AF_INET.
 *
 * Implementation note: we blithely return an fd (which is an int) in a FILE*
 * to be stored in the descriptor. This is wrong, wrong, wrong. We need to
 * add another type which appears to be an Icon file but instead of storing
 * a FILE* it stores an int.
 * FIXME: see above paragraph
 */

static int sock_get (char *);
static int sock_put (char *, int);
static int sock_claim (int);
static int sock_track (int);

/*
 * We also stash the sockaddr structs we created with host and port info for
 * UDP and raw sockets (and let's hope we don't run out of file descriptors).
 *
 * All because for UDP connect/send doesn't do what sendto does. (At least
 * on Linux 2.0.36).  Raw uses the same sendto path.  sock_close() frees
 * the retained addrinfo via sock_release_fd_meta().
 *
 * Threads open, use and close sockets at once, and an open() may move
 * the table: MTX_SOCK_MAP guards it.
 */

static struct addrinfo **saddrs;
static int saddrs_n;

/*
 * Copy the destination saved for fd to *ss.  Returns its length, or 0 if
 * there is none.
 */
static int sock_saved_dest(int fd, struct sockaddr_storage *ss)
{
   int len = 0;

   MUTEX_LOCKID(MTX_SOCK_MAP);
   if (saddrs != NULL && fd >= 0 && fd < saddrs_n && saddrs[fd] != NULL &&
       saddrs[fd]->ai_addrlen <= sizeof(*ss)) {
      len = (int)saddrs[fd]->ai_addrlen;
      memcpy(ss, saddrs[fd]->ai_addr, len);
      }
   MUTEX_UNLOCKID(MTX_SOCK_MAP);
   return len;
}

/*
 * Save the destination sa for fd, or forget it if sa is NULL.  Returns 0
 * if there is no memory for it.
 */
static int sock_save_dest(int fd, struct addrinfo *sa)
{
   struct addrinfo *old = NULL, **na;
   int ok = 1;

   MUTEX_LOCKID(MTX_SOCK_MAP);
   if (sa != NULL && fd >= saddrs_n) {
      na = realloc(saddrs, (fd + 1) * sizeof(struct addrinfo *));
      if (na == NULL)
         ok = 0;
      else {
         memset(na + saddrs_n, 0,
                (fd + 1 - saddrs_n) * sizeof(struct addrinfo *));
         saddrs = na;
         saddrs_n = fd + 1;
         }
      }
   if (ok && fd < saddrs_n) {
      old = saddrs[fd];
      saddrs[fd] = sa;
      }
   MUTEX_UNLOCKID(MTX_SOCK_MAP);
   if (old != NULL)
      freeaddrinfo(old);
   return ok;
}

/*
 * connect() on a blocking socket.  When a signal breaks into it, the
 * connection is still being made and a second connect() would fail:
 * wait for the end of the first.  Most systems restart connect() after
 * a handler set with SA_RESTART; Haiku returns EINTR.  Messaging files
 * use this too.  The caller counts itself out.
 */
int sock_connect_blocking(int s, struct sockaddr *sa, int len)
{
   int rc = connect(s, sa, len);

#if !NT
   if (rc < 0 && errno == EINTR) {
      struct sockaddr_storage peer;
      struct pollfd pfd;
      unsigned int n;
      int err;

      for (;;) {
         pfd.fd = s;
         pfd.events = POLLOUT;
         pfd.revents = 0;
         if (poll(&pfd, 1, -1) < 0) {
            if (errno == EINTR)
               continue;
            return -1;
            }
         n = sizeof(err);
         if (getsockopt(s, SOL_SOCKET, SO_ERROR, &err, &n) < 0)
            return -1;
         if (err != 0) {
            errno = err;
            return -1;
            }
         /* Only a peer proves the connection; see sock_connect_sa(). */
         n = sizeof(peer);
         if (getpeername(s, (struct sockaddr *)&peer, &n) == 0)
            return 0;
         if (errno != ENOTCONN)
            return -1;
         usleep(1000);
         }
      }
#endif                                  /* !NT */
   return rc;
}

/*
 * UDP open() stores the destination in saddrs[] and does not connect(2).
 * DTLS needs a connected datagram socket; connect using that saved peer.
 */
int sock_udp_connect_saved(int fd)
{
   struct sockaddr_storage ss;
   int len = sock_saved_dest(fd, &ss);

   if (len == 0)
      return -1;
   return connect(fd, (struct sockaddr *)&ss, len);
}

#define SOCK_RECV_SMALL 2048
#define SOCK_RECV_LARGE 65535

static void sock_release_fd_meta(int fd)
{
   if (fd < 0)
      return;
   sock_save_dest(fd, NULL);
   sock_meta_free(fd);
   sock_pend_free(fd);
}

/*
 * Per-fd peek metadata: raw proto= and joined multicast groups.
 * Independent of saddrs[] (which only tracks UDP/raw destinations).
 * MTX_SOCK_MAP guards the list; an entry belongs to the socket's user.
 */
struct sock_meta {
   int fd;
   int proto;                   /* IPPROTO_* for raw sockets; -1 unknown */
   char *groups;                /* comma-separated join list, malloc'd */
   struct sock_meta *next;
   };
static struct sock_meta *sock_metas;

static struct sock_meta *sock_meta_get(int fd, int create)
{
   struct sock_meta *m;

   MUTEX_LOCKID(MTX_SOCK_MAP);
   for (m = sock_metas; m != NULL; m = m->next)
      if (m->fd == fd)
         break;
   if (m == NULL && create &&
       (m = calloc(1, sizeof(struct sock_meta))) != NULL) {
      m->fd = fd;
      m->proto = -1;
      m->next = sock_metas;
      sock_metas = m;
      }
   MUTEX_UNLOCKID(MTX_SOCK_MAP);
   return m;
}

static void sock_meta_free(int fd)
{
   struct sock_meta **pp, *m;

   MUTEX_LOCKID(MTX_SOCK_MAP);
   for (pp = &sock_metas; (m = *pp) != NULL; pp = &m->next)
      if (m->fd == fd) {
         *pp = m->next;
         free(m->groups);
         free(m);
         break;
         }
   MUTEX_UNLOCKID(MTX_SOCK_MAP);
}

/*
 * Per-fd bytes of a line that sock_getstrg() took off a non-blocking
 * socket before the line was complete.  The next read on that
 * descriptor starts with them, so a line can wait across TLS records
 * and the bytes still reach the reader if the peer closes first.
 * sock_close() frees them with the descriptor.
 */
struct sock_pend {
   int fd;
   int off;                     /* first unread byte in buf */
   int n;                       /* unread bytes at buf+off */
   char *buf;
   struct sock_pend *next;
   };
static struct sock_pend *sock_pends;

/*
 * Copy kept bytes for fd into buf: at most maxi, and with line set,
 * none past the first newline.  The remainder stays where it is; the
 * next copy continues after these bytes.  Returns how many were copied.
 */
int sock_pend_take(int fd, char *buf, int maxi, int line)
{
   struct sock_pend **pp, *p;
   char *s, *nl;
   int n = 0;

   if (maxi <= 0)
      return 0;
   MUTEX_LOCKID(MTX_SOCK_MAP);
   for (pp = &sock_pends; (p = *pp) != NULL; pp = &p->next) {
      if (p->fd != fd)
         continue;
      s = p->buf + p->off;
      n = p->n < maxi ? p->n : maxi;
      if (line && (nl = memchr(s, '\n', n)) != NULL)
         n = nl - s + 1;
      memcpy(buf, s, n);
      p->off += n;
      p->n -= n;
      if (p->n == 0) {
         *pp = p->next;
         free(p->buf);
         free(p);
         }
      break;
      }
   MUTEX_UNLOCKID(MTX_SOCK_MAP);
   return n;
}

/*
 * Put n bytes back in front of any already kept for fd.  Returns 0 if
 * there is no memory for them.
 */
/*
 * Are bytes kept for fd?
 */
int sock_pend_has(int fd)
{
   struct sock_pend *p;
   int n = 0;

   MUTEX_LOCKID(MTX_SOCK_MAP);
   for (p = sock_pends; p != NULL; p = p->next)
      if (p->fd == fd) {
         n = p->n;
         break;
         }
   MUTEX_UNLOCKID(MTX_SOCK_MAP);
   return n > 0;
}

int sock_pend_unread(int fd, char *s, int n)
{
   struct sock_pend *p;
   char *nb;

   if (n <= 0)
      return 1;
   MUTEX_LOCKID(MTX_SOCK_MAP);
   for (p = sock_pends; p != NULL; p = p->next)
      if (p->fd == fd)
         break;
   if (p == NULL) {
      if ((p = calloc(1, sizeof(struct sock_pend))) == NULL) {
         MUTEX_UNLOCKID(MTX_SOCK_MAP);
         return 0;
         }
      p->fd = fd;
      p->next = sock_pends;
      sock_pends = p;
      }
   /*
    * A previous take left a gap in front of the live bytes.  Use it
    * when the new bytes fit, so a retry does not copy the tail.
    */
   if (p->buf != NULL && p->off >= n) {
      p->off -= n;
      memcpy(p->buf + p->off, s, n);
      p->n += n;
      }
   else {
      if ((nb = malloc(n + p->n)) == NULL) {
         MUTEX_UNLOCKID(MTX_SOCK_MAP);
         return 0;
         }
      memcpy(nb, s, n);
      if (p->n > 0)
         memcpy(nb + n, p->buf + p->off, p->n);
      free(p->buf);
      p->buf = nb;
      p->off = 0;
      p->n += n;
      }
   MUTEX_UNLOCKID(MTX_SOCK_MAP);
   return 1;
}

static void sock_pend_free(int fd)
{
   struct sock_pend **pp, *p;

   MUTEX_LOCKID(MTX_SOCK_MAP);
   for (pp = &sock_pends; (p = *pp) != NULL; pp = &p->next)
      if (p->fd == fd) {
         *pp = p->next;
         free(p->buf);
         free(p);
         break;
         }
   MUTEX_UNLOCKID(MTX_SOCK_MAP);
}

static void sock_meta_set_proto(int fd, int proto)
{
   struct sock_meta *m = sock_meta_get(fd, 1);
   if (m != NULL)
      m->proto = proto;
}

static int sock_meta_has_item(char *list, char *item)
{
   char *p, *q;
   size_t n;
   if (list == NULL || item == NULL)
      return 0;
   n = strlen(item);
   for (p = list; *p; ) {
      q = strchr(p, ',');
      if (q == NULL)
         return strcmp(p, item) == 0;
      if ((size_t)(q - p) == n && strncmp(p, item, n) == 0)
         return 1;
      p = q + 1;
      }
   return 0;
}

static void sock_meta_join(int fd, char *grp, char *src)
{
   struct sock_meta *m;
   char item[256];
   size_t olen, ilen;
   char *nbuf;

   if (grp == NULL || grp[0] == '\0')
      return;
   if (src != NULL && src[0] != '\0')
      snprintf(item, sizeof(item), "%s@%s", src, grp);
   else
      snprintf(item, sizeof(item), "%s", grp);
   m = sock_meta_get(fd, 1);
   if (m == NULL)
      return;
   if (sock_meta_has_item(m->groups, item))
      return;
   ilen = strlen(item);
   if (m->groups == NULL) {
      m->groups = malloc(ilen + 1);
      if (m->groups != NULL)
         memcpy(m->groups, item, ilen + 1);
      return;
      }
   olen = strlen(m->groups);
   nbuf = realloc(m->groups, olen + 1 + ilen + 1);
   if (nbuf == NULL)
      return;
   nbuf[olen] = ',';
   memcpy(nbuf + olen + 1, item, ilen + 1);
   m->groups = nbuf;
}

static void sock_meta_leave(int fd, char *grp, char *src)
{
   struct sock_meta *m;
   char item[256], *p, *q, *dst;
   size_t n;

   if (grp == NULL || grp[0] == '\0')
      return;
   m = sock_meta_get(fd, 0);
   if (m == NULL || m->groups == NULL)
      return;
   if (src != NULL && src[0] != '\0')
      snprintf(item, sizeof(item), "%s@%s", src, grp);
   else
      snprintf(item, sizeof(item), "%s", grp);
   n = strlen(item);
   dst = m->groups;
   for (p = m->groups; *p; ) {
      q = strchr(p, ',');
      if (q == NULL) {
         if (!(strlen(p) == n && strncmp(p, item, n) == 0)) {
            if (dst != m->groups)
               *dst++ = ',';
            while (*p)
               *dst++ = *p++;
            }
         break;
         }
      if (!((size_t)(q - p) == n && strncmp(p, item, n) == 0)) {
         if (dst != m->groups)
            *dst++ = ',';
         while (p < q)
            *dst++ = *p++;
         }
      p = q + 1;
      }
   *dst = '\0';
}

/*
 * Boolean peek: success + "yes", or success + &null for false.
 * Failure is reserved for "this field cannot answer."
 */
int filepeek_yes(int truth, dptr rv)
{
   if (!truth) {
      *rv = nulldesc;
      return FILEPEEK_OK;
      }
   Protect(StrLoc(*rv) = alcstr("yes", 3), return FILEPEEK_ERR);
   SetStrLen(*rv, 3);
   return FILEPEEK_OK;
}

static int filepeek_tblput(union block **pbp, dptr key, dptr val)
{
   tended struct descrip s;
   union block **pd;
   struct b_telem *te;
   uword hn;
   int res;

   s.dword = D_Table;
   BlkLoc(s) = *pbp;
   hn = hash(key);
   Protect(te = alctelem(), return FILEPEEK_ERR);
   pd = memb(*pbp, key, hn, &res);
   if (res == 0) {
      Blk(*pbp, Table)->size++;
      te->clink = *pd;
      *pd = (union block *)te;
      te->hashnum = hn;
      te->tref = *key;
      te->tval = *val;
      if (TooCrowded(*pbp))
         hgrow(*pbp);
      }
   else {
      deallocate((union block *)te);
      te = (struct b_telem *)*pd;
      te->tval = *val;
      }
   return FILEPEEK_OK;
}

int filepeek_snapshot(const struct filepeek_field *tab, void *h, dptr rv)
{
   tended struct descrip tbl, key, val;
   tended union block *bp;
   int i, rc, nslots;
   word n;

   if (tab == NULL)
      return FILEPEEK_ERR;
   nslots = 0;
   for (i = 0; tab[i].name != NULL; i++)
      nslots++;
   Protect(bp = hmake(T_Table, (word)0, (word)(nslots > 0 ? nslots : 8)),
           return FILEPEEK_ERR);
   bp->Table.defvalue = nulldesc;
   tbl.dword = D_Table;
   BlkLoc(tbl) = bp;

   for (i = 0; tab[i].name != NULL; i++) {
      rc = (*tab[i].get)(h, &val);
      if (rc == FILEPEEK_ERR)
         return FILEPEEK_ERR;
      if (rc != FILEPEEK_OK)
         continue;
      n = (word)strlen(tab[i].name);
      Protect(StrLoc(key) = alcstr(tab[i].name, n), return FILEPEEK_ERR);
      SetStrLen(key, n);
      if (filepeek_tblput(&BlkLoc(tbl), &key, &val) != FILEPEEK_OK)
         return FILEPEEK_ERR;
      }
   *rv = tbl;
   return FILEPEEK_OK;
}

int filepeek_lookup(const struct filepeek_field *tab, void *h,
                    char *name, dptr rv, int unknown_err)
{
   int i;

   if (tab == NULL || name == NULL)
      return FILEPEEK_ERR;
   if (strcmp(name, "*") == 0)
      return filepeek_snapshot(tab, h, rv);
   for (i = 0; tab[i].name != NULL; i++)
      if (strcasecmp(name, tab[i].name) == 0)
         return (*tab[i].get)(h, rv);
   set_errortext(unknown_err);
   return FILEPEEK_ERR;
}

char *filepeek_field_tab(const struct filepeek_field *tab, int i)
{
   if (tab == NULL || i < 0 || tab[i].name == NULL)
      return NULL;
   return tab[i].name;
}

int filepeek_key_nth_tab(const struct filepeek_field *tab, void *h,
                         int i, dptr key)
{
   tended struct descrip val;
   char *name;
   int rc;
   word n;

   if (tab == NULL)
      return -1;
   while ((name = filepeek_field_tab(tab, i)) != NULL) {
      i++;
      rc = (*tab[i - 1].get)(h, &val);
      if (rc == FILEPEEK_OK) {
         n = (word)strlen(name);
         Protect(StrLoc(*key) = alcstr(name, n), return -1);
         SetStrLen(*key, n);
         return i;
         }
      if (rc == FILEPEEK_ERR)
         return -1;
      }
   return 0;
}

/*
 * Yield the next populated field name starting at index i.
 * Unpopulated fields are skipped. Returns the index after the
 * yielded name, 0 if exhausted, -1 on error.
 */
int filepeek_key_nth(void *h, int i,
                     int (*peek)(void *, char *, dptr),
                     char *(*field)(void *, int),
                     dptr key)
{
   char *name;
   tended struct descrip val;
   int rc;
   word n;

   while ((name = field(h, i)) != NULL) {
      i++;
      rc = peek(h, name, &val);
      if (rc == FILEPEEK_OK) {
         n = (word)strlen(name);
         Protect(StrLoc(*key) = alcstr(name, n), return -1);
         SetStrLen(*key, n);
         return i;
         }
      if (rc == FILEPEEK_ERR)
         return -1;
      }
   return 0;
}

int filepeek_alclist(dptr rv)
{
   struct b_list *lp;
   Protect(lp = alclist(0, MinListSlots), return FILEPEEK_ERR);
   rv->dword = D_List;
   BlkLoc(*rv) = (union block *)lp;
   return FILEPEEK_OK;
}

int filepeek_list_putstr(dptr lst, char *s, word n)
{
   tended struct descrip elem;
   if (s == NULL)
      return FILEPEEK_FAIL;
   elem = emptystr;
   Protect(StrLoc(elem) = alcstr(s, n), return FILEPEEK_ERR);
   SetStrLen(elem, n);
   c_put(lst, &elem);
   return FILEPEEK_OK;
}

int filepeek_csv_list(char *csv, dptr rv)
{
   tended struct descrip lst;
   char *p, *q;
   word n;
   int rc;

   if (csv == NULL || csv[0] == '\0')
      return FILEPEEK_FAIL;
   lst = nulldesc;
   if (filepeek_alclist(&lst) != FILEPEEK_OK)
      return FILEPEEK_ERR;
   for (p = csv; *p; p = q ? q + 1 : p + n) {
      q = strchr(p, ',');
      n = q ? (word)(q - p) : (word)strlen(p);
      if (n > 0) {
         rc = filepeek_list_putstr(&lst, p, n);
         if (rc != FILEPEEK_OK)
            return rc;
         }
      if (!q)
         break;
      }
   if (BlkD(lst, List)->size <= 0)
      return FILEPEEK_FAIL;
   *rv = lst;
   return FILEPEEK_OK;
}

#if !defined(MAXHOSTNAMELEN)
#define MAXHOSTNAMELEN 32
#endif                                  /* MAXHOSTNAMELEN */

/*
 * debugging function to dump addrinfo struct
 */
int dump_addrinfo(struct addrinfo *ai)
{
        struct addrinfo *runp;
        char hostbuf[50], portbuf[10];
        for (runp = ai; runp != NULL; runp = runp->ai_next) {
                printf("family: %d, socktype: %d, protocol: %d, ",
                       runp->ai_family, runp->ai_socktype, runp->ai_protocol);
                (void) getnameinfo(
                        runp->ai_addr, runp->ai_addrlen,
                        hostbuf, sizeof(hostbuf),
                        portbuf, sizeof(portbuf),
                        NI_NUMERICHOST | NI_NUMERICSERV
                );
                printf("host: %s, port: %s\n", hostbuf, portbuf);
        }
        return 0;
}

char* print_sockaddr(struct sockaddr* sa, char* buf, int buflen ) {
  switch(sa->sa_family) {
  case AF_INET: {
    struct sockaddr_in *addr_in = (struct sockaddr_in *)sa;
    return (char *) inet_ntop(AF_INET, &(addr_in->sin_addr), buf, buflen);
    break;
  }
  case AF_INET6: {
    struct sockaddr_in6 *addr_in6 = (struct sockaddr_in6 *)sa;
    return (char *)  inet_ntop(AF_INET6, &(addr_in6->sin6_addr), buf, buflen);
    break;
  }
  default:
    break;
  }
  return NULL;
}

/*
 * get port, IPv4 or IPv6:
 */
int get_sa_port(struct sockaddr *sa)
{
    if (sa->sa_family == AF_INET)
        return ntohs(((struct sockaddr_in*)sa)->sin_port);
    if (sa->sa_family == AF_INET6)
        return ntohs(((struct sockaddr_in6*)sa)->sin6_port);
    return 0;
}

char* print_sockaddrport(struct sockaddr* sa, char* buf, int buflen ) {
  switch(sa->sa_family) {
  case AF_INET: {
    struct sockaddr_in *addr_in = (struct sockaddr_in *)sa;
    if ((inet_ntop(AF_INET, &(addr_in->sin_addr), buf, buflen)) == NULL)
      return NULL;
    break;
  }
  case AF_INET6: {
    struct sockaddr_in6 *addr_in6 = (struct sockaddr_in6 *)sa;
    if ((inet_ntop(AF_INET6, &(addr_in6->sin6_addr), buf, buflen)) == NULL)
      return NULL;

    break;
  }
  default:
    break;
  }
  return NULL;
}

/*
 * sock_unbracket() - an IPv6 address may be written in brackets,
 * "[::1]", as in "[::1]:8080", so the port reads apart from the address.
 * Returns the host without them (copied into buf) or host itself.
 */
char *sock_unbracket(char *host, char *buf, int buflen)
{
   int n;

   if (host == NULL || host[0] != '[')
      return host;
   n = strlen(host);
   if (n < 3 || host[n - 1] != ']' || n - 2 >= buflen)
      return host;
   memcpy(buf, host + 1, n - 2);
   buf[n - 2] = '\0';
   return buf;
}

/*
 * Is service a port number up to 65535, or no number at all?
 */
static int sock_port_ok(char *service)
{
   word n = 0;

   for (; isdigit((unsigned char)*service); service++)
      if ((n = n * 10 + (*service - '0')) > 65535)
         return 0;
   return 1;
}

struct addrinfo *uni_getaddrinfo(char* addr, char* p, int sock_type, int family){
  int nohost = 0, rc, sock, proto;
  struct addrinfo hints, *res0;
  char *service, hostbuf[NI_MAXHOST];

  /*
   * Raw sockets often have no port (ICMP et al.).  TCP/UDP still require
   * a non-zero numeric port string, matching historical open() behavior.
   */
  if (sock_type == SOCK_T_RAW)
     service = (p && p[0]) ? p : NULL;
  else {
     if (p == NULL || p[0] == '\0' || atoi(p) == 0) {
        errno = ENXIO;
        return NULL;
        }
     service = p;
     }

  /* Most resolvers take a larger port number and wrap it around. */
  if (service != NULL && !sock_port_ok(service)) {
     set_gaierrortext(EAI_SERVICE);
     return NULL;
     }

  if (addr == NULL || addr[0] == '\0')
    nohost = 1;
  else
    addr = sock_unbracket(addr, hostbuf, sizeof(hostbuf));
#if NT
  if (!StartupWinSocket()) return 0;
#endif                                  /*NT*/

  if (sock_type == SOCK_T_DGRAM) {
     sock = SOCK_DGRAM;
     proto = IPPROTO_UDP;
     }
  else if (sock_type == SOCK_T_RAW) {
     sock = SOCK_RAW;
     proto = 0;                         /* real protocol chosen at socket() */
     }
  else {
     sock = SOCK_STREAM;
     proto = IPPROTO_TCP;
     }

  INIT_ADDRINFO_HINTS(hints, family, sock, (nohost?AI_PASSIVE:0), proto);
  /* Name resolution can block; let GC proceed meanwhile. */
  DEC_NARTHREADS;
  rc = getaddrinfo((nohost?NULL:addr), service, &hints, &res0);
  INC_NARTHREADS_CONTROLLED;
  if (rc != 0) {
    set_gaierrortext(rc);
    return NULL;
  }

  //dump_addrinfo(res0);
  return res0;
 }

/*
 * Socket attribute support.  Trailing arguments to open() on network
 * modes may be "name=value" strings which are applied to the socket
 * with setsockopt().  Two passes are made over the attribute list,
 * because some options (the reuse flags) only have effect if they are
 * set between socket() and bind(); those are applied in a "prebind"
 * pass and everything else after the socket is bound/created.
 * Attributes are applied in the order given, which matters for
 * multicast: an "iface" attribute selects the interface used by any
 * "join" attributes that follow it.
 *
 * DWIM defaults (overridable with an explicit attribute):
 *   - listeners get reuseaddr=yes (UNIX); multicast receivers (a group
 *     bind or join=) and parallel opens also get reuseport=yes where
 *     available, and reuseaddr=yes on Windows
 *   - binding a UDP socket to a multicast group address joins it (ASM);
 *     source@group:port or source= joins that group as SSM instead
 *   - no iface=: join on all IPv4 interfaces; multicast send uses the
 *     first non-loopback IPv4 address (else loopback).  mcastloop (on
 *     by default) still delivers a local copy on that interface.
 *   - connecting/sending to 255.255.255.255 enables SO_BROADCAST
 */

static char *sock_attr_names[] = {
   "reuseaddr", "reuseport", "broadcast", "rcvbuf", "sndbuf",
   "join", "leave", "source", "ttl", "mcastloop", "iface",
   "proto", "hdrincl", "pktinfo", "timeout", NULL
   };

int is_sock_attr(char *name)
{
   int i;
   for (i = 0; sock_attr_names[i]; i++)
      if (strcasecmp(name, sock_attr_names[i]) == 0)
         return 1;
   return 0;
}

/*
 * Boolean attribute values follow the verifyPeer convention: exactly
 * "yes" or "no".  Returns 1/0, or -1 for anything else.
 */
static int sock_attr_bool(char *val)
{
   if (strcmp(val, "yes") == 0)
      return 1;
   if (strcmp(val, "no") == 0)
      return 0;
   return -1;
}

/*
 * Number attribute values (rcvbuf, sndbuf, ttl) are whole decimal
 * numbers that fit an int.  Returns 1 and sets *out, or 0 for anything else.
 */
static int sock_attr_int(char *val, int *out)
{
   char *end;
   long n;
   if (!isdigit((unsigned char)*val))
      return 0;
   errno = 0;
   n = strtol(val, &end, 10);
   if (*end != '\0' || errno == ERANGE || n > INT_MAX)
      return 0;
   *out = (int)n;
   return 1;
}

/*
 * open_timeout_attr() - find timeout=N among open()'s attributes, the
 * named form of a leading integer time limit in milliseconds.  Returns
 * 1 and sets *t when found (the last one wins), 0 when absent, and -1
 * with &errortext set to err when a value is not a whole number.
 */
int open_timeout_attr(dptr attr, int n, C_integer *t, int err)
{
   int a, v, found = 0;
   word len;
   char buf[24];
   for (a = 0; a < n; a++) {
      if (is:null(attr[a]) || !is:string(attr[a]))
         continue;
      if (StrLen(attr[a]) < 8 ||
          strncasecmp(StrLoc(attr[a]), "timeout=", 8) != 0)
         continue;
      len = StrLen(attr[a]) - 8;
      if (len < 1 || len >= (word)sizeof(buf)) {
         set_errortext_with_val(err, "timeout");
         return -1;
         }
      memcpy(buf, StrLoc(attr[a]) + 8, len);
      buf[len] = '\0';
      if (!sock_attr_int(buf, &v)) {
         set_errortext_with_val(err, "timeout");
         return -1;
         }
      *t = v;
      found = 1;
      }
   return found;
}

/*
 * Map a proto= value (name or number) to an IP protocol number.
 * Returns 1 on success, 0 if unrecognized or unavailable on this host.
 */
static int sock_lookup_proto(char *val, int *proto_out)
{
   int i, n, all_digits = 1;
   static struct { char *name; int proto; } names[] = {
      { "icmp",   IPPROTO_ICMP },
      { "icmpv6", IPPROTO_ICMPV6 },
      { "icmp6",  IPPROTO_ICMPV6 },
      { "igmp",   IPPROTO_IGMP },
      { "tcp",    IPPROTO_TCP },
      { "udp",    IPPROTO_UDP },
      { "gre",    47 },                 /* GRE (IANA) */
      { "ospf",   89 },                 /* OSPFIGP (IANA) */
      { "pim",    103 },                /* PIM (IANA); IPPROTO_PIM is not universal */
      { "raw",    IPPROTO_RAW },
      { NULL,     0 }
      };

   if (val == NULL || val[0] == '\0')
      return 0;
   for (i = 0; names[i].name; i++)
      if (strcasecmp(val, names[i].name) == 0) {
         if (names[i].proto < 0)
            return 0;
         *proto_out = names[i].proto;
         return 1;
         }
   for (i = 0; val[i]; i++)
      if (val[i] < '0' || val[i] > '9') {
         all_digits = 0;
         break;
         }
   if (!all_digits)
      return 0;
   n = atoi(val);
   if (n < 0 || n > 255)
      return 0;
   *proto_out = n;
   return 1;
}

/*
 * Find proto= among open() attributes.  Returns 1 if found and valid,
 * 0 if absent, -1 if present but invalid (&errortext set).
 */
static int sock_attr_proto(dptr attr, int nattr, int *proto_out)
{
   tended char *tmps;
   char abuf[256], *val;
   int a;
   C_integer tmpint;

   for (a = 0; a < nattr; a++) {
      if (is:null(attr[a]))
         continue;
      if (a == 0 && cnv:C_integer(attr[a], tmpint))
         continue;
      if (!cnv:C_string(attr[a], tmps))
         continue;
      if (strlen(tmps) < 3 || strlen(tmps) >= sizeof(abuf) ||
          tmps[0] == '=' || strchr(tmps, '=') == NULL)
         continue;
      strcpy(abuf, tmps);
      val = strchr(abuf, '=');
      *val++ = '\0';
      if (strcasecmp(abuf, "proto") != 0)
         continue;
      if (!sock_lookup_proto(val, proto_out)) {
         errno = 0;
         set_errortext_with_val(1310, tmps);
         return -1;
         }
      return 1;
      }
   return 0;
}

/*
 * Address family of a socket.  Works on unbound sockets too, since the
 * family is fixed at socket creation.
 */
static int sock_family(int s)
{
   struct sockaddr_storage ss;
   unsigned int sslen = sizeof(ss);
   memset(&ss, 0, sizeof(ss));
   if (getsockname(s, (struct sockaddr *)&ss, &sslen) < 0)
      return AF_INET;
   return ss.ss_family;
}

/*
 * rtt does not see the system headers, so feature tests on their macros
 * must be handed to the C compiler with #passthru (as for
 * IP_ADD_SOURCE_MEMBERSHIP below).  Where an option is missing it becomes
 * -1: setsockopt() then fails with ENOPROTOOPT, which is what the
 * pktinfo attribute reports, and no control message ever matches.
 */
#passthru #ifndef IP_PKTINFO
#passthru #define IP_PKTINFO -1
#passthru struct in_pktinfo { struct in_addr ipi_addr; };
#passthru #endif
#passthru #ifndef IP_RECVTTL
#passthru #define IP_RECVTTL -1
#passthru #endif
/*
 * FreeBSD reports the destination with IP_RECVDSTADDR (a struct in_addr)
 * rather than Linux/macOS IP_PKTINFO.  -1 means the platform has no such
 * option, and setsockopt is not called.
 */
#passthru #ifndef IP_RECVDSTADDR
#passthru #define IP_RECVDSTADDR -1
#passthru #endif
#passthru #ifndef IPV6_RECVPKTINFO
#passthru #define IPV6_RECVPKTINFO -1
#passthru #endif
#passthru #ifndef IPV6_PKTINFO
#passthru #define IPV6_PKTINFO -1
#passthru #ifndef __APPLE__
#passthru struct in6_pktinfo { struct in6_addr ipi6_addr; unsigned int ipi6_ifindex; };
#passthru #endif
#passthru #endif
#passthru #ifndef IPV6_RECVHOPLIMIT
#passthru #define IPV6_RECVHOPLIMIT -1
#passthru #endif
#passthru #ifndef IPV6_HOPLIMIT
#passthru #define IPV6_HOPLIMIT -1
#passthru #endif
/* the control-message type that carries the TTL (an int on Linux) */
#passthru #ifdef __linux__
#passthru #define SOCK_TTL_CMSG IP_TTL
#passthru #else
#passthru #define SOCK_TTL_CMSG IP_RECVTTL
#passthru #endif

/*
 * pktinfo=yes asks the kernel to deliver, with each received datagram,
 * the destination address and the TTL / hop limit (ancillary data that
 * receive() turns into the daddr, dport and ttl fields).  The kernel
 * options are the only state: receive() always reads with recvmsg() and
 * finds control messages only when these are on.  An IPv6 socket also
 * asks for the IPv4 equivalents so IPv4-mapped traffic is covered; that
 * part is best effort.  Returns 0, or -1 with errno set.
 */
#if !NT
/*
 * Set one socket option.  opt < 0 means this platform has no such option.
 * Returns 0, or -1 with errno set.
 */
static int sock_set_one(int s, int level, int opt, int on)
{
   if (opt < 0) {
      errno = ENOPROTOOPT;
      return -1;
      }
   return setsockopt(s, level, opt, (char *)&on, sizeof(on));
}
#endif                                  /* !NT */

static int sock_set_pktinfo(int s, int on)
{
#if NT
   errno = EINVAL;                      /* recvmsg() path not implemented */
   return -1;
#else                                   /* NT */
   int rc;

   errno = ENOPROTOOPT;
   if (sock_family(s) == AF_INET6) {
      rc = sock_set_one(s, IPPROTO_IPV6, IPV6_RECVPKTINFO, on);
      /* the rest is best effort: hop limit, and IPv4-mapped traffic */
      (void) sock_set_one(s, IPPROTO_IPV6, IPV6_RECVHOPLIMIT, on);
      (void) sock_set_one(s, IPPROTO_IP, IP_PKTINFO, on);
      (void) sock_set_one(s, IPPROTO_IP, IP_RECVDSTADDR, on);
      (void) sock_set_one(s, IPPROTO_IP, IP_RECVTTL, on);
      }
   else {
      /*
       * Linux and macOS take IP_PKTINFO.  FreeBSD does not have it;
       * IP_RECVDSTADDR carries the destination address instead.
       */
      rc = sock_set_one(s, IPPROTO_IP, IP_PKTINFO, on);
      if (rc != 0)
         rc = sock_set_one(s, IPPROTO_IP, IP_RECVDSTADDR, on);
      if (rc == 0)
         (void) sock_set_one(s, IPPROTO_IP, IP_RECVTTL, on);
      }
   return rc;
#endif                                  /* NT */
}

/*
 * Current state of pktinfo: 1 on, 0 off, -1 when it cannot be queried.
 */
#if !NT
/* 1 if opt is on, 0 if off, -1 if it cannot be queried. */
static int sock_get_one(int s, int level, int opt)
{
   int on = 0;
   unsigned int olen = sizeof(on);

   if (opt < 0)
      return -1;
   if (getsockopt(s, level, opt, (char *)&on, &olen) == 0)
      return on != 0;
   return -1;
}
#endif                                  /* !NT */

static int sock_get_pktinfo(int s)
{
#if NT
   return -1;
#else                                   /* NT */
   int on;

   if (sock_family(s) == AF_INET6) {
      on = sock_get_one(s, IPPROTO_IPV6, IPV6_RECVPKTINFO);
      if (on < 0)
         on = sock_get_one(s, IPPROTO_IPV6, IPV6_PKTINFO);
      return on;
      }
   on = sock_get_one(s, IPPROTO_IP, IP_PKTINFO);
   if (on < 0)
      on = sock_get_one(s, IPPROTO_IP, IP_RECVDSTADDR);
   return on;
#endif                                  /* NT */
}

/*
 * Is this a multicast group address?
 */
static int sockaddr_is_multicast(struct sockaddr *sa)
{
   if (sa->sa_family == AF_INET)
      return IN_MULTICAST(ntohl(((struct sockaddr_in *)sa)->sin_addr.s_addr));
   if (sa->sa_family == AF_INET6)
      return IN6_IS_ADDR_MULTICAST(&((struct sockaddr_in6 *)sa)->sin6_addr);
   return 0;
}

/*
 * Split a "source@group" host part (SSM, matching VLC/ffmpeg and RFC 4607
 * (S,G) order).  On success returns 1.  With '@': copies the source into
 * srcbuf, replaces host with the group, and sets *srcp to srcbuf.
 * Without '@': *srcp is NULL and host is unchanged.  Empty either side
 * fails with EINVAL.
 */
static int sock_split_group_source(char *host, char *srcbuf, size_t srcbuf_sz,
                                   char **srcp)
{
   char *at;
   size_t slen;

   *srcp = NULL;
   if ((at = strchr(host, '@')) == NULL)
      return 1;
   if (at == host || at[1] == '\0') {
      errno = EINVAL;
      return 0;
      }
   *at = '\0';
   slen = strlen(host);
   if (slen + 1 > srcbuf_sz) {
      errno = EINVAL;
      return 0;
      }
   memcpy(srcbuf, host, slen + 1);              /* source */
   memmove(host, at + 1, strlen(at + 1) + 1);   /* group into host */
   *srcp = srcbuf;
   return 1;
}

/*
 * These conditionals test macros from system headers, which rtt's
 * preprocessor cannot see; pass them through to the C compiler.
 * (#passthru only keeps its position at file scope, so options that
 * may be missing are defined to -1 here rather than #ifdef'ed in the
 * function bodies; setsockopt(-1) fails cleanly at run time.)
 */
#passthru #if !defined(IPV6_JOIN_GROUP) && defined(IPV6_ADD_MEMBERSHIP)
#passthru #define IPV6_JOIN_GROUP IPV6_ADD_MEMBERSHIP
#passthru #endif
#passthru #ifndef SO_REUSEPORT
#passthru #define SO_REUSEPORT -1
#passthru #endif
#passthru #ifndef IP_HDRINCL
#passthru #define IP_HDRINCL -1
#passthru #endif
#passthru #ifndef IPPROTO_ICMPV6
#passthru #define IPPROTO_ICMPV6 -1
#passthru #endif
#passthru #ifndef IPPROTO_PIM
#passthru #define IPPROTO_PIM -1
#passthru #endif
#passthru #ifndef IPPROTO_RAW
#passthru #define IPPROTO_RAW -1
#passthru #endif
#passthru #ifndef IP_ADD_SOURCE_MEMBERSHIP
#passthru #define IP_ADD_SOURCE_MEMBERSHIP -1
#passthru #define UNICON_NO_IP_MREQ_SOURCE 1
#passthru #endif
#passthru #ifdef UNICON_NO_IP_MREQ_SOURCE
#passthru struct ip_mreq_source { struct in_addr imr_multiaddr, imr_interface, imr_sourceaddr; };
#passthru #endif
#passthru #if !defined(IPV6_LEAVE_GROUP) && defined(IPV6_DROP_MEMBERSHIP)
#passthru #define IPV6_LEAVE_GROUP IPV6_DROP_MEMBERSHIP
#passthru #endif
#passthru #ifndef IP_DROP_SOURCE_MEMBERSHIP
#passthru #define IP_DROP_SOURCE_MEMBERSHIP -1
#passthru #endif
#passthru #ifndef MCAST_JOIN_SOURCE_GROUP
#passthru #define MCAST_JOIN_SOURCE_GROUP -1
#passthru #define MCAST_LEAVE_SOURCE_GROUP -1
#passthru #define UNICON_NO_GROUP_SOURCE_REQ 1
#passthru #endif
#passthru #ifdef UNICON_NO_GROUP_SOURCE_REQ
#passthru struct group_source_req {
#passthru    unsigned int gsr_interface;
#passthru    struct sockaddr_storage gsr_group;
#passthru    struct sockaddr_storage gsr_source;
#passthru };
#passthru #endif

/*
 * Fill a group_source_req for an IPv6 SSM join/leave.
 */
static int sock_fill_gsr6(struct group_source_req *gsr, char *grp, char *src,
                          unsigned int if6)
{
   struct sockaddr_in6 *g6, *s6;

   if (src == NULL)
      return -1;
   memset(gsr, 0, sizeof(*gsr));
   gsr->gsr_interface = if6;
   g6 = (struct sockaddr_in6 *)&gsr->gsr_group;
   s6 = (struct sockaddr_in6 *)&gsr->gsr_source;
   g6->sin6_family = AF_INET6;
   s6->sin6_family = AF_INET6;
   /*
    * sin6_len exists on BSD/macOS.  Use config macros rtt can see,
    * not SIN6_LEN: #passthru ifdefs do not wrap following statements
    * inside functions (file-scope only).
    */
#if defined(BSD_4_4_LITE) || defined(MacOS)
   g6->sin6_len = sizeof(*g6);
   s6->sin6_len = sizeof(*s6);
#endif                                  /* BSD_4_4_LITE || MacOS */
   if (inet_pton(AF_INET6, grp, &g6->sin6_addr) != 1 ||
       inet_pton(AF_INET6, src, &s6->sin6_addr) != 1) {
      errno = EINVAL;
      return -1;
      }
   return 0;
}

/*
 * Winsock socket calls often leave errno 0; pull WSAGetLastError() so
 * soft-success checks and set_syserrortext() see the real code.
 */
static void sock_winsock_errno(void)
{
#if NT
   if (errno == 0) {
      int wsa = WSAGetLastError();
      if (wsa != 0)
         errno = wsa;
      }
#endif                                  /* NT */
}

/*
 * True if errno means an idempotent multicast membership change
 * (already a member / already not a member).  CRT EINVAL (22) and
 * WSAEINVAL (10022) are different values on Windows.
 */
static int sock_mcast_idempotent_err(void)
{
   sock_winsock_errno();
   if (errno == EADDRINUSE || errno == EADDRNOTAVAIL || errno == EINVAL)
      return 1;
#if NT
   if (errno == WSAEINVAL)
      return 1;
#endif                                  /* NT */
   return 0;
}

/*
 * IPv6 SSM join or leave via MCAST_JOIN/LEAVE_SOURCE_GROUP.
 * One setsockopt only: no multi-iface walks or ifindex retries.
 * Those patterns have triggered macOS kernel panics in IPv6 source
 * filter teardown (in6_mcast).  Prefer an explicit iface= so if6 is
 * non-zero; already-member / already-gone is success.
 */
static int sock_ssm6(int s, char *grp, char *src, unsigned int if6, int join)
{
   struct group_source_req gsr;
   int rc, opt;

   if (sock_fill_gsr6(&gsr, grp, src, if6) < 0)
      return -1;
   opt = join ? MCAST_JOIN_SOURCE_GROUP : MCAST_LEAVE_SOURCE_GROUP;
   rc = setsockopt(s, IPPROTO_IPV6, opt, (char *)&gsr, sizeof(gsr));
   if (rc < 0 && sock_mcast_idempotent_err())
      return 0;
   return rc;
}

/*
 * One ASM/SSM join attempt.  Already-member is success.
 */
static int sock_join_on_if(int s, struct in_addr g4, char *src,
                           struct in_addr if4)
{
   int rc;

   if (src == NULL) {
      struct ip_mreq mreq;
      memset(&mreq, 0, sizeof(mreq));
      mreq.imr_multiaddr = g4;
      mreq.imr_interface = if4;
      rc = setsockopt(s, IPPROTO_IP, IP_ADD_MEMBERSHIP,
                      (char *)&mreq, sizeof(mreq));
      }
   else {
      struct ip_mreq_source mreqs;
      struct in_addr s4;
      if (inet_pton(AF_INET, src, &s4) != 1) {
         errno = EINVAL;
         return -1;
         }
      memset(&mreqs, 0, sizeof(mreqs));
      mreqs.imr_multiaddr = g4;
      mreqs.imr_sourceaddr = s4;
      mreqs.imr_interface = if4;
      rc = setsockopt(s, IPPROTO_IP, IP_ADD_SOURCE_MEMBERSHIP,
                      (char *)&mreqs, sizeof(mreqs));
      }
   if (rc < 0 && sock_mcast_idempotent_err())
      return 0;
   return rc;
}

/*
 * Join a multicast group.  grp is the group address; src, when not
 * NULL, is a source address for a source-specific (SSM) join.  if4/if6
 * select the interface.  When if4 is INADDR_ANY (no iface= attribute),
 * join on every IPv4 interface so same-host and multi-homed receives
 * work without naming a NIC; an explicit iface= still joins only that one.
 */
static int sock_join_group(int s, char *grp, char *src,
                           struct in_addr if4, unsigned int if6)
{
   struct in_addr g4;
   struct in6_addr g6;
   int rc = -1;

   if (inet_pton(AF_INET, grp, &g4) == 1) {
      if (if4.s_addr != htonl(INADDR_ANY))
         return sock_join_on_if(s, g4, src, if4);
#if UNIX
      {
         struct ifaddrs *ifa0 = NULL, *ifa;
         int ok = 0, saw = 0;

         if (getifaddrs(&ifa0) == 0) {
            for (ifa = ifa0; ifa != NULL; ifa = ifa->ifa_next) {
               struct in_addr ifa4;
               if (ifa->ifa_addr == NULL ||
                   ifa->ifa_addr->sa_family != AF_INET)
                  continue;
               if (!(ifa->ifa_flags & IFF_UP))
                  continue;
               ifa4 = ((struct sockaddr_in *)ifa->ifa_addr)->sin_addr;
               saw = 1;
               if (sock_join_on_if(s, g4, src, ifa4) == 0)
                  ok = 1;
               }
            freeifaddrs(ifa0);
            }
         if (ok)
            return 0;
         if (saw) {
            /* every per-iface join failed; fall through to INADDR_ANY */
            ;
            }
         }
#endif                                  /* UNIX */
      return sock_join_on_if(s, g4, src, if4);
      }
   else if (inet_pton(AF_INET6, grp, &g6) == 1) {
      if (src != NULL)
         return sock_ssm6(s, grp, src, if6, 1);
      {
      struct ipv6_mreq mreq6;
      memset(&mreq6, 0, sizeof(mreq6));
      mreq6.ipv6mr_multiaddr = g6;
      mreq6.ipv6mr_interface = if6;
      rc = setsockopt(s, IPPROTO_IPV6, IPV6_JOIN_GROUP,
                      (char *)&mreq6, sizeof(mreq6));
      if (rc < 0 && sock_mcast_idempotent_err())
         return 0;
      if (rc < 0)
         sock_winsock_errno();
      return rc;
      }
      }
   errno = EINVAL;
   return -1;
}

/*
 * If the caller did not set iface=, pick an outbound multicast interface.
 * Prefer a non-loopback IPv4 address so packets can leave the host;
 * IP_MULTICAST_LOOP (kernel default on) still delivers a local copy to
 * receivers that joined on that interface.  Fall back to 127.0.0.1 when
 * the host has no other UP address.
 */
static void sock_ensure_mcast_if(int s)
{
   struct in_addr cur, pick;
   unsigned int olen;

   if (sock_family(s) != AF_INET)
      return;
   olen = sizeof(cur);
   if (getsockopt(s, IPPROTO_IP, IP_MULTICAST_IF,
                  (char *)&cur, &olen) == 0 &&
       cur.s_addr != htonl(INADDR_ANY) && cur.s_addr != 0)
      return;                           /* explicit iface= already applied */

   pick.s_addr = htonl(INADDR_LOOPBACK);
#if UNIX
   {
      struct ifaddrs *ifa0 = NULL, *ifa;
      if (getifaddrs(&ifa0) == 0) {
         for (ifa = ifa0; ifa != NULL; ifa = ifa->ifa_next) {
            struct in_addr a;
            if (ifa->ifa_addr == NULL ||
                ifa->ifa_addr->sa_family != AF_INET)
               continue;
            if (!(ifa->ifa_flags & IFF_UP) ||
                (ifa->ifa_flags & IFF_LOOPBACK))
               continue;
            a = ((struct sockaddr_in *)ifa->ifa_addr)->sin_addr;
            if (a.s_addr == htonl(INADDR_ANY))
               continue;
            pick = a;
            break;
            }
         freeifaddrs(ifa0);
         }
      }
#endif                                  /* UNIX */
   setsockopt(s, IPPROTO_IP, IP_MULTICAST_IF,
              (char *)&pick, sizeof(pick));
}

/*
 * Parse an iface value: IPv4 dotted address, numeric interface index,
 * or an interface name ("en0" / "eth0" / "lo0" on UNIX; "loopback_0"
 * etc. on Windows).  "lo" and "lo0" are accepted as the IPv6 loopback
 * interface on Windows too (mapped via if_nametoindex("loopback_0")).
 * On success sets *have4/*have6 and the corresponding if4/if6 values.
 */
static int sock_parse_iface(char *val, long ival,
                              struct in_addr *if4, unsigned int *if6,
                              int *have4, int *have6)
{
   struct in_addr a;
   unsigned int idx;

   *have4 = *have6 = 0;
   if (inet_pton(AF_INET, val, &a) == 1) {
      *if4 = a;
      *have4 = 1;
      return 1;
      }
   if (val[0] != '\0' && strspn(val, "0123456789") == strlen(val)) {
      *if6 = (unsigned int)ival;
      *have6 = 1;
      return 1;
      }
   idx = if_nametoindex(val);
#if NT
   /*
    * UNIX-style loopback names show up in portable examples/tests;
    * Windows exports the NDIS name "loopback_0" instead.
    */
   if (idx == 0 && (strcmp(val, "lo") == 0 || strcmp(val, "lo0") == 0))
      idx = if_nametoindex("loopback_0");
#endif                                  /* NT */
   if (idx == 0) {
      errno = EINVAL;
      return 0;
      }
   *if6 = idx;
   *have6 = 1;
#if UNIX
   {
      struct ifaddrs *ifa0, *ifa;

      if (getifaddrs(&ifa0) == 0) {
         for (ifa = ifa0; ifa != NULL; ifa = ifa->ifa_next) {
            if (ifa->ifa_addr == NULL || ifa->ifa_name == NULL)
               continue;
            if (ifa->ifa_addr->sa_family != AF_INET)
               continue;
            if (strcmp(ifa->ifa_name, val) != 0)
               continue;
            *if4 = ((struct sockaddr_in *)ifa->ifa_addr)->sin_addr;
            *have4 = 1;
            break;
            }
         freeifaddrs(ifa0);
         }
      }
#endif                                  /* UNIX */
   return 1;
}

/*
 * Leave a multicast group previously joined with sock_join_group().
 * DROP must use the same interface as the matching join; when the
 * caller omits iface= and getsockopt(IP_MULTICAST_IF) did not recover
 * it (seen on some Linux/musl builds), retry INADDR_ANY and each local
 * IPv4 address.  Already-not-a-member is success.
 */
static int sock_leave_group(int s, char *grp, char *src,
                            struct in_addr if4, unsigned int if6)
{
   struct in_addr g4;
   struct in6_addr g6;
   int rc = -1;

   if (inet_pton(AF_INET, grp, &g4) == 1) {
      if (src == NULL) {
         struct ip_mreq mreq;
         memset(&mreq, 0, sizeof(mreq));
         mreq.imr_multiaddr = g4;
         mreq.imr_interface = if4;
         rc = setsockopt(s, IPPROTO_IP, IP_DROP_MEMBERSHIP,
                         (char *)&mreq, sizeof(mreq));
         if (rc < 0 && if4.s_addr != htonl(INADDR_ANY)) {
            mreq.imr_interface.s_addr = htonl(INADDR_ANY);
            rc = setsockopt(s, IPPROTO_IP, IP_DROP_MEMBERSHIP,
                            (char *)&mreq, sizeof(mreq));
            }
#if UNIX
         /*
          * Drop on every iface: a no-iface join membership may exist on
          * several NICs, and a mismatched single DROP looks like failure.
          */
         {
            struct ifaddrs *ifa0 = NULL, *ifa;
            int ok = (rc == 0);
            if (getifaddrs(&ifa0) == 0) {
               for (ifa = ifa0; ifa != NULL; ifa = ifa->ifa_next) {
                  if (ifa->ifa_addr == NULL ||
                      ifa->ifa_addr->sa_family != AF_INET)
                     continue;
                  mreq.imr_interface =
                     ((struct sockaddr_in *)ifa->ifa_addr)->sin_addr;
                  if (setsockopt(s, IPPROTO_IP, IP_DROP_MEMBERSHIP,
                                 (char *)&mreq, sizeof(mreq)) == 0)
                     ok = 1;
                  }
               freeifaddrs(ifa0);
               }
            if (ok)
               rc = 0;
            }
#endif                                  /* UNIX */
         }
      else {
         struct ip_mreq_source mreqs;
         struct in_addr s4;
         if (inet_pton(AF_INET, src, &s4) != 1) {
            errno = EINVAL;
            return -1;
            }
         memset(&mreqs, 0, sizeof(mreqs));
         mreqs.imr_multiaddr = g4;
         mreqs.imr_sourceaddr = s4;
         mreqs.imr_interface = if4;
         rc = setsockopt(s, IPPROTO_IP, IP_DROP_SOURCE_MEMBERSHIP,
                         (char *)&mreqs, sizeof(mreqs));
         if (rc < 0 && if4.s_addr != htonl(INADDR_ANY)) {
            mreqs.imr_interface.s_addr = htonl(INADDR_ANY);
            rc = setsockopt(s, IPPROTO_IP, IP_DROP_SOURCE_MEMBERSHIP,
                            (char *)&mreqs, sizeof(mreqs));
            }
         }
      }
   else if (inet_pton(AF_INET6, grp, &g6) == 1) {
      if (src != NULL)
         return sock_ssm6(s, grp, src, if6, 0);
      {
      struct ipv6_mreq mreq6;
      memset(&mreq6, 0, sizeof(mreq6));
      mreq6.ipv6mr_multiaddr = g6;
      mreq6.ipv6mr_interface = if6;
      rc = setsockopt(s, IPPROTO_IPV6, IPV6_LEAVE_GROUP,
                      (char *)&mreq6, sizeof(mreq6));
      if (rc < 0 && if6 != 0) {
         mreq6.ipv6mr_interface = 0;
         rc = setsockopt(s, IPPROTO_IPV6, IPV6_LEAVE_GROUP,
                         (char *)&mreq6, sizeof(mreq6));
         }
      }
      }
   else {
      errno = EINVAL;
      return -1;
      }

   /*
    * Already-not-a-member: success.  Linux uses EADDRNOTAVAIL; some
    * stacks (macOS) report EINVAL for DROP when the group was never
    * joined; Windows often reports WSAEINVAL, or fails with errno left
    * at 0 and nothing useful in WSAGetLastError().
    */
   if (rc < 0 && sock_mcast_idempotent_err())
      return 0;
   if (rc < 0) {
      sock_winsock_errno();
      if (errno == 0)
         return 0;
      }
   return rc;
}

/*
 * When open() is not given an explicit "4" or "6" flag but a join
 * attribute is present, the group address determines what kind of
 * socket must be created (an IPv4 join on an IPv6 wildcard socket
 * fails with EINVAL).  Returns AF_INET/AF_INET6/AF_UNSPEC.
 */
int sock_attrs_af(dptr attr, int nattr)
{
   tended char *tmps;
   char grp[64], *e;
   struct in_addr g4;
   struct in6_addr g6;
   int a;

   for (a = 0; a < nattr; a++) {
      if (is:null(attr[a]))
         continue;
      if (!cnv:C_string(attr[a], tmps))
         continue;
      if (strncasecmp(tmps, "join=", 5) != 0)
         continue;
      SAFE_strncpy(grp, tmps+5, sizeof(grp));
      if ((e = strchr(grp, ',')) != NULL)
         *e = '\0';
      if (inet_pton(AF_INET, grp, &g4) == 1)
         return AF_INET;
      if (inet_pton(AF_INET6, grp, &g6) == 1)
         return AF_INET6;
      }
   return AF_UNSPEC;
}

/*
 * True if open() was given a join= attribute, that is, the socket is a
 * multicast receiver even when it binds the wildcard address.
 */
static int sock_open_joins(dptr attr, int nattr)
{
   tended char *tmps;
   int a;

   for (a = 0; a < nattr; a++) {
      if (is:null(attr[a]))
         continue;
      if (!cnv:C_string(attr[a], tmps))
         continue;
      if (strncasecmp(tmps, "join=", 5) == 0)
         return 1;
      }
   return 0;
}

/*
 * True if open() was given at least one socket attribute (not SSL and
 * not a leading timeout integer).  Used to decide whether a cache hit
 * can be a pure File alias or needs an independent socket.
 */
static int sock_open_has_attrs(dptr attr, int nattr)
{
   tended char *tmps;
   char abuf[256], *eq;
   int a;
   C_integer tmpint;

   for (a = 0; a < nattr; a++) {
      if (is:null(attr[a]))
         continue;
      if (a == 0 && cnv:C_integer(attr[a], tmpint))
         continue;
      if (!cnv:C_string(attr[a], tmps))
         continue;
      if (strlen(tmps) < 3 || strlen(tmps) >= sizeof(abuf))
         continue;
      strcpy(abuf, tmps);
      if ((eq = strchr(abuf, '=')) == NULL || eq == abuf || eq[1] == '\0')
         continue;
      *eq = '\0';
      if (is_sock_attr(abuf))
         return 1;
      }
   return 0;
}

/*
 * Parse and apply "name=value" socket attributes from open()'s trailing
 * arguments to socket s.  Attributes belonging to the other pass, SSL
 * attributes, and a leading integer timeout argument are skipped.
 * autojoin, when not NULL, is a multicast group the socket was bound to:
 * it is joined after the post-bind attributes, honoring any iface
 * among them, unless an explicit join attribute takes over memberships.
 * autosource (from source@group in the address) selects an SSM join of
 * that group instead of ASM; source= attributes do the same and may be
 * repeated for multiple sources.  Returns 1 on success; returns 0 with
 * &errortext/errno set on failure.
 */
int apply_sock_attrs(int s, int prebind, dptr attr, int nattr,
                     char *autojoin, char *autosource, int join_only)
{
   tended char *tmps;
   char abuf[256], *val, *src;
   long ival;
   int a, rc, on, is_pre, saw_join = 0, saw_source = 0;
   C_integer tmpint;
   struct in_addr mcif4;
   unsigned int mcif6 = 0, olen;

   /*
    * Seed the join interface from the socket's current iface, so a
    * prior Attrib(f, "iface=...") (or setsockopt) is honored by a
    * later join= in a separate apply_sock_attrs() call.
    */
   mcif4.s_addr = htonl(INADDR_ANY);
   olen = sizeof(mcif4);
   if (getsockopt(s, IPPROTO_IP, IP_MULTICAST_IF, (char *)&mcif4, &olen) < 0)
      mcif4.s_addr = htonl(INADDR_ANY);
   olen = sizeof(mcif6);
   if (getsockopt(s, IPPROTO_IPV6, IPV6_MULTICAST_IF, (char *)&mcif6, &olen) < 0)
      mcif6 = 0;

   for (a = 0; a < nattr; a++) {
      if (is:null(attr[a]))
         continue;
      /* the first extra argument may be an integer connection timeout */
      if (a == 0 && cnv:C_integer(attr[a], tmpint))
         continue;
      if (!cnv:C_string(attr[a], tmps)) {
         errno = 0;                     /* &errortext carries the error */
         set_errortext(1310);
         return 0;
         }

      /*
       * Attributes have the form name=value; same sanity checks as the
       * SSL attribute parser.  Split a private copy: cnv:C_string can
       * return the caller's own string storage (see cnv_c_str), which
       * must not be mutated because later passes parse it again.
       */
      if (strlen(tmps) < 3 || strlen(tmps) >= sizeof(abuf) ||
          tmps[0] == '=' || tmps[strlen(tmps)-1] == '=' ||
          strchr(tmps, '=') == NULL) {
         errno = 0;                     /* &errortext carries the error */
         set_errortext_with_val(1310, tmps);
         return 0;
         }
      strcpy(abuf, tmps);
      val = strchr(abuf, '=');
      *val++ = '\0';

      if (!is_sock_attr(abuf)) {
#if HAVE_LIBSSL
         if (is_ssl_attr(abuf))
            continue;                   /* handled by create_ssl_context() */
#endif                                  /* HAVE_LIBSSL */
         errno = 0;                     /* &errortext carries the error */
         set_errortext_with_val(1310, tmps);
         return 0;
         }

      /* timeout= is open()'s; see open_timeout_attr() */
      if (strcasecmp(abuf, "timeout") == 0) {
         int ms;
         if (!sock_attr_int(val, &ms)) {
            errno = 0;
            set_errortext_with_val(1310, tmps);
            return 0;
            }
         continue;
         }

      /*
       * Cache-hit opens share the kernel socket with earlier aliases.
       * Only additive membership (join=/source=) is allowed; leave= and
       * option changes would retune traffic for every live File.
       */
      if (join_only &&
          strcasecmp(abuf, "join") != 0 && strcasecmp(abuf, "source") != 0) {
         errno = 0;
         set_errortext_with_val(1310, tmps);
         return 0;
         }

      /* skip attributes that belong to the other pass */
      is_pre = (strcasecmp(abuf, "reuseaddr") == 0 ||
                strcasecmp(abuf, "reuseport") == 0);
      if (is_pre != (prebind != 0))
         continue;

      /* boolean attributes take yes/no, like verifyPeer */
      if (strcasecmp(abuf, "reuseaddr") == 0 || strcasecmp(abuf, "reuseport") == 0 ||
          strcasecmp(abuf, "broadcast") == 0 || strcasecmp(abuf, "mcastloop") == 0 ||
          strcasecmp(abuf, "hdrincl") == 0 || strcasecmp(abuf, "pktinfo") == 0) {
         if ((on = sock_attr_bool(val)) < 0) {
            errno = 0;
            set_errortext_with_val(1310, tmps);
            return 0;
            }
         }

      ival = atol(val);
      if (strcasecmp(abuf, "rcvbuf") == 0 || strcasecmp(abuf, "sndbuf") == 0 ||
          strcasecmp(abuf, "ttl") == 0) {
         int n;
         if (!sock_attr_int(val, &n)) {
            errno = 0;
            set_errortext_with_val(1310, tmps);
            return 0;
            }
         ival = n;
         }

      rc = 0;

      if (strcasecmp(abuf, "reuseaddr") == 0)
         rc = setsockopt(s, SOL_SOCKET, SO_REUSEADDR, (char *)&on, sizeof(on));
      else if (strcasecmp(abuf, "reuseport") == 0) {
         /*
          * Without SO_REUSEPORT (Windows) it is always off: "no" has
          * nothing to do, and "yes" is a bad attribute.
          */
         if (SO_REUSEPORT < 0) {
            if (on) {
               errno = 0;
               set_errortext_with_val(1310, tmps);
               return 0;
               }
            }
         else
            rc = setsockopt(s, SOL_SOCKET, SO_REUSEPORT, (char *)&on,
                            sizeof(on));
         }
      else if (strcasecmp(abuf, "broadcast") == 0)
         rc = setsockopt(s, SOL_SOCKET, SO_BROADCAST, (char *)&on, sizeof(on));
      else if (strcasecmp(abuf, "hdrincl") == 0)
         rc = setsockopt(s, IPPROTO_IP, IP_HDRINCL, (char *)&on, sizeof(on));
      else if (strcasecmp(abuf, "pktinfo") == 0)
         rc = sock_set_pktinfo(s, on);
      else if (strcasecmp(abuf, "proto") == 0)
         rc = 0;                        /* consumed at socket() for SOCK_RAW */
      else if (strcasecmp(abuf, "rcvbuf") == 0) {
         int sz = ival;
         rc = setsockopt(s, SOL_SOCKET, SO_RCVBUF, (char *)&sz, sizeof(sz));
         }
      else if (strcasecmp(abuf, "sndbuf") == 0) {
         int sz = ival;
         rc = setsockopt(s, SOL_SOCKET, SO_SNDBUF, (char *)&sz, sizeof(sz));
         }
      else if (strcasecmp(abuf, "ttl") == 0) {
         /*
          * Set both unicast and multicast hop limits.  The stack uses
          * whichever matches the destination; one attr covers UDP/raw.
          * A stream socket has no multicast limit, so TCP sets only
          * the unicast one.
          */
         int stype = 0;
         unsigned int stlen = sizeof(stype);
         int mcast = getsockopt(s, SOL_SOCKET, SO_TYPE, (char *)&stype,
                                &stlen) != 0 || stype != SOCK_STREAM;
         if (sock_family(s) == AF_INET6) {
            int hops = ival;
            rc = setsockopt(s, IPPROTO_IPV6, IPV6_UNICAST_HOPS,
                            (char *)&hops, sizeof(hops));
            if (rc == 0 && mcast)
               rc = setsockopt(s, IPPROTO_IPV6, IPV6_MULTICAST_HOPS,
                               (char *)&hops, sizeof(hops));
            }
         else {
            int ttl4 = ival;
            unsigned char mttl = ival;
            rc = setsockopt(s, IPPROTO_IP, IP_TTL,
                            (char *)&ttl4, sizeof(ttl4));
            if (rc == 0 && mcast)
               rc = setsockopt(s, IPPROTO_IP, IP_MULTICAST_TTL,
                               (char *)&mttl, sizeof(mttl));
            }
         }
      else if (strcasecmp(abuf, "mcastloop") == 0) {
         if (sock_family(s) == AF_INET6) {
            unsigned int loop6 = on;
            rc = setsockopt(s, IPPROTO_IPV6, IPV6_MULTICAST_LOOP,
                            (char *)&loop6, sizeof(loop6));
            }
         else {
            unsigned char loop4 = on;
            rc = setsockopt(s, IPPROTO_IP, IP_MULTICAST_LOOP,
                            (char *)&loop4, sizeof(loop4));
            }
         }
      else if (strcasecmp(abuf, "iface") == 0) {
         struct in_addr ifa;
         unsigned int ifx = 0;
         int have4 = 0, have6 = 0;

         if (!sock_parse_iface(val, ival, &ifa, &ifx, &have4, &have6)) {
            errno = EINVAL;
            rc = -1;
            }
         else {
            if (have4)
               mcif4 = ifa;             /* also used by subsequent joins */
            if (have6)
               mcif6 = ifx;
            if (sock_family(s) == AF_INET6) {
               if (!have6) {
                  errno = EINVAL;
                  rc = -1;
                  }
               else
                  rc = setsockopt(s, IPPROTO_IPV6, IPV6_MULTICAST_IF,
                                  (char *)&mcif6, sizeof(mcif6));
               }
            else if (have4)
               rc = setsockopt(s, IPPROTO_IP, IP_MULTICAST_IF,
                               (char *)&ifa, sizeof(ifa));
            else if (have6)
               /* bare numeric index on an IPv4 socket */
               rc = setsockopt(s, IPPROTO_IPV6, IPV6_MULTICAST_IF,
                               (char *)&mcif6, sizeof(mcif6));
            else {
               errno = EINVAL;
               rc = -1;
               }
            }
         }
      else if (strcasecmp(abuf, "join") == 0) {
         saw_join = 1;
         if ((src = strchr(val, ',')) != NULL)
            *src++ = '\0';
         rc = sock_join_group(s, val, src, mcif4, mcif6);
         if (rc >= 0)
            sock_meta_join(s, val, src);
         }
      else if (strcasecmp(abuf, "leave") == 0) {
         if ((src = strchr(val, ',')) != NULL)
            *src++ = '\0';
         rc = sock_leave_group(s, val, src, mcif4, mcif6);
         if (rc >= 0)
            sock_meta_leave(s, val, src);
         }
      else if (strcasecmp(abuf, "source") == 0) {
         /*
          * SSM shortcut: join the group this socket was bound to, from
          * the given source.  Requires a multicast bind address; use
          * join=group,source when binding a wildcard instead.
          */
         if (autojoin == NULL) {
            errno = 0;
            set_errortext_with_val(1310, tmps);
            return 0;
            }
         saw_source = 1;
         rc = sock_join_group(s, autojoin, val, mcif4, mcif6);
         if (rc >= 0)
            sock_meta_join(s, autojoin, val);
         }

      if (rc < 0) {
         sock_winsock_errno();
         set_syserrortext(errno);
         return 0;
         }
      }

   /*
    * A socket bound to a multicast group address implicitly joins that
    * group (ASM), or does an SSM join when the address was source@group.
    * Explicit join attributes take manual control and suppress this;
    * source= attributes already joined above and suppress the ASM default
    * unless source@group also requests its own SSM membership.
    */
   if (autojoin != NULL && !prebind && !saw_join) {
      if (autosource != NULL) {
         if (sock_join_group(s, autojoin, autosource, mcif4, mcif6) < 0) {
            set_syserrortext(errno);
            return 0;
            }
         sock_meta_join(s, autojoin, autosource);
         }
      else if (!saw_source) {
         if (sock_join_group(s, autojoin, NULL, mcif4, mcif6) < 0) {
            set_syserrortext(errno);
            return 0;
            }
         sock_meta_join(s, autojoin, NULL);
         }
      }
   return 1;
}

/*
 * sattrib - get or set a socket attribute, WAttrib-style.
 *   str with '=' sets; without '=' queries.
 * Writes the result into *answer (string or integer) using abuf for
 * string results.  Returns Succeeded, Failed, or RunError.
 * Membership attributes (join/leave/source) are set-only.
 */
int sattrib(int s, char *str, long len, dptr answer, char *abuf)
{
   tended struct descrip attrd;
   char name[256], *eq;
   int on, v, af;
   unsigned int u, olen;
   unsigned char uc;
   struct in_addr ifa;

   if (len < 1 || len >= (long)sizeof(name))
      return RunError;
   memcpy(name, str, (size_t)len);
   name[len] = '\0';

   if ((eq = strchr(name, '=')) != NULL) {
      /*
       * Set: reuse apply_sock_attrs() so open() and Attrib() share one
       * implementation.  Both passes run so reuse* (pre-bind) and the
       * post-bind options are all reachable.  Bad names/values are
       * RunError (error 1310); setsockopt failures are Failed.
       */
      MakeStr(str, len, &attrd);
      {
      CURTSTATE();
      k_errornumber = 0;
      if (!apply_sock_attrs(s, 1, &attrd, 1, NULL, NULL, 0) ||
          !apply_sock_attrs(s, 0, &attrd, 1, NULL, NULL, 0)) {
         if (k_errornumber == 1310)
            return RunError;
         return Failed;
         }
      }
      return Succeeded;
      }

   /* query */
   if (!is_sock_attr(name))
      return RunError;
   if (strcasecmp(name, "join") == 0 || strcasecmp(name, "leave") == 0 ||
       strcasecmp(name, "source") == 0 || strcasecmp(name, "proto") == 0)
      return Failed;                    /* memberships/create-time only */

   af = sock_family(s);

   if (strcasecmp(name, "reuseaddr") == 0) {
      olen = sizeof(on);
      if (getsockopt(s, SOL_SOCKET, SO_REUSEADDR, (char *)&on, &olen) < 0)
         return Failed;
      strcpy(abuf, on ? "yes" : "no");
      MakeStr(abuf, strlen(abuf), answer);
      return Succeeded;
      }
   if (strcasecmp(name, "reuseport") == 0) {
      olen = sizeof(on);
      if (getsockopt(s, SOL_SOCKET, SO_REUSEPORT, (char *)&on, &olen) < 0)
         return Failed;
      strcpy(abuf, on ? "yes" : "no");
      MakeStr(abuf, strlen(abuf), answer);
      return Succeeded;
      }
   if (strcasecmp(name, "broadcast") == 0) {
      olen = sizeof(on);
      if (getsockopt(s, SOL_SOCKET, SO_BROADCAST, (char *)&on, &olen) < 0)
         return Failed;
      strcpy(abuf, on ? "yes" : "no");
      MakeStr(abuf, strlen(abuf), answer);
      return Succeeded;
      }
   if (strcasecmp(name, "hdrincl") == 0) {
      olen = sizeof(on);
      if (getsockopt(s, IPPROTO_IP, IP_HDRINCL, (char *)&on, &olen) < 0)
         return Failed;
      strcpy(abuf, on ? "yes" : "no");
      MakeStr(abuf, strlen(abuf), answer);
      return Succeeded;
      }
   if (strcasecmp(name, "pktinfo") == 0) {
      if ((on = sock_get_pktinfo(s)) < 0)
         return Failed;
      strcpy(abuf, on ? "yes" : "no");
      MakeStr(abuf, strlen(abuf), answer);
      return Succeeded;
      }
   if (strcasecmp(name, "rcvbuf") == 0) {
      olen = sizeof(v);
      if (getsockopt(s, SOL_SOCKET, SO_RCVBUF, (char *)&v, &olen) < 0)
         return Failed;
      MakeInt(v, answer);
      return Succeeded;
      }
   if (strcasecmp(name, "sndbuf") == 0) {
      olen = sizeof(v);
      if (getsockopt(s, SOL_SOCKET, SO_SNDBUF, (char *)&v, &olen) < 0)
         return Failed;
      MakeInt(v, answer);
      return Succeeded;
      }
   if (strcasecmp(name, "ttl") == 0) {
      /*
       * Setting ttl writes both the unicast and the multicast hop
       * limit.  Report the one this socket's traffic uses: multicast
       * when it joined a group or is bound or sends to a group
       * address, unicast otherwise.
       */
      struct sock_meta *m = sock_meta_get(s, 0);
      struct sockaddr_storage ss;
      unsigned int sslen;
      int mc = (m != NULL && m->groups != NULL && m->groups[0] != '\0');
      if (!mc && sock_saved_dest(s, &ss) > 0)
         mc = sockaddr_is_multicast((struct sockaddr *)&ss);
      sslen = sizeof(ss);
      if (!mc && getpeername(s, (struct sockaddr *)&ss, &sslen) == 0)
         mc = sockaddr_is_multicast((struct sockaddr *)&ss);
      sslen = sizeof(ss);
      if (!mc && getsockname(s, (struct sockaddr *)&ss, &sslen) == 0)
         mc = sockaddr_is_multicast((struct sockaddr *)&ss);
      if (af == AF_INET6) {
         olen = sizeof(v);
         if (getsockopt(s, IPPROTO_IPV6,
                        mc ? IPV6_MULTICAST_HOPS : IPV6_UNICAST_HOPS,
                        (char *)&v, &olen) < 0)
            return Failed;
         MakeInt(v, answer);
         }
      else if (mc) {
         olen = sizeof(uc);
         if (getsockopt(s, IPPROTO_IP, IP_MULTICAST_TTL,
                        (char *)&uc, &olen) < 0)
            return Failed;
         MakeInt((word)uc, answer);
         }
      else {
         olen = sizeof(v);
         if (getsockopt(s, IPPROTO_IP, IP_TTL, (char *)&v, &olen) < 0)
            return Failed;
         MakeInt(v, answer);
         }
      return Succeeded;
      }
   if (strcasecmp(name, "mcastloop") == 0) {
      if (af == AF_INET6) {
         olen = sizeof(u);
         if (getsockopt(s, IPPROTO_IPV6, IPV6_MULTICAST_LOOP,
                        (char *)&u, &olen) < 0)
            return Failed;
         on = u;
         }
      else {
         olen = sizeof(uc);
         if (getsockopt(s, IPPROTO_IP, IP_MULTICAST_LOOP,
                        (char *)&uc, &olen) < 0)
            return Failed;
         on = uc;
         }
      strcpy(abuf, on ? "yes" : "no");
      MakeStr(abuf, strlen(abuf), answer);
      return Succeeded;
      }
   if (strcasecmp(name, "iface") == 0) {
      if (af == AF_INET6) {
         olen = sizeof(u);
         if (getsockopt(s, IPPROTO_IPV6, IPV6_MULTICAST_IF,
                        (char *)&u, &olen) < 0)
            return Failed;
         MakeInt((word)u, answer);
         }
      else {
         olen = sizeof(ifa);
         if (getsockopt(s, IPPROTO_IP, IP_MULTICAST_IF,
                        (char *)&ifa, &olen) < 0)
            return Failed;
         if (inet_ntop(AF_INET, &ifa, abuf, 64) == NULL)
            return Failed;
         MakeStr(abuf, strlen(abuf), answer);
         }
      return Succeeded;
      }
   return RunError;
}

static int sock_peek_fd(void *h)
{
   return (int)(word)h;
}

static int sockg_proto(void *h, dptr rv)
{
   int fd = sock_peek_fd(h);
   struct sock_meta *m;

   m = sock_meta_get(fd, 0);
   if (m != NULL && m->proto >= 0) {
      MakeInt(m->proto, rv);
      return FILEPEEK_OK;
      }
#host #ifdef SO_PROTOCOL
   {
   int proto = 0;
   unsigned int len = sizeof(proto);
   if (getsockopt(fd, SOL_SOCKET, SO_PROTOCOL, (char *)&proto, &len) == 0) {
      MakeInt(proto, rv);
      return FILEPEEK_OK;
      }
   }
#host #endif
   return FILEPEEK_FAIL;
}

static int sockg_groups(void *h, dptr rv)
{
   struct sock_meta *m = sock_meta_get(sock_peek_fd(h), 0);
   if (m == NULL || m->groups == NULL || m->groups[0] == '\0')
      return FILEPEEK_FAIL;
   return filepeek_csv_list(m->groups, rv);
}

static int sockg_sattrib(void *h, dptr rv, char *name, int boolean)
{
   char abuf[256];
   tended struct descrip ans;
   int rc;

   rc = sattrib(sock_peek_fd(h), name, (long)strlen(name), &ans, abuf);
   if (rc != Succeeded)
      return FILEPEEK_FAIL;
   if (boolean && is:string(ans)) {
      if (StrLen(ans) == 2 && strncmp(StrLoc(ans), "no", 2) == 0)
         return filepeek_yes(0, rv);
      if (StrLen(ans) == 3 && strncmp(StrLoc(ans), "yes", 3) == 0)
         return filepeek_yes(1, rv);
      }
   if (is:string(ans)) {
      Protect(StrLoc(ans) = alcstr(StrLoc(ans), StrLen(ans)),
              return FILEPEEK_ERR);
      }
   *rv = ans;
   return FILEPEEK_OK;
}

static int sockg_ttl(void *h, dptr rv)       { return sockg_sattrib(h, rv, "ttl", 0); }
static int sockg_hdrincl(void *h, dptr rv)   { return sockg_sattrib(h, rv, "hdrincl", 1); }
static int sockg_pktinfo(void *h, dptr rv)   { return sockg_sattrib(h, rv, "pktinfo", 1); }
static int sockg_iface(void *h, dptr rv)     { return sockg_sattrib(h, rv, "iface", 0); }
static int sockg_mcastloop(void *h, dptr rv) { return sockg_sattrib(h, rv, "mcastloop", 1); }
static int sockg_reuseaddr(void *h, dptr rv) { return sockg_sattrib(h, rv, "reuseaddr", 1); }
static int sockg_reuseport(void *h, dptr rv) { return sockg_sattrib(h, rv, "reuseport", 1); }
static int sockg_broadcast(void *h, dptr rv) { return sockg_sattrib(h, rv, "broadcast", 1); }
static int sockg_rcvbuf(void *h, dptr rv)    { return sockg_sattrib(h, rv, "rcvbuf", 0); }
static int sockg_sndbuf(void *h, dptr rv)    { return sockg_sattrib(h, rv, "sndbuf", 0); }

static const struct filepeek_field sock_peek_tab[] = {
   {"proto",     sockg_proto},
   {"ttl",       sockg_ttl},
   {"hdrincl",   sockg_hdrincl},
   {"pktinfo",   sockg_pktinfo},
   {"iface",     sockg_iface},
   {"groups",    sockg_groups},
   {"mcastloop", sockg_mcastloop},
   {"reuseaddr", sockg_reuseaddr},
   {"reuseport", sockg_reuseport},
   {"broadcast", sockg_broadcast},
   {"rcvbuf",    sockg_rcvbuf},
   {"sndbuf",    sockg_sndbuf},
   {NULL, NULL}
};

int sock_peek(int fd, char *name, dptr rv)
{
   return filepeek_lookup(sock_peek_tab, (void *)(word)fd, name, rv, 1310);
}

char *sock_peek_field(int fd, int i)
{
   (void)fd;
   return filepeek_field_tab(sock_peek_tab, i);
}

int sock_peek_key_nth(int fd, int i, dptr key)
{
   return filepeek_key_nth_tab(sock_peek_tab, (void *)(word)fd, i, key);
}

/*
 * Empty handler for connection alarm signals (used for timeouts).
 */
/* static void on_alarm(int x)
{
}
*/

/*
 * Milliseconds since an arbitrary epoch, for a single connect deadline
 * shared by every resolved address. On Windows this is GetTickCount64,
 * declared by windows.h; see sys.h for the older-header fallback.
 */
long long sock_now_ms(void)
{
#if UNIX
   /*
    * Monotonic: a wall-clock step between addresses would give the
    * next attempt extra time, or skip it before the timeout elapsed.
    * #host so the C compiler, not rtt, sees whether CLOCK_MONOTONIC
    * exists. rtt does not include the system headers that define it.
    */
#if HAVE_CLOCK_GETTIME
#host #ifdef CLOCK_MONOTONIC
   struct timespec ts;
   if (clock_gettime(CLOCK_MONOTONIC, &ts) == 0)
      return (long long)ts.tv_sec * 1000 + ts.tv_nsec / 1000000;
#host #endif
#endif                                  /* HAVE_CLOCK_GETTIME */
   {
   struct timeval tv;
   if (gettimeofday(&tv, NULL) < 0)
      return 0;
   return (long long)tv.tv_sec * 1000 + tv.tv_usec / 1000;
   }
#elif NT
   return (long long)GetTickCount64();
#else                                   /* UNIX */
   return 0;
#endif                                  /* UNIX */
}

#if NT
/*
 * MinGW defines EWOULDBLOCK as a CRT errno, often 11 or 140.
 * Winsock reports that condition as WSAEWOULDBLOCK (10035).  receive()
 * retries when errno is EWOULDBLOCK, so store the CRT name.
 */
static int sock_wsa_errno(void)
{
   int e = WSAGetLastError();

   if (e == WSAEWOULDBLOCK)
      return EWOULDBLOCK;
   if (e == WSAEINTR)
      return EINTR;
   if (e == WSAETIMEDOUT)
      return ETIMEDOUT;
   return e;
}
#endif                                  /* NT */

/*
 * Wait until socket s has something to read, for at most timeout
 * milliseconds (0: just check; negative: no limit).  Counted out, so a
 * garbage collection in another thread does not wait for this one.
 * Returns 1 when readable, 0 with errno ETIMEDOUT when the time ran
 * out (as for a connect timeout), -1 on error with errno set.
 */
int sock_wait_readable(int s, int timeout)
{
   int rc;
#if NT
   fd_set rs;
   struct timeval tv, *tvp = NULL;

   FD_ZERO(&rs);
   FD_SET(s, &rs);
   if (timeout >= 0) {
      tv.tv_sec = timeout / 1000;
      tv.tv_usec = (timeout % 1000) * 1000;
      tvp = &tv;
      }
   DEC_NARTHREADS;
   rc = select(s + 1, &rs, NULL, NULL, tvp);
   INC_NARTHREADS_CONTROLLED;
   if (rc < 0)
      errno = sock_wsa_errno();
#else                                   /* NT */
   struct pollfd pfd;

   pfd.fd = s;
   pfd.events = POLLIN;
   pfd.revents = 0;
   DEC_NARTHREADS;
   do
      rc = poll(&pfd, 1, timeout < 0 ? -1 : timeout);
   while (rc < 0 && errno == EINTR && timeout < 0);
   INC_NARTHREADS_CONTROLLED;
#endif                                  /* NT */
   if (rc > 0)
      return 1;
   if (rc == 0) {
      errno = ETIMEDOUT;
      return 0;
      }
   return -1;
}

/*
 * Finish a TCP connect on an already-created socket.
 * Returns 1 with s connected, or 0 with s closed.
 * timeout is milliseconds; 0 waits without a limit. A timed-out select
 * sets errno to ETIMEDOUT.
 */
static int sock_connect_sa(int s, struct sockaddr *sa, int len, int timeout)
{
   int rc, saveflags = 0;

   if (timeout > 0) {
#if UNIX
      /* Save existing flags for restore later */
      saveflags = fcntl(s, F_GETFL, 0);
      if (saveflags < 0) {
         sock_close(s);
         return 0;
      }
      /* Turn on non-blocking flag - this will make connect
         return immediately.  */
      if (fcntl(s, F_SETFL, saveflags|O_NONBLOCK) < 0) {
         sock_close(s);
         return 0;
      }
#endif                                  /* UNIX */
#if NT
      /* Turn on non-blocking flag so connect will return immediately. */
      unsigned long imode = 1;
      if (ioctlsocket(s, FIONBIO, &imode) < 0) {
         errno = WSAGetLastError();
         sock_close(s);
         return 0;
      }
#endif                                  /* NT */
   }

   /* A blocking connect() can take a long time; let GC proceed. */
   {
   int connect_errno;
   DEC_NARTHREADS;
   if (timeout > 0)
      rc = connect(s, sa, len);
   else
      rc = sock_connect_blocking(s, sa, len);
   connect_errno = errno;
   INC_NARTHREADS_CONTROLLED;
   errno = connect_errno;
   }

   if (timeout > 0) {
#if UNIX
      /* Reset the old flags, but avoiding overwriting the value of errno */
      int connect_err = errno;
      if (fcntl(s, F_SETFL, saveflags) < 0) {
         sock_close(s);
         return 0;
      }
      errno = connect_err;

      if (rc < 0 && (errno == EINPROGRESS || errno == EINTR)) {
         /* The connect is in progress, so select() must be used to wait. */
         fd_set ws, es;
         struct timeval tv;
         int sc, cc;
         unsigned int cclen;

         long long deadline = sock_now_ms() + timeout, left = timeout;

         /* select() is never restarted after a signal: wait again. */
         do {
            tv.tv_sec = (long)(left / 1000);
            tv.tv_usec = (long)(1000 * (left % 1000));
            FD_ZERO(&ws);
            FD_SET(s, &ws);
            FD_ZERO(&es);
            FD_SET(s, &es);
            errno = 0;
            DEC_NARTHREADS;
            sc = select(FD_SETSIZE, NULL, &ws, &es, &tv);
            cc = errno;
            INC_NARTHREADS_CONTROLLED;
            errno = cc;
            if (sc >= 0 || cc != EINTR)
               break;
            left = deadline - sock_now_ms();
            if (left < 0)
               left = 0;
            } while (1);
         /*
          * A result of 0 is a timeout. select() leaves errno at 0, so set
          * ETIMEDOUT. A negative result keeps select()'s errno.
          */
         if (sc <= 0) {
            if (sc == 0)
               errno = ETIMEDOUT;
            sock_close(s);
            return 0;
            }

         /* Get the error code of the connect */
         cclen = sizeof(cc);
         if (getsockopt(s, SOL_SOCKET, SO_ERROR, &cc, &cclen) < 0) {
            sock_close(s);
            return 0;
         }

         if (cc != 0) {
            /* There was an error, so set errno and fail */
            errno = cc;
            sock_close(s);
            return 0;
         }

         /*
          * Writable with no error is taken to mean connected, but only
          * a peer proves it.  On Haiku a client that connected with a
          * timeout has now and then failed at its first write or its
          * TLS handshake, as if the connection were not yet made.  Wait
          * for the peer, within the same time limit.
          */
         {
         struct sockaddr_storage peer;
         unsigned int plen;
         long long end = sock_now_ms() + timeout;

         for (;;) {
            plen = sizeof(peer);
            if (getpeername(s, (struct sockaddr *)&peer, &plen) == 0 ||
                errno != ENOTCONN)
               break;
            cclen = sizeof(cc);
            if (getsockopt(s, SOL_SOCKET, SO_ERROR, &cc, &cclen) == 0 &&
                cc != 0) {
               errno = cc;
               sock_close(s);
               return 0;
               }
            if (sock_now_ms() >= end) {
               errno = ETIMEDOUT;
               sock_close(s);
               return 0;
               }
            DEC_NARTHREADS;
            usleep(1000);
            INC_NARTHREADS_CONTROLLED;
            }
         errno = 0;
         }

         return 1;
      }
#endif                                  /* UNIX */
#if NT
      /* Turn off non-blocking flag */
      int connect_err = WSAGetLastError();
      unsigned long imode = 0;
      if (ioctlsocket(s, FIONBIO, &imode) < 0) {
         errno = WSAGetLastError();
         sock_close(s);
         return 0;
      }
      errno = connect_err;

      if (rc < 0 && errno == WSAEWOULDBLOCK) {
         /* The connect is in progress, so select() must be used to wait. */
         fd_set ws, es;
         struct timeval tv;
         int sc, cc, cclen;

         tv.tv_sec = timeout / 1000;
         tv.tv_usec = 1000 * (timeout % 1000);
         FD_ZERO(&ws);
         FD_SET(s, &ws);
         FD_ZERO(&es);
         FD_SET(s, &es);
         WSASetLastError(0);
         DEC_NARTHREADS;
         sc = select(FD_SETSIZE, NULL, &ws, &es, &tv);
         cc = errno;
         INC_NARTHREADS_CONTROLLED;
         errno = cc;
         /* A result of 0 is a timeout. A negative result keeps the Winsock error. */
         if (sc <= 0) {
            errno = (sc == 0) ? ETIMEDOUT : WSAGetLastError();
            sock_close(s);
            return 0;
         }

         /* Get the error code of the connect */
         cclen = sizeof(cc);
         if (getsockopt(s, SOL_SOCKET, SO_ERROR, (char*)&cc, &cclen) < 0) {
            errno = WSAGetLastError();
            sock_close(s);
            return 0;
         }

         if (cc != 0) {
            /* There was an error, so set errno and fail */
            errno = cc;
            sock_close(s);
            return 0;
         }

         return 1;
      }
#endif                                  /* NT */
   }

   if (rc < 0) {
      sock_close(s);
      return 0;
   }

   return 1;
}

#if NT
/*
 * socket() reports failure through WSAGetLastError(), not errno.
 * Map the codes the tests and strerror() know; keep any other code
 * so a failure is not reported as "Success" (errno 0).
 */
static void sock_note_wsa(void)
{
   int wsa = WSAGetLastError();
   if (wsa == 0)
      return;
   switch (wsa) {
      case WSAEACCES: errno = EACCES; break;
      case WSAEPROTONOSUPPORT: errno = EPROTONOSUPPORT; break;
      case WSAEAFNOSUPPORT: errno = EAFNOSUPPORT; break;
      case WSAEINVAL: errno = EINVAL; break;
      case WSAENOBUFS: errno = ENOBUFS; break;
      default: errno = wsa; break;
      }
}
#endif                                  /* NT */

/*
 * An address with no host, ":port", names this host.  getaddrinfo() gives
 * the wildcard address for it, which a listener needs.  Not every system
 * lets a client connect to that (MS Windows and FreeBSD 15 do not), so make
 * it the loopback address.
 */
static void sock_loopback(struct addrinfo *res)
{
   for (; res; res = res->ai_next) {
      if (res->ai_family == AF_INET)
         ((struct sockaddr_in *)res->ai_addr)->sin_addr.s_addr =
            htonl(INADDR_LOOPBACK);
      else if (res->ai_family == AF_INET6)
         ((struct sockaddr_in6 *)res->ai_addr)->sin6_addr = in6addr_loopback;
      }
}

int sock_connect(char *fn, int sock_type, int timeout, int af_fam,
                 dptr attr, int nattr)
{
  int rc, s, len, ipproto = 0, stype, sproto;
   struct sockaddr *sa;
   char *p, fname[BUFSIZ];
   struct addrinfo *res, *res0, *saddrinfo;

#if UNIX
   struct sockaddr_un saddr_un;
   int pathbuf_len = sizeof(saddr_un.sun_path);
#endif                                  /* UNIX */

   errno = 0;
   SAFE_strncpy(fname, fn, sizeof(fname));

   /*
    * Raw sockets need the IP protocol number before socket().
    */
   if (sock_type == SOCK_T_RAW) {
      rc = sock_attr_proto(attr, nattr, &ipproto);
      if (rc < 0)
         return 0;
      if (rc == 0) {
         errno = 0;
         set_errortext_with_val(1310, "proto");
         return 0;
         }
      }

   /*
    * host:port for TCP/UDP.  Raw sockets usually have no port; take
    * host:port only when there is a single colon (IPv4/hostname), so a
    * bare IPv6 literal is not misparsed as host + port.
    */
   p = strrchr(fname, ':');
   if (sock_type == SOCK_T_RAW && p != NULL &&
       (strchr(fname, ':') != p || p[1] == '\0'))
      p = NULL;

   if (p != NULL || sock_type == SOCK_T_RAW) {
      char *mcsrc, srcbuf[INET6_ADDRSTRLEN];
      char *portstr = NULL;

      if (p != NULL) {
         *p = 0;
         portstr = p + 1;
         /*
          * source@group:port is an SSM receiver address; for send/connect
          * the destination is just the group, so keep only the group here.
          */
         if (!sock_split_group_source(fname, srcbuf, sizeof(srcbuf), &mcsrc)) {
            set_syserrortext(errno);
            return 0;
            }
         }
      res0 = uni_getaddrinfo(fname, portstr, sock_type, af_fam);
      /* Restore the argument just in case */
      if (p != NULL)
         *p = ':';

      if (!res0)
        return 0;

      if (p == fname && sock_type != SOCK_T_RAW)
         sock_loopback(res0);

      /*
       * TCP: try every address.  getaddrinfo() often lists ::1 ahead of
       * 127.0.0.1 for "localhost", and a server bound to 127.0.0.1 is
       * not reached if the first refused address is the only one tried.
       * timeout is one deadline for the whole attempt, not a fresh wait
       * per address. 0 still means block with no limit.
       */
      if (sock_type != SOCK_T_DGRAM && sock_type != SOCK_T_RAW) {
         long long t0 = 0;
         if (timeout > 0)
            t0 = sock_now_ms();
         for (res = res0; res; res = res->ai_next) {
            int slice = timeout;
            if (timeout > 0) {
               long long elapsed = sock_now_ms() - t0;
               if (elapsed < 0)
                  elapsed = 0;
               if (elapsed >= timeout) {
                  errno = ETIMEDOUT;
                  break;
                  }
               slice = (int)(timeout - elapsed);
               }
            s = socket(res->ai_family, res->ai_socktype, res->ai_protocol);
            if (s < 0)
               continue;
            if (!apply_sock_attrs(s, 1, attr, nattr, NULL, NULL, 0) ||
                !apply_sock_attrs(s, 0, attr, nattr, NULL, NULL, 0)) {
               sock_close(s);
               freeaddrinfo(res0);
               return 0;
               }
            if (sock_connect_sa(s, res->ai_addr, res->ai_addrlen, slice)) {
               freeaddrinfo(res0);
               return s;
               }
            }
         freeaddrinfo(res0);
         return 0;
         }

      s = -1;
      for (res = res0; res; res = res->ai_next) {
        if (sock_type == SOCK_T_RAW) {
           stype = SOCK_RAW;
           sproto = ipproto;
           }
        else {
           stype = res->ai_socktype;
           sproto = res->ai_protocol;
           }
        s = socket(res->ai_family, stype, sproto);
        if (s < 0) {
#if NT
          sock_note_wsa();
#endif                                  /* NT */
          continue;
        }
        if (sock_type == SOCK_T_RAW)
           sock_meta_set_proto(s, sproto);

        /*
        if (connect(s, res->ai_addr, res->ai_addrlen) < 0) {
          sock_close(s);
          s = -1;
          continue;
        }
        */

        break;  /* okay we got one */
      }

      if (s < 0) {
        // failed to create a socket to any of the resloved names
        freeaddrinfo(res0);
        return 0;
      }

      // This is the node we care about, free all other nodes before and after it
      saddrinfo = res;
      sa = saddrinfo->ai_addr;
      len = saddrinfo->ai_addrlen;
      if (saddrinfo == res0){
        if (saddrinfo->ai_next != NULL){
          freeaddrinfo(saddrinfo->ai_next);
          saddrinfo->ai_next = NULL;
          }
      }
      else {
        for (res = res0; res->ai_next != saddrinfo; res = res->ai_next);
        res->ai_next = NULL;
        freeaddrinfo(res0);

        res = saddrinfo->ai_next;
        if (res){
          saddrinfo->ai_next = NULL;
          freeaddrinfo(res);
        }
      }

      /*
       * Sending to the limited broadcast address is unambiguous intent;
       * default SO_BROADCAST to on so the first write doesn't fail with
       * EACCES.  An explicit broadcast=no attribute overrides it below.
       */
      if (sock_type == SOCK_T_DGRAM && sa->sa_family == AF_INET &&
          ((struct sockaddr_in *)sa)->sin_addr.s_addr == htonl(INADDR_BROADCAST)) {
         int on = 1;
         setsockopt(s, SOL_SOCKET, SO_BROADCAST, (char *)&on, sizeof(on));
      }

      /*
       * Apply any socket attributes.  Client sockets are never bound
       * explicitly, so both attribute passes run back to back here.
       */
      if (!apply_sock_attrs(s, 1, attr, nattr, NULL, NULL, 0) ||
          !apply_sock_attrs(s, 0, attr, nattr, NULL, NULL, 0)) {
         sock_close(s);
         freeaddrinfo(saddrinfo);
         return 0;
      }

      /*
       * Multicast UDP send without iface=: choose a local interface so
       * the first writes() is not ENETUNREACH (no multicast route).
       */
      if (sock_type == SOCK_T_DGRAM && sockaddr_is_multicast(sa))
         sock_ensure_mcast_if(s);
   }
   else {
      /* UNIX domain socket */
#if NT
      return 0;
#endif
#if UNIX
      if (sock_type != SOCK_T_STREAM ||
          (s = socket(PF_UNIX, SOCK_STREAM, 0)) < 0)
         return 0;
      saddr_un.sun_family = AF_UNIX;
      strncpy(saddr_un.sun_path, fname, pathbuf_len);
      /* NUL-terminate just in case.... */
      saddr_un.sun_path[pathbuf_len - 1] = 0;
      len = offsetof(struct sockaddr_un, sun_path) + strlen(saddr_un.sun_path);
      sa = (struct sockaddr*) &saddr_un;
#endif                                  /* UNIX */
   }

   /*
    * UDP and raw: no connect(); always sendto(2) using the saved
    * destination from open().  Storing saddrinfo also keeps the
    * getaddrinfo() result owned until sock_close().
    */
   if (sock_type == SOCK_T_DGRAM || sock_type == SOCK_T_RAW) {
      if (!sock_save_dest(s, saddrinfo)) {
         sock_close(s);
         freeaddrinfo(saddrinfo);
         return 0;
         }
      return s;
      }

   if (!sock_connect_sa(s, sa, len, timeout))
      return 0;
   return s;
}


int
ip_version(const char *src) {
    char buf[16];
    if (inet_pton(AF_INET, src, buf)) {
        return 4;
    } else if (inet_pton(AF_INET6, src, buf)) {
        return 6;
    }
    return -1;
}


/*
 * sock_new_listener() - make the socket that sock_listen() listens on:
 * bind it, apply the attributes and, for TCP, listen.  parallel means
 * that an earlier listener on the same address stays open beside it.
 * Returns the socket, or 0 with the reason in errno or &errortext.
 */
static int sock_new_listener(char *addr, int sock_type, int af_fam,
                             int parallel, dptr attr, int nattr)
{
     int s, rc, len, ipproto = 0, stype, sproto;
     struct addrinfo *res0, *res;
     struct sockaddr *sa;
     char *p, *mcsrc, fname[BUFSIZ], group[INET6_ADDRSTRLEN];
     char srcbuf[INET6_ADDRSTRLEN];
     int on, is_mc = 0, bind_err = 0, joins = sock_open_joins(attr, nattr);
     int only6 = 0;

     /*
      * If the first argument is just a name, it's a unix domain socket.
      * If there's a : then it's host:port except if the host part is
      * empty, it means on any interface.  host may be source@group for
      * an SSM join of that group.
      */

      SAFE_strncpy(fname,addr, sizeof(fname));
      mcsrc = NULL;

      /* the "6" flag, as opposed to a family that a join= picks below */
      only6 = (af_fam == AF_INET6);

      /* let a join attribute's group address pick the family */
      if (af_fam == AF_UNSPEC)
         af_fam = sock_attrs_af(attr, nattr);

      if (sock_type == SOCK_T_RAW) {
         rc = sock_attr_proto(attr, nattr, &ipproto);
         if (rc < 0)
            return 0;
         if (rc == 0) {
            errno = 0;
            set_errortext_with_val(1310, "proto");
            return 0;
            }
         }

      if ((p=strrchr(fname, ':')) != NULL) {
         *p = 0;
         if (!sock_split_group_source(fname, srcbuf, sizeof(srcbuf), &mcsrc)) {
            set_syserrortext(errno);
            return 0;
            }
         res0 = uni_getaddrinfo(fname, p+1, sock_type, af_fam);
         *p = ':';

         if (!res0)
            return 0;

         s = -1;
         for (res = res0; res; res = res->ai_next) {
           if (sock_type == SOCK_T_RAW) {
              stype = SOCK_RAW;
              sproto = ipproto;
              }
           else {
              stype = res->ai_socktype;
              sproto = res->ai_protocol;
              }
           s = socket(res->ai_family, stype, sproto);
           if (s < 0) {
#if NT
             sock_note_wsa();
#endif                                  /* NT */
             continue;
           }
           if (sock_type == SOCK_T_RAW)
              sock_meta_set_proto(s, sproto);

           is_mc = sockaddr_is_multicast(res->ai_addr);

           /*
            * Listeners default to reuseaddr=yes so a restarted server
            * can rebind through TIME_WAIT; an explicit reuseaddr=no
            * attribute overrides it below.  On UNIX, multicast receivers
            * (a group bind or a join= attribute) and parallel opens also
            * get reuseport (best effort), which BSD/macOS need on every
            * sharer of a port.  Other listeners do not, so a second
            * server on a busy port fails instead of quietly sharing it.
            * On Windows SO_REUSEADDR instead allows a second live bind,
            * so only multicast receivers and parallel opens get it there.
            */
           on = 1;
#if UNIX
           setsockopt(s, SOL_SOCKET, SO_REUSEADDR, (char *)&on, sizeof(on));
           if (is_mc || parallel || joins)
              setsockopt(s, SOL_SOCKET, SO_REUSEPORT, (char *)&on, sizeof(on));
#else                                   /* UNIX */
           /*
            * Windows: REUSEADDR on every UDP listener so a later
            * parallel/attr open can bind the same port.  Also for
            * multicast binds and any parallel create (TCP or UDP).
            */
           if (is_mc || parallel || sock_type == SOCK_T_DGRAM)
              setsockopt(s, SOL_SOCKET, SO_REUSEADDR, (char *)&on, sizeof(on));
#endif                                  /* UNIX */

#host #ifdef IPV6_V6ONLY
           /*
            * A listener opened with "6" takes IPv6 only.  Linux and
            * macOS would otherwise have its wildcard address take IPv4
            * as well, and Linux then refuses to bind it beside an IPv4
            * listener on the same port.  The test is the C
            * compiler's: rtt does not see the system's headers.
            */
           if (only6 && res->ai_family == AF_INET6)
              setsockopt(s, IPPROTO_IPV6, IPV6_V6ONLY, (char *)&on, sizeof(on));
#host #endif

           /* reuse flags et al. only take effect before bind() */
           if (!apply_sock_attrs(s, 1, attr, nattr, NULL, NULL, 0)) {
             sock_close(s);
             freeaddrinfo(res0);
             return 0;
           }

           /*
            * Windows rejects bind() to a multicast group address
            * (WSAEADDRNOTAVAIL / "not valid in its context").  Bind the
            * wildcard instead; the group is still joined below via the
            * implicit autojoin (or an explicit join=/source= attribute).
            * UNIX stacks accept a group bind and use it as a filter.
            */
           if (is_mc) {
#if NT
              if (res->ai_family == AF_INET) {
                 struct sockaddr_in any4;
                 memcpy(&any4, res->ai_addr, sizeof(any4));
                 any4.sin_addr.s_addr = htonl(INADDR_ANY);
                 if (bind(s, (struct sockaddr *)&any4, sizeof(any4)) < 0) {
                    sock_close(s);
                    s = -1;
                    continue;
                    }
                 }
              else if (res->ai_family == AF_INET6) {
                 struct sockaddr_in6 any6;
                 memcpy(&any6, res->ai_addr, sizeof(any6));
                 any6.sin6_addr = in6addr_any;
                 if (bind(s, (struct sockaddr *)&any6, sizeof(any6)) < 0) {
                    sock_close(s);
                    s = -1;
                    continue;
                    }
                 }
              else {
                 sock_close(s);
                 s = -1;
                 continue;
                 }
#else                                   /* NT */
              if (bind(s, res->ai_addr, res->ai_addrlen) < 0) {
                 bind_err = errno;
                 sock_close(s);
                 s = -1;
                 continue;
                 }
#endif                                  /* NT */
              /* remember the group address for the implicit join below */
              if (res->ai_family == AF_INET6)
                 inet_ntop(AF_INET6,
                           &((struct sockaddr_in6 *)res->ai_addr)->sin6_addr,
                           group, sizeof(group));
              else
                 inet_ntop(AF_INET,
                           &((struct sockaddr_in *)res->ai_addr)->sin_addr,
                           group, sizeof(group));
              }
           else if (bind(s, res->ai_addr, res->ai_addrlen) < 0) {
             bind_err = errno;
             sock_close(s);
             s = -1;
             continue;
           }

           break;  /* okay we got one */
         }

         if (res0)
           freeaddrinfo(res0);
         if (s < 0) {
#if NT
           /*
            * Winsock failures often leave errno 0; map WSAGetLastError
            * so open() does not report the leftover strerror(0) "Success".
            */
           if (errno == 0) {
              int wsa = WSAGetLastError();
              if (wsa != 0)
                 errno = wsa;
              }
#endif                                  /* NT */
           /*
            * A busy port is the news, not a later address family the
            * host lacks (socket() failing for IPv6, say).
            */
           if (bind_err != 0)
              errno = bind_err;
           if (errno != 0)
              set_syserrortext(errno);
           return 0;  /* failed to bind to any address */
         }

         /*
          * Multicast joins and other post-bind socket attributes.  A
          * socket bound to a multicast group joins it implicitly (ASM,
          * or SSM when the address was source@group / source=).
          */
         if (!apply_sock_attrs(s, 0, attr, nattr,
                               is_mc ? group : NULL, is_mc ? mcsrc : NULL, 0)) {
           sock_close(s);
           return 0;
         }

      }
      else {
         /* unix domain socket */
#if NT
         return 0;
#endif
#if UNIX
         struct sockaddr_un saddr_un;
         int pathbuf_len;

         if (sock_type != SOCK_T_STREAM ||
             (s = socket(PF_UNIX, SOCK_STREAM, 0)) < 0)
            return 0;

         pathbuf_len = sizeof(saddr_un.sun_path);
         saddr_un.sun_family = AF_UNIX;
         strncpy(saddr_un.sun_path, addr, pathbuf_len);
         saddr_un.sun_path[pathbuf_len - 1] = 0;
         len = offsetof(struct sockaddr_un, sun_path) +
            strlen(saddr_un.sun_path);
         (void) unlink(saddr_un.sun_path);
         sa = (struct sockaddr*) &saddr_un;
#endif                                  /* UNIX */
         if (bind(s, sa, len) < 0) {
           sock_close(s);
           return 0;
         }
      }

     if (sock_type == SOCK_T_STREAM && listen(s, SOMAXCONN) < 0) {
#if NT
        if (errno == 0) {
           int wsa = WSAGetLastError();
           if (wsa != 0)
              errno = wsa;
           }
#endif                                  /* NT */
        sock_close(s);
        return 0;
        }
     return s;
}

/*
 * Although this function is named "listen", it opens all incoming sockets,
 * including UDP sockets and non-blocking "listener" sockets on which a
 * later select() may turn up an accept.
 */
int sock_listen(char *addr, int sock_type, int keep_listener, int af_fam,
                dptr attr, int nattr)
{
   int fd, s;
   unsigned int fromlen;
   struct sockaddr_storage from;
   int created = 0, uncached = 0, parallel = 0, retried = 0;
   int accept_attrs = 0;
   int has_attrs = sock_open_has_attrs(attr, nattr);
   int is_dgram_or_raw = (sock_type == SOCK_T_DGRAM ||
                          sock_type == SOCK_T_RAW);
   char name[BUFSIZ], key[BUFSIZ + 32];

   /* a collection while this thread waits below may move addr's string */
   SAFE_strncpy(name, addr, sizeof(name));

   /*
    * The listener cache is keyed by the address, the socket type and the
    * family asked for: a UDP open of a port must not get the TCP listener
    * on it, nor an IPv6 open the IPv4 one.
    */
   snprintf(key, sizeof(key), "%s|%d|%d", name, sock_type, af_fam);

again:
   created = 0;
   uncached = 0;

   /*
    * Cache hit with no socket attributes: pure File alias of the
    * shared listener (owner refcount).  Cache hit with attributes:
    * release the pin and create an independent socket so join/leave/
    * ttl/iface/etc. cannot retune earlier aliases (reuseaddr lets the
    * second bind succeed).  sock_get pins until claim/release below.
    * After a failed claim (entry closing under us), retried!=0 forces
    * a fresh create rather than failing open().
    */
   /*
    * A TCP accept ("na") on a cached listener accepts on it and applies
    * the attributes to the new connection instead: a second listening
    * socket would only take a share of the connections, or fail to bind
    * beside a listener without reuseport.
    */
   s = sock_get(key);
   accept_attrs = (s >= 0 && has_attrs && !retried &&
                   !is_dgram_or_raw && !keep_listener);
   if (s >= 0 && (has_attrs || retried) && !accept_attrs) {
      sock_release(s);
      parallel = 1;
      s = -1;
      }

   if (s < 0) {
      /*
       * Of several threads that open one address at once, one makes the
       * listener and the others wait for it and share it.
       */
      if (!parallel) {
         MUTEX_LOCKID_CONTROLLED(MTX_SOCK_OPEN);
         if ((s = sock_get(key)) >= 0) {
            MUTEX_UNLOCKID(MTX_SOCK_OPEN);
            sock_release(s);
            goto again;
            }
         }
      s = sock_new_listener(name, sock_type, af_fam, parallel, attr, nattr);
      if (s <= 0) {
         if (!parallel)
            MUTEX_UNLOCKID(MTX_SOCK_OPEN);
         return 0;
         }
      created = 1;
      }

   if (created) {
      int put;
      /*
       * Cached only now that it listens.  A retry can still find that
       * another thread registered the address first.  For a plain open
       * (no attrs), drop our socket and use the cached listener.  When
       * this open requested socket attributes (parallel), keep our
       * configured socket uncached so those attrs stay independent of
       * the cached aliases.
       * Cache full (-1): keep this listener uncached rather than
       * closing a valid socket.
       */
      put = sock_put(key, s);
      if (!parallel)
         MUTEX_UNLOCKID(MTX_SOCK_OPEN);
      if (put == 0) {
         if (parallel || has_attrs)
            uncached = 1;
         else {
            sock_close(s);
            if ((s = sock_get(key)) < 0) {
               if (retried)
                  return 0;
               retried = 1;
               parallel = 1;
               goto again;
               }
            }
         }
      else if (put < 0)
         uncached = 1;
      }

   if (is_dgram_or_raw || keep_listener) {
     if (!uncached) {
        /*
         * Convert the sock_get/sock_put pin into File ownership under
         * the cache lock.  If claim fails the entry is closing or gone:
         * drop the pin (may finish the close) and retry once with a
         * replacement listener instead of failing a valid open().
         */
        if (!sock_claim(s)) {
           sock_release(s);
           if (retried)
              return 0;
           retried = 1;
           parallel = 1;
           goto again;
           }
        }
     else if (!sock_track(s)) {
        /*
         * Cannot track for select()/accept pin protection.  Do not
         * return a gen-0 listener that accept() would use unpinned.
         */
        sock_close(s);
        return 0;
        }
     return s;
     }

   if (accept_attrs) {
      /*
       * Check the attributes on a scratch socket of the listener's
       * family first, so a bad attribute fails open() without taking
       * (and then dropping) a waiting client.
       */
      struct sockaddr_storage lname;
      unsigned int lnamelen = sizeof(lname);
      int probe, ok;
      if (getsockname(s, (struct sockaddr *)&lname, &lnamelen) < 0 ||
          (probe = socket(((struct sockaddr *)&lname)->sa_family,
                          SOCK_STREAM, 0)) < 0)
         probe = -1;
      if (probe >= 0) {
         ok = apply_sock_attrs(probe, 1, attr, nattr, NULL, NULL, 0) &&
              apply_sock_attrs(probe, 0, attr, nattr, NULL, NULL, 0);
         sock_release_fd_meta(probe);
#if NT
         closesocket(probe);
#else                                   /* NT */
         close(probe);
#endif                                  /* NT */
         if (!ok) {
            if (uncached)
               sock_close(s);
            else
               sock_release(s);
            return 0;
            }
         }
      }

   fromlen = sizeof(from);
   DEC_NARTHREADS;
   if ((fd = accept(s, (struct sockaddr*) &from, &fromlen)) < 0) fd = 0;
   INC_NARTHREADS_CONTROLLED;
#if NT
   if (fd == 0 && errno == 0) {
      int wsa = WSAGetLastError();
      if (wsa != 0)
         errno = wsa;
      }
#endif                                  /* NT */

   if (uncached)
      sock_close(s);                    /* not retained in the cache */
   else
      sock_release(s);

   if (fd > 0 && accept_attrs &&
       (!apply_sock_attrs(fd, 1, attr, nattr, NULL, NULL, 0) ||
        !apply_sock_attrs(fd, 0, attr, nattr, NULL, NULL, 0))) {
      sock_close(fd);
      return 0;
      }
   return fd;
}

/*
 * sock_name() - return (in a buffer) info on the machine we are connected to.
 * Used for image() of connected sockets.
 */
int sock_name(int s, char* addr, char* addrbuf, int bufsize)
{
   int len;
   struct sockaddr_storage conn;
   struct sockaddr* sa = (struct sockaddr*) &conn;
   unsigned int addrlen = sizeof(conn);
   char buf[INET6_ADDRSTRLEN]; // enough for ipv4/ipv6

   /*
    * We used to check sock_get(addr) to decide if this socket was someone
    * that we know anything about... but that didn't work for clients,
    * because they never called the listen() code that would introduce
    * them into the array of sockets that sock_get() uses.  So now we
    * don't check that, we assume socket s is a valid socket we opened.
    */

   /* Otherwise we can construct a name for it and put in the string */
   if (getpeername(s, sa, &addrlen) < 0)
     return 0;

   // FIXME, this check is wrong (not needed?) if we want to support v4/6
   //if (addrlen != sizeof(conn))
   //   return 0;

   if ((print_sockaddr(sa, buf, INET6_ADDRSTRLEN)) == NULL) {
     set_syserrortext(errno);
     return 0;
   }

   len = snprintf(addrbuf, bufsize, "%s:%s:%d", addr, buf, get_sa_port(sa));
   if (len>=bufsize) {
      /*
       * Truncation occurred in snprintf, and this is catastrophic, LOL.
       * But let's not be crazy about it. Output string is really only bufsize.
       * Caller can avoid this by passing a (reasonable) C string in addr.
       */
      len = bufsize-1;
      addrbuf[len] = '\0';
      }
   return len;
}

/*
 * Used for gethost(n) of connected sockets.  Similar to sock_name,
 * except it is returning MY IP # used in this socket.
 */
int sock_me(int s, char* addrbuf, int bufsize)
{
   int len;
   struct sockaddr_storage conn;
   struct sockaddr* sa = (struct sockaddr*) &conn;
   unsigned int addrlen = sizeof(conn);
   char buf[INET6_ADDRSTRLEN]; // enough for ipv4/ipv6

   if (getsockname(s, sa, &addrlen) < 0)
       return 0;

   if ((print_sockaddr(sa, buf, INET6_ADDRSTRLEN)) == NULL) {
     set_syserrortext(errno);
     return 0;
   }

   len = snprintf(addrbuf, bufsize, "%s:%d", buf, get_sa_port(sa));
   if (len>=bufsize) {
      len = bufsize-1;
      addrbuf[len] = '\0';
      }
   return len;
}


/* Used by function send(): in other words, create a socket, send, close it */
int sock_send(char *adr, char *msg, int msglen, int af_fam)
{
   char *host, *p, hostname[MAXHOSTNAMELEN], addr[BUFSIZ], v6[NI_MAXHOST];
   int s, rc;
   struct addrinfo *res0, *res;

   errno = 0;
   SAFE_strncpy(addr, adr, sizeof(addr));

   /*
    * The port follows the last colon: an IPv6 address has colons of its
    * own ("::1:7000", or "[::1]:7000"), as in the addr that receive()
    * gives for a datagram from an IPv6 peer.
    */
   if (!(p = strrchr(addr, ':')))
      return 0;

   host = addr;
   *p = 0;

   if (*host == 0) {
      strncpy(hostname, "localhost", sizeof(hostname));
      host = hostname;
   }

   /* The default family (IPv4) cannot send to an IPv6 address. */
   if (af_fam == AF_INET &&
       ip_version(sock_unbracket(host, v6, sizeof(v6))) == 6)
      af_fam = AF_INET6;

   res0 = uni_getaddrinfo(host, p+1, SOCK_T_DGRAM, af_fam);
   *p = ':';

   if (!res0)
     return (errno == ENXIO) ? 0 : -1;  /* -1: &errortext already set */

   s = -1;
   for (res = res0; res; res = res->ai_next) {
     s = socket(res->ai_family, res->ai_socktype,
                res->ai_protocol);
     if (s >= 0)
       break;  /* okay we got one */
   }

   if (s >= 0) {
     rc = sendto(s, msg, msglen, 0, res->ai_addr, res->ai_addrlen);
     if (rc < 0)
        rc = errno;
     else
        rc = 0;
     sock_close(s);
     freeaddrinfo(res0);
     errno = rc;
     return (rc == 0);
   }
   else {
      rc = errno;
      freeaddrinfo(res0);
      errno = rc;
   }

   return 0;
}

#if !NT
/*
 * Fill daddr, dport and ttl from the ancillary data of a datagram.  The
 * kernel supplies it only when the pktinfo socket attribute is on
 * (IP_PKTINFO / IPV6_RECVPKTINFO and the TTL / hop-limit options), so an
 * ordinary receive finds no control messages and pays nothing for this.
 * Fields already set (the IP header of a raw IPv4 packet) are kept.
 * Allocates, so rp must point at a tended pointer.
 */
static void sock_recv_ancdata(int s, int s_type, struct msghdr *mh,
                              struct b_record **rp)
{
   struct cmsghdr *cm;
   char ip[INET6_ADDRSTRLEN];
   int have_dst = 0, ttl;
   size_t dlen;
   unsigned char uc;

   for (cm = CMSG_FIRSTHDR(mh); cm != NULL; cm = CMSG_NXTHDR(mh, cm)) {
      dlen = cm->cmsg_len - CMSG_LEN(0);
      if (cm->cmsg_level == IPPROTO_IP) {
         if (cm->cmsg_type == IP_PKTINFO && dlen >= sizeof(struct in_pktinfo)) {
            struct in_pktinfo pi;
            memcpy(&pi, CMSG_DATA(cm), sizeof(pi));
            if (is:null((*rp)->fields[PMSG_DADDR]) &&
                inet_ntop(AF_INET, &pi.ipi_addr, ip, sizeof(ip)) != NULL) {
               String((*rp)->fields[PMSG_DADDR], ip);
               have_dst = 1;
               }
            }
         else if (IP_RECVDSTADDR >= 0 &&
                  cm->cmsg_type == IP_RECVDSTADDR &&
                  dlen >= sizeof(struct in_addr)) {
            struct in_addr dst;
            memcpy(&dst, CMSG_DATA(cm), sizeof(dst));
            if (is:null((*rp)->fields[PMSG_DADDR]) &&
                inet_ntop(AF_INET, &dst, ip, sizeof(ip)) != NULL) {
               String((*rp)->fields[PMSG_DADDR], ip);
               have_dst = 1;
               }
            }
         else if (cm->cmsg_type == SOCK_TTL_CMSG &&
                  is:null((*rp)->fields[PMSG_TTL])) {
            /* an int on Linux, a single byte on the BSDs */
            if (dlen >= sizeof(int)) {
               memcpy(&ttl, CMSG_DATA(cm), sizeof(ttl));
               MakeInt(ttl, &(*rp)->fields[PMSG_TTL]);
               }
            else if (dlen == 1) {
               uc = *CMSG_DATA(cm);
               MakeInt(uc, &(*rp)->fields[PMSG_TTL]);
               }
            }
         }
      else if (cm->cmsg_level == IPPROTO_IPV6) {
         if (cm->cmsg_type == IPV6_PKTINFO &&
             dlen >= sizeof(struct in6_pktinfo)) {
            struct in6_pktinfo pi6;
            memcpy(&pi6, CMSG_DATA(cm), sizeof(pi6));
            if (is:null((*rp)->fields[PMSG_DADDR]) &&
                inet_ntop(AF_INET6, &pi6.ipi6_addr, ip, sizeof(ip)) != NULL) {
               String((*rp)->fields[PMSG_DADDR], ip);
               have_dst = 1;
               }
            }
         else if (cm->cmsg_type == IPV6_HOPLIMIT && dlen >= sizeof(int) &&
                  is:null((*rp)->fields[PMSG_TTL])) {
            memcpy(&ttl, CMSG_DATA(cm), sizeof(ttl));
            MakeInt(ttl, &(*rp)->fields[PMSG_TTL]);
            }
         }
      }

   /*
    * The destination port is the port this socket is bound to; the
    * control messages do not carry it.  Only asked for when the kernel
    * gave us a destination, so the extra getsockname() is paid only by
    * sockets that turned pktinfo on.
    */
   if (have_dst && s_type == SOCK_DGRAM) {
      struct sockaddr_storage local;
      unsigned int llen = sizeof(local);
      if (getsockname(s, (struct sockaddr *)&local, &llen) == 0)
         MakeInt(get_sa_port((struct sockaddr *)&local),
                 &(*rp)->fields[PMSG_DPORT]);
      }
}
#endif                                  /* NT */

/*
 * Used by function receive() to receive a UDP or raw datagram into a
 * record.  This allocates from the heaps, so rp must point at a tended
 * pointer, and receive() must already have set every field of the record
 * to &null.  For IPPROTO_ICMP raw sockets the message typically includes
 * the IP header followed by the ICMP payload.
 *
 * MSG_PEEK into a 2K stack buffer (typical MTU-sized datagrams), then
 * consume with recvmsg.  If the peek fills the buffer, receive into a
 * 64K heap buffer so the datagram is not truncated or lost.
 *
 * Fields filled: msg, addr, saddr, sport and type always.  daddr, ttl and
 * proto come from the IP header of a raw IPv4 packet.  For UDP, and for
 * raw IPv6, daddr, dport and ttl are filled only on a socket opened (or
 * Attrib'ed) with pktinfo=yes.
 *
 * nb is nonzero to read without blocking.  On Unix that is MSG_DONTWAIT,
 * so the socket's own mode is left alone.  Windows has no such flag;
 * FIONBIO is set for the two reads and then cleared.  Unicon sockets are
 * created blocking, and this restores that.
 */
#if NT
static void sock_recv_blocking(int s)
{
   unsigned long off = 0;
   ioctlsocket((SOCKET)s, FIONBIO, &off);
}
#endif                                  /* NT */

#ifdef Concurrent
/*
 * A timed receive holds the file's own mutex across the reads.  On
 * Windows that also covers the FIONBIO change.  An unlimited receive
 * does not hold it, so close() can shut the socket.  The macros do
 * nothing until a thread has been created.
 */
static void sock_recv_pause(void)
{
#if NT
   Sleep(1);
#else                                   /* NT */
   struct timespec pause;
   pause.tv_sec = 0;
   pause.tv_nsec = 1000000L;
   nanosleep(&pause, NULL);
#endif                                  /* NT */
}

static int sock_recv_enter(word mtx, int nb)
{
   int busy;

   if (!nb)
      return 1;
   MUTEX_TRYLOCKID(mtx, busy);
   if (busy != 0) {
      sock_recv_pause();
      errno = EWOULDBLOCK;
      return 0;
      }
   return 1;
}

static void sock_recv_leave(word mtx, int nb)
{
   if (nb)
      MUTEX_UNLOCKID(mtx);
}
#endif                                  /* Concurrent */

int sock_recv(int s, struct b_record **rp, int nb, word mtx)
{
   int s_type, msglen, bufsize;
   char small[SOCK_RECV_SMALL];
   char *buf, *heap = NULL;
   char addrstr[NI_MAXHOST + NI_MAXSERV + 8];

   struct sockaddr_storage conn;
   struct sockaddr* sa = (struct sockaddr*) &conn;
   unsigned int len, addrlen = sizeof(conn);
   int gni;
   char host[NI_MAXHOST], serv[NI_MAXSERV], addrbuf[INET6_ADDRSTRLEN];
   int rflags = 0;
#if !NT
   struct msghdr mh;
   struct iovec iov;
   union {                              /* aligned for struct cmsghdr */
      struct cmsghdr align;
      char buf[256];
      } cu;
#else                                   /* NT */
   int nb_set = 0;
#endif                                  /* NT */

   len = sizeof(s_type);

#if NT
   if (!StartupWinSocket()) return 0;
#endif                                  /* NT */

   if (getsockopt(s, SOL_SOCKET, SO_TYPE, (char *)&s_type, &len) < 0)
      return 0;
   if (s_type != SOCK_DGRAM && s_type != SOCK_RAW)
      return -1;

   /*
    * Two receives on one file share that file's mutex.  A timed
    * receive holds it across the reads (and, on Windows, the FIONBIO
    * change).  An unlimited receive does not, so close() can shut the
    * socket.  The macros do nothing until a thread has been created.
    */
#ifdef Concurrent
   if (!sock_recv_enter(mtx, nb))
      return 0;
#else                                   /* Concurrent */
   (void)mtx;
#endif                                  /* Concurrent */
#if NT
   if (nb) {
      unsigned long on = 1;
      if (ioctlsocket((SOCKET)s, FIONBIO, &on) != 0) {
         errno = sock_wsa_errno();
#ifdef Concurrent
         sock_recv_leave(mtx, nb);
#endif                                  /* Concurrent */
         return 0;
         }
      nb_set = 1;
      }
#else                                   /* NT */
   if (nb)
      rflags = MSG_DONTWAIT;
#endif                                  /* NT */

peek_again:
   msglen = recvfrom(s, small, SOCK_RECV_SMALL, MSG_PEEK | rflags,
                     sa, &addrlen);
   if (msglen < 0) {
#if !NT
      if (!nb && errno == EINTR) {      /* a signal came first */
         addrlen = sizeof(conn);
         goto peek_again;
         }
#endif                                  /* !NT */
#if NT
      errno = sock_wsa_errno();
      /*
       * An unlimited read holds no lock.  A timed receive on this
       * socket may have made it nonblocking for a moment.
       */
      if (!nb && (errno == EWOULDBLOCK || errno == EAGAIN)) {
         Sleep(1);
         goto peek_again;
         }
      if (nb_set)
         sock_recv_blocking(s);
#endif                                  /* NT */
#ifdef Concurrent
      sock_recv_leave(mtx, nb);
#endif                                  /* Concurrent */
      return 0;
      }

   if (msglen >= SOCK_RECV_SMALL) {
      bufsize = SOCK_RECV_LARGE;
      heap = malloc(bufsize);
      if (heap == NULL) {
#if NT
         if (nb_set)
            sock_recv_blocking(s);
#endif                                  /* NT */
#ifdef Concurrent
         sock_recv_leave(mtx, nb);
#endif                                  /* Concurrent */
         return 0;
         }
      buf = heap;
      }
   else {
      bufsize = SOCK_RECV_SMALL;
      buf = small;
      }

#if !NT
   /*
    * recvmsg() so that ancillary data (destination address, TTL) is
    * available when the pktinfo attribute asked the kernel for it.
    */
   memset(&mh, 0, sizeof(mh));
   iov.iov_base = buf;
   iov.iov_len = bufsize;
   mh.msg_name = sa;
   mh.msg_namelen = sizeof(conn);
   mh.msg_iov = &iov;
   mh.msg_iovlen = 1;
   mh.msg_control = cu.buf;
   mh.msg_controllen = sizeof(cu.buf);
   if ((msglen = recvmsg(s, &mh, rflags)) < 0) {
      free(heap);
#ifdef Concurrent
      sock_recv_leave(mtx, nb);
#endif                                  /* Concurrent */
      return 0;
      }
   addrlen = mh.msg_namelen;
#ifdef Concurrent
   sock_recv_leave(mtx, nb);
#endif                                  /* Concurrent */
#else                                   /* NT */
   addrlen = sizeof(conn);
   if ((msglen = recvfrom(s, buf, bufsize, rflags, sa, &addrlen)) < 0) {
      errno = sock_wsa_errno();
      if (!nb && (errno == EWOULDBLOCK || errno == EAGAIN)) {
         /*
          * Drop the large buffer before retrying.  The next datagram
          * may fit in small[], and a later free(heap) must not see
          * this pointer.
          */
         free(heap);
         heap = NULL;
         addrlen = sizeof(conn);
         Sleep(1);
         goto peek_again;
         }
      free(heap);
      if (nb_set)
         sock_recv_blocking(s);
#ifdef Concurrent
      sock_recv_leave(mtx, nb);
#endif                                  /* Concurrent */
      return 0;
      }
   if (nb_set)
      sock_recv_blocking(s);
#ifdef Concurrent
   sock_recv_leave(mtx, nb);
#endif                                  /* Concurrent */
#endif                                  /* NT */

   /*
    * Exact fill of the small buffer is ambiguous (may be truncated).
    * Exact fill of the large buffer is a valid max-size IPv4 datagram
    * (65535), so do not reject it as EMSGSIZE.
    */
   if (heap == NULL && msglen >= bufsize) {
#if NT
      errno = WSAEMSGSIZE;
#else                                   /* NT */
      errno = EMSGSIZE;
#endif                                  /* NT */
      set_syserrortext(errno);
      return 0;
      }

   {
      char *p = alcstr(buf, msglen);
      StrLoc((*rp)->fields[PMSG_MSG]) = p;
      SetStrLen((*rp)->fields[PMSG_MSG], msglen);
   }
   StrLoc((*rp)->fields[PMSG_TYPE]) = "data";
   SetStrLen((*rp)->fields[PMSG_TYPE], 4);

   if (s_type == SOCK_RAW && msglen >= 20 && ((buf[0] >> 4) & 0xf) == 4) {
      char ip[INET_ADDRSTRLEN];
      struct in_addr in;
      MakeInt((unsigned char)buf[8], &(*rp)->fields[PMSG_TTL]);
      MakeInt((unsigned char)buf[9], &(*rp)->fields[PMSG_PROTO]);
      memcpy(&in, buf + 12, 4);
      if (inet_ntop(AF_INET, &in, ip, sizeof(ip)) != NULL)
         String((*rp)->fields[PMSG_SADDR], ip);
      memcpy(&in, buf + 16, 4);
      if (inet_ntop(AF_INET, &in, ip, sizeof(ip)) != NULL)
         String((*rp)->fields[PMSG_DADDR], ip);
      }
   else if (print_sockaddr(sa, addrbuf, INET6_ADDRSTRLEN) != NULL)
      String((*rp)->fields[PMSG_SADDR], addrbuf);
   if (s_type == SOCK_DGRAM)
      MakeInt(get_sa_port(sa), &(*rp)->fields[PMSG_SPORT]);
   free(heap);

#if !NT
   if (mh.msg_controllen > 0)
      sock_recv_ancdata(s, s_type, &mh, rp);
#endif                                  /* NT */

   /*
    * NI_NUMERICHOST: addr is "ip:port".  Without it getnameinfo() may
    * resolve the sender to a host name (a reverse DNS lookup per
    * datagram, which can block) and addr would not be an address.
    */
   gni = getnameinfo(sa, addrlen, host, NI_MAXHOST, serv, NI_MAXSERV,
                     NI_NUMERICSERV | NI_NUMERICHOST);
   if (gni == 0)
      snprintf(addrstr, sizeof(addrstr), "%s:%s", host, serv);
   else {
     if ((print_sockaddr(sa, addrbuf, INET6_ADDRSTRLEN)) == NULL) {
       set_syserrortext(errno);
       return 0;
     }
     snprintf(addrstr, sizeof(addrstr), "%s:%d", addrbuf, get_sa_port(sa));
   }

   String((*rp)->fields[PMSG_ADDR], addrstr);

   return 1;
}

/*
 * A write to a peer that does not read can wait forever.  A collection
 *  waits for every thread that is counted in, so such a write runs counted
 *  out, and from a copy of the bytes, which a collection may move.
 *
 * write_copy() - copy n bytes at s to buf, which has WriteCopySize bytes,
 *  or to memory of their own.  Returns NULL when no other thread can ask
 *  for a collection, or without memory: then s is written counted in.
 */
char *write_copy(char *buf, char *s, word n)
{
#ifdef Concurrent
   char *p = buf;

   if (!is_concurrent)
      return NULL;
   if (n > WriteCopySize && (p = malloc((msize)n)) == NULL)
      return NULL;
   memcpy(p, s, n);
   return p;
#else                                   /* Concurrent */
   return NULL;
#endif                                  /* Concurrent */
}

/*
 * write_hold() - write_copy(), and count the thread out if there is a copy.
 */
char *write_hold(char *buf, char *s, word n)
{
   char *p = write_copy(buf, s, n);

   if (p != NULL)
      DEC_NARTHREADS;
   return p;
}

/*
 * write_release() - end what write_hold() began, if it gave a copy p.
 *  The error of the write is kept.
 */
void write_release(char *buf, char *p)
{
   int err = errno;
#if NT
   int wsa = WSAGetLastError();
#endif                                  /* NT */

   if (p == NULL)
      return;
   INC_NARTHREADS_CONTROLLED;
   if (p != buf)
      free(p);
#if NT
   WSASetLastError(wsa);
#endif                                  /* NT */
   errno = err;
}

#if HAVE_LIBSSL
/*
 * ssl_write() - ossl_write() of a string in the heap.  OpenSSL takes an
 *  int for the size, so a longer string goes in pieces.
 */
int ssl_write(SSL *ssl, char *s, word n)
{
   char buf[WriteCopySize], *p;
   int rc;

   if ((p = write_hold(buf, s, n)) != NULL)
      s = p;
   do {
      rc = ossl_write(ssl, s, n > MaxSend ? MaxSend : (int)n);
      if (rc > 0) {
         s += rc;
         n -= rc;
         }
      } while (rc > 0 && n > 0);
   write_release(buf, p);
   return rc;
}
#endif                                  /* HAVE_LIBSSL */

/*
 * pipe_write() - longwrite() of a string in the heap to the command
 *  of a pipe.
 */
int pipe_write(FILE *fp, char *s, word n)
{
   char buf[WriteCopySize], *p;
   int rc;

   if (n == 0)
      return 0;
   p = write_hold(buf, s, n);
   rc = longwrite(p ? p : s, n, fp) < 0 ? -1 : 0;
   write_release(buf, p);
   return rc;
}

/*
 * file_flush() - fflush(), which waits for the command of a pipe.
 */
int file_flush(FILE *fp, word status)
{
   int rc, err;

   if (!(status & Fs_Pipe))
      return fflush(fp);
   DEC_NARTHREADS;
   rc = fflush(fp);
   err = errno;
   INC_NARTHREADS_CONTROLLED;
   errno = err;
   return rc;
}

/*
 * fd_write() - write() of a string in the heap.
 */
word fd_write(int fd, char *s, word n)
{
   char buf[WriteCopySize], *p;
   word rc;

   p = write_hold(buf, s, n);
   do {
      rc = write(fd, p ? p : s, n);
      } while (rc < 0 && errno == EINTR);       /* a signal came first */
   write_release(buf, p);
   return rc;
}

/*
 * sock_write() - send n bytes, in pieces of at most MaxSend: Windows takes
 *  an int for the size, and macOS refuses more than INT_MAX bytes.
 */
word sock_write(int f, char *msg, word n)
{
   word rv;
   int s_type;
   char buf[WriteCopySize], *p = NULL;
   unsigned int len;
   SOCKET fd = ((SOCKET)f); /* used to wrap f inside an fdup, but no more */

   len = sizeof(s_type);
   if (getsockopt(fd, SOL_SOCKET, SO_TYPE, (char *)&s_type, &len) < 0)
      return 0;

   if (s_type == SOCK_DGRAM || s_type == SOCK_RAW) {
      /*
       * A bound UDP server ("nua") has no destination of its own: it
       * replies with send() to the addr that receive() gave.
       */
      struct sockaddr_storage dest;
      int destlen = sock_saved_dest(f, &dest);

      if (destlen == 0) {
         errno = EDESTADDRREQ;
         return -1;
         }
      if (n > MaxSend) {
#if NT
         WSASetLastError(WSAEMSGSIZE);
#endif                                  /* NT */
         errno = EMSGSIZE;
         return -1;
         }
#if defined(Concurrent) && !NT
#host #ifndef __APPLE__                 /* see below */
      if (is_concurrent) {
         /* only a full socket needs the copy */
         do {
            rv = sendto(fd, msg, (int)n, MSG_DONTWAIT,
                        (struct sockaddr *)&dest, destlen);
            } while (rv < 0 && errno == EINTR);
         if (rv >= 0 || (errno != EAGAIN && errno != EWOULDBLOCK))
            return rv;
         }
#host #endif
#endif                                  /* Concurrent && !NT */
      if ((p = write_hold(buf, msg, n)) != NULL)
         msg = p;
      do {
         rv = sendto(fd, msg, (int)n, 0, (struct sockaddr *)&dest, destlen);
#if NT
         } while (0);
#else                                   /* NT */
         } while (rv < 0 && errno == EINTR);
#endif                                  /* NT */
      write_release(buf, p);
   }
   else {
      /*
       * A signal that interrupts a blocking send() makes it return what
       * it sent so far, or -1 with EINTR if it sent nothing: send the
       * rest.  A non-blocking socket that is full returns what went.
       */
      word sent = 0, held = 0;          /* held: sent before the copy */
      int piece;
#if defined(Concurrent) && !NT
      /*
       * macOS heeds MSG_DONTWAIT only in reads: a send() with it waits,
       * so there every write is held.
       */
#host #ifndef __APPLE__
      if (is_concurrent && n > 0) {
         /* only what a full socket does not take needs the copy */
         while (sent < n) {
            piece = n - sent > MaxSend ? MaxSend : (int)(n - sent);
            rv = send(fd, msg + sent, piece, MSG_DONTWAIT);
            if (rv >= 0)
               sent += rv;
            else if (errno == EAGAIN || errno == EWOULDBLOCK)
               break;
            else if (errno != EINTR)
               return -1;
            }
         if (sent == n)
            return sent;
         }
#host #endif
#endif                                  /* Concurrent && !NT */
      if ((p = write_hold(buf, msg + sent, n - sent)) != NULL) {
         msg = p;
         held = sent;
         }
      do {
         piece = n - sent > MaxSend ? MaxSend : (int)(n - sent);
         rv = send(fd, msg + (sent - held), piece, 0);
         if (rv < 0) {
#if !NT
            if (errno == EINTR)
               continue;
            if (sent > 0 && (errno == EAGAIN || errno == EWOULDBLOCK))
               break;
#endif                                  /* !NT */
            sent = -1;
            break;
            }
         sent += rv;
         } while (sent < n);
      write_release(buf, p);
      rv = sent;
   }
   return rv;
}

static struct {
   char *name;
   int fd;
   uword gen;           /* identity; distinguishes fd number reuse */
   int pins;            /* sock_get / sock_pin holds across listen/accept */
   int owners;          /* File objects holding this cached listener */
   int closing;         /* close deferred until pins drop to 0 */
#ifdef Concurrent
   word mutexid;        /* shared by every File that aliases this fd */
#endif                                  /* Concurrent */
} sock_map[64] = { {0} };
static int nsock = 0;
static uword sock_gen_seq = 1;          /* 0 reserved for "not cached" */

/*
 * Lookup a socket by name and pin it.  Caller must sock_release().
 */
static int sock_get(char *s)
{
   int i, fd = -1;
   MUTEX_LOCKID(MTX_SOCK_MAP);
   for (i = 0; i < nsock; i++)
      if (sock_map[i].name != NULL && strcmp(s, sock_map[i].name) == 0) {
         fd = sock_map[i].fd;
         sock_map[i].pins++;
         break;
         }
   MUTEX_UNLOCKID(MTX_SOCK_MAP);
   return fd;
}

/*
 * Register a listener and pin it.
 *   1  installed (pinned)
 *   0  addr already cached — caller should close fd and sock_get()
 *  -1  cache full — caller may keep using fd uncached
 */
static int sock_put(char *s, int fd)
{
   int i;
   MUTEX_LOCKID(MTX_SOCK_MAP);
   for (i = 0; i < nsock; i++)
      if (sock_map[i].name != NULL && strcmp(s, sock_map[i].name) == 0) {
         MUTEX_UNLOCKID(MTX_SOCK_MAP);
         return 0;
         }
   if (nsock >= (int)(sizeof(sock_map) / sizeof(sock_map[0]))) {
      MUTEX_UNLOCKID(MTX_SOCK_MAP);
      return -1;
      }
   sock_map[nsock].fd = fd;
   sock_map[nsock].name = (char*) malloc(strlen(s) + 1);
   strcpy(sock_map[nsock].name, s);
   if (sock_gen_seq == 0)
      sock_gen_seq = 1;                /* skip 0 after wrap */
   sock_map[nsock].gen = sock_gen_seq++;
   sock_map[nsock].pins = 1;           /* installed and pinned */
   sock_map[nsock].owners = 0;
   sock_map[nsock].closing = 0;
#ifdef Concurrent
   sock_map[nsock].mutexid = 0;
#endif                                  /* Concurrent */
   nsock++;
   MUTEX_UNLOCKID(MTX_SOCK_MAP);
   return 1;
}

/*
 * Generation of a live tracked listener fd (named cache or nameless
 * track entry), or 0 if not in the map.  Stored on the File at open so
 * sock_pin can reject a reused fd number.
 */
/*
 * Files that alias one cached socket must share its mutex.  The first
 * caller publishes mtx; later callers get that id back.  An fd that is
 * not cached keeps the mutex it was given.
 */
word sock_shared_mutex(int fd, word mtx)
{
#ifdef Concurrent
   int i;

   MUTEX_LOCKID(MTX_SOCK_MAP);
   for (i = 0; i < nsock; i++) {
      if (sock_map[i].fd != fd || sock_map[i].closing)
         continue;
      if (sock_map[i].mutexid == 0)
         sock_map[i].mutexid = mtx;
      else
         mtx = sock_map[i].mutexid;
      break;
      }
   MUTEX_UNLOCKID(MTX_SOCK_MAP);
#else                                   /* Concurrent */
   (void)fd;
#endif                                  /* Concurrent */
   return mtx;
}

uword sock_listener_gen(int fd)
{
   int i;
   uword gen = 0;

   MUTEX_LOCKID(MTX_SOCK_MAP);
   for (i = 0; i < nsock; i++)
      if (sock_map[i].fd == fd && !sock_map[i].closing) {
         gen = sock_map[i].gen;
         break;
         }
   MUTEX_UNLOCKID(MTX_SOCK_MAP);
   return gen;
}

/*
 * Fresh identity cookie for a File that is not a cached listener.
 * 0 is reserved (closed / untracked).  Same sequence as the listener
 * map so values do not collide with live cache gens.
 */
uword sock_file_gen(void)
{
   uword gen;

   MUTEX_LOCKID(MTX_SOCK_MAP);
   if (sock_gen_seq == 0)
      sock_gen_seq = 1;
   gen = sock_gen_seq++;
   MUTEX_UNLOCKID(MTX_SOCK_MAP);
   return gen;
}

/*
 * Convert a temporary pin into File ownership.  Returns 1 on success.
 * Fails (0) if the entry is closing or no longer visible — caller must
 * sock_release() the pin and not use the fd.  Doing owners++ and pins--
 * under one lock avoids release-then-own closing the descriptor when the
 * last prior File is purged concurrently.
 */
static int sock_claim(int fd)
{
   int i, ok = 0;

   MUTEX_LOCKID(MTX_SOCK_MAP);
   for (i = 0; i < nsock; i++) {
      if (sock_map[i].fd != fd)
         continue;
      if (sock_map[i].name == NULL || sock_map[i].closing)
         break;
      sock_map[i].owners++;
      if (sock_map[i].pins > 0)
         sock_map[i].pins--;
      ok = 1;
      break;
      }
   MUTEX_UNLOCKID(MTX_SOCK_MAP);
   return ok;
}

/*
 * Track an uncached listener (parallel/attr or map-full) so select()
 * can pin it.  Hidden from sock_get (name NULL).  owners starts at 1.
 * If the map is full, reclaim an idle named entry (owners==0, pins==0)
 * left after select()-accept (genserve).  Returns 1 if tracked, 0 if
 * no slot can be freed.
 */
static int sock_track(int fd)
{
   int i, j;
   int victim = -1;
   int do_close = 0;
   int oldfd = -1;

   MUTEX_LOCKID(MTX_SOCK_MAP);
   if (nsock >= (int)(sizeof(sock_map) / sizeof(sock_map[0]))) {
      for (i = 0; i < nsock; i++)
         if (sock_map[i].name != NULL && sock_map[i].owners == 0 &&
             sock_map[i].pins == 0 && !sock_map[i].closing) {
            victim = i;
            break;
            }
      if (victim < 0) {
         MUTEX_UNLOCKID(MTX_SOCK_MAP);
         return 0;
         }
      oldfd = sock_map[victim].fd;
      free(sock_map[victim].name);
      for (j = victim + 1; j < nsock; j++)
         sock_map[j - 1] = sock_map[j];
      nsock--;
      do_close = 1;
      }
   sock_map[nsock].fd = fd;
   sock_map[nsock].name = NULL;
   if (sock_gen_seq == 0)
      sock_gen_seq = 1;
   sock_map[nsock].gen = sock_gen_seq++;
   sock_map[nsock].pins = 0;
   sock_map[nsock].owners = 1;
   sock_map[nsock].closing = 0;
#ifdef Concurrent
   sock_map[nsock].mutexid = 0;
#endif                                  /* Concurrent */
   nsock++;
   MUTEX_UNLOCKID(MTX_SOCK_MAP);
   if (do_close)
      sock_close(oldfd);
   return 1;
}

/*
 * Pin a live tracked listener that still matches gen (from open /
 * sock_listener_gen).  Returns 1 if pinned.  Fails if the fd was closed
 * and the number reused for a different cache entry, or if gen is 0.
 * Named and nameless (sock_track) entries are both eligible.
 */
int sock_pin(int fd, uword gen)
{
   int i, ok = 0;

   if (gen == 0)
      return 0;
   MUTEX_LOCKID(MTX_SOCK_MAP);
   for (i = 0; i < nsock; i++)
      if (sock_map[i].fd == fd && !sock_map[i].closing &&
          sock_map[i].gen == gen) {
         sock_map[i].pins++;
         ok = 1;
         break;
         }
   MUTEX_UNLOCKID(MTX_SOCK_MAP);
   return ok;
}

/*
 * Drop File ownership after select() converts a listener File into an
 * accepted connection.  Named cache entries with owners==0 stay in the
 * map for the next open() (genserve).  Nameless track entries are
 * closed when the last owner and pin drop — nothing else references them.
 */
void sock_unclaim(int fd, uword gen)
{
   int i, j;
   int do_close = 0;

   if (gen == 0)
      return;
   MUTEX_LOCKID(MTX_SOCK_MAP);
   for (i = 0; i < nsock; i++) {
      if (sock_map[i].fd != fd || sock_map[i].gen != gen)
         continue;
      if (sock_map[i].owners > 0)
         sock_map[i].owners--;
      if (sock_map[i].owners > 0)
         break;
      if (sock_map[i].pins > 0) {
         if (sock_map[i].name == NULL)
            sock_map[i].closing = 1;    /* release() will close */
         break;
         }
      if (sock_map[i].name != NULL)
         break;                         /* stay cached for sock_get */
      /* nameless track entry: remove and close */
      for (j = i + 1; j < nsock; j++)
         sock_map[j - 1] = sock_map[j];
      nsock--;
      do_close = 1;
      break;
      }
   MUTEX_UNLOCKID(MTX_SOCK_MAP);
   if (do_close)
      sock_close(fd);
}

/*
 * Drop a pin.  If a close was deferred while pinned, close the fd now.
 */
void sock_release(int fd)
{
   int i, j;
   int do_close = 0;

   MUTEX_LOCKID(MTX_SOCK_MAP);
   for (i = 0; i < nsock; i++) {
      if (sock_map[i].fd != fd)
         continue;
      if (sock_map[i].pins > 0)
         sock_map[i].pins--;
      if (sock_map[i].pins == 0 && sock_map[i].closing) {
         free(sock_map[i].name);
         for (j = i + 1; j < nsock; j++)
            sock_map[j - 1] = sock_map[j];
         nsock--;
         do_close = 1;
         }
      break;
      }
   MUTEX_UNLOCKID(MTX_SOCK_MAP);
   if (do_close)
      sock_close(fd);
}

/*
 * Drop one File ownership of a cached listener.  Returns 1 if the
 * caller should close fd now, or 0 if other owners remain or a pin is
 * still held (close runs from sock_release when the last pin drops).
 */
int sock_purge(int fd)
{
   int i, j;
   int defer = 0;

   MUTEX_LOCKID(MTX_SOCK_MAP);
   for (i = j = 0; i < nsock; i++) {
      if (sock_map[i].fd != fd) {
         sock_map[j++] = sock_map[i];
         continue;
         }
      if (sock_map[i].owners > 0)
         sock_map[i].owners--;
      if (sock_map[i].owners > 0) {
         /* other live File aliases still use this descriptor */
         sock_map[j++] = sock_map[i];
         defer = 1;
         continue;
         }
      if (sock_map[i].pins > 0) {
         free(sock_map[i].name);
         sock_map[i].name = NULL;       /* hidden from sock_get */
         sock_map[i].closing = 1;
         sock_map[j++] = sock_map[i];
         defer = 1;
         }
      else
         free(sock_map[i].name);
      }
   nsock = j;
   MUTEX_UNLOCKID(MTX_SOCK_MAP);
   return !defer;
}


#if HAVE_LIBSSL

#include "rcrypto.ri"

#endif                                  /* LIBSSL */

#if HAVE_LIBSSH

#if !NT
#passthru #include <sys/ioctl.h>
#endif                                  /* !NT */

/*
 * Authentication attributes are tried in the order they appear in the
 * open() call, not in a hardcoded priority order.
 */
#define SSH_VERIFY_ACCEPT_NEW  2   /* verifyPeer=accept-new */

#define SSH_AUTH_ATTR_KEY      1
#define SSH_AUTH_ATTR_KEYPEM   3
#define SSH_AUTH_ATTR_PASSWORD 2

/*
 * Channel event queue.  Data and exit-status callbacks append tagged
 * chunks as messages are parsed off the wire, preserving the exact
 * stdout/stderr arrival order (ssh_channel_read()'s own buffers keep
 * the two streams apart and lose it).  Everything here is heap
 * allocated: callbacks can fire inside blocking libssh calls made
 * while the thread is unregistered (DEC_NARTHREADS), where Unicon
 * allocation is not allowed.
 */
static void ssh_enqueue(struct SSHfile *sshf, int tag, char *data, int len)
{
   struct SSHchunk *ck;

   ck = malloc(sizeof(struct SSHchunk) + len);
   if (ck == NULL)
      syserr("out of memory for ssh channel data");
   ck->next = NULL;
   ck->tag = tag;
   ck->off = 0;
   ck->len = len;
   if (len > 0)
      memcpy(ck->data, data, len);
   if (sshf->qtail != NULL)
      sshf->qtail->next = ck;
   else
      sshf->qhead = ck;
   sshf->qtail = ck;
   if (tag == SSH_CHUNK_STDOUT)
      sshf->q_stdout += len;
}

static int ssh_chan_data_cb(ssh_session session, ssh_channel channel,
                            void *data, uint32_t len, int is_stderr,
                            void *userdata)
{
   struct SSHfile *sshf = (struct SSHfile *)userdata;

   if (len == 0)
      return 0;
   ssh_enqueue(sshf, is_stderr ? SSH_CHUNK_STDERR : SSH_CHUNK_STDOUT,
               (char *)data, (int)len);
   return (int)len;             /* consumed: keep it out of libssh's buffer */
}

static void ssh_chan_eof_cb(ssh_session session, ssh_channel channel,
                            void *userdata)
{
   ((struct SSHfile *)userdata)->eof_seen = 1;
}

static void ssh_chan_exit_cb(ssh_session session, ssh_channel channel,
                             int exit_status, void *userdata)
{
   struct SSHfile *sshf = (struct SSHfile *)userdata;
   char buf[32];

   sshf->exit_status = exit_status;
   sshf->exit_seen = 1;
   snprintf(buf, sizeof(buf), "%d", exit_status);
   ssh_enqueue(sshf, SSH_CHUNK_EXIT, buf, (int)strlen(buf));
}

/*
 * ssh_clear_file_state() - free queued chunks and the callbacks
 * struct, leaving the SSHfile itself allocated (still owned by a
 * b_file until that file is closed).
 */
static void ssh_clear_file_state(struct SSHfile *sshf)
{
   struct SSHchunk *ck, *nextck;

   for (ck = sshf->qhead; ck != NULL; ck = nextck) {
      nextck = ck->next;
      free(ck);
      }
   sshf->qhead = sshf->qtail = NULL;
   sshf->q_stdout = 0;
   if (sshf->cbs != NULL) {
      free(sshf->cbs);
      sshf->cbs = NULL;
      }
   free(sshf->rbuf);
   sshf->rbuf = NULL;
   sshf->rpos = sshf->rlen = 0;
}

/*
 * ssh_free_file_state() - clear a file's queued state and free the
 * SSHfile struct itself.
 */
static void ssh_free_file_state(struct SSHfile *sshf)
{
   ssh_clear_file_state(sshf);
   free(sshf);
}

/*
 * ssh_chan_register_callbacks() - route a channel's traffic through
 * the arrival-order queue.  Must happen before the channel is opened
 * so no early data can land in libssh's own buffers instead.
 */
static int ssh_chan_register_callbacks(struct SSHfile *sshf, ssh_channel chan)
{
   ssh_channel_callbacks cb;

   cb = malloc(sizeof(struct ssh_channel_callbacks_struct));
   if (cb == NULL)
      return -1;
   memset(cb, 0, sizeof(struct ssh_channel_callbacks_struct));
   ssh_callbacks_init(cb);
   cb->userdata = sshf;
   cb->channel_data_function = ssh_chan_data_cb;
   cb->channel_eof_function = ssh_chan_eof_cb;
   cb->channel_exit_status_function = ssh_chan_exit_cb;
   if (ssh_set_channel_callbacks(chan, cb) != SSH_OK) {
      free(cb);
      return -1;
      }
   sshf->cbs = cb;
   return 0;
}

/*
 * ssh_chan_release() - detach a channel's callbacks and free it.
 * libssh keeps a channel freed before the server has closed it until
 * the server's close arrives, and runs its callbacks for whatever
 * comes first (a late exit status, say).  Those callbacks point at
 * the SSHfile and the callbacks struct, both freed once the file is
 * closed, so take them off the channel first.
 */
static void ssh_chan_release(struct SSHfile *sshf, ssh_channel chan, int do_close)
{
   if (chan == NULL)
      return;
   if (sshf != NULL && sshf->cbs != NULL)
      ssh_remove_channel_callbacks(chan, (ssh_channel_callbacks)sshf->cbs);
   if (do_close) {
      ssh_channel_send_eof(chan);
      ssh_channel_close(chan);
      }
   ssh_channel_free(chan);
}

/*
 * ssh_pump() - let libssh process incoming packets so the channel
 * callbacks can run.  want says what the caller is waiting for:
 * SSH_WANT_STDOUT (a stdout chunk), SSH_WANT_ANY (any queued event) or
 * SSH_WANT_EXIT (the exit status).  Returns 1 once that is there, 0
 * when it can no longer come (EOF, or the channel closed), 2 when
 * nonblocking and nothing has arrived yet, -1 on error (does NOT set
 * &errortext -- callers that run under DEC_NARTHREADS must call
 * set_ssh_errortext only after re-registering the thread).
 */
int ssh_pump(struct SSHfile *sshf, int block, int want)
{
   return ssh_pump_timed(sshf, block ? -1 : 0, want);
}

/*
 * ssh_poll_session() - process whatever packets arrive on a session
 * within ms milliseconds (0: only what is already there), running the
 * channel callbacks.  ssh_channel_poll_timeout() reads nothing once
 * the server has sent EOF on the channel, but OpenSSH sends the exit
 * status after the EOF, so this is how it gets read.
 */
static int ssh_poll_session(ssh_session sess, int ms)
{
   ssh_event ev;
   int rc;

   if ((ev = ssh_event_new()) == NULL)
      return SSH_ERROR;
   if (ssh_event_add_session(ev, sess) != SSH_OK) {
      ssh_event_free(ev);
      return SSH_ERROR;
      }
   rc = ssh_event_dopoll(ev, ms);
   ssh_event_remove_session(ev, sess);
   ssh_event_free(ev);
   return rc == SSH_ERROR ? SSH_ERROR : SSH_OK;
}

/*
 * ssh_pump_timed() - ssh_pump() with a limit: wait at most timeout
 * milliseconds (0: do not wait; negative: no limit) for what the caller
 * wants.  Same results; 2 means the time ran out first.
 */
int ssh_pump_timed(struct SSHfile *sshf, int timeout, int want)
{
   int rc, slice, at_eof;
   long long deadline = 0, left;

   if (sshf == NULL || sshf->closed)
      return -1;
   if (timeout > 0)
      deadline = sock_now_ms() + timeout;

   for (;;) {
      if (want == SSH_WANT_STDOUT ? (sshf->q_stdout > 0) :
          want == SSH_WANT_EXIT ? sshf->exit_seen : (sshf->qhead != NULL))
         return 1;
      if (sshf->chan == NULL)
         return 0;
      at_eof = sshf->eof_seen || ssh_channel_is_eof(sshf->chan);
      /*
       * After EOF only the exit status can still come, and only until
       * the channel closes.
       */
      if (at_eof && (want == SSH_WANT_STDOUT || sshf->exit_seen ||
                     ssh_channel_is_closed(sshf->chan)))
         return 0;
      if (timeout < 0)
         slice = 100;
      else {
         left = (timeout == 0) ? 0 : deadline - sock_now_ms();
         slice = (left <= 0) ? 0 : (left < 100 ? (int)left : 100);
         }
      if (at_eof)
         rc = ssh_poll_session(sshf->sess, slice);
      else
         rc = ssh_channel_poll_timeout(sshf->chan, slice, 0);
      if (rc == SSH_ERROR)
         return -1;
      if (timeout >= 0 && slice == 0) {
         if (want == SSH_WANT_STDOUT ? (sshf->q_stdout > 0) :
             want == SSH_WANT_EXIT ? sshf->exit_seen : (sshf->qhead != NULL))
            return 1;
         if ((sshf->eof_seen || rc == SSH_EOF ||
              ssh_channel_is_eof(sshf->chan)) &&
             (want == SSH_WANT_STDOUT || sshf->exit_seen ||
              ssh_channel_is_closed(sshf->chan)))
            return 0;
         return 2;
         }
      }
}

#define SSH_SFTP_MAX 32768      /* bytes per sftp_read() or sftp_write() */

/*
 * ssh_sftp_read() - read n bytes from an SFTP file, fewer only at its
 * end.  Each request to the server is a round trip, so data is read
 * ahead: a line read asks for one byte at a time.  Returns as
 * ssh_chan_read() does.
 */
static int ssh_sftp_read(struct SSHfile *sshf, char *buf, int n)
{
   int copied = 0, take, rc;

   if (sshf->rbuf == NULL &&
       (sshf->rbuf = malloc(SSH_SFTP_MAX)) == NULL)
      return -1;
   while (copied < n) {
      if (sshf->rpos == sshf->rlen) {
         sshf->rpos = sshf->rlen = 0;
         rc = sftp_read(sshf->sfile, sshf->rbuf, SSH_SFTP_MAX);
         if (rc < 0 && copied == 0)
            return -1;                  /* caller sets &errortext after INC */
         if (rc <= 0)
            break;
         sshf->rlen = rc;
         }
      take = sshf->rlen - sshf->rpos;
      if (take > n - copied)
         take = n - copied;
      memcpy(buf + copied, sshf->rbuf + sshf->rpos, take);
      sshf->rpos += take;
      copied += take;
      }
   sshf->bytesread += copied;
   return copied;
}

/*
 * ssh_sftp_tell() - the offset of the next byte the program reads or
 * writes, which is before the server's when data was read ahead.
 */
uword ssh_sftp_tell(struct SSHfile *sshf)
{
   return (uword)sftp_tell64(sshf->sfile) - (sshf->rlen - sshf->rpos);
}

/*
 * ssh_sftp_seek() - move to an offset, dropping data read ahead.
 */
int ssh_sftp_seek(struct SSHfile *sshf, uword pos)
{
   sshf->rpos = sshf->rlen = 0;
   return sftp_seek64(sshf->sfile, pos);
}

/*
 * ssh_chan_read() - read up to n stdout bytes out of the queue,
 * pumping the wire as needed.  Returns the byte count, 0 at EOF,
 * -1 on error (caller sets &errortext after INC_NARTHREADS).
 *
 * Under Concurrent, the caller must hold the shared session mutex
 * (b_file.mutexid) around this call: the same lock used by
 * receive()/Attrib() and by writers on sibling channels.
 */
int ssh_chan_read(struct SSHfile *sshf, char *buf, int n, int block)
{
   struct SSHchunk *ck, *prev, *nextck;
   int copied = 0, take, rc;

   if (sshf == NULL || sshf->closed)
      return -1;

   if (sshf->sfile != NULL) {
      /*
       * SFTP regular file.  Caller is responsible for DEC_NARTHREADS
       * around this (same as other blocking SSH I/O).
       */
      return ssh_sftp_read(sshf, buf, n);       /* 0 == EOF */
      }

   if (sshf->q_stdout == 0) {
      rc = ssh_pump(sshf, block, 1);
      if (rc == -1)
         return -1;
      if (rc != 1)
         return 0;                      /* EOF (or nothing yet, nonblocking) */
      }
   prev = NULL;
   ck = sshf->qhead;
   while (ck != NULL && copied < n) {
      nextck = ck->next;
      if (ck->tag != SSH_CHUNK_STDOUT) {
         prev = ck;
         ck = nextck;
         continue;
         }
      take = ck->len - ck->off;
      if (take > n - copied)
         take = n - copied;
      memcpy(buf + copied, ck->data + ck->off, take);
      ck->off += take;
      copied += take;
      sshf->q_stdout -= take;
      if (ck->off == ck->len) {
         if (prev != NULL)
            prev->next = nextck;
         else
            sshf->qhead = nextck;
         if (sshf->qtail == ck)
            sshf->qtail = prev;
         free(ck);
         }
      ck = nextck;
      }
   sshf->bytesread += copied;
   return copied;
}

/*
 * ssh_drain_stderr() - remove every queued stderr chunk, producing
 * their concatenation (possibly empty) as a Unicon string in *d.
 * This is a live, incremental accessor: each call returns only the
 * bytes accumulated since the previous one.
 *
 * Under Concurrent, the caller must hold the shared session mutex
 * (same rule as ssh_chan_read).
 */
void ssh_drain_stderr(struct SSHfile *sshf, dptr d)
{
   struct SSHchunk *ck, *prev, *nextck;
   word total = 0;
   char *p;

   for (ck = sshf->qhead; ck != NULL; ck = ck->next)
      if (ck->tag == SSH_CHUNK_STDERR)
         total += ck->len;

   SetStrLen(*d, total);
   if (total == 0) {
      StrLoc(*d) = "";
      return;
      }
   Protect(StrLoc(*d) = alcstr(NULL, total), fatalerr(0,NULL));

   p = StrLoc(*d);
   prev = NULL;
   ck = sshf->qhead;
   while (ck != NULL) {
      nextck = ck->next;
      if (ck->tag == SSH_CHUNK_STDERR) {
         memcpy(p, ck->data, ck->len);
         p += ck->len;
         if (prev != NULL)
            prev->next = nextck;
         else
            sshf->qhead = nextck;
         if (sshf->qtail == ck)
            sshf->qtail = prev;
         free(ck);
         }
      else
         prev = ck;
      ck = nextck;
      }
}

/*
 * Peek the current stderr buffer without draining it.
 */
static int ssh_peek_stderr(struct SSHfile *sshf, dptr d)
{
   struct SSHchunk *ck;
   word total = 0;
   char *p;

   for (ck = sshf->qhead; ck != NULL; ck = ck->next)
      if (ck->tag == SSH_CHUNK_STDERR)
         total += ck->len;

   if (total == 0)
      return FILEPEEK_FAIL;
   Protect(StrLoc(*d) = alcstr(NULL, total), return FILEPEEK_ERR);
   SetStrLen(*d, total);
   p = StrLoc(*d);
   for (ck = sshf->qhead; ck != NULL; ck = ck->next)
      if (ck->tag == SSH_CHUNK_STDERR) {
         memcpy(p, ck->data, ck->len);
         p += ck->len;
         }
   return FILEPEEK_OK;
}

static int ssh_is_session(struct SSHfile *sshf)
{
   return sshf->parent == NULL && sshf->chan == NULL &&
          sshf->sfile == NULL && sshf->sdir == NULL;
}

static char *ssh_type_name(struct SSHfile *sshf)
{
   if (sshf->sfile != NULL || sshf->sdir != NULL)
      return "sftp";
   if (sshf->chan != NULL)
      return "channel";
   return "session";
}

static int ssh_peek_alcstr(char *s, dptr rv)
{
   word n;
   if (s == NULL || s[0] == '\0')
      return FILEPEEK_FAIL;
   n = (word)strlen(s);
   Protect(StrLoc(*rv) = alcstr(s, n), return FILEPEEK_ERR);
   SetStrLen(*rv, n);
   return FILEPEEK_OK;
}

static int sshg_pump(struct SSHfile *sshf, int want_exit)
{
   int prc;

   if (sshf->chan == NULL)
      return 0;
   DEC_NARTHREADS;
   prc = ssh_pump(sshf, want_exit, want_exit ? SSH_WANT_EXIT : SSH_WANT_ANY);
   INC_NARTHREADS_CONTROLLED;
   if (prc < 0) {
      set_ssh_errortext(sshf->sess, 1334);
      return -1;
      }
   return 0;
}

static int sshg_type(void *h, dptr rv)
{
   return ssh_peek_alcstr(ssh_type_name((struct SSHfile *)h), rv);
}

static int sshg_exitstatus(void *h, dptr rv)
{
   struct SSHfile *sshf = h;
   if (sshg_pump(sshf, 1) < 0)
      return FILEPEEK_FAIL;
   if (!sshf->exit_seen)
      return FILEPEEK_FAIL;
   MakeInt(sshf->exit_status, rv);
   return FILEPEEK_OK;
}

static int sshg_stderr(void *h, dptr rv)
{
   struct SSHfile *sshf = h;
   if (sshg_pump(sshf, 0) < 0)
      return FILEPEEK_FAIL;
   return ssh_peek_stderr(sshf, rv);
}

static int sshg_eof(void *h, dptr rv)
{
   struct SSHfile *sshf = h;
   if (sshg_pump(sshf, 0) < 0)
      return FILEPEEK_FAIL;
   if (sshf->chan == NULL && sshf->sfile == NULL)
      return FILEPEEK_FAIL;
   return filepeek_yes(sshf->eof_seen, rv);
}

static int sshg_bytesread(void *h, dptr rv)
{
   MakeInt(((struct SSHfile *)h)->bytesread, rv);
   return FILEPEEK_OK;
}

static int sshg_byteswritten(void *h, dptr rv)
{
   MakeInt(((struct SSHfile *)h)->byteswritten, rv);
   return FILEPEEK_OK;
}

static int sshg_connected(void *h, dptr rv)
{
   ssh_session sess = ((struct SSHfile *)h)->sess;
   if (sess == NULL)
      return FILEPEEK_FAIL;
   return filepeek_yes(ssh_is_connected(sess), rv);
}

static int sshg_serverbanner(void *h, dptr rv)
{
   ssh_session sess = ((struct SSHfile *)h)->sess;
   if (sess == NULL)
      return FILEPEEK_FAIL;
   return ssh_peek_alcstr((char *)ssh_get_serverbanner(sess), rv);
}

static int sshg_cipher(void *h, dptr rv)
{
   ssh_session sess = ((struct SSHfile *)h)->sess;
   const char *c;
   if (sess == NULL)
      return FILEPEEK_FAIL;
   c = ssh_get_cipher_in(sess);
   return ssh_peek_alcstr((char *)c, rv);
}

static int sshg_mac(void *h, dptr rv)
{
   ssh_session sess = ((struct SSHfile *)h)->sess;
   const char *c;
   if (sess == NULL)
      return FILEPEEK_FAIL;
   c = ssh_get_hmac_in(sess);
   /*
    * An AEAD cipher (chacha20-poly1305, aes-gcm) has no separate MAC;
    * libssh names it "aead-poly1305" or "aead-gcm".  Report none.
    */
   if (c != NULL && strncmp(c, "aead-", 5) == 0)
      return FILEPEEK_FAIL;
   return ssh_peek_alcstr((char *)c, rv);
}

static int sshg_kex(void *h, dptr rv)
{
   ssh_session sess = ((struct SSHfile *)h)->sess;
   const char *c;
   if (sess == NULL)
      return FILEPEEK_FAIL;
   c = ssh_get_kex_algo(sess);
   return ssh_peek_alcstr((char *)c, rv);
}

static int sshg_authmethods(void *h, dptr rv)
{
   ssh_session sess = ((struct SSHfile *)h)->sess;
   tended struct descrip lst;
   char *names[5];
   int methods, n = 0, i;

   if (sess == NULL)
      return FILEPEEK_FAIL;
   methods = ssh_userauth_list(sess, NULL);
   if (methods & SSH_AUTH_METHOD_NONE)
      names[n++] = "none";
   if (methods & SSH_AUTH_METHOD_PASSWORD)
      names[n++] = "password";
   if (methods & SSH_AUTH_METHOD_PUBLICKEY)
      names[n++] = "publickey";
   if (methods & SSH_AUTH_METHOD_HOSTBASED)
      names[n++] = "hostbased";
   if (methods & SSH_AUTH_METHOD_INTERACTIVE)
      names[n++] = "keyboard-interactive";
   if (n == 0)
      return FILEPEEK_FAIL;
   lst = nulldesc;
   if (filepeek_alclist(&lst) != FILEPEEK_OK)
      return FILEPEEK_ERR;
   for (i = 0; i < n; i++)
      if (filepeek_list_putstr(&lst, names[i],
                               (word)strlen(names[i])) != FILEPEEK_OK)
         return FILEPEEK_ERR;
   *rv = lst;
   return FILEPEEK_OK;
}

static int sshg_fingerprint(void *h, dptr rv)
{
   ssh_session sess = ((struct SSHfile *)h)->sess;
   ssh_key key = NULL;
   unsigned char *hash = NULL;
   size_t hlen = 0;
   char *fp;
   int rc;

   if (sess == NULL)
      return FILEPEEK_FAIL;
   if (ssh_get_server_publickey(sess, &key) != SSH_OK)
      return FILEPEEK_FAIL;
   if (ssh_get_publickey_hash(key, SSH_PUBLICKEY_HASH_SHA256,
                              &hash, &hlen) != 0) {
      ssh_key_free(key);
      return FILEPEEK_FAIL;
      }
   fp = ssh_get_fingerprint_hash(SSH_PUBLICKEY_HASH_SHA256, hash, hlen);
   ssh_clean_pubkey_hash(&hash);
   ssh_key_free(key);
   if (fp == NULL)
      return FILEPEEK_FAIL;
   rc = ssh_peek_alcstr(fp, rv);
   ssh_string_free_char(fp);
   return rc;
}

static const struct filepeek_field ssh_session_tab[] = {
   {"type",         sshg_type},
   {"fingerprint",  sshg_fingerprint},
   {"authmethods",  sshg_authmethods},
   {"cipher",       sshg_cipher},
   {"kex",          sshg_kex},
   {"mac",          sshg_mac},
   {"serverbanner", sshg_serverbanner},
   {"connected",    sshg_connected},
   {NULL, NULL}
};

static int sshg_cols(void *h, dptr rv)
{
   struct SSHfile *sshf = (struct SSHfile *)h;
   if (sshf->pty_cols <= 0)
      return FILEPEEK_FAIL;
   MakeInt(sshf->pty_cols, rv);
   return FILEPEEK_OK;
}

static int sshg_rows(void *h, dptr rv)
{
   struct SSHfile *sshf = (struct SSHfile *)h;
   if (sshf->pty_rows <= 0)
      return FILEPEEK_FAIL;
   MakeInt(sshf->pty_rows, rv);
   return FILEPEEK_OK;
}

static const struct filepeek_field ssh_channel_tab[] = {
   {"type",          sshg_type},
   {"cols",          sshg_cols},
   {"rows",          sshg_rows},
   {"exitstatus",    sshg_exitstatus},
   {"stderr",        sshg_stderr},
   {"eof",           sshg_eof},
   {"bytesread",     sshg_bytesread},
   {"byteswritten",  sshg_byteswritten},
   {NULL, NULL}
};

static const struct filepeek_field *ssh_fields(struct SSHfile *sshf)
{
   return ssh_is_session(sshf) ? ssh_session_tab : ssh_channel_tab;
}

int ssh_peek(struct SSHfile *sshf, char *name, dptr rv)
{
   if (sshf == NULL || name == NULL)
      return FILEPEEK_ERR;
   if (sshf->closed)
      return FILEPEEK_FAIL;
   return filepeek_lookup(ssh_fields(sshf), sshf, name, rv, 1331);
}

char *ssh_peek_field(struct SSHfile *sshf, int i)
{
   return filepeek_field_tab(ssh_fields(sshf), i);
}

int ssh_peek_key_nth(struct SSHfile *sshf, int i, dptr key)
{
   return filepeek_key_nth_tab(ssh_fields(sshf), sshf, i, key);
}

/*
 * ssh_request_interactive_pty() - remote PTY with TERM + window size.
 * Without a real size, ls(1) and friends fall back to one column.
 * term NULL => $TERM or "xterm"; cols/rows <= 0 => local TIOCGWINSZ
 * (or 80x24).
 */
static int ssh_request_interactive_pty(struct SSHfile *sshf,
                                       ssh_channel chan, const char *term,
                                       int cols, int rows)
{
   const char *t = term;
#if !NT
   struct winsize ws;
#endif                                  /* !NT */

   if (t == NULL || *t == '\0') {
      t = getenv("TERM");
      if (t == NULL || *t == '\0')
         t = "xterm";
      }
   if (cols <= 0 || rows <= 0) {
#if !NT
      if (ioctl(STDIN_FILENO, TIOCGWINSZ, &ws) == 0 ||
          ioctl(STDOUT_FILENO, TIOCGWINSZ, &ws) == 0) {
         if (cols <= 0 && ws.ws_col > 0)
            cols = ws.ws_col;
         if (rows <= 0 && ws.ws_row > 0)
            rows = ws.ws_row;
         }
#endif                                  /* !NT */
      if (cols <= 0)
         cols = 80;
      if (rows <= 0)
         rows = 24;
      }
   sshf->pty_cols = cols;
   sshf->pty_rows = rows;
   return ssh_channel_request_pty_size(chan, t, cols, rows);
}

/*
 * A PTY dimension: a whole number of characters, 1 to SSH_PTY_MAX.
 * Returns 0 for anything else.
 */
#define SSH_PTY_MAX 10000
int ssh_pty_dim(char *val, C_integer *out)
{
   char *end;
   long v;

   if (val == NULL || !isdigit((unsigned char)*val))
      return 0;
   errno = 0;
   v = strtol(val, &end, 10);
   if (*end != '\0' || errno != 0 || v < 1 || v > SSH_PTY_MAX)
      return 0;
   *out = v;
   return 1;
}

/*
 * Attribute values have to outlive the conversions of the attributes
 * after them.  A tended char * keeps a string's address but not its
 * length, so a collection while a later attribute is converted can
 * drop or move an alcstr copy that a value still points into.  Copy
 * each name=value attribute to malloc'd storage instead. copies[a]
 * holds attribute a's copy and its full length until ssh_attr_free().
 * The parser plants a NUL at the first '=', so a wipe that stops at
 * the first NUL would leave the password or key passphrase in the
 * freed block. Wipe the whole allocation, then free it.
 */
struct ssh_attr {
   char *s;
   size_t n;                            /* bytes allocated, including the NUL */
};

static struct ssh_attr *ssh_attr_alloc(int n)
{
   return calloc((size_t)n + 1, sizeof(struct ssh_attr));
}

/*
 * ssh_keypem_free() - wipe and free a private key in PEM form.
 */
static void ssh_keypem_free(char *pem, size_t n)
{
   volatile char *p = pem;
   size_t i;
   if (pem == NULL)
      return;
   for (i = 0; i < n; i++)
      p[i] = '\0';
   free(pem);
}

static void ssh_attr_free(struct ssh_attr *copies, int n)
{
   int a;
   size_t i;
   volatile char *p;

   if (copies == NULL)
      return;
   for (a = 0; a < n; a++)
      if ((p = copies[a].s) != NULL) {
         for (i = 0; i < copies[a].n; i++)
            p[i] = '\0';
         free(copies[a].s);
         }
   free(copies);
}

/*
 * create_ssh_session() - establish an authenticated SSH connection,
 * optionally with a channel on it, returning a malloc'd SSHfile.
 * Follows the same attribute-parsing shape as create_ssl_context():
 * trailing open() arguments are "key=value" strings (a leading integer
 * is a connect timeout in milliseconds, as for plain sockets).
 *
 * The first open() argument is "host", "user@host", or either with
 * ":port" (same host:port shape as socket open(); IPv6 uses
 * "[addr]:port").  Mode "hc" (ssh_cmd) opens a channel: with a cmd=
 * attribute it is a one-shot exec channel with clean command
 * boundaries; otherwise an interactive shell on a pty is requested.
 * Mode "h" without 'c' is a session plus a default shell unless
 * channel=no.  channel=no opens a transport-only session (no
 * channel); use a later open(s, "hc"/"hs", ...) for exec/shell/SFTP.
 * Mode "hs" (ssh_sftp) is a transport-only session intended for an
 * immediate SFTP open on the same handle.  channel=yes is the
 * default.  Passing do_verify = 0 (the '-' mode char) skips host-key
 * verification; verifyPeer=yes|no overrides that flag, matching TLS,
 * and verifyPeer=accept-new trusts and records a host's key the first
 * time it is seen.
 * cmd= without mode 'c', and channel=no with 'c' or cmd=, are bad
 * attributes.
 *
 * On failure sets &errortext and returns NULL, so open() can fail
 * rather than raise a runtime error, matching the SSL connect path.
 */
/*
 * env= values ("NAME=VALUE"), kept as consecutive NUL-terminated
 * strings in one malloc'd buffer: attribute strings live in the
 * Unicon heap and may move while later attributes are parsed.
 */
static int ssh_env_add(char **buf, size_t *len, char *nv)
{
   char *eq = strchr(nv, '=');
   size_t n = strlen(nv) + 1;
   char *nb;

   if (eq == NULL || eq == nv)
      return -1;
   nb = realloc(*buf, *len + n);
   if (nb == NULL)
      return -1;
   memcpy(nb + *len, nv, n);
   *buf = nb;
   *len += n;
   return 0;
}

/*
 * Send each env= variable on a newly opened channel, before its exec
 * or shell request.  A variable the server refuses is ignored, as
 * OpenSSH's SetEnv does.  No Unicon allocation (runs unregistered).
 */
static void ssh_chan_request_envs(ssh_channel chan, char *buf, size_t len)
{
   char *p, *eq;

   for (p = buf; p != NULL && p < buf + len; p += strlen(p) + 1) {
      eq = strchr(p, '=');
      *eq = '\0';
      ssh_channel_request_env(chan, p, eq + 1);
      *eq = '=';
      }
}

/*
 * End the known_hosts file with a newline before libssh appends to
 * it: ssh_session_update_known_hosts() writes its entry without one,
 * and an entry glued onto the last line would leave both unusable.
 * Returns 0, or -1 when the file cannot be fixed.  No Unicon
 * allocation (runs unregistered).
 */
static int ssh_known_hosts_end_line(ssh_session sess)
{
   char *path = NULL;
   FILE *fp;
   int c = '\n', rc = 0;

   if (ssh_options_get(sess, SSH_OPTIONS_KNOWNHOSTS, &path) != SSH_OK)
      return 0;                         /* libssh reports it on update */
   if ((fp = fopen(path, "rb")) != NULL) {
      if (fseek(fp, -1L, SEEK_END) == 0)
         c = getc(fp);
      fclose(fp);
      }
   if (c != '\n' && c != EOF) {
      if ((fp = fopen(path, "ab")) == NULL || putc('\n', fp) == EOF)
         rc = -1;
      if (fp != NULL && fclose(fp) != 0)
         rc = -1;
      }
   ssh_string_free_char(path);
   return rc;
}

/*
 * Keyboard-interactive login, answering the server's password prompt
 * with password.  Only a round with one hidden prompt is answered, and
 * only once, so a wrong password is not tried again and the password
 * never answers a second question (a one-time code asked in the same
 * round, or a user name, which echoes).  Rounds without prompts (some
 * servers send one after the password) pass through.
 * Returns 1 when authenticated.
 */
static int ssh_auth_kbdint(ssh_session sess, char *password)
{
   int rc, np, rounds = 0, answered = 0;
   char echo;

   rc = ssh_userauth_kbdint(sess, NULL, NULL);
   while (rc == SSH_AUTH_INFO && rounds++ < 8) {
      np = ssh_userauth_kbdint_getnprompts(sess);
      if (np > 0) {
         if (answered || np != 1)
            return 0;
         echo = 0;
         if (ssh_userauth_kbdint_getprompt(sess, 0, &echo) == NULL || echo)
            return 0;
         if (ssh_userauth_kbdint_setanswer(sess, 0, password) < 0)
            return 0;
         answered = 1;
         }
      rc = ssh_userauth_kbdint(sess, NULL, NULL);
      }
   return rc == SSH_AUTH_SUCCESS;
}

/*
 * Password login: the "password" method, or keyboard-interactive when
 * the server offers only that (OpenSSH servers using PAM often do).
 * Either way the password is sent once.  Returns 1 when authenticated.
 */
static int ssh_auth_password(ssh_session sess, char *password)
{
   int methods;

   methods = ssh_userauth_list(sess, NULL);
   if (methods == 0) {
      /* no method list yet: a "none" attempt asks the server for it */
      if (ssh_userauth_none(sess, NULL) == SSH_AUTH_SUCCESS)
         return 1;
      methods = ssh_userauth_list(sess, NULL);
      }
   if (!(methods & SSH_AUTH_METHOD_PASSWORD) &&
       (methods & SSH_AUTH_METHOD_INTERACTIVE))
      return ssh_auth_kbdint(sess, password);
   /* the server offers neither: don't send the password at all */
   if (methods != 0 && !(methods & SSH_AUTH_METHOD_PASSWORD))
      return 0;
   return ssh_userauth_password(sess, NULL, password) == SSH_AUTH_SUCCESS;
}

struct SSHfile *create_ssh_session(char *fnamestr, dptr attr, int n,
                                   int do_verify, int ssh_cmd, int ssh_sftp)
{
   tended char *tmps;
   char *name, *val;                    /* both point into copies[a].s */
   char *key=NULL, *password=NULL, *keypass=NULL;
   char *hostkeyfile=NULL, *cmd=NULL, *userattr=NULL;
   char *term=NULL;
   struct ssh_attr *copies;
   char namebuf[512];
   char *user, *host, *at, *colon, *rbrack;
   int auth_order[3];            /* key=, password= and a key handle */
   int nauth = 0;
   struct SSHfile *sshf;
   ssh_session sess = NULL;
   ssh_channel chan = NULL;
   C_integer timeout = 0;
   C_integer port = 0;
   C_integer pty_cols = 0, pty_rows = 0;
   int a, authed, err;
   int want_channel = 1;                /* channel=yes by default */
   char *envbuf = NULL;                 /* env= values, see ssh_env_add() */
   size_t envlen = 0;
   char *keypem = NULL;                 /* a key handle's private key */
   size_t keypemlen = 0;

   /*
    * Split "user@host[:port]" (or "[ipv6]:port") into storage that
    * cannot move if the attribute parsing below triggers a GC.  Port
    * uses the same host:port form as socket open(), not a port= attr.
    */
   if (strlen(fnamestr) >= sizeof(namebuf)) {
      set_errortext(1330);
      return NULL;
      }
   strncpy(namebuf, fnamestr, sizeof(namebuf)-1);
   namebuf[sizeof(namebuf)-1] = '\0';
   user = NULL;
   host = namebuf;
   at = strchr(namebuf, '@');
   if (at != NULL) {
      *at = '\0';
      user = namebuf;
      host = at + 1;
      }
   if (*host == '\0') {
      set_errortext_with_val(1330, fnamestr);
      return NULL;
      }
   /*
    * Optional :port.  Bracketed IPv6: "[addr]:port".  Otherwise take
    * host:port only when there is a single colon, so a bare IPv6
    * literal is not misparsed (same rule as socket open()).
    */
   if (host[0] == '[') {
      rbrack = strchr(host + 1, ']');
      if (rbrack == NULL || (rbrack[1] != '\0' && rbrack[1] != ':')) {
         set_errortext_with_val(1330, fnamestr);
         return NULL;
         }
      *rbrack = '\0';
      host++;                           /* skip '[' */
      if (*host == '\0') {
         set_errortext_with_val(1330, fnamestr);
         return NULL;
         }
      if (rbrack[1] == ':') {
         port = atol(rbrack + 2);
         if (port <= 0 || port > 65535) {
            set_errortext_with_val(1330, fnamestr);
            return NULL;
            }
         }
      }
   else {
      colon = strrchr(host, ':');
      if (colon != NULL && strchr(host, ':') == colon && colon[1] != '\0') {
         *colon = '\0';
         port = atol(colon + 1);
         if (port <= 0 || port > 65535 || *host == '\0') {
            set_errortext_with_val(1330, fnamestr);
            return NULL;
            }
         }
      }

   copies = ssh_attr_alloc(n);
   if (copies == NULL) {
      set_errortext(1330);
      return NULL;
      }

   /*
    * Check the attributes, create_ssl_context() style.
    */
   for (a=0; a<n; a++) {
      if (is:null(attr[a])) {
         attr[a] = emptystr;
         continue;
         }
      if (a==0 && cnv:C_integer(attr[a], timeout))
         continue;
#if HAVE_LIBSSL
      /* a crypto key handle (open(keyfile, "e")) is an identity */
      if (is:file(attr[a])) {
         struct b_file *kf;
         char *why = NULL;
         /*
          * Hold the handle's lock until the key is exported, so that
          * close() in another thread cannot free it meanwhile.
          */
#ifdef Concurrent
         MUTEX_LOCKID_CONTROLLED(BlkD(attr[a], File)->mutexid);
#endif                                  /* Concurrent */
         kf = BlkD(attr[a], File);
         if (!(kf->status & Fs_Crypto) || kf->fd.cf == NULL)
            why = "not a key handle";
         else if (keypem != NULL)
            why = "more than one key handle";
         else if ((keypem = crypto_privkey_pem(kf->fd.cf,
                                                &keypemlen)) == NULL)
            why = "key handle has no private key";
#ifdef Concurrent
         MUTEX_UNLOCKID(kf->mutexid);
#endif                                  /* Concurrent */
         if (why != NULL) {
            set_errortext_with_val(1331, why);
            goto attr_fail;
            }
         if (nauth < 3) auth_order[nauth++] = SSH_AUTH_ATTR_KEYPEM;
         continue;
         }
#endif                                  /* HAVE_LIBSSL */
      if (!cnv:C_string(attr[a], tmps)) {
         set_errortext(1331);
         goto attr_fail;
         }
      /*
       * "hs" takes its access as a trailing mode-only token too, as in
       * open(host, "hs", "path=...", "w"); open() reads it.
       */
      if (ssh_sftp && tmps[0] != '\0' && strchr(tmps, '=') == NULL &&
          strspn(tmps, "rwabRWAB") == strlen(tmps))
         continue;
      /* a value may itself end in '=' (env=NAME=, a base64 password) */
      if (strlen(tmps) < 3 || tmps[0] == '=') {
         set_errortext_with_val(1331, tmps);
         goto attr_fail;
         }
      /*
       * Split a private copy at the '=' sign; cnv:C_string can return
       * the caller's own string storage, which must not be mutated.
       */
      if ((copies[a].s = strdup(tmps)) == NULL) {
         set_errortext(1330);
         goto attr_fail;
         }
      copies[a].n = strlen(tmps) + 1;
      name = copies[a].s;
      val = strchr(name, '=');
      if (val == NULL) {
         set_errortext_with_val(1331, name);
         goto attr_fail;
         }
      *val = '\0';
      val++;
      if (strlen(val) == 0) {
         set_errortext_with_val(1331, name);
         goto attr_fail;
         }
      if (strcasecmp(name, "user") == 0)
         userattr = val;
      else if (strcasecmp(name, "key") == 0) {
         key = val;
         if (nauth < 3) auth_order[nauth++] = SSH_AUTH_ATTR_KEY;
         }
      else if (strcasecmp(name, "password") == 0) {
         password = val;
         if (nauth < 3) auth_order[nauth++] = SSH_AUTH_ATTR_PASSWORD;
         }
      else if (strcasecmp(name, "keypass") == 0)
         keypass = val;
      else if (strcasecmp(name, "hostkeyfile") == 0)
         hostkeyfile = val;
      else if (strcasecmp(name, "cmd") == 0)
         cmd = val;
      else if (strcasecmp(name, "env") == 0) {
         if (ssh_env_add(&envbuf, &envlen, val) < 0) {
            set_errortext_with_val(1331, "env");
            goto attr_fail;
            }
         }
      else if (strcasecmp(name, "term") == 0)
         term = val;
      else if (strcasecmp(name, "cols") == 0 || strcasecmp(name, "rows") == 0) {
         if (!ssh_pty_dim(val, (tolower((unsigned char)name[0]) == 'c')
                            ? &pty_cols : &pty_rows)) {
            set_errortext_with_val(1331, name);
            goto attr_fail;
            }
         }
      else if (strcasecmp(name, "channel") == 0) {
         want_channel = sock_attr_bool(val);
         if (want_channel < 0) {
            set_errortext_with_val(1331, name);
            goto attr_fail;
            }
         }
      else if (strcasecmp(name, "verifyPeer") == 0) {
         /* accept-new: OpenSSH's StrictHostKeyChecking=accept-new */
         if (strcmp(val, "accept-new") == 0)
            do_verify = SSH_VERIFY_ACCEPT_NEW;
         else
            do_verify = sock_attr_bool(val);
         if (do_verify < 0) {
            set_errortext_with_val(1331, name);
            goto attr_fail;
            }
         }
      else if (strcasecmp(name, "timeout") == 0) {
         int ms;
         if (!sock_attr_int(val, &ms)) {
            set_errortext_with_val(1331, name);
            goto attr_fail;
            }
         timeout = ms;
         }
      else if (ssh_sftp && strcasecmp(name, "path") == 0)
         ;                              /* the SFTP file's; see create_sftp_file() */
      else {
         set_errortext_with_val(1331, name);
         goto attr_fail;
         }
      }

   /* an explicit user@host wins over a user= attribute */
   if (user == NULL && userattr != NULL)
      user = userattr;

   if (ssh_cmd && ssh_sftp) {
      set_errortext_with_val(1331, "c");
      goto attr_fail;
      }
   /* cmd= is selected by mode 'c', not by the attribute alone */
   if (cmd != NULL && !ssh_cmd) {
      set_errortext_with_val(1331, "cmd");
      goto attr_fail;
      }
   /* mode "hs": SFTP, not a shell/exec channel */
   if (ssh_sftp)
      want_channel = 0;
   /* env= sets variables on a channel: none with channel=no or "hs" */
   if (!want_channel && envbuf != NULL) {
      set_errortext_with_val(1331, "env");
      goto attr_fail;
      }
   /* channel=no with 'c' or cmd= is contradictory */
   if (!want_channel && (ssh_cmd || cmd != NULL)) {
      set_errortext_with_val(1331, "channel");
      goto attr_fail;
      }

   sess = ssh_new();
   if (sess == NULL) {
      set_errortext(1330);
      goto attr_fail;
      }
   ssh_options_set(sess, SSH_OPTIONS_HOST, host);
   if (user != NULL)
      ssh_options_set(sess, SSH_OPTIONS_USER, user);
   if (port != 0) {
      unsigned int p = (unsigned int)port;
      ssh_options_set(sess, SSH_OPTIONS_PORT, &p);
      }
   /*
    * Read ~/.ssh/config and the system ssh_config now rather than in
    * ssh_connect(), so that the options set below win over them: a
    * StrictHostKeyChecking no or a UserKnownHostsFile there must not
    * undo the host-key checks that open() asks for.
    */
   if (ssh_options_parse_config(sess, NULL) != 0) {
      set_ssh_errortext(sess, 1330);
      ssh_free(sess);
      goto attr_fail;
      }
   if (timeout > 0) {
      long sec = timeout / 1000;
      long usec = (timeout % 1000) * 1000;
      ssh_options_set(sess, SSH_OPTIONS_TIMEOUT, &sec);
      ssh_options_set(sess, SSH_OPTIONS_TIMEOUT_USEC, &usec);
      }
   if (hostkeyfile != NULL)
      ssh_options_set(sess, SSH_OPTIONS_KNOWNHOSTS, hostkeyfile);
   if (do_verify) {
      int strict = 1;                   /* StrictHostKeyChecking yes */
      ssh_options_set(sess, SSH_OPTIONS_STRICTHOSTKEYCHECK, &strict);
      }
#passthru #if LIBSSH_VERSION_INT >= SSH_VERSION_INT(0, 8, 0)
   {
   /*
    * An SFTP request is sent in more than one piece and waits for its
    * answer.  Nagle's algorithm would hold the last piece back until
    * the server's delayed acknowledgment, 40 ms or more each time.
    */
   int nodelay = 1;
   ssh_options_set(sess, SSH_OPTIONS_NODELAY, &nodelay);
   }
#passthru #endif

   sshf = malloc(sizeof(struct SSHfile));
   if (sshf == NULL) {
      ssh_free(sess);
      set_errortext(1330);
      goto attr_fail;
      }
   memset(sshf, 0, sizeof(struct SSHfile));

   /*
    * The network phase: no Unicon allocation may happen between
    * DEC_NARTHREADS and INC_NARTHREADS_CONTROLLED, so error text is
    * only produced at the ssh_fail label after re-registering.
    */
   err = 1330;
   DEC_NARTHREADS;

   if (ssh_connect(sess) != SSH_OK)
      goto ssh_fail;

   if (do_verify) {
      int known = ssh_session_is_known_server(sess);
      /*
       * accept-new trusts a host seen for the first time (no entry,
       * or no known_hosts file yet) and records its key; a changed
       * key, or a key of another type, still fails.
       */
      if (do_verify == SSH_VERIFY_ACCEPT_NEW &&
          (known == SSH_KNOWN_HOSTS_UNKNOWN ||
           known == SSH_KNOWN_HOSTS_NOT_FOUND) &&
          ssh_known_hosts_end_line(sess) == 0 &&
          ssh_session_update_known_hosts(sess) == SSH_OK)
         known = SSH_KNOWN_HOSTS_OK;
      if (known != SSH_KNOWN_HOSTS_OK) {
         err = 1333;
         goto ssh_fail;
         }
      }

   /*
    * Authenticate: attributes in call order; with neither key= nor
    * password= fall back to the default identities (~/.ssh keys or a
    * running agent).
    */
   authed = 0;
   if (nauth == 0) {
      if (ssh_userauth_publickey_auto(sess, NULL, keypass) == SSH_AUTH_SUCCESS)
         authed = 1;
      }
   for (a = 0; a < nauth && !authed; a++) {
      if (auth_order[a] == SSH_AUTH_ATTR_KEY) {
         ssh_key privkey = NULL;
         if (ssh_pki_import_privkey_file(key, keypass, NULL, NULL,
                                         &privkey) == SSH_OK) {
            if (ssh_userauth_publickey(sess, NULL, privkey) == SSH_AUTH_SUCCESS)
               authed = 1;
            ssh_key_free(privkey);
            }
         }
      else if (auth_order[a] == SSH_AUTH_ATTR_KEYPEM) {
         ssh_key privkey = NULL;
         if (ssh_pki_import_privkey_base64(keypem, NULL, NULL, NULL,
                                           &privkey) == SSH_OK) {
            if (ssh_userauth_publickey(sess, NULL, privkey) == SSH_AUTH_SUCCESS)
               authed = 1;
            ssh_key_free(privkey);
            }
         }
      else {
         if (ssh_auth_password(sess, password))
            authed = 1;
         }
      }
   ssh_keypem_free(keypem, keypemlen);
   keypem = NULL;
   if (!authed) {
      err = 1332;
      goto ssh_fail;
      }

   /*
    * Open a channel unless channel=no or mode "hs" (transport-only
    * session for later open(s, "hc"/"hs", ...) / an immediate SFTP
    * attach).  With a channel: exec when cmd= was given, otherwise
    * an interactive shell on a pty.  Callbacks are set before the
    * open so no early data bypasses the event queue.
    */
   if (want_channel) {
      err = 1334;
      chan = ssh_channel_new(sess);
      if (chan == NULL)
         goto ssh_fail;
      if (ssh_chan_register_callbacks(sshf, chan) < 0)
         goto ssh_fail;
      if (ssh_channel_open_session(chan) != SSH_OK)
         goto ssh_fail;
      ssh_chan_request_envs(chan, envbuf, envlen);
      if (cmd != NULL) {
         if (ssh_channel_request_exec(chan, cmd) != SSH_OK)
            goto ssh_fail;
         }
      else {
         if (ssh_request_interactive_pty(sshf, chan, term,
                                         (int)pty_cols, (int)pty_rows) != SSH_OK)
            goto ssh_fail;
         if (ssh_channel_request_shell(chan) != SSH_OK)
            goto ssh_fail;
         sshf->shell = 1;
         }
      }

   INC_NARTHREADS_CONTROLLED;

   sshf->sess = sess;
   sshf->chan = chan;                   /* NULL when channel=no */
   free(envbuf);
   ssh_attr_free(copies, n);
   return sshf;

ssh_fail:
   INC_NARTHREADS_CONTROLLED;
   ssh_keypem_free(keypem, keypemlen);
   set_ssh_errortext(sess, err);
   ssh_chan_release(sshf, chan, 0);
   ssh_disconnect(sess);
   ssh_free(sess);
   ssh_free_file_state(sshf);
   free(envbuf);
   ssh_attr_free(copies, n);
   return NULL;

attr_fail:
   ssh_keypem_free(keypem, keypemlen);
   free(envbuf);
   ssh_attr_free(copies, n);
   return NULL;
}

/*
 * ssh_close_file() - close-hook cleanup for an SSH file.
 *
 * Closing a channel closes/frees just that channel and unlinks it from
 * its session's list.  Closing the session file cascade-closes every
 * remaining channel (their SSHfile structs are only freed when their
 * own file is closed, but they are unusable from here on) and then
 * tears down the connection.
 */
void ssh_close_file(struct SSHfile *sshf)
{
   struct SSHfile *ch, *nextch, **pp;

   if (sshf == NULL)
      return;

   if (sshf->sfile != NULL) {
      sftp_close(sshf->sfile);
      sshf->sfile = NULL;
      }
   if (sshf->sdir != NULL) {
      sftp_closedir(sshf->sdir);
      sshf->sdir = NULL;
      }

   if (sshf->chan != NULL) {
      ssh_chan_release(sshf, sshf->chan, 1);
      sshf->chan = NULL;
      }

   if (sshf->parent != NULL) {
      /* a channel: unlink from its session owner */
      for (pp = &sshf->parent->children; *pp != NULL; pp = &(*pp)->next)
         if (*pp == sshf) {
            *pp = sshf->next;
            break;
            }
      }
   else if (sshf->sess != NULL) {
      /*
       * Session owner: invalidate every remaining channel.  Unicon-level
       * b_file handles stay alive until their own close(), but the
       * closed flag and cleared queue make them unusable immediately
       * (no dangling libssh objects, no readable leftovers).
       */
      for (ch = sshf->children; ch != NULL; ch = nextch) {
         nextch = ch->next;
         if (ch->sfile != NULL) {
            sftp_close(ch->sfile);
            ch->sfile = NULL;
            }
         if (ch->sdir != NULL) {
            sftp_closedir(ch->sdir);
            ch->sdir = NULL;
            }
         if (ch->chan != NULL) {
            ssh_chan_release(ch, ch->chan, 1);
            ch->chan = NULL;
            }
         ch->sftp = NULL;               /* owned here, freed below */
         ch->sess = NULL;
         ch->parent = NULL;
         ch->next = NULL;
         ch->closed = 1;
         ssh_clear_file_state(ch);
         }
      sshf->children = NULL;
      if (sshf->sftp != NULL) {
         sftp_free(sshf->sftp);
         sshf->sftp = NULL;
         }
      ssh_disconnect(sshf->sess);
      ssh_free(sshf->sess);
      sshf->sess = NULL;
      }

   ssh_free_file_state(sshf);
}

/*
 * ssh_file_write() - write all n bytes to an SSH channel or SFTP file.
 * Retries short writes.  Returns n on success, or -1 with &errortext set.
 */
word ssh_file_write(struct SSHfile *sshf, char *s, word n)
{
   word total = 0, chunk;
   char buf[WriteCopySize], *p;
   int rc;

   if (sshf == NULL || sshf->closed) {
      set_errortext(1334);
      return -1;
      }
   if (n == 0)
      return 0;
   if (sshf->sfile != NULL) {
      if (sshf->rpos < sshf->rlen &&
          ssh_sftp_seek(sshf, ssh_sftp_tell(sshf)) < 0) {
         set_ssh_errortext(sshf->sess, 1335);
         return -1;
         }
      if ((p = write_hold(buf, s, n)) != NULL)
         s = p;
      while (total < n) {
         /*
          * Servers drop SFTP packets past their own limit (256 KB for
          * OpenSSH), ending the session, and libssh does not split a
          * large write itself.  32 KB is the size every server takes.
          */
         chunk = n - total;
         if (chunk > SSH_SFTP_MAX)
            chunk = SSH_SFTP_MAX;
         rc = sftp_write(sshf->sfile, s + total, (size_t)chunk);
         if (rc < 0) {
            write_release(buf, p);
            set_ssh_errortext(sshf->sess, 1335);
            return -1;
            }
         if (rc == 0) {
            write_release(buf, p);
            set_ssh_errortext(sshf->sess, 1335);
            return -1;
            }
         total += rc;
         }
      write_release(buf, p);
      sshf->byteswritten += n;
      return n;
      }
   if (sshf->chan == NULL) {
      set_errortext(1334);
      return -1;
      }
   if ((p = write_hold(buf, s, n)) != NULL)
      s = p;
   while (total < n) {
      chunk = n - total;
      if (chunk > MaxSend)
         chunk = MaxSend;
      rc = ssh_channel_write(sshf->chan, s + total, (uint32_t)chunk);
      if (rc == SSH_ERROR) {
         write_release(buf, p);
         set_ssh_errortext(sshf->sess, 1334);
         return -1;
         }
      if (rc == 0) {
         write_release(buf, p);
         set_ssh_errortext(sshf->sess, 1334);
         return -1;
         }
      total += rc;
      }
   write_release(buf, p);
   sshf->byteswritten += n;
   return n;
}

/*
 * ssh_getstrg() - sock_getstrg() equivalent for SSH channels: read a
 * line of at most maxi characters into buf.  Returns the length not
 * counting the newline, -1 on EOF, -3 on error.  Like sock_getstrg(),
 * the newline is delivered separately as a one-character read; libssh
 * has no MSG_PEEK, so a seen-but-unconsumed newline is remembered in
 * nl_pending instead of being left in a kernel buffer.
 */
int ssh_getstrg(char *buf, int maxi, struct SSHfile *sshf)
{
   int i = 0, n;
   char c;

   /*
    * Called under DEC_NARTHREADS.  On error return -3 without setting
    * &errortext (alcstr is unsafe here); the caller re-registers and
    * then calls set_ssh_errortext.
    */
   if (sshf == NULL || sshf->closed ||
       (sshf->chan == NULL && sshf->sfile == NULL && sshf->q_stdout == 0))
      return -3;
   if (sshf->nl_pending) {
      sshf->nl_pending = 0;
      buf[0] = '\n';
      return 1;
      }
   while (i < maxi) {
      n = ssh_chan_read(sshf, &c, 1, 1);
      if (n == 0)                       /* EOF */
         return (i > 0) ? i : -1;
      if (n < 0)                        /* error; caller sets &errortext */
         return -3;
      if (c == '\n') {
         if (i == 0) {
            buf[0] = '\n';
            return 1;
            }
         sshf->nl_pending = 1;
         return i;
         }
      buf[i++] = c;
      }
   return i;
}

/*
 * create_ssh_channel() - open another channel on an existing session,
 * reusing the transport and authentication.  Trailing open() arguments
 * are name=value attributes: with cmd= the channel is a one-shot exec
 * channel, otherwise an interactive shell on a pty.  The new SSHfile
 * is linked into the session owner's children list so that closing
 * the session closes it too.
 * On failure sets &errortext and returns NULL.
 */
struct SSHfile *create_ssh_channel(struct SSHfile *sf, dptr attr, int n)
{
   tended char *tmps;
   char *name, *val;                    /* both point into copies[a].s */
   char *cmd = NULL;
   char *term = NULL;
   struct ssh_attr *copies;
   struct SSHfile *owner, *sshf;
   ssh_channel chan = NULL;
   int a;
   C_integer pty_cols = 0, pty_rows = 0;
   char *envbuf = NULL;                 /* env= values, see ssh_env_add() */
   size_t envlen = 0;

   /* resolve to the session owner: opening on a channel opens a sibling */
   owner = (sf->parent != NULL) ? sf->parent : sf;
   if (owner->sess == NULL) {
      set_errortext(1334);
      return NULL;
      }
   copies = ssh_attr_alloc(n);
   if (copies == NULL) {
      set_errortext(1334);
      return NULL;
      }

   for (a = 0; a < n; a++) {
      if (is:null(attr[a])) {
         attr[a] = emptystr;
         continue;
         }
      if (!cnv:C_string(attr[a], tmps)) {
         set_errortext(1331);
         goto attr_fail;
         }
      /*
       * Mode-only tokens ("hc", "w", ...) carry no '=' and are
       * handled by the caller's mode scan.
       */
      if (strchr(tmps, '=') == NULL)
         continue;
      /* a value may itself end in '=' (env=NAME=, a base64 password) */
      if (strlen(tmps) < 3 || tmps[0] == '=') {
         set_errortext_with_val(1331, tmps);
         goto attr_fail;
         }
      if ((copies[a].s = strdup(tmps)) == NULL) {
         set_errortext(1334);
         goto attr_fail;
         }
      copies[a].n = strlen(tmps) + 1;
      name = copies[a].s;
      val = strchr(name, '=');
      *val = '\0';
      val++;
      if (strlen(val) == 0) {
         set_errortext_with_val(1331, name);
         goto attr_fail;
         }
      if (strcasecmp(name, "cmd") == 0)
         cmd = val;
      else if (strcasecmp(name, "env") == 0) {
         if (ssh_env_add(&envbuf, &envlen, val) < 0) {
            set_errortext_with_val(1331, "env");
            goto attr_fail;
            }
         }
      else if (strcasecmp(name, "term") == 0)
         term = val;
      else if (strcasecmp(name, "cols") == 0 || strcasecmp(name, "rows") == 0) {
         if (!ssh_pty_dim(val, (tolower((unsigned char)name[0]) == 'c')
                            ? &pty_cols : &pty_rows)) {
            set_errortext_with_val(1331, name);
            goto attr_fail;
            }
         }
      else {
         set_errortext_with_val(1331, name);
         goto attr_fail;
         }
      }

   sshf = malloc(sizeof(struct SSHfile));
   if (sshf == NULL) {
      set_errortext(1334);
      goto attr_fail;
      }
   memset(sshf, 0, sizeof(struct SSHfile));

   DEC_NARTHREADS;
   chan = ssh_channel_new(owner->sess);
   if (chan == NULL)
      goto chan_fail;
   if (ssh_chan_register_callbacks(sshf, chan) < 0)
      goto chan_fail;
   if (ssh_channel_open_session(chan) != SSH_OK)
      goto chan_fail;
   ssh_chan_request_envs(chan, envbuf, envlen);
   if (cmd != NULL) {
      if (ssh_channel_request_exec(chan, cmd) != SSH_OK)
         goto chan_fail;
      }
   else {
      if (ssh_request_interactive_pty(sshf, chan, term,
                                      (int)pty_cols, (int)pty_rows) != SSH_OK)
         goto chan_fail;
      if (ssh_channel_request_shell(chan) != SSH_OK)
         goto chan_fail;
      sshf->shell = 1;
      }
   INC_NARTHREADS_CONTROLLED;

   sshf->sess = owner->sess;
   sshf->chan = chan;
   sshf->parent = owner;
   sshf->next = owner->children;
   owner->children = sshf;
   free(envbuf);
   ssh_attr_free(copies, n);
   return sshf;

chan_fail:
   INC_NARTHREADS_CONTROLLED;
   set_ssh_errortext(owner->sess, 1334);
   ssh_chan_release(sshf, chan, 0);
   ssh_free_file_state(sshf);
   free(envbuf);
   ssh_attr_free(copies, n);
   return NULL;

attr_fail:
   free(envbuf);
   ssh_attr_free(copies, n);
   return NULL;
}

/*
 * ssh_owner_sftp() - lazily create (once) the session's shared sftp
 * subsystem, returning it or NULL with &errortext set.
 */
static sftp_session ssh_owner_sftp(struct SSHfile *owner)
{
   sftp_session sftp;

   if (owner->sftp != NULL)
      return owner->sftp;
   sftp = sftp_new(owner->sess);
   if (sftp == NULL) {
      set_ssh_errortext(owner->sess, 1335);
      return NULL;
      }
   if (sftp_init(sftp) != SSH_OK) {
      set_ssh_errortext(owner->sess, 1335);
      sftp_free(sftp);
      return NULL;
      }
   owner->sftp = sftp;
   return sftp;
}

/*
 * create_sftp_file() - open a remote path over SFTP on an existing
 * session.  Recognizes attributes path= (required), and the same r/w/a
 * intent already parsed into status.  If the path is a directory, opens
 * it for listing and sets *isdir; otherwise opens a regular file.
 * as_owner != 0 attaches the SFTP handle to sf itself (open(host,"hs"))
 * rather than allocating a child.  On failure sets &errortext and
 * returns NULL; as_owner failures leave sf for the caller to close.
 */
struct SSHfile *create_sftp_file(struct SSHfile *sf, dptr attr, int n,
                                 int status, int *isdir, int as_owner)
{
   tended char *tmps;
   char *name, *val, *path = NULL;      /* path: malloc'd, freed on every exit */
   struct SSHfile *owner, *sshf;
   sftp_session sftp;
   sftp_attributes at;
   int a, accesstype;

   *isdir = 0;
   owner = (sf->parent != NULL) ? sf->parent : sf;
   if (owner->sess == NULL) {
      set_errortext(1334);
      return NULL;
      }

   for (a = 0; a < n; a++) {
      if (is:null(attr[a])) {
         attr[a] = emptystr;
         continue;
         }
      /* open(host,"hs") shares its list with the session's attributes */
      if (as_owner && is:file(attr[a]))
         continue;
      if (!cnv:C_string(attr[a], tmps)) {
         set_errortext(1331);
         goto sftp_fail;
         }
      /*
       * Mode-only tokens ("hs", "w", "r", "a", "b", ...) carry no '='
       * and are handled by the caller's mode scan.
       */
      if (strchr(tmps, '=') == NULL)
         continue;
      if (tmps[0] == '=' || tmps[strlen(tmps)-1] == '=') {
         set_errortext_with_val(1331, tmps);
         goto sftp_fail;
         }
      if ((name = strdup(tmps)) == NULL) {
         set_errortext(1335);
         goto sftp_fail;
         }
      val = strchr(name, '=');
      *val = '\0';
      val++;
      if (strcasecmp(name, "path") != 0) {
         if (as_owner) {                /* checked by create_ssh_session() */
            free(name);
            continue;
            }
         set_errortext_with_val(1331, name);
         free(name);
         goto sftp_fail;
         }
      /* keep the whole copy; path is its value part */
      memmove(name, val, strlen(val) + 1);
      free(path);
      path = name;
      }
   if (path == NULL) {
      set_errortext(1335);
      goto sftp_fail;
      }

   sftp = ssh_owner_sftp(owner);
   if (sftp == NULL)
      goto sftp_fail;                   /* &errortext already set */

   if (as_owner)
      sshf = owner;
   else {
      sshf = malloc(sizeof(struct SSHfile));
      if (sshf == NULL) {
         set_errortext(1335);
         goto sftp_fail;
         }
      memset(sshf, 0, sizeof(struct SSHfile));
      sshf->sess = owner->sess;
      sshf->sftp = sftp;
      sshf->parent = owner;
      }

   DEC_NARTHREADS;
   at = sftp_stat(sftp, path);
   if (at != NULL && at->type == SSH_FILEXFER_TYPE_DIRECTORY) {
      sftp_attributes_free(at);
      sshf->sdir = sftp_opendir(sftp, path);
      INC_NARTHREADS_CONTROLLED;
      if (sshf->sdir == NULL) {
         set_ssh_errortext(owner->sess, 1335);
         if (!as_owner)
            free(sshf);
         goto sftp_fail;
         }
      *isdir = 1;
      }
   else {
      if (at != NULL)
         sftp_attributes_free(at);
      if (status & Fs_Append)
         accesstype = O_WRONLY | O_CREAT | O_APPEND;
      else if ((status & Fs_Write) && (status & Fs_Read))
         accesstype = O_RDWR | O_CREAT;
      else if (status & Fs_Write)
         accesstype = O_WRONLY | O_CREAT | O_TRUNC;
      else
         accesstype = O_RDONLY;
      sshf->sfile = sftp_open(sftp, path, accesstype, 0644);
      INC_NARTHREADS_CONTROLLED;
      if (sshf->sfile == NULL) {
         set_ssh_errortext(owner->sess, 1335);
         if (!as_owner)
            free(sshf);
         goto sftp_fail;
         }
      }

   if (!as_owner) {
      sshf->next = owner->children;
      owner->children = sshf;
      }
   free(path);
   return sshf;

sftp_fail:
   free(path);
   return NULL;
}

/*
 * ssh_sftp_readdir() - copy the next directory entry name into buf,
 * returning its length, or -1 at end of directory / on error (with
 * &errortext set only on a real error).
 */
int ssh_sftp_readdir(struct SSHfile *sshf, char *buf, int maxi)
{
   sftp_attributes at;
   int len;

   if (sshf->sdir == NULL) {
      set_errortext(1335);
      return -1;
      }
   DEC_NARTHREADS;
   at = sftp_readdir(sshf->sftp, sshf->sdir);
   INC_NARTHREADS_CONTROLLED;
   if (at == NULL) {
      if (!sftp_dir_eof(sshf->sdir))
         set_ssh_errortext(sshf->sess, 1335);
      return -1;
      }
   len = (at->name != NULL) ? (int)strlen(at->name) : 0;
   if (len > maxi)
      len = maxi;
   if (len > 0)
      memcpy(buf, at->name, len);
   sftp_attributes_free(at);
   return len;
}

/*
 * sftp2rec() - populate a posix_stat record from SFTP attributes.
 * Fields the server did not send (SFTP attribute coverage is
 * protocol-version dependent) are left null rather than reported as
 * zero, so callers can tell "absent" from "genuinely zero".
 */
static void sftp2rec(sftp_attributes at, struct descrip *dp,
                     struct b_record **rp)
{
   int i;
   char mode[12];

   dp->dword = D_Record;
   dp->vword.bptr = (union block *)(*rp);

   for (i = 0; i < 14; i++)
      (*rp)->fields[i] = nulldesc;

   /* size (field 7) */
   if (at->flags & SSH_FILEXFER_ATTR_SIZE) {
      (*rp)->fields[7].dword = D_Integer;
      IntVal((*rp)->fields[7]) = (word)at->size;
      }
   /* uid/gid (fields 4,5) */
   if (at->flags & SSH_FILEXFER_ATTR_UIDGID) {
      if (at->owner != NULL) {
         Protect(StrLoc((*rp)->fields[4]) = alcstr(at->owner, strlen(at->owner)),
                 fatalerr(0,NULL));
         SetStrLen((*rp)->fields[4], strlen(at->owner));
         }
      else {
         char b[32];
         snprintf(b, sizeof(b), "%lu", (unsigned long)at->uid);
         Protect(StrLoc((*rp)->fields[4]) = alcstr(b, strlen(b)), fatalerr(0,NULL));
         SetStrLen((*rp)->fields[4], strlen(b));
         }
      if (at->group != NULL) {
         Protect(StrLoc((*rp)->fields[5]) = alcstr(at->group, strlen(at->group)),
                 fatalerr(0,NULL));
         SetStrLen((*rp)->fields[5], strlen(at->group));
         }
      else {
         char b[32];
         snprintf(b, sizeof(b), "%lu", (unsigned long)at->gid);
         Protect(StrLoc((*rp)->fields[5]) = alcstr(b, strlen(b)), fatalerr(0,NULL));
         SetStrLen((*rp)->fields[5], strlen(b));
         }
      }
   /* times (fields 8,9,10): SFTP carries atime/mtime; no ctime */
   if (at->flags & SSH_FILEXFER_ATTR_ACMODTIME) {
      (*rp)->fields[8].dword = D_Integer;
      IntVal((*rp)->fields[8]) = (word)at->atime;
      (*rp)->fields[9].dword = D_Integer;
      IntVal((*rp)->fields[9]) = (word)at->mtime;
      }
   /* permissions -> mode string (field 2) */
   if (at->flags & SSH_FILEXFER_ATTR_PERMISSIONS) {
      uint32_t m = at->permissions;
      strcpy(mode, "----------");
      switch (at->type) {
         case SSH_FILEXFER_TYPE_DIRECTORY: mode[0] = 'd'; break;
         case SSH_FILEXFER_TYPE_SYMLINK:   mode[0] = 'l'; break;
         case SSH_FILEXFER_TYPE_SPECIAL:   mode[0] = 'c'; break;
         default: break;
         }
      if (m & 0400) mode[1] = 'r';
      if (m & 0200) mode[2] = 'w';
      if (m & 0100) mode[3] = 'x';
      if (m & 040)  mode[4] = 'r';
      if (m & 020)  mode[5] = 'w';
      if (m & 010)  mode[6] = 'x';
      if (m & 04)   mode[7] = 'r';
      if (m & 02)   mode[8] = 'w';
      if (m & 01)   mode[9] = 'x';
      Protect(StrLoc((*rp)->fields[2]) = alcstr(mode, 10), fatalerr(0,NULL));
      SetStrLen((*rp)->fields[2], 10);
      }
}

/*
 * ssh_sftp_stat_rec() - stat a remote path (use_fstat==0, path given)
 * or an already-open sftp file (use_fstat==1, sf is the file), filling
 * a freshly allocated posix_stat record.  Returns 1 on success, 0 on
 * failure with &errortext set.
 */
int ssh_sftp_stat_rec(struct SSHfile *sf, char *path, int use_fstat,
                      struct descrip *dp, struct b_record **rp)
{
   struct SSHfile *owner;
   sftp_session sftp;
   sftp_attributes at;

   owner = (sf->parent != NULL) ? sf->parent : sf;
   if (use_fstat) {
      if (sf->sfile == NULL) {
         set_errortext(1335);
         return 0;
         }
      sftp = sf->sftp;
      DEC_NARTHREADS;
      at = sftp_fstat(sf->sfile);
      INC_NARTHREADS_CONTROLLED;
      }
   else {
      sftp = ssh_owner_sftp(owner);
      if (sftp == NULL)
         return 0;
      DEC_NARTHREADS;
      at = sftp_stat(sftp, path);
      INC_NARTHREADS_CONTROLLED;
      }
   if (at == NULL) {
      set_ssh_errortext(owner->sess, 1335);
      return 0;
      }
   sftp2rec(at, dp, rp);
   sftp_attributes_free(at);
   return 1;
}

/*
 * ssh_sftp_unlink() / ssh_sftp_rename() - metadata verbs, returning 0
 * on success or -1 with &errortext set.
 */
int ssh_sftp_unlink(struct SSHfile *sf, char *path)
{
   struct SSHfile *owner = (sf->parent != NULL) ? sf->parent : sf;
   sftp_session sftp = ssh_owner_sftp(owner);
   int rc;

   if (sftp == NULL)
      return -1;
   DEC_NARTHREADS;
   rc = sftp_unlink(sftp, path);
   INC_NARTHREADS_CONTROLLED;
   if (rc != SSH_OK) {
      set_ssh_errortext(owner->sess, 1335);
      return -1;
      }
   return 0;
}

int ssh_sftp_rename(struct SSHfile *sf, char *from, char *to)
{
   struct SSHfile *owner = (sf->parent != NULL) ? sf->parent : sf;
   sftp_session sftp = ssh_owner_sftp(owner);
   int rc;

   if (sftp == NULL)
      return -1;
   DEC_NARTHREADS;
   rc = sftp_rename(sftp, from, to);
   INC_NARTHREADS_CONTROLLED;
   if (rc != SSH_OK) {
      set_ssh_errortext(owner->sess, 1335);
      return -1;
      }
   return 0;
}
#endif                                  /* HAVE_LIBSSH */


#if !NT
dptr make_pwd(struct passwd *pw, dptr result)
{
   tended struct b_record *rp;
   dptr constr;
   int nfields;

   if (!(constr = rec_structor("posix_passwd")))
      return 0;

   nfields = (int) ((struct b_proc *)BlkLoc(*constr))->nfields;
   rp = alcrecd(nfields, BlkLoc(*constr));

   result->dword = D_Record;
   result->vword.bptr = (union block *)rp;
   String(rp->fields[0], pw->pw_name);
   String(rp->fields[1], pw->pw_passwd);
   rp->fields[2].dword = rp->fields[3].dword = D_Integer;
   IntVal(rp->fields[2]) = pw->pw_uid;
   IntVal(rp->fields[3]) = pw->pw_gid;
   String(rp->fields[4], pw->pw_gecos);
   String(rp->fields[5], pw->pw_dir);
   String(rp->fields[6], pw->pw_shell);
   return result;
}
#endif                                  /* !NT */

#if NT
/*
 * Synthetic posix_passwd for getpw(name) when name matches the logged-in user
 * (see fxposix.ri getpw). There is no /etc/passwd on Windows.
 */
dptr make_pwd_nt(char *name, C_integer uid, C_integer gid, dptr result)
{
   tended struct b_record *rp;
   dptr constr;
   int nfields;
   static char emptystr[] = "";
   char *dir, *sh;

   if (!(constr = rec_structor("posix_passwd")))
      return 0;

   nfields = (int) ((struct b_proc *)BlkLoc(*constr))->nfields;
   rp = alcrecd(nfields, BlkLoc(*constr));

   result->dword = D_Record;
   result->vword.bptr = (union block *)rp;
   String(rp->fields[0], name);
   String(rp->fields[1], "x");
   rp->fields[2].dword = rp->fields[3].dword = D_Integer;
   IntVal(rp->fields[2]) = uid;
   IntVal(rp->fields[3]) = gid;
   String(rp->fields[4], emptystr);
   dir = getenv("USERPROFILE");
   if (!dir || !*dir)
      dir = (char *)emptystr;
   String(rp->fields[5], dir);
   sh = getenv("ComSpec");
   if (!sh || !*sh)
      sh = (char *)emptystr;
   String(rp->fields[6], sh);
   return result;
}
#endif                                  /* NT */

void catstrs(char **ptrs, dptr d)
{
   int nmem = 0, i, n;
   char *p;
   CURTSTATE();

   while (ptrs[nmem])
      nmem++;

   StrLoc(*d) = p = alcstr(NULL, nmem*9);

   for (i = 0; i < nmem; i++) {
      char *q = ptrs[i];
      while ((*p = *q++))
         p++;
      *p++ = ',';
   }
   if (nmem > 0)
      *--p = 0;

   SetStrLen(*d, DiffPtrs(p,StrLoc(*d)));
   n = DiffPtrs(p,strfree);             /* note the deallocation */
   EVStrAlc(n);
   strtotal += n;
   strfree = p;                         /* give back unused space */
}

#if !NT
dptr make_group(struct group *gr, dptr result)
{
   struct b_record *rp;
   dptr constr;
   int nfields;

   if (!(constr = rec_structor("posix_group")))
      return 0;

   nfields = (int) ((struct b_proc *)BlkLoc(*constr))->nfields;
   rp = alcrecd(nfields, BlkLoc(*constr));

   result->dword = D_Record;
   result->vword.bptr = (union block *)rp;
   String(rp->fields[0], gr->gr_name);
   String(rp->fields[1], gr->gr_passwd);
   rp->fields[2].dword = D_Integer;
   IntVal(rp->fields[2]) = gr->gr_gid;

   catstrs(gr->gr_mem, &rp->fields[3]);
   return result;
}
#endif                                  /* !NT */

dptr make_serv(struct servent *s, dptr result)
{
   struct b_record *rp;
   dptr constr;
   int nfields;

   if (!(constr = rec_structor("posix_servent")))
      return 0;

   nfields = (int) ((struct b_proc *)BlkLoc(*constr))->nfields;
   rp = alcrecd(nfields, BlkLoc(*constr));

   result->dword = D_Record;
   result->vword.bptr = (union block *)rp;

   String(rp->fields[0], s->s_name);
   catstrs(s->s_aliases, &rp->fields[1]);
   rp->fields[2].dword = D_Integer;
   IntVal(rp->fields[2]) = ntohs((short)s->s_port);
   String(rp->fields[3], s->s_proto);

   return result;
}

#ifdef HAVE_GETADDRINFO

dptr make_host_from_addrinfo(char *name, struct addrinfo *res0,  dptr result)
{
   struct b_record *rp;
   dptr constr;
   int nfields;
   int len = 0, n;
   char *p;

   struct addrinfo *res;
   CURTSTATE();

   if (!(constr = rec_structor("posix_hostent")))
     return 0;

   nfields = (int) ((struct b_proc *)BlkLoc(*constr))->nfields;
   rp = alcrecd(nfields, BlkLoc(*constr));

   result->dword = D_Record;
   result->vword.bptr = (union block *)rp;

   if (res0->ai_canonname) {
      String(rp->fields[0], res0->ai_canonname);
      }
   else {
      String(rp->fields[0], name);
      }

   String(rp->fields[1], name);

   /* Retrieve each address and print out the hex bytes */

   for(res = res0; res != NULL ; res = res->ai_next) {
       len += res->ai_addrlen;
   }

   StrLoc(rp->fields[2]) = p = alcstr(NULL, len);

   for(res = res0; res != NULL ; res = res->ai_next) {
      char ipstrbuf[64];
      int ipbuflen = 64;
      int a;

    switch (res->ai_family) {
            case AF_INET:
                a = ntohl(((struct sockaddr_in *) res->ai_addr)->sin_addr.s_addr);
                sprintf(p, "%u.%u.%u.%u,", (a & 0xff000000) >> 24,
                        (a & 0xff0000) >> 16, (a & 0xff00)>>8, a & 0xff);

                while(*p) p++;
                break;

            case AF_INET6:
#if NT

                /*
                 * The buffer length is changed by each call to
                 * WSAAddresstoString, So we need to set it for each
                 * iteration through the loop for safety
                 */

                ipbuflen = 46;
                if (WSAAddressToString(((LPSOCKADDR) res->ai_addr),
                    (DWORD) res->ai_addrlen, NULL,
                    ipstrbuf, (LPDWORD) &ipbuflen)!=0)
                    ipstrbuf[0]='\0';
#else
                if (inet_ntop(AF_INET6, (void *)
                   &(((struct sockaddr_in6 *) res->ai_addr)->sin6_addr.s6_addr),
                   ipstrbuf, ipbuflen) == NULL)
                   ipstrbuf[0]='\0';
#endif

                sprintf(p, "%s,", ipstrbuf);

                while(*p) p++;
                break;

            default:
                /*printf("Other %ld\n", res->ai_family);*/
                break;
        }
/*
 *   Not Yet used! left here for possible expansions in the future.
 *
        printf("\tSocket type: ");
        switch (res->ai_socktype) {
            case 0:
                printf("Unspecified\n");
                break;
            case SOCK_STREAM:
                printf("SOCK_STREAM (stream)\n");
                break;
            case SOCK_DGRAM:
                printf("SOCK_DGRAM (datagram) \n");
                break;
            case SOCK_RAW:
                printf("SOCK_RAW (raw) \n");
                break;
            case SOCK_RDM:
                printf("SOCK_RDM (reliable message datagram)\n");
                break;
            case SOCK_SEQPACKET:
                printf("SOCK_SEQPACKET (pseudo-stream packet)\n");
                break;
            default:
                printf("Other %ld\n", res->ai_socktype);
                break;
        }
        printf("\tProtocol: ");
        switch (res->ai_protocol) {
            case 0:
                printf("Unspecified\n");
                break;
            case IPPROTO_TCP:
                printf("IPPROTO_TCP (TCP)\n");
                break;
            case IPPROTO_UDP:
                printf("IPPROTO_UDP (UDP) \n");
                break;
            default:
                printf("Other %ld\n", res->ai_protocol);
                break;
        }
*/
     }

   *--p = 0;
   SetStrLen(rp->fields[2], DiffPtrs(p,StrLoc(rp->fields[2])));
   n = DiffPtrs(p,strfree);             /* note the deallocation */
   EVStrAlc(n);
   strtotal += n;
   strfree = p;                         /* give back unused space */

   return result;
}
#endif                                  /* HAVE_GETADDRINFO */

dptr make_host(struct hostent *hs,  dptr result)
{
   struct b_record *rp;
   dptr constr;
   int nfields;
   int nmem = 0, i, n;
   unsigned int *addr;
   char *p;
   CURTSTATE();

   if (!(constr = rec_structor("posix_hostent")))
     return 0;

   nfields = (int) ((struct b_proc *)BlkLoc(*constr))->nfields;
   rp = alcrecd(nfields, BlkLoc(*constr));

   result->dword = D_Record;
   result->vword.bptr = (union block *)rp;

   String(rp->fields[0], hs->h_name);
   catstrs(hs->h_aliases, &rp->fields[1]);

   while (hs->h_addr_list[nmem])
      nmem++;

   StrLoc(rp->fields[2]) = p = alcstr(NULL, nmem*16);

   addr = (unsigned int *) hs->h_addr_list[0];
   for (i = 0; i < nmem; i++) {
      int a = ntohl(*addr);
      sprintf(p, "%d.%d.%d.%d,", (a & 0xff000000) >> 24,
              (a & 0xff0000) >> 16, (a & 0xff00)>>8, a & 0xff);
      while(*p) p++;
      addr++;
   }
   *--p = 0;

   SetStrLen(rp->fields[2], DiffPtrs(p,StrLoc(rp->fields[2])));
   n = DiffPtrs(p,strfree);             /* note the deallocation */
   EVStrAlc(n);
   strtotal += n;
   strfree = p;                         /* give back unused space */

   return result;
}

/*
 * Calling Icon from C
 */

/*
 * calliconproc_into(proc, args, nargs, result) calls proc with nargs
 *  arguments and puts its result, not dereferenced, in *result, which the
 *  caller tends.  It returns result, or NULL if proc failed.  Two threads
 *  can be in it at once; calliconproc() returns a pointer that, under
 *  iconc, the next call overwrites.
 */
#if COMPILER
dptr calliconproc_into(struct descrip p, dptr args, int nargs, dptr result)
{
   int i;
   struct descrip *cargs = calloc(nargs+1, sizeof(struct descrip));
   cargs[0] = p;
   for (i = 0; i < nargs; i++) cargs[i+1] = args[i];
   i = invoke(nargs+1, cargs , result , (continuation)NULL);
   free(cargs);
   if (i == -2) /* success */
      return result;
   return NULL; /* failure */
}

dptr calliconproc(struct descrip p, dptr args, int nargs)
{
   static struct descrip rv;
   return calliconproc_into(p, args, nargs, &rv);
}
#else                                   /* COMPILER */

/*
 * No provision for resumption.  The instructions are this call's own, so
 * that the procedure can call C that calls Icon again.
 */
dptr calliconproc(struct descrip proc, dptr args, int nargs)
{
   int i, off, retval;
   inst saved_ipc;
   word *saved_sp;
   inst wp;
   dptr dp, ret = NULL;
   dptr saved_xargp;
   word saved_xnargs, saved_lastop;
   word callbuf[100], *callproc = callbuf;
   CURTSTATE_AND_CE();

   /*
    * Each argument takes one instruction of at most two words.  In the
    * library, a call that an error ends at its boundary frees the
    * memory (embed_callmem()).
    */
   if (nargs > 40 &&
#ifdef UniconLibrary
       (callproc = embed_callmem((nargs + 10) * 3 * sizeof(word))) == NULL)
#else                                   /* UniconLibrary */
       (callproc = malloc((nargs + 10) * 3 * sizeof(word))) == NULL)
#endif                                  /* UniconLibrary */
      fatalerr(305, NULL);

   saved_sp = sp;
   /* the caller's operation and arguments, for a traceback */
   saved_xargp = xargp;
   saved_xnargs = xnargs;
   saved_lastop = lastop;

#ifdef HP
   bcopy(&ipc, &saved_ipc, sizeof(ipc));
#else                                   /* HP */
   saved_ipc = ipc;
#endif                                  /* HP */

   wp.opnd = callproc;
   ipad(wp);  *wp.op++ = Op_Mark;   *wp.opnd++ = (2 + nargs+1)*2 * WordSize;
   ipad(wp);  *wp.op++ = Op_Copyd;  *wp.opnd++ = -(nargs+1);
   off = -nargs;
   for (i = 1; i < nargs+1; i++) {
      ipad(wp);
      *wp.op++ = Op_Copyd;
      *wp.opnd++ = off++;
   }
   ipad(wp);  *wp.op++ = Op_Invoke;  *wp.opnd++ =  nargs;
   *wp.op++ = Op_Eret;
   ipad(wp);
   *wp.op++ = Op_Trapret;
   ipad(wp);
   *wp.op++ = Op_Trapfail;

   dp = (dptr)(sp + 1);
   dp[0] = proc;
   for (i = 0; i < nargs; i++)
      dp[i+1] = args[i];

   sp += (nargs+1)*2;
   ipc.op = (int *)callproc;

#ifdef TSTATARG
   retval = interp(0, NULL, CURTSTATARG);
#else                                    /* TSTATARG */
   retval = interp(0, NULL);
#endif                                   /* TSTATARG */

   /* need to double-check all return codes from interp() */
   if ((retval != A_Resume) && (retval != A_Trapfail)) ret = (dptr)(sp-1);

#ifdef HP
   bcopy(&saved_ipc, &ipc, sizeof(ipc));
#else
   ipc = saved_ipc;
#endif
   sp = saved_sp;
   xargp = saved_xargp;
   xnargs = saved_xnargs;
   lastop = saved_lastop;

   if (callproc != callbuf)
#ifdef UniconLibrary
      embed_callfree(callproc);
#else                                   /* UniconLibrary */
      free(callproc);
#endif                                  /* UniconLibrary */
   return ret;
}

dptr calliconproc_into(struct descrip proc, dptr args, int nargs,
                       dptr result)
{
   dptr rp = calliconproc(proc, args, nargs);
   if (rp == NULL)
      return NULL;
   *result = *rp;
   return result;
}
#endif                                  /* !COMPILER */

/*
 * Signals and trapping
 *
 * signal_dispatcher() is the handler trap() installs with the OS.  It
 * may run between any two machine instructions of the interpreter, the
 * allocator or the collector, so it must not run Unicon code there.  For
 * a trapped signal it only marks the signal pending and sets ATTN_TRAP in
 * the program's attention word (traps_attention without MultiProgram).
 * The interpreter loop sees that at the next instruction boundary and
 * calls run_pending_traps(), which runs the Unicon handler, in whichever
 * of the program's threads gets there first.  A thread blocked in a
 * system call that the signal does not end runs it when the call
 * returns, unless another thread has run it by then.  Reads, and
 * syswrite(), wait first in poll(), which a signal does end, so their
 * handlers run at once (trap_fd_wait()).
 *
 * Like a POSIX pending signal, a signal that arrives again before its
 * handler has run is handled once.  A handler is not entered again for
 * its own signal while it runs; a signal that arrives meanwhile runs it
 * again after it returns.
 *
 * Code compiled by iconc has no instruction loop; it looks at the mark
 * in Poll(), which it runs before each line of source and at the top of
 * each loop.  The fault signals still call the handler from
 * signal_dispatcher(), because their handler cannot be put off:
 * returning to the faulting instruction would only raise the fault
 * again.  A concurrent build without C11 atomics calls it there too:
 * the marks would be plain ints written here and read by other
 * threads, and a signal could be lost.
 */

#ifndef MultiProgram
/* Systems don't have more than, oh, about 50 signals, eh? */
static struct descrip handlers[41];
static AtomicInt trap_pending[41];      /* set by signal_dispatcher() */
static int trap_running[41];            /* handler running, MTX_HANDLERS */
AtomicInt traps_attention;              /* polled by the interpreter */

void init_sighandlers()
{
   int i;
   for(i = 0; i < 41; i++)
      handlers[i] = nulldesc;
}
#else                                   /* MultiProgram */

void init_sighandlers(struct progstate *pstate)
{
   int i;
   for(i = 0; i < 41; i++) {
      pstate->Handlers[i] = nulldesc;
      ATOMIC_STORE(pstate->Trap_pending[i], 0);
      pstate->Trap_running[i] = 0;
      }
}
#endif                                  /* MultiProgram */

/*
 * How many trap() handlers are set, in all programs.  read_wait() polls
 * only while there is one.
 */
static AtomicInt traps_set;

struct descrip register_sig(int sig, struct descrip handler)
{
   struct descrip old;

#ifdef MultiProgram
   ATOMIC_STORE(curpstate->signal, 0);
   ATOMIC_AND(curpstate->attention, ~ATTN_SIGNAL);
#endif                                  /* MultiProgram */
   MUTEX_LOCKID(MTX_HANDLERS);
   old = handlers[sig];
   handlers[sig] = handler;
   if (is:null(old) && !is:null(handler))
      ATOMIC_STORE(traps_set, ATOMIC_LOAD(traps_set) + 1);
   else if (!is:null(old) && is:null(handler))
      ATOMIC_STORE(traps_set, ATOMIC_LOAD(traps_set) - 1);
   MUTEX_UNLOCKID(MTX_HANDLERS);
   return old;
}

/*
 * Have signal_dispatcher() handle signal sig.  A system call that the
 * signal interrupts is restarted, so a read goes on to get its data once
 * the handler has run.  signal() asks for that on Linux, the BSDs and
 * macOS but not everywhere.  Haiku does not restart a read even with
 * SA_RESTART, so longread(), getstrg() and u_read() read again after
 * EINTR.
 */
void trap_dispatch(int sig)
{
#if UNIX
   struct sigaction sa;

   memset(&sa, 0, sizeof(sa));
   sa.sa_handler = signal_dispatcher;
   sigemptyset(&sa.sa_mask);
   sa.sa_flags = SA_RESTART;
   sigaction(sig, &sa, NULL);
#else                                   /* UNIX */
   signal(sig, signal_dispatcher);
#endif                                  /* UNIX */
}

/*
 * Call the Unicon handler proc for signal sig.
 */
static void call_trap(struct descrip proc, int sig)
{
   char *p;
   struct descrip val;
   tended struct descrip result;

   p = si_i2s(signalnames, sig);
   MakeStr(p, strlen(p), &val);
   (void) calliconproc_into(proc, &val, 1, &result);
}

void signal_dispatcher(int sig)
{
   struct descrip proc;
   int saved_errno = errno;
#ifdef MultiProgram
   struct progstate *ps = curpstate;
#endif                                  /* MultiProgram */

   proc = handlers[sig];
#ifdef MultiProgram
   ATOMIC_STORE(curpstate->signal, 0);
   ATOMIC_AND(curpstate->attention, ~ATTN_SIGNAL);
#endif                                  /* MultiProgram */

   /*
    * proc is NULL if there is no signal handler for current signal.
    * How could we get a signal of a given type, if we didn't register
    * a handler for it?
    */
   if (is:null(proc)) {
#ifdef MultiProgram
      if ((!is:null(curpstate->eventmask)) &&
          Testb((word)ToAscii(E_Signal), curpstate->eventmask)) {
         /* if we are in the TP and it has no signal handling
          * report the signal back to its parent.  The signal number is
          * stored first; the bit publishes it to the interpreter loop.
          */
         ATOMIC_STORE(curpstate->signal, sig);
         ATOMIC_OR(curpstate->attention, ATTN_SIGNAL);
         errno = saved_errno;
         return;
         }
      else {
         /*
          * Child has no handler and parent does not want to deal with it.
          * Execute the default behavior for this signal.
          */
         signal(sig, SIG_DFL);
         raise(sig);
         errno = saved_errno;
         return;
         }
#else
      signal(sig, SIG_DFL);
      raise(sig);
      errno = saved_errno;
      return;
#endif                                  /* MultiProgram */
      }

   switch (sig) {
#ifdef SIGILL
   case SIGILL:
#endif                                  /* SIGILL */
#ifdef SIGBUS
   case SIGBUS:
#endif                                  /* SIGBUS */
   case SIGFPE: case SIGSEGV:
      break;
   default:
#if defined(Concurrent) && !defined(HAVE_C11_ATOMICS)
      /*
       * No atomic marks to share with the other threads.  Run the
       * handler below, as the compiler does.
       */
      break;
#else                                   /* Concurrent && !HAVE_C11_ATOMICS */
      /*
       * Leave the handler to the interpreter loop.  The pending mark is
       * stored before the bit that makes the loop look for it.
       */
#ifdef MultiProgram
      ATOMIC_STORE(ps->Trap_pending[sig], 1);
      ATOMIC_OR(ps->attention, ATTN_TRAP);
#else                                   /* MultiProgram */
      ATOMIC_STORE(trap_pending[sig], 1);
      ATOMIC_OR(traps_attention, 1);
#endif                                  /* MultiProgram */
      /* Restore signal just in case (for non-BSD systems) */
      trap_dispatch(sig);
      errno = saved_errno;
      return;
#endif                                  /* Concurrent && !HAVE_C11_ATOMICS */
      }

   call_trap(proc, sig);

   /* Restore signal just in case (for non-BSD systems) */
   trap_dispatch(sig);
   errno = saved_errno;
}

/*
 * Run the Unicon handlers of the signals signal_dispatcher() left
 * pending.  Called by the interpreter loop at an instruction boundary,
 * or by Poll() in compiled code, by whichever of the program's threads
 * gets there first.  The attention bit is cleared before the pending
 * marks are read, so a signal that arrives after a mark is read sets
 * the bit again and is seen at the next boundary.
 */
void run_pending_traps(void)
{
   int sig, again;
   struct descrip proc;
#ifdef MultiProgram
   struct progstate *ps = curpstate;
   AtomicInt *pending = ps->Trap_pending;
   int *running = ps->Trap_running;

   ATOMIC_AND(ps->attention, ~ATTN_TRAP);
#else                                   /* MultiProgram */
   AtomicInt *pending = trap_pending;
   int *running = trap_running;

   ATOMIC_AND(traps_attention, 0);
#endif                                  /* MultiProgram */
   /*
    * The clear is a read-modify-write: it reads the bit signal_dispatcher()
    * set after storing the mark, and the fence makes that mark visible.
    */
   ATOMIC_FENCE_ACQUIRE();

   for (sig = 1; sig < 41; sig++) {
      if (!ATOMIC_LOAD(pending[sig]))
         continue;
      MUTEX_LOCKID(MTX_HANDLERS);
      /*
       * A handler already running for sig, in this thread or another,
       * looks at the mark again when it returns.
       */
      if (running[sig] || !ATOMIC_LOAD(pending[sig])) {
         MUTEX_UNLOCKID(MTX_HANDLERS);
         continue;
         }
      running[sig] = 1;
      ATOMIC_STORE(pending[sig], 0);
      proc = handlers[sig];
      MUTEX_UNLOCKID(MTX_HANDLERS);

      /* trap(sig, &null) since the signal arrived drops it. */
      if (!is:null(proc)) {
#ifdef UniconLibrary
         embed_trap(sig, 1);
#endif                                  /* UniconLibrary */
         call_trap(proc, sig);
#ifdef UniconLibrary
         embed_trap(sig, 0);
#endif                                  /* UniconLibrary */
         }

      MUTEX_LOCKID(MTX_HANDLERS);
      running[sig] = 0;
      again = ATOMIC_LOAD(pending[sig]);
      MUTEX_UNLOCKID(MTX_HANDLERS);
      /*
       * The signal came again while the handler ran.  Run it again at
       * the next boundary, so the program still moves under a stream
       * of signals.
       */
      if (again)
#ifdef MultiProgram
         ATOMIC_OR(ps->attention, ATTN_TRAP);
#else                                   /* MultiProgram */
         ATOMIC_OR(traps_attention, 1);
#endif                                  /* MultiProgram */
      }
}

/*
 * Has a trapped signal come whose handler has not run yet?
 */
int trap_is_pending(void)
{
#ifdef MultiProgram
   return (ATOMIC_LOAD(curpstate->attention) & ATTN_TRAP) != 0;
#else                                   /* MultiProgram */
   return ATOMIC_LOAD(traps_attention) != 0;
#endif                                  /* MultiProgram */
}

#ifdef UniconLibrary
/*
 * trap_abandon - the trap() handler of sig, which run_pending_traps()
 *  started in this thread, was ended by an error or exit() that went
 *  back to a library call's boundary.  Let the signal's handler run
 *  again, at the next boundary if the signal came meanwhile.
 */
void trap_abandon(int sig)
{
   int again;
#ifdef MultiProgram
   struct progstate *ps = curpstate;
   AtomicInt *pending = ps->Trap_pending;
   int *running = ps->Trap_running;
#else                                   /* MultiProgram */
   AtomicInt *pending = trap_pending;
   int *running = trap_running;
#endif                                  /* MultiProgram */

   MUTEX_LOCKID(MTX_HANDLERS);
   running[sig] = 0;
   again = ATOMIC_LOAD(pending[sig]);
   MUTEX_UNLOCKID(MTX_HANDLERS);
   if (again)
#ifdef MultiProgram
      ATOMIC_OR(ps->attention, ATTN_TRAP);
#else                                   /* MultiProgram */
      ATOMIC_OR(traps_attention, 1);
#endif                                  /* MultiProgram */
}
#endif                                  /* UniconLibrary */

#if UNIX
/*
 * Does stdio hold bytes of fp that a read would take without a system
 * call?  Where the C library is not known, say yes, so the read goes
 * ahead as before.  The C compiler, not rtt, tests these: rtt does not
 * read the system headers that define them.  With glibc, flag 0x100
 * (_IO_IN_BACKUP) means ungetc() bytes are being read and the main
 * buffer may hold more; on the BSDs and macOS, _ub holds ungetc() bytes
 * while _ur keeps what is left of the buffer.  musl and Haiku have
 * __freadahead(), which counts ungetc() bytes too.  Android has it from
 * API level 34; a weak reference uses it where the device has it.
 */
#passthru #if defined(__GLIBC__)
#passthru #define StdioUnread(fp) ((fp)->_IO_read_ptr < (fp)->_IO_read_end || ((fp)->_flags & 0x100))
#passthru #elif defined(__APPLE__) || defined(__FreeBSD__)
#passthru #define StdioUnread(fp) ((fp)->_r > 0 || (fp)->_ub._base != NULL)
#passthru #elif defined(HAVE___FREADAHEAD)
#passthru size_t __freadahead(FILE *);
#passthru #define StdioUnread(fp) (__freadahead(fp) > 0)
#passthru #elif defined(__ANDROID__)
#passthru size_t __freadahead(FILE *) __attribute__((weak));
#passthru #define StdioUnread(fp) (!__freadahead || __freadahead(fp) > 0)
#passthru #else
#passthru #define StdioUnread(fp) 1
#passthru #endif

/*
 * Run the trap() handlers that are waiting, if any.  For a caller that
 * can run Unicon code: counted in, with no file lock held.
 */
void run_waiting_traps(void)
{
#ifdef MultiProgram
   if (ATOMIC_LOAD_ACQUIRE(curpstate->attention) & ATTN_TRAP)
#else                                   /* MultiProgram */
   if (ATOMIC_LOAD_ACQUIRE(traps_attention))
#endif                                  /* MultiProgram */
      run_pending_traps();
}

/*
 * Wait before a read or write on file f that might block, while a
 * trap() handler is set.  A trapped signal only marks its handler
 * pending; the interpreter runs it at the next instruction.  A blocked
 * read or write does not return for the signal (SA_RESTART restarts
 * it), so the handler would wait for the data, or for room to write.
 * poll() is never restarted, so waiting there first lets the handler
 * run now: here, counted in and with no file lock held by the caller.
 * Bytes already buffered for a read (stdio, a kept partial line, TLS)
 * mean no wait.  raw is set for reads that go to the descriptor
 * directly, past any stdio buffer.  With limit, the wait ends after
 * *limit milliseconds, and *limit is set to the time that is left.
 *
 * Returns 0 to go ahead, or -1 if a handler closed f.
 */
static int trap_fd_wait(dptr f, int raw, int events, long *limit)
{
   struct pollfd pfd;
   int status, fd, flags, r, e, ms;
   int in = (events == POLLIN);
   long long deadline = limit ? sock_now_ms() + *limit : 0;

   for (;;) {
      /* A handler run below may have closed f, then removed itself. */
      status = LOAD_FLAGS(BlkD(*f,File)->status);
      if (!(status & ((in ? Fs_Read : Fs_Write) | Fs_Socket)))
         return -1;                     /* closed */
      if (!ATOMIC_LOAD(traps_set))
         return 0;
      if (status & (Fs_Directory | Fs_Window
#ifdef Messaging
                    | Fs_Messaging
#endif                                  /* Messaging */
#if HAVE_LIBZ
                    | Fs_Compress
#endif                                  /* HAVE_LIBZ */
#ifdef Dbm
                    | Fs_Dbm
#endif                                  /* Dbm */
#if HAVE_LIBSSL
                    | Fs_Crypto
#endif                                  /* HAVE_LIBSSL */
#if HAVE_LIBSSH
                    | Fs_SSH
#endif                                  /* HAVE_LIBSSH */
                   ))
         return 0;                      /* (some are read under a lock) */
#ifdef MultiProgram
      if (ATOMIC_LOAD_ACQUIRE(curpstate->attention) & ATTN_TRAP)
#else                                   /* MultiProgram */
      if (ATOMIC_LOAD_ACQUIRE(traps_attention))
#endif                                  /* MultiProgram */
         {
         run_pending_traps();
         continue;
         }
#ifdef PseudoPty
      if (status & Fs_Pty)
         fd = BlkD(*f,File)->fd.pt->master_fd;
      else
#endif                                  /* PseudoPty */
      if (status & Fs_Socket) {
#if HAVE_LIBSSL
         if (status & Fs_Encrypt) {
            SSL *ssl;
            int pend = 0;
#ifdef Concurrent
            /* close() in another thread frees the SSL object */
            MUTEX_LOCKID_CONTROLLED(BlkD(*f,File)->mutexid);
#endif                                  /* Concurrent */
            ssl = (BlkD(*f,File)->status & Fs_Encrypt) ?
               BlkD(*f,File)->fd.ssl : NULL;
            if (ssl != NULL) {
               pend = in && SSL_has_pending(ssl);
               fd = SSL_get_fd(ssl);
               }
#ifdef Concurrent
            MUTEX_UNLOCKID(BlkD(*f,File)->mutexid);
#endif                                  /* Concurrent */
            if (ssl == NULL)
               continue;                /* closed: seen above */
            if (pend)
               return 0;
            }
         else
#endif                                  /* HAVE_LIBSSL */
            fd = BlkD(*f,File)->fd.fd;
         if (in && sock_pend_has(fd))
            return 0;
         }
      else {
         FILE *fp = BlkD(*f,File)->fd.fp;
         if (in && !raw && StdioUnread(fp))
            return 0;
         fd = fileno(fp);
         }
      /* A pty's descriptor is non-blocking; its reads wait in select(). */
      if (fd < 0 || (flags = fcntl(fd, F_GETFL, 0)) == -1 ||
          ((flags & O_NONBLOCK) && !(status & Fs_Pty)))
         return 0;
      ms = 1000;
      if (limit) {
         long long left = deadline - sock_now_ms();
         if (left <= 0) {
            *limit = 0;
            return 0;
            }
         if (left < ms)
            ms = (int)left;
         *limit = (long)left;
         }

      /*
       * Wake now and then to look for a handler that another thread
       * took the signal for, or one whose signal came just before the
       * poll.
       */
      pfd.fd = fd;
      pfd.events = events;
      pfd.revents = 0;
      DEC_NARTHREADS;
      r = poll(&pfd, 1, ms);
      e = errno;
      INC_NARTHREADS_CONTROLLED;
      if (r > 0 || (r < 0 && e != EINTR)) {
         if (limit) {
            long long left = deadline - sock_now_ms();
            *limit = left > 0 ? (long)left : 0;
            }
         return 0;                      /* the call reports any error */
         }
      }
}

int read_wait(dptr f, int raw, long *limit)
{
   return trap_fd_wait(f, raw, POLLIN, limit);
}

int write_wait(dptr f)
{
   return trap_fd_wait(f, 1, POLLOUT, NULL);
}
#endif                                  /* UNIX */

/*
 * Unbuffered low-level reads - perform exactly one read(2) except if
 * n is zero, in which case read as much as possible without blocking
 *
 * returns an allocated string. If EOF then returns 0.
 */
static dptr u_read_file(dptr f, int n, int fstatus, dptr d);

dptr u_read(dptr f, int n, int fstatus, dptr d)
{
#if HAVE_LIBSSL && defined(Concurrent)
   /*
    * close() in another thread frees a TLS socket's SSL object, and
    * OpenSSL does not allow two threads in one SSL object at once:
    * hold the file's lock for the whole read, as SSH reads do.  The
    * callers wait for input before a counted read, unlocked.
    */
   if ((fstatus & Fs_Socket) && (fstatus & Fs_Encrypt)) {
      word mtx = BlkD(*f,File)->mutexid;
      dptr rv;
      MUTEX_LOCKID_CONTROLLED(mtx);
      if (!(BlkD(*f,File)->status & Fs_Encrypt) ||
          BlkD(*f,File)->fd.ssl == NULL) {
         MUTEX_UNLOCKID(mtx);
         set_errortext(212);            /* closed meanwhile */
         return 0;
         }
      rv = u_read_file(f, n, fstatus, d);
      MUTEX_UNLOCKID(mtx);
      return rv;
      }
#endif                                  /* HAVE_LIBSSL && Concurrent */
   return u_read_file(f, n, fstatus, d);
}

static dptr u_read_file(dptr f, int n, int fstatus, dptr d)
{
   int fd, tally = 0, nbytes;
   CURTSTATE();

   if ((fd = get_fd(*f, 0)) < 0)
     ReturnErrNum(174, 0);

   IntVal(amperErrno) = 0;

   /*
    * A counted read performs one read.  Bytes that a line read took
    * off the socket stand in for it.  A zero count reads everything
    * available; the loop below keeps going through the saved bytes
    * and anything still on the socket.
    */
   if (n > 0 && (fstatus & Fs_Socket)
#if HAVE_LIBSSH
       && !(fstatus & Fs_SSH)
#endif                                  /* HAVE_LIBSSH */
       ) {
      char held[1536];
      int nheld = sock_pend_take(fd, held,
                                 n < (int)sizeof(held) ? n :
                                 (int)sizeof(held), 0);
      if (nheld > 0) {
         if ((StrLoc(*d) = alcstr(held, nheld)) == NULL)
            ReturnErrNum(306, 0);
         SetStrLen(*d, nheld);
         return d;
         }
      }

   if (n > 0) {
      /*
       * Call this counted in.  The read may block, so the thread counts
       * out around it, and a collection may then move the string region:
       * read into a private buffer and copy the bytes into the string
       * region after counting back in.
       */
      char *buf = malloc(n);
      int err;
      if (buf == NULL)
         ReturnErrNum(306, 0);
      SetStrLen(*d, 0);
#if HAVE_LIBSSH
      if (fstatus & Fs_SSH) {
         struct SSHfile *sshf;
#ifdef Concurrent
         MUTEX_LOCKID_CONTROLLED(BlkD(*f,File)->mutexid);
#endif                                  /* Concurrent */
         /* a close() in another thread may have freed it meanwhile */
         sshf = (BlkD(*f,File)->status & Fs_SSH) ?
            BlkD(*f,File)->fd.sshf : NULL;
         if (sshf == NULL || sshf->closed ||
             (sshf->chan == NULL && sshf->sfile == NULL &&
              sshf->q_stdout == 0)) {
            set_errortext(1334);
            tally = -1;
            }
         else if (sshf->nl_pending) {
            sshf->nl_pending = 0;
            *buf = '\n';
            tally = 1;
            }
         else {
            DEC_NARTHREADS;
            tally = ssh_chan_read(sshf, buf, n, 1);
            INC_NARTHREADS_CONTROLLED;
            if (tally < 0)
               set_ssh_errortext(sshf->sess, sshf->sfile ? 1335 : 1334);
            }
#ifdef Concurrent
         MUTEX_UNLOCKID(BlkD(*f,File)->mutexid);
#endif                                  /* Concurrent */
         }
      else
#endif                                  /* HAVE_LIBSSH */
      if (fstatus & Fs_Socket) {
#if HAVE_LIBSSL
        if (fstatus & Fs_Encrypt) {
           SSL *ssl = BlkD(*f,File)->fd.ssl;
           DEC_NARTHREADS;
           tally = ossl_read(ssl, buf, n);
           err = errno;
           INC_NARTHREADS_CONTROLLED;
           errno = err;
           if (tally <= 0)
             set_ssl_connection_errortext(ssl, tally);
           }
        else
#endif                                  /* LIBSSL */
          {
          DEC_NARTHREADS;
          do {                          /* again after a signal (Haiku) */
             tally = recv(fd, buf, n, 0);
             err = errno;
             } while (tally < 0 && err == EINTR);
          INC_NARTHREADS_CONTROLLED;
          errno = err;
          }
      }
      else {
        DEC_NARTHREADS;
        do {                            /* again after a signal (Haiku) */
           tally = read(fd, buf, n);
           err = errno;
           } while (tally < 0 && err == EINTR);
#if NT
        if (tally > 0 && !(fstatus & Fs_Untrans))
           tally = nt_fd_drop_cr(buf, tally, fd);
#endif                                  /* NT */
        INC_NARTHREADS_CONTROLLED;
        errno = err;
        }

      if (tally > 0 && (StrLoc(*d) = alcstr(buf, tally)) == NULL) {
         free(buf);
         ReturnErrNum(306, 0);
         }
      free(buf);
      if (tally <= 0)
         return 0;
      SetStrLen(*d, tally);
      }
   else {
      /* Read as much as we can without blocking, in chunks of 1536 bytes */
      long bufsize = 1536, total = 0, i = 0;
#if HAVE_LIBSSH && defined(Concurrent)
      word ssh_mtx = 0;
      int ssh_have_mtx = 0;
#endif                                  /* HAVE_LIBSSH && Concurrent */
      MakeStr(strfree, 0, d);
#if HAVE_LIBSSH && defined(Concurrent)
      if (fstatus & Fs_SSH) {
         ssh_mtx = BlkD(*f,File)->mutexid;
         MUTEX_LOCKID_CONTROLLED(ssh_mtx);
         ssh_have_mtx = 1;
         }
#endif                                  /* HAVE_LIBSSH && Concurrent */
      for(;;) {
         int srv, kk=0, pend_n = 0, room;
         char pend_buf[1536];
         char *dst;
         fd_set readset;
         struct timeval tv;
#if HAVE_LIBSSH
         if (fstatus & Fs_SSH) {
            /*
             * select() on the session fd cannot see data already
             * decrypted and queued inside libssh; pump the channel.
             * SFTP files have no channel queue -- just try a read.
             * The shared session mutex (above) covers pump + dequeue.
             */
            struct SSHfile *sshf = (BlkD(*f,File)->status & Fs_SSH) ?
               BlkD(*f,File)->fd.sshf : NULL;
            if (sshf == NULL || sshf->closed ||
                (sshf->chan == NULL && sshf->sfile == NULL &&
                 sshf->q_stdout == 0)) {
               set_errortext(1334);
#if defined(Concurrent)
               if (ssh_have_mtx)
                  MUTEX_UNLOCKID(ssh_mtx);
#endif                                  /* Concurrent */
               return 0;
               }
            if (sshf->sfile != NULL) {
               /* fall through to the read below */
               }
            else if (!sshf->nl_pending && sshf->q_stdout == 0) {
               int prc;
               DEC_NARTHREADS;
               prc = ssh_pump(sshf, 0, 1);
               INC_NARTHREADS_CONTROLLED;
               if (prc == -1) {
                  set_ssh_errortext(sshf->sess, 1334);
#if defined(Concurrent)
                  if (ssh_have_mtx)
                     MUTEX_UNLOCKID(ssh_mtx);
#endif                                  /* Concurrent */
                  return 0;
                  }
               if (prc == 2)
                  break;                /* nothing more is available */
               if (prc == 0) {          /* EOF */
                  if (StrLen(*d) == 0) {
#if defined(Concurrent)
                     if (ssh_have_mtx)
                        MUTEX_UNLOCKID(ssh_mtx);
#endif                                  /* Concurrent */
                     return 0;
                     }
                  break;
                  }
               }
            }
         else {
#endif                                  /* HAVE_LIBSSH */
         /*
          * Saved bytes are already off the socket, so select() will
          * not see them.  They belong to this read.  A short piece
          * does not end it: the socket may have more.
          */
         if (fstatus & Fs_Socket)
            pend_n = sock_pend_take(fd, pend_buf, (int)sizeof(pend_buf), 0);
         if (pend_n == 0 && !tls_input_buffered(f)) {
            FD_ZERO(&readset);
            FD_SET(fd, &readset);
            tv.tv_sec = tv.tv_usec = 0;
            srv = select(fd+1, &readset, NULL, NULL, &tv);
            if (srv == 0 || (srv == -1 && errno == EINTR)) {
               /* Nothing more is available */
               break;
               }
            else if (srv == -1) {
               set_syserrortext(errno);
               return 0;
               }
            }
#if HAVE_LIBSSH
         }
#endif                                  /* HAVE_LIBSSH */

         /* Something is available: allocate another chunk */
         if (i == 0)
            StrLoc(*d) = alcstr(NULL, bufsize);
         else {
            /* Extend the string */
           /* We must guard against running over the end of the current string region.
            * In that case, allocate a whole new buffer (which will result in a GC)
            * and copy the existing buffer into it. Don't use alcstr() to do the copy
            * because that might involve accessing potentially non-existent memory after
            * the end of the (old) string region.
            */
           if (DiffPtrs(strend,strfree) < bufsize) {
             char *newb = alcstr(NULL, StrLen(*d) + bufsize); /* a GC will occur */
             memcpy(newb, StrLoc(*d), StrLen(*d));
             StrLoc(*d) = newb;
           } else
            (void) alcstr(NULL, bufsize);
         }
         dst = StrLoc(*d) + i*bufsize;
         room = (int)bufsize;
         if (pend_n > 0) {
            memcpy(dst, pend_buf, pend_n);
            /*
             * pend_buf holds one chunk.  A full one leaves any further
             * saved bytes for the next chunk, ahead of the socket.
             */
            if (pend_n >= room) {
               tally = pend_n;
               goto chunk_done;
               }
            if (tls_input_buffered(f))
               srv = 1;
            else {
               FD_ZERO(&readset);
               FD_SET(fd, &readset);
               tv.tv_sec = tv.tv_usec = 0;
               srv = select(fd+1, &readset, NULL, NULL, &tv);
               if (srv < 0 && errno == EINTR)
                  srv = 0;
               }
            if (srv < 0) {
               int err = errno;
               sock_pend_unread(fd, pend_buf, pend_n);
               strtotal += bufsize;
               strfree = StrLoc(*d);
               set_syserrortext(err);
               return 0;
               }
            if (srv == 0) {
               tally = pend_n;
               goto chunk_done;
               }
            dst += pend_n;
            room -= pend_n;
            }
tryagain:

#if HAVE_LIBSSH
         if (fstatus & Fs_SSH) {
            struct SSHfile *sshf = BlkD(*f,File)->fd.sshf;
            if (sshf->nl_pending) {
               sshf->nl_pending = 0;
               *(StrLoc(*d) + i*bufsize) = '\n';
               tally = 1;
               }
            else {
               /*
                * Count out around the read.  The destination is in the
                * string region, which a collection may move, so read
                * into a private buffer and copy after counting back in.
                */
               char *buf = malloc(bufsize);
               if (buf == NULL) {
#if defined(Concurrent)
                  if (ssh_have_mtx)
                     MUTEX_UNLOCKID(ssh_mtx);
#endif                                  /* Concurrent */
                  ReturnErrNum(306, 0);
                  }
               DEC_NARTHREADS;
               tally = ssh_chan_read(sshf, buf, room, 0);
               INC_NARTHREADS_CONTROLLED;
               /*
                * The collection may have moved the string while this
                * thread was counted out.  dst was taken before that.
                */
               if (tally > 0)
                  memcpy(StrLoc(*d) + i*bufsize, buf, tally);
               free(buf);
               if (tally < 0) {
                  set_ssh_errortext(sshf->sess, sshf->sfile ? 1335 : 1334);
                  strtotal += bufsize;
                  strfree = StrLoc(*d);
#if defined(Concurrent)
                  if (ssh_have_mtx)
                     MUTEX_UNLOCKID(ssh_mtx);
#endif                                  /* Concurrent */
                  return 0;
                  }
               }
            }
         else
#endif                                  /* HAVE_LIBSSH */
         if (fstatus & Fs_Socket) {
#if HAVE_LIBSSL
           if (fstatus & Fs_Encrypt) {
              tally = ossl_read(BlkD(*f,File)->fd.ssl, dst, room);
              if (tally <= 0) {
                /*
                 * EOF after saved bytes: those bytes are the result.
                 * An error puts them back; this call does not keep them.
                 */
                if (pend_n > 0 && tally == 0) {
                   tally = pend_n;
                   goto chunk_done;
                   }
                if (pend_n > 0)
                   sock_pend_unread(fd, pend_buf, pend_n);
                set_ssl_connection_errortext(BlkD(*f,File)->fd.ssl, tally);
                strtotal += bufsize;
                strfree = StrLoc(*d);
                return 0;
              }
           }
           else {
#endif                                  /* LIBSSL */
             tally = recv(fd, dst, room, 0);

              if (tally < 0) {
                 /*
                  * Error on recv().  Some kinds of errors might be recoverable.
                  */
                kk++;
#if NT
                errno = WSAGetLastError();
#endif                                  /* NT */
                switch (errno) {
#if NT
                case WSAEINTR: case WSAEINPROGRESS:
#else                                   /* NT */
                case EINTR: case EINPROGRESS:
#endif                                  /* NT */
                  if (kk < 5) goto tryagain;
                  break;
                default:
                  if (pend_n > 0)
                     sock_pend_unread(fd, pend_buf, pend_n);
                  strtotal += bufsize;
                  strfree = StrLoc(*d);
                  set_errortext(214);
                  return 0;
                }
              } /* tally < 0 */
              if ((i == 0) && (tally == 0) && (pend_n == 0)) {
                strtotal += bufsize;
                strfree = StrLoc(*d);
                return 0;
              }
#if HAVE_LIBSSL
           }
#endif                                  /* LIBSSL */
         }
         else { // not a socket, use read()
           tally = read(fd, dst, room);

           if ((i == 0) && (tally <= 0)) {
             strtotal += bufsize;
             strfree = StrLoc(*d);
             return 0;
           }
         }

         if (tally < 0 && pend_n > 0) {
            sock_pend_unread(fd, pend_buf, pend_n);
            strtotal += bufsize;
            strfree = StrLoc(*d);
            return 0;
            }
         if (tally > 0)
            tally += pend_n;
         else if (tally == 0)
            tally = pend_n;
chunk_done:
         total += tally;
         SetStrLen(*d, total);
         if (tally < bufsize) {
            /* We're done; return unused storage */
            nbytes = DiffPtrs(StrLoc(*d) + total, strfree);
            EVStrAlc(nbytes);
            strtotal += nbytes;
            strfree = StrLoc(*d) + total;
            break;
         }
         i++;
      }
#if HAVE_LIBSSH && defined(Concurrent)
      if (ssh_have_mtx)
         MUTEX_UNLOCKID(ssh_mtx);
#endif                                  /* HAVE_LIBSSH && Concurrent */
   }
   return d;
}

/*
 * free_margv(v) - free an argument vector, which ends with NULL, and its
 * strings; v may be NULL.
 */
void free_margv(char **v)
{
   int i;
   if (v == NULL)
      return;
   for (i = 0; v[i] != NULL; i++)
      free(v[i]);
   free(v);
}

#if !NT
/*
 * Return a copy of a command for /bin/sh, which reads the redirections in
 * it.  Not every sh has csh's and bash's >&file and &>file for the output
 * and the errors together: write them as >file 2>&1.  >&N and >&- are any
 * shell's.  Only the text of a command changes: not what is quoted, a
 * comment, the value in ${..} or what follows a << for a here document.
 * The caller frees the copy.
 */
char *sh_command(char *s)
{
   static char delim[] = " \t\n;&|<>()";
   char *cmd, *d, *nest, *t;
   int depth = 0;       /* nest[depth]: 0 command, or the closing " ) ` } */
   char *file;          /* file[depth]: 2>&1 follows the file name there */
   int word = 0;        /* 0 between words, 1 in digits alone, 2 in a word */

   /* the longest change is from &>f to >f 2>&1 */
   if ((cmd = d = malloc(5 * strlen(s) + 3)) == NULL) return NULL;
   nest = cmd + 3 * strlen(s) + 1;
   file = nest + strlen(s) + 1;
   nest[0] = file[0] = '\0';

   while (*s != '\0') {
      int c = nest[depth], command = (c == '\0' || c == ')' || c == '`');

      if (file[depth] && command && (strchr(delim, *s) || *s == c)) {
         strcpy(d, " 2>&1");
         d += 5;
         file[depth] = 0;
         }
      if (*s == '\\' && s[1] != '\0') {
         *d++ = *s++;
         word = 2;
         }
      else if (c != '\0' && *s == c)
         depth--;
      else if (*s == '"' || *s == '`') {
         nest[++depth] = *s;
         file[depth] = 0;
         }
      else if (*s == '$' && (s[1] == '{' || s[1] == '(')) {
         *d++ = *s++;
         nest[++depth] = (*s == '{') ? '}' : ')';
         file[depth] = 0;
         }
      else if (!command)
         ;
      else if (*s == '(') {
         nest[++depth] = ')';
         file[depth] = 0;
         }
      else if (*s == '\'') {
         do *d++ = *s++; while (*s != '\0' && *s != '\'');
         if (*s == '\0') break;
         }
      else if (*s == '#' && word == 0) {
         while (*s != '\0' && *s != '\n') *d++ = *s++;
         continue;
         }
      else if (s[0] == '<' && s[1] == '<') {
         strcpy(d, s);
         return cmd;
         }
      else if (s[0] == '&' && s[1] == '&')
         *d++ = *s++;
      else {
         /* t: what follows a two-character operator */
         t = s + 1;
         if (*t != '\0')
            while (*++t == ' ' || *t == '\t');
         if ((s[0] == '&' && s[1] == '>') ||
             (s[0] == '>' && s[1] == '&' && word != 1 && s[2] != '$' &&
              *t != '-' && !isdigit((unsigned char)*t))) {
            s += 2;
            *d++ = '>';
            if (*s == '>') *d++ = *s++;
            while (*s == ' ' || *s == '\t') *d++ = *s++;
            file[depth] = 1;
            word = 0;
            continue;
            }
         }
      if (depth == 0 || command)
         word = strchr(delim, *s) ? 0 :
                (word < 2 && isdigit((unsigned char)*s)) ? 1 : 2;
      *d++ = *s++;
      }
   if (file[0]) {
      strcpy(d, " 2>&1");
      d += 5;
      }
   *d = '\0';
   return cmd;
}
#endif                                  /* !NT */

/*
 * Duplicate the file descriptors for a child process, in support of
 * file redirection.  This may be an open file, or an integer file
 * descriptor. The integer file descriptors are only used internally
 * to the runtime system, in the case of files opened by string name
 * as a by-product of parsing a command line or taking a string
 * filename redirection argument to system().
 */
void dup_fds(dptr d_stdin, dptr d_stdout, dptr d_stderr)
{
   if (is:file(*d_stdin)) {
      dup2(get_fd(*d_stdin, 0), 0);
      }
   else if (is:integer(*d_stdin)) {
      dup2(IntVal(*d_stdin), 0);
      }
   if (is:file(*d_stdout)) {
      dup2(get_fd(*d_stdout, 0), 1);
      }
   else if (is:integer(*d_stdout)) {
      dup2(IntVal(*d_stdout), 1);
      }
   if (is:file(*d_stderr)) {
      dup2(get_fd(*d_stderr, 0), 2);
      }
   else if (is:integer(*d_stderr)) {
      dup2(IntVal(*d_stderr), 2);
      }
}

#if NT
/*
 * The Windows handle of d, a file or an integer file descriptor as for
 * dup_fds(), for a child process to have as its standard input, output
 * or error, or -1 if there is none.
 */
word win_std_handle(dptr d)
{
   int fd;
   word h;

   if (is:file(*d)) {
      fd = get_fd(*d, 0);
      if (fd >= 0 && (BlkD(*d,File)->status & Fs_Socket))
         return (word)fd;
      }
   else if (is:integer(*d))
      fd = IntVal(*d);
   else
      return -1;
   if (fd < 0)
      return -1;
   h = (word)_get_osfhandle(fd);
   return h < 0 ? -1 : h;               /* -2: no handle behind fd */
}
#endif                                  /* NT */


#ifdef Graphics
/*
 * Get a window that has an event pending (queued).
 * pollevent() can allocate memory, so lws is unsafe after that.
 */
struct b_list *findactivewindow(struct b_list *lws)
   {
   LONG i, j;
   tended union block *ep;
   tended struct descrip d;

   if (lws->size == 0) return NULL;
   d = nulldesc;
   ep = (union block *)(lws->listhead);
   /*
   * Check for any new pending events.
   */
   switch (pollevent()) {
      case -1: ReturnErrNum(141, NULL);
      case 0: return NULL;
      }
   /*
    * go through listed windows, looking for those with events pending
    */
   for ( ; BlkType(ep) == T_Lelem; ep = Blk(ep,Lelem)->listnext) {
      for (i = 0; i < Blk(ep,Lelem)->nused; i++) {
         union block *bp;
         wbp w;
         wsp ws;
         int status;
         j = ep->Lelem.first + i;
         if (j >= ep->Lelem.nslots)
            j -= ep->Lelem.nslots;

         if (!(is:file(ep->Lelem.lslots[j]) &&
               (status = BlkD(ep->Lelem.lslots[j],File)->status) &&
               (status & Fs_Window)))
            syserr("internal error calling findactivewindow()");
         if (!(status & Fs_Read)) {
            /* a closed window was found on the list, ignore it */
            continue;
            }
         bp = BlkLoc(ep->Lelem.lslots[j]);
         w = Blk(bp,File)->fd.wb;
         ws = w->window;
         if (BlkD(ws->listp,List)->size > 0) {
            if (is:null(d)) {
               BlkLoc(d) = (union block *)alclist(0, MinListSlots);
               d.dword = D_List;
               }
            c_put(&d, &(Blk(ep,Lelem)->lslots[j]));
            }
         }
      }
   if (is:null(d)) return NULL;
   return BlkD(d, List);
}
#endif                                  /* Graphics */
#endif                                  /* PosixFns */
