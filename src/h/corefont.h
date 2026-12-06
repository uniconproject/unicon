/*
 * corefont.h - metrics of the classic core X fonts (common/corefont.c).
 *
 * The Xft and SDL backends draw with outline faces, which are wider or
 * narrower than the core X bitmap fonts that programs were laid out
 * for.  When the core X path would have opened a font for a spec, both
 * backends take its line height, fwidth and character widths from here,
 * so text lays out exactly as it did, with or without an X server.
 */

#ifndef COREFONT_H
#define COREFONT_H

struct corefont {
   unsigned char ascent, descent;
   unsigned char maxwidth;              /* fwidth: max_bounds.width */
   unsigned char lo, hi;                /* widths of 0-31 and 127-159 */
   unsigned char width;                 /* every other character's, or 0 */
   short widths;                        /* else a row of cf_widths */
   };

/*
 * The core font for a family and parsefont() styles at a pixel size
 * (0 unsized), or NULL if the core X path opens none, or if the spec
 * asks for a style other than bold and italic.
 */
const struct corefont *corefont_find(char *family, int styles, int size);

/* a number for a core font, from 1, and back */
int corefont_number(const struct corefont *cf);
const struct corefont *corefont_get(int n);

int corefont_height(const struct corefont *cf);
int corefont_width(const struct corefont *cf, int c);
int corefont_textwidth(const struct corefont *cf, char *s, int n);

#endif                                  /* COREFONT_H */
