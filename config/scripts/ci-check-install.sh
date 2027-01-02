#!/bin/sh
# Exit 1 if "make install" left out a file it is meant to install.
# Run from the configured build directory after make install (DESTDIR is
# honored). The file lists come from the same Makefile variables the
# install target uses.
# POSIX sh — Alpine, FreeBSD, etc. Usage: ci-check-install.sh [make-program]
set -eu
make_prog="${1:-make}"

# Print a variable of the top-level Makefile.
mkvar() {
  printf 'print-%%:\n\t@echo $($*)\n' | "$make_prog" -s -f Makefile -f - "print-$1"
}

# The build directory: an out-of-tree build has the same layout here.
top=.
bindir="${DESTDIR:-}$(mkvar bindir)"
docdir="${DESTDIR:-}$(mkvar docdir)"
mandir="${DESTDIR:-}$(mkvar mandir)"
ulrot="${DESTDIR:-}$(mkvar ULROT)"

missing=0
extra=0
need() {
  if [ ! -f "$1" ]; then
    echo "::error::make install did not install $1"
    missing=$((missing + 1))
  fi
}

# Every program in ALLbins that the build made.
for f in $(mkvar ALLbins); do
  if [ -f "$top/bin/$f" ]; then
    need "$bindir/$f"
  fi
done
if [ -f "$top/bin/libcfunc.so" ]; then
  need "$ulrot/libcfunc.so"
fi

# Each regular file in $1 (a source directory) matching $2 must be in $3.
# install skips directories, so they are skipped here too.
mirror() {
  for f in "$1"/$2; do
    if [ -f "$f" ]; then need "$3/${f##*/}"; fi
  done
}

# Runtime, IPL and uni libraries. install removes libXpm.a afterwards.
for f in "$top"/rt/lib/*; do
  case "$f" in */libXpm.a) continue ;; esac
  if [ -f "$f" ]; then need "$ulrot/rt/lib/${f##*/}"; fi
done
mirror "$top/rt/include" '*.h' "$ulrot/rt/include"
mirror "$top/rt/include/uri" '*.h' "$ulrot/rt/include/uri"
mirror "$top/ipl/lib" '*.u' "$ulrot/ipl/lib"
for d in incl gincl mincl procs; do
  mirror "$top/ipl/$d" '*.icn' "$ulrot/ipl/$d"
done
for d in $(mkvar Udirs); do
  mirror "$top/uni/$d" '*.*' "$ulrot/uni/$d"
done

# The models that uni/3d comes with, a directory below one of Udirs.
mirror "$(mkvar TOPDIR)/uni/3d/models" '*.*' "$ulrot/uni/3d/models"

# uscribe themes. install copies these itself; Udirs only reaches
# uni/uscribe/*.* . The names are the themes that target lists.
themes="$ulrot/uni/uscribe/themes"
mirror "$top/uni/uscribe/themes/_shared" '*.*' "$themes/_shared"
need "$themes/README.md"
for t in basic classic dark; do
  need "$themes/$t/theme.conf"
  mirror "$top/uni/uscribe/themes/$t/static" '*.*' "$themes/$t/static"
done

# plugins/lib, when this build produced any. install ignores a failure
# to copy them, so a missing plugin would not fail make install itself.
mirror "$top/plugins/lib" '*.*' "$ulrot/plugins/lib"

# 3D text fonts. install copies the source tree's dat/fonts into the
# library directory, where an installed iconx looks for them, all but
# the Calibri files, which stay in the source tree. A build with no
# graphics installs none of them.
fontdir="${DESTDIR:-}$(mkvar FONTDIR)"
graphics=$(mkvar GRAPHICS)
for f in "$(mkvar TOPDIR)"/dat/fonts/*; do
  case $graphics,$f in
    ,*|*/calibri*)
      if [ -e "$fontdir/${f##*/}" ]; then
        echo "::error::make install installed $fontdir/${f##*/}"
        extra=$((extra + 1))
      fi;;
    *) if [ -f "$f" ]; then need "$fontdir/${f##*/}"; fi;;
  esac
done

# Docs and the man page.
need "$mandir/man1/unicon.1"
need "$docdir/README.md"
mirror "$top/doc/unicon" '*.*' "$docdir"
# The help pages that uhelp serves.
need "$ulrot/help/index.html"
mirror "$top/doc/help" '*.*' "$ulrot/help"
mirror "$top/doc/help/langref" '*.*' "$ulrot/help/langref"

if [ "$missing" -gt 0 ]; then
  echo "::error::make install left out $missing file(s)."
  exit 1
fi
if [ "$extra" -gt 0 ]; then
  echo "::error::make install installed $extra file(s) it should not."
  exit 1
fi
echo "make install put every expected file in place."
