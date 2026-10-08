#!/bin/sh
# Build eikonal against the local McCLIM checkout.
#
#   ./run.sh                          # 开窗 + dsh 标准档（默认）
#   EIKONAL_RUN=0 ./run.sh            # 只做构建与加载检查，不开窗
#   EIKONAL_CHAT=0 ./run.sh           # 完全不加载聊天后端
#   EIKONAL_CHAT_PROFILE=minimal ./run.sh
set -eu
here=$(cd "$(dirname "$0")" && pwd)
: "${DISPLAY:=:0}"
export DISPLAY

# 默认启动参数：直接跑 ./run.sh 就是「开窗 + dsh 标准档」。**用 := 只在「没给」或「给了
# 空」时才填默认值**，所以上面那几种覆盖照常生效；想改默认值就改这三行。
# （EIKONAL_CHAT_PROFILE 必须在这儿之前设好：后端在被加载那一趟读它，见 run.lisp。）
: "${EIKONAL_RUN:=1}"
: "${EIKONAL_CHAT:=1}"
: "${EIKONAL_CHAT_PROFILE:=standard}"
export EIKONAL_RUN EIKONAL_CHAT EIKONAL_CHAT_PROFILE

# 本机私密设置放在 ~/.eikonal.d/config.lisp —— 它现在是**编辑器的 Lisp 初始化文件**（像
# .emacs），由 CLIMACS 启动时 LOAD-INIT-FILE 读进来（~/.eikonal.d 软链到
# ~/Nutstore/.eikonal.d）。
# 这里不再 source 它：里面是 Lisp，shell 读不了；凭据在开窗时由 `(setf (uiop:getenv …))`
# 设进进程环境。

mkdir -p /home/crf/.quicklisp/local-projects/_eikonal-fasl

exec sbcl --non-interactive \
     --eval '(declaim (sb-ext:muffle-conditions sb-ext:compiler-note))' \
     --load "$here/run.lisp"
