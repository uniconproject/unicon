#
# Tests of tagged (Unicode) strings and csets
#

srcdir ?= .

include $(srcdir)/../Makedefs

UNICODTST = size subsc subsc_loop concat convert scan section bang many match find \
	reverse strfuncs scanfns file_i socket_i pipe_i ascii_basic ascii_ops languages scripts \
	regex malformed edges cset_lit cset_conv cset_ops cset_scan cset_cmp cset_gc cset_compl bytelits bytes \
	libbytes poscache counts counts_thr cset_merge scanerrs patterns attrib_i upackage traceback

UCFEAT := $(shell $(UC) -features 2>/dev/null)

# Compiled with iconc, display() and tracebacks need -fd, which the tests
# do not use.
CSKIP=cset_compl traceback

# A build without --enable-unicode: the suite is left out but for
# nounicode, which checks how the unicode package turns such a build
# away.
ifeq ($(findstring Unicode,$(UCFEAT)),)
TARGETS = nounicode
else
TARGETS = $(UNICODTST)
endif

# bytelits is translated with -b, so its literals stay bytes.
bytelits: UFLAGS += -b

SKIP=
IGNORE=
WINSKIP=
ifeq ($(TOS),Windows)
# socket_i uses fork() like tests/posix/tcp; pipe_i runs cat; nounicode
# runs itself.
WINSKIP=$(filter socket_i pipe_i nounicode,$(TARGETS))
endif

Test: DoTest

include $(srcdir)/../Makefile.test
