/*
 * usdlwin.c - SDL3 window-system layer for Unicon's SDL graphics backend.
 *
 * Responsibilities: create and manage native windows, put a canvas's
 * pixels on screen, and translate SDL input events into the event model
 * the Unicon runtime expects (X11-style key symbols and characters,
 * mouse buttons 1-3, wheel, resize and close requests).
 *
 * All drawing happens in the canvas (ucanvas.c); a window only shows it.
 * Plain C, compiled outside rtt.
 */

#include "../h/define.h"
#include "../h/config.h"

#ifdef SDLGraphics

#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <strings.h>

#include <SDL3/SDL.h>

#include "../h/ucanvas.h"
#include "../h/usdlwin.h"

#define OWNER_PROP "unicon.usdlwin"

/* the lock the entry points take (see the end of the file) */
static SDL_Mutex *biglock;
static SDL_SpinLock biglock_init;

static void LOCK(void)
{
   if (biglock == NULL) {
      SDL_LockSpinlock(&biglock_init);
      if (biglock == NULL)
         biglock = SDL_CreateMutex();
      SDL_UnlockSpinlock(&biglock_init);
      }
   SDL_LockMutex(biglock);
}

static void UNLOCK(void)
{
   SDL_UnlockMutex(biglock);
}

void usdl_lock(void)
{
   LOCK();
}

void usdl_unlock(void)
{
   UNLOCK();
}

struct usdlwin {
   SDL_Window *win;
   SDL_Renderer *ren;
   SDL_Texture *tex;
   int tw, th;                          /* texture size */
   void *owner;
   int cursor;
   float wheel;                         /* fractional wheel motion */
   int redraw;                          /* window needs repainting */
   Uint64 last_present;
   int closing;                         /* closed; the main thread frees it */
   struct usdlwin *next;                /* in the list of open windows */
   int direct;                          /* an OpenGL window, no renderer */
   struct usdlgl *gl;                   /* the 3D context drawing for it */
   unsigned int gltex;                  /* the canvas, shown with OpenGL */
   int gltw, glth;                      /* its size */
   int glfull;                          /* upload all of the canvas next */
   };

static struct usdlwin *windows;         /* open windows (see defer()) */

static int sdl_ready;
static char errbuf[512];

/*
 * On macOS, AppKit may only be used from the main thread, and SDL's
 * Cocoa layer crashes otherwise.  There, calls from other threads that
 * would touch the window system are refused (opening a window, reading
 * the clipboard) or deferred (changes to a window, see defer(); events
 * and presents happen when the main thread next polls).  Elsewhere SDL
 * is called from whichever thread asks, as Xlib is.
 */
static int offmain(void)
{
#ifdef __APPLE__
   return sdl_ready && !SDL_IsMainThread();
#else
   return 0;
#endif
}

/*
 * Calls from other threads that change a window are handed to the main
 * thread, which runs them, in order, the next time it handles events.
 * They do not wait for it, so a thread does not stop while the main
 * thread is busy, or waiting for that thread.  A window closed before
 * its turn comes is skipped.
 */
enum { D_CLOSE, D_TITLE, D_POSITION, D_SIZE, D_RESIZABLE, D_MINSIZE,
       D_SHOW, D_HIDE, D_RAISE, D_MINIMIZE, D_MAXIMIZE, D_RESTORE,
       D_CURSOR, D_WARP, D_CLIPBOARD, D_FULLSCREEN };

struct deferred {
   int op;
   struct usdlwin *uw;
   int a, b;
   char *s;                             /* title or clipboard text */
   };

static void close_l(struct usdlwin *uw);
static void set_title_l(struct usdlwin *uw, char *title);
static void frame_offset(struct usdlwin *uw, int *left, int *top);
static void set_position_l(struct usdlwin *uw, int x, int y);
static void set_size_l(struct usdlwin *uw, int w, int h);
static void set_resizable_l(struct usdlwin *uw, int on);
static void set_min_size_l(struct usdlwin *uw, int w, int h);
static void set_fullscreen_l(struct usdlwin *uw, int on);
static void show_l(struct usdlwin *uw);
static void hide_l(struct usdlwin *uw);
static void raise_l(struct usdlwin *uw);
static void minimize_l(struct usdlwin *uw);
static void maximize_l(struct usdlwin *uw);
static void restore_l(struct usdlwin *uw);
static void set_cursor_l(struct usdlwin *uw, int shape);
static void warp_pointer_l(struct usdlwin *uw, int x, int y);
static int set_clipboard_l(char *s, int len);

static int is_open(struct usdlwin *uw)
{
   struct usdlwin *w;
   for (w = windows; w; w = w->next)
      if (w == uw) return 1;
   return 0;
}

static void SDLCALL run_deferred(void *p)
{
   struct deferred *d = p;

   LOCK();
   if (d->op == D_CLIPBOARD)
      set_clipboard_l(d->s, d->a);
   else if (is_open(d->uw) && (d->op == D_CLOSE || !d->uw->closing))
      switch (d->op) {
         case D_CLOSE:      close_l(d->uw); break;
         case D_TITLE:      set_title_l(d->uw, d->s); break;
         case D_POSITION:   set_position_l(d->uw, d->a, d->b); break;
         case D_SIZE:       set_size_l(d->uw, d->a, d->b); break;
         case D_RESIZABLE:  set_resizable_l(d->uw, d->a); break;
         case D_MINSIZE:    set_min_size_l(d->uw, d->a, d->b); break;
         case D_FULLSCREEN: set_fullscreen_l(d->uw, d->a); break;
         case D_SHOW:       show_l(d->uw); break;
         case D_HIDE:       hide_l(d->uw); break;
         case D_RAISE:      raise_l(d->uw); break;
         case D_MINIMIZE:   minimize_l(d->uw); break;
         case D_MAXIMIZE:   maximize_l(d->uw); break;
         case D_RESTORE:    restore_l(d->uw); break;
         case D_CURSOR:     set_cursor_l(d->uw, d->a); break;
         case D_WARP:       warp_pointer_l(d->uw, d->a, d->b); break;
         }
   UNLOCK();
   free(d->s);
   free(d);
}

/*
 * Off the main thread, hand the call to it and return 1; otherwise 0,
 * and the caller does the work.  s (len bytes, or a string if len < 0)
 * is copied.
 */
static int defer(int op, struct usdlwin *uw, int a, int b, char *s, int len)
{
   struct deferred *d;

   if (!offmain()) return 0;
   d = calloc(1, sizeof(struct deferred));
   if (d == NULL) return 1;
   d->op = op;
   d->uw = uw;
   d->a = a;
   d->b = b;
   if (s != NULL) {
      if (len < 0) len = (int)strlen(s);
      if ((d->s = malloc(len + 1)) == NULL) { free(d); return 1; }
      memcpy(d->s, s, len);
      d->s[len] = '\0';
      if (op == D_CLIPBOARD) d->a = len;
      }
   if (!SDL_RunOnMainThread(run_deferred, d, false)) {
      free(d->s);
      free(d);
      }
   return 1;
}

/*
 * Translated events waiting to be returned (one SDL event can produce
 * several, e.g. a multi-character text input event).
 */
#define PENDMAX 64
static struct usdl_event pending[PENDMAX];
static int pend_head, pend_count;

static void push_event(struct usdl_event *ev)
{
   if (pend_count < PENDMAX) {
      pending[(pend_head + pend_count) % PENDMAX] = *ev;
      pend_count++;
      }
}

static int pop_event(struct usdl_event *ev)
{
   if (pend_count == 0) return 0;
   *ev = pending[pend_head];
   pend_head = (pend_head + 1) % PENDMAX;
   pend_count--;
   return 1;
}

char *usdl_error(void)
{
   return errbuf;
}

/*
 * Device pixels per Unicon pixel: the primary display's pixel density
 * (2 on a Retina display), or UNICON_SCALE if it is set.  Canvases are
 * kept at this resolution so text is as sharp as the display allows.
 */
/*
 * SDL's renderer may use OpenGL, making its own context current.  An
 * OpenGL context is current on one thread at a time, and SDL makes a
 * renderer's context current only on the thread that uses it, so after
 * each use the renderer's context is released (or a 3D window's context
 * made current again).  Any thread can then present or close a window.
 */
#if defined(Graphics3D) && HAVE_LIBGL
static SDL_Window *glwin;               /* hidden; 3D contexts need a window */
/* the context and the window it was current on: glwin or a 3D window */
#define GLSAVE SDL_GLContext glsaved = SDL_GL_GetCurrentContext(); \
   SDL_Window *glsavedwin = SDL_GL_GetCurrentWindow()
#define GLRESTORE do { \
   if (SDL_GL_GetCurrentContext() != glsaved || \
       SDL_GL_GetCurrentWindow() != glsavedwin) \
      SDL_GL_MakeCurrent(glsaved ? (glsavedwin ? glsavedwin : glwin) : NULL, \
                         glsaved); \
   } while (0)
static int gldirect;                    /* OpenGL windows can be made */
static int glcore;                      /* the contexts have a core profile */
static void glattributes(int core);
static int gl_window_l(struct usdlwin *uw);
static void gl_present_l(struct usdlwin *uw, struct ucanvas *c);
static void gl_forget_l(struct usdlwin *uw);
static void gl_unlink_l(struct usdlwin *uw);
#else                                   /* Graphics3D && HAVE_LIBGL */
#define GLSAVE
#define GLRESTORE do { \
   if (SDL_GL_GetCurrentContext() != NULL) SDL_GL_MakeCurrent(NULL, NULL); \
   } while (0)
#endif                                  /* Graphics3D && HAVE_LIBGL */

static int display_scale(void)
{
   const SDL_DisplayMode *m;
   char *e = getenv("UNICON_SCALE");
   int scale = 1;
   if (e != NULL && *e)
      scale = atoi(e);
   else if ((m = SDL_GetDesktopDisplayMode(SDL_GetPrimaryDisplay())) != NULL)
      scale = (int)(m->pixel_density + 0.5f);
   if (scale < 1) scale = 1;
   if (scale > 4) scale = 4;
   return scale;
}

static int init_l(void)
{
   if (sdl_ready) return 1;
   /*
    * Unicon decides when windows go away and handles its own signals;
    * the first click on an inactive window is delivered, as under X11.
    */
   SDL_SetHint(SDL_HINT_QUIT_ON_LAST_WINDOW_CLOSE, "0");
   SDL_SetHint(SDL_HINT_NO_SIGNAL_HANDLERS, "1");
   SDL_SetHint(SDL_HINT_MOUSE_FOCUS_CLICKTHROUGH, "1");
   SDL_SetAppMetadata("Unicon", NULL, "org.unicon.iconx");
   if (!SDL_Init(SDL_INIT_VIDEO)) {
      snprintf(errbuf, sizeof(errbuf), "SDL_Init: %s", SDL_GetError());
      return 0;
      }
   sdl_ready = 1;
   uc_set_scale(display_scale());
   /*
    * Canvas drawing and the shared font cache take the same lock as
    * these entry points, so a thread drawing never meets a canvas that
    * an event is resizing, or a glyph another thread is making.
    */
   uc_set_lock(usdl_lock, usdl_unlock);
   return 1;
}

static void display_size_l(int *w, int *h)
{
   SDL_Rect r;
   *w = 1024; *h = 768;
   if (!usdl_init()) return;
   if (SDL_GetDisplayBounds(SDL_GetPrimaryDisplay(), &r)) {
      *w = r.w;
      *h = r.h;
      }
}

static struct usdlwin *lookup(SDL_WindowID id)
{
   SDL_Window *w = SDL_GetWindowFromID(id);
   if (w == NULL) return NULL;
   return SDL_GetPointerProperty(SDL_GetWindowProperties(w), OWNER_PROP,
                                 NULL);
}

#ifdef __APPLE__
#include <dlfcn.h>

/*
 * SDL's Metal renderer gives its layer no color space, and macOS then
 * shows the pixel values in the display's own color space.  On a wide
 * gamut (P3) display that makes colors more saturated than the sRGB
 * colors that X11, MS Windows and SDL elsewhere show.  Say that the
 * pixels are sRGB, so macOS converts them for the display.
 *
 * The layer is an Objective-C object.  The few calls needed are looked
 * up at run time (SDL has loaded the libraries), so that this file
 * stays C and needs nothing more to link.
 */
static void srgb_output(SDL_Renderer *ren)
{
   void *layer = SDL_GetRenderMetalLayer(ren);
   void *(*selname)(const char *) =
      (void *(*)(const char *))dlsym(RTLD_DEFAULT, "sel_registerName");
   void *(*getclass)(void *) =
      (void *(*)(void *))dlsym(RTLD_DEFAULT, "object_getClass");
   unsigned char (*responds)(void *, void *) =
      (unsigned char (*)(void *, void *))dlsym(RTLD_DEFAULT,
                                               "class_respondsToSelector");
   void (*send)(void *, void *, void *) =
      (void (*)(void *, void *, void *))dlsym(RTLD_DEFAULT, "objc_msgSend");
   void *(*csname)(void *) =
      (void *(*)(void *))dlsym(RTLD_DEFAULT, "CGColorSpaceCreateWithName");
   void (*csfree)(void *) =
      (void (*)(void *))dlsym(RTLD_DEFAULT, "CGColorSpaceRelease");
   void **srgb = (void **)dlsym(RTLD_DEFAULT, "kCGColorSpaceSRGB");
   void *sel, *cs;

   if (layer == NULL || selname == NULL || getclass == NULL ||
       responds == NULL || send == NULL || csname == NULL ||
       csfree == NULL || srgb == NULL)
      return;                           /* not Metal, or not found */
   sel = selname("setColorspace:");
   if (!responds(getclass(layer), sel) || (cs = csname(*srgb)) == NULL)
      return;
   send(layer, sel, cs);
   csfree(cs);
}
#endif                                  /* __APPLE__ */

static struct usdlwin *open_l(char *title, int x, int y, int w, int h,
                          int flags, void *owner)
{
   struct usdlwin *uw;
   SDL_WindowFlags wf = 0;

   if (!usdl_init()) return NULL;
   if (offmain()) {
      snprintf(errbuf, sizeof(errbuf),
               "windows can only be opened by the main thread");
      return NULL;
      }
   uw = calloc(1, sizeof(struct usdlwin));
   if (uw == NULL) return NULL;
   if (flags & USDL_RESIZABLE)  wf |= SDL_WINDOW_RESIZABLE;
   if (flags & USDL_BORDERLESS) wf |= SDL_WINDOW_BORDERLESS;
   if (flags & USDL_MINIMIZED)  wf |= SDL_WINDOW_MINIMIZED;
   if (flags & USDL_MAXIMIZED)  wf |= SDL_WINDOW_MAXIMIZED;
   if (uc_get_scale() > 1)      wf |= SDL_WINDOW_HIGH_PIXEL_DENSITY;
   wf |= SDL_WINDOW_HIDDEN;             /* shown once positioned */
   if (w < 1) w = 1;
   if (h < 1) h = 1;

#if defined(Graphics3D) && HAVE_LIBGL
   /*
    * A 3D window shows its frames with OpenGL and has no renderer: on
    * some systems (macOS) a window cannot be shown both ways.  If that
    * cannot be done, it is an ordinary window, and its frames are
    * copied into its canvas.
    */
   if ((flags & USDL_OPENGL) && gldirect) {
      glattributes(glcore);
      uw->win = SDL_CreateWindow(title ? title : "", w, h,
                                 wf | SDL_WINDOW_OPENGL);
      if (uw->win && !gl_window_l(uw)) {
         SDL_DestroyWindow(uw->win);
         uw->win = NULL;
         }
      }
   if (uw->win == NULL)
#endif                                  /* Graphics3D && HAVE_LIBGL */
   uw->win = SDL_CreateWindow(title ? title : "", w, h, wf);
   if (uw->win == NULL) {
      snprintf(errbuf, sizeof(errbuf), "SDL_CreateWindow: %s",
               SDL_GetError());
      free(uw);
      return NULL;
      }
   if (!uw->direct) {
      {
      GLSAVE;
      uw->ren = SDL_CreateRenderer(uw->win, NULL);
      if (uw->ren == NULL)
         uw->ren = SDL_CreateRenderer(uw->win, SDL_SOFTWARE_RENDERER);
      GLRESTORE;
      }
      if (uw->ren == NULL) {
         snprintf(errbuf, sizeof(errbuf), "SDL_CreateRenderer: %s",
                  SDL_GetError());
         SDL_DestroyWindow(uw->win);
         free(uw);
         return NULL;
         }
#ifdef __APPLE__
      srgb_output(uw->ren);
#endif                                  /* __APPLE__ */
      }
   SDL_SetPointerProperty(SDL_GetWindowProperties(uw->win), OWNER_PROP, uw);
   uw->owner = owner;
   uw->redraw = 1;
   uw->next = windows;
   windows = uw;
   if (x != USDL_POS_UNDEFINED || y != USDL_POS_UNDEFINED)
      SDL_SetWindowPosition(uw->win,
         x == USDL_POS_UNDEFINED ? (int)SDL_WINDOWPOS_UNDEFINED : x,
         y == USDL_POS_UNDEFINED ? (int)SDL_WINDOWPOS_UNDEFINED : y);
   if (!(flags & USDL_HIDDEN)) {
      SDL_ShowWindow(uw->win);
      /*
       * The frame is known once the window is shown: move it so that
       * the frame, not the client area, is at the position asked for.
       */
      if (x != USDL_POS_UNDEFINED && y != USDL_POS_UNDEFINED) {
         int l, t;
         frame_offset(uw, &l, &t);
         if (l || t)
            SDL_SetWindowPosition(uw->win, x + l, y + t);
         }
      /*
       * A program started from a terminal is not the active
       * application on macOS; bring its new window to the front, as
       * a window manager does for a new X11 window.
       */
      if (!(flags & USDL_MINIMIZED))
         SDL_RaiseWindow(uw->win);
      }
   SDL_StartTextInput(uw->win);
   return uw;
}

static void close_l(struct usdlwin *uw)
{
   struct usdlwin **pp;
   int i;
   if (uw == NULL) return;
   /* drop pending events for this window */
   for (i = 0; uw->owner != NULL && i < pend_count; i++) {
      struct usdl_event *e = &pending[(pend_head + i) % PENDMAX];
      if (e->owner == uw->owner) e->type = USDL_EV_NONE;
      }
#if defined(Graphics3D) && HAVE_LIBGL
   gl_unlink_l(uw);
#endif                                  /* Graphics3D && HAVE_LIBGL */
   if (offmain()) {
      /*
       * The caller frees its window now; no more events go to it, and
       * the main thread destroys the SDL window.
       */
      SDL_ClearProperty(SDL_GetWindowProperties(uw->win), OWNER_PROP);
      uw->owner = NULL;
      uw->closing = 1;
      defer(D_CLOSE, uw, 0, 0, NULL, 0);
      return;
      }
   for (pp = &windows; *pp; pp = &(*pp)->next)
      if (*pp == uw) { *pp = uw->next; break; }
#if defined(Graphics3D) && HAVE_LIBGL
   gl_forget_l(uw);
#endif                                  /* Graphics3D && HAVE_LIBGL */
   {
   GLSAVE;
   if (uw->tex) SDL_DestroyTexture(uw->tex);
   if (uw->ren) SDL_DestroyRenderer(uw->ren);
   GLRESTORE;
   }
   SDL_ClearProperty(SDL_GetWindowProperties(uw->win), OWNER_PROP);
   SDL_DestroyWindow(uw->win);
   free(uw);
}

static void set_title_l(struct usdlwin *uw, char *title)
{
   /* window labels are Latin-1 strings; SDL wants UTF-8 */
   char buf[1024];
   unsigned char *s = (unsigned char *)title;
   int i = 0;
   if (defer(D_TITLE, uw, 0, 0, title, -1)) return;
   for (; *s && i < (int)sizeof(buf) - 3; s++) {
      if (*s < 0x80) buf[i++] = *s;
      else {
         buf[i++] = 0xC0 | (*s >> 6);
         buf[i++] = 0x80 | (*s & 0x3F);
         }
      }
   buf[i] = '\0';
   SDL_SetWindowTitle(uw->win, buf);
}

/*
 * Use the pixels of a canvas as the window's icon (on macOS, the
 * application's Dock icon).
 */
static void set_icon_l(struct usdlwin *uw, struct ucanvas *c)
{
   SDL_Surface *s;
   if (uw == NULL || c == NULL || offmain()) return;
   s = SDL_CreateSurfaceFrom(c->pw, c->ph, SDL_PIXELFORMAT_XRGB8888,
                             c->px, c->pw * 4);
   if (s == NULL) return;
   SDL_SetWindowIcon(uw->win, s);
   SDL_DestroySurface(s);
}

/*
 * pos is the corner of the window's frame, as on X11 and Windows; SDL
 * places and reports the corner of the client area, inside the frame.
 * Where the frame is not known (no window manager, or it is not yet
 * mapped), the two are the same.
 */
static void frame_offset(struct usdlwin *uw, int *left, int *top)
{
   *left = *top = 0;
   if (!SDL_GetWindowBordersSize(uw->win, top, left, NULL, NULL))
      *left = *top = 0;
}

static void set_position_l(struct usdlwin *uw, int x, int y)
{
   int l, t;
   if (defer(D_POSITION, uw, x, y, NULL, 0)) return;
   frame_offset(uw, &l, &t);
   SDL_SetWindowPosition(uw->win, x + l, y + t);
}

static void get_position_l(struct usdlwin *uw, int *x, int *y)
{
   int l, t;
   SDL_GetWindowPosition(uw->win, x, y);
   frame_offset(uw, &l, &t);
   *x -= l;
   *y -= t;
}

static void set_size_l(struct usdlwin *uw, int w, int h)
{
   if (defer(D_SIZE, uw, w, h, NULL, 0)) return;
   SDL_SetWindowSize(uw->win, w < 1 ? 1 : w, h < 1 ? 1 : h);
   uw->redraw = 1;
}

static void get_size_l(struct usdlwin *uw, int *w, int *h)
{
   SDL_GetWindowSize(uw->win, w, h);
}

static void set_resizable_l(struct usdlwin *uw, int on)
{
   if (defer(D_RESIZABLE, uw, on, 0, NULL, 0)) return;
   SDL_SetWindowResizable(uw->win, on ? true : false);
}

static void set_min_size_l(struct usdlwin *uw, int w, int h)
{
   if (defer(D_MINSIZE, uw, w, h, NULL, 0)) return;
   SDL_SetWindowMinimumSize(uw->win, w, h);
}

static void set_fullscreen_l(struct usdlwin *uw, int on)
{
   if (defer(D_FULLSCREEN, uw, on, 0, NULL, 0)) return;
   SDL_SetWindowFullscreen(uw->win, on ? true : false);
}

static void show_l(struct usdlwin *uw)
{
   if (defer(D_SHOW, uw, 0, 0, NULL, 0)) return;
   SDL_ShowWindow(uw->win);
   uw->redraw = 1;
}

static void hide_l(struct usdlwin *uw)
{
   if (defer(D_HIDE, uw, 0, 0, NULL, 0)) return;
   SDL_HideWindow(uw->win);
}

static void raise_l(struct usdlwin *uw)
{
   if (defer(D_RAISE, uw, 0, 0, NULL, 0)) return;
   SDL_RaiseWindow(uw->win);
}

static void minimize_l(struct usdlwin *uw)
{
   if (defer(D_MINIMIZE, uw, 0, 0, NULL, 0)) return;
   SDL_MinimizeWindow(uw->win);
}

static void maximize_l(struct usdlwin *uw)
{
   if (defer(D_MAXIMIZE, uw, 0, 0, NULL, 0)) return;
   SDL_MaximizeWindow(uw->win);
}

static void restore_l(struct usdlwin *uw)
{
   if (defer(D_RESTORE, uw, 0, 0, NULL, 0)) return;
   SDL_RestoreWindow(uw->win);
}

/* SyncWindow handles events, which only the main thread may do */
static void sync_l(struct usdlwin *uw)
{
   if (uw && !offmain()) SDL_SyncWindow(uw->win);
}

static int state_l(struct usdlwin *uw)
{
   SDL_WindowFlags f = SDL_GetWindowFlags(uw->win);
   if (f & SDL_WINDOW_HIDDEN)    return USDL_STATE_HIDDEN;
   if (f & SDL_WINDOW_MINIMIZED) return USDL_STATE_ICONIC;
   if (f & SDL_WINDOW_MAXIMIZED) return USDL_STATE_MAXIMIZED;
   return USDL_STATE_NORMAL;
}

/*
 * Put the canvas on screen.  Only the changed part of the canvas is
 * uploaded.  Unless force is set, presents are limited to one every
 * 30ms per window; the canvas stays dirty and a later call shows it.
 * (WFlush(), WSync() and waiting for an event force a present.)
 *
 * The canvas holds scale x scale device pixels per Unicon pixel; on a
 * high-density display they map one to one onto the window's pixels.
 */
static void present(struct usdlwin *uw, struct ucanvas *c, Uint64 now);

static void present_l(struct usdlwin *uw, struct ucanvas *c, int force)
{
   Uint64 now;

   if (uw == NULL || c == NULL || offmain()) return;
   if (!c->dirty && !uw->redraw) return;
   now = SDL_GetTicks();
   if (!force && now - uw->last_present < 30) return;
#if defined(Graphics3D) && HAVE_LIBGL
   if (uw->direct) {
      gl_present_l(uw, c);
      uw->redraw = 0;
      uw->last_present = now;
      return;
      }
#endif                                  /* Graphics3D && HAVE_LIBGL */
   present(uw, c, now);
}

static void present(struct usdlwin *uw, struct ucanvas *c, Uint64 now)
{
   int ww, wh, ow, oh, vw, vh, s = c->scale;
   SDL_FRect src, dst;
   GLSAVE;

   if (uw->tex == NULL || uw->tw != c->pw || uw->th != c->ph) {
      if (uw->tex) SDL_DestroyTexture(uw->tex);
      uw->tex = SDL_CreateTexture(uw->ren, SDL_PIXELFORMAT_XRGB8888,
                                  SDL_TEXTUREACCESS_STREAMING, c->pw, c->ph);
      if (uw->tex == NULL) {
         GLRESTORE;
         return;
         }
      SDL_SetTextureScaleMode(uw->tex, (s > 1) ? SDL_SCALEMODE_LINEAR :
                                                 SDL_SCALEMODE_NEAREST);
      uw->tw = c->pw;
      uw->th = c->ph;
      SDL_UpdateTexture(uw->tex, NULL, c->px, c->pw * 4);
      }
   else if (c->dirty) {
      SDL_Rect d;
      int x0 = c->dx0 < 0 ? 0 : c->dx0, y0 = c->dy0 < 0 ? 0 : c->dy0;
      int x1 = c->dx1 >= c->width ? c->width - 1 : c->dx1;
      int y1 = c->dy1 >= c->height ? c->height - 1 : c->dy1;
      if (x0 <= x1 && y0 <= y1) {
         d.x = x0 * s; d.y = y0 * s;
         d.w = (x1 - x0 + 1) * s; d.h = (y1 - y0 + 1) * s;
         SDL_UpdateTexture(uw->tex, &d,
                           c->px + (long)d.y * c->pw + d.x, c->pw * 4);
         }
      }
   c->dirty = 0;

   /* the visible part of the canvas, in Unicon pixels */
   SDL_GetWindowSize(uw->win, &ww, &wh);
   if (!SDL_GetCurrentRenderOutputSize(uw->ren, &ow, &oh)) {
      ow = ww; oh = wh;
      }
   vw = ww < c->width ? ww : c->width;
   vh = wh < c->height ? wh : c->height;
   src.x = 0; src.y = 0;
   src.w = (float)(vw * s); src.h = (float)(vh * s);
   dst.x = 0; dst.y = 0;
   dst.w = (float)vw * ow / (ww > 0 ? ww : 1);
   dst.h = (float)vh * oh / (wh > 0 ? wh : 1);
   SDL_SetRenderDrawColor(uw->ren, 0, 0, 0, 255);
   SDL_RenderClear(uw->ren);
   SDL_RenderTexture(uw->ren, uw->tex, &src, &dst);
   SDL_RenderPresent(uw->ren);
   GLRESTORE;
   uw->redraw = 0;
   uw->last_present = now;
}

/*
 * Cursors.  SDL has one cursor for the application, so the cursor of the
 * window under the pointer is installed when the pointer enters it.
 */
static SDL_Cursor *cursors[12];

static void install_cursor(int shape)
{
   static SDL_SystemCursor map[12] = {
      SDL_SYSTEM_CURSOR_DEFAULT, SDL_SYSTEM_CURSOR_TEXT,
      SDL_SYSTEM_CURSOR_WAIT, SDL_SYSTEM_CURSOR_CROSSHAIR,
      SDL_SYSTEM_CURSOR_PROGRESS, SDL_SYSTEM_CURSOR_NWSE_RESIZE,
      SDL_SYSTEM_CURSOR_NESW_RESIZE, SDL_SYSTEM_CURSOR_EW_RESIZE,
      SDL_SYSTEM_CURSOR_NS_RESIZE, SDL_SYSTEM_CURSOR_MOVE,
      SDL_SYSTEM_CURSOR_NOT_ALLOWED, SDL_SYSTEM_CURSOR_POINTER };
   if (shape < 0 || shape >= 12) shape = 0;
   if (cursors[shape] == NULL)
      cursors[shape] = SDL_CreateSystemCursor(map[shape]);
   if (cursors[shape])
      SDL_SetCursor(cursors[shape]);
}

static void set_cursor_l(struct usdlwin *uw, int shape)
{
   if (defer(D_CURSOR, uw, shape, 0, NULL, 0)) {
      uw->cursor = shape;               /* reads back at once */
      return;
      }
   uw->cursor = shape;
   if (SDL_GetMouseFocus() == uw->win)
      install_cursor(shape);
}

static void warp_pointer_l(struct usdlwin *uw, int x, int y)
{
   if (defer(D_WARP, uw, x, y, NULL, 0)) return;
   SDL_WarpMouseInWindow(uw->win, (float)x, (float)y);
}

/* pointer position relative to the window; 0 if it is unknown */
static int pointer_l(struct usdlwin *uw, int *x, int *y)
{
   float gx, gy;
   int wx, wy;
   SDL_GetGlobalMouseState(&gx, &gy);
   SDL_GetWindowPosition(uw->win, &wx, &wy);
   *x = (int)gx - wx;
   *y = (int)gy - wy;
   return 1;
}

static void global_pointer_l(int *x, int *y)
{
   float gx = 0, gy = 0;
   if (usdl_init())
      SDL_GetGlobalMouseState(&gx, &gy);
   *x = (int)gx;
   *y = (int)gy;
}

/*
 * Clipboard text, converted between Unicon's Latin-1 and SDL's UTF-8.
 * usdl_get_clipboard returns a malloc'd string or NULL.
 */
static char *get_clipboard_l(void)
{
   char *u, *r;
   unsigned char *s;
   int i = 0;
   /* reading needs the main thread's answer, which may not come soon */
   if (!usdl_init() || offmain() || !SDL_HasClipboardText()) return NULL;
   u = SDL_GetClipboardText();
   if (u == NULL) return NULL;
   r = malloc(strlen(u) + 1);
   if (r != NULL) {
      for (s = (unsigned char *)u; *s; ) {
         if (*s < 0x80) r[i++] = *s++;
         else if ((*s & 0xE0) == 0xC0 && s[1]) {
            int cp = ((s[0] & 0x1F) << 6) | (s[1] & 0x3F);
            r[i++] = (cp < 256) ? cp : '?';
            s += 2;
            }
         else {                         /* outside Latin-1 */
            r[i++] = '?';
            s++;
            while ((*s & 0xC0) == 0x80) s++;
            }
         }
      r[i] = '\0';
      }
   SDL_free(u);
   return r;
}

static int set_clipboard_l(char *s, int len)
{
   char *u;
   int i, j = 0, ok;
   if (!usdl_init()) return 0;
   if (defer(D_CLIPBOARD, NULL, 0, 0, s, len)) return 1;
   u = malloc(2 * len + 1);
   if (u == NULL) return 0;
   for (i = 0; i < len; i++) {
      unsigned char c = s[i];
      if (c < 0x80) u[j++] = c;
      else {
         u[j++] = 0xC0 | (c >> 6);
         u[j++] = 0x80 | (c & 0x3F);
         }
      }
   u[j] = '\0';
   ok = SDL_SetClipboardText(u);
   free(u);
   return ok;
}

unsigned long usdl_ticks(void)
{
   return (unsigned long)SDL_GetTicks();
}

/*
 * ------------------------------------------------------------------
 * Event translation
 * ------------------------------------------------------------------
 */

static int mods_of(SDL_Keymod m)
{
   int r = 0;
   if (m & SDL_KMOD_SHIFT) r |= USDL_MOD_SHIFT;
   if (m & SDL_KMOD_CTRL)  r |= USDL_MOD_CTRL;
   if (m & (SDL_KMOD_ALT | SDL_KMOD_GUI)) r |= USDL_MOD_META;
   return r;
}

/*
 * Map a non-character key to its X11 keysym, which is what Unicon
 * programs (and keysyms.icn) use for "outboard" keys.  0 = not mapped.
 */
static int keysym_of(SDL_Keycode k, int shift, int numlock)
{
   if (k >= SDLK_F1 && k <= SDLK_F12) return 0xFFBE + (int)(k - SDLK_F1);
   if (k >= SDLK_F13 && k <= SDLK_F24) return 0xFFCA + (int)(k - SDLK_F13);
   /*
    * SDL3 keeps the keypad keycode (KP_8 and the rest) whether or not
    * Num Lock is on.  With Num Lock off those keys are navigation, and
    * they are not characters, so they would otherwise be dropped.
    * The values are the X11 keypad keysyms (XK_KP_Up and friends).
    * A Mac keypad has no Num Lock and always types digits, and SDL
    * never sets SDL_KMOD_NUM there.
    */
#ifdef __APPLE__
   numlock = 1;
#endif                                  /* __APPLE__ */
   if (!numlock) {
      switch (k) {
         case SDLK_KP_7:      return 0xFF95;  /* XK_KP_Home */
         case SDLK_KP_4:      return 0xFF96;  /* XK_KP_Left */
         case SDLK_KP_8:      return 0xFF97;  /* XK_KP_Up */
         case SDLK_KP_6:      return 0xFF98;  /* XK_KP_Right */
         case SDLK_KP_2:      return 0xFF99;  /* XK_KP_Down */
         case SDLK_KP_9:      return 0xFF9A;  /* XK_KP_Prior */
         case SDLK_KP_3:      return 0xFF9B;  /* XK_KP_Next */
         case SDLK_KP_1:      return 0xFF9C;  /* XK_KP_End */
         case SDLK_KP_5:      return 0xFF9D;  /* XK_KP_Begin */
         case SDLK_KP_0:      return 0xFF9E;  /* XK_KP_Insert */
         case SDLK_KP_PERIOD: return 0xFF9F;  /* XK_KP_Delete */
         default: break;
         }
      }
   switch (k) {
      case SDLK_HOME:        return 0xFF50;
      case SDLK_LEFT:        return 0xFF51;
      case SDLK_UP:          return 0xFF52;
      case SDLK_RIGHT:       return 0xFF53;
      case SDLK_DOWN:        return 0xFF54;
      case SDLK_PAGEUP:      return 0xFF55;
      case SDLK_PAGEDOWN:    return 0xFF56;
      case SDLK_END:         return 0xFF57;
      case SDLK_SELECT:      return 0xFF60;
      case SDLK_PRINTSCREEN: return 0xFF61;
      case SDLK_EXECUTE:     return 0xFF62;
      case SDLK_INSERT:      return 0xFF63;
      case SDLK_UNDO:        return 0xFF65;
      case SDLK_AGAIN:       return 0xFF66;
      case SDLK_APPLICATION: return 0xFF67;
      case SDLK_MENU:        return 0xFF67;
      case SDLK_FIND:        return 0xFF68;
      case SDLK_CANCEL:      return 0xFF69;
      case SDLK_HELP:        return 0xFF6A;
      case SDLK_PAUSE:       return 0xFF13;
      case SDLK_SCROLLLOCK:  return 0xFF14;
      case SDLK_SYSREQ:      return 0xFF15;
      case SDLK_TAB:         return shift ? 0xFE20 : 0;  /* ISO_Left_Tab */
      default:               return 0;
      }
}

static int is_modifier(SDL_Keycode k)
{
   switch (k) {
      case SDLK_LSHIFT: case SDLK_RSHIFT: case SDLK_LCTRL: case SDLK_RCTRL:
      case SDLK_LALT: case SDLK_RALT: case SDLK_LGUI: case SDLK_RGUI:
      case SDLK_CAPSLOCK: case SDLK_NUMLOCKCLEAR: case SDLK_MODE:
         return 1;
      default:
         return 0;
      }
}

static void base_event(struct usdl_event *ev, int type, struct usdlwin *uw,
                       Uint64 ts)
{
   memset(ev, 0, sizeof(*ev));
   ev->type = type;
   ev->owner = uw->owner;
   ev->time = (unsigned long)(ts / 1000000);
}

/*
 * Keys.  Characters normally arrive as text input (which knows about
 * the keyboard layout and dead keys); a key down only produces an event
 * here for keys that do not generate text: control characters, keys
 * pressed with Ctrl/Alt/Cmd, and the keys that have X11 keysyms.
 */
/*
 * Set when a key down with Alt held types a character of its own
 * (AltGr on Windows, Option on macOS): the text input event that
 * follows reports it, instead of a Meta key.
 */
static int alt_text;

/*
 * The character Alt chooses for key k, as held, when it chooses one
 * rather than acting as Meta, or 0.  On Windows that is AltGr (right Alt, which
 * Windows sends with a Ctrl); on macOS either Option key.  Elsewhere
 * AltGr is not reported as Alt, and the text input event is not held
 * back for it.
 */
static SDL_Keycode alt_types(SDL_KeyboardEvent *k)
{
#if defined(_WIN32) || defined(__APPLE__)
   SDL_Keymod lvl = k->mod & (SDL_KMOD_SHIFT | SDL_KMOD_CAPS);
   SDL_Keycode plain, alt;
#ifdef _WIN32
   if (!(k->mod & (SDL_KMOD_RALT | SDL_KMOD_MODE)) || (k->mod & SDL_KMOD_GUI))
      return 0;
#else                                   /* _WIN32 */
   if (!(k->mod & SDL_KMOD_ALT) || (k->mod & (SDL_KMOD_CTRL|SDL_KMOD_GUI)))
      return 0;
#endif                                  /* _WIN32 */
   plain = SDL_GetKeyFromScancode(k->scancode, lvl, false);
   alt = SDL_GetKeyFromScancode(k->scancode, lvl | SDL_KMOD_MODE, false);
   if (alt != plain && alt >= 0x20 && alt != 0x7F &&
       !(alt & SDLK_SCANCODE_MASK))
      return alt;
   return 0;
#else
   (void)k;
   return 0;
#endif
}

static void key_event(SDL_KeyboardEvent *k, struct usdlwin *uw, int down)
{
   struct usdl_event ev;
   int mods = mods_of(k->mod), sym, ch = -1;
   SDL_Keycode shifted;
   float fx, fy;

   if (is_modifier(k->key)) return;
   if (down)
      alt_text = 0;
   base_event(&ev, down ? USDL_EV_KEYDOWN : USDL_EV_KEYUP, uw, k->timestamp);
   ev.mods = mods;
   SDL_GetMouseState(&fx, &fy);
   ev.x = (int)fx; ev.y = (int)fy;

   sym = keysym_of(k->key, mods & USDL_MOD_SHIFT, k->mod & SDL_KMOD_NUM);
   if (sym) {
      ev.key = sym;
      push_event(&ev);
      return;
      }

   switch (k->key) {
      case SDLK_RETURN: case SDLK_KP_ENTER: ch = '\r';   break;
      case SDLK_TAB:                        ch = '\t';   break;
      case SDLK_BACKSPACE:                  ch = '\b';   break;
      case SDLK_ESCAPE:                     ch = '\033'; break;
      case SDLK_DELETE:                     ch = '\177'; break;
      default: break;
      }

   if (ch < 0 && (shifted = alt_types(k)) != 0) {
      if (down) {
         alt_text = 1;                  /* the text input event has it */
         return;
         }
      if (shifted > 0xFF || (shifted >= 0x7F && shifted < 0xA0))
         return;                        /* nothing Unicon can report */
      ev.key = (int)shifted;
      ev.mods = mods & ~(USDL_MOD_CTRL | USDL_MOD_META);
      ev.ischar = 1;
      push_event(&ev);
      return;
      }

   if (ch < 0) {
      /*
       * With key_event true SDL drops every modifier, so Shift would be
       * lost on Ctrl and Meta keys and on key releases; look the key up
       * with the modifiers that choose the character.  On a non-Latin
       * layout that gives a character Unicon cannot report, so then use
       * the Latin key SDL reports for the layout, as before.
       */
      shifted = SDL_GetKeyFromScancode(k->scancode, k->mod &
                   (SDL_KMOD_SHIFT | SDL_KMOD_CAPS | SDL_KMOD_MODE), false);
      if (!(shifted >= 0x20 && shifted < 0x7F) &&
          !(shifted >= 0xA0 && shifted <= 0xFF))
         shifted = SDL_GetKeyFromScancode(k->scancode, k->mod, true);
      if (shifted >= 0x20 && shifted < 0x7F)
         ch = (int)shifted;
      else if (shifted >= 0xA0 && shifted <= 0xFF)
         ch = (int)shifted;
      else
         return;                        /* nothing Unicon can report */
      if (down && !(mods & (USDL_MOD_CTRL | USDL_MOD_META)))
         return;                        /* the text input event has it */
      if (mods & USDL_MOD_CTRL) {
         if (ch >= 'a' && ch <= 'z') ch &= 0x1F;
         else if (ch >= '@' && ch <= '_') ch &= 0x1F;
         else if (ch == ' ') ch = 0;
         }
      }
   ev.key = ch;
   ev.ischar = 1;
   push_event(&ev);
}

static void text_event(SDL_TextInputEvent *t, struct usdlwin *uw)
{
   struct usdl_event ev;
   unsigned char *s = (unsigned char *)t->text;
   SDL_Keymod m = SDL_GetModState();
   float fx, fy;

   /*
    * Ctrl/Alt/Cmd combinations were reported by the key down event,
    * unless Alt typed a character (see alt_types()).
    */
   if ((m & (SDL_KMOD_CTRL | SDL_KMOD_ALT | SDL_KMOD_GUI)) && !alt_text)
      return;
   base_event(&ev, USDL_EV_KEYDOWN, uw, t->timestamp);
   ev.mods = mods_of(m);
   if (alt_text)                        /* Alt chose the character */
      ev.mods &= ~(USDL_MOD_CTRL | USDL_MOD_META);
   alt_text = 0;
   ev.ischar = 1;
   SDL_GetMouseState(&fx, &fy);
   ev.x = (int)fx; ev.y = (int)fy;
   while (*s) {
      int cp;
      if (*s < 0x80) { cp = *s++; }
      else if ((*s & 0xE0) == 0xC0 && s[1]) {
         cp = ((s[0] & 0x1F) << 6) | (s[1] & 0x3F);
         s += 2;
         }
      else {                            /* outside Latin-1: dropped */
         s++;
         while ((*s & 0xC0) == 0x80) s++;
         continue;
         }
      if (cp >= 256) continue;
      ev.key = cp;
      push_event(&ev);
      }
}

/*
 * Translate one SDL event, queueing zero or more Unicon-level events.
 */
static void translate(SDL_Event *e)
{
   struct usdl_event ev;
   struct usdlwin *uw;

   switch (e->type) {
   case SDL_EVENT_QUIT: {
      /* e.g. Cmd-Q on macOS: ask every window to close */
      SDL_Window **ws;
      int n, i;
      ws = SDL_GetWindows(&n);
      if (ws == NULL) return;
      for (i = 0; i < n; i++) {
         uw = SDL_GetPointerProperty(SDL_GetWindowProperties(ws[i]),
                                     OWNER_PROP, NULL);
         if (uw) {
            base_event(&ev, USDL_EV_CLOSE, uw, e->common.timestamp);
            push_event(&ev);
            }
         }
      SDL_free(ws);
      return;
      }
   case SDL_EVENT_KEY_DOWN:
   case SDL_EVENT_KEY_UP:
      if ((uw = lookup(e->key.windowID)) == NULL) return;
      key_event(&e->key, uw, e->type == SDL_EVENT_KEY_DOWN);
      return;
   case SDL_EVENT_TEXT_INPUT:
      if ((uw = lookup(e->text.windowID)) == NULL) return;
      text_event(&e->text, uw);
      return;
   case SDL_EVENT_MOUSE_BUTTON_DOWN:
   case SDL_EVENT_MOUSE_BUTTON_UP:
      if ((uw = lookup(e->button.windowID)) == NULL) return;
      if (e->button.button < 1 || e->button.button > 3) return;
      base_event(&ev, e->type == SDL_EVENT_MOUSE_BUTTON_DOWN ?
                 USDL_EV_BDOWN : USDL_EV_BUP, uw, e->button.timestamp);
      ev.button = e->button.button;
      ev.x = (int)e->button.x;
      ev.y = (int)e->button.y;
      ev.mods = mods_of(SDL_GetModState());
      push_event(&ev);
      return;
   case SDL_EVENT_MOUSE_MOTION:
      if ((uw = lookup(e->motion.windowID)) == NULL) return;
      base_event(&ev, USDL_EV_MOTION, uw, e->motion.timestamp);
      ev.x = (int)e->motion.x;
      ev.y = (int)e->motion.y;
      ev.buttons = (int)(e->motion.state & 7);
      ev.mods = mods_of(SDL_GetModState());
      push_event(&ev);
      return;
   case SDL_EVENT_MOUSE_WHEEL: {
      float dy;
      if ((uw = lookup(e->wheel.windowID)) == NULL) return;
      dy = e->wheel.y;
      if (e->wheel.direction == SDL_MOUSEWHEEL_FLIPPED) dy = -dy;
      uw->wheel += dy;
      while (uw->wheel >= 1.0f || uw->wheel <= -1.0f) {
         base_event(&ev, USDL_EV_WHEEL, uw, e->wheel.timestamp);
         ev.wheel = (uw->wheel > 0) ? 1 : -1;
         uw->wheel -= (float)ev.wheel;
         ev.x = (int)e->wheel.mouse_x;
         ev.y = (int)e->wheel.mouse_y;
         ev.mods = mods_of(SDL_GetModState());
         push_event(&ev);
         }
      return;
      }
   case SDL_EVENT_WINDOW_RESIZED:
      if ((uw = lookup(e->window.windowID)) == NULL) return;
      uw->redraw = 1;
      base_event(&ev, USDL_EV_RESIZE, uw, e->window.timestamp);
      ev.w = e->window.data1;
      ev.h = e->window.data2;
      push_event(&ev);
      return;
   case SDL_EVENT_WINDOW_MOVED:
      if ((uw = lookup(e->window.windowID)) == NULL) return;
      base_event(&ev, USDL_EV_MOVE, uw, e->window.timestamp);
      {
      int l, t;
      frame_offset(uw, &l, &t);
      ev.x = e->window.data1 - l;
      ev.y = e->window.data2 - t;
      }
      push_event(&ev);
      return;
   case SDL_EVENT_WINDOW_CLOSE_REQUESTED:
      if ((uw = lookup(e->window.windowID)) == NULL) return;
      base_event(&ev, USDL_EV_CLOSE, uw, e->window.timestamp);
      push_event(&ev);
      return;
   case SDL_EVENT_WINDOW_EXPOSED:
   case SDL_EVENT_WINDOW_PIXEL_SIZE_CHANGED:
      if ((uw = lookup(e->window.windowID)) == NULL) return;
      uw->redraw = 1;
      base_event(&ev, USDL_EV_EXPOSE, uw, e->window.timestamp);
      push_event(&ev);
      return;
   case SDL_EVENT_WINDOW_SHOWN:
   case SDL_EVENT_WINDOW_HIDDEN:
   case SDL_EVENT_WINDOW_MINIMIZED:
   case SDL_EVENT_WINDOW_MAXIMIZED:
   case SDL_EVENT_WINDOW_RESTORED:
      if ((uw = lookup(e->window.windowID)) == NULL) return;
      uw->redraw = 1;
      base_event(&ev, USDL_EV_STATE, uw, e->window.timestamp);
      push_event(&ev);
      return;
   case SDL_EVENT_WINDOW_MOUSE_ENTER:
      if ((uw = lookup(e->window.windowID)) == NULL) return;
      install_cursor(uw->cursor);
      return;
   default:
      return;
      }
}

/*
 * Return the next translated event without blocking; 0 if none.
 */
static int poll_l(struct usdl_event *ev)
{
   SDL_Event e;
   if (!sdl_ready || offmain()) return 0;
   for (;;) {
      while (pop_event(ev))
         if (ev->type != USDL_EV_NONE) return 1;
      if (!SDL_PollEvent(&e)) return 0;
      translate(&e);
      }
}

/*
 * Wait up to timeout_ms (forever if negative) for an event.
 */
int usdl_wait(struct usdl_event *ev, int timeout_ms)
{
   SDL_Event e;
   Uint64 deadline = SDL_GetTicks() + (timeout_ms < 0 ? 0 : timeout_ms);
   int got;
   if (!sdl_ready) return 0;
   if (offmain()) {                     /* the main thread gets events */
      SDL_Delay((timeout_ms < 0 || timeout_ms > 10) ? 10 : timeout_ms);
      return 0;
      }
   LOCK();
   for (;;) {
      Sint32 left;
      while (pop_event(ev))
         if (ev->type != USDL_EV_NONE) {
            UNLOCK();
            return 1;
            }
      if (timeout_ms < 0)
         left = -1;
      else {
         Uint64 now = SDL_GetTicks();
         if (now >= deadline) {
            UNLOCK();
            return 0;
            }
         left = (Sint32)(deadline - now);
         }
      /* other threads may draw while this one waits */
      UNLOCK();
      got = SDL_WaitEventTimeout(&e, left);
      LOCK();
      if (!got) {
         if (timeout_ms >= 0) {
            UNLOCK();
            return 0;
            }
         continue;
         }
      translate(&e);
      }
}

#if defined(Graphics3D) && HAVE_LIBGL
/*
 * ------------------------------------------------------------------
 * OpenGL for 3D windows
 * ------------------------------------------------------------------
 *
 * Each 3D window has its own OpenGL context, which renders into a
 * framebuffer object the size of the window.  A finished frame is read
 * back into the window's canvas and shown like 2D drawing, so 3D windows,
 * hidden 3D windows and 3D subwindows all work the same way, and Pixel(),
 * WriteImage() and CopyArea() see what was drawn.  The contexts are made
 * against one hidden window and share their textures.
 *
 * An on-screen 3D window is an OpenGL window (see open_l), and its
 * context is current on it.  A finished frame is copied straight to the
 * window (gl_swap_l), and read back into the canvas only when something
 * needs the canvas: until then the frame is stale.  The canvas, with 2D
 * drawing over the frame or subwindows, is shown with a context of its
 * own, glshow, on the main thread: it is uploaded to a texture and
 * copied to the window.  Frames are read with glread, which stays on
 * glwin, so any thread may use it under the lock (macOS moves a context
 * between views only on the main thread).
 */
#include <SDL3/SDL_opengl.h>

struct usdlgl {
   SDL_GLContext ctx;
   GLuint fbo, color, depth;            /* framebuffer and its storage */
   int w, h;
   unsigned int *buf;                   /* read-back buffer */
   struct usdlwin *uw;                  /* its OpenGL window, if any */
   int stale;                           /* the canvas lags the frame */
   };

static SDL_GLContext glroot;            /* never deleted; others share it */
static SDL_GLContext glshow;            /* shows canvases; shares too */
static GLuint glshowfbo;                /* glshow's framebuffer */
static SDL_GLContext glread;            /* reads frames, on glwin only */
static GLuint glreadfbo;                /* glread's framebuffer */
static int glcount;                     /* contexts of 3D windows */

/*
 * The core profile versions to ask for (config.h).  The root context
 * gets the first one there is, and the window contexts, which share
 * with it, the same.
 */
static int glversions[][2] = { U3D_COREVERSIONS };
#define NGLVERSIONS ((int)(sizeof(glversions) / sizeof(glversions[0])))
static int glversion;                   /* index of the root's version */

/* the window g's context is made current on */
static SDL_Window *gl_target(struct usdlgl *g)
{
   return (g->uw && !offmain()) ? g->uw->win : glwin;
}

static PFNGLGENFRAMEBUFFERSPROC          gl_GenFramebuffers;
static PFNGLDELETEFRAMEBUFFERSPROC       gl_DeleteFramebuffers;
static PFNGLBINDFRAMEBUFFERPROC          gl_BindFramebuffer;
static PFNGLGENRENDERBUFFERSPROC         gl_GenRenderbuffers;
static PFNGLDELETERENDERBUFFERSPROC      gl_DeleteRenderbuffers;
static PFNGLBINDRENDERBUFFERPROC         gl_BindRenderbuffer;
static PFNGLRENDERBUFFERSTORAGEPROC      gl_RenderbufferStorage;
static PFNGLFRAMEBUFFERRENDERBUFFERPROC  gl_FramebufferRenderbuffer;
static PFNGLCHECKFRAMEBUFFERSTATUSPROC   gl_CheckFramebufferStatus;
static PFNGLBLITFRAMEBUFFERPROC          gl_BlitFramebuffer;
static PFNGLFRAMEBUFFERTEXTURE2DPROC     gl_FramebufferTexture2D;

/* a framebuffer object function: the OpenGL 3.0 name, else the EXT one */
static SDL_FunctionPointer glproc(const char *core)
{
   char ext[64];
   SDL_FunctionPointer f = SDL_GL_GetProcAddress(core);
   if (f == NULL) {
      snprintf(ext, sizeof(ext), "%sEXT", core);
      f = SDL_GL_GetProcAddress(ext);
      }
   return f;
}

/*
 * The attributes of the contexts made from here on: a core profile for
 * the shader-based renderer (macOS has it only as 4.1, forward
 * compatible), or else the fixed-function pipeline of a compatibility
 * (macOS: legacy) context.  They are set before every context is made,
 * since SDL's own renderers change them.
 */
static void glattributes(int core)
{
   SDL_GL_ResetAttributes();
   if (core) {
      SDL_GL_SetAttribute(SDL_GL_CONTEXT_PROFILE_MASK,
                          SDL_GL_CONTEXT_PROFILE_CORE);
      SDL_GL_SetAttribute(SDL_GL_CONTEXT_MAJOR_VERSION,
                          glversions[glversion][0]);
      SDL_GL_SetAttribute(SDL_GL_CONTEXT_MINOR_VERSION,
                          glversions[glversion][1]);
#ifdef __APPLE__
      SDL_GL_SetAttribute(SDL_GL_CONTEXT_FLAGS,
                          SDL_GL_CONTEXT_FORWARD_COMPATIBLE_FLAG);
#endif                                  /* __APPLE__ */
      }
   else
      SDL_GL_SetAttribute(SDL_GL_CONTEXT_PROFILE_MASK,
                          SDL_GL_CONTEXT_PROFILE_COMPATIBILITY);
}

/* drop the root context, the direct-mode contexts and the hidden window */
static void glshutdown(void)
{
   if (gl_DeleteFramebuffers && glwin) {
      if (glread && SDL_GL_MakeCurrent(glwin, glread)) {
         if (glreadfbo)
            gl_DeleteFramebuffers(1, &glreadfbo);
         }
      if (glshow && SDL_GL_MakeCurrent(glwin, glshow)) {
         if (glshowfbo)
            gl_DeleteFramebuffers(1, &glshowfbo);
         }
      SDL_GL_MakeCurrent(glwin, NULL);
      }
   if (glread) SDL_GL_DestroyContext(glread);
   if (glshow) SDL_GL_DestroyContext(glshow);
   glread = glshow = NULL;
   glreadfbo = glshowfbo = 0;
   gldirect = 0;
   if (glroot) SDL_GL_DestroyContext(glroot);
   glroot = NULL;
   if (glwin) SDL_DestroyWindow(glwin);
   glwin = NULL;
   glcore = 0;
}

/*
 * Make the hidden window and the root context, a core profile one if
 * that is asked for and there is one to be had.
 */
static int glsetup(int core)
{
   char *e;

   if (glwin) return 1;
   if (!usdl_init()) return 0;
   if (offmain()) {
      snprintf(errbuf, sizeof(errbuf),
               "3D windows can only be opened by the main thread");
      return 0;
      }
   glattributes(core);
   glwin = SDL_CreateWindow("Unicon 3D", 16, 16,
                            SDL_WINDOW_OPENGL | SDL_WINDOW_HIDDEN);
   if (glwin == NULL) {
      snprintf(errbuf, sizeof(errbuf), "OpenGL: %s", SDL_GetError());
      return 0;
      }
   glversion = 0;
   glroot = SDL_GL_CreateContext(glwin);
   /* no such version: try the next older one */
   while (core && glroot == NULL && glversion + 1 < NGLVERSIONS) {
      glversion++;
      glattributes(core);
      glroot = SDL_GL_CreateContext(glwin);
      }
   if (glroot != NULL)
      glcore = core;
   else if (core) {
      glattributes(0);
      glroot = SDL_GL_CreateContext(glwin);
      }
   if (glroot == NULL) {
      snprintf(errbuf, sizeof(errbuf), "OpenGL: %s", SDL_GetError());
      glshutdown();
      return 0;
      }
   gl_GenFramebuffers = (PFNGLGENFRAMEBUFFERSPROC)glproc("glGenFramebuffers");
   gl_DeleteFramebuffers =
      (PFNGLDELETEFRAMEBUFFERSPROC)glproc("glDeleteFramebuffers");
   gl_BindFramebuffer = (PFNGLBINDFRAMEBUFFERPROC)glproc("glBindFramebuffer");
   gl_GenRenderbuffers =
      (PFNGLGENRENDERBUFFERSPROC)glproc("glGenRenderbuffers");
   gl_DeleteRenderbuffers =
      (PFNGLDELETERENDERBUFFERSPROC)glproc("glDeleteRenderbuffers");
   gl_BindRenderbuffer =
      (PFNGLBINDRENDERBUFFERPROC)glproc("glBindRenderbuffer");
   gl_RenderbufferStorage =
      (PFNGLRENDERBUFFERSTORAGEPROC)glproc("glRenderbufferStorage");
   gl_FramebufferRenderbuffer =
      (PFNGLFRAMEBUFFERRENDERBUFFERPROC)glproc("glFramebufferRenderbuffer");
   gl_CheckFramebufferStatus =
      (PFNGLCHECKFRAMEBUFFERSTATUSPROC)glproc("glCheckFramebufferStatus");
   if (!gl_GenFramebuffers || !gl_DeleteFramebuffers || !gl_BindFramebuffer ||
       !gl_GenRenderbuffers || !gl_DeleteRenderbuffers ||
       !gl_BindRenderbuffer || !gl_RenderbufferStorage ||
       !gl_FramebufferRenderbuffer || !gl_CheckFramebufferStatus) {
      snprintf(errbuf, sizeof(errbuf),
               "OpenGL has no framebuffer objects (version %s)",
               (char *)glGetString(GL_VERSION));
      glshutdown();
      return 0;
      }
   /*
    * On-screen 3D windows are OpenGL windows unless UNICON_GLDIRECT=0
    * or OpenGL cannot copy between framebuffers.
    */
   gl_BlitFramebuffer =
      (PFNGLBLITFRAMEBUFFERPROC)glproc("glBlitFramebuffer");
   gl_FramebufferTexture2D =
      (PFNGLFRAMEBUFFERTEXTURE2DPROC)glproc("glFramebufferTexture2D");
   e = getenv("UNICON_GLDIRECT");
   if (gl_BlitFramebuffer && gl_FramebufferTexture2D &&
       !(e && *e == '0')) {
      SDL_GL_MakeCurrent(glwin, glroot);
      glattributes(glcore);
      SDL_GL_SetAttribute(SDL_GL_SHARE_WITH_CURRENT_CONTEXT, 1);
      glshow = SDL_GL_CreateContext(glwin);
      SDL_GL_MakeCurrent(glwin, glroot);
      glattributes(glcore);
      SDL_GL_SetAttribute(SDL_GL_SHARE_WITH_CURRENT_CONTEXT, 1);
      glread = SDL_GL_CreateContext(glwin);
      SDL_GL_SetAttribute(SDL_GL_SHARE_WITH_CURRENT_CONTEXT, 0);
      if (glshow && glread && SDL_GL_MakeCurrent(glwin, glread)) {
         gl_GenFramebuffers(1, &glreadfbo);
         if (glreadfbo && SDL_GL_MakeCurrent(glwin, glshow)) {
            gl_GenFramebuffers(1, &glshowfbo);
            if (glshowfbo)
               gldirect = 1;
            }
         }
      /*
       * Both contexts and both framebuffers, or none.  A half-built
       * pair would leak for the life of the process, and frames would
       * fall back to being read into the canvas.
       */
      if (!gldirect) {
         if (glread && SDL_GL_MakeCurrent(glwin, glread)) {
            if (glreadfbo)
               gl_DeleteFramebuffers(1, &glreadfbo);
            }
         if (glshow && SDL_GL_MakeCurrent(glwin, glshow)) {
            if (glshowfbo)
               gl_DeleteFramebuffers(1, &glshowfbo);
            }
         SDL_GL_MakeCurrent(glwin, glroot);
         if (glread)
            SDL_GL_DestroyContext(glread);
         if (glshow)
            SDL_GL_DestroyContext(glshow);
         glread = glshow = NULL;
         glreadfbo = glshowfbo = 0;
         }
      SDL_GL_MakeCurrent(glwin, glroot);
      }
   return 1;
}

/*
 * The renderer of 3D windows is chosen before the first of them opens:
 * with core nonzero, their contexts are to have a core profile.  Returns
 * 2 if they do, 1 if they are compatibility contexts, 0 if there is no
 * OpenGL.  A root context that no window uses yet is replaced if it is
 * not of the kind asked for.
 */
static int gl_setup_l(int core)
{
   if (glwin && glcount == 0 && !offmain() && (core != 0) != glcore)
      glshutdown();
   if (!glsetup(core)) return 0;
   if (SDL_GL_GetCurrentContext() == NULL)
      SDL_GL_MakeCurrent(glwin, glroot);
   return glcore ? 2 : 1;
}

/*
 * UNICON_VSYNC=1 waits for the display's refresh at each frame, 0 does
 * not, -1 waits unless the frame is late; unset, the driver's setting
 * holds, as for an X11 build.  Some drivers keep the setting per context,
 * so it is set for each context current on a window.
 */
static void gl_vsync(void)
{
   char *e;
   if ((e = getenv("UNICON_VSYNC")) != NULL && *e) {
      int n = atoi(e);
      if (!SDL_GL_SetSwapInterval(n) && n < 0)
         SDL_GL_SetSwapInterval(1);
      }
}

/*
 * Can uw, a new OpenGL window, show frames?  The contexts were made for
 * glwin; glshow stands for them all.
 */
static int gl_window_l(struct usdlwin *uw)
{
   int ok;
   GLSAVE;
   ok = SDL_GL_MakeCurrent(uw->win, glshow);
   if (ok) gl_vsync();
   GLRESTORE;
   if (!ok) return 0;
   uw->direct = 1;
   uw->glfull = 1;
   return 1;
}

/*
 * Let g draw for uw, an OpenGL window: its context is current on uw.
 */
static int gl_attach_l(struct usdlgl *g, struct usdlwin *uw)
{
   if (g == NULL || uw == NULL || !uw->direct || offmain()) return 0;
   if (!SDL_GL_MakeCurrent(uw->win, g->ctx)) {
      SDL_GL_MakeCurrent(glwin, g->ctx);
      return 0;
      }
   if (g->uw) g->uw->gl = NULL;
   if (uw->gl) uw->gl->uw = NULL;
   g->uw = uw;
   uw->gl = g;
   uw->glfull = 1;
   gl_BindFramebuffer(GL_FRAMEBUFFER, g->fbo);
   gl_vsync();
   return 1;
}

/*
 * uw is closing: its context goes back to glwin.  A context current
 * on it in this thread moves to glwin too.
 */
static void gl_unlink_l(struct usdlwin *uw)
{
   SDL_GLContext cur;
   if (uw->gl) {
      uw->gl->uw = NULL;
      uw->gl = NULL;
      }
   if (uw->direct && SDL_GL_GetCurrentWindow() == uw->win &&
       (cur = SDL_GL_GetCurrentContext()) != NULL)
      SDL_GL_MakeCurrent(glwin, cur);
}

/* drop what showing uw needed; the main thread, before uw is destroyed */
static void gl_forget_l(struct usdlwin *uw)
{
   if (!uw->direct || uw->gltex == 0) return;
   {
   GLSAVE;
   if (SDL_GL_MakeCurrent(glwin, glread)) {
      gl_BindFramebuffer(GL_FRAMEBUFFER, glreadfbo);
      glDeleteTextures(1, &uw->gltex);
      }
   GLRESTORE;
   }
   uw->gltex = 0;
}

/*
 * Copy the top left of the read framebuffer, fw x fh device pixels at s
 * per Unicon pixel, to the top left of uw's window and show it.  With
 * flip, the framebuffer's rows go top down (a canvas).
 */
static void gl_blit_l(struct usdlwin *uw, int fw, int fh, int s, int flip)
{
   int ww, wh, ow, oh, vw, vh, sw, sh, dw, dh;
   GLfloat cc[4];
   GLboolean cm[4];

   SDL_GetWindowSize(uw->win, &ww, &wh);
   if (!SDL_GetWindowSizeInPixels(uw->win, &ow, &oh)) {
      ow = ww; oh = wh;
      }
   if (ww < 1) ww = 1;
   if (wh < 1) wh = 1;
   vw = ww < fw / s ? ww : fw / s;
   vh = wh < fh / s ? wh : fh / s;
   sw = vw * s;
   sh = vh * s;
   dw = vw * ow / ww;
   dh = vh * oh / wh;
   gl_BindFramebuffer(GL_DRAW_FRAMEBUFFER, 0);
   glGetFloatv(GL_COLOR_CLEAR_VALUE, cc);
   glGetBooleanv(GL_COLOR_WRITEMASK, cm);
   glClearColor(0, 0, 0, 1);
   if (dw < ow || dh < oh) {            /* black where nothing is shown */
      glColorMask(GL_TRUE, GL_TRUE, GL_TRUE, GL_TRUE);
      glClear(GL_COLOR_BUFFER_BIT);
      }
   if (flip)
      gl_BlitFramebuffer(0, sh, sw, 0, 0, oh - dh, dw, oh, GL_COLOR_BUFFER_BIT,
                         (sw == dw && sh == dh) ? GL_NEAREST : GL_LINEAR);
   else
      gl_BlitFramebuffer(0, fh - sh, sw, fh, 0, oh - dh, dw, oh,
                         GL_COLOR_BUFFER_BIT,
                         (sw == dw && sh == dh) ? GL_NEAREST : GL_LINEAR);
   /* opaque, should the window have alpha a compositor would use */
   glColorMask(GL_FALSE, GL_FALSE, GL_FALSE, GL_TRUE);
   glClear(GL_COLOR_BUFFER_BIT);
   glColorMask(cm[0], cm[1], cm[2], cm[3]);
   glClearColor(cc[0], cc[1], cc[2], cc[3]);
   SDL_GL_SwapWindow(uw->win);
}

/*
 * Show canvas c in OpenGL window uw: upload what changed, then copy it.
 */
static void gl_present_l(struct usdlwin *uw, struct ucanvas *c)
{
   int s = c->scale;
   GLSAVE;

   if (!SDL_GL_MakeCurrent(uw->win, glshow)) {
      GLRESTORE;
      return;
      }
   gl_BindFramebuffer(GL_FRAMEBUFFER, glshowfbo);
   if (uw->gl && uw->gl->stale) {
      /* the window shows the frame, not the canvas: show it again */
      struct usdlgl *g = uw->gl;
      gl_FramebufferRenderbuffer(GL_FRAMEBUFFER, GL_COLOR_ATTACHMENT0,
                                 GL_RENDERBUFFER, g->color);
      gl_blit_l(uw, g->w, g->h, uc_get_scale(), 0);
      /* blit left the window bound; detach from glshow's framebuffer */
      gl_BindFramebuffer(GL_FRAMEBUFFER, glshowfbo);
      gl_FramebufferRenderbuffer(GL_FRAMEBUFFER, GL_COLOR_ATTACHMENT0,
                                 GL_RENDERBUFFER, 0);
      c->dirty = 0;
      GLRESTORE;
      return;
      }
   if (uw->gltex == 0)
      glGenTextures(1, &uw->gltex);
   glBindTexture(GL_TEXTURE_2D, uw->gltex);
   glPixelStorei(GL_UNPACK_ALIGNMENT, 4);
   glPixelStorei(GL_UNPACK_ROW_LENGTH, c->pw);
   if (uw->gltw != c->pw || uw->glth != c->ph) {
      glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, GL_NEAREST);
      glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, GL_NEAREST);
      glTexImage2D(GL_TEXTURE_2D, 0, GL_RGBA8, c->pw, c->ph, 0, GL_BGRA,
                   GL_UNSIGNED_INT_8_8_8_8_REV, c->px);
      uw->gltw = c->pw;
      uw->glth = c->ph;
      }
   else if (uw->glfull)
      glTexSubImage2D(GL_TEXTURE_2D, 0, 0, 0, c->pw, c->ph, GL_BGRA,
                      GL_UNSIGNED_INT_8_8_8_8_REV, c->px);
   else if (c->dirty) {
      int x0 = c->dx0 < 0 ? 0 : c->dx0, y0 = c->dy0 < 0 ? 0 : c->dy0;
      int x1 = c->dx1 >= c->width ? c->width - 1 : c->dx1;
      int y1 = c->dy1 >= c->height ? c->height - 1 : c->dy1;
      if (x0 <= x1 && y0 <= y1)
         glTexSubImage2D(GL_TEXTURE_2D, 0, x0 * s, y0 * s,
                         (x1 - x0 + 1) * s, (y1 - y0 + 1) * s, GL_BGRA,
                         GL_UNSIGNED_INT_8_8_8_8_REV,
                         c->px + (long)y0 * s * c->pw + x0 * s);
      }
   c->dirty = 0;
   uw->glfull = 0;
   glBindTexture(GL_TEXTURE_2D, 0);
   gl_FramebufferTexture2D(GL_FRAMEBUFFER, GL_COLOR_ATTACHMENT0,
                           GL_TEXTURE_2D, uw->gltex, 0);
   gl_blit_l(uw, c->pw, c->ph, s, 1);
   GLRESTORE;
}

static struct usdlgl *gl_open_l(void)
{
   struct usdlgl *g;

   if (!glsetup(0)) return NULL;
   if (offmain()) {                     /* glsetup() refuses only once */
      snprintf(errbuf, sizeof(errbuf),
               "3D windows can only be opened by the main thread");
      return NULL;
      }
   if ((g = calloc(1, sizeof(struct usdlgl))) == NULL) {
      snprintf(errbuf, sizeof(errbuf), "out of memory");
      return NULL;
      }
   SDL_GL_MakeCurrent(glwin, glroot);
   glattributes(glcore);
   SDL_GL_SetAttribute(SDL_GL_SHARE_WITH_CURRENT_CONTEXT, 1);
   g->ctx = SDL_GL_CreateContext(glwin);
   SDL_GL_SetAttribute(SDL_GL_SHARE_WITH_CURRENT_CONTEXT, 0);
   if (g->ctx == NULL || !SDL_GL_MakeCurrent(glwin, g->ctx)) {
      snprintf(errbuf, sizeof(errbuf), "OpenGL: %s", SDL_GetError());
      if (g->ctx) SDL_GL_DestroyContext(g->ctx);
      free(g);
      return NULL;
      }
   gl_GenFramebuffers(1, &g->fbo);
   gl_GenRenderbuffers(1, &g->color);
   gl_GenRenderbuffers(1, &g->depth);
   gl_BindFramebuffer(GL_FRAMEBUFFER, g->fbo);
   glcount++;
   return g;
}

/*
 * Make g's context current (in this thread) and draw into its window.
 */
static int gl_current_l(struct usdlgl *g)
{
   SDL_Window *target;
   if (g == NULL) return 0;
   target = gl_target(g);
   if ((SDL_GL_GetCurrentContext() != g->ctx ||
        SDL_GL_GetCurrentWindow() != target) &&
       !SDL_GL_MakeCurrent(target, g->ctx))
      return 0;
   gl_BindFramebuffer(GL_FRAMEBUFFER, g->fbo);
   return 1;
}

/*
 * Size the framebuffer for a w x h window (its contents are then
 * undefined): 2 if the size changed, 1 if it was already that size, 0 on
 * failure.  It has the display's resolution: scale x scale pixels per
 * Unicon pixel, as the canvas does.
 */
static int gl_size_l(struct usdlgl *g, int w, int h)
{
   unsigned int *nb;
   int s = uc_get_scale();

   if (w < 1) w = 1;
   if (h < 1) h = 1;
   w *= s;
   h *= s;
   if (!usdl_gl_current(g)) return 0;
   if (w == g->w && h == g->h) return 1;   /* already: 1; resized: 2 */
   gl_BindRenderbuffer(GL_RENDERBUFFER, g->color);
   gl_RenderbufferStorage(GL_RENDERBUFFER, GL_RGBA8, w, h);
   gl_BindRenderbuffer(GL_RENDERBUFFER, g->depth);
   gl_RenderbufferStorage(GL_RENDERBUFFER, GL_DEPTH_COMPONENT24, w, h);
   gl_BindRenderbuffer(GL_RENDERBUFFER, 0);
   gl_FramebufferRenderbuffer(GL_FRAMEBUFFER, GL_COLOR_ATTACHMENT0,
                              GL_RENDERBUFFER, g->color);
   gl_FramebufferRenderbuffer(GL_FRAMEBUFFER, GL_DEPTH_ATTACHMENT,
                              GL_RENDERBUFFER, g->depth);
   if (gl_CheckFramebufferStatus(GL_FRAMEBUFFER) != GL_FRAMEBUFFER_COMPLETE) {
      snprintf(errbuf, sizeof(errbuf), "OpenGL: incomplete framebuffer");
      return 0;
      }
   /*
    * Size the read-back buffer only once the framebuffer is good, so buf
    * always holds at least g->w x g->h pixels.  If it cannot grow, drop
    * it: gl_show_l refuses a NULL buf.
    */
   if ((nb = realloc(g->buf, (size_t)w * h * sizeof(unsigned int))) == NULL) {
      free(g->buf);
      g->buf = NULL;
      g->w = g->h = 0;
      return 0;
      }
   g->buf = nb;
   g->w = w;
   g->h = h;
   return 2;
}

/*
 * Copy the frame in the read framebuffer into canvas c at (x,y).
 */
static void gl_read_l(struct usdlgl *g, struct ucanvas *c, int x, int y)
{
   GLint align, rowlen;

   glGetIntegerv(GL_PACK_ALIGNMENT, &align);
   glGetIntegerv(GL_PACK_ROW_LENGTH, &rowlen);
   glPixelStorei(GL_PACK_ALIGNMENT, 4);
   glPixelStorei(GL_PACK_ROW_LENGTH, 0);
   glReadPixels(0, 0, g->w, g->h, GL_BGRA, GL_UNSIGNED_INT_8_8_8_8_REV, g->buf);
   glPixelStorei(GL_PACK_ALIGNMENT, align);
   glPixelStorei(GL_PACK_ROW_LENGTH, rowlen);
   if (c->scale == uc_get_scale())
      uc_put_device_rgb(c, x * c->scale, y * c->scale, g->w, g->h, g->buf,
                        g->w, 1);
   else if (uc_get_scale() == 1)
      uc_put_rgb(c, x, y, g->w, g->h, g->buf, g->w, 1);
}

/*
 * Copy the rendered frame into canvas c at (x,y).
 */
static int gl_show_l(struct usdlgl *g, struct ucanvas *c, int x, int y)
{
   if (c == NULL || g->buf == NULL || !usdl_gl_current(g)) return 0;
   gl_read_l(g, c, x, y);
   g->stale = 0;
   return 1;
}

/*
 * Bring the canvas of a window showing frames up to date.  This thread
 * may not have g's context, so glread reads the frame.  The window shows
 * the same pixels, so the canvas is not dirty.
 */
static int gl_refresh_l(struct usdlgl *g, struct ucanvas *c)
{
   int ok;
   if (c == NULL || g->buf == NULL || !g->stale) return 0;
   {
   GLSAVE;
   ok = SDL_GL_MakeCurrent(glwin, glread);
   if (ok) {
      gl_BindFramebuffer(GL_FRAMEBUFFER, glreadfbo);
      gl_FramebufferRenderbuffer(GL_FRAMEBUFFER, GL_COLOR_ATTACHMENT0,
                                 GL_RENDERBUFFER, g->color);
      gl_read_l(g, c, 0, 0);
      /* let go of g's storage, which g may delete in its own context */
      gl_FramebufferRenderbuffer(GL_FRAMEBUFFER, GL_COLOR_ATTACHMENT0,
                                 GL_RENDERBUFFER, 0);
      c->dirty = 0;
      g->stale = 0;
      }
   GLRESTORE;
   }
   return ok;
}

/*
 * Show the finished frame of g, which draws for uw, straight in uw's
 * window; 0 if that cannot be done here, and the frame must be read back.
 * g's context must be current in this thread.
 */
static int gl_swap_l(struct usdlgl *g, struct usdlwin *uw)
{
   GLboolean scissor;

   if (g == NULL || uw == NULL || g->uw != uw || !uw->direct || offmain() ||
       g->buf == NULL || SDL_GL_GetCurrentContext() != g->ctx)
      return 0;
   if (SDL_GL_GetCurrentWindow() != uw->win &&
       !SDL_GL_MakeCurrent(uw->win, g->ctx))
      return 0;
   scissor = glIsEnabled(GL_SCISSOR_TEST);
   if (scissor) glDisable(GL_SCISSOR_TEST);
   gl_BindFramebuffer(GL_READ_FRAMEBUFFER, g->fbo);
   gl_blit_l(uw, g->w, g->h, uc_get_scale(), 0);
   gl_BindFramebuffer(GL_FRAMEBUFFER, g->fbo);
   if (scissor) glEnable(GL_SCISSOR_TEST);
   g->stale = 1;
   uw->glfull = 1;                      /* the texture is old too */
   uw->redraw = 0;
   return 1;
}

/*
 * ropengl.ri's view of the framebuffer is in Unicon pixels; these scale
 * its viewport, line widths and pixel reads to the display's resolution.
 */
void usdl_gl_viewport(int x, int y, int w, int h)
{
   int s = uc_get_scale();
   glViewport(x * s, y * s, w * s, h * s);
}

/* x, y, w, h are already framebuffer pixels */
void usdl_gl_device_viewport(int x, int y, int w, int h)
{
   glViewport(x, y, w, h);
}

void usdl_gl_linewidth(double w)
{
   w *= uc_get_scale();
#ifdef __APPLE__
   /* a forward compatible context has no lines wider than 1 */
   if (glcore && w > 1.0) w = 1.0;
#endif                                  /* __APPLE__ */
   glLineWidth((GLfloat)w);
}

/*
 * An OpenGL function by name, for the shader-based renderer.  A context
 * is current whenever a 3D window exists.
 */
usdl_glproc usdl_gl_proc(const char *name)
{
   return (usdl_glproc)SDL_GL_GetProcAddress(name);
}

/* read Unicon pixels: the middle device pixel of each */
void usdl_gl_readpixels(int x, int y, int w, int h, unsigned int format,
                        unsigned int type, void *data)
{
   int s = uc_get_scale(), n, i, j, k;
   GLint align;
   unsigned char *big, *out = data;

   if (s == 1 || type != GL_UNSIGNED_BYTE ||
       (format != GL_RGB && format != GL_RGBA)) {
      glReadPixels(x, y, w, h, format, type, data);
      return;
      }
   n = (format == GL_RGBA) ? 4 : 3;
   if ((big = malloc((size_t)w * s * h * s * n)) == NULL) return;
   glGetIntegerv(GL_PACK_ALIGNMENT, &align);
   glPixelStorei(GL_PACK_ALIGNMENT, 1);
   glReadPixels(x * s, y * s, w * s, h * s, format, type, big);
   glPixelStorei(GL_PACK_ALIGNMENT, align);
   for (j = 0; j < h; j++)
      for (i = 0; i < w; i++) {
         unsigned char *p = big +
            ((size_t)(j * s + s / 2) * w * s + (size_t)i * s + s / 2) * n;
         for (k = 0; k < n; k++)
            *out++ = p[k];
         }
   free(big);
}

static void gl_close_l(struct usdlgl *g)
{
   if (g == NULL) return;
   if (g->uw) {
      g->uw->gl = NULL;
      g->uw = NULL;
      }
   if (SDL_GL_MakeCurrent(glwin, g->ctx)) {
      gl_BindFramebuffer(GL_FRAMEBUFFER, 0);
      gl_DeleteFramebuffers(1, &g->fbo);
      gl_DeleteRenderbuffers(1, &g->color);
      gl_DeleteRenderbuffers(1, &g->depth);
      }
   SDL_GL_MakeCurrent(glwin, glroot);
   SDL_GL_DestroyContext(g->ctx);
   glcount--;
   free(g->buf);
   free(g);
}

int usdl_gl_setup(int core)
{
   int r;
   LOCK();
   r = gl_setup_l(core);
   UNLOCK();
   return r;
}

/*
 * Can this thread open a 3D window?  Only the main thread can make the
 * first one where SDL wants its windows made there.
 */
int usdl_gl_ready(void)
{
   int r;
   LOCK();
   r = glwin != NULL || !offmain();
   UNLOCK();
   return r;
}

struct usdlgl *usdl_gl_open(void)
{
   struct usdlgl *r;
   LOCK();
   r = gl_open_l();
   UNLOCK();
   return r;
}

int usdl_gl_current(struct usdlgl *g)
{
   int r;
   LOCK();
   r = gl_current_l(g);
   UNLOCK();
   return r;
}

int usdl_gl_size(struct usdlgl *g, int w, int h)
{
   int r;
   LOCK();
   r = gl_size_l(g, w, h);
   UNLOCK();
   return r;
}

int usdl_gl_show(struct usdlgl *g, struct ucanvas *c, int x, int y)
{
   int r;
   LOCK();
   r = gl_show_l(g, c, x, y);
   UNLOCK();
   return r;
}

int usdl_gl_swap(struct usdlgl *g, struct usdlwin *win)
{
   int r = 0;
   LOCK();
   if (is_open(win))
      r = gl_swap_l(g, win);
   UNLOCK();
   return r;
}

int usdl_gl_stale(struct usdlgl *g)
{
   return g != NULL && g->stale;
}

int usdl_gl_refresh(struct usdlgl *g, struct ucanvas *c)
{
   int r;
   LOCK();
   r = g && gl_refresh_l(g, c);
   UNLOCK();
   return r;
}

int usdl_gl_attach(struct usdlgl *g, struct usdlwin *win)
{
   int r = 0;
   LOCK();
   if (is_open(win))
      r = gl_attach_l(g, win);
   UNLOCK();
   return r;
}

void usdl_gl_close(struct usdlgl *g)
{
   LOCK();
   gl_close_l(g);
   UNLOCK();
}
#endif                                  /* Graphics3D && HAVE_LIBGL */

/*
 * ------------------------------------------------------------------
 * The entry points.  Unicon threads may use windows concurrently, so
 * each takes one (recursive) lock around its use of SDL and of this
 * file's state.  A thread may still hold a window another thread has
 * just closed (and freed): such a call does nothing (and leaves its
 * result arguments alone).
 * ------------------------------------------------------------------
 */

int usdl_init(void)
{
   int r;
   LOCK();
   r = init_l();
   UNLOCK();
   return r;
}

void usdl_display_size(int *w, int *h)
{
   LOCK();
   display_size_l(w, h);
   UNLOCK();
}

struct usdlwin *usdl_open(char *title, int x, int y, int w, int h, int flags, void *owner)
{
   struct usdlwin *r;
   LOCK();
   r = open_l(title, x, y, w, h, flags, owner);
   UNLOCK();
   return r;
}

void usdl_close(struct usdlwin *win)
{
   LOCK();
   if (is_open(win))
      close_l(win);
   UNLOCK();
}

void usdl_set_title(struct usdlwin *win, char *title)
{
   LOCK();
   if (is_open(win))
      set_title_l(win, title);
   UNLOCK();
}

void usdl_set_icon(struct usdlwin *win, struct ucanvas *c)
{
   LOCK();
   if (is_open(win))
      set_icon_l(win, c);
   UNLOCK();
}

void usdl_set_position(struct usdlwin *win, int x, int y)
{
   LOCK();
   if (is_open(win))
      set_position_l(win, x, y);
   UNLOCK();
}

void usdl_get_position(struct usdlwin *win, int *x, int *y)
{
   LOCK();
   if (is_open(win))
      get_position_l(win, x, y);
   UNLOCK();
}

void usdl_set_size(struct usdlwin *win, int w, int h)
{
   LOCK();
   if (is_open(win))
      set_size_l(win, w, h);
   UNLOCK();
}

void usdl_get_size(struct usdlwin *win, int *w, int *h)
{
   LOCK();
   if (is_open(win))
      get_size_l(win, w, h);
   UNLOCK();
}

void usdl_set_resizable(struct usdlwin *win, int on)
{
   LOCK();
   if (is_open(win))
      set_resizable_l(win, on);
   UNLOCK();
}

void usdl_set_fullscreen(struct usdlwin *win, int on)
{
   LOCK();
   if (is_open(win))
      set_fullscreen_l(win, on);
   UNLOCK();
}

void usdl_set_min_size(struct usdlwin *win, int w, int h)
{
   LOCK();
   if (is_open(win))
      set_min_size_l(win, w, h);
   UNLOCK();
}

void usdl_show(struct usdlwin *win)
{
   LOCK();
   if (is_open(win))
      show_l(win);
   UNLOCK();
}

void usdl_hide(struct usdlwin *win)
{
   LOCK();
   if (is_open(win))
      hide_l(win);
   UNLOCK();
}

void usdl_raise(struct usdlwin *win)
{
   LOCK();
   if (is_open(win))
      raise_l(win);
   UNLOCK();
}

void usdl_minimize(struct usdlwin *win)
{
   LOCK();
   if (is_open(win))
      minimize_l(win);
   UNLOCK();
}

void usdl_maximize(struct usdlwin *win)
{
   LOCK();
   if (is_open(win))
      maximize_l(win);
   UNLOCK();
}

void usdl_restore(struct usdlwin *win)
{
   LOCK();
   if (is_open(win))
      restore_l(win);
   UNLOCK();
}

int usdl_state(struct usdlwin *win)
{
   int r;
   LOCK();
   r = is_open(win) ? state_l(win) : USDL_STATE_HIDDEN;
   UNLOCK();
   return r;
}

void usdl_sync(struct usdlwin *win)
{
   LOCK();
   if (is_open(win))
      sync_l(win);
   UNLOCK();
}

void usdl_present_locked(struct usdlwin *win, struct ucanvas *c, int force)
{
   if (is_open(win))
      present_l(win, c, force);
}

void usdl_present(struct usdlwin *win, struct ucanvas *c, int force)
{
   LOCK();
   if (is_open(win))
      present_l(win, c, force);
   UNLOCK();
}

void usdl_set_cursor(struct usdlwin *win, int shape)
{
   LOCK();
   if (is_open(win))
      set_cursor_l(win, shape);
   UNLOCK();
}

void usdl_warp_pointer(struct usdlwin *win, int x, int y)
{
   LOCK();
   if (is_open(win))
      warp_pointer_l(win, x, y);
   UNLOCK();
}

int usdl_pointer(struct usdlwin *win, int *x, int *y)
{
   int r;
   LOCK();
   r = is_open(win) ? pointer_l(win, x, y) : 0;
   UNLOCK();
   return r;
}

void usdl_global_pointer(int *x, int *y)
{
   LOCK();
   global_pointer_l(x, y);
   UNLOCK();
}

char *usdl_get_clipboard(void)
{
   char *r;
   LOCK();
   r = get_clipboard_l();
   UNLOCK();
   return r;
}

int usdl_set_clipboard(char *s, int len)
{
   int r;
   LOCK();
   r = set_clipboard_l(s, len);
   UNLOCK();
   return r;
}

int usdl_poll(struct usdl_event *ev)
{
   int r;
   LOCK();
   r = poll_l(ev);
   UNLOCK();
   return r;
}

#endif                                  /* SDLGraphics */

/*
 * PlayAudio through SDL3. The window code above is the graphics backend.
 * This player is the audio option, so X11 and Windows graphics use it too.
 */
#if defined(SDLAudio)

#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <strings.h>

#include <SDL3/SDL.h>
#include "../h/usdlwin.h"

#ifdef __APPLE__
#include <AudioToolbox/MusicPlayer.h>
#include <CoreFoundation/CoreFoundation.h>
#endif
#ifdef _WIN32
#include <windows.h>                    /* mmsystem.h needs its types */
#include <mmsystem.h>
#endif

/*
 * A few playback streams, so a shot and an explosion can sound together.
 * Each stream is one clip. A stream that has not been opened, or one
 * that has finished, takes the next clip. A clip that is still playing
 * is replaced only when every slot is busy.
 *
 * audiolock covers those pointers and nothing else. It is never held
 * across an SDL call. The music callback already runs inside SDL's
 * device lock, and takes audiolock only long enough to copy samples.
 */
#define WAV_SLOTS 8
/* a slot being rebuilt; not a stream, and not free for another clip */
#define WAV_RESERVED ((SDL_AudioStream *)1)

static SDL_AudioStream *wav_slot[WAV_SLOTS];
static SDL_AudioSpec wav_spec[WAV_SLOTS];
static float wav_gain[WAV_SLOTS];
static int wav_live[WAV_SLOTS];
static int wav_use;                     /* GetQueued calls still using a slot */

static SDL_Mutex *audiolock;
static SDL_SpinLock audiolock_init;

static void ALOCK(void)
{
   if (audiolock == NULL) {
      SDL_LockSpinlock(&audiolock_init);
      if (audiolock == NULL)
         audiolock = SDL_CreateMutex();
      SDL_UnlockSpinlock(&audiolock_init);
      }
   SDL_LockMutex(audiolock);
}

static void AUNLOCK(void)
{
   SDL_UnlockMutex(audiolock);
}

static int wav_spec_eq(const SDL_AudioSpec *a, const SDL_AudioSpec *b)
{
   return a->format == b->format && a->channels == b->channels &&
          a->freq == b->freq;
}

/* 1 while this slot still has samples queued. Does not hold audiolock across SDL. */
static int clip_alive(int slot)
{
   SDL_AudioStream *s;

   if (slot < 0 || slot >= WAV_SLOTS) return 0;
   ALOCK();
   s = wav_slot[slot];
   if (s == NULL || s == WAV_RESERVED || !wav_live[slot]) {
      AUNLOCK();
      return 0;
      }
   wav_use++;
   AUNLOCK();
   if (SDL_GetAudioStreamQueued(s) <= 0) {
      ALOCK();
      if (wav_slot[slot] == s)
         wav_live[slot] = 0;
      wav_use--;
      AUNLOCK();
      return 0;
      }
   ALOCK();
   wav_use--;
   AUNLOCK();
   return 1;
}

int usdl_play_wav(const char *path, float gain)
{
   SDL_AudioSpec spec;
   SDL_AudioStream *stream, *old, *seen[WAV_SLOTS];
   Uint8 *buf = NULL;
   Uint32 len = 0;
   int i, slot, idle, same, queued[WAV_SLOTS];

   if (path == NULL || path[0] == '\0') return 0;
   if (gain < 0.0f) gain = 1.0f;
   if (!SDL_WasInit(SDL_INIT_AUDIO)) {
      if (!SDL_InitSubSystem(SDL_INIT_AUDIO))
         return 0;
      }
   if (!SDL_LoadWAV(path, &spec, &buf, &len) || buf == NULL || len == 0) {
      if (buf != NULL) SDL_free(buf);
      return 0;
      }

   /* how full each stream is, without holding the lock across an SDL call */
   for (i = 0; i < WAV_SLOTS; i++) {
      ALOCK();
      seen[i] = wav_slot[i];
      if (seen[i] != NULL && seen[i] != WAV_RESERVED)
         wav_use++;
      else
         seen[i] = NULL;
      AUNLOCK();
      if (seen[i] != NULL) {
         queued[i] = (int)SDL_GetAudioStreamQueued(seen[i]);
         ALOCK();
         wav_use--;
         AUNLOCK();
         }
      else
         queued[i] = -1;
      }

   ALOCK();
   slot = -1;
   idle = -1;
   for (i = 0; i < WAV_SLOTS; i++) {
      if (wav_slot[i] == NULL) {
         slot = i;
         break;
         }
      if (wav_slot[i] == WAV_RESERVED || wav_slot[i] != seen[i])
         continue;
      if (queued[i] <= 0) {
         /* prefer a stream that already has this format */
         if (idle < 0 || wav_spec_eq(&wav_spec[i], &spec))
            idle = i;
         if (wav_spec_eq(&wav_spec[i], &spec))
            break;
         }
      }
   if (slot < 0)
      slot = idle;
   if (slot < 0) {
      for (i = 0; i < WAV_SLOTS; i++)
         if (wav_slot[i] != NULL && wav_slot[i] != WAV_RESERVED) {
            slot = i;
            break;
            }
      }
   if (slot < 0) {
      AUNLOCK();
      SDL_free(buf);
      return 0;
      }
   old = wav_slot[slot];
   same = old != NULL && wav_spec_eq(&wav_spec[slot], &spec);
   wav_slot[slot] = WAV_RESERVED;
   AUNLOCK();

   /* an in-flight GetQueued may still be using old */
   ALOCK();
   while (wav_use > 0) {
      AUNLOCK();
      SDL_Delay(1);
      ALOCK();
      }
   AUNLOCK();

   if (same)
      stream = old;
   else {
      if (old != NULL)
         SDL_DestroyAudioStream(old);
      stream = SDL_OpenAudioDeviceStream(
         SDL_AUDIO_DEVICE_DEFAULT_PLAYBACK, &spec, NULL, NULL);
      if (stream == NULL) {
         ALOCK();
         wav_slot[slot] = NULL;
         AUNLOCK();
         SDL_free(buf);
         return 0;
         }
      if (!SDL_ResumeAudioStreamDevice(stream)) {
         SDL_DestroyAudioStream(stream);
         ALOCK();
         wav_slot[slot] = NULL;
         AUNLOCK();
         SDL_free(buf);
         return 0;
         }
      }

   if (same)
      SDL_ClearAudioStream(stream);
   SDL_SetAudioStreamGain(stream, gain);
   if (!SDL_PutAudioStreamData(stream, buf, (int)len)) {
      ALOCK();
      wav_slot[slot] = stream;
      if (!same) wav_spec[slot] = spec;
      AUNLOCK();
      SDL_free(buf);
      return 0;
      }
   SDL_FlushAudioStream(stream);
   ALOCK();
   wav_slot[slot] = stream;
   if (!same) wav_spec[slot] = spec;
   wav_gain[slot] = gain;
   wav_live[slot] = 1;
   AUNLOCK();
   SDL_free(buf);
   return slot + 1;
}

/*
 * Background music is its own stream, so a shot never steals it.
 * A WAV loops from the audio callback on every platform. A MIDI file
 * loops on the system sequencer where there is one: macOS, and Windows.
 * The Windows alias is not the one WinPlayMedia() uses.
 */
static char music_path[512];
static int music_on;
static float music_gain = 0.45f;

static SDL_AudioStream *music_stream;
static Uint8 *music_buf;
static Uint32 music_len;
static Uint32 music_pos;

#ifdef __APPLE__
static MusicPlayer music_player;
static MusicSequence music_seq;
#endif

static void stop_wav_music(void)
{
   SDL_AudioStream *stream;
   Uint8 *buf;

   ALOCK();
   stream = music_stream;
   music_stream = NULL;
   buf = music_buf;
   music_buf = NULL;
   music_len = 0;
   music_pos = 0;
   AUNLOCK();
   /* the callback can finish, and it no longer sees this buffer */
   if (stream != NULL)
      SDL_DestroyAudioStream(stream);
   if (buf != NULL)
      SDL_free(buf);
}

static void music_feed(void *userdata, SDL_AudioStream *stream,
                       int additional, int total)
{
   Uint8 tmp[4096];
   int n, left;

   (void)userdata;
   (void)total;
   /* copy under the lock, then give it up before calling back into SDL */
   while (additional > 0) {
      ALOCK();
      if (music_buf == NULL || music_len == 0) {
         AUNLOCK();
         return;
         }
      left = (int)(music_len - music_pos);
      n = additional < left ? additional : left;
      if (n > (int)sizeof tmp)
         n = (int)sizeof tmp;
      memcpy(tmp, music_buf + music_pos, (size_t)n);
      music_pos += (Uint32)n;
      if (music_pos >= music_len)
         music_pos = 0;
      AUNLOCK();
      if (!SDL_PutAudioStreamData(stream, tmp, n))
         return;
      additional -= n;
      }
}

static int start_wav_music(const char *path)
{
   SDL_AudioSpec spec;
   SDL_AudioStream *stream, *oldstream;
   Uint8 *buf = NULL, *oldbuf;
   Uint32 len = 0;
   float g;

   if (!SDL_WasInit(SDL_INIT_AUDIO)) {
      if (!SDL_InitSubSystem(SDL_INIT_AUDIO))
         return 0;
      }
   if (!SDL_LoadWAV(path, &spec, &buf, &len) || buf == NULL || len == 0) {
      if (buf != NULL) SDL_free(buf);
      return 0;
      }
   stream = SDL_OpenAudioDeviceStream(
      SDL_AUDIO_DEVICE_DEFAULT_PLAYBACK, &spec, NULL, NULL);
   if (stream == NULL) {
      SDL_free(buf);
      return 0;
      }
   ALOCK();
   g = music_gain;
   AUNLOCK();
   SDL_SetAudioStreamGetCallback(stream, music_feed, NULL);
   SDL_SetAudioStreamGain(stream, g);
   if (!SDL_ResumeAudioStreamDevice(stream)) {
      SDL_DestroyAudioStream(stream);
      SDL_free(buf);
      return 0;
      }

   ALOCK();
   oldstream = music_stream;
   oldbuf = music_buf;
   music_stream = stream;
   music_buf = buf;
   music_len = len;
   music_pos = 0;
   AUNLOCK();
   if (oldstream != NULL)
      SDL_DestroyAudioStream(oldstream);
   if (oldbuf != NULL)
      SDL_free(oldbuf);
   return 1;
}

#if defined(__APPLE__) || defined(_WIN32)
static void stop_midi_music(void)
{
#ifdef __APPLE__
   MusicPlayer player;
   MusicSequence seq;

   ALOCK();
   player = music_player;
   music_player = NULL;
   seq = music_seq;
   music_seq = NULL;
   AUNLOCK();
   if (player != NULL) {
      MusicPlayerStop(player);
      DisposeMusicPlayer(player);
      }
   if (seq != NULL)
      DisposeMusicSequence(seq);
#endif
#ifdef _WIN32
   mciSendString("close uniconmusic", NULL, 0, NULL);
#endif
}

#ifdef __APPLE__
static int start_midi_music(const char *path)
{
   CFURLRef url;
   UInt32 ntracks = 0, i, sz;
   MusicTrack track;
   MusicTimeStamp length;
   MusicTrackLoopInfo loop;
   MusicSequence seq = NULL, oldseq;
   MusicPlayer player = NULL, oldplayer;

   if (NewMusicSequence(&seq) != noErr) return 0;
   url = CFURLCreateFromFileSystemRepresentation(
      NULL, (const UInt8 *)path, (CFIndex)strlen(path), false);
   if (url == NULL) {
      DisposeMusicSequence(seq);
      return 0;
      }
   if (MusicSequenceFileLoad(seq, url, kMusicSequenceFile_MIDIType,
         kMusicSequenceLoadSMF_ChannelsToTracks) != noErr) {
      CFRelease(url);
      DisposeMusicSequence(seq);
      return 0;
      }
   CFRelease(url);

   MusicSequenceGetTrackCount(seq, &ntracks);
   for (i = 0; i < ntracks; i++) {
      if (MusicSequenceGetIndTrack(seq, i, &track) != noErr) continue;
      length = 0;
      sz = sizeof(length);
      MusicTrackGetProperty(track, kSequenceTrackProperty_TrackLength,
                            &length, &sz);
      if (length <= 0) continue;
      loop.loopDuration = length;
      loop.numberOfLoops = 0;
      MusicTrackSetProperty(track, kSequenceTrackProperty_LoopInfo,
                            &loop, sizeof(loop));
      }

   if (NewMusicPlayer(&player) != noErr) {
      DisposeMusicSequence(seq);
      return 0;
      }
   MusicPlayerSetSequence(player, seq);
   MusicPlayerPreroll(player);
   if (MusicPlayerStart(player) != noErr) {
      DisposeMusicPlayer(player);
      DisposeMusicSequence(seq);
      return 0;
      }

   ALOCK();
   oldplayer = music_player;
   oldseq = music_seq;
   music_player = player;
   music_seq = seq;
   AUNLOCK();
   if (oldplayer != NULL) {
      MusicPlayerStop(oldplayer);
      DisposeMusicPlayer(oldplayer);
      }
   if (oldseq != NULL)
      DisposeMusicSequence(oldseq);
   return 1;
}
#endif                                  /* __APPLE__ */

#ifdef _WIN32
static int start_midi_music(const char *path)
{
   char cmd[MAX_PATH + 64];

   stop_midi_music();
   if (strlen(path) >= MAX_PATH || strchr(path, '"') != NULL)
      return 0;
   sprintf(cmd, "open \"%s\" type sequencer alias uniconmusic", path);
   if (mciSendString(cmd, NULL, 0, NULL))
      return 0;
   if (mciSendString("play uniconmusic repeat", NULL, 0, NULL)) {
      stop_midi_music();
      return 0;
      }
   return 1;
}
#endif                                  /* _WIN32 */
#endif                                  /* __APPLE__ || _WIN32 */

/*
 * MIDI does not go through an SDL stream. Windows can set the sequencer
 * volume. macOS and Linux have no MIDI volume control, so that case fails.
 */
static int midi_set_volume(float gain)
{
#ifdef _WIN32
   char cmd[64];
   int v = (int)(gain * 1000.0f + 0.5f);
   if (v < 0) v = 0;
   if (v > 1000) v = 1000;
   sprintf(cmd, "setaudio uniconmusic volume to %d", v);
   if (mciSendString(cmd, NULL, 0, NULL))
      return 0;
   return 1;
#else
   (void)gain;
   return 0;
#endif
}

static int is_midi_name(const char *path)
{
   size_t n = strlen(path);
   if (n < 4) return 0;
   return (strcasecmp(path + n - 4, ".mid") == 0) ||
          (n >= 5 && strcasecmp(path + n - 5, ".midi") == 0);
}

int usdl_start_music(const char *path, float gain)
{
   int ok;
   float g;
   SDL_AudioStream *s;

   if (path == NULL || path[0] == '\0') return 0;
   ALOCK();
   if (gain >= 0.0f) music_gain = gain;
   if (music_on && strcmp(music_path, path) == 0) {
      s = music_stream;
      g = music_gain;
      AUNLOCK();
      if (s != NULL)
         SDL_SetAudioStreamGain(s, g);
      else if (gain >= 0.0f && !midi_set_volume(g))
         return 0;
      return USDL_MUSIC_HANDLE;
      }
   AUNLOCK();

   usdl_stop_music();

   if (is_midi_name(path)) {
#if defined(__APPLE__) || defined(_WIN32)
      ok = start_midi_music(path);
      /* macOS MusicPlayer cannot change volume; do not report success */
      if (ok && gain >= 0.0f && !midi_set_volume(gain)) {
         usdl_stop_music();
         ok = 0;
         }
#else
      ok = 0;
#endif
      }
   else
      ok = start_wav_music(path);

   ALOCK();
   music_on = ok;
   if (ok) {
      strncpy(music_path, path, sizeof music_path - 1);
      music_path[sizeof music_path - 1] = '\0';
      }
   else
      music_path[0] = '\0';
   AUNLOCK();
   return ok ? USDL_MUSIC_HANDLE : 0;
}

void usdl_stop_music(void)
{
   stop_wav_music();
#if defined(__APPLE__) || defined(_WIN32)
   stop_midi_music();
#endif
   ALOCK();
   music_on = 0;
   music_path[0] = '\0';
   AUNLOCK();
}

static int music_playing(void)
{
   int on;

   ALOCK();
   on = music_on;
   AUNLOCK();
   return on;
}

static int usdl_set_volume(int handle, float gain)
{
   SDL_AudioStream *s = NULL;
   int slot;

   if (gain < 0.0f || gain > 1.0f) return 0;
   if (handle == USDL_MUSIC_HANDLE) {
      ALOCK();
      if (!music_on) {
         AUNLOCK();
         return 0;
         }
      music_gain = gain;
      s = music_stream;
      AUNLOCK();
      if (s != NULL)
         SDL_SetAudioStreamGain(s, gain);
      else if (!midi_set_volume(gain))
         return 0;
      return 1;
      }
   if (handle < 1 || handle > WAV_SLOTS) return 0;
   slot = handle - 1;
   if (!clip_alive(slot)) return 0;
   ALOCK();
   s = wav_slot[slot];
   if (s == NULL || s == WAV_RESERVED || !wav_live[slot]) {
      AUNLOCK();
      return 0;
      }
   wav_gain[slot] = gain;
   AUNLOCK();
   SDL_SetAudioStreamGain(s, gain);
   return 1;
}

static int usdl_set_loop(int handle, int on)
{
   int slot;

   if (handle == USDL_MUSIC_HANDLE) {
      if (!on) {
         if (!music_playing()) return 0;
         usdl_stop_music();
         return 1;
         }
      return music_playing();
      }
   if (handle < 1 || handle > WAV_SLOTS) return 0;
   slot = handle - 1;
   /* A one-shot does not become the looping track. loop=no is already true. */
   if (on) return 0;
   return clip_alive(slot);
}

int usdl_stop(int handle)
{
   SDL_AudioStream *s;
   int slot;

   if (handle == USDL_MUSIC_HANDLE)
      return usdl_set_loop(handle, 0);
   if (handle < 1 || handle > WAV_SLOTS) return 0;
   slot = handle - 1;
   if (!clip_alive(slot)) return 0;
   ALOCK();
   s = wav_slot[slot];
   if (s == NULL || s == WAV_RESERVED || !wav_live[slot]) {
      AUNLOCK();
      return 0;
      }
   wav_live[slot] = 0;
   wav_use++;
   AUNLOCK();
   SDL_ClearAudioStream(s);
   ALOCK();
   wav_use--;
   AUNLOCK();
   return 1;
}

static int same_word(const char *s, const char *word)
{
   return strcasecmp(s, word) == 0;
}

int usdl_audio_attr(const char *spec, int *loop, float *gain)
{
   const char *eq, *val;
   char name[16];
   size_t n;

   if (spec == NULL || spec[0] == '\0' || loop == NULL || gain == NULL)
      return -1;
   if (same_word(spec, "loop")) {
      *loop = 1;
      return 1;
      }
   eq = strchr(spec, '=');
   if (eq == NULL) return 0;
   n = (size_t)(eq - spec);
   if (n == 0 || n >= sizeof name) return 0;
   memcpy(name, spec, n);
   name[n] = '\0';
   val = eq + 1;
   if (same_word(name, "loop")) {
      if (same_word(val, "yes") || same_word(val, "on") ||
          same_word(val, "true") || same_word(val, "1")) {
         *loop = 1;
         return 1;
         }
      if (same_word(val, "no") || same_word(val, "off") ||
          same_word(val, "false") || same_word(val, "0")) {
         *loop = 0;
         return 1;
         }
      return -1;
      }
   if (same_word(name, "volume")) {
      char *end = NULL;
      double v = strtod(val, &end);
      if (end == val || *end != '\0' || v < 0.0 || v > 1.0) return -1;
      *gain = (float)v;
      return 2;
      }
   return 0;
}

int usdl_clip_attrib(int handle, const char *spec)
{
   int loop = 0;
   float gain = 0.0f;
   int k;

   k = usdl_audio_attr(spec, &loop, &gain);
   if (k < 0) return -1;
   if (k == 0) return -2;
   if (k == 1) return usdl_set_loop(handle, loop) ? 1 : 0;
   return usdl_set_volume(handle, gain) ? 1 : 0;
}

#endif                                  /* SDLAudio */

#if !defined(SDLGraphics) && !defined(SDLAudio)
#pragma GCC diagnostic push
#pragma GCC diagnostic ignored "-Wunused-variable"
  static char x;
#pragma GCC diagnostic pop
#endif                                  /* !SDLGraphics && !SDLAudio */
