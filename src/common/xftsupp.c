/*
 * xftsupp.c - Xft antialiased text support for Unicon's X11 backend.
 *
 * Lives in common (not runtime): runtime .c files are rtt output.
 * Plain C because rtt cannot parse Xft/fontconfig types.
 * Gated by HAVE_LIBXFT (from autoconf). A font uses Xft when it was
 * opened for a window with aa=on. Other fonts take the classic core
 * X path. UNICON_XFT only supplies the default for new windows.
 */

#include "../h/rt.h"

#if defined(XWindows) && defined(HAVE_LIBXFT)

#include <string.h>
#include <stdio.h>
#include <stdlib.h>
#include "../h/corefont.h"

int unicon_xft;

/*
 * The classic core "fixed" font has 6x13 cells, and layouts (ivib's, the
 * gui package's) are sized for it.  An unsized "fixed" is opened at the
 * largest pixel size whose cells fit in 6x13, found once per process.
 */
#define FIXED_CELL_W 6
#define FIXED_CELL_H 13
static int xft_fixed_px;

/*
 * Tags convert_spec() appends to a pattern name, for the font's layout;
 * xft_open() takes them off.  XFT_CORE_TAG gives the core X font whose
 * metrics the font is laid out with (see corefont.h).
 */
#define XFT_TAG ":unicon_"
#define XFT_CELL_TAG ":unicon_cell="
#define XFT_CORE_TAG ":unicon_core="

static int xft_ready;

static int xft_env_off(char *s)
{
   char buf[8];
   int i;

   for (i = 0; s[i] != '\0' && i < (int)sizeof(buf) - 1; i++) {
      buf[i] = s[i];
      if (buf[i] >= 'A' && buf[i] <= 'Z')
         buf[i] = buf[i] - 'A' + 'a';
      }
   if (s[i] != '\0')
      return 0;
   buf[i] = '\0';
   return !strcmp(buf, "0") || !strcmp(buf, "off") ||
          !strcmp(buf, "no") || !strcmp(buf, "false");
}

/*
 * Default for a new window's aa attribute. Read once, before the
 * first display loads its default font. Antialiased text is the
 * default: a font the classic core X fonts have keeps that font's
 * metrics and widths (see corefont.h).  UNICON_XFT=0 (or off) keeps the
 * classic X fonts. A window can still set aa=on or aa=off itself.
 */
void xft_init(void)
{
   char *s;

   if (xft_ready)
      return;
   xft_ready = 1;
   unicon_xft = 1;
   s = getenv("UNICON_XFT");
   if (s != NULL && xft_env_off(s))
      unicon_xft = 0;
}

char *convert_spec(char *s)
{
   static char res[256];
   int flags, size, tp, sized, n, fixed;
   char family[MAXFONTWORD+1];
   XftPattern *p;
   const struct corefont *cf;

   if (!strncmp(s, "fc:", 3))
      return s + 3;

   if (!parsefont(s, family, &flags, &size, &tp))
      return s;
   cf = corefont_find(family, flags, size);

   p = XftPatternCreate();

   if (!strcmp(family, "fixed")) {
      XftPatternAddString(p, XFT_FAMILY, "Unicon fixed");
      XftPatternAddString(p, XFT_FAMILY, "fixed");
      flags |= FONTFLAG_MONO;
   }
   else if (!strcmp(family, "mono")) {
      XftPatternAddString(p, XFT_FAMILY, "Unicon mono");
      XftPatternAddString(p, XFT_FAMILY, "lucidatypewriter");
      flags |= FONTFLAG_MONO;
   }
   else if (!strcmp(family, "typewriter")) {
      XftPatternAddString(p, XFT_FAMILY, "Unicon typewriter");
      XftPatternAddString(p, XFT_FAMILY, "courier");
      flags |= FONTFLAG_MONO;
   }
   else if (!strcmp(family, "sans")) {
      XftPatternAddString(p, XFT_FAMILY, "Unicon sans");
      XftPatternAddString(p, XFT_FAMILY, "Arial");
      XftPatternAddString(p, XFT_FAMILY, "Helvetica");
      XftPatternAddString(p, XFT_FAMILY, "helvetica");
      flags |= FONTFLAG_PROPORTIONAL;
   }
   else if (!strcmp(family, "serif")) {
      XftPatternAddString(p, XFT_FAMILY, "Unicon serif");
      XftPatternAddString(p, XFT_FAMILY, "times");
      flags |= FONTFLAG_PROPORTIONAL;
   }
   else if (!strcmp(family, "arial")) {
      XftPatternAddString(p, XFT_FAMILY, "Arial");
      XftPatternAddString(p, XFT_FAMILY, "arial");
      flags |= FONTFLAG_PROPORTIONAL;
   }
   else
      XftPatternAddString(p, XFT_FAMILY, family);

   /*
    * Unicon font sizes are pixel heights, matching the XLFD pixel
    * field. XFT_SIZE is points and comes out larger on a normal display.
    */
   /*
    * Not "mono": the core lucidatypewriter is taller than its pixel
    * size (16 high at 14), which the face's own metrics come close to.
    */
   sized = size > 0 && (flags & FONTFLAG_MONO) && strcmp(family, "mono");
   fixed = size <= 0 && !strcmp(family, "fixed");
   /*
    * An unsized "fixed" with a core font is opened at that font's cell
    * height, and fitted to its widths by xft_fit_core().
    */
   if (size <= 0)
      size = strcmp(family, "fixed") ? DEFAULTFONTSIZE :
         cf != NULL ? corefont_height(cf) :
         (xft_fixed_px > 0 ? xft_fixed_px : FIXED_CELL_H);
   /* the core courier's cell is its pixel size, default size included */
   if (!strcmp(family, "typewriter"))
      sized = 1;
   XftPatternAddDouble(p, XFT_PIXEL_SIZE, (double)size);

   if (flags & FONTFLAG_MEDIUM)
      XftPatternAddInteger(p, XFT_WEIGHT, XFT_WEIGHT_MEDIUM);
   else if ((flags & FONTFLAG_DEMI) && (flags & FONTFLAG_BOLD))
      XftPatternAddInteger(p, XFT_WEIGHT, XFT_WEIGHT_DEMIBOLD);
   else if (flags & FONTFLAG_BOLD)
      XftPatternAddInteger(p, XFT_WEIGHT, XFT_WEIGHT_BOLD);
   else if (flags & FONTFLAG_DEMI)
      XftPatternAddInteger(p, XFT_WEIGHT, XFT_WEIGHT_DEMIBOLD);
   else if (flags & FONTFLAG_LIGHT)
      XftPatternAddInteger(p, XFT_WEIGHT, XFT_WEIGHT_LIGHT);

   if (flags & FONTFLAG_ITALIC)
      XftPatternAddInteger(p, XFT_SLANT, XFT_SLANT_ITALIC);
   else if (flags & FONTFLAG_OBLIQUE)
      XftPatternAddInteger(p, XFT_SLANT, XFT_SLANT_OBLIQUE);
   else if (flags & FONTFLAG_ROMAN)
      XftPatternAddInteger(p, XFT_SLANT, XFT_SLANT_ROMAN);

   if (flags & FONTFLAG_PROPORTIONAL)
      XftPatternAddInteger(p, XFT_SPACING, XFT_PROPORTIONAL);
   /*
    * Not for "typewriter": fontconfig's stock rules answer a request
    * for mono spacing by putting its default monospace family first,
    * ahead of the courier asked for.  Courier and its stand-ins are
    * monospaced anyway.
    */
   if ((flags & FONTFLAG_MONO) && strcmp(family, "typewriter"))
      XftPatternAddInteger(p, XFT_SPACING, XFT_MONO);

   /*
    * Same width names the core X path puts in the XLFD setwidth field.
    * Xft does not publish XFT_WIDTH; these are the fontconfig values.
    */
   if (flags & FONTFLAG_NARROW)
      XftPatternAddInteger(p, FC_WIDTH, FC_WIDTH_CONDENSED);
   else if (flags & FONTFLAG_CONDENSED)
      XftPatternAddInteger(p, FC_WIDTH, FC_WIDTH_CONDENSED);
   else if (flags & FONTFLAG_NORMAL)
      XftPatternAddInteger(p, FC_WIDTH, FC_WIDTH_NORMAL);
   else if (flags & FONTFLAG_WIDE)
      XftPatternAddInteger(p, FC_WIDTH, FC_WIDTH_EXPANDED);
   else if (flags & FONTFLAG_EXTENDED)
      XftPatternAddInteger(p, FC_WIDTH, FC_WIDTH_EXPANDED);

   XftPatternAddBool(p, XFT_ANTIALIAS, FcTrue);

   XftNameUnparse(p, res, sizeof(res) - 1);
   XftPatternDestroy(p);

   /*
    * For a mono font an explicit size is a cell height, as it is for
    * core X fonts, so tag the name with it; xft_trim_cell() reads the
    * tag back.  The tag also keeps "fixed,10" apart from the unsized
    * "fixed", which is opened at the same pixel size but must keep its
    * natural 6x13 cell.  Proportional fonts are left alone: their core
    * cells are already taller than the nominal size.
    */
   if (sized || fixed) {
      /* the unsized "fixed" keeps the 6x13 cell it was fitted to */
      n = strlen(res);
      snprintf(res + n, sizeof(res) - n, "%s%d", XFT_CELL_TAG,
               fixed ? FIXED_CELL_H : size);
      }
   /* a spec the core X path opens a font for is laid out as that font */
   if (cf != NULL) {
      n = strlen(res);
      snprintf(res + n, sizeof(res) - n, "%s%d", XFT_CORE_TAG,
               corefont_number(cf));
      }
   return res;
}

/*
 * Open the font a pattern name describes.  fontconfig's own settings
 * often leave small text with slight or no hinting, which snaps glyphs
 * only vertically; in a narrow mono cell that blurs the stems together
 * (the m of a 6-pixel "fixed" comes out a grey block).  So a mono font
 * under XFT_FULLHINT pixels is hinted in both directions, by the
 * autohinter so faces without hints of their own get it too.  This is
 * set after matching, where the system configuration cannot undo it.
 * Proportional fonts are left alone: full hinting would change their
 * widths.
 */
#define XFT_FULLHINT 16

static void xft_hint(FcPattern *m)
{
   double px;
   int spacing;

   if (FcPatternGetDouble(m, FC_PIXEL_SIZE, 0, &px) == FcResultMatch &&
       px < XFT_FULLHINT &&
       FcPatternGetInteger(m, FC_SPACING, 0, &spacing) == FcResultMatch &&
       spacing >= FC_MONO) {
      FcPatternDel(m, FC_HINTING);
      FcPatternAddBool(m, FC_HINTING, FcTrue);
      FcPatternDel(m, FC_HINT_STYLE);
      FcPatternAddInteger(m, FC_HINT_STYLE, FC_HINT_FULL);
      FcPatternDel(m, FC_AUTOHINT);
      FcPatternAddBool(m, FC_AUTOHINT, FcTrue);
      }
}

/*
 * The characters a core X font has glyphs for: 32 to 126, 160 to 255.
 */
static int xft_latin1(FcChar8 *buf)
{
   int c, n = 0;

   for (c = 32; c < 256; c++)
      if (c < 127 || c >= 160)
         buf[n++] = c;
   return n;
}

/*
 * A face laid out with a core X font's widths (XFT_CORE_TAG) is drawn
 * with its glyphs at that font's character positions.  A face wider
 * than the core font would crowd its glyphs together, so it is opened
 * smaller, until its Latin-1 characters are as wide in all as the core
 * font's.  The layout does not change, only how big the glyphs are.
 */
static void xft_fit_core(Display *dpy, FcPattern *m, int core)
{
   const struct corefont *cf = corefont_get(core);
   FcPattern *t;
   FcBool scalable;
   XftFont *f;
   XGlyphInfo e;
   FcChar8 buf[256];
   double px;
   int n, cw;

   if (cf == NULL ||
       FcPatternGetBool(m, FC_SCALABLE, 0, &scalable) != FcResultMatch ||
       !scalable ||
       FcPatternGetDouble(m, FC_PIXEL_SIZE, 0, &px) != FcResultMatch)
      return;
   if ((t = FcPatternDuplicate(m)) == NULL)
      return;
   xft_hint(t);
   if ((f = XftFontOpenPattern(dpy, t)) == NULL) {
      FcPatternDestroy(t);
      return;
      }
   n = xft_latin1(buf);
   XftTextExtents8(dpy, f, buf, n, &e);
   XftFontClose(dpy, f);
   cw = corefont_textwidth(cf, (char *)buf, n);
   if (e.xOff > cw && cw > 0) {
      FcPatternDel(m, FC_PIXEL_SIZE);
      FcPatternAddDouble(m, FC_PIXEL_SIZE, px * cw / e.xOff);
      }
}

XftFont *xft_open(Display *dpy, int scr, char *name)
{
   FcPattern *p, *m;
   FcResult r;
   XftFont *f;
   int core = 0;
   char buf[256], *t;

   strncpy(buf, name, sizeof(buf) - 1);
   buf[sizeof(buf) - 1] = '\0';
   if ((t = strstr(buf, XFT_CORE_TAG)) != NULL)
      core = atoi(t + strlen(XFT_CORE_TAG));
   if ((t = strstr(buf, XFT_TAG)) != NULL)
      *t = '\0';
   if ((p = XftNameParse(buf)) == NULL)
      return NULL;
   m = XftFontMatch(dpy, scr, p, &r);
   FcPatternDestroy(p);
   if (m == NULL)
      return NULL;
   if (core)
      xft_fit_core(dpy, m, core);
   xft_hint(m);
   if ((f = XftFontOpenPattern(dpy, m)) == NULL)
      FcPatternDestroy(m);
   return f;
}

/*
 * The core font a pattern name is laid out with (XFT_CORE_TAG), or 0.
 */
int xft_core(char *name)
{
   char *t;
   int n;

   if ((t = strstr(name, XFT_CORE_TAG)) == NULL)
      return 0;
   n = atoi(t + strlen(XFT_CORE_TAG));
   return corefont_get(n) != NULL ? n : 0;
}

/*
 * Find the pixel size an unsized "fixed" is opened at (see above).
 */
void xft_fit_fixed(Display *dpy, int scr)
{
   char spec[32], name[256], *t;
   XftFont *f;
   int px, fits;

   if (xft_fixed_px > 0)
      return;
   for (px = FIXED_CELL_H; px > 8; px--) {
      sprintf(spec, "fixed,%d", px);
      strncpy(name, convert_spec(spec), sizeof(name) - 1);
      name[sizeof(name) - 1] = '\0';
      if ((t = strstr(name, XFT_CORE_TAG)) != NULL)
         *t = '\0';                     /* the face's own widths */
      if ((f = xft_open(dpy, scr, name)) == NULL)
         break;
      fits = f->max_advance_width <= FIXED_CELL_W &&
             f->ascent + f->descent <= FIXED_CELL_H;
      XftFontClose(dpy, f);
      if (fits)
         break;
      }
   xft_fixed_px = px;
}

void ensure_xftdraw(wbp w)
{
   wsp ws = w->window;
   wdp wd = ws->display;

   /*
    * XftDraw objects are bound to a specific Drawable.  If the window
    * or pixmap was replaced (e.g. remap()), recreate the draw context.
    */
   if (ws->pixDraw != NULL &&
       (ws->pix == (Pixmap)NULL || XftDrawDrawable(ws->pixDraw) != ws->pix)) {
      XftDrawDestroy(ws->pixDraw);
      ws->pixDraw = NULL;
      }
   if (ws->winDraw != NULL &&
       (ws->win == (Window)NULL || XftDrawDrawable(ws->winDraw) != ws->win)) {
      XftDrawDestroy(ws->winDraw);
      ws->winDraw = NULL;
      }

   if (ws->pix != (Pixmap)NULL && ws->pixDraw == NULL)
      ws->pixDraw = XftDrawCreate(wd->display, ws->pix, ws->vis, wd->cmap);
   if (ws->win != (Window)NULL && ws->winDraw == NULL &&
       !(ws->bits & 1))         /* ISZOMBIE: being closed */
      ws->winDraw = XftDrawCreate(wd->display, ws->win, ws->vis, wd->cmap);
}

/*
 * Clip() updates the graphics context only. XftDraw does not consult
 * that context, so apply the same rectangle here. clipw < 0 means the
 * clip is off.
 */
static void apply_xft_clip(wbp w, XftDraw *d)
{
   wcp wc = w->context;
   XRectangle r;

   if (d == NULL)
      return;
   if (wc->clipw < 0) {
      XftDrawSetClip(d, NULL);
      return;
      }
   r.x = wc->clipx;
   r.y = wc->clipy;
   r.width = wc->clipw;
   r.height = wc->cliph;
   XftDrawSetClipRectangles(d, 0, 0, &r, 1);
}

int textwidth(wbp w, char *s, int n)
{
   if (UTF8TEXT(w, s, n))
      return utf8width(w, s, n);
   return latin1width(w, s, n);
}

/* how wide s is if each byte is a character */
int latin1width(wbp w, char *s, int n)
{
   XGlyphInfo extents;
   wdp wd = w->window->display;

   if (n <= 0)
      return 0;
   if (w->context->font->xft == NULL)
      return XTextWidth(w->context->font->fsp, s, n);
   if (w->context->font->core)
      return corefont_textwidth(corefont_get(w->context->font->core), s, n);
   XftTextExtents8(wd->display, w->context->font->xft, (FcChar8 *)s, n, &extents);
   return extents.xOff;
}

void drawstrng(wbp w, int x, int y, char *str, int slen)
{
   wsp ws = w->window;
   wcp wc = w->context;
   wdp wd = ws->display;
   XftColor color;
   XRenderColor rc;
   wclrp c;
   char *copy;

   if (slen <= 0)
      return;

   /*
    * Xft paints the foreground with PictOpOver. noop draws nothing.
    * Every other drawop, including reverse, stays on the graphics
    * context, which Xft does not honor.
    */
   if (wc->font->xft == NULL || wc->drawop == DRAWOP_NOOP ||
       wc->drawop != DRAWOP_COPY || ISXORREVERSE(w)) {
      if (wc->drawop == DRAWOP_NOOP && wc->font->xft != NULL)
         return;
      if (UTF8TEXT(w, str, slen)) {
         utf8core(w, x, y, str, slen);
         return;
         }
      if (ws->win)
         XDrawString(wd->display, ws->win, wc->gc, x, y, str, slen);
      XDrawString(wd->display, ws->pix, wc->gc, x, y, str, slen);
      return;
      }

   /*
    * The threads that draw on a window share its XftDraws, and one that
    * resizes or closes it frees them, so take turns.  str may point into
    * the string region, where a collection can move it during the wait.
    */
   if ((copy = malloc(slen)) == NULL)
      return;
   memcpy(copy, str, slen);
   str = copy;
   winrsc_lock();
   ensure_xftdraw(w);
   apply_xft_clip(w, ws->pixDraw);
   apply_xft_clip(w, ws->winDraw);

   c = &DCOLORS(wd)[wc->fg];
   /*
    * Mutable colors are changed with XStoreColor. That updates the
    * pixel and the colormap entry, not these cached components, so
    * reading r/g/b paints the text black or in a stale color.
    */
   if (c->type == CLR_MUTABLE) {
      XColor xc;
      xc.pixel = c->c;
      XQueryColor(wd->display, wd->cmap, &xc);
      rc.red = xc.red;
      rc.green = xc.green;
      rc.blue = xc.blue;
      }
   else {
      rc.red = c->r;
      rc.green = c->g;
      rc.blue = c->b;
      }
   rc.alpha = 0xffff;

   if (!XftColorAllocValue(wd->display, ws->vis, wd->cmap, &rc, &color)) {
      winrsc_unlock();
      free(copy);
      return;
      }

   if (UTF8TEXT(w, str, slen))
      utf8xft(w, &color, x, y, str, slen);
   else if (wc->font->core) {
      /* each glyph at its core X font character's position */
      const struct corefont *cf = corefont_get(wc->font->core);
      XftCharSpec cs[128];
      int i, n;

      while (slen > 0) {
         n = slen < 128 ? slen : 128;
         for (i = 0; i < n; i++) {
            cs[i].ucs4 = (unsigned char)str[i];
            cs[i].x = x;
            cs[i].y = y - wc->font->lift;
            x += corefont_width(cf, (unsigned char)str[i]);
            }
         if (ws->pixDraw != NULL)
            XftDrawCharSpec(ws->pixDraw, &color, wc->font->xft, cs, n);
         if (ws->win != (Window)NULL && ws->winDraw != NULL)
            XftDrawCharSpec(ws->winDraw, &color, wc->font->xft, cs, n);
         str += n;
         slen -= n;
         }
      }
   else {
      if (ws->pixDraw != NULL)
         XftDrawString8(ws->pixDraw, &color, wc->font->xft, x, y,
                        (FcChar8 *)str, slen);
      if (ws->win != (Window)NULL && ws->winDraw != NULL)
         XftDrawString8(ws->winDraw, &color, wc->font->xft, x, y,
                        (FcChar8 *)str, slen);
      }

   XftColorFree(wd->display, ws->vis, wd->cmap, &color);
   winrsc_unlock();
   free(copy);
}

/*
 * fwidth for an Xft font.  A core X font reports max_bounds.width, the
 * widest of its characters, which are Latin-1.  max_advance_width
 * covers every glyph of the face, and comes out a third wider or more
 * for a proportional face, so measure the same characters instead.
 */
int xft_maxwidth(Display *dpy, XftFont *f, int core)
{
   XGlyphInfo e;
   FcChar8 ch;
   int c, w = 0;

   if (core)
      return corefont_get(core)->maxwidth;

   for (c = 32; c < 256; c++) {
      if (c >= 127 && c < 160)
         continue;
      ch = c;
      XftTextExtents8(dpy, f, &ch, 1, &e);
      if (e.xOff > w)
         w = e.xOff;
      }
   return w > 0 ? w : f->max_advance_width;
}

/*
 * Layout height for an Xft font.  A pixel size is an em size, and Xft
 * rounds ascent and descent up, so the cell comes out 15-30% taller than
 * the same size does for a core X font.  When the name carries an
 * explicit size, trim ascent and descent so they sum to it, keeping the
 * font's own proportion.  Glyphs and advances are not touched.
 */
void xft_trim_cell(Display *dpy, XftFont *f, char *name, int *asc,
                   int *desc, int *lift)
{
   char *t;
   int a = f->ascent, d = f->descent, want, under;
   const struct corefont *cf;
   XGlyphInfo e;

   *asc = a;
   *desc = d;
   *lift = 0;
   /*
    * The underscore's depth below the baseline.  A line's cell must
    * reach it: the next line's background is filled from the cell's
    * bottom, and erases whatever is below it.
    */
   XftTextExtents8(dpy, f, (FcChar8 *)"_", 1, &e);
   under = (int)e.height - (int)e.y;
   if ((t = strstr(name, XFT_CORE_TAG)) != NULL &&
       (cf = corefont_get(atoi(t + strlen(XFT_CORE_TAG)))) != NULL) {
      /*
       * The core X font's cell, ascent and descent included, so the
       * baseline sits where it did.  A face whose descenders or
       * underscore reach below the core font's descent is drawn that
       * much higher, so that they stay inside the cell.
       */
      FcChar8 ch;
      int c;

      *asc = cf->ascent;
      *desc = cf->descent;
      for (c = 33; c < 127; c++) {
         ch = (FcChar8)c;
         XftTextExtents8(dpy, f, &ch, 1, &e);
         if (e.height > 0 &&
             (int)e.height - (int)e.y - cf->descent > *lift)
            *lift = (int)e.height - (int)e.y - cf->descent;
         }
      return;
      }
   if ((t = strstr(name, XFT_CELL_TAG)) == NULL) {
      /*
       * No cell asked for.  Xft rounds the ascent and the descent up,
       * each by most of a pixel at some sizes, and a line comes out
       * one or two pixels taller than the core font's.  Round them to
       * the nearest pixel instead.
       */
      FT_Face face = XftLockFace(f);
      if (face != NULL) {
         if (FT_IS_SCALABLE(face)) {
            FT_Fixed ys = face->size->metrics.y_scale;
            int ra = (int)((FT_MulFix(face->ascender, ys) + 32) >> 6);
            int rd = (int)((FT_MulFix(-face->descender, ys) + 32) >> 6);
            if (rd < under)             /* keep the underscore */
               rd = under < d ? under : d;
            if (ra > 0 && rd >= 0 && ra <= a && rd <= d) {
               *asc = ra;
               *desc = rd;
               }
            }
         XftUnlockFace(f);
         }
      return;
      }
   want = atoi(t + strlen(XFT_CELL_TAG));
   if (want < 1 || a + d <= want)
      return;
   d = (int)((double)d * want / (a + d) + 0.5);
   if (under > d && under < want)      /* keep the underscore */
      d = under;
   *asc = want - d;
   *desc = d;
}

#endif /* XWindows && HAVE_LIBXFT */
