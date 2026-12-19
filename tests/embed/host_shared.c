/*
 * Calls the C functions of libexported.so, which unicon -shared built
 * from exported.icn, as a C program calls any library.
 */
#include <stdio.h>
#include <limits.h>
#include "exported.h"
#include "other.h"

int main(void)
{
   unicon_options opts = {0};
   unicon_value v, e;
   const char *s;
   long long n;
   int r;

   setvbuf(stdout, NULL, _IONBF, 0);
   opts.quiet = 1;
   unicon_init(&opts);
   printf("add: %ld\n", add(40, 2));
   printf("mean: %g\n", mean(1, 2, 4.5f));
   s = greet("C");
   printf("greet: %s\n", s);
   printf("greet(NULL): %s\n", greet(NULL));
   hello();
   printf("wrap_byte: %d\n", wrap_byte(258));
   printf("even: %d %d\n", even(10), even(7));
   r = bad(1);
   printf("bad: %d, status %d, error %d %s\n", r, unicon_status(),
      unicon_errornumber(), unicon_errortext());
   r = quit(4);
   printf("quit: %d, status %d, exit status %d\n", r, unicon_status(),
      unicon_exitstatus());
   s = nothing();
   printf("nothing: %s, status %d\n", s ? s : "NULL", unicon_status());
   v = squares(5);
   e = unicon_index(v, 5);
   unicon_getint(e, &n);
   printf("squares: %s, [5] %lld, size %zu\n", unicon_image(v), n, size(v));
   unicon_release(e);
   unicon_release(v);
   printf("shout: %s\n", shout("from C"));
   printf("same64: %llu %llu\n", same64(ULLONG_MAX), same64(7));
   n = huge();
   printf("huge: %lld, status %d\n", n, unicon_status());
   printf("twice: %lu\n", twice(40000));
   /* a second library built with -shared cannot load its program */
   r = other(1);
   printf("other: %d, status %d, %s\n", r, unicon_status(),
      unicon_errortext());
   r = other(2);
   printf("other again: %d, status %d, %s\n", r, unicon_status(),
      unicon_errortext());
   printf("add after other: %ld\n", add(1, 2));
   return 0;
}
