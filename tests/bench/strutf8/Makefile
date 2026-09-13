#
# UTF-8 string and cset microbenchmarks: tagged text vs the same bytes.
# See README.
#

UC?=unicon
UFLAGS?=-s

PROGS=size index slice concat bang scan tab find upto many cset reverse

.PHONY: all run clean

all: $(PROGS)

$(PROGS): %: %.icn common.icn
	$(UC) $(UFLAGS) $<

run: all
	@for p in $(PROGS); do ./$$p; done

clean:
	rm -f $(PROGS) *.u
