TOPDIR=../..

default: all

UNICON_TOP_BUILDDIR ?= $(TOPDIR)
include $(UNICON_TOP_BUILDDIR)/Makedefs

HDRS= $(AUTO_H) ../h/define.h ../h/config.h ../h/cstructs.h ../h/mproto.h \
	  ../h/typedefs.h ../h/proto.h ../h/cpuconf.h

OBJS=   long.$(O) getopt.$(O) time.$(O) filepart.$(O) identify.$(O) strtbl.$(O) rtdb.$(O)\
	mlocal.$(O) literals.$(O) rswitch.$(O) alloc.$(O) corefont.$(O) \
	save.$(O) redirerr.$(O) xwindow.$(O) dlrgint.$(O) ipp.$(O) drawstring3d.$(O) \
	ssl_dtls.$(O) entropy.$(O) xftsupp.$(O) ucanvas.$(O) usdlwin.$(O) \
	uwinfont.$(O) cstack.$(O) rnetns.$(O)

PROGS= libucommon.a doincl$(EXE) patchstr$(EXE) libuconsole.a $(LIBWUCONSOLE)

all: $(PROGS) 

# Out of tree, the programs look for library sources and include files
# in the source tree too (see unisrcroot in mlocal.c).
ifneq ($(abspath $(TOPDIR)),$(abspath $(UNICON_TOP_BUILDDIR)))
# pwd -W, in MSYS, gives the path as a Windows program opens it.
SRCROOT := $(shell cd $(TOPDIR) && (pwd -W 2>/dev/null || pwd))
mlocal.$(O): CPPFLAGS += -DUniconSrcRoot='"$(SRCROOT)"'
endif

# auto.h and revision.h are in the build directory, which -I names.
doincl$(EXE):doincl.$(O) ../h/rt.h
	$(CC) $(CPPFLAGS) $(LDFLAGS) -o doincl doincl.$(O)
	-./doincl -I $(dir $(AUTO_H)) -o ../../rt/include/rt.h $(filter %/rt.h,$^)

# TODO: if the above rule doesn't work on windows we have to make switch to the rule below
TMPdoincl.exe:     doincl.$(O)
	$(CC) $(CPPFLAGS) $(LDFLAGS) -o doincl.exe doincl.$(O) -Llibc -Lkernel64 -Lntdll -Luser64 -Lgdi64 -Lwinspool -Lcomdlg64 -LVERSION


patchstr$(EXE): patchstr.$(O)
		$(CC) $(CPPFLAGS) $(LDFLAGS) -o patchstr patchstr.$(O)
		$(CP) patchstr$(EXE) ../../bin/
		$(STRIP) ../../bin/patchstr$(EXE)

# Console and GUI uconsole objects use different -D flags and distinct .o names,
# so they can build in parallel under make -j (no shared NTCONSOLE eval).
uconsole.$(O): uconsole.c $(HDRS)
	$(CMNT)@echo "   [COMMON] $<"
ifneq ($(NTCONDEP),)
	$(SLNT)$(CC) -DNTConsole -DMSWindows $(CPPFLAGS) $(CFLAGS) -c $<
else
	$(SLNT)$(CC) $(CPPFLAGS) $(CFLAGS) -c $<
endif

wuconsole.$(O): uconsole.c $(HDRS)
	$(CMNT)@echo "   [COMMON] $<"
	$(SLNT)$(CC) -DMSWindows $(CPPFLAGS) $(CFLAGS) -c -o wuconsole.o $<

libucommon.a: $(OBJS) $(HDRS)
	$(RM) $@
	$(AR) q $@ $(OBJS)
	$(RANLIB) $@
	$(CP) $@ ../../rt/lib/

libuconsole.a: uconsole.$(O)
	$(RM) $@
	$(AR) q $@ uconsole.$(O)
	$(RANLIB) $@
	$(CP) $@ ../../rt/lib/

libwuconsole.a: wuconsole.$(O)
	$(RM) $@
	$(AR) q $@ wuconsole.$(O)
	$(RANLIB) $@
	$(CP) $@ ../../rt/lib/

common:         doincl$(EXE) patchstr$(EXE) ../h/rt.h
		./doincl -I $(dir $(AUTO_H)) -o ../../rt/include/rt.h $(filter %/rt.h,$^)

$(OBJS): $(HDRS)

dconsole.$(O): dconsole.c
	$(CMNT)@echo "   [COMMON] $<"
	$(SLNT) $(CC) $(CPPFLAGS) $(CFLAGS) -DMSWindows -c $<

%.$(O): %.c
	$(CMNT)@echo "   [COMMON] $<"
	$(SLNT)$(CC) $(CPPFLAGS) $(CFLAGS) -c $<

corefont.$(O): ../h/corefont.h coretab.h

identify.$(O): ../h/version.h

ucanvas.$(O): ../h/ucanvas.h ../h/corefont.h ../h/uwinfont.h

uwinfont.$(O): ../h/uwinfont.h

usdlwin.$(O): ../h/ucanvas.h ../h/usdlwin.h

ipp.$(O): ../h/feature.h

literals.$(O): ../h/esctab.h

rtdb.$(O): ../h/version.h icontype.h

xftsupp.$(O): ../h/corefont.h

#FIX: we are using $(O) everywhere but the string below is hardcoded to .o
drawstring3d.$(O): drawstring3d.cc
	$(SLNT)set -- $(CXX); \
	if command -v "$$1" >/dev/null 2>&1; then \
		echo "Got C++, building drawstring3d.o"; \
		$(CXX) -c $(CPPFLAGS) $(CXXFLAGS) -o drawstring3d.o $<; \
	else \
		echo "No C++, too bad"; \
		echo "extern void syserr(char*); int cpp_drawstring3d(double x, double y, double z, char *s, char *f, int t, int size, void **tfont) { syserr(\"no C++; it is required for 3d fonts\"); return -1; } " > drawstring3d.c ; \
		$(CC) -c $(CPPFLAGS) $(CFLAGS) drawstring3d.c; \
		rm drawstring3d.c ; \
	fi

dlrgint.$(O): $(AUTO_H) ../h/rproto.h ../h/rexterns.h ../h/rmacros.h ../h/rstructs.h

rnetns.$(O): $(AUTO_H) ../h/config.h ../h/rstructs.h

xwindow.$(O): $(AUTO_H) ../h/graphics.h ../h/xwin.h

rswitch.$(O): $(RSWITCH_SRC)
	$(CMNT)@echo "   [COMMON] rswitch ($<)"
	$(SLNT)$(CC) $(CPPFLAGS) $(CFLAGS) -Wno-unused-command-line-argument -c -o $@ $<

distclean clean:
	$(RM) $(PROGS) *.o core junk*


#  The following section is needed if changes are made to the Icon grammar,
#  but it is not run as part of the normal installation process.  If it is
#  needed, it is run by changing ../icont/Makefile and/or ../iconc/Makefile;
#  see the comments there for details.  icont must be in the search path
#  for this section to work.

gfiles:			lextab.h yacctok.h fixgram pscript

lextab.h yacctok.h:	tokens.txt op.txt mktoktab
			./mktoktab

mktoktab:		mktoktab.icn
			icont -s mktoktab.icn

fixgram:		fixgram.icn
			icont -s fixgram.icn

pscript:		pscript.icn
			icont -s pscript.icn

#  The following section is commented out because it does not need to be
#  performed unless changes are made to typespec.txt. Such changes
#  and are not part of the installation process.  However, if the
#  distribution files are unloaded in a fashion such that their dates
#  are not set properly, the following section would be attempted.
#
#  Note that if any changes are made to the file mentioned above, the
#  comment characters at the beginning of the following lines should be
#  removed.
#
#  Note that icont must be on your search path for this.
#
#
#icontype.h: typespec.txt typespec
#	typespec <typespec.txt >icontype.h
#
#typespec: typespec.icn
#	icont typespec
