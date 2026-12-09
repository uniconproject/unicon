/* C for cinclude.icn, read through $include "ccode.c". */
#include <math.h>
#include "chelper.h"

static int helper(int n) { return 3 * n; }

int tripled(int n) { return helper(n); }

double hypot2(double x, double y) { return sqrt(x * x + y * y); }

int half_dozen2(void) { return HALF_DOZEN; }

int nvals(int argc, descriptor argv[]) { RetInteger(argc); }

int slow_twice(int n) { return 2 * n; }
