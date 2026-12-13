#
# Name:   makefile
# Author: Clinton Jeffery
#
# This is the Makefile for the LateX Version (2nd edition) of the Unicon Book.
# It has been built on several platforms with recent LaTeX versions that come
# with a pdflatex binary.
#
# Platform Notes:
#
# MacOS: installing MacTex and TeXShop is an easy way to build the document.
#
#
# CENTOS: rm -rf ~/.texlive2012 (or ...2013) to fix bogus latex errors.
#	  May need to install some weird xfntconfig package.
#
# Ubuntu: pdflatex is in texlive-latex-base
#	  texlive-fonts-recommended is required.
#         texlive-latex-extra -- not sure
#	  texlive-fonts-extra -- not sure
#
# Fedora 24-27, RHEL7: install packages texlive-base, texlive-latex,
#	  texlive-collection-latex, texlive-collection-latexrecommended,
#	  and texlive-xtab. "make fedora" will attempt to install those
#	  packages with the dnf program.
#

# Out of tree, srcdir is the source directory: pdflatex runs there, so
# that the sources find their files and images by their relative names,
# and writes its output into this directory.
srcdir ?= .
LATEX = cd $(srcdir) && pdflatex -output-directory=$(CURDIR)

SRC=admin.tex advanced.tex assoc.tex cgi.tex classes.tex database.tex diffs.tex genetic.tex graphics.tex gui.tex internet.tex intro.tex ipl.tex langref.tex large.tex lexyacc.tex port.tex preface.tex programs.tex referenc.tex string.tex struct.tex system.tex thread.tex ub.tex ucl.tex usecase.tex install.tex

ub.pdf: $(SRC)
	$(LATEX) ub
	makeindex ub.idx
	$(LATEX) ub

ub.ps: ub.pdf
	echo "the following pdf2ps command runs silent and deep 1-2 minutes..."
	pdf2ps ub.pdf

zip:
	cd $(srcdir) && zip -r $(CURDIR)/ub.zip $(SRC) Makefile icon.sty ub-img

publish: ub.pdf
	scp ub.pdf web.sf.net:/home/project-web/unicon/htdocs/book/ub.pdf

nightly: ub.pdf
	scp ub.pdf web.sf.net:/home/project-web/unicon/htdocs/book/ub-nightly.pdf

fedora:
	sudo dnf install texlive-base texlive-latex texlive-collection-latex texlive-collection-latexrecommended texlive-xtab

Clean clean:
	rm -f *.aux ub.idx ub.ilg ub.ind ub.log ub.out ub.pdf ub.toc

