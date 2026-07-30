srcdir ?= .

include $(srcdir)/../Makedefs

# Concurrent threads: FxPtTest / list_test use testing::tester (mutex).
CON=$(shell $(UC) -features 2>/dev/null | grep -o "concurrent threads")

# Not part of `make Test` here. Manual: `make tester.u`, then
#   $(UC) -s ovld.icn && ./ovld
#   $(UC) -s FxPtTest_OVLD.icn && ./FxPtTest_OVLD
MANUAL_ONLY := ovld FxPtTest_OVLD
TARGETS=$(filter-out $(MANUAL_ONLY),$(patsubst %.icn,%,$(notdir $(wildcard $(srcdir)/*.icn))))

SKIP=
UCFEAT := $(shell $(UC) -features 2>/dev/null)

ifneq ($(CON),concurrent threads)
SKIP += FxPtTest list_test
endif

# nettopo: package net topology; needs Network namespaces + privileges/userns.
ifneq ($(UCFEAT),)
ifeq ($(findstring Network namespaces,$(UCFEAT)),)
SKIP += nettopo
endif
endif

WINSKIP=nettopo
BSDSKIP=nettopo
MACOSSKIP=nettopo

Test: DoTest

include $(srcdir)/../Makefile.test

# Precompiled package for import testing (list_test, FxPtTest).
tester.u: $(DATA)/tester.icn
	@$(UCI) -s -u -c $^

list_test FxPtTest: | tester.u

# Package whose class pkgsuper.icn and pkgimport2.icn inherit from.
superpkg.u: $(DATA)/superpkg.icn
	@$(UCI) -s -u -c $^

pkgsuper pkgimport2: | superpkg.u

# The view comes in a file translated before the one that includes A.
viewinc: UFLAGS += -o viewinc $(DATA)/viewuse.icn
