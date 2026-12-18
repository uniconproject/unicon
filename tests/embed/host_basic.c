/*
 * Calls into a loaded Unicon program from C: results, failure, run-time
 * errors and exit() reported to the caller, values in both directions,
 * and handles kept across garbage collections.
 */
#include <stdio.h>
#include "unicon.h"

static unicon_program prog;

static int call(const char *name, unicon_value *args, int n, unicon_value *r)
{
   return unicon_call(unicon_proc(prog, name), args, n, r);
}

int main(void)
{
   unicon_options opts = {0};
   unicon_value a[2], r, e, keep;
   long long n;
   double d;
   int st, i;

   setvbuf(stdout, NULL, _IONBF, 0);
   opts.quiet = 1;
   if (unicon_init(&opts) != UNICON_OK) {
      puts("unicon_init failed");
      return 1;
      }
   if (!(prog = unicon_load("embedlib"))) {
      printf("unicon_load failed: %s\n", unicon_errortext());
      return 1;
      }

   a[0] = unicon_int(2); a[1] = unicon_int(40);
   st = call("add", a, 2, &r);
   unicon_getint(r, &n);
   printf("add: status %d, %lld, %s, %s\n", st, n, unicon_type(r),
      unicon_image(r));
   unicon_release(r); unicon_release(a[0]); unicon_release(a[1]);

   a[0] = unicon_real(1.5); a[1] = unicon_string("2");
   st = call("add", a, 2, &r);
   unicon_getreal(r, &d);
   printf("add real: status %d, %g, %s\n", st, d, unicon_type(r));
   unicon_release(r); unicon_release(a[0]); unicon_release(a[1]);

   a[0] = unicon_stringn("wor\0ld", 6);
   st = call("greet", a, 1, &r);
   {
   size_t len;
   const char *s = unicon_getstring(r, &len);
   printf("greet: status %d, length %zu, image %s\n", st, len,
      unicon_image(r));
   (void)s;
   }
   unicon_release(r); unicon_release(a[0]);

   a[0] = unicon_int(5);
   st = call("squares", a, 1, &r);
   unicon_release(a[0]);
   printf("squares: status %d, size %lld, %s:", st, unicon_size(r),
      unicon_type(r));
   for (i = 1; i <= unicon_size(r); i++) {
      e = unicon_index(r, i);
      unicon_getint(e, &n);
      printf(" %lld", n);
      unicon_release(e);
      }
   e = unicon_index(r, 6);
   printf("; [6] %s\n", e ? "present" : "absent");
   a[0] = r;
   st = call("mean", a, 1, &r);
   unicon_getreal(r, &d);
   printf("mean: status %d, %g\n", st, d);
   unicon_release(r); unicon_release(a[0]);

   {
   unicon_value items[3];
   items[0] = unicon_int(1); items[1] = unicon_string("two");
   items[2] = unicon_null();
   r = unicon_list(items, 3);
   printf("list: %s, size %lld, [2] ", unicon_image(r), unicon_size(r));
   e = unicon_index(r, 2);
   printf("%s, ", unicon_getstring(e, NULL));
   unicon_release(e);
   e = unicon_index(r, 3);
   printf("[3] null %d\n", unicon_isnull(e));
   unicon_release(e);
   keep = unicon_int(-1);
   e = unicon_subscript(r, keep);
   printf("subscript [-1]: %s\n", unicon_image(e));
   unicon_release(e); unicon_release(keep); unicon_release(r);
   for (i = 0; i < 3; i++) unicon_release(items[i]);
   }

   printf("size of 7: %lld, of \"abc\": %lld\n",
      unicon_size(r = unicon_int(7)), unicon_size(e = unicon_string("abc")));
   unicon_release(r); unicon_release(e);
   if (unicon_getint(r = unicon_string("x12"), &n) == 0)
      printf("getint of \"x12\": no integer\n");
   unicon_release(r);

   a[0] = unicon_string("abc");
   st = call("bad", a, 1, &r);
   printf("bad: status %d, result %s, error %d, %s, status() %d\n", st,
      r ? "set" : "NULL", unicon_errornumber(), unicon_errortext(),
      unicon_status());
   e = unicon_errorvalue();
   printf("bad: offending value %s\n", e ? unicon_image(e) : "none");
   unicon_release(e); unicon_release(a[0]);

   st = call("nothing", NULL, 0, &r);
   printf("nothing: status %d, result %s\n", st, r ? "set" : "NULL");

   a[0] = unicon_int(7);
   st = call("quit", a, 1, &r);
   printf("quit: status %d, exit status %d\n", st, unicon_exitstatus());
   unicon_release(a[0]);

   a[0] = unicon_string("stopped");
   st = call("halt", a, 1, &r);
   printf("halt: status %d, exit status %d\n", st, unicon_exitstatus());
   unicon_release(a[0]);

   a[0] = unicon_int(1); a[1] = unicon_int(2);
   st = call("add", a, 2, &r);
   unicon_getint(r, &n);
   printf("add after exit: status %d, %lld\n", st, n);
   unicon_release(r); unicon_release(a[0]); unicon_release(a[1]);

   for (i = 0; i < 3; i++) {
      st = call("count", NULL, 0, &r);
      unicon_getint(r, &n);
      unicon_release(r);
      }
   r = unicon_global(prog, "counter");
   unicon_getint(r, &n);
   printf("counter: %lld\n", n);
   unicon_release(r);

   keep = unicon_string("kept across collections");
   a[0] = unicon_int(20000);
   st = call("churn", a, 1, &r);
   unicon_getint(r, &n);
   printf("churn: status %d, %lld; %s\n", st, n, unicon_getstring(keep, NULL));
   unicon_release(r); unicon_release(a[0]); unicon_release(keep);

   printf("missing procedure: %s\n", unicon_proc(prog, "nosuch") ? "found" :
      "NULL");
   r = unicon_proc(prog, "write");
   printf("built-in: %s\n", unicon_image(r));
   a[0] = unicon_string("written by Unicon");
   st = call("write", a, 1, NULL);
   printf("write: status %d\n", st);
   unicon_release(a[0]); unicon_release(r);

   r = unicon_proc(prog, "+");
   a[0] = unicon_int(3); a[1] = unicon_int(4);
   st = unicon_call(r, a, 2, &e);
   unicon_getint(e, &n);
   printf("operator +: status %d, %lld; ", st, n);
   unicon_release(e);
   st = unicon_call(r, a, 1, &e);
   unicon_getint(e, &n);
   printf("unary: status %d, %lld\n", st, n);
   unicon_release(e); unicon_release(a[0]); unicon_release(a[1]);
   unicon_release(r);
   r = unicon_proc(prog, "||");
   a[0] = unicon_string("con"); a[1] = unicon_string("cat");
   st = unicon_call(r, a, 2, &e);
   printf("operator ||: status %d, %s\n", st, unicon_getstring(e, NULL));
   unicon_release(e); unicon_release(a[0]); unicon_release(a[1]);
   unicon_release(r);

   /*
    * Reading a result or the offending value leaves the outcome of the
    * call in place.
    */
   a[0] = unicon_string("abc");
   st = call("bad", a, 1, NULL);
   e = unicon_errorvalue();
   printf("after errorvalue %s and image %s: status %d, error %d, %s\n",
      unicon_type(e), unicon_image(e), unicon_status(), unicon_errornumber(),
      unicon_errortext());
   unicon_release(e); unicon_release(a[0]);
   r = unicon_null();
   e = unicon_copy(r);
   printf("copy of &null: %s, null %d\n", e ? "a handle" : "NULL",
      unicon_isnull(e));
   unicon_release(e); unicon_release(r);

   printf("second load: %s, ", unicon_load("embedlib") ? "loaded" : "NULL");
   printf("%s\n", unicon_errortext());
   unicon_close();
   return 0;
}
