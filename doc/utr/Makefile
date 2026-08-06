#
# Makefile for unicon TR's
#
# This file is unfinished/incomplete.
#
# Compile/generate PDF and/or HTML version of Unicon TR's.
# HTML versions may be special-purpose, for Unicon IDE's online help.
#
# Preferred path for new/converted reports: RST via uscribe
# (``make html`` / ``make latex``). Legacy ``%.pdf: %.tex`` remains
# for older LaTeX-only sources.
#
# Under Fedora (e.g. 27 or 28), you may need to install texlive-tabulary,
# texlive-wrapfig, and texlive-changepage in order to build utr16.pdf
# and/or utr18.pdf.
#

TOPDIR=../..
UNICON_TOP_BUILDDIR ?= $(TOPDIR)
# Out of tree, srcdir is the source directory: pdflatex runs there, so
# that the sources find their files and images by their relative names,
# and writes its output into this directory.
srcdir ?= .
LATEX = cd $(srcdir) && pdflatex -output-directory=$(CURDIR)
# uscribe runs in the source directory too, and writes into this one.
USCRIBE_DIR = $(UNICON_TOP_BUILDDIR)/uni/uscribe
USCRIBE ?= $(USCRIBE_DIR)/uscribe
USCRIBE_RUN = cd $(srcdir) && $(abspath $(USCRIBE))
HTMLDIR = html
TEXDIR = latex
MANIFEST = utr.manifest
TITLE = Unicon Technical Reports

FILES=utr3.pdf utr15.pdf utr16.pdf utr18.pdf utr19.pdf utr22.pdf utr20.pdf utr23.pdf

.PHONY: html latex pdf-rst

all: $(FILES)

# RST reports listed in utr.manifest (currently UTR #24, #26–#29 and #31).
html: $(USCRIBE)
	mkdir -p $(HTMLDIR)
	-cp -f *.pdf $(srcdir)/*.pdf $(HTMLDIR)/ 2>/dev/null || true
	$(USCRIBE_RUN) --manifest=$(MANIFEST) --title="$(TITLE)" \
		--targetDir=$(CURDIR)/$(HTMLDIR) --format=html

latex: $(USCRIBE)
	mkdir -p $(TEXDIR)
	$(USCRIBE_RUN) --manifest=$(MANIFEST) --title="$(TITLE)" \
		--targetDir=$(CURDIR)/$(TEXDIR) --format=latex

pdf-rst: $(USCRIBE)
	mkdir -p $(HTMLDIR)
	-cp -f *.pdf $(srcdir)/*.pdf $(HTMLDIR)/ 2>/dev/null || true
	$(USCRIBE_RUN) --manifest=$(MANIFEST) --title="$(TITLE)" \
		--targetDir=$(CURDIR)/$(HTMLDIR) --format=pdf

$(USCRIBE):
	$(MAKE) -C $(USCRIBE_DIR)

htmlean: htmlean.icn
	unicon -o $@ $<


utr9c.html: utr9c.pdf htmlean
	pdftohtml -noframes utr9c.pdf
	./htmlean utr9c.html

utr9c.pdf: utr9.tex
	$(LATEX) utr9.tex
	mv utr9.pdf utr9c.pdf

%.pdf: %.tex
	$(LATEX) $(notdir $<)

Clean clean:
	rm -f  utr*.png utr*.jpg *.log *.out htmlean $(FILES)
	rm -rf $(HTMLDIR) $(TEXDIR)
