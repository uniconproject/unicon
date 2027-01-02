/*
 * tpdunix.c: Unix discipline for libtp.
 *      (c) Copyright 2000 by Steve Lumos.  All rights reserved.
 */

#define _UNIXDISC_C_

#include "../h/config.h"
#include "util.h"
#include "tp.h"
#include "tpdunix.h"

#ifdef STDC_HEADERS
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#endif

#ifdef HAVE_ERRNO_H
#include <errno.h>
#endif

#ifdef HAVE_UNISTD_H
#include <unistd.h>
#endif

#ifdef HAVE_NETDB_H
#include <netdb.h>
#endif

#ifdef HAVE_STRINGS_H
#include <strings.h>    /* For bzero(3) on Solaris */
#endif

#ifdef HAVE_SYS_TYPES_H
#include <sys/types.h>
#endif

#ifdef HAVE_SYS_SOCKET_H
#include <sys/socket.h>
#endif

#ifdef HAVE_NETINET_IN_H
#include <netinet/in.h>
#endif

#ifdef HAVE_ARPA_INET_H
#include <arpa/inet.h>  /* For inet_pton(3) */
#endif

#ifdef __HAIKU__
#include <poll.h>
#endif

#ifdef MSG_NOSIGNAL
# define TP_SEND_FLAGS MSG_NOSIGNAL
#else
# define TP_SEND_FLAGS 0
#endif

#define MAX_NAME_LOOKUPS 3
#ifndef MAXADDRS
# define MAXADDRS 35
#endif

void set_gaierrortext(int rc);
int sock_connect_blocking(int s, struct sockaddr *sa, int len);

int unixconnect(PURI puri, Tpdisc_t* tpdisc)
{
  Tpunixdisc_t* disc = (Tpunixdisc_t*)tpdisc;
  int rc;
  struct addrinfo hints, *res0, *res;
  char portbuf[16];
  const char *service;

  /*
   * The service is the port given in the URI, or else the scheme's
   * name, as it always was, so that a services database which maps a
   * scheme to a port of its own choosing is still honored.
   */
  service = puri->sport ? puri->sport : puri->scheme;

  memset(&hints, 0, sizeof(struct addrinfo));
  hints.ai_family = puri->af_family;
  hints.ai_socktype =  SOCK_STREAM;
  hints.ai_flags = 0;
  hints.ai_protocol = IPPROTO_TCP;
  hints.ai_canonname = NULL;
  hints.ai_addr = NULL;
  hints.ai_next = NULL;

  rc = getaddrinfo(puri->host, service, &hints, &res0);
  if (rc != 0 && !puri->sport && puri->port) {
    /*
     * The services database has no entry under the scheme's name;
     * "mailto" is not one, and a small system may have no database at
     * all.  Use the scheme's port number.
     */
    snprintf(portbuf, sizeof(portbuf), "%u", (unsigned)puri->port);
    rc = getaddrinfo(puri->host, portbuf, &hints, &res0);
  }
  if (rc != 0) {
    set_gaierrortext(rc);
    tpdisc->exceptf(TP_EHOST, NULL, tpdisc);
    return -1;
  }

  /*
   * Try each resolved address in turn and stop at the first one that
   * connects.  A socket that fails to connect is closed before moving
   * on.  Errors are only reported once every address has failed, since
   * the exception handler may not return.
   */
  disc->fd = -1;
  for (res = res0; res; res = res->ai_next) {
    if ((disc->fd = socket(res->ai_family, res->ai_socktype,
                           res->ai_protocol)) < 0) {
      continue;
    }

    if (sock_connect_blocking(disc->fd, res->ai_addr,
                              (int)res->ai_addrlen) == 0) {
      break;
    }

    {
      int saved_errno = errno;
      close(disc->fd);
      disc->fd = -1;
      errno = saved_errno;
    }
  }

  {
    int saved_errno = errno;
    freeaddrinfo(res0);
    errno = saved_errno;
  }
  if (disc->fd < 0) {
    /*
     * failed to create a socket to any of the resloved names or connect
     * If we get here, it's an error; errno is the last connect()'s.
     */
    tpdisc->exceptf(TP_ECONNECT, NULL, tpdisc);
    return -1;
  }

  return 1;
}

int unixclose(Tpdisc_t* tpdisc)
{
   Tpunixdisc_t* disc = (Tpunixdisc_t*)tpdisc;

   /* never close twice: the descriptor number may have been reused */
   if (disc->fd >= 0) {
      close(disc->fd);
      disc->fd = -1;
      }
   return 1;
}

void *unixmem(size_t n, Tpdisc_t* tpdisc)
{
  void *ret;

  if (n < 1) {
    return NULL;
  }

  ret = malloc(n);
  if (ret == NULL) {
    (void)tpdisc->exceptf(TP_EMEM, NULL, tpdisc);
    return NULL;
  }

  return (ret);
}

int unixfree(void *p, Tpdisc_t* tpdisc)
{
  free(p);
  return 1;
}

Tpdisc_t* unixnewdisc(Tpdisc_t* tpdisc)
{
  Tpunixdisc_t* newdisc = tpdisc->memf(sizeof(Tpunixdisc_t), tpdisc);

  if (newdisc == NULL) {
    return NULL;
  }
  memcpy(newdisc, tpdisc, sizeof(Tpunixdisc_t));
  return (Tpdisc_t*)newdisc;
}

#ifdef WIN32
int unixexcept(int type, void *obj, Tpdisc_t* tpdisc)
{
  switch(type) {
    case TP_ECONNECT:
      switch (WSAGetLastError()) {
        case EADDRNOTAVAIL:
        case ECONNREFUSED:
        case ENETUNREACH:
        case EADDRINUSE:
          return TP_RETURNERROR;
        default:
          return TP_RETURNERROR;
      }

    case TP_EHOST:
      return TP_RETURNERROR;

    case TP_EMEM:
      return TP_RETURNERROR;

    case TP_EREAD:
      if (WSAGetLastError() == EINTR) {
        return TP_TRYAGAIN;
      }
      else {
        ssize_t nread = (*(ssize_t*)obj);
        if (nread == 0) { /* EOF */
          return TP_DEFAULT;
        }
        else {
          return TP_RETURNERROR;
        }
      }

    case TP_ESOCKET:
      /* In theory, it may be possible to correct some errors
         (e.g. ENOBUFS) and return TP_TRYAGAIN. */
      return TP_RETURNERROR;

    case TP_EWRITE:
      if (WSAGetLastError() == EINTR) {
        return TP_TRYAGAIN;
      }
      else {
        return TP_RETURNERROR;
      }

    default:
      return TP_RETURNERROR;
  }
}
#else
int unixexcept(int type, void *obj, Tpdisc_t* tpdisc)
{
  switch(type) {
    case TP_ECONNECT:
      switch (errno) {
        case EADDRNOTAVAIL:
        case ECONNREFUSED:
        case ENETUNREACH:
        case EADDRINUSE:
          return TP_RETURNERROR;
        default:
          return TP_RETURNERROR;
      }

    case TP_EHOST:
      return TP_RETURNERROR;

    case TP_EMEM:
      return TP_RETURNERROR;

    case TP_EREAD:
      if (errno == EINTR) {
        return TP_TRYAGAIN;
      }
      else {
        ssize_t nread = (*(ssize_t*)obj);
        if (nread == 0) { /* EOF */
          return TP_DEFAULT;
        }
        else {
          return TP_RETURNERROR;
        }
      }

    case TP_ESOCKET:
      /* In theory, it may be possible to correct some errors
         (e.g. ENOBUFS) and return TP_TRYAGAIN. */
      return TP_RETURNERROR;

    case TP_EWRITE:
      if (errno == EINTR) {
        return TP_TRYAGAIN;
      }
      else {
        return TP_RETURNERROR;
      }

    default:
      return TP_RETURNERROR;
  }
}
#endif

/*
 * Receive up to n bytes.  On Haiku recv() can wait for ever on a connection
 * that the server has reset, but poll() sees the reset, so it waits first.
 */
static ssize_t unixrecv(int fd, void* buf, size_t n)
{
#ifdef __HAIKU__
  struct pollfd pfd;

  pfd.fd = fd;
  pfd.events = POLLIN;
  pfd.revents = 0;
  if (poll(&pfd, 1, -1) < 0) {
    return (-1);
  }
#endif
  return (recv(fd, buf, n, 0));
}

/* Similar to readn() from [RS98] */
ssize_t unixread(void* buf, size_t n, Tpdisc_t* tpdisc)
{
  Tpunixdisc_t* disc = (Tpunixdisc_t*)tpdisc;

  size_t  nleft;
  ssize_t nread;
  char*   ptr = buf;

  nleft = n;
  while (nleft > 0) {
    if ((nread = unixrecv(disc->fd, ptr, nleft)) <= 0) {
      int action = tpdisc->exceptf(TP_EREAD, &nread, tpdisc);
      if (action > 0) {
        nread = 0;
        continue;
      }
      else if (action == 0 && nread >= 0) {
        break;
      }
      else {
        return (-1);
      }
    }

    nleft -= nread;
    ptr += nread;
  }
  return (n - nleft);
}

/* Similar to readline() from [RS98] */
ssize_t unixreadln(void* buf, size_t maxlen, Tpdisc_t* tpdisc)
{
  Tpunixdisc_t* disc = (Tpunixdisc_t*)tpdisc;

  ssize_t n, rc;
  char    c;
  char*   ptr = buf;

  if (maxlen == 0) {
    return -1;
  }
  *ptr = '\0';  /* callers get a valid string even on EOF or error */

  for (n=1; n<maxlen; n++) {
  again:
    if ((rc = unixrecv(disc->fd, &c, 1)) == 1) {
      *ptr++ = c;
      if (c == '\n') {
        break;
      }
    }
    else {
      int action = tpdisc->exceptf(TP_EREAD, &rc, tpdisc);
      switch (action)
      {
        case TP_TRYAGAIN: goto again;
        case TP_DEFAULT:
          if (rc == 0 && n > 1 ){
            *ptr = '\0';
            return n-1;   /* no \n in this case */
          }
          return 0;
        case TP_RETURNERROR:
        default:          return -1;
      }
#if 0
      if (action TP_TRYAGAIN) {
        goto again;
      }
      else if (action == 0) {
        if (rc == 0) {  /* No data read */
          return (0);
        }
        else {         /* Some data read before error */
          break;
        }
      }
      else {
        return (-1);
      }
#endif
    }
  }

  *ptr = '\0';  /* Null terminate */
  return (n);
}

/* Similar to writen() from [RS98] */
ssize_t unixwrite(void* buf, size_t n, Tpdisc_t* tpdisc)
{
  Tpunixdisc_t* disc = (Tpunixdisc_t*)tpdisc;

  size_t nleft;
  ssize_t nwritten;
  const char* cp = buf;

  nleft = n;
  nwritten = 0;
  while(nleft > 0) {
    /* a peer that has gone away is an error to report, not a SIGPIPE */
    nwritten = send(disc->fd, cp, nleft, TP_SEND_FLAGS);
    if (nwritten <= 0) {
      int action = tpdisc->exceptf(TP_EWRITE, NULL, tpdisc);
      if (action <= 0) {
        return (-1);
      }
      else {
        nwritten = 0;
        continue;
      }
    }

    nleft -= nwritten;
    cp += nwritten;
  }

  return nwritten;
}

/* The Unix discipline */
static Tpunixdisc_t _tpdunix =
{ { unixconnect, unixclose, unixread, unixreadln,
    unixwrite, unixmem, unixfree, unixexcept, unixnewdisc, 0 }, -1 };

Tpdisc_t* TpdUnix = (Tpdisc_t *)&_tpdunix;

#ifdef HAVE_LIBSSL
extern int _tpssl_fileno(Tpdisc_t *disc);
#endif                                  /* HAVE_LIBSSL */

int tp_fileno(Tp_t *t)
{
   if (t == NULL || t->disc == NULL)
      return -1;
#ifdef HAVE_LIBSSL
   /* an SSL discipline is not a Tpunixdisc_t: it has no fd member */
   if (t->disc->writef != unixwrite)
      return _tpssl_fileno(t->disc);
#endif                                  /* HAVE_LIBSSL */
   return ((Tpunixdisc_t *)t->disc)->fd;
}
