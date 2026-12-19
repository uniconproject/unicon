/*
 * The C interface under conditions that are easy to get wrong: a nested
 * call's outcome, string scanning state after an error, text read twice
 * from one handle, a handle shared by threads while another collects,
 * and many host threads that call once and exit.
 */
#include <stdio.h>
#include <string.h>
#include <pthread.h>
#include "unicon.h"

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

static void *once(void *arg)
{
   call1("count", NULL, NULL);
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

   /* host threads that call once and exit */
   for (i = 0; i < 300; i++) {
      pthread_create(&t[0], NULL, once, NULL);
      pthread_join(t[0], NULL);
      if (i % 100 == 0) {
         v = unicon_int(200);
         call1("tidy", v, NULL);
         unicon_release(v);
         }
      }
   call1("count", NULL, &r);
   unicon_getint(r, &n);
   printf("count after 300 threads: %lld\n", n);
   unicon_release(r);
   return 0;
}
