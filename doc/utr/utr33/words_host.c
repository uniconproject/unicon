#include <stdio.h>
#include "words.h"

int main(void)
{
   const char *s = "The quick brown fox jumps over the lazy dog";

   printf("%ld words, longest \"%s\", mean length %.2f\n",
          count(s), longest(s), mean_length(s));
   mean_length("");
   printf("empty text: %s\n", unicon_status() == UNICON_FAIL ?
          "mean_length failed" : "?");
   return 0;
}
