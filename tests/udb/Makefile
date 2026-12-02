#
# UDB test makefile
#
# udb is tested non-interactively: input/NAME.udb holds the lines a user
# might type, and udb reads them with --line, a whole line at a time
# rather than handling the console a character at a time.  The program
# being debugged is one of the samples below.  udb's version line and
# the size of the icode it loads change with every release, so they are
# left out of the comparison with stand/NAME.std.  print &features yields
# the host's first feature ("UNIX", "MacOS", "MS Windows NT", ...), so
# that value is rewritten before the diff.  &col and &row are not printed:
# keyword() aborts on a build without graphics.
#

include ../Makedefs

UDB?=../../bin/udb

CON=$(shell $(UC) -features | grep -o "event monitoring")
PAT=$(shell $(UC) -features 2>/dev/null | grep -o "pattern type")

PROGS=watchme printme prime scopes
UDBTST=basic print breakpoints watchpoints counter_line counter_syntax \
       counter_deref counter_pcall coexp scoping

# printme is the only sample that uses pattern syntax. Event monitoring
# does not imply patterns, so skip that script instead of failing the build.
ifneq ($(PAT),pattern type)
SKIP += print
endif

# udb needs event monitoring, otherwise skip...
ifeq ($(CON),event monitoring)
TARGETS=$(UDBTST)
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
ifeq ($(PAT),pattern type)
print: printme
endif

$(filter-out $(SKIP),$(UDBTST)): local
	-@$E -n "[Testing $@]... "
	@$(UDB) --line $(PROG) < input/$@.udb 2>&1 | tr -d '\r' | \
	sed -e '/UDB Version/d' \
	    -e 's/: loaded [0-9]* of [0-9]*-bit/: loaded/' \
	    -e 's/&features = "[^"]*"/\&features = "OS"/' > local/$@.out || true
	@diff -wq stand/$@.std local/$@.out >/dev/null; \
	if [ $$? -eq 0 ] ; then echo "pass"; \
	else echo "FAIL"; \
	diff --suppress-common-lines -wy stand/$@.std local/$@.out > $@.diff; \
	fi || true

watchme: watchme.icn
	@$(UC) $(UFLAGS) watchme

printme: printme.icn
	@$(UC) $(UFLAGS) printme

prime: foo.icn prime.icn
	@$(UC) $(UFLAGS) -o $@ foo.icn prime.icn

scopes: scopepkg.icn scopes.icn
	@$(UC) $(UFLAGS) -o $@ scopepkg.icn scopes.icn

Clean : Pure

clean : pure

include ../Makefile.test

# The scripts have no .icn of their own to show beside their diff
%.report: %.diff
	@echo "++++++++++++++++++++++++++++"
	@echo " *** Test: $* ***"
	@echo
	@echo "----- Expected Output ---------------------------------------- Actual Output -----"
	@cat $<
	@echo

Pure :
	rm -f *.diff $(PROGS) printfile.tst *.u uniclass.* local/*.out

pure :
	@rm -f *.diff $(PROGS) printfile.tst *.u uniclass.* local/*.out
