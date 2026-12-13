TOPDIR = ../..
# icont translates each file on its own: no class database is shared.
UNI_PARALLEL=1
UNICON_TOP_BUILDDIR ?= $(TOPDIR)
include $(UNICON_TOP_BUILDDIR)/Makedefs.uni

TARGETS=$(patsubst %.icn,%.u,$(notdir $(wildcard $(srcdir)/*.icn)))

IC=../../bin/$(UNICONT)

UFLAGS= -usc -N

all:$(TARGETS)
	@$(CP) *.u ../lib/

%.u: %.icn
	@echo $<
	@LPATH="$(srcdir)/../incl $(srcdir)/../gincl $(srcdir)/../mincl" $(IC) $(UFLAGS) $<

clean Clean:
	rm -f *.u
