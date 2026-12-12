/* stats.h -- the functions of stats.c */
#define STATS_MAX 1024
enum stats_scale { STATS_UNIT = 1, STATS_PERCENT = 100 };
double mean(const double v[], int n);
void normalize(double v[], int n);
