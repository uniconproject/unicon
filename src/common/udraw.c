/*
 * udraw.c - text that a window draws as UTF-8, with the attribute utf8=on.
 *
 * A string is drawn one glyph for each character, from left to right in
 * the order of the string: neither the order of a right-to-left text nor
 * the forms of letters that join are chosen here.  A byte that is not part
 * of a UTF-8 character is drawn as the Latin-1 character it is without the
 * attribute, and a string of ASCII takes the way it takes without it.
 *
 * udraw_layout() places the characters, for every backend.  The rest is
 * the X11 backend's; the SDL backend's is in ucanvas.c.  Plain C, as rtt
 * cannot parse Xft and fontconfig types.  to_utf8() and to_latin1() are
 * for the text of the clipboard, and are here whatever the graphics: on
 * MS Windows the common library does not know them.
 */

#include "../h/rt.h"

#include <stdlib.h>
#include <string.h>
#include "../h/udraw.h"

/* whether every byte of s is an ASCII character */
int udraw_ascii(const char *s, int n)
{
   while (n > 0)
      if (s[--n] & 0x80)
         return 0;
   return 1;
}

/*
 * The character that s, of n > 0 bytes, starts with; returns its bytes.
 */
int udraw_next(const char *s, int n, unsigned int *c)
{
   const unsigned char *p = (const unsigned char *)s;
   unsigned int v = p[0];
   int len, i;

   *c = v;
   if (v < 0xC2 || v > 0xF4)
      return 1;
   len = (v < 0xE0) ? 2 : (v < 0xF0) ? 3 : 4;
   if (len > n)
      return 1;
   v &= 0x7F >> len;
   for (i = 1; i < len; i++) {
      if ((p[i] & 0xC0) != 0x80)
         return 1;
      v = v << 6 | (p[i] & 0x3F);
      }
   /* the long way to write a short one, a surrogate, or past the end */
   if ((len == 3 && (v < 0x800 || (v >= 0xD800 && v < 0xE000))) ||
       (len == 4 && (v < 0x10000 || v > 0x10FFFF)))
      return 1;
   *c = v;
   return len;
}

/*
 * The text at s, of len bytes, as UTF-8 without bytes that are not part of
 * a character, and as Latin-1 with ? for what that does not have.  Both
 * are of n bytes, ended by a NUL, in new memory; NULL if there is none.
 */
char *to_utf8(const char *s, long len, long *n)
{
   unsigned int c;
   long i, k = 0;
   int b;
   char *p = malloc(2 * len + 1);

   if (p == NULL)
      return NULL;
   for (i = 0; i < len; i += b) {
      b = udraw_next(s + i, (len - i > 4) ? 4 : (int)(len - i), &c);
      if (b == 1 && c >= 0x80) {
         p[k++] = 0xC0 | (c >> 6);
         p[k++] = 0x80 | (c & 0x3F);
         }
      else {
         memcpy(p + k, s + i, b);
         k += b;
         }
      }
   p[k] = '\0';
   *n = k;
   return p;
}

/* the Latin-1 text at s as UTF-8: every byte is a character */
char *latin1_utf8(const char *s, long len, long *n)
{
   long i, k = 0;
   char *p = malloc(2 * len + 1);

   if (p == NULL)
      return NULL;
   for (i = 0; i < len; i++) {
      unsigned char c = s[i];
      if (c < 0x80)
         p[k++] = c;
      else {
         p[k++] = 0xC0 | (c >> 6);
         p[k++] = 0x80 | (c & 0x3F);
         }
      }
   p[k] = '\0';
   *n = k;
   return p;
}

char *to_latin1(const char *s, long len, long *n)
{
   unsigned int c;
   long i, k = 0;
   char *p = malloc(len + 1);

   if (p == NULL)
      return NULL;
   for (i = 0; i < len; ) {
      i += udraw_next(s + i, (len - i > 4) ? 4 : (int)(len - i), &c);
      p[k++] = (c < 256) ? c : '?';
      }
   p[k] = '\0';
   *n = k;
   return p;
}

#ifdef Graphics
#if defined(XWindows) || defined(SDLGraphics)

struct uchrange { unsigned int from, to; };

/* the marks that are drawn over, under or round the character before them */
static const struct uchrange marks[] = {
   { 0x300, 0x36F }, { 0x483, 0x489 }, { 0x591, 0x5BD }, { 0x5BF, 0x5BF },
   { 0x5C1, 0x5C2 }, { 0x5C4, 0x5C5 }, { 0x5C7, 0x5C7 }, { 0x610, 0x61A },
   { 0x64B, 0x65F }, { 0x670, 0x670 }, { 0x6D6, 0x6DC }, { 0x6DF, 0x6E4 },
   { 0x6E7, 0x6E8 }, { 0x6EA, 0x6ED }, { 0x711, 0x711 }, { 0x730, 0x74A },
   { 0x7A6, 0x7B0 }, { 0x8CA, 0x8E1 }, { 0x8E3, 0x902 }, { 0x93A, 0x93A },
   { 0x93C, 0x93C }, { 0x941, 0x948 }, { 0x94D, 0x94D }, { 0x951, 0x957 },
   { 0x962, 0x963 }, { 0x981, 0x981 }, { 0x9BC, 0x9BC }, { 0x9C1, 0x9C4 },
   { 0x9CD, 0x9CD }, { 0xE31, 0xE31 }, { 0xE34, 0xE3A }, { 0xE47, 0xE4E },
   { 0xEB1, 0xEB1 }, { 0xEB4, 0xEBC }, { 0xEC8, 0xECE }, { 0x1AB0, 0x1ACE },
   { 0x1DC0, 0x1DFF }, { 0x20D0, 0x20F0 }, { 0x302A, 0x302D },
   { 0x3099, 0x309A }, { 0xFB1E, 0xFB1E }, { 0xFE20, 0xFE2F }
   };

/* the characters that draw nothing */
static const struct uchrange hidden[] = {
   { 0xAD, 0xAD }, { 0x34F, 0x34F }, { 0x61C, 0x61C }, { 0x180B, 0x180F },
   { 0x200B, 0x200F }, { 0x2028, 0x202E }, { 0x2060, 0x206F },
   { 0xFE00, 0xFE0F }, { 0xFEFF, 0xFEFF }, { 0xE0000, 0xE0FFF }
   };

static int in_ranges(const struct uchrange *r, int n, unsigned int c)
{
   int lo = 0, hi = n - 1, mid;

   while (lo <= hi) {
      mid = (lo + hi) / 2;
      if (c < r[mid].from)
         hi = mid - 1;
      else if (c > r[mid].to)
         lo = mid + 1;
      else
         return 1;
      }
   return 0;
}

#define IN_TABLE(table, c) in_ranges(table, sizeof(table) / sizeof(table[0]), c)

/*
 * Place the characters of s, of n bytes, and return how wide they are.
 * measure() tells about a character of the font env, whose cell is ascent
 * and descent high, and cache keeps what it told.  A mark is centred over
 * or under the character before it, clear of that and of the marks it has,
 * as far as the cell has room, and does not make the text wider.  Unless
 * out is NULL it has room for n places, and *nout is set to how many
 * characters there are to draw.
 */
int udraw_layout(const char *s, int n, uchmeasure measure, void *env,
                 struct uchcache *cache, int ascent, int descent,
                 struct uchplace *out, int *nout)
{
   struct uchmetric *m;
   unsigned int c;
   int i, x = 0, k = 0, based = 0, bx = 0, bw = 0, top = 0, bottom = 0;
   int px, py;

   for (i = 0; i < n; ) {
      i += udraw_next(s + i, n - i, &c);
      if (c >= 0xAD && IN_TABLE(hidden, c))
         continue;
      m = &cache->m[c % UCHCACHE];
      if (cache->c[c % UCHCACHE] != c || c == 0) {
         measure(env, c, m);
         cache->c[c % UCHCACHE] = c;
         }
      if (c >= 0x300 && based && IN_TABLE(marks, c)) {
         px = bx + (bw - (m->right - m->left)) / 2 - m->left;
         py = 0;
         if (m->bottom > 0) {           /* above */
            if (m->bottom <= top)
               py = top + 1 - m->bottom;
            if (m->top + py > ascent)
               py = ascent - m->top;
            if (py < 0)
               py = 0;
            if (m->top + py > top)
               top = m->top + py;
            }
         else if (m->top <= ascent / 4) {       /* below */
            if (m->top >= bottom)
               py = bottom - 1 - m->top;
            if (m->bottom + py < -descent)
               py = -descent - m->bottom;
            if (py > 0)
               py = 0;
            if (m->bottom + py < bottom)
               bottom = m->bottom + py;
            }
         }
      else {
         px = x;
         py = 0;
         based = 1;
         bx = x;
         bw = m->advance;
         top = m->top;
         bottom = m->bottom;
         x += m->advance;
         }
      if (out != NULL && m->right > m->left) {
         out[k].c = c;
         out[k].font = m->font;
         out[k].x = px;
         out[k].y = py;
         k++;
         }
      }
   if (out != NULL)
      *nout = k;
   return x;
}

#ifdef XWindows

#define NCORE 24                        /* core X fonts looked through */
#define NXFT 8                          /* Xft fonts that one falls back on */

/*
 * What a font draws UTF-8 text with, beside itself: what is known of its
 * characters, and the fonts that have those it lacks.  They stay until the
 * program ends, as its other fonts do.
 */
struct uchfonts {
   struct uchcache cache;
   int ncore;                           /* fonts named, and loaded already */
   int loaded;
   char *name[NCORE];
   XFontStruct *core[NCORE];
#ifdef HAVE_LIBXFT
   int nxft;
   XftFont *xft[NXFT];
#endif                                  /* HAVE_LIBXFT */
   };

/* the metrics of character c in a core X font, NULL if it lacks it */
static XCharStruct *core_char(XFontStruct *fs, unsigned int c)
{
   unsigned int hi = c >> 8, lo = c & 0xFF;
   XCharStruct *cs;

   if (c > 0xFFFF || lo < fs->min_char_or_byte2 ||
       lo > fs->max_char_or_byte2 || hi < fs->min_byte1 || hi > fs->max_byte1)
      return NULL;
   if (fs->per_char == NULL)
      return &fs->max_bounds;
   cs = &fs->per_char[(hi - fs->min_byte1) *
      (fs->max_char_or_byte2 - fs->min_char_or_byte2 + 1) +
      lo - fs->min_char_or_byte2];
   return cs->width || cs->ascent || cs->descent || cs->rbearing ||
          cs->lbearing ? cs : NULL;
}

/*
 * Name the server's fonts of Unicode characters that are to be looked
 * through for a character that a font of the given height lacks, those
 * nearest to that height first, and at one height the "fixed" ones, which
 * have the most characters.
 */
static void name_core(Display *dpy, struct uchfonts *uf, int height)
{
   char **list, *p;
   int i, j, k, n, px, cost, costs[NCORE];

   list = XListFonts(dpy, "-*-*-medium-r-*-*-*-*-*-*-*-*-iso10646-1", 1000, &n);
   for (i = 0; list != NULL && i < n; i++) {
      for (p = list[i], k = 0; *p && k < 7; p++)
         if (*p == '-') k++;
      px = atoi(p);
      if (px <= 0)
         continue;
      cost = 4 * (px > height ? 2 * (px - height) : height - px) +
             (strncmp(list[i], "-misc-fixed-", 12) ? 3 : 0);
      for (j = 0; j < uf->ncore && strcmp(uf->name[j], list[i]); j++)
         ;
      if (j < uf->ncore)
         continue;                      /* a server may name one twice */
      for (j = uf->ncore; j > 0 && costs[j - 1] > cost; j--)
         ;
      if (j == NCORE || (p = strdup(list[i])) == NULL)
         continue;
      if (uf->ncore == NCORE)
         free(uf->name[--uf->ncore]);
      for (k = uf->ncore++; k > j; k--) {
         uf->name[k] = uf->name[k - 1];
         costs[k] = costs[k - 1];
         }
      uf->name[j] = p;
      costs[j] = cost;
      }
   if (list != NULL)
      XFreeFontNames(list);
}

static void measure_core(wbp w, unsigned int c, struct uchmetric *m)
{
   wfp f = w->context->font;
   struct uchfonts *uf = f->uchfonts;
   Display *dpy = w->window->display->display;
   XCharStruct *cs = NULL;
   int i;

   m->font = 0;
   if (c < 256) {                       /* as wide as in other text */
      XCharStruct all;
      char ch = (char)c;
      int d;
      XTextExtents(f->fsp, &ch, 1, &d, &d, &d, &all);
      m->advance = all.width;
      m->left = all.lbearing;
      m->right = all.rbearing > all.lbearing ? all.rbearing : all.lbearing + 1;
      m->top = all.ascent;
      m->bottom = -all.descent;
      return;
      }
   if (uf->ncore == 0)
      name_core(dpy, uf, f->height);
   for (i = 0; cs == NULL && i < uf->ncore; i++) {
      if (i == uf->loaded) {
         uf->core[i] = XLoadQueryFont(dpy, uf->name[i]);
         uf->loaded++;
         }
      if (uf->core[i] != NULL && (cs = core_char(uf->core[i], c)) != NULL)
         m->font = i + 1;
      }
   if (cs == NULL) {                    /* there is none: a question mark */
      measure_core(w, '?', m);
      m->font = -1;
      return;
      }
   m->advance = cs->width;
   m->left = cs->lbearing;
   m->right = cs->rbearing;
   m->top = cs->ascent;
   m->bottom = -cs->descent;
}

#ifdef HAVE_LIBXFT
/*
 * Open the font that fontconfig gives for character c, in the size and
 * style of font f; NULL if there is none.
 */
static XftFont *find_xft(Display *dpy, int scr, XftFont *f, unsigned int c)
{
   FcPattern *p, *m = NULL;
   FcCharSet *cs;
   FcResult r;
   FcChar8 *family;
   XftFont *found = NULL;
   double px;
   int v;

   p = FcPatternCreate();
   cs = FcCharSetCreate();
   if (p != NULL && cs != NULL && FcCharSetAddChar(cs, c)) {
      FcPatternAddCharSet(p, FC_CHARSET, cs);
      if (FcPatternGetString(f->pattern, FC_FAMILY, 0, &family) == FcResultMatch)
         FcPatternAddString(p, FC_FAMILY, family);
      FcPatternAddString(p, FC_FAMILY, (FcChar8 *)"sans");
      if (FcPatternGetDouble(f->pattern, FC_PIXEL_SIZE, 0, &px) == FcResultMatch)
         FcPatternAddDouble(p, FC_PIXEL_SIZE, px);
      if (FcPatternGetInteger(f->pattern, FC_WEIGHT, 0, &v) == FcResultMatch)
         FcPatternAddInteger(p, FC_WEIGHT, v);
      if (FcPatternGetInteger(f->pattern, FC_SLANT, 0, &v) == FcResultMatch)
         FcPatternAddInteger(p, FC_SLANT, v);
      FcPatternAddBool(p, FC_SCALABLE, FcTrue);
#ifdef FC_COLOR
      /* older versions of Xft end the program at a glyph in colours */
      FcPatternAddBool(p, FC_COLOR, FcFalse);
#endif                                  /* FC_COLOR */
      m = XftFontMatch(dpy, scr, p, &r);
      }
   if (m != NULL) {
      FcCharSet *has;
      FcBool colour = FcFalse;
#ifdef FC_COLOR
      FcPatternGetBool(m, FC_COLOR, 0, &colour);
#endif                                  /* FC_COLOR */
      if (!colour &&
          FcPatternGetCharSet(m, FC_CHARSET, 0, &has) == FcResultMatch &&
          FcCharSetHasChar(has, c))
         found = XftFontOpenPattern(dpy, m);
      if (found == NULL)
         FcPatternDestroy(m);
      }
   if (cs != NULL) FcCharSetDestroy(cs);
   if (p != NULL) FcPatternDestroy(p);
   return found;
}

static void measure_xft(wbp w, unsigned int c, struct uchmetric *m)
{
   wdp wd = w->window->display;
   wfp f = w->context->font;
   struct uchfonts *uf = f->uchfonts;
   XftFont *xf = f->xft;
   XGlyphInfo e;
   FcChar32 ch = c;
   char byte = (char)c;
   int i;

   m->font = 0;
   if (c >= 256 && !XftCharExists(wd->display, xf, ch)) {
      for (i = 0; i < uf->nxft; i++)
         if (XftCharExists(wd->display, uf->xft[i], ch))
            break;
      if (i == uf->nxft && i < NXFT &&
          (uf->xft[i] = find_xft(wd->display, wd->screen, xf, c)) != NULL)
         uf->nxft++;
      if (i < uf->nxft) {
         xf = uf->xft[i];
         m->font = i + 1;
         }
      }
   XftTextExtents32(wd->display, xf, &ch, 1, &e);
   m->advance = (c < 256) ? latin1width(w, &byte, 1) : e.xOff;
   m->left = -e.x;
   m->right = (int)e.width - e.x;
   m->top = e.y;
   m->bottom = e.y - (int)e.height;
}
#endif                                  /* HAVE_LIBXFT */

static void measure_x(void *env, unsigned int c, struct uchmetric *m)
{
#ifdef HAVE_LIBXFT
   if (((wbp)env)->context->font->xft != NULL) {
      measure_xft(env, c, m);
      return;
      }
#endif                                  /* HAVE_LIBXFT */
   measure_core(env, c, m);
}

/*
 * The places of the characters of s in the font of w, and its width.  The
 * caller holds winrsc_lock(), as threads share the fonts.
 */
static int layout_x(wbp w, char *s, int n, struct uchplace *out, int *nout)
{
   wfp f = w->context->font;

   if (f->uchfonts == NULL &&
       (f->uchfonts = calloc(1, sizeof(struct uchfonts))) == NULL) {
      if (out != NULL)
         *nout = 0;
      return 0;
      }
   return udraw_layout(s, n, measure_x, w, &f->uchfonts->cache, f->ascent,
                       f->descent, out, nout);
}

/*
 * s may point into the string region, where a collection can move it while
 * this thread waits for winrsc_lock().
 */
static char *keep(char *s, int n)
{
   char *p = malloc(n);

   if (p != NULL)
      memcpy(p, s, n);
   return p;
}

/* how wide s is, of which not every byte is an ASCII character */
int utf8width(wbp w, char *s, int n)
{
   int width;

   if ((s = keep(s, n)) == NULL)
      return 0;
   winrsc_lock();
   width = layout_x(w, s, n, NULL, NULL);
   winrsc_unlock();
   free(s);
   return width;
}

#ifdef HAVE_LIBXFT
/*
 * Draw the characters of s in colour c, with the start at x, y.  The
 * caller has the XftDraws ready and holds winrsc_lock().
 */
void utf8xft(wbp w, XftColor *c, int x, int y, char *s, int n)
{
   wsp ws = w->window;
   wfp f = w->context->font;
   struct uchplace *p;
   XftCharSpec cs[64];
   int i, j, k;

   if ((p = malloc(n * sizeof(struct uchplace))) == NULL)
      return;
   layout_x(w, s, n, p, &k);
   for (i = 0; i < k; i += j) {
      XftFont *xf = p[i].font ? f->uchfonts->xft[p[i].font - 1] : f->xft;
      for (j = 0; i + j < k && j < 64 && p[i + j].font == p[i].font; j++) {
         cs[j].ucs4 = p[i + j].c;
         cs[j].x = x + p[i + j].x;
         cs[j].y = y - p[i + j].y - f->lift;
         }
      if (ws->pixDraw != NULL)
         XftDrawCharSpec(ws->pixDraw, c, xf, cs, j);
      if (ws->win != (Window)NULL && ws->winDraw != NULL)
         XftDrawCharSpec(ws->winDraw, c, xf, cs, j);
      }
   free(p);
}

/*
 * Draw s with the graphics context of w, which Xft does not honor: through
 * a mask of its glyphs, n characters placed as p tells.
 */
static void utf8mask(wbp w, int x, int y, struct uchplace *p, int n, int width)
{
   wsp ws = w->window;
   wfp f = w->context->font;
   Display *dpy = ws->display->display;
   int pad = f->height, wide = width + 2 * pad, high = 3 * pad, i;
   Pixmap bm = XCreatePixmap(dpy, ws->pix, wide, high, 1);
   GC gc = XCreateGC(dpy, bm, 0, NULL);
   XftDraw *d = XftDrawCreateBitmap(dpy, bm);
   XftColor c;
   XftCharSpec cs;

   XSetForeground(dpy, gc, 0);
   XFillRectangle(dpy, bm, gc, 0, 0, wide, high);
   XFreeGC(dpy, gc);
   if (d != NULL) {
      memset(&c, 0, sizeof(c));
      c.pixel = 1;
      c.color.red = c.color.green = c.color.blue = c.color.alpha = 0xffff;
      for (i = 0; i < n; i++) {
         cs.ucs4 = p[i].c;
         cs.x = pad + p[i].x;
         cs.y = pad + f->ascent - p[i].y - f->lift;
         XftDrawCharSpec(d, &c, p[i].font ? f->uchfonts->xft[p[i].font - 1] :
                         f->xft, &cs, 1);
         }
      XftDrawDestroy(d);
      gc = XCreateGC(dpy, ws->pix, 0, NULL);
      XCopyGC(dpy, w->context->gc, GCFunction | GCForeground | GCClipMask |
              GCClipXOrigin | GCClipYOrigin, gc);
      x -= pad;
      y -= pad + f->ascent;
      XSetStipple(dpy, gc, bm);
      XSetFillStyle(dpy, gc, FillStippled);
      XSetTSOrigin(dpy, gc, x, y);
      if (ws->win)
         XFillRectangle(dpy, ws->win, gc, x, y, wide, high);
      XFillRectangle(dpy, ws->pix, gc, x, y, wide, high);
      XFreeGC(dpy, gc);
      }
   XFreePixmap(dpy, bm);
}
#endif                                  /* HAVE_LIBXFT */

/*
 * Draw s with the graphics context of w.
 */
void utf8core(wbp w, int x, int y, char *s, int n)
{
   wsp ws = w->window;
   wfp f = w->context->font;
   GC gc = w->context->gc;
   Display *dpy = ws->display->display;
   struct uchplace *p;
   int i, k, width, font = 0;

   if ((s = keep(s, n)) == NULL)
      return;
   if ((p = malloc(n * sizeof(struct uchplace))) == NULL) {
      free(s);
      return;
      }
   winrsc_lock();
   width = layout_x(w, s, n, p, &k);
#ifdef HAVE_LIBXFT
   if (f->xft != NULL) {
      utf8mask(w, x, y, p, k, width);
      winrsc_unlock();
      free(p);
      free(s);
      return;
      }
#else                                   /* HAVE_LIBXFT */
   (void) width;
#endif                                  /* HAVE_LIBXFT */
   for (i = 0; i < k; i++) {
      unsigned int c = p[i].font < 0 ? '?' : p[i].c;
      int nf = p[i].font < 0 ? 0 : p[i].font;
      int gx = x + p[i].x, gy = y - p[i].y;
      XChar2b ch;

      if (nf != font) {
         XSetFont(dpy, gc, nf ? f->uchfonts->core[nf - 1]->fid : f->fsp->fid);
         font = nf;
         }
      ch.byte1 = c >> 8;
      ch.byte2 = c & 0xFF;
      if (ws->win)
         XDrawString16(dpy, ws->win, gc, gx, gy, &ch, 1);
      XDrawString16(dpy, ws->pix, gc, gx, gy, &ch, 1);
      }
   if (font != 0)
      XSetFont(dpy, gc, f->fsp->fid);
   winrsc_unlock();
   free(p);
   free(s);
}

#endif                                  /* XWindows */
#endif                                  /* XWindows || SDLGraphics */

#endif                                  /* Graphics */
