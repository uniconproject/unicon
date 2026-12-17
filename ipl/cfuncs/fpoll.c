/*
############################################################################
#
#	File:     fpoll.c
#
#	Subject:  Function to poll file for input
#
#	Author:   Gregg M. Townsend
#
#	Date:     June 9, 2001
#
############################################################################
#
#   This file is in the public domain.
#
############################################################################
#
#  fpoll(f, msec) waits until data is available for input from file f,
#  and then returns.  It also returns when end-of-file is reached.
#  If msec is specified, and no data is available after waiting that
#  many milliseconds, then fpoll fails.  If msec is omitted, fpoll
#  waits indefinitely.
#
############################################################################
#
#  Requires:  UNIX, dynamic loading
#
############################################################################
*/

#define _POSIX_SOURCE

#include <stdio.h>
#include <sys/types.h>
#include <sys/time.h>

#include "icall.h"

#ifdef __HAIKU__
/*
 * Public stdio.h leaves struct _IO_FILE incomplete. The leading fields
 * are the glibc libio layout Haiku still uses, so the unread range is
 * _IO_read_ptr .. _IO_read_end, as on Linux.
 */
struct _IO_FILE {
   int _flags;
   char *_IO_read_ptr;
   char *_IO_read_end;
};
#endif                                  /* __HAIKU__ */

#ifdef __ANDROID__
size_t __freadahead(FILE *) __attribute__((weak));
#endif                                  /* __ANDROID__ */

int fpoll(int argc, descriptor *argv)	/*: await data from file */
   {
   FILE *f;
   int msec, r;
   fd_set fds;
   struct timeval tv, *tvp;

   /* check arguments */
   if (argc < 1)
      Error(105);
   if ((IconType(argv[1]) != 'f') || (FileStat(argv[1]) & Fs_Window))
      ArgError(1, 105);
   if (!(FileStat(argv[1]) & Fs_Read))
      ArgError(1, 212);
   f = FileVal(argv[1]);

   if (argc < 2)
      msec = -1;
   else {
      ArgInteger(2);
      msec = IntegerVal(argv[2]);
      }

   /* check for data already in buffer */
   /* there's no legal way to do this in C; we cheat */
   /* cheating leads to portability issues, skip this on MUSL/ALPINE */

#ifdef __MUSL__
      /*FIXME: this is always defined */
      /* insert your implementation here */
#elif defined(__ANDROID__)
   /* FILE is opaque in Android's C library; __freadahead() exists from
    * API level 34, and a weak reference uses it where the device has it */
   if (__freadahead && __freadahead(f) > 0)
      RetArg(1);
#elif __linux
   if (f->_IO_read_ptr < f->_IO_read_end)
      RetArg(1);
#elif __bsdi__ || __FreeBSD__ || __NetBSD__ || __APPLE__
   if (f->_r > 0)
      RetArg(1);
#elif __sun
   /* insert your implementation here */
#elif __OpenBSD__
#include <stdio_ext.h>
   if (__freadahead(f) > 0)
      RetArg(1);
#elif defined(__HAIKU__)
   if (f->_IO_read_ptr < f->_IO_read_end)
      RetArg(1);
#else
   if (f->_cnt > 0)
      RetArg(1);
#endif

   /* set up select(2) structure */
   FD_ZERO(&fds);			/* clear file bits */
   FD_SET(fileno(f), &fds);		/* set bit of interest */

   /* set up timeout and pointer */
   if (msec < 0)
      tvp = NULL;
   else {
      tv.tv_sec = msec / 1000;
      tv.tv_usec = (msec % 1000) * 1000;
      tvp = &tv;
      }

   /* poll the file using select(2) */
   r = select(fileno(f) + 1, &fds, (fd_set*)NULL, (fd_set*)NULL, tvp);

   if (r > 0)
      RetArg(1);			/* success */
   else if (r == 0)			
      Fail;				/* timeout */
   else
      ArgError(1, 214);			/* I/O error */

}
