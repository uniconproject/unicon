srcdir ?= .
#
# UDB test makefile
#
# udb is tested non-interactively: input/NAME.udb holds the lines a user
# might type, and udb reads them with --line, a whole line at a time
# rather than handling the console a character at a time.  The program
# being debugged is one of the samples below.  udb's version line and
# the size of the icode it loads change with every release, so they are
# left out of the comparison with stand/NAME.std.  A few other values are
# rewritten or dropped before the diff because they follow the build:
# the "found N-bit icode" banner, a Windows .exe suffix, the host's first
# &features value, allocation totals, and the syntax-event count.
# &col and &row are not printed: keyword() aborts without graphics.
#

include $(srcdir)/../Makedefs

UDB?=../../bin/udb

# The programs record their source names without directories (-N), and
# out of tree udb finds the sources through LPATH.
UFLAGS=-s -N
ifneq ($(srcdir),.)
UDB_ENV=LPATH="$(srcdir)"
endif

CON=$(shell $(UC) -features | grep -o "event monitoring")
PAT=$(shell $(UC) -features 2>/dev/null | grep -o "pattern type")

PROGS=watchme printme prime scopes subprog deepprog garbage
UDBTST=basic print breakpoints watchpoints counter_line counter_syntax \
       counter_deref counter_pcall coexp scoping subdir progdir constants

# printme is the only sample that uses pattern syntax. Event monitoring
# does not imply patterns, so skip that script instead of failing the build.
ifneq ($(PAT),pattern type)
SKIP += print
endif

# These start udb in the background and end it with kill().
WINSKIP=adapter dapproxy dapclient

# udb needs event monitoring, otherwise skip...
ifeq ($(CON),event monitoring)
TARGETS=$(UDBTST) adapter dapproxy dapclient running
else
skip:
	@echo "\nEvent monitoring is not available in this build"
	@echo "SKIP: udb test\n"

TARGETS=skip
endif

Test: DoTest

# The program each script debugs. Depend on that sample only, so a build
# without patterns is not asked to compile printme.
basic watchpoints counter_line counter_syntax counter_deref counter_pcall: PROG=watchme
basic watchpoints counter_line counter_syntax counter_deref counter_pcall: watchme
print: PROG=printme
breakpoints coexp: PROG=prime
breakpoints coexp: prime
scoping: PROG=scopes
scoping: scopes
# what udb keeps while the program makes garbage: the names of files, and
# the constants of evaluated expressions
constants: PROG=garbage
constants: garbage
subdir: PROG=subprog
# found from the directory that it was compiled in, not through LPATH
subdir: UDB_ENV=LPATH="$(srcdir)/data"
subdir: subprog
# found from the directory of the program, which was moved with its source
progdir: PROG=local/moved/away
progdir: local/moved/away
adapter dapproxy dapclient running: TEST_ENV=UDB=$(UDB)
adapter: deepprog spaced
dapclient: spaced
running: local/loops
ifeq ($(PAT),pattern type)
print: printme
endif

$(filter-out $(SKIP),$(UDBTST)): local
	-@$E -n "[Testing $@]... "
	@$(UDB_ENV) $(UDB) --line $(PROG) < $(srcdir)/input/$@.udb 2>&1 | tr -d '\r' | \
	sed -e '/UDB Version/d' \
	    -e '/found [0-9]*-bit icode /d' \
	    -e 's/: loaded [0-9]* of [0-9]*-bit/: loaded/' \
	    -e 's/\.exe//g' \
	    -e 's/&features = "[^"]*"/\&features = "OS"/' \
	    -e 's/Total Allocations= [0-9]* Byte(s)/Total Allocations= N Byte(s)/' \
	    -e 's/--String Region  = [0-9]* Byte(s)/--String Region  = N Byte(s)/' \
	    -e 's/--Block  Region  = [0-9]* Byte(s)/--Block  Region  = N Byte(s)/' \
	    -e 's/Total Garbage Collections  = [0-9]* Byte(s)/Total Garbage Collections  = N Byte(s)/' \
	    -e 's/--String Region = [0-9]* times(s)/--String Region = N times(s)/' \
	    -e 's/--Block  Region = [0-9]* times(s)/--Block  Region = N times(s)/' \
	    -e 's/E_Syntax events is : [0-9]*/E_Syntax events is : N/' $(OUT_FILTER) > local/$@.out || true
	@diff -wq $(STAND)/$@.std local/$@.out >/dev/null; \
	if [ $$? -eq 0 ] ; then echo "pass"; \
	else echo "FAIL"; \
	diff --suppress-common-lines -wy $(STAND)/$@.std local/$@.out > $@.diff; \
	fi || true

watchme: watchme.icn
	@$(UC) $(UFLAGS) $<

printme: printme.icn
	@$(UC) $(UFLAGS) $<

prime: foo.icn prime.icn
	@$(UC) $(UFLAGS) -o $@ $^

garbage: garbage.icn
	@$(UC) $(UFLAGS) $<

scopes: scopepkg.icn scopes.icn
	@$(UC) $(UFLAGS) -o $@ $^

# these record their source name with its directory
subprog: data/subdir.icn
	@$(UC) -s -o $@ $<

deepprog: data/deep.icn
	@$(UC) -s -o $@ $<

# in a directory whose name has a blank, with its source
.PHONY: spaced
spaced: data/ide.icn | local
	@mkdir -p "local/sp ace"
	@cp $< "local/sp ace/ide.icn"
	@$(UC) -s -o "local/sp ace/ide" "local/sp ace/ide.icn"

local/loops: data/loops.icn | local
	@cp $< local/loops.icn
	@$(UC) -s -o $@ local/loops.icn

# records its source as local/away.icn, which is there only from the
# directory of the program
local/moved/away: data/subdir.icn | local
	@mkdir -p local/moved/local
	@cp $< local/away.icn
	@$(UC) -s -o $@ local/away.icn
	@mv local/away.icn local/moved/local

Clean : Pure

clean : pure

include $(srcdir)/../Makefile.test

# The scripts have no .icn of their own to show beside their diff
%.report: %.diff
	@echo "++++++++++++++++++++++++++++"
	@echo " *** Test: $* ***"
	@echo
	@echo "----- Expected Output ---------------------------------------- Actual Output -----"
	@cat $<
	@echo

Pure :
	rm -f *.diff $(PROGS) adapter dapclient running printfile.tst *.u uniclass.* local/*.out local/*.err
	rm -rf local/moved "local/sp ace" local/loops*

pure :
	@rm -f *.diff $(PROGS) adapter dapclient running printfile.tst *.u uniclass.* local/*.out local/*.err
	@rm -rf local/moved "local/sp ace" local/loops*
