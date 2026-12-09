/*
 * File: fload.r
 *  Contents: loadfunc.
 *
 *  This file contains loadfunc(), the dynamic loading function for
 *  Unix systems having the <dlfcn.h> interface.
 *
 *  from Icon:
 *     p := loadfunc(filename, funcname)
 *     p(arg1, arg2, ...)
 *
 *  in C:
 *     int func(int argc, dptr argv)
 *        return -1 for failure, 0 for success, >0 for error
 *        argc is number of true args not including argv[0]
 *        argv[0] is for return value; others are true args
 */

#ifdef LoadFunc

#ifndef RTLD_LAZY       /* normally from <dlfcn.h> */
#define RTLD_LAZY 1
#endif                                  /* RTLD_LAZY */

/*
 * Why the thread is counted out of the run-time system while C runs:
 *  RtoutLeave after icall.h's LeaveRuntime(), RtoutCall for a call through
 *  a prototype.  LeaveRuntime() and EnterRuntime() do nothing in a call
 *  through a prototype, a second LeaveRuntime() does nothing, and a
 *  function that returns without EnterRuntime() is counted back in.
 */
#define RtoutLeave 1
#define RtoutCall 2

#ifdef Concurrent
static int rtout_get(void)
   {
   CURTSTATE();
   return curtstate->Rtout;
   }

static void rtout_set(int why)
   {
   CURTSTATE();
   curtstate->Rtout = why;
   }
#else                                   /* Concurrent */
static int rtout;
#define rtout_get() rtout
#define rtout_set(why) (rtout = (why))
#endif                                  /* Concurrent */

/*
 * rtout_back() -- count a loadfunc-convention function back in if it
 *  returned between LeaveRuntime() and EnterRuntime().
 */
static void rtout_back(void)
   {
   if (rtout_get() == RtoutLeave) {
      INC_NARTHREADS_CONTROLLED;
      rtout_set(0);
      }
   }

#if NT
void *dlopen(char *name, int flag)
{ /* LoadLibrary */
   return (void *)LoadLibrary(name);
}
void *dlsym(void *handle, char *sym)
{
   return (void *)GetProcAddress((HMODULE)handle, sym);
}
int dlclose(void *handle)
{ /* FreeLibrary */
   return FreeLibrary((HMODULE)handle);
}
char *dlerror(void)
{
   return "undiagnosed dynamic load error";
}
#endif                                  /* NT */

#ifdef FreeBSD
   /*
    * If DL_GETERRNO exists, this is an FreeBSD 1.1.5 or 2.0
    * which lacks dlerror(); supply a substitute.
    */
   #passthru #ifdef DL_GETERRNO
      char *dlerror(void)
      {
         int no;

         if (0 == dlctl(NULL, DL_GETERRNO, &no))
            return(strerror(no));
         else
            return(NULL);
      }
   #passthru #endif
#endif                                  /* __FreeBSD__ */

#if COMPILER
int glue(int, dptr, dptr, continuation);
#else
int glue(int, dptr);
#endif                                  /* COMPILER */

/*
 * Bare library names: "m" stands for libm.so, the newest libm.so.N,
 *  libm.dylib, m.dll, libm-N.dll and the like.
 */
#if NT
#define LibSep ";"
#define LibDirSep "\\"
#define libncmp _strnicmp
#else                                   /* NT */
#define LibSep ":"
#define LibDirSep "/"
#define libncmp strncmp
#endif                                  /* NT */

/*
 * libvercmp(a, b) -- compare two version numbers part by part:
 *  "6" < "6.1" < "7" < "10".
 */
static int libvercmp(char *a, char *b)
   {
   while (*a || *b) {
      long x = strtol(a, &a, 10), y = strtol(b, &b, 10);
      if (x != y)
         return x < y ? -1 : 1;
      if (*a == '.') a++;
      if (*b == '.') b++;
      }
   return 0;
   }

/*
 * libconsider(fname, pre, post, below, best, bestv) -- if file name fname
 *  is pre, a version number and post, and the version is older than below
 *  (if below is not empty) and newer than bestv, make fname the best so
 *  far.
 */
static void libconsider(char *fname, char *pre, char *post, char *below,
                        char *best, char *bestv)
   {
   int k = strlen(pre), m = strlen(post), n = strlen(fname), i;
   char v[64];

   if (n <= k + m || n - k - m >= (int)sizeof(v) || n >= MaxPath ||
       libncmp(fname, pre, k) != 0 || libncmp(fname + n - m, post, m) != 0 ||
       !isdigit((unsigned char)fname[k]))
      return;
   /*
    * Only digits and dots between pre and post.  post may start with a
    * dot, as in ".dylib", so stop before it.
    */
   for (i = k; i < n - m; i++)
      if (!isdigit((unsigned char)fname[i]) && fname[i] != '.')
         return;
   memcpy(v, fname + k, n - k - m);
   v[n - k - m] = '\0';
   if (below[0] != '\0' && libvercmp(v, below) >= 0)
      return;
   if (best[0] == '\0' || libvercmp(v, bestv) > 0) {
      strcpy(best, fname);
      strcpy(bestv, v);
      }
   }

/*
 * libscan(dir, pre, post) -- open the newest library in dir whose name
 *  is pre, a version number and post, such as libm.so.6 for "libm.so."
 *  and "", or libffi-8.dll for "libffi-" and ".dll".  If the newest does
 *  not open, such as a linker script or a library for another machine,
 *  try the next older.
 */
static void *libscan(char *dir, char *pre, char *post)
   {
   char path[MaxPath], best[MaxPath], bestv[64], below[64];
   void *handle;
   int tries;

   if (*dir == '\0' || strlen(dir) + strlen(pre) + strlen(post) + 32 >= MaxPath)
      return NULL;
   below[0] = '\0';
   for (tries = 0; tries < 8; tries++) {
      best[0] = '\0';
#if NT
      {
      WIN32_FIND_DATAA fd;
      HANDLE h;
      snprintf(path, MaxPath, "%s\\%s*%s", dir, pre, post);
      if ((h = FindFirstFileA(path, &fd)) == INVALID_HANDLE_VALUE)
         return NULL;
      do
         libconsider(fd.cFileName, pre, post, below, best, bestv);
      while (FindNextFileA(h, &fd));
      FindClose(h);
      }
#else                                   /* NT */
      {
      DIR *d;
      struct dirent *de;
      if (!(d = opendir(dir)))
         return NULL;
      while ((de = readdir(d)) != NULL)
         libconsider(de->d_name, pre, post, below, best, bestv);
      closedir(d);
      }
#endif                                  /* NT */
      if (best[0] == '\0' || strlen(dir) + strlen(best) + 2 >= MaxPath)
         return NULL;
      strcpy(path, dir);
      strcat(path, LibDirSep);
      strcat(path, best);
      if ((handle = dlopen(path, RTLD_LAZY)) != NULL)
         return handle;
      strcpy(below, bestv);
      }
   return NULL;
   }

/*
 * libtry(dir, file, pre, post) -- open dir/file, or else the newest
 *  versioned library in dir that libscan() finds.
 */
static void *libtry(char *dir, char *file, char *pre, char *post)
   {
   char path[MaxPath];
   void *handle;

   if (*dir == '\0' || strlen(dir) + strlen(file) + 2 >= MaxPath)
      return NULL;
   if (file[0]) {
      strcpy(path, dir);
      strcat(path, LibDirSep);
      strcat(path, file);
      if ((handle = dlopen(path, RTLD_LAZY)) != NULL)
         return handle;
      }
   return libscan(dir, pre, post);
   }

/*
 * libtrylist(list, file, pre, post) -- libtry() each directory in a
 *  search path such as $PATH.
 */
static void *libtrylist(char *list, char *file, char *pre, char *post)
   {
   char dir[MaxPath], *p, *q;
   void *handle;

   if (list == NULL)
      return NULL;
   for (p = list; *p; p = *q ? q + 1 : q) {
      q = p + strcspn(p, LibSep);
      if (q - p > 0 && q - p < MaxPath) {
         memcpy(dir, p, q - p);
         dir[q - p] = '\0';
         if ((handle = libtry(dir, file, pre, post)) != NULL)
            return handle;
         }
      }
   return NULL;
   }

/*
 * loadfunc_bare(name) -- open the library that a bare name, with no
 *  directory and no suffix, stands for.  The name may have dots, as in
 *  "glib-2.0".
 *   Linux and BSD: libm.so, else the newest libm.so.N in LD_LIBRARY_PATH,
 *     the C library's directory and the usual directories.
 *     Haiku: the same with LIBRARY_PATH and Haiku's directories;
 *     "c", "m" and "pthread" stand for libroot.so.
 *   macOS: libm.dylib, else the newest libm.N.dylib, in the usual places
 *     and Homebrew's and MacPorts' directories.
 *   Windows: m.dll, libm.dll, else the newest libm-N.dll or mN.dll along
 *     PATH, which is where MSYS2 keeps them; "z" is zlib1.dll, and "c"
 *     and "m" are the C runtime.
 */
static void *loadfunc_bare(char *name)
   {
   char file[MaxPath], pre[MaxPath];
   void *handle;

   if (*name == '\0' || strlen(name) + 32 >= MaxPath || strpbrk(name, "/\\:"))
      return NULL;
#if NT
   snprintf(file, MaxPath, "%s.dll", name);
   if ((handle = dlopen(file, RTLD_LAZY)) != NULL)
      return handle;
   snprintf(file, MaxPath, "lib%s.dll", name);
   if ((handle = dlopen(file, RTLD_LAZY)) != NULL)
      return handle;
   /*
    * Names that follow none of these patterns: zlib is zlib1.dll, and the
    * C and math libraries are the C runtime that Unicon itself uses.  They
    * come before the versioned names, which for "c" would take Visual
    * C++'s c1.dll and c2.dll.
    */
   if (!strcmp(name, "z"))
      return dlopen("zlib1.dll", RTLD_LAZY);
   if (!strcmp(name, "c") || !strcmp(name, "m")) {
#host #ifdef _UCRT
      return dlopen("ucrtbase.dll", RTLD_LAZY);
#host #else
      return dlopen("msvcrt.dll", RTLD_LAZY);
#host #endif
      }
   /*
    * setenv() changes the Windows environment, which the C runtime's
    * getenv() does not see, so read PATH from Windows.
    */
   {
   char *path = getenv_var("PATH");
   snprintf(pre, MaxPath, "lib%s-", name);
   if ((handle = libtrylist(path, "", pre, ".dll")) == NULL)
      handle = libtrylist(path, "", name, ".dll");
   free(path);
   return handle;
   }
#elif defined(MacOS)
   {
   static char *dirs[] = {"/opt/homebrew/lib", "/usr/local/lib",
                          "/opt/local/lib", "/usr/lib"};
   char dir[MaxPath], *p;
   int i;

   snprintf(file, MaxPath, "lib%s.dylib", name);
   if ((handle = dlopen(file, RTLD_LAZY)) != NULL)
      return handle;
   snprintf(pre, MaxPath, "lib%s.", name);
   if ((handle = libtrylist(getenv("DYLD_LIBRARY_PATH"), file, pre,
                            ".dylib")) != NULL)
      return handle;
   if ((p = getenv("HOMEBREW_PREFIX")) != NULL && strlen(p) + 5 < MaxPath) {
      snprintf(dir, MaxPath, "%s/lib", p);
      if ((handle = libtry(dir, file, pre, ".dylib")) != NULL)
         return handle;
      }
   for (i = 0; i < (int)(sizeof(dirs) / sizeof(dirs[0])); i++)
      if ((handle = libtry(dirs[i], file, pre, ".dylib")) != NULL)
         return handle;
   return NULL;
   }
#else                                   /* NT */
   {
   /*
    * lib<name>.so is often missing or a linker script, which dlopen()
    * cannot use, so look for lib<name>.so.N too.
    */
   static char *dirs[] = {"/usr/local/lib", "/usr/lib64", "/lib64",
                          "/usr/lib", "/lib",            /* Haiku: */
                          "/boot/system/non-packaged/lib",
                          "/boot/system/lib"};
   char dir[MaxPath], *p, *libpath;
   void *fn = NULL;
   Dl_info info;
   int i;

#host #ifdef __HAIKU__
   libpath = getenv("LIBRARY_PATH");
   /*
    * Haiku keeps the C and math libraries, and POSIX threads, in libroot.
    */
   if (!strcmp(name, "c") || !strcmp(name, "m") || !strcmp(name, "pthread"))
      name = "root";
#host #else
   libpath = getenv("LD_LIBRARY_PATH");
#host #endif
   snprintf(file, MaxPath, "lib%s.so", name);
   if ((handle = dlopen(file, RTLD_LAZY)) != NULL)
      return handle;
   snprintf(pre, MaxPath, "lib%s.so.", name);
   if ((handle = libtrylist(libpath, "", pre, "")) != NULL)
      return handle;
   /*
    * The C library's directory, such as /usr/lib/x86_64-linux-gnu.  In a
    * program built without -fPIE, fopen's address is in the program
    * itself, so ask for the C library's own fopen.
    */
#host #ifdef RTLD_NEXT
   fn = dlsym(RTLD_NEXT, "fopen");
#host #endif
   if (fn == NULL)
      fn = (void *)fopen;
   if (dladdr(fn, &info) && info.dli_fname &&
       strlen(info.dli_fname) < MaxPath &&
       (p = strrchr(strcpy(dir, info.dli_fname), '/')) != NULL) {
      *p = '\0';
      if ((handle = libscan(dir, pre, "")) != NULL)
         return handle;
      }
   for (i = 0; i < (int)(sizeof(dirs) / sizeof(dirs[0])); i++)
      if ((handle = libscan(dirs[i], pre, "")) != NULL)
         return handle;
   return NULL;
   }
#endif                                  /* NT */
   }

/*
 * loadfunc_lib(filename) -- open a library, or return the handle that
 *  an earlier call opened.  The caller holds MTX_CURFILE_HANDLE.
 *
 *  A file name with no directory is also looked for in the program's
 *  own directory.  A bare name such as "m" stands for the system
 *  library libm.  Then the plugins/lib directories are searched.
 */
void *loadfunc_lib(char *filename)
   {
   static struct libent {
      char *name;
      void *handle;
      struct libent *next;
      } *libs;
   struct libent *le;
   void *handle;

   for (le = libs; le; le = le->next)
      if (strcmp(le->name, filename) == 0)
         return le->handle;

   handle = dlopen(filename, RTLD_LAZY);

   /*
    * Look next to the program: C compiled from $C blocks is put there.
    */
   if (!handle && !strchr(filename, '/')
#if NT
       && !strchr(filename, '\\')
#endif                                  /* NT */
       && StrLen(kywd_prog) > 0 && StrLen(kywd_prog) < MaxPath) {
      char path[MaxPath];
      int n = StrLen(kywd_prog);
      memcpy(path, StrLoc(kywd_prog), n);
      path[n] = '\0';
#if COMPILER
      /* a compiled program started through PATH has no directory */
      if (!strchr(path, '/')
#if NT
          && !strchr(path, '\\')
#endif                                  /* NT */
          ) {
         char found[MaxPath];
         if (findonpath(path, found, MaxPath))
            strcpy(path, found);
         }
#endif                                  /* COMPILER */
#if UNIX
      /* a program started through a symbolic link */
      {
      char *real = realpath(path, NULL);
      if (real) {
         if (strlen(real) < MaxPath)
            strcpy(path, real);
         free(real);
         }
      }
#endif                                  /* UNIX */
      n = strlen(path);
      while (n > 0 && path[n - 1] != '/'
#if NT
             && path[n - 1] != '\\'
#endif                                  /* NT */
             )
         n--;
      if (n == 0) {
         /* a program name with no directory was found here */
         strcpy(path, "./");
         n = 2;
         }
      if (n + strlen(filename) < MaxPath) {
         strcpy(path + n, filename);
         handle = dlopen(path, RTLD_LAZY);
         }
      }

   if (!handle)
      handle = loadfunc_bare(filename);

   /*
    * If not found, look in our plugins/lib directory
    * We are assuming that the plugins directory is either one
    * level up from iconx (which should be on the path) or it
    * is in the installed location.
    * TODO: this code is used at least in one other place
    *       (keyword.r), so it should be pulled into a util
    *       function.
    */
#if UNIX
   if (!handle) {
      char path[MaxPath];
      if (findonpath(UNICONX, path, MaxPath)) {
         int n = strlen(path);
         /* Try the "not installed" location */
         snprintf(path+n-strlen(UNICONX), MaxPath - n, "../plugins/lib/%s", filename );
         handle = dlopen(path, RTLD_LAZY);   /* get the handle */
         if (!handle) {
           /* Try the "installed" location */
           snprintf(path+n-strlen(UNICONX), MaxPath - n, "../lib/unicon/plugins/lib/%s", filename );
           handle = dlopen(path, RTLD_LAZY); /* get the handle */
         }
         }
      }
#endif                                  /* UNIX */
#if NT
   /*
    * Replicate the UNIX logic above but with the added complications
    * of converting / to \ and trying lib.dll if lib.so doesn't work.
    */
   if (!handle) {
     char path[MaxPath];
     if (findonpath(UNICONX, path, MaxPath)) {
       int n = strlen(path);
       /* step backwards over the name of the executable (which ends in.exe) */
       while ((n > 0) && (path[n] != '\\') && (path[n] != '/')) --n;
       ++n;
       { /* Convert solidus to backslash */
         int slash;
         for (slash = 0; slash <= n; ++slash) {
           if (path[slash] == '/') path[slash] = '\\';
         }
       }
       /* Try the "not installed" location */
       snprintf(path+n, MaxPath - n, "..\\plugins\\lib\\%s", filename );
       handle = dlopen(path, RTLD_LAZY);
       if (!handle) { /* Try the "installed" location */
         snprintf(path+n, MaxPath - n,
                  "..\\lib\\unicon\\plugins\\lib\\%s", filename );
         handle = dlopen(path, RTLD_LAZY);
         if (!handle) { /* Repeat the whole process with .dll instead of .so */
           int ext = strlen(filename);
           if ((ext > 3)
               && (filename[--ext] == 'o')
               && (filename[--ext] == 's')
               && (filename[--ext] == '.')) {
             char dllname[ext+5];    /* the stem, "dll" and the NUL */
             /*
              * gcc is clever enough to warn
              *    "specified bound depends on the length of the source argument"
              * but not clever enough to realise the length of the destination
              * is always big enough for it to fit (because it also depends on
              * the length of the source argument).
              */
#pragma GCC diagnostic push
             /*
              * Why am I using _Pragma( ... )?
              * Because #pragma ... doesn't suppress the warning
              */
_Pragma("GCC diagnostic ignored \"-Wstringop-overflow=0\"");
             strncpy(dllname, filename, ext+1);
#pragma GCC diagnostic pop
             dllname[ext+1] = 'd'; dllname[ext+2] = 'l'; dllname[ext+3] = 'l';
             dllname[ext+4] = '\0';
             handle = dlopen(dllname, RTLD_LAZY);
             if (!handle) { /* Try the "not installed" location */
               snprintf(path+n, MaxPath - n, "..\\plugins\\lib\\%s", dllname);
               handle = dlopen(path, RTLD_LAZY);
               if (!handle) { /* Try the "installed" location */
                 snprintf(path+n, MaxPath - n,
                          "..\\lib\\unicon\\plugins\\lib\\%s", dllname);
                 handle = dlopen(path, RTLD_LAZY);
               }
             }
           }
         }
       }
     }
   }
#endif                                  /* NT */


   if (handle) {
      le = malloc(sizeof(struct libent));
      if (le) {
         le->name = salloc(filename);
         le->handle = handle;
         le->next = libs;
         libs = le;
         }
      }
   return handle;
   }

/*
 * loadfunc_find(filename, funcname, callinit) -- find a function in a
 *  library, or return NULL after a message on stderr.  If callinit is
 *  set and the library has a function named "init", call it with the
 *  entry points that icall.h uses.
 */
void *loadfunc_find(char *filename, char *funcname, int callinit)
   {
   int (*func)();
   void *handle;
   char *funcname2;

   MUTEX_LOCKID(MTX_CURFILE_HANDLE);
   handle = loadfunc_lib(filename);

   if (callinit) {
      /*
       * if handle has an "init" function, call it.
       * if not, we cannot run on Windows, but *NIX is OK.
       */
      /*
       * Only look in the library that was asked for.  With no handle,
       * dlsym() searches every object in the process instead, and would
       * call whatever happens to be named "init".
       */
      func = handle ? (int (*)())dlsym(handle, "init") : NULL;
      if (func) {
        /*
         * Windows .dll's have to be informed of the addresses for functions
         * that are called from icall.h macros. FIXME: modify progstate to
         * provide a discrete struct of functions pointers so that Windows
         * .dll's can just be passed a pointer to those functions.
         */
         struct rtentrypts {
            int (*Cnvint)(dptr,dptr);
            int (*Cnvreal)(dptr,dptr);
            int (*Cnvstr)(dptr,dptr);
            int (*Cnvtstr)(char *,dptr,dptr);
            int (*Cnvcset)(dptr,dptr);
            void (*Deref)(dptr,dptr);

            char * (*Alcstr)(char *, word);
            struct b_real * (*Alcreal) (double);
            double (*Getdbl) (dptr);
            int (*Cnvcstr)(dptr,dptr);
            void (*Leaveruntime)(void);
            void (*Enterruntime)(void);
            } rtentryvector;
   #undef cnv_int_0
         rtentryvector.Cnvint = cnv_int;
         rtentryvector.Cnvreal = cnv_real;
         rtentryvector.Cnvstr = cnv_str;
         rtentryvector.Cnvcstr = cnv_c_str;
         rtentryvector.Cnvtstr = cnv_tstr;
         rtentryvector.Cnvcset = cnv_cset;
         rtentryvector.Deref = deref;
         rtentryvector.Alcstr = alcstr;
#ifdef DescriptorDouble
         rtentryvector.Alcreal = NULL;  /* reals live in descriptors */
#else
         rtentryvector.Alcreal = alcreal;
#endif
         rtentryvector.Getdbl = getdbl;
         rtentryvector.Leaveruntime = icall_leave_runtime;
         rtentryvector.Enterruntime = icall_enter_runtime;

         ((void (*)(struct rtentrypts *))*func)(&rtentryvector);
         }

      }

   /*
    * Load the function.  Diagnose both library and function errors here.
    */
   if (handle) {
      func = (int (*)())dlsym(handle, funcname);
      if (!func) {
         /*
          * If no function, try again by prepending an underscore.
          * (for OpenBSD and similar systems.)
          */
         funcname2 = malloc(strlen(funcname) + 2);
         if (funcname2) {
            *funcname2 = '_';
            strcpy(funcname2 + 1, funcname);
            func = (int (*)())dlsym(handle, funcname2);
            free(funcname2);
            }
         }
      }

   if (!handle || !func) {
#if COMPILER && NT
      fprintf(stderr, "\nloadfunc(\"%s\",\"%s\"): dl error\n",
         filename, funcname);
#else                                           /* COMPILER && NT */
      if (!handle) {
        fprintf(stderr, "\nloadfunc(\"%s\",\"%s\"): cannot open file\n",
                filename, funcname);
      } else {
        fprintf(stderr, "\nloadfunc(\"%s\",\"%s\"): %s\n",
                filename, funcname, dlerror());
      }
#endif                                          /* COMPILER && NT*/
      func = NULL;
      }
   MUTEX_UNLOCKID(MTX_CURFILE_HANDLE);
   return (void *)func;
   }

"loadfunc(filename,funcname,proto) - load C function dynamically; with a C prototype, call it through libffi."

function{0,1} loadfunc(filename,funcname,proto)
   declare {
      tended char *cfile;
      tended char *cfunc;
      tended char *cproto;
      }

   if !cnv:C_string(filename, cfile) then
      runerr(103, filename)
   if !cnv:C_string(funcname, cfunc) then
      runerr(103, funcname)

   if is:null(proto) then {
      abstract {
         return proc
         }
      body
         {
         int (*func)();

         func = (int (*)())loadfunc_find(cfile, cfunc, 1);
         if (!func)
            runerr(216);
         /*
          * Build and return a proc descriptor.
          */
         if (!makefunc(&result, cfunc, func))
            runerr(305);
         return result;
         }
      }
   else {
      if !cnv:C_string(proto, cproto) then
         runerr(103, proto)
      abstract {
         return proc
         }
      body
         {
#ifdef HAVE_LIBFFI
         struct uffi_sig *sig;
         struct descrip pd;
         char err[128];

         /*
          * Parse the prototype first, so that a bad one is reported
          * whether or not the library is there.
          */
         sig = uffi_parse(cproto, err, sizeof(err));
         if (!sig) {
            char *msg;
            int n;
            if (!strcmp(err, "out of memory"))
               runerr(307);
            /*
             * The offending value says what is wrong: "reason (in proto)".
             */
            n = strlen(err) + 5 + strlen(cproto) + 1;
            if ((msg = malloc(n + 1)) == NULL)
               runerr(307);
            snprintf(msg, n + 1, "%s (in %s)", err, cproto);
            StrLoc(pd) = alcstr(msg, n);
            free(msg);
            if (StrLoc(pd) == NULL)
               runerr(307);
            StrLen(pd) = n;
            runerr(-205, pd);   /* the reason is &errortext too */
            }
         sig->fn = loadfunc_find(cfile, cfunc, 0);
         if (!sig->fn) {
            uffi_free(sig);
            runerr(216);
            }
         if (!sig->name || strcmp(sig->name, cfunc) != 0) {
            free(sig->name);
            sig->name = salloc(cfunc);
            }
         if (uffi_prep(sig) != 0) {
            uffi_free(sig);
            StrLoc(pd) = cproto;
            StrLen(pd) = strlen(cproto);
            runerr(205, pd);
            }
         if (!makefunc(&result, cfunc, NULL)) {
            uffi_free(sig);
            runerr(305);
            }
         /*
          * lnames[0] holds the binding in place of the C function;
          * its dword says which.
          */
         BlkD(result, Proc)->lnames[0].dword = 1;
         BlkD(result, Proc)->lnames[0].vword.sptr = (char *)sig;
         return result;
#else                                   /* HAVE_LIBFFI */
         runerr(121);
#endif                                  /* HAVE_LIBFFI */
         }
      }
end

/*
 * makefunc(d, name, func) -- make function descriptor in d.
 *
 *  Returns 0 if memory could not be allocated.
 */
int makefunc(dptr d, char *name, int (*func)())
   {
   struct b_proc *blk;

   blk = (struct b_proc *)malloc(sizeof(struct b_proc));
   if (!blk)
      return 0;
   blk->title = T_Proc;
   blk->blksize = sizeof(struct b_proc);

#if COMPILER
   blk->ccode.p4iddc = glue;      /* set code addr to glue routine */
#else                                   /* COMPILER */
   blk->entryp.ccode.p2id = glue; /* set code addr to glue routine */
#endif                                  /* COMPILER */

   blk->nparam = -1;            /* varargs flag */
   blk->ndynam = -1;            /* treat as built-in function */
   blk->nstatic = 0;
   blk->fstatic = 0;
   blk->pname.dword = strlen(name);
   blk->pname.vword.sptr = salloc(name);
   blk->lnames[0].dword = 0;
   blk->lnames[0].vword.sptr = (char *)func;
                                /* save func addr in lnames[0] vword */
   d->dword = D_Proc;           /* build proc descriptor */
   d->vword.bptr = (union block *)blk;
   return 1;
   }

#ifdef HAVE_LIBFFI
/*
 * Calls through a C prototype.  ffi_dispatch() follows the convention
 *  of loaded C functions: argv[1..argc] are the arguments, the result
 *  goes in argv[0], and it returns 0, -1 to fail, or an error number
 *  with the offending value in argv[0].
 *
 *  Nothing may allocate in the heap between taking the address of an
 *  array's data and the end of the C call, so the arguments are
 *  converted first, then the addresses taken, and every result value
 *  is made after the call.
 */

/*
 * ffi_int -- convert *dp to an integer of type t in *v.  Returns 0 or
 *  error 101 (not an integer, or out of range for t).
 */
int ffi_int(struct uffi_type *t, dptr dp, union uffi_value *v)
   {
   tended struct descrip i, s;
   int bits = t->size * 8;
   int neg;

   if (!cnv_int(dp, &i))
      return 101;
   if (i.dword == D_Integer) {
      neg = IntVal(i) < 0;
      v->i = IntVal(i);
      }
#ifdef LargeInts
   else {
      /*
       * A large integer: go through its decimal string.
       */
      char buf[32], *end;
      if (!cnv_str(&i, &s) || StrLen(s) >= (word)sizeof(buf))
         return 101;
      memcpy(buf, StrLoc(s), StrLen(s));
      buf[StrLen(s)] = '\0';
      neg = buf[0] == '-';
      errno = 0;
      if (neg)
         v->i = strtoll(buf, &end, 10);
      else
         v->u = strtoull(buf, &end, 10);
      if (errno || *end)
         return 101;
      if (!neg && !t->isunsigned && v->u > (unsigned long long)LLONG_MAX)
         return 101;
      }
#else                                   /* LargeInts */
   else
      return 101;
#endif                                  /* LargeInts */

   if (t->isunsigned) {
      if (neg || (bits < 64 && v->u >> bits))
         return 101;
      }
   else if (bits < 64 && (v->i < -((long long)1 << (bits - 1)) ||
                          v->i >= ((long long)1 << (bits - 1))))
      return 101;
   return 0;
   }

/*
 * ffi_mkint -- make an integer descriptor from a C integer of type t.
 *  Returns 0, or an error number if a large integer is needed and
 *  cannot be made.
 */
int ffi_mkint(struct uffi_type *t, union uffi_value *v, dptr dp)
   {
   if (t->isunsigned ? v->u <= (unsigned long long)MaxLong :
       (v->i <= (long long)MaxLong && v->i >= -(long long)MaxLong - 1)) {
      MakeInt((word)v->i, dp);
      return 0;
      }
#ifdef LargeInts
   {
   char buf[32];
   struct descrip s;
   if (t->isunsigned)
      snprintf(buf, sizeof(buf), "%llu", v->u);
   else
      snprintf(buf, sizeof(buf), "%lld", v->i);
   StrLoc(s) = buf;
   StrLen(s) = strlen(buf);
   if (!cnv_int(&s, dp))
      return 307;
   return 0;
   }
#else                                   /* LargeInts */
   return 203;
#endif                                  /* LargeInts */
   }

/*
 * ffi_mkreal -- make a real descriptor.  Returns 0 or 307.
 */
int ffi_mkreal(double r, dptr dp)
   {
#ifdef DescriptorDouble
   dp->dword = D_Real;
   dp->vword.realval = r;
#else                                   /* DescriptorDouble */
   struct b_real *bp;
   bp = alcreal(r);
   if (!bp)
      return 307;
   dp->dword = D_Real;
   BlkLoc(*dp) = (union block *)bp;
#endif                                  /* DescriptorDouble */
   return 0;
   }

/*
 * ffi_inplace -- is *dp an array that C can use in place for type t?
 *  A realarray serves double[], and an intarray serves an integer
 *  array whose elements are as wide as a word.
 */
int ffi_inplace(struct uffi_type *t, dptr dp)
   {
#ifdef Arrays
   union block *hp;
   if (dp->dword != D_List)
      return 0;
   hp = BlkD(*dp, List)->listhead;
   if (BlkD(*dp, List)->listtail != NULL || hp == NULL)
      return 0;
   if (BlkType(hp) == T_Realarray)
      return t->isreal && t->size == sizeof(double);
   if (BlkType(hp) == T_Intarray)
      return !t->isreal && t->size == sizeof(word);
#endif                                  /* Arrays */
   return 0;
   }

/*
 * ffi_elem -- store element i of an array of type t at buf from *dp.
 *  Returns 0, or 101 or 102 for an element of the wrong type.
 */
int ffi_elem(struct uffi_type *t, char *buf, word i, dptr dp)
   {
   union uffi_value v;
   double r;
   int status;

   if (t->isreal) {
      if (!cnv_c_dbl(dp, &r))
         return 102;
      if (t->size == sizeof(float))
         ((float *)buf)[i] = (float)r;
      else
         ((double *)buf)[i] = r;
      return 0;
      }
   if ((status = ffi_int(t, dp, &v)) != 0)
      return status;
   switch (t->size) {
      case 1: ((unsigned char *)buf)[i] = (unsigned char)v.u; break;
      case 2: ((unsigned short *)buf)[i] = (unsigned short)v.u; break;
      case 4: ((unsigned int *)buf)[i] = (unsigned int)v.u; break;
      default: ((unsigned long long *)buf)[i] = v.u; break;
      }
   return 0;
   }

/*
 * ffi_getelem -- element i of an array of type t at buf.
 */
void ffi_getelem(struct uffi_type *t, char *buf, word i, union uffi_value *v)
   {
   if (t->isreal) {
      v->r = t->size == sizeof(float) ? ((float *)buf)[i] : ((double *)buf)[i];
      return;
      }
   switch (t->size) {
      case 1:
         if (t->isunsigned) v->u = ((unsigned char *)buf)[i];
         else v->i = ((signed char *)buf)[i];
         break;
      case 2:
         if (t->isunsigned) v->u = ((unsigned short *)buf)[i];
         else v->i = ((short *)buf)[i];
         break;
      case 4:
         if (t->isunsigned) v->u = ((unsigned int *)buf)[i];
         else v->i = ((int *)buf)[i];
         break;
      default:
         if (t->isunsigned) v->u = ((unsigned long long *)buf)[i];
         else v->i = ((long long *)buf)[i];
      }
   }

/*
 * ffi_copyin -- copy list or array *dp into a new C array of type t.
 *  Returns 0 or an error number; *bufp is set (to be freed) either way.
 */
int ffi_copyin(struct uffi_type *t, dptr dp, char **bufp)
   {
   tended union block *ep;
   tended struct descrip x;
   word n, i, j, k;
   int status;

   n = BlkD(*dp, List)->size;
   *bufp = malloc((n > 0 ? n : 1) * t->size);
   if (!*bufp)
      return 307;
   ep = BlkD(*dp, List)->listhead;
   if (ep == NULL)
      return 0;
#ifdef Arrays
   if (BlkType(ep) == T_Realarray) {
      for (i = 0; i < n; i++) {
         x.dword = D_Real;
#ifdef DescriptorDouble
         x.vword.realval = Blk(ep, Realarray)->a[i];
#else                                   /* DescriptorDouble */
         {
         union uffi_value v;
         v.r = Blk(ep, Realarray)->a[i];
         if ((status = ffi_mkreal(v.r, &x)) != 0)
            return status;
         }
#endif                                  /* DescriptorDouble */
         if ((status = ffi_elem(t, *bufp, i, &x)) != 0)
            return status;
         }
      return 0;
      }
   if (BlkType(ep) == T_Intarray) {
      for (i = 0; i < n; i++) {
         MakeInt(Blk(ep, Intarray)->a[i], &x);
         if ((status = ffi_elem(t, *bufp, i, &x)) != 0)
            return status;
         }
      return 0;
      }
#endif                                  /* Arrays */
   i = 0;
   for (; BlkType(ep) == T_Lelem; ep = Blk(ep, Lelem)->listnext)
      for (j = 0; j < Blk(ep, Lelem)->nused; j++) {
         k = Blk(ep, Lelem)->first + j;
         if (k >= Blk(ep, Lelem)->nslots)
            k -= Blk(ep, Lelem)->nslots;
         x = Blk(ep, Lelem)->lslots[k];
         if (i < n && (status = ffi_elem(t, *bufp, i, &x)) != 0) {
            *dp = x;
            return status;
            }
         i++;
         }
   return 0;
   }

/*
 * ffi_copyback -- copy the nbuf elements of C array buf, of type t, back
 *  into list or array *dp.  Another thread may have changed *dp during
 *  the call, so only as many elements as both have are copied.
 *  Returns 0 or 307.
 */
int ffi_copyback(struct uffi_type *t, dptr dp, char *buf, word nbuf)
   {
   tended union block *ep;
   tended struct descrip x;
   union uffi_value v;
   word n, i, j, k;
   int status;

   n = BlkD(*dp, List)->size;
   if (n > nbuf)
      n = nbuf;
   ep = BlkD(*dp, List)->listhead;
   if (ep == NULL)
      return 0;
#ifdef Arrays
   if (BlkType(ep) == T_Realarray) {
      for (i = 0; i < n; i++) {
         ffi_getelem(t, buf, i, &v);
         Blk(ep, Realarray)->a[i] = t->isreal ? v.r :
            (t->isunsigned ? (double)v.u : (double)v.i);
         }
      return 0;
      }
   if (BlkType(ep) == T_Intarray) {
      /*
       * A value that is not a whole number, or does not fit in a word,
       * is error 101, as it is for an array with a C element type.
       */
      for (i = 0; i < n; i++) {
         ffi_getelem(t, buf, i, &v);
         if (t->isreal) {
            if (!(v.r >= (double)MinLong && v.r < -(double)MinLong) ||
                (double)(word)v.r != v.r)
               return 101;
            Blk(ep, Intarray)->a[i] = (word)v.r;
            }
         else if (t->isunsigned) {
            if (v.u > (unsigned long long)MaxLong)
               return 101;
            Blk(ep, Intarray)->a[i] = (word)v.u;
            }
         else {
            if (v.i < (long long)MinLong || v.i > (long long)MaxLong)
               return 101;
            Blk(ep, Intarray)->a[i] = (word)v.i;
            }
         }
      return 0;
      }
#endif                                  /* Arrays */
   i = 0;
   for (; BlkType(ep) == T_Lelem; ep = Blk(ep, Lelem)->listnext)
      for (j = 0; j < Blk(ep, Lelem)->nused && i < n; j++, i++) {
         ffi_getelem(t, buf, i, &v);
         if (t->isreal)
            status = ffi_mkreal(v.r, &x);
         else
            status = ffi_mkint(t, &v, &x);
         if (status)
            return status;
         /* the allocation may have moved the block: ep is tended */
         k = Blk(ep, Lelem)->first + j;
         if (k >= Blk(ep, Lelem)->nslots)
            k -= Blk(ep, Lelem)->nslots;
         Blk(ep, Lelem)->lslots[k] = x;
         }
   return 0;
   }

/*
 * ffi_ptrarg -- the C pointer held by external value *dp, checked
 *  against type t.  Returns 0 or error 123.
 */
int ffi_ptrarg(struct uffi_type *t, dptr dp, union uffi_value *v)
   {
   struct b_external *ex;
   char *tag;

   if (dp->dword != D_External)
      return 123;
   ex = BlkD(*dp, External);
   if (ex->blksize < (word)(sizeof(struct b_external) +
                            (UFFI_EXWORDS - 1) * sizeof(word)) ||
       ex->exdata[0] != (word)UFFI_MAGIC)
      return 123;
   tag = (char *)ex->exdata[2];
   if (strcmp(t->tag, "void") != 0 && strcmp(tag, "void") != 0 &&
       strcmp(t->tag, tag) != 0)
      return 123;
   v->p = (void *)ex->exdata[1];
   return 0;
   }

int ffi_dispatch(struct uffi_sig *sig, int argc, dptr argv)
   {
   union uffi_value av[UFFI_MAXARGS], rv;
   char *bufs[UFFI_MAXARGS];
   char inplace[UFFI_MAXARGS];
   word nbuf[UFFI_MAXARGS];
   char *held[UFFI_MAXARGS];
   struct uffi_type *t;
   tended struct descrip d;
   int i, status = 0;
   word n;

   for (i = 0; i < sig->nargs; i++) {
      bufs[i] = NULL;
      held[i] = NULL;
      inplace[i] = 0;
      nbuf[i] = 0;
      }

   /*
    * Convert the arguments.  This may allocate (strings, large
    * integers), so no address of heap data is kept yet.
    */
   for (i = 0; i < sig->nargs; i++) {
      t = &sig->args[i];
      d = i < argc ? argv[i + 1] : nulldesc;
      av[i].p = NULL;
      switch (t->kind) {
         case UF_INT:
            status = ffi_int(t, &d, &av[i]);
            break;
         case UF_REAL:
            if (!cnv_c_dbl(&d, &av[i].r))
               status = 102;
            break;
         case UF_STRING:
            if (is:null(d))
               break;
            if (!cnv_str(&d, &d)) {
               status = 103;
               break;
               }
            /*
             * C gets a NUL-terminated copy outside the heap.
             */
            n = StrLen(d);
            bufs[i] = malloc(n + 1);
            if (!bufs[i]) {
               status = 307;
               break;
               }
            memcpy(bufs[i], StrLoc(d), n);
            bufs[i][n] = '\0';
            av[i].p = bufs[i];
            break;
         case UF_ARRAY:
            if (is:null(d))
               break;
            if (d.dword != D_List) {
               status = 108;
               break;
               }
            if (ffi_inplace(t, &d))
               inplace[i] = 1;
            else {
               nbuf[i] = BlkD(d, List)->size;
               status = ffi_copyin(t, &d, &bufs[i]);
               av[i].p = bufs[i];
               }
            break;
         case UF_POINTER:
            if (is:null(d))
               break;
            status = ffi_ptrarg(t, &d, &av[i]);
            break;
         }
      if (status) {
         argv[0] = d;
         goto done;
         }
      }

   /*
    * Arrays used in place: from here to the end of the call, nothing
    * allocates in this thread.  The call lets other threads collect,
    * which moves blocks in the block region, so such an array gets a
    * copy; an array outside the region stays in place, held so that it
    * stays an array.
    */
#ifdef Arrays
   for (i = 0; i < sig->nargs; i++)
      if (inplace[i]) {
         union block *hp = BlkD(argv[i + 1], List)->listhead;
         char *a;
         if (BlkType(hp) == T_Realarray)
            a = (char *)Blk(hp, Realarray)->a;
         else
            a = (char *)Blk(hp, Intarray)->a;
         if (offheap_hold((char *)hp, 1))
            held[i] = (char *)hp;
         else {
            /*
             * No more elements than the block holds: another thread
             * may have changed the list since hp was read.
             */
            word cap = ((BlkType(hp) == T_Realarray ?
                         Blk(hp, Realarray)->blksize :
                         Blk(hp, Intarray)->blksize) -
                        (a - (char *)hp)) / sig->args[i].size;
            nbuf[i] = BlkD(argv[i + 1], List)->size;
            if (nbuf[i] > cap)
               nbuf[i] = cap;
            bufs[i] = malloc((nbuf[i] > 0 ? nbuf[i] : 1) * sig->args[i].size);
            if (!bufs[i]) {
               status = 307;
               argv[0] = argv[i + 1];
               goto done;
               }
            memcpy(bufs[i], a, nbuf[i] * sig->args[i].size);
            a = bufs[i];
            }
         av[i].p = a;
         }
#endif                                  /* Arrays */

   /*
    * The thread is counted out for the call, as around the run-time
    * system's own blocking system calls, so other threads run and
    * collect.  C holds nothing in the heap while it runs.
    */
   rtout_set(RtoutCall);
   DEC_NARTHREADS;
   uffi_call(sig, &rv, av);
   INC_NARTHREADS_CONTROLLED;
   rtout_set(0);

#ifdef Arrays
   for (i = 0; i < sig->nargs; i++)
      if (held[i]) {
         offheap_hold(held[i], -1);
         held[i] = NULL;
         }
#endif                                  /* Arrays */

   /*
    * Copy arrays back into the lists or arrays they came from.
    */
   for (i = 0; i < sig->nargs; i++)
      if (bufs[i] && sig->args[i].kind == UF_ARRAY && !sig->args[i].isconst) {
         d = argv[i + 1];
         if ((status = ffi_copyback(&sig->args[i], &d, bufs[i], nbuf[i])) != 0) {
            argv[0] = nulldesc;
            goto done;
            }
         }

   /*
    * The result.
    */
   t = &sig->ret;
   switch (t->kind) {
      case UF_VOID:
         argv[0] = nulldesc;
         break;
      case UF_INT:
         status = ffi_mkint(t, &rv, &argv[0]);
         break;
      case UF_REAL:
         status = ffi_mkreal(rv.r, &argv[0]);
         break;
      case UF_STRING:
         if (rv.p == NULL) {
            status = -1;
            break;
            }
         n = strlen((char *)rv.p);
         StrLoc(argv[0]) = alcstr((char *)rv.p, n);
         if (StrLoc(argv[0]) == NULL) {
            argv[0] = nulldesc;
            status = 306;
            break;
            }
         StrLen(argv[0]) = n;
         break;
      case UF_POINTER: {
         struct b_external *ex;
         if (rv.p == NULL) {
            status = -1;
            break;
            }
         ex = alcextrnl(UFFI_EXWORDS);
         if (!ex) {
            status = 307;
            break;
            }
         ex->exdata[0] = (word)UFFI_MAGIC;
         ex->exdata[1] = (word)rv.p;
         ex->exdata[2] = (word)t->tag;
         argv[0].dword = D_External;
         BlkLoc(argv[0]) = (union block *)ex;
         break;
         }
      }

done:
   for (i = 0; i < sig->nargs; i++) {
#ifdef Arrays
      if (held[i])
         offheap_hold(held[i], -1);
#endif                                  /* Arrays */
      free(bufs[i]);
      }
   return status;
   }
#endif                                  /* HAVE_LIBFFI */

/*
 * This glue routine is called when a loaded function is invoked.
 * It digs the actual C code address out of the proc block, and calls that.
 */

#if COMPILER

int glue(int argc, dptr dargv, dptr rslt, continuation succ_cont)
   {
     int i, status, (*func)(int,dptr);
   struct b_proc *blk;
   struct descrip r;
   tended struct descrip p;

   dargv--;                             /* reset pointer to proc entry */
   for (i = 0; i <= argc; i++)
      deref(&dargv[i], &dargv[i]);      /* dereference args including proc */

   blk = (struct b_proc *)dargv[0].vword.bptr;  /* proc block address */
   func = (int (*)(int,dptr))blk->lnames[0].vword.sptr; /* entry point address */

   p = dargv[0];                        /* save proc for traceback */
   dargv[0] = nulldesc;                 /* set default return value */

#ifdef HAVE_LIBFFI
   if (blk->lnames[0].dword == 1)       /* a C prototype binding */
      status = ffi_dispatch((struct uffi_sig *)blk->lnames[0].vword.sptr,
                            argc, dargv);
   else
#endif                                  /* HAVE_LIBFFI */
      {
      status = (*func)(argc, dargv);    /* call func */
      rtout_back();
      }

   /*
    * Put the procedure back: a call that is resumed (in every, or with
    * a generator for an argument) calls again from the same arguments.
    */
   r = dargv[0];                        /* save result value */
   dargv[0] = p;

   if (status == 0) {
      *rslt = r;
      Return;                           /* success */
      }

   if (status < 0)
      Fail;                             /* failure */

   if (is:null(r))
      RunErr(status, NULL);             /* error, no value */
   RunErr(status, &r);                  /* error, with value */
   }

#else                                           /* COMPILER */

int glue(int argc, dptr dargv)
   {
     int status, (*func)(int,dptr);
   struct b_proc *blk;
   struct descrip r;
   tended struct descrip p;

   blk = (struct b_proc *)dargv[0].vword.bptr;  /* proc block address */
   func = (int (*)(int, dptr))blk->lnames[0].vword.sptr; /* entry point address */

   p = dargv[0];                        /* save proc for traceback */
   dargv[0] = nulldesc;                 /* set default return value */

#ifdef HAVE_LIBFFI
   if (blk->lnames[0].dword == 1)       /* a C prototype binding */
      status = ffi_dispatch((struct uffi_sig *)blk->lnames[0].vword.sptr,
                            argc, dargv);
   else
#endif                                  /* HAVE_LIBFFI */
      {
      status = (*func)(argc, dargv);    /* call func */
      rtout_back();
      }

   if (status == 0)
      Return;                           /* success */
   if (status < 0)
      Fail;                             /* failure */

   r = dargv[0];                        /* save result value */
   dargv[0] = p;                        /* restore proc for traceback */
   if (is:null(r))
      RunErr(status, NULL);             /* error, no value */
   RunErr(status, &r);                  /* error, with value */
   }

#endif                                          /* COMPILER */

/*
 * A function in the loadfunc convention calls these, through icall.h's
 * LeaveRuntime() and EnterRuntime(), around a stretch in which it uses
 * no Unicon value and calls nothing in the run-time system, such as a
 * long wait.  The thread is counted out meanwhile, as for a call through
 * a prototype, so other threads run and collect.
 */
void icall_leave_runtime(void)
   {
   if (rtout_get() == 0) {
      rtout_set(RtoutLeave);
      DEC_NARTHREADS;
      }
   }

void icall_enter_runtime(void)
   {
   rtout_back();
   }

#else                                           /* LoadFunc */
/*static char junk;                     /* avoid empty module */
#endif                                          /* LoadFunc */
