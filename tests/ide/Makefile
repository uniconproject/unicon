srcdir ?= .
#
# ide test
#
# Tests of the parts of ui, the Unicon IDE, that draw nothing. They are
# translated here from their sources in uni/ide, so the suite needs
# neither graphics nor the IDE to be built.
#

include $(srcdir)/../Makedefs

IDESRC=$(srcdir)/../../uni/ide
# what the tests link from uni/ide
IDEPARTS=autoindent bufferio recovery hilite pattern codetext childproc tryeval session linediff folder gitstatus chartext bidi project templates termscreen

TARGETS=$(patsubst %.icn,%,$(notdir $(wildcard $(srcdir)/*.icn)))
SKIP=
IGNORE=
# process runs programs of UNIX and sends signals, and try stops one
WINSKIP=process try

# iconc links the parts from their sources
ifneq ($(UNICONC),)
UC_ENV := LPATH="$(abspath $(IDESRC))"
endif

# Do the tests
Test: DoTest

$(TARGETS): $(IDEPARTS:%=%.u)

include $(srcdir)/../Makefile.test

$(IDEPARTS:%=%.u): %.u: $(IDESRC)/%.icn
	@$(UCI) -c -s $<
