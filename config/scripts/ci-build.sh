#!/bin/sh
#
# ci-build.sh phase [name] [args]
#
# Build and test several configurations of Unicon on one CI runner, each
# step of each build as a step of its own in the workflow ("Build X11",
# "Build SDL", "Test X11", ...).  A build uses all the cores.
#
# CI_CONFIGS holds one configuration a line:
#
#     name|where|configure options
#
# where is "tree" for a build in the source tree (at most one), or
# "oot" for a build in a directory of its own.  When one builds in the
# tree, the others build from a clone of it, because configure will not
# build out of a tree that is configured for a build in itself.  A line
# with no name is left out, so a workflow can leave a second build empty.
#
# Phases:
#   setup               save CI_CONFIGS, and make the clone if needed
#   configure NAME      configure that build
#   make NAME           build it
#   run NAME cmd...     run a command in its build directory
#   test NAME [args]    run "make Test" (or make args) in it
#   report NAME [tgt [title]]
#                       write "make -C tests Report" (or tgt) to
#                       $CI_REPORTS/NAME (or title)/test-report.txt and
#                       check it; a build that did not build gets a
#                       report saying so
#   oot-check NAME      check an out-of-tree build for links and copied
#                       sources, and its source tree for changes
#   install-check NAME  install it into a staging directory and check it
#   logs NAME           show its unicon-config.log and unicon-features.log
#   dir NAME            print its build directory
#
# Environment: CI_WORK (default ../ci-work beside the source tree) holds
# the build directories, the clone and the saved list; CI_REPORTS
# (default $CI_WORK/reports); MAKE (default make); CI_JOBS, the cores to
# use (default all).
#
# POSIX sh: MSYS2, FreeBSD, Linux.

set -u

here=$(cd "$(dirname "$0")" && pwd)
src=$(cd "$here/../.." && pwd)
work=${CI_WORK:-$(dirname "$src")/ci-work}
mkdir -p "$work"
work=$(cd "$work" && pwd)
reports=${CI_REPORTS:-$work/reports}
case $reports in /*) ;; *) reports=$PWD/$reports;; esac
make=${MAKE:-make}
phase=${1:?usage: ci-build.sh phase [name] [args]}
shift

if [ "$phase" = setup ]; then
   printf '%s\n' "${CI_CONFIGS:?CI_CONFIGS is not set}" > "$work/configs"
fi
if [ ! -f "$work/configs" ]; then
   echo "::error::no configurations; run the setup phase first"
   exit 1
fi

# Each configuration as "name|where|options", without blank lines,
# comments or lines with no name.
configs() {
   sed -e 's/^[[:space:]]*//' -e '/^$/d' -e '/^#/d' -e '/^|/d' "$work/configs"
}

slug() {
   printf '%s' "$1" | tr 'A-Z' 'a-z' | tr -c 'a-z0-9\n' '-'
}

intree=no
if configs | cut -d'|' -f2 | grep -qx tree; then intree=yes; fi
anyoot=no
if configs | cut -d'|' -f2 | grep -qx oot; then anyoot=yes; fi

ootsrc() {
   if [ $intree = yes ]; then echo "$work/src"; else echo "$src"; fi
}

cores=${CI_JOBS:-}
[ -n "$cores" ] || cores=$(getconf _NPROCESSORS_ONLN 2>/dev/null) || cores=
[ -n "$cores" ] || cores=$(nproc 2>/dev/null) || cores=
[ -n "$cores" ] || cores=$(sysctl -n hw.ncpu 2>/dev/null) || cores=
[ -n "$cores" ] || cores=1

case $phase in
setup)
   rm -f "$work"/*.configured "$work"/*.built
   if [ $intree = yes ] && [ $anyoot = yes ]; then
      rm -rf "$work/src"
      git clone -q "$src" "$work/src" || exit 1
   fi
   configs | while IFS='|' read -r name where opts; do
      echo "$name: $where, configure $opts"
   done
   exit 0;;
esac

# The phases below are for one build.
name=${1:?usage: ci-build.sh $phase name}
shift
line=$(configs | awk -F'|' -v n="$name" '$1 == n { print; exit }')
if [ -z "$line" ]; then
   echo "::error::no configuration named $name"
   exit 1
fi
where=$(printf '%s\n' "$line" | cut -d'|' -f2)
opts=$(printf '%s\n' "$line" | cut -d'|' -f3-)
s=$(slug "$name")
if [ "$where" = tree ]; then dir=$src; else dir=$work/$s; fi

# A phase that needs a finished build stops when there is none.
need_build() {
   if [ ! -f "$work/$s.built" ]; then
      echo "::error::$name did not build"
      exit 1
   fi
}

case $phase in
dir)
   echo "$dir";;

configure)
   rm -f "$work/$s.configured" "$work/$s.built"
   if [ "$where" = oot ]; then
      mkdir -p "$dir" && cd "$dir" &&
         eval "sh \"\$(ootsrc)/configure\" $opts" </dev/null
   else
      cd "$dir" && eval "sh ./configure $opts" </dev/null
   fi || exit 1
   touch "$work/$s.configured";;

make)
   if [ ! -f "$work/$s.configured" ]; then
      echo "::error::$name is not configured"
      exit 1
   fi
   echo "$name: $make -j$cores"
   (cd "$dir" && $make -j$cores) </dev/null || exit 1
   touch "$work/$s.built";;

run)
   need_build
   cd "$dir" && "$@" </dev/null;;

test)
   need_build
   [ $# -gt 0 ] || set -- Test
   cd "$dir" && $make "$@" </dev/null;;

report)
   target=${1:-Report}
   title=${2:-$name}
   mkdir -p "$reports/$title"
   out="$reports/$title/test-report.txt"
   if [ ! -f "$work/$s.built" ]; then
      if [ -f "$work/$s.configured" ]; then step=make; else step=configure; fi
      {
         echo "$name: the $step step failed, so no tests ran"
         echo "Result: FAIL  (the build failed)"
      } > "$out"
   else
      (cd "$dir" && $make -C tests "$target") > "$out" 2>&1 </dev/null
   fi
   cat "$out"
   sh "$here/ci-check-test-report.sh" "$out";;

oot-check)
   need_build
   if [ "$where" != oot ]; then
      echo "$name builds in the source tree"
      exit 0
   fi
   # The build directory holds stub makefiles and what the build made,
   # never links to the sources or copies of them.  The .icn files
   # allowed here are the ones the build generates.
   bad=$(cd "$dir" &&
      find . -type l -o \( -name '*.icn' -o -name '*.std' -o -name '*.dat' -o -name '*.y' \) \
         ! -path ./uni/unicon/nocc.icn ! -path ./uni/parser/unigram.icn \
         ! -path ./uni/uflex/flexgram.icn ! -path ./uni/uflex/flexgram_tab.icn \
         ! -path ./src/iyacc/test/calc.icn ! -path ./ipl/cfuncs/cfunc.icn \
         ! -path ./uni/uhelp/uhelpdir.icn -print)
   if [ -n "$bad" ]; then
      echo "::error::$name: the build directory has links or copied sources"
      printf '%s\n' "$bad"
      exit 1
   fi
   echo "$name: no links or copied sources"
   changed=$(git -C "$(ootsrc)" status --porcelain --ignored)
   if [ -n "$changed" ]; then
      echo "::error::$name changed its source tree"
      echo "$changed"
      exit 1
   fi
   echo "$name left its source tree unchanged";;

install-check)
   need_build
   stage=$work/stage/$s
   rm -rf "$stage"
   (cd "$dir" && $make install DESTDIR="$stage" &&
      DESTDIR="$stage" sh "$here/ci-check-install.sh" "$make") </dev/null;;

logs)
   for f in unicon-config.log unicon-features.log; do
      echo "::group::$f"
      if [ -f "$dir/$f" ]; then cat "$dir/$f"; else echo "$f: (not present)"; fi
      echo "::endgroup::"
   done;;

*)
   echo "ci-build.sh: unknown phase $phase" >&2
   exit 2;;
esac
