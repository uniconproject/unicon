srcdir ?= .
#
# lib test
#


include $(srcdir)/../Makedefs

# The uscribe that goes with $(UC): ../../bin/uscribe for ../../bin/unicon,
# and the installed one when UC is an installed unicon found on the PATH.
USCRIBE?=$(if $(findstring /,$(firstword $(UC))),$(dir $(firstword $(UC)))uscribe,uscribe)
export USCRIBE

TARGETS=$(patsubst %.icn,%,$(notdir $(wildcard $(srcdir)/*.icn)))
SKIP=
# httpclient and httppost run their server in a thread.
UCFEAT := $(shell $(UC) -features 2>/dev/null)
ifeq ($(findstring concurrent threads,$(UCFEAT)),)
SKIP += httpclient httppost
endif
IGNORE=

# iconc loses the method when Time's initially applies set_fields ! a
# (a method reached only through self.m ! list).
CSKIP=timetests

# Do the tests
Test: DoTest

include $(srcdir)/../Makefile.test
