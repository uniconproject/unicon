BASE = ../..
UNICON_TOP_BUILDDIR ?= $(BASE)
include $(UNICON_TOP_BUILDDIR)/Makedefs.uni

UFLAGS=-s -u -N

prog=ulsp

SRC=launch-lsp.icn uri.icn diagnostics.icn file_handler.icn database.icn server.icn completion.icn signature.icn hover.icn \
	definition.icn lsif.icn symbols.icn folding.icn unifmt.icn formatting.icn scopes.icn references.icn \
	workspace.icn
OBJ=launch-lsp.u uri.u diagnostics.u file_handler.u database.u server.u completion.u signature.u hover.u definition.u \
	lsif.u symbols.u folding.u unifmt.u formatting.u scopes.u references.u \
	workspace.u

export IPATH=$(UNI)/unidoc

# the top of the source tree, for the runtime sources
SRCTOP=$(srcdir)/../..

.PHONY: all builtins check-builtins deps

all: $(prog)
$(prog): $(OBJ)
	$(UC) -o $(prog) $(OBJ)
	$(CP) $(prog)$(EXE) ../../bin

jsonrpc-test: jsonrpc-test.u
	$(UC) -o jsonrpc-test $<

# deps.out is written by unidep; run make deps after changing which
# symbols a file uses from the others.
deps:
	cd $(srcdir) && IPATH=$(abspath $(UNI)/unidoc) $(abspath $(UNIDEP)) $(SRC) -nb -f deps.out

deps.out: ;

# Regenerate unicon_built_in_functions.icn from the runtime sources, after a
# built-in function is added or its description in src/runtime changes.
builtins: mkbuiltins
	./mkbuiltins $(SRCTOP) > unicon_built_in_functions.new
	$(CP) unicon_built_in_functions.new $(srcdir)/unicon_built_in_functions.icn
	$(RM) unicon_built_in_functions.new

# Warn when unicon_built_in_functions.icn is behind the runtime: a built-in
# added or removed, or its description, parameters or returns changed. The
# line numbers in its Source: comments are left out of the comparison, so
# runtime edits that only move a function do not warn; make builtins
# brings those up to date too. A mismatch does not fail the build.
check-builtins: mkbuiltins
	./mkbuiltins $(SRCTOP) | sed 's/^\(# Source: [^:]*\):[0-9]*$$/\1/' > builtins.check.new
	sed 's/^\(# Source: [^:]*\):[0-9]*$$/\1/' $(srcdir)/unicon_built_in_functions.icn > builtins.check.old
	@if cmp -s builtins.check.old builtins.check.new; then \
	   $(RM) builtins.check.old builtins.check.new; \
	else \
	   diff builtins.check.old builtins.check.new; \
	   $(RM) builtins.check.old builtins.check.new; \
	   echo "warning: unicon_built_in_functions.icn is out of date; run make builtins in uni/ulsp" >&2; \
	fi

mkbuiltins: mkbuiltins.icn
	$(UC) -o mkbuiltins $<

zip:
	zip ulsp.zip Makefile *.icn

clean:
	$(RM) -f *.u $(prog) mkbuiltins uniclass*

include $(srcdir)/deps.out
