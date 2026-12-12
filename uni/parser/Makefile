BASE=../..
UNICON_TOP_BUILDDIR ?= $(BASE)
include $(UNICON_TOP_BUILDDIR)/Makedefs.uni

.PHONY: all clean deps

UFILES=classinfo.u databaseinfo.u packageinfo.u parsedclass.u \
	parsedfunction.u parsedinitiallymethod.u parsedmethod.u \
	parsedobject.u parsedprocedure.u parsedprogram.u \
	parsedrecord.u parser.u parserglobals.u unigram.u \
	unilex.u unigram.action.u unigram.prefix.u unigram.suffix.u

PROGS=showtree$(EXE) showdb$(EXE)

all: $(UFILES) $(PROGS)

clean:
	$(RM) $(PROGS) unigram.icn *.u uniclass.dir uniclass.pag uniclass.db

# unigram.icn is generated, and is beside the sources only in tree.
deps:
	cd $(srcdir) && $(abspath $(UNIDEP)) $(filter-out unigram.icn,$(notdir $(wildcard $(srcdir)/*.icn))) -f deps.out -nb

deps.out: ;

unigram.icn : unigram.y ytab_h.icn unigram.action.icn unigram.prefix.icn unigram.suffix.icn
	$(IYACC) -i -b unigram $<

unigram.action.u: unigram.action.icn

unigram.prefix.u: unigram.prefix.icn

unigram.suffix.u: unigram.suffix.icn


include $(srcdir)/deps.out
