#
# Unicode / uniqual string tests (UniconUnicode)
#

srcdir ?= .

include $(srcdir)/../Makedefs

UNICODTST = cafe_subsc cafe_subsc_loop cafe_size cafe_concat ascii_smoke ascii_ops languages

UCFEAT := $(shell $(UC) -features 2>/dev/null)

# iconc does not tag literals: compiled, a string literal stays a byte
# string and a cset literal a byte cset.  Only the tests that do not rely
# on tagged literals are run compiled (unicon -C).
CSKIP=$(filter-out many file_i socket_i ascii_basic ascii_ops cset_gc bytelits,$(UNICODTST))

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

SKIP=
IGNORE=

Test: DoTest

include $(srcdir)/../Makefile.test
