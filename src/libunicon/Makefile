#  Makefile for libunicon, the run-time system as a shared library that
#  C programs and other languages call (configure --enable-libunicon).
#
#  The library has its own copies of the interpreter's run-time objects
#  and of the helper libraries, compiled position-independent; the
#  run-time objects also with UniconLibrary defined.  iconx and its
#  objects are not used.

TOPDIR=../..

default: all

UNICON_TOP_BUILDDIR ?= $(TOPDIR)
include $(UNICON_TOP_BUILDDIR)/Makedefs

RTSRC = $(srcdir)/../runtime
include $(RTSRC)/xobjs.mk

vpath %.r $(RTSRC)
vpath %.ri $(RTSRC)
vpath %.h $(srcdir)

# The C files urtt writes name the headers by their path from the
# runtime's source directory ("../h/...").
CPPFLAGS += -I$(RTSRC)

LIBNAME = libunicon.$(SO)
LIB_CFLAGS = $(LIBUNICON_CFLAGS) -DUniconLibrary

HDRS = ../h/define.h ../h/config.h ../h/typedefs.h ../h/monitor.h\
	  ../h/proto.h ../h/cstructs.h ../h/cpuconf.h ../h/grttin.h\
	  ../h/rmacros.h ../h/rexterns.h ../h/rstructs.h $(AUTO_H)\
	  ../h/rproto.h ../h/mproto.h ../h/version.h ../h/sys.h

.PHONY: all clean FORCE

all: $(LIBNAME) ../../rt/include/unicon.h ../../rt/lib/libunicon.flags

x%.$(O): %.r $(HDRS)
	$(CMNT)@echo "   [LIBUNICON] $<"
	$(SLNT)$(RTT) -x -DUniconLibrary -I$(dir $(AUTO_H)) $<
	$(SLNT)$(CC) $(CPPFLAGS) $(CFLAGS) $(LIB_CFLAGS) -c x$*.c
	$(SLNT)$(RM) x$*.c

xinterp.$(O): CFLAGS += $(INTERP_CFLAGS)

embed.$(O): embed.c unicon.h $(HDRS)
	$(CMNT)@echo "   [LIBUNICON] $<"
	$(SLNT)$(CC) $(CPPFLAGS) $(CFLAGS) $(LIB_CFLAGS) -c $<

####################################################################
#
# Position-independent copies of the helper libraries.  Each is built
# by its own Makefile, run from a directory under pic/ that reads the
# sources from the source tree, the way an out-of-tree build does; the
# archives land in pic/rt/lib.
#
HELPERDIRS = common gdbm libtp libtp/uri
PICTOP = $(abspath pic)
PIC_CFLAGS = $(subst -I$(RTDIR)/,-I$(abspath $(RTDIR))/,$(CFLAGS)) $(LIBUNICON_CFLAGS)
PIC_MAKE = $(MAKE) CFLAGS='$(PIC_CFLAGS)' CXXFLAGS='$(CXXFLAGS) $(LIBUNICON_CFLAGS)'
PICLIBS = pic/rt/lib/libucommon.a pic/rt/lib/libuconsole.a \
	pic/rt/lib/libgdbm.a pic/rt/lib/libtp.a

pic/stamp:
	$(SLNT)mkdir -p pic/rt/lib pic/rt/include/uri pic/bin
	$(SLNT)for d in $(HELPERDIRS); do \
	   mkdir -p pic/src/$$d; \
	   { echo "override srcdir := $(abspath $(srcdir)/..)/$$d"; \
	     echo "override TOPDIR := $(abspath $(TOPDIR))"; \
	     echo "override UNICON_TOP_BUILDDIR := $(abspath $(UNICON_TOP_BUILDDIR))"; \
	     echo 'vpath %.c $$(srcdir)'; \
	     echo 'vpath %.cc $$(srcdir)'; \
	     echo 'vpath %.h $$(srcdir)'; \
	     echo 'vpath %.in $$(srcdir)'; \
	     echo 'include $$(srcdir)/Makefile'; \
	   } > pic/src/$$d/Makefile; \
	done
	$(SLNT)touch $@

HSRC = $(srcdir)/..
pic/rt/lib/libgdbm.a: pic/stamp $(wildcard $(HSRC)/gdbm/*.[ch])
	$(PIC_MAKE) -C pic/src/gdbm libgdbm.a
pic/rt/lib/libtp.a: pic/stamp $(wildcard $(HSRC)/libtp/*.[ch] $(HSRC)/libtp/uri/*.[ch])
	$(PIC_MAKE) -C pic/src/libtp libtp.a
pic/rt/lib/libucommon.a: pic/stamp \
	   $(wildcard $(HSRC)/common/*.[ch] $(HSRC)/common/*.cc)
	$(PIC_MAKE) -C pic/src/common libucommon.a
pic/rt/lib/libuconsole.a: pic/stamp $(HSRC)/common/uconsole.c
	$(PIC_MAKE) -C pic/src/common libuconsole.a

$(LIBNAME): $(XOBJS) embed.$(O) $(PICLIBS) $(srcdir)/libunicon.map
	$(CC) -L pic/rt/lib $(LDDYN) -Wl,-soname,$(LIBNAME) \
	   -Wl,-Bsymbolic -Wl,--version-script,$(srcdir)/libunicon.map -o $@ \
	   $(XOBJS) embed.$(O) $(RLIBS) $(XL) $(LIBSTDCPP) -luconsole -lpthread
	$(CP) $@ ../../rt/lib/

../../rt/include/unicon.h: unicon.h
	$(CP) $< $@

# What a program that links libunicon adds to its compile and link
# commands: the build's sanitizer flags, if any.
LINKFLAGS = $(sort $(filter -fsanitize=%,$(CFLAGS) $(LDFLAGS)))
../../rt/lib/libunicon.flags: FORCE
	@echo "$(LINKFLAGS)" > $@.tmp
	@cmp -s $@.tmp $@ || mv $@.tmp $@
	@$(RM) $@.tmp
FORCE:

clean:
	$(RM) *.$(O) x*.c $(LIBNAME) ../../rt/lib/$(LIBNAME) ../../rt/lib/libunicon.flags
	$(RM) -r pic
