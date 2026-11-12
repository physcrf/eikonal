#!/bin/sh
# Build eikonal against the local CLIM checkout.
#
#   ./run.sh                          # 开窗 + harness 标准档（默认）
#   EIKONAL_RUN=0 ./run.sh            # 只做构建与加载检查，不开窗
#   EIKONAL_CHAT=0 ./run.sh           # 完全不加载聊天后端
#   EIKONAL_CHAT_PROFILE=minimal ./run.sh
#   EIKONAL_DIRECTORY=/tmp ./run.sh   # 换默认目录（默认是本 checkout 的上一级）
#   EIKONAL_PACKAGES=0 ./run.sh       # 不加载包系统/任何包
#   EIKONAL_PACKAGE_AUTO_LOAD=none ./run.sh
#   EIKONAL_PACKAGE_AUTO_LOAD=selected ./run.sh
#   EIKONAL_UI_SCALE=1.0 ./run.sh      # 整套界面按比例缩放。不设 = 0.7（字号 18、窗口 1120x910）；
#                                      # 0.8 = 21px / 1280x1040；1.0 = 原来的 26px / 1600x1300。
set -eu
here=$(cd "$(dirname "$0")" && pwd)
: "${DISPLAY:=:0}"
export DISPLAY

# 默认启动参数：直接跑 ./run.sh 就是「开窗 + harness 标准档」。**用 := 只在「没给」或「给了
# 空」时才填默认值**，所以上面那几种覆盖照常生效；想改默认值就改这几行。
# （EIKONAL_CHAT_PROFILE 必须在这儿之前设好：后端在被加载那一趟读它，见 run.lisp。）
: "${EIKONAL_RUN:=1}"
: "${EIKONAL_CHAT:=1}"
: "${EIKONAL_CHAT_PROFILE:=standard}"
# 包系统默认开：本目录（EIKONAL_DIRECTORY）下所有带 eikonal-package.sexp 的
# eikonal.* 运行时包都自动加载；:all 会递归满足 :requires。退出开关：
#   EIKONAL_PACKAGES=0 / EIKONAL_PACKAGE_AUTO_LOAD=none
: "${EIKONAL_PACKAGES:=1}"
: "${EIKONAL_PACKAGE_AUTO_LOAD:=all}"
export EIKONAL_RUN EIKONAL_CHAT EIKONAL_CHAT_PROFILE
export EIKONAL_PACKAGES EIKONAL_PACKAGE_AUTO_LOAD

# 默认目录：编辑器的「默认目录」就是进程的当前目录 —— 没有 filepath 的缓冲区（scratch
# 页、聊天输入框）的 AI 锚点取 (uiop:getcwd)（chat.lisp 的 BUFFER-ANCHOR），`C-x C-f`
# 的相对路径也从它算（files.lisp）。默认取本 checkout 的上一级，也就是**工作区根**
# （本机是 ~/.quicklisp/local-projects），于是开箱就是「整个工作区」而不是 eikonal 自己。
: "${EIKONAL_DIRECTORY:=$(cd "$here/.." && pwd)}"
# 包发现路径默认就是本目录：只认带清单的 eikonal.* 包，不扫任意 .asd/tests。
: "${EIKONAL_PACKAGE_PATH:=$EIKONAL_DIRECTORY}"
export EIKONAL_PACKAGE_PATH
cd "$EIKONAL_DIRECTORY"

# 本机私密设置放在 ~/.eikonal.d/config.lisp —— 它现在是**编辑器的 Lisp 初始化文件**（像
# .emacs），由 EIKONAL 启动时 LOAD-INIT-FILE 读进来（~/.eikonal.d 软链到
# ~/Nutstore/.eikonal.d）。
# 这里不再 source 它：里面是 Lisp，shell 读不了；凭据在开窗时由 `(setf (uiop:getenv …))`
# 设进进程环境。

mkdir -p "$here/_eikonal-fasl"

# --core: start from the dumped editor image (dev/make-core.lisp).  The core
# has eikonal.editor and the source registry; run.lisp skips the full
# bootstrap scan.  Explicit flag only: a stale core must not be picked
# silently.
if [ "${1:-}" = "--core" ]; then
  shift
  core="$here/_eikonal-fasl/eikonal.core"
  if [ ! -f "$core" ]; then
    echo "没有 core：先跑 sbcl --non-interactive --load dev/make-core.lisp" >&2
    exit 1
  fi
  export EIKONAL_CORE="$core"
  set -- --core "$core" "$@"
fi

exec sbcl "$@" --non-interactive \
     --eval '(declaim (sb-ext:muffle-conditions sb-ext:compiler-note))' \
     --load "$here/run.lisp"
