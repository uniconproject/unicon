BASE=../..
UNICON_TOP_BUILDDIR ?= $(BASE)
include $(UNICON_TOP_BUILDDIR)/Makedefs.uni

BINPROGS=ie uprof  umake userve
PROGS= idxGen uget splitmail csv genAcc heap_demo mapStrings rpn \
	uping uigmp ussh $(BINPROGS)

all: $(PROGS)
	$(CP) $(BINPROGS) ../../bin

csv: csv.icn
	$(UNICON) $(UFLAGS) $<

genAcc: genAcc.icn
	$(UNICON) $(UFLAGS) $<

heap_demo: heap_demo.icn
	$(UNICON) $(UFLAGS) $<

ie: ie.icn
	$(UNICON) $(UFLAGS) $<

mapStrings: mapStrings.icn
	$(UNICON) $(UFLAGS) $<

rpn: rpn.icn
	$(UNICON) $(UFLAGS) $<

uprof: uprof.icn
	$(UNICON) $(UFLAGS) $<

uget: uget.icn
	$(UNICON) $(UFLAGS) $<

umake: umake.icn
	$(UNICON) $(UFLAGS) -DMAIN $<

umake.u: umake.icn
	$(UNICON) $(UFLAGS) -c $<

idxGen: idxGen.icn
	$(UNICON) $(UFLAGS) -u $<

splitmail: splitmail.icn
	$(UNICON) $(UFLAGS) $<

uping: uping.icn
	$(UNICON) $(UFLAGS) $<

uigmp: uigmp.icn
	$(UNICON) $(UFLAGS) $<

ussh: ussh.icn
	$(UNICON) $(UFLAGS) $<

# import http: relink if uni/lib/httpserver.icn changed
../lib/httpserver.u: ../lib/httpserver.icn
	$(MAKE) -C ../lib httpserver.u

userve: userve.icn ../lib/httpserver.u
	$(UNICON) $(UFLAGS) $<

clean Clean:
	@$(RM) $(PROGS) *.exe uniclass.pag uniclass.dir uniclass.db

