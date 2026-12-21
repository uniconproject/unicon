# makefile for v2-gui Unicon IDE

BASE=../..
UNICON_TOP_BUILDDIR ?= $(BASE)
include $(UNICON_TOP_BUILDDIR)/Makedefs.uni

# needed to link idol.u, which comes with the sources. IPATH is read by
# icont, so on Windows the source directory is given as pwd -W writes it,
# and MSYS2 is told to pass IPATH as it is: it would read the drive's
# colon as a separator and turn the rest into a path under MSYS2's root.
IDOLDIR := $(shell cd $(srcdir)/../unicon && (pwd -W 2>/dev/null || pwd))
export IPATH:=$(UNI)/unicon;$(IDOLDIR)
export MSYS2_ENV_CONV_EXCL:=IPATH$(if $(MSYS2_ENV_CONV_EXCL),;$(MSYS2_ENV_CONV_EXCL))

# nothing to configure here yet

UFLAGS=-s -c -u -N
UFLAGS2=-s -c -N

SRC=ui.icn ide.icn hfiledialog.icn buffertextlist.icn buffertabset.icn \
	buffertabitem.icn mainbar.icn modified.icn preferences.icn \
	templates.icn definitions.icn uproject.icn \
	classbrowser.icn tree.icn imgs.icn utags.icn matchparen.icn \
	qu_replace.icn online.icn about.icn is_binary.icn ptyDispatcher.icn \
	shelletl.icn funclookup.icn ivibtab.icn

OBJ=ui.u ide.u hfiledialog.u buffertextlist.u buffertabset.u buffertabitem.u \
	mainbar.u modified.u preferences.u templates.u definitions.u \
	uproject.u classbrowser.u imgs.u utags.u matchparen.u qu_replace.u \
	online.u about.u is_binary.u ptyDispatcher.u shelletl.u funclookup.u \
	ivibtab.u

.PHONY: ivib FORCE

all: ivib ui

ivib: ivib/ivib$(EXE)

# The ivib program is rebuilt whenever any of its ucode files change.
ivib/ivib$(EXE): FORCE
	cd ivib && $(MAKE)

# ui links the ivib ucode files (see ivibtab.icn).
ui:	$(OBJ) ivib/ivib$(EXE)
	$(UC) $(DASHG) -o ui $(OBJ)
	$(CP) ui$(EXE) ../../bin

funclookup.u: funclookup.icn
	$(UC) $(UFLAGS) $<


ide.u: ide.icn
	$(UC) $(UFLAGS) $<

hfiledialog.u: hfiledialog.icn
	$(UC) $(UFLAGS) $<

online.u: online.icn
	$(UC) $(UFLAGS) $<

about.u: about.icn
	$(UC) $(UFLAGS) $<

is_binary.u: is_binary.icn
	$(UC) $(UFLAGS) $<

buffertextlist.u: buffertextlist.icn ../gui/editabletextlist.icn
	$(UC) $(UFLAGS) $<

buffertabitem.u: buffertabitem.icn
	$(UC) $(UFLAGS) $<

buffertabset.u: buffertabset.icn
	$(UC) $(UFLAGS) $<

matchparen.u: matchparen.icn
	$(UC) $(UFLAGS) $<

preferences.u: preferences.icn
	$(UC) $(UFLAGS) $<

mainbar.u: mainbar.icn
	$(UC) $(UFLAGS) $<

templates.u: templates.icn
	$(UC) $(UFLAGS) $<

definitions.u: definitions.icn
	$(UC) $(UFLAGS) $<

uproject.u: uproject.icn
	$(UC) $(UFLAGS) $<

qu_replace.u: qu_replace.icn
	$(UC) $(UFLAGS) $<

ptyDispatcher.u: ptyDispatcher.icn
	$(UC) $(UFLAGS) $<

shelletl.u: shelletl.icn
	$(UC) $(UFLAGS) $<

#idol.u: idol.icn
#	$(UC) $(UFLAGS2) idol

#preproce.u: preproce.icn
#	$(UC) $(UFLAGS2) preproce

#yyerror.u: yyerror.icn
#	$(UC) $(UFLAGS2) yyerror

#unicon.u: unicon.icn
#	$(UC) $(UFLAGS2) unicon

classbrowser.u: classbrowser.icn  imgs.u
	$(UC) $(UFLAGS2) $<

ivibtab.u: ivibtab.icn
	$(UC) $(UFLAGS) ivibtab

#tree.u: tree.icn
#	$(UC) $(UFLAGS2) tree

utags.u: utags.icn
	$(UC) $(UFLAGS2) $<

ui.u: ui.icn
	$(UC) $(UFLAGS) $<

ui.exe: ui

clean :
	$(RM) *.u uniclass.dir uniclass.pag uniclass.db ui$(EXE)
	cd ivib && $(MAKE) clean
