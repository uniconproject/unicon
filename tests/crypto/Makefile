srcdir ?= .
#
# Cryptographic facilities (UTR 27) — hash, HMAC, sign/verify, encrypt,
# plus focused TLS socket coverage.
#

include $(srcdir)/../Makedefs

# tlsutil is a helper the TLS tests link, not a test, so it is not a target
# and is not counted as skipped.
TARGETS=$(filter-out tlsutil,$(patsubst %.icn,%,$(notdir $(wildcard $(srcdir)/*.icn))))
SKIP=
IGNORE=
TLS_TESTS = tlsend tlspending tlsblock tlschain tlsstart tlsplain tlsverify tlsauth tlsproto tlscipher tlspeek tlsguards tlserrors dtlsecho tlsline tlswrite tlshostname tlstimeout tlsexit

# tlsline needs fcntl() for non-blocking mode, which Windows lacks.
# tlsexit runs itself with "2>&1", which needs a Unix shell.
WINSKIP=tlsline tlsexit

# Skip the suite when the runtime was built without OpenSSL.
UCFEAT := $(shell $(UC) -features 2>/dev/null)
ifneq ($(UCFEAT),)
ifeq ($(findstring secure sockets layer encryption,$(UCFEAT)),)
SKIP += $(TARGETS)
else
# engine uses splitmix64, whose state is one 64-bit word.
ifeq ($(findstring _64,$(shell $(UC) -features 2>/dev/null | grep "^Arch ")),)
SKIP += engine
endif
# TLS echo tests need concurrent threads for the server harness.
ifeq ($(findstring concurrent threads,$(UCFEAT)),)
SKIP += $(TLS_TESTS)
endif
endif
endif

# Test must be the first goal so `make -C crypto` runs the suite.
Test: DoTest

include $(srcdir)/../Makefile.test

# Ensure tlsutil.u exists before any test that links it.
$(TLS_TESTS) attrcase handlekind: tlsutil.u

tlsutil.u: tlsutil.icn
	@$(UCI) -c -s $<
