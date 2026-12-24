#!/bin/sh
#
# xvfb.sh command [arg ...]
#
# Run a command on an Xvfb server of its own, and stop the server when the
# command ends.  The server picks a free display number itself, so any
# number of these can run at once.  The command's exit status is kept.
# The server is $XVFB when that is set, as "make XVFB=/path/to/Xvfb"
# sets it, else the Xvfb on the PATH.  It does not start over when its last
# window closes (-noreset): a program that connects then can wait for ever.
#

tmp=$(mktemp "${TMPDIR:-/tmp}/xvfb.XXXXXX") || exit 1
"${XVFB:-Xvfb}" -displayfd 3 -noreset -nolisten tcp -screen 0 1280x1024x24 \
   3>"$tmp" </dev/null >"$tmp.log" 2>&1 &
pid=$!
trap 'kill $pid 2>/dev/null; rm -f "$tmp" "$tmp.log"' EXIT
trap 'exit 130' INT TERM
trap 'exit 129' HUP

# the server writes its display number when it is ready
n=0
until [ -s "$tmp" ]; do
   if ! kill -0 $pid 2>/dev/null || [ $n -ge 300 ]; then
      echo "Xvfb did not start:" >&2
      cat "$tmp.log" >&2
      exit 1
   fi
   # a sleep that takes whole seconds only waits longer
   sleep 0.1 2>/dev/null || sleep 1
   n=$((n + 1))
done

DISPLAY=:$(head -n 1 "$tmp")
export DISPLAY
"$@"
