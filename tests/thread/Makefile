srcdir ?= .
#
# threads test
#


include $(srcdir)/../Makedefs

CON=$(shell $(UC) -features | grep -o "concurrent threads")

# make sure we have concurrent threads, otherwise skip...
ifeq ($(CON),concurrent threads)
TARGETS=$(patsubst %.icn,%,$(notdir $(wildcard $(srcdir)/*.icn)))

# palette looks up colors with the graphics functions.
ifeq ($(shell $(UC) -features | grep -x graphics),)
SKIP+=palette
endif
else
skip:
	@echo "\nConcurrent Threads are not available in this build"
	@echo "SKIP: concurrency test\n"

TARGETS=skip
endif


# Pin block region size so &collections in gc.icn is stable across hosts (see tests/general gc2).
GC_BLKSIZE ?= 1000000
gc: TEST_ENV := BLKSIZE=$(GC_BLKSIZE)

# locklint reads the run-time sources. An out-of-tree build has them in
# the source tree, which the Makefile in its src/runtime names.
RTSRC := $(shell sed -n 's/^override srcdir := //p' ../../src/runtime/Makefile 2>/dev/null)
ifneq ($(RTSRC),)
locklint: TEST_ENV := LOCKLINT_DIR=$(RTSRC)
endif

# Each thread owns inbox, outbox and cequeue blocks, about 35KB together.
# Thread-stress jobs set BLKSIZE=300000, which cannot hold the chain.
# The prefix overrides that for this test only.
tdeepgc: TEST_ENV := BLKSIZE=67108864 STRSIZE=1048576

# The userve that goes with $(UC): ../../bin/userve for ../../bin/unicon,
# and the installed one when UC is an installed unicon on the PATH.
USERVE?=$(if $(findstring /,$(firstword $(UC))),$(dir $(firstword $(UC)))userve,userve)
export USERVE

# The small-thread case needs the Unix overflow handler.  spawn() gives
# the thread its own C stack, which the evaluation-stack check cannot cover.
# trapthr uses fork() and SIGUSR1.  userve ends the server with kill().
# There is no crypt() on Windows.
WINSKIP=tdeeprec trapthr userve cryptthr

# There is no crypt() on Android, where uname -s says Linux.
ifneq ($(filter Android,$(shell uname -o 2>/dev/null))$(ANDROID_ROOT),)
SKIP += cryptthr
endif

# The kernel of Haiku R1 beta 6 clears the SSE registers of a thread when
# its signal handler returns while another signal is pending, and the
# signals of trapthr come back to back.
ifeq ($(TOS),Haiku)
SKIP += trapthr
endif

# Do the tests
Test: DoTest

# sysgc and closepipe run a command for a UNIX shell.
WINSKIP+=sysgc closepipe

include $(srcdir)/../Makefile.test
