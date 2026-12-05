#!/bin/sh
# Lay out the files a tagged Binary Packages run attaches to its GitHub
# release.
#
#   sh config/scripts/release-assets.sh <version> <dist-dir> <artifacts-dir> <outdir>
#
# <dist-dir> holds the make dist tarball. <artifacts-dir> holds one
# directory per downloaded package artifact (deb-*, rpm-*, arch-*, win-*,
# freebsd-*), as actions/download-artifact writes them; it may be empty.
#
# The tarball keeps its make dist name, with "~" (as in 13.3~rc1) turned
# into "-": GitHub rewrites unusual characters in asset names. Next to it
# goes <tarball>.sha256, the file a port or recipe pins.
#
# Package artifacts are grouped by platform, the artifact name without its
# deb-/rpm-/arch-/freebsd- prefix and without -nographics, so one asset
# holds every package a user installs on that platform:
# unicon-<version>-Debian-13_amd64.tar. The packages are compressed
# already, so the tar is not. Each Windows installer is its own asset,
# unicon-<version>-Windows_64-bit.exe and ...-nographics.exe, since both
# installers carry the same file name.
#
# SHA256SUMS covers every asset.
set -eu

if [ $# -ne 4 ]; then
  echo "usage: $0 <version> <dist-dir> <artifacts-dir> <outdir>" >&2
  exit 2
fi
version=$(printf '%s' "$1" | tr '~' '-')
dist=$2
artifacts=$3
out=$4

mkdir -p "$out"
out=$(cd "$out" && pwd)

set -- "$dist"/*.tar.gz
if [ $# -ne 1 ] || [ ! -f "$1" ]; then
  echo "::error::expected one make dist tarball in $dist" >&2
  exit 1
fi
tarball=$(basename "$1" | tr '~' '-')
cp "$1" "$out/$tarball"
(cd "$out" && sha256sum "$tarball" > "$tarball.sha256")

group_dir="$out/.groups"
rm -rf "$group_dir"
mkdir -p "$group_dir"

for a in "$artifacts"/*/; do
  [ -d "$a" ] || continue
  name=$(basename "$a")
  case "$name" in
    win-*)
      for f in "$a"*.exe; do
        [ -f "$f" ] || continue
        cp "$f" "$out/unicon-$version-${name#win-}.exe"
      done
      continue
      ;;
    deb-*|rpm-*|arch-*|freebsd-*) platform=${name#*-} ;;
    *)
      echo "skipping unknown artifact $name" >&2
      continue
      ;;
  esac
  platform=${platform%-nographics}
  mkdir -p "$group_dir/$platform"
  for f in "$a"*; do
    [ -f "$f" ] || continue
    cp "$f" "$group_dir/$platform/"
  done
done

for g in "$group_dir"/*/; do
  [ -d "$g" ] || continue
  platform=$(basename "$g")
  (cd "$g" && LC_ALL=C tar -cf "$out/unicon-$version-$platform.tar" -- *)
done
rm -rf "$group_dir"

(cd "$out" && find . -maxdepth 1 -type f ! -name SHA256SUMS ! -name '*.sha256' |
   sed 's|^\./||' | LC_ALL=C sort | xargs sha256sum > SHA256SUMS)
ls -l "$out"
