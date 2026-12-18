/*
 * Without the quiet option, a run-time error in a call is reported as
 * it is in a program run by iconx, and the call returns UNICON_ERROR.
 * The runtime then goes on serving calls.  unicon_init() is optional.
 */
#include <stdio.h>
#include "unicon.h"

int main(void)
{
   unicon_program prog;
   unicon_value bad, a, r;
   long long n;
   int st;

   setvbuf(stdout, NULL, _IONBF, 0);
   if (!(prog = unicon_load("embedlib"))) {
      printf("unicon_load failed: %s\n", unicon_errortext());
      return 1;
      }
   bad = unicon_proc(prog, "bad");
   a = unicon_string("xyz");
   st = unicon_call(bad, &a, 1, &r);
   fflush(stderr);
   printf("bad: status %d, error %d\n", st, unicon_errornumber());
   unicon_release(a);
   a = unicon_int(4);
   st = unicon_call(bad, &a, 1, &r);
   unicon_getint(r, &n);
   printf("bad: status %d, %lld\n", st, n);
   return 0;
}
