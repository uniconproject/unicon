#
# UDB's Temporal Assertion Support
# Ziad Al-Sharif
# zsharif@gmail.com
# June 2009
#
BASE=../../..
UNICON_TOP_BUILDDIR ?= $(BASE)
include $(UNICON_TOP_BUILDDIR)/Makedefs.uni

CFLAGS     = $(UFLAGS) -c

UFILES  = atomic_agent.u temporals.u
SRC     = atomic_agent.icn temporals.icn

all: $(UFILES)

# What each ucode needs before it is translated, from unicon -MM
deps.mk: $(SRC)
	$(UC) -MM -o $@ $^
ifeq ($(filter clean Clean Pure,$(MAKECMDGOALS)),)
-include deps.mk
endif

%.u: %.icn
	$(UC) $(CFLAGS) $<

clean:
	-rm *.u deps.mk *.pag *.dir *.db *~
