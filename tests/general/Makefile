#  Makefile for testing Icon

include ../Makedefs

SAMPLES = btrees diffwrds kross meander prefix recogn roman sieve wordcnt
TARGETS=$(patsubst %.icn,%,$(wildcard *.icn))

# Do not include these tests in standard testing
SKIP=

# cfuncs links loadable C code; omit when the runtime has no dynamic loading (e.g. --enable-thin).
UCFEAT := $(shell $(UC) -features 2>/dev/null)
ifneq ($(UCFEAT),)
ifeq ($(findstring dynamic loading,$(UCFEAT)),)
SKIP += cfuncs
endif
# utf8 uses uni/lib UTF8 classes; ClassObject init needs proc(&current,...),
# which requires multiprograms (NoMultiProgram in thin builds).
ifeq ($(findstring multiple programs,$(UCFEAT)),)
SKIP += utf8
endif
# uni/lib/utf8.icn assumes byte indexing; skip it when native Unicode is on.
ifneq ($(findstring Unicode,$(UCFEAT)),)
SKIP += utf8 utf8_ovld
endif
endif

WINSKIP=cfuncs deeprec

# Do the tests
Test: DoTest

include ../Makefile.test

# Default BLKSIZE follows host RAM (src/runtime/init.r); pin it so &collections match stand/gc2.std.
GC2_BLKSIZE ?= 1000000
gc2: TEST_ENV := BLKSIZE=$(GC2_BLKSIZE)
# gcarray needs one block region, so a short region forces a collection.
gcarray: TEST_ENV := BLKSIZE=4000000


Icont Test-icont:
		IC=icont sh Test-icon

Samples Sicont Samples-icont:
		IC=icont sh Test-icon $(SAMPLES)

Iconc :
		IC=iconc sh Test-icon

Test-iconc : 
	./Test-iconc iconc
	./Test-iconc large -fld
	./Test-iconc coexpr -fds 
	./Test-iconc  invoke -fs
	./Test-iconc  errcnv -fa
	./Test-iconc  debug -fd


Siconc Samples-iconc:
		IC=iconc sh Test-icon $(SAMPLES)

# gcinit's block region is too small for what startup allocates.
gcinit: TEST_ENV := BLKSIZE=20000
