#include "stats.h"

static double total(const double v[], int n)
{
   double s = 0;
   int i;
   for (i = 0; i < n; i++) s += v[i];
   return s;
}

double mean(const double v[], int n) { return n > 0 ? total(v, n) / n : 0; }

/* scale v so that its elements add up to 1 */
void normalize(double v[], int n)
{
   double s = total(v, n);
   int i;
   for (i = 0; s != 0 && i < n; i++) v[i] /= s;
}
