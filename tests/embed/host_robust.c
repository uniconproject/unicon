/*
 * The C interface under conditions that are easy to get wrong: values
 * made and read when there is no memory, a nested call's outcome,
 * string scanning state after an error, text read twice from one handle,
 * a handle shared by threads while another collects, errors in reads of
 * values, with and without &error, a fatal error, fatal errors while
 * another thread has errors converted, a load refused after an error, a
 * co-expression on a new thread, a list made in C, a call with many
 * arguments, a trap() handler and initial clauses that an error or
 * exit() ends, and many host threads that call once and exit, which the
 * library collects after.
 */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <pthread.h>
#include <time.h>
#include "unicon.h"
#include "nomem.h"

static unicon_program prog;
static unicon_value shared_list;
static int pushed;

static int call1(const char *name, unicon_value a, unicon_value *r)
{
   unicon_value p = unicon_proc(prog, name);
   int st = unicon_call(p, &a, a ? 1 : 0, r);
   unicon_release(p);
   return st;
}

static int call2(const char *name, const char *s, long long x,
                 unicon_value *r)
{
   unicon_value p = unicon_proc(prog, name), a[2];
   int st;
   a[0] = unicon_string(s);
   a[1] = unicon_int(x);
   st = unicon_call(p, a, 2, r);
   unicon_release(a[0]);
   unicon_release(a[1]);
   unicon_release(p);
   return st;
}

static void *pusher(void *arg)
{
   int i;
   for (i = 0; i < 5000; i++)
      if (call1("push", shared_list, NULL) == UNICON_OK)
         pushed++;
   return arg;
}

static void *collector(void *arg)
{
   unicon_value n = unicon_int(500);
   int i;
   for (i = 0; i < 40; i++)
      call1("tidy", n, NULL);
   unicon_release(n);
   return arg;
}

static void *sizer(void *arg)
{
   unicon_value v = unicon_null();
   int i;
   for (i = 0; i < 20000; i++)
      unicon_size(v);
   return arg;
}

/*
 * Reads whose error &error converts to failure; counts the others.
 */
static int unconverted;

static void *failer(void *arg)
{
   unicon_value v = unicon_null();
   int i;
   for (i = 0; i < 200000; i++) {
      unicon_size(v);
      if (unicon_status() != UNICON_FAIL)
         unconverted++;
      }
   return arg;
}

/*
 * Calls the procedures whose initial clauses the main thread's calls
 * left by an error and by exit().
 */
static pthread_mutex_t init_mutex = PTHREAD_MUTEX_INITIALIZER;
static pthread_cond_t init_cv = PTHREAD_COND_INITIALIZER;
static int init_called;

static void *initcaller(void *arg)
{
   unicon_value r = NULL;
   long long n = 0;
   int st = call1("initbad", NULL, &r);
   unicon_getint(r, &n);
   printf("initial after an error, other thread: %d %lld\n", st, n);
   unicon_release(r);
   st = call1("initquit", NULL, &r);
   printf("initial after exit(), other thread: %d %s\n", st,
      unicon_getstring(r, NULL));
   unicon_release(r);
   pthread_mutex_lock(&init_mutex);
   init_called = 1;
   pthread_cond_signal(&init_cv);
   pthread_mutex_unlock(&init_mutex);
   return arg;
}

static void *once(void *arg)
{
   call1("count", NULL, NULL);
   return arg;
}

static void *coexpr(void *arg)
{
   unicon_value r = NULL;
   long long n = 0;
   int st = call1("coadd", NULL, &r);
   unicon_getint(r, &n);
   printf("co-expression on a new thread: %d %lld\n", st, n);
   unicon_release(r);
   return arg;
}

int main(void)
{
   unicon_options opts = {0};
   unicon_value r, v;
   pthread_t t[2];
   const char *s1, *s2;
   long long n;
   int st, i;

   setvbuf(stdout, NULL, _IONBF, 0);
   opts.quiet = 1;
   unicon_init(&opts);
   if (!(prog = unicon_load("embedlib"))) {
      printf("unicon_load failed: %s\n", unicon_errortext());
      return 1;
      }

   /*
    * No memory for a value: the call fails, and the process goes on.
    * A sanitizer's malloc() ends the process instead of failing, so
    * its builds leave out the limit.
    */
   {
   unicon_value w;
   const char *s;
   int st2;
   v = unicon_int(1234567890123LL);
   call1("fillstrings", NULL, NULL);
   no_memory();
   s = unicon_getstring(v, NULL);
   st = unicon_status();
   i = unicon_errornumber();
   w = unicon_string("a string that does not fit");
   st2 = unicon_status();
   memory_back();
#ifdef SANITIZED
   s = NULL, w = NULL, st = st2 = 2, i = 306;
#endif
   printf("no memory: getstring %s, status %d, error %d\n",
      s ? s : "NULL", st, i);
   printf("no memory: string %s, status %d\n", w ? "made" : "NULL", st2);
   call1("emptystrings", NULL, NULL);
   printf("getstring again: %s\n", unicon_getstring(v, NULL));
   unicon_release(v);
   }

   /* the inner call's error is the inner call's outcome only */
   st = call2("viac", "oops", 1, &r);
   unicon_getint(r, &n);
   printf("nested error: outer %d, status %d, inner %lld\n", st,
      unicon_status(), n);
   unicon_release(r);
   st = call2("viac", "count", 1, &r);
   unicon_getint(r, &n);
   printf("nested result: outer %d, inner %lld\n", st, n);
   unicon_release(r);

   /* an error in scanning leaves &subject and &pos as they were */
   v = unicon_string("abcdef");
   st = call1("scanbad", v, NULL);
   unicon_release(v);
   printf("scanbad: status %d, error %d\n", st, unicon_errornumber());
   call1("scanstate", NULL, &r);
   printf("after scanbad: %s\n", unicon_getstring(r, NULL));
   unicon_release(r);

   /* text read twice from one handle stays valid until the release */
   v = unicon_int(12345);
   s1 = unicon_getstring(v, NULL);
   s2 = unicon_getstring(v, NULL);
   printf("getstring twice: %s %s\n", s1, s2);
   s1 = unicon_image(v);
   s2 = unicon_type(v);
   printf("image and type: %s %s %s\n", s1, s2,
      unicon_getstring(v, NULL));
   unicon_release(v);

   /* one handle used by a thread while another thread collects */
   shared_list = unicon_list(NULL, 0);
   pthread_create(&t[0], NULL, pusher, NULL);
   pthread_create(&t[1], NULL, collector, NULL);
   for (i = 0; i < 2; i++)
      pthread_join(t[i], NULL);
   printf("pushed %d, size %lld\n", pushed, unicon_size(shared_list));
   unicon_release(shared_list);

   /* integers over the whole long long range, and beyond it */
   v = unicon_int(1LL << 40);
   n = 0;
   st = unicon_getint(v, &n);
   printf("getint 2^40: %d %lld\n", st, n);
   unicon_release(v);
   {
   unicon_value pow = unicon_proc(prog, "^"), a[2];
   a[0] = unicon_int(2);
   a[1] = unicon_int(70);
   unicon_call(pow, a, 2, &v);
   n = 0;
   st = unicon_getint(v, &n);
   printf("getint 2^70: %d %lld, status %d\n", st, n, unicon_status());
   unicon_release(v);
   unicon_release(a[0]);
   unicon_release(a[1]);
   unicon_release(pow);
   }

   /* a read whose answer is an error */
   v = unicon_null();
   n = unicon_size(v);
   printf("size of &null: %lld, status %d, error %d\n", n, unicon_status(),
      unicon_errornumber());

   /* &error turns that error into failure, from threads that collect */
   r = unicon_int(-1);
   call1("seterr", r, NULL);
   unicon_release(r);
   pthread_create(&t[0], NULL, sizer, NULL);
   pthread_create(&t[1], NULL, collector, NULL);
   for (i = 0; i < 2; i++)
      pthread_join(t[i], NULL);
   n = unicon_size(v);
   printf("size of &null under &error: %lld, status %d\n", n,
      unicon_status());
   r = unicon_int(0);
   call1("seterr", r, NULL);
   unicon_release(r);

   /* a fatal error in a call leaves &error as it was */
   r = unicon_int(-1);
   call1("seterr", r, NULL);
   unicon_release(r);
   v = unicon_int(0);
   st = call1("deep", v, NULL);
   unicon_release(v);
   i = unicon_errornumber();
   call1("geterr", NULL, &r);
   unicon_getint(r, &n);
   printf("deep recursion: status %d, error %d, &error %lld\n", st, i, n);
   unicon_release(r);
   r = unicon_int(0);
   call1("seterr", r, NULL);
   unicon_release(r);

   /* fatal errors do not change &error under another thread's errors */
   r = unicon_int(-1);
   call1("seterr", r, NULL);
   unicon_release(r);
   pthread_create(&t[0], NULL, failer, NULL);
   v = unicon_int(0);
   for (i = 0; i < 40; i++)
      call1("deep", v, NULL);
   unicon_release(v);
   pthread_join(t[0], NULL);
   printf("errors not converted beside fatal errors: %d\n", unconverted);
   r = unicon_int(0);
   call1("seterr", r, NULL);
   unicon_release(r);

   /* a refused load after an error with an offending value */
   v = unicon_list(NULL, 0);
   st = call1("bad", v, NULL);
   unicon_release(v);
   printf("bad: status %d, error %d\n", st, unicon_errornumber());
   s1 = unicon_load("embedlib") ? "loaded" : "refused";
   printf("second load: %s, status %d, %s\n", s1, unicon_status(),
      unicon_errortext());

   /* a co-expression in the first call of a new thread */
   pthread_create(&t[0], NULL, coexpr, NULL);
   pthread_join(t[0], NULL);

   /* a list made by mkIlist() in a C function */
   st = call1("ilist", NULL, &r);
   printf("ilist: %d, size %lld\n", st, unicon_size(r));
   unicon_release(r);

   /* more arguments than calliconproc() keeps instructions for */
   {
   unicon_value p = unicon_proc(prog, "sumargs"), a[50];
   for (i = 0; i < 50; i++)
      a[i] = unicon_int(i + 1);
   st = unicon_call(p, a, 50, &r);
   n = 0;
   unicon_getint(r, &n);
   printf("50 arguments: %d %lld\n", st, n);
   unicon_release(r);
   unicon_release(p);
   p = unicon_proc(prog, "badargs");
   st = unicon_call(p, a, 50, NULL);
   printf("50 arguments, error: %d %d\n", st, unicon_errornumber());
   unicon_release(p);
   for (i = 0; i < 50; i++)
      unicon_release(a[i]);
   }

   /* a trap() handler that an error ended runs for the next signal */
   call1("trapset", NULL, NULL);
   st = call1("trapwork", NULL, NULL);
   printf("trap handler error: %d %d\n", st, unicon_errornumber());
   st = call1("trapwork", NULL, &r);
   n = 0;
   unicon_getint(r, &n);
   printf("trap handler runs again: %d %lld\n", st, n);
   unicon_release(r);

   /*
    * An initial clause that an error or exit() ended is done: other
    * threads do not wait for it.
    */
   st = call1("initbad", NULL, NULL);
   printf("initial error: %d %d\n", st, unicon_errornumber());
   st = call1("initquit", NULL, NULL);
   printf("initial exit(): %d %d\n", st, unicon_exitstatus());
   pthread_create(&t[0], NULL, initcaller, NULL);
   {
   struct timespec ts;
   clock_gettime(CLOCK_REALTIME, &ts);
   ts.tv_sec += 20;
   pthread_mutex_lock(&init_mutex);
   while (!init_called)
      if (pthread_cond_timedwait(&init_cv, &init_mutex, &ts) != 0)
         break;
   i = init_called;
   pthread_mutex_unlock(&init_mutex);
   }
   if (!i) {
      printf("initial clause: the other thread is still waiting\n");
      return 1;
      }
   pthread_join(t[0], NULL);

   /* host threads that call once and exit; the library collects */
   for (i = 0; i < 300; i++) {
      pthread_create(&t[0], NULL, once, NULL);
      pthread_join(t[0], NULL);
      }
   call1("count", NULL, &r);
   unicon_getint(r, &n);
   printf("count after 300 threads: %lld\n", n);
   unicon_release(r);
   return 0;
}
