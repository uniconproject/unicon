/*
 * graphics.h - macros and types used in Icon's graphics interface.
 */

#define MAXDISPLAYNAME  128

#ifdef XWindows
   #include "../h/xwin.h"
#endif                                  /* XWindows */

#ifdef MSWindows
   #include "../h/mswin.h"
#endif                                  /* MSWindows */

#ifdef SDLGraphics
   #include "../h/sdlwin.h"
#endif                                  /* SDLGraphics */

#if Graphics3D
#if HAVE_LIBGL
#include "../h/opengl.h"
#else                                   /* HAVE_LIBGL */
#include "../h/direct3d.h"
#endif                                  /* HAVE_LIBGL */

/*
 * # of POLL_INTERVAL intervals for determining OpenGL 2D graphics refresh rate
 * (see pollevent())
 */
#define FLUSH_POLL_INTERVAL 10

#define REDRAW_CUBE             0x010
#define REDRAW_CYLINDER         0x020
#define REDRAW_DISK             0x030
#define REDRAW_LINE             0x040
#define REDRAW_POINT            0x050
#define REDRAW_POLYGON          0x060
#define REDRAW_SEGMENT          0x070
#define REDRAW_SPHERE           0x080
#define REDRAW_TORUS            0x090
#define REDRAW_FG               0x0A0
#define REDRAW_FILLPOLYGON      0x0B0
#define REDRAW_IDENTITY         0x0C0
#define REDRAW_MATRIXMODE       0x0D0
#define REDRAW_POPMATRIX        0x0E0
#define REDRAW_PUSHMATRIX       0x0F0
#define REDRAW_ROTATE           0x100
#define REDRAW_SCALE            0x110
#define REDRAW_TEXTURE          0x120
#define REDRAW_TEXCOORD         0x130
#define REDRAW_TRANSLATE        0x140
#define REDRAW_DIM              0x150
#define REDRAW_LINEWIDTH        0x160
#define REDRAW_TEXMODE          0x170
#define REDRAW_FONT3D           0x180
#define REDRAW_DRAWSTRING3D     0x190
#define REDRAW_MARK             0x1A0
#define REDRAW_ENDMARK          0x1B0
#define REDRAW_MESHMODE         0x1C0
#define REDRAW_PICK             0x1D0
#define REDRAW_MULTMATRIX       0x1E0
#define REDRAW_NORMALS          0x1F0
#define REDRAW_NORMODE          0x200
#define REDRAW_SLICES           0x210
#define REDRAW_RINGS            0x220
#define REDRAW_SHADING          0x230
#define REDRAW_FOG              0x240
#define REDRAW_PARTICLES        0x250
#define REDRAW_EFFECT           0x260
#define REDRAW_SKYBOX           0x270
#define REDRAW_SHADOWS          0x280
#define REDRAW_MODEL            0x290
#define REDRAW_ATTRIBS          0x2a0
#define REDRAW_LAYER            0x2b0
#define REDRAW_OVERLAY          0x2c0
#define REDRAW_OVERSTRING       0x2d0
#define REDRAW_RECTANGLE        0x2e0
#define REDRAW_FILLRECTANGLE    0x2f0
#define REDRAW_CIRCLE           0x300
#define REDRAW_FILLCIRCLE       0x310
#define REDRAW_ARC              0x320
#define REDRAW_FILLARC          0x330
#define REDRAW_CURVE            0x340
#define REDRAW_SECTION          0x350
#define REDRAW_COLORS           0x360
#define REDRAW_TEXFILTER        0x370

/* the built-in looks of Shading() */
#define U3D_LOOKDEFAULT 0
#define U3D_LOOKFLAT    1
#define U3D_LOOKTOON    2
#define U3D_LOOKRIM     3
#define U3D_LOOKSHADER  4               /* a shader of the program's own */

/* the kinds of DrawParticles() */
#define U3D_SMOKE       0
#define U3D_FLAME       1
#define U3D_SPARK       2
#define U3D_DUST        3
#define U3D_STEAM       4
#define U3D_RAIN        5
#define U3D_SNOW        6

/* the fields of a DrawParticles() record, with defaults filled in */
struct u3d_emitparams {
   int kind;                            /* U3D_SMOKE, ... */
   double pos[3];                       /* where puffs start */
   double dir[3];                       /* which way they go */
   double rate;                         /* puffs per second */
   int burst;                           /* puffs all at once */
   double life;                         /* seconds a puff lasts */
   double size;                         /* radius of a puff */
   double speed;                        /* units per second */
   double spread;                       /* degrees around dir */
   double area;                         /* radius they start within */
   float color[3];
   double clock;                        /* seconds, or < 0: the real time */
   };

/* the kinds of Effect(), passes over the finished frame */
#define U3D_BLOOM       0
#define U3D_OUTLINE     1
#define U3D_BLUR        2
#define U3D_GRADE       3
#define U3D_VIGNETTE    4
#define U3D_SHADER      5               /* a shader of the program's own */
#define U3D_MAXEFFECTS  16

/*
 * A setting of a shader that the program wrote: a uniform it declares.
 */
#define U3D_SOTHER      0               /* of a type that cannot be set */
#define U3D_SFLOAT      1
#define U3D_SVEC2       2
#define U3D_SVEC3       3
#define U3D_SVEC4       4
#define U3D_SINT        5
#define U3D_SBOOL       6
#define U3D_STEXTURE    7
#define U3D_MAXSTEXTURES 8

struct u3d_value {
   float f[4];
   int i;                               /* or a texture's OpenGL name */
   };

struct u3d_setting {
   char *name;
   int namelen;
   int type;                            /* U3D_SFLOAT, ... */
   int unit;                            /* a texture: which one, from 0 */
   int loc;                             /* the backend's, or -1 */
   struct u3d_value first;               /* what the shader starts it with */
   };

/*
 * A uniform that its declaration gives a value: where that text is in
 * the source, from the = up to the comma or semicolon that ends it.
 * GLSL ES has no such values; there the backend leaves the text out and
 * sets what u3d_constant() makes of it.
 */
struct u3d_init {
   char *name;
   long at[2];
   int keep;                            /* the renderer does not set it */
   };

#define U3D_MAXCONST    256             /* numbers in such a value */

struct u3d_const {
   int n;                               /* how many numbers */
   int whole;                           /* of an int, uint or bool type */
   int matrix;
   double v[U3D_MAXCONST];
   };

/*
 * A shader that the program wrote, for Shading() or for Effect().
 */
#define U3D_HASTIME     1               /* it declares these itself */
#define U3D_HASAMOUNT   2
#define U3D_HASCOLOR    4

/*
 * A function of a shader other than the ones the renderer calls, and the
 * stages that need it: it is left out of the other one, where what it
 * uses may not exist.
 */
struct u3d_func {
   long at[2];                          /* where it begins and ends */
   long name;                           /* where its name is */
   int namelen;
   int stages;                          /* 1 for shape(), 2 for surface() */
   };

struct u3d_shader {
   struct u3d_shader *next;
   int effect;                          /* for Effect() */
   char *source;
   long len;
   int declares;                        /* U3D_HASTIME, ... */
   int hides;                           /* bits for the names in u3d_given */
   long shape[2], surface[2];           /* where these functions begin and
                                           end; an end of 0 is for none */
   struct u3d_func *func;
   int nfunc, maxfunc;
   struct u3d_setting *set;
   int nset, maxset;
   struct u3d_init *init;
   int ninit, maxinit;
   unsigned long seen;                  /* the redraw that last used it */
   void *program;                       /* the backend's */
   };

/*
 * What a Shading() or Effect() record draws with: its shader, and the
 * values of the settings at the last redraw.
 */
struct u3d_use {
   struct u3d_use *next;
   word id;                             /* the record's */
   int effect;
   struct u3d_shader *shader;
   char *source;                        /* the string it was given as, */
   word colls;                          /*   and the collections until then */
   struct u3d_value *value;             /* one for each setting */
   int maxvalue;
   float time;
   unsigned long serial;                /* changes when they are read again */
   unsigned long frame;                 /* the redraw that read them, or 0 */
   unsigned long seen;                  /* the redraw that last used it */
   };

/* the fields of an Effect() record, with defaults filled in */
struct u3d_effectparams {
   int kind;                            /* U3D_BLOOM, ... */
   double amount;
   float color[3];
   struct u3d_use *use;                 /* of U3D_SHADER */
   };

/* the fields of a Skybox() record: colors, or a texture */
struct u3d_skyparams {
   float top[3], horizon[3], bottom[3];
   unsigned int texture;                /* OpenGL name of a panorama, or 0 */
   };

/* the fields of a Shadows() record, with defaults filled in */
#define U3D_MAXSHADOWS  4               /* lights that cast them at once */
struct u3d_shadowparams {
   double amount;                       /* of the light taken away; 0: off */
   double size;                         /* radius around where the eye
                                           looks, or 0: all that is drawn */
   int nlights;                         /* how many lights, or 0: the first
                                           on that casts shadows */
   int light[U3D_MAXSHADOWS];           /* the lights, in order */
   };

/* aliases for better comprehension */
#define GL3D_CUBE       REDRAW_CUBE
#define GL3D_CYLINDER   REDRAW_CYLINDER
#define GL3D_DISK       REDRAW_DISK
#define GL3D_SPHERE     REDRAW_SPHERE
#define GL3D_TORUS      REDRAW_TORUS
#define GL3D_IDENTITY   REDRAW_IDENTITY
#define GL3D_MATRIXMODE REDRAW_MATRIXMODE
#define GL3D_POPMATRIX  REDRAW_POPMATRIX
#define GL3D_PUSHMATRIX REDRAW_PUSHMATRIX
#define GL3D_ROTATE     REDRAW_ROTATE
#define GL3D_SCALE      REDRAW_SCALE
#define GL3D_TEXTURE    REDRAW_TEXTURE
#define GL3D_TRANSLATE  REDRAW_TRANSLATE
#define GL3D_FONT       REDRAW_FONT3D
#define GL3D_DRAWSTRING REDRAW_DRAWSTRING3D
#define GL3D_MARK       REDRAW_MARK
#define GL3D_ENDMARK    REDRAW_ENDMARK
#define GL3D_MESHMODE   REDRAW_MESHMODE

#endif                                  /* Graphics3D */

#ifndef MAXXOBJS
   #define MAXXOBJS 256
#endif                                  /* MAXXOBJS */

#ifndef DMAXCOLORS
   #define DMAXCOLORS 256
#endif                                  /* DMAXCOLORS */

#ifndef MAXCOLORNAME
   #define MAXCOLORNAME 40
#endif                                  /* MAXCOLORNAME */

#ifndef MAXFONTWORD
   #define MAXFONTWORD 40
#endif                                  /* MAXFONTWORD */

#define DEFAULTFONTSIZE 14

#define FONTATT_SPACING         0x01000000
#define FONTFLAG_MONO           0x00000001
#define FONTFLAG_PROPORTIONAL   0x00000002

#define FONTATT_SERIF           0x02000000
#define FONTFLAG_SANS           0x00000004
#define FONTFLAG_SERIF          0x00000008

#define FONTATT_SLANT           0x04000000
#define FONTFLAG_ROMAN          0x00000010
#define FONTFLAG_ITALIC         0x00000020
#define FONTFLAG_OBLIQUE        0x00000040

#define FONTATT_WEIGHT          0x08000000
#define FONTFLAG_LIGHT          0x00000100
#define FONTFLAG_MEDIUM         0x00000200
#define FONTFLAG_DEMI           0x00000400
#define FONTFLAG_BOLD           0x00000800

#define FONTATT_WIDTH           0x10000000
#define FONTFLAG_CONDENSED      0x00001000
#define FONTFLAG_NARROW         0x00002000
#define FONTFLAG_NORMAL         0x00004000
#define FONTFLAG_WIDE           0x00008000
#define FONTFLAG_EXTENDED       0x00010000

#define FONTATT_CHARSET         0x20000000
#define FONTFLAG_LATIN1         0x00020000
#define FONTFLAG_LATIN2         0x00040000
#define FONTFLAG_CYRILLIC       0x00080000
#define FONTFLAG_ARABIC         0x00100000
#define FONTFLAG_GREEK          0x00200000
#define FONTFLAG_HEBREW         0x00400000
#define FONTFLAG_LATIN6         0x00800000

#define FONT_OUTLINE            0x00000001
#define FONT_POLYGON            0x00000002
#define FONT_TEXTURE            0x00000003
#define FONT_BITMAP             0x00000004
#define FONT_PIXMAP             0x00000005
#define FONT_EXTRUDE            0x00000006

/*
 * EVENT HANDLING
 *
 * Each window keeps an associated queue of events waiting to be
 * processed.  The queue consists of <eventcode,x,y> triples,
 * where eventcodes are strings for normal keyboard events, and
 * integers for mouse and special keystroke events.
 *
 * The main queue is an icon list.  In addition, there is a queue of
 * old keystrokes maintained for cooked mode operations, maintained
 * in a little circular array of chars.
 */
#define EQ_MOD_CONTROL (1L<<16L)
#define EQ_MOD_META    (1L<<17L)
#define EQ_MOD_SHIFT   (1L<<18L)
/*
 * The finger of a pointer event (&touch.finger) is in bits 19-26 of the x
 * word; 0 is a mouse.
 */
#define EQ_FINGER_SHIFT 19
#define EQ_FINGER_MASK  0xFF

#define MAXKEYSDOWN 64                  /* that KeyPressed() tells of */

#define EVQUESUB(w,i) *evquesub(w,i)
#define EQUEUELEN 256

/*
 * mode bits for the Icon window context (as opposed to X context)
 */

#define ISINITIAL(w)    ((w)->window->bits & 1)
#define ISINITIALW(ws)   ((ws)->bits & 1)
#define ISCURSORON(w)   ((w)->window->bits & 2)
#define ISCURSORONW(ws) ((ws->bits) & 2)
/* bit 4 is available */
#define ISREVERSE(w)    ((w)->context->bits & 8)
#define ISXORREVERSE(w) ((w)->context->bits & 16)
#define ISXORREVERSEW(w) ((w)->bits & 16)
#define ISCLOSED(w)     ((w)->window->bits & 64)
#define ISRESIZABLE(w)  ((w)->window->bits & 128)
#define ISEXPOSED(w)    ((w)->window->bits & 256)
#define ISCEOLON(w)     ((w)->window->bits & 512)
#define ISECHOON(w)     ((w)->window->bits & 1024)

#define SETCURSORON(w)  ((w)->window->bits |= 2)
/* bit 4 is available */
#define SETREVERSE(w)   ((w)->context->bits |= 8)
#define SETXORREVERSE(w) ((w)->context->bits |= 16)
#define SETCLOSED(w)    ((w)->window->bits |= 64)
#define SETRESIZABLE(w) ((w)->window->bits |= 128)
#define SETEXPOSED(w)   ((w)->window->bits |= 256)
#define SETCEOLON(w)    ((w)->window->bits |= 512)
#define SETECHOON(w)    ((w)->window->bits |= 1024)

#define CLRCURSORON(w)  ((w)->window->bits &= ~2)
/* bit 4 is available */
#define CLRREVERSE(w)   ((w)->context->bits &= ~8)
#define CLRXORREVERSE(w) ((w)->context->bits &= ~16)
#define CLRCLOSED(w)    ((w)->window->bits &= ~64)
#define CLRRESIZABLE(w) ((w)->window->bits &= ~128)
#define CLREXPOSED(w)   ((w)->window->bits &= ~256)
#define CLRCEOLON(w)    ((w)->window->bits &= ~512)
#define CLRECHOON(w)    ((w)->window->bits &= ~1024)

#ifdef XWindows
#define ISZOMBIE(w)     ((w)->window->bits & 1)
#define SETZOMBIE(w)    ((w)->window->bits |= 1)
#define CLRZOMBIE(w)    ((w)->window->bits &= ~1)
#endif                                  /* XWindows */

#ifdef MSWindows
#define ISTOBEHIDDEN(ws)  ((ws)->bits & 4096)
#define SETTOBEHIDDEN(ws)  ((ws)->bits |= 4096)
#define CLRTOBEHIDDEN(ws)  ((ws)->bits &= ~4096)
#endif                                  /* MSWindows */

#define ISTITLEBAR(ws) ((ws)->bits & 8192)
#define SETTITLEBAR(ws) ((ws)->bits |= 8192)
#define CLRTITLEBAR(ws) ((ws)->bits &= ~8192)


/*
 * Window Resources
 * Icon "Resources" are a layer on top of the window system resources,
 * provided in order to facilitate resource sharing and minimize the
 * number of calls to the window system.  Resources are reference counted.
 * These data structures are simple sets of pointers
 * into internal window system structures.
 */



/*
 * Fonts are allocated within displays.
 */
typedef struct _wfont {
  int           refcount;
  int           serial;                 /* serial # */
  struct _wfont *previous, *next;
  char          type;
  int           size;
  char        * file;                   /* of a 3D font, once it was found */
  int           face;                   /* and which face of the file */
  char        * spec;                   /* of a 3D font: what Font() was given */
#ifdef XWindows
  char        * name;                   /* name for WAttrib and fontsearch */
  int           ascent;                 /* font dimensions */
  int           descent;
  int           height;
  int           maxwidth;               /* max width of one char */
  XFontStruct * fsp;                    /* core X font; unused when xft is set */
  struct uchfonts *uchfonts;            /* what UTF-8 text needs, see udraw.c */
#ifdef HAVE_LIBXFT
  XftFont     * xft;                    /* set only while UNICON_XFT is on */
  int           core;                   /* xft laid out as core font, or 0 */
  int           lift;                   /* xft glyphs drawn this much higher */
#endif                                  /* HAVE_LIBXFT */
#endif                                  /* XWindows */
#ifdef MSWindows
  char        * name;                   /* name for WAttrib and fontsearch */
  HFONT         font;
  LONG          ascent;
  LONG          descent;
  LONG          charwidth;
  LONG          height;
#endif                                  /* MSWindows */
#ifdef SDLGraphics
  char        * name;                   /* name for WAttrib and fontsearch */
  int           ascent;                 /* font dimensions */
  int           descent;
  int           height;
  int           maxwidth;               /* max width of one char */
  struct ucfont *uf;                    /* canvas font */
#endif                                  /* SDLGraphics */
} wfont, *wfp;

/*
 * These structures and definitions are used for colors and images.
 */
typedef struct {
   long red, green, blue;               /* color components, linear 0 - 65535*/
   } LinearColor;

struct palentry {                       /* entry for one palette member */
   LinearColor clr;                     /* RGB value of color */
   char used;                           /* nonzero if char is used */
   char valid;                          /* nonzero if entry is valid & opaque */
   char transpt;                        /* nonzero if char is transparent */
   };

/*
 * Color formats to be used with imgdata
 */
#define UCOLOR_RGB   1
#define UCOLOR_BGR   2
#define UCOLOR_RGBA  3                  /* RGB, and alpha if the file has it */

struct imgdata {                        /* image loaded from a file */
   int width, height;                   /* image dimensions */
   int format;
   int is_bottom_up;
   struct palentry *paltbl;             /* pointer to palette table */
   unsigned char *data;                 /* pointer to image data */
   };

struct imgmem {
   int x, y, width, height;
#ifdef XWindows
   XImage *im;
#endif                                  /* XWindows */
#ifdef MSWindows
   COLORREF *crp;
#endif                                  /* MSWindows */
   };

#define TCH1 '~'                        /* usual transparent character */
#define TCH2 0377                       /* alternate transparent character */
#define PCH1 ' '                        /* punctuation character */
#define PCH2 ','                        /* punctuation character */


/*
 * Texture management requires that we be able to lookup and reuse
 * existing textures, as well as support dynamic window-based textures.
 */
#ifdef Graphics3D

#define INITTEXTURENUM 64

typedef struct _wtexture {
   int          refcount;
   int          serial;                 /* serial # */

   int width, height;
   struct _wbinding *w;

  struct _wtexture *previous, *next;

   int          textype;        /* 1 = file, 2 = window (descrip), 3 = string,
                                   4 = image of a glTF model */
   struct descrip d;
   struct {                     /* if type = 1, we store file attributes */
      int           size;
      int          timestamp;
      } fattr;

#if HAVE_LIBGL
   GLubyte *tex;
   int alpha;                           /* tex has an alpha byte for each
                                           pixel after its RGB ones */
   GLuint texName;                      /* GL texture name*/
#endif

   } wtexture, *wtp;
#endif                                  /* Graphics3D */


/*
 * Displays are maintained in a global list in rwinrsc.r.
 */
typedef struct _wdisplay {
  int           refcount;
  int           serial;   /* serial # */

#ifdef MSWindows
  char          name[MAXDISPLAYNAME];
#endif                                  /* MSWindows*/

#ifdef SDLGraphics
  char          name[MAXDISPLAYNAME];
  struct sdlcolor *colors;              /* colors asked for, for Pixel() */
#endif                                  /* SDLGraphics */

#ifdef XWindows
  char          name[MAXDISPLAYNAME];
  Display *     display;
  Atom          net_frame_extents;      /* _NET_FRAME_EXTENTS, or None */
  GC            icongc;
  Colormap      cmap;
#ifdef HAVE_LIBXFT
  XFontStruct   *xfont;
#endif                                  /* HAVE_LIBXFT */
#ifdef Graphics3D
  XVisualInfo   *vis;
  GLXFBConfig   fbc;                    /* framebuffer config of vis */
  int           hasfbc;                 /* fbc is set */
  GLXContext    share;                  /* core contexts share with it */
  int           coreversion;            /* its version, from glxversions[] */
#endif                                  /* Graphics3D */
  Cursor        cursors[NUMCURSORSYMS];
  int           numColors;            /* allocated color info */
  int           sizColors;            /* # elements of alloc. color array */
  struct wcolor *colors;
  struct oldcolors *oldcolors;        /* tables colors outgrew, see alc_centry2 */
  int           screen;
  int           numFonts;
  wfp           fonts;
  int           buckets[16384];       /* hash table for quicker lookups */
  AtomicInt     presscount;           /* mouse buttons held, any thread */
#endif                                  /* XWindows */
#ifdef Graphics3D
  int           ntextures;            /* # textures actually used */
  int           nalced;               /* number allocated */
  wtp           stex;
  int           maxstex;
#endif                                  /* Graphics3D */
  double        gamma;
  struct _wdisplay *previous, *next;
} *wdp;

#ifdef Graphics3D
struct u3d_material {
   float color[4][4];                   /* ambient, diffuse, specular, emission */
   float shininess;
   };

/*
 * The attributes that 3D drawing uses.  Each graphics context has its own.
 * They are one block, so that a walk of the display list, which sets them as
 * the list says, can put back the ones that were there before it.
 */
#define U3D_ATTRS \
  int           dim;                    /* # of coordinates per vertex */ \
  int           meshmode;               /* fillpolygon mesh mode */ \
  int           slices;                 /* slices and rings for level of */ \
  int           rings;                  /* detail sphere etal to be drawn */ \
  int           normode;                /* normals on, off or auto */ \
  int           numnormals;             /* # of normals used */ \
  struct b_realarray  *normals;         /* vertex normals data */ \
  int           autogen;                /* generate texture coordinates */ \
  int           texmode;                /* textures on or off */ \
  int           texlinear;              /* and smooth when they are near */ \
  int           numtexcoords;           /* # of texture coordinates used */ \
  struct b_realarray  *texcoords;       /* texture coordinates */ \
  int           numcolors;              /* # of vertex colors used */ \
  struct b_realarray  *colors;          /* from Colors(), 4 numbers each */ \
  int           curtexture;             /* subscript of current texture */ \
  unsigned int  texname;                /* its OpenGL name, or 0 */ \
  struct u3d_material mat;              /* from Fg() */ \
  int           linewidth3d;            /* line width of 3D lines */ \
  struct _wfont *font3d;                /* from Font(), or NULL */ \
  int           layer;                  /* draws in a higher one are closer */ \
  int           overlay;                /* draw over the scene, in pixels */ \
  int           look;                   /* U3D_LOOK..., from Shading() */ \
  double        lookamount;             /* toon bands or rim glow strength */ \
  float         lookcolor[3];           /* rim glow color */ \
  struct b_record *shading;             /* the record, or NULL */ \
  int           fog;                    /* fog is on, from Fog() */ \
  float         fogcolor[3]; \
  double        fogstart, fogend;       /* distances where fog starts, ends */ \
  struct b_record *fogrec;              /* from Fog(), or NULL */

struct u3d_attrs { U3D_ATTRS };

/* what drawing a copy of a section leaves as it was */
struct u3d_copy {
   double mv[16], pr[16], ov[16], startmv[16], startov[16];
   double *under;                       /* the matrices under the tops */
   int mvtop, prtop, ovtop, mvbase, prbase, ovbase, projmode, nnames;
   uword copy;
   };

/* coordinates per vertex of what DrawLine() and such draw */
#define DIM3D(w) ((w)->context->overlay ? 2 : (w)->context->dim)
#endif                                  /* Graphics3D */

/*
 * "Context" comprises the graphics context, and the font (i.e. text context).
 * Foreground and background colors (pointers into the display color table)
 * are stored here to reduce the number of window system queries.
 * Contexts are allocated out of a global array in rwinrsrc.c.
 */
typedef struct _wcontext {
  int           refcount;
  int           serial;                 /* serial # */
  struct _wcontext *previous, *next;
  int           clipx, clipy, clipw, cliph;
  char          *patternname;
  wfp           font;
  int           dx, dy;
  int           fillstyle;
  int           drawop;
  int           rgbmode;                /* 0=auto, 1=24, 2=48, 3=norm */
  double        gamma;                  /* gamma correction value */
  int           bits;                   /* context bits */
  int           utf8;                   /* text is UTF-8, not Latin-1 */

  wdp           display;
#ifdef XWindows
  GC            gc;                        /* X graphics context */
  int           fg, bg;
  int           linestyle;
  int           linewidth;
  int           leading;                /* inter-line leading */
#ifdef HAVE_LIBXFT
  int           aa;                     /* antialiased (Xft) text */
  char          *fontreq;               /* last font= string; Font() returns it */
#endif                                  /* HAVE_LIBXFT */
#endif                                  /* XWindows */
#ifdef MSWindows
  LOGPEN        pen;
  LOGPEN        bgpen;
  LOGBRUSH      brush;
  LOGBRUSH      bgbrush;
  HRGN          cliprgn;
  HBITMAP       pattern;
  SysColor      fg, bg;
  char          *fgname, *bgname;
  int           leading, bkmode;
#endif                                  /* MSWindows*/
#ifdef SDLGraphics
  unsigned long fg, bg;                 /* 0x00RRGGBB, gamma corrected */
  char          *fgname, *bgname;       /* as set, for WAttrib */
  int           linestyle;
  int           linewidth;
  int           leading;                /* inter-line leading */
  int           patw, path;             /* pattern size and bits */
  unsigned int  pat[UC_MAXPATTERN];
  struct ucgc   gc;                     /* scratch state for drawing */
#endif                                  /* SDLGraphics */

#ifdef Graphics3D
  int           is_3D;                  /* flag for 3D windows */
  union {
     struct u3d_attrs a3d;              /* all of them at once */
     struct { U3D_ATTRS };              /* or by name: wc->dim */
     };
  struct _wstate *listwindow;           /* whose list it was put on last */
#endif                                  /* Graphics3D */
} wcontext, *wcp;

/*
 * Native facilities include the following child controls (windows) that
 * persist on the canvas and intercept various events.
 */
#ifdef MSWindows
#define CHILD_BUTTON 0
#define CHILD_SCROLLBAR 1
#define CHILD_EDIT 2
typedef struct childcontrol {
   int  type;                           /* what kind of control? */
   HWND win;                            /* child window handle */
   HFONT font;
   char *id;                            /* child window string id */
} childcontrol;
#endif                                  /* MSWindows */

/*
 *
 */

#define REAL_WSTATE     1
#define SUBWIN_WSTATE   2
#define TEXTURE_WSTATE  4

#define CHILD_WIN2D      1
#define CHILD_WIN3D      2
#define CHILD_WINTEXTURE 3

#define TEXTURE_RECORD   1
#define TEXTURE_WINDOW   2

/*
 * This is the "canvas": it is also called a window state.
 * "Window state" includes the actual X window and references to a large
 * number of resources allocated on a per-window basis.  Windows are
 * allocated out of a global array in rwinrsrc.c.  Windows remember the
 * colors they allocate, and deallocate them on clearscreen.
 */
typedef struct _wstate {
  int           refcount;               /* reference count */
  int           serial;                 /* serial # */
  struct _wstate *previous, *next;

#ifdef Graphics3D
  int type;
  int texindex;
#endif                                  /* Graphics3D */

  int           inputmask;              /* user input mask */
  int           pixheight;              /* backing pixmap height, in pixels */
  int           pixwidth;               /* pixmap width, in pixels */
  char          *windowlabel;           /* window label */
  char          *iconimage;             /* icon pixmap file name */
  char          *iconlabel;             /* icon label */
  struct imgdata initimage;             /* initial image data */
  struct imgdata initicon;              /* initial icon image data */
  int           y, x;                   /* current cursor location, in pixels*/
  int           pointery,pointerx;      /* current mouse location, in pixels */
  int           posy, posx;             /* desired upper lefthand corner */
  int           real_posx, real_posy;   /* real (canvas=normal) position */
  unsigned int  height;                 /* window height, in pixels */
  unsigned int  width;                  /* window width, in pixels */
  unsigned int  minheight;              /* minimum window height, in pixels */
  unsigned int  minwidth;               /* minimum window width, in pixels */
  AtomicInt     bits;                   /* window bits, set by any thread */
  int           theCursor;              /* index into cursor table */
  word          timestamp;              /* last event time stamp */
  char          eventQueue[EQUEUELEN];  /* queue of cooked-mode keystrokes */
  int           eQfront, eQback;
  char          *cursorname;
  struct descrip filep, listp;          /* icon values for this window */
  struct descrip keyrest;               /* bytes of a key that a read left */
  struct touches *touches;              /* what touches it, or NULL */
  struct wbind_list *children;
  struct _wbinding *parent;
  wdp                display;
  int           fullscreen;             /* fullscreen=on */
#ifdef XWindows
  Window        win;                    /* X window */
  Pixmap        pix;                    /* current screen state */
  Pixmap        initialPix;             /* an initial image to display */
  Window        iconwin;                /* icon window */
  Pixmap        iconpix;                /* icon pixmap */
  Visual        *vis;
#ifdef HAVE_LIBXFT
  XftDraw       *winDraw,*pixDraw;
#endif                                  /* HAVE_LIBXFT */
  Pixmap        *oldpix;                /* the ones that resizing replaced: a
                                           thread may still draw on them */
  int           numold;
  int           normalx, normaly;       /* pos to remember when maximized */
  int           normalw, normalh;       /* size to remember when maximized */
  int           numColors;              /* allocated (used) color info */
  int           sizColors;              /* malloced size of theColors */
  int           *theColors;             /* indices into display color table */
  int           numiColors;             /* allocated color info for the icon */
  int           siziColors;             /* malloced size of iconColors */
  int           *iconColors;            /* indices into display color table */
  struct {
     char *s;                           /* the text, or NULL */
     long n;
     int utf8;                          /* it is UTF-8, not Latin-1 */
     } sel[2];                          /* the primary selection and the
                                           clipboard, while win has them */
  int           iconic;                 /* window state; icon, window or root*/
  int           iconx, icony;           /* location of icon */
  unsigned int  iconw, iconh;           /* width and height of icon */
  long          wmhintflags;            /* window manager hints */
  int           fsx, fsy, fsw, fsh;     /* geometry to go back to */
  int           heldkey[256];           /* release event of each keycode
                                           that is down, or 0; kept while
                                           releases are reported */
#endif                                  /* XWindows */
#ifdef MSWindows
  HWND          win;                    /* client window */
  HWND          iconwin;                /* client window when iconic */
  HBITMAP       pix;                    /* backing bitmap */
  HBITMAP       iconpix;                /* backing bitmap */
  HBITMAP       initialPix;             /* backing bitmap */
  HBITMAP       theOldPix;
  int           hasCaret;
  HCURSOR       curcursor;
  HCURSOR       savedcursor;
  HMENU         menuBar;
  int           nmMapElems;
  char **       menuMap;
  HWND          focusChild;
  int           nChildren;
  childcontrol *child;
  char          heldkey[256];           /* virtual keys that are down, kept
                                           while releases are reported */
  LONG          fsstyle;                /* style and place to go back to */
  RECT          fsrect;
#endif                                  /* MSWindows */
#ifdef SDLGraphics
  struct usdlwin *win;                  /* on-screen window, if any */
  struct ucanvas *pix;                  /* the canvas: all drawing goes here */
  struct ucanvas *initialPix;           /* image= contents, before mapping */
  struct ucanvas *iconpix;              /* iconimage= contents */
  int           iconic;                 /* NormalState, IconicState, ... */
  int           iconx, icony;           /* icon position (recorded only) */
  int           cursor;                 /* usdl cursor shape */
  struct usdlgl *gl;                    /* 3D: OpenGL context, framebuffer */
  struct ucanvas *comp;                 /* canvas plus subwindows, shown */
  int           recompose;              /* subwindows changed */
  int           border;                 /* subwindow border width, color */
  unsigned long bordercolor;
#endif                                  /* SDLGraphics */
#ifdef Graphics3D
  int            is_3D;        /* flag for 3D windows */
  int            canvas3d;     /* init_3dcanvas() has set it up */
  struct descrip funclist;    /* descriptor to hold list of 3d functions */
#if HAVE_LIBGL
#ifdef XWindows
  GLXContext    ctx;                    /* context for "gl" windows */
  GLXPbuffer    pbuf;                   /* what a hidden one draws on */
  int           pbufw, pbufh;           /* and its size */
  int           readw, readh;           /* the size when last read back */
#endif                                  /* XWindows */
#ifdef MSWindows
  HGLRC         ctx;
#endif                                  /* MSWindows */
#endif                                  /* HAVE_LIBGL */
  struct u3d_state *u3d;                /* shader-based renderer state, of its
                                           one OpenGL context and every
                                           binding to it */
  struct u3d_attrs start3d;             /* attributes the list starts with */
  struct u3d_attrs live3d;              /* a binding's own, during a walk */
  int           listserial;             /* the context whose attributes the
                                           end of the list has, or 0 */
  word          listattribs;            /* its last Attribs record, by place */
  int           listordered;            /* it is not drawn in its order */

  /* what is the same for all bindings of a 3D window */
  int           buffermode;             /* 3D buffering flag */
  int           selectionenabled;       /* selection is enabled */
  int           selectionrendermode;    /* selection code should be executed */
  char **       selectionnamelist;      /* all of the current used names  */
  int           selectionnamecount;     /* how many - used so far   */
  int           selectionnamelistsize;  /* current available size  */
  int           app_use_selection3D;    /* the application uses 3D selection */
  double        eyeupx, eyeupy, eyeupz;    /* eye up vector */
  double        eyedirx, eyediry, eyedirz; /* eye direction vector */
  double        eyeposx, eyeposy, eyeposz; /* eye position */
  double        fov;                    /* field of view angle */
  double        resolution;             /* of the 3D scene, 0 for full */
#endif                                  /* Graphics3D */
  int            no;          /* new field added for child windows */
} wstate, *wsp;

/*
 * Icon window file variables are actually pointers to "bindings"
 * of a window and a context.  They are allocated out of a global
 * array in rwinrsrc.c.  There is one binding per Icon window value.
 */
typedef struct _wbinding {
  int refcount;
  int serial;
  struct _wbinding *previous, *next;
  wcp context;
  wsp window;
} wbinding, *wbp;

struct wbind_list {
  struct _wbinding *child;
  struct wbind_list *next;
};

/*
 * Gamma Correction value to compensate for nonlinear monitor color response
 */
#ifndef GammaCorrection
#define GammaCorrection 2.5
#endif                                  /* GammaCorrection */

/*
 * Attributes
 */

#define A_ASCENT        1
#define A_BG            2
#define A_CANVAS        3
#define A_CEOL          4
#define A_CLIPH         5
#define A_CLIPW         6
#define A_CLIPX         7
#define A_CLIPY         8
#define A_COL           9
#define A_COLUMNS       10
#define A_CURSOR        11
#define A_DEPTH         12
#define A_DESCENT       13
#define A_DISPLAY       14
#define A_DISPLAYHEIGHT 15
#define A_DISPLAYWIDTH  16
#define A_DRAWOP        17
#define A_DX            18
#define A_DY            19
#define A_ECHO          20
#define A_FG            21
#define A_FHEIGHT       22
#define A_FILLSTYLE     23
#define A_FONT          24
#define A_FWIDTH        25
#define A_GAMMA         26
#define A_GEOMETRY      27
#define A_HEIGHT        28
#define A_ICONIC        29
#define A_ICONIMAGE     30
#define A_ICONLABEL     31
#define A_ICONPOS       32
#define A_IMAGE         33
#define A_INPUTMASK     34
#define A_LABEL         35
#define A_LEADING       36
#define A_LINES         37
#define A_LINESTYLE     38
#define A_LINEWIDTH     39
#define A_PATTERN       40
#define A_POINTERCOL    41
#define A_POINTERROW    42
#define A_POINTERX      43
#define A_POINTERY      44
#define A_POINTER       45
#define A_POS           46
#define A_POSX          47
#define A_POSY          48
#define A_RESIZE        49
#define A_REVERSE       50
#define A_RGBMODE       51
#define A_ROW           52
#define A_ROWS          53
#define A_SIZE          54
#define A_VISUAL        55
#define A_WIDTH         56
#define A_WINDOWLABEL   57
#define A_X             58
#define A_Y             59
#define A_SELECTION     60

/* 3D attributes */
#define A_DIM           61
#define A_EYE           62
#define A_EYEPOS        63
#define A_EYEDIR        64
#define A_EYEUP         65
#define A_LIGHT         66
#define A_LIGHT0        67
#define A_LIGHT1        68
#define A_LIGHT2        69
#define A_LIGHT3        70
#define A_LIGHT4        71
#define A_LIGHT5        72
#define A_LIGHT6        73
#define A_LIGHT7        74
#define A_TEXTURE       75
#define A_TEXMODE       76
#define A_TEXCOORD      77

#define A_TITLEBAR      78
#define A_BUFFERMODE    79
#define A_MESHMODE      80
#define A_SLICES        81
#define A_RINGS         82
#define A_PICK          83
#define A_NORMODE       84
#define A_FOV           85
#define A_GLVERSION     86
#define A_GLVENDOR      87
#define A_GLRENDERER    88
#define A_AA            89
#define A_FULLSCREEN    90
#define A_LAYER         91
#define A_OVERLAY       92
#define A_RESOLUTION    93
#define A_TEXFILTER     94
#define A_UTF8          95
#define A_CLIPBOARD     96
#define A_DPI           97
#define A_SAFEAREA      98

#define NUMATTRIBS      98

#define XICONSLEEP      20 /* milliseconds */
