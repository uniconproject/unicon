TOPDIR=..

default: all

# Each directory's make runs on its own, so "make -j" builds the
# directories below side by side. A directory waits for the ones whose
# class database (uniclass.*) and ucode it imports or links.
UNI_PARALLEL=1

UNICON_TOP_BUILDDIR ?= $(TOPDIR)
include $(UNICON_TOP_BUILDDIR)/Makedefs
include $(UNICON_TOP_BUILDDIR)/Makedefs.uni

NOGRAPHICS=udb parser progs unidep util unidoc uscribe uflex ulsp

.PHONY: all unicon lib xml gui 3d ui ivib nographics graphics \
	udbtools uniprogs $(NOGRAPHICS)

# graphics is first so that gui, which the long ivib link waits for, is
# among the first directories a parallel make starts.
all: $(GRAPHICS) nographics $(UDBTOOLS)

unicon:
	$(MAKE) -C unicon

lib: unicon
	$(MAKE) -C lib

xml gui 3d udb parser util uscribe uflex: lib
	$(MAKE) -C $@

progs: xml
	$(MAKE) -C progs

unidep unidoc: parser
	$(MAKE) -C $@

ulsp: unidoc
	$(MAKE) -C ulsp

nographics: xml $(NOGRAPHICS)

# udb/lib is built by udb, too.
udbtools: udb
	$(MAKE) -C udb tools

uniprogs: progs

# ide builds ui here and ivib in ide/ivib; neither uses the other.
ui ivib: gui
	$(MAKE) -C ide $@

graphics: ui ivib 3d

# clean, Clean, and Pure remove what this tree built, including copies
# installed under bin/. Configure output is not here.
clean Clean Pure:
	cd unicon && $(MAKE) Clean
	cd udb && $(MAKE) Clean
	cd udb && $(MAKE) cleantools
	cd lib && $(MAKE) clean
	cd gui && $(MAKE) clean
	cd xml && $(MAKE) clean
	cd parser && $(MAKE) clean
	cd unidep && $(MAKE) clean
	cd progs && $(MAKE) clean
	cd util && $(MAKE) clean
	cd unidoc && $(MAKE) clean
	cd unidoc/parlett && $(MAKE) clean
	cd unidoc/parlett/docs && $(MAKE) clean
	cd uscribe && $(MAKE) clean
	cd ide && $(MAKE) clean
	cd 3d && $(MAKE) clean
	cd ulsp && $(MAKE) clean
	cd uflex && $(MAKE) clean
