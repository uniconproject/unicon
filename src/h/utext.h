/*
 * utext.h - text in 3D windows: the files of fonts, and the order and the
 * glyphs of a line.  This header is read by rtt.
 */

/*
 * The file of a family's font, and of one that has a character; see
 * ucanvas.c.  They return 0 if there is none.
 */
int uc_font_file(char *family, int bold, int italic, int size, char *path,
                 int len, int *fidx);
int uc_font_with(unsigned int c, int bold, char *path, int len, int *fidx);

/* the rest is in utext.c, in builds with HarfBuzz */

/* a part of a line with one direction and one script */
struct utext_piece {
   int at, n;                           /* its first character, how many */
   int level;                           /* odd: from right to left */
   int shaped;                          /* utext_shape() gives its glyphs */
   unsigned int script;                 /* as HarfBuzz numbers them */
   };

/* a glyph, measured in units of the font */
struct utext_glyph {
   unsigned int index;
   int advance;                         /* to the next one */
   int dx, dy;                          /* drawn this far from its place */
   };

int utext_order(const unsigned int *c, int n, struct utext_piece **out);
int utext_hidden(unsigned int c);
int utext_joins(unsigned int c);
void *utext_openfont(const char *file, int index);
void utext_closefont(void *font);
int utext_shape(void *font, const unsigned int *c, int n,
                const struct utext_piece *p, struct utext_glyph **out);
