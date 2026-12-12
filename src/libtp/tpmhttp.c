/*
 * tpmhttp.c: HTTP (RFC 1945) Method for libtp
 *      (c) Copyright 2000 by Steve Lumos.  All rights reserved.
 */

/* TODO:
 *
 * - Do HTTP authentication if necessary. An Authorization header line
 *   can already be appended easily.
 */

#include "../h/config.h"

#ifdef STDC_HEADERS
#include <stdlib.h>
#include <stdio.h>
#include <string.h>
#endif

#ifdef HAVE_STRINGS_H
#include <strings.h> /* For bzero() on Solaris */
#endif

#include "tp.h"
#include "util.h"

const char* HTTP_VERSION = "1.0";

int httpbegin(Tp_t* tp, Tprequest_t* req)
{
  Tpdisc_t* disc;
  char buf[4096];

  disc = tp->disc;

  switch (req->type)
  {
    /* Why I think GET and HEAD can use the same code:
     *   1) Both want to go into the READING state to prevent
     *      writes from happening, and
     *   2) If they try to read after making a HEAD request,
     *      we'll get EOF, which is fine. */
    case GET: case HEAD:
      if (!TPSTATE(tp, CONNECTED)) {
        disc->connectf(&tp->uri, disc);
      }
      snprintf(buf, sizeof(buf), "%s %s HTTP/%s\r\n", 
               (req->type == GET) ? "GET" : "HEAD",
               tp->uri.path, HTTP_VERSION);
      disc->writef(buf, strlen(buf), disc);
      if (req->header) {
        disc->writef(req->header, strlen(req->header), disc);
      }
      disc->writef("\r\n", 2, disc);  /* End of header marker */
      TPENTER(tp, READING);
      break;

    case POST:
      if (!TPSTATE(tp, CONNECTED)) {
        disc->connectf(&tp->uri, disc);
      }
      snprintf(buf, sizeof(buf), "POST %s HTTP/%s\r\n", tp->uri.path, 
               HTTP_VERSION);
      disc->writef(buf, strlen(buf), disc);
      if (req->header) {
        disc->writef(req->header, strlen(req->header), disc);
      }
      disc->writef("\r\n", 2, disc); /* End of header marker */
      TPENTER(tp, WRITING);
      break;

    case PUT:
      if (!TPSTATE(tp, CONNECTED)) {
        disc->connectf(&tp->uri, disc);
      }
      snprintf(buf, sizeof(buf), "PUT %s HTTP/%s\r\n", tp->uri.path,
               HTTP_VERSION);
      disc->writef(buf, strlen(buf), disc);
      if (req->header) {
        disc->writef(req->header, strlen(req->header), disc);
      }
      disc->writef("\r\n", 2, disc);
      TPENTER(tp, WRITING);
      break;

    default:
      disc->exceptf(TPM_UNSUPPORTED, req, disc);
      return (-1);
  }

  return 1;
}

Tpresponse_t* httpend(Tp_t* tp)
{
  Tpdisc_t* disc = tp->disc;
  Tpresponse_t* resp;
  char buf[4096];
  char header[8192];
  size_t nleft;
  ssize_t n;
  int i, sc;

  TPLEAVE(tp, WRITING);

  resp = (Tpresponse_t*)disc->memf(sizeof(Tpresponse_t), disc);
  if (resp == NULL) {
    return NULL;
  }
  bzero(resp, sizeof(Tpresponse_t));
  /*
   * Until a status line is read, the response is the library's own
   * error, a code of TP_ERRCODE and up; msg says what went wrong.
   */
  resp->sc = TP_ERRCODE + TP_EREAD;
  resp->msg = _tpastrcpy("No reply from the server", disc);

  n = disc->readf(buf, 5, disc);
  if (n <= 0) {
    TPSET(tp, BAD);
    return resp;
  }

  if (n < 5 || memcmp("HTTP/", buf, 5) != 0) {
    /* We're talking to HTTP/0.9, so pushback the bytes we read */
    memcpy(tp->rbuf, buf, n);
    tp->rptr = tp->rbuf;
    tp->rlen = n;
    TPENTER(tp, READING);
    resp->sc = 200;
    if (resp->msg) disc->freef(resp->msg, disc);
    resp->msg = _tpastrcpy("OK (HTTP/0.9)", disc);
    return resp;
  }

  if (disc->readlnf(buf, sizeof(buf), disc) <= 0) {
    TPSET(tp, BAD);
    if (resp->msg) disc->freef(resp->msg, disc);
    resp->msg = _tpastrcpy("Incomplete status line from the server", disc);
    return resp;
  }

  /*
   * Manpage for sscanf says %n fills in an int, not a size_t.
   * %n is only stored if the whole status line matched, so start
   * from a known value and reject a status line without a code.
   */
  i = -1;
  sc = 0;
  if (sscanf(buf, "%*[0-9].%*[0-9] %d %n", &sc, &i) < 1 || i < 0 ||
      (size_t)i > strlen(buf)) {
    TPSET(tp, BAD);
    if (resp->msg) disc->freef(resp->msg, disc);
    resp->msg = _tpastrcpy("Bad status line from the server", disc);
    return resp;
  }
  resp->sc = sc;

  if (resp->msg) disc->freef(resp->msg, disc);
  resp->msg = _tptrimnewline(_tpastrcpy(buf+i, disc));

  header[0] = '\0';
  nleft = sizeof(header) - 1;
  for(;;) {
    ssize_t len = disc->readlnf(buf, sizeof(buf), disc);
    if (len < 0) {
      TPSET(tp, BAD);
      return resp;
    }

    if (len == 0) {
      break;
    }

    if (strcmp(buf, "\r\n") == 0) {
      break;
    }

    if (strcmp(buf, "\n") == 0) {
      break;
    }

    /*
     * Keep reading (and discarding) header lines once the buffer is
     * full, so that what is left on the connection is the body.
     */
    if (nleft > 0) {
      size_t blen = strlen(buf);
      strncat(header, buf, nleft);
      nleft -= (blen < nleft) ? blen : nleft;
    }
  }

  resp->header = _tptrimnewline(_tpastrcpy(header, disc));
  TPENTER(tp, READING);
  return resp;
}

int httpclose(Tp_t* tp)
{
  Tpdisc_t* disc = tp->disc;

  if (!TPSTATE(tp, CLOSED)) {
    disc->closef(disc);
  }

  TPSET(tp, CLOSED);
  return 1;
}

int httpfree(Tp_t* tp, Tpresponse_t* resp)
{
  Tpdisc_t* disc = tp->disc;

  if (resp->msg) disc->freef(resp->msg, disc);
  if (resp->header) disc->freef(resp->header, disc);

  disc->freef(resp, disc);
  return 1;
}

static Tpmethod_t _tpmhttp = { httpbegin, httpend, httpclose, httpfree, 0 };
Tpmethod_t* TpmHTTP = &_tpmhttp;
