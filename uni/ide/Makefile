# makefile for v2-gui Unicon IDE

BASE=../..
UNICON_TOP_BUILDDIR ?= $(BASE)
include $(UNICON_TOP_BUILDDIR)/Makedefs.uni

UFLAGS=-s -c -u -N
UFLAGS2=-s -c -N

SRC=ui.icn ide.icn hfiledialog.icn idelsp.icn codetext.icn popup.icn places.icn \
	buffertextlist.icn buffertabset.icn \
	buffertabitem.icn mainbar.icn modified.icn preferences.icn \
	templates.icn definitions.icn uproject.icn project.icn \
	classbrowser.icn utags.icn bufferio.icn \
	findbar.icn pattern.icn about.icn colours.icn ptyDispatcher.icn \
	editmenu.icn commands.icn scheme.icn hilite.icn autoindent.icn \
	imgs.icn toolbtn.icn statusbar.icn output.icn chrome.icn idedebug.icn debugpane.icn runconsole.icn \
	childproc.icn idebuild.icn tryeval.icn trypane.icn \
	termscreen.icn termkeys.icn termglyph.icn termpane.icn \
	session.icn linediff.icn question.icn idefiles.icn \
	recovery.icn iderecovery.icn \
	folder.icn filetree.icn idefolder.icn \
	idesearch.icn \
	gitstatus.icn idegit.icn \
	chartext.icn bidi.icn drawtext.icn

OBJ=chartext.u bidi.u drawtext.u \
	ui.u ide.u hfiledialog.u idelsp.u codetext.u popup.u places.u buffertextlist.u buffertabset.u buffertabitem.u \
	mainbar.u modified.u preferences.u templates.u definitions.u \
	uproject.u project.u classbrowser.u utags.u findbar.u pattern.u \
	session.u linediff.u question.u idefiles.u \
	recovery.u iderecovery.u \
	folder.u filetree.u idefolder.u idesearch.u \
	gitstatus.u idegit.u \
	about.u colours.u ptyDispatcher.u editmenu.u bufferio.u commands.u \
	scheme.u hilite.u autoindent.u imgs.u toolbtn.u statusbar.u output.u chrome.u idedebug.u debugpane.u runconsole.u childproc.u idebuild.u tryeval.u trypane.u \
	termscreen.u termkeys.u termglyph.u termpane.u

.PHONY: ivib

all: ivib ui

ivib:
	cd ivib && $(MAKE)

ui:	$(OBJ)
	$(UC) $(DASHG) -o ui $(OBJ)
	$(CP) ui$(EXE) ../../bin

editmenu.u: editmenu.icn
	$(UC) $(UFLAGS) $<


ide.u: ide.icn
	$(UC) $(UFLAGS) $<

hfiledialog.u: hfiledialog.icn
	$(UC) $(UFLAGS) $<

idelsp.u: idelsp.icn
	$(UC) $(UFLAGS) $<

codetext.u: codetext.icn
	$(UC) $(UFLAGS) $<

popup.u: popup.icn
	$(UC) $(UFLAGS) $<

places.u: places.icn
	$(UC) $(UFLAGS) $<

project.u: project.icn
	$(UC) $(UFLAGS) $<

about.u: about.icn
	$(UC) $(UFLAGS) $<

colours.u: colours.icn
	$(UC) $(UFLAGS) $<

buffertextlist.u: buffertextlist.icn ideh.icn ../gui/editabletextlist.icn
	$(UC) $(UFLAGS) $<

buffertabitem.u: buffertabitem.icn
	$(UC) $(UFLAGS) $<

buffertabset.u: buffertabset.icn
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

findbar.u: findbar.icn
	$(UC) $(UFLAGS) $<

pattern.u: pattern.icn
	$(UC) $(UFLAGS) $<

ptyDispatcher.u: ptyDispatcher.icn
	$(UC) $(UFLAGS) $<

bufferio.u: bufferio.icn
	$(UC) $(UFLAGS) $<

commands.u: commands.icn
	$(UC) $(UFLAGS) $<

session.u: session.icn
	$(UC) $(UFLAGS) $<

linediff.u: linediff.icn
	$(UC) $(UFLAGS) $<

question.u: question.icn
	$(UC) $(UFLAGS) $<

recovery.u: recovery.icn
	$(UC) $(UFLAGS) $<

iderecovery.u: iderecovery.icn
	$(UC) $(UFLAGS) $<

idefiles.u: idefiles.icn
	$(UC) $(UFLAGS) $<

folder.u: folder.icn
	$(UC) $(UFLAGS) $<

filetree.u: filetree.icn
	$(UC) $(UFLAGS) $<

idefolder.u: idefolder.icn
	$(UC) $(UFLAGS) $<

idesearch.u: idesearch.icn
	$(UC) $(UFLAGS) $<

gitstatus.u: gitstatus.icn
	$(UC) $(UFLAGS) $<

idegit.u: idegit.icn
	$(UC) $(UFLAGS) $<

scheme.u: scheme.icn
	$(UC) $(UFLAGS) $<

hilite.u: hilite.icn
	$(UC) $(UFLAGS) $<

autoindent.u: autoindent.icn
	$(UC) $(UFLAGS) $<

imgs.u: imgs.icn
	$(UC) $(UFLAGS) $<

toolbtn.u: toolbtn.icn
	$(UC) $(UFLAGS) $<

statusbar.u: statusbar.icn
	$(UC) $(UFLAGS) $<

output.u: output.icn
	$(UC) $(UFLAGS) $<

chrome.u: chrome.icn ideh.icn
	$(UC) $(UFLAGS) $<

idedebug.u: idedebug.icn ideh.icn
	$(UC) $(UFLAGS) $<

debugpane.u: debugpane.icn output.icn drawtext.icn
	$(UC) $(UFLAGS) $<

runconsole.u: runconsole.icn debugpane.icn output.icn
	$(UC) $(UFLAGS) $<

childproc.u: childproc.icn
	$(UC) $(UFLAGS) $<

idebuild.u: idebuild.icn childproc.icn debugpane.icn output.icn
	$(UC) $(UFLAGS) $<

tryeval.u: tryeval.icn childproc.icn
	$(UC) $(UFLAGS) $<

trypane.u: trypane.icn tryeval.icn idebuild.icn debugpane.icn output.icn
	$(UC) $(UFLAGS) $<

termscreen.u: termscreen.icn chartext.icn
	$(UC) $(UFLAGS) $<

termkeys.u: termkeys.icn
	$(UC) $(UFLAGS) $<

termglyph.u: termglyph.icn
	$(UC) $(UFLAGS) $<

termpane.u: termpane.icn termscreen.icn childproc.icn idebuild.icn chrome.icn ideh.icn
	$(UC) $(UFLAGS) $<

chartext.u: chartext.icn
	$(UC) $(UFLAGS) $<

bidi.u: bidi.icn
	$(UC) $(UFLAGS) $<

drawtext.u: drawtext.icn chartext.icn bidi.icn
	$(UC) $(UFLAGS) $<

classbrowser.u: classbrowser.icn
	$(UC) $(UFLAGS2) $<

utags.u: utags.icn
	$(UC) $(UFLAGS2) $<

ui.u: ui.icn
	$(UC) $(UFLAGS) $<

ui.exe: ui

clean :
	$(RM) *.u uniclass.dir uniclass.pag uniclass.db ui$(EXE)
	cd ivib && $(MAKE) clean
