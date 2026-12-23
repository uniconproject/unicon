#include <stdio.h>
#include "unicon.h"

int main(void)
{
   const char *words[] = { "red", "green", "red", "blue", "red", "green" };
   unicon_value items[6], list, result = NULL, pair, w, n, bad, e;
   unicon_program prog;
   long long i, count;
   int k;

   if ((prog = unicon_load("tally")) == NULL) {
      fprintf(stderr, "cannot load: %s\n", unicon_errortext());
      return 1;
      }
   unicon_value tally = unicon_proc(prog, "tally");

   for (k = 0; k < 6; k++)
      items[k] = unicon_string(words[k]);
   list = unicon_list(items, 6);
   for (k = 0; k < 6; k++)
      unicon_release(items[k]);

   if (unicon_call(tally, &list, 1, &result) == UNICON_OK) {
      for (i = 1; i <= unicon_size(result); i++) {
         pair = unicon_index(result, i);
         w = unicon_index(pair, 1);
         n = unicon_index(pair, 2);
         unicon_getint(n, &count);
         printf("%s %lld\n", unicon_getstring(w, NULL), count);
         unicon_release(w);
         unicon_release(n);
         unicon_release(pair);
         }
      unicon_release(result);
      }
   unicon_release(list);

   bad = unicon_null();
   if (unicon_call(tally, &bad, 1, NULL) == UNICON_ERROR) {
      e = unicon_errorvalue();
      printf("error %d: %s; offending value %s\n", unicon_errornumber(),
             unicon_errortext(), e ? unicon_image(e) : "none");
      unicon_release(e);
      }
   unicon_release(bad);
   unicon_release(tally);
   return 0;
}
