#!/bin/sh
# 把 stdin 里的 Lisp 形式发送给常驻 REPL（见 climacs-repl-up.sh），并打印新增输出。
#   echo '(+ 1 2)' | ./repl-send.sh
#   echo '(start-climacs)' | ./repl-send.sh _climacs-repl.fifo _climacs-repl.out
# 默认路径相对本脚本所在目录，所以从任何地方调用都可以。
set -eu
here=$(cd "$(dirname "$0")" && pwd)
fifo=${1:-$here/_climacs-repl.fifo}
out=${2:-$here/_climacs-repl.out}
before=$(wc -c < "$out")
cat >> "$fifo"
sleep 2
tail -c +"$((before + 1))" "$out"
