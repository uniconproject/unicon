BASE=../..
UNICON_TOP_BUILDDIR ?= $(BASE)
include $(UNICON_TOP_BUILDDIR)/Makedefs.uni
AUTO_H = $(UNICON_TOP_BUILDDIR)/src/h/auto.h

export PATH:=$(BIN):$(PATH)

U= unicon.u unigram.u unilex.u tree.u preproce.u idol.u unix.u tokens.u yyerror.u main.u cfy.u ca.u deps.u nocc.u

# Don't delete unigram.u and idol.u, needed for bootstrapping
UDEL= unicon.u unilex.u tree.u preproce.u unix.u tokens.u yyerror.u main.u cfy.u ca.u deps.u nocc.u

UCFILES= unicon.icn unigram.icn unilex.icn tree.icn preproce.icn idol.u unix.icn tokens.icn yyerror.icn main.icn cfy.icn ca.icn deps.icn

# Files from this dir that (for now) we copy into lib/ for use by external
# programs.  Long term, need to reconcile with or replace by stuff in parser/
LIBFILES= ../lib/unilex.u ../lib/tree.u ../lib/preproce.u

all: unicon $(WUNICONTARGET)
unicon $(UNICONEXE): nocc.icn $(U) $(LIBFILES)
	$(ICONT) -o unicon$(EXE) $(filter-out ../lib/%,$(filter %.u,$^))
	$(CP) unicon$(EXE) $(BIN)

# A windows-specific build option
wunicon $(WUNICONEXE): nocc.icn $(U)
	$(ICONT) -G -o wunicon$(EXE) $(filter %.u,$^)
	$(CP) wunicon$(EXE) $(BIN)

%.u: %.icn

unicon.u : unicon.icn
	$(ICONT) $(UFLAGS) -c $<

nocc.u : nocc.icn nocchelper$(EXE)
	$(ICONT) $(UFLAGS) -c $<

nocc.icn : nocchelper$(EXE)
	./nocchelper$(EXE) > nocc.icn

nocchelper$(EXE) : nocchelper.c
# The explicit action helps Windows make do the right thing.
	$(CC) -I$(dir $(AUTO_H)) $^ -o $@

../lib/unilex.u: unilex.u
	$(CP) unilex.u ../lib

unilex.u : unilex.icn ytab_h.icn
	$(ICONT) $(UFLAGS) -c $<

main.u: main.icn
	$(ICONT) $(UFLAGS) -c $<

../lib/tree.u: tree.u
	$(CP) tree.u ../lib

tree.u : tree.icn
	$(ICONT) $(UFLAGS) -c $<

tokens.u : tokens.icn ytab_h.icn
	$(ICONT) $(UFLAGS) -c $<

../lib/preproce.u: preproce.u
	$(CP) preproce.u ../lib

preproce.u : preproce.icn
	$(ICONT) $(UFLAGS) -c $<

cfy.u : cfy.icn
	$(ICONT) $(UFLAGS) -c $<

ca.u : ca.icn
	$(ICONT) $(UFLAGS) -c $<

deps.u : deps.icn ytab_h.icn
	$(ICONT) $(UFLAGS) -c $<

# Commented out to avoid bootstrap problem.
# Uncomment if you modify unigram.y/unigram.icn
#unigram.u: unigram.icn
#	$(ICONT) -c unigram

# build iyacc, and uncomment these lines, if you change the language grammar (or unigram.y)
#unigram.icn : unigram.y ytab_h.icn
#	$(IYACC) -i unigram.y

#ytab_h.icn: unigram.y
#	$(IYACC) -i -d unigram.y
#	mv unigram_tab.icn ytab_h.icn

# these lines were used when Idol was involved in the build process
#unigram.icn : unigram.y ytab_h.icn
#	$(IYACC) -i unigram.y
#	mv unigram.icn unigram.iol
#	idol -c unigram.iol

#
# If you have other unicon binaries on your path (!) you might need this to say "./merr -u ./unicon".
# If you need it to run on Windows, you might have to use .\ instead of ./
#
#yyerror.icn: unigram.icn
#	./merr -u unicon

yyerror.u: yyerror.icn
	$(ICONT) -c $<

# Uncomment if you modify idol.icn
#idol.u: idol.icn
#	$(UNICON) -c idol

unix.u: unix.icn
	$(ICONT) $(UFLAGS) -c $<

#
# Don't clean everything, we need some .u files for bootstrapping.
#

clean Clean:
	$(RM) unicon$(EXE) wunicon$(EXE) uniclass.dir uniclass.pag uniclass.db $(UDEL) nocchelper$(EXE) nocc.icn
