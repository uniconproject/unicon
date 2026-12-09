/*
 * ffitest.c: a small C library for the ffi tests.  The tests call
 * these functions through loadfunc(lib, name, prototype) and $C.
 */
#include <stddef.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>

#ifdef _WIN32
#define EXPORT __declspec(dllexport)
#else
#define EXPORT
#endif

/* integers */
EXPORT int add_int(int a, int b) { return a + b; }
EXPORT long add_long(long a, long b) { return a + b; }
EXPORT long long add_llong(long long a, long long b) { return a + b; }
EXPORT signed char neg_schar(signed char c) { return -c; }
EXPORT unsigned char inc_uchar(unsigned char c) { return c + 1; }
EXPORT short neg_short(short s) { return -s; }
EXPORT unsigned short inc_ushort(unsigned short s) { return s + 1; }
EXPORT unsigned int inc_uint(unsigned int u) { return u + 1; }
EXPORT uint64_t max_u64(void) { return UINT64_MAX; }
EXPORT int64_t min_i64(void) { return INT64_MIN; }
EXPORT size_t half_size(size_t n) { return n / 2; }
EXPORT int32_t mul_i32(int32_t a, int32_t b) { return a * b; }
EXPORT char next_char(char c) { return c + 1; }
EXPORT _Bool is_odd(int n) { return n & 1; }
EXPORT unsigned char byte_two(void) { return 2; }

/* reals */
EXPORT double add_double(double a, double b) { return a + b; }
EXPORT float half_float(float f) { return f / 2; }
EXPORT double mixed(int a, double b, long c, float d)
{
   return a + b + c + d;
}
EXPORT double ten_args(double a, int b, double c, int d, double e,
                       int f, double g, int h, double i, int j)
{
   return a + b + c + d + e + f + g + h + i + j;
}

/* strings */
EXPORT size_t str_len(const char *s) { return strlen(s); }
EXPORT const char *greeting(void) { return "hello, world"; }
EXPORT const char *no_string(void) { return NULL; }
EXPORT int is_null(const char *s) { return s == NULL; }
EXPORT const char *pick(int i, const char *a, const char *b)
{
   return i ? b : a;
}
static char shout_buf[256];
EXPORT char *shout(const char *s)
{
   size_t i;
   for (i = 0; s[i] && i < sizeof(shout_buf) - 1; i++)
      shout_buf[i] = (s[i] >= 'a' && s[i] <= 'z') ? s[i] - 32 : s[i];
   shout_buf[i] = 0;
   return shout_buf;
}

/* void */
static int counter;
EXPORT void bump(void) { counter++; }
EXPORT int count(void) { return counter; }

/* arrays */
EXPORT double sum_doubles(const double v[], int n)
{
   double s = 0;
   int i;
   for (i = 0; i < n; i++) s += v[i];
   return s;
}
EXPORT void scale_doubles(double *v, int n, double k)
{
   int i;
   for (i = 0; i < n; i++) v[i] *= k;
}
EXPORT long long sum_i64(const int64_t v[], int n)
{
   long long s = 0;
   int i;
   for (i = 0; i < n; i++) s += v[i];
   return s;
}
EXPORT void square_i64(int64_t v[], int n)
{
   int i;
   for (i = 0; i < n; i++) v[i] *= v[i];
}
EXPORT void square_ints(int v[], int n)
{
   int i;
   for (i = 0; i < n; i++) v[i] *= v[i];
}
EXPORT double sum_floats(const float v[], int n)
{
   double s = 0;
   int i;
   for (i = 0; i < n; i++) s += v[i];
   return s;
}
EXPORT void divmod(int a, int b, int *q, int *r)
{
   *q = a / b;
   *r = a % b;
}

/* opaque pointers */
struct counter { int n; };
EXPORT struct counter *counter_new(int start)
{
   struct counter *c = malloc(sizeof *c);
   c->n = start;
   return c;
}
EXPORT int counter_next(struct counter *c) { return c->n++; }
EXPORT void counter_free(struct counter *c) { free(c); }
EXPORT struct counter *counter_none(void) { return NULL; }
EXPORT int is_null_ptr(void *p) { return p == NULL; }

typedef struct stack stack;
struct stack { int n; double v[16]; };
EXPORT stack *stack_new(void) { return calloc(1, sizeof(stack)); }
EXPORT void stack_push(stack *s, double x) { s->v[s->n++] = x; }
EXPORT double stack_pop(stack *s) { return s->v[--s->n]; }
EXPORT int stack_size(const stack *s) { return s->n; }
EXPORT void stack_free(stack *s) { free(s); }
EXPORT void *as_void(stack *s) { return s; }

/* a pointer kept after the call returns, as a C library may keep one */
static double *kept_d;
static int64_t *kept_i;
EXPORT void keep_doubles(double *v) { kept_d = v; }
EXPORT void keep_i64(int64_t *v) { kept_i = v; }
EXPORT double kept_double(int i) { return kept_d[i]; }
EXPORT void kept_set_double(int i, double x) { kept_d[i] = x; }
EXPORT long long kept_i64(int i) { return kept_i[i]; }
EXPORT void kept_set_i64(int i, long long x) { kept_i[i] = x; }
/* an untyped integer array's elements are as wide as a pointer */
static intptr_t *kept_w;
EXPORT void keep_words(intptr_t *v) { kept_w = v; }
EXPORT long long kept_word(int i) { return kept_w[i]; }
EXPORT void kept_set_word(int i, long long x) { kept_w[i] = (intptr_t)x; }

/* arrays of small C types */
static uint8_t *kept_u8;
static int16_t *kept_s16;
EXPORT void keep_u8(uint8_t *v) { kept_u8 = v; }
EXPORT int kept_get_u8(int i) { return kept_u8[i]; }
EXPORT void kept_set_u8(int i, int x) { kept_u8[i] = (uint8_t)x; }
EXPORT void keep_i16(int16_t *v) { kept_s16 = v; }
EXPORT void kept_set_i16(int i, int x) { kept_s16[i] = (int16_t)x; }
EXPORT int sum_u8(const uint8_t *v, int n)
{
   int s = 0, i;
   for (i = 0; i < n; i++) s += v[i];
   return s;
}
EXPORT void negate_i16(int16_t *v, int n)
{
   int i;
   for (i = 0; i < n; i++) v[i] = -v[i];
}
EXPORT void half_floats(float *v, int n)
{
   int i;
   for (i = 0; i < n; i++) v[i] /= 2;
}
EXPORT uint64_t largest_u64(const uint64_t *v, int n)
{
   uint64_t m = 0;
   int i;
   for (i = 0; i < n; i++) if (v[i] > m) m = v[i];
   return m;
}
EXPORT int pointer_of_u8(const uint8_t *v) { return v == kept_u8; }
EXPORT void fill_u8(uint8_t *v, int n, int x)
{
   int i;
   for (i = 0; i < n; i++) v[i] = (uint8_t)x;
}
EXPORT int count_true(const _Bool *v, int n)
{
   int c = 0, i;
   for (i = 0; i < n; i++) c += v[i] != 0;
   return c;
}

/*
 * A call that waits until another thread lets it go, so a test can do
 * things while it is under way.
 */
#ifdef _WIN32
#include <windows.h>
static void nap(void) { Sleep(1); }
#else
#include <time.h>
static void nap(void)
{
   struct timespec ts = {0, 1000000};
   nanosleep(&ts, NULL);
}
#endif
static volatile int entered, released;
EXPORT int is_entered(void) { return entered; }
EXPORT void release(void) { released = 1; }
EXPORT double wait_sum(double *v, int n, double k)
{
   double s = 0;
   int i;
   entered = 1;
   while (!released)
      nap();
   for (i = 0; i < n; i++) {
      s += v[i];
      v[i] *= k;
      }
   entered = released = 0;
   return s;
}
EXPORT double slow_sum(const double v[], int n)
{
   double s = 0;
   int i;
   nap();
   for (i = 0; i < n; i++) s += v[i];
   return s;
}
