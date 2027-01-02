srcdir ?= .
#
# uhelp tests
#
# The tests build a help tree from the small source tree in src/ and ask
# uhelp for pages, topics and searches, mostly through uhelp --get.
#

include $(srcdir)/../Makedefs

# The uhelp that goes with $(UC), as for the ulsp tests
UHELP?=$(if $(findstring /,$(firstword $(UC))),$(dir $(firstword $(UC)))uhelp,uhelp)
UNICON?=$(firstword $(UC))
export UHELP UNICON

TARGETS=$(filter-out uhtest,$(patsubst %.icn,%,$(notdir $(wildcard $(srcdir)/*.icn))))
SKIP=
IGNORE=
# The tests run uhelp by a /-separated path through a POSIX shell; serve
# and browser also stop it with a signal, and browser stands in for
# xdg-open with a shell script
WINSKIP=$(TARGETS)

# Do the tests
Test: DoTest

$(TARGETS): uhtest.u

include $(srcdir)/../Makefile.test

uhtest.u: uhtest.icn
	@$(UCI) -c -s $<
