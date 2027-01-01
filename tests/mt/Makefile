srcdir ?= .
#  Makefile for testing Icon multiple programs

include $(srcdir)/../Makedefs

CON=$(shell $(UC) -features | grep -o "multiple programs")
EVM=$(shell $(UC) -features | grep -o "event monitoring")
THR=$(shell $(UC) -features | grep -o "concurrent threads")
MTTST=level load loaderr loadglobal loadgc loadgc2 loadgc3 loadcache loadheap loadthr loadfield source evself evmon evexit evconv evmore evgen evop errexit

# evmon needs event monitoring as well
ifneq ($(EVM),event monitoring)
SKIP+=evmon evexit evconv evmore evgen evop
endif

ifneq ($(THR),concurrent threads)
SKIP+=loadthr
endif

# make sure we have mulitple programs, otherwise skip...
ifeq ($(CON),multiple programs)
TARGETS=$(MTTST)
else
skip:
	@echo "\nMultiple programs are not available in this build"
	@echo "SKIP: multiple programs test\n"

TARGETS=skip
endif


# Do the tests
Test: DoTest
	@rm -f a a.*

level : level_tp

level_tp : level_tp.icn
	@rm -f level_tp
	@$(UC) $(UFLAGS) $<

evmon : evmon_tp

evmon_tp : evmon_tp.icn
	@rm -f evmon_tp
	@$(UC) $(UFLAGS) $<

evexit : evexit_tp

evexit_tp : evexit_tp.icn
	@rm -f evexit_tp
	@$(UC) $(UFLAGS) $<

loadgc2 : loadgc2_tp

loadgc2_tp : loadgc2_tp.icn
	@rm -f loadgc2_tp
	@$(UC) $(UFLAGS) $<

loadgc3 : loadgc3_tp

loadgc3_tp : loadgc3_tp.icn
	@rm -f loadgc3_tp
	@$(UC) $(UFLAGS) $<

loadheap : loadheap_tp

loadheap_tp : loadheap_tp.icn
	@rm -f loadheap_tp
	@$(UC) $(UFLAGS) $<

loadthr : loadthr_tp

loadthr_tp : loadthr_tp.icn
	@rm -f loadthr_tp
	@$(UC) $(UFLAGS) $<

loadcache : loadcache_tp

loadcache_tp : loadcache_tp.icn
	@rm -f loadcache_tp
	@$(UC) $(UFLAGS) $<

# Small regions, for collections during load().
loadgc2: TEST_ENV := BLKSIZE=20000 STRSIZE=20000

# It loads many programs, whose regions stay.
loadgc3: TEST_ENV := BLKSIZE=200000 STRSIZE=200000

# Small regions, for collections while the programs run.
loadthr: TEST_ENV := BLKSIZE=200000 STRSIZE=200000

# A heap that is full after a few hundred values.
loadheap: TEST_ENV := BLKSIZE=65536 STRSIZE=65536

source : source_tp

source_tp : source_tp.icn
	@rm -f source_tp
	@$(UC) $(UFLAGS) $<

evconv : evconv_tp

evconv_tp : evconv_tp.icn
	@rm -f evconv_tp
	@$(UC) $(UFLAGS) $<

evmore : evmore_tp

evmore_tp : evmore_tp.icn
	@rm -f evmore_tp
	@$(UC) $(UFLAGS) $<

evgen : evgen_tp

evgen_tp : evgen_tp.icn
	@rm -f evgen_tp
	@$(UC) $(UFLAGS) $<

evop : evop_tp

evop_tp : evop_tp.icn
	@rm -f evop_tp
	@$(UC) $(UFLAGS) $<

errexit : errexit_tp

errexit_tp : errexit_tp.icn
	@rm -f errexit_tp
	@$(UC) $(UFLAGS) $<

loadfield : loadfield_tp

loadfield_tp : loadfield_tp.icn
	@rm -f loadfield_tp
	@$(UC) $(UFLAGS) $<

Clean :  Pure

clean :  pure

include $(srcdir)/../Makefile.test

Pure :
	rm -f *.diff $(TARGETS) $(MTTST) a a.* lg lg.* lgc lgc.* level level_tp evmon evmon_tp evexit evexit_tp source source_tp evself evconv evconv_tp evmore evmore_tp evgen evgen_tp evop evop_tp errexit errexit_tp loadfield loadfield_tp loadgc2 loadgc2_tp loadgc2.tmp loadgc3 loadgc3_tp loadgc3.tmp loadcache loadcache_tp loadheap loadheap_tp loadthr loadthr_tp *.out load local/*.out
# still clean if no multiple programs

pure :
	@rm -f *.diff $(TARGETS) $(MTTST) a a.* lg lg.* lgc lgc.* level level_tp evmon evmon_tp evexit evexit_tp source source_tp evself evconv evconv_tp evmore evmore_tp evgen evgen_tp evop evop_tp errexit errexit_tp loadfield loadfield_tp loadgc2 loadgc2_tp loadgc2.tmp loadgc3 loadgc3_tp loadgc3.tmp loadcache loadcache_tp loadheap loadheap_tp loadthr loadthr_tp *.out load local/*.out
