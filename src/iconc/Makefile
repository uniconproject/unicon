#  Makefile for the Icon compiler, iconc.
#

TOPDIR=../..

default: all

UNICON_TOP_BUILDDIR ?= $(TOPDIR)
include $(UNICON_TOP_BUILDDIR)/Makedefs


OBJS=		cmain.o clocal.o ctrans.o dbase.o clex.o\
		cparse.o csym.o cmem.o ctree.o ccode.o ccomp.o\
		ivalues.o codegen.o fixcode.o inline.o chkinv.o\
		typinfer.o lifetime.o incheck.o vtbl.o tv.o wop.o ca.o\
		util.o yyerror.o

all:		$(UNICONC)


$(UNICONC):		$(OBJS) ../../rt/lib/libucommon.a
		$(CC) $(LDFLAGS) -o $(UNICONC)  $(OBJS) -lucommon
		$(CP) $(UNICONC)$(EXE) ../../bin
		$(STRIP) ../../bin/$(UNICONC)$(EXE)

$(OBJS):	../h/config.h ../h/cpuconf.h ../h/cstructs.h ../h/define.h\
		../h/proto.h ../h/mproto.h ../h/typedefs.h ../h/gsupport.h \
		ccode.h cglobals.h cproto.h csym.h ctrans.h ctree.h

%.o: %.c
	$(CMNT)@echo "   [ICONC] $<"
	$(SLNT)$(CC) $(CFLAGS) $(CPPFLAGS) -c $<

# ccomp_param.h is generated under UNICON_TOP_BUILDDIR.  -I comes first so
# that header is chosen over one left in the source tree.
ccomp.o:	ccomp.c $(UNICON_TOP_BUILDDIR)/src/iconc/ccomp_param.h
		$(CC) $(CFLAGS) -I$(UNICON_TOP_BUILDDIR)/src/iconc $(CPPFLAGS) \
			-DICONC_LIB="\"$(LIBS) $(XLIBS)\"" -c ccomp.c

ccode.o:	../h/lexdef.h ctoken.h tv.h
chkinv.o:	ctoken.h
clex.o:		../h/lexdef.h ../h/parserr.h ctoken.h \
		   ../common/lextab.h ../common/yylex.h ../common/error.h
clocal.o:	../h/config.h
cparse.o:	../h/lexdef.h
ctrans.o:	ctoken.h
ctree.o:	../h/lexdef.h ctoken.h
csym.o:		ctoken.h
dbase.o:	../h/lexdef.h
lifetime.o:	../h/lexdef.h ctoken.h
tv.o:		tv.h
typinfer.o:	../h/lexdef.h ctoken.h tv.h
types.o:	../h/lexdef.h ctoken.h

Pure Clean clean:
	$(RM) $(OBJS) $(UNICONC)$(EXE)

#  The following sections are commented out because they do not need to
#  be performed unless changes are made to cgrammar.c, ../h/grammar.h,
#  ../common/tokens.txt, or ../common/op.txt.  Such changes involve
#  modifications to the syntax of Icon and are not part of the installation
#  process. However, if the distribution files are unloaded in a fashion
#  such that their dates are not set properly, the following sections would
#  be attempted.
#
#  Note that if any changes are made to the files mentioned above, the comment
#  characters at the beginning of the following lines should be removed.
#  icont must be on your search path for these actions to work.
#
#../common/lextab.h ../common/yacctok.h ../common/fixgram ../common/pscript: \
#			../common/tokens.txt ../common/op.txt
#		cd ../common; make gfiles
#
#cparse.c ctoken.h:	cgram.g ../common/pscript
## expect 218 shift/reduce conflicts
#		yacc -d cgram.g
#		../common/pscript <y.tab.c >cparse.c
#		mv y.tab.h ctoken.h
#		rm -f y.tab.c
#
#cgram.g:	cgrammar.c ../h/define.h ../h/grammar.h \
#			../common/yacctok.h ../common/fixgram
#		$(CC) -E -C cgrammar.c | ../common/fixgram >cgram.g
