BASE=../..
UNICON_TOP_BUILDDIR ?= $(BASE)
include $(UNICON_TOP_BUILDDIR)/Makedefs.uni

EXEs    = udb
DEL     = -rm
CLEAN   = clean
cflags  = $(UFLAGS) -c 
ldflags = -u

.PHONY: all
#
# Add dependency on system include "evdefs.icn" because it is really sad
# if udb gets broken.
#
EVD     = ../../ipl/mincl/evdefs.icn

SRC       = udb.icn icode.icn srcfile.icn state.icn \
            agent.icn internals.icn externals.icn \
            breakpoint.icn watchpoint.icn stepping.icn stack.icn data.icn \
            trace.icn \
            evaluator.icn session.icn adapter.icn console.icn defaults.icn help.icn \
	    coexp.icn symtab.icn system.icn exparser.icn dap_message.icn

UFILES    = udb.u icode.u srcfile.u state.u \
            agent.u internals.u externals.u \
            breakpoint.u watchpoint.u stepping.u stack.u data.u \
            trace.u  \
            evaluator.u session.u adapter.u console.u help.u coexp.u symtab.u system.u exparser.u \
				dap_message.u

LIB       = lib
LIBRARY   = $(LIB)/listener.u      $(LIB)/memory.u     $(LIB)/structaliases.u \
            $(LIB)/structusage.u   $(LIB)/looptime.u   $(LIB)/proctime.u \
            $(LIB)/procprofile.u   $(LIB)/varprofile.u $(LIB)/deadvar.u \
            $(LIB)/failedloop.u    $(LIB)/failedsubscript.u\
            $(LIB)/typechange.u \
            $(LIB)/counter_deref.u       $(LIB)/counter_pcall.u \
            $(LIB)/counter_line.u  $(LIB)/counter_syntax.u

DTA        = dta
DTA_UFILES = $(DTA)/atomic_agent.u $(DTA)/temporals.u


all: Libfiles Assertions $(EXEs)


Libfiles:
	cd $(LIB); $(MAKE)

Assertions:
	cd $(DTA); $(MAKE)

tools:
	cd $(LIB); $(MAKE) tools

udb: $(UFILES) $(LIBRARY) $(DTA_UFILES)
	$(UC) $(ldflags) $(LIBRARY) $(DTA_UFILES) $(UFILES) -o udb
	$(CP) udb$(EXE) ../../bin

# What each ucode needs before it is translated, from unicon -MM
deps.mk: $(SRC)
	$(UC) -MM -o $@ $^
ifeq ($(filter clean Clean Pure,$(MAKECMDGOALS)),)
-include deps.mk
endif

%.u: %.icn
	$(UC) $(cflags) $<

# unicon -MM leaves out evdefs.icn, which is found on LPATH
evaluator.u state.u breakpoint.u watchpoint.u trace.u internals.u: $(EVD)

print:
	enscript -1 -b " " $(SRC) -o udb.ps

zip:
	zip -r udb.zip ../udb

Pure: Clean

Clean: clean

clean:
	$(DEL) *.u deps.mk
	$(DEL) $(EXEs) 
	$(DEL) *.exe
	$(DEL) *.dir
	$(DEL) *.pag
	$(DEL) *.db
	$(DEL) *~
	cd $(LIB); $(MAKE) clean
	cd $(DTA); $(MAKE) clean
	$(DEL) ../../bin/$(EXEs)
	cd lib; $(MAKE) clean

cleantools:
	cd $(LIB); $(MAKE) cleantools
