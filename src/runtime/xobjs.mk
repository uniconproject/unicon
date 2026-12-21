# The objects of the interpreter's run-time system, which iconx and
# libunicon (src/libunicon) are built from.

XOBJS=	xcnv.$(O)     xdata.$(O)    xdef.$(O)     xerrmsg.$(O)  xextcall.$(O) xfconv.$(O)  \
	xfload.$(O)   xfmath.$(O)   xfmisc.$(O)   xfmonitr.$(O) xfscan.$(O)   xfstr.$(O)   \
	xfstranl.$(O) xfstruct.$(O) xfsys.$(O)    xfwindow.$(O) xfwindow3d.$(O) ximain.$(O) ximisc.$(O) \
	xinit.$(O)    xinterp.$(O)  xinvoke.$(O)  xfdb.$(O)     xkeyword.$(O) xlmisc.$(O)  \
	xoarith.$(O)  xoasgn.$(O)   xocat.$(O)    xocomp.$(O)	xomisc.$(O)   xoref.$(O)   \
	xoset.$(O)    xovalue.$(O)  xralc.$(O)    xrcoexpr.$(O) xrcomp.$(O)   xrdb.$(O)    \
	xrdebug.$(O)  xrlocal.$(O)  xrlrgint.$(O) xrmemmgt.$(O) xrmisc.$(O)   xrstruct.$(O)\
	xrsys.$(O)    xrgfxsys.$(O) xrwinsys.$(O) xrwindow.$(O) xfxtra.$(O)   xrwinrsc.$(O)\
	xrposix.$(O)  xrmsg.$(O)    xraudio.$(O)

# What the objects include besides HDRS.  The including Makefile defines
# HDRS and finds the .r and .ri files by its rules or vpath.
GRAPHICSHDRS = ../h/graphics.h ../h/xwin.h ../h/sdlwin.h ../h/ucanvas.h ../h/usdlwin.h \
	../h/corefont.h
GRAPHICSRI = rxwin.ri rmswin.ri rsdlwin.ri rwin3d.ri ropengl.ri \
	r3dfront.ri rglcore.ri r3dmodel.ri r3dgltf.ri

xdata.$(O): data.r $(HDRS) ../h/kdefs.h ../h/fdefs.h ../h/odefs.h
xfsys.$(O): fsys.r $(HDRS) $(GRAPHICSHDRS)
xfwindow.$(O): fwindow.r $(HDRS) $(GRAPHICSHDRS)
xfwindow3d.$(O): fwindow3d.r $(HDRS) $(GRAPHICSHDRS)
xkeyword.$(O): keyword.r $(HDRS) ../h/feature.h ../h/revision.h
xrposix.$(O): rposix.r rcrypto.ri $(HDRS) ../h/posix.h
xrmsg.$(O): rmsg.r $(HDRS) ../h/messagin.h
xfxtra.$(O): fxtra.r $(HDRS) ../h/posix.h fxposix.ri fxpattrn.ri fxaudio.ri
xrgfxsys.$(O): rgfxsys.r $(HDRS) $(GRAPHICSHDRS)
xrwinsys.$(O): rwinsys.r $(HDRS) $(GRAPHICSHDRS) $(GRAPHICSRI)
xrwindow.$(O): rwindow.r $(HDRS) $(GRAPHICSHDRS)
xrwinrsc.$(O): rwinrsc.r $(HDRS) $(GRAPHICSHDRS) rxrsc.ri
