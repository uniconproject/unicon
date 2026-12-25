#!/bin/sh
#
# ci-iconc-programs.sh build
#
# Build Unicon's own programs with iconc (unicon -C) and put them in
# place of the ones in build/bin, so that "make Test" then runs the
# suite with a compiled translator, udb, ulsp and the rest.  build is a
# finished build of the source tree this script is in, in the tree or
# out of it.  The programs are built with the translator in build/bin
# and replace the ones there only once all of them have built.
#
# Each program is compiled in its directory under build/uni, where its
# packages are.  Its output goes to build/iconc-programs/log/NAME.log and
# the program to build/iconc-programs/bin.  The exit status is 1 if any
# program fails to build.
#
# POSIX sh.

set -u

here=$(cd "$(dirname "$0")" && pwd)
src=$(cd "$here/../.." && pwd)
bld=$(cd "${1:?usage: ci-iconc-programs.sh build}" && pwd)
out=$bld/iconc-programs
unicon=$bld/bin/unicon
tmo=${ICONC_PROGRAM_TIMEOUT:-1200}

if [ ! -x "$unicon" ]; then
   echo "::error::$bld has no bin/unicon"
   exit 1
fi

rm -rf "$out"
mkdir -p "$out/bin" "$out/log"
failed=

# build name dir ipath args...: build one program from uni/dir, with
# IPATH set to ipath when that is not empty.  A source that the build
# generates is taken from the build directory, the others from the
# source tree.  Links are also looked up in the program's source
# directory.
build() {
   name=$1 dir=$2 ipath=$3
   shift 3
   args=
   for a in "$@"; do
      case $a in
      -*) ;;
      *) if [ -f "$bld/uni/$dir/$a" ]; then a=$bld/uni/$dir/$a
         else a=$src/uni/$dir/$a; fi;;
      esac
      args="$args $a"
   done
   start=$(date +%s)
   (cd "$bld/uni/$dir" && { [ -z "$ipath" ] || export IPATH="$ipath"; } &&
      LPATH="$src/uni/$dir" timeout "$tmo" "$unicon" -C \
         -o "$out/bin/$name" $args) > "$out/log/$name.log" 2>&1 </dev/null
   rc=$?
   if [ $rc -ne 0 ] || [ ! -x "$out/bin/$name" ]; then
      echo "::group::$name failed (exit $rc)"
      tail -40 "$out/log/$name.log"
      echo "::endgroup::"
      failed="$failed $name"
   fi
   printf '%-12s exit %3d  %4d s\n' "$name" "$rc" $(( $(date +%s) - start ))
}

icn() { (cd "$src/uni/$1" && ls *.icn); }

build unidep unidep "" filearg.icn fileargclass.icn main.icn symbolinfo.icn \
   symboltable.icn util.icn
build unicon unicon "" unicon.icn unigram.icn unilex.icn tree.icn preproce.icn \
   idol.icn unix.icn tokens.icn yyerror.icn main.icn cfy.icn ca.icn deps.icn \
   nocc.icn
build unidoc unidoc "" $(icn unidoc)
build uscribe uscribe "" $(icn uscribe)
build ulsp ulsp "$bld/uni/unidoc" launch-lsp.icn uri.icn \
   diagnostics.icn file_handler.icn database.icn server.icn completion.icn \
   signature.icn hover.icn definition.icn lsif.icn symbols.icn folding.icn \
   unifmt.icn formatting.icn scopes.icn references.icn
build udb udb "" lib/listener.icn lib/memory.icn lib/structaliases.icn \
   lib/structusage.icn lib/looptime.icn lib/proctime.icn lib/procprofile.icn \
   lib/varprofile.icn lib/deadvar.icn lib/failedloop.icn \
   lib/failedsubscript.icn lib/typechange.icn lib/counter_deref.icn \
   lib/counter_pcall.icn lib/counter_line.icn lib/counter_syntax.icn \
   dta/atomic_agent.icn dta/temporals.icn udb.icn icode.icn srcfile.icn \
   state.icn agent.icn internals.icn externals.icn breakpoint.icn \
   watchpoint.icn stepping.icn stack.icn data.icn trace.icn evaluator.icn \
   session.icn adapter.icn console.icn help.icn coexp.icn symtab.icn \
   system.icn exparser.icn dap_message.icn
build uflex uflex "" flexgram.icn main.icn uflex-lex.icn ulexskel.icn \
   uflexskel.icn automata.icn tree.icn convert.icn automatadfa.icn ulpp.icn
build ie progs "" ie.icn
build uprof progs "" uprof.icn
build umake progs "" -DMAIN umake.icn
build ivibmigrate util "" ivibmigrate.icn
build ui ide "$bld/uni/unicon" ui.icn ide.icn \
   hfiledialog.icn buffertextlist.icn buffertabset.icn buffertabitem.icn \
   mainbar.icn modified.icn preferences.icn templates.icn definitions.icn \
   uproject.icn classbrowser.icn imgs.icn utags.icn matchparen.icn \
   qu_replace.icn online.icn about.icn is_binary.icn ptyDispatcher.icn \
   shelletl.icn funclookup.icn bufferio.icn
build ivib ide/ivib "" linkfiles.icn

if [ -n "$failed" ]; then
   echo "::error::iconc did not build:$failed"
   exit 1
fi
cp "$out"/bin/* "$bld/bin/" || exit 1
echo "Moved $(ls "$out/bin" | wc -l) programs built with iconc into $bld/bin"
