BASE = ../..
UNICON_TOP_BUILDDIR ?= $(BASE)
include $(UNICON_TOP_BUILDDIR)/Makedefs
include $(UNICON_TOP_BUILDDIR)/Makedefs.uni

UFLAGS=-s -u -N

prog=uhelp

SRC=uhelp.icn serve.icn helpgen.icn langref.icn latex.icn builtins.icn
OBJ=$(SRC:.icn=.u)

# the top of the source tree, for the documents
SRCTOP=$(srcdir)/../..

# The help pages, assembled from doc/ and served by uhelp from the build
# tree; make install copies them to $(libdir)/unicon/help. The Makefile at
# the top makes them last, once the documents that go into them are there.
HELPDIR=$(BASE)/doc/help

.PHONY: all help clean Clean

all: $(prog)$(EXE)

# import http: relink if uni/lib/httpserver.icn changed
../lib/httpserver.u: ../lib/httpserver.icn
	$(MAKE) -C ../lib httpserver.u

$(prog)$(EXE): $(OBJ) ../lib/httpserver.u
	$(UC) -o $(prog) $(OBJ)
	$(CP) $(prog)$(EXE) $(BIN)

uhelp.u: uhelpdir.icn

# Where make install puts the help pages, for an installed uhelp.
uhelpdir.icn: $(UNICON_TOP_BUILDDIR)/Makedefs $(srcdir)/Makefile
	echo '$$define UHELP_DIR "$(libdir)/unicon/help"' > uhelpdir.icn

# The technical reports and the uscribe guide are rendered first, so the
# help pages carry their HTML. A doc that fails to build is left out.
help: $(prog)$(EXE)
	-$(MAKE) -C $(BASE)/doc/utr html
	-$(MAKE) -C $(BASE)/doc/uscribe html
	$(RMDIR) $(HELPDIR)
	./$(prog) --build $(HELPDIR) --top $(SRCTOP) \
	   $(if $(filter-out .,$(srcdir)),--built $(BASE))

clean Clean:
	$(RM) $(prog)$(EXE) uhelpdir.icn *.u uniclass.dir uniclass.pag uniclass.db
	$(RMDIR) $(HELPDIR)
