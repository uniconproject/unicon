/*
 * uwinfont.c - the fonts of MS Windows, for SDL graphics there.
 *
 * Programs written for MS Windows graphics are laid out for the fonts it
 * gives them: dialogs and text windows are sized by their line height,
 * fwidth and text widths.  So that such programs look the same with SDL
 * graphics, a font spec is handed to GDI as MS Windows graphics hands it
 * over (mkfont() and findfont() in runtime/rmswin.ri).  The font is then
 * the one GDI picks on this system, its metrics are GDI's, and so are
 * its glyphs, which the canvas (ucanvas.c) draws as it draws any others.
 *
 * Nothing is locked here: the canvas calls these holding its lock.
 */

#include "../h/rt.h"

#if defined(SDLGraphics) && NT

#include "../h/uwinfont.h"

struct uwinfont {
   HFONT font;                          /* at the size asked for: metrics */
   HFONT big;                           /* at the canvas's density: glyphs */
   int ascent, descent, maxwidth, overhang;
   int bascent, bheight;                /* of big, in device pixels */
   short advance[256];
   };

/*
 * One device context to measure with, and one with a bitmap to draw
 * glyphs into; the bitmap grows to hold the largest glyph asked for.
 * CreateCompatibleDC(NULL) belongs to the thread that called it and is
 * invalid after that thread exits, so both contexts are made compatible
 * with the screen, which any thread can keep using.
 */
static HDC measuredc, drawdc;
static HBITMAP drawbm, nobm;
static unsigned int *drawbits;
static int draww, drawh;

static HDC screenmemdc(void)
{
   HDC screen, mem;

   screen = CreateDCA("DISPLAY", NULL, NULL, NULL);
   if (screen == NULL)
      return NULL;
   mem = CreateCompatibleDC(screen);
   DeleteDC(screen);
   return mem;
}

static int drawroom(int w, int h)
{
   BITMAPINFO bmi;
   HBITMAP dib;                         /* (bm is a macro of rt.h) */
   void *bits;

   if (drawdc == NULL && (drawdc = screenmemdc()) == NULL)
      return 0;
   if (drawbm != NULL && w <= draww && h <= drawh)
      return 1;
   if (w < draww) w = draww;
   if (h < drawh) h = drawh;
   memset(&bmi, 0, sizeof(bmi));
   bmi.bmiHeader.biSize = sizeof(bmi.bmiHeader);
   bmi.bmiHeader.biWidth = w;
   bmi.bmiHeader.biHeight = -h;                 /* top row first */
   bmi.bmiHeader.biPlanes = 1;
   bmi.bmiHeader.biBitCount = 32;
   bmi.bmiHeader.biCompression = BI_RGB;
   dib = CreateDIBSection(drawdc, &bmi, DIB_RGB_COLORS, &bits, NULL, 0);
   if (dib == NULL)
      return 0;
   if (drawbm == NULL)
      nobm = SelectObject(drawdc, dib);
   else {
      SelectObject(drawdc, dib);
      DeleteObject(drawbm);
      }
   drawbm = dib;
   drawbits = bits;
   draww = w;
   drawh = h;
   return 1;
}

/*
 * The font GDI has for a family, as findfont() of MS Windows graphics
 * asks for it.  The size is the height of a line of text.
 */
static HFONT findfont(char *family, int size, int flags, int ansi)
{
   int charset, weight;
   char slant, spacing;
   CPINFO cp;

   if (size < 0) size = DEFAULTFONTSIZE;

   if (flags & FONTFLAG_MEDIUM)
      weight = FW_MEDIUM;
   else if ((flags & FONTFLAG_DEMI) && (flags & FONTFLAG_BOLD))
      weight = FW_DEMIBOLD;
   else if (flags & FONTFLAG_BOLD)
      weight = FW_BOLD;
   else if (flags & FONTFLAG_DEMI)
      weight = FW_SEMIBOLD;
   else if (flags & FONTFLAG_LIGHT)
      weight = FW_LIGHT;
   else
      weight = FW_DONTCARE;

   if (flags & FONTFLAG_ITALIC)
      slant = 1;
   else
      slant = 0;

   if (flags & FONTFLAG_LATIN1)
      charset = ANSI_CHARSET;
   else if (flags & FONTFLAG_LATIN2)
      charset = EASTEUROPE_CHARSET;
   else if (flags & FONTFLAG_CYRILLIC)
      charset = RUSSIAN_CHARSET;
   else if (flags & FONTFLAG_ARABIC)
      charset = ARABIC_CHARSET;
   else if (flags & FONTFLAG_GREEK)
      charset = GREEK_CHARSET;
   else if (flags & FONTFLAG_HEBREW)
      charset = HEBREW_CHARSET;
   else if (flags & FONTFLAG_LATIN6)
      charset = ANSI_CHARSET;
   else
      /* the ANSI character set, where a character is one byte */
      charset = (ansi && GetCPInfo(GetACP(), &cp) && cp.MaxCharSize == 1) ?
         ANSI_CHARSET : DEFAULT_CHARSET;

   if (flags & FONTFLAG_PROPORTIONAL)
      spacing = VARIABLE_PITCH;
   else if (flags & FONTFLAG_MONO)
      spacing = FIXED_PITCH;
   else spacing = DEFAULT_PITCH;

   return CreateFontA(size, 0, 0, 0, weight, slant, 0, 0, charset,
                      OUT_DEFAULT_PRECIS, CLIP_DEFAULT_PRECIS, DEFAULT_QUALITY,
                      spacing, family);
}

/*
 * The font for a spec, as mkfont() of MS Windows graphics chooses it:
 * its faces for Unicon's portable families, and any other family by its
 * name.
 */
static HFONT specfont(char *family, int flags, int size)
{
   char *stdfam = NULL;

   if (!strcmp(family, "mono")) {
      stdfam = "Lucida Console";
      flags |= FONTFLAG_MONO + FONTFLAG_SANS;
      }
   else if (!strcmp(family, "fixed")) {
      stdfam = "Lucida Sans";
      flags |= FONTFLAG_PROPORTIONAL + FONTFLAG_SANS;
      }
   else if (!strcmp(family, "typewriter")) {
      stdfam = "Courier New";
      flags |= FONTFLAG_MONO + FONTFLAG_SERIF;
      }
   else if (!strcmp(family, "sans")) {
      stdfam = "Arial";
      flags |= FONTFLAG_PROPORTIONAL + FONTFLAG_SANS;
      }
   else if (!strcmp(family, "serif")) {
      stdfam = "Times New Roman";
      flags |= FONTFLAG_PROPORTIONAL + FONTFLAG_SERIF;
      }
   if (stdfam)
      return findfont(stdfam, size, flags, 1);
   return findfont(family, size, flags, 0);     /* as it is named */
}

/*
 * The font of a new window, as alc_context() of MS Windows graphics
 * makes it: a fixed-pitch font with lines 16 pixels high, of the face
 * named, or of the face GDI chooses.
 */
static HFONT defaultfont(char *face)
{
   CPINFO cp;
   return CreateFontA(16, 0, 0, 0, FW_NORMAL, 0, 0, 0,
                      (GetCPInfo(GetACP(), &cp) && cp.MaxCharSize == 1) ?
                         ANSI_CHARSET : DEFAULT_CHARSET,
                      OUT_DEFAULT_PRECIS, CLIP_DEFAULT_PRECIS, DEFAULT_QUALITY,
                      FIXED_PITCH | FF_MODERN, face);
}

struct uwinfont *uwinfont_open(char *family, int styles, int size, int def,
                               int scale)
{
   struct uwinfont *wf;
   TEXTMETRICA tm;
   HFONT old;
   int c;

   if (measuredc == NULL && (measuredc = screenmemdc()) == NULL)
      return NULL;
   if ((wf = calloc(1, sizeof(struct uwinfont))) == NULL)
      return NULL;
   wf->font = def ? defaultfont(family) : specfont(family, styles, size);
   if (wf->font == NULL) {
      free(wf);
      return NULL;
      }

   /*
    * The metrics MS Windows graphics reports (setfont() there): fwidth
    * is the widest of the 256 characters, each measured as a text of
    * one.  A font GDI emboldens or slants itself measures every text
    * tmOverhang wider than its characters advance.
    */
   old = SelectObject(measuredc, wf->font);
   memset(&tm, 0, sizeof(tm));
   GetTextMetricsA(measuredc, &tm);
   wf->ascent = tm.tmAscent;
   wf->descent = tm.tmDescent;
   wf->overhang = tm.tmOverhang;
   wf->maxwidth = -1;
   for (c = 0; c < 256; c++) {
      char s = (char)c;
      SIZE sz;
      sz.cx = 0;
      GetTextExtentPointA(measuredc, &s, 1, &sz);
      if (sz.cx > wf->maxwidth) wf->maxwidth = sz.cx;
      wf->advance[c] = (short)(sz.cx - wf->overhang);
      }

   /*
    * Glyphs come from the same font.  On a high-density display they
    * are drawn that much larger, in the face GDI chose for the size
    * asked for.
    */
   wf->big = wf->font;
   wf->bascent = tm.tmAscent;
   wf->bheight = tm.tmHeight;
   if (scale > 1) {
      LOGFONTA lf;
      if (GetObjectA(wf->font, sizeof(lf), &lf) &&
          GetTextFaceA(measuredc, sizeof(lf.lfFaceName), lf.lfFaceName)) {
         HFONT big;
         lf.lfHeight = tm.tmHeight * scale;
         lf.lfWidth = 0;
         if ((big = CreateFontIndirectA(&lf)) != NULL) {
            SelectObject(measuredc, big);
            if (GetTextMetricsA(measuredc, &tm)) {
               wf->big = big;
               wf->bascent = tm.tmAscent;
               wf->bheight = tm.tmHeight;
               }
            else {
               SelectObject(measuredc, wf->font);
               DeleteObject(big);
               }
            }
         }
      }
   SelectObject(measuredc, old);
   return wf;
}

void uwinfont_close(struct uwinfont *wf)
{
   if (wf == NULL) return;
   if (wf->big != wf->font) DeleteObject(wf->big);
   DeleteObject(wf->font);
   free(wf);
}

int uwinfont_ascent(struct uwinfont *wf)   { return wf->ascent; }
int uwinfont_descent(struct uwinfont *wf)  { return wf->descent; }
int uwinfont_maxwidth(struct uwinfont *wf) { return wf->maxwidth; }
int uwinfont_overhang(struct uwinfont *wf) { return wf->overhang; }

int uwinfont_advance(struct uwinfont *wf, int c)
{
   return wf->advance[c & 255];
}

/*
 * A glyph is what GDI draws for the character, in black on white, with
 * the smoothing the system is set to, as MS Windows graphics draws its
 * text.  The darkness of each pixel is its coverage; the colored edges
 * of ClearType average to grey.
 */
int uwinfont_glyph(struct uwinfont *wf, int c, int *w, int *h, int *left,
                   int *top, unsigned char **bits)
{
   HFONT old;
   SIZE sz;
   char s = (char)c;
   int mx, my, bw, bh, x, y, x0, y0, x1, y1;
   unsigned char *p;

   *w = *h = *left = *top = 0;
   *bits = NULL;

   /*
    * Room around the character's cell for what reaches out of it, as
    * the tail of an italic f does.
    */
   mx = wf->bheight;
   my = wf->bheight / 2 + 1;
   if (drawdc == NULL && !drawroom(1, 1))
      return 0;
   old = SelectObject(drawdc, wf->big);
   sz.cx = 0;
   GetTextExtentPointA(drawdc, &s, 1, &sz);
   bw = sz.cx + 2 * mx;
   bh = wf->bheight + 2 * my;
   if (!drawroom(bw, bh)) {
      SelectObject(drawdc, old);
      return 0;
      }
   PatBlt(drawdc, 0, 0, bw, bh, WHITENESS);
   SetBkMode(drawdc, TRANSPARENT);
   SetTextColor(drawdc, RGB(0, 0, 0));
   SetTextAlign(drawdc, TA_LEFT | TA_BASELINE);
   TextOutA(drawdc, mx, my + wf->bascent, &s, 1);
   GdiFlush();
   SelectObject(drawdc, old);

   x0 = bw; y0 = bh; x1 = y1 = -1;
   for (y = 0; y < bh; y++) {
      unsigned int *row = drawbits + (long)y * draww;
      for (x = 0; x < bw; x++)
         if ((row[x] & 0xFFFFFF) != 0xFFFFFF) {
            if (x < x0) x0 = x;
            if (x > x1) x1 = x;
            if (y < y0) y0 = y;
            y1 = y;
            }
      }
   if (x1 < 0)
      return 1;                         /* a blank */

   if ((p = malloc((long)(x1 - x0 + 1) * (y1 - y0 + 1))) == NULL)
      return 0;
   *bits = p;
   for (y = y0; y <= y1; y++) {
      unsigned int *row = drawbits + (long)y * draww;
      for (x = x0; x <= x1; x++) {
         unsigned int v = row[x];
         *p++ = (unsigned char)(255 - (((v >> 16) & 255) + ((v >> 8) & 255) +
                                       (v & 255) + 1) / 3);
         }
      }
   *w = x1 - x0 + 1;
   *h = y1 - y0 + 1;
   *left = x0 - mx;
   *top = my + wf->bascent - y0;
   return 1;
}

#else                                   /* SDLGraphics && NT */
#pragma GCC diagnostic push
#pragma GCC diagnostic ignored "-Wunused-variable"
  static char x;
#pragma GCC diagnostic pop
#endif                                  /* SDLGraphics && NT */
