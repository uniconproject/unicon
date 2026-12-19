/*
 * ssl_dtls.c - DTLS handshake helpers for encrypted UDP (nue/naue),
 * and SSL I/O wrappers that keep SIGPIPE from killing the process.
 */

#if !defined(_POSIX_C_SOURCE) || _POSIX_C_SOURCE < 200809L
#undef _POSIX_C_SOURCE
#define _POSIX_C_SOURCE 200809L
#endif

#include "../h/gsupport.h"

#ifdef NT
/*
 * Most bytes taken from a socket before it is closed.  A peer that keeps
 * sending cannot hold the close off; the rest is reset with the connection.
 */
#define DRAIN_LIMIT (64 * 1024)
#endif                                  /* NT */

#if HAVE_LIBSSL
#if UNIX
#include <sys/types.h>
#include <sys/socket.h>
#include <netinet/in.h>
#endif                                  /* UNIX */
#ifdef NT
#include <winsock2.h>
#include <ws2tcpip.h>
#endif                                  /* NT */
#include <openssl/hmac.h>
#if OPENSSL_VERSION_NUMBER >= 0x10101000L && !defined(LIBRESSL_VERSION_NUMBER)
#include <openssl/store.h>
#endif
#include <openssl/err.h>
#endif                                  /* HAVE_LIBSSL */

#if HAVE_LIBSSL

/*
 * A write on a socket whose peer has already closed raises SIGPIPE. The
 * default disposition kills the process, so the SSL call never gets to
 * return the error. Block SIGPIPE in this thread for the call, drop a
 * signal the call itself raised, and put the previous mask back
 * unchanged. errno from the SSL call is kept: the cleanup calls would
 * otherwise replace it (sigtimedwait sets EAGAIN when nothing is left).
 *
 * A standard signal is one bit. One that was already pending is left
 * alone. A new one is taken without waiting. sigwait would block the
 * thread that loses a race for a process-directed SIGPIPE.
 */
#if UNIX
#if defined(__APPLE__) && defined(Concurrent)
static pthread_mutex_t ossl_sigpipe_mu = PTHREAD_MUTEX_INITIALIZER;
#endif

/* macOS and BSD: this socket then fails with EPIPE and raises nothing. */
static void ossl_nosigpipe(SSL *ssl)
{
#ifdef SO_NOSIGPIPE
   int fd, on = 1;

   if (ssl == NULL)
      return;
   fd = SSL_get_fd(ssl);
   if (fd >= 0)
      (void)setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &on, sizeof on);
#else                                   /* SO_NOSIGPIPE */
   (void)ssl;
#endif                                  /* SO_NOSIGPIPE */
}

static int ossl_sigpipe_block(sigset_t *save, int *was_pending)
{
   sigset_t block, pend;
   int rc;

   *was_pending = 0;
   if (sigpending(&pend) == 0 && sigismember(&pend, SIGPIPE))
      *was_pending = 1;

   sigemptyset(&block);
   sigaddset(&block, SIGPIPE);
#ifdef Concurrent
   rc = pthread_sigmask(SIG_BLOCK, &block, save);
#else                                   /* Concurrent */
   rc = sigprocmask(SIG_BLOCK, &block, save);
#endif                                  /* Concurrent */
   return rc == 0;
}

/* Drop a SIGPIPE this call raised. The caller's mask is not modified. */
static void ossl_sigpipe_discard(int was_pending)
{
   sigset_t pend;

   if (was_pending)
      return;
   if (sigpending(&pend) < 0 || !sigismember(&pend, SIGPIPE))
      return;

#if !defined(__APPLE__)
   {
   sigset_t one;
   struct timespec zero;

   sigemptyset(&one);
   sigaddset(&one, SIGPIPE);
   memset(&zero, 0, sizeof zero);
   while (sigtimedwait(&one, NULL, &zero) > 0)
      ;
   }
#else                                   /* __APPLE__ */
   {
   struct sigaction ign, old;

   /*
    * No sigtimedwait here. Setting SIG_IGN discards a pending SIGPIPE
    * even while it is blocked. The previous action is restored before
    * the caller's mask is.
    */
#if defined(Concurrent)
   pthread_mutex_lock(&ossl_sigpipe_mu);
#endif                                  /* Concurrent */
   memset(&ign, 0, sizeof ign);
   ign.sa_handler = SIG_IGN;
   sigemptyset(&ign.sa_mask);
   if (sigaction(SIGPIPE, &ign, &old) == 0)
      sigaction(SIGPIPE, &old, NULL);
#if defined(Concurrent)
   pthread_mutex_unlock(&ossl_sigpipe_mu);
#endif                                  /* Concurrent */
   }
#endif                                  /* __APPLE__ */
}

static void ossl_sigpipe_unblock(int blocked, const sigset_t *save,
                                 int was_pending)
{
   int saved = errno;

   if (blocked) {
      ossl_sigpipe_discard(was_pending);
#ifdef Concurrent
      pthread_sigmask(SIG_SETMASK, save, NULL);
#else                                   /* Concurrent */
      sigprocmask(SIG_SETMASK, save, NULL);
#endif                                  /* Concurrent */
      }
   errno = saved;
}

#define OSSL_CALL(ssl, call) \
   do { \
      sigset_t ossl_save; \
      int ossl_was = 0; \
      int ossl_blocked; \
      ossl_nosigpipe(ssl); \
      ossl_blocked = ossl_sigpipe_block(&ossl_save, &ossl_was); \
      call; \
      ossl_sigpipe_unblock(ossl_blocked, &ossl_save, ossl_was); \
   } while (0)
#else                                   /* UNIX */
#define OSSL_CALL(ssl, call) do { (void)(ssl); call; } while (0)
#endif                                  /* UNIX */

int ossl_connect(SSL *ssl)
{
   int rc;
   OSSL_CALL(ssl, rc = SSL_connect(ssl));
   return rc;
}

int ossl_accept(SSL *ssl)
{
   int rc;
   OSSL_CALL(ssl, rc = SSL_accept(ssl));
   return rc;
}

/*
 * TLS handshake with a time limit in milliseconds (0 or less: no
 * limit).  The socket is non-blocking for the handshake and blocking
 * again after it.  Returns what SSL_accept/SSL_connect returned, or -2
 * when the time ran out first.
 */
#if UNIX
#include <fcntl.h>
#include <errno.h>
#include <poll.h>
#include <time.h>
#endif                                  /* UNIX */

static int ossl_set_nonblock(int fd, int on)
{
#if UNIX
   int fl = fcntl(fd, F_GETFL, 0);
   if (fl < 0)
      return 0;
   fl = on ? (fl | O_NONBLOCK) : (fl & ~O_NONBLOCK);
   return fcntl(fd, F_SETFL, fl) == 0;
#elif NT
   unsigned long mode = on ? 1 : 0;
   return ioctlsocket(fd, FIONBIO, &mode) == 0;
#else
   (void)fd; (void)on;
   return 0;
#endif
}

/* A clock that only moves forward, in milliseconds. */
static long long ossl_now_ms(void)
{
#if UNIX
   struct timespec ts;
   clock_gettime(CLOCK_MONOTONIC, &ts);
   return (long long)ts.tv_sec * 1000 + ts.tv_nsec / 1000000;
#elif NT
   return (long long)GetTickCount64();
#else
   return 0;
#endif
}

/*
 * Wait up to ms milliseconds for fd to be readable (rd) or writable.
 * Returns 1 when it is, 0 on time out, -1 on error (-1 with EINTR to
 * try again).
 */
static int ossl_wait(int fd, int rd, long long ms)
{
#if UNIX
   struct pollfd p;
   int rc;
   p.fd = fd;
   p.events = rd ? POLLIN : POLLOUT;
   p.revents = 0;
   if (ms > 2147483647)
      ms = 2147483647;
   rc = poll(&p, 1, (int)ms);
   return rc > 0 ? 1 : rc;
#else
   fd_set rs, ws;
   struct timeval tv;
   int sel;
   FD_ZERO(&rs);
   FD_ZERO(&ws);
   FD_SET(fd, rd ? &rs : &ws);
   tv.tv_sec = (long)(ms / 1000);
   tv.tv_usec = (long)(ms % 1000) * 1000;
   sel = select(fd + 1, &rs, &ws, NULL, &tv);
#if NT
   if (sel < 0 && WSAGetLastError() == WSAEINTR)
      errno = EINTR;
#endif
   return sel > 0 ? 1 : sel;
#endif
}

int ossl_handshake(SSL *ssl, int server, long ms)
{
   int rc, fd, err, w;
   long long deadline, left;

   if (ms <= 0)
      return server ? ossl_accept(ssl) : ossl_connect(ssl);

   fd = SSL_get_fd(ssl);
   if (fd < 0 || !ossl_set_nonblock(fd, 1))
      return server ? ossl_accept(ssl) : ossl_connect(ssl);

   deadline = ossl_now_ms() + ms;
   for (;;) {
      rc = server ? ossl_accept(ssl) : ossl_connect(ssl);
      if (rc == 1)
         break;
      err = SSL_get_error(ssl, rc);
      if (err != SSL_ERROR_WANT_READ && err != SSL_ERROR_WANT_WRITE)
         break;
      left = deadline - ossl_now_ms();
      if (left <= 0) {
         rc = -2;
         break;
         }
      errno = 0;
      w = ossl_wait(fd, err == SSL_ERROR_WANT_READ, left);
      if (w == 0) {
         rc = -2;
         break;
         }
      if (w < 0 && errno != EINTR)
         break;
      }

   err = errno;
   ossl_set_nonblock(fd, 0);
   errno = err;
   return rc;
}

int ossl_shutdown(SSL *ssl)
{
   int rc;
   OSSL_CALL(ssl, rc = SSL_shutdown(ssl));
#ifdef NT
   /*
    * Windows resets a TCP connection that is closed while unread data
    * is still in the receive buffer, and the peer then loses data it
    * has not read yet.  A TLS peer often leaves session tickets unread,
    * so take whatever is already there before the socket is closed.
    * The socket is non-blocking for this, and nothing more is waited for.
    */
   {
   int fd = SSL_get_fd(ssl);
   char buf[512];
   int n, i;
   long total = 0;
   unsigned long avail;
   if (fd >= 0 && ossl_set_nonblock(fd, 1)) {
      /*
       * Session tickets can arrive after the first read, so keep
       * taking records while the socket still has bytes.
       */
      for (i = 0; i < 8; i++) {
         while (total < DRAIN_LIMIT) {
            OSSL_CALL(ssl, n = SSL_read(ssl, buf, sizeof buf));
            if (n <= 0)
               break;
            total += n;
            }
         avail = 0;
         if (total >= DRAIN_LIMIT ||
             ioctlsocket(fd, FIONREAD, &avail) != 0 || avail == 0)
            break;
         Sleep(1);
         }
      /*
       * shutdown() can make the peer answer at once, so drain again
       * before closesocket(), which resets the connection if anything
       * is still unread.
       */
      shutdown(fd, SD_SEND);
      for (i = 0; i < 8; i++) {
         while (total < DRAIN_LIMIT) {
            OSSL_CALL(ssl, n = SSL_read(ssl, buf, sizeof buf));
            if (n <= 0)
               break;
            total += n;
            }
         avail = 0;
         if (total >= DRAIN_LIMIT ||
             ioctlsocket(fd, FIONREAD, &avail) != 0 || avail == 0)
            break;
         Sleep(1);
         }
      ossl_set_nonblock(fd, 0);
      }
   }
#endif                                  /* NT */
   return rc;
}

/*
 * A signal that interrupts the socket read or write under a TLS call
 * makes OpenSSL's socket BIO ask to try again: SSL_get_error gives
 * WANT_READ or WANT_WRITE with errno EINTR.  Call again, as
 * read() callers do; SSL_write needs the same arguments again.
 */
static int ossl_interrupted(SSL *ssl, int rc, int err)
{
   int e;
   if (rc > 0 || err != EINTR)
      return 0;
   e = SSL_get_error(ssl, rc);
   return e == SSL_ERROR_WANT_READ || e == SSL_ERROR_WANT_WRITE;
}

int ossl_read(SSL *ssl, void *buf, int num)
{
   int rc, err;
   do {
      errno = 0;
      OSSL_CALL(ssl, rc = SSL_read(ssl, buf, num));
      err = errno;
      } while (ossl_interrupted(ssl, rc, err));
   errno = err;
   return rc;
}

int ossl_peek(SSL *ssl, void *buf, int num)
{
   int rc, err;
   do {
      errno = 0;
      OSSL_CALL(ssl, rc = SSL_peek(ssl, buf, num));
      err = errno;
      } while (ossl_interrupted(ssl, rc, err));
   errno = err;
   return rc;
}

int ossl_write(SSL *ssl, const void *buf, int num)
{
   int rc, err;
   do {
      errno = 0;
      OSSL_CALL(ssl, rc = SSL_write(ssl, buf, num));
      err = errno;
      } while (ossl_interrupted(ssl, rc, err));
   errno = err;
   return rc;
}

#ifndef OPENSSL_NO_DTLS

#define DTLS_COOKIE_SECRET_LEN 32

/*
 * A cookie is an HMAC of the client's address and port under a secret
 * made once per process, so a cookie sent to one address does not pass
 * for another.
 */
static unsigned char dtls_cookie_secret[DTLS_COOKIE_SECRET_LEN];
static int dtls_cookie_ok = 0;

#ifdef Concurrent
static pthread_once_t dtls_cookie_once = PTHREAD_ONCE_INIT;
#endif                                  /* Concurrent */

static void dtls_cookie_init(void)
{
   dtls_cookie_ok =
      RAND_bytes(dtls_cookie_secret, DTLS_COOKIE_SECRET_LEN) == 1;
}

static int dtls_cookie_secret_ready(void)
{
#ifdef Concurrent
   pthread_once(&dtls_cookie_once, dtls_cookie_init);
#else                                   /* Concurrent */
   if (!dtls_cookie_ok)
      dtls_cookie_init();
#endif                                  /* Concurrent */
   return dtls_cookie_ok;
}

extern int sock_udp_connect_saved(int fd);

/* HMAC-SHA256 of the peer's family, port and address. */
static int dtls_peer_mac(SSL *ssl, unsigned char *mac, unsigned int *maclen)
{
   BIO_ADDR *peer;
   unsigned char buf[2 + sizeof(unsigned short) + 16];
   size_t alen = 16;
   unsigned short port;
   int family, ok = 0;

   if (!dtls_cookie_secret_ready())
      return 0;
   peer = BIO_ADDR_new();
   if (peer == NULL)
      return 0;
   if (BIO_dgram_get_peer(SSL_get_rbio(ssl), peer) <= 0)
      goto done;
   family = BIO_ADDR_family(peer);
   port = BIO_ADDR_rawport(peer);
   memset(buf, 0, sizeof buf);
   buf[0] = (unsigned char)(family >> 8);
   buf[1] = (unsigned char)family;
   memcpy(buf + 2, &port, sizeof port);
   if (!BIO_ADDR_rawaddress(peer, buf + 2 + sizeof port, &alen))
      goto done;
   ok = HMAC(EVP_sha256(), dtls_cookie_secret, DTLS_COOKIE_SECRET_LEN,
             buf, 2 + sizeof port + alen, mac, maclen) != NULL;
done:
   BIO_ADDR_free(peer);
   return ok;
}

static int dtls_generate_cookie(SSL *ssl, unsigned char *cookie,
                                unsigned int *cookie_len)
{
   return dtls_peer_mac(ssl, cookie, cookie_len);
}

static int dtls_verify_cookie(SSL *ssl, const unsigned char *cookie,
                              unsigned int cookie_len)
{
   unsigned char mac[EVP_MAX_MD_SIZE];
   unsigned int maclen = 0;

   if (!dtls_peer_mac(ssl, mac, &maclen) || cookie_len != maclen)
      return 0;
   return CRYPTO_memcmp(cookie, mac, maclen) == 0;
}

/*
 * Before each read, the datagram BIO sets the socket's receive timeout
 * to the DTLS retransmission timer.  Where a receive timeout makes a
 * socket blocking again (Haiku), that undoes the non-blocking
 * handshake, and a read that times out fails the handshake.  During the
 * handshake a filter over the datagram BIO keeps the timer to itself;
 * dtls_wait() runs the timer instead.  After the handshake the filter
 * passes everything through.
 */
#define DTLS_HS_ON ((void *)1)
static BIO_METHOD *dtls_hs_meth;
static int dtls_hs_type;
static CRYPTO_ONCE dtls_hs_once = CRYPTO_ONCE_STATIC_INIT;

static int dtls_hs_write(BIO *b, const char *in, int inl)
{
   int rv;
   BIO_clear_retry_flags(b);
   rv = BIO_write(BIO_next(b), in, inl);
   BIO_copy_next_retry(b);
   return rv;
}

static int dtls_hs_read(BIO *b, char *out, int outl)
{
   int rv;
   BIO_clear_retry_flags(b);
   rv = BIO_read(BIO_next(b), out, outl);
   BIO_copy_next_retry(b);
   return rv;
}

static long dtls_hs_ctrl(BIO *b, int cmd, long num, void *ptr)
{
   if (BIO_next(b) == NULL)
      return 0;
   if (cmd == BIO_CTRL_DGRAM_SET_NEXT_TIMEOUT && BIO_get_data(b) == DTLS_HS_ON)
      return 1;
   return BIO_ctrl(BIO_next(b), cmd, num, ptr);
}

static long dtls_hs_callback_ctrl(BIO *b, int cmd, BIO_info_cb *fp)
{
   if (BIO_next(b) == NULL)
      return 0;
   return BIO_callback_ctrl(BIO_next(b), cmd, fp);
}

static int dtls_hs_create(BIO *b)
{
   BIO_set_data(b, NULL);
   BIO_set_init(b, 1);
   return 1;
}

static void dtls_hs_init(void)
{
   int type = BIO_get_new_index();
   BIO_METHOD *m;
   if (type < 0)
      return;
   type |= BIO_TYPE_FILTER;
   m = BIO_meth_new(type, "DTLS handshake filter");
   if (m == NULL)
      return;
   if (!BIO_meth_set_write(m, dtls_hs_write) ||
       !BIO_meth_set_read(m, dtls_hs_read) ||
       !BIO_meth_set_ctrl(m, dtls_hs_ctrl) ||
       !BIO_meth_set_callback_ctrl(m, dtls_hs_callback_ctrl) ||
       !BIO_meth_set_create(m, dtls_hs_create)) {
      BIO_meth_free(m);
      return;
      }
   dtls_hs_type = type;
   dtls_hs_meth = m;
}

/* Put the handshake filter over bio, or leave bio as it is. */
static BIO *dtls_hs_push(BIO *bio)
{
   BIO *f;
   if (!CRYPTO_THREAD_run_once(&dtls_hs_once, dtls_hs_init) ||
       dtls_hs_meth == NULL)
      return bio;
   f = BIO_new(dtls_hs_meth);
   if (f == NULL)
      return bio;
   BIO_set_data(f, DTLS_HS_ON);
   return BIO_push(f, bio);
}

/*
 * End of the handshake: let the timer through again, and give reads
 * and writes their time limits: secs seconds (1 for a server, 5 for a
 * client).  Where clearing non-blocking mode clears the socket's
 * timeouts too (Haiku), they are set only now.
 */
static void dtls_hs_end(SSL *ssl, BIO *bio, long secs)
{
   BIO *f = SSL_get_rbio(ssl);
   struct timeval tv;
   if (f != NULL && f != bio && BIO_method_type(f) == dtls_hs_type)
      BIO_set_data(f, NULL);
   tv.tv_sec = secs;
   tv.tv_usec = 0;
   BIO_ctrl(bio, BIO_CTRL_DGRAM_SET_RECV_TIMEOUT, 0, &tv);
   BIO_ctrl(bio, BIO_CTRL_DGRAM_SET_SEND_TIMEOUT, 0, &tv);
}

static int dtls_want_retry(SSL *ssl, int rv)
{
   int err = SSL_get_error(ssl, rv);
   return err == SSL_ERROR_WANT_READ || err == SSL_ERROR_WANT_WRITE;
}

static int dtls_connect_peer(int fd, BIO_ADDR *peer, void *sa_out)
{
   int family = BIO_ADDR_family(peer);
   unsigned short port = BIO_ADDR_rawport(peer);
   size_t alen;

   if (family == AF_INET) {
      struct sockaddr_in *sin = (struct sockaddr_in *)sa_out;
      memset(sin, 0, sizeof(*sin));
      sin->sin_family = AF_INET;
      sin->sin_port = port;
      alen = sizeof(sin->sin_addr);
      if (!BIO_ADDR_rawaddress(peer, &sin->sin_addr, &alen))
         return -1;
      return connect(fd, (struct sockaddr *)sin, sizeof(*sin));
      }
#ifdef AF_INET6
   if (family == AF_INET6) {
      struct sockaddr_in6 *sin6 = (struct sockaddr_in6 *)sa_out;
      memset(sin6, 0, sizeof(*sin6));
      sin6->sin6_family = AF_INET6;
      sin6->sin6_port = port;
      alen = sizeof(sin6->sin6_addr);
      if (!BIO_ADDR_rawaddress(peer, &sin6->sin6_addr, &alen))
         return -1;
      return connect(fd, (struct sockaddr *)sin6, sizeof(*sin6));
      }
#endif
   return -1;
}

/*
 * The handshake runs on a non-blocking socket, so the time limit and
 * the DTLS retransmission timer are kept with poll(), not with socket
 * receive timeouts.  dtls_wait() waits for fd to be readable (rd) or
 * writable, the retransmission timer or the deadline (0: none).  It
 * returns 0 to try again, -2 when the time ran out, or -1 on error.
 */
static int dtls_wait(SSL *ssl, int fd, int rd, long long deadline)
{
   struct timeval tv;
   long long ms = 2147483647, left;
   int w;

   if (DTLSv1_get_timeout(ssl, &tv))
      ms = (long long)tv.tv_sec * 1000 + tv.tv_usec / 1000;
   if (deadline) {
      left = deadline - ossl_now_ms();
      if (left <= 0)
         return -2;
      if (left < ms)
         ms = left;
      }
   errno = 0;
   w = ossl_wait(fd, rd, ms);
   if (w == 0) {
      if (deadline && ossl_now_ms() >= deadline)
         return -2;
      /* The retransmission timer ran out: resend the last flight. */
      if (DTLSv1_handle_timeout(ssl) < 0)
         return -1;
      return 0;
      }
   if (w < 0 && errno != EINTR)
      return -1;
   return 0;
}

/*
 * Retry a DTLS handshake step until it is done, fails, or the time
 * runs out.  Returns 1, 0 on failure, -2 when the time ran out, or
 * -3 when a client's hello was refused (nothing listens at the peer).
 */
static int dtls_finish(SSL *ssl, int fd, int server, long long deadline)
{
   int rv, e, w;
   for (;;) {
#ifdef NT
      WSASetLastError(0);
#else                                   /* NT */
      errno = 0;
#endif                                  /* NT */
      rv = server ? ossl_accept(ssl) : ossl_connect(ssl);
      if (rv == 1)
         return 1;
#ifdef NT
      e = WSAGetLastError();
#else                                   /* NT */
      e = errno;
#endif                                  /* NT */
      /* only a failed system call leaves its errno */
      if (SSL_get_error(ssl, rv) != SSL_ERROR_SYSCALL)
         e = 0;
      if (!dtls_want_retry(ssl, rv)) {
         /*
          * A client hello that met a closed port comes back as a
          * refused receive (WSAECONNRESET on Windows).
          */
#ifdef NT
         if (!server && e == WSAECONNRESET)
            return -3;
#else                                   /* NT */
#ifdef ECONNREFUSED
         if (!server && e == ECONNREFUSED)
            return -3;
#endif                                  /* ECONNREFUSED */
#endif                                  /* NT */
         return 0;
         }
      w = dtls_wait(ssl, fd,
                    SSL_get_error(ssl, rv) == SSL_ERROR_WANT_READ, deadline);
      if (w == -2)
         return -2;
      if (w < 0)
         return 0;
      }
}

/* Run step on fd made non-blocking, then make fd blocking again. */
#define DTLS_NONBLOCKING(fd, rv, step) do { \
   int dtls_nb_err; \
   if (!ossl_set_nonblock(fd, 1)) \
      rv = 0; \
   else { \
      rv = (step); \
      dtls_nb_err = errno; \
      ossl_set_nonblock(fd, 0); \
      errno = dtls_nb_err; \
      } \
   } while (0)

/*
 * DTLS server handshake on an unconnected UDP socket: wait for a
 * client's verified hello, connect the socket to it, and finish.
 * ms is the time limit (0 or less: none).  Returns 1, 0 on failure,
 * or -2 when the time ran out.
 */
static int dtls_accept_nb(SSL *ssl, int fd, BIO *bio, long long deadline)
{
   BIO_ADDR *client;
   struct sockaddr_storage peer_sa;
   int rv, w;

   client = BIO_ADDR_new();
   if (client == NULL)
      return 0;
   for (;;) {
      rv = DTLSv1_listen(ssl, client);
      if (rv > 0)
         break;
      if (rv < 0 && !dtls_want_retry(ssl, rv)) {
         BIO_ADDR_free(client);
         return 0;
         }
      /* No verified hello yet: wait for the next datagram. */
      w = dtls_wait(ssl, fd, 1, deadline);
      if (w < 0) {
         BIO_ADDR_free(client);
         return w == -2 ? -2 : 0;
         }
      }
   if (dtls_connect_peer(fd, client, &peer_sa) < 0) {
      BIO_ADDR_free(client);
      return 0;
      }
   BIO_ADDR_free(client);
   BIO_ctrl(bio, BIO_CTRL_DGRAM_SET_CONNECTED, 0, &peer_sa);
   return dtls_finish(ssl, fd, 1, deadline);
}

int ssl_dtls_accept(SSL *ssl, int fd, long ms)
{
   BIO *bio, *top;
   SSL_CTX *ctx;
   long long deadline = ms > 0 ? ossl_now_ms() + ms : 0;
   int rv;

   bio = BIO_new_dgram(fd, BIO_NOCLOSE);
   if (bio == NULL)
      return 0;
   top = dtls_hs_push(bio);
   SSL_set_bio(ssl, top, top);

   ctx = SSL_get_SSL_CTX(ssl);
   SSL_CTX_set_cookie_generate_cb(ctx, dtls_generate_cookie);
   SSL_CTX_set_cookie_verify_cb(ctx, dtls_verify_cookie);
   SSL_set_options(ssl, SSL_OP_COOKIE_EXCHANGE);

   DTLS_NONBLOCKING(fd, rv, dtls_accept_nb(ssl, fd, bio, deadline));
   if (rv == 1)
      dtls_hs_end(ssl, bio, 1);
   return rv;
}

/* DTLS client handshake; same results as ssl_dtls_accept(), or -3
 * when the peer refused the hello. */
int ssl_dtls_connect(SSL *ssl, int fd, long ms)
{
   BIO *bio, *top;
   struct sockaddr_storage peer;
   socklen_t peerlen = sizeof(peer);
   long long deadline = ms > 0 ? ossl_now_ms() + ms : 0;
   int rv;

   /* Unicon UDP sockets are unconnected; connect to open()'s peer. */
   if (sock_udp_connect_saved(fd) < 0)
      return 0;
   if (getpeername(fd, (struct sockaddr *)&peer, &peerlen) < 0)
      return 0;
   bio = BIO_new_dgram(fd, BIO_NOCLOSE);
   if (bio == NULL)
      return 0;
   BIO_ctrl(bio, BIO_CTRL_DGRAM_SET_CONNECTED, 0, &peer);
   top = dtls_hs_push(bio);
   SSL_set_bio(ssl, top, top);
   DTLS_NONBLOCKING(fd, rv, dtls_finish(ssl, fd, 0, deadline));
   if (rv == 1)
      dtls_hs_end(ssl, bio, 5);
   return rv;
}

#else /* OPENSSL_NO_DTLS */

int ssl_dtls_accept(SSL *ssl, int fd, long ms)
{
   (void)ssl;
   (void)fd;
   (void)ms;
   return 0;
}

int ssl_dtls_connect(SSL *ssl, int fd, long ms)
{
   (void)ssl;
   (void)fd;
   (void)ms;
   return 0;
}

#endif /* OPENSSL_NO_DTLS */

/*
 * Load the certificates and CRLs of an OpenSSL store URI, such as
 * "file:/etc/ssl/certs" or "org.openssl.winstore:", into ctx's
 * verification store. Returns 1 on success, 0 if the store cannot be
 * opened or holds no certificate.
 */
#if OPENSSL_VERSION_NUMBER >= 0x30000000L && !defined(LIBRESSL_VERSION_NUMBER)
int ssl_load_ca_store(SSL_CTX *ctx, const char *uri)
{
   return SSL_CTX_load_verify_store(ctx, uri) == 1;
}
#elif OPENSSL_VERSION_NUMBER >= 0x10101000L && !defined(LIBRESSL_VERSION_NUMBER)
int ssl_load_ca_store(SSL_CTX *ctx, const char *uri)
{
   X509_STORE *xs = SSL_CTX_get_cert_store(ctx);
   OSSL_STORE_CTX *sc;
   int certs = 0, more = 1;

   if (xs == NULL)
      return 0;
   sc = OSSL_STORE_open(uri, NULL, NULL, NULL, NULL);
   if (sc == NULL)
      return 0;
   while (more && !OSSL_STORE_eof(sc)) {
      OSSL_STORE_INFO *info = OSSL_STORE_load(sc);
      if (info == NULL) {
         /* Stop at an item the store cannot decode; keep what was read. */
         if (OSSL_STORE_error(sc))
            more = 0;
         continue;
      }
      switch (OSSL_STORE_INFO_get_type(info)) {
      case OSSL_STORE_INFO_CERT:
         if (X509_STORE_add_cert(xs, OSSL_STORE_INFO_get0_CERT(info)) == 1)
            certs++;
         break;
      case OSSL_STORE_INFO_CRL:
         X509_STORE_add_crl(xs, OSSL_STORE_INFO_get0_CRL(info));
         break;
      }
      OSSL_STORE_INFO_free(info);
   }
   OSSL_STORE_close(sc);
   ERR_clear_error();
   return certs > 0;
}
#else
int ssl_load_ca_store(SSL_CTX *ctx, const char *uri)
{
   (void)ctx;
   (void)uri;
   return 0;
}
#endif

#endif /* HAVE_LIBSSL */

#ifdef NT
#include <winsock2.h>
/*
 * Discard bytes already received, without waiting for more.  Windows
 * resets a connection closed with unread data, and the peer then loses
 * data it has not read yet.
 */
void sock_discard_unread(int fd)
{
   unsigned long mode = 1, avail;
   char buf[512];
   int i, n;
   long total = 0;

   if (ioctlsocket(fd, FIONBIO, &mode) != 0)
      return;
   for (i = 0; i < 8; i++) {
      while (total < DRAIN_LIMIT && (n = recv(fd, buf, sizeof buf, 0)) > 0)
         total += n;
      avail = 0;
      if (total >= DRAIN_LIMIT ||
          ioctlsocket(fd, FIONREAD, &avail) != 0 || avail == 0)
         break;
      Sleep(1);
      }
   /*
    * With no unread data, closesocket() closes gracefully and sends what
    * is already written.  No linger time is set: closesocket() would
    * fail on this non-blocking socket and leave the connection open.
    */
}
#endif                                  /* NT */
