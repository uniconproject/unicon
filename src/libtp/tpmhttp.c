/*
 * tpmhttp.c: HTTP/1.1 (RFC 9112) Method for libtp
 *      (c) Copyright 2000 by Steve Lumos.  All rights reserved.
 */

/* TODO:
 *
 * - Do HTTP authentication if necessary. An Authorization header line
 *   can already be appended easily.
 */

#include "../h/config.h"

#ifdef STDC_HEADERS
#include <ctype.h>
#include <stdlib.h>
#include <stdio.h>
#include <string.h>
#endif

#ifdef HAVE_STRINGS_H
#include <strings.h> /* For bzero() on Solaris */
#endif

#include "tp.h"
#include "util.h"

const char* HTTP_VERSION = "1.1";

int httpbegin(Tp_t* tp, Tprequest_t* req)
{
  Tpdisc_t* disc;
  char buf[4096];

  disc = tp->disc;
  tp->chunked = 0;
  tp->chunkleft = 0;
  tp->chunkcrlf = 0;
  tp->haslen = 0;
  tp->bodyleft = 0;
  tp->nobody = (req->type == HEAD);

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

/*
 * fieldvalue: if line is a header field named name, the start of its
 * value with its leading and trailing whitespace marked by *endp;
 * otherwise NULL.
 */
static char* fieldvalue(char* line, const char* name, char** endp)
{
  size_t len = strlen(name);
  char *val, *end;

  if (strncasecmp(line, name, len) != 0 || line[len] != ':') {
    return NULL;
  }
  val = line + len + 1;
  while (*val == ' ' || *val == '\t') {
    val++;
  }
  end = val + strcspn(val, "\r\n");
  while (end > val && (end[-1] == ' ' || end[-1] == '\t')) {
    end--;
  }
  *endp = end;
  return val;
}

/*
 * bodyfield: note what a header line says about how the body is
 * framed (RFC 9112 6): a Transfer-Encoding whose last coding is
 * "chunked", or a Content-Length.
 */
static void bodyfield(Tp_t* tp, char* line)
{
  char *val, *end, *p;
  unsigned long long len;

  if ((val = fieldvalue(line, "Transfer-Encoding", &end)) != NULL) {
    p = end;
    while (p > val && p[-1] != ',' && p[-1] != ' ' && p[-1] != '\t') {
      p--;
    }
    if (end - p == 7 && strncasecmp(p, "chunked", 7) == 0) {
      tp->chunked = TP_CHUNKED;
    }
  }
  else if ((val = fieldvalue(line, "Content-Length", &end)) != NULL) {
    len = 0;
    for (p = val; p < end && isdigit((unsigned char)*p); p++) {
      len = len * 10 + (*p - '0');
    }
    if (p == end && p > val) {
      tp->haslen = 1;
      tp->bodyleft = (size_t)len;
    }
  }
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

  for (;;) {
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

    tp->chunked = 0;
    tp->haslen = 0;
    tp->bodyleft = 0;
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

      bodyfield(tp, buf);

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

    /*
     * An interim 1xx reply (other than 101) is followed by the final
     * reply; read on to that one (RFC 9110 15.2).
     */
    if (sc < 100 || sc > 199 || sc == 101) {
      break;
    }
    if (disc->readf(buf, 5, disc) != 5 || memcmp("HTTP/", buf, 5) != 0) {
      TPSET(tp, BAD);
      if (resp->msg) disc->freef(resp->msg, disc);
      resp->msg = _tpastrcpy("Bad status line from the server", disc);
      return resp;
    }
  }

  /* A chunked body ignores any Content-Length; some replies have no body. */
  if (tp->chunked) {
    tp->haslen = 0;
  }
  if (tp->nobody || sc == 204 || sc == 304) {
    tp->chunked = 0;
    tp->haslen = 1;
    tp->bodyleft = 0;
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
