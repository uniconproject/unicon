#  Makefile for testing Icon multiple programs

include ../Makedefs

CON=$(shell $(UC) -features | grep -o "multiple programs")
EVM=$(shell $(UC) -features | grep -o "event monitoring")
MTTST=level load loaderr loadglobal evmon

# evmon needs event monitoring as well
ifneq ($(EVM),event monitoring)
SKIP=evmon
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
	@$(UC) $(UFLAGS) level_tp

evmon : evmon_tp

evmon_tp : evmon_tp.icn
	@rm -f evmon_tp
	@$(UC) $(UFLAGS) evmon_tp

Clean :  Pure

clean :  pure

include ../Makefile.test

Pure :
	rm -f *.diff $(TARGETS) $(MTTST) a a.* lg lg.* level level_tp evmon evmon_tp *.out load local/*.out
# still clean if no multiple programs

pure :
	@rm -f *.diff $(TARGETS) $(MTTST) a a.* lg lg.* level level_tp evmon evmon_tp *.out load local/*.out
