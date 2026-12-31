/*
 * ucanvas.c - portable software canvas for Unicon's SDL graphics backend.
 *
 * Everything the 2D graphics facilities draw is rasterized here into a
 * 0x00RRGGBB pixel buffer: points, lines, rectangles, polygons, arcs and
 * text.  Drawing honours the Unicon (X11-derived) graphics state: drawing
 * operation, line width and style, fill style with patterns, and a clip
 * rectangle.  Text uses FreeType; faces are found with fontconfig where
 * available and in the platform font directories otherwise.
 *
 * The 3D fonts are found here too, in builds with any graphics backend.
 *
 * Plain C, compiled outside rtt, with no dependency on SDL: the canvas is
 * usable (and testable) without a window system.
 *
 * Geometry conventions follow X11 so that existing programs render the
 * same way: thin lines include both end points, filled shapes include the
 * pixels whose centres lie inside the shape (centres are at integer
 * coordinates; left and top edges are inside, right and bottom are not),
 * an outlined w x h rectangle or arc covers (w+1) x (h+1) pixels and a
 * filled one covers w x h pixels.
 */

#include "../h/define.h"
#include "../h/config.h"

#if HAVE_LIBGL && HAVE_LIBFREETYPE
#define FONT3D 1
#endif

#if defined(SDLGraphics) || defined(FONT3D)

#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <limits.h>
#include <stdint.h>
#include <math.h>
#include <ctype.h>
#include <sys/stat.h>
#include <dirent.h>

#include <ft2build.h>
#include FT_FREETYPE_H
#include FT_SYNTHESIS_H

#ifdef HAVE_LIBFONTCONFIG
#include <fontconfig/fontconfig.h>
#endif                                  /* HAVE_LIBFONTCONFIG */

#include "../h/ucanvas.h"
#include "../h/udraw.h"
#include "../h/utext.h"
#include "../h/corefont.h"
#ifdef _WIN32
#include "../h/uwinfont.h"
#endif                                  /* _WIN32 */

#ifndef M_PI
#define M_PI 3.14159265358979323846
#endif

#ifdef SDLGraphics
#define RGBMASK 0x00FFFFFFu

/*
 * double to int conversions that stay inside the int range, for
 * coordinates far off the canvas
 */
static int iclamp(double v)
{
   if (v > 1e9) return 1000000000;
   if (v < -1e9) return -1000000000;
   return (int)v;
}
#define iround(v) iclamp(floor((v) + 0.5))
#define ifloor(v) iclamp(floor(v))
#define iceil(v)  iclamp(ceil(v))

/*
 * ------------------------------------------------------------------
 * Canvas management
 * ------------------------------------------------------------------
 */

static int dscale = 1;                  /* scale for new canvases/fonts */

/*
 * The lock around canvas and font work.  Several threads may draw at
 * once, each to its own window or to the same one, while another
 * resizes a canvas or a window system thread presents it; and every
 * window shares the font cache.  The window layer installs its lock
 * (which must be recursive: text drawing fills and draws).  Without
 * one, nothing is locked.
 */
static void (*lock_fn)(void), (*unlock_fn)(void);
#define UCLOCK()   do { if (lock_fn) lock_fn(); } while (0)
#define UCUNLOCK() do { if (unlock_fn) unlock_fn(); } while (0)

void uc_set_lock(void (*lock)(void), void (*unlock)(void))
{
   lock_fn = lock;
   unlock_fn = unlock;
}

void uc_set_scale(int scale)
{
   if (scale < 1) scale = 1;
   if (scale > 4) scale = 4;
   dscale = scale;
}

int uc_get_scale(void)
{
   return dscale;
}

/*
 * Bytes for a width x height canvas at this scale, or 0 if that does
 * not fit.  pw * ph * sizeof(unsigned int) wraps a 32-bit size_t for a
 * 16384 square at scale 2, and malloc(0) would then be written past.
 * On success *pw and *ph are the device size.
 */
static size_t canvas_bytes(int width, int height, int scale, int *pw, int *ph)
{
   long long a, b, n;

   if (scale < 1) scale = 1;
   a = (long long)width * scale;
   b = (long long)height * scale;
   if (a < 1 || b < 1 || a > INT_MAX || b > INT_MAX || a > LLONG_MAX / b)
      return 0;
   n = a * b;
   /*
    * SIZE_MAX does not fit in a signed long long, so cast it only after
    * the division.  (long long)SIZE_MAX is -1, and every canvas was rejected.
    */
   if (n > LONG_MAX ||
       (unsigned long long)n > SIZE_MAX / sizeof(unsigned int))
      return 0;
   *pw = (int)a;
   *ph = (int)b;
   return (size_t)n * sizeof(unsigned int);
}

struct ucanvas *uc_canvas_new(int width, int height, unsigned int bg)
{
   struct ucanvas *c;
   long i, n;
   size_t nbytes;
   int pw, ph;

   if (width < 1) width = 1;
   if (height < 1) height = 1;
   c = calloc(1, sizeof(struct ucanvas));
   if (c == NULL)
      return NULL;
   c->scale = dscale;
   nbytes = canvas_bytes(width, height, c->scale, &pw, &ph);
   if (nbytes == 0 || (c->px = malloc(nbytes)) == NULL) {
      free(c);
      return NULL;
      }
   c->pw = pw;
   c->ph = ph;
   n = (long)pw * ph;
   for (i = 0; i < n; i++)
      c->px[i] = bg & RGBMASK;
   c->width = width;
   c->height = height;
   c->dirty = 1;
   c->dx0 = c->dy0 = 0;
   c->dx1 = width - 1;
   c->dy1 = height - 1;
   return c;
}

static void canvas_free_l(struct ucanvas *c)
{
   if (c) {
      free(c->px);
      free(c);
      }
}

/*
 * Change the canvas size, keeping the old pixels at the top left and
 * filling any new area with bg.  Returns 0 if out of memory.
 */
static int canvas_resize_l(struct ucanvas *c, int width, int height,
                           unsigned int bg)
{
   unsigned int *np;
   int x, y, pw, ph;
   size_t nbytes;

   if (width < 1) width = 1;
   if (height < 1) height = 1;
   if (width == c->width && height == c->height)
      return 1;
   nbytes = canvas_bytes(width, height, c->scale, &pw, &ph);
   if (nbytes == 0)
      return 0;
   np = malloc(nbytes);
   if (np == NULL)
      return 0;
   for (y = 0; y < ph; y++) {
      unsigned int *row = np + (long)y * pw;
      for (x = 0; x < pw; x++)
         row[x] = (x < c->pw && y < c->ph) ?
            c->px[(long)y * c->pw + x] : (bg & RGBMASK);
      }
   free(c->px);
   c->px = np;
   c->width = width;
   c->height = height;
   c->pw = pw;
   c->ph = ph;
   c->dirty = 1;
   c->dx0 = c->dy0 = 0;
   c->dx1 = width - 1;
   c->dy1 = height - 1;
   return 1;
}

void uc_canvas_clean(struct ucanvas *c)
{
   c->dirty = 0;
}

void uc_gc_init(struct ucgc *gc)
{
   memset(gc, 0, sizeof(*gc));
   gc->fg = 0x000000;
   gc->bg = 0xFFFFFF;
   gc->op = UC_OP_COPY;
   gc->linewidth = 1;
   gc->linestyle = UC_LINE_SOLID;
   gc->fillstyle = UC_FILL_SOLID;
}

static void mark(struct ucanvas *c, int x0, int y0, int x1, int y1)
{
   if (!c->dirty) {
      c->dirty = 1;
      c->dx0 = x0; c->dy0 = y0; c->dx1 = x1; c->dy1 = y1;
      return;
      }
   if (x0 < c->dx0) c->dx0 = x0;
   if (y0 < c->dy0) c->dy0 = y0;
   if (x1 > c->dx1) c->dx1 = x1;
   if (y1 > c->dy1) c->dy1 = y1;
}

/*
 * ------------------------------------------------------------------
 * Pixel operations
 * ------------------------------------------------------------------
 */

static inline unsigned int rop(int op, unsigned int s, unsigned int d)
{
   unsigned int r;
   switch (op) {
      case UC_OP_CLEAR:        r = 0;             break;
      case UC_OP_AND:          r = s & d;         break;
      case UC_OP_ANDREVERSE:   r = s & ~d;        break;
      case UC_OP_COPY:         r = s;             break;
      case UC_OP_ANDINVERTED:  r = ~s & d;        break;
      case UC_OP_NOOP:         r = d;             break;
      case UC_OP_XOR:          r = s ^ d;         break;
      case UC_OP_OR:           r = s | d;         break;
      case UC_OP_NOR:          r = ~(s | d);      break;
      case UC_OP_EQUIV:        r = ~(s ^ d);      break;
      case UC_OP_INVERT:       r = ~d;            break;
      case UC_OP_ORREVERSE:    r = s | ~d;        break;
      case UC_OP_COPYINVERTED: r = ~s;            break;
      case UC_OP_ORINVERTED:   r = ~s | d;        break;
      case UC_OP_NAND:         r = ~(s & d);      break;
      case UC_OP_SET:          r = ~0u;           break;
      case UC_OP_REVERSE:
         r = ((((s >> 16) - (d >> 16)) & 255) << 16) |
             ((((s >> 8) - (d >> 8)) & 255) << 8) | ((s - d) & 255);
         break;
      default:                 r = s;             break;
      }
   return r & RGBMASK;
}

/*
 * The effective clip region: canvas bounds intersected with the gc clip.
 * Half-open: x0 <= x < x1.  Returns 0 if nothing can be drawn.
 */
struct clip { int x0, y0, x1, y1; };

static int getclip(struct ucanvas *c, struct ucgc *gc, struct clip *cl)
{
   cl->x0 = 0; cl->y0 = 0; cl->x1 = c->width; cl->y1 = c->height;
   if (gc && gc->clipon) {
      if (gc->clipx > cl->x0) cl->x0 = gc->clipx;
      if (gc->clipy > cl->y0) cl->y0 = gc->clipy;
      if (gc->clipx + gc->clipw < cl->x1) cl->x1 = gc->clipx + gc->clipw;
      if (gc->clipy + gc->cliph < cl->y1) cl->y1 = gc->clipy + gc->cliph;
      }
   return cl->x0 < cl->x1 && cl->y0 < cl->y1;
}

static int patbit(struct ucgc *gc, int x, int y)
{
   int px, py;
   if (gc->patw <= 0 || gc->path <= 0)
      return 1;
   px = x % gc->patw; if (px < 0) px += gc->patw;
   py = y % gc->path; if (py < 0) py += gc->path;
   return (gc->pat[py] >> px) & 1;
}

/*
 * Paint pixels x0..x1 (already clipped) of row y through the gc's
 * pattern: stippled paints color where the pattern has a 1 bit, opaque
 * stippled paints the foreground there and the background elsewhere.
 */
static void pattern_span(struct ucanvas *c, struct ucgc *gc, int y, int x0,
                         int x1, unsigned int color)
{
   unsigned int *row, bits = ~0u;
   int x, k, dy, s = c->scale, op = gc->op, px0, px;

   /* this row of the pattern, and the pattern column of x0 */
   if (gc->path > 0) {
      int py = y % gc->path;
      if (py < 0) py += gc->path;
      bits = gc->pat[py];
      }
   px0 = x0 % gc->patw;
   if (px0 < 0) px0 += gc->patw;

   for (dy = 0; dy < s; dy++) {
      row = c->px + (long)(y * s + dy) * c->pw;
      if (gc->fillstyle == UC_FILL_STIPPLED) {
         for (x = x0, px = px0; x <= x1; x++) {
            if ((bits >> px) & 1)
               for (k = x * s; k < (x + 1) * s; k++)
                  row[k] = rop(op, color, row[k]);
            if (++px == gc->patw) px = 0;
            }
         }
      else {                                    /* opaque stipple */
         for (x = x0, px = px0; x <= x1; x++) {
            unsigned int col = ((bits >> px) & 1) ? gc->fg : gc->bg;
            for (k = x * s; k < (x + 1) * s; k++)
               row[k] = rop(op, col, row[k]);
            if (++px == gc->patw) px = 0;
            }
         }
      }
}

/*
 * Paint pixels x0..x1 (inclusive) of row y.  which is 1 for the
 * foreground ("on" pixels) and 2 for the background (gaps of a striped
 * line).  Applies clipping, fill style and the drawing operation.
 */
static void hspan(struct ucanvas *c, struct ucgc *gc, struct clip *cl,
                  int y, int x0, int x1, int which)
{
   unsigned int *row, color;
   int x, dy, s = c->scale, op = gc->op;

   if (y < cl->y0 || y >= cl->y1) return;
   if (x0 < cl->x0) x0 = cl->x0;
   if (x1 >= cl->x1) x1 = cl->x1 - 1;
   if (x0 > x1) return;
   mark(c, x0, y, x1, y);
   color = (which == 1) ? gc->fg : gc->bg;

   if (gc->fillstyle != UC_FILL_SOLID && gc->patw > 0) {
      pattern_span(c, gc, y, x0, x1, color);
      return;
      }
   color &= RGBMASK;
   if (s == 1 && op == UC_OP_COPY) {    /* the usual case, kept short */
      unsigned int *p = c->px + (long)y * c->pw + x0, *e = p + (x1 - x0 + 1);
      while (p < e) *p++ = color;
      return;
      }

   /* each logical pixel is an s x s block of device pixels */
   for (dy = 0; dy < s; dy++) {
      row = c->px + (long)(y * s + dy) * c->pw;
      /* the usual operations get loops of their own */
      if (op == UC_OP_COPY) {
         for (x = x0 * s; x < (x1 + 1) * s; x++) row[x] = color;
         }
      else if (op == UC_OP_REVERSE) {
         for (x = x0 * s; x < (x1 + 1) * s; x++)
            row[x] = rop(UC_OP_REVERSE, color, row[x]);
         }
      else if (op == UC_OP_XOR) {
         for (x = x0 * s; x < (x1 + 1) * s; x++)
            row[x] = rop(UC_OP_XOR, color, row[x]);
         }
      else {
         for (x = x0 * s; x < (x1 + 1) * s; x++)
            row[x] = rop(op, color, row[x]);
         }
      }
}

/*
 * ------------------------------------------------------------------
 * Coverage masks
 *
 * Wide lines (built from several overlapping pieces) are first
 * rasterized into a mask and then painted once, so that every pixel is
 * touched once no matter how many pieces cover it.  That keeps xor and
 * the other non-idempotent drawing operations correct at line joins.
 * A mask value is 0 (untouched), 1 (foreground) or 2 (background).
 * ------------------------------------------------------------------
 */

struct direct_arg;

struct mask {
   int x0, y0, w, h;                    /* covers [x0,x0+w) x [y0,y0+h) */
   unsigned char *m;
   struct direct_arg *direct;           /* if set, paint at once instead */
   };

static int mask_init(struct mask *mk, struct clip *cl,
                     double bx0, double by0, double bx1, double by1)
{
   int x0 = ifloor(bx0) - 1, y0 = ifloor(by0) - 1;
   int x1 = iceil(bx1) + 2, y1 = iceil(by1) + 2;
   if (x0 < cl->x0) x0 = cl->x0;
   if (y0 < cl->y0) y0 = cl->y0;
   if (x1 > cl->x1) x1 = cl->x1;
   if (y1 > cl->y1) y1 = cl->y1;
   mk->m = NULL;
   mk->direct = NULL;
   if (x0 >= x1 || y0 >= y1) return 0;
   mk->x0 = x0; mk->y0 = y0; mk->w = x1 - x0; mk->h = y1 - y0;
   mk->m = calloc((long)mk->w * mk->h, 1);
   return mk->m != NULL;
}

static void mask_span(struct mask *mk, int y, int xa, int xb, int v)
{
   int x;
   unsigned char *row;
   y -= mk->y0;
   if (y < 0 || y >= mk->h) return;
   xa -= mk->x0; xb -= mk->x0;
   if (xa < 0) xa = 0;
   if (xb >= mk->w) xb = mk->w - 1;
   row = mk->m + (long)y * mk->w;
   for (x = xa; x <= xb; x++)
      if (v == 1 || row[x] == 0)
         row[x] = v;
}

static void mask_apply(struct ucanvas *c, struct ucgc *gc, struct clip *cl,
                       struct mask *mk)
{
   int y, x, start;
   for (y = 0; y < mk->h; y++) {
      unsigned char *row = mk->m + (long)y * mk->w;
      x = 0;
      while (x < mk->w) {
         int v = row[x];
         if (v == 0) { x++; continue; }
         start = x;
         while (x < mk->w && row[x] == v) x++;
         hspan(c, gc, cl, y + mk->y0, start + mk->x0, x - 1 + mk->x0, v);
         }
      }
   free(mk->m);
   mk->m = NULL;
}

/*
 * ------------------------------------------------------------------
 * Polygon scan conversion (even-odd rule, pixel centres at integers)
 * ------------------------------------------------------------------
 */

struct dpt { double x, y; };

typedef void (*spanfn)(void *arg, int y, int xa, int xb);

static int dcmp(const void *a, const void *b)
{
   double d = *(const double *)a - *(const double *)b;
   return (d < 0) ? -1 : (d > 0);
}

static void scan_polygon(struct dpt *p, int n, int ylo, int yhi,
                         spanfn fn, void *arg)
{
   double ymin, ymax, *xs, xstack[64];
   int i, y, y0, y1, nx;

   if (n < 3) return;
   ymin = ymax = p[0].y;
   for (i = 1; i < n; i++) {
      if (p[i].y < ymin) ymin = p[i].y;
      if (p[i].y > ymax) ymax = p[i].y;
      }
   y0 = iceil(ymin);
   y1 = iceil(ymax) - 1;
   if (y0 < ylo) y0 = ylo;
   if (y1 > yhi) y1 = yhi;
   if (y0 > y1) return;

   xs = (n <= 64) ? xstack : malloc(n * sizeof(double));
   if (xs == NULL) return;

   for (y = y0; y <= y1; y++) {
      nx = 0;
      for (i = 0; i < n; i++) {
         struct dpt *a = &p[i], *b = &p[(i + 1 < n) ? i + 1 : 0];
         if ((a->y <= y && y < b->y) || (b->y <= y && y < a->y))
            xs[nx++] = a->x + (y - a->y) * (b->x - a->x) / (b->y - a->y);
         }
      if (nx < 2) continue;
      if (nx == 2) {                    /* the usual case: no need to sort */
         if (xs[0] > xs[1]) {
            double t = xs[0];
            xs[0] = xs[1];
            xs[1] = t;
            }
         }
      else
         qsort(xs, nx, sizeof(double), dcmp);
      for (i = 0; i + 1 < nx; i += 2) {
         int xa = iceil(xs[i]);
         int xb = iceil(xs[i + 1]) - 1;
         if (xa <= xb)
            fn(arg, y, xa, xb);
         }
      }
   if (xs != xstack) free(xs);
}

struct direct_arg {
   struct ucanvas *c;
   struct ucgc *gc;
   struct clip *cl;
   };

static void direct_span(void *arg, int y, int xa, int xb)
{
   struct direct_arg *d = arg;
   hspan(d->c, d->gc, d->cl, y, xa, xb, 1);
}

struct mask_arg {
   struct mask *mk;
   int v;
   };

static void mask_span_fn(void *arg, int y, int xa, int xb)
{
   struct mask_arg *m = arg;
   mask_span(m->mk, y, xa, xb, m->v);
}

static void fill_dpoly(struct ucanvas *c, struct ucgc *gc, struct dpt *p,
                       int n)
{
   struct clip cl;
   struct direct_arg d;
   if (!getclip(c, gc, &cl)) return;
   d.c = c; d.gc = gc; d.cl = &cl;
   scan_polygon(p, n, cl.y0, cl.y1 - 1, direct_span, &d);
}

static void mask_dpoly(struct mask *mk, struct dpt *p, int n, int v)
{
   struct mask_arg m;
   if (mk->direct) {
      scan_polygon(p, n, mk->y0, mk->y0 + mk->h - 1, direct_span, mk->direct);
      return;
      }
   m.mk = mk; m.v = v;
   scan_polygon(p, n, mk->y0, mk->y0 + mk->h - 1, mask_span_fn, &m);
}

/*
 * ------------------------------------------------------------------
 * Lines
 * ------------------------------------------------------------------
 */

struct dash {
   int style;                           /* UC_LINE_* */
   double len;                          /* length of each dash and gap */
   double pos;                          /* distance into current period */
   };

static void dash_init(struct dash *ds, struct ucgc *gc)
{
   ds->style = gc->linestyle;
   ds->len = (gc->linewidth > 1) ? 3.0 * gc->linewidth : 4.0;
   ds->pos = 0.0;
}

/* value to paint for the current dash position: 1 on, 2 bg gap, 0 skip */
static int dash_val(struct dash *ds)
{
   if (ds->style == UC_LINE_SOLID) return 1;
   if (fmod(ds->pos, 2 * ds->len) < ds->len) return 1;
   return (ds->style == UC_LINE_STRIPED) ? 2 : 0;
}

/*
 * Thin (Bresenham) line from (x0,y0) to (x1,y1), painted directly.
 * Bresenham visits each pixel once, so no mask is needed.  If skipfirst
 * (or skiplast), the first (or last) pixel is not drawn: it belongs to
 * the neighbouring segment of a polyline.
 */
static void thin_line(struct ucanvas *c, struct ucgc *gc, struct clip *cl,
                      struct dash *ds, int x0, int y0, int x1, int y1,
                      int skipfirst, int skiplast)
{
   int dx, sx, dy, sy, err, e2, first = 1;
   double fx = (double)x1 - x0, fy = (double)y1 - y0;
   double steps = (fabs(fx) > fabs(fy)) ? fabs(fx) : fabs(fy);

   /*
    * A line much longer than the canvas is first cut down to the part
    * near the clip region, so that drawing to far-off coordinates does
    * not walk millions of invisible pixels.  The dash phase is carried
    * over.  Ordinary lines are drawn exactly as Bresenham has them.
    */
   if (steps > 4.0 * (c->width + c->height) + 1024) {
      double t0 = 0.0, t1 = 1.0;
      double p[4], q[4];
      int i;
      p[0] = -fx; q[0] = x0 - (cl->x0 - 2);
      p[1] =  fx; q[1] = (cl->x1 + 1) - x0;
      p[2] = -fy; q[2] = y0 - (cl->y0 - 2);
      p[3] =  fy; q[3] = (cl->y1 + 1) - y0;
      for (i = 0; i < 4; i++) {
         if (p[i] == 0.0) {
            if (q[i] < 0) t1 = -1.0;            /* parallel and outside */
            }
         else {
            double r = q[i] / p[i];
            if (p[i] < 0) { if (r > t0) t0 = r; }
            else          { if (r < t1) t1 = r; }
            }
         }
      if (t0 > t1) {                            /* nothing visible */
         ds->pos += steps + 1;
         return;
         }
      ds->pos += floor(t0 * steps);
      if (t0 > 0.0) skipfirst = 0;
      if (t1 < 1.0) skiplast = 0;
      x1 = iround(x0 + t1 * fx); y1 = iround(y0 + t1 * fy);
      x0 = iround(x0 + t0 * fx); y0 = iround(y0 + t0 * fy);
      }
   dx = abs(x1 - x0); sx = (x0 < x1) ? 1 : -1;
   dy = -abs(y1 - y0); sy = (y0 < y1) ? 1 : -1;
   err = dx + dy;

   for (;;) {
      int last = (x0 == x1 && y0 == y1);
      if (!(first && skipfirst) && !(last && skiplast && !first)) {
         int v = dash_val(ds);
         if (v) hspan(c, gc, cl, y0, x0, x0, v);
         ds->pos += 1.0;
         }
      first = 0;
      if (last) break;
      e2 = 2 * err;
      if (e2 >= dy) { err += dy; x0 += sx; }
      if (e2 <= dx) { err += dx; y0 += sy; }
      }
}

/*
 * A wide line segment as a filled quadrilateral.  ext0 and ext1 extend
 * the segment beyond its end points (half the width for projecting
 * caps, zero for butt ends).
 */
static void wide_seg(struct mask *mk, double x0, double y0, double x1,
                     double y1, double hw, double ext0, double ext1, int v)
{
   struct dpt q[4];
   double dx = x1 - x0, dy = y1 - y0, len = sqrt(dx * dx + dy * dy);
   double ux, uy, nx, ny;

   if (len < 1e-9) {                    /* degenerate: a square dot */
      double e = (ext0 > ext1) ? ext0 : ext1;
      if (e < hw) e = hw;
      q[0].x = x0 - e; q[0].y = y0 - hw;
      q[1].x = x0 + e; q[1].y = y0 - hw;
      q[2].x = x0 + e; q[2].y = y0 + hw;
      q[3].x = x0 - e; q[3].y = y0 + hw;
      mask_dpoly(mk, q, 4, v);
      return;
      }
   ux = dx / len; uy = dy / len;
   nx = -uy * hw; ny = ux * hw;
   x0 -= ux * ext0; y0 -= uy * ext0;
   x1 += ux * ext1; y1 += uy * ext1;
   q[0].x = x0 + nx; q[0].y = y0 + ny;
   q[1].x = x1 + nx; q[1].y = y1 + ny;
   q[2].x = x1 - nx; q[2].y = y1 - ny;
   q[3].x = x0 - nx; q[3].y = y0 - ny;
   mask_dpoly(mk, q, 4, v);
}

/*
 * Fill the outside of the join at point b between segments a->b and b->c
 * with a miter, or a bevel if the miter would be too long.
 */
static void wide_join(struct mask *mk, struct dpt a, struct dpt b,
                      struct dpt c, double hw)
{
   double d1x = b.x - a.x, d1y = b.y - a.y, d2x = c.x - b.x, d2y = c.y - b.y;
   double l1 = sqrt(d1x * d1x + d1y * d1y), l2 = sqrt(d2x * d2x + d2y * d2y);
   double n1x, n1y, n2x, n2y, cross, mx, my, ml, cosang;
   struct dpt q[4];

   if (l1 < 1e-9 || l2 < 1e-9) return;
   d1x /= l1; d1y /= l1; d2x /= l2; d2y /= l2;
   cross = d1x * d2y - d1y * d2x;
   if (fabs(cross) < 1e-9) return;      /* straight on (or reversal) */
   /* normals pointing to the outside of the turn */
   if (cross > 0) {
      n1x = d1y; n1y = -d1x; n2x = d2y; n2y = -d2x;
      }
   else {
      n1x = -d1y; n1y = d1x; n2x = -d2y; n2y = d2x;
      }
   q[0] = b;
   q[1].x = b.x + n1x * hw; q[1].y = b.y + n1y * hw;
   q[3].x = b.x + n2x * hw; q[3].y = b.y + n2y * hw;
   mx = n1x + n2x; my = n1y + n2y;
   ml = sqrt(mx * mx + my * my);
   cosang = d1x * d2x + d1y * d2y;
   /* X11 miter limit: about 11 degrees; past that, bevel. */
   if (ml > 1e-9 && cosang > -0.98) {
      double half = sqrt((1.0 + cosang) / 2.0);   /* cos of half angle */
      double len = hw / (half > 1e-6 ? half : 1e-6);
      q[2].x = b.x + mx / ml * len; q[2].y = b.y + my / ml * len;
      mask_dpoly(mk, q, 4, 1);
      }
   else {
      q[2] = q[3];
      mask_dpoly(mk, q, 3, 1);
      }
}

/*
 * Draw a polyline of n points (doubles) with the gc's width and style.
 * closed means the first and last points are joined (e.g. polygons).
 */
static void polyline(struct ucanvas *c, struct ucgc *gc, struct dpt *p,
                     int n, int closed)
{
   struct clip cl;
   struct mask mk;
   struct direct_arg dir;
   struct dash ds;
   double bx0, by0, bx1, by1, hw, margin;
   int i;

   if (n < 1 || !getclip(c, gc, &cl)) return;
   dash_init(&ds, gc);

   /*
    * Only a width of 0 asks for thin lines.  X11 draws a width of 1,
    * the default, as it draws wider lines, which puts more pixels on a
    * sloping line than Bresenham's algorithm does.
    */
   if (gc->linewidth < 1) {
      int px = iround(p[0].x), py = iround(p[0].y);
      if (n == 1)
         thin_line(c, gc, &cl, &ds, px, py, px, py, 0, 0);
      for (i = 1; i < n; i++) {
         int qx = iround(p[i].x), qy = iround(p[i].y);
         /* a closed figure's last point is its first: draw it once */
         thin_line(c, gc, &cl, &ds, px, py, qx, qy, i > 1,
                   closed && i == n - 1);
         px = qx; py = qy;
         }
      return;
      }

   hw = gc->linewidth / 2.0;
   margin = hw * 12 + 2;                /* room for caps and miters */
   bx0 = bx1 = p[0].x; by0 = by1 = p[0].y;
   for (i = 1; i < n; i++) {
      if (p[i].x < bx0) bx0 = p[i].x;
      if (p[i].x > bx1) bx1 = p[i].x;
      if (p[i].y < by0) by0 = p[i].y;
      if (p[i].y > by1) by1 = p[i].y;
      }
   if (gc->linestyle != UC_LINE_STRIPED &&
       (n <= 2 || gc->op == UC_OP_COPY)) {
      /*
       * One segment paints no pixel twice, and when copying it does no
       * harm to: paint at once, without a mask.  (The gaps of a striped
       * line need the mask to stay under the dashes.)
       */
      dir.c = c; dir.gc = gc; dir.cl = &cl;
      mk.x0 = cl.x0; mk.y0 = cl.y0;
      mk.w = cl.x1 - cl.x0; mk.h = cl.y1 - cl.y0;
      mk.m = NULL;
      mk.direct = &dir;
      }
   else if (!mask_init(&mk, &cl, bx0 - margin, by0 - margin,
                       bx1 + margin, by1 + margin))
      return;

   if (gc->linestyle != UC_LINE_SOLID) {
      /*
       * Dashed wide lines: each dash is its own segment with
       * projecting caps.
       */
      for (i = 1; i < n || (n == 1 && i == 1); i++) {
         struct dpt a = p[i - 1], b = p[(n == 1) ? 0 : i];
         double dx = b.x - a.x, dy = b.y - a.y;
         double len = sqrt(dx * dx + dy * dy), t = 0.0, tend;
         if (len < 1e-9) {
            wide_seg(&mk, a.x, a.y, a.x, a.y, hw, hw, hw, dash_val(&ds));
            continue;
            }
         /*
          * Only walk the dashes of the part of the segment that can
          * touch the mask; skip the rest, keeping the dash phase.
          */
         tend = len;
         {
            double pad = hw + 2 * ds.len + 2, t0 = 0.0, t1 = 1.0;
            double pp[4], qq[4];
            int k;
            pp[0] = -dx; qq[0] = a.x - (mk.x0 - pad);
            pp[1] =  dx; qq[1] = (mk.x0 + mk.w + pad) - a.x;
            pp[2] = -dy; qq[2] = a.y - (mk.y0 - pad);
            pp[3] =  dy; qq[3] = (mk.y0 + mk.h + pad) - a.y;
            for (k = 0; k < 4; k++) {
               if (pp[k] == 0.0) {
                  if (qq[k] < 0) t1 = -1.0;
                  }
               else {
                  double r = qq[k] / pp[k];
                  if (pp[k] < 0) { if (r > t0) t0 = r; }
                  else           { if (r < t1) t1 = r; }
                  }
               }
            if (t0 > t1) {                      /* entirely off the mask */
               ds.pos += len;
               continue;
               }
            t = t0 * len;
            ds.pos += t;
            tend = t1 * len;
         }
         while (t < tend) {
            double period = fmod(ds.pos, 2 * ds.len);
            double left = (period < ds.len) ? ds.len - period
                                            : 2 * ds.len - period;
            double t2 = t + left;
            double e0 = hw, e1 = hw;
            int v = dash_val(&ds);
            if (t2 > tend) t2 = tend;
            if (ds.style == UC_LINE_STRIPED) {
               /*
                * The dashes and gaps of a striped line meet squarely,
                * as under X11; only the ends of the line project.
                */
               if (i > 1 || t > 0.0 || closed) e0 = 0.0;
               if (i < n - 1 || t2 < len || closed) e1 = 0.0;
               }
            if (v)
               wide_seg(&mk, a.x + dx * t / len, a.y + dy * t / len,
                        a.x + dx * t2 / len, a.y + dy * t2 / len,
                        hw, e0, e1, v);
            ds.pos += t2 - t;
            t = t2;
            }
         }
      }
   else if (n == 1) {
      wide_seg(&mk, p[0].x, p[0].y, p[0].x, p[0].y, hw, hw, hw, 1);
      }
   else {
      for (i = 1; i < n; i++) {
         double e0 = (i == 1 && !closed) ? hw : 0.0;
         double e1 = (i == n - 1 && !closed) ? hw : 0.0;
         wide_seg(&mk, p[i-1].x, p[i-1].y, p[i].x, p[i].y, hw, e0, e1, 1);
         if (i < n - 1)
            wide_join(&mk, p[i-1], p[i], p[i+1], hw);
         }
      if (closed && n > 2) {
         /* the first and last points coincide; join across them */
         wide_join(&mk, p[n-2], p[0], p[1], hw);
         }
      }
   if (mk.direct == NULL)
      mask_apply(c, gc, &cl, &mk);
}

static void draw_points_l(struct ucanvas *c, struct ucgc *gc,
                          struct ucpoint *p, int n)
{
   struct clip cl;
   int i;
   if (!getclip(c, gc, &cl)) return;
   for (i = 0; i < n; i++)
      hspan(c, gc, &cl, p[i].y, p[i].x, p[i].x, 1);
}

static void draw_lines_l(struct ucanvas *c, struct ucgc *gc, struct ucpoint *p,
                         int n)
{
   struct dpt dstack[64], *d;
   int i, closed;
   if (n < 1) return;
   d = (n <= 64) ? dstack : malloc(n * sizeof(struct dpt));
   if (d == NULL) return;
   for (i = 0; i < n; i++) {
      d[i].x = p[i].x;
      d[i].y = p[i].y;
      }
   closed = (n > 2 && p[0].x == p[n-1].x && p[0].y == p[n-1].y);
   polyline(c, gc, d, n, closed);
   if (d != dstack) free(d);
}

static void draw_segments_l(struct ucanvas *c, struct ucgc *gc,
                            struct ucpoint *p, int nsegs)
{
   int i;
   for (i = 0; i < nsegs; i++)
      uc_draw_lines(c, gc, p + 2 * i, 2);
}

/*
 * ------------------------------------------------------------------
 * Rectangles and polygons
 * ------------------------------------------------------------------
 */

static void fill_rect_l(struct ucanvas *c, struct ucgc *gc, int x, int y,
                        int w, int h)
{
   struct clip cl;
   long long x0, x1, y0, y1, j;
   if (w <= 0 || h <= 0 || !getclip(c, gc, &cl)) return;
   /* clip in long long: x + w may not fit in an int (or a Win64 long) */
   x0 = x; x1 = (long long)x + w; y0 = y; y1 = (long long)y + h;
   if (x0 < cl.x0) x0 = cl.x0;
   if (x1 > cl.x1) x1 = cl.x1;
   if (y0 < cl.y0) y0 = cl.y0;
   if (y1 > cl.y1) y1 = cl.y1;
   for (j = y0; j < y1; j++)
      hspan(c, gc, &cl, (int)j, (int)x0, (int)x1 - 1, 1);
}

static void draw_rect_l(struct ucanvas *c, struct ucgc *gc, int x, int y,
                        int w, int h)
{
   struct ucpoint p[5];
   if (w < 0 || h < 0) return;
   if (gc->linewidth <= 1 && gc->linestyle == UC_LINE_SOLID) {
      /* outline covers (w+1) x (h+1) pixels; each pixel painted once */
      uc_fill_rect(c, gc, x, y, w + 1, 1);
      if (h > 0) {
         uc_fill_rect(c, gc, x, y + h, w + 1, 1);
         if (h > 1) {
            uc_fill_rect(c, gc, x, y + 1, 1, h - 1);
            if (w > 0)
               uc_fill_rect(c, gc, x + w, y + 1, 1, h - 1);
            }
         }
      return;
      }
   p[0].x = x;     p[0].y = y;
   p[1].x = x + w; p[1].y = y;
   p[2].x = x + w; p[2].y = y + h;
   p[3].x = x;     p[3].y = y + h;
   p[4] = p[0];
   uc_draw_lines(c, gc, p, 5);
}

static void fill_polygon_l(struct ucanvas *c, struct ucgc *gc,
                           struct ucpoint *p, int n)
{
   struct dpt dstack[64], *d;
   int i;
   if (n < 3) return;
   d = (n <= 64) ? dstack : malloc(n * sizeof(struct dpt));
   if (d == NULL) return;
   for (i = 0; i < n; i++) {
      d[i].x = p[i].x;
      d[i].y = p[i].y;
      }
   fill_dpoly(c, gc, d, n);
   if (d != dstack) free(d);
}

/*
 * ------------------------------------------------------------------
 * Arcs.  The arc lies in the box [x, x+w] x [y, y+h].  Angles are in
 * radians; 0 is three o'clock and positive angles run clockwise on the
 * screen (Unicon's convention).  angle2 is the extent.
 * ------------------------------------------------------------------
 */

static int arc_points(int x, int y, int w, int h, double a1, double a2,
                      struct dpt **pts, int extra)
{
   double cx = x + w / 2.0, cy = y + h / 2.0, rx = w / 2.0, ry = h / 2.0;
   double perim = M_PI * (rx + ry) * fabs(a2) / (2 * M_PI);
   int n = (int)(perim / 1.5) + 8, i;
   struct dpt *p;

   if (n > 20000) n = 20000;
   p = malloc((n + 1 + extra) * sizeof(struct dpt));
   if (p == NULL) return 0;
   for (i = 0; i <= n; i++) {
      double t = a1 + a2 * i / n;
      p[i].x = cx + rx * cos(t);
      p[i].y = cy + ry * sin(t);
      }
   *pts = p;
   return n + 1;
}

static void draw_arc_l(struct ucanvas *c, struct ucgc *gc, int x, int y, int w,
                       int h, double angle1, double angle2)
{
   struct dpt *p;
   int n, full;
   if (w < 0 || h < 0) return;
   full = fabs(angle2) >= 2 * M_PI - 1e-9;
   if (full) { angle1 = 0.0; angle2 = 2 * M_PI; }
   n = arc_points(x, y, w, h, angle1, angle2, &p, 0);
   if (n == 0) return;
   if (full) {                          /* make the end meet the start */
      p[n-1] = p[0];
      }
   polyline(c, gc, p, n, full);
   free(p);
}

static void fill_arc_l(struct ucanvas *c, struct ucgc *gc, int x, int y, int w,
                       int h, double angle1, double angle2)
{
   struct dpt *p;
   int n;
   if (w <= 0 || h <= 0) return;
   if (fabs(angle2) >= 2 * M_PI - 1e-9) {
      n = arc_points(x, y, w, h, 0.0, 2 * M_PI, &p, 0);
      if (n == 0) return;
      fill_dpoly(c, gc, p, n - 1);
      }
   else {
      n = arc_points(x, y, w, h, angle1, angle2, &p, 1);
      if (n == 0) return;
      p[n].x = x + w / 2.0;             /* pie slice: close at the centre */
      p[n].y = y + h / 2.0;
      fill_dpoly(c, gc, p, n + 1);
      }
   free(p);
}

/*
 * ------------------------------------------------------------------
 * Pixel access and copies
 * ------------------------------------------------------------------
 */

static unsigned int get_pixel_l(struct ucanvas *c, int x, int y)
{
   if (x < 0 || y < 0 || x >= c->width || y >= c->height)
      return 0;
   return c->px[(long)y * c->scale * c->pw + (long)x * c->scale];
}

static void put_pixel_l(struct ucanvas *c, struct ucgc *gc, int x, int y,
                        unsigned int rgb)
{
   struct clip cl;
   unsigned int *p;
   int i, j, s = c->scale;
   if (!getclip(c, gc, &cl)) return;
   if (x < cl.x0 || y < cl.y0 || x >= cl.x1 || y >= cl.y1) return;
   for (j = 0; j < s; j++) {
      p = c->px + (long)(y * s + j) * c->pw + (long)x * s;
      for (i = 0; i < s; i++, p++)
         *p = gc ? rop(gc->op, rgb, *p) : (rgb & RGBMASK);
      }
   mark(c, x, y, x, y);
}

/*
 * A row of n pixels starting at (x,y), each drawn as put_pixel_l draws
 * it.  One call for a run of pixels clips and locks once.
 */
static void put_pixels_l(struct ucanvas *c, struct ucgc *gc, int x, int y,
                         const unsigned int *rgb, int n)
{
   struct clip cl;
   unsigned int *p;
   long long a, b;
   int i, j, k, i0 = 0, i1 = n, s = c->scale, op = gc ? gc->op : UC_OP_COPY;

   if (n <= 0 || !getclip(c, gc, &cl)) return;
   if (y < cl.y0 || y >= cl.y1) return;
   /* the part of the run inside the clip; x + n may not fit in an int */
   a = (long long)cl.x0 - x;
   b = (long long)cl.x1 - x;
   if (a > 0) i0 = (a < n) ? (int)a : n;
   if (b < n) i1 = (b > 0) ? (int)b : 0;
   if (i0 >= i1) return;
   for (j = 0; j < s; j++) {
      p = c->px + (long)(y * s + j) * c->pw + (long)(x + i0) * s;
      for (i = i0; i < i1; i++)
         for (k = 0; k < s; k++, p++)
            *p = (op == UC_OP_COPY) ? (rgb[i] & RGBMASK) : rop(op, rgb[i], *p);
      }
   mark(c, x + i0, y, x + i1 - 1, y);
}

/*
 * Store a w x h block of pixels (0x00RRGGBB, stride pixels per row) at
 * (x,y) as they are: no drawing op, no clip rectangle.  With bottomup,
 * the first row in rgb is the bottom one, as OpenGL reads them.
 */
static void put_rgb_l(struct ucanvas *c, int x, int y, int w, int h,
                      const unsigned int *rgb, int stride, int bottomup)
{
   int i, j, k, l, s = c->scale;
   int x0 = x < 0 ? 0 : x, y0 = y < 0 ? 0 : y;
   /* x + w may not fit in an int */
   int x1 = ((long long)x + w > c->width) ? c->width : x + w;
   int y1 = ((long long)y + h > c->height) ? c->height : y + h;

   if (x0 >= x1 || y0 >= y1) return;
   for (j = y0; j < y1; j++) {
      const unsigned int *row =
         rgb + (long)(bottomup ? h - 1 - (j - y) : j - y) * stride;
      for (k = 0; k < s; k++) {
         unsigned int *p = c->px + (long)(j * s + k) * c->pw;
         for (i = x0; i < x1; i++) {
            unsigned int v = row[i - x] & RGBMASK;
            for (l = 0; l < s; l++)
               p[i * s + l] = v;
            }
         }
      }
   mark(c, x0, y0, x1 - 1, y1 - 1);
}

/*
 * The same with the pixels at the canvas's device resolution: x, y, w
 * and h are device pixels.
 */
static void put_device_rgb_l(struct ucanvas *c, int x, int y, int w, int h,
                             const unsigned int *rgb, int stride, int bottomup)
{
   int i, j, s = c->scale;
   int x0 = x < 0 ? 0 : x, y0 = y < 0 ? 0 : y;
   /* x + w may not fit in an int */
   int x1 = ((long long)x + w > c->pw) ? c->pw : x + w;
   int y1 = ((long long)y + h > c->ph) ? c->ph : y + h;

   if (x0 >= x1 || y0 >= y1) return;
   for (j = y0; j < y1; j++) {
      const unsigned int *row =
         rgb + (long)(bottomup ? h - 1 - (j - y) : j - y) * stride;
      unsigned int *p = c->px + (long)j * c->pw;
      for (i = x0; i < x1; i++)
         p[i] = row[i - x] & RGBMASK;
      }
   mark(c, x0 / s, y0 / s, (x1 - 1) / s, (y1 - 1) / s);
}

/*
 * Copy a w x h block from src at (sx,sy) to dst at (dx,dy).  The
 * destination is clipped (canvas and gc clip), as is the source.
 * Pixels are copied verbatim (device pixels, when the scales agree).
 */
static void copy_area_l(struct ucanvas *src, int sx, int sy, int w, int h,
                        struct ucanvas *dst, struct ucgc *gc, int dx, int dy)
{
   struct clip cl;
   unsigned int *tmp;
   int i, j, x0, x1, y0, y1, s, ss, ds, tw, th;
   long long lx0, lx1, ly0, ly1;

   if (w <= 0 || h <= 0 || !getclip(dst, gc, &cl)) return;
   /* clip in long long: dx + w or dx - sx may not fit in an int */
   lx0 = dx; ly0 = dy; lx1 = (long long)dx + w; ly1 = (long long)dy + h;
   if (lx0 < cl.x0) lx0 = cl.x0;
   if (ly0 < cl.y0) ly0 = cl.y0;
   if (lx1 > cl.x1) lx1 = cl.x1;
   if (ly1 > cl.y1) ly1 = cl.y1;
   /* also stay inside the source */
   if (lx0 < (long long)dx - sx) lx0 = (long long)dx - sx;
   if (ly0 < (long long)dy - sy) ly0 = (long long)dy - sy;
   if (lx1 > (long long)dx - sx + src->width)
      lx1 = (long long)dx - sx + src->width;
   if (ly1 > (long long)dy - sy + src->height)
      ly1 = (long long)dy - sy + src->height;
   if (lx0 >= lx1 || ly0 >= ly1) return;
   /* now inside both canvases, so each fits in an int */
   x0 = (int)lx0; x1 = (int)lx1; y0 = (int)ly0; y1 = (int)ly1;
   sx = (int)(x0 - (long long)dx + sx); sy = (int)(y0 - (long long)dy + sy);
   dx = x0; dy = y0;

   ss = src->scale; ds = dst->scale;
   s = ds;                              /* work in destination pixels */
   tw = (x1 - x0) * s; th = (y1 - y0) * s;

   if (ss == ds) {
      /*
       * The same resolution: move each row straight across.  Within
       * one canvas the areas may overlap, so the rows go in the order
       * that reads each source row before it is written over, and
       * memmove() looks after a row copied onto itself.
       */
      int up = (src == dst && y0 > sy);
      for (i = 0; i < th; i++) {
         j = up ? th - 1 - i : i;
         memmove(dst->px + ((long)y0 * s + j) * dst->pw + (long)x0 * s,
                 src->px + ((long)sy * s + j) * src->pw + (long)sx * s,
                 tw * sizeof(unsigned int));
         }
      mark(dst, x0, y0, x1 - 1, y1 - 1);
      return;
      }

   /* scaling: go through a temporary buffer */
   tmp = malloc((long)tw * th * sizeof(unsigned int));
   if (tmp == NULL) return;
   for (j = 0; j < th; j++) {
      long sy2 = (long)(y0 - dy + sy) * ss + (long)j * ss / ds;
      unsigned int *srow = src->px + sy2 * src->pw;
      for (i = 0; i < tw; i++)
         tmp[(long)j * tw + i] =
            srow[(long)(x0 - dx + sx) * ss + (long)i * ss / ds];
      }
   for (j = 0; j < th; j++)
      memcpy(dst->px + ((long)y0 * s + j) * dst->pw + (long)x0 * s,
             tmp + (long)j * tw, tw * sizeof(unsigned int));
   free(tmp);
   mark(dst, x0, y0, x1 - 1, y1 - 1);
}

#else                                   /* SDLGraphics */
/* only the files of fonts are looked for here, from any thread */
#ifdef Concurrent
#include <pthread.h>
static pthread_mutex_t filelock = PTHREAD_MUTEX_INITIALIZER;
#define UCLOCK()   pthread_mutex_lock(&filelock)
#define UCUNLOCK() pthread_mutex_unlock(&filelock)
#else                                   /* Concurrent */
#define UCLOCK()
#define UCUNLOCK()
#endif                                  /* Concurrent */
#endif                                  /* SDLGraphics */

/*
 * ------------------------------------------------------------------
 * Fonts
 * ------------------------------------------------------------------
 */

#ifdef SDLGraphics
/*
 * Glyphs are rendered at the font's device resolution (scale device
 * pixels per logical pixel); w, h, left and top are device pixels.  The
 * advance is in logical pixels, rounded per glyph, so a string is as
 * wide drawn in pieces as drawn whole.
 */
struct ucglyph {
   int loaded;
   int w, h, left, top, advance;
   unsigned char *bits;                 /* 8-bit coverage, w x h */
   };

struct ucfont {
   struct ucfont *next;
   int refcount;
   char *path;
   int fidx, size, synth;               /* synth: 1 bold, 2 italic */
   int cell;                            /* ascent+descent trimmed to size */
   int mono;                            /* fixed-width face */
   int scale;                           /* device pixels per logical */
   int load;                            /* FreeType load flags for glyphs */
   double px;                           /* pixel size the face is set to */
   const struct corefont *core;         /* laid out as this core X font */
   FT_Face face;
#ifdef _WIN32
   struct uwinfont *win;                /* a font of MS Windows; no face */
#endif                                  /* _WIN32 */
   int ascent, descent, maxwidth;       /* logical pixels */
   int overhang;                        /* a text is this much wider */
   int lift;                            /* glyphs drawn this much higher */
   struct ucglyph glyphs[256];
   struct ucmore *more;                 /* characters beyond Latin-1 */
   };

#define UCMORE 8                        /* fonts that one falls back on */

/*
 * The glyphs a font draws UTF-8 text with besides those of glyphs[], and
 * the fonts that have the characters it lacks.
 */
struct ucmore {
   struct uchcache cache;
   struct ucglyph glyphs[UCHCACHE];     /* of the characters in cache */
   int nfonts;
   struct ucfont *fonts[UCMORE];
   };

static struct ucfont *fonts;
#endif                                  /* SDLGraphics */

static FT_Library ftlib;
static int ftlib_ready;
static char font_err[1100];

char *uc_font_error(void)
{
   return font_err;
}

static int ft_init(void)
{
   if (!ftlib_ready) {
      if (FT_Init_FreeType(&ftlib) != 0) {
         snprintf(font_err, sizeof(font_err), "cannot initialize FreeType");
         return 0;
         }
      ftlib_ready = 1;
      }
   return 1;
}

static int file_exists(char *path)
{
   struct stat st;
   return stat(path, &st) == 0 && S_ISREG(st.st_mode);
}

static int strieq(const char *a, const char *b)
{
   while (*a && *b) {
      if (tolower((unsigned char)*a) != tolower((unsigned char)*b))
         return 0;
      a++; b++;
      }
   return *a == *b;
}

static int strihas(const char *s, const char *sub)
{
   size_t n = strlen(sub);
   for (; *s; s++) {
      size_t i;
      for (i = 0; i < n && s[i]; i++)
         if (tolower((unsigned char)s[i]) != tolower((unsigned char)sub[i]))
            break;
      if (i == n) return 1;
      }
   return 0;
}

/*
 * How well does face (of a file) match the requested style?  Higher is
 * better; -1 means the file cannot be read.
 */
static int face_score(char *path, int fidx, int flags, long *nfaces)
{
   FT_Face face;
   int score = 0, bold, italic;
   const char *st;

   if (FT_New_Face(ftlib, path, fidx, &face) != 0)
      return -1;
   if (nfaces) *nfaces = face->num_faces;
   if (!FT_IS_SCALABLE(face) && face->num_fixed_sizes == 0) {
      FT_Done_Face(face);
      return -1;
      }
   bold = (face->style_flags & FT_STYLE_FLAG_BOLD) != 0;
   italic = (face->style_flags & FT_STYLE_FLAG_ITALIC) != 0;
   st = face->style_name ? face->style_name : "";
   if (!bold && (strihas(st, "bold") || strihas(st, "black") ||
                 strihas(st, "heavy")))
      bold = 1;
   if (!italic && (strihas(st, "italic") || strihas(st, "oblique")))
      italic = 1;
   if (bold == ((flags & UC_FONT_BOLD) != 0)) score += 10;
   if (italic == ((flags & UC_FONT_ITALIC) != 0)) score += 10;
   /* prefer plain widths and weights over exotic variants, unless asked */
   if (!(flags & (UC_FONT_LIGHT | UC_FONT_MEDIUM | UC_FONT_DEMI |
                  UC_FONT_CONDENSED | UC_FONT_EXPANDED)) &&
       (strihas(st, "light") || strihas(st, "thin") ||
       strihas(st, "condensed") || strihas(st, "narrow") ||
       strihas(st, "medium") || strihas(st, "semi") || strihas(st, "demi") ||
       strihas(st, "ultra") || strihas(st, "extra") || strihas(st, "black")))
      score -= 4;
   if (FT_IS_SCALABLE(face)) score += 1;
   FT_Done_Face(face);
   return score;
}

/*
 * Choose the best face in a font file (collections hold several).
 * Returns the score, and sets *fidx; -1 if unusable.
 */
static int best_face(char *path, int flags, int *fidx)
{
   long nfaces = 1, i;
   int best = -1, s;
   *fidx = 0;
   for (i = 0; i < nfaces && i < 64; i++) {
      s = face_score(path, (int)i, flags, &nfaces);
      if (s > best) { best = s; *fidx = (int)i; }
      }
   return best;
}

/*
 * Directories searched when fontconfig is not available or finds nothing.
 */
static char *font_dirs[] = {
#ifdef _WIN32
   "$WINDIR/Fonts",
   "$LOCALAPPDATA/Microsoft/Windows/Fonts",
#endif                                  /* _WIN32 */
#ifdef __APPLE__
   "/System/Library/Fonts",
   "/System/Library/Fonts/Supplemental",
   "/Library/Fonts",
   "~/Library/Fonts",
#endif                                  /* __APPLE__ */
#ifdef __HAIKU__
   "/boot/system/data/fonts/ttfonts",
   "/boot/system/data/fonts/otfonts",
   "/system/data/fonts/ttfonts",
   "/system/data/fonts/otfonts",
   "/boot/system/data/fonts",
   "/boot/system/non-packaged/data/fonts",
   "/boot/home/config/non-packaged/data/fonts",
   "/boot/home/config/data/fonts",
#endif                                  /* __HAIKU__ */
   "/usr/share/fonts/truetype/dejavu",
   "/usr/share/fonts/dejavu",
   "/usr/share/fonts/TTF",
   "/usr/share/fonts/truetype/liberation",
   "/usr/share/fonts/liberation",
   "/usr/share/fonts/truetype/freefont",
   "/usr/local/share/fonts",
   "/usr/local/share/fonts/dejavu",     /* FreeBSD and OpenBSD packages */
   "/usr/local/share/fonts/Liberation",
   "~/.fonts",
   "~/.local/share/fonts",
   "/usr/share/fonts",
   NULL
   };

/*
 * File name stems tried for Unicon's portable families.  Each stem is
 * tried with the common extensions and with " Bold", "-Bold", etc.
 */
static char *mono_files[] = {
   "Menlo", "SFNSMono", "Monaco", "DejaVuSansMono", "LiberationMono",
   "FreeMono", "NotoSansMono", "NotoMono",
   "Courier New", "Andale Mono", "consola", "lucon", "cour",
   NULL };
static char *typewriter_files[] = {
   "Courier", "Courier New", "LiberationMono", "FreeMono",
   "NotoSansMono", "NotoMono", "DejaVuSansMono", "Menlo", "cour", NULL };
/*
 * The X11 backend asks for Helvetica/Arial and Times, so faces with their
 * metrics (Liberation) come before others.
 */
static char *sans_files[] = {
   "Helvetica", "HelveticaNeue", "Arial", "arial", "LiberationSans",
   "Arimo", "Geneva", "DejaVuSans", "NotoSans", "FreeSans", "segoeui",
   NULL };
static char *serif_files[] = {
   "Times", "Times New Roman", "times", "LiberationSerif", "Tinos",
   "NewYork", "Georgia", "DejaVuSerif", "NotoSerif", "FreeSerif", NULL };
static char *arial_files[] = {
   "Arial", "arial", "LiberationSans", "Arimo", NULL };

/* expand ~ (the home directory) or $NAME (an environment variable) */
static void expand_home(char *dir, char *buf, int len)
{
   if (dir[0] == '~') {
      char *home = getenv("HOME");
#ifdef _WIN32
      if (home == NULL) home = getenv("USERPROFILE");
#endif                                  /* _WIN32 */
      snprintf(buf, len, "%s%s", home ? home : "", dir + 1);
      }
   else if (dir[0] == '$') {
      char name[64], *val;
      int n = 0;
      for (dir++; *dir && *dir != '/' && n < (int)sizeof(name) - 1; dir++)
         name[n++] = *dir;
      name[n] = '\0';
      val = getenv(name);
      if (val == NULL) {
         buf[0] = '\0';                 /* no such directory */
         return;
         }
      snprintf(buf, len, "%s%s", val, dir);
      }
   else
      snprintf(buf, len, "%s", dir);
}

/*
 * Look for a file named after stem in the font directories and return
 * the best-matching face in *path / *fidx.  Returns the score or -1.
 */
static int find_file(char *stem, int flags, char *path, int len, int *fidx)
{
   static char *exts[] = { ".ttc", ".ttf", ".otf", ".dfont", NULL };
   static char *styles[] = { "", " Regular", "-Regular", " Bold", "-Bold",
                             " Italic", "-Italic", "-Oblique",
                             " Bold Italic", "-BoldItalic",
                             "-BoldOblique",
#ifdef _WIN32
                             /* Windows: arialbd, ariali, arialbi, consolaz */
                             "bd", "b", "i", "bi", "z",
#endif                                  /* _WIN32 */
                             NULL };
   char dir[512], cand[1024];
   int d, e, s, best = -1, idx, sc;

   for (d = 0; font_dirs[d]; d++) {
      expand_home(font_dirs[d], dir, sizeof(dir));
      if (dir[0] == '\0') continue;
      for (s = 0; styles[s]; s++) {
         /* only look at styled files that could help this request */
         if (strihas(styles[s], "bold") && !(flags & UC_FONT_BOLD))
            continue;
         if ((strihas(styles[s], "italic") || strihas(styles[s], "oblique"))
             && !(flags & UC_FONT_ITALIC))
            continue;
         for (e = 0; exts[e]; e++) {
            snprintf(cand, sizeof(cand), "%s/%s%s%s", dir, stem,
                     styles[s], exts[e]);
            if (!file_exists(cand)) continue;
            sc = best_face(cand, flags, &idx);
            if (sc > best) {
               best = sc;
               snprintf(path, len, "%s", cand);
               *fidx = idx;
               }
            }
         }
      if (best >= 20) break;            /* exact style match: done */
      }
   return best;
}

/*
 * Reduce a name to lower case letters and digits, for comparing family
 * names with file names ("DejaVu Sans" matches DejaVuSans-Bold.ttf).
 */
static void squash(const char *s, char *buf, int len)
{
   int n = 0;
   for (; *s && n < len - 1; s++)
      if (isalnum((unsigned char)*s))
         buf[n++] = tolower((unsigned char)*s);
   buf[n] = '\0';
}

/*
 * Last resort for a named family: look through the font directories
 * for files whose names start with the family name, ignoring case,
 * spaces and punctuation.
 */
static int scan_dirs(char *family, int flags, char *path, int len,
                     int *fidx)
{
   char dir[512], want[128], have[256], cand[1024];
   int d, best = -1, idx, sc;
   size_t wl;
   DIR *dp;
   struct dirent *de;

   squash(family, want, sizeof(want));
   wl = strlen(want);
   if (wl == 0) return -1;
   for (d = 0; font_dirs[d]; d++) {
      expand_home(font_dirs[d], dir, sizeof(dir));
      if (dir[0] == '\0' || (dp = opendir(dir)) == NULL) continue;
      while ((de = readdir(dp)) != NULL) {
         size_t nl = strlen(de->d_name);
         if (nl < 5) continue;
         if (!strieq(de->d_name + nl - 4, ".ttf") &&
             !strieq(de->d_name + nl - 4, ".ttc") &&
             !strieq(de->d_name + nl - 4, ".otf"))
            continue;
         squash(de->d_name, have, sizeof(have));
         if (strncmp(have, want, wl)) continue;
         snprintf(cand, sizeof(cand), "%s/%s", dir, de->d_name);
         sc = best_face(cand, flags, &idx);
         /* prefer the plain family over longer names (Arial Narrow) */
         if (strlen(have) - 3 == wl) sc += 2;
         if (sc > best) {
            best = sc;
            snprintf(path, len, "%s", cand);
            *fidx = idx;
            }
         }
      closedir(dp);
      if (best >= 20) break;
      }
   return best;
}

#ifdef HAVE_LIBFONTCONFIG
static int fc_ready;

static int fc_init(void)
{
   if (!fc_ready) {
      if (!FcInit()) return 0;
      fc_ready = 1;
      }
   return 1;
}

/*
 * The request the X11 backend's Xft path makes (convert_spec() in
 * xftsupp.c): weight, slant, spacing and width as asked for, a pixel
 * size, and antialiasing.  Nothing is added that was not asked for, so
 * fontconfig's defaults apply as they do there.
 */
static void fc_style(FcPattern *pat, int flags, int size)
{
   FcPatternAddDouble(pat, FC_PIXEL_SIZE, (double)size);

   if (flags & UC_FONT_MEDIUM)
      FcPatternAddInteger(pat, FC_WEIGHT, FC_WEIGHT_MEDIUM);
   else if (flags & UC_FONT_DEMI)
      FcPatternAddInteger(pat, FC_WEIGHT, FC_WEIGHT_DEMIBOLD);
   else if (flags & UC_FONT_BOLD)
      FcPatternAddInteger(pat, FC_WEIGHT, FC_WEIGHT_BOLD);
   else if (flags & UC_FONT_LIGHT)
      FcPatternAddInteger(pat, FC_WEIGHT, FC_WEIGHT_LIGHT);

   if (flags & UC_FONT_OBLIQUE)
      FcPatternAddInteger(pat, FC_SLANT, FC_SLANT_OBLIQUE);
   else if (flags & UC_FONT_ITALIC)
      FcPatternAddInteger(pat, FC_SLANT, FC_SLANT_ITALIC);
   else if (flags & UC_FONT_ROMAN)
      FcPatternAddInteger(pat, FC_SLANT, FC_SLANT_ROMAN);

   if (flags & UC_FONT_PROPORTIONAL)
      FcPatternAddInteger(pat, FC_SPACING, FC_PROPORTIONAL);
   /*
    * Not for "typewriter" (UC_FONT_TYPEWRITER): fontconfig's stock rules
    * answer a request for mono spacing by putting its default monospace
    * family first, ahead of the courier asked for.  See convert_spec()
    * in xftsupp.c.
    */
   if ((flags & UC_FONT_MONO) && !(flags & UC_FONT_TYPEWRITER))
      FcPatternAddInteger(pat, FC_SPACING, FC_MONO);

   if (flags & UC_FONT_CONDENSED)
      FcPatternAddInteger(pat, FC_WIDTH, FC_WIDTH_CONDENSED);
   else if (flags & UC_FONT_NORMALWIDTH)
      FcPatternAddInteger(pat, FC_WIDTH, FC_WIDTH_NORMAL);
   else if (flags & UC_FONT_EXPANDED)
      FcPatternAddInteger(pat, FC_WIDTH, FC_WIDTH_EXPANDED);

   FcPatternAddBool(pat, FC_ANTIALIAS, FcTrue);
}

/*
 * The FreeType load flags that the render settings fontconfig gives a
 * matched face ask for, applied as Xft applies them: no hinting when
 * hinting is off or the hint style is none, light hinting for slight
 * and medium, full for full, and the autohinter when autohint is on.
 * The canvas renders grayscale, so a subpixel rgba setting is not used.
 */
static int fc_load_flags(FcPattern *m)
{
   FcBool b;
   int style, load = FT_LOAD_DEFAULT;

   if (FcPatternGetInteger(m, FC_HINT_STYLE, 0, &style) != FcResultMatch)
      style = FC_HINT_FULL;
   if ((FcPatternGetBool(m, FC_HINTING, 0, &b) == FcResultMatch && !b) ||
       style == FC_HINT_NONE)
      load |= FT_LOAD_NO_HINTING;
   else if (style < FC_HINT_FULL)
      load |= FT_LOAD_TARGET_LIGHT;
   if (FcPatternGetBool(m, FC_AUTOHINT, 0, &b) == FcResultMatch && b)
      load |= FT_LOAD_FORCE_AUTOHINT;
   return load;
}

#define FC_MAXFAM 64

/*
 * The families fontconfig's configuration puts in a request for the
 * families given, in order; at most FC_MAXFAM, which must be freed.
 */
static int fc_families(char **families, int flags, int size, FcChar8 **out)
{
   FcPattern *pat;
   FcChar8 *fam;
   int i, n = 0;

   if ((pat = FcPatternCreate()) == NULL) return 0;
   for (i = 0; families[i]; i++)
      FcPatternAddString(pat, FC_FAMILY, (FcChar8 *)families[i]);
   fc_style(pat, flags, size);
   FcConfigSubstitute(NULL, pat, FcMatchPattern);
   for (i = 0; n < FC_MAXFAM &&
          FcPatternGetString(pat, FC_FAMILY, i, &fam) == FcResultMatch; i++)
      if ((out[n] = FcStrCopy(fam)) != NULL) n++;
   FcPatternDestroy(pat);
   return n;
}

/*
 * The family names that may stand for family: itself, and the ones the
 * configuration offers in its place, as Liberation Sans stands in for
 * Arial.  Those follow the family in a request for it, and come before
 * the fallback list that a request for a family fontconfig does not
 * know gets, found by asking for one that cannot exist.  Only the
 * family is asked for, as style rules can put other lists first.
 */
static int find_name(FcChar8 **list, int n, char *name)
{
   int i;
   for (i = 0; i < n; i++)
      if (strieq((char *)list[i], name)) return i;
   return -1;
}

static int fc_standins(char *family, int size, FcChar8 **ok)
{
   static char *unknown[] = { "Unicon no such family", NULL };
   FcChar8 *req[FC_MAXFAM], *base[FC_MAXFAM];
   char *one[2];
   int nr, nb, r0, b0, i, k, run, n = 0;

   one[0] = family;
   one[1] = NULL;
   nr = fc_families(one, 0, size, req);
   nb = fc_families(unknown, 0, size, base);
   if ((ok[n] = FcStrCopy((FcChar8 *)family)) != NULL) n++;
   r0 = find_name(req, nr, family);
   b0 = find_name(base, nb, unknown[0]);
   if (r0 >= 0 && b0 >= 0) {
      run = nb - b0 - 1 < 3 ? nb - b0 - 1 : 3;
      for (k = r0 + 1; k < nr && run > 0; k++) {
         for (i = 0; i < run && k + i < nr; i++)
            if (!strieq((char *)req[k + i], (char *)base[b0 + 1 + i])) break;
         if (i == run) break;           /* the fallback list starts here */
         }
      if (run <= 0) k = nr;
      for (i = r0 + 1; i < k && n < FC_MAXFAM; i++)
         ok[n++] = req[i], req[i] = NULL;
      }
   for (i = 0; i < nr; i++) if (req[i]) FcStrFree(req[i]);
   for (i = 0; i < nb; i++) FcStrFree(base[i]);
   return n;
}

/*
 * Ask fontconfig, as Xft does, for the first of the families that it
 * has in the style asked for.  fontconfig always finds something, so
 * for a family that is not one of Unicon's own (named) the face must
 * be that family or a stand-in for it: the best-fitting such face is
 * taken, and a family fontconfig does not know fails, as it does in
 * the core X11 and MS Windows backends.
 */
static int find_fontconfig(char **families, int flags, int size, int named,
                           char *path, int len, int *fidx, int *load)
{
   FcPattern *pat, *match = NULL, *rp;
   FcFontSet *fs = NULL;
   FcResult res;
   FcChar8 *file = NULL, *fam = NULL;
   FcChar8 *ok_fam[FC_MAXFAM];
   int i, j, f, n_ok = 0, idx = 0, ok = 0;

   if (!fc_init()) return -1;
   if (named)
      n_ok = fc_standins(families[0], size, ok_fam);
   pat = FcPatternCreate();
   if (pat != NULL) {
      for (i = 0; families[i]; i++)
         FcPatternAddString(pat, FC_FAMILY, (FcChar8 *)families[i]);
      fc_style(pat, flags, size);
      FcConfigSubstitute(NULL, pat, FcMatchPattern);
      FcDefaultSubstitute(pat);
      if (!named) {
         match = FcFontMatch(NULL, pat, &res);
         if (match &&
             FcPatternGetString(match, FC_FILE, 0, &file) == FcResultMatch) {
            FcPatternGetInteger(match, FC_INDEX, 0, &idx);
            *load = fc_load_flags(match);
            ok = 1;
            }
         }
      else if ((fs = FcFontSort(NULL, pat, FcTrue, NULL, &res)) != NULL) {
         for (f = 0; !ok && f < fs->nfont; f++) {
            for (i = 0; !ok && FcPatternGetString(fs->fonts[f], FC_FAMILY, i,
                                                  &fam) == FcResultMatch; i++)
               for (j = 0; j < n_ok; j++)
                  if (strieq((char *)fam, (char *)ok_fam[j])) {
                     ok = FcPatternGetString(fs->fonts[f], FC_FILE, 0,
                                             &file) == FcResultMatch;
                     idx = 0;
                     FcPatternGetInteger(fs->fonts[f], FC_INDEX, 0, &idx);
                     /* the render settings FcFontMatch would give it */
                     rp = FcFontRenderPrepare(NULL, pat, fs->fonts[f]);
                     if (rp) {
                        *load = fc_load_flags(rp);
                        FcPatternDestroy(rp);
                        }
                     break;
                     }
            }
         }
      if (!ok) {
         /*
          * Neither the family nor a stand-in for it is installed: take
          * fontconfig's best match for the request, its default face,
          * as Xft does.
          */
         match = FcFontMatch(NULL, pat, &res);
         if (match &&
             FcPatternGetString(match, FC_FILE, 0, &file) == FcResultMatch) {
            FcPatternGetInteger(match, FC_INDEX, 0, &idx);
            *load = fc_load_flags(match);
            ok = 1;
            }
         }
      if (ok) {
         snprintf(path, len, "%s", (char *)file);
         *fidx = idx;
         }
      if (match) FcPatternDestroy(match);
      if (fs) FcFontSetDestroy(fs);
      FcPatternDestroy(pat);
      }
   for (j = 0; j < n_ok; j++) FcStrFree(ok_fam[j]);
   return ok ? face_score(path, *fidx, flags, NULL) : -1;
}
#endif                                  /* HAVE_LIBFONTCONFIG */

/*
 * Unicon's portable families.  fc lists the fontconfig families the
 * X11 backend's Xft path asks for, in its order, so the two backends
 * choose the same face where fontconfig is available ("Unicon sans" and
 * the like let a user pick the face).  stems is the fallback without
 * fontconfig.
 */
static char *fc_fixed[] = { "Unicon fixed", "fixed", NULL };
static char *fc_mono[] = { "Unicon mono", "lucidatypewriter", NULL };
static char *fc_typewriter[] = { "Unicon typewriter", "courier", NULL };
static char *fc_sans[] = { "Unicon sans", "Arial", "Helvetica", "helvetica",
                           NULL };
static char *fc_serif[] = { "Unicon serif", "times", NULL };
static char *fc_arial[] = { "Arial", "arial", NULL };

static struct ufamily {
   char *name;
   char **fc;
   char **stems;
   int flags;
   } ufamilies[] = {
   { "fixed",      fc_fixed,      mono_files,       UC_FONT_MONO },
   { "mono",       fc_mono,       mono_files,       UC_FONT_MONO },
   { "typewriter", fc_typewriter, typewriter_files,
                                          UC_FONT_MONO | UC_FONT_TYPEWRITER },
   { "sans",       fc_sans,       sans_files,       UC_FONT_PROPORTIONAL },
   { "serif",      fc_serif,      serif_files,      UC_FONT_PROPORTIONAL },
   { "arial",      fc_arial,      arial_files,      UC_FONT_PROPORTIONAL },
   /*
    * Classic X11 names: fontconfig is asked for them as named, and
    * without it they are looked for as the families they stand for.
    */
   { "helvetica",  NULL,          sans_files,       0 },
   { "times",      NULL,          serif_files,      0 },
   { "courier",    NULL,          typewriter_files, 0 },
   { NULL, NULL, NULL, 0 }
   };

/*
 * Is the family one of Unicon's portable ones, which are monospaced?
 */
int uc_font_family_mono(char *family)
{
   int i;
   for (i = 0; ufamilies[i].name; i++)
      if (strieq(family, ufamilies[i].name))
         return (ufamilies[i].flags & UC_FONT_MONO) != 0;
   return 0;
}

/*
 * Resolve a family name to a font file and face index.
 */
static int resolve_font(char *family, int flags, int size, char *path,
                        int len, int *fidx, int *load)
{
   struct ufamily *uf = NULL;
   int i, best = -1, sc, idx;
   char cand[1024], **stems;
   size_t flen = strlen(family);

   /* an explicit font file */
   if (strchr(family, '/') ||
#ifdef _WIN32
       strchr(family, '\\') || strchr(family, ':') ||
#endif                                  /* _WIN32 */
       (flen > 4 &&
       (strieq(family + flen - 4, ".ttf") || strieq(family + flen - 4, ".otf")
        || strieq(family + flen - 4, ".ttc")))) {
      if (!file_exists(family)) return -1;
      snprintf(path, len, "%s", family);
      return best_face(path, flags, fidx);
      }

   for (i = 0; ufamilies[i].name; i++)
      if (strieq(family, ufamilies[i].name)) {
         uf = &ufamilies[i];
         flags |= uf->flags;
         break;
         }

#ifdef HAVE_LIBFONTCONFIG
   {
   char *one[2];
   one[0] = family;
   one[1] = NULL;
   sc = find_fontconfig(uf && uf->fc ? uf->fc : one, flags, size,
                        !(uf && uf->fc), path, len, fidx, load);
   if (sc >= 0) return sc;
   }
#endif                                  /* HAVE_LIBFONTCONFIG */

   if (!(uf && uf->stems)) {
      sc = find_file(family, flags, path, len, fidx);
      if (sc < 0)
         sc = scan_dirs(family, flags, path, len, fidx);
      if (sc >= 0)
         return sc;
      /* an unknown family gets the sans face, as Xft gives a default */
      stems = sans_files;
      }
   else
      stems = uf->stems;
   for (i = 0; stems[i]; i++) {
      sc = find_file(stems[i], flags, cand, sizeof(cand), &idx);
      if (sc > best) {
         best = sc;
         snprintf(path, len, "%s", cand);
         *fidx = idx;
         if (best >= 20) break;
         }
      }
   return best;
}

#ifdef FONT3D
/*
 * uc_font_file() - find the file that a font of a family would come from.
 * Returns 0 if there is none.
 */
int uc_font_file(char *family, int bold, int italic, int size, char *path,
                 int len, int *fidx)
{
   int flags = (bold ? UC_FONT_BOLD : 0) | (italic ? UC_FONT_ITALIC : 0);
   int load, ok;

   UCLOCK();
   ok = ft_init() &&
        resolve_font(family, flags, size, path, len, fidx, &load) >= 0;
   UCUNLOCK();
   return ok;
}

#endif                                  /* FONT3D */

/* whether a face of a file is scalable and has character c */
static int has_char(char *path, int fidx, unsigned int c, long *nfaces)
{
   FT_Face face;
   int has;

   if (FT_New_Face(ftlib, path, fidx, &face) != 0)
      return 0;
   if (nfaces)
      *nfaces = face->num_faces;
   has = FT_IS_SCALABLE(face) && FT_Get_Char_Index(face, c) != 0;
   FT_Done_Face(face);
   return has;
}

/* the same for the faces of a file, setting *fidx to the first that does */
static int file_has_char(char *path, unsigned int c, int *fidx)
{
   long n = 1;
   int i;

   for (i = 0; i < n && i < 64; i++)
      if (has_char(path, i, c, &n)) {
         *fidx = i;
         return 1;
         }
   return 0;
}

/*
 * Find the file of a font that has character c, the family like if there is
 * a choice.  With like NULL a font of glyphs in colours will do too.
 */
static int find_char(unsigned int c, char *like, int bold, char *path,
                     int len, int *fidx)
{
   /* faces that have many scripts, or the one that a system draws with */
   static char *wide[] = {
      "DejaVuSans", "Arial", "arial", "tahoma", "segoeui", "GeezaPro",
      "Arial Unicode", "NotoSansArabic", "NotoNaskhArabic",
      "NotoSansHebrew", "FreeSans", "FreeSerif", NULL };
   char dir[512], cand[1024];
   int d, i, idx, flags = bold ? UC_FONT_BOLD : 0;
   DIR *dp;
   struct dirent *de;

#ifdef HAVE_LIBFONTCONFIG
   if (fc_init()) {
      FcPattern *pat = FcPatternCreate(), *match = NULL;
      FcCharSet *cs = FcCharSetCreate();
      FcResult res;
      FcChar8 *file;
      int found = 0;

      if (pat != NULL && cs != NULL && FcCharSetAddChar(cs, c)) {
         FcPatternAddCharSet(pat, FC_CHARSET, cs);
         FcPatternAddBool(pat, FC_SCALABLE, FcTrue);
         if (like != NULL)
            FcPatternAddString(pat, FC_FAMILY, (FcChar8 *)like);
         FcPatternAddString(pat, FC_FAMILY, (FcChar8 *)"sans");
#ifdef FC_COLOR
         if (like != NULL)
            FcPatternAddBool(pat, FC_COLOR, FcFalse);
#endif                                  /* FC_COLOR */
         if (bold)
            FcPatternAddInteger(pat, FC_WEIGHT, FC_WEIGHT_BOLD);
         FcConfigSubstitute(NULL, pat, FcMatchPattern);
         FcDefaultSubstitute(pat);
         match = FcFontMatch(NULL, pat, &res);
         if (match != NULL &&
             FcPatternGetString(match, FC_FILE, 0, &file) == FcResultMatch) {
            *fidx = 0;
            FcPatternGetInteger(match, FC_INDEX, 0, fidx);
            *fidx &= 0xffff;            /* not an instance of a variable one */
            snprintf(path, len, "%s", (char *)file);
            found = has_char(path, *fidx, c, NULL);
            }
         }
      if (match) FcPatternDestroy(match);
      if (cs) FcCharSetDestroy(cs);
      if (pat) FcPatternDestroy(pat);
      if (found) return 1;
      }
#endif                                  /* HAVE_LIBFONTCONFIG */
   for (i = 0; wide[i]; i++)
      if (find_file(wide[i], flags, path, len, fidx) >= 0 &&
          has_char(path, *fidx, c, NULL))
         return 1;
   for (d = 0; font_dirs[d]; d++) {
      expand_home(font_dirs[d], dir, sizeof(dir));
      if (dir[0] == '\0' || (dp = opendir(dir)) == NULL) continue;
      while ((de = readdir(dp)) != NULL) {
         size_t nl = strlen(de->d_name);
         if (nl < 5 || (!strieq(de->d_name + nl - 4, ".ttf") &&
                        !strieq(de->d_name + nl - 4, ".ttc") &&
                        !strieq(de->d_name + nl - 4, ".otf")))
            continue;
         snprintf(cand, sizeof(cand), "%s/%s", dir, de->d_name);
         if (file_has_char(cand, c, &idx)) {
            closedir(dp);
            snprintf(path, len, "%s", cand);
            *fidx = idx;
            return 1;
            }
         }
      closedir(dp);
      }
   return 0;
}

#ifdef FONT3D
/*
 * uc_font_with() - find the file of a font that has character c.  Returns
 * 0 if there is none.
 */
int uc_font_with(unsigned int c, int bold, char *path, int len, int *fidx)
{
   int ok;

   UCLOCK();
   ok = ft_init() && find_char(c, NULL, bold, path, len, fidx);
   UCUNLOCK();
   return ok;
}
#endif                                  /* FONT3D */

#ifdef SDLGraphics
/* glyph loading without fontconfig's render settings: light hinting */
#define UC_LOAD_DEFAULT (FT_LOAD_DEFAULT | FT_LOAD_TARGET_LIGHT)

#define UC_FIXED_H 13                   /* the core "fixed" cell height */

static int ceil26(long v)
{
   return (int)((v + 63) >> 6);
}

/*
 * Open face fidx of a font file at a pixel size.  With UC_FONT_CELL the
 * size is a cell height, as an explicitly sized mono font is in the X11
 * backend (xft_trim_cell() in xftsupp.c): a pixel size is an em, and
 * the font's ascent and descent come out 15-30% taller, so they are
 * trimmed to sum to the size, keeping the font's own proportion.
 * Glyphs and advances are not touched.
 */
static struct ucglyph *glyph(struct ucfont *f, unsigned char ch);
static void load_glyph(struct ucfont *f, unsigned int ch, struct ucglyph *g);
static void measure_char(void *env, unsigned int c, struct uchmetric *m);
static struct ucfont *font_for(struct ucfont *f, unsigned int c);

static void drop_glyphs(struct ucfont *f)
{
   int i;
   for (i = 0; i < 256; i++)
      free(f->glyphs[i].bits);
   memset(f->glyphs, 0, sizeof(f->glyphs));
}

/*
 * Lay a font out as a core X font (corefont.h): its cell, fwidth and
 * character widths, so that text measures as it did with that font.
 * The advances used later are the core font's, so a face that is not
 * the same width would either crowd its glyphs together or leave a gap
 * in every letter.  It is set larger or smaller until its Latin-1
 * characters are as wide in all as the core font's.  xft_fit_core() in
 * the X11 backend only sets a wider face smaller; a narrower one, such
 * as Noto on Haiku standing in for Helvetica, is set larger here so the
 * letters fill those widths.
 */
static void core_layout(struct ucfont *f, const struct corefont *core)
{
   long fw = 0, cw = 0;
   int c, d, under;
   struct ucglyph *g;

   for (c = 32; c < 256; c++) {
      if (c >= 127 && c < 160) continue;
      fw += glyph(f, (unsigned char)c)->advance;
      cw += corefont_width(core, c);
      }
   drop_glyphs(f);
   if (fw > 0 && cw > 0 && fw != cw && FT_IS_SCALABLE(f->face)) {
      f->px = f->size * (double)cw / fw;
      FT_Set_Char_Size(f->face, 0, (FT_F26Dot6)(f->px * f->scale * 64.0),
                       72, 72);
      if (fw < cw) {
         /*
          * A face set larger grows taller too, but its ascent stays the
          * core font's: it grows only as far as its tallest glyph still
          * fits under that, and never below its own size.
          */
         int top = 0;
         double px;
         for (c = 33; c < 127; c++) {
            g = glyph(f, (unsigned char)c);
            if (g->h > 0 && g->top > top)
               top = g->top;
            }
         drop_glyphs(f);
         top = (top + f->scale - 1) / f->scale;
         if (top > core->ascent) {
            px = f->px * core->ascent / top;
            if (px < f->size)
               px = f->size;
            if (px < f->px) {
               f->px = px;
               FT_Set_Char_Size(f->face, 0,
                                (FT_F26Dot6)(f->px * f->scale * 64.0), 72, 72);
               }
            }
         }
      }
   f->core = core;
   /*
    * The core font's cell, ascent and descent included, so the baseline
    * sits where it did.  A face whose descenders or underscore reach
    * below the core font's descent is drawn that much higher, so that
    * they stay inside the cell: the next line's background is filled
    * from the cell's bottom, and erases whatever is below it.
    */
   f->ascent = core->ascent;
   f->descent = core->descent;
   f->maxwidth = core->maxwidth;
   d = core->descent;
   for (c = 33; c < 127; c++) {
      g = glyph(f, (unsigned char)c);
      if (g->h > 0) {
         under = (g->h - g->top + f->scale - 1) / f->scale;
         if (under - d > f->lift)
            f->lift = under - d;
         }
      }
}

static struct ucfont *open_face(char *path, int fidx, int flags, int size,
                                int load, const struct corefont *core)
{
   int synth = 0, want, cell = (flags & UC_FONT_CELL) ? 1 :
                               (flags & UC_FONT_FIXEDCELL) ? 2 : 0;
   struct ucfont *f;
   FT_Face face;

   /* synthesize styles the chosen face lacks */
   if (FT_New_Face(ftlib, path, fidx, &face) != 0) {
      snprintf(font_err, sizeof(font_err), "cannot open font %s", path);
      return NULL;
      }
   if ((flags & UC_FONT_BOLD) && !(face->style_flags & FT_STYLE_FLAG_BOLD)
       && !strihas(face->style_name ? face->style_name : "", "bold"))
      synth |= 1;
   if ((flags & UC_FONT_ITALIC) &&
       !(face->style_flags & FT_STYLE_FLAG_ITALIC) &&
       !strihas(face->style_name ? face->style_name : "", "italic") &&
       !strihas(face->style_name ? face->style_name : "", "oblique"))
      synth |= 2;

   for (f = fonts; f; f = f->next)
      if (f->size == size && f->fidx == fidx && f->synth == synth &&
          f->cell == cell && f->scale == dscale && f->load == load &&
          f->core == core && !strcmp(f->path, path)) {
         FT_Done_Face(face);
         f->refcount++;
         return f;
         }

   f = calloc(1, sizeof(struct ucfont));
   if (f == NULL) { FT_Done_Face(face); return NULL; }
   f->path = strdup(path);
   if (f->path == NULL) { FT_Done_Face(face); free(f); return NULL; }
   f->fidx = fidx;
   f->size = size;
   f->synth = synth;
   f->cell = cell;
   f->mono = FT_IS_FIXED_WIDTH(face) != 0;
   f->scale = dscale;
   f->load = load;
   f->px = size;
   f->face = face;
   f->refcount = 1;

   if (FT_IS_SCALABLE(face))
      FT_Set_Pixel_Sizes(face, 0, size * f->scale);
   else {
      int best = 0, j;                  /* bitmap font: nearest strike */
      for (j = 1; j < face->num_fixed_sizes; j++)
         if (abs(face->available_sizes[j].height - size * f->scale) <
             abs(face->available_sizes[best].height - size * f->scale))
            best = j;
      FT_Select_Size(face, best);
      }
   if (synth & 2) {
      FT_Matrix shear;
      shear.xx = 0x10000L; shear.xy = (FT_Fixed)(0.2 * 0x10000L);
      shear.yx = 0;        shear.yy = 0x10000L;
      FT_Set_Transform(face, &shear, NULL);
      }

   f->ascent = (ceil26(face->size->metrics.ascender) + f->scale - 1) /
               f->scale;
   f->descent = (ceil26(-face->size->metrics.descender) + f->scale - 1) /
                f->scale;
   if (f->ascent + f->descent < size) {
      /* some fonts report tiny metrics; keep lines at least size tall */
      f->descent = size - f->ascent;
      if (f->descent < 0) f->descent = 0;
      }
   /* the unsized "fixed" keeps the 13-pixel cell it was fitted to */
   want = cell == 2 ? UC_FIXED_H : size;
   if (cell && f->ascent + f->descent > want) {
      int d = (int)((double)f->descent * want /
                    (f->ascent + f->descent) + 0.5), under;
      struct ucglyph *g;
      /*
       * Keep the underscore inside the cell, as xft_trim_cell() does:
       * the next line's background is filled from the cell's bottom.
       */
      f->ascent = want - d;
      f->descent = d;
      g = glyph(f, '_');
      under = (g->h - g->top + f->scale - 1) / f->scale;
      if (under > d && under < want) {
         f->ascent = want - under;
         f->descent = under;
         }
      }
   else if (cell == 0 && FT_IS_SCALABLE(face)) {
      /*
       * No cell asked for.  The ascent and the descent above are rounded
       * up, each by most of a pixel at some sizes, and a line comes out
       * one or two pixels taller than the core X font's.  Round them to
       * the nearest pixel instead, as xft_trim_cell() does.
       */
      FT_Fixed ys = face->size->metrics.y_scale;
      long half = 32L * f->scale;
      int ra = (int)((FT_MulFix(face->ascender, ys) + half) /
                     (64L * f->scale));
      int rd = (int)((FT_MulFix(-face->descender, ys) + half) /
                     (64L * f->scale));
      struct ucglyph *g = glyph(f, '_');
      int under = (g->h - g->top + f->scale - 1) / f->scale;
      if (rd < under)                   /* keep the underscore inside */
         rd = under < f->descent ? under : f->descent;
      if (ra > 0 && rd >= 0 && ra <= f->ascent && rd <= f->descent &&
          ra + rd >= size) {
         f->ascent = ra;
         f->descent = rd;
         }
      }
   f->maxwidth = 1;                     /* computed on first use */
   if (core != NULL)
      core_layout(f, core);
   f->next = fonts;
   fonts = f;
   return f;
}

static struct ucfont *font_open_l(char *family, int flags, int size,
                                  const struct corefont *core)
{
   char path[1024];
   int fidx = 0, score, load = UC_LOAD_DEFAULT;

   font_err[0] = '\0';
   if (!ft_init()) return NULL;
   if (size <= 0) size = 14;
   score = resolve_font(family, flags, size, path, sizeof(path), &fidx,
                        &load);
   if (score < 0) {
      snprintf(font_err, sizeof(font_err), "no font found for \"%s\"",
               family);
      return NULL;
      }
   return open_face(path, fidx, flags, size, load, core);
}

struct ucfont *uc_font_open(char *family, int flags, int size,
                            const struct corefont *core)
{
   struct ucfont *f;
   UCLOCK();
   f = font_open_l(family, flags, size, core);
   UCUNLOCK();
   return f;
}

/*
 * Open the font a fontconfig pattern names, as the X11 backend does
 * for a font spec with the fc: prefix ("DejaVu Sans:bold:pixelsize=18").
 * *sizep gets the pixel size it was opened at.
 */
struct ucfont *uc_font_open_pattern(char *pattern, int *sizep)
{
   struct ucfont *f = NULL;

   UCLOCK();
   font_err[0] = '\0';
#ifdef HAVE_LIBFONTCONFIG
   if (ft_init() && fc_init()) {
      FcPattern *pat, *match = NULL;
      FcResult res;
      FcChar8 *file;
      double px = 0;
      int idx = 0, weight, slant, flags = 0, size;

      if ((pat = FcNameParse((FcChar8 *)pattern)) != NULL) {
         FcConfigSubstitute(NULL, pat, FcMatchPattern);
         FcDefaultSubstitute(pat);
         if (FcPatternGetDouble(pat, FC_PIXEL_SIZE, 0, &px) != FcResultMatch)
            px = 14;
         if (FcPatternGetInteger(pat, FC_WEIGHT, 0, &weight) ==
             FcResultMatch && weight >= FC_WEIGHT_DEMIBOLD)
            flags |= UC_FONT_BOLD;
         if (FcPatternGetInteger(pat, FC_SLANT, 0, &slant) ==
             FcResultMatch && slant != FC_SLANT_ROMAN)
            flags |= UC_FONT_ITALIC;
         match = FcFontMatch(NULL, pat, &res);
         FcPatternDestroy(pat);
         }
      size = (int)(px + 0.5);
      if (size < 1) size = 1;
      if (match &&
          FcPatternGetString(match, FC_FILE, 0, &file) == FcResultMatch) {
         FcPatternGetInteger(match, FC_INDEX, 0, &idx);
         if ((f = open_face((char *)file, idx, flags, size,
                            fc_load_flags(match), NULL)) != NULL)
            *sizep = size;
         }
      else
         snprintf(font_err, sizeof(font_err), "no font found for \"%s\"",
                  pattern);
      if (match) FcPatternDestroy(match);
      }
#else                                   /* HAVE_LIBFONTCONFIG */
   snprintf(font_err, sizeof(font_err),
            "fc: font names need fontconfig: \"%s\"", pattern);
#endif                                  /* HAVE_LIBFONTCONFIG */
   UCUNLOCK();
   return f;
}

static void font_close_l(struct ucfont *f)
{
   struct ucfont **pp;
   int i;
   if (f == NULL || --f->refcount > 0) return;
   for (pp = &fonts; *pp; pp = &(*pp)->next)
      if (*pp == f) { *pp = f->next; break; }
   for (i = 0; i < 256; i++)
      free(f->glyphs[i].bits);
   if (f->more != NULL) {
      for (i = 0; i < UCHCACHE; i++)
         free(f->more->glyphs[i].bits);
      for (i = 0; i < f->more->nfonts; i++)
         font_close_l(f->more->fonts[i]);
      free(f->more);
      }
#ifdef _WIN32
   if (f->win != NULL)
      uwinfont_close(f->win);
   else
#endif                                  /* _WIN32 */
   FT_Done_Face(f->face);
   free(f->path);
   free(f);
}

#ifdef _WIN32
/*
 * Open the font MS Windows graphics gives a family, parsefont() styles
 * and a size (negative if none), or with def set the font it gives a
 * new window, of the face family names if it is not NULL.  The font,
 * its metrics and its glyphs are GDI's (uwinfont.c), so that programs
 * laid out for MS Windows graphics keep their layouts.
 */
struct ucfont *uc_font_open_win(char *family, int styles, int size, int def)
{
   struct ucfont *f;
   char key[400];

   UCLOCK();
   font_err[0] = '\0';
   snprintf(key, sizeof(key), "%s:%x:%s", def ? "windows default" : "windows",
            (unsigned int)styles, family ? family : "");
   for (f = fonts; f; f = f->next)
      if (f->win != NULL && f->size == size && f->scale == dscale &&
          !strcmp(f->path, key)) {
         f->refcount++;
         UCUNLOCK();
         return f;
         }
   if ((f = calloc(1, sizeof(struct ucfont))) != NULL &&
       (f->path = strdup(key)) != NULL &&
       (f->win = uwinfont_open(family, styles, size, def, dscale)) != NULL) {
      f->size = size;
      f->scale = dscale;
      f->refcount = 1;
      f->ascent = uwinfont_ascent(f->win);
      f->descent = uwinfont_descent(f->win);
      f->maxwidth = uwinfont_maxwidth(f->win);
      f->overhang = uwinfont_overhang(f->win);
      f->next = fonts;
      fonts = f;
      }
   else {
      snprintf(font_err, sizeof(font_err), "no font found for \"%s\"",
               family ? family : "a window");
      if (f != NULL) free(f->path);
      free(f);
      f = NULL;
      }
   UCUNLOCK();
   return f;
}
#endif                                  /* _WIN32 */

#define UC_FULLHINT 16                  /* device pixels; see glyph() */

static struct ucglyph *glyph(struct ucfont *f, unsigned char ch)
{
   struct ucglyph *g = &f->glyphs[ch];

   /*
    * Callers hold the canvas lock (see UCLOCK), and loaded is set only
    * once the glyph is complete, so a glyph is never seen half made.
    */
   if (!g->loaded)
      load_glyph(f, ch, g);
   return g;
}

/* make the glyph of character ch */
static void load_glyph(struct ucfont *f, unsigned int ch, struct ucglyph *g)
{
   FT_GlyphSlot slot;
   FT_UInt gi;
   FT_Pos adv0;
   int r, small, load;

#ifdef _WIN32
   if (f->win != NULL) {                /* GDI's advance and glyph */
      g->advance = uwinfont_advance(f->win, ch);
      uwinfont_glyph(f->win, ch, &g->w, &g->h, &g->left, &g->top, &g->bits);
      g->loaded = 1;
      return;
      }
#endif                                  /* _WIN32 */
   if (f->core != NULL && ch < 256)     /* laid out as a core X font */
      g->advance = corefont_width(f->core, ch);
   gi = FT_Get_Char_Index(f->face, ch);
   if (ch < 32 || (ch >= 127 && ch < 160)) gi = 0;
   /*
    * Glyphs are hinted as fontconfig's render settings for the face ask
    * (f->load), or lightly without fontconfig.  Below UC_FULLHINT
    * device pixels, light or no hinting leaves the stems of a narrow
    * mono glyph (the m of a 6-pixel "fixed" cell) blurred into a grey
    * block, so small mono text is hinted in both directions, by the
    * autohinter so that unhinted faces (Menlo, say) get it too.  This is
    * what the X11 backend's Xft path does (xft_open() in xftsupp.c).
    */
   small = f->mono && f->px * f->scale < UC_FULLHINT;
   load = small ? FT_LOAD_FORCE_AUTOHINT | FT_LOAD_TARGET_NORMAL : f->load;
   if (FT_Load_Glyph(f->face, gi, load) != 0) {
      g->loaded = 1;
      return;
      }
   slot = f->face->glyph;
   adv0 = slot->advance.x;
   if (f->synth & 1)
      FT_GlyphSlot_Embolden(slot);
   if (FT_Render_Glyph(slot, FT_LOAD_TARGET_MODE(load) ==
                             FT_RENDER_MODE_LIGHT ? FT_RENDER_MODE_LIGHT :
                             FT_RENDER_MODE_NORMAL) != 0) {
      g->loaded = 1;
      return;
      }
   if (f->core != NULL && ch < 256)
      ;
   else if (f->scale == 1)
      g->advance = (int)((slot->advance.x + 32) >> 6);
   else {
      /*
       * Use the unhinted advance (scaled down), so text is as wide as
       * it is on a standard-density display, and layouts do not change.
       */
      double adv = slot->linearHoriAdvance / 65536.0 +
                   (slot->advance.x - adv0) / 64.0;
      g->advance = (int)floor(adv / f->scale + 0.5);
      }
   if (ch < 32 || (ch >= 127 && ch < 160)) {
      if (f->core == NULL)
         g->advance = 0;                /* control characters: invisible */
      g->loaded = 1;
      return;
      }
   g->left = slot->bitmap_left;
   g->top = slot->bitmap_top;
   if (slot->bitmap.width > 0 && slot->bitmap.rows > 0) {
      int w = slot->bitmap.width, h = slot->bitmap.rows;
      unsigned char *bits = malloc((long)w * h);
      if (bits != NULL) {
         for (r = 0; r < h; r++) {
            unsigned char *src = slot->bitmap.buffer + r * slot->bitmap.pitch;
            unsigned char *dst = bits + (long)r * w;
            if (slot->bitmap.pixel_mode == FT_PIXEL_MODE_MONO) {
               int x;
               for (x = 0; x < w; x++)
                  dst[x] = (src[x >> 3] & (0x80 >> (x & 7))) ? 255 : 0;
               }
            else
               memcpy(dst, src, w);
            }
         g->bits = bits;
         g->w = w;
         g->h = h;
         }
      }
   g->loaded = 1;
}

int uc_font_ascent(struct ucfont *f)   { return f->ascent; }
int uc_font_descent(struct ucfont *f)  { return f->descent; }

/*
 * fwidth: the widest Latin-1 character, as a core X font's
 * max_bounds.width is, and as xft_maxwidth() in xftsupp.c measures.
 * The face's own maximum advance covers every glyph it has, and is a
 * third wider or more for a proportional face.
 */
static int font_maxwidth_l(struct ucfont *f)
{
   int i;
   if (f->maxwidth <= 1) {
      for (i = 32; i < 256; i++) {
         struct ucglyph *g;
         if (i >= 127 && i < 160) continue;
         g = glyph(f, (unsigned char)i);
         if (g->advance > f->maxwidth) f->maxwidth = g->advance;
         }
      }
   return f->maxwidth;
}

/* the glyph of character c in a font whose more is not NULL */
static struct ucglyph *char_glyph(struct ucfont *f, unsigned int c)
{
   struct ucmore *more = f->more;
   int i = c % UCHCACHE;

   if (c < 256)
      return glyph(f, (unsigned char)c);
   if (more->cache.c[i] != c) {
      measure_char(f, c, &more->cache.m[i]);
      more->cache.c[i] = c;
      }
   return &more->glyphs[i];
}

/* for udraw_layout(): make the glyph of c in font env, and measure it */
static void measure_char(void *env, unsigned int c, struct uchmetric *m)
{
   struct ucfont *f = env, *from = f, *alt;
   struct ucmore *more = f->more;
   struct ucglyph *g;
   int i, s = f->scale;

   m->font = 0;
   if (c < 256)
      g = glyph(f, (unsigned char)c);
   else {
      if (f->face == NULL || FT_Get_Char_Index(f->face, c) == 0) {
         for (i = 0; i < more->nfonts; i++)
            if (FT_Get_Char_Index(more->fonts[i]->face, c) != 0)
               break;
         if (i == more->nfonts && i < UCMORE &&
             (alt = font_for(f, c)) != NULL)
            more->fonts[more->nfonts++] = alt;
         if (i < more->nfonts)
            from = more->fonts[i];
         }
      g = &more->glyphs[c % UCHCACHE];
      free(g->bits);
      memset(g, 0, sizeof(*g));
      load_glyph(from, from->face == NULL ? '?' : c, g);
      }
   m->advance = g->advance;
   m->left = g->left / s;
   m->right = (g->left + g->w + s - 1) / s;
   m->top = g->top / s;
   m->bottom = (g->top - g->h) / s;
}

/*
 * The font to draw character c with where font f lacks it: one of the same
 * size and weight, or NULL if there is none.
 */
static struct ucfont *font_for(struct ucfont *f, unsigned int c)
{
   char path[1024];
   int fidx, size, bold, scale = dscale;
   struct ucfont *alt;

   bold = (f->synth & 1) ||
      (f->face != NULL && (f->face->style_flags & FT_STYLE_FLAG_BOLD));
   if (!ft_init() ||
       !find_char(c, f->face != NULL ? f->face->family_name : NULL, bold,
                  path, sizeof(path), &fidx))
      return NULL;
   size = f->px > 0 ? (int)(f->px + 0.5) : f->ascent;
   dscale = f->scale;
   alt = open_face(path, fidx, bold ? UC_FONT_BOLD : 0, size,
                   UC_LOAD_DEFAULT, NULL);
   dscale = scale;
   return alt;
}

/* what f needs for UTF-8 text; NULL without memory */
static struct ucmore *more_of(struct ucfont *f)
{
   if (f->more == NULL)
      f->more = calloc(1, sizeof(struct ucmore));
   return f->more;
}

static int text_width_l(struct ucfont *f, char *s, int n, int utf8)
{
   int w = 0, i;

   if (utf8 && !udraw_ascii(s, n) && more_of(f) != NULL)
      w = udraw_layout(s, n, measure_char, f, &f->more->cache, f->ascent,
                       f->descent, NULL, NULL);
   else
      for (i = 0; i < n; i++)
         w += glyph(f, (unsigned char)s[i])->advance;
   if (n > 0)
      w += f->overhang;
   return w;
}

/*
 * Draw glyph g of font f at x with the baseline at y, inside clip.
 *
 * Glyphs are placed at logical positions but drawn at the canvas's
 * device resolution, so text is sharp on high-density displays.
 */
static void draw_glyph(struct ucanvas *c, struct ucgc *gc, struct ucfont *f,
                       struct ucglyph *g, int x, int y, struct clip *cl,
                       int op, int blend)
{
   int gx, gy, cs = c->scale, fs = f->scale;
   /* the clip in device pixels, half-open */
   long dx0 = (long)cl->x0 * cs, dx1 = (long)cl->x1 * cs;
   long dy0 = (long)cl->y0 * cs, dy1 = (long)cl->y1 * cs;
   /* glyph origin in device pixels of the canvas */
   long ox = (long)x * cs + (long)g->left * cs / fs;
   long oy = (long)(y - f->lift) * cs - (long)g->top * cs / fs;
   long ex = ox + (long)g->w * cs / fs, ey = oy + (long)g->h * cs / fs;
   long py, px;

   for (py = (oy > dy0 ? oy : dy0); py < ey && py < dy1; py++) {
      unsigned int *row = c->px + py * c->pw;
      gy = (cs == fs) ? (int)(py - oy) : (int)((py - oy) * fs / cs);
      for (px = (ox > dx0 ? ox : dx0); px < ex && px < dx1; px++) {
         unsigned int a;
         gx = (cs == fs) ? (int)(px - ox) : (int)((px - ox) * fs / cs);
         a = g->bits[(long)gy * g->w + gx];
         if (a == 0) continue;
         if (blend && a == 255)              /* what the blend gives */
            row[px] = gc->fg & RGBMASK;
         else if (blend) {
            unsigned int d = row[px], fg = gc->fg, r, gg, b;
            r = ((d >> 16) & 255) * (255 - a) + ((fg >> 16) & 255) * a;
            gg = ((d >> 8) & 255) * (255 - a) + ((fg >> 8) & 255) * a;
            b = (d & 255) * (255 - a) + (fg & 255) * a;
            row[px] = (((r + 127) / 255) << 16) |
                      (((gg + 127) / 255) << 8) | ((b + 127) / 255);
            }
         else if (a >= 128) {
            int lx = (int)(px / cs), ly = (int)(py / cs);
            if (gc->fillstyle == UC_FILL_STIPPLED && !patbit(gc, lx, ly))
               continue;
            if (gc->fillstyle == UC_FILL_OPAQUESTIPPLED &&
                !patbit(gc, lx, ly))
               row[px] = rop(op, gc->bg, row[px]);
            else
               row[px] = rop(op, gc->fg, row[px]);
            }
         }
      }
   if (g->h > 0 && g->w > 0 && ex > dx0 && ox < dx1 && ey > dy0 &&
       oy < dy1) {
      long lx0 = (ox > dx0 ? ox : dx0) / cs, ly0 = (oy > dy0 ? oy : dy0) / cs;
      long lx1 = ((ex < dx1 ? ex : dx1) - 1) / cs;
      long ly1 = ((ey < dy1 ? ey : dy1) - 1) / cs;
      mark(c, (int)lx0, (int)ly0, (int)lx1, (int)ly1);
      }
}

/*
 * Draw text of n bytes with the baseline at y, starting at x.  Each byte
 * is a character, unless utf8 is set.  If image is set, first fill the
 * character cells with the background (as X11's XDrawImageString does);
 * image text always uses the copy operation.
 */
static void draw_text_l(struct ucanvas *c, struct ucgc *gc, struct ucfont *f,
                        int x, int y, char *s, int n, int image, int utf8)
{
   struct clip cl;
   int i, k, op, blend;

   if (n <= 0 || !getclip(c, gc, &cl)) return;
   op = gc->op;
   if (image) {
      struct ucgc bg = *gc;
      bg.op = UC_OP_COPY;
      bg.fillstyle = UC_FILL_SOLID;
      bg.fg = gc->bg;
      uc_fill_rect(c, &bg, x, y - f->ascent, uc_text_width(f, s, n, utf8),
                   f->ascent + f->descent);
      op = UC_OP_COPY;
      }
   blend = (op == UC_OP_COPY) &&
           (image || gc->fillstyle == UC_FILL_SOLID || gc->patw <= 0);

   if (utf8 && !udraw_ascii(s, n) && more_of(f) != NULL) {
      struct uchplace *p = malloc(n * sizeof(struct uchplace));
      if (p == NULL) return;
      udraw_layout(s, n, measure_char, f, &f->more->cache, f->ascent,
                   f->descent, p, &k);
      for (i = 0; i < k; i++)
         draw_glyph(c, gc, f, char_glyph(f, p[i].c), x + p[i].x, y - p[i].y,
                    &cl, op, blend);
      free(p);
      return;
      }
   for (i = 0; i < n; i++) {
      struct ucglyph *g = glyph(f, (unsigned char)s[i]);
      draw_glyph(c, gc, f, g, x, y, &cl, op, blend);
      x += g->advance;
      }
}

/*
 * ------------------------------------------------------------------
 * Locked entry points (see UCLOCK)
 * ------------------------------------------------------------------
 */

void uc_canvas_free(struct ucanvas *c)
{
   UCLOCK();
   canvas_free_l(c);
   UCUNLOCK();
}

int uc_canvas_resize(struct ucanvas *c, int width, int height,
                     unsigned int bg)
{
   int r;
   UCLOCK();
   r = canvas_resize_l(c, width, height, bg);
   UCUNLOCK();
   return r;
}

void uc_draw_points(struct ucanvas *c, struct ucgc *gc,
                    struct ucpoint *p, int n)
{
   UCLOCK();
   draw_points_l(c, gc, p, n);
   UCUNLOCK();
}

void uc_draw_lines(struct ucanvas *c, struct ucgc *gc,
                   struct ucpoint *p, int n)
{
   UCLOCK();
   draw_lines_l(c, gc, p, n);
   UCUNLOCK();
}

void uc_draw_segments(struct ucanvas *c, struct ucgc *gc,
                      struct ucpoint *p, int nsegs)
{
   UCLOCK();
   draw_segments_l(c, gc, p, nsegs);
   UCUNLOCK();
}

void uc_fill_rect(struct ucanvas *c, struct ucgc *gc,
                  int x, int y, int w, int h)
{
   UCLOCK();
   fill_rect_l(c, gc, x, y, w, h);
   UCUNLOCK();
}

void uc_draw_rect(struct ucanvas *c, struct ucgc *gc,
                  int x, int y, int w, int h)
{
   UCLOCK();
   draw_rect_l(c, gc, x, y, w, h);
   UCUNLOCK();
}

void uc_fill_polygon(struct ucanvas *c, struct ucgc *gc,
                     struct ucpoint *p, int n)
{
   UCLOCK();
   fill_polygon_l(c, gc, p, n);
   UCUNLOCK();
}

void uc_draw_arc(struct ucanvas *c, struct ucgc *gc, int x, int y,
                 int w, int h, double angle1, double angle2)
{
   UCLOCK();
   draw_arc_l(c, gc, x, y, w, h, angle1, angle2);
   UCUNLOCK();
}

void uc_fill_arc(struct ucanvas *c, struct ucgc *gc, int x, int y,
                 int w, int h, double angle1, double angle2)
{
   UCLOCK();
   fill_arc_l(c, gc, x, y, w, h, angle1, angle2);
   UCUNLOCK();
}

unsigned int uc_get_pixel(struct ucanvas *c, int x, int y)
{
   unsigned int r;
   UCLOCK();
   r = get_pixel_l(c, x, y);
   UCUNLOCK();
   return r;
}

void uc_put_pixel(struct ucanvas *c, struct ucgc *gc, int x, int y,
                  unsigned int rgb)
{
   UCLOCK();
   put_pixel_l(c, gc, x, y, rgb);
   UCUNLOCK();
}

void uc_put_pixels(struct ucanvas *c, struct ucgc *gc, int x, int y,
                   const unsigned int *rgb, int n)
{
   UCLOCK();
   put_pixels_l(c, gc, x, y, rgb, n);
   UCUNLOCK();
}

void uc_put_rgb(struct ucanvas *c, int x, int y, int w, int h,
                const unsigned int *rgb, int stride, int bottomup)
{
   UCLOCK();
   put_rgb_l(c, x, y, w, h, rgb, stride, bottomup);
   UCUNLOCK();
}

void uc_put_device_rgb(struct ucanvas *c, int x, int y, int w, int h,
                       const unsigned int *rgb, int stride, int bottomup)
{
   UCLOCK();
   put_device_rgb_l(c, x, y, w, h, rgb, stride, bottomup);
   UCUNLOCK();
}

void uc_copy_area(struct ucanvas *src, int sx, int sy, int w, int h,
                  struct ucanvas *dst, struct ucgc *gc, int dx, int dy)
{
   UCLOCK();
   copy_area_l(src, sx, sy, w, h, dst, gc, dx, dy);
   UCUNLOCK();
}

void uc_font_close(struct ucfont *f)
{
   UCLOCK();
   font_close_l(f);
   UCUNLOCK();
}

int uc_font_maxwidth(struct ucfont *f)
{
   int r;
   UCLOCK();
   r = font_maxwidth_l(f);
   UCUNLOCK();
   return r;
}

int uc_text_width(struct ucfont *f, char *s, int n, int utf8)
{
   int r;
   UCLOCK();
   r = text_width_l(f, s, n, utf8);
   UCUNLOCK();
   return r;
}

void uc_draw_text(struct ucanvas *c, struct ucgc *gc, struct ucfont *f,
                  int x, int y, char *s, int n, int image, int utf8)
{
   UCLOCK();
   draw_text_l(c, gc, f, x, y, s, n, image, utf8);
   UCUNLOCK();
}

#endif                                  /* SDLGraphics */

#else                                   /* SDLGraphics || FONT3D */
#pragma GCC diagnostic push
#pragma GCC diagnostic ignored "-Wunused-variable"
  static char x;
#pragma GCC diagnostic pop
#endif                                  /* SDLGraphics || FONT3D */
