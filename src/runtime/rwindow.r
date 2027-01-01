/*
 * File: rwindow.r
 *  non window-system-specific window support routines
 */

unsigned long ConsoleFlags = 0;                  /* Console flags */

#ifdef Graphics

static  int     colorphrase     (char *buf, long *r, long *g, long *b, long *a);
static  double  rgbval          (double n1, double n2, double hue);

static  int     setpos          (wbp w, char *s);
static  int     sicmp           (siptr sip1, siptr sip2);

/*
 * Global variables.
 *  A poll counter for use in interp.c,
 *  the binding for the console window - FILE * for simplicity,
 *  &col, &row, &x, &y, &interval, timestamp, and modifier keys.
 */

#ifndef Concurrent
int pollctr;
#endif                                  /* Concurrent */

FILE *ConsoleBinding = NULL;
/*
 * the global buffer used as work space for printing string, etc.
 * Initialized so it is not a common symbol: a common of this size
 * makes macOS ld align __DATA,__common to 32KB and then warn that
 * it has to reduce that to 16KB.
 */
char ConsoleStringBuf[MaxReadStr * 48] = { 0 };
char *ConsoleStringBufPtr = ConsoleStringBuf;

int canvas_serial, context_serial;

/* Used by the FreeType (3D) fonts subsystem. */
wfont gfont;
wfont *start_font, *end_font;

#ifdef MSWindows
extern wclrp scp;
extern HPALETTE palette;
extern int numColors;
#endif                                  /* MSWindows */

#ifndef MultiProgram
struct descrip amperX = {D_Integer};
struct descrip amperY = {D_Integer};
struct descrip amperCol = {D_Integer};
struct descrip amperRow = {D_Integer};
struct descrip amperInterval = {D_Integer};
struct descrip amperPick = {D_Null};
struct descrip lastEventWin = {D_Null};
int lastEvFWidth = 0, lastEvLeading = 0, lastEvAscent = 0;
uword xmod_control, xmod_shift, xmod_meta;
struct touchinfo amperTinfo;
struct descrip amperTouch = {D_Null};
#endif                                  /* MultiProgram */


/*
 * subscript the already-processed-events "queue" to index i.
 * used in "cooked mode" I/O to determine, e.g. how far to backspace.
 */
char *evquesub(wbp w, int i)
   {
   wsp ws = w->window;
   int j = ws->eQback+i;

   if (i < 0) {
      if (j < 0) j+= EQUEUELEN;
      else if (j > EQUEUELEN) j -= EQUEUELEN;
      return &(ws->eventQueue[j]);
      }
   else {
      /* "this isn't getting called in the forwards direction!\n" */
      return NULL;
      }
   }


/*
 * get event from window, assigning to &x, &y, and &interval
 *
 * returns 0 for success, -1 if window died or EOF, -2 for malformed queue,
 *    -3 if timeout expired
 */
static int getevent(wbp w, dptr res, int t);
static int is_pointer(dptr d);

int wgetevent(wbp w, dptr res, int t)
   {
   int r;

   hold_binding(w);             /* another thread may close w meanwhile */
   r = getevent(w, res, t);
   free_binding(w);
   return r;
   }

static int getevent(wbp w, dptr res, int t)
   {
   struct descrip ev[4], xdesc, ydesc;
   struct touchinfo ti;
   uword i;
   int retval;
   int waited = 0;

   if (wstates != NULL && wstates->next != NULL         /* if multiple windows*/
   && (BlkD(w->window->listp,List)->size == 0)) {       /* & queue is empty */
      while (BlkD(w->window->listp,List)->size == 0) {
#ifdef XWindows
         extern void postcursor(wbp);
         extern void scrubcursor(wbp);
         if (ISCLOSED(w)) {
            return -1;
            }
         if (ISCURSORON(w)) {
            postcursor(w);
            }
#endif                                  /* XWindows */
#ifdef SDLGraphics
         if (ISCLOSED(w))                       /* closed by another thread */
            return -1;
#endif                                  /* SDLGraphics */
#ifdef MSWindows
         if (ISCURSORON(w) && w->window->hasCaret == 0) {
            wsp ws = w->window;
            CreateCaret(ws->iconwin, NULL, FWIDTH(w), FHEIGHT(w));
            SetCaretBlinkTime(500);
            SetCaretPos(ws->x, ws->y - ASCENT(w));
            ShowCaret(ws->iconwin);
            ws->hasCaret = 1;
            }
#endif                                  /* MSWindows */
         if (pollevent() < 0)                           /* poll all windows */
            break;                                      /* break on error */
         if (BlkD(w->window->listp,List)->size > 0)
            break;
         if (t > 0 && waited >= t)                      /* timeout expired */
            break;
         /*
          * Every build waits here.  SDL graphics on MS Windows is neither
          * UNIX nor MSWindows: left out, it spun without counting the
          * time, and never timed out.
          */
#ifdef MSWindows
         Sleep(20);
         waited += 20;
#else                                   /* MSWindows */
         idelay(XICONSLEEP);
         waited += XICONSLEEP;
#endif                                  /* MSWindows */
         }
#ifdef XWindows
      if (ISCURSORON(w))
         scrubcursor(w);
#endif
      if (t > 0 && BlkD(w->window->listp,List)->size == 0 && waited >= t)
         return -3;                                     /* timeout expired */
      }

   retval = wgetq(w,ev,t,&ti);
   if (retval == -1)
      return -1;                                        /* window died */
   if (retval == -2)
      return -3;                                        /* timeout expired */

   *res = ev[0];
   xdesc = ev[1];
   ydesc = ev[2];
#ifdef Graphics3D
   amperPick = ev[3];
#endif                                  /* Graphics3D */

   if (xdesc.dword != D_Integer || ydesc.dword != D_Integer)
      return -2;                        /* malformed queue */

   IntVal(amperX) = IntVal(xdesc) & 0xFFFF;             /* &x */
   if (IntVal(amperX) >= 0x8000)
      IntVal(amperX) -= 0x10000;
   IntVal(amperY) = IntVal(ydesc) & 0xFFFF;             /* &y */
   if (IntVal(amperY) >= 0x8000)
      IntVal(amperY) -= 0x10000;
   /* a program that puts a negative position on the queue means a mouse */
   ti.finger = (IntVal(xdesc) < 0) ? 0 :
      (int)((IntVal(xdesc) >> EQ_FINGER_SHIFT) & EQ_FINGER_MASK);
   /*
    * A finger is always inside its window; one released at (-1,-1) was
    * taken away by the system or by a gesture, and is reported there
    * whatever dx and dy are.
    */
   if (!((ti.finger || (ti.has & TI_TAKEN)) &&
         IntVal(amperX) == -1 && IntVal(amperY) == -1)) {
      IntVal(amperX) -= w->context->dx;
      IntVal(amperY) -= w->context->dy;
      /* where dx and dy make that of a finger's place, it is a pixel off */
      if (ti.finger && IntVal(amperX) == -1 && IntVal(amperY) == -1)
         IntVal(amperX) = 0;
      }
   ti.has &= ~TI_POINTER;
   if (is_pointer(&ev[0])) {
      ti.has |= TI_POINTER;
      if (IntVal(ev[0]) != TOUCHPINCH)  /* a pinch is of no one finger */
         ti.has |= TI_FINGER;
      }
   ti.x = (int)IntVal(amperX);
   ti.y = (int)IntVal(amperY);
   MUTEX_LOCKID_CONTROLLED(MTX_EVENTWIN);
   ti.serial = amperTinfo.serial + 1;
   amperTinfo = ti;
   amperTouch = nulldesc;
   MUTEX_UNLOCKID(MTX_EVENTWIN);
   MakeInt(1 + XTOCOL(w,IntVal(amperX)), &(amperCol));  /* &col */
   MakeInt(YTOROW(w,IntVal(amperY)) , &(amperRow));     /* &row */

   xmod_control = IntVal(xdesc) & EQ_MOD_CONTROL;       /* &control */
   xmod_meta = IntVal(xdesc) & EQ_MOD_META;             /* &meta */
   xmod_shift = IntVal(xdesc) & EQ_MOD_SHIFT;           /* &shift */

   i = (((uword) IntVal(ydesc)) >> 16) & 0xFFF;         /* mantissa */
   i <<= 4 * ((((uword) IntVal(ydesc)) >> 28) & 0x7);   /* scale it */
   IntVal(amperInterval) = i;                           /* &interval */
   return 0;
   }

/*
 * get event from window (drop mouse events), no echo
 *
 * return: 1 = success, -1 = window died, -2 = malformed queue, -3 = EOF
 */
int wgetchne(wbp w, dptr res)
   {
   int i;

   while (1) {
      i = wgetevent(w,res,-1);
      if (i != 0)
         return i;
      if (is:string(*res)) {
#ifdef MSWindows
         if (*StrLoc(*res) == '\032') return -3; /* control-Z gives EOF */
#endif                                  /* MSWindows */
         return 1;
         }
      }
   }

/*
 * charkey(c, d) - d gets what Event() returns for a key that types the
 * character c: a string of one byte if it is in Latin-1, and of its UTF-8
 * bytes if not.  The strings last as long as the program.
 */
void charkey(int c, dptr d)
   {
   static char *pages[0x1100];
#ifdef Concurrent
   static pthread_mutex_t mtx = PTHREAD_MUTEX_INITIALIZER;
#endif                                  /* Concurrent */
   char *s;
   int n;

   if (c < 256 || c > 0x10FFFF) {
      StrLoc(*d) = (char *)&allchars[FromAscii(c) & 0xFF];
      SetStrLen(*d, 1);
      return;
      }
#ifdef Concurrent
   pthread_mutex_lock(&mtx);
#endif                                  /* Concurrent */
   if (pages[c >> 8] == NULL)           /* 256 characters, of up to 4 bytes */
      pages[c >> 8] = calloc(256, 4);
   s = pages[c >> 8];
   if (s != NULL) {
      s += 4 * (c & 0xFF);
      if (c < 0x800) {
         s[0] = 0xC0 | (c >> 6);
         s[1] = 0x80 | (c & 0x3F);
         }
      else if (c < 0x10000) {
         s[0] = 0xE0 | (c >> 12);
         s[1] = 0x80 | ((c >> 6) & 0x3F);
         s[2] = 0x80 | (c & 0x3F);
         }
      else {
         s[0] = 0xF0 | (c >> 18);
         s[1] = 0x80 | ((c >> 12) & 0x3F);
         s[2] = 0x80 | ((c >> 6) & 0x3F);
         s[3] = 0x80 | (c & 0x3F);
         }
      }
#ifdef Concurrent
   pthread_mutex_unlock(&mtx);
#endif                                  /* Concurrent */
   if (s == NULL) {                     /* no memory: its number */
      MakeInt(c, d);
      return;
      }
   n = (c < 0x800) ? 2 : (c < 0x10000) ? 3 : 4;
   StrLoc(*d) = s;
   SetStrLen(*d, n);
#ifdef UniconUnicode
   SetUniQual(*d);
   SetCpCount(*d, 1);
#endif                                  /* UniconUnicode */
   }

/*
 * get event from window (drop mouse events), with echo
 *
 * returns 1 for success, -1 if window died, -2 for malformed queue, -3 for EOF
 */
int wgetche(wbp w, dptr res)
   {
   int i;
   i = wgetchne(w,res);
   if (i != 1)
      return i;
   i = *StrLoc(*res);
   if ((0 <= i) && (i <= 127) && (ISECHOON(w))) {
      wputc(i, w);
      if (i == '\r') wputc((int)'\n', w); /* CR -> CR/LF */
      }
   return 1;
   }

/*
 * Get a window that has an event pending (queued)
 */
wsp getactivewindow()
   {
   static LONG next = 0;
   LONG i, j, nwindows = 0;
   wsp ptr, ws, stdws = NULL;
   extern FILE *ConsoleBinding;
   CURTSTATE();

   if (wstates == NULL) return NULL;
   for(ws = wstates; ws; ws=ws->next) nwindows++;
   if (ConsoleBinding) stdws = ((wbp)ConsoleBinding)->window;
   /*
    * make sure we are still in bounds
    */
   next %= nwindows;
   /*
    * position ptr on the next window to get events from
    */
   for (ptr = wstates, i = 0; i < next; i++, ptr = ptr->next);
   /*
    * Infinite loop, checking for an event somewhere, sleeping awhile
    * each iteration.
    */
   for (;;) {
      /*
       * Check for any new pending events.
       */
      switch (pollevent()) {
      case -1: ReturnErrNum(141, NULL);
      case 0: return NULL;
         }
      /*
       * go through windows, looking for one with an event pending
       */
      for (ws = ptr, i = 0, j = next + 1; i < nwindows;
           (ws = (ws->next) ? ws->next : wstates), i++, j++)
         if (ws != stdws && BlkD(ws->listp,List)->size > 0) {
            next = j;
            return ws;
            }
#if UNIX || VMS
      /*
       * couldn't find a pending event - wait awhile
       */
      idelay(XICONSLEEP);
#endif                                  /* UNIX || VMS */
      }
   }

/*
 * How many bytes each key added to what a read has so far, for the last
 * keys.  Two Latin-1 keys can type the same bytes as one key of another
 * script does in UTF-8, so the bytes do not tell a backspace how many of
 * them to take back.
 */
struct typedkeys {
   int n;
   long len[256];
   };

/*
 * addkey(w, s, l, max, key, k) - add the string that a key typed to the l
 * bytes before s, as far as there is room for max, and return how many there
 * are then.  The window keeps the bytes that do not fit, and oldkey(w, s,
 * max, k) gives them to the next read.  delkey(s, l, k) returns how many
 * there are after a backspace.
 */
static long addkey(wbp w, char *s, long l, long max, dptr key,
                   struct typedkeys *k)
   {
   long len = (long)StrLen(*key);       /* more than 1 for UTF-8 */
   long n = (len > max - l) ? max - l : len;

   if (n == 0) return l;
   if (k->n == ElemCount(k->len)) {     /* forget the older half */
      k->n /= 2;
      memmove(k->len, k->len + k->n, k->n * sizeof(k->len[0]));
      }
   k->len[k->n++] = n;
   memcpy(s, StrLoc(*key), n);
   if (len > n)
      MakeStr(StrLoc(*key) + n, len - n, &w->window->keyrest);
   return l + n;
   }

static long oldkey(wbp w, char *s, long max, struct typedkeys *k)
   {
   struct descrip rest;

   rest = w->window->keyrest;
   if (StrLen(rest) == 0) return 0;
   MakeStr("", 0, &w->window->keyrest);
   return addkey(w, s, 0, max, &rest, k);
   }

static long delkey(char *s, long l, struct typedkeys *k)
   {
   int n = 1, c;                        /* bytes of the last character */

   if (l == 0) return 0;
   if (k->n > 0) return l - k->len[--k->n];
   /* more backspaces in a row than k holds keys: go by the bytes */
   while (n < 4 && n < l && (s[-n] & 0xC0) == 0x80) n++;
   c = s[-n] & 0xFF;
   if (c < 0xC0 || n != ((c < 0xE0) ? 2 : (c < 0xF0) ? 3 : 4))
      n = 1;                            /* not UTF-8 */
   return l - n;
   }

/*
 * wlongread(s,elsize,nelem,f) -- read string from window for reads(w)
 *
 * returns length(>=0) for success, -1 if window died, -2 for malformed queue
 *  -3 on EOF
 */
int wlongread(char *s, int elsize, int nelem, FILE *f)
   {
   int c;
   tended char *ts = s;
   struct descrip foo;
   long n, l = 0, bytes = elsize * nelem;
   struct typedkeys keys;

   keys.n = 0;
   l = oldkey((wbp)f, ts, bytes, &keys);
   ts += l;
   while (l < bytes) {
     c = wgetche((wbp)f, &foo);
     if (c == -3 && l > 0)
        return l;
     if (c < 0)
        return c;
     c = *StrLoc(foo);
     switch(c) {
       case '\177':
       case '\010':
         n = delkey(ts, l, &keys);
         ts += n - l;                   /* s itself may have moved */
         l = n;
         break;
       default:
         n = addkey((wbp)f, ts, l, bytes, &foo, &keys);
         ts += n - l;
         l = n;
         break;
       }
     }
   return l;
   }

/*
 * wgetstrg(s,maxlen,f) -- get string from window for read(w) or !w
 *
 * returns length(>=0) for success, -1 if window died, -2 for malformed queue
 *  -3 for EOF, -4 if length was limited by maxi
 */
int wgetstrg(char *s, long  maxlen, FILE *f)
   {
   int c;
   tended char *ts = s;
   long n, l = 0;
   struct descrip foo;
   struct typedkeys keys;

   keys.n = 0;
   l = oldkey((wbp)f, ts, maxlen, &keys);
   ts += l;
   while (l < maxlen) {
      c = wgetche((wbp)f,&foo);
      if (c == -3 && l > 0)
         return l;
      if (c < 0)
         return c;
      c = *StrLoc(foo);
      switch(c) {
        case '\177':
        case '\010':
          n = delkey(ts, l, &keys);
          ts += n - l;                  /* s itself may have moved */
          l = n;
          break;
        case '\r':
        case '\n':
          return l;
        default:
          n = addkey((wbp)f, ts, l, maxlen, &foo, &keys);
          ts += n - l;
          l = n;
          break;
        }
      }
   return -4;
   }


/*
 * The window that last got an event, and its font metrics, belong to
 * the program, and any of its threads may set them.  Set and read them
 * together under MTX_EVENTWIN.
 */
void set_lasteventwin(dptr d)
{
   wbp w = BlkD(*d,File)->fd.wb;
   int fwidth = FWIDTH(w), leading = LEADING(w), ascent = ASCENT(w);

   MUTEX_LOCKID_CONTROLLED(MTX_EVENTWIN);
   lastEventWin = *d;
   lastEvFWidth = fwidth;
   lastEvLeading = leading;
   lastEvAscent = ascent;
   MUTEX_UNLOCKID(MTX_EVENTWIN);
}

/*
 * release_window(d) - the window value d is no longer open.  Returns 1 for
 * the one that closes it, which then lets go of its binding, and 0 if it was
 * closed before.
 */
int release_window(dptr d)
{
   int first;

   MUTEX_LOCKID_CONTROLLED(MTX_EVENTWIN);
   first = (BlkD(*d,File)->status != Fs_Window);
   BlkLoc(*d)->File.status = Fs_Window;
   MUTEX_UNLOCKID(MTX_EVENTWIN);
   return first;
}

/*
 * Assignment side-effects for &x,&y,&row,&col
 */
int xyrowcol(dptr dx)
{
   MUTEX_LOCKID_CONTROLLED(MTX_EVENTWIN);
   if (VarLoc(*dx) == &amperX) { /* update &col too */
      wbp w;
      if (!is:file(lastEventWin) ||
          ((BlkD(lastEventWin,File)->status & Fs_Window) == 0) ||
          ((BlkD(lastEventWin,File)->status & (Fs_Read|Fs_Write)) == 0)) {
         MakeInt(1 + IntVal(amperX)/lastEvFWidth, &amperCol);
         }
      else {
         w = BlkD(lastEventWin,File)->fd.wb;
         MakeInt(1 + XTOCOL(w, IntVal(amperX)), &amperCol);
         }
      }
   else if (VarLoc(*dx) == &amperY) { /* update &row too */
      wbp w;
      if (!is:file(lastEventWin) ||
          ((BlkD(lastEventWin,File)->status & Fs_Window) == 0) ||
          ((BlkD(lastEventWin,File)->status & (Fs_Read|Fs_Write)) == 0)) {
         MakeInt(IntVal(amperY) / lastEvLeading + 1, &amperRow);
         }
      else {
         w = BlkD(lastEventWin,File)->fd.wb;
         MakeInt(YTOROW(w, IntVal(amperY)), &amperRow);
         }
      }
   else if (VarLoc(*dx) == &amperCol) { /* update &x too */
      wbp w;
      if (!is:file(lastEventWin) ||
          ((BlkD(lastEventWin,File)->status & Fs_Window) == 0) ||
          ((BlkD(lastEventWin,File)->status & (Fs_Read|Fs_Write)) == 0)) {
         MakeInt((IntVal(amperCol) - 1) * lastEvFWidth, &amperX);
         }
      else {
         w = BlkD(lastEventWin,File)->fd.wb;
         MakeInt(COLTOX(w, IntVal(amperCol)), &amperX);
         }
      }
   else if (VarLoc(*dx) == &amperRow) { /* update &y too */
      wbp w;
      if (!is:file(lastEventWin) ||
          ((BlkD(lastEventWin,File)->status & Fs_Window) == 0) ||
          ((BlkD(lastEventWin,File)->status & (Fs_Read|Fs_Write)) == 0)) {
         MakeInt((IntVal(amperRow)-1) * lastEvLeading + lastEvAscent, &amperY);
         }
      else {
         w = BlkD(lastEventWin,File)->fd.wb;
         MakeInt(ROWTOY(w, IntVal(amperRow)), &amperY);
         }
      }
   MUTEX_UNLOCKID(MTX_EVENTWIN);
   return 0;
   }

/* linkfiletowindow - link in the Icon file block with an (opened) window */
void linkfiletowindow(wbp w, struct b_file *fl)
{
   w->window->filep.dword = D_File;
   BlkLoc(w->window->filep) = (union block *)fl;
   MUTEX_LOCKID_CONTROLLED(MTX_EVENTWIN);
   if (is:null(lastEventWin)) {
      lastEventWin = w->window->filep;
      lastEvFWidth = FWIDTH(w);
      lastEvLeading = LEADING(w);
      lastEvAscent = ASCENT(w);
      }
   MUTEX_UNLOCKID(MTX_EVENTWIN);
}


/*
 * Touches and gestures.
 *
 * A window knows what touches it: the fingers that are down in it, and the
 * mouse as finger 0 while its left button is down.  From that come the
 * records of Touches() and the gestures &tap, &hold, &swipe and &pinch,
 * which a window reports if g is in its input mask.  A window system calls
 * touch_event() for each press, move and release.  When it has handled all
 * the events there are, it asks touch_due() how long until touch_act() has
 * something to report.  All are for the thread that delivers events;
 * MTX_EVENTWIN guards what other threads read.
 */
#define HOLD_MS         500             /* a finger that rests is a hold */
#define TAP_MS          300             /* one that lifts sooner is a tap */
#define SWIPE_MS        500
#define STOP_MS         100             /* one that rests so long stopped */
#define TAPS_MS         300             /* between the taps of a double tap */
#define TAP_MM          2.0             /* how far a finger that rests moves */
#define TAPS_MM         6.0
#define SWIPE_MM        8.0
#define PINCH_MM        1.0

#define TOUCH_NONE      0               /* nothing is down */
#define TOUCH_ONE       1               /* may be a tap, a hold or a swipe */
#define TOUCH_MANY      2               /* two or more: may be a pinch */
#define TOUCH_OVER      3               /* what is down makes no gesture */

struct touchpt {
   struct touchinfo i;                  /* as it is now */
   double pressure;                     /* the greatest so far */
   int told;                            /* its press went to the program */
   int x0, y0;                          /* where and when it went down */
   uword t0;
   int px, py;                          /* where it was at the last pinch */
   int x1, y1, x2, y2;                  /* two places that it passed, */
   uword t1, t2;                        /*  40 ms or more apart */
   uword tmove;                         /* when it last moved */
   };

/* an event that has more to tell than its queue entry holds */
struct touchnote {
   word ecode, x, y;                    /* the three values of the entry */
   uword seq;                           /* how many values were queued before */
   struct touchinfo i;
   };

struct touches {
   struct touchpt *pts;
   int n, size;                         /* how many are down */
   int state;                           /* one of TOUCH_... */
   int moved;                           /* one finger: it does not rest */
   int pinched;                         /* a pinch was reported, */
   int padpinch;                        /*  or one of a touchpad */
   int dirty;                           /* fingers moved since */
   int taps;                            /* in a row, and where and when the */
   int tapx, tapy;                      /*  last one was */
   uword tapt;
   uword t;                             /* time of the last event, */
   unsigned long now;                   /*  when it was handled */
   long f;                              /*  and its modifier keys */
   struct touchnote *notes;             /* a ring, oldest first */
   int nfirst, ncount, nsize;
   uword nput;                          /* how many values were queued */
   };

#define MAXNOTES 4096                   /* of events that nobody takes */

static void evq_puts(wsp ws, dptr d, int n, struct touchinfo *ti);

static struct touches *touches_of(wsp ws)
   {
   if (ws->touches == NULL)
      ws->touches = calloc(1, sizeof(struct touches));
   return ws->touches;
   }

void touch_free(wsp ws)
   {
   if (ws->touches != NULL) {
      free(ws->touches->pts);
      free(ws->touches->notes);
      free(ws->touches);
      ws->touches = NULL;
      }
   }

/*
 * Keep what ti tells of the event with values d for evq_get().  A program
 * may take events off the list itself, see Pending(), and add some, so what
 * a note is for is told by the values, and it is dropped when its event
 * can't be on the list any more.  MTX_EVENTWIN is held.
 */
static void note_put(wsp ws, dptr d, struct touchinfo *ti)
   {
   struct touches *tp = touches_of(ws);
   struct touchnote *np;
   int i, size;

   if (tp == NULL) return;
   if (tp->ncount == tp->nsize) {
      if (tp->nsize >= MAXNOTES) {
         tp->nfirst = (tp->nfirst + 1) % tp->nsize;
         tp->ncount--;
         }
      else {
         size = tp->nsize ? 2 * tp->nsize : 32;
         if ((np = malloc(size * sizeof(*np))) == NULL) return;
         for (i = 0; i < tp->ncount; i++)
            np[i] = tp->notes[(tp->nfirst + i) % tp->nsize];
         free(tp->notes);
         tp->notes = np;
         tp->nsize = size;
         tp->nfirst = 0;
         }
      }
   np = &tp->notes[(tp->nfirst + tp->ncount++) % tp->nsize];
   np->ecode = IntVal(d[0]);
   np->x = IntVal(d[1]);
   np->y = IntVal(d[2]);
   np->seq = tp->nput;
   np->i = *ti;
   }

/*
 * The note for the event with values d, taken off a list that had size
 * values; drop those before it.
 */
static void note_get(wsp ws, dptr d, word size, struct touchinfo *ti)
   {
   struct touches *tp = ws->touches;
   struct touchnote *np;
   int i;

   if (tp == NULL || !is:integer(d[0]) || !is:integer(d[1]) ||
       !is:integer(d[2]))
      return;
   while (tp->ncount > 0 &&
          tp->nput - tp->notes[tp->nfirst].seq > (uword)size) {
      tp->nfirst = (tp->nfirst + 1) % tp->nsize;
      tp->ncount--;
      }
   for (i = 0; i < tp->ncount; i++) {
      np = &tp->notes[(tp->nfirst + i) % tp->nsize];
      if (np->ecode == IntVal(d[0]) && np->x == IntVal(d[1]) &&
          np->y == IntVal(d[2])) {
         *ti = np->i;
         tp->nfirst = (tp->nfirst + i + 1) % tp->nsize;
         tp->ncount -= i + 1;
         return;
         }
      }
   }

static int is_gesture(word ecode)
   {
   return ecode <= TOUCHTAP && ecode >= TOUCHPINCH;
   }

/* events of a mouse or a finger, the only ones that &touch is about */
static int is_pointer(dptr d)
   {
   return is:integer(*d) &&
      ((IntVal(*d) <= MOUSELEFT && IntVal(*d) >= MOUSERIGHTDRAG) ||
       IntVal(*d) == MOUSEMOVED || is_gesture(IntVal(*d)));
   }

/* queue a gesture */
static void gesture(wsp ws, word ecode, struct touchinfo *ti, uword t)
   {
   struct descrip d;

   if (!(ws->inputmask & GestureInputMask)) return;
   MakeInt(ecode, &d);
   qtouch(ws, &d, ti, t, ws->touches->f);
   }

/*
 * A gesture takes over: a drag under way ends, for a program that has one
 * at all.  With t in the mask it is told of every finger and decides itself.
 */
static void end_drags(wsp ws, uword t)
   {
   struct touches *tp = ws->touches;
   struct touchinfo ti;
   struct descrip d;
   int i;

   if (!(ws->inputmask & GestureInputMask) || (ws->inputmask & TouchInputMask))
      return;
   for (i = 0; i < tp->n; i++)
      if (tp->pts[i].told) {
         tp->pts[i].told = 0;
         memset(&ti, 0, sizeof(ti));
         ti.finger = tp->pts[i].i.finger;
         ti.has = TI_TAKEN | (tp->pts[i].i.has & TI_MOUSE);
         ti.x = ti.y = -1;
         MakeInt(MOUSELEFTUP, &d);
         qtouch(ws, &d, &ti, t, tp->f);
         }
   }

/* measure the pinch from here */
static void pinch_from(struct touches *tp)
   {
   int i;
   for (i = 0; i < tp->n; i++) {
      tp->pts[i].px = tp->pts[i].i.x;
      tp->pts[i].py = tp->pts[i].i.y;
      }
   tp->dirty = 0;
   }

/*
 * Report the pinch since the last one.  It is the move, turn and scaling
 * that takes the fingers' places then to those now with the least error, so
 * it is the same for two fingers as for more.
 */
static void pinch(wsp ws, uword t)
   {
   struct touches *tp = ws->touches;
   struct touchinfo ti;
   double cx = 0.0, cy = 0.0, px = 0.0, py = 0.0;
   double a = 0.0, b = 0.0, c = 0.0, ax, ay, bx, by, slop;
   int i, moved = 0;

   if (!tp->dirty) return;
   tp->dirty = 0;
   if (!tp->pinched) {
      slop = PINCH_MM * touch_ppmm(ws);
      for (i = 0; i < tp->n; i++)
         if (hypot(tp->pts[i].i.x - tp->pts[i].px,
                   tp->pts[i].i.y - tp->pts[i].py) > slop)
            moved = 1;
      if (!moved) return;
      }
   for (i = 0; i < tp->n; i++) {
      cx += tp->pts[i].i.x;
      cy += tp->pts[i].i.y;
      px += tp->pts[i].px;
      py += tp->pts[i].py;
      }
   cx /= tp->n;  cy /= tp->n;  px /= tp->n;  py /= tp->n;
   for (i = 0; i < tp->n; i++) {
      ax = tp->pts[i].px - px;
      ay = tp->pts[i].py - py;
      bx = tp->pts[i].i.x - cx;
      by = tp->pts[i].i.y - cy;
      a += ax * bx + ay * by;
      b += ax * by - ay * bx;
      c += ax * ax + ay * ay;
      }
   memset(&ti, 0, sizeof(ti));
   ti.has = TI_FINGERS | TI_MOVE | TI_REALMOVE | TI_SCALE;
   ti.fingers = tp->n;
   ti.x = (int)floor(cx + 0.5);
   ti.y = (int)floor(cy + 0.5);
   ti.dx = cx - px;
   ti.dy = cy - py;
   ti.scale = 1.0;
   if (c > 0.0 && (a != 0.0 || b != 0.0)) {
      ti.scale = hypot(a, b) / c;
      ti.turn = atan2(b, a) * 180.0 / Pi;
      }
   if (!tp->pinched) {
      tp->pinched = 1;
      end_drags(ws, t);
      }
   pinch_from(tp);
   gesture(ws, TOUCHPINCH, &ti, t);
   }

/* the pinch is over; its last event is one with no fingers */
static void pinch_end(wsp ws, uword t)
   {
   struct touches *tp = ws->touches;
   struct touchinfo ti;
   double x = 0.0, y = 0.0;
   int i;

   if (!tp->pinched) return;
   tp->pinched = 0;
   memset(&ti, 0, sizeof(ti));
   ti.has = TI_FINGERS;
   for (i = 0; i < tp->n; i++) {
      x += tp->pts[i].i.x;
      y += tp->pts[i].i.y;
      }
   ti.x = (int)floor(x / tp->n + 0.5);
   ti.y = (int)floor(y / tp->n + 0.5);
   gesture(ws, TOUCHPINCH, &ti, t);
   }

/*
 * A pinch that a touchpad reports, where the program cannot see fingers;
 * ti says where the mouse is and gives the scale, or no fingers at the end.
 * A system may also end one of fingers on a screen here, which made a pinch
 * of their own.
 */
void touch_pinch(wsp ws, struct touchinfo *ti, uword t, long f)
   {
   struct touches *tp = touches_of(ws);
   if (tp == NULL || tp->state == TOUCH_MANY) return;
   if (ti->fingers == 0 && !tp->padpinch) return;
   tp->padpinch = (ti->fingers > 0);
   tp->f = f;
   gesture(ws, TOUCHPINCH, ti, t);
   }

/* the pixels in d millimetres of window ws */
#define MM(ws, d) ((d) * touch_ppmm(ws))

/*
 * What happened to the finger or button in ti: TOUCH_DOWN, TOUCH_MOVE,
 * TOUCH_UP, or TOUCH_GONE if the system took it away.  A press has gone to
 * the program before, if TOUCH_TOLD is set; its moves and its release are
 * queued here.  t is the time of the event, f the modifier keys and now the
 * time by the clock that touch_due() goes by.  Returns 0 if the window did
 * not see it go down.
 */
int touch_event(wsp ws, struct touchinfo *ti, int what, uword t, long f,
                unsigned long now)
   {
   struct touches *tp = touches_of(ws);
   struct touchpt *pp;
   struct touchinfo last;
   struct descrip d;
   int i, told = what & TOUCH_TOLD;
   double dist;

   if (tp == NULL) return 0;
   what &= ~TOUCH_TOLD;
   tp->t = t;
   tp->now = now;
   tp->f = f;
   for (i = 0; i < tp->n && tp->pts[i].i.finger != ti->finger; i++)
      ;
   if (what == TOUCH_DOWN) {
      if (i < tp->n)                    /* its release never came */
         touch_lost(ws, ti->finger);
      if (tp->state == TOUCH_MANY)
         pinch(ws, t);
      if (tp->n == tp->size) {
         int size = tp->size ? 2 * tp->size : 4;
         if ((pp = malloc(size * sizeof(*pp))) == NULL) return 0;
         if (tp->n > 0) memcpy(pp, tp->pts, tp->n * sizeof(*pp));
         MUTEX_LOCKID_CONTROLLED(MTX_EVENTWIN);
         free(tp->pts);
         tp->pts = pp;
         tp->size = size;
         MUTEX_UNLOCKID(MTX_EVENTWIN);
         }
      pp = &tp->pts[tp->n];
      memset(pp, 0, sizeof(*pp));
      pp->i = *ti;
      pp->pressure = ti->pressure;
      pp->told = told;
      pp->x0 = pp->x1 = pp->x2 = ti->x;
      pp->y0 = pp->y1 = pp->y2 = ti->y;
      pp->t0 = pp->t1 = pp->t2 = pp->tmove = t;
      MUTEX_LOCKID_CONTROLLED(MTX_EVENTWIN);
      tp->n++;
      MUTEX_UNLOCKID(MTX_EVENTWIN);
      tp->moved = 0;
      tp->state = (tp->n == 1) ? TOUCH_ONE : TOUCH_MANY;
      pinch_from(tp);
      return 1;
      }
   if (i == tp->n) return 0;

   pp = &tp->pts[i];
   last = pp->i;
   /* it stays what it was when it went down */
   ti->has = (ti->has & ~TI_MOUSE) | (last.has & TI_MOUSE);
   if (what != TOUCH_GONE) {
      MUTEX_LOCKID_CONTROLLED(MTX_EVENTWIN);
      pp->i = *ti;
      MUTEX_UNLOCKID(MTX_EVENTWIN);
      if (ti->pressure > pp->pressure)
         pp->pressure = ti->pressure;
      if (tp->state == TOUCH_ONE && !tp->moved &&
          hypot(ti->x - pp->x0, ti->y - pp->y0) >= MM(ws, TAP_MM))
         tp->moved = 1;
      if (tp->state == TOUCH_MANY &&
          (ti->x != last.x || ti->y != last.y))
         tp->dirty = 1;
      }
   if (what == TOUCH_MOVE) {
      if (pp->told) {
         MakeInt(MOUSELEFTDRAG, &d);
         qtouch(ws, &d, ti, t, f);
         }
      if (ti->x != last.x || ti->y != last.y) pp->tmove = t;
      if (t - pp->t2 >= 40) {
         pp->x1 = pp->x2;  pp->y1 = pp->y2;  pp->t1 = pp->t2;
         pp->x2 = ti->x;   pp->y2 = ti->y;   pp->t2 = t;
         }
      return 1;
      }

   /*
    * It lifts.  A gesture tells of the finger as it last touched, and of
    * its greatest pressure: what the release reports is nothing or little.
    */
   if (tp->state == TOUCH_MANY) {
      pinch(ws, t);
      if (tp->n <= 2) {
         pinch_end(ws, t);
         tp->state = TOUCH_OVER;
         }
      }
   told = pp->told;
   if (told) {
      MakeInt(MOUSELEFTUP, &d);
      qtouch(ws, &d, ti, t, f);
      }
   if (tp->state == TOUCH_ONE && what == TOUCH_UP) {
      last.x = ti->x;
      last.y = ti->y;
      last.has |= TI_FINGERS;
      last.fingers = 1;
      last.pressure = pp->pressure;
      dist = hypot(ti->x - pp->x0, ti->y - pp->y0);
      if (!tp->moved && t - pp->t0 <= TAP_MS) {
         if (pp->t0 - tp->tapt > TAPS_MS ||
             hypot(ti->x - tp->tapx, ti->y - tp->tapy) > MM(ws, TAPS_MM))
            tp->taps = 0;
         last.has |= TI_TAPS;
         last.taps = ++tp->taps;
         tp->tapx = ti->x;
         tp->tapy = ti->y;
         tp->tapt = t;
         gesture(ws, TOUCHTAP, &last, t);
         }
      else if (dist > MM(ws, SWIPE_MM) && t - pp->t0 <= SWIPE_MS) {
         last.has |= TI_MOVE | TI_SPEED;
         last.dx = ti->x - pp->x0;
         last.dy = ti->y - pp->y0;
         last.speed = (t - pp->tmove > STOP_MS) ? 0.0 :
                      hypot(ti->x - pp->x1, ti->y - pp->y1) * 1000.0 /
                      (double)(t > pp->t1 ? t - pp->t1 : 1);
         gesture(ws, TOUCHSWIPE, &last, t);
         }
      }
   MUTEX_LOCKID_CONTROLLED(MTX_EVENTWIN);
   tp->n--;
   for (; i < tp->n; i++)
      tp->pts[i] = tp->pts[i + 1];
   MUTEX_UNLOCKID(MTX_EVENTWIN);
   if (tp->n == 0)
      tp->state = TOUCH_NONE;
   else if (tp->state == TOUCH_ONE)
      tp->state = TOUCH_OVER;
   pinch_from(tp);
   return 1;
   }

/*
 * The milliseconds after which touch_act() has something to do, or -1.
 */
int touch_due(wsp ws, unsigned long now)
   {
   struct touches *tp = ws->touches;
   uword rests;

   if (tp == NULL || tp->n == 0 || !(ws->inputmask & GestureInputMask))
      return -1;
   if (tp->state == TOUCH_MANY)
      return tp->dirty ? 0 : -1;
   if (tp->state != TOUCH_ONE || tp->moved)
      return -1;
   rests = tp->t - tp->pts[0].t0 + (now - tp->now);
   return (rests < HOLD_MS) ? (int)(HOLD_MS - rests) : 0;
   }

/*
 * Report the hold that is due, or the pinch that the moves since the last
 * call add up to: fingers that move together arrive one after the other.
 */
void touch_act(wsp ws, unsigned long now)
   {
   struct touches *tp = ws->touches;
   struct touchinfo ti;
   uword t;

   if (touch_due(ws, now) != 0) return;
   if (tp->state == TOUCH_MANY) {
      pinch(ws, tp->t);
      return;
      }
   t = tp->t + (now - tp->now);
   ti = tp->pts[0].i;
   ti.has |= TI_FINGERS;
   ti.fingers = 1;
   tp->state = TOUCH_OVER;
   end_drags(ws, t);
   gesture(ws, TOUCHHOLD, &ti, t);
   }

/*
 * A finger or the mouse is down no more, but the window is not told.
 */
void touch_lost(wsp ws, int finger)
   {
   struct touches *tp = ws->touches;
   int i;

   if (tp == NULL) return;
   for (i = 0; i < tp->n && tp->pts[i].i.finger != finger; i++)
      ;
   if (i == tp->n) return;
   if (tp->state == TOUCH_MANY)
      pinch_end(ws, tp->t);
   MUTEX_LOCKID_CONTROLLED(MTX_EVENTWIN);
   tp->n--;
   for (; i < tp->n; i++)
      tp->pts[i] = tp->pts[i + 1];
   MUTEX_UNLOCKID(MTX_EVENTWIN);
   tp->state = (tp->n == 0) ? TOUCH_NONE : TOUCH_OVER;
   }

/* put an integer or a real in field i of record r, if it is known */
#begdef TouchInt(i, known, v)
   if (known)
      MakeInt(v, &(BlkD(r, Record)->fields[i]));
#enddef                                 /* TouchInt */

#begdef TouchReal(i, known, v)
   if (known) {
      /* a device's float has no more than four places worth reading */
      x = floor((v) * 10000.0 + 0.5) / 10000.0;
      MakeRealAlc(x, &f);
      BlkD(r, Record)->fields[i] = f;
      }
#enddef                                 /* TouchReal */

/*
 * Make *d the record of what ti tells.  Fails if ti is not of a finger, a
 * mouse or a gesture.
 */
static int touch_value(struct touchinfo *ti, dptr d)
   {
   tended struct descrip r, f;
   struct b_record *rp;
   struct touchinfo i = *ti;
   dptr constr;
   double x;
   int n;

   if (!(i.has & TI_POINTER)) return Failed;
   if ((constr = rec_structor("touch")) == NULL)
      ReturnErrNum(305, RunError);
   n = (int)BlkD(*constr, Proc)->nfields;
   Protect(rp = alcrecd(n, BlkLoc(*constr)), return RunError);
   r.dword = D_Record;
   r.vword.bptr = (union block *)rp;
   while (--n >= 0)
      rp->fields[n] = nulldesc;
   f = nulldesc;
   TouchInt(0, i.has & TI_FINGER, i.finger)
   TouchInt(1, 1, i.x)
   TouchInt(2, 1, i.y)
   TouchReal(3, i.has & TI_PRESSURE, i.pressure)
   TouchReal(4, i.has & TI_SIZE, i.size)
   TouchReal(5, i.has & TI_ANGLE, i.angle)
   TouchInt(6, i.has & TI_FINGERS, i.fingers)
   if (i.has & TI_REALMOVE) {
      TouchReal(7, 1, i.dx)
      TouchReal(8, 1, i.dy)
      }
   else {
      TouchInt(7, i.has & TI_MOVE, (word)i.dx)
      TouchInt(8, i.has & TI_MOVE, (word)i.dy)
      }
   TouchReal(9, i.has & TI_SCALE, i.scale)
   TouchReal(10, i.has & TI_SCALE, i.turn)
   TouchReal(11, i.has & TI_SPEED, i.speed)
   TouchInt(12, i.has & TI_TAPS, i.taps)
   *d = r;
   return Succeeded;
   }

/*
 * Make *d the value of &touch: the record of what ti tells, which *made
 * keeps until the next event.  Another thread may take that event meanwhile.
 */
int touch_last(struct touchinfo *ti, dptr made, dptr d)
   {
   struct touchinfo i;
   int r;

   MUTEX_LOCKID_CONTROLLED(MTX_EVENTWIN);
   i = *ti;
   *d = *made;
   MUTEX_UNLOCKID(MTX_EVENTWIN);
   if (!is:null(*d)) return Succeeded;
   if ((r = touch_value(&i, d)) != Succeeded) return r;
   MUTEX_LOCKID_CONTROLLED(MTX_EVENTWIN);
   if (ti->serial == i.serial) {
      if (is:null(*made)) *made = *d;
      else *d = *made;                  /* another thread made it first */
      }
   MUTEX_UNLOCKID(MTX_EVENTWIN);
   return Succeeded;
   }

/*
 * Make *d the list of what touches w now, the oldest first.
 */
int touch_list(wbp w, dptr d)
   {
   tended struct descrip l, r;
   struct touchinfo *ip = NULL;
   struct touches *tp;
   struct b_list *hp;
   int i, n = 0;

   MUTEX_LOCKID_CONTROLLED(MTX_EVENTWIN);
   tp = w->window->touches;
   if (tp != NULL && tp->n > 0 &&
       (ip = malloc(tp->n * sizeof(*ip))) != NULL)
      for (n = 0; n < tp->n; n++)
         ip[n] = tp->pts[n].i;
   MUTEX_UNLOCKID(MTX_EVENTWIN);
   Protect(hp = alclist(0, n > MinListSlots ? n : MinListSlots),
           { free(ip); return RunError; });
   l.dword = D_List;
   BlkLoc(l) = (union block *)hp;
   for (i = 0; i < n; i++) {
      ip[i].has |= TI_POINTER;
      ip[i].x -= w->context->dx;
      ip[i].y -= w->context->dy;
      r = nulldesc;
      if (touch_value(&ip[i], &r) != Succeeded) {
         free(ip);
         return RunError;
         }
      c_put(&l, &r);
      }
   free(ip);
   *d = l;
   return Succeeded;
   }

/*
 * The names of keys that type no character of their own, by the codes that
 * query_keys() gives.  Every other key is named by its character without
 * modifiers.
 */
static struct { int kc; char *name; } keynames[] = {
   {' ', "space"}, {'\r', "enter"}, {'\n', "enter"}, {'\t', "tab"},
   {'\b', "backspace"}, {27, "escape"}, {127, "delete"},
   {0xFFFF, "delete"}, {0xFF9F, "delete"}, {0xFF1B, "escape"},
   {0xFF08, "backspace"}, {0xFF09, "tab"}, {0xFE20, "tab"},
   {0xFF0D, "enter"}, {0xFF8D, "enter"},
   {0xFF50, "home"}, {0xFF95, "home"}, {0xFF51, "left"}, {0xFF96, "left"},
   {0xFF52, "up"}, {0xFF97, "up"}, {0xFF53, "right"}, {0xFF98, "right"},
   {0xFF54, "down"}, {0xFF99, "down"}, {0xFF55, "pageup"},
   {0xFF9A, "pageup"}, {0xFF56, "pagedown"}, {0xFF9B, "pagedown"},
   {0xFF57, "end"}, {0xFF9C, "end"}, {0xFF63, "insert"},
   {0xFF9E, "insert"}, {0xFFE1, "shift"}, {0xFFE2, "shift"},
   {0xFFE3, "control"}, {0xFFE4, "control"}, {0xFFE7, "meta"},
   {0xFFE8, "meta"}, {0xFFE9, "meta"}, {0xFFEA, "meta"},
   {0xFFBE, "f1"}, {0xFFBF, "f2"}, {0xFFC0, "f3"}, {0xFFC1, "f4"},
   {0xFFC2, "f5"}, {0xFFC3, "f6"}, {0xFFC4, "f7"}, {0xFFC5, "f8"},
   {0xFFC6, "f9"}, {0xFFC7, "f10"}, {0xFFC8, "f11"}, {0xFFC9, "f12"},
   };

#define NKEYNAMES ((int)(sizeof(keynames) / sizeof(keynames[0])))

static int key_named(int kc)
   {
   int i;

   for (i = 0; i < NKEYNAMES && keynames[i].kc != kc; i++)
      ;
   return i;
   }

/* make *d the name of the key with this code */
void key_name(int kc, dptr d)
   {
   int i = key_named(kc);

   if (i < NKEYNAMES) {
      StrLoc(*d) = keynames[i].name;
      SetStrLen(*d, strlen(keynames[i].name));
      }
   else
      charkey(kc, d);
   }

/*
 * Make *k, a string, the name that key_name() gives for that key.  Returns 0
 * if no key can have it: a name that is not in the table, or more than one
 * character.
 */
int key_canonical(dptr k)
   {
   char *s = StrLoc(*k);
   word n = StrLen(*k);
   int i;

   if (n == 1) {
      i = *s & 0xFF;
      key_name((i >= 'A' && i <= 'Z') ? i + 32 : i, k);
      return 1;
      }
   for (i = 0; i < NKEYNAMES; i++)
      if (n == (word)strlen(keynames[i].name) &&
          !strncasecmp(s, keynames[i].name, n)) {
         StrLoc(*k) = keynames[i].name;
         return 1;
         }
   for (i = 1; i < n && (s[i] & 0xC0) == 0x80; i++)
      ;
   return n > 1 && n <= 4 && i == n && (s[0] & 0xC0) == 0xC0;
   }

/*
 * The codes of the keys that are held down in window w now, each name once.
 */
int keys_down(wbp w, int *codes, int max)
   {
   int i, j, k, m, n = query_keys(w, codes, max);

   for (i = m = 0; i < n; i++) {
      if (codes[i] >= 'A' && codes[i] <= 'Z') codes[i] += 32;
      k = key_named(codes[i]);
      if (k == NKEYNAMES && codes[i] >= 0xFE00 && codes[i] <= 0xFFFF)
         continue;                      /* a key such as Num Lock */
      /* the first code of that name, for one of two Shift keys */
      if (k < NKEYNAMES)
         for (j = 0; j < k; j++)
            if (!strcmp(keynames[j].name, keynames[k].name)) {
               codes[i] = keynames[j].kc;
               break;
               }
      for (j = 0; j < m && codes[j] != codes[i]; j++)
         ;
      if (j == m) codes[m++] = codes[i];
      }
   return m;
   }

/*
 * Enqueue an event, encoding time interval and key state with x and y values.
 */
void qevent( wsp ws,         /* canvas */
             dptr e,         /* event code (descriptor pointer) */
             int x, int y,   /* x and y values */
             uword t,        /* ms clock value */
             long f)         /* modifier key flags */
   {
   struct touchinfo ti;

   memset(&ti, 0, sizeof(ti));
   ti.x = x;
   ti.y = y;
   qtouch(ws, e, &ti, t, f);
   }

/*
 * Enqueue an event of the finger, mouse or gesture that ti describes.
 */
void qtouch(wsp ws, dptr e, struct touchinfo *ti, uword t, long f)
   {
   struct descrip d[3];
   uword ivl, mod;
   int expo;

   mod = 0;                             /* set modifier key bits */
   if (f & ControlMask) mod |= EQ_MOD_CONTROL;
   if (f & Mod1Mask)    mod |= EQ_MOD_META;
   if (f & ShiftMask)   mod |= EQ_MOD_SHIFT;

   if (t != ~(uword)0) {                /* if clock value supplied */
      if (ws->timestamp == 0)           /* if first time */
         ws->timestamp = t;
      if (t < ws->timestamp)            /* if clock went backwards */
         t = ws->timestamp;
      ivl = t - ws->timestamp;          /* calc interval in milliseconds */
      ws->timestamp = t;                /* save new clock value */
      expo = 0;
      while (ivl >= 0x1000) {           /* if too big */
         ivl >>= 4;                     /* reduce significance */
         expo += 0x1000;                /* bump exponent */
         }
      ivl += expo;                      /* combine exponent with mantissa */
      }
   else
      ivl = 0;                          /* report 0 if interval unknown */

   d[0] = *e;
   d[1].dword = d[2].dword = D_Integer;
   IntVal(d[1]) = mod | (ti->x & 0xFFFF);
   if (!(ti->has & TI_MOUSE))
      IntVal(d[1]) |= (word)(ti->finger & EQ_FINGER_MASK) << EQ_FINGER_SHIFT;
   IntVal(d[2]) = (ivl << 16) | (ti->y & 0xFFFF);
   evq_puts(ws, d, 3, ti);
   }

/*
 * A thread that handles X11's or SDL's events adds to a window's event
 * queue while another one takes from it.  MTX_EVENTWIN keeps the queue whole
 * and the entries of an event together.
 *
 * evq_put(ws, d, n) - put the n values of d on the event queue of ws
 */
void evq_put(wsp ws, dptr d, int n)
   {
   evq_puts(ws, d, n, NULL);
   }

/* the same for an event that ti describes, with what the entry lacks */
static void evq_puts(wsp ws, dptr d, int n, struct touchinfo *ti)
   {
   int i;

   MUTEX_LOCKID_CONTROLLED(MTX_EVENTWIN);
   if (ti != NULL && (ti->has & ~(TI_POINTER | TI_FINGER | TI_MOUSE)))
      note_put(ws, d, ti);
   for (i = 0; i < n; i++)
      c_put(&(ws->listp), &d[i]);
   if (ws->touches != NULL)
      ws->touches->nput += n;
   MUTEX_UNLOCKID(MTX_EVENTWIN);
   }

#ifdef Graphics3D
/*
 * evq_picking(ws, on) - while on, a redraw of ws looks for what the mouse
 *  picks and puts a list of it after the event of the mouse press, which
 *  stays on the queue until then.
 */
void evq_picking(wsp ws, int on)
   {
   MUTEX_LOCKID_CONTROLLED(MTX_EVENTWIN);
   ws->selectionrendermode = on;
   MUTEX_UNLOCKID(MTX_EVENTWIN);
   }
#endif                                  /* Graphics3D */

/*
 * evq_get(ws, d, ti) - take the first event off the event queue of ws: d[0]
 *  gets the event, noted as an echo if it is a string, d[1] and d[2] get x
 *  and y, and d[3] the list of what was picked in 3D, or &null.  d[1] is
 *  &null if the queue is malformed.  ti gets what else is known of a finger
 *  or a gesture.  Returns 0 if there is no event to take.
 */
int evq_get(wsp ws, dptr d, struct touchinfo *ti)
   {
   int got;
   word size;
   struct b_list *hp;
   struct descrip pick;

   memset(ti, 0, sizeof(*ti));
   MUTEX_LOCKID_CONTROLLED(MTX_EVENTWIN);
   hp = BlkD(ws->listp, List);
   d[1] = d[2] = d[3] = pick = nulldesc;
#ifdef Graphics3D
   if (ws->selectionrendermode && hp->size <= 3) {
      MUTEX_UNLOCKID(MTX_EVENTWIN);
      return 0;
      }
#endif                                  /* Graphics3D */
   size = hp->size;
   got = c_get(hp, d);
   if (got && hp->size >= 2) {
      c_get(hp, &d[1]);
      c_get(hp, &d[2]);
      note_get(ws, d, size, ti);
      if (hp->size > 0) {
         c_traverse(hp, &pick, 0);
         if (is:list(pick))
            c_get(hp, &d[3]);
         }
      }
   if (got && Qual(*d)) {
      ws->eventQueue[ws->eQfront++] = *StrLoc(*d);
      if (ws->eQfront >= EQUEUELEN)
         ws->eQfront = 0;
      ws->eQback = ws->eQfront;
      }
   MUTEX_UNLOCKID(MTX_EVENTWIN);
   return got;
   }

/*
 * setpos() - set (move) canvas position on the screen
 */
static int setpos(wbp w, char *s)
   {
   char *s2, tmp[32];
   int posx, posy;

   s2 = s;
   while (isspace(*s2)) s2++;
   if (!isdigit(*s2) && (*s2 != '-')) return RunError;
   posx = atol(s2);
   if (*s2 == '-') s2++;
   while (isdigit(*s2)) s2++;
   if (*s2 == '.') {
      s2++;
      while (isdigit(*s2)) s2++;
      }
   if (*s2++ != ',') return RunError;
   if (!isdigit(*s2) && (*s2 != '-')) return RunError;
   posy = atol(s2);
   if (*s2 == '-') s2++;
   while (isdigit(*s2)) s2++;
   if (*s2 == '.') {
      s2++;
      while (isdigit(*s2)) s2++;
      }
   if (*s2) return RunError;
   if (posx < 0) {
      if (posy < 0) sprintf(tmp,"%d%d",posx,posy);
      else sprintf(tmp,"%d+%d",posx,posy);
      }
   else {
      if (posy < 0) sprintf(tmp,"+%d%d",posx,posy);
      else sprintf(tmp,"+%d+%d",posx,posy);
      }
   w->window->real_posx = posx;
   w->window->real_posy = posy;
   return setgeometry(w,tmp);
   }

/*
 * setsize() - set canvas size
 */
int setsize(wbp w, char *s)
   {
   char *s2, tmp[32];
   int width, height;

   s2 = s;
   while (isspace(*s2)) s2++;
   if (!isdigit(*s2) && (*s2 != '-')) return RunError;
   width = atol(s2);
   if (*s2 == '-') s2++;
   while (isdigit(*s2)) s2++;
   if (*s2 == '.') {
      s2++;
      while (isdigit(*s2)) s2++;
      }
   if (*s2++ != ',') return RunError;
   height = atol(s2);
   if (*s2 == '-') s2++;
   while (isdigit(*s2)) s2++;
   if (*s2 == '.') {
      s2++;
      while (isdigit(*s2)) s2++;
      }
   if (*s2) return RunError;
   sprintf(tmp,"%dx%d",width,height);
   return setgeometry(w,tmp);
   }

/*
 * Set an RGB mode. Allowed values are 24, 48, auto, and normalized.
 * norm and normal are accepted abbreviations of normalized.
 */
int setrgbmode(wbp w, char *s)
{
   if (!strcmp(s, "48")) { w->context->rgbmode = 2; return Succeeded; }
   else if (!strcmp(s, "24")) { w->context->rgbmode = 1; return Succeeded; }
   else if (!strcmp(s, "auto")) { w->context->rgbmode = 0; return Succeeded; }
   else if (!strcmp(s, "normalized") || !strcmp(s, "normal") ||
            !strcmp(s, "norm")) { w->context->rgbmode = 3; return Succeeded; }
   return Failed;
}


/*
 * src/common/filepart.c defines FILE *flog, the file itself is part of libucommon.
 * On MacOS iconc fails to find the symbol flog even though it is linking libucommon.
 * If we call a function in filepart.c, it forces clang on MacOS to not
 * optimize out filepart.c symbols inclduing flog avoiding the link error.
 *
 * This unused function is a hack to fix iconc on MacOS until someone finds a way
 * to make clang not "too smart"
 */
void call_filepart_openlog_because_macOS_clang_is_too_smart() {
  char *trash="random";
  openlog(trash);
}

/*
 * put a string out to a window using the current attributes
 */
void wputstr(wbp w, char *s, int len)
   {
   char *s2, *copy = NULL;
   tended struct descrip result;

#ifdef ConsoleWindow
   /*
    * &output/&errout are marked as windows while their descriptor still
    * holds stdout or stderr.  Do not treat that FILE as a window.
    */
   if (w == NULL) return;
   if ((FILE *)w == stdout || (FILE *)w == stderr) {
      w = (wbp)OpenConsole();
      if (w == NULL) return;
      }
#endif                                  /* ConsoleWindow */

   /* turn off the cursor */
   hidecrsr(w->window);

   if ( (FILE *) w == stdout || (FILE *) w == stderr || (FILE *) w == ConsoleBinding) {
      if (flog) fprintf(flog, "%*s", len, s);
      }



#ifdef ScrollingConsoleWin
#undef fprintf
   if (w == (wbp)ConsoleBinding) {
      wstate *ws = w->window;
      char *catenation;
      int i, j=0;
      for(i=0; i<len; i++)
         if (s[i]=='\n') j++;
      geteditregion(ws->child, &result);

      while (StrLen(result) + len + j + 1 > 32700) {
         while((StrLen(result) > 0) && (StrLoc(result)[0] != '\n')) {
            StrLoc(result) ++;
            SetStrLen(result, StrLen(result) - 1);
            }
         if (StrLen(result) > 0) {
            StrLoc(result)++; SetStrLen(result, StrLen(result) - 1);
            }
         }

        reserve(Strings, StrLen(result) + len + j + 1);
        catenation = alcstr(StrLoc(result), StrLen(result));
        alcstr(s, len+j);

        { int i, k=0;
        for(i=0; i<len; i++) {
           if (s[i] == '\n')
              catenation[StrLen(result) + k++] = '\r';
           catenation[StrLen(result) + k++] = s[i];
           }
        }
        alcstr("\0", 1);
        seteditregion(ws->child, catenation);
        movechild(ws->child, 0, 0, ws->width, ws->height);
        setfocusonchild(ws, ws->child, ws->width, ws->height);
        setchildselection(ws, ws->child, StrLen(result), StrLen(result)+len);
        return;
        }
#define fprintf Consolefprintf
#endif                                  /* ScrollingConsoleWin */

   /*
    * A collection can move the string while drawing waits for a lock.
    */
   if (len <= 0 || (copy = malloc(len)) == NULL)
      len = 0;
   else
      s = s2 = memcpy(copy, s, len);

   while (len > 0) {
      /*
       * find a chunk of printable text
       */
#ifdef MSWindows
      while (len > 0) {
         if (IsDBCSLeadByte(*s2)) {
            s2++; s2++; len--; len--;
            }
         else if (isprint(*s2)) {
            s2++; len--;
            }
         else break;
         }
#else                                   /* MSWindows */
      while (len > 0 && (isprint(*s2) ||
                         (w->context->utf8 && (*s2 & 0x80)))) {
         s2++; len--;
         }
#endif                                  /* MSWindows */
      /*
       * if a chunk was parsed, write it out
       */
      if (s2 != s)
         xdis(w, s, s2 - s);
      /*
       * put the 'unprintable' character, if didn't just hit the end
       */
      if (len-- > 0) {
         wputc(*s2++, w);
         }
    s = s2;
    }
  free(copy);

  /* show the cursor again */
  UpdateCursorPos(w->window, w->context);
  showcrsr(w->window);
}


/*
 * Structures and tables used for color parsing.
 *  Tables must be kept lexically sorted.
 */

typedef struct {        /* color name entry */
   char name[8];        /* basic color name */
   char ish[12];        /* -ish form */
   short hue;           /* hue, in degrees */
   char lgt;            /* lightness, as percentage */
   char sat;            /* saturation, as percentage */
} colrname;

typedef struct {        /* arbitrary lookup entry */
   char word[15];       /* word */
   char val;            /* value, as percentage */
} colrmod;

static colrname colortable[] = {                /* known colors */
   /* color       ish-form     hue  lgt  sat */
   { "black",    "blackish",     0,   0,   0 },
   { "blue",     "bluish",     240,  50, 100 },
   { "brown",    "brownish",    30,  25, 100 },
   { "cyan",     "cyanish",    180,  50, 100 },
   { "gray",     "grayish",      0,  50,   0 },
   { "green",    "greenish",   120,  50, 100 },
   { "grey",     "greyish",      0,  50,   0 },
   { "magenta",  "magentaish", 300,  50, 100 },
   { "orange",   "orangish",    15,  50, 100 },
   { "pink",     "pinkish",    345,  75, 100 },
   { "purple",   "purplish",   270,  50, 100 },
   { "red",      "reddish",      0,  50, 100 },
   { "violet",   "violetish",  270,  75, 100 },
   { "white",    "whitish",      0, 100,   0 },
   { "yellow",   "yellowish",   60,  50, 100 },
   };

static colrmod lighttable[] = {                 /* lightness modifiers */
   { "dark",       0 },
   { "deep",       0 },         /* = very dark (see code) */
   { "light",    100 },
   { "medium",    50 },
   { "pale",     100 },         /* = very light (see code) */
   };

static colrmod sattable[] = {                   /* saturation levels */
   { "moderate",  50 },
   { "strong",    75 },
   { "vivid",    100 },
   { "weak",      25 },
   };

static colrmod transptable[] = {                /* transparency levels */
   { "dull",  75 },                             /* alias for subtranslucent */
   { "opaque",  100 },
   { "subtranslucent",  75 },
   { "subtransparent",  25 },
   { "translucent",  50 },
   { "transparent",  5 },
   };

#ifdef Graphics3D
static char *texturetable[] = {
   "brick",
   "carpet",
   "cloth",
   "clouds",
   "concrete",
   "dirt",
   "glass",
   "grass",
   "grill",
   "hair",
   "iron",
   "marble",
   "metal",
   "leaf",
   "leather",
   "plastic",
   "sand",
   "skin",
   "sky"
   "snow",
   "stone",
   "tile",
   "water",
   "wood",
   };

static int texturephrase(char *buf, long *r, long *g, long *b, long *a);
#endif                                  /* Graphics3D */

/*
 *  parsecolor(w, s, &r, &g, &b, &a) - parse a color specification
 *
 *  parsecolor interprets a color specification and produces r/g/b values
 *  scaled linearly from 0 to 65535.  parsecolor returns Succeeded or Failed.
 *
 *  An Icon color specification can be any of the forms
 *
 *     #rgb                     (hexadecimal digits)
 *     #rgba
 *     #rrggbb
 *     #rrggbbaa
 *     #rrrgggbbb               (note: no 3 digit rrrgggbbbaaa)
 *     #rrrrggggbbbb
 *     #rrrrggggbbbbaaaa
 *     nnnnn,nnnnn,nnnnn        (numbers, interpret by rgbmode)
 *     <Icon color phrase>
 *     <native color spec>
 *
 *  The comma-separated numbers format can be 24-bit, 48-bit, or normalized.
 */

int parsecolor(wbp w, char *buf, long *r, long *g, long *b, long *a)
   {
   int len, mul;
#ifdef Graphics3D
   int alpha = 0;                       /* set when the text gives one */
#endif                                  /* Graphics3D */
   char c;
   double dr, dg, db, da = 1.0;

   *r = *g = *b = 0L;
   *a = 65535;

   /* trim leading spaces */
   while (isspace(*buf))
      buf++;

   /* neither numbers nor a name begin with # */
   if (*buf == '#')
      goto hexadecimal;

#ifdef Graphics3D
   /* try interpreting as four comma-separated numbers */
   if (sscanf(buf, "%lf,%lf,%lf,%lf%c", &dr, &dg, &db, &da, &c) == 4) {
      *a = da;
      alpha = 1;
      goto RGBnums;
      }
#endif                                  /* Graphics3D */

   /* try interpreting as three comma-separated numbers */
   if (sscanf(buf, "%lf,%lf,%lf%c", &dr, &dg, &db, &c) == 3) {
#ifdef Graphics3D
RGBnums:
#endif                                  /* Graphics3D */
      *r = dr;
      *g = dg;
      *b = db;

      if (w && w->context && w->context->rgbmode == 0) { /* auto */
         /* see if we need to revert it to 48-bit mode. */
         if (dr>=256 || dg>=256 || db>=256) {
            w->context->rgbmode = 2;
            }
         }

      if (w && w->context)
      switch (w->context->rgbmode) {
      case 0:                   /* nonreverted auto treated as 24-bit color */
#ifdef Graphics3D
                                /* unless you are in 3D using normalized */
         if (w->context->is_3D && dr>=0 && dr<=1.0 &&
             dg>=0 && dg<=1.0 && db>=0 && db<=1.0 && da>=0 && da<=1.0)
            goto normalized;
#endif                                  /* Graphics3D */
      case 1:                   /* convert app 24-bit color to 48-bits */
         *r *= 257;
         *g *= 257;
         *b *= 257;
#ifdef Graphics3D
         if (alpha && w->context->is_3D)        /* on the same scale */
            *a *= 257;
#endif                                  /* Graphics3D */
         break;
      case 2:                   /* no-op, 48 bit color is internal default */
         break;
      case 3:
#ifdef Graphics3D
normalized:
#endif                                  /* Graphics3D */
         *r = dr * 65535;
         *g = dg * 65535;
         *b = db * 65535;
         *a = da * 65535;
         }


      if (*r>=0 && *r<=65535 && *g>=0 && *g<=65535 && *b>=0 && *b<=65535 &&
          *a>=0 && *a<=65535)
         return Succeeded;
      else
         return Failed;
      }

#ifdef Graphics3D
   if (texturephrase(buf, r, g, b, a)) {
      return Failed; /* not handling textures yet */
      }
   else
#endif                                  /* Graphics3D */

   /* try interpreting as a color phrase or as a native color spec */
   if (colorphrase(buf, r, g, b, a) || nativecolor(w, buf, r, g, b))
      return Succeeded;
   else
      return Failed;

hexadecimal:
   {
   long v[4] = {0, 0, 0, 0};
   int i, n, digits;

   buf++;
   for (len = 0; isxdigit((unsigned char)buf[len]); len++);
   if (isalnum((unsigned char)buf[len]))
      return Failed;
   switch (len) {
      case  3:  digits = 1;  mul = 0x1111;  break;
      case  4:  digits = 1;  mul = 0x1111;  break;
      case  6:  digits = 2;  mul = 0x0101;  break;
      case  8:  digits = 2;  mul = 0x0101;  break;
      case  9:  digits = 3;  mul = 0x0010;  break;
      case 12:  digits = 4;  mul = 0x0001;  break;
      case 16:  digits = 4;  mul = 0x0001;  break;
      default:  return Failed;
      }
   if (buf[len] != '\0')
      return Failed;
   for (i = 0; i < len; i++) {
      n = buf[i];
      n = isdigit(n) ? n - '0' : tolower(n) - 'a' + 10;
      v[i / digits] = v[i / digits] * 16 + n;
      }
   *r = v[0] * mul;
   *g = v[1] * mul;
   *b = v[2] * mul;
   if (len / digits == 4)
      *a = v[3] * mul;
   return Succeeded;
   }
   }

/*
 * color_name(s,r,g,b,buf,n) - the name to keep, at most n-1 characters, for
 *  the color that s specifies and parsecolor() gave as r,g,b.  A longer
 *  specification, with leading zeros for a start, is written in hexadecimal,
 *  which means the same color in every rgbmode.
 */
char *color_name(char *s, long r, long g, long b, char *buf, size_t n)
   {
   if (strlen(s) < n)
      strcpy(buf, s);
   else
      snprintf(buf, n, "#%04lx%04lx%04lx", r, g, b);
   return buf;
   }

#ifdef Graphics3D
int mystrcmp(char *s1, char *s2)
{
   return strcmp(*(char **)s1, s2);
}

/*
 * texturephrase(s, &r, &g, &b, &texture) -- parse Unicon colored texture
 */
static int texturephrase(char *buf, long *r, long *g, long *b, long *a)
   {
   char buf2[128];
   char *p, *p2;
   int texture;

   if (strlen(buf) > 127) return 0;
   strcpy(buf2, buf);
   p = buf2+strlen(buf2)-1;
   while (*p == ' ' || *p == '\t') *p-- = '\0';
   p = buf2;
   while ((p2 = strchr(p, ' ')) || (p2 = strchr(p, '\t'))) p = p2+1;
   /*
    * p is at this point the last word in the texture phrase, see
    * if it is a texture.
    */
   p2 = qsearch(p, (char *)texturetable,
                ElemCount(texturetable), ElemSize(texturetable), mystrcmp);
   if (p2) {
      texture = ((char **)p2 - texturetable) + 1;
      if (p != buf2) {
         p--;
         *p = '\0';
         if (colorphrase(buf2, r, g, b, a)) return texture;
         else return 0;
         }
      else return -texture;
      }
   return 0;
   }
#endif                                  /* Graphics3D */

/*
 *  colorphrase(s, &r, &g, &b, &a) -- parse Icon color phrase.
 *
 *  A Unicon color phrase matches the pattern
 *
 *   transparent
 *   subtransparent                           weak
 *   translucent                 pale         moderate
 *   subtranslucent              light        strong
 * [ opaque     ]        [[very] medium ]   [ vivid    ]   [color[ish]]   color
 *                               dark
 *                               deep
 *
 *  where "color" is any of:
 *
 *          black gray grey white pink violet brown
 *          red orange yellow green cyan blue purple magenta
 *
 *  A single space or hyphen separates each word from its neighbor.  The
 *  default lightness is "medium", and the default saturation is "vivid".
 *  The default diaphaneity is "opaque".
 *
 *  "pale" means "very light"; "deep" means "very dark".
 *
 *  This naming scheme is based loosely on
 *      A New Color-Naming System for Graphics Languages
 *      Toby Berk, Lee Brownston, and Arie Kaufman
 *      IEEE Computer Graphics & Applications, May 1982
 */

static int colorphrase(char *buf, long *r, long *g, long *b, long *a)
   {
   int len, very;
   char c, *p, *ebuf, cbuffer[MAXCOLORNAME];
   float lgt, sat, blend, bl2, m1, m2, alpha;
   float h1, l1, s1, h2, l2, s2, r2, g2, b2;

   alpha = 1.0;
   lgt = -1.0;                          /* default no lightness mod */
   sat =  1.0;                          /* default vivid saturation */
   len = strlen(buf);
   while (len > 0 && isspace((unsigned char)buf[len-1]))
      len--;                            /* trim trailing spaces */

   if (len == 0 || len >= sizeof(cbuffer))
      return 0;                         /* empty, or too long for valid spec */

   /*
    * copy spec, lowering case and replacing spaces and hyphens with NULs.
    * Copy only the len characters checked above: the trailing spaces
    * trimmed from the count are not in it, and need not fit in cbuffer.
    */
   for(p = cbuffer; p < cbuffer + len; p++, buf++) {
      c = *buf;
      if (isupper(c)) *p = tolower(c);
      else if (c == ' ' || c == '-') *p = '\0';
      else *p = c;
      }
   *p = '\0';

   buf = cbuffer;
   ebuf = buf + len;

   /* check for diaphaneity adjective */
   p = qsearch(buf, (char *)transptable,
      ElemCount(transptable), ElemSize(transptable), strcmp);

   if (p) {
      /* skip past word */
      buf += strlen(buf) + 1;
      if (buf >= ebuf)
         return 0;
      /* save diaphaneity value, but ignore "opaque" */
      if ((((colrmod *)p) -> val) != 100)
         alpha = ((colrmod *)p) -> val / 100.0;
      }

   /* check for "very" */
   if (strcmp(buf, "very") == 0) {
      very = 1;
      buf += strlen(buf) + 1;
      if (buf >= ebuf)
         return 0;
      }
   else
      very = 0;

   /* check for lightness adjective */
   p = qsearch(buf, (char *)lighttable,
      ElemCount(lighttable), ElemSize(lighttable), strcmp);
   if (p) {
      /* set the "very" flag for "pale" or "deep" */
      if (strcmp(buf, "pale") == 0)
         very = 1;                      /* pale = very light */
      else if (strcmp(buf, "deep") == 0)
         very = 1;                      /* deep = very dark */
      /* skip past word */
      buf += strlen(buf) + 1;
      if (buf >= ebuf)
         return 0;
      /* save lightness value, but ignore "medium" */
      if ((((colrmod *)p) -> val) != 50)
         lgt = ((colrmod *)p) -> val / 100.0;
      }
   else if (very)
      return 0;

   /* check for saturation adjective */
   p = qsearch(buf, (char *)sattable,
      ElemCount(sattable), ElemSize(sattable), strcmp);
   if (p) {
      sat = ((colrmod *)p) -> val / 100.0;
      buf += strlen(buf) + 1;
      if (buf >= ebuf)
         return 0;
      }

   if (buf + strlen(buf) >= ebuf)
      blend = h1 = l1 = s1 = 0.0;               /* only one word left */
   else {
      /* we have two (or more) name words; get the first */
      if ((p = qsearch(buf, colortable[0].name,
            ElemCount(colortable), ElemSize(colortable), strcmp)) != NULL) {
         blend = 0.5;
         }
      else if ((p = qsearch(buf, colortable[0].ish,
            ElemCount(colortable), ElemSize(colortable), strcmp)) != NULL) {
         p -= sizeof(colortable[0].name);
         blend = 0.25;
         }
      else
         return 0;

      h1 = ((colrname *)p) -> hue;
      l1 = ((colrname *)p) -> lgt / 100.0;
      s1 = ((colrname *)p) -> sat / 100.0;
      buf += strlen(buf) + 1;
      }

   /* process second (or only) name word */
   p = qsearch(buf, colortable[0].name,
      ElemCount(colortable), ElemSize(colortable), strcmp);
   if (!p || buf + strlen(buf) < ebuf)
      return 0;
   h2 = ((colrname *)p) -> hue;
   l2 = ((colrname *)p) -> lgt / 100.0;
   s2 = ((colrname *)p) -> sat / 100.0;

   /* at this point we know we have a valid spec */

   /* interpolate hls specs */
   if (blend > 0) {
      bl2 = 1.0 - blend;

      if (s1 == 0.0)
         ; /* use h2 unchanged */
      else if (s2 == 0.0)
         h2 = h1;
      else if (h2 - h1 > 180)
         h2 = blend * h1 + bl2 * (h2 - 360);
      else if (h1 - h2 > 180)
         h2 = blend * (h1 - 360) + bl2 * h2;
      else
         h2 = blend * h1 + bl2 * h2;
      if (h2 < 0)
         h2 += 360;

      l2 = blend * l1 + bl2 * l2;
      s2 = blend * s1 + bl2 * s2;
      }

   /* apply saturation and lightness modifiers */
   if (lgt >= 0.0) {
      if (very)
         l2 = (2 * lgt + l2) / 3.0;
      else
         l2 = (lgt + 2 * l2) / 3.0;
      }
   s2 *= sat;

   /* convert h2,l2,s2 to r2,g2,b2 */
   /* from Foley & Van Dam, 1st edition, p. 619 */
   /* beware of dangerous typos in 2nd edition */
   if (s2 == 0)
      r2 = g2 = b2 = l2;
   else {
      if (l2 < 0.5)
         m2 = l2 * (1 + s2);
      else
         m2 = l2 + s2 - l2 * s2;
      m1 = 2 * l2 - m2;
      r2 = rgbval(m1, m2, h2 + 120);
      g2 = rgbval(m1, m2, h2);
      b2 = rgbval(m1, m2, h2 - 120);
      }

   /* scale and convert the calculated result */
   *r = 65535 * r2;
   *g = 65535 * g2;
   *b = 65535 * b2;
   *a = 65535 * alpha;

   return 1;
   }

/*
 * rgbval(n1, n2, hue) - helper function for HLS to RGB conversion
 */
static double rgbval(double n1, double n2, double hue)
   {
   if (hue > 360)
      hue -= 360;
   else if (hue < 0)
      hue += 360;

   if (hue < 60)
      return n1 + (n2 - n1) * hue / 60.0;
   else if (hue < 180)
      return n2;
   else if (hue < 240)
      return n1 + (n2 - n1) * (240 - hue) / 60.0;
   else
      return n1;
   }

/*
 *  Functions and data for reading and writing GIF and JPEG images
 */

#define GifSeparator    0x2C    /* (',') beginning of image */
#define GifTerminator   0x3B    /* (';') end of image */
#define GifExtension    0x21    /* ('!') extension block */
#define GifControlExt   0xF9    /*       graphic control extension label */
#define GifEmpty        -1      /* internal flag indicating no prefix */

#define GifTableSize    4096    /* maximum number of entries in table */
#define GifBlockSize    255     /* size of output block */

typedef struct lzwnode {        /* structure of LZW encoding tree node */
   unsigned short tcode;                /* token code */
   unsigned short child;        /* first child node */
   unsigned short sibling;      /* next sibling */
   } lzwnode;

#if HAVE_LIBJPEG
struct my_error_mgr { /* a part of JPEG error handling */
  struct jpeg_error_mgr pub;    /* "public" fields */
  jmp_buf setjmp_buffer;        /* for return to caller */
};

typedef struct my_error_mgr * my_error_ptr; /* a part of error handling */
#endif                                  /* HAVE_LIBJPEG */

static  int     gfread          (char *fn, int p);
static  int     gfheader        (FILE *f);
static  int     gfskip          (FILE *f);
static  void    gfcontrol       (FILE *f);
static  int     gfimhdr         (FILE *f);
static  int     gfmap           (FILE *f, int p);
static  int     gfsetup         (void);
static  int     gfrdata         (FILE *f);
static  int     gfrcode         (FILE *f);
static  void    gfinsert        (int prev, int c);
static  int     gffirst         (int c);
static  void    gfgen           (int c);
static  void    gfput           (int b);

static  int     gfwrite         (wbp w, char *filename,
                                   int x, int y, int width, int height);
static  int     bmpwrite        (wbp w, char *filename,
                                   int x, int y, int width, int height);
static  void    gfpack          (unsigned char *data, long len,
                                   struct palentry *paltbl);
static  void    gfmktree        (lzwnode *tree);
static  void    gfout           (int tcode);
static  void    gfdump          (void);

static FILE *gf_f;                      /* input file */

static int gf_gcmap, gf_lcmap;          /* global color map? local color map? */
static int gf_nbits;                    /* number of bits per pixel */
static int gf_ilace;                    /* interlace flag */
static int gf_width, gf_height;         /* image size */

static short *gf_prefix, *gf_suffix;    /* prefix and suffix tables */
static int gf_free;                     /* next free position */

static struct palentry *gf_paltbl;      /* palette table */
static unsigned char *gf_string;        /* image string */
static unsigned char *gf_nxt, *gf_lim;  /* store pointer and its limit */
static int gf_row, gf_step;             /* current row and step size */

static int gf_cdsize;                   /* code size */
static int gf_clear, gf_eoi;            /* values of CLEAR and EOI codes */
static int gf_lzwbits, gf_lzwmask;      /* current bits per code */

static unsigned char *gf_obuf;          /* output buffer */
static unsigned long gf_curr;           /* current partial byte(s) */
static int gf_valid;                    /* number of valid bits */
static int gf_rem;                      /* remaining bytes in this block */

/*
 * Construct Icon-style paltbl from BMP-style colortable
 */
struct palentry *bmp_paltbl(int n, int *colortable)
{
   int i;
   struct palentry *pt;
   if (!(pt=(struct palentry *)calloc(256, sizeof(struct palentry))))
      return NULL;
   for(i=0;i<n;i++) {
      pt[i].used = pt[i].valid = 1;
      pt[i].transpt = 0;
      pt[i].clr.red = ((unsigned char)((char *)(colortable+i))[2]) * 257;
      pt[i].clr.green = ((unsigned char)((char *)(colortable+i))[1]) * 257;
      pt[i].clr.blue = ((unsigned char)((char *)(colortable+i))[0]) * 257;
      }
   return pt;
}

/*
 * Little-endian fields of a BMP header.
 */
static long bmp_le32(unsigned char *b)
{
   return (long)((unsigned long)b[0] | ((unsigned long)b[1] << 8) |
                 ((unsigned long)b[2] << 16) | ((unsigned long)b[3] << 24));
}

static int bmp_le16(unsigned char *b)
{
   return b[0] | (b[1] << 8);
}

/*
 * bmp_mask() - find where a bit-field color mask sits: its shift and width.
 */
static void bmp_mask(unsigned long m, int *shift, int *bits)
{
   *shift = *bits = 0;
   if (m == 0) return;
   while (!(m & 1)) { m >>= 1; (*shift)++; }
   while (m & 1) { m >>= 1; (*bits)++; }
}

/*
 * bmp_chan() - scale the bits of a color channel to the range 0 - 255.
 */
static int bmp_chan(unsigned long px, int shift, int bits)
{
   unsigned long v, max;
   if (bits == 0) return 0;
   v = (px >> shift) & ((1UL << bits) - 1);
   if (bits >= 8) return (int)(v >> (bits - 8));
   max = (1UL << bits) - 1;
   return (int)((v * 255 + max / 2) / max);
}

/*
 * readBMP() - BMP file reader, patterned after readGIF().
 *
 * Reads BMP files with 1, 4 or 8 bits per pixel and a color table,
 * uncompressed or (4 and 8 bits) run-length encoded, and files with 16,
 * 24 or 32 bits per pixel, uncompressed or (16 and 32 bits) with color
 * bit fields.  Both the Windows header and the older OS/2 one are read.
 * The file stores pixels as blue, green, red; imd->format says which
 * order the caller wants.  Rows are padded to a multiple of four bytes,
 * and are stored bottom up unless the height is negative.
 */
int readBMP(char *filename, int p, struct imgdata *imd)
{
  FILE *f;
  unsigned char hdr[70], *row = NULL, *data = NULL, *rle = NULL;
  int *colortable = NULL;
  long offbits, hdrsize, stride, i, rlelen = 0;
  int width, height, topdown = 0, bitcount, compression, numcolors, entsize;
  int x, y, outbpp, shift[3], bits[3];
  unsigned long mask[3];

  if ((f = fopen(filename, "rb")) == NULL) return Failed;
  if (fread(hdr, 1, 26, f) < 26 || hdr[0] != 'B' || hdr[1] != 'M') {
     fclose(f);
     return Failed;
     }
  offbits = bmp_le32(hdr+10);
  hdrsize = bmp_le32(hdr+14);
  if (hdrsize == 12) {                          /* OS/2 BITMAPCOREHEADER */
     width = bmp_le16(hdr+18);
     height = (short)bmp_le16(hdr+20);
     bitcount = bmp_le16(hdr+24);
     compression = 0;
     numcolors = 0;
     entsize = 3;
     }
  else {
     if (hdrsize < 40 || fread(hdr+26, 1, 28, f) < 28) {
        fclose(f);
        return Failed;
        }
     width = (int)bmp_le32(hdr+18);
     height = (int)bmp_le32(hdr+22);
     bitcount = bmp_le16(hdr+28);
     compression = (int)bmp_le32(hdr+30);
     numcolors = (int)bmp_le32(hdr+46);
     entsize = 4;
     }

  /*
   * Compression 0 is none, 1 and 2 are run-length encoding of 8 and 4-bit
   * pixels, and 3 and 6 give the color bit fields (masks) of 16 and 32-bit
   * pixels, which follow the 40-byte header or are part of a longer one.
   */
  if (!((compression == 0) ||
        (compression == 1 && bitcount == 8) ||
        (compression == 2 && bitcount == 4) ||
        ((compression == 3 || compression == 6) &&
         (bitcount == 16 || bitcount == 32)))) {
     fprintf(stderr, "warning, can't read this kind of bmp file\n");
     fclose(f);
     return Failed;
     }
  if (height < 0) {
     /*
      * RLE rows are stored bottom up.  Negating INT_MIN does not fit
      * in an int, so that height is refused rather than wrapped.
      */
     if (compression == 1 || compression == 2 || height == INT_MIN) {
        fclose(f);
        return Failed;
        }
     height = -height;
     topdown = 1;
     }
  if (width <= 0 || height <= 0 ||
      (bitcount != 1 && bitcount != 4 && bitcount != 8 &&
       bitcount != 16 && bitcount != 24 && bitcount != 32)) {
     fclose(f);
     return Failed;
     }

  if (compression == 3 || compression == 6) {
     if (fread(hdr+54, 1, 12, f) < 12) {
        fclose(f);
        return Failed;
        }
     for (i = 0; i < 3; i++)
        mask[i] = (unsigned long)bmp_le32(hdr + 54 + 4 * i);
     }
  else if (bitcount == 16) {                    /* 5 bits each: x1r5g5b5 */
     mask[0] = 0x7C00; mask[1] = 0x03E0; mask[2] = 0x001F;
     }
  else {
     mask[0] = 0xFF0000; mask[1] = 0xFF00; mask[2] = 0xFF;
     }
  for (i = 0; i < 3; i++)                       /* red, green, blue */
     bmp_mask(mask[i], &shift[i], &bits[i]);

  /*
   * The color table follows the header; it has 2^bitcount entries
   * unless the header says how many are used.  OS/2 entries have three
   * bytes, Windows ones four.
   */
  if (bitcount <= 8) {
     if (numcolors <= 0 || numcolors > (1 << bitcount))
        numcolors = 1 << bitcount;
     if ((colortable = (int *)calloc(numcolors, 4)) == NULL ||
         hdrsize > LONG_MAX - 14 ||
         fseek(f, 14 + hdrsize, SEEK_SET) != 0)
        goto bmperr;
     for (i = 0; i < numcolors; i++)
        if (fread(colortable + i, 1, entsize, f) < entsize)
           goto bmperr;
     }

  outbpp = (bitcount <= 8) ? 1 : 3;

  /*
   * Refuse sizes whose pixels cannot fit in memory, and uncompressed
   * pixels the file is too short to hold: a damaged header should not
   * make us allocate gigabytes.  On Windows a long is 32 bits, so
   * width * bitcount is computed in 64 bits.  Otherwise the stride
   * wraps (an 8-bit row can come out a few bytes long) while the copy
   * below still uses width.
   */
  {
     long long rowbytes, pixbytes, off, need;
     long flen;

     rowbytes = ((long long)width * bitcount + 31) / 32 * 4;
     pixbytes = (long long)width * height * outbpp;
     /* bmp_le32 sign-extends a 32-bit offset when long is 32 bits */
     off = (long long)(unsigned long)offbits;
     if (rowbytes < 4 || rowbytes > LONG_MAX ||
         pixbytes <= 0 || pixbytes > LONG_MAX / 2 ||
         off > LONG_MAX ||
         (bitcount == 8 && rowbytes < width))
        goto bmperr;
     stride = (long)rowbytes;
     offbits = (long)off;

     if (compression != 1 && compression != 2) {
        if (fseek(f, 0, SEEK_END) != 0 || (flen = ftell(f)) < 0 ||
            rowbytes > (LLONG_MAX - off) / height)
           goto bmperr;
        need = off + rowbytes * (long long)height;
        if (need > flen)
           goto bmperr;
        }
     if ((row = malloc((size_t)stride)) == NULL ||
         (data = calloc((size_t)pixbytes, 1)) == NULL ||
         fseek(f, offbits, SEEK_SET) != 0)
        goto bmperr;
     }

  if (compression == 1 || compression == 2) {
     /*
      * Run-length encoded pixels: read them all, then expand them.
      * A count with a pixel value is a run; a zero count is followed by
      * 0 (end of row), 1 (end of image), 2 (move right dx and up dy), or
      * the number of pixels given as they are, padded to two bytes.
      * Pixels the encoding skips stay 0.
      */
     long pos = 0, n;
     int c, d, k;
     if (fseek(f, 0, SEEK_END) != 0 || (rlelen = ftell(f) - offbits) <= 0 ||
         (rle = malloc(rlelen)) == NULL || fseek(f, offbits, SEEK_SET) != 0 ||
         fread(rle, 1, rlelen, f) < rlelen)
        goto bmperr;
     x = y = 0;                                 /* y counts from the bottom */
     while (pos + 1 < rlelen && y < height) {
        c = rle[pos++];
        d = rle[pos++];
        if (c > 0) {
           for (k = 0; k < c; k++) {
              if (x >= 0 && x < width && y >= 0 && y < height)
                 data[(long)(height - 1 - y) * width + x] =
                    (compression == 1) ? d : ((k & 1) ? (d & 15) : (d >> 4));
              if (x < INT_MAX) x++;
              else x = width;                    /* do not wrap the column */
              }
           }
        else if (d == 0) {                      /* end of row */
           x = 0;
           y++;
           }
        else if (d == 1)                        /* end of image */
           break;
        else if (d == 2) {                      /* move */
           int dx, dy;
           if (pos + 1 >= rlelen) break;
           dx = rle[pos++];
           dy = rle[pos++];
           if (x > INT_MAX - dx) x = INT_MAX; else x += dx;
           if (y > INT_MAX - dy) y = INT_MAX; else y += dy;
           }
        else {                                  /* d pixels as they are */
           n = (compression == 1) ? d : (d + 1) / 2;
           if (pos + n > rlelen) break;
           for (k = 0; k < d; k++) {
              if (x >= 0 && x < width && y >= 0 && y < height)
                 data[(long)(height - 1 - y) * width + x] =
                    (compression == 1) ? rle[pos + k] :
                    ((k & 1) ? (rle[pos + k / 2] & 15) : (rle[pos + k / 2] >> 4));
              if (x < INT_MAX) x++;
              else x = width;                    /* do not wrap the column */
              }
           pos += n + (n & 1);
           }
        }
     if (imd->is_bottom_up)                     /* turn the rows over */
        for (y = 0; y < height / 2; y++) {
           unsigned char *r1 = data + (long)y * width;
           unsigned char *r2 = data + (long)(height - 1 - y) * width;
           for (x = 0; x < width; x++) {
              unsigned char t = r1[x]; r1[x] = r2[x]; r2[x] = t;
              }
           }
     }
  else
  for (i = 0; i < height; i++) {
     unsigned char *out;
     if (fread(row, 1, stride, f) < stride)
        goto bmperr;
     y = topdown ? i : height - 1 - i;          /* row from the top */
     if (imd->is_bottom_up)
        y = height - 1 - y;
     out = data + (long)y * width * outbpp;
     switch (bitcount) {
        case 1:
           for (x = 0; x < width; x++)
              out[x] = (row[x >> 3] >> (7 - (x & 7))) & 1;
           break;
        case 4:
           for (x = 0; x < width; x++)
              out[x] = (x & 1) ? (row[x >> 1] & 15) : (row[x >> 1] >> 4);
           break;
        case 8:
           memcpy(out, row, width);
           break;
        case 24:
           for (x = 0; x < width; x++, out += 3) {
              unsigned char *px = row + (long)x * 3; /* blue, green, red */
              if (imd->format == UCOLOR_BGR) {
                 out[0] = px[0]; out[1] = px[1]; out[2] = px[2];
                 }
              else {
                 out[0] = px[2]; out[1] = px[1]; out[2] = px[0];
                 }
              }
           break;
        default: {                              /* 16 or 32 bits */
           unsigned long px;
           int r, g, b;
           for (x = 0; x < width; x++, out += 3) {
              if (bitcount == 16)
                 px = (unsigned long)bmp_le16(row + (long)x * 2);
              else
                 px = (unsigned long)bmp_le32(row + (long)x * 4);
              r = bmp_chan(px, shift[0], bits[0]);
              g = bmp_chan(px, shift[1], bits[1]);
              b = bmp_chan(px, shift[2], bits[2]);
              if (imd->format == UCOLOR_BGR) {
                 out[0] = b; out[1] = g; out[2] = r;
                 }
              else {
                 out[0] = r; out[1] = g; out[2] = b;
                 }
              }
           }
        }
     }

  if (bitcount <= 8)                            /* stay inside the table */
     for (i = (long)width * height - 1; i >= 0; i--)
        if (data[i] >= numcolors) data[i] = 0;

  imd->width = width;
  imd->height = height;
  if (colortable) {
     if ((imd->paltbl = bmp_paltbl(numcolors, colortable)) == NULL)
        goto bmperr;
     }
  else
     imd->paltbl = NULL;
  imd->data = data;
  free(colortable);
  free(row);
  free(rle);
  fclose(f);
  return Succeeded;

bmperr:
  free(colortable);
  free(row);
  free(rle);
  free(data);
  fclose(f);
  return Failed;
}
/*
 * readGIF(filename, p, imd) - read GIF file into image data structure
 *
 * p is a palette number to which the GIF colors are to be coerced;
 * p=0 uses the colors exactly as given in the GIF file.
 */
int readGIF(char *filename, int p, struct imgdata *imd)
   {
   int r;

   /*
    * The reader and the writer keep their state in the gf_ statics, so
    * one thread at a time may use them.
    */
   MUTEX_LOCKID_CONTROLLED(MTX_GIF);
   r = gfread(filename, p);                     /* read image */

   if (gf_prefix) {
      free((pointer)gf_prefix);
      gf_prefix = NULL;
      }
   if (gf_suffix) {
      free((pointer)gf_suffix);
      gf_suffix = NULL;
      }
   if (gf_f) {
      fclose(gf_f);
      gf_f = NULL;
      }

   if (r != Succeeded) {                        /* if no success, free mem */
      if (gf_paltbl) {
         free((pointer) gf_paltbl);
         gf_paltbl = NULL;
         }
      if (gf_string) {
         free((pointer) gf_string);
         gf_string = NULL;
         }
      MUTEX_UNLOCKID(MTX_GIF);
      return r;                                 /* return Failed or RunError */
      }

   imd->width = gf_width;                       /* set return variables */
   imd->height = gf_height;
   imd->paltbl = gf_paltbl;
   imd->data = gf_string;
   gf_paltbl = NULL;                            /* the caller owns them now */
   gf_string = NULL;
   MUTEX_UNLOCKID(MTX_GIF);

   return Succeeded;                            /* return success */
   }

/*
 * gfread(filename, p) - read GIF file, setting gf_ globals
 */
static int gfread(char *filename, int p)
   {
   int i;

   gf_f = NULL;
   gf_prefix = NULL;
   gf_suffix = NULL;
   gf_string = NULL;

   if (!(gf_paltbl=(struct palentry *)malloc(256 * sizeof(struct palentry))))
      return Failed;

   if ((gf_f = fopen(filename, "rb")) == NULL)
      return Failed;

   for (i = 0; i < 256; i++)            /* init palette table */
      gf_paltbl[i].used = gf_paltbl[i].valid = gf_paltbl[i].transpt = 0;

   if (!gfheader(gf_f))                 /* read file header */
      return Failed;
   if (gf_gcmap)                        /* read global color map, if any */
      if (!gfmap(gf_f, p))
         return Failed;
   if (!gfskip(gf_f))                   /* skip to start of image */
      return Failed;
   if (!gfimhdr(gf_f))                  /* read image header */
      return Failed;
   if (gf_lcmap)                        /* read local color map, if any */
      if (!gfmap(gf_f, p))
         return Failed;
   if (!gfsetup())                      /* prepare to read image */
      return RunError;
   if (!gfrdata(gf_f))                  /* read image data */
      return Failed;
   while (gf_row < gf_height)           /* pad if too short */
      gfput(0);

   return Succeeded;
   }

/*
 * gfheader(f) - read GIF file header; return nonzero if successful
 */
static int gfheader(FILE *f)
   {
   unsigned char hdr[13];               /* size of a GIF header */
   int b;

   if (fread((char *)hdr, sizeof(char), sizeof(hdr), f) != sizeof(hdr))
      return 0;                         /* header short or missing */
   if (strncmp((char *)hdr, "GIF", 3) != 0 ||
         !isdigit(hdr[3]) || !isdigit(hdr[4]))
      return 0;                         /* not GIFnn */

   b = hdr[10];                         /* flag byte */
   gf_gcmap = b & 0x80;                 /* global color map flag */
   gf_nbits = (b & 7) + 1;              /* number of bits per pixel */
   return 1;
   }

/*
 * gfskip(f) - skip intermediate blocks and locate image
 */
static int gfskip(FILE *f)
   {
   int c, n;

   while ((c = getc(f)) != GifSeparator) { /* look for start-of-image flag */
      if (c == EOF)
         return 0;
      if (c == GifExtension) {          /* if extension block is present */
         c = getc(f);                           /* get label */
         if ((c & 0xFF) == GifControlExt)
            gfcontrol(f);                       /* process control subblock */
         while ((n = getc(f)) != 0) {           /* read blks until empty one */
            if (n == EOF)
               return 0;
            n &= 0xFF;                          /* ensure positive count */
            while (n--)                         /* skip block contents */
               getc(f);
            }
         }
      }
   return 1;
   }

/*
 * gfcontrol(f) - process control extension subblock
 */
static void gfcontrol(FILE *f)
   {
   int i, n, c, t;

   n = getc(f) & 0xFF;                          /* subblock length (s/b 4) */
   for (i = t = 0; i < n; i++) {
      c = getc(f) & 0xFF;
      if (i == 0)
         t = c & 1;                             /* transparency flag */
      else if (i == 3 && t != 0) {
         gf_paltbl[c].transpt = 1;              /* set flag for transpt color */
         gf_paltbl[c].valid = 0;                /* color is no longer "valid" */
         }
      }
   }

/*
 * gfimhdr(f) - read image header
 */
static int gfimhdr(FILE *f)
   {
   unsigned char hdr[9];                /* size of image hdr excl separator */
   int b;

   if (fread((char *)hdr, sizeof(char), sizeof(hdr), f) != sizeof(hdr))
      return 0;                         /* header short or missing */
   gf_width = hdr[4] + 256 * hdr[5];
   gf_height = hdr[6] + 256 * hdr[7];
   if (gf_width == 0 || gf_height == 0)
      return 0;                         /* no pixels to store data in */
   b = hdr[8];                          /* flag byte */
   gf_lcmap = b & 0x80;                 /* local color map flag */
   gf_ilace = b & 0x40;                 /* interlace flag */
   if (gf_lcmap)
      gf_nbits = (b & 7) + 1;           /* if local map, reset nbits also */
   return 1;
   }

/*
 * gfmap(f, p) - read GIF color map into paltbl under control of palette p
 */
static int gfmap(FILE *f, int p)
   {
   int ncolors, i, r, g, b, c;
   struct palentry *stdpal = 0;

   if (p)
      stdpal = palsetup(p);

   ncolors = 1 << gf_nbits;

   for (i = 0; i < ncolors; i++) {
      r = getc(f);
      g = getc(f);
      b = getc(f);
      if (r == EOF || g == EOF || b == EOF)
         return 0;
      if (p) {
         c = *(unsigned char *)(rgbkey(p, r / 255.0, g / 255.0, b / 255.0));
         gf_paltbl[i].clr = stdpal[c].clr;
         }
      else {
         gf_paltbl[i].clr.red   = 257 * r;      /* 257 * 255 -> 65535 */
         gf_paltbl[i].clr.green = 257 * g;
         gf_paltbl[i].clr.blue  = 257 * b;
         }
      if (!gf_paltbl[i].transpt)                /* if not transparent color */
         gf_paltbl[i].valid = 1;                /* mark as valid/opaque */
      }

   return 1;
   }

/*
 * gfsetup() - prepare to read GIF data
 */
static int gfsetup()
   {
   int i;
   word len;

   len = (word)gf_width * (word)gf_height;
   gf_string = (unsigned char *)malloc((msize)len);
   gf_prefix = (short *)malloc(GifTableSize * sizeof(short));
   gf_suffix = (short *)malloc(GifTableSize * sizeof(short));
   if (!gf_string || !gf_prefix || !gf_suffix)
      return 0;
   for (i = 0; i < GifTableSize; i++) {
      gf_prefix[i] = GifEmpty;
      gf_suffix[i] = i;
      }

   gf_row = 0;                          /* current row is 0 */
   gf_nxt = gf_string;                  /* set store pointer */

   if (gf_ilace) {                      /* if interlaced */
      gf_step = 8;                      /* step rows by 8 */
      gf_lim = gf_string + gf_width;    /* stop at end of one row */
      }
   else {
      gf_lim = gf_string + len;         /* do whole image at once */
      gf_step = gf_height;              /* step to end when full */
      }

   return 1;
   }

/*
 * gfrdata(f) - read GIF data
 */
static int gfrdata(FILE *f)
   {
   int curr, prev, c;

   if ((gf_cdsize = getc(f)) == EOF)
      return 0;
   /*
    * The code size is at most 8 bits, a pixel being an index into a
    * table of 256 colors.  It also sizes the codes read below, which
    * index tables of GifTableSize entries: a larger size from the file
    * would have them read and write far outside those.
    */
   if (gf_cdsize < 1 || gf_cdsize > 8)
      return 0;
   gf_clear = 1 << gf_cdsize;
   gf_eoi = gf_clear + 1;
   gf_free = gf_eoi + 1;

   gf_lzwbits = gf_cdsize + 1;
   gf_lzwmask = (1 << gf_lzwbits) - 1;

   gf_curr = 0;
   gf_valid = 0;
   gf_rem = 0;

   prev = curr = gfrcode(f);
   while (curr != gf_eoi) {
      if (curr == gf_clear) {           /* if reset code */
         gf_lzwbits = gf_cdsize + 1;
         gf_lzwmask = (1 << gf_lzwbits) - 1;
         gf_free = gf_eoi + 1;
         prev = curr = gfrcode(f);
         /*
          * The first code after a reset has to be a pixel value.
          * Another reset or the end is dealt with at the top of the loop.
          */
         if (curr == gf_clear || curr == gf_eoi)
            continue;
         if (curr > gf_clear)
            return 0;
         gfgen(curr);
         }
      else if (curr < gf_free) {        /* if code is in table */
         gfgen(curr);
         gfinsert(prev, gffirst(curr));
         prev = curr;
         }
      else if (curr == gf_free) {       /* not yet in table */
         if (prev >= gf_free)           /* nor is what it builds on */
            return 0;
         c = gffirst(prev);
         gfgen(prev);
         gfput(c);
         gfinsert(prev, c);
         prev = curr;
         }
      else {                            /* illegal code */
         if (gf_nxt == gf_lim)
            return 1;                   /* assume just extra stuff after end */
         else
            return 0;                   /* more badly confused */
         }
      curr = gfrcode(f);
      }

   return 1;
   }

/*
 * gfrcode(f) - read next LZW code
 */
static int gfrcode(FILE *f)
   {
   int c, r;

   while (gf_valid < gf_lzwbits) {
      if (--gf_rem <= 0) {
         if ((gf_rem = getc(f)) == EOF)
            return gf_eoi;
         }
      if ((c = getc(f)) == EOF)
         return gf_eoi;
      gf_curr |= ((c & 0xFF) << gf_valid);
      gf_valid += 8;
      }
   r = gf_curr & gf_lzwmask;
   gf_curr >>= gf_lzwbits;
   gf_valid -= gf_lzwbits;
   return r;
   }

/*
 * gfinsert(prev, c) - insert into table
 */
static void gfinsert(int prev, int c)
   {

   if (gf_free >= GifTableSize)         /* sanity check */
      return;

   gf_prefix[gf_free] = prev;
   gf_suffix[gf_free] = c;

   /* increase code size if code bits are exhausted, up to max of 12 bits */
   if (++gf_free > gf_lzwmask && gf_lzwbits < 12) {
      gf_lzwmask = gf_lzwmask * 2 + 1;
      gf_lzwbits++;
      }

   }

/*
 * gffirst(c) - return the first pixel in a map structure
 */
static int gffirst(int c)
   {
   int d;

   if (c >= gf_free)
      return 0;                         /* not in table (error) */
   while ((d = gf_prefix[c]) != GifEmpty)
      c = d;
   return gf_suffix[c];
   }

/*
 * gfgen(c) - generate and output prefix
 */
static void gfgen(int c)
   {
   int d;

   if ((d = gf_prefix[c]) != GifEmpty)
      gfgen(d);
   gfput(gf_suffix[c]);
   }

/*
 * gfput(b) - add a byte to the output string
 */
static void gfput(int b)
   {
   if (b < 0 || b > 255)                /* not a pixel value */
      return;
   if (gf_nxt >= gf_lim) {              /* if current row is full */
      gf_row += gf_step;
      while (gf_row >= gf_height && gf_ilace && gf_step > 2) {
         if (gf_step == 4) {
            gf_row = 1;
            gf_step = 2;
            }
         else if ((gf_row % 8) != 0) {
            gf_row = 2;
            gf_step = 4;
            }
         else {
            gf_row = 4;
            /* gf_step remains 8 */
            }
         }

      if (gf_row >= gf_height) {
         gf_step = 0;
         return;                        /* too much data; ignore it */
         }
      gf_nxt = gf_string + ((word)gf_row * (word)gf_width);
      gf_lim = gf_nxt + gf_width;
      }

   *gf_nxt++ = b;                       /* store byte */
   gf_paltbl[b].used = 1;               /* mark color entry as used */
   }


#if HAVE_LIBJPEG

/*
 * jpeg error handler
 */

void my_error_exit (j_common_ptr cinfo)
{
  my_error_ptr myerr = (my_error_ptr) cinfo->err;
/*  (*cinfo->err->output_message) (cinfo); */
  longjmp(myerr->setjmp_buffer, 1);
}

/*
 * jpegread(filename, p, image) - read jpeg file
 */
/*
 * Exif data (in a JPEG APP1 marker) is a TIFF file, in either byte order.
 */
static unsigned long exif_get(unsigned char *b, int n, int bigendian)
{
   unsigned long v = 0;
   int i;
   for (i = 0; i < n; i++)
      v |= (unsigned long)b[bigendian ? i : n - 1 - i] << (8 * (n - 1 - i));
   return v;
}

/*
 * jpeg_orientation(cinfo) - return the Exif orientation (1 to 8) of a JPEG
 * file whose APP1 markers were saved, or 1 (shown as stored) if it has
 * none.  Cameras store pictures as the sensor read them and record how
 * to turn them upright in this tag of the first image directory.
 */
static int jpeg_orientation(struct jpeg_decompress_struct *cinfo)
{
   struct jpeg_marker_struct *m;
   unsigned char *d;
   unsigned long len, ifd, n, i, v;
   int be;

   for (m = cinfo->marker_list; m != NULL; m = m->next) {
      if (m->marker != JPEG_APP0 + 1 || m->data_length < 6 + 8 ||
          memcmp(m->data, "Exif\0\0", 6))
         continue;
      d = m->data + 6;
      len = m->data_length - 6;
      if (d[0] == 'M' && d[1] == 'M') be = 1;
      else if (d[0] == 'I' && d[1] == 'I') be = 0;
      else continue;
      ifd = exif_get(d + 4, 4, be);
      if (ifd > len || len - ifd < 2)
         continue;
      n = exif_get(d + ifd, 2, be);
      for (i = 0; i < n && (len - ifd - 2) / 12 > i; i++) {
         unsigned char *e = d + ifd + 2 + 12 * i;
         if (exif_get(e, 2, be) == 0x0112) {      /* Orientation */
            v = exif_get(e + 8, 2, be);
            return (v >= 1 && v <= 8) ? (int)v : 1;
            }
         }
      }
   return 1;
}

/*
 * jpeg_turn(imd, bpp, orient) - turn an image read top row first upright
 * according to its Exif orientation, giving rows in the order imd asks.
 * Orientations 5 to 8 swap the width and the height.
 */
static int jpeg_turn(struct imgdata *imd, int bpp, int orient)
{
   int w = imd->width, h = imd->height, dw, dh, dx, dy, sx, sy;
   unsigned char *out, *o;

   if ((out = malloc((size_t)w * h * bpp)) == NULL)
      return Failed;
   dw = (orient >= 5) ? h : w;
   dh = (orient >= 5) ? w : h;
   for (dy = 0; dy < dh; dy++) {
      o = out + (size_t)(imd->is_bottom_up ? dh - 1 - dy : dy) * dw * bpp;
      for (dx = 0; dx < dw; dx++, o += bpp) {
         switch (orient) {
            case 2:  sx = w - 1 - dx; sy = dy;         break; /* mirrored */
            case 3:  sx = w - 1 - dx; sy = h - 1 - dy; break; /* turned 180 */
            case 4:  sx = dx;         sy = h - 1 - dy; break; /* flipped */
            case 5:  sx = dy;         sy = dx;         break; /* transposed */
            case 6:  sx = dy;         sy = h - 1 - dx; break; /* turn 90 cw */
            case 7:  sx = w - 1 - dy; sy = h - 1 - dx; break; /* transverse */
            case 8:  sx = w - 1 - dy; sy = dx;         break; /* turn 90 ccw */
            default: sx = dx;         sy = dy;         break;
            }
         memcpy(o, imd->data + ((size_t)sy * w + sx) * bpp, bpp);
         }
      }
   free(imd->data);
   imd->data = out;
   imd->width = dw;
   imd->height = dh;
   return Succeeded;
}

static int jpegread(char *filename, int p, struct imgdata *imd)
{
   struct jpeg_decompress_struct cinfo; /* libjpeg struct */
   struct my_error_mgr jerr;
   JSAMPARRAY buffer;
   unsigned char *row_ptr;
   long row_stride, row_stride_shift;
   int i, orient;
   FILE *jpg_f;                         /* input file */

      if ((jpg_f = fopen(filename, "rb")) == NULL)
         return Failed;

   cinfo.err = jpeg_std_error(&jerr.pub);
   jerr.pub.error_exit = my_error_exit;

   if (setjmp(jerr.setjmp_buffer)) {
      jpeg_destroy_decompress(&cinfo);
      if (jpg_f != NULL)
         fclose(jpg_f);
      return Failed;
      }

   jpeg_create_decompress(&cinfo);
   jpeg_stdio_src(&cinfo, jpg_f);
   jpeg_save_markers(&cinfo, JPEG_APP0 + 1, 0xFFFF);    /* for Exif */
   jpeg_read_header(&cinfo, TRUE);
   orient = jpeg_orientation(&cinfo);

   /*
    * set parameters for decompression
    */
   if (p == 1) {  /* 8-bit */
      cinfo.quantize_colors = TRUE;
      cinfo.desired_number_of_colors = 254;
      }
   else {
      /*
       * Check the requested image color format. Use BGR on windows
       * if it is available (jpeg-turbo) by checking for JCS_EXTENSIONS macro
       */

      cinfo.out_color_space = JCS_RGB;
      cinfo.quantize_colors = FALSE;

#ifdef JCS_EXTENSIONS
      if (imd->format == UCOLOR_BGR)
         cinfo.out_color_space = JCS_EXT_BGR;
#endif
      }

   /* Start decompression */

   jpeg_start_decompress(&cinfo);
   imd->width = cinfo.output_width;
   imd->height = cinfo.output_height;
   row_stride = cinfo.output_width * cinfo.output_components; /* actual width of the image */

   if (p == 1) {
      if (!(imd->paltbl=(struct palentry *)malloc(256 * sizeof(struct palentry))))
         return Failed;

      for (i = 0; i < cinfo.actual_number_of_colors; i++) {
         /* init palette table */
         imd->paltbl[i].used = 1;
         imd->paltbl[i].valid = 1;
         imd->paltbl[i].transpt = 0;
         imd->paltbl[i].clr.red = cinfo.colormap[0][i] * 257;
         imd->paltbl[i].clr.green = cinfo.colormap[1][i] * 257;
         imd->paltbl[i].clr.blue = cinfo.colormap[2][i] * 257;
         }

      for(;i < 256; i++) {
         imd->paltbl[i].used = imd->paltbl[i].valid = imd->paltbl[i].transpt = 0;
         }
      }

      imd->data = calloc(cinfo.output_height, row_stride);
      if (imd->data == NULL) {
         jpeg_destroy_decompress(&cinfo);
         fclose(jpg_f);
         return Failed;
         }
   /*
    * Make a one-row-high sample array that will go away when done with image
    */
   buffer = (*cinfo.mem->alloc_sarray)
      ((j_common_ptr) &cinfo, JPOOL_IMAGE, row_stride, 1);

   /*
    * A picture to be turned upright is read top row first, then turned.
    */
   if (imd->is_bottom_up && orient == 1){
      row_stride_shift = -row_stride;
      row_ptr = imd->data + (cinfo.output_height-1) * row_stride;
      }
   else{
      row_stride_shift = row_stride;
      row_ptr = imd->data;
      }

   while (cinfo.output_scanline < cinfo.output_height) {
      (void) jpeg_read_scanlines(&cinfo, buffer, 1);
      memcpy(row_ptr, buffer[0], row_stride);
      row_ptr += row_stride_shift;
      }

#ifndef JCS_EXTENSIONS
   /*
    * If we don't have JCS_EXTENSIONS provided by libjpeg-turbo then
    * we have to transoform the format from RGB to BGR if needed
    */
   if (imd->format == UCOLOR_BGR ){
      unsigned char c, *byte;
      unsigned char *imgEnd = imd->data + row_stride*cinfo.output_height;
      for (byte=imd->data; byte<imgEnd; byte +=3){
         c = *byte; *byte = byte[2]; byte[2] = c;
         }
   }
#endif                                  /* !JCS_EXTENSIONS */

   /*
    * Finish and release the JPEG decompression object
    */
   (void) jpeg_finish_decompress(&cinfo); /* jpeg lib function call */
   jpeg_destroy_decompress(&cinfo); /* jpeg lib function call */

   fclose(jpg_f);
   jpg_f = NULL;

   if (orient != 1)
      return jpeg_turn(imd, row_stride / imd->width, orient);
   return Succeeded;
}

/*
 * readJPEG(filename, p, imd) - read JPEG file into image data structure
 * p is a palette number to which the JPEG colors are to be coerced;
 * p=0 uses the colors exactly as given in the JPEG file.
 */

int readJPEG(char *filename, int p, struct imgdata *imd)
{
   int r;
   imd->paltbl = NULL;
   imd->data = NULL;

   r = jpegread(filename, p, imd);                      /* read image */
   if (r == Failed){
      if (imd->paltbl) free(imd->paltbl);
      if (imd->data) free(imd->data);
      imd->paltbl = NULL;
      imd->data = NULL;
      imd->width = imd->height = 0;     /* wmap() draws an image with a width */
      return Failed;
      }

   return Succeeded;                            /* return success */
}

#endif

#if HAVE_LIBPNG
/*
 * pngread(filename, p) - read png file, setting gf_ globals
 */

static int pngread(char *filename, int p, struct imgdata *imd)
{
   unsigned char header[8];
   int  bit_depth, color_type;
   int keepalpha = 0;
   double  gamma;
   png_uint_32  i, rowbytes, mywidth, myheight;
   png_bytepp volatile row_pointers = NULL;   /* freed after a longjmp */
   png_color_16p image_background;
   /*png_color_16 my_background;*/
   png_structp png_ptr = NULL;
   png_infop info_ptr = NULL;
   png_infop end_info = NULL;
   double rawsize;
   long pos, size;

   FILE * png_f = NULL;

      if ((png_f = fopen(filename, "rb")) == NULL) {
         return Failed;
         }

   /* read the first n bytes (1-8, 8 used here) and test for png signature */
   if (fread(header, 1, 8, png_f) < 8) {
      fclose(png_f);
      return Failed;
      }

   if (png_sig_cmp(header, 0, 8)) {
      fclose(png_f);
      return Failed;  /* (NOT_PNG) */
      }

   png_ptr = png_create_read_struct(PNG_LIBPNG_VER_STRING, NULL, NULL, NULL);

   if (!png_ptr){
      fclose(png_f);
      return Failed;
      }

   info_ptr = png_create_info_struct(png_ptr);
   if (!info_ptr) {
      png_destroy_read_struct(&png_ptr, NULL, NULL);
      fclose(png_f);
      return Failed;
      }

   end_info = png_create_info_struct(png_ptr);
   if (!end_info){
      png_destroy_read_struct(&png_ptr, &info_ptr, NULL);
      fclose(png_f);
      return Failed;
      }

   if (setjmp(png_jmpbuf(png_ptr))) {
      png_destroy_read_struct(&png_ptr, &info_ptr, &end_info);
      free(row_pointers);
      if (png_f) { fclose(png_f); png_f = NULL; }
      return Failed;
      }

   png_init_io(png_ptr, png_f);
   png_set_sig_bytes(png_ptr, 8);
   png_read_info(png_ptr, info_ptr);

   /*
    * Compressed data grows to at most 1032 times its size.  Refuse an image
    * that the file cannot hold before memory is spent on it.
    */
   rawsize = (double)png_get_rowbytes(png_ptr, info_ptr) *
             png_get_image_height(png_ptr, info_ptr);
   if ((pos = ftell(png_f)) >= 0 && fseek(png_f, 0L, SEEK_END) == 0) {
      size = ftell(png_f);
      if (fseek(png_f, pos, SEEK_SET) != 0 ||
          (size > 0 && rawsize > 1032.0 * size)) {
         png_destroy_read_struct(&png_ptr, &info_ptr, &end_info);
         fclose(png_f);
         return Failed;
         }
      }

   png_get_IHDR(png_ptr, info_ptr, &mywidth, &myheight, &bit_depth,
                &color_type, NULL, NULL, NULL);

   /*
    * UCOLOR_RGBA asks for four bytes a pixel when the file has alpha, in
    * a channel of its own or a tRNS chunk; otherwise it becomes UCOLOR_RGB.
    */
   if (imd->format == UCOLOR_RGBA) {
      keepalpha = (color_type & PNG_COLOR_MASK_ALPHA) ||
                  png_get_valid(png_ptr, info_ptr, PNG_INFO_tRNS);
      if (!keepalpha)
         imd->format = UCOLOR_RGB;
      }

   imd->width  = (int) mywidth;
   imd->height = (int) myheight;

   /*
    * Expand palette images to RGB, low-bit-depth grayscale images to 8 bits,
    * transparency chunks to full alpha channel; strip 16-bit-per-sample
    * images to 8 bits per sample; and convert grayscale to RGB[A]
    */

   switch (color_type) {
      case PNG_COLOR_TYPE_PALETTE:
         png_set_palette_to_rgb(png_ptr);
         break;
      case PNG_COLOR_TYPE_GRAY:
         if (bit_depth < 8)
            png_set_expand_gray_1_2_4_to_8(png_ptr);
         png_set_gray_to_rgb(png_ptr);
         break;
      case PNG_COLOR_TYPE_GRAY_ALPHA:
         if (bit_depth < 8)
            png_set_expand_gray_1_2_4_to_8(png_ptr);
         png_set_gray_to_rgb(png_ptr);
         if (!keepalpha)
            png_set_strip_alpha(png_ptr);
         break;
      case PNG_COLOR_TYPE_RGB:
         break;
      case PNG_COLOR_TYPE_RGB_ALPHA:
         if (!keepalpha)
            png_set_strip_alpha(png_ptr);
         break;
      }

   if (bit_depth == 16)
      png_set_strip_16(png_ptr);
   else if (bit_depth < 8)
      png_set_packing(png_ptr);

   if (imd->format == UCOLOR_BGR )
      if (color_type == PNG_COLOR_TYPE_RGB ||
          color_type == PNG_COLOR_TYPE_RGB_ALPHA ||
          color_type == PNG_COLOR_TYPE_PALETTE)
         png_set_bgr(png_ptr);

   if (png_get_valid(png_ptr, info_ptr, PNG_INFO_tRNS)){
      /* a tRNS chunk becomes an alpha channel, which is kept or stripped */
      if (keepalpha)
         png_set_tRNS_to_alpha(png_ptr);
      else
         png_set_strip_alpha(png_ptr);
      }

   if (!keepalpha && png_get_bKGD(png_ptr, info_ptr, &image_background))
        png_set_background(png_ptr, image_background,
                PNG_BACKGROUND_GAMMA_FILE, 1, 1.0);
   /*else
      png_set_background(png_ptr, &my_background,
        PNG_BACKGROUND_GAMMA_SCREEN, 0, 1.0);
    */

   /*
    * Like the pixels of other image files, PNG samples are shown as they
    * are, unless a gAMA (or sRGB) chunk says how they were encoded; then
    * convert them for a standard (sRGB, gamma 2.2) display.
    */
   if (png_get_gAMA(png_ptr, info_ptr, &gamma))
      png_set_gamma(png_ptr, 2.2, gamma);

   /*
    * All transformations have been registered; now update info_ptr data,
    * get rowbytes and channels, and allocate image memory.
    */

   png_read_update_info(png_ptr, info_ptr);

   rowbytes = png_get_rowbytes(png_ptr, info_ptr);

   /* calloc() refuses a size that does not fit in a size_t */
   if ((imd->data = (unsigned char *)calloc(imd->height, rowbytes)) == NULL) {
      png_destroy_read_struct(&png_ptr, &info_ptr, &end_info);
      fclose(png_f);
      return Failed;
      }

   if ((row_pointers=(png_bytepp)malloc(imd->height*sizeof(png_bytep))) == NULL){
      png_destroy_read_struct(&png_ptr, &info_ptr, &end_info);
      fclose(png_f);
      return Failed;
      }

   /* set the individual row_pointers to point at the correct offsets */
   if (imd->is_bottom_up)
      for (i = 0;  i < imd->height;  ++i)
         row_pointers[imd->height-1-i] = imd->data + (size_t)i*rowbytes;
   else
      for (i = 0;  i < imd->height;  ++i)
         row_pointers[i] = imd->data + (size_t)i*rowbytes;

   /* now we can go ahead and just read the whole image */
   png_read_image(png_ptr, row_pointers);

   /* and we're done!  (png_read_end() can be omitted if no processing of
    * post-IDAT text/time/etc. is desired) */

   free(row_pointers);
   row_pointers = NULL;

   /*png_read_end(png_ptr, NULL);*/

   if (png_ptr && info_ptr) {
      png_destroy_read_struct(&png_ptr, &info_ptr, &end_info);
      png_ptr = NULL;
      info_ptr = NULL;
      end_info = NULL;
      }

   fclose(png_f);
   png_f = NULL;
   return Succeeded;
}

/*
 * readPNG(filename, p, imd) - read PNG file into image data structure
 * p is a palette number to which the PNG colors are to be coerced;
 * p=0 uses the colors exactly as given in the PNG file.
 */

int readPNG(char *filename, int p, struct imgdata *imd)
{
   int r;
   imd->paltbl = NULL;
   imd->data = NULL;

   r = pngread(filename, p, imd);                       /* read image */
   if (r == Failed){
      if (imd->paltbl) free(imd->paltbl);
      if (imd->data) free(imd->data);
      imd->paltbl = NULL;
      imd->data = NULL;
      imd->width = imd->height = 0;     /* wmap() draws an image with a width */
      return Failed;
      }

   return Succeeded;                            /* return success */
}



#ifdef ConsoleWindow
#undef fprintf
#undef putc
#define putc fputc
#endif                                  /* ConsoleWindow */

/*
 * pngwrite(w, filename, x, y, width, height) - write PNG file
 */

static int pngwrite(wbp w, FILE *png_f, int x, int y, int width, int height, unsigned char *imgBuf)
{
   int i, rowbytes;
   png_structp png_ptr;
   png_infop info_ptr;
   png_bytep * row_pointers=NULL;

   if ((row_pointers=(png_bytepp)malloc( height * sizeof(png_bytep))) == NULL)
      return Failed;

   png_ptr = png_create_write_struct(PNG_LIBPNG_VER_STRING, NULL, NULL, NULL);

   if (!png_ptr){
      free(row_pointers);
      return Failed;
      }

   info_ptr = png_create_info_struct(png_ptr);
   if (!info_ptr){
      png_destroy_write_struct (&png_ptr, NULL);
      free(row_pointers);
      return Failed;
      }

   if (setjmp(png_jmpbuf(png_ptr))){
     png_destroy_write_struct (&png_ptr, &info_ptr);
     free(row_pointers);
     return Failed;
    }

   png_init_io(png_ptr, png_f);

   png_set_IHDR(png_ptr, info_ptr, width, height,
                     8, PNG_COLOR_TYPE_RGB, PNG_INTERLACE_NONE,
                     PNG_COMPRESSION_TYPE_DEFAULT, PNG_FILTER_TYPE_DEFAULT);

   png_write_info(png_ptr, info_ptr);

   /* set the individual row_pointers to point at the correct offsets */
   rowbytes = width * 3;
   for (i = 0; i < height;  i++)
      row_pointers[i] = imgBuf + i*rowbytes;

   /*
   png_set_rows (png_ptr, info_ptr, row_pointers);
   png_write_png (png_ptr, info_ptr, PNG_TRANSFORM_IDENTITY, NULL);
   */
   png_write_image(png_ptr, row_pointers);

   png_write_end(png_ptr, NULL);
   png_destroy_write_struct (&png_ptr, &info_ptr);

   free(row_pointers);
   return Succeeded;
 }

/*
 * writePNG(w, filename, x, y, width, height) - write JPEG image
 * Returns Succeeded, Failed, or RunError.
 * We assume that the area specified is within the window.
 */
int writePNG(wbp w, char *filename, int x, int y, int width, int height)
   {
   int r;
   FILE * png_f = NULL;
   unsigned char *imgBuf = NULL;

   if (!(imgBuf = (unsigned char*)malloc( width * height * 3 * sizeof(unsigned char))))
      return RunError;

   if (!getimstr24(w, x, y, width, height, imgBuf)) {
      free(imgBuf);
      return RunError;
      }

   if ((png_f = fopen(filename,"wb")) == NULL) {
      free(imgBuf);
      return Failed;
      }

   r = pngwrite(w, png_f, x, y, width, height, imgBuf);

   free(imgBuf);
   fclose(png_f);

   return r;
   }

#endif          /*  HAVE_LIBPNG  */

/*
 * writeBMP(w, filename, x, y, width, height) - write BMP image
 *
 * Fails if filename does not end in .bmp or .BMP; default is write .GIF.
 * Returns Succeeded, Failed, or RunError.
 * We assume that the area specified is within the window.
 */
int writeBMP(wbp w, char *filename, int x, int y, int width, int height)
{
   int r;
   if (strstr(filename, ".BMP")==NULL && strstr(filename,".bmp")==NULL)
      return NoCvt;

   /*
    * bmpwrite() uses the same gf_ statics as the GIF reader and writer.
    */
   MUTEX_LOCKID_CONTROLLED(MTX_GIF);
   r = bmpwrite(w, filename, x, y, width, height);
   if (gf_f) { fclose(gf_f); gf_f = NULL; }
   if (gf_string) { free((pointer)gf_string); gf_string = NULL; }
   MUTEX_UNLOCKID(MTX_GIF);
   return r;
}

/*
 * bmpwrite(w, filename, x, y, width, height) - write BMP file
 */

static int bmpwrite(wbp w, char *filename, int x, int y, int width, int height)
   {
   int i, j, a[6];
   short sh[2];
   long stride;
   unsigned char *row, *s, *o;

   stride = ((long)width * 3 + 3) / 4 * 4;      /* bytes per row in the file */

   if (!(gf_f = fopen(filename, "wb")))
      return Failed;
   if (!(gf_string = (unsigned char*)malloc((msize)stride * (height + 1))))
      return RunError;
   if (!getimstr24(w, x, y, width, height, gf_string + stride))
      return RunError;

   fprintf(gf_f, "BM");
   a[0] = 54 + stride * height;                 /* file size */
   a[1] = 0;
   a[2] = 54;                                   /* offset of the pixels */
   a[3] = 40;                                   /* size of the info header */
   a[4] = width;
   a[5] = height;
   if (fwrite(a, 4, 6, gf_f) < 6) return Failed;
   sh[0] = 1;                                   /* planes */
   sh[1] = 24;                                  /* bits per pixel */
   if (fwrite(sh, 2, 2, gf_f) < 2) return Failed;
   a[0] = 0;                                    /* no compression */
   a[1] = stride * height;
   a[2] = a[3] = 3938; /* presumably, hardwire to assume 100dpi */
   a[4] = 0; /* colors used */
   a[5] = 0; /* colors important */
   if (fwrite(a, 4, 6, gf_f) < 6) return Failed;

   /*
    * getimstr24() gives RGB rows top down, after the first stride bytes
    * of the buffer, which holds each row as it is written: blue, green,
    * red, padded to a multiple of four bytes, bottom row first.
    */
   row = gf_string;
   memset(row, 0, stride);
   for (i = height - 1; i >= 0; i--) {
      s = gf_string + stride + (long)i * width * 3;
      for (j = 0, o = row; j < width; j++, s += 3, o += 3) {
         o[0] = s[2];
         o[1] = s[1];
         o[2] = s[0];
         }
      if (fwrite(row, 1, stride, gf_f) < stride)
         return Failed;
      }
   return Succeeded;
}


/*
 * getimpal(w, x, y, width, height, paltbl, data) - get an image as a
 * string of color indices, one per pixel, and a table of the colors as
 * they are shown.  More than 256 colors are mapped onto a 6x7x6 color
 * cube.  Returns 0 if the image cannot be read.
 */
static int getimpal(wbp w, int x, int y, int width, int height,
                    struct palentry paltbl[DMAXCOLORS], unsigned char *data)
   {
   unsigned char *rgb, *s;
   unsigned long clist[DMAXCOLORS], px, lastpx = 0;
   long i, len = (long)width * height;
   int n = 0, k = 0, lo, hi, cube = 0;

   if (!(rgb = (unsigned char *)malloc((msize)len * 3 + 1)))
      return 0;
   if (!getimstr24(w, x, y, width, height, rgb)) {
      free(rgb);
      return 0;
      }

   /*
    * Make a sorted list of the colors, as long as there are no more than
    * DMAXCOLORS of them.
    */
   for (i = 0, s = rgb; i < len; i++, s += 3) {
      px = ((unsigned long)s[0] << 16) | ((unsigned long)s[1] << 8) | s[2];
      for (lo = 0, hi = n; lo < hi; ) {
         k = (lo + hi) / 2;
         if (clist[k] < px) lo = k + 1;
         else hi = k;
         }
      if (lo < n && clist[lo] == px)
         continue;
      if (n == DMAXCOLORS) {
         cube = 1;
         break;
         }
      memmove(clist + lo + 1, clist + lo, (n - lo) * sizeof(clist[0]));
      clist[lo] = px;
      n++;
      }

   for (i = 0, s = rgb; i < len; i++, s += 3) {
      if (cube)
         k = ((s[0] * 5 + 127) / 255 * 7 + (s[1] * 6 + 127) / 255) * 6 +
             (s[2] * 5 + 127) / 255;
      else {
         px = ((unsigned long)s[0] << 16) | ((unsigned long)s[1] << 8) | s[2];
         if (i == 0 || px != lastpx) {
            for (lo = 0, hi = n - 1; lo < hi; ) {
               k = (lo + hi) / 2;
               if (clist[k] < px) lo = k + 1;
               else hi = k;
               }
            k = lo;
            lastpx = px;
            }
         }
      data[i] = k;
      if (!paltbl[k].used) {
         paltbl[k].used = paltbl[k].valid = 1;
         if (cube) {
            paltbl[k].clr.red = k / 42 * 51 * 257;
            paltbl[k].clr.green = k / 6 % 7 * 255 / 6 * 257;
            paltbl[k].clr.blue = k % 6 * 51 * 257;
            }
         else {
            paltbl[k].clr.red = (px >> 16) * 257;
            paltbl[k].clr.green = ((px >> 8) & 0xFF) * 257;
            paltbl[k].clr.blue = (px & 0xFF) * 257;
            }
         }
      }
   free(rgb);
   return 1;
   }

/*
 * writeGIF(w, filename, x, y, width, height) - write GIF image
 *
 * Returns Succeeded, Failed, or RunError.
 * We assume that the area specified is within the window.
 */
int writeGIF(wbp w, char *filename, int x, int y, int width, int height)
   {
   int r;

   MUTEX_LOCKID_CONTROLLED(MTX_GIF);            /* as in readGIF() */
   r = gfwrite(w, filename, x, y, width, height);
   if (gf_f) { fclose(gf_f); gf_f = NULL; }
   if (gf_string) { free((pointer)gf_string); gf_string = NULL; }
   MUTEX_UNLOCKID(MTX_GIF);
   return r;
   }

#ifdef ConsoleWindow
#undef fprintf
#undef putc
#define putc fputc
#endif                                  /* ConsoleWindow */
/*
 * gfwrite(w, filename, x, y, width, height) - write GIF file
 *
 * We write GIF87a format (not 89a) for maximum acceptability and because
 * we don't need any of the extensions of GIF89.
 */

static int gfwrite(wbp w, char *filename, int x, int y, int width, int height)
   {
   int i, c, cur;
   long len;
   LinearColor *cp;
   unsigned char *p, *q;
   struct palentry paltbl[DMAXCOLORS];
   unsigned char obuf[GifBlockSize];
   lzwnode tree[GifTableSize + 1];

   len = (long)width * (long)height;    /* total length of data */

   if (!(gf_f = fopen(filename, "wb")))
      return Failed;
   if (!(gf_string = (unsigned char*)malloc((msize)len)))
      return RunError;

   for (i = 0; i < DMAXCOLORS; i++)
      paltbl[i].used = paltbl[i].valid = paltbl[i].transpt = 0;
   if (!getimpal(w, x, y, width, height, paltbl, gf_string))
      return RunError;

   gfpack(gf_string, len, paltbl);      /* pack color table, set color params */

   gf_clear = 1 << gf_cdsize;           /* set encoding variables */
   gf_eoi = gf_clear + 1;
   gf_free = gf_eoi + 1;
   gf_lzwbits = gf_cdsize + 1;

   /*
    * Write the header, global color table, and image descriptor.
    */

   fprintf(gf_f, "GIF87a%c%c%c%c%c%c%c", width, width >> 8, height, height >> 8,
      0x80 | ((gf_nbits - 1) << 4) | (gf_nbits - 1), 0, 0);


   for (i = 0; i < (1 << gf_nbits); i++) {      /* output color table */
      if (i < DMAXCOLORS && paltbl[i].valid) {
         cp = &paltbl[i].clr;
         putc(cp->red >> 8, gf_f);
         putc(cp->green >> 8, gf_f);
         putc(cp->blue >> 8, gf_f);
         }
      else {
         putc(0, gf_f);
         putc(0, gf_f);
         putc(0, gf_f);
         }
      }

   fprintf(gf_f, "%c%c%c%c%c%c%c%c%c%c%c", GifSeparator, 0, 0, 0, 0,
      width, width >> 8, height, height >> 8, gf_nbits - 1, gf_cdsize);

   /*
    * Encode and write the image.
    */
   gf_obuf = obuf;                      /* initialize output state */
   gf_curr = 0;
   gf_valid = 0;
   gf_rem = GifBlockSize;

   gfmktree(tree);                      /* initialize encoding tree */

   gfout(gf_clear);                     /* start with CLEAR code */

   p = gf_string;
   q = p + len;
   cur = *p++;                          /* first pixel is special */
   while (p < q) {
      c = *p++;                         /* get code */
      for (i = tree[cur].child; i != 0; i = tree[i].sibling)
         if (tree[i].tcode == c)        /* find as suffix of previous string */
            break;
      if (i != 0) {                     /* if found in encoding tree */
         cur = i;                       /* note where */
         continue;                      /* and accumulate more */
         }
      gfout(cur);                       /* new combination -- output prefix */
      tree[gf_free].tcode = c;          /* make node for new combination */
      tree[gf_free].child = 0;
      tree[gf_free].sibling = tree[cur].child;
      tree[cur].child = gf_free;
      cur = c;                          /* restart string from single pixel */
      ++gf_free;                        /* grow tree to account for new node */
      if (gf_free > (1 << gf_lzwbits)) {
         if (gf_free > GifTableSize) {
            gfout(gf_clear);            /* table is full; reset to empty */
            gf_lzwbits = gf_cdsize + 1;
            gfmktree(tree);
            }
         else
            gf_lzwbits++;               /* time to make output one bit wider */
         }
      }

   /*
    * Finish up.
    */
   gfout(cur);                          /* flush accumulated prefix */
   gfout(gf_eoi);                       /* send EOI code */
   gf_lzwbits = 7;
   gfout(0);                            /* force out last partial byte */
   gfdump();                            /* dump final block */
   putc(0, gf_f);                       /* terminate image (block of size 0) */
   putc(GifTerminator, gf_f);           /* terminate file */

   fflush(gf_f);
   if (ferror(gf_f))
      return Failed;
   else
      return Succeeded;                 /* caller will close file */
   }

/*
 * gfpack() - pack palette table to eliminate gaps
 *
 * Sets gf_nbits and gf_cdsize based on the number of colors.
 */
static void gfpack(unsigned char *data, long len, struct palentry *paltbl)
   {
   int i, ncolors, lastcolor;
   unsigned char *p, *q, cmap[DMAXCOLORS];

   ncolors = 0;
   lastcolor = 0;
   for (i = 0; i < DMAXCOLORS; i++)
      if (paltbl[i].used) {
         lastcolor = i;
         cmap[i] = ncolors;             /* mapping to output color */
         if (i != ncolors) {
            paltbl[ncolors] = paltbl[i];                /* shift down */
            paltbl[i].used = paltbl[i].valid = paltbl[i].transpt = 0;
                                                        /* invalidate old */
            }
         ncolors++;
         }

   if (ncolors < lastcolor + 1) {      /* if entries were moved to fill gaps */
      p = data;
      q = p + len;
      while (p < q) {
         *p = cmap[*p];                /* adjust color values in data string */
         p++;
         }
      }

   gf_nbits = 1;
   while ((1 << gf_nbits) < ncolors)
      gf_nbits++;
   if (gf_nbits < 2)
      gf_cdsize = 2;
   else
      gf_cdsize = gf_nbits;
   }

/*
 * gfmktree() - initialize or reinitialize encoding tree
 */

static void gfmktree(lzwnode *tree)
   {
   int i;

   for (i = 0; i < gf_clear; i++) {     /* for each basic entry */
      tree[i].tcode = i;                        /* code is pixel value */
      tree[i].child = 0;                /* no suffixes yet */
      tree[i].sibling = i + 1;          /* next code is sibling */
      }
   tree[gf_clear - 1].sibling = 0;      /* last entry has no sibling */
   gf_free = gf_eoi + 1;                /* reset next free entry */
   }

/*
 * gfout(code) - output one LZW token
 */
static void gfout(int tcode)
   {
   gf_curr |= tcode << gf_valid;                /* add to current word */
   gf_valid += gf_lzwbits;              /* count the bits */
   while (gf_valid >= 8) {              /* while we have a byte to output */
      gf_obuf[GifBlockSize - gf_rem] = gf_curr; /* put in buffer */
      gf_curr >>= 8;                            /* remove from word */
      gf_valid -= 8;
      if (--gf_rem == 0)                        /* flush buffer when full */
         gfdump();
      }
   }

/*
 * gfdump() - dump output buffer
 */
static void gfdump()
   {
   int n;

   n = GifBlockSize - gf_rem;
   putc(n, gf_f);                       /* write block size */
   fwrite((pointer)gf_obuf, 1, n, gf_f); /*write block */
   gf_rem = GifBlockSize;               /* reset buffer to empty */
   }


#if HAVE_LIBJPEG

#ifdef ConsoleWindow
#undef fprintf
#undef putc
#define putc fputc
#endif                                  /* ConsoleWindow */

/*
 * jpegwrite(w, filename, x, y, width, height) - write JPEG file
 */

static int jpegwrite(wbp w, char *filename, int x, int y, int width,int height)
{
   FILE * jpg_f = NULL;
   unsigned char *imgBuf = NULL;

   struct jpeg_compress_struct cinfo;
   struct my_error_mgr jerr;

   JSAMPROW row_pointer[1];     /* pointer to JSAMPLE row[s] */
   int row_stride;              /* physical row width in image buffer */
   int quality;

   quality = 95;

   cinfo.err = jpeg_std_error(&jerr.pub);
   jerr.pub.error_exit = my_error_exit;

   if (setjmp(jerr.setjmp_buffer)) {
      if (imgBuf)
         free(imgBuf);
      if (jpg_f)
         fclose(jpg_f);
      return Failed;
      }

   jpeg_create_compress(&cinfo);

   if ((jpg_f = fopen(filename,"wb")) == NULL) {
      jpeg_destroy_compress(&cinfo);
      return Failed;
      }

   jpeg_stdio_dest(&cinfo, jpg_f);

   cinfo.image_width = width;   /* image width and height, in pixels */
   cinfo.image_height = height;

   cinfo.input_components = 3;  /* # of color components per pixel */
   cinfo.in_color_space = JCS_RGB; /* colorspace of input image */

   jpeg_set_defaults(&cinfo);
   jpeg_set_quality(&cinfo, quality, TRUE /*limit to baseline-JPEG values */);

   jpeg_start_compress(&cinfo, TRUE);

   row_stride = cinfo.image_width *3;   /* JSAMPLEs per row in image_buffer */

   if (!(imgBuf = (unsigned char*)malloc( height * row_stride * sizeof(unsigned char))))
      return RunError;

   if (!getimstr24(w, x, y, width, height, imgBuf)) {
      free(imgBuf);
      return RunError;
      }

   while (cinfo.next_scanline < cinfo.image_height) {
      row_pointer[0] = &imgBuf[cinfo.next_scanline*row_stride];
      (void) jpeg_write_scanlines(&cinfo, row_pointer, 1);
      }

   jpeg_finish_compress(&cinfo);
   jpeg_destroy_compress(&cinfo);
   free(imgBuf);
   fclose(jpg_f);
   return Succeeded;
 }

/*
 * writeJPEG(w, filename, x, y, width, height) - write JPEG image
 * Returns Succeeded, Failed, or RunError.
 * We assume that the area specified is within the window.
 */
int writeJPEG(wbp w, char *filename, int x, int y, int width, int height)
   {
   int r;

   r = jpegwrite(w, filename, x, y, width, height);
   return r;
   }

#endif                                  /* HAVE_LIBJPEG */

#define IMAGE_UNKNOWN   0
#define IMAGE_GIF       1
#define IMAGE_JPEG      2
#define IMAGE_PNG       3
#define IMAGE_BMP       4

int image_type(char *fname)
{
  int n = strlen(fname);
  int i = n-3;
  if (n < 5)
     return IMAGE_UNKNOWN;

  if (fname[i] == 'j' || fname[i] == 'J')
     if ( (fname[++i] == 'p' || fname[i] == 'P') &&
          (fname[++i] == 'g' || fname[i] == 'G'))
          return IMAGE_JPEG;

  if (fname[i] == 'p' || fname[i] == 'P')
     if ( (fname[++i] == 'n' || fname[i] == 'N') &&
          (fname[++i] == 'g' || fname[i] == 'G'))
          return IMAGE_PNG;

  if (fname[i] == 'g' || fname[i] == 'G')
     if ( (fname[++i] == 'i' || fname[i] == 'I') &&
          (fname[++i] == 'f' || fname[i] == 'F'))
          return IMAGE_GIF;

  if (fname[i] == 'b' || fname[i] == 'B')
     if ( (fname[++i] == 'm' || fname[i] == 'M') &&
          (fname[++i] == 'p' || fname[i] == 'P'))
          return IMAGE_BMP;

  return IMAGE_UNKNOWN;
}

/*
 * readImage(filename, p, imd) - read an image file into image data structure
 * p is a palette number to which the image colors are to be coerced;
 * p=0 uses the colors exactly as given in the image file.
 */

int readImage(char *filename, int p, struct imgdata *imd){
   int itype, r = Failed, want = imd->format;

   /* only PNG files are read with alpha; the others are read as RGB */
#define RGBONLY() (imd->format = (want == UCOLOR_RGBA) ? UCOLOR_RGB : want)
   itype = image_type(filename);

   switch (itype){
     case IMAGE_JPEG:
#if HAVE_LIBJPEG
        RGBONLY();
        r = readJPEG(filename, p, imd);
#endif                                  /* HAVE_LIBJPEG */
        break;
     case IMAGE_PNG:
#if HAVE_LIBPNG
        r = readPNG(filename, p, imd);
#endif                                  /* HAVE_LIBPNG */
        break;
     case IMAGE_GIF:
        RGBONLY();
        r = readGIF(filename, p, imd);
        break;
     case IMAGE_BMP:
        RGBONLY();
        r = readBMP(filename, p, imd);
        break;
     }

  if (r == Succeeded)
     return Succeeded;                          /* return success */

 /*
  * We couldn't read the file based on its extension
  * try brute-force...
  */
#if HAVE_LIBJPEG
   RGBONLY();
   if (itype != IMAGE_JPEG && readJPEG(filename, p, imd) == Succeeded)
     return Succeeded;
#endif                                  /* HAVE_LIBPNG */

#if HAVE_LIBPNG
   imd->format = want;
   if (itype != IMAGE_PNG && readPNG(filename, p, imd) == Succeeded)
     return Succeeded;
#endif                                  /* HAVE_LIBPNG */

   RGBONLY();
   if (itype != IMAGE_GIF && readGIF(filename, p, imd) == Succeeded)
     return Succeeded;

   if (itype != IMAGE_BMP && readBMP(filename, p, imd) == Succeeded)
     return Succeeded;
#undef RGBONLY

   return Failed;
}

/*
 * linearpal(w, e) - make a color table read from an image file linear.
 *
 * Image files give the colors to be shown, but strimage() gamma corrects
 * the colors of a palette, which are linear like those of DrawImage()
 * palettes and Fg().  Converting them first makes strimage() show the
 * file's own colors.  Each component gets the linear value whose gamma
 * corrected 8-bit value, computed as strimage() does, comes closest;
 * with a gamma up to about 2.3, that is the file's value exactly.
 */
static long linear1(long c, double gamma)
   {
   long v = c >> 8, l = (long)ceil(65535 * pow(c / 65535.0, gamma));
   long hi = ((long)(65535 * pow(l / 65535.0, 1.0 / gamma)) >> 8) - v;
   long lo = l > 0 ?
      v - ((long)(65535 * pow((l - 1) / 65535.0, 1.0 / gamma)) >> 8) : hi + 1;
   return (lo < hi) ? l - 1 : l;
   }

void linearpal(wbp w, struct palentry *e)
   {
   int i;
   double gamma = w->context->gamma;

   for (i = 0; i < DMAXCOLORS; i++)
      if (e[i].valid) {
         e[i].clr.red   = linear1(e[i].clr.red, gamma);
         e[i].clr.green = linear1(e[i].clr.green, gamma);
         e[i].clr.blue  = linear1(e[i].clr.blue, gamma);
         }
   }

/*
 * imgtorgb(w, &x, &y, imd) - turn an image read from a file with a color
 * table into one with three bytes per pixel, in imd->format order.
 *
 * strimage() draws such pixels exactly as given, at any gamma, while the
 * linear colors of a palette cannot give every dark shade when the gamma
 * is high.  Transparent pixels take the colors of the window's pixels
 * under the image placed at (x,y); the part of the image outside the
 * window is cut off, and x, y, and the size change to match (to a size
 * of 0 if nothing is left).  With w NULL, an image with transparent
 * pixels is left alone.  Returns Succeeded or Failed.
 */
int imgtorgb(wbp w, int *x, int *y, struct imgdata *imd)
   {
   struct palentry *e = imd->paltbl;
   unsigned char *under = NULL, *out, *o, *s;
   int i, j, c, trans = 0, cx = 0, cy = 0, cw = imd->width, ch = imd->height;
   int r = 0, g = 1, b = 2;

   if (e == NULL)
      return Succeeded;
   for (i = 0; i < DMAXCOLORS; i++)
      if (e[i].used && !e[i].valid)
         trans = 1;
   if (trans) {
      wsp ws;
      if (w == NULL)
         return Failed;
      ws = w->window;
      cx = (*x < 0) ? -*x : 0;                  /* cut to the window */
      cy = (*y < 0) ? -*y : 0;
      if (*x + cw > ws->width)  cw = ws->width - *x;
      if (*y + ch > ws->height) ch = ws->height - *y;
      cw -= cx;
      ch -= cy;
      if (cw <= 0 || ch <= 0) {
         free(imd->data);
         free(e);
         imd->data = NULL;
         imd->paltbl = NULL;
         imd->width = imd->height = 0;
         return Succeeded;
         }
      if ((under = malloc((size_t)cw * ch * 3)) == NULL)
         return Failed;
      if (!getimstr24(w, *x + cx, *y + cy, cw, ch, under)) {
         free(under);
         return Failed;
         }
      }
   if ((out = malloc((size_t)cw * ch * 3)) == NULL) {
      free(under);
      return Failed;
      }
   if (imd->format == UCOLOR_BGR) {
      r = 2; b = 0;
      }
   o = out;
   for (j = 0; j < ch; j++) {
      s = imd->data + (size_t)(j + cy) * imd->width + cx;
      for (i = 0; i < cw; i++, o += 3) {
         c = *s++;
         if (e[c].valid) {
            o[r] = e[c].clr.red >> 8;
            o[g] = e[c].clr.green >> 8;
            o[b] = e[c].clr.blue >> 8;
            }
         else {                                 /* RGB from getimstr24() */
            unsigned char *u = under + ((size_t)j * cw + i) * 3;
            o[r] = u[0];
            o[g] = u[1];
            o[b] = u[2];
            }
         }
      }
   free(under);
   free(imd->data);
   free(e);
   imd->data = out;
   imd->paltbl = NULL;
   imd->width = cw;
   imd->height = ch;
   *x += cx;
   *y += cy;
   return Succeeded;
   }

/*
 * coerceimg(w, imd, p) - map the colors of an image read from a file to
 * palette p, choosing for each color the key PaletteKey() would.  The
 * image comes out with one byte per pixel and a color table of the
 * palette's (linear) colors; transparent pixels stay transparent.
 * Returns Succeeded, or Failed if memory runs out.
 */
int coerceimg(wbp w, struct imgdata *imd, int p)
   {
   struct palentry *pal, *e;
   unsigned char *data, *s;
   double lin[256], gamma = w->context->gamma;
   long i, n = (long)imd->width * imd->height;
   int c = 0, r = 0, b = 2;
   unsigned long px, lastpx = 0;

   if ((pal = palsetup(p)) == NULL)
      return Failed;
   for (i = 0; i < 256; i++)                    /* file colors are shown */
      lin[i] = pow(i / 255.0, gamma);           /* as given: make linear */

   if ((e = imd->paltbl) != NULL) {
      for (i = 0; i < DMAXCOLORS; i++)
         if (e[i].valid) {
            c = *(unsigned char *)rgbkey(p, lin[e[i].clr.red >> 8],
               lin[e[i].clr.green >> 8], lin[e[i].clr.blue >> 8]);
            e[i].clr = pal[c].clr;
            }
      return Succeeded;
      }

   if ((data = malloc(n + 1)) == NULL)
      return Failed;
   if ((e = calloc(DMAXCOLORS, sizeof(struct palentry))) == NULL) {
      free(data);
      return Failed;
      }
   if (imd->format == UCOLOR_BGR) {
      r = 2; b = 0;
      }
   for (i = 0, s = imd->data; i < n; i++, s += 3) {
      px = ((unsigned long)s[r] << 16) | ((unsigned long)s[1] << 8) | s[b];
      if (i == 0 || px != lastpx) {
         c = *(unsigned char *)rgbkey(p, lin[s[r]], lin[s[1]], lin[s[b]]);
         lastpx = px;
         }
      data[i] = c;
      if (!e[c].used) {
         e[c].clr = pal[c].clr;
         e[c].used = e[c].valid = 1;
         }
      }
   free(imd->data);
   imd->data = data;
   imd->paltbl = e;
   return Succeeded;
   }

int  writeImage (wbp w, char *filename, int x, int y, int width, int height){
   int itype;
   itype = image_type(filename);

   switch (itype){
     case IMAGE_JPEG:
#if HAVE_LIBJPEG
#endif                                  /* HAVE_LIBJPEG */
        break;
     case IMAGE_PNG:
#if HAVE_LIBPNG
#endif                                  /* HAVE_LIBPNG */
        break;
     case IMAGE_GIF:

        break;
     case IMAGE_BMP:

        break;
     }
  return Failed;
}

#ifdef ConsoleWindow
#undef fprintf
#define fprintf Consolefprintf
#undef putc
#define putc Consoleputc
#endif                                  /* ConsoleWindow */

/*
 * Static data for XDrawImage and XPalette functions
 */

/*
 * c<n>list - the characters of the palettes that are not contiguous ASCII
 */
char c1list[] = "0123456789?!nNAa#@oOBb$%pPCc&|\
qQDd,.rREe;:sSFf+-tTGg*/uUHh`'vVIi<>wWJj()xXKk[]yYLl{}zZMm^=";
char c2list[] = "kbgcrmywx";
char c3list[] = "@ABCDEFGHIJKLMNOPQRSTUVWXYZabcd";
char c4list[] =
   "0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz{}$%&*+-/?@";

/*
 * cgrays -- lists of grayscales contained within color palettes
 */
static char *cgrays[] = { "0123456", "kxw", "@abMcdZ", "0$%&L*+-g/?@}",
"\0}~\177\200\37\201\202\203\204>\205\206\207\210]\211\212\213\214|",
"\0\330\331\332\333\334+\335\336\337\340\341V\342\343\344\345\346\201\
\347\350\351\352\353\254\354\355\356\357\360\327" };

/*
 * c1cube - a precomputed mapping from a color cube to chars in c1 palette
 *
 * This is 10x10x10 cube (A Thousand Points of Light).
 */
#define C1Side 10                       /* length of one side of C1 cube */
static char c1cube[] = {
   '0', '0', 'w', 'w', 'w', 'W', 'W', 'W', 'J', 'J', '0', '0', 'v', 'v', 'v',
   'W', 'W', 'W', 'J', 'J', 's', 't', 't', 'v', 'v', 'V', 'V', 'V', 'V', 'J',
   's', 't', 't', 'u', 'u', 'V', 'V', 'V', 'V', 'I', 's', 't', 't', 'u', 'u',
   'V', 'V', 'V', 'I', 'I', 'S', 'S', 'T', 'T', 'T', 'U', 'U', 'U', 'I', 'I',
   'S', 'S', 'T', 'T', 'T', 'U', 'U', 'U', 'U', 'I', 'S', 'S', 'T', 'T', 'T',
   'U', 'U', 'U', 'U', 'H', 'F', 'F', 'T', 'T', 'G', 'G', 'U', 'U', 'H', 'H',
   'F', 'F', 'F', 'G', 'G', 'G', 'G', 'H', 'H', 'H', '0', '0', 'x', 'x', 'x',
   'W', 'W', 'W', 'J', 'J', '!', '1', '1', 'v', 'v', 'W', 'W', 'W', 'J', 'J',
   'r', '1', '1', 'v', 'v', 'V', 'V', 'V', 'j', 'j', 'r', 'r', 't', 'u', 'u',
   'V', 'V', 'V', 'j', 'j', 'r', 'r', 't', 'u', 'u', 'V', 'V', 'V', 'I', 'I',
   'S', 'S', 'T', 'T', 'T', 'U', 'U', 'U', 'I', 'I', 'S', 'S', 'T', 'T', 'T',
   'U', 'U', 'U', 'i', 'i', 'S', 'S', 'T', 'T', 'T', 'U', 'U', 'U', 'i', 'i',
   'F', 'F', 'f', 'f', 'G', 'G', 'g', 'g', 'H', 'H', 'F', 'F', 'f', 'f', 'G',
   'G', 'g', 'g', 'H', 'H', 'n', 'z', 'x', 'x', 'x', 'X', 'X', 'X', 'X', 'J',
   '!', '1', '1', 'x', 'x', 'X', 'X', 'X', 'j', 'j', 'p', '1', '1', '2', '2',
   ')', 'V', 'j', 'j', 'j', 'r', 'r', '2', '2', '2', ')', 'V', 'j', 'j', 'j',
   'r', 'r', '2', '2', '2', '>', '>', '>', 'j', 'j', 'R', 'R', '-', '-', '/',
   '/', '>', '>', 'i', 'i', 'R', 'R', 'R', 'T', '/', '/', '\'','i', 'i', 'i',
   'R', 'R', 'f', 'f', '/', '/', 'g', 'g', 'i', 'i', 'R', 'f', 'f', 'f', 'f',
   'g', 'g', 'g', 'h', 'h', 'F', 'f', 'f', 'f', 'f', 'g', 'g', 'g', 'h', 'h',
   'n', 'z', 'z', 'y', 'y', 'X', 'X', 'X', 'X', 'K', 'o', 'o', 'z', 'y', 'y',
   'X', 'X', 'X', 'j', 'j', 'p', 'p', '2', '2', '2', ')', 'X', 'j', 'j', 'j',
   'q', 'q', '2', '2', '2', ')', ')', 'j', 'j', 'j', 'q', 'q', '2', '2', '2',
   '>', '>', '>', 'j', 'j', 'R', 'R', '-', '-', '/', '/', '>', '>', 'i', 'i',
   'R', 'R', 'R', '-', '/', '/', '\'','\'','i', 'i', 'R', 'R', 'f', 'f', '/',
   '/', '\'','g', 'i', 'i', 'R', 'f', 'f', 'f', 'f', 'g', 'g', 'g', 'h', 'h',
   'E', 'f', 'f', 'f', 'f', 'g', 'g', 'g', 'h', 'h', 'n', 'z', 'z', 'y', 'y',
   'X', 'X', 'X', 'K', 'K', 'o', 'o', 'z', 'y', 'y', 'X', 'X', 'X', 'K', 'K',
   '?', '?', '?', '2', '2', ']', ']', ']', 'j', 'j', 'q', 'q', '2', '2', '2',
   ']', ']', ']', 'j', 'j', 'q', 'q', '2', '2', '3', '3', '>', '>', 'j', 'j',
   'R', 'R', ':', ':', '3', '3', '>', '>', 'i', 'i', 'R', 'R', ':', ':', ':',
   '/', '\'','\'','i', 'i', 'R', 'R', ':', ':', ':', '/', '\'','\'','i', 'i',
   'E', 'E', 'f', 'f', 'f', 'g', 'g', 'g', 'h', 'h', 'E', 'E', 'f', 'f', 'f',
   'g', 'g', 'g', 'h', 'h', 'N', 'N', 'Z', 'Z', 'Z', 'Y', 'Y', 'Y', 'K', 'K',
   'O', 'O', 'Z', 'Z', 'Z', 'Y', 'Y', 'Y', 'K', 'K', '?', '?', '?', '@', '=',
   ']', ']', ']', 'k', 'k', 'P', 'P', '@', '@', '=', ']', ']', ']', 'k', 'k',
   'P', 'P', '%', '%', '%', '3', ']', ']', 'k', 'k', 'Q', 'Q', '|', '|', '3',
   '3', '4', '4', '(', '(', 'Q', 'Q', ':', ':', ':', '4', '4', '4', '(', '(',
   'Q', 'Q', ':', ':', ':', '4', '4', '4', '<', '<', 'E', 'E', 'e', 'e', 'e',
   '+', '+', '*', '*', '<', 'E', 'E', 'e', 'e', 'e', '+', '+', '*', '*', '`',
   'N', 'N', 'Z', 'Z', 'Z', 'Y', 'Y', 'Y', 'Y', 'K', 'O', 'O', 'Z', 'Z', 'Z',
   'Y', 'Y', 'Y', 'k', 'k', 'O', 'O', 'O', 'Z', '=', '=', '}', 'k', 'k', 'k',
   'P', 'P', 'P', '@', '=', '=', '}', '}', 'k', 'k', 'P', 'P', '%', '%', '%',
   '=', '}', '}', 'k', 'k', 'Q', 'Q', '|', '|', '|', '4', '4', '4', '(', '(',
   'Q', 'Q', '.', '.', '.', '4', '4', '4', '(', '(', 'Q', 'Q', 'e', '.', '.',
   '4', '4', '4', '<', '<', 'Q', 'e', 'e', 'e', 'e', '+', '+', '*', '*', '<',
   'E', 'e', 'e', 'e', 'e', '+', '+', '*', '*', '`', 'N', 'N', 'Z', 'Z', 'Z',
   'Y', 'Y', 'Y', 'Y', 'L', 'O', 'O', 'Z', 'Z', 'Z', 'Y', 'Y', 'Y', 'k', 'k',
   'O', 'O', 'O', 'a', '=', '=', 'm', 'k', 'k', 'k', 'P', 'P', 'a', 'a', '=',
   '=', '}', 'k', 'k', 'k', 'P', 'P', '%', '%', '%', '=', '}', '8', '8', '8',
   'Q', 'Q', '|', '|', '|', '4', '4', '8', '8', '8', 'Q', 'Q', 'c', '.', '.',
   '4', '4', '4', '[', '[', 'Q', 'Q', 'c', 'c', '9', '9', '4', '5', '5', '<',
   'Q', 'e', 'e', 'e', 'e', ';', ';', '5', '5', '<', 'D', 'e', 'e', 'e', 'e',
   ';', ';', ';', '*', '`', 'A', 'A', 'Z', 'Z', 'M', 'M', 'Y', 'Y', 'L', 'L',
   'A', 'A', 'a', 'a', 'M', 'M', 'm', 'm', 'L', 'L', 'B', 'B', 'a', 'a', 'a',
   'm', 'm', 'm', 'l', 'l', 'B', 'B', 'a', 'a', 'a', 'm', 'm', 'm', 'l', 'l',
   'C', 'C', 'b', 'b', 'b', '7', '7', '7', '8', '8', 'C', 'C', 'b', 'b', 'b',
   '7', '7', '^', '[', '[', 'Q', 'c', 'c', 'c', 'c', '#', '#', '^', '[', '[',
   'Q', 'c', 'c', 'c', '9', '9', '$', '5', '5', '[', 'D', 'D', 'd', 'd', '9',
   '&', '&', '5', '5', '6', 'D', 'D', 'd', 'd', 'd', ';', ';', ';', '6', '6',
   'A', 'A', 'A', 'M', 'M', 'M', 'M', 'L', 'L', 'L', 'A', 'A', 'a', 'a', 'M',
   'M', 'm', 'm', 'L', 'L', 'B', 'B', 'a', 'a', 'a', 'm', 'm', 'm', 'l', 'l',
   'B', 'B', 'a', 'a', 'a', 'm', 'm', 'm', 'l', 'l', 'C', 'C', 'b', 'b', 'b',
   '7', '7', '7', 'l', 'l', 'C', 'C', 'b', 'b', 'b', '7', '7', '^', '^', '{',
   'C', 'c', 'c', 'c', 'c', '#', '#', '^', '^', '{', 'D', 'c', 'c', 'c', '9',
   '9', '$', '$', '^', '{', 'D', 'D', 'd', 'd', '9', '&', '&', '&', '6', '6',
   'D', 'D', 'd', 'd', 'd', ',', ',', ',', '6', '6'
};

/*
 * c1rgb - RGB values for c1 palette entries
 *
 * Entry order corresponds to c1list (above).
 * Each entry gives r,g,b in linear range 0 to 48.
 */
static unsigned char c1rgb[] = {
   0, 0, 0,             /*  0             black         */
   8, 8, 8,             /*  1   very dark gray          */
   16, 16, 16,          /*  2        dark gray          */
   24, 24, 24,          /*  3             gray          */
   32, 32, 32,          /*  4       light gray          */
   40, 40, 40,          /*  5  very light gray          */
   48, 48, 48,          /*  6             white         */
   48, 24, 30,          /*  7             pink          */
   36, 24, 48,          /*  8             violet        */
   48, 36, 24,          /*  9  very light brown         */
   24, 12, 0,           /*  ?             brown         */
   8, 4, 0,             /*  !   very dark brown         */
   16, 0, 0,            /*  n   very dark red           */
   32, 0, 0,            /*  N        dark red           */
   48, 0, 0,            /*  A             red           */
   48, 16, 16,          /*  a       light red           */
   48, 32, 32,          /*  #  very light red           */
   30, 18, 18,          /*  @        weak red           */
   16, 4, 0,            /*  o   very dark orange        */
   32, 8, 0,            /*  O        dark orange        */
   48, 12, 0,           /*  B             orange        */
   48, 24, 16,          /*  b       light orange        */
   48, 36, 32,          /*  $  very light orange        */
   30, 21, 18,          /*  %        weak orange        */
   16, 8, 0,            /*  p   very dark red-yellow    */
   32, 16, 0,           /*  P        dark red-yellow    */
   48, 24, 0,           /*  C             red-yellow    */
   48, 32, 16,          /*  c       light red-yellow    */
   48, 40, 32,          /*  &  very light red-yellow    */
   30, 24, 18,          /*  |        weak red-yellow    */
   16, 16, 0,           /*  q   very dark yellow        */
   32, 32, 0,           /*  Q        dark yellow        */
   48, 48, 0,           /*  D             yellow        */
   48, 48, 16,          /*  d       light yellow        */
   48, 48, 32,          /*  ,  very light yellow        */
   30, 30, 18,          /*  .        weak yellow        */
   8, 16, 0,            /*  r   very dark yellow-green  */
   16, 32, 0,           /*  R        dark yellow-green  */
   24, 48, 0,           /*  E             yellow-green  */
   32, 48, 16,          /*  e       light yellow-green  */
   40, 48, 32,          /*  ;  very light yellow-green  */
   24, 30, 18,          /*  :        weak yellow-green  */
   0, 16, 0,            /*  s   very dark green         */
   0, 32, 0,            /*  S        dark green         */
   0, 48, 0,            /*  F             green         */
   16, 48, 16,          /*  f       light green         */
   32, 48, 32,          /*  +  very light green         */
   18, 30, 18,          /*  -        weak green         */
   0, 16, 8,            /*  t   very dark cyan-green    */
   0, 32, 16,           /*  T        dark cyan-green    */
   0, 48, 24,           /*  G             cyan-green    */
   16, 48, 32,          /*  g       light cyan-green    */
   32, 48, 40,          /*  *  very light cyan-green    */
   18, 30, 24,          /*  /        weak cyan-green    */
   0, 16, 16,           /*  u   very dark cyan          */
   0, 32, 32,           /*  U        dark cyan          */
   0, 48, 48,           /*  H             cyan          */
   16, 48, 48,          /*  h       light cyan          */
   32, 48, 48,          /*  `  very light cyan          */
   18, 30, 30,          /*  '        weak cyan          */
   0, 8, 16,            /*  v   very dark blue-cyan     */
   0, 16, 32,           /*  V        dark blue-cyan     */
   0, 24, 48,           /*  I             blue-cyan     */
   16, 32, 48,          /*  i       light blue-cyan     */
   32, 40, 48,          /*  <  very light blue-cyan     */
   18, 24, 30,          /*  >        weak blue-cyan     */
   0, 0, 16,            /*  w   very dark blue          */
   0, 0, 32,            /*  W        dark blue          */
   0, 0, 48,            /*  J             blue          */
   16, 16, 48,          /*  j       light blue          */
   32, 32, 48,          /*  (  very light blue          */
   18, 18, 30,          /*  )        weak blue          */
   8, 0, 16,            /*  x   very dark purple        */
   16, 0, 32,           /*  X        dark purple        */
   24, 0, 48,           /*  K             purple        */
   32, 16, 48,          /*  k       light purple        */
   40, 32, 48,          /*  [  very light purple        */
   24, 18, 30,          /*  ]        weak purple        */
   16, 0, 16,           /*  y   very dark magenta       */
   32, 0, 32,           /*  Y        dark magenta       */
   48, 0, 48,           /*  L             magenta       */
   48, 16, 48,          /*  l       light magenta       */
   48, 32, 48,          /*  {  very light magenta       */
   30, 18, 30,          /*  }        weak magenta       */
   16, 0, 8,            /*  z   very dark magenta-red   */
   32, 0, 16,           /*  Z        dark magenta-red   */
   48, 0, 24,           /*  M             magenta-red   */
   48, 16, 32,          /*  m       light magenta-red   */
   48, 32, 40,          /*  ^  very light magenta-red   */
   30, 18, 24,          /*  =        weak magenta-red   */
   };

/*
 * palnum(d) - return palette number, or 0 if unrecognized.
 *
 *    returns +1 ... +6 for "c1" through "c6"
 *    returns +1 for &null
 *    returns -2 ... -256 for "g2" through "g256"
 *    returns 0 for unrecognized palette name
 *    returns -1 for non-string argument
 */
int palnum(dptr d)
   {
   tended char *s;
   char c, x;
   int n;

   if (is:null(*d))
      return 1;
   if (!cnv:C_string(*d, s))
      return -1;
   if (sscanf(s, "%c%d%c", &c, &n, &x) != 2)
      return 0;
   if (c == 'c' && n >= 1 && n <= 6)
      return n;
   if (c == 'g' && n >= 2 && n <= 256)
      return -n;
   return 0;
   }


/*
 * paltables - the color table of each palette, made the first time the
 * palette is used: c1 ... c6 at 1 ... 6, g2 ... g256 at 7 ... 261.
 *
 * Every thread shares these tables, so a table never changes once it is
 * made, and a caller that marks the characters an image uses marks them
 * in a copy.  MTX_PALETTE covers making a table and storing it here.
 */
#define PalIndex(p) ((p) > 0 ? (p) : 5 - (p))
static struct palentry *paltables[PalIndex(-256) + 1];

static struct palentry *palmake(int p);

/*
 * palsetup(p) - return the color table of palette p, or NULL if there is
 * no such palette or no memory for its table.  The table must not be
 * changed.
 */
struct palentry *palsetup(int p)
   {
   struct palentry *pal;

   if (p == 0 || p > 6 || p < -256)
      return NULL;
   MUTEX_LOCKID(MTX_PALETTE);
   if ((pal = paltables[PalIndex(p)]) == NULL)
      pal = paltables[PalIndex(p)] = palmake(p);
   MUTEX_UNLOCKID(MTX_PALETTE);
   return pal;
   }

/*
 * palfree() - free the color tables of all palettes.
 */
void palfree()
   {
   int i;

   MUTEX_LOCKID(MTX_PALETTE);
   for (i = 0; i < (int)ElemCount(paltables); i++) {
      free(paltables[i]);
      paltables[i] = NULL;
      }
   MUTEX_UNLOCKID(MTX_PALETTE);
   }

/*
 * palmake(p) - make the color table of palette p.
 */
static struct palentry *palmake(int p)
   {
   int r, g, b, i, n, c;
   unsigned int rr, gg, bb;
   unsigned char *s = NULL, *t;
   double m;
   struct palentry *e, *pal;

   pal = (struct palentry *)calloc(256, sizeof(struct palentry));
   if (pal == NULL)
      return NULL;

   pal[TCH1].transpt = 1;
   pal[TCH2].transpt = 1;

   if (p < 0) {                         /* grayscale palette */
      n = -p;
      if (n <= 64)
         s = (unsigned char *)c4list;
      else
         s = allchars;
      m = 1.0 / (n - 1);

      for (i = 0; i < n; i++) {
         e = &pal[*s++];
         gg = 65535 * m * i;
         e->clr.red = e->clr.green = e->clr.blue = gg;
         e->valid = 1;
         e->transpt = 0;
         }
      return pal;
      }

   if (p == 1) {                        /* special c1 palette */
      s = (unsigned char *)c1list;
      t = c1rgb;
      while ((c = *s++) != 0) {
         e = &pal[c];
         e->clr.red   = 65535 * (((int)*t++) / 48.0);
         e->clr.green = 65535 * (((int)*t++) / 48.0);
         e->clr.blue  = 65535 * (((int)*t++) / 48.0);
         e->valid = 1;
         e->transpt = 0;
         }
      return pal;
      }

   switch (p) {                         /* color cube plus extra grays */
      case  2:  s = (unsigned char *)c2list;    break;  /* c2 */
      case  3:  s = (unsigned char *)c3list;    break;  /* c3 */
      case  4:  s = (unsigned char *)c4list;    break;  /* c4 */
      case  5:  s = allchars;                   break;  /* c5 */
      case  6:  s = allchars;                   break;  /* c6 */
      }
   m = 1.0 / (p - 1);
   for (r = 0; r < p; r++) {
      rr = 65535 * m * r;
      for (g = 0; g < p; g++) {
         gg = 65535 * m * g;
         for (b = 0; b < p; b++) {
            bb = 65535 * m * b;
            e = &pal[*s++];
            e->clr.red = rr;
            e->clr.green = gg;
            e->clr.blue = bb;
            e->valid = 1;
            e->transpt = 0;
            }
         }
      }
   m = 1.0 / (p * (p - 1));
   for (g = 0; g < p * (p - 1); g++)
      if (g % p != 0) {
         gg = 65535 * m * g;
         e = &pal[*s++];
         e->clr.red = e->clr.green = e->clr.blue = gg;
         e->valid = 1;
         e->transpt = 0;
         }
   return pal;
   }

/*
 * rgbkey(p,r,g,b) - return pointer to key of closest color in palette number p.
 *
 * In color cubes, finds "extra" grays only if r == g == b.
 */
char *rgbkey(int p, double r, double g, double b)
   {
   int n, i;
   double m;
   char *s;

   if (p > 0) {                         /* color */
      if (r == g && g == b) {
         if (p == 1)
            m = 6;
         else
            m = p * (p - 1);
         return cgrays[p - 1] + (int)(0.501 + m * g);
         }
      else {
         if (p == 1)
            n = C1Side;
         else
            n = p;
         m = n - 1;
         i = (int)(0.501 + m * r);
         i = n * i + (int)(0.501 + m * g);
         i = n * i + (int)(0.501 + m * b);
         switch(p) {
            case  1:  return c1cube + i;                /* c1 */
            case  2:  return c2list + i;                /* c2 */
            case  3:  return c3list + i;                /* c3 */
            case  4:  return c4list + i;                /* c4 */
            case  5:  return (char *)allchars + i;      /* c5 */
            case  6:  return (char *)allchars + i;      /* c6 */
            }
         }
      }
   else {                               /* grayscale */
      if (p < -64)
         s = (char *)allchars;
      else
         s = c4list;
      return s + (int)(0.5 + (0.299 * r + 0.587 * g + 0.114 * b) * (-p - 1));
      }

   /*NOTREACHED*/
   return 0;  /* avoid gcc warning */
   }

/*
 * mapping from recognized style attributes to flag values
 */
stringint fontwords[] = {
   { 0,                 24 },           /* number of entries */
   { "arabic",          FONTATT_CHARSET | FONTFLAG_ARABIC },
   { "bold",            FONTATT_WEIGHT  | FONTFLAG_BOLD },
   { "condensed",       FONTATT_WIDTH   | FONTFLAG_CONDENSED },
   { "cyrillic",        FONTATT_CHARSET | FONTFLAG_CYRILLIC },
   { "demi",            FONTATT_WEIGHT  | FONTFLAG_DEMI },
   { "demibold",        FONTATT_WEIGHT  | FONTFLAG_DEMI | FONTFLAG_BOLD },
   { "extended",        FONTATT_WIDTH   | FONTFLAG_EXTENDED },
   { "greek",           FONTATT_CHARSET | FONTFLAG_GREEK },
   { "hebrew",          FONTATT_CHARSET | FONTFLAG_HEBREW },
   { "italic",          FONTATT_SLANT   | FONTFLAG_ITALIC },
   { "latin1",          FONTATT_CHARSET | FONTFLAG_LATIN1 },
   { "latin2",          FONTATT_CHARSET | FONTFLAG_LATIN2 },
   { "latin6",          FONTATT_CHARSET | FONTFLAG_LATIN6 },
   { "light",           FONTATT_WEIGHT  | FONTFLAG_LIGHT },
   { "medium",          FONTATT_WEIGHT  | FONTFLAG_MEDIUM },
   { "mono",            FONTATT_SPACING | FONTFLAG_MONO },
   { "narrow",          FONTATT_WIDTH   | FONTFLAG_NARROW },
   { "normal",          FONTATT_WIDTH   | FONTFLAG_NORMAL },
   { "oblique",         FONTATT_SLANT   | FONTFLAG_OBLIQUE },
   { "proportional",    FONTATT_SPACING | FONTFLAG_PROPORTIONAL },
   { "roman",           FONTATT_SLANT   | FONTFLAG_ROMAN },
   { "sans",            FONTATT_SERIF   | FONTFLAG_SANS },
   { "serif",           FONTATT_SERIF   | FONTFLAG_SERIF },
   { "wide",            FONTATT_WIDTH   | FONTFLAG_WIDE },
};

stringint font_type[] = {
   {0,                  6},
   { "outline",         FONT_OUTLINE },
   { "polygon",         FONT_POLYGON },
   { "texture",         FONT_TEXTURE },
   { "bitmap",          FONT_BITMAP },
   { "pixmap",          FONT_PIXMAP },
   { "extrude",         FONT_EXTRUDE }
};

/*
 * parsefont - extract font family name, style attributes, and size
 *
 * these are window system independent values, so they require
 *  further translation into window system dependent values.
 *
 * returns 1 on an OK font name
 * returns 0 on a "malformed" font (might be a window-system fontname)
 */
int parsefont(char *s, char *family, int *style, int *size, int *tp)
   {
   char c, *a, attr[MAXFONTWORD+1];
   int tmp;

   /*
    * set up the defaults
    */
   *family = '\0';
   *style = 0;
   *size = -1;
   *tp = 5;

   /*
    * now, scan through the raw and break out pieces
    */
   for (;;) {

      /*
       * find start of next comma-separated attribute word
       */
      while (isspace(*s) || *s == ',')  /* trim leading spaces & empty words */
         s++;
      if (*s == '\0')                   /* stop at end of string */
         break;

      /*
       * copy word, converting to lower case to implement case insensitivity
       */
      for (a = attr; (c = *s) != '\0' && c != ','; s++) {
         if (isupper(c))
            c = tolower(c);
         *a++ = c;
         if (a - attr >= MAXFONTWORD)
            return 0;                   /* too long */
         }

      /*
       * trim trailing spaces and terminate word
       */
      while (isspace(a[-1]))
         a--;
      *a = '\0';

      /*
       * interpret word as family name, size, or style characteristic
       */
      if (*family == '\0')
         strcpy(family, attr);          /* first word is the family name */

      else if (sscanf(attr, "%d%c", &tmp, &c) == 1 && tmp > 0) {
         if (*size != -1 && *size != tmp)
            return 0;                   /* if conflicting sizes given */
         *size = tmp;                   /* integer value is a size */
         }

      else {                            /* otherwise it's a style attribute */
         tmp = si_s2i(fontwords, attr); /* look up in table */
         if (tmp != -1) {               /* if recognized */
            if ((tmp & *style) != 0 && (tmp & *style) != tmp)
               return 0;                /* conflicting attribute */
            *style |= tmp;
            }
         else {
            *tp=0;
            for (tmp=1; tmp<=font_type[0].i; tmp++) {
              if (!strcmp(font_type[tmp].s, attr))
                *tp = font_type[tmp].i-1;
              }
            }
         }
      }

   /* got to end of string; it's OK if it had at least a font family */
   return (*family != '\0');
   }

/*
 * parsepattern() - parse an encoded numeric stipple pattern
 */
int parsepattern(char *s, int len, int *width, int *nbits, C_integer *bits)
   {
   C_integer v;
   int i, j, hexdigits_per_row, maxbits = *nbits;
   CURTSTATE();

   /*
    * Get the width
    */
   if (sscanf(s, "%d,", width) != 1) return RunError;
   if (*width < 1) return Failed;

   /*
    * skip over width
    */
   while ((len > 0) && isdigit(*s)) {
      len--; s++;
      }
   if ((len <= 1) || (*s != ',')) return RunError;
   len--; s++;                                  /* skip over ',' */

   if (*s == '#') {
      /*
       * get remaining bits as hex constant
       */
      s++; len--;
      if (len == 0) return RunError;
      hexdigits_per_row = *width / 4;
      if (*width % 4) hexdigits_per_row++;
      *nbits = len / hexdigits_per_row;
      if (len % hexdigits_per_row) (*nbits)++;
      if (*nbits > maxbits) return Failed;
      for (i = 0; i < *nbits; i++) {
         v = 0;
         for (j = 0; j < hexdigits_per_row; j++, len--, s++) {
            if (len == 0) break;
            v <<= 4;
            if (isdigit(*s)) v += *s - '0';
            else switch (*s) {
            case 'a': case 'b': case 'c': case 'd': case 'e': case 'f':
               v += *s - 'a' + 10; break;
            case 'A': case 'B': case 'C': case 'D': case 'E': case 'F':
               v += *s - 'A' + 10; break;
            default: return RunError;
               }
            }
         *bits++ = v;
         }
      }
   else {
      if (*width > 32) return Failed;
      /*
       * get remaining bits as comma-separated decimals
       */
      v = 0;
      *nbits = 0;
      while (len > 0) {
         while ((len > 0) && isdigit(*s)) {
            v = v * 10 + *s - '0';
            len--; s++;
            }
         (*nbits)++;
         if (*nbits > maxbits) return Failed;
         *bits++ = v;
         v = 0;

         if (len > 0) {
            if (*s == ',') { len--; s++; }
            else {
               ReturnErrNum(205, RunError);
               }
            }
         }
      }
   return Succeeded;
   }

/*
 * parsegeometry - parse a string of the form: intxint[+-]int[+-]int
 * Returns:
 *  0 on bad value, 1 if size is set, 2 if position is set, 3 if both are set
 */
int parsegeometry(char *buf, SHORT *x, SHORT *y, SHORT *width, SHORT *height)
   {
   int retval = 0;
   if (isdigit(*buf)) {
      retval++;
      if ((*width = atoi(buf)) <= 0) return 0;
      while (isdigit(*++buf));
      if (*buf++ != 'x') return 0;
      if ((*height = atoi(buf)) <= 0) return 0;
      while (isdigit(*++buf));
      }

   if (*buf == '+' || *buf == '-') {
      retval += 2;
      *x = atoi(buf);
      buf++; /* skip over +/- */
      while (isdigit(*buf)) buf++;

      if (*buf != '+' && *buf != '-') return 0;
      *y = atoi(buf);
      buf++; /* skip over +/- */
      while (isdigit(*buf)) buf++;
      if (*buf) return 0;
      }
   return retval;
   }


/* return failure if operation returns either failure or error */
#define AttemptAttr(operation) do { switch (operation) { case RunError: attr_errval(mid, lenval); return RunError; case Succeeded: break; default: return Failed; } } while(0)

/*
 * wattrib_drop(s, len, d, buf) - free a string that wattrib() made in C
 *  memory for the attribute s, for a caller that has no use for the result.
 *  Only a query makes one, and anything it gives outside buf, the caller's
 *  buffer, is such a string.  A set, such as selection=, may give its own
 *  value, which is not ours to free.
 */
void wattrib_drop(char *s, long len, dptr d, char *buf)
   {
   if (memchr(s, '=', len) == NULL && Qual(*d) && StrLoc(*d) != buf &&
       StrLoc(*d) != NULL)
      free(StrLoc(*d));
   *d = nulldesc;
   }

/*
 * attr_errval(v, n) - make the n characters at v, an attribute's value,
 *  error 145's offending value.  They are copied into the string region,
 *  through C memory since a collection may move the caller's string.
 */
static void attr_errval(char *v, long n)
   {
   char *c, *p = NULL;
   CURTSTATE();
   t_errornumber = 145;
   t_errorvalue = nulldesc;
   t_have_val = 0;
   if ((c = malloc(n + 1)) == NULL)
      return;
   memcpy(c, v, n);
   if ((p = alcstr(c, n)) != NULL) {
      StrLoc(t_errorvalue) = p;
      SetStrLen(t_errorvalue, n);
      t_have_val = 1;
      }
   free(c);
   }

/* does string (already checked for "on" or "off") say "on"? */
/* passthru so clang doesn't complain about extra parentheses*/
#passthru #define ATOBOOL(s) (s[1]=='n')

/*
 * Attribute manipulation
 *
 * wattrib() - get/set a single attribute in a window, return the result attr
 *  string.
 */
int wattrib(wbp w, char *s, long len, dptr answer, char * abuf, int abuflen)
   {
   char val[256], *valptr;
   struct descrip d;
   char *mid, *midend, c;
   int r, a;
   C_integer tmp;
   long lenattr, lenval;
   double gamma;
   SHORT new_height, new_width;
   wsp ws = w->window;
   wcp wc = w->context;
   tended struct descrip f;

   valptr = val;
   /*
    * catch up on any events pending - mainly to update pointerx, pointery
    */
   if (pollevent() == -1)
      fatalerr(141,NULL);

   midend = s + len;
   for (mid = s; mid < midend; mid++)
      if (*mid == '=') break;

   if (mid < midend) {
      /*
       * set an attribute
       */
      lenattr = mid - s;
      lenval  = len - lenattr - 1;
      mid++;

      /*
       * abuf is the caller's buffer of abuflen characters.  No attribute
       * has a name too long for it.
       */
      if (lenattr >= abuflen)
         ReturnErrNum(145, RunError);
      strncpy(abuf, s, lenattr);
      abuf[lenattr] = '\0';

      a = si_s2i(attribs, abuf);
      if (lenval > 255) {
         /*
          * val holds 255 bytes.  Labels copy a longer value themselves,
          * and attributes read from d take it whole; the rest fail.
          * Unknown and read-only attributes still raise their errors.
          */
         switch (a) {
            case A_ICONLABEL: case A_LABEL: case A_WINDOWLABEL:
            case A_COL: case A_COLUMNS: case A_DX: case A_DY:
            case A_HEIGHT: case A_ICONIMAGE: case A_LEADING: case A_LINES:
            case A_LINEWIDTH: case A_POINTERCOL: case A_POINTERROW:
            case A_POINTERX: case A_POINTERY: case A_ROW: case A_ROWS:
            case A_SELECTION: case A_CLIPBOARD: case A_TEXTURE:
            case A_WIDTH: case A_X: case A_Y:
            case A_DEPTH: case A_DISPLAYHEIGHT: case A_DISPLAYWIDTH:
            case A_FHEIGHT: case A_FWIDTH: case A_ASCENT: case A_DESCENT:
            case A_DPI: case A_SAFEAREA:
            case -1:
               break;
            default:
               return Failed;
            }
         val[0] = '\0';
         SetStrLen(d, lenval);
         StrLoc(d) = mid;
         }
      else {
         strncpy(val, mid, lenval);
         val[lenval] = '\0';
         MakeStr(val, strlen(val), &d);
         }

      switch (a) {
      case A_LINES: case A_ROWS: {
         if (!cnv:C_integer(d, tmp))
            return Failed;
         if ((new_height = tmp) < 1)
            return Failed;
         new_height = ROWTOY(w, new_height);
         new_height += MAXDESCENDER(w);
         if (setheight(w, new_height) == Failed) return Failed;
         break;
         }
      case A_COLUMNS: {
         if (!cnv:C_integer(d, tmp))
            return Failed;
         if ((new_width = tmp) < 1)
            return Failed;
         new_width = COLTOX(w, new_width + 1);
         if (setwidth(w, new_width) == Failed) return Failed;
         break;
         }
#ifdef Graphics3D
      case A_DIM:
         AttemptAttr(setdim(w, val));
         break;
      case A_EYE:
         AttemptAttr(seteye(w, val));
         break;
      case A_EYEPOS:
         AttemptAttr(seteyepos(w, val));
         break;
      case A_EYEUP:
         AttemptAttr(seteyeup(w, val));
         break;
      case A_EYEDIR:
         AttemptAttr(seteyedir(w, val));
         break;
#if HAVE_LIBGL
      case A_LIGHT: case A_LIGHT0:
         AttemptAttr(setlight(w, val, GL_LIGHT0));
         break;
      case A_LIGHT1:
         AttemptAttr(setlight(w, val, GL_LIGHT1));
         break;
      case A_LIGHT2:
         AttemptAttr(setlight(w, val, GL_LIGHT2));
         break;
      case A_LIGHT3:
         AttemptAttr( setlight(w, val, GL_LIGHT3));
         break;
      case A_LIGHT4:
         AttemptAttr(setlight(w, val, GL_LIGHT4));
         break;
      case A_LIGHT5:
         AttemptAttr(setlight(w, val, GL_LIGHT5));
         break;
      case A_LIGHT6:
         AttemptAttr(setlight(w, val, GL_LIGHT6));
         break;
      case A_LIGHT7:
         AttemptAttr(setlight(w, val, GL_LIGHT7));
         break;
#endif                                  /* HAVE_LIBGL */
      case A_MESHMODE:
         if (!setmeshmode(w,val)) return Failed;
         break;
      case A_TEXTURE:{
         /* -1 means no curtexture, 0 means f is not initialized */
         AttemptAttr( settexture(w, StrLoc(d), StrLen(d), &f, -1, 0));
         break;
         }
      case A_TEXCOORD:
         AttemptAttr(settexcoords(w, val));
         break;
      case A_TEXMODE:
         AttemptAttr(settexmode(w, val));
         break;
      case A_TEXFILTER:
         if (!w->context->is_3D) return Failed;
         AttemptAttr(settexfilter(w, val));
         break;
      case A_NORMODE:
         AttemptAttr(setnormode(w, val));
         break;
      case A_SLICES:
        AttemptAttr(setslices(w, val));
        break;
      case A_RINGS:
        AttemptAttr(setrings(w, val));
        break;
      case A_FOV:
        AttemptAttr(setfov(w, val));
        break;
      case A_RESOLUTION:
        if (!w->context->is_3D || setresolution(w, val) != Succeeded)
           return Failed;
        break;
      case A_OVERLAY:
        if (!w->context->is_3D) return Failed;
        AttemptAttr(setoverlay(w, val));
        break;
      case A_PICK:
         AttemptAttr(setselectionmode(w, val));
         break;
      case A_BUFFERMODE: {
        if (!strcmp(val,"on")) w->window->buffermode=BUFFERED3D;
        else w->window->buffermode = IMMEDIATE3D;
        break;
        }
#endif                                  /* Graphics3D */
      case A_RGBMODE:
         AttemptAttr(setrgbmode(w, val));
         break;
      case A_HEIGHT: {
         if (!cnv:C_integer(d, tmp))
            return Failed;
         if ((new_height = tmp) < 1) return Failed;
         if (setheight(w, new_height) == Failed) return Failed;
         break;
         }
      case A_WIDTH: {
         if (!cnv:C_integer(d, tmp))
            return Failed;
         if ((new_width = tmp) < 1) return Failed;
         if (setwidth(w, new_width) == Failed) return Failed;
         break;
         }
      case A_SIZE: {
         AttemptAttr(setsize(w, val));
         break;
         }
      case A_GEOMETRY: {
         AttemptAttr(setgeometry(w, val));
         break;
         }
      case A_CLIPBOARD:
      case A_SELECTION: {
         if (setselection(w, &d, a == A_CLIPBOARD) != Succeeded)
            return Failed;
         *answer = d;
         wflush(w);
         return Succeeded;
         }
      case A_INPUTMASK: {
         AttemptAttr(setinputmask(w, val));
         break;
         }
      case A_RESIZE: {
         if (strcmp(val, "on") & strcmp(val, "off"))
            return Failed;
         allowresize(w, ATOBOOL(val));
         break;
         }
      case A_FULLSCREEN: {
         if (strcmp(val, "on") & strcmp(val, "off"))
            return Failed;
         if (setfullscreen(w, ATOBOOL(val)) == Failed)
            return Failed;
         break;
         }
      case A_TITLEBAR: {
         if (w->window->pix != 0) return Failed;
         if (strcmp(val, "on") & strcmp(val, "off"))
            return Failed;
         if (ATOBOOL(val)) {
            SETTITLEBAR(w->window);
            }
         else {
            CLRTITLEBAR(w->window);
            }
         break;
         }
      case A_ROW: {
         if (!cnv:C_integer(d, tmp))
            return Failed;
         ws->y = ROWTOY(w, tmp) + wc->dy;
         break;
         }
      case A_COL: {
         if (!cnv:C_integer(d, tmp))
            return Failed;
         ws->x = COLTOX(w, tmp) + wc->dx;
         break;
         }
      case A_CANVAS: {
         AttemptAttr(setcanvas(w,val));
         break;
         }
      case A_ICONIC: {
         AttemptAttr(seticonicstate(w,val));
         break;
         }
      case A_ICONIMAGE: {
         if (StrLen(d) == 0) return Failed;
         AttemptAttr(seticonimage(w, &d));
         break;
         }
      case A_ICONLABEL:
      case A_LABEL:
      case A_WINDOWLABEL: {
         char *lab = val;
         if (lenval > 255) {
            if ((lab = malloc(lenval + 1)) == NULL)
               ReturnErrNum(305, RunError);
            memcpy(lab, mid, lenval);
            lab[lenval] = '\0';
            }
         if (a == A_ICONLABEL)
            r = seticonlabel(w, lab);
         else
            r = setwindowlabel(w, lab);
         if (lab != val)
            free(lab);
         AttemptAttr(r);
         break;
         }
      case A_ICONPOS: {
         AttemptAttr(seticonpos(w,val));
         break;
         }
      case A_CURSOR: {
         int on_off;
         if (strcmp(val, "on") & strcmp(val, "off"))
            return Failed;
         on_off = ATOBOOL(val);
         setcursor(w, on_off);
         break;
         }
      case A_FONT: {
         AttemptAttr(setfont(w, &valptr));
         break;
         }
      case A_AA: {
#ifdef HAVE_LIBXFT
         AttemptAttr(setaa(w, val));
#elif defined(SDLGraphics)
         /*
          * SDL text is always antialiased, with the faces and sizes the
          * X11 backend's aa=on uses (on MS Windows, those of MS Windows
          * graphics), so either setting leaves it so.
          * Accept the words setaa() accepts, so programs written for
          * X11 run unchanged.
          */
         if (strcmp(val, "on") && strcmp(val, "off") &&
             strcmp(val, "yes") && strcmp(val, "no") &&
             strcmp(val, "true") && strcmp(val, "false") &&
             strcmp(val, "1") && strcmp(val, "0"))
            return Failed;
#else                                   /* HAVE_LIBXFT */
         return Failed;
#endif                                  /* HAVE_LIBXFT */
         break;
         }
      case A_UTF8: {
#if defined(XWindows) || defined(SDLGraphics)
#ifdef Graphics3D
         if (w->context->is_3D)         /* its text always is */
            return Failed;
#endif                                  /* Graphics3D */
         if (strcmp(val, "on") && strcmp(val, "off"))
            return Failed;
         w->context->utf8 = ATOBOOL(val);
         break;
#else                                   /* XWindows || SDLGraphics */
         return Failed;
#endif                                  /* XWindows || SDLGraphics */
         }
      case A_PATTERN: {
         AttemptAttr(SetPattern(w, val, strlen(val)));
         break;
         }
      case A_POS: {
         AttemptAttr(setpos(w, val));
         break;
         }
      case A_POSX: {
         char tmp[268];
         sprintf(tmp,"%s,%d",val,ws->posy);
         AttemptAttr(setpos(w, tmp));
         break;
         }
      case A_POSY: {
         char tmp[268];
         sprintf(tmp,"%d,%s",ws->posx,val);
         AttemptAttr(setpos(w, tmp));
         break;
         }
      case A_FG: {
         if (cnv:C_integer(d, tmp) && tmp < 0) {
            if (isetfg(w, tmp) != Succeeded) return Failed;
            }
         else {
#ifdef Graphics3D
       if (w->context->is_3D) {
          if (setmaterials(w,val) != Succeeded)
             return Failed;
          }
       else
#endif                                  /* Graphics3D */
            if (setfg(w, val) != Succeeded) return Failed;
            }
         break;
         }
      case A_BG: {
         if (cnv:C_integer(d, tmp) && tmp < 0) {
            if (isetbg(w, tmp) != Succeeded) return Failed;
            }
         else {
            if (setbg(w, val) != Succeeded) return Failed;
            }
         break;
         }
      case A_GAMMA: {
         if (sscanf(val, "%lf%c", &gamma, &c) != 1 || gamma <= 0.0)
            return Failed;
         if (setgamma(w, gamma) != Succeeded)
            return Failed;
         break;
         }
      case A_FILLSTYLE: {
         AttemptAttr(setfillstyle(w, val));
         break;
         }
      case A_LINESTYLE: {
         AttemptAttr(setlinestyle(w, val));
         break;
         }
#ifdef Graphics3D
      case A_LAYER: {
         if (!w->context->is_3D || !cnv:C_integer(d, tmp) ||
             setlayer(w, tmp) != Succeeded)
            return Failed;
         break;
         }
#endif                                  /* Graphics3D */
      case A_LINEWIDTH: {
         if (!cnv:C_integer(d, tmp))
            return Failed;
#ifdef Graphics3D
          if (w->context->is_3D) {
            if (setlinewidth3D(w, tmp) == RunError)
               return Failed;
            }
         else
#endif                                  /* Graphics3D */
         if (setlinewidth(w, tmp) == RunError)
            return Failed;
         break;
         }
      case A_POINTER: {
         AttemptAttr(setpointer(w, val));
         break;
         }
      case A_DRAWOP: {
         AttemptAttr(setdrawop(w, val));
         break;
         }
      case A_DISPLAY: {
         AttemptAttr(setdisplay(w,val));
         break;
         }
      case A_X: {
         if (!cnv:C_integer(d, tmp))
            return Failed;
         ws->x = tmp + wc->dx;
         UpdateCursorPos(ws, wc);       /* tell system where to blink it */
         break;
         }
      case A_Y: {
         if (!cnv:C_integer(d, tmp))
            return Failed;
         ws->y = tmp + wc->dy;
         UpdateCursorPos(ws, wc);       /* tell system where to blink it */
         break;
         }
      case A_DX: {
         if (!cnv:C_integer(d, tmp))
            return Failed;
         wc->dx = tmp;
         UpdateCursorPos(ws, wc);       /* tell system where to blink it */
         break;
         }
      case A_DY: {
         if (!cnv:C_integer(d, tmp))
            return Failed;
         wc->dy = tmp;
         UpdateCursorPos(ws, wc);       /* tell system where to blink it */
         break;
         }
      case A_LEADING: {
         if (!cnv:C_integer(d, tmp))
            return Failed;
         setleading(w, tmp);
         break;
         }
      case A_IMAGE: {
#ifdef MSWindows
         ws->initimage.format = UCOLOR_BGR;
#else                                   /* MSWindows */
         ws->initimage.format = UCOLOR_RGB;
#endif                                  /* MSWindows */
         ws->initimage.is_bottom_up = 0;

         /* first try supported image file formats; then try platform-dependent format */
         r = readImage(val, 0, &ws->initimage);
         if (r == Succeeded) {
            /*
             * Show a color table as given; a transparent image keeps
             * its palette so that the background shows through.
             */
            int ix = 0, iy = 0;
            if (imgtorgb(NULL, &ix, &iy, &ws->initimage) != Succeeded)
               linearpal(w, ws->initimage.paltbl);
            setwidth(w, ws->initimage.width);
            setheight(w, ws->initimage.height);
            }
         else
            r = setimage(w, val);

         AttemptAttr(r);
         break;
         }
      case A_ECHO: {
         if (strcmp(val, "on") & strcmp(val, "off"))
            return Failed;
         if (ATOBOOL(val)) SETECHOON(w);
         else CLRECHOON(w);
         break;
         }
      case A_CLIPX:
      case A_CLIPY:
      case A_CLIPW:
      case A_CLIPH: {
         if (!*val) {
            wc->clipx = wc->clipy = 0;
            wc->clipw = wc->cliph = -1;
            unsetclip(w);
            }
         else {
            if (!cnv:C_integer(d, tmp))
               return Failed;
            if (wc->clipw < 0) {
               wc->clipx = wc->clipy = 0;
               wc->clipw = ws->width;
               wc->cliph = ws->height;
               }
            switch (a) {
               case A_CLIPX:  wc->clipx = tmp;  break;
               case A_CLIPY:  wc->clipy = tmp;  break;
               case A_CLIPW:  wc->clipw = tmp;  break;
               case A_CLIPH:  wc->cliph = tmp;  break;
               }
            setclip(w);
            }
         break;
         }
      case A_REVERSE: {
         if (strcmp(val, "on") && strcmp(val, "off"))
            return Failed;
         if ((!ATOBOOL(val) && ISREVERSE(w)) ||
             (ATOBOOL(val) && !ISREVERSE(w))) {
            toggle_fgbg(w);
            ISREVERSE(w) ? CLRREVERSE(w) : SETREVERSE(w);
            }
         break;
         }
      case A_POINTERX: {
         if (!cnv:C_integer(d, tmp))
            return Failed;
         ws->pointerx = tmp + wc->dx;
         warpPointer(w, ws->pointerx, ws->pointery);
         break;
         }
      case A_POINTERY: {
         if (!cnv:C_integer(d, tmp))
            return Failed;
         ws->pointery = tmp + wc->dy;
         warpPointer(w, ws->pointerx, ws->pointery);
         break;
         }
      case A_POINTERCOL: {
         if (!cnv:C_integer(d, tmp))
            return Failed;
         ws->pointerx = COLTOX(w, tmp) + wc->dx;
         warpPointer(w, ws->pointerx, ws->pointery);
         break;
         }
      case A_POINTERROW: {
         if (!cnv:C_integer(d, tmp))
            return Failed;
         ws->pointery = ROWTOY(w, tmp) + wc->dy;
         warpPointer(w, ws->pointerx, ws->pointery);
         break;
         }
      /*
       * remaining valid attributes are error #147
       */
      case A_DEPTH:
      case A_DISPLAYHEIGHT:
      case A_DISPLAYWIDTH:
      case A_FHEIGHT:
      case A_FWIDTH:
      case A_ASCENT:
      case A_DESCENT:
      case A_DPI:
      case A_SAFEAREA:
         ReturnErrNum(147, RunError);
      /*
       * invalid attribute
       */
      default:
         ReturnErrNum(145, RunError);
         }
      /*
       * The result is the attribute as it was given, or as much of it
       * as the caller's buffer holds: a value can be any length.
       */
      if (len >= abuflen)
         len = abuflen - 1;
      strncpy(abuf, s, len);
      abuf[len] = '\0';
      }
   else {
      char *text;
      long n;
      int a;
      /*
       * get an attribute
       */
      if (len >= abuflen)
         ReturnErrNum(145, RunError);
      strncpy(abuf, s, len);
      abuf[len] = '\0';
      switch (a=si_s2i(attribs, abuf)) {
      case A_CLIPBOARD:
      case A_SELECTION:
         if ((text = getselection(w, a == A_CLIPBOARD, &n)) == NULL)
            return Failed;
         MakeStr(text, n, answer);
         break;
      case A_IMAGE:
         ReturnErrNum(147, RunError);
         break;
#ifdef Graphics3D
      case A_DIM:
         MakeInt(wc->dim, answer);
         break;
      case A_FOV:
         sprintf(abuf, "%g", w->window->fov);
         MakeStr(abuf, strlen(abuf), answer);
         break;
      case A_RESOLUTION:
         sprintf(abuf, "%g", w->window->resolution > 0.0 ?
                 w->window->resolution : 1.0);
         MakeStr(abuf, strlen(abuf), answer);
         break;
      case A_EYE:
         sprintf(abuf,"%.2f,%.2f,%.2f,%.2f,%.2f,%.2f,%.2f,%.2f,%.2f",
                 w->window->eyeposx, w->window->eyeposy, w->window->eyeposz, w->window->eyedirx,
                 w->window->eyediry, w->window->eyedirz, w->window->eyeupx, w->window->eyeupy, w->window->eyeupz);
         MakeStr(abuf, strlen(abuf), answer);
         break;
      case A_EYEPOS:
          sprintf(abuf,"%.2f,%.2f,%.2f", w->window->eyeposx, w->window->eyeposy, w->window->eyeposz);
         MakeStr(abuf, strlen(abuf), answer);
         break;
      case A_EYEUP:
         sprintf(abuf, "%.2f,%.2f,%.2f", w->window->eyeupx, w->window->eyeupy, w->window->eyeupz);
        MakeStr(abuf, strlen(abuf), answer);
        break;
      case A_EYEDIR:
        sprintf(abuf, "%.2f,%.2f,%.2f", w->window->eyedirx, w->window->eyediry, w->window->eyedirz);
        MakeStr(abuf, strlen(abuf), answer);
        break;
      case A_LIGHT:
      case A_LIGHT0:
         getlight(w, 0, abuf, abuflen);
         MakeStr(abuf, strlen(abuf), answer);
         break;
      case A_LIGHT1:
        getlight(w, 1, abuf, abuflen);
        MakeStr(abuf, strlen(abuf), answer);
        break;
      case A_LIGHT2:
        getlight(w, 2, abuf, abuflen);
        MakeStr(abuf, strlen(abuf), answer);
        break;
      case A_LIGHT3:
        getlight(w, 3, abuf, abuflen);
        MakeStr(abuf, strlen(abuf), answer);
        break;
      case A_LIGHT4:
        getlight(w, 4, abuf, abuflen);
        MakeStr(abuf, strlen(abuf), answer);
        break;
      case A_LIGHT5:
        getlight(w, 5, abuf, abuflen);
        MakeStr(abuf, strlen(abuf), answer);
        break;
      case A_LIGHT6:
        getlight(w, 6, abuf, abuflen);
        MakeStr(abuf, strlen(abuf), answer);
        break;
      case A_LIGHT7:
        getlight(w, 7, abuf, abuflen);
        MakeStr(abuf, strlen(abuf), answer);
        break;
      case A_MESHMODE:
        getmeshmode(w, abuf);
        MakeStr(abuf, strlen(abuf), answer);
        break;
      case A_TEXTURE:
        gettexture( w, answer );
        /* looks like a memory leak to me */
        if (is:string(*answer)) StrLoc(*answer) = strdup(StrLoc(*answer));
        break;
      case A_TEXMODE:
        gettexmode( w, abuf, answer );
        break;
      case A_TEXFILTER:
        if (!wc->is_3D) return Failed;
        strcpy(abuf, wc->texlinear ? "linear" : "nearest");
        MakeStr(abuf, strlen(abuf), answer);
        break;
      case A_NORMODE:
         if (!wc->normode){
            strcpy(abuf, "off");
            MakeStr(abuf, 3, answer);
         }
         else if (wc->normode==1){
            strcpy(abuf, "auto");
            MakeStr(abuf, 4, answer);
         }
         else{
            strcpy(abuf, "on");
            MakeStr(abuf, 2, answer);
         }
         break;
      case A_TEXCOORD:
         strcpy(abuf, "auto");
         if (wc->autogen)
            MakeStr(abuf, 4, answer);
         else {
            char *s = gettexcoords(w);
            if (s == NULL)
               return Failed;
            MakeStr(s, strlen(s), answer);
            }
         break;
      case A_SLICES:
        MakeInt(wc->slices, answer);
        break;
      case A_RINGS:
        MakeInt(wc->rings, answer);
        break;
      case A_OVERLAY:
        if (!wc->is_3D) return Failed;
        strcpy(abuf, wc->overlay ? "on" : "off");
        MakeStr(abuf, strlen(abuf), answer);
        break;
      case A_LAYER:
        if (!wc->is_3D) return Failed;
        MakeInt(wc->layer, answer);
        break;
      case A_RGBMODE:
         switch (wc->rgbmode) {
            case 0: strcpy(abuf, "auto"); break;
            case 1: strcpy(abuf, "24"); break;
            case 2: strcpy(abuf, "48"); break;
            case 3: strcpy(abuf, "normalized"); break;
            }
         MakeStr(abuf, strlen(abuf), answer);
         break;
      case A_PICK: {
         sprintf(abuf,"%s",((w->window->selectionenabled==1)?"on":"off"));
         MakeStr(abuf, strlen(abuf), answer);
         break;
         }
      case A_GLRENDERER: {
#if HAVE_LIBGL
         sprintf(abuf,"%s", (char *) glGetString(GL_RENDERER));
#else                                   /* HAVE_LIBGL */
         sprintf(abuf,"%s", "Unknown");
#endif                                  /* HAVE_LIBGL */
         MakeStr(abuf, strlen(abuf), answer);
         break;
         }
      case A_GLVENDOR: {
#if HAVE_LIBGL
         sprintf(abuf,"%s", (char *) glGetString(GL_VENDOR));
#else                                   /* HAVE_LIBGL */
         sprintf(abuf,"%s", "Unknown");
#endif                                  /* HAVE_LIBGL */
         MakeStr(abuf, strlen(abuf), answer);
         break;
         }
      case A_GLVERSION: {
#if HAVE_LIBGL
         sprintf(abuf,"%s", (char *) glGetString(GL_VERSION));
#else                                   /* HAVE_LIBGL */
         sprintf(abuf,"%s", "Unknown");
#endif                                  /* HAVE_LIBGL */
         MakeStr(abuf, strlen(abuf), answer);
         break;
         }
      case A_BUFFERMODE: {
         sprintf(abuf,"%s",((w->window->buffermode==BUFFERED3D)?"on":"off"));
         MakeStr(abuf, strlen(abuf), answer);
         break;
         }
#else                                   /* Graphics3D */
      case A_DIM:
         MakeInt(0, answer);            /* every window is a 2D one */
         break;
#endif                                  /* Graphics3D */
      case A_VISUAL:
         if (getvisual(w, abuf) == Failed) return Failed;
         MakeStr(abuf, strlen(abuf), answer);
         break;
      case A_DEPTH:
         MakeInt(SCREENDEPTH(w), answer);
         break;
      case A_DISPLAY:
         getdisplay(w, abuf);
         MakeStr(abuf, strlen(abuf), answer);
         break;
      case A_ASCENT:
      case A_DESCENT:
      case A_FHEIGHT:
      case A_FWIDTH:
      case A_LEADING: {
         int n;
#ifdef Graphics3D
         if (wc->is_3D && wc->overlay) {
            double width, ascent, descent;
            if (overtext(w, "M", &width, &ascent, &descent) != Succeeded)
               return Failed;
            n = (a == A_ASCENT) ? ascent : (a == A_DESCENT) ? descent :
                (a == A_FWIDTH) ? ceil(width) : ascent + descent;
            }
         else
#endif                                  /* Graphics3D */
         n = (a == A_ASCENT) ? ASCENT(w) : (a == A_DESCENT) ? DESCENT(w) :
             (a == A_FWIDTH) ? FWIDTH(w) : (a == A_LEADING) ? LEADING(w) :
             FHEIGHT(w);
         MakeInt(n, answer);
         break;
         }
      case A_INPUTMASK: {
         char *s = abuf;
         int mask = w->window->inputmask;
         if (mask & PointerMotionMask)
            *s++ = 'm';
         if (mask & KeyReleaseMask)
            *s++ = 'k';
         if (mask & WindowClosureMask)
            *s++ = 'c';
         if (mask & WindowFocusMask)
            *s++ = 'f';
         if (mask & TouchInputMask)
            *s++ = 't';
         if (mask & GestureInputMask)
            *s++ = 'g';
         *s = 0;
         MakeStr(abuf, strlen(abuf), answer);
         break;
         }
      case A_ROW:
         MakeInt(YTOROW(w, ws->y - wc->dy), answer);
         break;
      case A_COL:
         MakeInt(1 + XTOCOL(w, ws->x - wc->dx), answer);
         break;
      case A_POINTERROW: {
         XPoint xp;
         query_pointer(w, &xp);
         MakeInt(YTOROW(w, xp.y - wc->dy), answer);
         break;
         }
      case A_POINTERCOL: {
         XPoint xp;
         query_pointer(w, &xp);
         MakeInt(1 + XTOCOL(w, xp.x - wc->dx), answer);
         break;
         }
      case A_LINES:
      case A_ROWS:
         MakeInt(YTOROW(w,ws->height - DESCENT(w)), answer);
         break;
      case A_COLUMNS:
         MakeInt(XTOCOL(w,ws->width), answer);
         break;
      case A_POS: case A_POSX: case A_POSY:
         if (getpos(w) == Failed)
            return Failed;
         switch (a) {
         case A_POS:
            sprintf(abuf, "%d,%d", ws->posx, ws->posy);
            MakeStr(abuf, strlen(abuf), answer);
            break;
         case A_POSX:
            MakeInt(ws->posx, answer);
            break;
         case A_POSY:
            MakeInt(ws->posy, answer);
            break;
            }
         break;
      case A_FG:
#ifdef Graphics3D
          if (w->context->is_3D)
            getmaterials(w, abuf);
         else
#endif
         getfg(w, abuf);
         MakeStr(abuf, strlen(abuf), answer);
         break;
      case A_BG:
         getbg(w, abuf);
         MakeStr(abuf, strlen(abuf), answer);
         break;
      case A_GAMMA:
#ifdef DescriptorDouble
         answer->vword.realval = wc->gamma;
#else                                   /* DescriptorDouble */
         Protect(BlkLoc(*answer) = (union block *)alcreal(wc->gamma),
            return RunError);
#endif                                  /* DescriptorDouble */
         answer->dword = D_Real;
         break;
      case A_FILLSTYLE:
         sprintf(abuf, "%s",
            (wc->fillstyle == FS_SOLID) ? "solid" :
            (wc->fillstyle == FS_STIPPLE) ? "masked" : "textured");
         MakeStr(abuf, strlen(abuf), answer);
         break;
      case A_LINESTYLE:
         getlinestyle(w, abuf);
         MakeStr(abuf, strlen(abuf), answer);
         break;
      case A_LINEWIDTH:
         MakeInt(LINEWIDTH(w), answer);
         break;
      case A_HEIGHT: { MakeInt(ws->height, answer); break; }
      case A_WIDTH: { MakeInt(ws->width, answer); break; }
      case A_SIZE:
         sprintf(abuf, "%d,%d", ws->width, ws->height);
         MakeStr(abuf, strlen(abuf), answer);
         break;
      case A_RESIZE:
         sprintf(abuf,"%s",(ISRESIZABLE(w)?"on":"off"));
         MakeStr(abuf, strlen(abuf), answer);
         break;
      case A_FULLSCREEN:
         sprintf(abuf,"%s",(ISFULLSCREEN(w)?"on":"off"));
         MakeStr(abuf, strlen(abuf), answer);
         break;
      case A_DISPLAYHEIGHT:
         MakeInt(DISPLAYHEIGHT(w), answer);
         break;
      case A_DISPLAYWIDTH:
         MakeInt(DISPLAYWIDTH(w), answer);
         break;
      case A_DPI:
         MakeInt(WINDOWDPI(w), answer);
         break;
      case A_SAFEAREA: {
         int x = 0, y = 0, wd = ws->width, ht = ws->height;
#ifdef SDLGraphics
         sdl_safearea(w, &x, &y, &wd, &ht);
#endif                                  /* SDLGraphics */
         sprintf(abuf, "%dx%d+%d+%d", wd, ht, x, y);
         MakeStr(abuf, strlen(abuf), answer);
         break;
         }
      case A_CURSOR:
         sprintf(abuf,"%s",(ISCURSORON(w)?"on":"off"));
         MakeStr(abuf, strlen(abuf), answer);
         break;
      case A_ECHO:
         sprintf(abuf,"%s",(ISECHOON(w)?"on":"off"));
         MakeStr(abuf, strlen(abuf), answer);
         break;
      case A_REVERSE:
         sprintf(abuf,"%s",(ISREVERSE(w)?"on":"off"));
         MakeStr(abuf, strlen(abuf), answer);
         break;
      case A_FONT:
         getfntnam(w, abuf, abuflen);
         MakeStr(abuf, strlen(abuf), answer);
         break;
      case A_AA:
#ifdef HAVE_LIBXFT
         sprintf(abuf, "%s", w->context->aa ? "on" : "off");
#elif defined(SDLGraphics)
         sprintf(abuf, "on");
#else                                   /* HAVE_LIBXFT */
         sprintf(abuf, "off");
#endif                                  /* HAVE_LIBXFT */
         MakeStr(abuf, strlen(abuf), answer);
         break;
      case A_UTF8:
         sprintf(abuf, "%s", wc->utf8 ? "on" : "off");
         MakeStr(abuf, strlen(abuf), answer);
         break;
      case A_X:  MakeInt(ws->x - wc->dx, answer); break;
      case A_Y:  MakeInt(ws->y - wc->dy, answer); break;
      case A_DX: MakeInt(wc->dx, answer); break;
      case A_DY: MakeInt(wc->dy, answer); break;
      case A_POINTERX: {
         XPoint xp;
         query_pointer(w, &xp);
         MakeInt(xp.x - wc->dx, answer);
         break;
         }
      case A_POINTERY: {
         XPoint xp;
         query_pointer(w, &xp);
         MakeInt(xp.y - wc->dy, answer);
         break;
         }
      case A_POINTER:
         getpointername(w, abuf);
         MakeStr(abuf, strlen(abuf), answer);
         break;
      case A_DRAWOP:
         getdrawop(w, abuf);
         MakeStr(abuf, strlen(abuf), answer);
         break;
      case A_GEOMETRY:
         if (getpos(w) == Failed) return Failed;
         if (ws->win)
           sprintf(abuf, "%dx%d+%d+%d",
                   ws->width, ws->height, ws->posx, ws->posy);
         else
           sprintf(abuf, "%dx%d", ws->pixwidth, ws->pixheight);
         MakeStr(abuf, strlen(abuf), answer);
         break;
      case A_CANVAS:
         getcanvas(w, abuf);
         MakeStr(abuf, strlen(abuf), answer);
         break;
      case A_ICONIC:
         geticonic(w, abuf);
         MakeStr(abuf, strlen(abuf), answer);
         break;
      /*
       * Another thread may set these strings meanwhile and free the old
       * ones, so copy them under the lock the setters take.
       */
      case A_ICONIMAGE:
         winrsc_lock();
         if (ICONFILENAME(w) != NULL)
            snprintf(abuf, abuflen, "%s", ICONFILENAME(w));
         else *abuf = '\0';
         winrsc_unlock();
         MakeStr(abuf, strlen(abuf), answer);
         break;
      case A_ICONLABEL:
         winrsc_lock();
         if (ICONLABEL(w) == NULL) {
            winrsc_unlock();
            return Failed;
            }
         if (strlen(ICONLABEL(w)) < abuflen) {
            snprintf(abuf, abuflen, "%s", ICONLABEL(w));
            MakeStr(abuf, strlen(abuf), answer);
            }
         else {
            /*
             * Too long for abuf: a C copy, which the caller frees.
             */
            char *lab = salloc(ICONLABEL(w));
            winrsc_unlock();
            if (lab == NULL)
               ReturnErrNum(305, RunError);
            MakeStr(lab, strlen(lab), answer);
            break;
            }
         winrsc_unlock();
         break;
      case A_LABEL:
      case A_WINDOWLABEL:
         winrsc_lock();
         if (WINDOWLABEL(w) == NULL) {
            winrsc_unlock();
            return Failed;
            }
         if (strlen(WINDOWLABEL(w)) < abuflen) {
            snprintf(abuf, abuflen, "%s", WINDOWLABEL(w));
            MakeStr(abuf, strlen(abuf), answer);
            }
         else {
            /*
             * Too long for abuf: a C copy, which the caller frees.
             */
            char *lab = salloc(WINDOWLABEL(w));
            winrsc_unlock();
            if (lab == NULL)
               ReturnErrNum(305, RunError);
            MakeStr(lab, strlen(lab), answer);
            break;
            }
         winrsc_unlock();
         break;
      case A_ICONPOS: {
         switch (geticonpos(w,abuf)) {
            case Failed: return Failed;
            case RunError:  return Failed;
            }
         MakeStr(abuf, strlen(abuf), answer);
         break;
         }
      case A_PATTERN: {
         s = w->context->patternname;
         if (s != NULL) {
            strcpy(abuf, s);
            MakeStr(abuf, strlen(s), answer);
            }
         else {
            strcpy(abuf, "black");
            MakeStr(abuf, 5, answer);
            }
         break;
         }
      case A_CLIPX:
         if (wc->clipw >= 0)
            MakeInt(wc->clipx, answer);
         else
            *answer = nulldesc;
         break;
      case A_CLIPY:
         if (wc->clipw >= 0)
            MakeInt(wc->clipy, answer);
         else
            *answer = nulldesc;
         break;
      case A_CLIPW:
         if (wc->clipw >= 0)
            MakeInt(wc->clipw, answer);
         else
            *answer = nulldesc;
         break;
      case A_CLIPH:
         if (wc->clipw >= 0)
            MakeInt(wc->cliph, answer);
         else
            *answer = nulldesc;
         break;
      default:
         ReturnErrNum(145, RunError);
         }
   }
   wflush(w);
   return Succeeded;
   }

/*
 * rectargs -- interpret rectangle arguments uniformly
 *
 *  Given an arglist and the index of the next x value, rectargs sets
 *  x/y/width/height to explicit or defaulted values.  These result values
 *  are in canonical form:  Width and height are nonnegative and x and y
 *  have been corrected by dx and dy.
 *
 *  Returns index of bad argument, if any, or -1 for success.
 */
int rectargs(wbp w, int argc, dptr argv, int i,
             C_integer *px, C_integer *py, C_integer *pw, C_integer *ph)
   {
   int defw, defh;
   wcp wc = w->context;
   wsp ws = w->window;

   /*
    * Get x and y, defaulting to -dx and -dy.
    */
   if (i >= argc)
      *px = -wc->dx;
   else if (!def:C_integer(argv[i], -wc->dx, *px))
      return i;

   if (++i >= argc)
      *py = -wc->dy;
   else if (!def:C_integer(argv[i], -wc->dy, *py))
      return i;

   *px += wc->dx;
   *py += wc->dy;

   /*
    * Get w and h, defaulting to extend to the edge
    */
   defw = ws->width - *px;
   defh = ws->height - *py;

   if (++i >= argc)
      *pw = defw;
   else if (!def:C_integer(argv[i], defw, *pw))
      return i;

   if (++i >= argc)
      *ph = defh;
   else if (!def:C_integer(argv[i], defh, *ph))
      return i;

   /*
    * Correct negative w/h values.
    */
   if (*pw < 0)
      *px -= (*pw = -*pw);
   if (*ph < 0)
      *py -= (*ph = -*ph);

   return -1;
   }

/*
 * docircles -- draw or file circles.
 *
 *  Helper for DrawCircle and FillCircle.
 *  Returns index of bad argument, or -1 for success.
 */
int docircles(wbp w, int argc, dptr argv, int fill)
   {
   XArc arc;
   int i, dx, dy;
   double x, y, r, theta, alpha;

   dx = w->context->dx;
   dy = w->context->dy;

   for (i = 0; i < argc; i += 5) {      /* for each set of five args */

      /*
       * Collect arguments.
       */
      if (i + 2 >= argc)
         return i + 2;                  /* missing y or r */
      if (!cnv:C_double(argv[i], x))
         return i;
      if (!cnv:C_double(argv[i + 1], y))
         return i + 1;
      if (!cnv:C_double(argv[i + 2], r))
         return i + 2;
      if (i + 3 >= argc)
         theta = 0.0;
      else if (!def:C_double(argv[i + 3], 0.0, theta))
         return i + 3;
      if (i + 4 >= argc)
         alpha = 2 * Pi;
      else if (!def:C_double(argv[i + 4], 2 * Pi, alpha))
         return i + 4;

      /*
       * Put in canonical form: r >= 0, -2*pi <= theta < 0, alpha >= 0.
       */
      if (r < 0) {                      /* ensure positive radius */
         r = -r;
         theta += Pi;
         }
      if (alpha < 0) {                  /* ensure positive extent */
         theta += alpha;
         alpha = -alpha;
         }

      theta = fmod(theta, 2 * Pi);
      if (theta > 0)                    /* normalize initial angle */
         theta -= 2 * Pi;

      /*
       * Build the Arc descriptor.
       */
      arc.x = x + dx - r;
      arc.y = y + dy - r;
      ARCWIDTH(arc) = 2 * r;
      ARCHEIGHT(arc) = 2 * r;

      arc.angle1 = ANGLE(theta);
      if (alpha >= 2 * Pi)
         arc.angle2 = EXTENT(2 * Pi);
      else
         arc.angle2 = EXTENT(alpha);

      /*
       * Draw or fill the arc.
       */
      if (fill) {                       /* {} required due to form of macros */
         fillarcs(w, &arc, 1);
         }
      else {
         drawarcs(w, &arc, 1);
         }
      }
   return -1;
   }


/*
 * genCurve - draw a smooth curve through a set of points.  Algorithm from
 *  Barry, Phillip J., and Goldman, Ronald N. (1988).
 *  A Recursive Evaluation Algorithm for a class of Catmull-Rom Splines.
 *  Computer Graphics 22(4), 199-204.
 *
 * TODO: this algorithm generates a good number of duplicate coordinates.
 * Filter them as they are placed on the output array to be passed to helper.
 */
void genCurve(wbp w, XPoint *p, int n, void (*helper) (wbp, XPoint [], int))
{
   int    i, j, steps;
   float  ax, ay, bx, by, stepsize, stepsize2, stepsize3;
   float  x, dx, d2x, d3x, y, dy, d2y, d3y;
   XPoint *thepoints = NULL;
   long npoints = 0;

   for (i = 3; i < n; i++) {
      /*
       * build the coefficients ax, ay, bx and by, using:
       *                             _              _   _    _
       *   i                 i    1 | -1   3  -3   1 | | Pi-3 |
       *  Q (t) = T * M   * G   = - |  2  -5   4  -1 | | Pi-2 |
       *               CR    Bs   2 | -1   0   1   0 | | Pi-1 |
       *                            |_ 0   2   0   0_| |_Pi  _|
       */

      ax = p[i].x - 3 * p[i-1].x + 3 * p[i-2].x - p[i-3].x;
      ay = p[i].y - 3 * p[i-1].y + 3 * p[i-2].y - p[i-3].y;
      bx = 2 * p[i-3].x - 5 * p[i-2].x + 4 * p[i-1].x - p[i].x;
      by = 2 * p[i-3].y - 5 * p[i-2].y + 4 * p[i-1].y - p[i].y;

      /*
       * calculate the forward differences for the function using
       * intervals of size 0.1
       */
#ifndef abs
#define abs(x) ((x)<0?-(x):(x))
#endif
#ifndef max
#define max(x,y) ((x>y)?x:y)
#endif

#if VMS
      {
      int tmp1 = abs(p[i-1].x - p[i-2].x);
      int tmp2 = abs(p[i-1].y - p[i-2].y);
      steps = max(tmp1, tmp2) + 10;
      }
#else                                           /* VMS */
      steps = max(abs(p[i-1].x - p[i-2].x), abs(p[i-1].y - p[i-2].y)) + 10;
#endif                                          /* VMS */

      if (steps+4 > npoints) {
         if (thepoints != NULL) free(thepoints);
         thepoints = (XPoint *)malloc((steps+4) * sizeof(XPoint));
         npoints = steps+4;
         }

      stepsize = 1.0/steps;
      stepsize2 = stepsize * stepsize;
      stepsize3 = stepsize * stepsize2;

      x = thepoints[0].x = p[i-2].x;
      y = thepoints[0].y = p[i-2].y;
      dx = (stepsize3*0.5)*ax + (stepsize2*0.5)*bx + (stepsize*0.5)*(p[i-1].x-p[i-3].x);
      dy = (stepsize3*0.5)*ay + (stepsize2*0.5)*by + (stepsize*0.5)*(p[i-1].y-p[i-3].y);
      d2x = (stepsize3*3) * ax + stepsize2 * bx;
      d2y = (stepsize3*3) * ay + stepsize2 * by;
      d3x = (stepsize3*3) * ax;
      d3y = (stepsize3*3) * ay;

      /* calculate the points for drawing the curve */

      for (j = 0; j < steps; j++) {
         x = x + dx;
         y = y + dy;
         dx = dx + d2x;
         dy = dy + d2y;
         d2x = d2x + d3x;
         d2y = d2y + d3y;
         thepoints[j + 1].x = (int)x;
         thepoints[j + 1].y = (int)y;
         }
      helper(w, thepoints, steps + 1);
      }
   if (thepoints != NULL) {
      free(thepoints);
      thepoints = NULL;
      }
   }

void curveLister(wbp w, XPoint *pts, int n)
{
   int i;
   struct descrip d;
   struct descrip *dp = (struct descrip *) w;

   /*
    * Algorithm computes duplicate points, so filter them.
    * w is actually a descrip ptr to a list to put into.
    */
   for(i=0; i<n; i++) {
      if ((i==0) || (pts[i].x != pts[i-1].x) || (pts[i].y != pts[i-1].y)) {
         MakeInt(pts[i].x, &d);
         c_put(dp, &d);
         MakeInt(pts[i].y, &d);
         c_put(dp, &d);
         }
      }
}

static void curveHelper(wbp w, XPoint *thepoints, int n)
   {
   /*
    * Could use drawpoints(w, thepoints, n)
    *  but that ignores the linewidth and linestyle attributes...
    * Might make linestyle work a little better by "compressing" straight
    *  sections produced by genCurve into single drawline points.
    */
   drawlines(w, thepoints, n);
   }

/*
 * draw a smooth curve through the array of points
 */
void drawCurve(wbp w, XPoint *p, int n)
   {
   genCurve(w, p, n, curveHelper);
   }


void waitkey(FILE *w)
{
   struct descrip answer;
   /* throw away pending events */
   while (BlkD(((wbp)w)->window->listp,List)->size > 0) {
      wgetevent((wbp)w, &answer,-1);
      }
   /* wait for an event */
   wgetevent((wbp)w, &answer,-1);
}

#if !NT
  extern FILE *flog;
#endif                                          /* NT */



/*
 * Compare two unsigned long values for qsort or qsearch.
 */
int ulcmp(pointer p1, pointer p2)
   {
   register unsigned long u1 = *(unsigned int *)p1;
   register unsigned long u2 = *(unsigned int *)p2;

   if (u1 < u2)
      return -1;
   else
      return (u1 > u2);
   }


/*
 * And now, the stringint data.
 * Convention: the 0'th element of a stringint array contains the
 * NULL string, and an integer count of the # of elements in the array.
 */

stringint attribs[] = {
   { 0,                 NUMATTRIBS},
   {"aa",               A_AA},
   {"ascent",           A_ASCENT},
   {"bg",               A_BG},
   {"buffer",           A_BUFFERMODE},
   {"canvas",           A_CANVAS},
   {"ceol",             A_CEOL},
   {"clipboard",        A_CLIPBOARD},
   {"cliph",            A_CLIPH},
   {"clipw",            A_CLIPW},
   {"clipx",            A_CLIPX},
   {"clipy",            A_CLIPY},
   {"col",              A_COL},
   {"columns",          A_COLUMNS},
   {"cursor",           A_CURSOR},
   {"depth",            A_DEPTH},
   {"descent",          A_DESCENT},
   {"dim",              A_DIM},
   {"display",          A_DISPLAY},
   {"displayheight",    A_DISPLAYHEIGHT},
   {"displaywidth",     A_DISPLAYWIDTH},
   {"dpi",              A_DPI},
   {"drawop",           A_DRAWOP},
   {"dx",               A_DX},
   {"dy",               A_DY},
   {"echo",             A_ECHO},
   {"eye",              A_EYE},
   {"eyedir",           A_EYEDIR},
   {"eyepos",           A_EYEPOS},
   {"eyeup",            A_EYEUP},
   {"fg",               A_FG},
   {"fheight",          A_FHEIGHT},
   {"fillstyle",        A_FILLSTYLE},
   {"font",             A_FONT},
   {"fovangle",         A_FOV},
   {"fullscreen",       A_FULLSCREEN},
   {"fwidth",           A_FWIDTH},
   {"gamma",            A_GAMMA},
   {"geometry",         A_GEOMETRY},
   {"glrenderer",       A_GLRENDERER},
   {"glvendor",         A_GLVENDOR},
   {"glversion",        A_GLVERSION},
   {"height",           A_HEIGHT},
   {"iconic",           A_ICONIC},
   {"iconimage",        A_ICONIMAGE},
   {"iconlabel",        A_ICONLABEL},
   {"iconpos",          A_ICONPOS},
   {"image",            A_IMAGE},
   {"inputmask",        A_INPUTMASK},
   {"label",            A_LABEL},
   {"layer",            A_LAYER},
   {"leading",          A_LEADING},
   {"light",            A_LIGHT},
   {"light0",           A_LIGHT0},
   {"light1",           A_LIGHT1},
   {"light2",           A_LIGHT2},
   {"light3",           A_LIGHT3},
   {"light4",           A_LIGHT4},
   {"light5",           A_LIGHT5},
   {"light6",           A_LIGHT6},
   {"light7",           A_LIGHT7},
   {"lines",            A_LINES},
   {"linestyle",        A_LINESTYLE},
   {"linewidth",        A_LINEWIDTH},
   {"meshmode",         A_MESHMODE},
   {"normode",          A_NORMODE},
   {"overlay",          A_OVERLAY},
   {"pattern",          A_PATTERN},
   {"pick",             A_PICK},
   {"pointer",          A_POINTER},
   {"pointercol",       A_POINTERCOL},
   {"pointerrow",       A_POINTERROW},
   {"pointerx",         A_POINTERX},
   {"pointery",         A_POINTERY},
   {"pos",              A_POS},
   {"posx",             A_POSX},
   {"posy",             A_POSY},
   {"resize",           A_RESIZE},
   {"resolution",       A_RESOLUTION},
   {"reverse",          A_REVERSE},
   {"rgbmode",          A_RGBMODE},
   {"rings",            A_RINGS},
   {"row",              A_ROW},
   {"rows",             A_ROWS},
   {"safearea",         A_SAFEAREA},
   {"selection",        A_SELECTION},
   {"size",             A_SIZE},
   {"slices",           A_SLICES},
   {"texcoord",         A_TEXCOORD},
   {"texfilter",        A_TEXFILTER},
   {"texmode",          A_TEXMODE},
   {"texture",          A_TEXTURE},
   {"titlebar",         A_TITLEBAR},
   {"utf8",             A_UTF8},
   {"visual",           A_VISUAL},
   {"width",            A_WIDTH},
   {"windowlabel",      A_WINDOWLABEL},
   {"x",                A_X},
   {"y",                A_Y},
};

void gotorc(wbp w,int r,int c)
{
   wsp ws = w->window;
   wcp wc = w->context;

   /*
    * turn the cursor off
    */
   hidecrsr(ws);

      ws->y = ROWTOY(w, r);
      ws->x = COLTOX(w, c);
      ws->x += wc->dx;
      ws->y += wc->dy;

      /*
       * turn it back on at new location
       */
      UpdateCursorPos(ws, wc);
      showcrsr(ws);
}

void gotoxy(wbp w, int x, int y)
{
   wsp ws = w->window;
   wcp wc = w->context;

   x += wc->dx;
   y += wc->dy;

   hidecrsr(ws);

   ws->x = x;
   ws->y = y;

   UpdateCursorPos(ws, wc);
   showcrsr(ws);
}

void drawpts(wbp w, XPoint *points, int npoints)
{
   drawpoints(w, points, npoints);
}

int guicurses_lines(wbp w)
{
   return YTOROW(w,w->window->height - DESCENT(w));
}

int guicurses_cols(wbp w)
{
   return XTOCOL(w,w->window->width - DESCENT(w));
}

/* convenience function: C language set clip region */

/*
 * convenience function: C language draw rectangle
 */
void drawRectangle(wbp w,int x,int y,int width,int height)
{
  XRectangle r[1];
  RECX(r[0]) = x;
  RECY(r[0]) = y;
  RECWIDTH(r[0]) = width;
  RECHEIGHT(r[0]) = height;
  drawrectangles(w,r,1);
}

int Wx()
{
   return IntVal(amperX);
}

int Wy()
{
   return IntVal(amperY);
}

/*
 * convenience function: C language set-attribute
 */
char * watt(wbp w, char *s)
{
   int config=0, len = strlen(s);
   struct descrip throw;
   char foo[256];
   wattrib(w, s, strlen(s), &throw, foo, sizeof foo);

   if (len > 4) {
      if (!strncmp(s, "pos=", 4)) config |= 1;
      if (len > 5) {
         if (!strncmp(s, "posx=", 5)) config |= 1;
         if (!strncmp(s, "posy=", 5)) config |= 1;
         if (!strncmp(s, "rows=", 5)) config |= 2;
         if (!strncmp(s, "size=", 5)) config |= 2;
         if (len > 6) {
            if (!strncmp(s, "width=", 6)) config |= 2;
            if (!strncmp(s, "lines=", 6)) config |= 2;
            if (len > 7) {
               if (!strncmp(s, "height=", 7)) config |= 2;
               if (!strncmp(s, "resize=", 7)) config |= 2;
               if (len > 8) {
                  if (!strncmp(s, "columns=", 8)) config |= 2;
                  if (len > 9) {
                     if (!strncmp(s, "geometry=", 9)) config |= 3;
                     }
                  }
                }
            }
         }
      }

   if (config) {
      if (do_config(w, config) == Failed) return NULL;
      }

   if (strchr(s, '=') == NULL) {
      if (is:integer(throw)) {
         sprintf(foo, "%ld", (long)(IntVal(throw)));
         }
      else if (!is:string(throw)) return NULL;
      return strdup(foo);
      }
   return NULL;
}


char child_window_generic(wbp w, wbp wp, int child_window)
{
   wsp ws;
   wcp wc;
   struct wbind_list *curr;
   wdp wd = wp->window->display;
#ifdef Graphics3D
   int is_3d = (child_window==CHILD_WIN3D)? 1 : 0;
#endif                                  /* Graphics3D */

   /*
    * allocate a window state, and a context
    */

   Protect(ws = alc_winstate(), { free_binding(w); return 0; });
   bind_window(w, ws);
   ws->display = wd;
    CLRTITLEBAR(ws);
   Protect(wc = alc_context(w), { free_binding(w); return 0; });
   bind_context(w, wc);
   wc->display = wd;

   GRFX_INCREF(wd);

   ws->listp.dword = D_List;
   BlkLoc(ws->listp) = (union block *) alclist(0, MinListSlots);
   ws->width = ws->height = 0;

   ws->children=NULL;
   ws->parent = wp;

   curr = (struct wbind_list *) malloc(sizeof(struct wbind_list));
   curr->child = w;
   winrsc_lock();                       /* threads may share the parent */
   wp->refcount++;
   curr->next = wp->window->children;
   wp->window->children = curr;
   w->refcount++;
   winrsc_unlock();

   /*
    * some attributes of the context determine window defaults
    */

#ifdef Graphics3D
   ws->is_3D = wc->is_3D = is_3d;
   if (is_3d){
      if (init_3dcontext(w) == Failed)
               return 0;
      }
   if (child_window >= CHILD_WINTEXTURE ){
      wtp wt;
      ws->texindex = child_window - CHILD_WINTEXTURE;
      wt = &(ws->display->stex[ws->texindex]);
      ws->height = wt->height;
      ws->width  = wt->width;
      ws->y = 0;
      ws->x = 0;
      ws->type = TEXTURE_WSTATE;
      wc->is_3D = 0;
      w->window->buffermode = 1;
      }
   else
#endif                                  /* Graphics3D */
      {
      ws->y = 0;
      ws->x = 0;
      ws->y += wc->dy;
      ws->x += wc->dx;
      }
  return 1;
}

/*
 * There are more, X-specific stringint arrays in ../common/xwindow.c
 */

#else                                   /* Graphics */

/*
 * Stubs to prevent dynamic loader from rejecting cfunc library of IPL.
 */
int palnum(dptr *d)                                     { return 0; }
char *rgbkey(int p, double r, double g, double b)       { return 0; }

#endif                                  /* Graphics */


/*
 * The next section consists of code to deal with string-integer
 * (stringint) symbols.  See rstructs.h.
 */

/*
 * string-integer comparison, for qsearch()
 */
static int sicmp(siptr sip1, siptr sip2)
{
  return strcmp(sip1->s, sip2->s);
}

/*
 * string-integer lookup function: given a string, return its integer
 */
int si_s2i(siptr sip, char *s)
{
  stringint key;
  siptr p;
  key.s = s;

  p = (siptr)qsearch((char *)&key,(char *)(sip+1),sip[0].i,sizeof(key),sicmp);
  if (p) return p->i;
  return -1;
}

/*
 * string-integer inverse function: given an integer, return its string
 */
char *si_i2s(siptr sip, int i)
{
  register siptr sip2 = sip+1;
  for(;sip2<=sip+sip[0].i;sip2++) if (sip2->i == i) return sip2->s;
  return NULL;
}
