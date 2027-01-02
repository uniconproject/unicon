BASE=../..
UNICON_TOP_BUILDDIR ?= $(BASE)
include $(UNICON_TOP_BUILDDIR)/Makedefs.uni

.PHONY: all clean deps ucd

UFILES=gui.u file_dlg.u db.u \
 address.u base64handler.u basicclasscoding.u class.u classcoding.u \
 cltable.u comparator.u complex.u compoundedit.u contentdisposition.u contenttype.u \
 cvsuser.u cvsutil.u decode.u encode.u encodinghandler.u error.u format.u FxPt.u \
 fcn_util.u group.u httpclient.u json.u langprocs.u listener.u \
 mailbox.u mailmisc.u mapbytes.u message.u messagehandler.u method.u \
 money.u msg.u multipart.u multiparthandler.u netclient.u noophandler.u object.u \
 packetspec.u icmp.u igmp.u ssh.u \
 popclient.u predicat.u process.u pushback.u qsort.u quotedprintablehandler.u \
 rfc822parser.u runnable.u args.u blockread.u notifier.u \
 selectiveclasscoding.u sem.u setfields.u shm.u smtpclient.u scan_util.u \
 stringbuff.u misc_util.u heap.u str_util.u str_replacer.u \
 texthandler.u time.u timezone.u typehandler.u \
 undoableedit.u undomanager.u url.u webup.u \
 notification.u md5.u crypto.u httprequest.u httpresponse.u exception.u \
 thread.u matrix_util.u struct.u db_util.u database.u addressdb.u \
 union.u pdb_util.u propertydb.u property.u utf8.u unittest.u jsonrpc.u logger.u \
 yaml.u unicode.u framing.u lsp.u dap.u tryrun.u httpserver.u

# COPYINS are library files copied in from other directories for
# organizational purposes. Inspired by ipl/lib.  They have to be
# compiled in this directory in order for the class specification
# database to work.
COPYINS=selection3D.u

all: $(UFILES) $(COPYINS)

selection3D.u: ../3d/selection3D.icn
	$(UNICON) $(UFLAGS) -c $<

yaml.u: yaml.icn json.u
	$(UNICON) $(UFLAGS) -c $<

httpserver.u: httpserver.icn json.u
	$(UNICON) $(UFLAGS) -c $<

utf8.u: utf8.icn classobject.u
	$(UNICON) $(UFLAGS) -c $<

unicode.u: unicode.icn ucd.icn
	$(UNICON) $(UFLAGS) -c $<

# ucd.icn holds the character classes of the unicode package, from the
# Unicode Character Database.  "make ucd" writes it again from
# UnicodeData.txt and emoji-test.txt, and replaces it only when mkucd
# succeeds.
UCDFILE ?= $(srcdir)/../../doc/utr/utf8/UnicodeData.txt
UCDVERSION ?= 13.0
EMOJIFILE ?= $(srcdir)/../../doc/utr/utf8/emoji-test.txt
EMOJIVERSION ?= 18.0

ucd: mkucd
	./mkucd $(UCDFILE) $(UCDVERSION) $(EMOJIFILE) $(EMOJIVERSION) > ucd.new || \
		{ $(RM) ucd.new; false; }
	mv ucd.new $(srcdir)/ucd.icn

mkucd: mkucd.icn
	$(UNICON) -s -o mkucd $<

classobject.u: classobject.icn errorsystem.u
	$(UNICON) $(UFLAGS) -c $<

errorsystem.u: errorsystem.icn runtimeerrors.u utilities.u
	$(UNICON) $(UFLAGS) -c $<

runtimeerrors.u: runtimeerrors.icn
	$(UNICON) $(UFLAGS) -c $<

utilities.u: utilities.icn
	$(UNICON) $(UFLAGS) -c $<

deps:
	cd $(srcdir) && $(abspath $(UNIDEP)) *.icn -nb -f deps.out

deps.out: ;

clean:
	$(RM) *.u uniclass.dir uniclass.pag uniclass.db mkucd

tar:
	tar zcvf guifiles.tgz gui.icn makefile *.icn

include $(srcdir)/deps.out
