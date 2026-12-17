
/*
 * posix.h - includes for posix interface
 */

/*
 * Copyright 1997 Shamim Mohamed.
 *
 * Modification and redistribution is permitted as long as this (and any
 * other) copyright notices are kept intact.
 */

#if UNIX
#include <sys/wait.h>
#include <sys/types.h>
#include <sys/stat.h>
#include <time.h>
#include <dirent.h>
#include <glob.h>
/*
 * wordexp(3) expands a wildcard file name for open() the way the shell
 * does, without running commands.  Where there is none, glob(3) is used.
 */
#if defined(__OpenBSD__) || defined(__ANDROID__) || defined(__HAIKU__)
   #define NoWordExp 1
#else
   #include <wordexp.h>
#endif
#include <unistd.h>
#include <utime.h>
#include <sys/resource.h>

#include <fcntl.h>
#include <sys/socket.h>
#include <sys/un.h>
/*
 * sys.h sets __APPLE_USE_RFC_3542 before any include that can pull in
 * netinet/in.h.  The names are still requested here in case this header
 * is used on its own.
 */
#if defined(__APPLE__) && !defined(__APPLE_USE_RFC_3542)
#define __APPLE_USE_RFC_3542
#endif
#include <netinet/in.h>
#include <arpa/inet.h>
#include <netdb.h>
#include <net/if.h>
#include <ifaddrs.h>
#include <pwd.h>
#include <grp.h>

#ifdef __ANDROID__
/*
 * Android's tmpfile() uses a directory that apps cannot write to;
 * mstmpfile() (rsys.r) creates the file in $TMPDIR instead.
 */
#define tmpfile mstmpfile
FILE *mstmpfile();
#endif                                  /* __ANDROID__ */
#endif                                  /* UNIX */


#ifdef NT

#include <string.h>   /* _stricmp (fxposix.ri getpw), strlen in String() etc. */
#include<ws2tcpip.h>
#include <iphlpapi.h>                   /* if_nametoindex for iface= */

#include <sys/timeb.h>
#include <sys/locking.h>
#include <sys/types.h>
#include <sys/stat.h>
#include <sys/utime.h>
#include <fcntl.h>
#include <io.h>
#include <time.h>
#include <process.h>
#define NAME_MAX FILENAME_MAX
#ifdef PATH_MAX
#undef PATH_MAX
#endif                                          /* PATH_MAX */
#define PATH_MAX FILENAME_MAX
#define MAXHOSTNAMELEN          256
#else                                   /* NT */
#ifndef NAME_MAX
#define NAME_MAX _POSIX_NAME_MAX
#endif                                  /* not defined NAME_MAX */
#define SOCKET int
#endif                                  /* NT */

#if defined(SUN) || defined(HP) || defined(IRIS4D)
#include <sys/file.h>

extern int sys_nerr;
extern char *sys_errlist[];

#ifndef UX10
#ifndef NAME_MAX
#define NAME_MAX 1024
#endif                                  /* NAME_MAX */
#endif


#ifdef SYSV
#define bcopy(a, b, n) memcopy(b, a, n)
#endif
#endif                                  /* SUN || HP */

#ifdef HP
#define FASYNC O_SYNC
#endif

#if defined(BSD) || defined(HP) || defined(BSD_4_4_LITE)
#include <sys/param.h>
#endif

#if (defined(BSD) || defined(BSD_4_4_LITE)) && !defined(MacOS)
#define Setpgrp() setpgrp(0, 0)
#else
#define Setpgrp() setpgrp()
#endif

extern stringint signalnames[];

/*
 * Socket transport type for open()/sock_connect()/sock_listen().
 * Orthogonal to listener role (Fs_Listen / Fs_Append).
 */
#define SOCK_T_STREAM 0                 /* TCP */
#define SOCK_T_DGRAM  1                 /* UDP */
#define SOCK_T_RAW    2                 /* SOCK_RAW */

#ifdef IRIS4D
#include <limits.h>
#include <sys/param.h>
#endif                                  /* IRIS4D */

#ifdef NT
extern WORD wVersionRequested;
extern WSADATA wsaData;
extern int werr;
extern int WINSOCK_INITIAL;
#endif                                  /* NT */
