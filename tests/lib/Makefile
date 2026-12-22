srcdir ?= .
#
# lib test
#


include $(srcdir)/../Makedefs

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
