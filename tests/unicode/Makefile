#
# Unicode / uniqual string tests (UniconUnicode)
#

include ../Makedefs

UNICODTST = size subsc subsc_loop concat convert scan section bang many match find \
	reverse strfuncs scanfns file_i socket_i ascii_basic ascii_ops languages \
	malformed edges cset_lit cset_conv cset_ops cset_scan cset_cmp cset_gc cset_compl bytelits bytes \
	poscache

UCFEAT := $(shell $(UC) -features 2>/dev/null)

# 32-bit, or a build without --enable-unicode: skip the suite.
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
# socket_i uses fork() like tests/posix/tcp.
WINSKIP=socket_i
endif

Test: DoTest

include ../Makefile.test
