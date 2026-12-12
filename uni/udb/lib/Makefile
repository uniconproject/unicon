#
# The src level makefile for utop program
# By:     Ziad AL-Sharif
# Date:   June 20, 2008
# e-mail: zsharif@gmail.com
#
BASE=../../..
UNICON_TOP_BUILDDIR ?= $(BASE)
include $(UNICON_TOP_BUILDDIR)/Makedefs.uni

CFLAGS     = $(UFLAGS) -c
LDFLAGS    = -u
STANDALONE = -DStandAlone

SRC    = listener.icn memory.icn structaliases.icn structusage.icn \
         looptime.icn proctime.icn procprofile.icn varprofile.icn \
         deadvar.icn failedloop.icn failedsubscript.icn typechange.icn\
         counter_deref.icn counter_pcall.icn counter_line.icn counter_syntax.icn \
         memory_alloc.icn
UFILES = listener.u memory.u structaliases.u structusage.u \
         looptime.u proctime.u procprofile.u varprofile.u \
         deadvar.u failedloop.u failedsubscript.u typechange.u \
         counter_deref.u counter_pcall.u counter_line.u counter_syntax.u \
         memory_alloc.u
Tools  = memory structaliases structusage \
         looptime proctime procprofile varprofile \
         deadvar failedloop failedsubscript typechange \
         counter_deref counter_pcall counter_line counter_syntax \
         memory_alloc

lib: $(UFILES)


tools: listener.u $(Tools)
	$(CP) $(Tools) ../../../bin

$(Tools): %: %.icn listener.u
	$(UC) $(UFLAGS) $(STANDALONE) $(LDFLAGS) -o $@ $<

# What each ucode needs before it is translated, from unicon -MM
deps.mk: $(SRC)
	$(UC) -MM -o $@ $^
ifeq ($(filter clean Clean Pure,$(MAKECMDGOALS)),)
-include deps.mk
endif

%.u: %.icn
	$(UC) $(CFLAGS) $<

clean:
	-$(RM) *.u deps.mk *.pag *.dir *.db *~ *.ps *.exe $(Tools)

cleantools:
	@for i in $(Tools) ; do\
		($(RM) ../../../bin/$$i; );\
		($(RM) $$i; );\
	done

