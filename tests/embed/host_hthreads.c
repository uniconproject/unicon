/*
 * Eight host threads call into the runtime at once, with collections
 * and run-time errors among the calls.
 */
#include <stdio.h>
#include <string.h>
#include <pthread.h>
#include "unicon.h"

#define NTHREADS 8
#define ROUNDS 300

static unicon_program prog;

static void *work(void *arg)
{
   long id = (long)arg, bad = 0;
   int i;
   unicon_value greet = unicon_proc(prog, "greet");
   unicon_value churn = unicon_proc(prog, "churn");
   unicon_value add = unicon_proc(prog, "add");
   unicon_value err = unicon_proc(prog, "bad");
   unicon_value backto = unicon_proc(prog, "backto");

   for (i = 0; i < ROUNDS; i++) {
      char buf[64], want[80];
      unicon_value a[2], r;
      long long n;

      snprintf(buf, sizeof buf, "t%ld-%d", id, i);
      snprintf(want, sizeof want, "Hello, %s!", buf);
      a[0] = unicon_string(buf);
      if (unicon_call(greet, a, 1, &r) != UNICON_OK ||
          strcmp(unicon_getstring(r, NULL), want))
         bad++;
      unicon_release(r); unicon_release(a[0]);

      a[0] = unicon_int(50);
      if (unicon_call(churn, a, 1, &r) != UNICON_OK) bad++;
      unicon_release(r); unicon_release(a[0]);

      a[0] = unicon_int(id); a[1] = unicon_int(i);
      if (unicon_call(add, a, 2, &r) != UNICON_OK ||
          !unicon_getint(r, &n) || n != id + i)
         bad++;
      unicon_release(r); unicon_release(a[0]); unicon_release(a[1]);

      if (i % 50 == 0) {
         a[0] = unicon_string("x");
         if (unicon_call(err, a, 1, &r) != UNICON_ERROR ||
             unicon_errornumber() != 102)
            bad++;
         unicon_release(a[0]);

         a[0] = unicon_int(i);
         if (unicon_call(backto, a, 1, &r) != UNICON_OK ||
             !unicon_getint(r, &n) || n != i + 1)
            bad++;
         unicon_release(r); unicon_release(a[0]);
         }
      }
   unicon_release(greet); unicon_release(churn);
   unicon_release(add); unicon_release(err); unicon_release(backto);
   return (void *)bad;
}

int main(void)
{
   unicon_options opts = {0};
   pthread_t t[NTHREADS];
   long i, bad = 0;
   void *rv;

   opts.quiet = 1;
   unicon_init(&opts);
   if (!(prog = unicon_load("embedlib"))) {
      printf("unicon_load failed: %s\n", unicon_errortext());
      return 1;
      }
   for (i = 0; i < NTHREADS; i++)
      pthread_create(&t[i], NULL, work, (void *)i);
   for (i = 0; i < NTHREADS; i++) {
      pthread_join(t[i], &rv);
      bad += (long)rv;
      }
   printf("%d threads, %d calls each: %ld wrong\n", NTHREADS, ROUNDS * 3, bad);
   return bad != 0;
}
