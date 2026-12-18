/*
 * A C function in the loadfunc convention that calls the program back
 * through the C interface: nested(name, x) calls the procedure name
 * with x and returns the outcome of that call.
 */
#include "icall.h"
#include "unicon.h"

int nested(int argc, descriptor *argv)
{
   unicon_value p, a;
   int st;

   ArgString(1);
   ArgInteger(2);
   p = unicon_proc(NULL, StringVal(argv[1]));
   a = unicon_int(IntegerVal(argv[2]));
   st = unicon_call(p, &a, 1, NULL);
   unicon_release(a);
   unicon_release(p);
   RetInteger(st);
}

/*
 * ilist() returns the list [1, 2, 3], made by mkIlist().
 */
int ilist(int argc, descriptor *argv)
{
   int a[3] = {1, 2, 3};
   RetList(mkIlist(a, 3));
}
