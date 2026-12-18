/*
 * A C function in the loadfunc convention, which calls the run-time
 * system by name: shout(s) returns s in upper case.
 */
#include <ctype.h>
#include "icall.h"

int shout(int argc, descriptor *argv)
{
   char *s, *t;
   word i, n;

   ArgString(1);
   n = StringLen(argv[1]);
   if ((t = alcstr(NULL, n)) == NULL)
      Error(307);
   s = StringAddr(argv[1]);        /* after alcstr, which may collect */
   for (i = 0; i < n; i++)
      t[i] = toupper((unsigned char)s[i]);
   RetAlcString(t, n);
}
