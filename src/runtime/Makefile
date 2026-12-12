#  Makefile for the (Un)Icon run-time system.

TOPDIR=../..

default: all

UNICON_TOP_BUILDDIR ?= $(TOPDIR)
include $(UNICON_TOP_BUILDDIR)/Makedefs

# The C files urtt writes here name the headers by their path from the
# source directory ("../h/...").
ifneq ($(srcdir),.)
CPPFLAGS += -I$(srcdir)
endif

# Parallel gcc in urtt: only pass -j N when known. Else omit -j so urtt uses MAKEFLAGS/RTT_JOBS (never force -j 1).
# Parent may export RTT_CC_JOBS (see src/Makefile). ?= keeps an env export from a parallel top-level make.
RTT_CC_JOBS ?= $(patsubst -j%,%,$(filter -j%,$(MAKEFLAGS)))
RTT_JFLAG := $(if $(strip $(RTT_CC_JOBS)),-j $(RTT_CC_JOBS),)


HDRS = ../h/define.h ../h/config.h ../h/typedefs.h ../h/monitor.h\
	  ../h/proto.h ../h/cstructs.h ../h/cpuconf.h ../h/grttin.h\
	  ../h/rmacros.h ../h/rexterns.h ../h/rstructs.h $(AUTO_H)\
	  ../h/rproto.h ../h/mproto.h ../h/version.h ../h/sys.h

GRAPHICSHDRS = ../h/graphics.h ../h/xwin.h ../h/sdlwin.h ../h/ucanvas.h ../h/usdlwin.h \
	../h/corefont.h
GRAPHICSRI = rxwin.ri rmswin.ri rsdlwin.ri rwin3d.ri ropengl.ri rd3d.ri

.PHONY: update_rev pgo-clean

# default: iconx

all:	interp_all comp_all

update_rev:
	@UNICON_TOP_BUILDDIR=$(UNICON_TOP_BUILDDIR) $(TOPDIR)/config/scripts/version.sh

####################################################################
#
# Make entries for iconx
#

XOBJS=	xcnv.$(O)     xdata.$(O)    xdef.$(O)     xerrmsg.$(O)  xextcall.$(O) xfconv.$(O)  \
	xfload.$(O)   xfmath.$(O)   xfmisc.$(O)   xfmonitr.$(O) xfscan.$(O)   xfstr.$(O)   \
	xfstranl.$(O) xfstruct.$(O) xfsys.$(O)    xfwindow.$(O) xfwindow3d.$(O) ximain.$(O) ximisc.$(O) \
	xinit.$(O)    xinterp.$(O)  xinvoke.$(O)  xfdb.$(O)     xkeyword.$(O) xlmisc.$(O)  \
	xoarith.$(O)  xoasgn.$(O)   xocat.$(O)    xocomp.$(O)	xomisc.$(O)   xoref.$(O)   \
	xoset.$(O)    xovalue.$(O)  xralc.$(O)    xrcoexpr.$(O) xrcomp.$(O)   xrdb.$(O)    \
	xrdebug.$(O)  xrlocal.$(O)  xrlrgint.$(O) xrmemmgt.$(O) xrmisc.$(O)   xrstruct.$(O)\
	xrsys.$(O)    xrgfxsys.$(O) xrwinsys.$(O) xrwindow.$(O) xfxtra.$(O)   xrwinrsc.$(O)\
	xrposix.$(O)  xrmsg.$(O)    xraudio.$(O)

# Compiler RTL objects from urtt (batched in one invocation); optional drawstring add-on.
RTL_COBJS=	cnv.$(O)     data.$(O)    def.$(O)     errmsg.$(O)  extcall.$(O) fconv.$(O)  \
	fload.$(O)   fmath.$(O)   fmisc.$(O)   fmonitr.$(O) fscan.$(O)   fstr.$(O)   \
	fstranl.$(O) fstruct.$(O) fsys.$(O)    fwindow.$(O) fwindow3d.$(O) imain.$(O) imisc.$(O) \
	init.$(O)    interp.$(O)  invoke.$(O)  fdb.$(O)     keyword.$(O) lmisc.$(O)  \
	oarith.$(O)  oasgn.$(O)   ocat.$(O)    ocomp.$(O)   omisc.$(O)   oref.$(O)   \
	oset.$(O)    ovalue.$(O)  ralc.$(O)    rcoexpr.$(O) rcomp.$(O)   rdb.$(O)    \
	rdebug.$(O)  rlocal.$(O)  rlrgint.$(O) rmemmgt.$(O) rmisc.$(O)   rstruct.$(O)\
	rsys.$(O)    rgfxsys.$(O) rwinsys.$(O) rwindow.$(O) fxtra.$(O)   rwinrsc.$(O)\
	rposix.$(O)  rmsg.$(O)    raudio.$(O)

COBJS=	$(RTL_COBJS) $(COMMONDRAWSTRING)

# All headers that affect any RTL .r translation (must match former explicit rules).
RTL_BATCH_DEPS = $(RTLSRC) $(HDRS) ../h/feature.h ../h/revision.h \
	../h/kdefs.h ../h/fdefs.h ../h/odefs.h \
	$(GRAPHICSHDRS) $(GRAPHICSRI) rxrsc.ri \
	../h/posix.h ../h/messagin.h \
	fxposix.ri fxpattrn.ri fxaudio.ri

# These files are affected by NTConsole on Windows
CONSOLEOBJS=  xrwindow.$(O) xrsys.$(O) xinit.$(O) xfwindow.$(O) xfsys.$(O) xrwinsys.$(O) xkeyword.$(O)

OBJS=	$(XOBJS) $(EXEICONTARGET)

# Profile-guided optimization (configure --enable-pgo).  PGO_CFLAGS and
# PGO_LDFLAGS are empty except when the "pgo" target of the top-level
# Makefile rebuilds iconx, instrumented and then with the profile.  Only
# the iconx objects (XOBJS) and the iconx link get them; the compiler
# run-time library (rt.a) is built without.
PGO_CFLAGS=
PGO_LDFLAGS=

interp_all: update_rev 
	$(MAKE) $(UNICONX)

# Some systems require global symbols to be left in iconx for loadfunc() to work
# but some versions of strip don't have the -x flag (e.g. strict POSIX compliance),
# so only use strip -x when it is known to be needed and available (MacOS).

ifneq ($(NTCONDEP),)
#
# Windows: console (iconx) and GUI (wiconx) share CONSOLEOBJS with different
# -DNTConsole flags.  A phony "delete then rebuild" prerequisite races under
# make -j (make decides .o files are current, then NTCON/WNTCON deletes them
# before the link).  Wipe in the recipe, then recursive make with NTCONSOLE
# on the command line so objects are remade before linking.
#
$(UNICONX) $(ICONXEXE): ../../rt/lib/libucommon.a ../../rt/lib/libuconsole.a ../../rt/lib/libgdbm.a ../../rt/lib/libtp.a icon.$(O)
	$(RM) $(CONSOLEOBJS)
	$(MAKE) NTCONSOLE="-DNTConsole -DMSWindows" $(UNICONX)-relink

.PHONY: $(UNICONX)-relink
$(UNICONX)-relink: $(OBJS)
	$(CC) $(LDFLAGS) $(WSUBSYS) $(WSTKLDFLAG) $(RLINK) -o $(UNICONX)  $(OBJS) $(XLIBS) $(RLIBS) $(XL) $(LIBSTDCPP) $(WGLIBS) -luconsole
	$(CP) $(UNICONX)$(EXE) ../../bin
	$(STRIP) ../../bin/$(UNICONX)$(EXE);

$(UNICONWX) $(WICONEXE): $(UNICONX) ../../rt/lib/libucommon.a ../../rt/lib/libwuconsole.a ../../rt/lib/libgdbm.a ../../rt/lib/libtp.a icon.$(O)
	$(RM) $(CONSOLEOBJS)
	$(MAKE) NTCONSOLE="-DMSWindows" $(UNICONWX)-relink

.PHONY: $(UNICONWX)-relink
$(UNICONWX)-relink: $(OBJS)
	$(CC) $(LDFLAGS) -Wl,--subsystem,windows $(WSTKLDFLAG) $(RLINK) -o $(UNICONWX)  $(OBJS) $(XLIBS) $(RLIBS) $(XL) $(LIBSTDCPP) $(WGLIBS) -lwuconsole
	$(CP) $(UNICONWX)$(EXE) ../../bin
	$(STRIP) ../../bin/$(UNICONWX)$(EXE);

else
# NTCONDEP is set to NTCON on windows only to add a dependency that sets NTCONSOLE
$(UNICONX) $(ICONXEXE): $(OBJS) ../../rt/lib/libucommon.a ../../rt/lib/libuconsole.a ../../rt/lib/libgdbm.a ../../rt/lib/libtp.a
	$(CC) $(LDFLAGS) $(PGO_LDFLAGS) $(WSUBSYS) $(WSTKLDFLAG) $(RLINK) -o $(UNICONX)  $(OBJS) $(XLIBS) $(RLIBS) $(XL) $(LIBSTDCPP) $(WGLIBS) -luconsole
	$(CP) $(UNICONX)$(EXE) ../../bin
	$(STRIP) ../../bin/$(UNICONX)$(EXE);

$(UNICONWX) $(WICONEXE): $(OBJS) ../../rt/lib/libucommon.a ../../rt/lib/libwuconsole.a ../../rt/lib/libgdbm.a ../../rt/lib/libtp.a
	$(CC) $(LDFLAGS) -Wl,--subsystem,windows $(WSTKLDFLAG) $(RLINK) -o $(UNICONWX)  $(OBJS) $(XLIBS) $(RLIBS) $(XL) $(LIBSTDCPP) $(WGLIBS) -lwuconsole
	$(CP) $(UNICONWX)$(EXE) ../../bin
	$(STRIP) ../../bin/$(UNICONWX)$(EXE);
endif

# prepare the icon for the executables
icon.$(O):
	$(CP) -u $(TOPDIR)/config/win32/gcc/icon.rc .
	$(CP) -u $(TOPDIR)/config/win32/gcc/unicon.ico .
	windres $(RCFLAGS) icon.rc icon.$(O)

# urtt's preprocessor does not see $(CPPFLAGS); pass -I so config.h finds auto.h (iconx and iconc).
x%.$(O): %.r $(HDRS)
	$(SLNT)$(RTT) $(RTT_JFLAG) $(NTCONSOLE) -x -I$(dir $(AUTO_H)) $<
	$(SLNT)$(CC) $(NTCONSOLE) $(CPPFLAGS) $(CFLAGS) $(PGO_CFLAGS) -c x$*.c
	$(SLNT)$(RM) x$*.c

xdata.$(O): data.r $(HDRS) ../h/kdefs.h ../h/fdefs.h ../h/odefs.h

xfsys.$(O): fsys.r $(HDRS) $(GRAPHICSHDRS)

xfwindow.$(O): fwindow.r $(HDRS) $(GRAPHICSHDRS)

xfwindow3d.$(O): fwindow3d.r $(HDRS) $(GRAPHICSHDRS)

# Pin the interpreter's opcode cases to 32-byte boundaries; see
# INTERP_CFLAGS in configure.ac.
xinterp.$(O): CFLAGS += $(INTERP_CFLAGS)

xkeyword.$(O): keyword.r $(HDRS) ../h/feature.h ../h/revision.h
	$(SLNT)$(RTT) $(RTT_JFLAG) $(NTCONSOLE) -x -I$(dir $(AUTO_H)) $<
	$(SLNT)$(CC) $(NTCONSOLE) $(CPPFLAGS) $(CFLAGS) $(PGO_CFLAGS) -c xkeyword.c
	$(SLNT)$(RM) xkeyword.c

xrposix.$(O): rposix.r rcrypto.ri $(HDRS) ../h/posix.h

xrmsg.$(O): rmsg.r $(HDRS) ../h/messagin.h

xfxtra.$(O): fxtra.r fxposix.ri fxaudio.ri $(HDRS) ../h/posix.h fxposix.ri fxpattrn.ri fxaudio.ri

xrgfxsys.$(O): rgfxsys.r $(HDRS) $(GRAPHICSHDRS)

xrwinsys.$(O): rwinsys.r $(HDRS) $(GRAPHICSHDRS) $(GRAPHICSRI)

xrwindow.$(O): rwindow.r $(HDRS) $(GRAPHICSHDRS)

xrwinrsc.$(O): rwinrsc.r $(HDRS) $(GRAPHICSHDRS) rxrsc.ri


####################################################################
#
# Make entries for the compiler library
#
# Order matches RTL_COBJS / COBJS (all compiler RTL .r files).
RTLSRC= cnv.r data.r def.r errmsg.r extcall.r fconv.r fload.r fmath.r\
	fmisc.r fmonitr.r fscan.r fstr.r fstranl.r fstruct.r\
	fsys.r fwindow.r fwindow3d.r imain.r imisc.r init.r interp.r invoke.r fdb.r keyword.r\
	lmisc.r oarith.r oasgn.r ocat.r ocomp.r omisc.r\
	oref.r oset.r ovalue.r ralc.r rcoexpr.r rcomp.r\
	rdb.r rdebug.r rlrgint.r rlocal.r rmemmgt.r rmisc.r rstruct.r\
	rsys.r rwinrsc.r rgfxsys.r rwinsys.r rwindow.r fxtra.r raudio.r\
	rposix.r rmsg.r

comp_all comp_all_uniconc: update_rev
	@echo "   [ICONC] This might take a while..."
	$(MAKE) rt.a

rt.a: ../../rt/lib/libucommon.a ../../rt/lib/libgdbm.a ../../rt/lib/libtp.a ../../rt/lib/libuconsole.a $(COBJS)
	$(CMNT) @echo [ICONC RTT] "-A -O ... # rt.a: "
	$(RTT) $(RTT_JFLAG) $(DASHS) -I$(dir $(AUTO_H)) -A -O  "$(COBJS) f_*.$(O) o_*$(O)"
	$(RANLIB) $@
	$(CP) rt.a ../common/dlrgint.$(O) ../../rt/lib/
	$(CP) rt.db ../../rt/lib/

# One urtt run for all compiler RTL sources: single rt.db load/dump; C compiles
# parallel in urtt (fork on Unix; _spawnvp on Windows).
compiler-rtl-stamp: $(RTL_BATCH_DEPS)
	$(CMNT)	@echo "   [ICONC RTT batch] $(RTLSRC)"
	$(RM) rt.db $(RTL_COBJS)
	$(SLNT)$(RTT) $(RTT_JFLAG) $(DASHS) $(WCONSOLE) -I$(dir $(AUTO_H)) -c -H "$(CC)" -O "$(CFLAGS) $(CPPFLAGS)" $(filter %.r,$^)

	@touch compiler-rtl-stamp

# Objects come from the stamp recipe; if you delete a single $(RTL_COBJS) by hand,
# also remove compiler-rtl-stamp (or run clean) so urtt runs again.
$(RTL_COBJS): compiler-rtl-stamp ;

../common/drawstring3d.o: ../common/drawstring3d.cc
	cd ../common; $(MAKE) drawstring3d.o

# Remove the iconx objects so that the pgo target of the top-level Makefile
# can rebuild them with other flags.
pgo-clean:
	$(RM) $(XOBJS)

Pure Clean clean:
	$(RM) *.$(O) compiler-rtl-stamp rtt_pch.h rtt_pch.h.gch rtt_pch.log
