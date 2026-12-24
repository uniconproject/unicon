/*
 * Runs the icode file named by the first argument the way iconx does:
 * main() is called with the remaining arguments in a list, and the
 * process ends with the program's exit status.  With this program as
 * $ICONX, a test suite runs through libunicon, for instance one built
 * for another system and run under an emulator.
 */
#include <stdio.h>
#include <stdlib.h>
#include "unicon.h"

/*
 * The run-time system has a function of this name too.  libunicon.a
 * keeps it to itself, so this one is used here, and the other there.
 */
int syserr(const char *what, const char *why)
{
   fprintf(stderr, "%s: %s\n", what, why);
   return 2;
}

int main(int argc, char **argv)
{
   unicon_options opts = {0};
   unicon_program prog;
   unicon_value *items, args, r = NULL;
   int i, st;

   if (argc < 2) {
      fprintf(stderr, "usage: %s icodefile [arguments]\n", argv[0]);
      return 2;
      }
   opts.signals = 1;
   opts.progname = argv[1];
   if (unicon_init(&opts) != UNICON_OK)
      return syserr("unicon_init failed", unicon_errortext());
   if (!(prog = unicon_load(argv[1])))
      return syserr(argv[1], unicon_errortext());
   items = malloc((argc - 1) * sizeof(unicon_value));
   for (i = 2; i < argc; i++)
      items[i - 2] = unicon_string(argv[i]);
   args = unicon_list(items, argc - 2);
   st = unicon_call(unicon_proc(prog, "main"), &args, 1, &r);
   fflush(stderr);
   switch (st) {
      case UNICON_EXIT:  return unicon_exitstatus();
      case UNICON_ERROR: return 1;
      default:           return 0;
      }
}
