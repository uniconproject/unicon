/*
 * ccomp.c - routines for compiling and linking the C program produced
 *   by the translator.
 */
#include "../h/gsupport.h"
#include "cglobals.h"
#include "ctrans.h"
#include "ctree.h"
#include "ccode.h"
#include "csym.h"
#include "cproto.h"
/*
 * Angle brackets so the -I build directory is searched before a
 * ccomp_param.h left beside this file by an in-tree configure.
 */
#include <ccomp_param.h>

extern char *refpath;

/*
 * The following code is operating-system dependent [@tccomp.01].  Definition
 *  of ExeFlag and LinkLibs.
 */

#if PORT
   /* something is needed */
Deliberate Syntax Error
#endif                                          /* PORT */

#if MSDOS
#ifdef NTGCC
#define ExeFlag "-o"
#define LinkLibs " -lm"
#else
#define ExeFlag " "
#define LinkLibs " rt.lib libtp.lib gdbm.lib kernel32.lib winmm.lib WSOCK32.LIB ODBC32.LIB SHELL32.LIB"
#endif
#endif

#if UNIX || MVS || VM
#define ExeFlag "-o"
#define LinkLibs " -lm"
#endif                                          /* UNIX ... */

#if VMS
#include file
#define ExeFlag "link/exe="
#define LinkLibs ""
#endif                                          /* VMS */

/*
 * End of operating-system specific code.
 */

/*
 * Structure to hold the list of Icon run-time libraries that must be
 *  linked in.
 */
struct lib {
   char *libname;
   int nm_sz;
   struct lib *next;
   };
static struct lib *liblst;

/*
 * addlib - add a new library to the list the must be linked.
 */
void addlib(char *libname)
   {
   static struct lib **nxtlib = &liblst;
   struct lib *l;

   l = NewStruct(lib);

/*
 * The following code is operating-system dependent [@tccomp.02].
 *   Change path syntax if necessary.
 */

#if PORT
   /* something is needed */
Deliberate Syntax Error
#endif                                          /* PORT */

#if UNIX || MSDOS || MVS || VM
   l->libname = libname;
   l->nm_sz = strlen(libname);
#endif                                          /* UNIX ... */

#if VMS
   /* change directory string to VMS format */
   {
      struct fileparts *fp;
      char   *newlibname = alloc(strlen(libname) + 20);

      strcpy(newlibname, libname);
      fp = fparse(libname);
      if (strcmp(fp->name, "rt") == 0 && strcmp(fp->ext, ".olb") == 0)
         strcat(newlibname, "/lib/include=data");
      else
         strcat(newlibname, "/lib");
      l->libname = newlibname;
      l->nm_sz = strlen(newlibname);
      }
#endif                                          /* VMS */

/*
 * End of operating-system specific code.
 */

   l->next = NULL;
   *nxtlib = l;
   nxtlib = &l->next;
   }

#if UNIX || NTGCC
/*
 * Return a copy of the space-separated flags s without the -O options.
 *  Used for -nO, on both the -p options and the configure-supplied flags.
 *  A quoted stretch is part of its token, so -O inside an argument such
 *  as -DHELP='"use -O2"' is left alone.  Backslash escapes the next
 *  character inside double quotes; single quotes are literal.
 */
static char *rmv_O_flags(char *s)
{
   char *rslt, *q, *p;
   int drop;
   char quote;

   rslt = q = alloc(strlen(s) + 1);
   p = s;
   while (*p) {
      drop = (p[0] == '-' && p[1] == 'O' && (p == s || p[-1] == ' '));
      while (*p && *p != ' ') {
         if (*p == '\'' || *p == '"') {
            quote = *p;
            if (!drop)
               *q++ = *p;
            p++;
            while (*p && *p != quote) {
               if (quote == '"' && *p == '\\' && p[1]) {
                  if (!drop)
                     *q++ = *p;
                  p++;
                  }
               if (!drop)
                  *q++ = *p;
               if (*p)
                  p++;
               }
            if (*p) {
               if (!drop)
                  *q++ = *p;
               p++;
               }
            }
         else {
            if (!drop)
               *q++ = *p;
            p++;
            }
         }
      if (*p == ' ') {
         if (!drop)
            *q++ = *p;
         p++;
         }
      }
   *q = '\0';
   return rslt;
}

/*
 * Compiler for generated C.  ICONC_CFLAGS and the rest were probed with
 * configure's CC, which is not necessarily "cc", so that is the default.
 * -C replaces it.  -nO also strips -O options baked into that command.
 * A value that is only the leading space from iconc_c_escape means CC
 * was empty; keep the historical compiler in that case.
 */
static char *host_compiler(void)
{
   char *cc;

   cc = c_comp;
   if (!c_comp_explicit && ICONC_CC[0] != '\0' &&
       !(ICONC_CC[0] == ' ' && ICONC_CC[1] == '\0'))
      cc = ICONC_CC;
   if (!opt_hc_opts)
      cc = rmv_O_flags(cc);
   return cc;
}
#endif                                  /* UNIX || NTGCC */

/*
 * This routine removes the optimizations options from
 * the string of options to be sent to the host compiler
 */
static
char *
rmv_ccomp_opts(char * opts)
{
#if PORT || MSDOS || MVS || VM || VMS
   /* something may be needed */
   fprintf(stderr, "warning: option \"-nO\" unsupported on this platform.\n");
   return opts;
#endif                                          /* PORT || ... */

#if UNIX
   /*
    * This used to assume -O was the first option and skip to the next
    * one, reading past the end of an empty or -O-less string.
    */
   return rmv_O_flags(opts);
#endif
}


/*
 * Grow a string.  One doubling is not enough when a single piece is
 * longer than the buffer, so keep growing until it fits.
 */
char *growcat(char *buf, int *buflenp, int n, ...)
{
   int i, need;
   char *s, *t;
   va_list args;
   va_start(args, n);
   for(i=0; i<n; i++) {
      s = va_arg(args, char *);
      need = strlen(buf) + strlen(s);
      while (need >= *buflenp) {
         if (*buflenp > need / 2)
            *buflenp *= 2;
         else
            *buflenp = need + 1;
         if ((t = realloc(buf, *buflenp)) == NULL) {
            free(buf);
            return NULL;
            }
         buf = t;
         }
      strcat(buf, s);
      }
   va_end(args);
   return buf;
}

/*
 * link_has - true if flag is already a whole word on the link line.
 * ICONC_LIB is configure's LIBS. The feature blocks below used to add
 * -lz, -lssl, -lcrypto, and -lssh again, and macOS ld warns about that.
 */
static int link_has(char *line, char *flag)
   {
   char *p;
   int n;

   n = strlen(flag);
   for (p = line; (p = strstr(p, flag)) != NULL; p += n) {
      if ((p == line || p[-1] == ' ' || p[-1] == '\t') &&
          (p[n] == '\0' || p[n] == ' ' || p[n] == '\t'))
         return 1;
      }
   return 0;
   }

#if defined(Graphics) && defined(ICONC_XPM_FLAGS)
/*
 * add_flags - append the words of flags to *cbuf, except -L options,
 *  which go to *lbuf.  The C files may be compiled apart from the link,
 *  and a compile that is given a link option fails under Clang -Werror.
 */
static void add_flags(char **cbuf, int *clen, char **lbuf, int *llen,
                      char *flags)
   {
   char word[MaxFileName];
   char *p, *q;
   int n;

   for (p = flags; *p != '\0'; p = q) {
      while (*p == ' ' || *p == '\t')
         p++;
      for (q = p; *q != '\0' && *q != ' ' && *q != '\t'; q++)
         ;
      n = q - p;
      if (n == 0)
         break;
      if (n >= MaxFileName)
         n = MaxFileName - 1;
      strncpy(word, p, n);
      word[n] = '\0';
      if (strncmp(word, "-L", 2) == 0)
         *lbuf = growcat(*lbuf, llen, 2, " ", word);
      else
         *cbuf = growcat(*cbuf, clen, 2, " ", word);
      }
   }
#endif                                  /* Graphics && ICONC_XPM_FLAGS */

#if UNIX
#include <sys/wait.h>

/*
 * ccomp_parts - compile each C file to an object file in objdir, as many
 *  at a time as there are processors, or as ICONC_JOBS says. flags is
 *  the compiler command and its options. Returns 0 if all of them
 *  compile.
 */
static int ccomp_parts(char *flags, char **srcnames, int nsrc, char *objdir)
   {
   char objname[MaxFileName];
   char *cmd, *s;
   int cmdlen;
   long njobs;
   int next = 0, running = 0, failed = 0;
   int status;
   pid_t pid;

   if ((s = getenv("ICONC_JOBS")) != NULL && *s != '\0')
      njobs = atol(s);
   else
      njobs = sysconf(_SC_NPROCESSORS_ONLN);
   if (njobs < 1)
      njobs = 1;

   cmdlen = 256;
   cmd = alloc(cmdlen);
   while (next < nsrc || running > 0) {
      if (!failed && next < nsrc && running < njobs) {
         cmd[0] = '\0';
         cmd = growcat(cmd, &cmdlen, 5, flags, " -c ", srcnames[next], " -o ",
            makename(objname, objdir, srcnames[next], ObjSuffix));
         if (verbose > 2)
            fprintf(stdout, "%s\n", cmd);
         fflush(stdout);
         fflush(stderr);
         pid = fork();
         if (pid == 0) {
            execl("/bin/sh", "sh", "-c", cmd, (char *)NULL);
            _exit(127);
            }
         if (pid < 0) {
            failed = 1;
            continue;
            }
         running++;
         next++;
         continue;
         }
      if (running == 0)
         break;
      if (waitpid(-1, &status, 0) < 0) {
         if (errno == EINTR)
            continue;
         failed = 1;
         break;
         }
      running--;
      if (!WIFEXITED(status) || WEXITSTATUS(status) != 0)
         failed = 1;
      }
   free(cmd);
   return failed;
   }
#endif                                  /* UNIX */

/*
 * ccomp - perform C compilation and linking. When there is more than
 *  one C file, each is compiled on its own to an object file in objdir,
 *  and the object files are linked.
 */
int ccomp(char **srcnames, int nsrc, char *exename, char *objdir)
   {
   char *srcname = srcnames[0];
   struct lib *l;
   int  rv, buflen, lbuflen;
   char *buf, *lbuf;
   char *s;
   /* dlrgint disabled for now */
#if 0
   char sbuf[MaxFileName];              /* file name construction buffer */
   char objname[MaxFileName];
   char *dlrgint;
#endif
   extern int opt_hc_opts;

   if (!opt_hc_opts)
      /*
       * The user has requested that all optimization
       * options be removed when invoking the host compiler
       */
      c_opts = rmv_ccomp_opts(c_opts);


#if 0
   /*
    * dlrgint disabled for now; linking in rt.a/rlrgint seems to conflict.
    */
   if (!largeints) {
      dlrgint = makename(sbuf, refpath, "dlrgint", ObjSuffix);
      }
#endif

   buflen = 256;
   buf = alloc(buflen);
   buf[0] = '\0';
   lbuflen = 256;
   lbuf = alloc(lbuflen);           /* library search paths, for the link */
   lbuf[0] = '\0';

/*
 * The following code is operating-system dependent [@tccomp.03].
 *  Construct the command line to do the compilation.
 *  This used to be very precise and efficient, but for every optional
 *  library the text and the ifdef had to happen twice, once for the
 *  length pre-count and then again for the string concatenation. Over
 *  time as the number of libraries grew, it became a maintenance problem.
 */

#if PORT || MVS || VM
   /* something may be needed */
Deliberate Syntax Error
#endif                                          /* PORT || ... */

#if MSDOS && !NTGCC
   /*
    * Visual Studio / VC++ / cl.exe
    */
   buf = growcat(buf, &buflen, 8, c_comp, " /c ", c_opts, " /I", refpath,
                 "\\rt\\include ", srcname, " ");

   /* First, the compile. */
   /*
    * Emit command-line if verbosity is set above 2
    */
   if (verbose > 2)
      fprintf(stdout, "%s\n", buf);

   if ((rv = system(buf)) != 0)
      return EXIT_FAILURE;

   /* then, the link */
   strcpy(objname, srcname);
   strcpy(objname+strlen(objname)-1, "obj"); /* replace .c with .obj */

   sprintf(buf, "link -subsystem:console %s /LIBPATH:%s %s -out:%s.exe",
           objname, refpath, LinkLibs, exename);
#endif                                  /* MS-DOS && !NTGCC */

#if UNIX || NTGCC

   /*
    * Configure's compiler and flags come first, so that the -p options
    *  in c_opts can override the flags.  -nO removes -O options from
    *  both, including ones carried in the compiler command itself.
    */
   buf = growcat(buf, &buflen, 5, host_compiler(), ICONC_CPPFLAGS,
                 opt_hc_opts ? ICONC_CFLAGS : rmv_O_flags(ICONC_CFLAGS),
                 ICONCCFLAGS, " ");
   buf = growcat(buf, &buflen, 1, c_opts);

#ifdef MacOS
   buf = growcat(buf, &buflen, 1," -Wno-parentheses-equality");
#endif

#if NTGCC
   buf = growcat(buf, &buflen, 3, " -I", refpath, "\\rt\\include");
   lbuf = growcat(lbuf, &lbuflen, 3, " -L", refpath, "\\rt\\lib");
#else                                   /* NTGCC */
   buf = growcat(buf, &buflen, 3, " -I", refpath, "/rt/include");
   lbuf = growcat(lbuf, &lbuflen, 3, " -L", refpath, "/rt/lib");
#endif                                  /* NTGCC */

#ifdef Graphics
#if defined(MacOS) && !defined(SDLGraphics)
   /*
    * X11 headers and libraries. An SDL build already has the include
    * and link flags configure found, and /usr/X11 is not on this Mac.
    */
   buf = growcat(buf, &buflen, 1,
         " -I/usr/X11/include  -I/usr/X11 -I/usr/X11/include/freetype2");
   lbuf = growcat(lbuf, &lbuflen, 1, " -L/usr/X11/lib");
#elif !defined(MacOS)
#ifdef ICONC_FREETYPE_CPPFLAGS
   buf = growcat(buf, &buflen, 2, " ", ICONC_FREETYPE_CPPFLAGS);
#endif                                  /* ICONC_FREETYPE_CPPFLAGS */
#endif                                  /* MacOS && !SDLGraphics */
#ifdef ICONC_XPM_FLAGS
   add_flags(&buf, &buflen, &lbuf, &lbuflen, ICONC_XPM_FLAGS);
#endif                                  /* ICONC_XPM_FLAGS */
#endif                                  /* Graphics */

#if UNIX
   if (nsrc > 1) {
      char objname[MaxFileName];
      int i;

      if (ccomp_parts(buf, srcnames, nsrc, objdir) != 0)
         return EXIT_FAILURE;
      buf = growcat(buf, &buflen, 4, " ", ExeFlag, " ", exename);
      for (i = 0; i < nsrc; i++)
         buf = growcat(buf, &buflen, 2, " ",
            makename(objname, objdir, srcnames[i], ObjSuffix));
      }
   else
#endif                                  /* UNIX */
   buf = growcat(buf, &buflen, 6, " ", ExeFlag, " ", exename, " ", srcname);
   buf = growcat(buf, &buflen, 1, lbuf);
   free(lbuf);

#if 0
   if (!largeints) {
      buf = growcat(buf, &buflen, 2, " ", dlrgint);
      }
#endif
   buf = growcat(buf, &buflen, 1, ICONC_LDFLAGS);  /* with the -l tail */
   for (l = liblst; l != NULL; l = l->next) {
      buf = growcat(buf, &buflen, 2, " ", l->libname);
      }

#ifdef Messaging
   buf = growcat(buf, &buflen, 1, " -ltp");
#endif                                  /* Messaging */

#ifdef Dbm
   buf = growcat(buf, &buflen, 1, " -lgdbm");
#endif                                  /* Dbm */

#ifdef Graphics
#ifdef HAVE_LIBXPM
   buf = growcat(buf, &buflen, 1, " -lXpm");
#endif                                  /* HAVE_LIBXPM */
#ifdef Graphics3D
#if defined(MacOS) && defined(SDLGraphics)
   /*
    * macOS SDL 3D uses the OpenGL framework. -lGL and -lGLU are the
    * XQuartz libraries, which this build does not have.
    */
   buf = growcat(buf, &buflen, 1, " -framework OpenGL");
#else                                   /* MacOS && SDLGraphics */
   buf = growcat(buf, &buflen, 1, " -lGL -lGLU");
#endif                                  /* MacOS && SDLGraphics */
#endif                                  /* Graphics3D */
#endif                                  /* Graphics */

   buf = growcat(buf, &buflen, 1, " -luconsole  -lucommon");
   buf = growcat(buf, &buflen, 2, " ", ICONC_LIB);

#if HAVE_LIBZ
   if (!link_has(buf, "-lz"))
      buf = growcat(buf, &buflen, 1, " -lz");
#endif                                  /* HAVE_LIBZ */

#if HAVE_LIBJPEG
   if (!link_has(buf, "-ljpeg"))
      buf = growcat(buf, &buflen, 1, " -ljpeg");
#endif                                  /* HAVE_LIBJPEG */

#if HAVE_LIBPTHREAD
   if (!link_has(buf, "-lpthread"))
      buf = growcat(buf, &buflen, 1, " -lpthread");
#endif                                  /* HAVE_LIBPTHREAD */

   buf = growcat(buf, &buflen, 2, " ", LinkLibs);

#if defined(MacOS) || defined(HAVE_LIBFTGL)
   /*
    * FTGL is C++. Apple's linker treats -lstdc++ as -lc++, which
    * configure already recorded, and warns if that library is named twice.
    */
   if (!link_has(buf, "-lstdc++") && !link_has(buf, "-lc++"))
      buf = growcat(buf, &buflen, 1, " -lstdc++");
#endif                                  /* MacOS || HAVE_LIBFTGL */

#if HAVE_LIBSSL
   if (!link_has(buf, "-lssl"))
      buf = growcat(buf, &buflen, 1, " -lssl");
   if (!link_has(buf, "-lcrypto"))
      buf = growcat(buf, &buflen, 1, " -lcrypto");
#endif                                  /* HAVE_LIBSSL */

#if HAVE_LIBSSH
   if (!link_has(buf, "-lssh"))
      buf = growcat(buf, &buflen, 1, " -lssh");
#endif                                  /* HAVE_LIBSSH */

#if NTGCC
   buf = growcat(buf, &buflen, 1, " -lwinmm -lwsock32 -lodbc32 -lws2_32");
#endif                                  /* NTGCC */

#if UNIX
#ifdef __HAIKU__
   /*
    * dlopen is in libroot, so there is no libdl. Sockets are in
    * libnetwork. libposix_error_mapper has to follow -lucommon, which
    * is what calls them, and it has to precede -lnetwork so the
    * mapper's socket symbols are the ones that get used.
    */
   buf = growcat(buf, &buflen, 1,
         " -lposix_error_mapper -lnetwork -export-dynamic ");
#else                                   /* __HAIKU__ */
#ifdef MacOS
   /* needs to be more precise, add a HAVE_LIBDL or some such */
   buf = growcat(buf, &buflen, 1, " -ldl -Wl,-export_dynamic ");
#else                                   /* MacOS */
   /* needs to be more precise, add a HAVE_LIBDL or some such */
   buf = growcat(buf, &buflen, 1, " -ldl -rdynamic ");
#endif                                  /* MacOS */
#endif                                  /* __HAIKU__ */
#endif                                  /* UNIX */

#endif                                  /* UNIX || NTGCC */

   /*
    * Emit command-line if verbosity is set above 2
    */
   if (verbose > 2)
      fprintf(stdout, "%s\n", buf);

#ifndef HAVE_SYS_WAIT_H
   // FIXME: this is a quick hack to solve iconc build on Windows
#ifndef WEXITSTATUS
#define WEXITSTATUS(wstat)    (((wstat) >> 8) & 0xff)
#endif                  /* !WEXITSTATUS */
#endif                  /* !HAVE_SYS_WAIT_H */

   /*
    * FIXME: Man page says this about WEXITSTATUS
    * This macro should be employed only if WIFEXITED returned true.
    */
   /* Execute the (compile+)link */
   if ((rv = system(buf)) == -1)
      return EXIT_FAILURE;      /* fork() failed, or whatever */
   if (WEXITSTATUS(rv) != 0)
      return EXIT_FAILURE;      /* command failed */

#if UNIX || NTGCC
   /*
    * Strip debug symbols from target unless they were requested.  On
    * macOS a full strip also drops the global names a loadfunc() library
    * looks up in this program, such as nulldesc, and dlopen of
    * libcfunc.so fails; -x drops only the local ones.  An ELF program
    * keeps those names in its dynamic symbol table.
    */
   if (!strstr(buf, " -g ") && !dbgsyms) {
#ifdef MacOS
      strcpy(buf, "strip -x ");
#else                                   /* MacOS */
      strcpy(buf, "strip ");
#endif                                  /* MacOS */
      s = buf + strlen(buf);
      strcpy(s, exename);
#if NTGCC
      strcat(s, ".exe");
#endif
      if ((rv = system(buf)) == -1) return EXIT_FAILURE;
      if (WEXITSTATUS(rv) != 0) return EXIT_FAILURE;
      }
#endif                                          /* UNIX */

#if VMS

   buf = growcat(buf, &buflen, 5, c_comp, " ", c_opts, " ", srcname);

   /* compile */
   if (system(buf) == 0)
      return EXIT_FAILURE;

   /* link */
   buf[0] = '\0';
   buf = growcat(buf, &buflen, 4, ExeFlag, exename, " ", srcname);
   /* trim extension */
   buf[strlen(buf)-1] = '\0';
   buf = growcat(buf, &buflen, 1, "obj");

   for (l = liblst; l != NULL; l = l->next) {
      buf = growcat(buf, &buflen, 2, ",", l->libname);
      }

   if (system(buf) == 0)
      return EXIT_FAILURE;
#endif                                          /* VMS */

/*
 * End of operating-system specific code.
 */

   return EXIT_SUCCESS;
   }
