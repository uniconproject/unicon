/*
 * A call that starts Unicon threads and waits for them, made from the
 * host's main thread and from four host threads at once.
 */
#include <stdio.h>
#include <pthread.h>
#include "unicon.h"

static unicon_program prog;

static long long psum(long long n)
{
   unicon_value a = unicon_int(n), r;
   long long v = -1;
   if (unicon_call(unicon_proc(prog, "psum"), &a, 1, &r) == UNICON_OK)
      unicon_getint(r, &v);
   unicon_release(r); unicon_release(a);
   return v;
}

static void *work(void *arg)
{
   return (void *)(long)(psum(2000) != 4 * 2000LL * 2001 / 2);
}

int main(void)
{
   pthread_t t[4];
   long i, bad = 0;
   void *rv;

   if (!(prog = unicon_load("embedlib"))) {
      printf("unicon_load failed: %s\n", unicon_errortext());
      return 1;
      }
   printf("psum(10000): %lld\n", psum(10000));
   for (i = 0; i < 4; i++)
      pthread_create(&t[i], NULL, work, NULL);
   for (i = 0; i < 4; i++) {
      pthread_join(t[i], &rv);
      bad += (long)rv;
      }
   printf("4 host threads: %ld wrong\n", bad);
   return 0;
}
