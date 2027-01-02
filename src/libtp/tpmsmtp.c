/*
 * tpmsmtp.c: SMTP (RFC 821) method for libtp.
 *      (c) Copyright 2000 by Steve Lumos.  All rights reserved.
 */

#include "../h/config.h"

#ifdef STDC_HEADERS
#include <stdlib.h>
#include <stdio.h>
#include <string.h>
#ifndef HAVE_LIBPNG
#include <setjmp.h>
#endif                                  /* HAVE_LIBPNG */
#endif

#include <errno.h>
#include "tp.h"
#include "util.h"

int smtpclose(Tp_t* tp);

/*
 * Read one line of an SMTP reply.  Returns 1 if more lines of the same
 * reply follow ("250-..."), 0 if this was the last line, -1 on EOF or
 * error.  The buffer always holds a valid string on return, and the
 * line is drained to its end if it is longer than the buffer so that a
 * reply line is never mistaken for the start of the next one.
 */
static int smtpreadreply(Tpdisc_t* disc, char* buf, size_t n)
{
  ssize_t len = disc->readlnf(buf, n, disc);
  size_t blen;

  if (len <= 0) {
    buf[0] = '\0';
    return -1;
  }

  blen = strlen(buf);
  while (blen > 0 && buf[blen-1] != '\n') {
    char rest[256];
    if (disc->readlnf(rest, sizeof(rest), disc) <= 0) {
      break;
    }
    blen = strlen(rest);
    if (blen > 0 && rest[blen-1] == '\n') {
      break;
    }
  }
  return (strlen(buf) > 3 && buf[3] == '-') ? 1 : 0;
}

/* The text of a reply line, i.e. what follows "ddd " or "ddd-". */
static const char* smtpreplytext(const char* buf)
{
  return (strlen(buf) > 4) ? buf + 4 : "";
}

/*
 * Write a part of a message.  A line ends with CRLF, so a newline alone
 * gets its CR, and a dot that starts a line is doubled, so that a line
 * with only a dot does not end the message (RFC 5321 2.3.8, 4.5.2).
 * Returns n, or -1 if a write fails.
 */
ssize_t smtpwrite(Tp_t* tp, const char* s, size_t n)
{
  Tpdisc_t* disc = tp->disc;
  char buf[4096];
  size_t i, len = 0;
  int last = tp->lastbyte;

  for (i = 0; i < n; i++) {
    if (len > sizeof(buf) - 2) {
      if (disc->writef(buf, len, disc) < 0) {
        return -1;
      }
      len = 0;
    }
    if (s[i] == '.' && last == '\n') {
      buf[len++] = '.';
    }
    else if (s[i] == '\n' && last != '\r') {
      buf[len++] = '\r';
    }
    last = buf[len++] = s[i];
  }
  if (len > 0 && disc->writef(buf, len, disc) < 0) {
    return -1;
  }
  tp->lastbyte = last;
  return n;
}

int smtpbegin(Tp_t* tp, Tprequest_t* req)
{
  Tpdisc_t* disc = tp->disc;
  char buf[4096];
  int rc, more;

  if (!TPIN(tp, CONNECTED)) {
    if (disc->connectf(&tp->uri, disc) < 0) {
      TPSET(tp, BAD);
      return -1;
    }
    more = smtpreadreply(disc, buf, sizeof(buf));
    rc = atoi(buf);
    while (more > 0) {
      more = smtpreadreply(disc, buf, sizeof(buf));
    }
    if (more < 0) {
      rc = 421;                 /* connection dropped during greeting */
    }
    else
      errno = 0;                /* the server's refusal, no system error */
    if (rc == 421) {
      disc->closef(disc);
      TPSET(tp, BAD);
      disc->exceptf(TP_ECONNECT, tp->uri.host, disc);
      return -1;
    }
    TPSET(tp, CONNECTED);
  }

  switch (req->type)
  {
    case DATA:
      _tpsends(disc, "DATA\r\n");

      /* We have to handle the DATA response here.  tp_end() will return
       * the reponse from the end of the DATA transaction. */
      more = smtpreadreply(disc, buf, sizeof(buf));
      rc = atoi(buf);
      if (rc != 354) {
         errno = 0;             /* the server's refusal, no system error */
         disc->exceptf(TP_ECONNECT, "DATA", disc);
         return (-1);
         }
      while (more > 0) more = smtpreadreply(disc, buf, sizeof(buf));
      if (req->header) {
        disc->writef(req->header, strlen(req->header), disc);
      }
      tp->mailing = 1;
      tp->lastbyte = '\n';
      TPENTER(tp, WRITING);
      break;

    case HELO:
      _tpsends(disc, "HELO %s\r\n", req->args);
      break;

    case MAIL:
      _tpsends(disc, "MAIL FROM:<%s>\r\n", req->args);
      break;

    case RCPT:
      _tpsends(disc, "RCPT TO:<%s>\r\n", req->args);
      break;
  }
  return 1;
}

Tpresponse_t* smtpend(Tp_t* tp)
{
  Tpdisc_t* disc = tp->disc;
  Tpresponse_t* resp;
  char buf[4096];
  char msg[8192];
  size_t nleft;
  size_t len;
  const char *text;
  int more;

  resp = (Tpresponse_t*)disc->memf(sizeof(Tpresponse_t), disc);
  if (resp == NULL) {
    return NULL;
  }
  resp->sc = 0;
  resp->msg = NULL;
  resp->header = NULL;

  if (TPIN(tp, WRITING)) {
     if (tp->lastbyte != '\n') {
       disc->writef("\r\n", 2, disc);
       }
     tp->mailing = 0;
     disc->writef(".\r\n", 3, disc);
     }
  /*
   * Collect the text of every line of the reply.  nleft is the room
   * left in msg, not counting its terminating NUL; whatever does not
   * fit is read and dropped, so the reply is always consumed in full.
   */
  more = smtpreadreply(disc, buf, sizeof(buf));
  if (more < 0) {
    /* The server hung up: the library's own error, as in httpend(). */
    TPSET(tp, BAD);
    resp->sc = TP_ERRCODE + TP_EREAD;
    resp->msg = _tpastrcpy("No reply from the server", disc);
    return resp;
  }
  resp->sc = atoi(buf);
  msg[0] = '\0';
  nleft = sizeof(msg) - 1;
  for (;;) {
    text = smtpreplytext(buf);
    len = strlen(text);
    if (len > nleft) {
      len = nleft;
    }
    memcpy(msg + (sizeof(msg) - 1 - nleft), text, len);
    nleft -= len;
    msg[sizeof(msg) - 1 - nleft] = '\0';
    if (more <= 0) {
      break;
    }
    more = smtpreadreply(disc, buf, sizeof(buf));
  }

  resp->msg = _tpastrcpy(msg, disc);

  return resp;
}

int smtpclose(Tp_t* tp)
{
  Tpdisc_t* disc = tp->disc;

  if (!TPSTATE(tp, CLOSED)) {
    disc->writef("QUIT\r\n", 6, disc);
    disc->closef(disc);
  }

  TPSET(tp, CLOSED);
  return 1;
}

int smtpfree(Tp_t* tp, Tpresponse_t* resp)
{
  Tpdisc_t* disc = tp->disc;

  if (resp->msg) disc->freef(resp->msg, disc);
  if (resp->header) disc->freef(resp->header, disc);

  disc->freef(resp, disc);
  return 1;
}

static Tpmethod_t _tpmsmtp = { smtpbegin, smtpend, smtpclose, smtpfree, 0 };
Tpmethod_t* TpmSMTP = &_tpmsmtp;
