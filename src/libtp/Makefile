# Makefile for libtp library
# No longer generated automatically from Makefile.in by configure.
# Instead, it relies on main unicon autconf results in ../../Makedefs

TOPDIR=../..

default: all

UNICON_TOP_BUILDDIR ?= $(TOPDIR)
include $(UNICON_TOP_BUILDDIR)/Makedefs

SHTOOL = $(srcdir)/shtool/shtool
RANLIB=ranlib

INCLUDES = -Iuri
DEFINES = -DHAVE_CONFIG_H -D_LIBTP_
#WARNINGS = -Wall -Werror -ansi
DEBUG = 
WARNINGS = 

#SUBDIRS = uri . tests
SUBDIRS = uri .

OBJS = tp.o util.o tpdunix.o tpdssl.o tpmdaytm.o tpmfinge.o tpmhttp.o  \
       tpmpop.o tpmsmtp.o
SRCS = tp.c util.c tpdunix.c tpdssl.c tpmdaytm.c tpmfinge.c tpmhttp.c  \
       tpmpop.c tpmsmtp.c
LIBURI = uri/liburi.a

all: Makefile
	@for dir in $(SUBDIRS); do \
	  if test "$$dir" = "."; then \
	    echo "Making the libtp library"; \
	    $(MAKE) libtp.a; \
	  else \
	    echo "Making $@ in $$dir"; \
	    (cd $$dir && $(MAKE)); \
	  fi; \
	done

HDRS = ../../rt/include/tp.h ../../rt/include/uri/uri.h

libtp.a:  $(OBJS) $(LIBURI)
	$(RM) $@
	$(SHTOOL) arx -C $(AR) rc $@ $(OBJS) $(LIBURI)
	$(RANLIB) $@
	$(CP) $@ ../../rt/lib/

# The objects include tp.h and uri/uri.h through ../../rt/include.
$(OBJS): | $(HDRS)

CP_HEADERS: $(HDRS)

../../rt/include/tp.h: tp.h
	$(CP) $(srcdir)/tp.h $@

../../rt/include/uri/uri.h: uri/uri.h
	@mkdir -p ../../rt/include/uri
	$(CP) $(srcdir)/uri/uri.h $@

$(LIBURI) uri:
	cd uri && $(MAKE)

clean:
	$(RM) libtp.a $(OBJS)

distclean:
	@for d in $(SUBDIRS); do \
	  if test "$$d" != "."; then \
	    (cd $$d && $(MAKE) $@); \
	  fi; \
	done
	$(RM) libtp.a $(OBJS)

dist: Makefile distclean
	$(SHTOOL) fixperm -v *; \
	V=`date "+%y%m%d"`; \
	echo "Building libtp-$V.tar.gz"; \
	$(SHTOOL) tarball -o libtp-$V.tar.gz -c 'gzip -9' \
                          -e 'CVS,\.cvsignore,\.[oa]$$,\.core$$,~$$,^\.#' .

%.o: %.c
	$(CMNT)@echo "   [TP] $<"
	$(SLNT)$(CC) $(CFLAGS) $(CPPFLAGS) -c $<

tp.o: tp.c $(AUTO_H) tp.h util.h uri/uri.h
tpdunix.o: tpdunix.c $(AUTO_H) ../h/config.h util.h tp.h uri/uri.h tpdunix.h
tpdssl.o: tpdssl.c $(AUTO_H) ../h/config.h util.h tp.h uri/uri.h tpdssl.h
tpmdaytm.o: tpmdaytm.c $(AUTO_H) ../h/config.h tp.h util.h uri/uri.h
tpmfinge.o: tpmfinge.c $(AUTO_H) ../h/config.h tp.h util.h uri/uri.h
tpmhttp.o: tpmhttp.c $(AUTO_H) ../h/config.h tp.h uri/uri.h util.h
tpmsmtp.o: tpmsmtp.c $(AUTO_H) ../h/config.h tp.h uri/uri.h util.h
util.o: util.c $(AUTO_H) ../h/config.h
