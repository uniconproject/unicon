/*
 * udraw.h - text that a window draws as UTF-8, with the attribute utf8=on
 * (common/udraw.c).
 */

#ifndef UDRAW_H
#define UDRAW_H

/*
 * How a font draws a character: which of its fonts has it, as the backend
 * numbers them, the way to the next character, and the box of what is
 * drawn, from the place of the character on the base line; y goes up.
 */
struct uchmetric {
   int font;
   int advance;
   int left, right, top, bottom;
   };

/* a character in its place in a text that starts at 0, 0 */
struct uchplace {
   unsigned int c;
   int font;
   int x, y;
   };

#define UCHCACHE 512                    /* characters a font remembers */

/* the characters that were measured last */
struct uchcache {
   unsigned int c[UCHCACHE];            /* 0 where there is none */
   struct uchmetric m[UCHCACHE];
   };

typedef void (*uchmeasure)(void *env, unsigned int c, struct uchmetric *m);

char *latin1_utf8(const char *s, long len, long *n);
char *to_latin1(const char *s, long len, long *n);
char *to_utf8(const char *s, long len, long *n);
int udraw_ascii(const char *s, int n);
int udraw_next(const char *s, int n, unsigned int *c);
int udraw_layout(const char *s, int n, uchmeasure measure, void *env,
                 struct uchcache *cache, int ascent, int descent,
                 struct uchplace *out, int *nout);

#endif                                  /* UDRAW_H */
