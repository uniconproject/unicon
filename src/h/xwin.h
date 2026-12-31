#ifdef XWindows

#define DRAWOP_AND                      GXand
#define DRAWOP_ANDINVERTED              GXandInverted
#define DRAWOP_ANDREVERSE               GXandReverse
#define DRAWOP_CLEAR                    GXclear
#define DRAWOP_COPY                     GXcopy
#define DRAWOP_COPYINVERTED             GXcopyInverted
#define DRAWOP_EQUIV                    GXequiv
#define DRAWOP_INVERT                   GXinvert
#define DRAWOP_NAND                     GXnand
#define DRAWOP_NOOP                     GXnoop
#define DRAWOP_NOR                      GXnor
#define DRAWOP_OR                       GXor
#define DRAWOP_ORINVERTED               GXorInverted
#define DRAWOP_ORREVERSE                GXorReverse
#define DRAWOP_REVERSE                  0x10
#define DRAWOP_SET                      GXset
#define DRAWOP_XOR                      GXxor

#define XLFD_Foundry     1
#define XLFD_Family      2
#define XLFD_Weight      3
#define XLFD_Slant       4
#define XLFD_SetWidth    5
#define XLFD_AddStyle    6
#define XLFD_Size        7
#define XLFD_PointSize   8
#define XLFD_Spacing    11
#define XLFD_CharSet    13

/* whether s is drawn as UTF-8 text, see udraw.h */
#define UTF8TEXT(w,s,n) ((w)->context->utf8 && !udraw_ascii(s, n))

#ifdef HAVE_LIBXFT
extern int unicon_xft;
#define TEXTWIDTH(w,s,n) textwidth(w, s, n)
#define GC_FONT(wd, fp) ((fp)->xft ? (wd)->xfont->fid : (fp)->fsp->fid)
/* a display's default font is antialiased unless it fell back to core X */
#define ICON_ASCENT(wd) ((wd)->fonts->xft ? (wd)->xfont->ascent \
                         : (wd)->fonts->fsp->max_bounds.ascent)
#define ICON_FHEIGHT(wd) ((wd)->fonts->xft \
                          ? ((wd)->xfont->ascent + (wd)->xfont->descent) \
                          : ((wd)->fonts->ascent + (wd)->fonts->descent))
#define ICON_FWIDTH(wd, s, n) ((wd)->fonts->xft \
                               ? XTextWidth((wd)->xfont, (s), (n)) \
                               : XTextWidth((wd)->fonts->fsp, (s), (n)))
#else                                   /* HAVE_LIBXFT */
#define unicon_xft 0
#define TEXTWIDTH(w,s,n) (UTF8TEXT(w, s, n) ? utf8width(w, s, n) : \
                          XTextWidth((w)->context->font->fsp, s, n))
#define GC_FONT(wd, fp) ((fp)->fsp->fid)
#define ICON_ASCENT(wd) ((wd)->fonts->fsp->max_bounds.ascent)
#define ICON_FHEIGHT(wd) ((wd)->fonts->ascent + (wd)->fonts->descent)
#define ICON_FWIDTH(wd, s, n) XTextWidth((wd)->fonts->fsp, (s), (n))
#endif                                  /* HAVE_LIBXFT */
#define SCREENDEPTH(w)\
        DefaultDepth((w)->window->display->display, w->window->display->screen)
/*
 * Prefer metrics cached on wfont so both core X and Xft fonts work.
 */
#define ASCENT(w) ((w)->context->font->ascent)
#define DESCENT(w) ((w)->context->font->descent)
#define LEADING(w) ((w)->context->leading)
#define FHEIGHT(w) ((w)->context->font->height)
#define FWIDTH(w) ((w)->context->font->maxwidth)
#define LINEWIDTH(w) ((w)->context->linewidth)
#define DISPLAYHEIGHT(w)\
        DisplayHeight(w->window->display->display, w->window->display->screen)
#define DISPLAYWIDTH(w)\
        DisplayWidth(w->window->display->display, w->window->display->screen)
#define WINDOWDPI(w) xdpi(w)
#define FS_SOLID FillSolid
#define FS_STIPPLE FillStippled
#define hidecrsr(x) /* noop */
#define UpdateCursorPos(x, y) /* noop */
#define showcrsr(x) /* noop */
#define SysColor XColor
/* 8-bit primary components of a current fg or bg index, used in 3D code */
#define RED(colrindex) ((DCOLORS(w->context->display)[colrindex].r)>>8)
#define GREEN(colrindex) ((DCOLORS(w->context->display)[colrindex].g)>>8)
#define BLUE(colrindex) ((DCOLORS(w->context->display)[colrindex].b)>>8)
#define ARCWIDTH(arc) ((arc).width)
#define ARCHEIGHT(arc) ((arc).height)
#define RECX(rec) ((rec).x)
#define RECY(rec) ((rec).y)
#define RECWIDTH(rec) ((rec).width)
#define RECHEIGHT(rec) ((rec).height)
#define ANGLE(ang) (-(ang) * 180 / Pi * 64)
#define EXTENT(ang) (-(ang) * 180 / Pi * 64)
#define ISICONIC(w) ((w)->window->iconic == IconicState)
#define ISFULLSCREEN(w) ((w)->window->fullscreen)
#define ISROOTWIN(w) ((w)->window->iconic == RootState)
#define ISNORMALWINDOW(w) ((w)->window->iconic == NormalState)
#define ICONFILENAME(w) ((w)->window->iconimage)
#define ICONLABEL(w) ((w)->window->iconlabel)
#define WINDOWLABEL(w) ((w)->window->windowlabel)
#define RootState IconicState+1
#define MaximizedState IconicState+2
#define HiddenState IconicState+3

/*
 * Input masks not defined by X itself, but stored in the
 * inputmask field of the wstate structure.
 */
#define WindowClosureMask    (1L<<30)
#define WindowFocusMask      (1L<<29)
#define TouchInputMask       (1L<<28)
#define GestureInputMask     (1L<<27)

/*
 * This macro allows the "true" X input masks to be
 * obtained from the inputmask field.  A window that reports key releases
 * also has to know when it loses the keyboard focus.
 */
#define XMasks(f)            (((f) & ((1L<<25)-1)) | \
                              (((f) & (KeyReleaseMask | WindowFocusMask)) ? \
                               FocusChangeMask : 0) |                    \
                              (((f) & KeyReleaseMask) ? LeaveWindowMask : 0))

/*
 * The following constants define limitations in the system, gradually being
 * removed as this code is rewritten to use dynamic allocation.
 */
#define DMAXCOLORS      256
#define WMAXCOLORS      256
#define MAXCOLORNAME    40
#define CLR_SHARED          0
#define CLR_MUTABLE         1
#define NUMCURSORSYMS   78

/*
 * Macros to ease coding in which every X call must be done twice.
 */
#define RENDER2(func,v1,v2) {\
   if (stdwin) func(stddpy, stdwin, stdgc, v1, v2); \
   func(stddpy, stdpix, stdgc, v1, v2);}
#define RENDER3(func,v1,v2,v3) {\
   if (stdwin) func(stddpy, stdwin, stdgc, v1, v2, v3); \
   func(stddpy, stdpix, stdgc, v1, v2, v3);}
#define RENDER4(func,v1,v2,v3,v4) {\
   if (stdwin) func(stddpy, stdwin, stdgc, v1, v2, v3, v4); \
   func(stddpy, stdpix, stdgc, v1, v2, v3, v4);}
#define RENDER6(func,v1,v2,v3,v4,v5,v6) {\
   if (stdwin) func(stddpy, stdwin, stdgc, v1, v2, v3, v4, v5, v6); \
   func(stddpy, stdpix, stdgc, v1, v2, v3, v4, v5, v6);}
#define RENDER7(func,v1,v2,v3,v4,v5,v6,v7) {\
   if (stdwin) func(stddpy, stdwin, stdgc, v1, v2, v3, v4, v5, v6, v7); \
   func(stddpy, stdpix, stdgc, v1, v2, v3, v4, v5, v6, v7);}

#define MAXDESCENDER(w) ((w)->context->font->descent)

/*
 * Macros to perform direct window system calls from graphics routines
 */

#define STDLOCALS_RENDER(w)                             \
   wsp ws = (w)->window;                                \
   GC      stdgc  = (w)->context->gc;                   \
   Display *stddpy = ws->display->display;              \
   Window  stdwin  = ws->win;                           \
   Pixmap  stdpix  = ws->pix;

#define STDLOCALS(w)                                    \
   wcp wc = (w)->context;                               \
   wsp ws = (w)->window;                                \
   wdp wd = (w)->window->display;                       \
   GC      stdgc  = wc->gc;                             \
   Display *stddpy = wd->display;                       \
   Window  stdwin  = ws->win;                           \
   Pixmap  stdpix  = ws->pix;

#define drawarcs(w, arcs, narcs) \
   { STDLOCALS_RENDER(w); RENDER2(XDrawArcs,arcs,narcs); }
#define drawlines(w, points, npoints) \
   { STDLOCALS_RENDER(w); RENDER3(XDrawLines,points,npoints,CoordModeOrigin); }
#define drawpoints(w, points, npoints) \
   { STDLOCALS_RENDER(w); RENDER3(XDrawPoints,points,npoints,CoordModeOrigin); }
#define drawrectangles(w, recs, nrecs) { \
   int i; \
   STDLOCALS_RENDER(w); \
   for(i=0; i<nrecs; i++) { \
     RENDER4(XDrawRectangle,recs[i].x,recs[i].y,recs[i].width,recs[i].height);\
     }}

#define drawsegments(w, segs, nsegs) \
   { STDLOCALS_RENDER(w); RENDER2(XDrawSegments,segs,nsegs); }
#ifndef HAVE_LIBXFT
#define drawstrng(w, x, y, s, slen) \
   { if (UTF8TEXT(w, s, slen)) utf8core(w, x, y, s, slen); \
     else { STDLOCALS_RENDER(w); RENDER4(XDrawString, x, y, s, slen); } }
#endif                                  /* HAVE_LIBXFT */
#define fillarcs(w, arcs, narcs) \
   { STDLOCALS_RENDER(w); RENDER2(XFillArcs, arcs, narcs); }
#define fillpolygon(w, points, npoints) \
   { STDLOCALS_RENDER(w); RENDER4(XFillPolygon, points, npoints, Complex, CoordModeOrigin); }

/*
 * take an event into the four descriptors that begin with d, see evq_get()
 */
#define EVQUEGET(w,d,ti) evq_get((w)->window, &(d), ti)

#define EVQUEEMPTY(w) (BlkD((w)->window->listp,List)->size == 0)

/*
 * Colors.  These are allocated within displays. The table starts at
 * DMAXCOLORS entries and grows. Indices into the display's color
 * table are kept per window so colors can be freed when a window
 * is cleared. Slot 2 is scratch for TrueColor pixels and is not a
 * color in the hash.
 * Colors are aliased by r,g,b value.  Allocations by name and r,g,b
 * share when appropriate.
 *
 * Color (de)allocation comprises a simple majority of the space
 * requirements of the current implementation.  A monochrome-only
 * version would take a lot less space.
 *
 * The name field is the string returned by WAttrib.  For a mutable
 * color this is of the form "-47" followed by a second C string
 * containing the current color setting.
 *
 * Note the structure is a simple array with a hash table superimposed
 *
 */
typedef struct wcolor {
   int            refcount;
   char           name[6+MAXCOLORNAME];  /* name for WAttrib & WColor reads */
   unsigned short r, g, b;               /* rgb for colorsearch */
   unsigned long  c;                     /* X pixel value */
   int            type;                  /* CLR_SHARED or CLR_MUTABLE */
   int prev, next;                       /* hash table bucket prev/next */
} *wclrp;

/*
 * A color table that grew is copied; the old copies stay until the
 * display is freed, so a thread that read the old pointer still reads
 * colors.  The table, its reference counts and the windows' lists of
 * colors change under xcolors_lock().
 */
/*
 * DCOLORS(wd) reads a display's color table.  Another thread can swap
 * in a bigger table at any time (alc_centry2); the old one stays valid
 * for colors held before the swap.
 */
#if defined(Concurrent) && defined(HAVE_ATOMIC_BUILTINS)
#define DCOLORS(wd) __atomic_load_n(&(wd)->colors, __ATOMIC_ACQUIRE)
#else
#define DCOLORS(wd) ((wd)->colors)
#endif

struct oldcolors {
   struct wcolor    *colors;
   struct oldcolors *next;
};

/*
 * macros performing row/column to pixel y,x translations
 * computation is 1-based and depends on the current font's size.
 * exception: XTOCOL as defined is 0-based, because that's what its
 * clients seem to need.
 */
#define ROWTOY(w,row) ((row-1) * LEADING(w) + ASCENT(w))
#define COLTOX(w,col) ((col-1) * FWIDTH(w))
#define YTOROW(w,y)   ((y>0) ? ((y) / LEADING(w) + 1) : ((y) / LEADING(w)))
#define XTOCOL(w,x)  (!FWIDTH(w) ? (x) : ((x) / FWIDTH(w)))

/*
 * Utility macros to extract RGB color components when dealing with TRUE COLOR visuals.
 */

#define TRUECOLOR_DECLARE_AND_INIT_RGB_VARS(red_mask, green_mask, blue_mask)    \
   unsigned long rshift=0, rbits=0, gshift=0, gbits=0, bshift=0, bbits=0;       \
   do {                                                                         \
      unsigned long rmask = red_mask, gmask = green_mask, bmask = blue_mask;    \
      while (!(rmask & 1)) { rshift++; rmask >>= 1; }                           \
      while (rmask & 1) { rbits++; rmask >>= 1; }                               \
      if (rbits>8) { rshift += rbits-8; rbits = 8; }                            \
      while (!(gmask & 1)) { gshift++; gmask >>= 1; }                           \
      while (gmask & 1) { gbits++; gmask >>= 1; }                               \
      if (gbits>8) { gshift += gbits-8; gbits = 8;}                             \
      while (!(bmask & 1)) { bshift++; bmask >>= 1; }                           \
      while (bmask & 1) { bbits++; bmask >>= 1; }                               \
      if (bbits>8) { bshift += bbits-8; bbits = 8; }                            \
   } while (0)

#define TRUECOLOR_GET_RGB_BYTE(c, cshifts, cbits) (((c >> cshift) & ((1 << cbits)-1)) << (8-cbits))
#define TRUECOLOR_GET_RGB_RED(c)   (((c >> rshift) & ((1 << rbits)-1))  << (8-rbits))
#define TRUECOLOR_GET_RGB_GREEN(c) (((c >> gshift) & ((1 << gbits)-1))  << (8-gbits))
#define TRUECOLOR_GET_RGB_BLUE(c)  (((c >> bshift) & ((1 << bbits)-1))  << (8-bbits))

#endif                                  /* XWindows */
