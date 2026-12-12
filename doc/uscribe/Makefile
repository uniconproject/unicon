# uscribe User Guide (doc/uscribe)
# Built with uscribe from uni/uscribe/

SHELL=/bin/sh
TOPDIR=../..
UNICON_TOP_BUILDDIR ?= $(TOPDIR)
include $(UNICON_TOP_BUILDDIR)/Makedefs

# uscribe runs in the source directory, so that it finds the guide's
# files by their relative names, and writes into this one.
USCRIBE_DIR = $(UNICON_TOP_BUILDDIR)/uni/uscribe
USCRIBE ?= $(USCRIBE_DIR)/uscribe
USCRIBE_RUN = cd $(srcdir) && $(abspath $(USCRIBE))
OUTDIR = out
THEME ?= basic
USCRIBE_FLAGS = --targetDir=$(CURDIR)/$(OUTDIR)

.PHONY: all html latex pdf basic classic dark clean report-examples

default: html
all: html

html: $(USCRIBE)
	mkdir -p $(OUTDIR)/images
	-cp -f $(srcdir)/images/* $(OUTDIR)/images/ 2>/dev/null || true
	$(USCRIBE_RUN) $(USCRIBE_FLAGS) --theme=$(THEME)
	$(MAKE) report-examples THEME=$(THEME)

# Standalone report fixtures linked from reports.rst
report-examples: $(USCRIBE)
	mkdir -p $(OUTDIR)/ex-one-report $(OUTDIR)/ex-reports
	$(USCRIBE_RUN) --manifest=report-example.manifest \
		--config=report-example.conf \
		--theme=$(THEME) \
		--targetDir=$(CURDIR)/$(OUTDIR)/ex-one-report
	$(USCRIBE_RUN) --manifest=reports-example.manifest \
		--config=reports-example.conf \
		--theme=$(THEME) \
		--targetDir=$(CURDIR)/$(OUTDIR)/ex-reports

latex: $(USCRIBE)
	mkdir -p $(OUTDIR)/images
	-cp -f $(srcdir)/images/* $(OUTDIR)/images/ 2>/dev/null || true
	$(USCRIBE_RUN) --format=latex $(USCRIBE_FLAGS)

pdf: $(USCRIBE)
	mkdir -p $(OUTDIR)/images
	-cp -f $(srcdir)/images/* $(OUTDIR)/images/ 2>/dev/null || true
	$(USCRIBE_RUN) --format=pdf $(USCRIBE_FLAGS)

basic:
	$(MAKE) html THEME=basic

classic:
	$(MAKE) html THEME=classic

dark:
	$(MAKE) html THEME=dark

$(USCRIBE):
	$(MAKE) -C $(USCRIBE_DIR)

clean:
	rm -rf $(OUTDIR)
