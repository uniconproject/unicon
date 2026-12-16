#
# Tests of tagged (Unicode) strings and csets
#

srcdir ?= .

include $(srcdir)/../Makedefs

UNICODTST = size subsc subsc_loop concat convert scan section bang many match find \
	reverse strfuncs scanfns file_i socket_i pipe_i ascii_basic ascii_ops languages scripts \
	malformed edges cset_lit cset_conv cset_ops cset_scan cset_cmp cset_gc cset_compl bytelits bytes \
	libbytes poscache patterns

UCFEAT := $(shell $(UC) -features 2>/dev/null)

# iconc does not tag literals: compiled, a string literal stays a byte
# string and a cset literal a byte cset.  Only the tests that do not rely
# on tagged literals are run compiled (unicon -C).
CSKIP=$(filter-out many file_i socket_i pipe_i ascii_basic ascii_ops cset_gc bytelits,$(UNICODTST))

# A build without --enable-unicode: skip the suite.
ifeq ($(findstring Unicode,$(UCFEAT)),)
TARGETS = skip
skip:
	@echo ""
	@echo "Unicode is not available in this build."
	@echo "SKIP: unicode tests"
else
TARGETS = $(UNICODTST)
endif

# bytelits is translated with -b, so its literals stay bytes.
bytelits: UFLAGS += -b

SKIP=
IGNORE=
WINSKIP=
ifeq ($(TOS),Windows)
# socket_i uses fork() like tests/posix/tcp; pipe_i runs cat.
WINSKIP=socket_i pipe_i
endif

Test: DoTest

include $(srcdir)/../Makefile.test
