srcdir ?= .
#  Makefile for testing Icon

include $(srcdir)/../Makedefs

SAMPLES = btrees diffwrds kross meander prefix recogn roman sieve wordcnt
TARGETS=$(patsubst %.icn,%,$(notdir $(wildcard $(srcdir)/*.icn)))

# Do not include these tests in standard testing
SKIP=

# cfuncs links loadable C code; omit when the runtime has no dynamic loading (e.g. --enable-thin).
UCFEAT := $(shell $(UC) -features 2>/dev/null)
ifneq ($(UCFEAT),)
ifeq ($(findstring dynamic loading,$(UCFEAT)),)
SKIP += cfuncs
endif
# utf8 uses uni/lib UTF8 classes; ClassObject init needs proc(&current,...),
# which requires multiprograms (NoMultiProgram in thin builds).  Compiled
# programs have that proc() without multiprograms.
ifeq ($(findstring multiple programs,$(UCFEAT))$(UNICONC),)
SKIP += utf8
endif
# uni/lib/utf8.icn assumes byte indexing; skip it when native Unicode is on.
ifneq ($(findstring Unicode,$(UCFEAT)),)
SKIP += utf8 utf8_ovld
endif
endif

WINSKIP=cfuncs deeprec genstep ansiscr ansilink

# ansiscr, ansilink: iolib takes the ANSI path when &features names MS-DOS, and
# stops on systems that are neither UNIX nor MS-DOS.

# Compiled programs have no evaluation stack, so MSTKSIZE does not limit
# them and a co-expression runs out of C stack (308): stand/deeprec.cstd.

# errorkw checks that a compiled program that uses &error turns on error
# conversion by itself, so it is compiled without -fa.
errorkw: override UC := $(filter-out -fa,$(UC))

# genstep recurses deeply on a small C stack, which only the interpreter
# can do: a compiled program holds a C frame for every level.
CSKIP=genstep

# genstep needs the interpreter to step to-by and ! itself, which it
# does only when built without --disable-inline-generators.
ifeq ($(shell grep -s 'define InlineGenerators 1' ../../src/h/auto.h),)
SKIP += genstep
endif

# genstep runs itself under "ulimit -s 256", and Haiku cannot change the
# stack limit.
ifeq ($(TOS),Haiku)
SKIP += genstep
endif

# tooverflow uses the limits of a 64-bit word.
ifeq ($(shell getconf LONG_BIT 2>/dev/null),32)
SKIP += tooverflow
endif

# Do the tests
Test: DoTest

include $(srcdir)/../Makefile.test

# Under iconc, these take paths of iconc that only large programs reach
# (ICONC_TEST in src/iconc/cmain.c): C split into small parts, frequent
# collection of type vectors, and type inference given up.
concord: UC_ENV := ICONC_TEST=s
btrees: UC_ENV := ICONC_TEST=g
augment: UC_ENV := ICONC_TEST=sg
collate: UC_ENV := ICONC_TEST=f

# Under iconc, kwswap is compiled without -fa, which changes the code of
# an exchange that is compiled in line; kwrasgn is compiled with it.
kwswap: override UC := $(filter-out -fa,$(UC))

# Default BLKSIZE follows host RAM (src/runtime/init.r); pin it so &collections match stand/gc2.std.
GC2_BLKSIZE ?= 1000000
gc2: TEST_ENV := BLKSIZE=$(GC2_BLKSIZE)
# gcarray fills a short block region to its end, so that a request forces a
# collection.  The low cushion adds a region only for one that does not fit.
gcarray: TEST_ENV := BLKSIZE=4000000 IXCUSHION=1
# An odd size, small enough for many collections and more than one region.
gclive: TEST_ENV := BLKSIZE=100003
# A small region, so that a little live data takes several.
gcregions: TEST_ENV := BLKSIZE=1000000
# These need collections while values are converted.
arrwrap: TEST_ENV := BLKSIZE=60000 STRSIZE=30000
strint: TEST_ENV := BLKSIZE=200000
# No audio device: SDL and OpenAL find no driver.
audionodev: TEST_ENV := SDL_AUDIO_DRIVER=none ALSOFT_DRIVERS=none
# A device that plays nothing, so that sounds start wherever there is audio.
audiostart audioplay: TEST_ENV := SDL_AUDIO_DRIVER=dummy ALSOFT_CONF=$(srcdir)/alsoft.conf
# Some systems build OpenAL to print its warnings, such as that these settings
# leave it without a capture device.  Print its errors only.
audionodev audiostart audioplay: TEST_ENV += ALSOFT_LOGLEVEL=1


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
