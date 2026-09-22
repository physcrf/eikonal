#!/bin/sh
# 在工作区内启动一个常驻的 SBCL REPL，通过命名管道接受输入。
#
#   ./repl-up.sh                       # 后台启动，日志写到 _repl.out
#   echo '(+ 1 2)' | ./repl-send.sh    # 发送形式并取回新增输出
#   echo '(sb-ext:exit)' | ./repl-send.sh   # 结束这个 REPL
#
# 之所以用管道而不是交互式终端：DSH 的每次 bash 调用都是全新 shell，拿不到
# 长期 TTY；同时沙箱不允许写 ~/.cache/common-lisp，所以先加载 repl-init.lisp
# 把 ASDF 的编译产物重定向到工作区。
set -eu
here=$(cd "$(dirname "$0")" && pwd)
fifo="$here/_repl.fifo"
out="$here/_repl.out"

rm -f "$fifo" "$out"
mkfifo "$fifo"
# 自己持有写端，否则 sbcl 会立刻读到 EOF 而退出。
exec 3<>"$fifo"

echo "REPL 启动中，输出见 $out"
exec sbcl --noinform --load "$here/repl-init.lisp" <"$fifo" >>"$out" 2>&1
