#  Makefile for libunicon, the run-time system as a library that
#  C programs and other languages call (configure --enable-libunicon).
#
#  The library has its own copies of the interpreter's run-time objects
#  and of the helper libraries, compiled position-independent; the
#  run-time objects also with UniconLibrary defined.  iconx and its
#  objects are not used.
#
#  libunicon.a is the same library for a static link, where a program
#  is one piece.  It holds the helper libraries too; libunicon.libs
#  lists what a program adds after it.
#
#  The objects are compiled by $(CC) alone, and the only tool the build
#  runs is urtt, so a cross build (configure --host
#  --with-native-unicon=DIR) makes this directory with the urtt of the
#  native build in DIR.

TOPDIR=../..

default: all

UNICON_TOP_BUILDDIR ?= $(TOPDIR)
include $(UNICON_TOP_BUILDDIR)/Makedefs

RTSRC = $(srcdir)/../runtime

vpath %.r $(RTSRC)
vpath %.ri $(RTSRC)
vpath %.h $(srcdir)

# The C files urtt writes name the headers by their path from the
# runtime's source directory ("../h/...").  The helper libraries'
# headers are in pic/rt/include, where their builds below put them.
CPPFLAGS += -I$(RTSRC) -Ipic/rt/include

LIBNAME = libunicon.$(SO)
ALIBNAME = libunicon.a
LIB_CFLAGS = $(LIBUNICON_CFLAGS) -DUniconLibrary

HDRS = ../h/define.h ../h/config.h ../h/typedefs.h ../h/monitor.h\
	  ../h/proto.h ../h/cstructs.h ../h/cpuconf.h ../h/grttin.h\
	  ../h/rmacros.h ../h/rexterns.h ../h/rstructs.h $(AUTO_H)\
	  ../h/rproto.h ../h/mproto.h ../h/version.h ../h/sys.h

# XOBJS and the headers each object includes, after HDRS
include $(RTSRC)/xobjs.mk

.PHONY: all clean FORCE

all: $(LIBNAME) $(ALIBNAME) ../../rt/include/unicon.h \
	../../rt/lib/libunicon.flags ../../rt/lib/libunicon.libs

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
# archives land in pic/rt/lib.  Those Makefiles run every time, since
# they know what each archive depends on, such as auto.h; an archive
# that is up to date stays as it is.
#
HELPERDIRS = common gdbm libtp libtp/uri
PICTOP = $(abspath pic)
PIC_CFLAGS = $(subst -I$(RTDIR)/,-I$(abspath $(RTDIR))/,$(CFLAGS)) \
	-I$(PICTOP)/rt/include $(LIBUNICON_CFLAGS)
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

pic/rt/lib/libgdbm.a: pic/stamp FORCE
	+$(PIC_MAKE) -C pic/src/gdbm libgdbm.a
pic/rt/lib/libtp.a: pic/stamp FORCE
	+$(PIC_MAKE) -C pic/src/libtp/uri liburi.a
	+$(PIC_MAKE) -C pic/src/libtp libtp.a
pic/rt/lib/libucommon.a: pic/stamp FORCE
	+$(PIC_MAKE) -C pic/src/common libucommon.a
pic/rt/lib/libuconsole.a: pic/stamp FORCE
	+$(PIC_MAKE) -C pic/src/common libuconsole.a
# sys.h includes ndbm.h and tp.h, which the gdbm and libtp builds put
# in pic/rt/include
pic/rt/lib/libtp.a: | pic/rt/lib/libgdbm.a
pic/rt/lib/libucommon.a pic/rt/lib/libuconsole.a: | pic/rt/lib/libtp.a

$(XOBJS) embed.$(O): | $(PICLIBS)

# Every link is $(CC) $(CFLAGS) $(LDFLAGS) and then its own flags, as the
# link checks of configure are: what picks the machine, the C library or
# the linker may be in any of the three.  The helper libraries under pic/
# come before those of iconx, which LDFLAGS has.  -no-pie, which it may
# have too, is for a program and not for a library.
LINK = $(CC) $(filter-out -no-pie,$(CFLAGS)) $(LIB_CFLAGS) -L pic/rt/lib \
	$(filter-out -no-pie,$(LDFLAGS))

$(LIBNAME): $(XOBJS) embed.$(O) $(PICLIBS) $(srcdir)/libunicon.map
	$(LINK) $(LDDYN) -Wl,-soname,$(LIBNAME) \
	   -Wl,-Bsymbolic -Wl,--version-script,$(srcdir)/libunicon.map -o $@ \
	   $(XOBJS) embed.$(O) $(RLIBS) $(XL) $(LIBSTDCPP) -luconsole \
	   $(LIBUNICON_LIBS)
	$(CP) $@ ../../rt/lib/

# The static library: the run-time objects, with what they use of the
# helper libraries, linked into one object that keeps only the names of
# libunicon.map global, as the shared library does.  A program can then
# have an error() or a hash() of its own, and use the C library's
# getopt().
#
# The link leaves out what belongs to a program: the C library, a
# sanitizer's run-time system and the removal of unused sections.  The
# names are counted afterwards, since objcopy cannot make a name local in
# an object that is not machine code yet, such as one of gcc -flto;
# RELINKFLAGS is for what the link needs then.
RELINKFLAGS =
RELINK = $(filter-out -fsanitize=%,$(LINK)) -r -nostdlib -Wl,--no-gc-sections \
	$(RELINKFLAGS)
NM ?= $(patsubst %ar,%nm,$(AR))
OBJCOPY ?= $(patsubst %ar,%objcopy,$(AR))
PICOBJ = pic/libunicon.$(O)
$(ALIBNAME): $(XOBJS) embed.$(O) $(PICLIBS) $(srcdir)/libunicon.map
	$(RM) $@
	$(SLNT)sed -e '1,/global:/d' -e '/local:/,$$d' -e '/\/\*/,/\*\//d' \
	   -e 's/;/ /g' $(srcdir)/libunicon.map | tr -s ' ' '\n' > pic/names
	$(RELINK) -o $(PICOBJ) \
	   $(XOBJS) embed.$(O) -Wl,--start-group $(PICLIBS) -Wl,--end-group
	$(OBJCOPY) --wildcard --keep-global-symbols=pic/names $(PICOBJ)
	@$(NM) -g --defined-only $(PICOBJ) | sed 's/.* //' | sort -u > pic/globals; \
	sed -e '/^$$/d' -e 's/\*/.*/' -e 's/.*/^&$$/' pic/names > pic/names.re; \
	if test ! -s pic/globals || grep -v -f pic/names.re pic/globals; then \
	   echo "$@: the names above are global and not in libunicon.map" \
	      "(gcc -flto: make RELINKFLAGS=-flinker-output=nolto-rel)" >&2; \
	   exit 1; fi
	$(AR) qc $@ $(PICOBJ)
	$(RANLIB) $@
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

# LDFLAGS with each "-L DIR" as one word, for filter
LDPATHS = $(subst -L ,-L,$(strip $(LDFLAGS)) )

# What a program that links libunicon.a adds after it: the libraries
# the run-time system was configured with, and where they are.  -rdynamic
# lets a C function that the Unicon program loads call the library.
STATICLIBS = $(filter-out -L$(RTDIR)/lib,$(filter -L%,$(LDPATHS))) \
	$(filter-out -L$(RTDIR)/lib -ltp -lgdbm -lucommon,$(RLIBS)) \
	$(XL) $(LIBSTDCPP) $(LIBUNICON_LIBS) -rdynamic
../../rt/lib/libunicon.libs: FORCE
	@echo "$(strip $(STATICLIBS))" > $@.tmp
	@cmp -s $@.tmp $@ || mv $@.tmp $@
	@$(RM) $@.tmp
FORCE:

clean:
	$(RM) *.$(O) x*.c $(LIBNAME) ../../rt/lib/$(LIBNAME) ../../rt/lib/libunicon.flags
	$(RM) $(ALIBNAME) ../../rt/lib/$(ALIBNAME) ../../rt/lib/libunicon.libs
	$(RM) -r pic
