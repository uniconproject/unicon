BASE=../../..
UNICON_TOP_BUILDDIR ?= $(BASE)
include $(UNICON_TOP_BUILDDIR)/Makedefs.uni
srcdir = .

test: 		calc.out 
		diff -w  calc.out $(srcdir)/calc.correct

calc.out: 	calc.in calc
		./calc < $< > calc.out

calc: 		calc.icn
		ASAN_OPTIONS="detect_leaks=0$${ASAN_OPTIONS:+:$${ASAN_OPTIONS}}" $(ICONT) -s calc.icn

# -b calc writes calc.icn here, also when calc.y is in the source tree
calc.icn: 	calc.y
		ASAN_OPTIONS="detect_leaks=0$${ASAN_OPTIONS:+:$${ASAN_OPTIONS}}" $(BIN)/iyacc -i -b calc $<

clean:		
		@$(RM) -f *.icn *.out calc$(EXE) *~ iyacc$(EXE)


