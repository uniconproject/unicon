/*
 * File: rwinrsc.r
 *  Icon graphics interface resources
 *
 * Resources are allocated through a layer of internal management
 * routines in order to handle aliasing and resource sharing.
 */
#ifdef Graphics

/*
 * global variables.
 */

wcp wcntxts = NULL;
wsp wstates = NULL;
wbp wbndngs = NULL;
int win_highwater = -1;

#ifdef XWindows
#include "rxrsc.ri"
#endif                                  /* XWindows */

/*
 * Threads share bindings, window states, contexts and displays.  Their
 * lists and reference counts, and the strings a window keeps such as its
 * label, change under this lock.  SDL graphics uses its own lock, which it
 * also holds while it presents windows and delivers their events.
 * Elsewhere the lock is a mutex that a waiting thread holds without
 * stopping a garbage collection; it must not be held across anything that
 * allocates in the heap or waits for events, and it does not nest.
 */
void winrsc_lock()
   {
#ifdef SDLGraphics
   usdl_lock();
#else                                   /* SDLGraphics */
   MUTEX_LOCKID_CONTROLLED(MTX_WINRSC);
#endif                                  /* SDLGraphics */
   }

void winrsc_unlock()
   {
#ifdef SDLGraphics
   usdl_unlock();
#else                                   /* SDLGraphics */
   MUTEX_UNLOCKID(MTX_WINRSC);
#endif                                  /* SDLGraphics */
   }

/*
 * Set a binding's window state or context.  A binding is on the list
 * from the start, and handle_misc() reads these under the lock.
 */
void bind_window(wbp w, wsp ws)
   {
   winrsc_lock();
   w->window = ws;
   winrsc_unlock();
   }

void bind_context(wbp w, wcp wc)
   {
   winrsc_lock();
   w->context = wc;
   winrsc_unlock();
   }

#ifndef SDLGraphics
/*
 * clear the binding pointers to a window state or context about to be
 * freed, so that the search for the window of an event skips the binding
 * until free_binding() takes it off the list.  The caller holds
 * winrsc_lock().
 */
void unbind_window(wsp ws, wcp wc)
   {
   wbp wb;

   for (wb = wbndngs; wb; wb = wb->next) {
      if (ws && wb->window == ws) wb->window = NULL;
      if (wc && wb->context == wc) wb->context = NULL;
      }
   }
#endif                                  /* SDLGraphics */

/*
 * allocate a window binding structure
 */
wbp alc_wbinding()
   {
   wbp w;
   CURTSTATE();

   GRFX_ALLOC(w, _wbinding);
   winrsc_lock();
   GRFX_LINK(w, wbndngs);
   winrsc_unlock();
   return w;
   }

/*
 * keep a window binding, with its window and context, until free_binding()
 */
void hold_binding(wbp w)
   {
   winrsc_lock();
   w->refcount++;
   winrsc_unlock();
   }

/*
 * free a window binding.  The last reference keeps it on the list
 * until its window and context are gone: on X11, closing a window
 * waits for its DestroyNotify, and handle_misc() finds the window
 * through this list.  free_window() and free_context() clear the
 * binding's pointers when they free what they point to.
 */
void free_binding(wbp w)
   {
   int last;

   winrsc_lock();
   last = (--w->refcount == 0);
   winrsc_unlock();
   if (last) {
#if defined(Graphics3D) && HAVE_LIBGL
      if (w->window)
         u3d_unbind(w);
#endif                                  /* Graphics3D && HAVE_LIBGL */
      if (w->window) free_window(w->window);
      if (w->context) free_context(w->context);
      winrsc_lock();
      GRFX_UNCHAIN(w, wbndngs);
      winrsc_unlock();
      free(w);
      }
   }

#else                                   /* Graphics */
/* static char junk;                    /* avoid empty module */
#endif                                  /* Graphics */
