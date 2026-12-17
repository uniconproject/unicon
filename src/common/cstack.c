/*
 * cstack.c - print_cstack(addr), the C stack of the calling thread.
 *
 * segvtrap() calls it for a fault it cannot tie to a Unicon frame: in a
 * thread a library started, such as a Mesa renderer's, or after main()
 * has returned, while exit handlers run.  Run-time error 302 "in startup
 * code" says nothing more about where that was.
 *
 * Each line names the module and the offset in it, which addr2line
 * turns into a source line, and the function.  With libunwind, which
 * configure looks for, the function is found in the full symbol table,
 * static functions included.  Without it, the frames come from the
 * compiler's unwinder, which libgcc_s and macOS's libSystem provide to
 * every program, and dladdr() gives the nearest exported symbol.  Other
 * systems, MS Windows among them, get an empty print_cstack(); MSYS2's
 * clang has libunwind but no dladdr().
 *
 * All but the innermost frame are at a return address, the instruction
 * after a call.  When the call is the last thing in its function, as a
 * call that does not return, that address is the start of the next
 * function, so a frame is looked up one byte back.  The frame a signal
 * interrupted is where it stopped, and is looked up as it is.
 *
 * auto.h comes before any system header: it defines _GNU_SOURCE, and
 * glibc declares dladdr() only under it.  The other run-time headers
 * are not needed here.
 */

#include "auto.h"

#if defined(HAVE_LIBUNWIND) && !defined(_WIN32)
#define CStackTrace 1
#define CStackUnwind 1                  /* walk the stack with libunwind */
#define UNW_LOCAL_ONLY
#include <libunwind.h>
#elif defined(__GNUC__) && \
   (defined(__linux__) || defined(__FreeBSD__) || defined(__APPLE__))
#define CStackTrace 1
#include <unwind.h>
#endif

#ifdef CStackTrace
#include <dlfcn.h>
#include <stdio.h>
#include <string.h>
#include <unistd.h>

#define CSTACK_MAX 64

/*
 * write() rather than stdio: the fault may have come in the middle of
 * a stdio call that holds a stream's lock.
 */
static void cstack_put(char *line, int len)
{
   if (len < 0)
      return;
   if (len > 511) {                     /* cut short by snprintf() */
      len = 511;
      line[len - 1] = '\n';
      }
   if (write(STDERR_FILENO, line, len) < 0)
      return;
}

/*
 * Print frame i at pc.  name and off are the function and the offset
 * in it when the caller knows them, else NULL.  exact is zero for a
 * return address.
 */
static void cstack_frame_line(int i, void *pc, int exact, const char *name,
                              unsigned long off)
{
   Dl_info info;
   char line[512];
   const char *file, *base;
   unsigned long modoff;

   /*
    * A function a return address starts is the one after the caller.
    */
   if (!exact && name != NULL && off == 0)
      name = NULL;
   if (!dladdr(exact ? pc : (void *)((char *)pc - 1), &info) ||
       info.dli_fname == NULL) {
      if (name != NULL)
         cstack_put(line, snprintf(line, sizeof line, "  #%-2d %p (%s+%#lx)\n",
            i, pc, name, off));
      else
         cstack_put(line, snprintf(line, sizeof line, "  #%-2d %p\n", i, pc));
      return;
      }
   file = info.dli_fname;
   if ((base = strrchr(file, '/')) != NULL)
      file = base + 1;
   modoff = (unsigned long)((char *)pc - (char *)info.dli_fbase);
   if (name == NULL && info.dli_sname != NULL) {
      name = info.dli_sname;
      off = (unsigned long)((char *)pc - (char *)info.dli_saddr);
      }
   if (name != NULL)
      cstack_put(line, snprintf(line, sizeof line, "  #%-2d %s+%#lx (%s+%#lx)\n",
         i, file, modoff, name, off));
   else
      cstack_put(line, snprintf(line, sizeof line, "  #%-2d %s+%#lx\n",
         i, file, modoff));
}

#ifndef CStackUnwind
struct cstack {
   void *pc[CSTACK_MAX];
   char exact[CSTACK_MAX];
   int n;
   };

static _Unwind_Reason_Code cstack_step(struct _Unwind_Context *ctx, void *arg)
{
   struct cstack *cs = arg;
   int before = 0;                      /* set for a signal's frame */
   void *pc = (void *)_Unwind_GetIPInfo(ctx, &before);

   if (pc == NULL || cs->n == CSTACK_MAX)
      return _URC_END_OF_STACK;
   cs->exact[cs->n] = (cs->n == 0 || before != 0);
   cs->pc[cs->n++] = pc;
   return _URC_NO_REASON;
}
#endif                                  /* CStackUnwind */

void print_cstack(void *addr)
{
   char line[512];
   int i;
#ifdef CStackUnwind
   int exact = 1;
   unw_context_t uc;
   unw_cursor_t c;
   unw_word_t ip, off;
   char name[256];
#else                                   /* CStackUnwind */
   struct cstack cs;
#endif                                  /* CStackUnwind */

   cstack_put(line, snprintf(line, sizeof line,
      "\nC stack of the faulting thread, fault address %p:\n", addr));

#ifdef CStackUnwind
   if (unw_getcontext(&uc) != 0 || unw_init_local(&c, &uc) != 0)
      return;
   for (i = 0; i < CSTACK_MAX; i++) {
      if (unw_get_reg(&c, UNW_REG_IP, &ip) != 0 || ip == 0)
         break;
      if (unw_get_proc_name(&c, name, sizeof name, &off) == 0)
         cstack_frame_line(i, (void *)ip, exact, name, (unsigned long)off);
      else
         cstack_frame_line(i, (void *)ip, exact, NULL, 0);
      /* The frame under a signal's is the code the signal interrupted. */
      exact = unw_is_signal_frame(&c) > 0;
      if (unw_step(&c) <= 0)
         break;
      }
#else                                   /* CStackUnwind */
   cs.n = 0;
   _Unwind_Backtrace(cstack_step, &cs);
   for (i = 0; i < cs.n; i++)
      cstack_frame_line(i, cs.pc[i], cs.exact[i], NULL, 0);
#endif                                  /* CStackUnwind */
}

#else                                   /* CStackTrace */

void print_cstack(void *addr)
{
   (void)addr;
}

#endif                                  /* CStackTrace */
