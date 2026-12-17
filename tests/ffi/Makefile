srcdir ?= .
#
# Foreign function interface: loadfunc(lib, name, prototype) through
# libffi, and C in $C ... $Cend blocks.
#

include $(srcdir)/../Makedefs

CC ?= cc

# iconc links ffilib from its source, which an out-of-tree build
# keeps in the source directory.
export LPATH := $(abspath $(srcdir)) $(LPATH)

FFI=$(shell $(UC) -features | grep -o "foreign function interface")

ifeq ($(FFI),foreign function interface)
TARGETS=$(filter-out ffilib randlib,$(patsubst %.icn,%,$(notdir $(wildcard $(srcdir)/*.icn))))

# ffilibc names glibc's libraries, libc.so.6 and libm.so.6, so it runs
# on Linux only.  Android reports Linux to uname -s, but its C library
# is Bionic and those files are not there.  ffibare already calls the
# C and math libraries by the portable names "c" and "m".
ifneq ($(TOS),Linux)
SKIP+=ffilibc
else ifeq ($(shell uname -o 2>/dev/null),Android)
SKIP+=ffilibc
else ifneq ($(ANDROID_ROOT),)
SKIP+=ffilibc
endif
# On Windows, C in $C reaches the runtime only through icall.c's table,
# which has no IListVal or RListVal yet (cinline), and cerrors runs the
# translator through sh; fficbthread starts a POSIX thread in C.
# cmkarray and ctraverse call runtime functions that the table lacks.
WINSKIP=cinline cerrors fficbthread cmkarray ctraverse

# cplusplus is C++ in $C, translated with CC set to the C++ compiler:
# the system's c++ unless CXX is given (make's own default is g++).
ifeq ($(origin CXX),default)
CXX = c++
endif
ifeq ($(shell command -v $(firstword $(CXX))),)
SKIP+=cplusplus
endif
# FreeBSD with Unicon built by GCC: the exception thrown in the test's
# C++ is not caught (terminate), for a reason not yet known.
ifeq ($(TOS),FreeBSD)
ifneq ($(shell $(UC) -features | grep "^CCompiler gcc"),)
SKIP+=cplusplus
endif
endif
# cmkarray needs collections while C makes a list.
cmkarray: TEST_ENV := BLKSIZE=60000
cplusplus: override UC := CC="$(CXX)" $(UC)

ifeq ($(shell $(UC) -features | grep -o "concurrent threads"),)
SKIP+=ffithreads ffithreadgc cthreadgc fficbthread fficbconcur randcthread
endif

# Random engines written in C (open(name, "e?", "provider=custom"))
# come with the OpenSSL support.
ifeq ($(shell $(UC) -features | grep -o "secure sockets layer encryption"),)
SKIP+=randcustom randcerr randcthread randrabbit randpkg randcdev
endif

# randcustom's ?n draws and randrabbit's ?(2^40) draws use whole words,
# which are half as wide on a 32-bit build.
ifeq ($(findstring _64,$(shell $(UC) -features 2>/dev/null | grep "^Arch ")),)
SKIP+=randcustom randrabbit
endif

else
skip:
	@echo "\nThe foreign function interface is not available in this build"
	@echo "SKIP: ffi test\n"

TARGETS=skip
endif

# Test must be the first goal so `make -C ffi` runs the suite.
Test: DoTest

include $(srcdir)/../Makefile.test

$(TARGETS): ffitest.so ffilib.u

randpkg: randlib.u

ffitest.so: $(srcdir)/ffitest.c
	@$(CC) -shared -fPIC -o $@ $(srcdir)/ffitest.c

ffilib.u: $(srcdir)/ffilib.icn
	@$(UCI) -c -s $(srcdir)/ffilib.icn

randlib.u: $(srcdir)/randlib.icn
	@$(UCI) -c -s $(srcdir)/randlib.icn

# The C libraries are built for this machine: clean removes them too,
# so that a tree copied from, or shared with, another architecture does
# not leave a library here that cannot be loaded.
clean Clean distclean: cleanlibs

cleanlibs:
	-@rm -f ffitest.so *-c.so

.PHONY: cleanlibs
