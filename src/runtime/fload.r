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
 * Why the thread is counted out of the run-time system while C runs
 *  (RtoutLeave, RtoutCall; see rmacros.h).  LeaveRuntime() and
 *  EnterRuntime() do nothing in a call through a prototype, a second
 *  LeaveRuntime() does nothing, and a function that returns without
 *  EnterRuntime() is counted back in.
 */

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

#ifdef UniconLibrary
/*
 * A C function loaded without a prototype calls the run-time system
 * by name (icall.h), and the dynamic linker binds those names to the
 * first definitions in the process's global scope.  When the host
 * loaded libunicon privately, as Python's ctypes does, its names are
 * made global here.  The result says whether the names reach this
 * run-time system: they do not when another one, such as iconx's, is
 * in the process.
 */
static int icall_names_ours(void)
   {
   static int ours = -1;
   void *fn = (void *)icall_leave_runtime;
   void *global;

   /*
    * The program's own handle searches the global scope.  (RTLD_DEFAULT
    * would search libunicon first, which is linked -Bsymbolic.)
    */
   MUTEX_LOCKID(MTX_CURFILE_HANDLE);
   if (ours < 0 && (global = dlopen(NULL, RTLD_LAZY)) != NULL) {
#host #ifdef RTLD_NOLOAD
      Dl_info info;
      if (dlsym(global, "icall_leave_runtime") == NULL &&
          dladdr(fn, &info) && info.dli_fname)
         dlopen(info.dli_fname, RTLD_LAZY | RTLD_NOLOAD | RTLD_GLOBAL);
#host #endif
      ours = (dlsym(global, "icall_leave_runtime") == fn);
      }
   MUTEX_UNLOCKID(MTX_CURFILE_HANDLE);
   return ours;
   }
#endif                                  /* UniconLibrary */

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
#ifdef UniconLibrary
         /* before the library is opened, which may need the names */
         int ours = icall_names_ours();
#endif                                  /* UniconLibrary */

         func = (int (*)())loadfunc_find(cfile, cfunc, 1);
         if (!func)
            runerr(216);
#ifdef UniconLibrary
         if (!ours) {
            struct descrip msg;
            StrLoc(msg) = "a C function without a prototype would call "
                          "another run-time system in this process";
            SetStrLen(msg, strlen(StrLoc(msg)));
            runerr(-205, msg);
            }
#endif                                  /* UniconLibrary */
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
         if (!sig || uffi_prep(sig, err, sizeof(err)) != 0) {
            char *msg;
            int n;
            if (sig && !err[0]) {
               /* libffi cannot make this call */
               uffi_free(sig);
               StrLoc(pd) = cproto;
               SetStrLen(pd, strlen(cproto));
               runerr(205, pd);
               }
            uffi_free(sig);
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
            SetStrLen(pd, n);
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
   SetStrLen(blk->pname, strlen(name));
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
 * ffi_inplace -- is *dp an array that C can use in place for type t?
 *  A realarray serves double[], an intarray an integer array whose
 *  elements are as wide as a word, and an array with a C element type
 *  an array of that type.
 */
int ffi_inplace(struct uffi_type *t, dptr dp)
   {
#ifdef Arrays
   if (dp->dword != D_List || BlkD(*dp, List)->listtail != NULL)
      return 0;
   return ffi_inplaceblk(t, BlkD(*dp, List)->listhead);
#else                                   /* Arrays */
   return 0;
#endif                                  /* Arrays */
   }

/*
 * ffi_inplaceblk -- is hp, the head of a list, an array block that C can
 *  use in place for type t?
 */
int ffi_inplaceblk(struct uffi_type *t, union block *hp)
   {
#ifdef Arrays
   struct uffi_type at;

   if (hp == NULL || (BlkType(hp) != T_Realarray && BlkType(hp) != T_Intarray))
      return 0;
   arr_type(hp, &at);
   if (at.isreal != t->isreal || at.size != t->size)
      return 0;
   if (at.isbool != t->isbool)
      return 0;
   return at.isreal || ArrKind(hp) == 0 || at.isunsigned == t->isunsigned;
#else                                   /* Arrays */
   return 0;
#endif                                  /* Arrays */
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
   if ((BlkType(ep) == T_Realarray || BlkType(ep) == T_Intarray) &&
       ArrKind(ep) != 0) {
      for (i = 0; i < n; i++) {
         if ((status = arr_get(ep, i, &x)) != 0)
            return status;
         if ((status = ffi_elem(t, *bufp, i, &x)) != 0) {
            *dp = x;
            return status;
            }
         }
      return 0;
      }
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
 *  Returns 0 or an error number.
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
   if ((BlkType(ep) == T_Realarray || BlkType(ep) == T_Intarray) &&
       ArrKind(ep) != 0) {
      for (i = 0; i < n; i++) {
         ffi_getelem(t, buf, i, &v);
         if (t->isreal)
            status = ffi_mkreal(v.r, &x);
         else
            status = ffi_mkint(t, &v, &x);
         if (status || (status = arr_set(ep, i, &x)) != 0)
            return status;
         }
      return 0;
      }
   if (BlkType(ep) == T_Realarray) {
      ArrStamp(ep) = 0;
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

/*
 * ffi_typepair -- the two elements of a list [type, value], into *tp and
 *  *vp, when *dp is such a list with a string first.
 */
static int ffi_typepair(dptr dp, dptr tp, dptr vp)
   {
   union block *bp;
   struct descrip e[2];
   word i, j, n = 0;

   if (dp->dword != D_List || BlkD(*dp, List)->size != 2)
      return 0;
   for (bp = BlkD(*dp, List)->listhead; n < 2 && bp != NULL &&
        BlkType(bp) == T_Lelem; bp = bp->Lelem.listnext)
      for (i = 0, j = bp->Lelem.first; i < bp->Lelem.nused && n < 2; i++) {
         e[n++] = bp->Lelem.lslots[j];
         if (++j >= bp->Lelem.nslots)
            j = 0;
         }
   if (n != 2 || !is:string(e[0]))
      return 0;
   *tp = e[0];
   *vp = e[1];
   return 1;
   }

/*
 * ffi_vararg -- the C type of an argument after the parameters of a
 *  function with "...".  A list [type, value] gives the type, which is
 *  parsed into t with t->tag allocated (*named is set), and leaves the
 *  value in *dp.  Otherwise the value decides: an integer is an int if
 *  it fits and a long long otherwise, a real is a double, a string a
 *  char *, and &null or an external value a pointer.  Returns 0 or an
 *  error number; for -205, *dp is the message.
 */
int ffi_vararg(dptr dp, struct uffi_type *t, int *named)
   {
   struct descrip ty, v;
   char tbuf[128], ebuf[160], msg[320];
   word n;

   memset(t, 0, sizeof(*t));
   *named = 0;
   if (ffi_typepair(dp, &ty, &v)) {
      int ok;
      n = StrLen(ty);
      if (n >= (word)sizeof(tbuf)) {
         n = sizeof(tbuf) - 1;
         strcpy(ebuf, "type name too long");
         ok = 0;
         }
      else
         ok = 1;
      memcpy(tbuf, StrLoc(ty), n);
      tbuf[n] = '\0';
      if (!ok || !uffi_varargtype(tbuf, t, ebuf, sizeof(ebuf))) {
         n = snprintf(msg, sizeof(msg), "%s (in [\"%s\", ...])", ebuf, tbuf);
         if (n < 0 || n >= (word)sizeof(msg))
            n = strlen(msg);
         if (!(StrLoc(*dp) = alcstr(msg, n))) {
            *dp = nulldesc;
            return 306;
            }
         SetStrLen(*dp, n);
         return -205;
         }
      *named = 1;
      *dp = v;
      return 0;
      }
   if (dp->dword == D_Integer
#ifdef LargeInts
       || dp->dword == D_Lrgint
#endif                                  /* LargeInts */
      ) {
      t->kind = UF_INT;
      t->size = sizeof(long long);
      }
   else if (dp->dword == D_Real) {
      t->kind = UF_REAL;
      t->size = sizeof(double);
      }
   else if (is:string(*dp))
      t->kind = UF_STRING;
   else if (is:null(*dp) || dp->dword == D_External) {
      t->kind = UF_POINTER;
      t->tag = "void";
      }
   else
      return 123;
   return 0;
   }

/*
 * C structs are records.  The record type is the one that the program
 *  declares under the struct's name, or one made for it.  Fields are
 *  matched by name.
 */

/*
 * Memory that C may use until a call ends, such as the strings that
 *  its struct arguments point to: freed after it.
 */
struct ffi_mem {
   char **p;
   int n, max;
   };

static char *ffi_keep(struct ffi_mem *m, char *p)
   {
   char **np;

   if (!p)
      return NULL;
   if (m->n == m->max) {
      np = realloc(m->p, (m->max + 8) * sizeof(char *));
      if (!np) {
         free(p);
         return NULL;
         }
      m->p = np;
      m->max += 8;
      }
   return m->p[m->n++] = p;
   }

static char *ffi_keepstr(struct ffi_mem *m, dptr s)
   {
   char *p;

   if (!(p = malloc(StrLen(*s) + 1)))
      return NULL;
   memcpy(p, StrLoc(*s), StrLen(*s));
   p[StrLen(*s)] = '\0';
   return ffi_keep(m, p);
   }

static void ffi_freemem(struct ffi_mem *m)
   {
   while (m->n > 0)
      free(m->p[--m->n]);
   free(m->p);
   m->p = NULL;
   m->max = 0;
   }

/*
 * ffi_recfield -- the index of the field named name in record
 *  constructor rd, or -1.
 */
static int ffi_recfield(union block *rd, char *name)
   {
   word n = strlen(name);
   int j;

   for (j = 0; j < Blk(rd, Proc)->nfields; j++)
      if (StrLen(Blk(rd, Proc)->lnames[j]) == n &&
          !strncmp(StrLoc(Blk(rd, Proc)->lnames[j]), name, n))
         return j;
   return -1;
   }

/*
 * ffi_isrec -- is *dp a record for struct st?
 */
static int ffi_isrec(struct uffi_struct *st, dptr dp)
   {
   union block *rd;

   if (dp->dword != D_Record)
      return 0;
   rd = BlkD(*dp, Record)->recdesc;
   return StrLen(Blk(rd, Proc)->recname) == (word)strlen(st->recname) &&
      !strncmp(StrLoc(Blk(rd, Proc)->recname), st->recname,
               StrLen(Blk(rd, Proc)->recname));
   }

/*
 * ffi_recdesc -- the record constructor for struct st: the program's
 *  record of that name if it has the struct's fields, or else one made
 *  at run time.
 */
static union block *ffi_recdesc(struct uffi_struct *st)
   {
   struct descrip name, *fields;
   union block *rd = NULL;
   int i, j;

   if (st->recdesc)
      return st->recdesc;
   SetStrLen(name, strlen(st->recname));
   StrLoc(name) = st->recname;
   for (i = 0; i < n_globals; i++)
      if (eq(&name, &gnames[i])) {
         if (globals[i].dword == D_Proc &&
             BlkD(globals[i], Proc)->ndynam == -2) {
            rd = BlkLoc(globals[i]);
            for (j = 0; j < st->nfields; j++)
               if (ffi_recfield(rd, st->fields[j].name) < 0) {
                  rd = NULL;
                  break;
                  }
            }
         break;
         }
   if (!rd) {
      fields = malloc((st->nfields + 1) * sizeof(struct descrip));
      if (!fields)
         return NULL;
      for (j = 0; j < st->nfields; j++) {
         SetStrLen(fields[j], strlen(st->fields[j].name));
         StrLoc(fields[j]) = st->fields[j].name;
         }
      rd = (union block *)dynrecord(&name, fields, st->nfields);
      free(fields);
      }
   st->recdesc = rd;
   return rd;
   }

/*
 * ffi_structin -- fill the C struct st at buf from record *dp.  A field
 *  that is &null, or that the record does not have, keeps what buf
 *  holds: 0 for a new struct, C's value for one that C passed to a
 *  procedure it called.  Returns 0, or an error number with the offending
 *  value in *bad.
 */
static int ffi_structin(struct uffi_struct *st, dptr dp, char *buf,
                        struct ffi_mem *m, dptr bad)
   {
   tended struct descrip r, v;
   struct uffi_field *f;
   union uffi_value u;
   char *p, *cs;
   int k, j, status = 0;

   r = *dp;
   for (k = 0; k < st->nfields; k++) {
      f = &st->fields[k];
      j = ffi_recfield(BlkD(r, Record)->recdesc, f->name);
      if (j < 0)
         continue;
      v = BlkD(r, Record)->fields[j];
      if (is:null(v))
         continue;
      p = buf + f->offset;
      switch (f->type.kind) {
         case UF_INT:
         case UF_REAL:
            /* through an aligned copy: a packed field may be unaligned */
            if ((status = ffi_elem(&f->type, (char *)&u, 0, &v)) == 0)
               memcpy(p, &u, f->type.size);
            break;
         case UF_STRING:
            if (!cnv_str(&v, &v))
               status = 103;
            else if (!(cs = ffi_keepstr(m, &v)))
               status = 307;
            else
               memcpy(p, &cs, sizeof(cs));
            break;
         case UF_ARRAY:                 /* char name[]: a string */
            if (!cnv_str(&v, &v))
               status = 103;
            else if (StrLen(v) >= f->size)
               status = 205;            /* too long for the array */
            else {
               memcpy(p, StrLoc(v), StrLen(v));
               p[StrLen(v)] = '\0';
               }
            break;
         case UF_POINTER:
            if ((status = ffi_ptrarg(&f->type, &v, &u)) == 0)
               memcpy(p, &u.p, sizeof(u.p));
            break;
         }
      if (status) {
         *bad = v;
         return status;
         }
      }
   return 0;
   }

/*
 * ffi_structout -- set the fields of record *dp from the C struct st at
 *  buf.  Returns 0 or an error number.
 */
static int ffi_structout(struct uffi_struct *st, char *buf, dptr dp)
   {
   tended struct descrip r, v;
   struct uffi_field *f;
   union uffi_value u;
   struct b_external *ex;
   char *p, *cs;
   int k, j, status = 0;
   word n;

   r = *dp;
   for (k = 0; k < st->nfields; k++) {
      f = &st->fields[k];
      j = ffi_recfield(BlkD(r, Record)->recdesc, f->name);
      if (j < 0)
         continue;
      p = buf + f->offset;
      v = nulldesc;
      switch (f->type.kind) {
         case UF_INT:
         case UF_REAL: {
            /* through an aligned copy: a packed field may be unaligned */
            union uffi_value a;
            memcpy(&a, p, f->type.size);
            ffi_getelem(&f->type, (char *)&a, 0, &u);
            if (f->type.kind == UF_REAL)
               status = ffi_mkreal(u.r, &v);
            else {
               if (f->type.isbool)
                  u.u = (u.u & 0xff) != 0;
               status = ffi_mkint(&f->type, &u, &v);
               }
            break;
            }
         case UF_STRING:
         case UF_ARRAY:
            if (f->type.kind == UF_STRING) {
               memcpy(&cs, p, sizeof(cs));
               if (!cs)
                  break;
               n = strlen(cs);
               }
            else {
               cs = p;
               for (n = 0; n < f->size && cs[n]; n++)
                  ;
               }
            /*
             * Bytes that C left as they were keep the field's string,
             *  and with it a Unicode tag.
             */
            v = BlkD(r, Record)->fields[j];
            if (Qual(v) && StrLen(v) == n && memcmp(StrLoc(v), cs, n) == 0)
               break;
            StrLoc(v) = alcstr(cs, n);
            if (!StrLoc(v)) {
               v = nulldesc;
               status = 306;
               break;
               }
            SetStrLen(v, n);
            break;
         case UF_POINTER:
            memcpy(&u.p, p, sizeof(u.p));
            if (!u.p)
               break;
            /* the same pointer keeps its external value */
            v = BlkD(r, Record)->fields[j];
            if (v.dword == D_External) {
               ex = BlkD(v, External);
               if (ex->blksize >= (word)(sizeof(struct b_external) +
                                 (UFFI_EXWORDS - 1) * sizeof(word)) &&
                   ex->exdata[0] == (word)UFFI_MAGIC &&
                   ex->exdata[1] == (word)u.p)
                  break;
               }
            if (!(ex = alcextrnl(UFFI_EXWORDS))) {
               v = nulldesc;
               status = 307;
               break;
               }
            ex->exdata[0] = (word)UFFI_MAGIC;
            ex->exdata[1] = (word)u.p;
            ex->exdata[2] = (word)f->type.tag;
            v.dword = D_External;
            BlkLoc(v) = (union block *)ex;
            break;
         }
      if (status)
         return status;
      BlkD(r, Record)->fields[j] = v;
      }
   return 0;
   }

/*
 * ffi_mkstruct -- a new record in *dp from the C struct st at buf.
 *  Returns 0 or an error number.
 */
static int ffi_mkstruct(struct uffi_struct *st, char *buf, dptr dp)
   {
   union block *rd;
   struct b_record *rp;
   int i;

   if (!(rd = ffi_recdesc(st)))
      return 307;
   if (!(rp = alcrecd(Blk(rd, Proc)->nfields, rd)))
      return 307;
   for (i = 0; i < Blk(rd, Proc)->nfields; i++)
      rp->fields[i] = nulldesc;
   dp->dword = D_Record;
   BlkLoc(*dp) = (union block *)rp;
   return ffi_structout(st, buf, dp);
   }

/*
 * ffi_cvalue -- the Unicon value in *dp of a C value v of type t: a
 *  result, or an argument of a call back into Unicon.  A struct passed
 *  by value is at v->p; in a call back, a pointer to a number is the
 *  number it points to.  Returns 0, -1 for a NULL pointer, or an error
 *  number.
 */
static int ffi_cvalue(struct uffi_type *t, union uffi_value *v, dptr dp)
   {
   struct b_external *ex;
   union uffi_value u;
   word n;

   *dp = nulldesc;
   switch (t->kind) {
      case UF_VOID:
         return 0;
      case UF_INT:
         return ffi_mkint(t, v, dp);
      case UF_REAL:
         return ffi_mkreal(v->r, dp);
      case UF_STRUCT:
         return ffi_mkstruct(t->st, v->p, dp);
      }
   if (v->p == NULL)
      return -1;
   switch (t->kind) {
      case UF_SPTR:
         return ffi_mkstruct(t->st, v->p, dp);
      case UF_STRING:
         n = strlen((char *)v->p);
         if (!(StrLoc(*dp) = alcstr((char *)v->p, n))) {
            *dp = nulldesc;
            return 306;
            }
         SetStrLen(*dp, n);
         return 0;
      case UF_ARRAY:
         ffi_getelem(t, v->p, 0, &u);
         if (t->isreal)
            return ffi_mkreal(u.r, dp);
         if (t->isbool)
            u.u = (u.u & 0xff) != 0;
         return ffi_mkint(t, &u, dp);
      default:                          /* UF_POINTER, UF_FUNC */
         if (!(ex = alcextrnl(UFFI_EXWORDS)))
            return 307;
         ex->exdata[0] = (word)UFFI_MAGIC;
         ex->exdata[1] = (word)v->p;
         ex->exdata[2] = (word)t->tag;
         dp->dword = D_External;
         BlkLoc(*dp) = (union block *)ex;
         return 0;
      }
   }

/*
 * Pointers to functions.  A procedure passed for one becomes a libffi
 *  closure, which calls the procedure when C calls through it, on the
 *  calling thread, until the call ends.
 */
struct ffi_cbcall {             /* one call that passes procedures */
   struct ffi_mem *mem;         /* strings and structs that results need */
   int status;                  /* the first error in a call back */
   dptr errval;                 /* its offending value (tended) */
   int otherthread;             /* a call back came from another thread */
#ifdef Concurrent
   pthread_t thread;
#endif                                  /* Concurrent */
   };

struct ffi_cb {
   struct ffi_cbcall *call;
   dptr procp;                  /* the procedure, among the arguments */
   };

/*
 * ffi_cresult -- the C value in *v of Unicon value *dp, the result of a
 *  procedure that C called back, for type t: as for an argument, but
 *  strings and structs live until the call ends.  A struct passed by
 *  value is written where v->p points.  Returns 0 or an error number,
 *  with the offending value in *bad.
 */
static int ffi_cresult(struct uffi_type *t, dptr dp, union uffi_value *v,
                       struct ffi_mem *m, dptr bad)
   {
   tended struct descrip d;
   char *p;

   d = *dp;
   *bad = d;
   switch (t->kind) {
      case UF_VOID:
         return 0;
      case UF_INT:
         return ffi_int(t, &d, v);
      case UF_REAL:
         if (!cnv_c_dbl(&d, &v->r) || !ffi_realfits(t, v->r))
            return 102;
         return 0;
      case UF_STRING:
         v->p = NULL;
         if (is:null(d))
            return 0;
         if (!cnv_str(&d, &d))
            return 103;
         if (!(v->p = ffi_keepstr(m, &d)))
            return 307;
         return 0;
      case UF_STRUCT:
         if (is:null(d))
            return 0;
         if (!ffi_isrec(t->st, &d))
            return 107;
         return ffi_structin(t->st, &d, v->p, m, bad);
      case UF_SPTR:
         v->p = NULL;
         if (is:null(d))
            return 0;
         if (d.dword == D_External)
            return ffi_ptrarg(t, &d, v);
         if (!ffi_isrec(t->st, &d))
            return 107;
         if (!(p = ffi_keep(m, calloc(1, t->st->size))))
            return 307;
         v->p = p;
         return ffi_structin(t->st, &d, p, m, bad);
      default:                          /* UF_POINTER */
         v->p = NULL;
         if (is:null(d))
            return 0;
         return ffi_ptrarg(t, &d, v);
      }
   }

/*
 * ffi_callback -- the handler of a closure: call the procedure with the
 *  C arguments and make its result C's.  An error, or a procedure that
 *  fails when C wants a result, is noted for the end of the call, and
 *  C then gets zeros from this call back and every later one.
 */
static int ffi_callback(void *data, struct uffi_sig *cb,
                        union uffi_value *result, union uffi_value *args)
   {
   struct ffi_cb *c = data;
   struct ffi_cbcall *k = c->call;
   struct {
      struct tend_desc *previous;
      int num;
      struct descrip d[UFFI_MAXARGS + 2];
      } tv;
   dptr rp, bad;
   int i, n = cb->nargs, status = 0;

#ifdef Concurrent
   if (!pthread_equal(pthread_self(), k->thread)) {
      k->otherthread = 1;
      return -1;
      }
#endif                                  /* Concurrent */
   if (k->status || k->otherthread)
      return -1;
   INC_NARTHREADS_CONTROLLED;
   rtout_set(0);                        /* in while the procedure runs */
   {
   CURTSTATE_AND_CE();

   /*
    * d[0] is the result, d[1..n] the arguments and d[n+1] a bad value.
    */
   for (i = 0; i < n + 2; i++)
      tv.d[i] = nulldesc;
   tv.num = n + 2;
   tv.previous = tend;
   tend = (struct tend_desc *)&tv;
   bad = &tv.d[n + 1];

   for (i = 0; i < n && !status; i++)
      if ((status = ffi_cvalue(&cb->args[i], &args[i], &tv.d[i + 1])) < 0)
         status = 0;                    /* NULL is &null */
   if (!status) {
      rp = calliconproc_into(*c->procp, &tv.d[1], n, &tv.d[0]);
      if (rp)
         deref(rp, &tv.d[0]);
      else if (cb->ret.kind != UF_VOID) {
         status = -205;                 /* failed: named after the call */
         *bad = *c->procp;
         }
      }
   /*
    * A struct that C passed by pointer gets the record's fields back.
    */
   for (i = 0; i < n && !status; i++)
      if (cb->args[i].kind == UF_SPTR && !cb->args[i].isconst &&
          args[i].p && ffi_isrec(cb->args[i].st, &tv.d[i + 1]))
         status = ffi_structin(cb->args[i].st, &tv.d[i + 1], args[i].p,
                               k->mem, bad);
   if (!status)
      status = ffi_cresult(&cb->ret, &tv.d[0], result, k->mem, bad);
   if (status) {
      k->status = status;
      *k->errval = *bad;
      }
   tend = tv.previous;
   }
   rtout_set(RtoutCall);
   DEC_NARTHREADS;
   return status ? -1 : 0;
   }

/*
 * ffi_cberror -- the error in *dp for a procedure that C called back
 *  and that failed, or that C called from another thread: -205 with
 *  the message as the offending value.
 */
static int ffi_cberror(char *msg, dptr proc, dptr dp)
   {
   char buf[256];
   struct descrip name;
   word n;

   name = Blk(BlkLoc(*proc), Proc)->pname;
   n = snprintf(buf, sizeof(buf), "%s: %.*s", msg,
                (int)(StrLen(name) < 128 ? StrLen(name) : 128), StrLoc(name));
   if (n < 0 || n >= (word)sizeof(buf))
      n = strlen(buf);
   if (!(StrLoc(*dp) = alcstr(buf, n))) {
      *dp = nulldesc;
      return 306;
      }
   SetStrLen(*dp, n);
   return -205;
   }

static int ffi_dispatch1(struct uffi_sig *sig, int argc, dptr argv);

/*
 * ffi_dispatch -- call through a prototype.  An argument [type, value]
 *  after the parameters is replaced by its value for the call and put
 *  back afterwards: a resumed call, and a traceback, see the arguments
 *  as they were given.
 */
int ffi_dispatch(struct uffi_sig *sig, int argc, dptr argv)
   {
   struct {
      struct tend_desc *previous;
      int num;
      struct descrip d[UFFI_MAXARGS];
      } tv;
   int i, n, status;
   CURTSTATE_AND_CE();

   n = argc < UFFI_MAXARGS ? argc : UFFI_MAXARGS;
   if (!sig->variadic || n <= sig->nargs)
      return ffi_dispatch1(sig, argc, argv);
   for (i = sig->nargs; i < n; i++)
      tv.d[i - sig->nargs] = argv[i + 1];
   tv.num = n - sig->nargs;
   tv.previous = tend;
   tend = (struct tend_desc *)&tv;
   status = ffi_dispatch1(sig, argc, argv);
   for (i = sig->nargs; i < n; i++)
      argv[i + 1] = tv.d[i - sig->nargs];
   tend = tv.previous;
   return status;
   }

static int ffi_dispatch1(struct uffi_sig *sig, int argc, dptr argv)
   {
   union uffi_value av[UFFI_MAXARGS], rv;
   struct uffi_type types[UFFI_MAXARGS];
   char *bufs[UFFI_MAXARGS];
   char inplace[UFFI_MAXARGS];
   word nbuf[UFFI_MAXARGS];
   char *held[UFFI_MAXARGS];
   char named[UFFI_MAXARGS];
   struct uffi_type *t;
   struct ffi_mem mem;
   char *rbuf = NULL;
   struct ffi_cbcall cbcall;
   struct ffi_cb cbs[UFFI_MAXARGS];
   void *closures[UFFI_MAXARGS];
   tended struct descrip d, cberr;
   int i, nall, cerr, cok, ncb = 0, status = 0;
   word n;

   mem.p = NULL;
   mem.n = mem.max = 0;
   for (i = 0; i < UFFI_MAXARGS; i++)
      closures[i] = NULL;

   /*
    * The arguments: one for each parameter, and for a function with
    * "...", the rest of those given.
    */
   nall = sig->nargs;
   if (sig->variadic && argc > nall) {
      if (argc > UFFI_MAXARGS) {
         argv[0] = argv[UFFI_MAXARGS + 1];
         return 205;
         }
      nall = argc;
      }
   for (i = 0; i < nall; i++) {
      bufs[i] = NULL;
      held[i] = NULL;
      inplace[i] = 0;
      nbuf[i] = 0;
      named[i] = 0;
      }
   for (i = 0; i < sig->nargs; i++)
      types[i] = sig->args[i];
   for (; i < nall; i++) {
      int nm;
      if ((status = ffi_vararg(&argv[i + 1], &types[i], &nm)) != 0) {
         argv[0] = argv[i + 1];
         while (--i >= sig->nargs)
            if (named[i])
               free(types[i].tag);
         return status;
         }
      named[i] = nm;
      }

   /*
    * Convert the arguments.  This may allocate (strings, large
    * integers), so no address of heap data is kept yet.
    */
   for (i = 0; i < nall; i++) {
      t = &types[i];
      d = i < argc ? argv[i + 1] : nulldesc;
      av[i].p = NULL;
      switch (t->kind) {
         case UF_INT:
            status = ffi_int(t, &d, &av[i]);
            /*
             * an integer after the parameters is an int if it fits,
             * unless the program named its type
             */
            if (!status && i >= sig->nargs && !named[i] &&
                av[i].i >= INT_MIN && av[i].i <= INT_MAX)
               t->size = sizeof(int);
            if (!status && i >= sig->nargs && named[i])
               uffi_promote(t);
            break;
         case UF_REAL:
            if (!cnv_c_dbl(&d, &av[i].r) || !ffi_realfits(t, av[i].r))
               status = 102;
            else if (i >= sig->nargs && named[i])
               uffi_promote(t);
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
         case UF_FUNC:
            /*
             * A procedure gets a closure below; C's own function
             * pointers come as external values.
             */
            if (is:null(d))
               break;
            if (d.dword == D_External)
               status = ffi_ptrarg(t, &d, &av[i]);
            else if (d.dword == D_Proc)
               ncb++;
            else
               status = 106;
            break;
         case UF_SPTR:
         case UF_STRUCT:
            /*
             * A record is copied into a C struct, which is copied back
             * after the call when C gets a pointer to it.  A pointer
             * parameter also takes &null or an external value.
             */
            if (t->kind == UF_SPTR && is:null(d))
               break;
            if (t->kind == UF_SPTR && d.dword == D_External) {
               status = ffi_ptrarg(t, &d, &av[i]);
               break;
               }
            if (!is:null(d) && !ffi_isrec(t->st, &d)) {
               status = 107;
               break;
               }
            if (!(bufs[i] = calloc(1, t->st->size))) {
               status = 307;
               break;
               }
            av[i].p = bufs[i];
            if (!is:null(d))
               status = ffi_structin(t->st, &d, bufs[i], &mem, &d);
            break;
         }
      if (status) {
         argv[0] = d;
         goto done;
         }
      }

   /*
    * Room for a struct result.  libffi may store a small one as a
    * whole register.
    */
   if (sig->ret.kind == UF_STRUCT) {
      if (!(rbuf = calloc(1, sig->ret.st->size + 2 * sizeof(long long)))) {
         status = 307;
         goto done;
         }
      rv.p = rbuf;
      }

   /*
    * Closures for procedures.
    */
   if (ncb) {
      cbcall.mem = &mem;
      cbcall.status = cbcall.otherthread = 0;
      cberr = nulldesc;
      cbcall.errval = &cberr;
#ifdef Concurrent
      cbcall.thread = pthread_self();
#endif                                  /* Concurrent */
      for (i = 0; i < sig->nargs; i++)
         if (types[i].kind == UF_FUNC && i < argc &&
             argv[i + 1].dword == D_Proc) {
            cbs[i].call = &cbcall;
            cbs[i].procp = &argv[i + 1];
            closures[i] = uffi_closure(types[i].cb, ffi_callback, &cbs[i],
                                       &av[i].p);
            if (!closures[i]) {
               status = 205;            /* libffi cannot make a closure */
               argv[0] = argv[i + 1];
               goto done;
               }
            }
      }

#ifdef Arrays
   /*
    * Converting a later argument can collect, and another thread may
    * then have turned an array into a list.  Such an argument gets a
    * copy, which can collect again, so check them all again.
    */
 recheck:
   for (i = 0; i < nall; i++)
      if (inplace[i] && !ffi_inplace(&types[i], &argv[i + 1])) {
         inplace[i] = 0;
         d = argv[i + 1];
         nbuf[i] = BlkD(d, List)->size;
         status = ffi_copyin(&types[i], &d, &bufs[i]);
         av[i].p = bufs[i];
         if (status) {
            argv[0] = d;
            goto done;
            }
         goto recheck;
         }

   /*
    * Arrays used in place: from here to the end of the call, nothing
    * allocates in this thread.  The call lets other threads collect,
    * which moves blocks in the block region, so such an array gets a
    * copy; an array outside the region stays in place, held so that it
    * stays an array and is not freed.  Each array is looked at once,
    * since another thread may turn it into a list at any time; the old
    * array block then lives until the call ends, but C's changes to it
    * are lost.
    */
   for (i = 0; i < nall; i++)
      if (inplace[i]) {
         union block *hp = BlkD(argv[i + 1], List)->listhead;
         char *a;
         if (!ffi_inplaceblk(&types[i], hp)) {
            /* turned into a list just now: copy it, as above */
            int j;
            for (j = 0; j < i; j++) {
               if (held[j]) {
                  offheap_hold(held[j], -1);
                  held[j] = NULL;
                  }
               if (inplace[j] && bufs[j]) {
                  free(bufs[j]);
                  bufs[j] = NULL;
                  }
               }
            goto recheck;
            }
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
                        (a - (char *)hp)) / types[i].size;
            nbuf[i] = BlkD(argv[i + 1], List)->size;
            if (nbuf[i] > cap)
               nbuf[i] = cap;
            bufs[i] = malloc((nbuf[i] > 0 ? nbuf[i] : 1) * types[i].size);
            if (!bufs[i]) {
               status = 307;
               argv[0] = argv[i + 1];
               goto done;
               }
            memcpy(bufs[i], a, nbuf[i] * types[i].size);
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
   cok = uffi_call(sig, nall, types, &rv, av, &cerr);
   INC_NARTHREADS_CONTROLLED;
   rtout_set(0);
   if (cok < 0) {
      status = 205;                     /* libffi cannot make this call */
      argv[0] = nulldesc;
      goto done;
      }

#ifdef PosixFns
   /*
    * &errno is what the function left in errno, or 0.  A nonzero
    * value also sets &errortext, as a failed system call does.
    */
   if (cerr != 0)
      set_syserrortext(cerr);
   else {
      CURTSTATE();
      IntVal(amperErrno) = 0;
      }
#endif                                  /* PosixFns */

#ifdef Arrays
   for (i = 0; i < nall; i++)
      if (held[i]) {
         offheap_hold(held[i], -1);
         held[i] = NULL;
         }
#endif                                  /* Arrays */

   /*
    * An error in a call back is the call's.
    */
   if (ncb && (cbcall.status || cbcall.otherthread)) {
      for (i = 0; i < sig->nargs; i++)
         if (closures[i])
            break;
      if (cbcall.otherthread)
         status = ffi_cberror("C called a procedure from another thread",
                              &argv[i + 1], &argv[0]);
      else if (cbcall.status == -205)
         status = ffi_cberror("a procedure that C called failed", &cberr,
                              &argv[0]);
      else {
         status = cbcall.status;
         argv[0] = cberr;
         }
      goto done;
      }

   /*
    * Copy arrays back into the lists or arrays they came from, and C
    * structs into their records.
    */
   for (i = 0; i < nall; i++)
      if (bufs[i] && types[i].kind == UF_ARRAY && !types[i].isconst) {
         d = argv[i + 1];
         if ((status = ffi_copyback(&types[i], &d, bufs[i], nbuf[i])) != 0) {
            argv[0] = nulldesc;
            goto done;
            }
         }
      else if (bufs[i] && types[i].kind == UF_SPTR &&
               !types[i].isconst) {
         d = argv[i + 1];
         if ((status = ffi_structout(types[i].st, bufs[i], &d)) != 0) {
            argv[0] = nulldesc;
            goto done;
            }
         }

   /*
    * The result: a NULL pointer fails.
    */
   status = ffi_cvalue(&sig->ret, &rv, &argv[0]);

done:
   for (i = 0; i < nall; i++) {
#ifdef Arrays
      if (held[i])
         offheap_hold(held[i], -1);
#endif                                  /* Arrays */
      free(bufs[i]);
      uffi_closure_free(closures[i]);
      if (named[i])
         free(types[i].tag);
      }
   free(rbuf);
   ffi_freemem(&mem);
   return status;
   }
#endif                                  /* HAVE_LIBFFI */

/*
 * A C function in the loadfunc convention takes the dword of a string
 *  for its length in bytes, so the strings among its arguments are
 *  given to it untagged.  They are the call's own copies: a variable of
 *  the program keeps its tag.
 */
#ifdef UniconUnicode
#define UqByteArgs(argc, dargv) do { \
   int uq_k; \
   for (uq_k = 1; uq_k <= (argc); uq_k++) \
      if (Qual((dargv)[uq_k])) \
         SetStrLen((dargv)[uq_k], StrLen((dargv)[uq_k])); \
   } while (0)
#else                                   /* UniconUnicode */
#define UqByteArgs(argc, dargv)
#endif                                  /* UniconUnicode */

/*
 * This glue routine is called when a loaded function is invoked.
 * It digs the actual C code address out of the proc block, and calls that.
 */

#if COMPILER

int glue(int argc, dptr dargv, dptr rslt, continuation succ_cont)
   {
     int i, status, isproto, (*func)(int,dptr);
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

   isproto = blk->lnames[0].dword == 1; /* a C prototype binding */
#ifdef HAVE_LIBFFI
   if (isproto)
      status = ffi_dispatch((struct uffi_sig *)blk->lnames[0].vword.sptr,
                            argc, dargv);
   else
#endif                                  /* HAVE_LIBFFI */
      {
      UqByteArgs(argc, dargv);
      status = (*func)(argc, dargv);    /* call func */
      rtout_back();
#ifdef Arrays
      (void)ATOMIC_ADD(array_ccalls, 1);
#endif                                  /* Arrays */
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

   /*
    * A prototype binding's error below -1 has its message as the
    * offending value.
    */
   if (status == -1 || (status < 0 && !isproto))
      Fail;                             /* failure */

   if (is:null(r))
      RunErr(status, NULL);             /* error, no value */
   RunErr(status, &r);                  /* error, with value */
   }

#else                                           /* COMPILER */

int glue(int argc, dptr dargv)
   {
     int status, isproto, (*func)(int,dptr);
   struct b_proc *blk;
   struct descrip r;
   tended struct descrip p;

   blk = (struct b_proc *)dargv[0].vword.bptr;  /* proc block address */
   func = (int (*)(int, dptr))blk->lnames[0].vword.sptr; /* entry point address */

   p = dargv[0];                        /* save proc for traceback */
   dargv[0] = nulldesc;                 /* set default return value */

   isproto = blk->lnames[0].dword == 1; /* a C prototype binding */
#ifdef HAVE_LIBFFI
   if (isproto)
      status = ffi_dispatch((struct uffi_sig *)blk->lnames[0].vword.sptr,
                            argc, dargv);
   else
#endif                                  /* HAVE_LIBFFI */
      {
      UqByteArgs(argc, dargv);
      status = (*func)(argc, dargv);    /* call func */
      rtout_back();
#ifdef Arrays
      (void)ATOMIC_ADD(array_ccalls, 1);
#endif                                  /* Arrays */
      }

   if (status == 0)
      Return;                           /* success */
   /*
    * A prototype binding's error below -1 has its message as the
    * offending value.
    */
   if (status == -1 || (status < 0 && !isproto))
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
