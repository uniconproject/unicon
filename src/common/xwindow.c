/*
 * xwindow.c - X Window System-specific routines
 */
#include "../h/define.h"
#include "../h/config.h"
#ifdef XWindows

typedef struct {
  char *s;
  int i;
} stringint, *siptr;

#if !VMS
   #undef VMS
#endif                  /* VMS */

#if VMS
   #undef UNIX
   #include "decw$include:Xlib.h"
   #include "decw$include:Xutil.h"
   #include "decw$include:Xos.h"
   #include "decw$include:Xatom.h"
   #include "decw$include:cursorfont.h"
   #include "decw$include:keysym.h"
   #define UNIX 0
#else                   /* VMS */
   #include <X11/Xlib.h>
   #include <X11/Xutil.h>
   #include <X11/Xos.h>
   #include <X11/Xatom.h>
   #include <X11/cursorfont.h>
   #include <X11/keysym.h>
   #include <X11/XKBlib.h>
#endif                  /* VMS */

int GraphicsHome  = XK_Home;
int GraphicsLeft  = XK_Left;
int GraphicsUp    = XK_Up;
int GraphicsRight = XK_Right;
int GraphicsDown  = XK_Down;
int GraphicsPrior = XK_Prior;
int GraphicsNext  = XK_Next;
int GraphicsEnd   = XK_End;

/*
 * Translate a key event.  Put ascii result if any in s.
 * Return number of ascii (>0) if the key was "normal" and s is filled in.
 * Return 0 if the key was strange and keysym should be returned.
 * Return -1 if the key was a modifier key and should be dropped.
 */
int translate_key_event(XKeyEvent *event, char *s, KeySym *k)
{
   int i = XLookupString(event, s, 10, k, NULL);

   /* Control makes no other character of these, but X gives NUL and ^^ */
   if (i == 1 && (event->state & ControlMask) &&
       (*k == XK_grave || *k == XK_asciitilde))
      s[0] = (*k == XK_grave) ? '`' : '~';

   if (i > 0)
      return i;         /* "normal" key */
   else if (IsModifierKey(*k) || *k == NoSymbol)
      return -1;        /* modifier key, or one that the layout leaves out */
   else
      return 0;         /* other (e.g. function key) */
}

#include "../h/xkeysyms.h"

/*
 * keysym_char(k) - the character outside of Latin-1 that key symbol k is, or
 * 0 if it is no such character.
 */
int keysym_char(KeySym k)
{
   int lo = 0, hi = sizeof(keyruns) / sizeof(keyruns[0]) - 1, mid;

   if (k >= 0x1000100 && k <= 0x110FFFF)
      return (int)(k - 0x1000000);
   if (k >= 0x20A0 && k <= 0x20CF)      /* currency signs */
      return (int)k;
   while (lo <= hi) {
      mid = (lo + hi) / 2;
      if (k < keyruns[mid].sym)
         hi = mid - 1;
      else if (k >= (KeySym)keyruns[mid].sym + keyruns[mid].n)
         lo = mid + 1;
      else
         return keyruns[mid].ch + (int)(k - keyruns[mid].sym);
      }
   return 0;
}


/*
 * The keys that are held down now while window w has the keyboard focus: a
 * character without modifiers, or the key symbol if the key types none.
 */
int xkeys_down(Display *d, Window w, int *codes, int max)
{
   Window focus, root, child;
   XWindowAttributes wa;
   char down[32];
   KeySym k;
   unsigned int mask;
   int kc, rx, ry, x, y, revert, c, n = 0;

   XGetInputFocus(d, &focus, &revert);
   if (!XQueryPointer(d, w, &root, &child, &rx, &ry, &x, &y, &mask))
      return 0;
   if (focus != w) {
      /* without a window manager the focus is where the mouse is */
      if (focus != PointerRoot || !XGetWindowAttributes(d, w, &wa) ||
          x < 0 || y < 0 || x >= wa.width || y >= wa.height)
         return 0;
      }
   XQueryKeymap(d, down);
   for (kc = 8; kc < 256 && n < max; kc++) {
      if (!(down[kc >> 3] & (1 << (kc & 7)))) continue;
      k = XkbKeycodeToKeysym(d, kc, XkbGroupForCoreState(mask), 0);
      if (IsKeypadKey(k) && (mask & Mod2Mask))
         k = XkbKeycodeToKeysym(d, kc, XkbGroupForCoreState(mask), 1);
      if (k == NoSymbol) continue;
      if (k >= XK_KP_Multiply && k <= XK_KP_9)
         c = (int)(k - XK_KP_Multiply) + '*';
      else if (k < 0x100 || (k >= 0xFE00 && k <= 0xFFFF))
         c = (int)k;
      else if ((c = keysym_char(k)) == 0)
         continue;                      /* such as a key for the volume */
      codes[n++] = c;
      }
   return n;
}


stringint drawops[] = {
   { 0, 16},
   {"and",      GXand},
   {"andInverted",  GXandInverted},
   {"andReverse",   GXandReverse},
   {"clear",        GXclear},
   {"copy",     GXcopy},
   {"copyInverted", GXcopyInverted},
   {"equiv",        GXequiv},
   {"invert",       GXinvert},
   {"nand",     GXnand},
   {"noop",     GXnoop},
   {"nor",      GXnor},
   {"or",       GXor},
   {"orInverted",   GXorInverted},
   {"orReverse",    GXorReverse},
   {"set",      GXset},
   {"xor",      GXxor},
};

#define NUMCURSORSYMS   78

stringint cursorsyms[] = {
  { 0, NUMCURSORSYMS},
  {"X cursor",      XC_X_cursor},
  {"arrow",     XC_arrow},
  {"based arrow down",  XC_based_arrow_down},
  {"based arrow up",    XC_based_arrow_up},
  {"boat",      XC_boat},
  {"bogosity",      XC_bogosity},
  {"bottom left corner",XC_bottom_left_corner},
  {"bottom right corner",XC_bottom_right_corner},
  {"bottom side",   XC_bottom_side},
  {"bottom tee",    XC_bottom_tee},
  {"box spiral",    XC_box_spiral},
  {"center ptr",    XC_center_ptr},
  {"circle",        XC_circle},
  {"clock",     XC_clock},
  {"coffee mug",    XC_coffee_mug},
  {"cross",     XC_cross},
  {"cross reverse", XC_cross_reverse},
  {"crosshair",     XC_crosshair},
  {"diamond cross", XC_diamond_cross},
  {"dot",       XC_dot},
  {"dotbox",        XC_dotbox},
  {"double arrow",  XC_double_arrow},
  {"draft large",   XC_draft_large},
  {"draft small",   XC_draft_small},
  {"draped box",    XC_draped_box},
  {"exchange",      XC_exchange},
  {"fleur",     XC_fleur},
  {"gobbler",       XC_gobbler},
  {"gumby",     XC_gumby},
  {"hand1",     XC_hand1},
  {"hand2",     XC_hand2},
  {"heart",     XC_heart},
  {"icon",      XC_icon},
  {"iron cross",    XC_iron_cross},
  {"left ptr",      XC_left_ptr},
  {"left side",     XC_left_side},
  {"left tee",      XC_left_tee},
  {"leftbutton",    XC_leftbutton},
  {"ll angle",      XC_ll_angle},
  {"lr angle",      XC_lr_angle},
  {"man",       XC_man},
  {"middlebutton",  XC_middlebutton},
  {"mouse",     XC_mouse},
  {"pencil",        XC_pencil},
  {"pirate",        XC_pirate},
  {"plus",      XC_plus},
  {"question arrow",    XC_question_arrow},
  {"right ptr",     XC_right_ptr},
  {"right side",    XC_right_side},
  {"right tee",     XC_right_tee},
  {"rightbutton",   XC_rightbutton},
  {"rtl logo",      XC_rtl_logo},
  {"sailboat",      XC_sailboat},
  {"sb down arrow", XC_sb_down_arrow},
  {"sb h double arrow", XC_sb_h_double_arrow},
  {"sb left arrow", XC_sb_left_arrow},
  {"sb right arrow",    XC_sb_right_arrow},
  {"sb up arrow",   XC_sb_up_arrow},
  {"sb v double arrow", XC_sb_v_double_arrow},
  {"shuttle",       XC_shuttle},
  {"sizing",        XC_sizing},
  {"spider",        XC_spider},
  {"spraycan",      XC_spraycan},
  {"star",      XC_star},
  {"target",        XC_target},
  {"tcross",        XC_tcross},
  {"top left arrow",    XC_top_left_arrow},
  {"top left corner",   XC_top_left_corner},
  {"top right corner",  XC_top_right_corner},
  {"top side",      XC_top_side},
  {"top tee",       XC_top_tee},
  {"trek",      XC_trek},
  {"ul angle",      XC_ul_angle},
  {"umbrella",      XC_umbrella},
  {"ur angle",      XC_ur_angle},
  {"watch",     XC_watch},
  {"xterm",     XC_xterm},
  {"num glyphs",    XC_num_glyphs},
};

#else                   /* XWindows */
#pragma GCC diagnostic push
#pragma GCC diagnostic ignored "-Wunused-variable"
  static char x;
#pragma GCC diagnostic pop
#endif                  /* XWindows */
