/* Built with cinclude.icn through $include "cpart.h". */
#include "cpart.h"

int part_add(int a, int b) { return a + b; }
double part_scale(double x) { return 2 * x; }
int part_hidden(void) { return 1; }
int (*part_hook)(int);
int (*part_hookfn(void))(int) { return part_hook; }
