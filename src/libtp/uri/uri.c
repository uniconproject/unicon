/**********************************************************************\
* uri.c: Parse URLs.                                                   *
* -------------------------------------------------------------------- *
*    (c) Copyright 1999-2000 by Steve Lumos.  All rights reserved.     *
\**********************************************************************/

/* See RFC 1738 <URL:http://www.ietf.org/rfc/rfc1738.txt>
 *     RFC 2396 <URL:http://www.ietf.org/rfc/rfc2396.txt> */

/* TODO:
 *
 *  - Handle PROXY if applicable */

#include <stdlib.h>
#include <string.h>
#include <errno.h>

#include "uri.h"
#include "uri_schm.h"

const char* const _uri_errlist[] = {
  "Success - No error",       /* 0 - URI_SUCCESS */
  "Malformed URI",            /* 1 - URI_EMALFORMED */
  "Missing username",         /* 2 - URI_NOUSER */
  "Unknown scheme",           /* 3 - URI_EUNKNOWNSCHEME */
  "System error (see errno)"  /* 4 - URI_ECHECKERRNO */
};

PURI uri_parse(char *uri, int af_fam)
{
  char *colon;
  PURI puri;

  puri = uri_new();
  if (puri == NULL) {
    return puri;
  }

  puri->af_family = af_fam;

  /* Get the scheme */
  colon = strchr(uri, ':');
  if (!colon) {
    puri->status = URI_EMALFORMED;
    return puri;
  }

  puri->scheme = (char *)malloc(colon - uri + 1);
  if (puri->scheme == NULL) {
    puri->status = URI_ECHECKERRNO;
    return puri;
  }
  puri->scheme[0] = '\0';
  strncat(puri->scheme, uri, colon - uri);

  /* Check for optional "URL:" */
  if (strcmp(puri->scheme, "URL") == 0) {
    uri_free(puri);
    /* no recursion: do not let "URL:URL:URL:..." eat the C stack */
    while (strncmp(colon+1, "URL:", 4) == 0) {
      colon += 4;
    }
    return uri_parse(colon+1, af_fam);
  }
  else {
    /* Call the parse function for this scheme */
    int i = 0;
    while (schemes[i] != 0) {
      if (!strcmp(schemes[i]->name, puri->scheme)) {
        /* Load default port here since different schemes
         * might use the same parser */
        puri->port = schemes[i]->port;
        puri->is_explicit_port = schemes[i]->is_explicit_port;
        return schemes[i]->parse(colon+1, puri);
      }
      i++;
    }
  }
  /* We don't have a parse function */
  puri->status = URI_EUNKNOWNSCHEME;
  return puri;
}

PURI uri_new(void)
{
  PURI puri = (PURI)malloc(sizeof(URI));

  if (puri == NULL) {
    return NULL;
  }

  puri->status = URI_SUCCESS;
  puri->af_family = 0;
  puri->scheme = NULL;
  puri->user = NULL;
  puri->pass = NULL;
  puri->host = NULL;
  puri->sport = NULL;
  puri->port = 0;
  puri->is_explicit_port = 0;
  puri->path = NULL;

  return puri;
}

/*
 * Extract the port from the text following the ':' of a host:port.
 * The port ends where the path begins; the path is not part of what is
 * handed to the resolver.  A port may be a number or the name of a
 * service.  Sets puri->sport, and puri->port as atoi() would, leaving
 * it zero for a name; returns 0 if the port is missing, is a number out
 * of range, or sport cannot be allocated.
 */
int _uri_setport(PURI puri, const char *s)
{
  size_t n = 0, i;
  long port = 0;

  while (s[n] != '\0' && s[n] != '/') {
    n++;
  }
  if (n == 0) {
    return 0;
  }
  for (i = 0; i < n && s[i] >= '0' && s[i] <= '9'; i++) {
    port = port * 10 + (s[i] - '0');
    if (port > 65535) {
      return 0;
    }
  }

  if (puri->sport != NULL) {
    free(puri->sport);
  }
  puri->sport = (char *)malloc(n + 1);
  if (puri->sport == NULL) {
    return 0;
  }
  memcpy(puri->sport, s, n);
  puri->sport[n] = '\0';
  puri->port = (unsigned short)port;
  return 1;
}

/* Free a URI and everything it points to. */
void uri_free(PURI puri)
{
  if (puri == NULL) {
    return;
  }

  if (puri->scheme != NULL) {
    free(puri->scheme);
  }

  if (puri->user != NULL) {
    free(puri->user);
  }

  if (puri->pass != NULL) {
    free(puri->pass);
  }

  if (puri->host != NULL) {
    free(puri->host);
  }

  if (puri->sport != NULL) {
    free(puri->sport);
  }
  /* (port is not a pointer) */

  if (puri->path != NULL) {
    free(puri->path);
  }

  free(puri);
}
