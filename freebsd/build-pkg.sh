#!/bin/sh
# Build a FreeBSD binary package (.pkg) of Unicon with pkg-create(8).
#
#   sh freebsd/build-pkg.sh <outdir>
#
# Run on FreeBSD, as root, from the top of a git checkout, after the
# build dependencies are installed. It clones HEAD into a temporary
# directory, so uncommitted changes are not packaged. The clone keeps
# .git, so the version banner (src/h/revision.h) is the same as in a
# normal build.
#
# Same split as the Windows installers, one full package per virtual
# machine:
#   unicon             graphics and audio
#   unicon-nographics  built with --disable-graphics --disable-audio
# UNICON_CONFIGURE_EXTRA picks the second, as it does for make debin and
# make rpmbin. The two packages conflict.
#
# CI sets UNICON_PKG_REV (run number, dot, short sha). pkg versions sort
# "pre" below the release and compare every component, so 13.3~prerelease
# becomes 13.3.pre and the run number is appended: 13.3.pre.1234. The
# sha does not go in the version (pkg would compare its letters); it is
# kept as the repo_rev annotation.
#
# Runtime dependencies are the installed packages that provide the
# shared libraries the binaries link (pkg shlib -P). Libraries from the
# base system need no dependency.
set -eu

outdir="${1:?usage: build-pkg.sh <outdir>}"
src=$(pwd)
prefix=/usr/local
jobs=$(sysctl -n hw.ncpu 2>/dev/null || echo 2)

if [ ! -f "$src/configure" ] || [ ! -d "$src/freebsd" ]; then
  echo "run build-pkg.sh from the top of the Unicon tree" >&2
  exit 1
fi
mkdir -p "$outdir"
outdir=$(cd "$outdir" && pwd)

extra="${UNICON_CONFIGURE_EXTRA:-}"
case " $extra " in
  *" --disable-graphics "*)
    name=unicon-nographics
    other=unicon
    comment="Unicon programming language, no graphics"
    ;;
  *)
    name=unicon
    other=unicon-nographics
    comment="Unicon programming language"
    ;;
esac

work=$(mktemp -d /tmp/unicon-pkg.XXXXXX)
trap 'if [ -n "$work" ]; then rm -rf "$work"; fi' EXIT
build="$work/src"
stage="$work/stage"
meta="$work/meta"
mkdir -p "$stage" "$meta"

git clone -q "$src" "$build"
cd "$build"

# Base cc (clang), as the ports tree uses. iconc compiles with the
# compiler configure found, and cc is always present on FreeBSD, so the
# package needs no compiler dependency.
# shellcheck disable=SC2086
./configure --prefix="$prefix" CC=cc CXX=c++ $extra
gmake -j"$jobs"
gmake install DESTDIR="$stage"
# Fails if make install left out a file it is meant to install.
DESTDIR="$stage" sh config/scripts/ci-check-install.sh gmake

# Print a variable of the top-level Makefile.
mkvar() {
  printf 'print-%%:\n\t@echo $($*)\n' | gmake -s -f Makefile -f - "print-$1"
}

# 13.3 + ~prerelease -> 13.3.pre; ~rc1 -> 13.3.rc1; no suffix -> 13.3.
version=$(mkvar VV)
suffix=$(mkvar VSUFFIX)
suffix=${suffix#\~}
case "$suffix" in
  '') ;;
  prerelease) version="$version.pre" ;;
  *) version="$version.$suffix" ;;
esac
rev="${UNICON_PKG_REV:-}"
if [ -n "$rev" ]; then
  version="$version.${rev%%.*}"
fi
gitrev=$(git rev-parse --short=12 HEAD)

if [ -n "$(find "$stage" -mindepth 1 -path "$stage$prefix" -prune -o -type f -print)" ]; then
  echo "make install wrote files outside $prefix:" >&2
  find "$stage" -mindepth 1 -path "$stage$prefix" -prune -o -type f -print >&2
  exit 1
fi

# Strip ELF programs and shared objects, as the deb, rpm and Arch builds
# do. Icode files in bin, and the objects and archives iconc links from
# rt/lib, are left alone.
find "$stage" -type f | while read -r f; do
  case "$(file -b "$f")" in
    ELF*executable*|ELF*"shared object"*) strip --strip-unneeded "$f" ;;
  esac
done

# Packing list: every file and symlink, relative to the prefix.
(cd "$stage$prefix" && find . \( -type f -o -type l \) | sed 's|^\./||' | sort) > "$meta/plist"

maintainer=$(sed -n 's/^Maintainer: .*<\(.*\)>.*/\1/p' debian/control)

# $1 is a deps block (UCL) or empty. The licenses are the parts COPYING
# names: Unicon (GPLv2+, LGPLv2+ runtime), the vendored GDBM (GPLv3+),
# src/libtp (BSD 2-clause) and the public-domain Icon code. All of them
# end up in the package, hence "multi".
# No conflicts key: pkg registers each one against an installed
# package and fails a sqlite constraint when $other is not installed.
# pkg install finds the conflict from the files the two share.
write_manifest() {
  cat > "$meta/+MANIFEST" <<EOF
name: "$name"
version: "$version"
origin: "lang/unicon"
comment: "$comment"
maintainer: "$maintainer"
www: "http://www.unicon.org"
prefix: "$prefix"
categories: [ "lang" ]
licenselogic: "multi"
licenses: [ "GPLv2+", "LGPL20+", "GPLv3+", "BSD2CLAUSE", "PD" ]
annotations: { repo_rev: "$gitrev" }
desc: <<EOD
Unicon is a modern dialect of the Icon programming language.

This package is the full install: the virtual machine, the translator,
the compiler, the libraries and the tools. $name conflicts with
$other.
EOD
$1
EOF
}

# First pass: pkg create records the shared libraries the binaries need.
write_manifest ""
mkdir -p "$work/pass1"
pkg create -M "$meta/+MANIFEST" -p "$meta/plist" -r "$stage" -o "$work/pass1"
probe=$(ls "$work/pass1"/*.pkg)

deps=""
for lib in $(pkg query -F "$probe" '%B'); do
  lib=${lib%%:*}
  providers=$(pkg shlib -qP "$lib" | grep -v '^FreeBSD-' || true)
  if [ -z "$providers" ]; then
    if [ -e "/lib/$lib" ] || [ -e "/usr/lib/$lib" ] || [ -e "/usr/lib/compat/$lib" ]; then
      continue
    fi
    echo "::error::no installed package provides $lib" >&2
    exit 1
  fi
  for p in $providers; do
    deps="$deps
$(pkg query '%n %o %v' "$p")"
  done
done

block=$(printf '%s\n' "$deps" | sort -u | awk 'NF == 3 {
    printf "  \"%s\": { origin: \"%s\", version: \"%s\" }\n", $1, $2, $3
  }')
if [ -n "$block" ]; then
  write_manifest "deps: {
$block
}"
fi

pkg create -M "$meta/+MANIFEST" -p "$meta/plist" -r "$stage" -o "$outdir"
pkg info -F "$outdir/$name-$version.pkg"
pkg query -F "$outdir/$name-$version.pkg" '%dn-%dv'
