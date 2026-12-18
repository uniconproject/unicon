#
# Examples of Unicon calling C through the foreign function interface:
# loadfunc() with C prototypes, $C library declarations and C written in
# $C blocks.  "make" builds them, "make run" runs each one.
#
#   sysinfo   C library calls, nothing compiled
#   zcrc      zlib: CRC-32 of files and a compress round trip
#   sqlmini   SQLite through prototypes alone
#   zpack     inline C linked against zlib (needs zlib's header)
#   ringstat  C keeps a pointer to an array with a C element type
#   mandel    inline C on several threads
#   gpioblink libgpiod v2: blink an LED and report button presses
#             (needs a GPIO board, so "make run" leaves it out; run
#             it as ./gpioblink [chip [led [button [seconds]]]])
#
#   test1, test3, test4   the examples of the original $C, which bind
#                         C object files (test3 and test4 read a number
#                         and a word)
#
srcdir ?= .
UNICON=../../bin/unicon
FFI=$(shell $(UNICON) -features | grep -o "foreign function interface")
THREADS=$(shell $(UNICON) -features | grep -o "concurrent threads")

DEMOS=sysinfo zcrc sqlmini zpack ringstat gpioblink test1 test3 test4
ifneq ($(THREADS),)
DEMOS+=mandel
endif

ifeq ($(FFI),)
all run:
	@echo "This Unicon has no foreign function interface."
else
all: $(DEMOS)

run: all
	./sysinfo
	./zcrc $(srcdir)/zcrc.icn
	./sqlmini
	./zpack $(srcdir)/zpack.icn
	./ringstat
	if [ -f mandel ]; then ./mandel; fi
	./test1
	printf '5\nlevel\n' | ./test3
	printf '5\nlevel\n' | ./test4
endif

test1: vsum.o
test3 test4: fact.o checkpalin.o vsum.o

%.o: %.c
	$(CC) -c -fPIC -O2 $<

%: %.icn
	$(UNICON) -s $<

clean:
	rm -f sysinfo zcrc sqlmini zpack ringstat mandel gpioblink test1 test3 \
	      test4 *.o *-c.so *-c.dll *.u
