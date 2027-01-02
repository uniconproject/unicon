#  Makefile for testing Icon

E=/bin/echo

# Quiet recursive make: no "Entering directory ... / Leaving directory ..." lines.
MAKEFLAGS += --no-print-directory

# define UC if it is not defined already
UC?=../bin/unicon

TESTS=general posix thread pattern mt unicon coexpr lib crypto ffi embed ulsp ide uhelp udb graphics opengl unicode

#  The default is to run all tests, using icont.
#  Test / all / summary / Summary below use recursive Summary (Makefile.test):
#  each line is P (passed), F (failed), S (skipped), Time, and Result.
#  .suite_duration (seconds) is written when each suite is run under Test/all.
#  Per-test diff output (.report) and the full aggregate summary together: make Report.

default: Test

#  Suites run side by side, TEST_JOBS at a time: by default one for each
#  CPU core that "unicon -features" reports. "make -j N Test" runs N at
#  a time instead, and "make Test TEST_JOBS=1" one after another.  The
#  tests of one suite always run one at a time (see Makefile.test).
#  While suites run side by side, iconc compiles the C of a test one
#  file at a time (ICONC_JOBS=1) unless ICONC_JOBS is set.
#
#  Each suite writes to its .suite_log.  The logs are shown in suite
#  order, line by line as they grow, so the output reads as it does when
#  the suites run one after another.
Test: SUITE_GOAL=
all: SUITE_GOAL=all

#  The longest suites, started first so that they do not wait for a free
#  slot behind the short ones.
LONGEST=ulsp posix

#  While the suites run, the 1-minute load average is sampled once a
#  second into .load_samples; the summary reports their mean beside the
#  number of CPU cores.  Systems without /proc/loadavg or uptime record
#  no samples.
LOADAVG=( cat /proc/loadavg 2>/dev/null || uptime 2>/dev/null | sed -n 's/.*load averages*: *\([0-9.]*\).*/\1/p' ) | awk 'NR == 1 && $$1 ~ /^[0-9.]+$$/ { print $$1 }'

Test all: Hdr
	@rm -f $(TESTS:%=%/.suite_duration) $(TESTS:%=%/.suite_log) .load_samples
	@case " $(MAKEFLAGS)" in \
	*" -j"*|*jobserver*) j=;; \
	*) j="$(TEST_JOBS)"; \
	   [ -n "$$j" ] || j=`$(UC) -features 2>/dev/null | tr -d '\r' | sed -n 's/^CPU cores \([0-9][0-9]*\).*/\1/p'`; \
	   j=-j$${j:-1};; \
	esac; \
	case "$$j" in -j1) ;; *) [ -n "$${ICONC_JOBS+set}" ] || { ICONC_JOBS=1; export ICONC_JOBS; };; esac; \
	$(MAKE) $$j SUITE_GOAL=$(SUITE_GOAL) $(LONGEST) $(TESTS) & \
	suites=$$!; \
	for dir in $(TESTS); do \
	  n=0; \
	  while :; do \
	    last=; \
	    if [ -f $$dir/.suite_duration ] || ! kill -0 $$suites 2>/dev/null; then last=1; fi; \
	    if [ -f $$dir/.suite_log ]; then \
	      m=$$(($$(wc -l < $$dir/.suite_log))); \
	      if [ $$m -gt $$n ]; then sed -n "$$((n + 1)),$${m}p" $$dir/.suite_log; n=$$m; fi; \
	    fi; \
	    if [ -n "$$last" ]; then break; fi; \
	    $(LOADAVG) >> .load_samples; \
	    sleep 1; \
	  done; \
	done; \
	wait
	@echo ""
	@echo "Test Suite   P   F   S   Time   Result"
	@echo "==========  === === ===  ======  ================================================================"
	@for dir in $(TESTS); do \
	$(MAKE) -C $$dir Summary; \
	done
	@$(MAKE) -s aggregate-summary
	@echo ""

# One suite, its time in .suite_duration, which also says it is done.
$(TESTS):
	@t0=$$(date +%s); \
	$(MAKE) -C $@ $(SUITE_GOAL) > $@/.suite_log 2>&1; \
	t1=$$(date +%s); \
	echo $$((t1 - t0)) > $@/.suite_duration

# With Xvfb each graphics and opengl test has a server of its own.
# Without it, or with "make XVFB=" (see Makedefs), the two suites draw
# on the one $DISPLAY and read back what is there, so they do not run
# at the same time.
XVFB ?= $(shell command -v Xvfb 2>/dev/null)
ifeq ($(XVFB),)
opengl: graphics
endif

# Performance micro-benchmarks; not part of Test.  See perf/README.
Perf:
	$(MAKE) -C perf

Hdr:
	@echo ""
	@echo "Unicon Test Suite"
	@$(UC) -version 2>/dev/null | sed 's/^/  /' || true
	@echo ""

Summary: Hdr summary

summary:
	@echo ""
	@echo "Test Suite   P   F   S   Time   Result"
	@echo "==========  === === ===  ======  ================================================================"
	@for dir in $(TESTS); do \
	 $(MAKE) -C $$dir Summary; \
	done
	@$(MAKE) -s aggregate-summary
	@echo ""

aggregate-summary:
	@tp=0; tf=0; ts=0; tt=0; \
	for d in $(TESTS); do \
	  pfs=`$(MAKE) -C $$d -s print-pfs`; \
	  p=`echo $$pfs | awk '{print $$1}'`; \
	  f=`echo $$pfs | awk '{print $$2}'`; \
	  s=`echo $$pfs | awk '{print $$3}'`; \
	  tp=`expr $$tp + $$p`; \
	  tf=`expr $$tf + $$f`; \
	  ts=`expr $$ts + $$s`; \
	  if [ -f $$d/.suite_duration ]; then \
	    tt=`expr $$tt + $$(cat $$d/.suite_duration)`; \
	  fi; \
	done; \
	if [ $$tf -eq 0 ]; then res=pass; else res=FAIL; fi; \
	echo "-------------------------------------------------------------------------------"; \
	if [ -s .load_samples ]; then \
	  cores=`$(UC) -features 2>/dev/null | tr -d '\r' | sed -n 's/^CPU cores \([0-9][0-9]*\).*/\1/p'`; \
	  awk -v c="$${cores:-?}" '{ t += $$1; n++ } END { printf "Load average: %.2f on %s CPU cores\n", t / n, c }' .load_samples; \
	fi; \
	if [ $$tt -gt 0 ]; then \
	  echo "Result: $$res  ($$tp passed, $$tf failed, $$ts skipped) in $$tt seconds"; \
	else \
	  echo "Result: $$res  ($$tp passed, $$tf failed, $$ts skipped)"; \
	fi; \
	if [ $$tf -ne 0 ]; then exit 1; fi

# Per-suite diff reports only for suites with *.diff; then summary table + aggregate Result.
Report:
	@echo ""
	@echo "Unicon Test Suite"
	@echo ""
	@$(UC) -features
	@echo "====================================="
	@for dir in $(TESTS); do \
	  has=0; \
	  for f in $$dir/*.diff; do \
	    [ -f "$$f" ] || continue; \
	    has=1; \
	    break; \
	  done; \
	  if [ $$has -eq 1 ]; then \
	    echo ""; \
	    echo "-------------------------- $$dir --------------------------"; \
	    $(MAKE) -C $$dir Report REPORT_FROM_TOP=1; \
	  fi; \
	done
	@$(MAKE) -s summary

ARCH=$(shell $(UC) -features | grep Arch | cut -d " " -f 2)
UNAME=$(shell uname )
RNAME=unicon-$(UNAME)-$(ARCH).report

# Report exits nonzero when suites fail, after it has printed Result:.
# Upload that report, then pass the test status on. If Report stops
# before Result:, leave the published copy alone.
publish:
	$(MAKE) -s Report > $(RNAME); status=$$?; \
	if ! grep -q '^Result: ' $(RNAME); then \
	  echo "Report stopped before the Result line; not uploading $(RNAME)" >&2; \
	  [ $$status -eq 0 ] && exit 1; \
	  exit $$status; \
	fi; \
	scp $(RNAME) web.sf.net:/home/project-web/unicon/htdocs/test/auto/ || exit 1; \
	exit $$status

Test-icont:	; cd general; $(MAKE) Test; cd ../posix; $(MAKE) Test
Samples Samples-icont:	; cd general; $(MAKE) Samples

Test-iconc:		; cd general; $(MAKE) Test-iconc

# Run every suite with compiled programs: each test is built by unicon -C
# with all of iconc's optional features (-fa), which the interpreter always
# has. Each suite's CSKIP names the iconc gaps that are still open.
UCFA=$(CURDIR)/../bin/unicon -C -fa
Test-uniconc:		; @$(MAKE) Test UC="$(UCFA)"
Report-uniconc:		; @$(MAKE) Report UC="$(UCFA)"
Samples-iconc:		; cd general; $(MAKE) Samples-iconc

.PHONY:  clean Clean Test Test-icon Test-icont Test-iconc Test-uniconc Report-uniconc Samples aggregate-summary $(TESTS)
#  Clean up.

distclean:
		-cd bench;	$(MAKE) distclean
		-cd calling;	$(MAKE) distclean
		-cd general;	$(MAKE) distclean
		-cd graphics;	$(MAKE) distclean
		-cd opengl &&	$(MAKE) distclean
		-cd ipl;	$(MAKE) distclean
		-cd preproc;	$(MAKE) distclean
		-cd samples;	$(MAKE) distclean
		-cd special;	$(MAKE) distclean
		-cd posix;	$(MAKE) distclean
		-cd mt;		$(MAKE) distclean
		-cd pattern &&	$(MAKE) distclean
		-cd thread &&	$(MAKE) distclean
		-cd coexpr &&	$(MAKE) distclean
		-cd crypto &&	$(MAKE) distclean
		-cd ffi &&	$(MAKE) distclean
		-cd embed &&	$(MAKE) distclean
		-cd ulsp &&	$(MAKE) distclean
		-cd ide &&	$(MAKE) distclean
		-cd uhelp &&	$(MAKE) distclean
		-rm -rf uhelp/local
		-cd unicode &&	$(MAKE) distclean
		-rm -f posix/x.icn
		-rm -f posix/1

clean Clean Pure:
		-cd bench;	$(MAKE) Clean
		-cd calling;	$(MAKE) Clean
		-cd general;	$(MAKE) Clean
		-cd graphics;	$(MAKE) Clean
		-cd opengl &&	$(MAKE) Clean
		-cd ipl;	$(MAKE) Clean
		-cd preproc;	$(MAKE) Clean
		-cd samples;	$(MAKE) Clean
		-cd special;	$(MAKE) Clean
		-cd posix;	$(MAKE) Clean
		-cd mt;		$(MAKE) Clean
		-cd pattern &&	$(MAKE) Clean
		-cd thread &&	$(MAKE) Clean
		-cd coexpr &&	$(MAKE) Clean
		-cd lib &&	$(MAKE) Clean
		-cd crypto &&	$(MAKE) Clean
		-cd ffi &&	$(MAKE) Clean
		-cd embed &&	$(MAKE) Clean
		-cd ulsp &&	$(MAKE) Clean
		-cd ide &&	$(MAKE) Clean
		-cd uhelp &&	$(MAKE) Clean
		-rm -rf uhelp/local
		-cd unicode &&	$(MAKE) Clean
		-for d in $(TESTS); do rm -f $$d/.suite_duration $$d/.suite_log; done
