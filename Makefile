#  Top Level Makefile for Unicon
#
# Out-of-tree builds: run configure from a build directory (e.g. ../configure).
# TOPDIR is the source tree; UNICON_TOP_BUILDDIR is the configure/build directory.
# Everything the build writes goes under UNICON_TOP_BUILDDIR. src is built
# there with VPATH, and so are ipl, uni, plugins and doc; tests find their
# programs with vpath (see config/scripts/buildtree.sh). The paths in the
# rules below are those of the build directory unless they start with
# $(TOPDIR).
override srcdir := .
override TOPDIR := .
export UNICON_TOP_BUILDDIR := $(CURDIR)

default: default_target

include Makedefs

name=unspecified

# Make sure no custom PATHs are set so the build doesn't get affected
# by other installations of unicon on the same system if they do exist
IPATH=
LPATH=

# get the current unicon dir name
unicwd=`basename \`pwd\``


ifneq ($(NATIVE_UNICON),)
# A cross build: libunicon for the host that configure was given, made
# with the tools of the native build in $(NATIVE_UNICON).
default_target: libunicon
else
default_target: allsrc uni $(LIBUNICON)
	@if test -n "$(PLUGINS)"; then $(MAKE) -C plugins; fi
	@if test -n "$(PGO)"; then $(MAKE) pgo; fi
	$(MAKE) docrule
	$(MAKE) htmldocrule
	@echo ============ Build Features ============ > unicon-features.log
	bin/unicon -features >> unicon-features.log
	@echo ======================================== >> unicon-features.log
	@cat unicon-features.log
	@echo "add $(CURDIR)/bin to your path or do \"make install\" to install Unicon on your system"
endif

.PHONY: plugins update_rev build-tree doc config help seed-makedefs-uni pgo \
	allsrc srcbase ipllib uni libunicon helppages

# Optional $(wildcard config.status): do not require config.status before it exists
# (e.g. debian/rules clean / dh_auto_clean runs make distclean without configuring).
# Do not copy Makedefs.in in that case: it still contains 13.3
# and would make the deb/rpm version string invalid.
Makedefs: $(srcdir)/Makedefs.in $(wildcard config.status)
	@if test -f ./config.status; then \
	  $(SHELL) ./config.status Makedefs; \
	else \
	  echo "Warning: config.status missing; Makedefs not regenerated. Run configure first." >&2; \
	fi

# Makedefs.uni is configure output. Clean targets run before it exists, and
# an empty file turns "$(RMDIR) html" into a command named html. The template
# already defines RMDIR, unlike Makedefs.in which still has @PACKAGE_*@.
seed-makedefs-uni:
	@if test ! -s Makedefs.uni; then cp $(srcdir)/Makedefs.uni.in Makedefs.uni; fi

update_rev:
	@$(TOPDIR)/config/scripts/version.sh

# Out-of-tree: bring the build directory up to date with the source tree.
build-tree:
	@if test "$(srcdir)" != "."; then \
	  $(SHELL) $(TOPDIR)/config/scripts/buildtree.sh $(srcdir); \
	fi

#
# if you make any changes to configure.ac or aclocal.m4 run  autoreconf -i
#
#configure: configure.ac aclocal.m4
#	autoreconf -i

config: config.status
	$(SHELL) ./config.status --recheck

help:
	@echo
	@echo "Unicon Build Instructions:"
	@echo
	@echo "   Run the following configure and make commands"
	@echo
	@echo "  UNIX/macOS:"
	@echo "        ./configure"
	@echo "        make"
	@echo "  Out-of-tree (build dir next to the source tree):"
	@echo "        mkdir build && cd build && ../configure && make"
	@echo
	@echo "  Windows:"
	@echo "        sh configure --build=x86_64-w64-mingw32"
	@echo "        make"
	@echo

##################################################################
#
# Default targets.

All:	Icont Ilib Ibin

# src is built in two steps so that "make -j" can build ipl and uni, which
# need only the first, beside the second, the compiler.
SRCBASE=Icont iyacc $(WICONXTARGET) $(WICONTTARGET)

srcbase: Makedefs update_rev build-tree
	$(MAKE) -C src $(SRCBASE)

allsrc: srcbase
	@if test -n "$(ICONCTARGET)"; then $(MAKE) -C src Iconc-only; fi

# configure --enable-libunicon: the run-time system as a library.
# It has its own objects, so it builds beside the rest; a cross build
# makes nothing else.
ifneq ($(NATIVE_UNICON),)
libunicon: Makedefs update_rev build-tree
else
libunicon: srcbase
endif
	$(MAKE) -C src/libunicon

ipllib: srcbase
	$(MAKE) -C ipl/lib

uni: ipllib
	$(MAKE) -C uni


##################################################################

# needed especially for MacOS
.PHONY: Configure

WUnicon32:
	sh configure --host=i686-w64-mingw32

WUnicon64:
	sh configure --build=x86_64-w64-mingw32

INNOSETUP="C:\Program Files (x86)\Inno Setup 6\ISCC.exe"

# The installer files are written in the build directory. Out of tree, the
# script there names both trees and includes the source one, which takes
# the built files from the build tree and the rest from the source tree,
# and the installer goes to Output in the build directory.
ISSDIR = config/win32/gcc
# pwd -W, in MSYS, gives the path as a Windows program opens it.
winpath = $(subst /,\,$(shell cd $(1) && (pwd -W 2>/dev/null || pwd)))

winbin WinInstaller:
	@mkdir -p $(ISSDIR)
	@echo "#define PkgName \"$(PKG_TARNAME)\"" > $(ISSDIR)/unicon_version.iss
	@echo "#define AppVersion \"$(PKG_VERSION)\"" >> $(ISSDIR)/unicon_version.iss
	@echo "#define AppRevision \""`$(TOPDIR)/config/scripts/version.sh "revision"`"\"" \
		>> $(ISSDIR)/unicon_version.iss
	@echo "#define PATCHSTR \"$(PATCHSTR)\"" >> $(ISSDIR)/unicon_version.iss
	@if test -n "$(GRAPHICS)"; then \
		echo "#define WithGraphics" >> $(ISSDIR)/unicon_version.iss; \
	fi
ifneq ($(abspath $(TOPDIR)),$(CURDIR))
	@printf '%s\n' '; Generated by make WinInstaller for an out-of-tree build' \
		'#include "unicon_version.iss"' \
		'#define OutOfTree' \
		'#define SrcDir "$(call winpath,$(TOPDIR))"' \
		'#define BuildDir "$(call winpath,.)"' \
		'#include "$(call winpath,$(TOPDIR)/$(ISSDIR))\unicon.iss"' \
		> $(ISSDIR)/unicon.iss
endif
	$(INNOSETUP) $(ISSDIR)/unicon.iss


##################################################################
#
# This is used utilize the ncurses-based tool to build Unicon
# make build name=xxxx

build:
	if test "$(TERM)" = "dumb" ; then \
		echo "No building on dumb terminals, use make Configure"; \
	elif [ -f /usr/lib/libcurses.so ] ; then \
		gcc $(TOPDIR)/src/common/build.c -lcurses -o build; \
		./build $(name) ; \
		rm build; \
	elif [ -f /usr/include/curses.h ] ; then \
		gcc $(TOPDIR)/src/common/build.c -lncurses -o build; \
		./build $(name) ; \
		rm build; \
	else \
		make Configure name=$(name); \
		echo "No curses library was found for 'build', used 'make Configure name=$(name)'"; \
		echo "If you want X11 graphics, run 'make X-Configure name=$(name)'"; \
	fi

##################################################################
# Get the status information for a specific system.

Status:
		@cat unicon-config.log

##################################################################
#
# Compilation and installation.


# The OO translator. Add a line for uni/iyacc if you modify the Unicon grammar

Unicon:		Icont
		cd ipl/lib; $(MAKE)
		cd uni ; $(MAKE)

# The interpreter: icont and iconx.

Icont bin/icont:
		$(MAKE) -C src Icont

# The compiler: rtt, the run-time system, and iconc.

Iconc Uniconc bin/iconc:
		$(MAKE) -C src Iconc

# Common components.

Common:
		$(MAKE) -C src Common

# The Icon program library.

Ilib:		bin/icont
		$(MAKE) -C ipl

Ibin:		bin/icont
		$(MAKE) -C ipl Ibin

# Common components.

plugins:
		$(MAKE) -C plugins

# Profile-guided optimization of iconx (configure --enable-pgo; gcc only).
# default_target comes here once ipl and uni are built, since the tests that
# train the profile need them.  iconx is rebuilt twice, and only iconx: first
# instrumented, then, after "make Test" has run with it, optimized with the
# profile it wrote to PGO_DIR.  A failed test does not stop the build, the
# profile of the tests that did run is still used; the result is reported
# and the output of the run is kept in PGO_DIR/train.log.  The tests are
# run one at a time (-j1, and TEST_JOBS=1 for the suites) even in a
# parallel build.

PGO_DIR=$(UNICON_TOP_BUILDDIR)/pgo-profile

pgo:
		@echo "   [PGO] building instrumented $(UNICONX)"
		rm -rf $(PGO_DIR)
		mkdir -p $(PGO_DIR)
		$(MAKE) -C src/runtime pgo-clean
		$(MAKE) -C src/runtime interp_all \
		   PGO_CFLAGS="$(PGO_GEN_CFLAGS) -fprofile-dir=$(PGO_DIR)" \
		   PGO_LDFLAGS="-fprofile-generate"
		@echo "   [PGO] training: make Test (output in $(PGO_DIR)/train.log)"
		@if $(MAKE) -j1 Test TEST_JOBS=1 > $(PGO_DIR)/train.log 2>&1; then :; else \
		   echo "   [PGO] warning: the training run failed, see $(PGO_DIR)/train.log"; \
		fi
		@echo "   [PGO] training `grep 'Result:' $(PGO_DIR)/train.log | tail -1`"
		@if test -z "`find $(PGO_DIR) -name '*.gcda' -print | head -1`"; then \
		   echo "   [PGO] warning: the training run wrote no profile; $(UNICONX) will not be optimized with one"; \
		fi
		@echo "   [PGO] rebuilding $(UNICONX) with the profile"
		$(MAKE) -C src/runtime pgo-clean
		$(MAKE) -C src/runtime interp_all \
		   PGO_CFLAGS="$(PGO_USE_CFLAGS) -fprofile-dir=$(PGO_DIR)"

# Documentation

docrule: $(UDOC)
doc:
		$(MAKE) -C doc

# build full html documentation using unidoc
# the sources come from the source tree, the pages go to the build tree
UBASE=$(abspath $(TOPDIR))
SBASE=$(UBASE)/uni
TBASE=$(shell pwd)/doc/uni-api
# SRCDIRS is a space-separated list, SDIRS and LDIRS are comma-separated lists
SRCDIRS="$(SBASE)/progs $(SBASE)/gprogs $(SBASE)/lib $(UBASE)/ipl/procs $(UBASE)/progs $(UBASE)/gprogs $(SBASE)/unidoc"
SDIRS="$(SBASE)/progs,$(SBASE)/gprogs,$(SBASE)/lib,$(UBASE)/ipl/procs,$(UBASE)/progs,$(UBASE)/gprogs,$(SBASE)/unidoc"
LDIRS="$(TBASE)/lib"
basetitle="Unicon API "
cdir=$(shell pwd)
TD=$(TBASE)
title=$(basetitle)

# The help pages of uhelp take in the class library documentation, so
# they are assembled after it, or alone when it is not asked for.
htmldocrule: $(or $(HTMLDOC),helppages)
htmldoc:
		@echo ""
		@echo " Building class library html documentation"
		@echo ""
#		$(MAKE) -C uni/unidoc htmldoc
		mkdir -p ${TD}
		bin/unidoc --title=$(title) --linkSrc --sourcePath="$(SDIRS)" --linkPath="$(LDIRS)" --resolve --targetDir=$(TD) "$(SRCDIRS)"
		$(MAKE) helppages

helppages:
		$(MAKE) -C uni/uhelp help

##################################################################
#
# Installation and packaging.


# Installation:  "make Install dest=new-parent-directory"
ULROT=$(libdir)/unicon
RTDIR=$(ULROT)/rt
ULB=$(ULROT)/uni
UIPL=$(ULROT)/ipl
UPLUGINS=$(ULROT)/plugins/lib
# 3D text loads its TrueType files from the library directory, which
# install patches into iconx as its uniroot. A build with no graphics
# has no 3D text and installs none. The Calibri files stay in the
# source tree only: the run-time system does not use them.
FONTDIR=$(ULROT)/dat/fonts
INST=$(SHTOOL) install -c
F=*.{u,icn}

# runtime binaries, variants of iconx, icont, and iconc
RTbins=$(UNICONX)$(EXE) $(UNICONWX)$(EXE) $(UNICONT)$(EXE) $(UNICONWT)$(EXE) $(UNICONC)$(EXE)
ADDONbins=udb$(EXE) uprof$(EXE) unidep$(EXE) unidoc$(EXE) ui$(EXE) ivib$(EXE) ulsp$(EXE) uscribe$(EXE) uhelp$(EXE) userve$(EXE)
UTILbins=patchstr$(EXE) iyacc$(EXE) uflex$(EXE)
# rt.a and rt.h are installed with the runtime tree under $(libdir)/unicon/rt.
ALLbins=$(RTbins) unicon$(EXE) $(ADDONbins) $(UTILbins)
# binaries that should be signed after install, only needed on arm macOS for now
SIGNbins=$(RTbins) $(UTILbins)

Tdirs=$(DESTDIR)$(ULB) $(DESTDIR)$(UIPL) $(DESTDIR)$(UPLUGINS)
Udirs=lib 3d gui unidoc unidep xml parser ulsp uscribe icall
IPLdirs=lib incl gincl mincl procs
RTdirs=lib include include/uri

# Library sources, themes and documentation come from the source tree,
# ucode, class databases and generated files from the build tree. Out of
# tree, install both; in tree they are the same directory.
ifeq ($(abspath $(TOPDIR)),$(abspath $(CURDIR)))
INSTROOTS=.
else
INSTROOTS=$(TOPDIR) .
endif

ifneq ($(NATIVE_UNICON),)
# only the files of libunicon: the prefix can hold a whole Unicon too
uninstall Uninstall:
	@echo "Uninstalling libunicon from $(DESTDIR)$(RTDIR) ..."
	@rm -f $(DESTDIR)$(RTDIR)/lib/libunicon.* $(DESTDIR)$(RTDIR)/include/unicon.h
	@for d in $(RTDIR)/lib $(RTDIR)/include $(RTDIR) $(ULROT); do \
	   rmdir $(DESTDIR)$$d 2>/dev/null || true; \
	done
else
uninstall Uninstall:
#	be conservative when deleting directories
	@for d in $(DESTDIR)$(ULROT) $(DESTDIR)$(docdir) ; do \
	   echo "Uninstalling dir $$d ..."; \
	   rm -rf $$d; \
	done
#	delete the binaries we installed from  unicon/bin
	@for f in $(ALLbins); do \
	   echo "Uninstalling $(DESTDIR)$(bindir)/$$f ..."; \
	   rm -f $(DESTDIR)$(bindir)/$$f; \
	done
#	docs and man
	@echo "Uninstalling $(DESTDIR)$(mandir)/man1/unicon.1 ..."
	@rm -f $(DESTDIR)$(mandir)/man1/unicon.1
endif

ifneq ($(NATIVE_UNICON),)
install Install:
	@mkdir -p $(DESTDIR)$(RTDIR)/lib $(DESTDIR)$(RTDIR)/include
	@echo "Installing libunicon to $(DESTDIR)$(RTDIR) ..."
	@$(INST) -m 644 rt/lib/libunicon.* $(DESTDIR)$(RTDIR)/lib
	@$(INST) -m 644 rt/include/unicon.h $(DESTDIR)$(RTDIR)/include
else
install Install:
#	create all directories first
	@for d in $(DESTDIR)$(bindir) $(DESTDIR)$(libdir) $(DESTDIR)$(docdir) $(DESTDIR)$(mandir)/man1 $(Tdirs) ; do \
	    (echo "Creating dir $$d") && (mkdir -p $$d); \
	done
	@for d in $(RTdirs); do \
	    (echo "Creating dir $(DESTDIR)$(RTDIR)/$$d") && (mkdir -p $(DESTDIR)$(RTDIR)/$$d); \
	done
	@for d in $(IPLdirs); do \
	    (echo "Creating dir $(DESTDIR)$(UIPL)/$$d") && (mkdir -p $(DESTDIR)$(UIPL)/$$d); \
	done
	@for d in $(Udirs); do \
	    (echo "Creating dir $(DESTDIR)$(ULB)/$$d") && (mkdir -p $(DESTDIR)$(ULB)/$$d); \
	done
#	install unicon/bin
	@for f in $(ALLbins); do \
	  if test -f "bin/$$f"; then \
	    (echo "Installing bin/$$f") && ($(INST) bin/$$f $(DESTDIR)$(bindir)); \
	    if test "$$f" = $(UNICONT)$(EXE) ; then \
              $(PATCHSTR) -DPatchStringHere $(DESTDIR)$(bindir)/$$f $(bindir)/$(UNICONX) || true; \
              $(PATCHSTR) -DPatchUnirotHere $(DESTDIR)$(bindir)/$$f $(ULROT) || true;  \
	    elif test "$$f" = $(UNICONWT)$(EXE) ; then \
              $(PATCHSTR) -DPatchStringHere $(DESTDIR)$(bindir)/$$f $(bindir)/$(UNICONWX) || true; \
              $(PATCHSTR) -DPatchUnirotHere $(DESTDIR)$(bindir)/$$f $(ULROT) || true;  \
	    elif test "$$f" != $(PATCHSTRX) ; then \
              $(PATCHSTR) -DPatchStringHere $(DESTDIR)$(bindir)/$$f $(bindir) || true; \
              $(PATCHSTR) -DPatchUnirotHere $(DESTDIR)$(bindir)/$$f $(ULROT) || true;  \
            fi; \
	    if test "$$f" != $(PATCHSTRX) ; then \
	      $(PATCHSTR) -DPatchUnisrcHere $(DESTDIR)$(bindir)/$$f "" >/dev/null 2>&1 || true; \
	    fi; \
	  fi; \
	done
#	install unicon/rt
	@echo "Installing unicon/rt to $(DESTDIR)$(RTDIR) ..."
	@$(INST) -m 644 rt/lib/* $(DESTDIR)$(RTDIR)/lib
	@$(RM) $(DESTDIR)$(RTDIR)/lib/libXpm.a
#	programs that iconc compiles with these libraries, and libunicon, do
#	not name the source tree of an out-of-tree build
	@for f in $(DESTDIR)$(RTDIR)/lib/*.a $(DESTDIR)$(RTDIR)/lib/libunicon.*; do \
	  $(PATCHSTR) -DPatchUnisrcHere $$f "" >/dev/null 2>&1 || true; \
	done
	@$(INST) -m 644 rt/include/*.h $(DESTDIR)$(RTDIR)/include
	@$(INST) -m 644 rt/include/uri/*.h $(DESTDIR)$(RTDIR)/include/uri
#	install unicon/ipl
	@echo "Installing unicon/ipl to $(DESTDIR)$(UIPL) ..."
	@$(INST) -m 644 ipl/lib/*.u $(DESTDIR)$(UIPL)/lib
	@$(INST) -m 644 $(TOPDIR)/ipl/incl/*.icn $(DESTDIR)$(UIPL)/incl
	@$(INST) -m 644 $(TOPDIR)/ipl/gincl/*.icn $(DESTDIR)$(UIPL)/gincl
	@$(INST) -m 644 $(TOPDIR)/ipl/mincl/*.icn $(DESTDIR)$(UIPL)/mincl
	@$(INST) -m 644 $(TOPDIR)/ipl/procs/*.icn $(DESTDIR)$(UIPL)/procs
#	libcfunc.so is built into bin/ for in-tree runs. Packaged iconx looks
#	for it in the uniroot directory added to FPATH.
	@if test -f "bin/libcfunc.so"; then \
	  echo "Installing libcfunc.so to $(DESTDIR)$(ULROT)"; \
	  $(INST) bin/libcfunc.so $(DESTDIR)$(ULROT)/libcfunc.so; \
	fi
#	install unicon/uni
	@for d in $(Udirs); do \
	  echo "Installing uni/$$d to $(DESTDIR)$(ULB)/$$d ..."; \
	  for r in $(INSTROOTS); do \
	    for f in $$r/uni/$$d/*.*; do \
	      if test -f "$$f"; then $(INST) -m 644 $$f $(DESTDIR)$(ULB)/$$d; fi; \
	    done; \
	  done; \
	done
	@echo "Installing uni/3d/models to $(DESTDIR)$(ULB)/3d/models ..."
	@mkdir -p $(DESTDIR)$(ULB)/3d/models
	@$(INST) -m 644 $(TOPDIR)/uni/3d/models/*.* $(DESTDIR)$(ULB)/3d/models
	@echo "Installing uni/uscribe/themes to $(DESTDIR)$(ULB)/uscribe/themes ..."
	@mkdir -p $(DESTDIR)$(ULB)/uscribe/themes/_shared
	@$(INST) -m 644 $(TOPDIR)/uni/uscribe/themes/_shared/*.* $(DESTDIR)$(ULB)/uscribe/themes/_shared
	@$(INST) -m 644 $(TOPDIR)/uni/uscribe/themes/README.md $(DESTDIR)$(ULB)/uscribe/themes
	@for t in basic classic dark; do \
	  mkdir -p $(DESTDIR)$(ULB)/uscribe/themes/$$t/static; \
	  $(INST) -m 644 $(TOPDIR)/uni/uscribe/themes/$$t/theme.conf $(DESTDIR)$(ULB)/uscribe/themes/$$t; \
	  $(INST) -m 644 $(TOPDIR)/uni/uscribe/themes/$$t/static/*.* $(DESTDIR)$(ULB)/uscribe/themes/$$t/static; \
	done
#       plugins
	@$(INST) -m 644 plugins/lib/*.* $(DESTDIR)$(UPLUGINS)/ || true
#	docs and man
	@echo "Installing $(DESTDIR)$(mandir)/man1/unicon.1 ..."
	@$(INST) -m 644 $(TOPDIR)/doc/unicon/unicon.1 $(DESTDIR)$(mandir)/man1/
	@$(INST) -m 644 $(TOPDIR)/README.md $(DESTDIR)$(docdir)
	@if test -n "$(GRAPHICS)"; then \
	  echo "Installing dat/fonts to $(DESTDIR)$(FONTDIR) ..."; \
	  mkdir -p $(DESTDIR)$(FONTDIR); \
	  for f in $(TOPDIR)/dat/fonts/*; do \
	    case $$f in */calibri*) ;; \
	    *) $(INST) -m 644 $$f $(DESTDIR)$(FONTDIR);; esac; \
	  done; \
	fi
	@echo "Installing $(DESTDIR)$(docdir) ..."
	@for r in $(INSTROOTS); do \
	  for f in $$r/doc/unicon/*.*; do \
	    if test -f "$$f"; then $(INST) -m 644 $$f $(DESTDIR)$(docdir); fi; \
	  done; \
	done
#	Help pages served by uhelp (unicon -doc). They are data that a program
#	reads, so they go to the library directory: package managers can be
#	set to leave out the documentation directory.
	@if test -f "doc/help/index.html"; then \
	  echo "Installing $(DESTDIR)$(ULROT)/help ..."; \
	  rm -rf $(DESTDIR)$(ULROT)/help && \
	  cp -R doc/help $(DESTDIR)$(ULROT)/help && \
	  chmod -R u+rwX,go+rX,go-w $(DESTDIR)$(ULROT)/help; \
	fi
#   Sign code if we are running MacOS on Apple's processors
	if test "$(UNICONHOST)" = "arm_64_macos"; then \
		for f in $(SIGNbins); do \
			echo signing  $(DESTDIR)$(bindir)/$$f ; \
			codesign -s - $(DESTDIR)$(bindir)/$$f ;\
		done; \
	fi
endif

# Bundle up for binary distribution.
PKGDIR=$(PKG_TARNAME).$(PKG_VERSION)
Package:
		rm -rf $(PKGDIR)
		umask 002; $(MAKE) Install dest=$(PKGDIR)
		tar cf - $(PKG_TARNAME).$(PKG_VERSION) | gzip -9 >$(PKG_TARNAME).$(PKG_VERSION).tgz
		rm -rf $(PKGDIR)

distclean2: clean
	@for d in $(SUBDIRS); do \
	  if test "$$d" != "."; then \
	    (cd $$d && $(MAKE) $@); \
	  fi; \
	done
	$(RM) Makefile config.status config.cache config.log

#Makefile: Makefile.in config.status
#	cd $(top_srcdir) && $(SHELL) ./config.status

#config.status: $(srcdir)/configure
#	$(SHELL) ./config.status --recheck


#MV=.0
VSUFFIX?=~prerelease
VV=$(PKG_VERSION)$(MV)
PKG_STRNAME=$(PKG_TARNAME)_$(VV)$(VSUFFIX)
UTAR=$(PKG_STRNAME).tar.gz
UTARORIG=$(PKG_STRNAME).orig.tar.gz
# CI sets UNICON_PKG_REV (run number, dot, short sha) so a development package
# sorts newer than the previous build. Local release builds leave it unset.
PKG_BUILDVER=$(VV)$(VSUFFIX)$(if $(UNICON_PKG_REV),+git$(UNICON_PKG_REV))
# CI sets UNICON_DEB_REV per suite (1~deb13u1, 1~ubuntu24.04.1, ...). The
# upstream version, and therefore the .orig.tar.gz name, stays the same so
# reprepro can store one orig for every suite. UNICON_DEB_CODENAME replaces
# UNRELEASED in the changelog so the .changes distribution matches the suite.
# Tarball, unicondist/, rpmbuild/ go under here (default: parent of repo). If the clone is at
# /unicon, .. is / (not writable): use e.g. DISTROOT=.dist or a path under your home directory.
DISTROOT ?= ..

# A build directory inside the source tree is left out of the tarball.
DISTSKIP=$(patsubst $(abspath $(TOPDIR))/%,%,$(filter $(abspath $(TOPDIR))/%,$(CURDIR)))

dist: distclean update_rev
	echo "Building $(UTAR)"
	tar -czf $(DISTROOT)/$(UTAR) --exclude-vcs --exclude-backups \
	    $(if $(DISTSKIP),--exclude=./$(DISTSKIP)) \
	    --transform 's,^,$(PKG_TARNAME)/,' -C $(TOPDIR) . \
	    $(if $(filter-out .,$(srcdir)),-C $(CURDIR) ./src/h/revision.h)

publishdist: dist
	scp $(DISTROOT)/$(UTAR) web.sf.net:/home/project-web/unicon/htdocs/download/

# Deb Section
udist=unicondist
SIGNKEYID=AB194DBF
SIGNOPT=-k$(SIGNKEYID)

deb: dist
	mkdir -p $(DISTROOT)/$(udist)
	mv $(DISTROOT)/$(UTAR) $(DISTROOT)/$(udist)/
	cp $(DISTROOT)/$(udist)/$(UTAR) $(DISTROOT)/$(udist)/$(UTARORIG)
	@echo unpacking $(DISTROOT)/$(udist)/$(UTAR)
	cd $(DISTROOT)/$(udist) && tar -xf $(UTAR)
	mv $(DISTROOT)/$(udist)/$(PKG_TARNAME) $(DISTROOT)/$(udist)/$(PKG_STRNAME)
	@echo "To finish building the deb package, do"
	@echo "   cd $(DISTROOT)/$(udist)/$(PKG_STRNAME)"
	@echo "Then run:"
	@echo "	 debuild -us -uc"

# debuild runs make one job at a time unless DEB_BUILD_OPTIONS asks for
# more, so ask for one job per core when the caller has not.
debin: deb
	src="$(DISTROOT)/$(udist)/$(PKG_STRNAME)"; \
	if test -n "$(UNICON_PKG_REV)" || test -n "$$UNICON_DEB_REV" || test -n "$$UNICON_DEB_CODENAME"; then \
	  ver="$(PKG_BUILDVER)"; \
	  deb_rev="$${UNICON_DEB_REV:-1}"; \
	  sed -i "1s/([^)]*)/($${ver}-$${deb_rev})/" "$$src/debian/changelog"; \
	  if test -n "$${UNICON_DEB_CODENAME:-}"; then \
	    sed -i "1s/) UNRELEASED;/) $${UNICON_DEB_CODENAME};/" "$$src/debian/changelog"; \
	  fi; \
	  echo "Debian version $${ver}-$${deb_rev} ($${UNICON_DEB_CODENAME:-UNRELEASED})"; \
	fi; \
	if test -n "$(UNICON_PKG_REV)"; then \
	  ver="$(PKG_BUILDVER)"; \
	  dest="$(DISTROOT)/$(udist)/$(PKG_TARNAME)_$$ver"; \
	  mv "$$src" "$$dest"; \
	  mv "$(DISTROOT)/$(udist)/$(UTARORIG)" "$(DISTROOT)/$(udist)/$(PKG_TARNAME)_$$ver.orig.tar.gz"; \
	  src="$$dest"; \
	fi; \
	if test -n "$(UNICON_CONFIGURE_EXTRA)"; then \
	  printf '%s\n' "$(UNICON_CONFIGURE_EXTRA)" > "$$src/debian/configure-extra"; \
	fi; \
	case " $(UNICON_CONFIGURE_EXTRA) " in \
	  *" --disable-graphics "*) \
	    DEB_BUILD_PROFILES="$${DEB_BUILD_PROFILES:+$$DEB_BUILD_PROFILES }pkg.unicon.nographics"; \
	    export DEB_BUILD_PROFILES; \
	    ;; \
	esac; \
	case " $$DEB_BUILD_OPTIONS " in \
	  *" parallel="*) ;; \
	  *) DEB_BUILD_OPTIONS="$${DEB_BUILD_OPTIONS:+$$DEB_BUILD_OPTIONS }parallel=`nproc 2>/dev/null || echo 1`"; \
	     export DEB_BUILD_OPTIONS;; \
	esac; \
	cd "$$src" && DEB_BUILD_MAINT_OPTIONS="$${DEB_BUILD_MAINT_OPTIONS:+$$DEB_BUILD_MAINT_OPTIONS }optimize=-lto" debuild -us -uc $(SIGNOPT) --lintian-opts --profile debian
	ls -lh $(DISTROOT)/$(udist)/*.deb

debsrc: deb
	cd $(DISTROOT)/$(udist)/$(PKG_STRNAME) && debuild -S $(SIGNOPT) --lintian-opts --profile debian
	ls -lh $(DISTROOT)/$(udist)/$(PKG_TARNAME)_*.dsc

debsign:
	cd $(DISTROOT)/$(udist) && debsign $(PKG_STRNAME)*.changes  $(SIGNOPT)

launchpad:
	cd $(DISTROOT)/$(udist) && dput unicon-ppa $(PKG_STRNAME)*_source.changes


# RPM section
rpmdir=rpmbuild
# Absolute, so rpmbuild --define _topdir still points here after the recipe cds into SPECS.
RPM_TOPDIR=$(abspath $(DISTROOT)/$(rpmdir))

rpm: dist
	mkdir -p $(RPM_TOPDIR)/SOURCES
	mkdir -p $(RPM_TOPDIR)/SPECS
	cp $(TOPDIR)/rpm/unicon.spec $(RPM_TOPDIR)/SPECS
	mv $(DISTROOT)/$(UTAR) $(RPM_TOPDIR)/SOURCES
	@echo "To finish building the rpm package, do"
	@echo "   cd $(RPM_TOPDIR)/SPECS"
	@echo "Then run:"
	@echo "	 rpmbuild -ba $(RPM_DEFINES) unicon.spec"

# UNICON_CONFIGURE_EXTRA is passed to ./configure (for example --disable-graphics).
# An empty configure_extra define is an rpmbuild error, so omit it unless set.
RPM_WITH_GRAPHICS=$(if $(findstring --disable-graphics,$(UNICON_CONFIGURE_EXTRA)),0,1)
# autoconf accepts --disable-plugins and --enable-plugins=no. Both turn the
# library off. Match whole words so --disable-plugins=yes is not treated as off.
RPM_WITH_PLUGINS=$(if $(filter --disable-plugins --disable-plugins=no --enable-plugins=no,$(UNICON_CONFIGURE_EXTRA)),0,1)
RPM_DEFINES=--define "ver $(PKG_BUILDVER)" \
	--define "tarball $(UTAR)" \
	--define "_topdir $(RPM_TOPDIR)" \
	$(if $(UNICON_CONFIGURE_EXTRA),--define "configure_extra $(UNICON_CONFIGURE_EXTRA)") \
	--define "with_graphics $(RPM_WITH_GRAPHICS)" \
	$(if $(filter 0,$(RPM_WITH_PLUGINS)),--without plugins)

rpmbin: rpm
	cd $(RPM_TOPDIR)/SPECS && rpmbuild -ba $(RPM_DEFINES) unicon.spec
	ls -lh $(RPM_TOPDIR)/RPMS/*/$(PKG_TARNAME)-*.rpm

rpmresume: rpm
	cd $(RPM_TOPDIR)/SPECS && rpmbuild -bi --short-circuit $(RPM_DEFINES) unicon.spec
	ls -lh $(RPM_TOPDIR)/RPMS/*/$(PKG_TARNAME)-*.rpm

rpmsrc: rpm
	cd $(RPM_TOPDIR)/SPECS && rpmbuild -bs \
	  --define "ver $(PKG_BUILDVER)" \
	  --define "tarball $(UTAR)" \
	  --define "_topdir $(RPM_TOPDIR)" \
	  unicon.spec
	ls -lh $(RPM_TOPDIR)/SRPMS/$(PKG_TARNAME)-*.src.rpm


##################################################################
#
# Tests.

Test    Test-icont:	build-tree ; cd tests; $(MAKE) Test
Samples Samples-icont:	build-tree ; cd tests; $(MAKE) Samples

Test-iconc:		build-tree ; cd tests; $(MAKE) Test-iconc
Samples-iconc:		build-tree ; cd tests; $(MAKE) Samples-iconc


#################################################################
#
# Run benchmarks.

Benchmark:
		$(MAKE) Benchmark-icont

Benchmark-iconc:
		cd tests/bench;		$(MAKE) benchmark-iconc

Benchmark-icont:
		cd tests/bench;		$(MAKE) benchmark-icont


##################################################################
#
# Clean-up.
#
# clean and Clean are one target, the GNU clean: delete what the build
# created, including executables and libraries. Configure output stays.
# Two checked-in ucode files are the exception. uni/unicon keeps
# unigram.u and idol.u because rebuilding them needs the translator
# they exist to build.
#
# distclean and Pure are one target, the GNU distclean: clean, then
# delete configure output. Pure is the older name for that.

.PHONY: clean Clean distclean Pure

clean Clean:
		$(MAKE) seed-makedefs-uni
		rm -rf icon.* bin/[A-Za-z]* lib/[a-z]*
		rm -rf $(PGO_DIR)
		cd uni;			$(MAKE) Clean
		cd ipl;			$(MAKE) Clean
		cd src;			$(MAKE) Clean
		cd tests;		$(MAKE) Clean
		cd plugins;		$(MAKE) Clean
		cd doc;			$(MAKE) Clean

distclean Pure: clean
		cd src;			$(MAKE) Pure
		cd tests;		$(MAKE) distclean
		rm -f src/common/rswitch.[csS]
		$(RM) config.status config.cache config.log unicon-config.log

#		rm -f \#*# *~ .#*
#		rm -f */#*# */*~ */.#*
#		rm -f */*/#*# */*/*~ */*/.#*
#		rm -f */*/*/#*# */*/*/*~ */*/*/.#*

