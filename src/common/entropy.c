#include "../h/gsupport.h"

/*
 * os_entropy - fill buf with n bytes from the operating system's
 *  cryptographically secure random source.  Returns 0 on success and -1
 *  if no such source is available or it fails; callers must then fall
 *  back to something weaker (e.g. the time-based seed in init.r).
 *
 * The sources, in order of preference:
 *   BSDs and macOS:        arc4random_buf(), which cannot fail
 *   Linux, glibc >= 2.25:  getentropy(), at most 256 bytes per call
 *   other UNIX:            /dev/urandom
 *   Windows:               RtlGenRandom (advapi32 SystemFunction036),
 *                          resolved at run time so no new link library
 *                          is needed
 */

#if defined(__APPLE__) || defined(__FreeBSD__) || defined(__OpenBSD__) \
   || defined(__NetBSD__) || defined(__DragonFly__)
   #define EntropyArc4random 1
   #include <stdlib.h>
#elif defined(__linux__) && defined(__GLIBC__) \
   && ((__GLIBC__ > 2) || (__GLIBC__ == 2 && __GLIBC_MINOR__ >= 25))
   #define EntropyGetentropy 1
   #include <unistd.h>
   #include <errno.h>
#endif

#if UNIX && !defined(EntropyArc4random)
   #include <fcntl.h>
   #include <unistd.h>
   #include <errno.h>
#endif                                  /* UNIX */

#if NT
   #include <windows.h>
#endif                                  /* NT */

#if UNIX && !defined(EntropyArc4random)
static int urandom_read(unsigned char *p, size_t n)
{
   int fd;
   ssize_t r;

#ifdef O_CLOEXEC
   fd = open("/dev/urandom", O_RDONLY | O_CLOEXEC);
#else                                   /* O_CLOEXEC */
   fd = open("/dev/urandom", O_RDONLY);
#endif                                  /* O_CLOEXEC */
   if (fd < 0)
      return -1;
   while (n > 0) {
      r = read(fd, p, n);
      if (r < 0 && errno == EINTR)
         continue;
      if (r <= 0) {
         close(fd);
         return -1;
         }
      p += r;
      n -= (size_t)r;
      }
   close(fd);
   return 0;
}
#endif                                  /* UNIX && !EntropyArc4random */

int os_entropy(void *buf, size_t n)
{
   unsigned char *p = (unsigned char *)buf;

   if (n == 0)
      return 0;
   if (p == NULL)
      return -1;

#if defined(EntropyArc4random)
   arc4random_buf(p, n);
   return 0;

#elif NT
   {
   typedef BOOLEAN (WINAPI *RtlGenRandomFn)(PVOID, ULONG);
   static RtlGenRandomFn genrandom = NULL;
   HMODULE lib;
   ULONG chunk;

   if (genrandom == NULL) {
      lib = LoadLibraryA("advapi32.dll");
      if (lib == NULL)
         return -1;
      genrandom = (RtlGenRandomFn)GetProcAddress(lib, "SystemFunction036");
      if (genrandom == NULL)
         return -1;
      }
   while (n > 0) {
      chunk = (n > 0x10000) ? 0x10000 : (ULONG)n;
      if (!genrandom(p, chunk))
         return -1;
      p += chunk;
      n -= chunk;
      }
   return 0;
   }

#elif UNIX
#ifdef EntropyGetentropy
   {
   size_t chunk;
   while (n > 0) {
      chunk = (n > 256) ? 256 : n;
      if (getentropy(p, chunk) != 0) {
         /* ENOSYS: running on a kernel without getrandom(2) */
         if (errno == ENOSYS)
            return urandom_read(p, n);
         return -1;
         }
      p += chunk;
      n -= chunk;
      }
   return 0;
   }
#else                                   /* EntropyGetentropy */
   return urandom_read(p, n);
#endif                                  /* EntropyGetentropy */

#else                                   /* no known source */
   return -1;
#endif
}

/*
 * cpu_rng - n bytes straight from the CPU's random number instruction:
 *  x86-64 RDRAND (seed == 0) or RDSEED (seed != 0), AArch64 RNDR or
 *  RNDRRS.  These are raw hardware outputs with no whitening by us; they
 *  exist for programs that ask for them by name.  Returns 0 on success,
 *  -1 if the instruction keeps reporting no data (RDSEED and RNDRRS can,
 *  under load) or the CPU has none.  The caller must have checked
 *  cpu_rng_available() first: the instruction faults on a CPU that
 *  lacks it.
 *
 * cpu_rng_available - nonzero if the instruction exists on this CPU.
 *
 * cpu_rng_name - the source name for the instruction on this
 *  architecture ("rdrand", "rdseed", "rndr", "rndrrs"), or NULL.
 */
#if defined(__x86_64__) && (defined(__GNUC__) || defined(__clang__))
#include <cpuid.h>

int cpu_rng_available(int seed)
{
   unsigned int a, b, c, d;

   if (seed) {
      /* __get_cpuid_count needs GCC 7 or clang 5; this works with older. */
      if (__get_cpuid_max(0, NULL) < 7)
         return 0;
      __cpuid_count(7, 0, a, b, c, d);
      return (b >> 18) & 1;             /* CPUID.7.0:EBX.RDSEED */
      }
   if (!__get_cpuid(1, &a, &b, &c, &d))
      return 0;
   return (c >> 30) & 1;                /* CPUID.1:ECX.RDRAND */
}

char *cpu_rng_name(int seed)
{
   return seed ? "rdseed" : "rdrand";
}

static int cpu_rng64(int seed, unsigned long long *v)
{
   unsigned char ok;

   if (seed)
      __asm__ __volatile__("rdseed %0; setc %1" : "=r"(*v), "=qm"(ok) : : "cc");
   else
      __asm__ __volatile__("rdrand %0; setc %1" : "=r"(*v), "=qm"(ok) : : "cc");
   return ok;
}

int cpu_rng(int seed, void *buf, size_t n)
{
   unsigned char *p = (unsigned char *)buf;
   unsigned long long v;
   size_t k;
   int tries;

   while (n > 0) {
      /*
       * Intel's guidance: retry RDRAND up to 10 times; RDSEED may need
       * many more, with a pause between attempts.
       */
      for (tries = seed ? 1000 : 10; tries > 0; tries--) {
         if (cpu_rng64(seed, &v))
            break;
         if (seed)
            __asm__ __volatile__("pause");
         }
      if (tries == 0)
         return -1;
      k = (n < sizeof(v)) ? n : sizeof(v);
      memcpy(p, &v, k);
      p += k;
      n -= k;
      }
   return 0;
}

#elif defined(__aarch64__) && (defined(__GNUC__) || defined(__clang__)) \
   && (defined(__linux__) || defined(__FreeBSD__) || defined(__APPLE__))
#if defined(__APPLE__)
#include <sys/sysctl.h>
#else
#include <sys/auxv.h>
#ifndef HWCAP2_RNG
#define HWCAP2_RNG (1 << 16)
#endif
#endif

int cpu_rng_available(int seed)
{
   (void)seed;                          /* FEAT_RNG gives both */
#if defined(__APPLE__)
   {
   /*
    * macOS reports FEAT_RNG as hw.optional.arm.FEAT_RNG; a kernel that
    *  does not know the feature has no such key.
    */
   int v = 0;
   size_t len = sizeof(v);
   if (sysctlbyname("hw.optional.arm.FEAT_RNG", &v, &len, NULL, 0) != 0)
      return 0;
   return v != 0;
   }
#else
   {
   unsigned long hw2 = 0;
#if defined(__linux__)
   hw2 = getauxval(AT_HWCAP2);
#else
   if (elf_aux_info(AT_HWCAP2, &hw2, sizeof(hw2)) != 0)
      hw2 = 0;
#endif
   return (hw2 & HWCAP2_RNG) != 0;
   }
#endif
}

char *cpu_rng_name(int seed)
{
   return seed ? "rndrrs" : "rndr";
}

/*
 * RNDR and RNDRRS by their system register encodings, which assemblers
 *  accept without -march=armv8.5-a+rng.  NZCV is 0b0100 on failure.
 */
static int cpu_rng64(int seed, unsigned long long *v)
{
   unsigned long long ok;

   if (seed)
      __asm__ __volatile__("mrs %0, s3_3_c2_c4_1\n\tcset %1, ne"
                           : "=r"(*v), "=r"(ok) : : "cc");
   else
      __asm__ __volatile__("mrs %0, s3_3_c2_c4_0\n\tcset %1, ne"
                           : "=r"(*v), "=r"(ok) : : "cc");
   return (int)ok;
}

int cpu_rng(int seed, void *buf, size_t n)
{
   unsigned char *p = (unsigned char *)buf;
   unsigned long long v;
   size_t k;
   int tries;

   while (n > 0) {
      for (tries = seed ? 1000 : 10; tries > 0; tries--) {
         if (cpu_rng64(seed, &v))
            break;
         if (seed)
            __asm__ __volatile__("yield");
         }
      if (tries == 0)
         return -1;
      k = (n < sizeof(v)) ? n : sizeof(v);
      memcpy(p, &v, k);
      p += k;
      n -= k;
      }
   return 0;
}

#else                                   /* no CPU instruction */

int cpu_rng_available(int seed)
{
   (void)seed;
   return 0;
}

char *cpu_rng_name(int seed)
{
   (void)seed;
   return NULL;
}

int cpu_rng(int seed, void *buf, size_t n)
{
   (void)seed; (void)buf; (void)n;
   return -1;
}

#endif                                  /* CPU instruction */
