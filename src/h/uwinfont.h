/*
 * uwinfont.h - the fonts of MS Windows, for SDL graphics there
 * (common/uwinfont.c).
 *
 * Programs written for MS Windows graphics are laid out for the fonts it
 * gives them.  With SDL graphics on MS Windows a font spec gets the font
 * it gets there, with the same line height, fwidth and character widths,
 * so that text lays out as it did.
 */

#ifndef UWINFONT_H
#define UWINFONT_H

struct uwinfont;

/*
 * The font MS Windows graphics opens for a family, parsefont() styles
 * and a size (negative if none), drawn at scale device pixels for each
 * logical pixel.  With def set it is the font of a new window instead,
 * and family names its face, or is NULL.
 */
struct uwinfont *uwinfont_open(char *family, int styles, int size, int def,
                               int scale);
void uwinfont_close(struct uwinfont *wf);

int uwinfont_ascent(struct uwinfont *wf);
int uwinfont_descent(struct uwinfont *wf);
int uwinfont_maxwidth(struct uwinfont *wf);     /* fwidth */
int uwinfont_overhang(struct uwinfont *wf);     /* added once to a text */
int uwinfont_advance(struct uwinfont *wf, int c);

/*
 * The glyph of character c: 8-bit coverage, w x h device pixels, in
 * memory the caller frees (NULL for a blank).  left and top place its
 * top left corner right of the pen position and above the baseline.
 */
int uwinfont_glyph(struct uwinfont *wf, int c, int *w, int *h, int *left,
                   int *top, unsigned char **bits);

#endif                                  /* UWINFONT_H */
