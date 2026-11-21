#!/bin/sh
# repl.sh --- talk to a running Eikonal window (DL1).
#
#   ./run.sh                          # terminal 1: start（默认带 eval socket）
#   ./dev/repl.sh '(+ 1 2)'           # terminal 2: eval in the live frame
#   ./dev/repl.sh --snap /tmp/a.png   # screenshot
#   ./dev/repl.sh --trace 20          # recent input events
#
# 2026-11-21 起 ./run.sh 默认就开 socket（自开发回路）；--no-dev / EIKONAL_DEV=0 关掉。
set -eu
here=$(cd "$(dirname "$0")" && pwd)
exec python3 "$here/tools/repl-client.py" "$@"
