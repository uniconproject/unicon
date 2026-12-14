srcdir ?= .
#
# ulsp test
#
# Each test queues LSP messages with lspclient.icn, runs ulsp --stdio on
# them, and prints the replies. The documents the tests open are in src/.
#

include $(srcdir)/../Makedefs

# The ulsp that goes with $(UC): ../../bin/ulsp for ../../bin/unicon, and
# the installed ulsp when UC is an installed unicon found on the PATH
ULSP?=$(if $(findstring /,$(firstword $(UC))),$(dir $(firstword $(UC)))ulsp,ulsp)
export ULSP

TARGETS=$(filter-out lspclient,$(patsubst %.icn,%,$(notdir $(wildcard $(srcdir)/*.icn))))
SKIP=
IGNORE=
# diagnostics makes symbolic links, includes /dev/zero and sets file
# times with touch -r.  The others need only the sh that make runs with.
WINSKIP=diagnostics

# Under emulation (riscv64 in CI) ulsp takes too long to start for
# every test.
ifeq ($(shell uname -m),riscv64)
SKIP+=$(TARGETS)
endif

# Do the tests
Test: DoTest

$(TARGETS): lspclient.u

include $(srcdir)/../Makefile.test

# lspclient is linked by every test, not a test itself
lspclient.u: lspclient.icn
	@$(UCI) -c -s $<
