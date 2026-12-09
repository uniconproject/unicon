#include "icall.h"

/* C names, so that the runtime finds init() when the $C is C++ */
#ifdef __cplusplus
extern "C" {
#endif

rtentryvector rtfuncs;

static int is_inited;


RTEX int init(rtentryvector *rtev)
{
  if(!is_inited) {
    is_inited = 1;
    rtfuncs = *rtev;
    return 1;
    }
  return 0;
}
RTEX int destroy()
{
  return 0;
}

#ifdef __cplusplus
}
#endif
