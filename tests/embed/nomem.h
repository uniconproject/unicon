/*
 * no_memory() leaves malloc() with nothing to give, and memory_back()
 * ends that.  A sanitizer's malloc() ends the process instead of
 * failing, so its builds define SANITIZED and no_memory() does nothing.
 */
#include <stdlib.h>
#include <sys/resource.h>

#if defined(__SANITIZE_THREAD__) || defined(__SANITIZE_ADDRESS__)
#define SANITIZED 1
#elif defined(__has_feature)
#if __has_feature(thread_sanitizer) || __has_feature(address_sanitizer)
#define SANITIZED 1
#endif
#endif

struct chunk { struct chunk *next; };
static struct chunk *chunks;
static struct rlimit old_limit;

static void no_memory(void)
{
#ifndef SANITIZED
   struct chunk *c;
   struct rlimit low;
   size_t n;

   getrlimit(RLIMIT_AS, &old_limit);
   low = old_limit;
   low.rlim_cur = 1 << 20;
   setrlimit(RLIMIT_AS, &low);
   for (n = 65536; n >= sizeof *c; n /= 2)
      while ((c = malloc(n)) != NULL) {
         c->next = chunks;
         chunks = c;
         }
#endif
}

static void memory_back(void)
{
#ifndef SANITIZED
   struct chunk *c;

   while ((c = chunks) != NULL) {
      chunks = c->next;
      free(c);
      }
   setrlimit(RLIMIT_AS, &old_limit);
#endif
}
