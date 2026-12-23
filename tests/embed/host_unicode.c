/*
 * Text outside ASCII in both directions.  The host gives and gets bytes
 * whether or not the run-time system counts characters (configure
 * --enable-unicode); sizes and subscripts are Unicon's, so they count
 * characters only there.
 */
#include <stdio.h>
#include <string.h>
#include "unicon.h"

#define CAFE "caf\xc3\xa9 \xe2\x86\x92"         /* 9 bytes, 6 characters */

static unicon_program prog;
static int uni;                 /* does the build count characters? */

static void check(const char *what, int ok)
{
   printf("%s: %s\n", what, ok ? "ok" : "wrong");
}

static unicon_value call(const char *name, unicon_value arg)
{
   unicon_value f = unicon_proc(prog, name), r = NULL;
   unicon_call(f, &arg, arg != NULL, &r);
   unicon_release(f);
   return r;
}

/* does v read as the len bytes of s? */
static int reads(unicon_value v, const char *s)
{
   size_t len = 0;
   const char *t = unicon_getstring(v, &len);
   return t != NULL && len == strlen(s) && memcmp(t, s, len + 1) == 0;
}

int main(void)
{
   unicon_options opts = {0};
   unicon_value lit, host, text = NULL, v, w, T, items[2];
   long long n;
   int i;

   setvbuf(stdout, NULL, _IONBF, 0);
   opts.quiet = 1;
   if (unicon_init(&opts) != UNICON_OK || !(prog = unicon_load("embedlib"))) {
      printf("no program: %s\n", unicon_errortext());
      return 1;
      }
   v = unicon_proc(prog, "unicode");
   uni = v != NULL;
   unicon_release(v);

   /* a literal of the program, read by the host */
   lit = call("cafe", NULL);
   check("literal bytes", reads(lit, CAFE));
   check("literal size", unicon_size(lit) == (uni ? 6 : 9));
   check("type", strcmp(unicon_type(lit), "string") == 0);

   /* a string of the host is bytes, and unicode() makes it text */
   host = unicon_string(CAFE);
   check("host bytes", reads(host, CAFE));
   check("host size", unicon_size(host) == 9);
   v = call("samecafe", host);
   check("host string equals the literal", v != NULL);
   unicon_release(v);
   text = uni ? call("unicode", host) : unicon_copy(host);
   check("text bytes", reads(text, CAFE));
   check("text size", unicon_size(text) == (uni ? 6 : 9));

   /* characters */
   v = unicon_index(text, 4);
   check("character", reads(v, uni ? "\xc3\xa9" : "\xc3"));
   unicon_release(v);
   v = unicon_index(text, uni ? 7 : 10);
   check("past the end", v == NULL);
   items[0] = host;
   items[1] = text;
   v = unicon_list(items, 2);
   w = call("spell", v);
   check("joined", reads(w, CAFE "." CAFE "."));
   unicon_release(v);
   unicon_release(w);

   /* a table's keys, text in the program and bytes from the host */
   T = call("wordtable", NULL);
   v = unicon_string("\xe2\x86\x92");
   w = unicon_subscript(T, v);
   check("table key", unicon_getint(w, &n) && n == 2);
   unicon_release(v);
   unicon_release(w);
   unicon_release(T);

   /* csets, of characters or of bytes */
   v = call("letters", NULL);
   check("cset size", unicon_size(v) == (uni ? 3 : 6));
   check("cset bytes", reads(v, uni ? "a\xc3\xa9\xe2\x86\x92" :
                                      "a\x86\x92\xa9\xc3\xe2"));
   check("cset type", strcmp(unicon_type(v), "cset") == 0);

   /* values kept across collections */
   w = unicon_int(3000);
   unicon_release(call("churn", w));
   unicon_release(w);
   check("text after collections", reads(text, CAFE) && reads(lit, CAFE) &&
         unicon_size(text) == (uni ? 6 : 9));
   check("cset after collections", unicon_size(v) == (uni ? 3 : 6));
   unicon_release(v);

   /* scanning text, before and after an error ends a scan of it */
   for (i = 0; i < 2; i++) {
      v = call("rest", text);
      check("rest", reads(v, "\xe2\x86\x92"));
      unicon_release(v);
      v = call("scanfail", text);
      check("error in a scan", v == NULL && unicon_status() == UNICON_ERROR);
      }

   /* the value that an error names */
   v = call("bad", text);
   w = unicon_errorvalue();
   check("offending value", v == NULL && unicon_errornumber() == 102 &&
         reads(w, CAFE));
   unicon_release(w);

   unicon_release(lit);
   unicon_release(host);
   unicon_release(text);

   /* a longer string than the run-time system has */
   v = unicon_stringn("x", (size_t)-1);
   check("too long", v == NULL && unicon_errornumber() == 306);
   return 0;
}
