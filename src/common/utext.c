/*
 * utext.c - lay out a line of text for the 3D fonts.
 *
 * The characters of a line are kept in reading order, and are drawn from
 * left to right.  This file puts them in that order, by the rules of the
 * Unicode Bidirectional Algorithm (UAX #9), and has HarfBuzz choose and
 * place the glyphs of scripts whose letters join, change or stack.  A line
 * is one paragraph, and its first letter tells its direction.  The
 * characters that embed, override or isolate a direction have no effect.
 *
 * Plain C, compiled outside rtt.
 */

#include "../h/define.h"
#include "../h/config.h"

#if HAVE_LIBGL && HAVE_LIBFREETYPE && HAVE_LIBHARFBUZZ

#include <stdlib.h>
#include <string.h>

#include <hb.h>

#include "../h/utext.h"

/* the classes of characters that the algorithm tells apart */
enum { L, R, AL, EN, ES, ET, AN, CS, NSM, WS, SEP, ON, BN };

static int category(unsigned int c)
{
   return hb_unicode_general_category(hb_unicode_funcs_get_default(), c);
}

static hb_script_t script(unsigned int c)
{
   return hb_unicode_script(hb_unicode_funcs_get_default(), c);
}

static unsigned int mirror(unsigned int c)
{
   return hb_unicode_mirroring(hb_unicode_funcs_get_default(), c);
}

/*
 * bidi_class(c) - the class of a character.  HarfBuzz knows the category
 * and the script of each; the classes follow from these but for some
 * signs and digits.
 */
static int bidi_class(unsigned int c)
{
   hb_script_t s;
   int rtl;

   if (c < 0x80) {
      if ((c >= 'A' && c <= 'Z') || (c >= 'a' && c <= 'z')) return L;
      if (c >= '0' && c <= '9') return EN;
      if (c == ' ' || c == '\f') return WS;
      if ((c >= '\t' && c <= '\r') || (c >= 0x1C && c <= 0x1F)) return SEP;
      if (c < ' ' || c == 0x7F) return BN;
      if (strchr("+-", c)) return ES;
      if (strchr("#$%", c)) return ET;
      if (strchr(",./:", c)) return CS;
      return ON;
      }
   switch (c) {
      case 0x85: case 0x2029: return SEP;
      case 0x2028: return WS;
      case 0xA0: case 0x60C: case 0x202F: case 0x2044: case 0xFE50:
      case 0xFE52: case 0xFE55: case 0xFF0C: case 0xFF0E: case 0xFF0F:
      case 0xFF1A:
         return CS;
      case 0x207A: case 0x207B: case 0x208A: case 0x208B: case 0x2212:
      case 0xFB29: case 0xFE62: case 0xFE63: case 0xFF0B: case 0xFF0D:
         return ES;
      case 0xB0: case 0xB1: case 0x58F: case 0x609: case 0x60A: case 0x66A:
      case 0x2030: case 0x2031: case 0x2032: case 0x2033: case 0x2034:
      case 0x212E: case 0x2213: case 0xFE5F: case 0xFE6A: case 0xFF03:
      case 0xFF05:
         return ET;
      case 0xB2: case 0xB3: case 0xB9: case 0x2070:
         return EN;
      case 0xBC: case 0xBD: case 0xBE:
         return ON;
      case 0x66B: case 0x66C: case 0x6DD: case 0x8E2:
         return AN;
      case 0x200E: return L;
      case 0x200F: return R;
      case 0x61C: return AL;
      }
   if ((c >= 0x660 && c <= 0x669) || (c >= 0x600 && c <= 0x605) ||
       (c >= 0x890 && c <= 0x891) || (c >= 0x10D30 && c <= 0x10D39) ||
       (c >= 0x10E60 && c <= 0x10E7E))
      return AN;
   if ((c >= 0x6F0 && c <= 0x6F9) || (c >= 0x2074 && c <= 0x2079) ||
       (c >= 0x2080 && c <= 0x2089) || (c >= 0x2488 && c <= 0x249B) ||
       (c >= 0xFF10 && c <= 0xFF19) || (c >= 0x1D7CE && c <= 0x1D7FF) ||
       (c >= 0x1F100 && c <= 0x1F10A) || (c >= 0x1FBF0 && c <= 0x1FBF9))
      return EN;

   s = script(c);
   rtl = hb_script_get_horizontal_direction(s) == HB_DIRECTION_RTL ||
         c == 0x61B || c == 0x61F || c == 0x640;
   switch (category(c)) {
      case HB_UNICODE_GENERAL_CATEGORY_NON_SPACING_MARK:
      case HB_UNICODE_GENERAL_CATEGORY_ENCLOSING_MARK:
         return NSM;
      case HB_UNICODE_GENERAL_CATEGORY_SPACE_SEPARATOR:
         return WS;
      case HB_UNICODE_GENERAL_CATEGORY_CONTROL:
      case HB_UNICODE_GENERAL_CATEGORY_FORMAT:
         return BN;
      case HB_UNICODE_GENERAL_CATEGORY_CURRENCY_SYMBOL:
         return rtl ? AL : ET;
      case HB_UNICODE_GENERAL_CATEGORY_CONNECT_PUNCTUATION:
      case HB_UNICODE_GENERAL_CATEGORY_DASH_PUNCTUATION:
      case HB_UNICODE_GENERAL_CATEGORY_CLOSE_PUNCTUATION:
      case HB_UNICODE_GENERAL_CATEGORY_FINAL_PUNCTUATION:
      case HB_UNICODE_GENERAL_CATEGORY_INITIAL_PUNCTUATION:
      case HB_UNICODE_GENERAL_CATEGORY_OTHER_PUNCTUATION:
      case HB_UNICODE_GENERAL_CATEGORY_OPEN_PUNCTUATION:
      case HB_UNICODE_GENERAL_CATEGORY_MATH_SYMBOL:
      case HB_UNICODE_GENERAL_CATEGORY_MODIFIER_SYMBOL:
      case HB_UNICODE_GENERAL_CATEGORY_OTHER_SYMBOL:
         if (!rtl)
            return (c >= 0x900 && c < 0x1800) ||
                   (s != HB_SCRIPT_COMMON && c < 0x2000) ? L : ON;
         if (c == 0x60E || c == 0x60F || c == 0x6DE || c == 0x6E9 ||
             c == 0xFD3E || c == 0xFD3F || (c >= 0x606 && c <= 0x607) ||
             (c >= 0xFD40 && c <= 0xFD4F) || c == 0xFDCF ||
             (c >= 0xFDFD && c <= 0xFDFF))
            return ON;
         break;
      }
   if (!rtl)
      return L;
   return s == HB_SCRIPT_ARABIC || s == HB_SCRIPT_SYRIAC ||
          s == HB_SCRIPT_THAANA || s == HB_SCRIPT_COMMON ? AL : R;
}

/* the direction that a class counts as between neutral characters, or -1 */
static int strong(int t)
{
   return t == L ? L : t == R || t == EN || t == AN ? R : -1;
}

#define NEUTRAL(t) ((t) == WS || (t) == SEP || (t) == ON)
#define BRACKETS 63                     /* how deep, says the algorithm */

/*
 * brackets(c, t, was, n, dir) - rule N0: a pair of brackets goes the way
 * of the line if a letter in it does, or else the way of what is in it
 * and before it.
 */
static void brackets(const unsigned int *c, int *t, const int *was, int n,
                     int dir)
{
   int stack[BRACKETS], *match, i, j, k, top = 0, d, found;

   if ((match = malloc(n * sizeof(int))) == NULL)
      return;
   for (i = 0; i < n; i++) {
      int cat;
      match[i] = -1;
      if (t[i] != ON || mirror(c[i]) == c[i])
         continue;
      cat = category(c[i]);
      if (cat == HB_UNICODE_GENERAL_CATEGORY_OPEN_PUNCTUATION) {
         if (top == BRACKETS)
            break;
         stack[top++] = i;
         }
      else if (cat == HB_UNICODE_GENERAL_CATEGORY_CLOSE_PUNCTUATION)
         for (j = top - 1; j >= 0; j--) {
            unsigned int m = mirror(c[stack[j]]), e = c[i];
            /* two that are the same as two others */
            if (m == 0x232A) m = 0x3009;
            if (e == 0x232A) e = 0x3009;
            if (m == e) {
               match[stack[j]] = i;
               top = j;
               break;
               }
            }
      }
   for (; i < n; i++)
      match[i] = -1;

   for (i = 0; i < n; i++) {
      if (match[i] < 0)
         continue;
      found = 0;
      for (j = i + 1; j < match[i]; j++)
         if ((d = strong(t[j])) == dir) {
            found = 2;
            break;
            }
         else if (d >= 0)
            found = 1;
      if (found == 0)
         continue;
      d = dir;
      if (found == 1) {                 /* all in it go the other way */
         for (j = i - 1; j >= 0 && strong(t[j]) < 0; j--)
            ;
         if (j >= 0)
            d = strong(t[j]);
         }
      for (k = 0; k < 2; k++) {
         j = k ? match[i] : i;
         t[j] = d;
         while (++j < n && was[j] == NSM)
            t[j] = d;
         }
      }
   free(match);
}

/*
 * levels(c, n, level) - the level of each character: 0 or 2 runs from
 * left to right, 1 from right to left.  Returns the level of the line,
 * or -1 without memory.
 */
static int levels(const unsigned int *c, int n, unsigned char *level)
{
   int *mem, *t, *was, *at, m = 0, i, j, k, line = -1, dir, last;
   unsigned int *ch;

   if (n <= 0 || (mem = malloc(4 * n * sizeof(int))) == NULL)
      return -1;
   t = mem;                             /* the classes, as they change */
   was = mem + n;                       /* and as they were */
   at = mem + 2 * n;                    /* where each is in the line */
   ch = (unsigned int *)mem + 3 * n;

   /* those of class BN take no part */
   for (i = 0; i < n; i++) {
      k = bidi_class(c[i]);
      if (line < 0 && (k == L || k == R || k == AL))
         line = k != L;
      if (k != BN) {
         t[m] = was[m] = k;
         at[m] = i;
         ch[m++] = c[i];
         }
      }
   if (line < 0)
      line = 0;
   dir = line ? R : L;

   for (i = 0; i < m; i++)              /* W1 */
      if (t[i] == NSM)
         t[i] = i > 0 ? t[i - 1] : dir;
   last = dir;
   for (i = 0; i < m; i++)              /* W2 */
      if (t[i] == L || t[i] == R || t[i] == AL)
         last = t[i];
      else if (t[i] == EN && last == AL)
         t[i] = AN;
   for (i = 0; i < m; i++)              /* W3 */
      if (t[i] == AL)
         t[i] = R;
   for (i = 1; i < m - 1; i++)          /* W4 */
      if (t[i - 1] == t[i + 1] &&
          ((t[i - 1] == EN && (t[i] == ES || t[i] == CS)) ||
           (t[i - 1] == AN && t[i] == CS)))
         t[i] = t[i - 1];
   for (i = 0; i < m; i = j) {          /* W5 and W6 */
      for (j = i; j < m && t[j] == ET; j++)
         ;
      if (j > i) {
         k = (i > 0 && t[i - 1] == EN) || (j < m && t[j] == EN) ? EN : ON;
         while (i < j)
            t[i++] = k;
         }
      else
         j++;
      }
   for (i = 0; i < m; i++)
      if (t[i] == ES || t[i] == CS)
         t[i] = ON;
   last = dir;
   for (i = 0; i < m; i++)              /* W7 */
      if (t[i] == L || t[i] == R)
         last = t[i];
      else if (t[i] == EN && last == L)
         t[i] = L;

   brackets(ch, t, was, m, dir);        /* N0 */
   for (i = 0; i < m; i = j) {          /* N1 and N2 */
      for (j = i; j < m && NEUTRAL(t[j]); j++)
         ;
      if (j > i) {
         int a = i > 0 ? strong(t[i - 1]) : dir;
         int b = j < m ? strong(t[j]) : dir;
         while (i < j)
            t[i++] = a == b ? a : dir;
         }
      else
         j++;
      }

   memset(level, line, n);
   for (i = 0; i < m; i++) {            /* I1 and I2 */
      k = line ? (t[i] == R ? 1 : 2) : (t[i] == L ? 0 : t[i] == R ? 1 : 2);
      level[at[i]] = k;
      }
   for (i = m - 1, k = 1; i >= 0; i--)  /* L1 */
      if (was[i] == SEP || (k && was[i] == WS)) {
         level[at[i]] = line;
         k = 1;
         }
      else
         k = 0;
   /* the others go with the one before them */
   for (i = j = 0; i < n; i++)
      if (j < m && at[j] == i)
         j++;
      else if (i > 0)
         level[i] = level[i - 1];
   free(mem);
   return line;
}

/* whether letters of script s are drawn one after the other as they are */
static int plain(hb_script_t s)
{
   switch (s) {
      case HB_SCRIPT_LATIN: case HB_SCRIPT_GREEK: case HB_SCRIPT_CYRILLIC:
      case HB_SCRIPT_COMMON: case HB_SCRIPT_INHERITED: case HB_SCRIPT_UNKNOWN:
      case HB_SCRIPT_HAN: case HB_SCRIPT_HIRAGANA: case HB_SCRIPT_KATAKANA:
      case HB_SCRIPT_BOPOMOFO: case HB_SCRIPT_HANGUL: case HB_SCRIPT_ARMENIAN:
      case HB_SCRIPT_GEORGIAN:
         return 1;
      default:
         return 0;
      }
}

/*
 * utext_order() - divide the n characters c of a line into pieces that
 * are each of one direction and script, in the order in which they are
 * drawn from left to right.  Returns how many there are and puts them in
 * *out, to be freed; 0 if the line is drawn as it is.
 */
int utext_order(const unsigned int *c, int n, struct utext_piece **out)
{
   struct utext_piece *p, q;
   unsigned char *level;
   hb_script_t s, now;
   int i, j, k, np = 0, high = 0;

   for (i = 0; i < n && c[i] < 0x300; i++)
      ;
   if (i >= n)
      return 0;
   if ((level = malloc(n)) == NULL)
      return 0;
   if (levels(c, n, level) < 0 || (p = malloc(n * sizeof(*p))) == NULL) {
      free(level);
      return 0;
      }

   now = HB_SCRIPT_COMMON;
   for (i = 0; i < n; i++) {
      s = script(c[i]);
      if (s == HB_SCRIPT_INHERITED || s == HB_SCRIPT_UNKNOWN)
         s = HB_SCRIPT_COMMON;
      if (np > 0 && level[i] == p[np - 1].level &&
          (s == HB_SCRIPT_COMMON || now == HB_SCRIPT_COMMON || s == now))
         p[np - 1].n++;
      else {
         memset(&p[np], 0, sizeof(*p));
         p[np].at = i;
         p[np].n = 1;
         p[np].level = level[i];
         now = HB_SCRIPT_COMMON;
         np++;
         }
      if (s != HB_SCRIPT_COMMON)
         now = s;
      p[np - 1].script = now;
      if (level[i] > high)
         high = level[i];
      }
   free(level);

   /* a mark is put on its letter by HarfBuzz, in any script */
   for (i = 0; i < np; i++) {
      p[i].shaped = p[i].level % 2 != 0 || !plain((hb_script_t)p[i].script);
      for (k = 0; k < p[i].n && !p[i].shaped; k++)
         p[i].shaped = bidi_class(c[p[i].at + k]) == NSM;
      }

   for (k = high; k > 0; k--)           /* L2 */
      for (i = 0; i < np; i = j + 1) {
         int a, b;
         for (j = i; j < np && p[j].level >= k; j++)
            ;
         for (a = i, b = j - 1; a < b; a++, b--) {
            q = p[a];
            p[a] = p[b];
            p[b] = q;
            }
         }
   *out = p;
   return np;
}

/*
 * utext_hidden(c) - whether c is one of the characters that only tell how
 * others are drawn.
 */
int utext_hidden(unsigned int c)
{
   return c >= 0x300 && category(c) == HB_UNICODE_GENERAL_CATEGORY_FORMAT &&
          bidi_class(c) != AN;
}

/*
 * utext_joins(c) - whether c is drawn with the character before it, as a
 * mark is.
 */
int utext_joins(unsigned int c)
{
   int k;

   if (c < 0x300)
      return 0;
   k = category(c);
   return k == HB_UNICODE_GENERAL_CATEGORY_NON_SPACING_MARK ||
          k == HB_UNICODE_GENERAL_CATEGORY_ENCLOSING_MARK ||
          k == HB_UNICODE_GENERAL_CATEGORY_SPACING_MARK ||
          k == HB_UNICODE_GENERAL_CATEGORY_FORMAT;
}

/*
 * utext_openfont() - a font for utext_shape(), from face index of a file.
 */
void *utext_openfont(const char *file, int index)
{
   hb_blob_t *blob = hb_blob_create_from_file(file);
   hb_face_t *face = hb_face_create(blob, index);
   hb_font_t *font = NULL;

   if (hb_face_get_glyph_count(face) > 0)
      font = hb_font_create(face);      /* it measures in units of the font */
   hb_face_destroy(face);
   hb_blob_destroy(blob);
   return font;
}

void utext_closefont(void *font)
{
   if (font != NULL)
      hb_font_destroy((hb_font_t *)font);
}

/*
 * utext_shape() - the glyphs of piece p of the n characters c, from left
 * to right.  Returns how many there are, and puts them in *out, to be
 * freed; -1 if it fails.
 */
int utext_shape(void *font, const unsigned int *c, int n,
                const struct utext_piece *p, struct utext_glyph **out)
{
   hb_buffer_t *b = hb_buffer_create();
   hb_glyph_info_t *info;
   hb_glyph_position_t *pos;
   struct utext_glyph *g;
   unsigned int i, ng;

   /* the characters around the piece tell which letters join */
   hb_buffer_add_codepoints(b, c, n, p->at, p->n);
   hb_buffer_set_direction(b, p->level % 2 ? HB_DIRECTION_RTL
                                           : HB_DIRECTION_LTR);
   hb_buffer_set_script(b, (hb_script_t)p->script);
   hb_shape((hb_font_t *)font, b, NULL, 0);
   info = hb_buffer_get_glyph_infos(b, &ng);
   pos = hb_buffer_get_glyph_positions(b, &ng);
   if (!hb_buffer_allocation_successful(b) ||
       (g = malloc((ng + 1) * sizeof(*g))) == NULL) {
      hb_buffer_destroy(b);
      return -1;
      }
   for (i = 0; i < ng; i++) {
      g[i].index = info[i].codepoint;
      g[i].advance = pos[i].x_advance;
      g[i].dx = pos[i].x_offset;
      g[i].dy = pos[i].y_offset;
      }
   hb_buffer_destroy(b);
   *out = g;
   return (int)ng;
}

#else                                   /* HAVE_LIBHARFBUZZ ... */
typedef int utext_not_empty;            /* ISO C wants a declaration */
#endif                                  /* HAVE_LIBHARFBUZZ ... */
