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
