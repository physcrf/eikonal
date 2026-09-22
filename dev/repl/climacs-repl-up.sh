#!/bin/sh
# 启动带 climacs-2 的常驻 SBCL REPL（见 climacs-init.lisp）。
#
#   ./climacs-repl-up.sh
#   echo '(start-climacs)' | ./repl-send.sh _climacs-repl.fifo _climacs-repl.out
#   echo '(sb-ext:exit)'   | ./repl-send.sh _climacs-repl.fifo _climacs-repl.out
set -eu
here=$(cd "$(dirname "$0")" && pwd)
: "${DISPLAY:=:0}"
export DISPLAY
fifo="$here/_climacs-repl.fifo"
out="$here/_climacs-repl.out"

rm -f "$fifo" "$out"
mkfifo "$fifo"
exec 3<>"$fifo"

echo "climacs REPL 启动中（首次会编译，输出见 $out）"
exec sbcl --noinform --load "$here/climacs-init.lisp" <"$fifo" >>"$out" 2>&1
