#!/bin/sh
# repl.sh --- talk to a running Eikonal window (DL1).
#
#   ./run.sh --dev                    # terminal 1: start with eval socket
#   ./dev/repl.sh '(+ 1 2)'           # terminal 2: eval in the live frame
#   ./dev/repl.sh --snap /tmp/a.png   # screenshot
#   ./dev/repl.sh --trace 20          # recent input events
#
# The socket is off in daily use; --dev turns it on for this process.
set -eu
here=$(cd "$(dirname "$0")" && pwd)
exec python3 "$here/tools/repl-client.py" "$@"
