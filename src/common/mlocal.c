/*
 * mlocal.c - special platform specific code
 */
#include "../h/gsupport.h"

#if UNIX || NT

#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <ctype.h>
#if UNIX || defined(NTGCC)
#include <unistd.h>
#endif                                  /* UNIX || NTGCC */
#if UNIX
#include <signal.h>
#include <sys/wait.h>
#include <time.h>
#endif                                  /* UNIX */
#if NT
#include <shellapi.h>
#endif                                  /* NT */
#if UNIX
#define PATHSEP ':'
#define FILESEP '/'
#endif                                  /* UNIX */
#if MSDOS
#define PATHSEP ';'
#define FILESEP '\\'
#if !defined(NTGCC)
#define getcwd _getcwd
#endif                                  /* !NTGCC */
#endif                                  /* MSDOS */

char patchpath[MaxPath+18] = "%PatchStringHere->";
char uniroot[MaxPath+18] = "%PatchUnirotHere->";

/*
 * An out-of-tree build names its source tree, where the library sources
 * and include files are; the binaries and ucode are in the build tree.
 * make install patches it out of the libraries that iconc links, so that
 * compiled programs do not carry it.
 */
#ifdef UniconSrcRoot
char unisrcroot[MaxPath+18] = "%PatchUnisrcHere->" UniconSrcRoot;
#else                                   /* UniconSrcRoot */
char unisrcroot[MaxPath+18] = "%PatchUnisrcHere->";
#endif                                  /* UniconSrcRoot */

static char *findexe(char *name, char *buf, size_t len);
char *findonpath(char *name, char *buf, size_t len);
static char *followsym(char *name, char *buf, size_t len);
static char *canonize(char *path);

#if HAVE_GETENV_R
int
getenv_r(const char *name, char *buf, size_t len);
#endif                                  /* HAVE_GETENV_R */

char *
getenv_var(const char *name)
{
  char *buf;
#if NT
  /*
   * setenv() updates the Win32 environment with SetEnvironmentVariable.
   * The C runtime's getenv/getenv_r keeps its own copy from startup, so
   * a later getenv() would miss the new value.
   */
  {
  DWORD need, got;
  need = GetEnvironmentVariableA(name, NULL, 0);
  if (need == 0)
    return NULL;
  buf = malloc(need);
  if (buf == NULL)
    return NULL;
  got = GetEnvironmentVariableA(name, buf, need);
  if (got == 0 || got >= need) {
    free(buf);
    return NULL;
    }
  return buf;
  }
#elif HAVE_GETENV_R
  char *buf2;
  int rv, len = 512;

  buf = malloc(len);
  if (buf == NULL)
    return NULL;

  while (1) {
    rv = getenv_r(name, buf, len-1);
    if (rv == 0)
      return buf;
    else if (errno == ERANGE) {
      len = len * 2;
      buf2 = realloc(buf, len);
      if (buf2 == NULL ) {
        free(buf);
        return NULL;
        }
      buf = buf2;
    }
    else {
      free(buf);
      return NULL;
    }
  }
#else                                   /* HAVE_GETENV_R */
  if ((buf = getenv(name)) != NULL)
    return strdup(buf);
  else
    return NULL;
#endif                                  /* HAVE_GETENV_R */
}

/*
 *  relfile(prog, mod) -- find related file.
 *
 *  Given that prog is the argv[0] by which this program was executed,
 *  and assuming that it was set by the shell or other equally correct
 *  invoker, relfile finds the location of a related file and returns
 *  it in an allocated string.  It takes the location of prog, appends
 *  mod, and canonizes the result; thus if argv[0] is icont or its path,
 *  relfile(argv[0],"/../iconx") finds the location of iconx.
 */
char *relfile(char *prog, char *mod) {
   static char baseloc[MaxPath];
   char buf[MaxPath];

   if (baseloc[0] == 0) {               /* if argv[0] not already found */
      if (findexe(prog, baseloc, sizeof(baseloc)) == NULL) {
         fprintf(stderr, "cannot find location of %s\n", prog);
         exit(EXIT_FAILURE);
         }
      if (followsym(baseloc, buf, sizeof(buf)) != NULL)
         strcpy(baseloc, buf);
   }

   if (strlen(baseloc) + strlen(mod) + 2 > sizeof(buf)) {
      fprintf(stderr, "location of %s is too long\n", prog);
      exit(EXIT_FAILURE);
      }
   strcpy(buf, baseloc);                /* start with base location */
   strcat(buf, mod);                    /* append adjustment */

   canonize(buf);                       /* canonize result */

#if __clang__
/*
 * clang moans about extra parentheses [-Wparentheses-equality] when MSDOS
 *  is not defined.  NB. MSDOS actually means "MSDOS and descendants"
 *  -- i.e. it includes MS WINDOWS.
 */
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wparentheses-equality"
#endif                    /* clang */

   if ((mod[strlen(mod)-1] == '/')      /* if trailing slash wanted */
#if MSDOS
       ||(mod[strlen(mod)-1] == '\\')
#endif
       )
#if __clang__
#pragma clang diagnostic pop
#endif                    /* clang */

      sprintf(buf+strlen(buf), "%c", FILESEP);/* append to result */
   return salloc(buf);                  /* return allocated string */
   }

/*
 *  unirootfile(prog, mod) -- find related file.
 *
 * relfile(), overridden to find unicon libraries from the unicon root.
 * Look at patch location if present, and compute relative to that. If
 * no patch location, then do it relative to prog like before.
 */
char *unirootfile(char *prog, char *mod) {
  char *rv;
  if (strlen(uniroot)>18) {
    /*
     * use mod, but relative to uniroot location, which is above
     * mod's reference two levels down into bin/prog.  Remove /../..
     * from mod.
     */
    mod += 6;
    rv = malloc(strlen(uniroot+18) + strlen(mod) + 1);
    if (rv == NULL) {
       fprintf(stderr, "out of memory\n");
       exit(EXIT_FAILURE);
       }
    strcpy(rv, uniroot+18);
    strcat(rv, mod);
    return rv;
  }
  else return relfile(prog, mod);
}

/*
 *  unisrcfile(mod) -- find related file in the source tree.
 *
 *  Like unirootfile(), but in the source tree of an out-of-tree build.
 *  Fails (returns NULL) for an installed program, whose uniroot is
 *  patched, for a program compiled with the installed libraries, and
 *  for an in-tree build, which has no separate source tree.
 */
char *unisrcfile(char *mod) {
  char *rv;
  if (strlen(unisrcroot) <= 18 || strlen(uniroot) > 18)
    return NULL;
  mod += 6;                             /* drop the leading /../.. */
  rv = malloc(strlen(unisrcroot+18) + strlen(mod) + 1);
  if (rv == NULL) {
     fprintf(stderr, "out of memory\n");
     exit(EXIT_FAILURE);
     }
  strcpy(rv, unisrcroot+18);
  strcat(rv, mod);
  return rv;
}

/*
 *  findexe(prog, buf, len) -- find absolute executable path, given argv[0]
 *
 *  Finds the absolute path to prog, assuming that prog is the value passed
 *  by the shell in argv[0].  The result is placed in buf, which is returned.
 *  NULL is returned in case of error.
 */

static char *findexe(char *name, char *buf, size_t len) {
   int n;
   char *s;

   /* name is argv[0], which can be any length; it has to fit in buf */
   if (name == NULL || strlen(name) >= len)
      return NULL;

   /* if name does not contain a slash, search $PATH for file */
   if ((strchr(name, '/') != NULL)
#if MSDOS
       || (strchr(name, '\\') != NULL)
#endif
       )
      strcpy(buf, name);
   else if (findonpath(name, buf, len) == NULL) {
      strcpy(buf, name);
      }

   /* if path is not absolute, prepend working directory */
#if MSDOS
   if (! (isalpha(buf[0]) && buf[1] == ':'))
#endif                                  /* MSDOS */
   if ((buf[0] != '/')
#if MSDOS
       && (buf[0] != '\\')
#endif                                  /* MSDOS */
   ) {
      n = strlen(buf) + 1;
      memmove(buf + len - n, buf, n);
      if (getcwd(buf, len - n) == NULL)
         return NULL;
      s = buf + strlen(buf);
      *s = '/';
      memcpy(s + 1, buf + len - n, n);
      }
   canonize(buf);
   return buf;
   }

/*
 *  findonpath(name, buf, len) -- find name on $PATH
 *
 *  Searches $PATH (using POSIX 1003.2 rules) for executable name,
 *  writing the resulting path in buf if found.
 */
char *findonpath(char *name, char *buf, size_t len) {
   int nlen, plen;
   char *path, *next, *sep, *end;

   nlen = strlen(name);
   path = getenv("PATH");
   if (path == NULL || *path == '\0')
      path = ".";
   end = path + strlen(path);
   for (next = path; next <= end; next = sep + 1) {
      sep = strchr(next, PATHSEP);
      if (sep == NULL)
         sep = end;
      plen = sep - next;
      if (plen == 0) {
         next = ".";
         plen = 1;
         }
      if (plen + 1 + nlen + 1 > len) {
         *buf = '\0';
         return NULL;
         }
      memcpy(buf, next, plen);

#if NT
      if (buf[plen-1] != '\\')
        buf[plen++] = '\\';
#else                                   /* NT */
      if (buf[plen-1] != '/')
        buf[plen++] = '/';
#endif                                  /* NT */
      strcpy(buf + plen, name);
#if NT
/* X_OK flag not reliable, just check whether the file exists */
#define access _access
#undef X_OK
#define X_OK F_OK
#endif                                  /* NT */
      if (access(buf, X_OK) == 0)
         return buf;
#if MSDOS
      strcat(buf, ".exe");
      if (access(buf, X_OK) == 0)
         return buf;
#endif
      }
   *buf = '\0';
   return NULL;
   }

/*
 *  followsym(name, buf, len) -- follow symlink to final destination.
 *
 *  If name specifies a file that is a symlink, resolves the symlink to
 *  its ultimate destination, and returns buf.  Otherwise, returns NULL.
 *
 *  Note that symlinks in the path to name do not make it a symlink.
 *
 *  buf should be long enough to hold name.
 */

#define MAX_FOLLOWED_LINKS 24

static char *followsym(char *name, char *buf, size_t len) {
   int i, n;
   char *s, tbuf[MaxPath];

#if UNIX
   strcpy(buf, name);

   for (i = 0; i < MAX_FOLLOWED_LINKS; i++) {
      if ((n = readlink(buf, tbuf, sizeof(tbuf) - 1)) <= 0)
         break;
      tbuf[n] = 0;

      if (tbuf[0] == '/') {
         if (n < len)
            strcpy(buf, tbuf);
         else
            return NULL;
         }
      else {
         s = strrchr(buf, '/');
         if (s != NULL)
            s++;
         else
            s = buf;
         if ((s - buf) + n < len)
            strcpy(s, tbuf);
         else
            return NULL;
         }
      canonize(buf);
      }

   if (i > 0 && i < MAX_FOLLOWED_LINKS)
      return buf;
   else
#endif
      return NULL;
   }

/*
 *  canonize(path) -- put file path in canonical form.
 *
 *  Rewrites path in place, and returns it, after excising fragments of
 *  "." or "dir/..".  All leading slashes are preserved but other extra
 *  slashes are deleted.  The path never grows longer except for the
 *  special case of an empty path, which is rewritten to be ".".
 *
 *  No check is made that any component of the path actually exists or
 *  that inner components are truly directories.  From this it follows
 *  that if "foo" is any file path, canonizing "foo/.." produces the path
 *  of the directory containing "foo".
 */

static char *canonize(char *path) {
   int len = 0;
   char *root = path, *end = path + strlen(path),
        *in = NULL, *out = NULL, *prev = NULL;

#if MSDOS
   while(strchr(path, '\\')) *strchr(path, '\\') = '/';
#endif

   /* initialize */
#ifdef MSDOS
   if (isalpha(root[0]) && root[1]==':') root += 2;
#endif
   while (*root == '/')         /* preserve all leading slashes */
      root++;
   in = root;                           /* input pointer */
   out = root;                          /* output pointer */

   /* scan string one component at a time */
   while (in < end) {

      /* count component length */
      for (len = 0; in + len < end && in[len] != '/'; len++)
         ;

      /* check for ".", "..", or other */
      if (len == 1 && *in == '.')       /* just ignore "." */
         in++;
      else if (len == 2 && in[0] == '.' && in[1] == '.') {
         in += 2;                       /* skip over ".." */
         /* find start of previous component */
         prev = out;
         if (prev > root)
            prev--;                     /* skip trailing slash */
         while (prev > root && prev[-1] != '/')
            prev--;                     /* find next slash or start of path */
         if (prev < out - 1
         && (out - prev != 3 || strncmp(prev, "../", 3) != 0)) {
            out = prev;         /* trim trailing component */
            }
         else {
            memcpy(out, "../", 3);      /* cannot trim, so must keep ".." */
            out += 3;
            }
         }
      else {
         memmove(out, in, len); /* copy component verbatim */
         out += len;
         in += len;
         *out++ = '/';          /* add output separator */
         }

      while (in < end && *in == '/')    /* consume input separators */
         in++;
      }

   /* final fixup */
   if (out > root)
      out--;                            /* trim trailing slash */
   if (out == path)
      *out++ = '.';                     /* change null path to "." */
   *out++ = '\0';
#if MSDOS
   while(strchr(path, '/')) *strchr(path, '/') = '\\';
#endif
   return path;                 /* return result */
}

FILE *pathOpen(char *fname, char *mode)
{
   char tmp[256];
   char *s = findexe(fname, tmp, 255);
   if (s) {
#if MSDOS
     int handle = pathOpenHandle(s, mode);
     if (handle == -1) return NULL;
     return fdopen(handle, mode);
#else
     return fopen(tmp, mode);
#endif
      }
   return NULL;
}


void quotestrcat(char *buf, char *s)
{
   if (strchr(s, ' ')) strcat(buf, "\"");
   strcat(buf, s);
   if (strchr(s, ' ')) strcat(buf, "\"");
}

/*
 * Return path after appending lib directories.
 */
char *libpath(char *prog, char *envname) {
   char *part[24], *buf, *s;
   char *sep = ";";
   int n = 0, i;
   size_t len = 1;
   int lpath = !strcmp(envname, "LPATH");
   static char *incl[] = { "/../../ipl/mincl", "/../../ipl/gincl",
                           "/../../ipl/incl", NULL };
   static char *uni[] = { "/../../uni/lib", "/../../uni/gui",
                          "/../../uni/xml", "/../../uni/parser",
                          "/../../uni/3d", "/../../plugins/lib", NULL };
   char **d;

   s = getenv(envname);
   part[n++] = (s != NULL) ? s : ".";
   if (!strcmp(envname, "IPATH"))
      part[n++] = unirootfile(prog, "/../../ipl/lib");
   else if (lpath)
      for (d = incl; *d; d++)
         part[n++] = unirootfile(prog, *d);
   for (d = uni; *d; d++)
      part[n++] = unirootfile(prog, *d);

   /*
    * Out of tree, sources and include files are in the source tree.
    */
   if (lpath && unisrcfile("/../..") != NULL) {
      for (d = incl; *d; d++)
         part[n++] = unisrcfile(*d);
      for (d = uni; *d; d++)
         part[n++] = unisrcfile(*d);
      }

   for (i = 0; i < n; i++)
      len += strlen(part[i]) + 3;       /* separator and quotes */
   buf = malloc(len);
   if (buf == NULL) {
      fprintf(stderr, "out of memory\n");
      exit(EXIT_FAILURE);
      }
   strcpy(buf, part[0]);                /* the environment's, as it is */
   for (i = 1; i < n; i++) {
      strcat(buf, sep);
      quotestrcat(buf, part[i]);
      }
   return buf;
   }

#else                                  /* UNIX */

static char junk;               /* avoid empty module */

#endif                                  /* UNIX */


#if !UNIX
char junkclocal; /* avoid empty module */
#endif                                  /* !UNIX */


/*
 * This function retrieves platform specific C compiler information for
 * &features and is called from keyword.r.
 */

int get_CCompiler(char *s)
{
#ifdef __GNUC__
#ifdef __MINGW32__
         sprintf(s, "CCompiler MinGW gcc %d.%d.%d",
                 __GNUC__,  __GNUC_MINOR__, __GNUC_PATCHLEVEL__);
         return 1;
#else                                   /* MINGW32 */
#ifdef __clang__
         sprintf(s, "CCompiler clang %d.%d.%d",
                 __clang_major__,  __clang_minor__, __clang_patchlevel__);
         return 1;
#else                                   /* clang */
         sprintf(s, "CCompiler gcc %d.%d.%d",
                 __GNUC__,  __GNUC_MINOR__, __GNUC_PATCHLEVEL__);
         return 1;
#endif                                  /* clang */
#endif                                  /* MINGW32 */

#else                                   /* GNUC */
#ifdef MSVC
         sprintf(s, "CCompiler MSC %d.%d",
                 _MSC_VER/100, _MSC_VER%100);
         return 1;
#else                                   /* MSVC */
         sprintf(s, "\0");
         return 0;
#endif                                  /* MSVC */
#endif                                  /* GNUC */
}

/*
 * This function retrieves platform architecture for
 * &features and is called from keyword.r.
 * pre allocated buffer for s is 20 bytes, make sure to increase it
 * if you add an arch that requires more.
 */
void get_arch(char *arch){
 /*
  * Catch different symbols defined by different
  * compilers all at once.
  * Need to be tested on various platforms.
  */
  char *s;
#if defined(_M_X86) || defined(_M_X64) || defined(__i386) || defined(__amd64)
  s = "x86";
#elif defined(_M_ARM) || defined(__arm) || defined(__arm__) || defined(__aarch32__) || defined(__aarch64__)
  s = "arm";
#elif defined(__riscv)
  s = "riscv";
#elif defined(__mips)
  s = "mips";
#elif defined(__powerpc)
  s = "powerpc";
#else
  s = "unknown";
#endif

  sprintf(arch, "Arch %s_%d", s, WordBits);
}

#if NT
/*
 * Append arg to the command line p as the startup code of a C program
 * reads it back: in double quotes if it is empty or has white space, a
 * quote, a wildcard or a redirection, which that of a Unicon program looks
 * for, in it.  Backslashes count as pairs only before a quote.  Returns
 * the end of the line.
 */
static char *win32_quote(char *p, const char *arg)
{
   size_t n = 0;                        /* backslashes just copied */

   if (*arg != '\0' && strpbrk(arg, " \t\n\v\"*?<>") == NULL) {
      strcpy(p, arg);
      return p + strlen(p);
      }
   *p++ = '"';
   for ( ; *arg != '\0'; arg++) {
      if (*arg == '\\')
         n++;
      else {
         if (*arg == '"')
            for (n++; n > 0; n--)
               *p++ = '\\';
         n = 0;
         }
      *p++ = *arg;
      }
   for ( ; n > 0; n--)
      *p++ = '\\';
   *p++ = '"';
   *p = '\0';
   return p;
}

/*
 * Append arg to the command line p for a batch file.  cmd.exe reads that
 * line first, so anything but plain characters goes in double quotes, a
 * quote in it is doubled, and an empty expansion after a % keeps it from
 * naming a variable.  Returns the end of the line.
 */
static char *win32_quote_batch(char *p, const char *arg)
{
   size_t n = 0;                        /* backslashes just copied */

   if (*arg != '\0' && arg[strlen(arg) - 1] != '\\' &&
       arg[strspn(arg, "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ"
                       "0123456789#$+-./:@\\_")] == '\0') {
      strcpy(p, arg);
      return p + strlen(p);
      }
   *p++ = '"';
   for ( ; *arg != '\0'; arg++) {
      if (*arg == '\\')
         n++;
      else {
         if (*arg == '"') {
            for ( ; n > 0; n--)
               *p++ = '\\';
            *p++ = '"';
            }
         else if (*arg == '%') {
            strcpy(p, "%%cd:~,");
            p += strlen(p);
            }
         n = 0;
         }
      *p++ = *arg;
      }
   for ( ; n > 0; n--)
      *p++ = '\\';
   *p++ = '"';
   *p = '\0';
   return p;
}

/*
 * Is path the name of a batch file?
 */
static int win32_is_batch(const char *path)
{
   size_t n = strlen(path);

   while (n > 0 && (path[n - 1] == '.' || path[n - 1] == ' '))
      n--;
   return n > 4 && (_strnicmp(path + n - 4, ".bat", 4) == 0 ||
                    _strnicmp(path + n - 4, ".cmd", 4) == 0);
}

/*
 * Put the path of cmd.exe in buf, which has n bytes.
 */
static void win32_find_shell(char *buf, DWORD n)
{
   DWORD len = GetEnvironmentVariableA("COMSPEC", buf, n);

   if (len == 0 || len >= n)
      strcpy(buf, "cmd.exe");
}

/*
 * Put the path of the program called name in buf, which has n bytes.  As
 * cmd.exe does, look for a name without a directory in the current one
 * and then on the PATH, and try the usual extensions.
 */
static int win32_find_program(const char *name, char *buf, DWORD n)
{
   static const char *ext[] = { "", ".exe", ".com", ".bat", ".cmd" };
   const char *base = name, *s;
   char path[MAX_PATH];
   DWORD len, attr;
   int i;

   for (s = name; *s != '\0'; s++)
      if (*s == '/' || *s == '\\' || *s == ':')
         base = s + 1;
   if (strlen(name) + 5 > sizeof(path))
      return 0;
   for (i = strchr(base, '.') ? 0 : 1; i < (int)(sizeof(ext) / sizeof(ext[0])); i++) {
      strcpy(path, name);
      strcat(path, ext[i]);
      if (base != name)
         len = GetFullPathNameA(path, n, buf, NULL);
      else if ((len = SearchPathA(".", path, NULL, n, buf, NULL)) == 0)
         len = SearchPathA(NULL, path, NULL, n, buf, NULL);
      if (len == 0 || len >= n)
         continue;
      attr = GetFileAttributesA(buf);
      if (attr != INVALID_FILE_ATTRIBUTES && !(attr & FILE_ATTRIBUTE_DIRECTORY))
         return 1;
      }
   return 0;
}

/*
 * unicon_win32_spawn() - start the program argv[0] with the arguments in
 * argv, or if argv is NULL give the command line cmdline to cmd.exe.
 * h[0] to h[2] are the handles of its standard input, output and error;
 * a handle of -1 leaves it this process's.  It inherits no other handle.
 * Sets *result to its exit status if wait is not 0, and else to its
 * process id.  Returns 0, or -1 with errno set if the program cannot be
 * started.
 */
int unicon_win32_spawn(char **argv, char *cmdline, word *h, int wait, int *result)
{
   static const DWORD std[3] =
      { STD_INPUT_HANDLE, STD_OUTPUT_HANDLE, STD_ERROR_HANDLE };
   char prog[MAX_PATH], shell[MAX_PATH], *line, *p;
   HANDLE self = GetCurrentProcess(), src, dup[3] = { NULL, NULL, NULL };
   HANDLE list[3];                      /* the handles to inherit */
   STARTUPINFOEXA si;
   PROCESS_INFORMATION pi;
   DWORD status;
   SIZE_T size;
   size_t len;
   int i, ok, batch = 0, n = 0;

   if (argv != NULL) {
      if (argv[0] == NULL) {
         errno = EINVAL;
         return -1;
         }
      if (!win32_find_program(argv[0], prog, sizeof(prog))) {
         errno = ENOENT;
         return -1;
         }
      batch = win32_is_batch(prog);
      len = sizeof(shell) + 8 * sizeof(prog) + 40;
      for (i = 1; argv[i] != NULL; i++) {
         /* cmd.exe drops the rest of a command after a line end */
         if (batch && strpbrk(argv[i], "\r\n") != NULL) {
            errno = EINVAL;
            return -1;
            }
         len += 8 * strlen(argv[i]) + 3;
         }
      }
   else
      len = sizeof(shell) + strlen(cmdline) + 16;
   win32_find_shell(shell, sizeof(shell));
   if ((line = malloc(len)) == NULL) {
      errno = ENOMEM;
      return -1;
      }
   if (batch) {
      /*
       * Only cmd.exe runs a batch file: without its AutoRun commands, with
       * the expansion that win32_quote_batch() needs, and with ! as it is.
       */
      p = win32_quote(line, shell);
      strcpy(p, " /D /E:ON /V:OFF /S /C \"");
      p = win32_quote_batch(p + strlen(p), prog);
      for (i = 1; argv[i] != NULL; i++) {
         *p++ = ' ';
         p = win32_quote_batch(p, argv[i]);
         }
      strcpy(p, "\"");
      }
   else if (argv != NULL) {
      p = win32_quote(line, prog);
      for (i = 1; argv[i] != NULL; i++) {
         *p++ = ' ';
         p = win32_quote(p, argv[i]);
         }
      }
   else {
      p = win32_quote(line, shell);
      sprintf(p, " /S /C \"%s\"", cmdline);
      /*
       * cmd.exe finds no program by a name with / in it.  Change the /
       * only where the first word names a program, not in dir/w.
       */
      p += strlen(" /S /C \"");
      len = *p == '"' ? strcspn(++p, "\"") : strcspn(p, " \t<>|&\"");
      if (len < sizeof(prog) && memchr(p, '/', len) != NULL) {
         char name[MAX_PATH];
         memcpy(name, p, len);
         name[len] = '\0';
         if (win32_find_program(name, prog, sizeof(prog)))
            for ( ; len > 0; len--, p++)
               if (*p == '/')
                  *p = '\\';
         }
      }

   /*
    * Other threads may be starting programs too, so the child gets copies
    * of its own three handles and a list that keeps it from inheriting
    * theirs.  Windows 7 takes no console handle, which ends in binary 11,
    * in the list, and gives it to the child without one.
    */
   ZeroMemory(&si, sizeof(si));
   si.StartupInfo.cb = sizeof(si);
   for (i = 0; i < 3; i++) {
      src = h[i] != -1 ? (HANDLE)h[i] : GetStdHandle(std[i]);
      if (src == NULL || src == INVALID_HANDLE_VALUE ||
          !DuplicateHandle(self, src, self, &dup[i], 0, TRUE,
                           DUPLICATE_SAME_ACCESS))
         dup[i] = NULL;
      else if (((ULONG_PTR)dup[i] & 3) != 3)
         list[n++] = dup[i];
      if (h[i] != -1 || dup[i] != NULL)
         si.StartupInfo.dwFlags = STARTF_USESTDHANDLES;
      }
   si.StartupInfo.hStdInput = dup[0];
   si.StartupInfo.hStdOutput = dup[1];
   si.StartupInfo.hStdError = dup[2];

   ok = 1;
   if (n > 0) {
      InitializeProcThreadAttributeList(NULL, 1, 0, &size);
      si.lpAttributeList = malloc(size);
      if (si.lpAttributeList == NULL ||
          !InitializeProcThreadAttributeList(si.lpAttributeList, 1, 0, &size)) {
         free(si.lpAttributeList);
         si.lpAttributeList = NULL;
         SetLastError(ERROR_NOT_ENOUGH_MEMORY);
         ok = 0;
         }
      else
         ok = UpdateProcThreadAttribute(si.lpAttributeList, 0,
                 PROC_THREAD_ATTRIBUTE_HANDLE_LIST, list, n * sizeof(HANDLE),
                 NULL, NULL);
      }
   ok = ok && CreateProcessA(NULL, line, NULL, NULL, n > 0,
                 EXTENDED_STARTUPINFO_PRESENT, NULL, NULL, &si.StartupInfo, &pi);
   status = ok ? 0 : GetLastError();
   for (i = 0; i < 3; i++)
      if (dup[i] != NULL)
         CloseHandle(dup[i]);
   if (si.lpAttributeList != NULL) {
      DeleteProcThreadAttributeList(si.lpAttributeList);
      free(si.lpAttributeList);
      }
   free(line);
   if (!ok) {
      errno = status == ERROR_FILE_NOT_FOUND || status == ERROR_PATH_NOT_FOUND ? ENOENT :
              status == ERROR_BAD_EXE_FORMAT ? ENOEXEC :
              status == ERROR_FILENAME_EXCED_RANGE ? E2BIG :
              status == ERROR_NOT_ENOUGH_MEMORY ? ENOMEM : EACCES;
      return -1;
      }
   CloseHandle(pi.hThread);
   if (wait) {
      WaitForSingleObject(pi.hProcess, INFINITE);
      GetExitCodeProcess(pi.hProcess, &status);
      *result = (int)status;
      }
   else
      *result = (int)pi.dwProcessId;
   CloseHandle(pi.hProcess);
   return 0;
}
#endif                                  /* NT */

/*
 * file_address() - what follows file: in the address s, or NULL if the
 * scheme is another one.
 */
static const char *file_address(const char *s)
{
   const char *f = "file:";

   for ( ; *f != '\0'; f++, s++)
      if (tolower((unsigned char)*s) != *f)
         return NULL;
   return s;
}

/*
 * is_address() - is the command s of system() an address, for the system
 * to open in the application that is for it?  An address begins with a
 * scheme of two characters or more and a colon: one letter is a drive.
 * The rest holds no white space and none of what no address can hold,
 * such as a quote or a >.  After file: there can be any file name.
 */
int is_address(const char *s)
{
   const char *p = s;

   if (!isalpha((unsigned char)*p))
      return 0;
   while (isalnum((unsigned char)*p) || *p == '+' || *p == '-' || *p == '.')
      p++;
   if (*p != ':' || p - s < 2 || p[1] == '\0')
      return 0;
   if (file_address(s) != NULL)
      return 1;
   if (p[1] == ':')
      return 0;
   while (*++p != '\0')
      if ((unsigned char)*p <= ' ' || *p == 127 || strchr("\"<>\\^`{|}", *p))
         return 0;
   return 1;
}

#if UNIX
#if defined(__APPLE__) || defined(__HAIKU__)
#define OPENER "open"
#else                                   /* __APPLE__ || __HAIKU__ */
#define OPENER "xdg-open"
#endif                                  /* __APPLE__ || __HAIKU__ */

/*
 * address_argv() - the command, for execvp(), that opens the address s.
 * After file: comes the name of a file, or with // a whole address of
 * one, as it is.  free_margv() frees the result, which is NULL if there
 * is no memory.
 */
char **address_argv(const char *s)
{
   const char *f = file_address(s);
   char **argv = calloc(3, sizeof(char *));

   if (argv == NULL)
      return NULL;
   if (f != NULL && strncmp(f, "//", 2) != 0)
      s = f;
   argv[0] = strdup(OPENER);
   if ((argv[1] = malloc(strlen(s) + 3)) != NULL)
      /* a name such as -x or http:x is a file's, too */
      sprintf(argv[1], "%s%s", s == f && *s != '/' ? "./" : "", s);
   if (argv[0] == NULL || argv[1] == NULL) {
      free(argv[0]);
      free(argv[1]);
      free(argv);
      return NULL;
      }
   return argv;
}

/*
 * run_opener() - in a child of system(), run the command argv that opens
 * an address.  It runs in a child and a session of its own, so it outlives
 * this program and its terminal, and leaves no zombie behind.  Ends the
 * process with the command's status, or with 0 if wait is 0 or if the
 * command still runs after 5 seconds: then it has become the application.
 * The program may have threads: this makes only calls that are safe after
 * fork().
 */
void run_opener(char **argv, int wait)
{
   int status;
   pid_t pid, r;
   struct timespec start, now;          /* naps can take longer than asked */

   signal(SIGCHLD, SIG_DFL);
   setsid();
   clock_gettime(CLOCK_MONOTONIC, &start);
   pid = fork();
   if (pid == 0) {
      execvp(argv[0], argv);
      _exit(127);
      }
   while (pid != -1 && wait) {
      r = waitpid(pid, &status, WNOHANG);
      if (r == pid)
         _exit(WIFEXITED(status) ? WEXITSTATUS(status) :
                                   128 + WTERMSIG(status));
      clock_gettime(CLOCK_MONOTONIC, &now);
      if ((now.tv_sec - start.tv_sec) * 1000 +
          (now.tv_nsec - start.tv_nsec) / 1000000 >= 5000)
         break;
      usleep(10000);
      }
   _exit(pid == -1 ? 127 : 0);
}
#endif                                  /* UNIX */

#if NT
/*
 * Openings that go on, which the program waits for when it ends: they are
 * done by threads of it.
 */
static volatile LONG openings;

static void finish_openings(void)
{
   int i;

   for (i = 0; openings > 0 && i < 500; i++)
      Sleep(10);
}

static DWORD WINAPI open_thread(LPVOID s)
{
   SHELLEXECUTEINFOA e;
   DWORD result;

   ZeroMemory(&e, sizeof(e));
   e.cbSize = sizeof(e);
   e.fMask = SEE_MASK_NOASYNC | SEE_MASK_FLAG_NO_UI;
   e.lpFile = s;
   e.nShow = SW_SHOWNORMAL;
   result = ShellExecuteExA(&e) ? 0 : 1;
   free(s);
   InterlockedDecrement(&openings);
   return result;
}

/*
 * unicon_win32_open() - open the address s in the application that is for
 * it.  After file: comes the name of a file, or with // a whole address
 * of one, as it is.  Returns 0, or 1 if nothing opens it.  It is 0 too if
 * wait is 0, or if there is no answer after 5 seconds.
 */
int unicon_win32_open(const char *s, int wait)
{
   static LONG registered;
   const char *f = file_address(s);
   char path[MAX_PATH], *copy;
   DWORD len, result = 0;
   HANDLE thread;

   if (f != NULL && strncmp(f, "//", 2) != 0) {
      /* the full name: any other would be looked for on the PATH */
      len = GetFullPathNameA(f, sizeof(path), path, NULL);
      if (len == 0 || len >= sizeof(path))
         return wait ? 1 : 0;
      s = path;
      }
   if (InterlockedExchange(&registered, 1) == 0)
      atexit(finish_openings);
   if ((copy = strdup(s)) == NULL)
      return 1;
   InterlockedIncrement(&openings);
   thread = CreateThread(NULL, 0, open_thread, copy, 0, NULL);
   if (thread == NULL) {
      InterlockedDecrement(&openings);
      free(copy);
      return 1;
      }
   if (wait && WaitForSingleObject(thread, 5000) == WAIT_OBJECT_0)
      GetExitCodeThread(thread, &result);
   CloseHandle(thread);
   return (int)result;
}
#endif                                  /* NT */

/*
 * unicon_win32_cmdline_to_argv / unicon_win32_argv_free --
 * NT command line to argv (whitespace, quotes, FINDFIRST globs).
 * Matches rsys.r CmdParamToArgv except Graphics < > redirection.
 */
#if defined(NT) && WildCards

#include "../h/filepat.h"

static char *dup_win32_argv(const char *p)
{
   char *q = strdup(p);

   if (q == NULL) {
      fprintf(stderr, "unicon_win32_cmdline_to_argv: out of memory\n");
      exit(EXIT_FAILURE);
   }
   return q;
}

static void argv_grow(char ***avp, size_t n)
{
   char **p = realloc(*avp, n * sizeof(char *));

   if (p == NULL) {
      fprintf(stderr, "unicon_win32_cmdline_to_argv: out of memory\n");
      exit(EXIT_FAILURE);
   }
   *avp = p;
}

int unicon_win32_cmdline_to_argv(char *s, char ***avp, int dequote)
{
   char tmp[MaxPath];
   char *t = dup_win32_argv(s);
   char *t2 = t;
   int rv = 0;

   *avp = NULL;
   argv_grow(avp, 2);
   (*avp)[rv] = NULL;

   while (*t2) {
      while (*t2 && isspace((unsigned char)*t2))
         t2++;
      switch (*t2) {
      case '\0':
         break;
      case '"': {
         char *t3, c = '\0';

         if (dequote)
            t3 = ++t2;
         else
            t3 = t2++;
         while (*t2 && (*t2 != '"'))
            t2++;
         if (*t2 && !dequote)
            t2++;
         if ((c = *t2))
            *t2++ = '\0';
         argv_grow(avp, (size_t)rv + 2);
         (*avp)[rv++] = dup_win32_argv(t3);
         (*avp)[rv] = NULL;
         if (!dequote && c)
            *--t2 = c;
         break;
      }
      default: {
         FINDDATA_T fd;
         char *t3 = t2;

         while (*t2 && !isspace((unsigned char)*t2))
            t2++;
         if (*t2)
            *t2++ = '\0';
         strcpy(tmp, t3);

         if (!strcmp(tmp, ">") || !FINDFIRST(tmp, &fd)) {
            argv_grow(avp, (size_t)rv + 2);
            (*avp)[rv++] = dup_win32_argv(t3);
            (*avp)[rv] = NULL;
         } else {
            char dir[MaxPath];
            int end;

            strcpy(dir, t3);
            do {
               end = (int)strlen(dir) - 1;
               while (end >= 0 && dir[end] != '\\' && dir[end] != '/' &&
                      dir[end] != ':') {
                  dir[end] = '\0';
                  end--;
               }
               strcat(dir, FILENAME(&fd));
               argv_grow(avp, (size_t)rv + 2);
               (*avp)[rv++] = dup_win32_argv(dir);
               (*avp)[rv] = NULL;
            } while (FINDNEXT(&fd));
            FINDCLOSE(&fd);
         }
         break;
      }
      }
   }
   free(t);
   return rv;
}

void unicon_win32_argv_free(int argc, char **argv)
{
   int i;

   if (argv == NULL)
      return;
   for (i = 0; i < argc; i++)
      free(argv[i]);
   free(argv);
}

#else                                   /* !(NT && WildCards) */

int unicon_win32_cmdline_to_argv(char *s, char ***avp, int dequote)
{
   (void)s;
   (void)dequote;
   *avp = NULL;
   return -1;
}

void unicon_win32_argv_free(int argc, char **argv)
{
   int i;

   (void)argc;
   if (argv == NULL)
      return;
   for (i = 0; i < argc; i++)
      free(argv[i]);
   free(argv);
}

#endif                                  /* NT && WildCards */
