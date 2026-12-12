TOPDIR = ../..
# icont translates each file on its own: no class database is shared.
UNI_PARALLEL=1
UNICON_TOP_BUILDDIR ?= $(TOPDIR)
include $(UNICON_TOP_BUILDDIR)/Makedefs.uni

TARGETS=$(patsubst %.icn,%.u,$(wildcard *.icn))

IC=../../bin/$(UNICONT)

UFLAGS= -usc

all:$(TARGETS)
	@$(CP) *.u ../lib/

%.u: %.icn
	@echo $<
	@LPATH="../incl ../gincl ../mincl" $(IC) $(UFLAGS) $<

clean Clean:
	rm -f *.u
