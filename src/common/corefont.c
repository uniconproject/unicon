/*
 * corefont.c - metrics of the classic core X fonts; see h/corefont.h.
 *
 * The table, coretab.h, is written by mkcorefont.icn from the fonts an
 * X server opens for each spec, so regenerate it rather than edit it.
 */

#include "../h/rt.h"

#if defined(HAVE_LIBXFT) || defined(SDLGraphics)

#include <string.h>
#include "../h/corefont.h"
#include "coretab.h"

#define CF_NROWS ((int)(sizeof(cf_rows) / sizeof(cf_rows[0])))

const struct corefont *corefont_find(char *family, int styles, int size)
{
   int i, j, k;

   /* parsefont() also sets the attribute bit each style belongs to */
   if (styles & ~(FONTFLAG_BOLD | FONTATT_WEIGHT |
                  FONTFLAG_ITALIC | FONTATT_SLANT))
      return NULL;
   if ((styles & FONTATT_WEIGHT) && !(styles & FONTFLAG_BOLD))
      return NULL;
   if ((styles & FONTATT_SLANT) && !(styles & FONTFLAG_ITALIC))
      return NULL;
   if (size <= 0)
      k = 0;
   else if (size >= CF_MINSIZE && size <= CF_MAXSIZE)
      k = size - CF_MINSIZE + 1;
   else
      return NULL;
   for (i = 0; cf_families[i] != NULL; i++)
      if (!strcmp(family, cf_families[i]))
         break;
   if (cf_families[i] == NULL)
      return NULL;
   j = ((styles & FONTFLAG_BOLD) ? 1 : 0) + ((styles & FONTFLAG_ITALIC) ? 2 : 0);
   return cf_index[i][j][k] < 0 ? NULL : &cf_rows[cf_index[i][j][k]];
}

int corefont_number(const struct corefont *cf)
{
   return cf == NULL ? 0 : (int)(cf - cf_rows) + 1;
}

const struct corefont *corefont_get(int n)
{
   return n >= 1 && n <= CF_NROWS ? &cf_rows[n - 1] : NULL;
}

int corefont_height(const struct corefont *cf)
{
   return cf->ascent + cf->descent;
}

int corefont_width(const struct corefont *cf, int c)
{
   c &= 0xff;
   if (c < 32)
      return cf->lo;
   if (c >= 127 && c < 160)
      return cf->hi;
   if (cf->width)
      return cf->width;
   return cf_widths[cf->widths][c < 127 ? c - 32 : c - 160 + 95] - 32;
}

int corefont_textwidth(const struct corefont *cf, char *s, int n)
{
   int i, w = 0;

   for (i = 0; i < n; i++)
      w += corefont_width(cf, (unsigned char)s[i]);
   return w;
}

#endif                                  /* HAVE_LIBXFT || SDLGraphics */
