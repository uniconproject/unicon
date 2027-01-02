/*
 * tp.c: User functions for libtp.
 *       Copyright 2000 by Steve Lumos.  All rights reserved.
 */
#include <stdio.h>
#include <ctype.h>
#include <stdlib.h>
#include <string.h>

#include "../h/config.h"

#ifdef HAVE_STRINGS_H
#include <strings.h>  /* For strncasecmp() */
#endif
#include "tp.h"
#include "util.h"

void tp_free(Tp_t* tp)
{
  Tpdisc_t* disc;

  if (tp == NULL) {
    return;
  }
  disc = tp->disc;

  if (!TPSTATE(tp, CLOSED)) {
    tp->meth->closef(tp);
  }

  if (tp->uri.scheme) disc->freef(tp->uri.scheme, disc);
  if (tp->uri.user)   disc->freef(tp->uri.user, disc);
  if (tp->uri.pass)   disc->freef(tp->uri.pass, disc);
  if (tp->uri.host)   disc->freef(tp->uri.host, disc);
  if (tp->uri.sport)  disc->freef(tp->uri.sport, disc);
  if (tp->uri.path)   disc->freef(tp->uri.path, disc);

  disc->freef(tp->meth, disc);
  disc->freef(tp, disc);
}

void tp_freeresp(Tp_t* tp, Tpresponse_t* resp)
{
  if (resp != NULL) {
    tp->meth->freerespf(tp, resp);
  }
}

Tp_t* tp_new(URI* puri, Tpmethod_t* meth, Tpdisc_t* disc)
{
  Tp_t* tp;

  tp = (Tp_t*)disc->memf(sizeof(Tp_t), disc);
  if (!tp) {
    return NULL;
  }

  memset(tp, 0, sizeof(Tp_t));

  /* Deep copy the URI */
  tp->uri.status = puri->status;
  tp->uri.scheme = _tpastrcpy(puri->scheme, disc);
  tp->uri.user   = _tpastrcpy(puri->user, disc);
  tp->uri.pass   = _tpastrcpy(puri->pass, disc);
  tp->uri.host   = _tpastrcpy(puri->host, disc);
  tp->uri.sport  = _tpastrcpy(puri->sport, disc);
  tp->uri.af_family   = puri->af_family;
  tp->uri.port   = puri->port;
  tp->uri.is_explicit_port = puri->is_explicit_port;
  tp->uri.path   = _tpastrcpy(puri->path, disc);

  /*
   * Each handle gets its own copy of the method, since the method
   * carries the connection state.  Sharing the caller's (static)
   * method would let one connection's state leak into another.
   */
  tp->meth = (Tpmethod_t*)disc->memf(sizeof(Tpmethod_t), disc);
  if (!tp->meth) {
    disc->freef(tp, disc);
    return NULL;
  }
  memcpy(tp->meth, meth, sizeof(Tpmethod_t));
  tp->meth->state = CLOSED;

  /* Deep copy discipline because it might contain system specific,
     connection unique data (e.g. file descriptor on Unix). */
  tp->disc = disc->newdiscf(disc);
  if (!tp->disc) {
    disc->freef(tp->meth, disc);
    disc->freef(tp, disc);
    return NULL;
  }

  return tp;
}

Tpdisc_t* tp_newdisc(Tpdisc_t* disc)
{
  return (disc->newdiscf(disc));
}

int tp_begin(Tp_t* tp, Tprequest_t* req)
{
  return tp->meth->beginf(tp, req);
}

Tpresponse_t* tp_end(Tp_t* tp)
{
  return tp->meth->endf(tp);
}

Tpresponse_t* tp_sendreq(Tp_t* tp, Tprequest_t* req)
{
  tp->meth->beginf(tp, req);
  return tp->meth->endf(tp);
}

int tp_quickreq(Tp_t* tp, char* req, char* resp, size_t n)
{
  Tprequest_t tpreq;
  Tpresponse_t* tpresp = NULL;

  tpreq.type = GET;
  tpreq.header = req;
  tpresp = tp_sendreq(tp, &tpreq);
  if (tpresp == NULL) {
    return -1;
  }
  if (n > 0) {
    resp[0] = '\0';
    if (tpresp->msg) {
      strncpy(resp, tpresp->msg, n - 1);
      resp[n - 1] = '\0';
    }
  }
  tp->meth->freerespf(tp, tpresp);
  return 1;
}

/*
 * rawread, rawreadln: read the connection itself, pushed back bytes
 * first.
 */
static ssize_t rawread(Tp_t* tp, void* buf, size_t n)
{
  Tpdisc_t* disc = tp->disc;
  size_t nleft = n;
  char* p = buf;
  ssize_t nread;

  /* Deliver any pushed back bytes first */
  if (tp->rptr) {
    while (nleft > 0 && tp->rlen > 0) {
      *(p++) = *(tp->rptr++);
      nleft--;
      tp->rlen--;
    }
    if (tp->rlen == 0) {
      tp->rptr = NULL;
    }
  }

  if (nleft == 0) {
    return n;
  }

  nread = disc->readf(p, nleft, disc);
  if (nread < 0) {
    return (n > nleft) ? (ssize_t)(n - nleft) : -1;
  }
  return ((n - nleft) + nread);
}

static ssize_t rawreadln(Tp_t* tp, void* buf, size_t n)
{
  Tpdisc_t* disc = tp->disc;
  char* p = buf;
  size_t nleft = n;

  if (n == 0) {
    return (-1);
  }

  /*
   * Deliver any pushed back bytes first.  Same contract as the
   * discipline's readlnf: at most n-1 characters plus a terminating
   * NUL; the count returned includes the newline if one was read.
   */
  if (tp->rptr) {
    ssize_t nread;

    while (nleft > 1 && tp->rlen > 0) {
      int c = *(tp->rptr++);
      tp->rlen--;
      *(p++) = c;
      nleft--;
      if (c == '\n') {
        break;
      }
    }
    if (tp->rlen == 0) {
      tp->rptr = NULL;
    }
    *p = '\0';
    if (p > (char *)buf && (p[-1] == '\n' || nleft <= 1)) {
      return (n - nleft);
    }

    nread = disc->readlnf(p, nleft, disc);
    if (nread < 0) {
      return (n > nleft) ? (ssize_t)(n - nleft) : -1;
    }
    return ((n - nleft) + nread);
  }

  return disc->readlnf(buf, n, disc);
}

/*
 * nextchunk: start the next chunk of a chunked body (RFC 9112 7.1).
 * Returns 1 with tp->chunkleft set, 0 at the last chunk (its trailer
 * is read), or -1 if the body is cut short or malformed.
 */
static int nextchunk(Tp_t* tp)
{
  char line[256];
  char* end;
  unsigned long size;
  ssize_t n;

  if (tp->chunkcrlf) {
    tp->chunkcrlf = 0;
    n = rawreadln(tp, line, sizeof(line));
    if (n <= 0 || (strcmp(line, "\r\n") != 0 && strcmp(line, "\n") != 0)) {
      tp->chunked = TP_CHUNKEND;
      return -1;
    }
  }

  n = rawreadln(tp, line, sizeof(line));
  if (n <= 0) {
    tp->chunked = TP_CHUNKEND;
    return -1;
  }
  if (!isxdigit((unsigned char)line[0])) {
    tp->chunked = TP_CHUNKEND;
    return -1;
  }
  size = strtoul(line, &end, 16);
  if (end == line) {
    tp->chunked = TP_CHUNKEND;
    return -1;
  }
  /* skip the rest of a long line of chunk extensions */
  while (line[n-1] != '\n') {
    n = rawreadln(tp, line, sizeof(line));
    if (n <= 0) {
      tp->chunked = TP_CHUNKEND;
      return -1;
    }
  }

  if (size == 0) {
    /* trailer fields, up to an empty line */
    do {
      n = rawreadln(tp, line, sizeof(line));
    } while (n > 0 && strcmp(line, "\r\n") != 0 && strcmp(line, "\n") != 0);
    tp->chunked = TP_CHUNKEND;
    return 0;
  }

  tp->chunkleft = size;
  return 1;
}

static ssize_t chunkread(Tp_t* tp, char* buf, size_t n)
{
  size_t got = 0, want;
  ssize_t r;
  int rc;

  while (got < n && tp->chunked == TP_CHUNKED) {
    if (tp->chunkleft == 0) {
      rc = nextchunk(tp);
      if (rc < 0) {
        return (got > 0) ? (ssize_t)got : -1;
      }
      if (rc == 0) {
        break;
      }
    }
    want = n - got;
    if (want > tp->chunkleft) {
      want = tp->chunkleft;
    }
    r = rawread(tp, buf + got, want);
    if (r <= 0) {
      tp->chunked = TP_CHUNKEND;
      return (got > 0) ? (ssize_t)got : -1;
    }
    got += r;
    tp->chunkleft -= r;
    if (tp->chunkleft == 0) {
      tp->chunkcrlf = 1;
    }
    if ((size_t)r < want) {
      tp->chunked = TP_CHUNKEND;  /* cut short */
      break;
    }
  }
  return got;
}

static ssize_t chunkreadln(Tp_t* tp, char* buf, size_t n)
{
  size_t got = 0, lim;
  ssize_t r;
  int rc;

  if (n == 0) {
    return (-1);
  }
  buf[0] = '\0';
  while (got + 1 < n && tp->chunked == TP_CHUNKED) {
    if (tp->chunkleft == 0) {
      rc = nextchunk(tp);
      if (rc < 0) {
        if (got == 0) {
          return -1;
        }
        break;
      }
      if (rc == 0) {
        break;
      }
    }
    lim = n - got;
    if (lim > tp->chunkleft + 1) {
      lim = tp->chunkleft + 1;
    }
    r = rawreadln(tp, buf + got, lim);
    if (r <= 0) {
      tp->chunked = TP_CHUNKEND;
      break;
    }
    if ((size_t)r == lim) {
      r--;  /* a full buffer counts its terminating NUL */
    }
    got += r;
    tp->chunkleft -= r;
    if (tp->chunkleft == 0) {
      tp->chunkcrlf = 1;
    }
    if (buf[got-1] == '\n') {
      break;
    }
  }
  buf[got] = '\0';
  /* like readlnf, a line cut off by the buffer's size returns n */
  if (got > 0 && got + 1 == n && buf[got-1] != '\n') {
    return n;
  }
  return got;
}

/*
 * lenread, lenreadln: read a body of known length, stopping at its
 * end rather than waiting for the server to close the connection.
 */
static ssize_t lenread(Tp_t* tp, char* buf, size_t n)
{
  ssize_t r;

  if (tp->bodyleft == 0) {
    return 0;
  }
  if (n > tp->bodyleft) {
    n = tp->bodyleft;
  }
  r = rawread(tp, buf, n);
  if (r > 0) {
    tp->bodyleft -= r;
  }
  return r;
}

static ssize_t lenreadln(Tp_t* tp, char* buf, size_t n)
{
  size_t lim, got;
  ssize_t r;

  if (n == 0) {
    return (-1);
  }
  if (tp->bodyleft == 0) {
    buf[0] = '\0';
    return 0;
  }
  lim = n;
  if (lim > tp->bodyleft + 1) {
    lim = tp->bodyleft + 1;
  }
  r = rawreadln(tp, buf, lim);
  if (r <= 0) {
    return r;
  }
  got = ((size_t)r == lim) ? lim - 1 : (size_t)r;  /* NUL in a full buffer */
  tp->bodyleft -= got;
  /* like readlnf, a line cut off by the buffer's size returns n */
  if (got > 0 && got + 1 == n && buf[got-1] != '\n') {
    return n;
  }
  return got;
}

ssize_t tp_read(Tp_t* tp, void* buf, size_t n)
{
  Tpdisc_t* disc = tp->disc;

  if (!TPSTATE(tp, READING)) {
    int rc = disc->exceptf(TP_STATENOTREADING, tp, disc);
    if (!(rc == TP_TRYAGAIN && TPSTATE(tp, READING))) {
      return (-1);
    }
  }

  if (tp->chunked) {
    return chunkread(tp, buf, n);
  }
  if (tp->haslen) {
    return lenread(tp, buf, n);
  }
  return rawread(tp, buf, n);
}

ssize_t tp_readln(Tp_t* tp, void* buf, size_t n)
{
  Tpdisc_t* disc = tp->disc;

  if (!TPSTATE(tp, READING)) {
    int rc = disc->exceptf(TP_STATENOTREADING, tp, disc);
    if (!(rc == TP_TRYAGAIN && TPSTATE(tp, READING))) {
      return (-1);
    }
  }

  if (tp->chunked) {
    return chunkreadln(tp, buf, n);
  }
  if (tp->haslen) {
    return lenreadln(tp, buf, n);
  }
  return rawreadln(tp, buf, n);
}

ssize_t tp_write(Tp_t* tp, void* buf, size_t n)
{
  Tpdisc_t* disc = tp->disc;

  if (!TPSTATE(tp, WRITING)) {
    int rc = disc->exceptf(TP_STATENOTWRITING, tp, disc);
    if (!(rc == TP_TRYAGAIN && TPSTATE(tp, WRITING))) {
      return (-1);
    }
  }
  if (tp->mailing) {
    return smtpwrite(tp, buf, n);
  }
  return (disc->writef(buf, n, disc));
}

char* tp_headerfield(char *header, char *field)
{
  char *line;
  size_t flen;

  if (header == NULL || field == NULL) {
    return NULL;
  }

  flen = strlen(field);
  /* tolerate a field name given with its trailing ':' */
  while (flen > 0 && field[flen-1] == ':') {
    flen--;
  }
  if (flen == 0) {
    return NULL;
  }

  /*
   * Look first for a line that starts with the field name followed by
   * ':', so that a name is not found inside another field's name or
   * value when the header has the field itself.
   */
  for (line = header; line != NULL && *line != '\0'; ) {
    if (strncasecmp(line, field, flen) == 0) {
      char *val = line + flen;

      while (*val == ' ' || *val == '\t') {
        val++;
      }
      if (*val == ':') {
        val++;
        while (*val == ' ' || *val == '\t') {
          val++;
        }
        return val;
      }
    }
    line = strchr(line, '\n');
    if (line != NULL) {
      line++;
    }
  }

  /*
   * Otherwise do as this function always did: take the first place the
   * text occurs anywhere in the header, and the value that follows the
   * next ':' on that line.  Programs may ask for part of a name.
   */
  line = _tpstrcasestr(header, field);
  if (line != NULL) {
    char *val = line + strcspn(line, ":\r\n");
    if (*val != ':') {
      return NULL;
    }
    while (*val == ':' || *val == ' ' || *val == '\t') {
      val++;
    }
    return val;
  }
  return NULL;
}

