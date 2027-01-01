#!/bin/sh
# Install a Windows installer silently, run programs with the installed
# Unicon, and uninstall it.  Run from the top source directory, in an
# MSYS2 shell that may write to C:\.
#
# Usage: ci-check-win-installer.sh INSTALLER graphics|nographics
#
# The programs are tests from the source tree, compared with their expected
# results.  They run in a directory of their own, with a PATH that has only
# the installed Unicon and Windows itself, so a file or a DLL that the
# installer left out is found missing.
set -u
setup=$1 kind=$2
src=$PWD
dir='C:\unicon-installer-test'
udir=$(cygpath -u "$dir")
log=$(mktemp -d)
bad=0

fail() {
  echo "::error::$kind installer: $*"
  bad=$((bad + 1))
}

[ ! -e "$udir" ] || { fail "$dir is there already"; exit 1; }

# the options start with a slash, which MSYS2 would take for paths
MSYS2_ARG_CONV_EXCL='*' timeout 900 "$setup" /VERYSILENT /SUPPRESSMSGBOXES \
   /NORESTART /NOICONS "/DIR=$dir" "/LOG=$(cygpath -w "$log/install.log")"
r=$?
if [ $r -ne 0 ] || [ ! -f "$udir/bin/unicon.exe" ]; then
  tail -40 "$log/install.log"
  fail "the installation failed ($r)"
  exit 1
fi
echo "installed in $dir"

win=$(cygpath -u "$SYSTEMROOT")
# run a program with the installed Unicon and Windows alone on the PATH;
# Windows has another program called timeout
run() {
  PATH="$udir/bin:$win/System32:$win" /usr/bin/timeout 120 "$@" < /dev/null
}

run "$udir/bin/unicon" -features | tr -d '\r' > "$log/features" ||
  fail "unicon -features"
cat "$log/features"
if grep -q '^graphics$' "$log/features"; then has=graphics; else has=nographics; fi
[ $has = "$kind" ] || fail "it has $has"

# check SUITE TEST [FILE]...: translate and run a test of the source tree,
# with the other files that it links or reads
check() {
  suite=$1 t=$2
  shift 2
  w=$log/$t
  mkdir -p "$w/local"
  for f in $t.icn "$@"; do cp -r "$src/tests/$suite/$f" "$w/"; done
  cd "$w" || exit 1
  for f in "$@"; do
    case $f in *.icn) run "$udir/bin/unicon" -s -c "$f"; esac
  done
  if ! run "$udir/bin/unicon" -s -o $t.exe $t.icn > compile.out 2>&1; then
    cat compile.out
    fail "$suite/$t does not translate"
  else
    run ./$t.exe > $t.out 2>&1
    r=$?
    tr -d '\r' < $t.out > out.txt
    tr -d '\r' < "$src/tests/$suite/stand/$t.std" > std.txt
    if ! diff std.txt out.txt; then
      fail "$suite/$t gives another result (exit $r)"
    elif [ $r -ne 0 ]; then
      fail "$suite/$t gives the right result but fails (exit $r)"
    else
      echo "$suite/$t: pass"
    fi
  fi
  cd "$src" || exit 1
}

check lib jsonparse
check thread critical
check posix selectcmd
check crypto hash
check crypto tlsproto tlsutil.icn data
check crypto tlsverify tlsutil.icn data
if [ "$kind" = graphics ]; then
  check graphics gfxwindows unicon.gif
  check graphics evtimeout
fi

MSYS2_ARG_CONV_EXCL='*' timeout 300 "$udir/unins000.exe" /VERYSILENT \
   /SUPPRESSMSGBOXES /NORESTART || fail "the uninstaller failed"
# it goes on in a copy of itself after it returns
n=0
while [ -e "$udir/bin/iconx.exe" ] && [ $n -lt 30 ]; do
  sleep 1
  n=$((n + 1))
done
[ ! -e "$udir/bin/iconx.exe" ] || fail "the uninstaller left iconx.exe"
rm -rf "$udir"

[ $bad -eq 0 ] || exit 1
echo "The $kind installer works."
