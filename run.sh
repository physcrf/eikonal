#!/bin/sh
# Build eikonal against the local McCLIM checkout.
#
#   ./run.sh                        # build + load check
#   EIKONAL_RUN=1 ./run.sh          # build and open the editor
set -eu
here=$(cd "$(dirname "$0")" && pwd)
: "${DISPLAY:=:0}"
export DISPLAY

# 本机私密设置放在 ~/.eikonalrc —— 它现在是**编辑器的 Lisp 初始化文件**（像 .emacs），
# 由 CLIMACS 启动时 LOAD-INIT-FILE 读进来（~/.eikonalrc 软链到 ~/Nutstore/.eikonalrc）。
# 这里不再 source 它：里面是 Lisp，shell 读不了；凭据在开窗时由 `(setf (uiop:getenv …))`
# 设进进程环境。

mkdir -p /home/crf/.quicklisp/local-projects/_eikonal-fasl

exec sbcl --non-interactive \
     --eval '(declaim (sb-ext:muffle-conditions sb-ext:compiler-note))' \
     --load "$here/run.lisp"
