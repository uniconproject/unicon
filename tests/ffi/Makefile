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
TARGETS=$(filter-out ffilib,$(patsubst %.icn,%,$(notdir $(wildcard $(srcdir)/*.icn))))

# ffilibc names glibc's libraries, libc.so.6 and libm.so.6, so it runs
# on Linux only.
ifneq ($(TOS),Linux)
SKIP+=ffilibc
endif
# On Windows, C in $C reaches the runtime only through icall.c's table,
# which has no IListVal or RListVal yet (cinline), and cerrors runs the
# translator through sh.
WINSKIP=cinline cerrors

ifeq ($(shell $(UC) -features | grep -o "concurrent threads"),)
SKIP+=ffithreads ffithreadgc cthreadgc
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

ffitest.so: $(srcdir)/ffitest.c
	@$(CC) -shared -fPIC -o $@ $(srcdir)/ffitest.c

ffilib.u: $(srcdir)/ffilib.icn
	@$(UCI) -c -s $(srcdir)/ffilib.icn
