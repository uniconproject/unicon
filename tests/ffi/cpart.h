/* The functions of cpart.c that cinclude.icn calls. */
#ifndef CPART_H
#define CPART_H
#define PART_LIMIT 100
#define PART_MASK 0xff
#define PART_NAME "cpart"
#define PART_RATE (-2.5)
#define PART_TOP PART_LIMIT
#define PART_SUM (PART_LIMIT + 1)
#define PART_SQUARE(x) ((x) * (x))
#ifdef PART_EXTRA
#define PART_EXTRA_LIMIT 7
#endif
enum part_mode { PART_OFF, PART_ON, PART_AUTO = 10, PART_NEXT };
#ifdef __cplusplus
extern "C" {
#endif
extern int part_add(int a, int b);
double part_scale(double x) __attribute__((const));
int (*part_hook)(int);
int (*part_hookfn(void))(int);
#ifdef __cplusplus
}
#endif
#endif
