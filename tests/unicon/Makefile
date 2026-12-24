srcdir ?= .

include $(srcdir)/../Makedefs

# Concurrent threads: FxPtTest / list_test use testing::tester (mutex).
CON=$(shell $(UC) -features 2>/dev/null | grep -o "concurrent threads")

# Not part of `make Test` here. Manual: `make tester.u`, then
#   $(UC) -s ovld.icn && ./ovld
#   $(UC) -s FxPtTest_OVLD.icn && ./FxPtTest_OVLD
MANUAL_ONLY := ovld FxPtTest_OVLD
TARGETS=$(filter-out $(MANUAL_ONLY),$(patsubst %.icn,%,$(notdir $(wildcard $(srcdir)/*.icn))))

UCFEAT := $(shell $(UC) -features 2>/dev/null)

ifneq ($(CON),concurrent threads)
SKIP += FxPtTest list_test
endif

Test: DoTest

include $(srcdir)/../Makefile.test

# Precompiled package for import testing (list_test, FxPtTest).
tester.u: $(DATA)/tester.icn
	@$(UCI) -s -u -c $^

list_test FxPtTest: | tester.u

# Package that pkgsuper.icn, pkgimport2.icn and pkginit.icn import.
superpkg.u: $(DATA)/superpkg.icn
	@$(UCI) -s -u -c $^

pkgsuper pkgimport2 pkginit: | superpkg.u

# linkmain.icn only links the file that holds main.
linkmainlib.u: $(DATA)/linkmainlib.icn
	@$(UCI) -s -u -c $^

linkmain: | linkmainlib.u
linkmain: export LPATH = $(abspath $(DATA))

# linkrel links data/linkrelsub by a relative directory.  The interpreter
# finds its ucode from the current directory, which out of tree is not
# the source directory.
data/linkrelsub.u: $(DATA)/linkrelsub.icn
	@mkdir -p data && $(UCI) -s -u -c -o data/linkrelsub $^

linkrel: | data/linkrelsub.u

# linkcwd links the linkcwdsub.u of the current directory, and not the
# half-written linkcwdsub.u1 of a directory of IPATH.
linkcwdsub.u: $(DATA)/linkcwdsub.icn
	@mkdir -p local/linkcwd.d && echo version > local/linkcwd.d/linkcwdsub.u1
	@$(UCI) -s -u -c $^

linkcwd: | linkcwdsub.u
linkcwd: export IPATH = $(abspath local/linkcwd.d)
linkcwd: export LPATH = $(abspath $(DATA))

# linksuper inherits from a class of data/linksuperlib.icn.
linksuperlib.u: $(DATA)/linksuperlib.icn
	@mkdir -p local/linkcwd.d
	@$(UCI) -s -u -c $^

linksuper: | linksuperlib.u
linksuper: export IPATH = $(abspath local/linkcwd.d)
linksuper: export LPATH = $(abspath $(DATA))

# The view comes in a file translated before the one that includes A.
viewinc: UFLAGS += -o viewinc $(DATA)/viewuse.icn
