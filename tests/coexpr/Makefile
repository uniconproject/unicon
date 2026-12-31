srcdir ?= .
#  Makefile for testing Unicon coexpressions

BIN=../../bin
include $(srcdir)/../Makedefs

#
# for verbose progress, run as:
# $(MAKE) verbose
# or
# Verbose=1 $(MAKE) -e [target ...]
#

#TARGETS=$(patsubst %.icn,%,$(notdir $(wildcard $(srcdir)/*.icn)))
#IGNORE=$(COTST)
# ^ skipped.
TARGETS= moveco co colevel cobench stressCo stressCollectCo

# Do the tests
Test: DoTest

Uniconc :
	Verbose=1 UC="$(UCC)" $(MAKE) -e Test


include $(srcdir)/../Makefile.test

#icont Icont Test-icont :
#	SKIP=stressCollectCo IC=$(BIN)/icont sh Test-icon $(COTST)

icont Icont :
	SKIP=stressCollectCo UC="$(BIN)/icont" $(MAKE) -e Test

iconc Iconc :
	SKIP=stressCollectCo Verbose=1 UC="$(BIN)/iconc" $(MAKE) -e Test

Verbose verbose:
	Verbose=1 $(MAKE) -e
