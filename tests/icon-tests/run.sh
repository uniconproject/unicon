#!/bin/sh
#
#  run.sh [-b bindir] [-o dir] mode icon-tests
#
#  Runs the conformance checks and correctness programs of icon-tests
#  (https://github.com/proebsting/icon-tests), found in the directory
#  icon-tests, under Unicon, and compares what does not pass with the
#  known results in mode.expected beside this script.
#
#  mode is "interp" (programs run by the interpreter) or "iconc"
#  (programs compiled by "unicon -C").  bindir holds unicon and iconc;
#  the default is the bin directory of this tree.
#
#  It writes dir/test-report.txt (default: the current directory), with
#  a Result line in the form of "make Report", and dir/mode.actual, the
#  results in the form of mode.expected.  The Result line counts the
#  known differences as skipped.  The exit status is 0 if every
#  result is as expected.  A result that changes, for better or worse,
#  is a failure: when the change is intended, copy mode.actual over
#  mode.expected.

usage() { echo "usage: run.sh [-b bindir] [-o dir] interp|iconc icon-tests" >&2; exit 2; }

here=$(cd "$(dirname "$0")" && pwd)
bindir=$here/../../bin
out=.
while getopts b:o: opt; do
    case $opt in
    b) bindir=$OPTARG;;
    o) out=$OPTARG;;
    *) usage;;
    esac
done
shift $((OPTIND - 1))
[ $# -eq 2 ] || usage
mode=$1
suite=$(cd "$2" && pwd) || exit 2
bindir=$(cd "$bindir" && pwd) || exit 2
mkdir -p "$out" && out=$(cd "$out" && pwd) || exit 2

work=$(mktemp -d "${TMPDIR:-/tmp}/icontests.XXXXXX") || exit 2
trap 'rm -rf "$work"' EXIT

# The adapter: how icon-tests builds a program and a linked module.
# A compiled program is compiled with the modules it links.
case $mode in
interp)
    cat > "$work/adapter" <<END
IMPL=unicon
build() { "$bindir/unicon" -s -o "\$2" "\$1"; }
library() { "$bindir/unicon" -s -c "\$1"; }
END
    ;;
iconc)
    cat > "$work/adapter" <<END
IMPL=unicon-iconc
build() { "$bindir/unicon" -C -fa -s -o "\$2" "\$1"; }
END
    ;;
*) usage;;
esac

# Icon starts every program with &random at 0, Unicon with a random seed.
# The outputs of the correctness programs that use random numbers are
# Icon's from that start, so each program is built to set &random to 0
# first, which selects the same sequence.  The assignment goes in front
# of the first statement of main(), on its line, so that line numbers do
# not change.  The source is put back for the programs that read it.
cat > "$work/seed.awk" <<'END'
/^procedure[ \t]+main[ \t]*\(/ { decl = 1; print; next }
decl && (more || /^[ \t]*(local|static|initial)[ \t]/) {
    more = /,[ \t]*$/
    print
    next
    }
decl && !/^[ \t]*(#|$)/ { decl = 0; print "&random := 0; " $0; next }
{ print }
END
{
    sed 's/^build()/compile()/' "$work/adapter"
    cat <<END
build() {
    mv "\$1" "\$1.orig" || return 1
    awk -f "$work/seed.awk" "\$1.orig" > "\$1" && compile "\$1" "\$2"
    status=\$?
    mv "\$1.orig" "\$1"
    return \$status
}
END
} > "$work/adapter-seeded"

start=$(date +%s)
"$suite/conformance/run" -o "$work/conformance.jsonl" "$work/adapter"
"$suite/correctness/run" "$work/adapter-seeded" > "$work/correctness.txt"

# Each result that is not a pass, one a line: "conformance ID STATUS"
# for a check, "correctness GROUP/NAME: REASON" for a program.  The
# reason says how many lines of the output differ, so a known difference
# that grows or shrinks is a change.  It leaves out the first error of a
# program that is not built.
{
    sed -n 's/.*"id":"\([^"]*\)".*"status":"\([^"]*\)".*/conformance \1 \2/p' \
        "$work/conformance.jsonl" | grep -v ' pass$' | grep -v ' info$'
    grep '^FAIL ' "$work/correctness.txt" |
        sed -e 's/^FAIL /correctness /' -e 's/: not built.*/: not built/'
} | LC_ALL=C sort > "$out/$mode.actual"

checks=$(grep -c '"status":' "$work/conformance.jsonl")
programs=$(grep -c -e '^ok ' -e '^FAIL ' "$work/correctness.txt")
LC_ALL=C sort "$here/$mode.expected" > "$work/expected"
diff "$work/expected" "$out/$mode.actual" > "$work/diff"
changed=$(grep '^[<>]' "$work/diff" | sed 's/^[<>] [a-z]* \([^ :]*\).*/\1/' | LC_ALL=C sort -u)
nchanged=$(printf '%s' "$changed" | grep -c .)
known=$(grep -c . "$work/expected")
total=$((checks + programs))
secs=$(($(date +%s) - start))

{
    echo "icon-tests $(git -C "$suite" rev-parse --short HEAD 2>/dev/null), $mode"
    tail -1 "$work/correctness.txt"
    echo "$checks conformance checks; $known known differences from Icon 9"
    if [ "$nchanged" -gt 0 ]; then
        echo ""
        echo "Results that changed (< known, > now):"
        grep '^[<>]' "$work/diff"
        echo ""
        echo "If the change is intended, copy $mode.actual over tests/icon-tests/$mode.expected."
        echo "Summary icon-tests $mode  FAIL: $(echo $changed)"
        echo "Result: FAIL  ($((total - known - nchanged)) passed, $nchanged failed, $known skipped) in $secs seconds"
    else
        echo "Result: pass  ($((total - known)) passed, 0 failed, $known skipped) in $secs seconds"
    fi
} > "$out/test-report.txt"
cat "$out/test-report.txt"
[ "$nchanged" -eq 0 ]
