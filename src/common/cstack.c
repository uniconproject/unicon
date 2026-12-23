/*
 * cstack.c - print_cstack(addr, ctx), the C stack of the calling thread.
 *
 * segvtrap() calls it for a fault it cannot tie to a Unicon frame: in a
 * thread a library started, such as a Mesa renderer's, or after main()
 * has returned, while exit handlers run.  Run-time error 302 "in startup
 * code" says nothing more about where that was.  interp() calls it
 * when its stack check stops a program with run-time error 301 or 308,
 * to show what used up the stack.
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
 * The header line also gives the address of the instruction that
 * faulted, read from the signal's context.  That needs no lookup in
 * the loaded modules, so it is printed even when the walk cannot run.
 * When that instruction is not mapped, the compiler's unwinder would
 * fault again, and the caller is shown in its place.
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
   (defined(__linux__) || defined(__FreeBSD__) || defined(__APPLE__) || \
    defined(__HAIKU__))
#define CStackTrace 1
#include <unwind.h>
#endif

#ifdef CStackTrace
#include <dlfcn.h>
#include <signal.h>
#include <stdint.h>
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

/*
 * Whether n bytes at p can be read: write() fails with EFAULT, where
 * reading them would fault.
 */
static int cstack_readable(void *p, size_t n)
{
   int fd[2], ok;

   if (pipe(fd) != 0)
      return 1;                         /* cannot tell */
   ok = write(fd[1], p, n) == (ssize_t)n;
   close(fd[0]);
   close(fd[1]);
   return ok;
}

/*
 * The program counter at the fault, from the context the signal handler
 * was given, and the return address of the function it is in, or of the
 * function it was called into if that call was its last step.  Returns 0
 * where this file does not know the context's layout.  The return
 * address is in the link register or, on x86, on top of the stack.  A
 * pc of 0, from a call through a null function pointer, is a real pc.
 * *fp is the frame pointer where cstack_walk() is to follow it.
 */
static int cstack_fault_regs(void *ctx, void **pc, void **ret, void ***fp)
{
   ucontext_t *uc = ctx;
   void **sp = NULL;
   int known = 1;

   *pc = *ret = NULL;
   *fp = NULL;
   if (uc == NULL)
      return 0;
#if defined(__linux__) && defined(__x86_64__)
   *pc = (void *)uc->uc_mcontext.gregs[REG_RIP];
   sp = (void **)uc->uc_mcontext.gregs[REG_RSP];
#elif defined(__linux__) && defined(__aarch64__)
   *pc = (void *)uc->uc_mcontext.pc;
   *ret = (void *)uc->uc_mcontext.regs[30];
#elif defined(__linux__) && defined(__riscv)
   *pc = (void *)uc->uc_mcontext.__gregs[REG_PC];
   *ret = (void *)uc->uc_mcontext.__gregs[REG_RA];
#elif defined(__FreeBSD__) && defined(__x86_64__)
   *pc = (void *)uc->uc_mcontext.mc_rip;
   sp = (void **)uc->uc_mcontext.mc_rsp;
#elif defined(__FreeBSD__) && defined(__aarch64__)
   *pc = (void *)uc->uc_mcontext.mc_gpregs.gp_elr;
   *ret = (void *)uc->uc_mcontext.mc_gpregs.gp_lr;
#elif defined(__APPLE__) && defined(__x86_64__)
   *pc = (void *)uc->uc_mcontext->__ss.__rip;
   sp = (void **)uc->uc_mcontext->__ss.__rsp;
#elif defined(__APPLE__) && defined(__aarch64__)
   *pc = (void *)uc->uc_mcontext->__ss.__pc;
   *ret = (void *)uc->uc_mcontext->__ss.__lr;
#elif defined(__HAIKU__) && defined(__x86_64__)
   *pc = (void *)uc->uc_mcontext.rip;
   sp = (void **)uc->uc_mcontext.rsp;
   *fp = (void **)uc->uc_mcontext.rbp;
#else
   known = 0;
#endif
   if (sp != NULL && cstack_readable(sp, sizeof *sp))
      *ret = *sp;
   return known;
}

/*
 * Print pc and its callers by the chain of frame pointers.  Haiku's
 * unwinder cannot walk past a signal handler.  The run-time system and
 * Haiku's own libraries keep frame pointers; a function that does not
 * is left out or ends the walk.
 */
static void cstack_walk(void *pc, void **fp)
{
   void **next;
   int i;

   cstack_frame_line(0, pc, 1, NULL, 0);
   for (i = 1; i < CSTACK_MAX; i++) {
      if (((uintptr_t)fp & (sizeof *fp - 1)) != 0 ||
          !cstack_readable(fp, 2 * sizeof *fp) || fp[1] == NULL)
         break;
      cstack_frame_line(i, fp[1], 0, NULL, 0);
      next = (void **)fp[0];
      if (next <= fp)
         break;
      fp = next;
      }
}

void print_cstack(void *addr, void *ctx)
{
   char line[512];
   void *pc, *ret, **fp;
   int i, known;
#ifdef CStackUnwind
   int exact = 1;
   unw_context_t uc;
   unw_cursor_t c;
   unw_word_t ip, off;
   char name[256];
#else                                   /* CStackUnwind */
   struct cstack cs;
#endif                                  /* CStackUnwind */

   known = cstack_fault_regs(ctx, &pc, &ret, &fp);
   if (known)
      cstack_put(line, snprintf(line, sizeof line,
         "\nC stack of the faulting thread, fault address %p,\npc %p:\n",
         addr, pc));
   else if (addr == NULL)
      cstack_put(line, snprintf(line, sizeof line,
         "\nC stack of the thread:\n"));
   else
      cstack_put(line, snprintf(line, sizeof line,
         "\nC stack of the faulting thread, fault address %p:\n", addr));

   /*
    * Code that is not mapped, such as a module unloaded while a thread
    * still ran in it, has no unwind data, and the compiler's unwinder
    * then reads the instructions at pc, which faults again and ends the
    * process.  Show the caller that the return address gives instead.
    * libunwind checks such reads, and walks on from this handler.
    */
   if (known && (pc == NULL || !cstack_readable(pc, 1))) {
      cstack_put(line, snprintf(line, sizeof line,
         "  #0  %p (not mapped)\n", pc));
      if (ret != NULL)
         cstack_frame_line(1, ret, 0, NULL, 0);
#ifdef CStackUnwind
      known = 0;
      cstack_put(line, snprintf(line, sizeof line,
         "  and from the signal handler:\n"));
#else                                   /* CStackUnwind */
      return;
#endif                                  /* CStackUnwind */
      }

   if (fp != NULL) {
      cstack_walk(pc, fp);
      return;
      }

#ifdef CStackUnwind
   /*
    * Start at the fault, from the signal's context, where libunwind can
    * (from version 1.3): some systems' signal trampolines end a walk
    * that starts in this handler.
    */
#if defined(UNW_VERSION) && defined(UNW_VERSION_CODE)
#if UNW_VERSION >= UNW_VERSION_CODE(1, 3)
#define CStackSignalFrame
#endif
#endif
#ifdef CStackSignalFrame
   if (known && unw_init_local2(&c, (unw_context_t *)ctx,
                                UNW_INIT_SIGNAL_FRAME) == 0)
      ;
   else
#endif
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

void print_cstack(void *addr, void *ctx)
{
   (void)addr;
   (void)ctx;
}

#endif                                  /* CStackTrace */
