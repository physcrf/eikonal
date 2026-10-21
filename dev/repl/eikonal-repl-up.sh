#!/bin/sh
# 启动带 climacs-2 的常驻 SBCL REPL（见 eikonal-init.lisp）。
#
#   ./eikonal-repl-up.sh
#   echo '(start-eikonal)' | ./repl-send.sh _eikonal-repl.fifo _eikonal-repl.out
#   echo '(uiop:quit)'   | ./repl-send.sh _eikonal-repl.fifo _eikonal-repl.out
set -eu
here=$(cd "$(dirname "$0")" && pwd)
: "${DISPLAY:=:0}"
export DISPLAY
fifo="$here/_eikonal-repl.fifo"
out="$here/_eikonal-repl.out"

rm -f "$fifo" "$out"
mkfifo "$fifo"
exec 3<>"$fifo"

echo "eikonal REPL 启动中（首次会编译，输出见 $out）"
exec sbcl --noinform --load "$here/eikonal-init.lisp" <"$fifo" >>"$out" 2>&1
