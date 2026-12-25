#!/bin/sh
# Build eikonal against the local CLIM checkout.
#
#   ./run.sh                          # 默认：开窗 + harness 标准档 + 自开发回路
#                                     #   动作空间 runtime-dev（合并后 24 个平台工具）
#   ./run.sh --lite                   # 自开发回路 + runtime-dev-lite（7 个常用工具）
#   ./run.sh --full                   # 显式要求完整 runtime-dev（默认已开，幂等）
#   ./run.sh --no-dev                 # 关自开发回路（socket / live 提升 / 运行时写；
#                                     #   动作空间回 editor-act）
#   EIKONAL_DEV=0 ./run.sh            # 同上，环境变量写法
#   EIKONAL_RUN=0 ./run.sh            # 只做构建与加载检查，不开窗
#   EIKONAL_CHAT=0 ./run.sh           # 完全不加载聊天后端
#   EIKONAL_CHAT_PROFILE=minimal ./run.sh
#   EIKONAL_DIRECTORY=/tmp ./run.sh   # 换默认目录（默认是调用者所在目录；在 / 或工作区根里
#                                     # 启动时取工作区根，见下面「默认目录」一段）
#   EIKONAL_PACKAGES=0 ./run.sh       # 不加载包系统/任何包
#   EIKONAL_CONTENT=0 ./run.sh        # 不加载内容子系统（markdown/math/image/sketch 与样式）
#   ./run.sh --no-content             # 同上（默认加载内容子系统）
#   EIKONAL_PACKAGE_AUTO_LOAD=none ./run.sh
#   EIKONAL_PACKAGE_AUTO_LOAD=selected ./run.sh
#   EIKONAL_PACKAGE_AUTO_LOAD=all ./run.sh   # 显式覆盖 auto-load.sexp（缺省 :selected）
#   EIKONAL_RUN=0 ./run.sh            # headless：core 新鲜就用 core，否则回退源码
#   ./run.sh --core                   # headless 强制 core（缺失就报错）；开窗直接报错退出
#                                      # （core 与 SDL frame 不兼容；开窗请用 --source）
#   ./run.sh --source                 # 强制源码
#   ./run.sh --dev                    # 显式要求自开发回路（默认已开，幂等）
#   ./run.sh --no-supervise           # 开窗不套重启 supervisor（结构改动需手动重启）
#   EIKONAL_SUPERVISE=0 ./run.sh      # 同上，环境变量写法
#   EIKONAL_SELFMOD_AUTO_RESTART=0 ./run.sh # 仍套 supervisor，但 pending-restart 不自动重启，等用户手动重启
#   EIKONAL_CORE=0 ./run.sh --core    # 关掉 core，走源码
#   EIKONAL_CORE=/path ./run.sh --core # 换一个 core 文件
#   EIKONAL_USERINIT=1 ./run.sh       # 保留读 ~/.sbclrc（默认 --no-userinit，由 bootstrap 加载 quicklisp）
#   EIKONAL_DYNAMIC_SPACE_MB=12288 ./run.sh # 源码模式的 SBCL 堆（默认 8192；--core 不传）
#                                      # SBCL 默认只有 1GB；长会话（聊天历史/大页面/反复导出）
#                                      # 会顶到上限后在任何一次分配里闪退。4GB 在 2026-12-17 又
#                                      # 被一个 2600+ 条消息的长会话 + 转录重画顶满，所以默认抬到 8GB。
#   EIKONAL_UI_SCALE=auto ./run.sh     # 按桌面缩放（Xft.dpi / GNOME text-scale / GDK_SCALE）自动挑比例，并按屏幕大小封顶
#   EIKONAL_UI_SCALE=1.0 ./run.sh      # 整套界面按比例缩放。不设 = 0.7（字号 18、窗口 1120x910）；
#                                      # 0.8 = 21px / 1280x1040；1.0 = 原来的 26px / 1600x1300。
#   EIKONAL_HIDPI=1 ./run.sh           # 在 2x 显示器上启用 SDL3 原生 HiDPI 帧
#   EIKONAL_HIDPI_SCALE=2.0 ./run.sh   # 1x 显示器上强制 2x 图像（测试/调试覆盖）
#   ./run.sh FILE                     # 启动后打开 FILE（安装成 eikonal 后就是 eikonal FILE）；
#                                     #   编辑面板与聊天列默认都显示
set -eu
# 用户 shell 的当前目录：脚本后面会 cd 到 EIKONAL_DIRECTORY，相对文件参数要按
# 调用者所在目录解析，而不是按工作区根。
invocation_dir=$(pwd -P)
# 允许 ~/.local/bin/eikonal（或 /usr/local/bin）是 run.sh 的符号链接：$0 是链接时，
# dirname 会落在 bin 目录；readlink -f 找回本 checkout 的真实路径。
self=$0
if command -v readlink >/dev/null 2>&1; then
    resolved=$(readlink -f "$0" 2>/dev/null || true)
    if [ -n "$resolved" ]; then self=$resolved; fi
fi
here=$(cd "$(dirname "$self")" && pwd)
# 窗口标题固定为 Eikonal，不再拼 git HEAD；确认源码版本看 `M-x image-status` 或
# 进程命令行。
: "${DISPLAY:=:0}"
export DISPLAY

# 默认走 SDL3 X11（Wayland 会话里即 XWayland）：窗口标题栏、最小化/最大化/关闭
# 按钮由 Mutter 负责，是系统自带的窗口装饰。SDL3 的 Wayland 后端在 GNOME 下要靠
# libdecor 画标题栏，但 eikonal 的 SDL 事件循环在独立线程，libdecor 的 GTK 插件拒绝
# 在这个线程初始化，只剩 Cairo 回退标题栏（装了 libdecor-0-plugin-1-cairo 才有）。
# 需要原生 Wayland 时显式 `SDL_VIDEODRIVER=wayland ./run.sh`。
if [ -z "${SDL_VIDEODRIVER:-}" ] && [ -n "${WAYLAND_DISPLAY:-}" ] && [ -n "${DISPLAY:-}" ]; then
    SDL_VIDEODRIVER=x11
    export SDL_VIDEODRIVER
fi

# 输入法（仅 X11/XIM 路径）：SDL3 的 X11 文本输入走 XIM。客户端该找哪个 XIM 名字，
# 由正在跑的 fcitx5 自己的 XMODIFIERS 决定（fcitx5 猜服务名时读它自己的环境变量，
# 不是 eikonal 的）。GNOME 默认给会话 @im=ibus；若 fcitx5 也以这个名字启动，它的
# XIM 服务会和 IBus 抢同一个名字，登录时容易起不来。这里从 fcitx5 进程的
# XMODIFIERS 对齐 eikonal 的客户端环境，读不到就按 fcitx5 的默认值 @im=fcitx。
# fcitx5 不在跑时保留调用方已有的设置。
if [ "${SDL_VIDEODRIVER:-x11}" = "x11" ] \
   && command -v fcitx5-remote >/dev/null 2>&1 \
   && fcitx5-remote --check >/dev/null 2>&1; then
    fcitx_pid=$(pgrep -n -x fcitx5 2>/dev/null || true)
    fcitx_xmodifiers=
    if [ -n "$fcitx_pid" ] && [ -r "/proc/$fcitx_pid/environ" ]; then
        fcitx_xmodifiers=$(tr '\0' '\n' < "/proc/$fcitx_pid/environ" \
            | sed -n 's/^XMODIFIERS=//p' | head -n 1)
    fi
    case "$fcitx_xmodifiers" in
        @im=*) XMODIFIERS=$fcitx_xmodifiers ;;
        *) XMODIFIERS=@im=fcitx ;;
    esac
    SDL_IM_MODULE=fcitx
    export XMODIFIERS SDL_IM_MODULE
fi

# 默认启动参数：直接跑 ./run.sh 就是「开窗 + harness 标准档」。**用 := 只在「没给」或「给了
# 空」时才填默认值**，所以上面那几种覆盖照常生效；想改默认值就改这几行。
# （EIKONAL_CHAT_PROFILE 必须在这儿之前设好：后端在被加载那一趟读它，见 run.lisp。）
: "${EIKONAL_RUN:=1}"
: "${EIKONAL_CHAT:=1}"
: "${EIKONAL_CHAT_PROFILE:=standard}"
# 包系统默认开；自动加载模式由包系统自己决定（缺省 :selected，可被 <package-directory>/
# auto-load.sexp 覆盖）。RUN.SH 不再把 all 写死进环境：写死会让 `M-x
# set-package-auto-load-mode` 落盘的 :selected/:none 在下一次启动时被环境变量压掉
# （2026-11-21）。要临时覆盖再显式给环境变量：
#   EIKONAL_PACKAGE_AUTO_LOAD=selected ./run.sh
#   EIKONAL_PACKAGE_AUTO_LOAD=none ./run.sh
: "${EIKONAL_PACKAGES:=1}"
: "${EIKONAL_PACKAGE_AUTO_LOAD:=}"
: "${EIKONAL_CONTENT:=1}"
export EIKONAL_RUN EIKONAL_CHAT EIKONAL_CHAT_PROFILE
export EIKONAL_PACKAGES EIKONAL_PACKAGE_AUTO_LOAD
export EIKONAL_CONTENT

# 默认目录：编辑器的「默认目录」就是进程的当前目录 —— 没有 filepath 的缓冲区（scratch
# 页、聊天输入框）的 AI 锚点取 (uiop:getcwd)（chat.lisp 的 BUFFER-ANCHOR），`C-x C-f`
# 的相对路径也从它算（files.lisp），聊天后端拿会话锚点当 agent 的 cwd
# （harness-backend.lisp 的 CHAT-WORKSPACE）。所以它默认就是**调用者当时所在的目录**：
# `cd ~/Notes/sf && eikonal` 就把工作区开在 sf，和 emacs 一样。
#
# 两种情况仍然取**工作区根**（本 checkout 的上一级）：
#   1. 在工作区根里面（含 checkout 自己和同级的 eikonal.* checkout）启动 —— `./run.sh`
#      开箱是「整个工作区」而不是 eikonal 自己，自开发回路要的就是这个，从 eikonal.clim
#      里启动也不该换一个空工作区；
#   2. 在 / 里启动 —— 避免把整个根目录当工作区。
# `$HOME` 不再回落到工作区根：在 ~ 启动就用 ~ 当默认目录。其他工作区**外面**的目录也按
# 启动目录开；显式 EIKONAL_DIRECTORY 一律优先。
workspace_root=$(cd "$here/.." && pwd)
if [ -z "${EIKONAL_DIRECTORY:-}" ]; then
  case "$invocation_dir" in
    /|"$workspace_root"|"$workspace_root"/*) EIKONAL_DIRECTORY=$workspace_root ;;
    *) EIKONAL_DIRECTORY=$invocation_dir ;;
  esac
fi
# 包发现路径：默认**工作区根**（同级 checkout：eikonal.latex / .pdf / .ebib / .loom /
# .clim / .harness），从一个别处的目录启动不该把包系统一起清空。默认目录与它不同（例如从
# ~/Notes/sf 启动）就把那个目录也捎上：发现只扫一层、只认带清单的包，代价可以忽略，
# 而「EIKONAL_DIRECTORY 指向放着自己包的目录」的老用法照旧能发现包。显式
# EIKONAL_PACKAGE_PATH 一律优先。
if [ -z "${EIKONAL_PACKAGE_PATH:-}" ]; then
  EIKONAL_PACKAGE_PATH=$workspace_root
  # eikonal.knowledge is a monorepo: its runtime packages (ebib/wiki/rag) put
  # their manifests one level below the checkout root.  Add that root so they
  # are discovered like the sibling package checkouts.
  for knowledge in "$workspace_root/eikonal.knowledge" \
                   "$EIKONAL_DIRECTORY/eikonal.knowledge"; do
    if [ -d "$knowledge" ]; then
      case ":$EIKONAL_PACKAGE_PATH:" in
        *":$knowledge:"*) ;;
        *) EIKONAL_PACKAGE_PATH=$EIKONAL_PACKAGE_PATH:$knowledge ;;
      esac
    fi
  done
  if [ "$EIKONAL_DIRECTORY" != "$workspace_root" ]; then
    EIKONAL_PACKAGE_PATH=$EIKONAL_PACKAGE_PATH:$EIKONAL_DIRECTORY
  fi
fi
export EIKONAL_PACKAGE_PATH
cd "$EIKONAL_DIRECTORY"

# 私密设置放在 ~/.eikonal.d/config.lisp —— 它现在是**编辑器的 Lisp 初始化文件**（像
# .emacs），由 EIKONAL 启动时 LOAD-INIT-FILE 读进来。
# 这里不再 source 它：里面是 Lisp，shell 读不了；凭据在开窗时由 `(setf (uiop:getenv …))`
# 设进进程环境。

mkdir -p "$here/_eikonal-fasl"

default_core="$here/_eikonal-fasl/eikonal.core"

# 源码是真相，core 只是缓存。EIKONAL_RUN=0（只构建/子进程）默认 AUTO：core 存在且
# 预检通过就用它，否则回退源码；开窗（EIKONAL_RUN=1）走源码，显式 --core 会报错。
# `--core` 强制要求 core，`--source` 强制源码；`EIKONAL_CORE=0` 关 core，
# `EIKONAL_CORE=/path` 换路径。
core_mode=auto
# 自开发回路默认开：./run.sh 等价于
#   EIKONAL_CHAT_MODE=runtime-dev ./run.sh --dev
# 关掉用 --no-dev 或 EIKONAL_DEV=0（环境变量先读，命令行 --dev/--no-dev 再覆盖）。
case "${EIKONAL_DEV:-1}" in
  0|no|off|false) dev_mode=0 ;;
  *) dev_mode=1 ;;
esac
# 默认走完整 runtime-dev，并把委派管理工具与 workflow-plan 挂上；--lite 切回
# 常用工具的 lite 档。
full_mode=1
open_file=
while [ $# -gt 0 ]; do
  case "$1" in
    --core) core_mode=core; shift ;;
    --source) core_mode=source; shift ;;
    --dev) dev_mode=1; shift ;;
    --full) dev_mode=1; full_mode=1; shift ;;
    --lite) dev_mode=1; full_mode=0; shift ;;
    --no-dev) dev_mode=0; shift ;;
    --supervise) EIKONAL_SUPERVISE=1; shift ;;
    --no-supervise) EIKONAL_SUPERVISE=0; shift ;;
    --no-content) EIKONAL_CONTENT=0; shift ;;
    --content) EIKONAL_CONTENT=1; shift ;;
    --strict) EIKONAL_STRICT=1; shift ;;
    --) shift
        if [ $# -gt 0 ]; then open_file=$1; shift; fi
        break ;;
    -*) echo "eikonal: 未知选项：$1" >&2; exit 2 ;;
    *) open_file=$1; shift; break ;;
  esac
done
if [ $# -gt 0 ]; then
  echo "eikonal: 一次只打开一个文件（多余的参数：$*）" >&2
  exit 2
fi
# The effective dev choice must survive the supervisor re-exec: the worker
# re-sources this script and would otherwise fall back to the default (on).
export EIKONAL_DEV=$dev_mode
if [ -n "$open_file" ]; then
  case "$open_file" in
    /*) ;;
    *) open_file="$invocation_dir/$open_file" ;;
  esac
  EIKONAL_OPEN_FILE=$open_file
  export EIKONAL_OPEN_FILE
fi

# core 与 SDL/CLIM frame 不安全：core 里的 foreign 指针（SDL_atomic_t）不随
# dump 保留，恢复后开窗会在 SDL_AtomicAdd 上 MEMORY-FAULT。**core 只用于
# headless**（EIKONAL_RUN=0 的构建/子进程）：显式 --core 开窗直接报错退出，
# 不再静默回退让用户猜；auto/source 开窗仍走源码。
if [ "${EIKONAL_RUN}" = 1 ]; then
  if [ "$core_mode" = core ]; then
    echo "=== CORE-UNSAFE: core 与 SDL/CLIM frame 不兼容（SDL foreign 指针不随 dump 保留）；core 只给 headless。 ===" >&2
    echo "=== 开窗请用 --source（或默认 auto，会走源码）；headless 构建用 EIKONAL_RUN=0。 ===" >&2
    exit 2
  fi
  core_mode=source
fi

# 自开发回路默认开：`./run.sh` == `EIKONAL_CHAT_MODE=runtime-dev ./run.sh --dev`；
# `--no-dev` / `EIKONAL_DEV=0` 关掉。
# 开的时候同时开运行时写闸（EIKONAL_AGENT_RUNTIME_WRITE）：socket 的 :compile-file /
# :load-file / :eval-live 与镜像内 agent 工具因此走同一条闸门，不再是「门在内侧、
# socket 是后门」。显式设成 0 的变量保持 0（下面用 :=，不覆盖调用方）。
if [ "$dev_mode" = 1 ]; then
  : "${EIKONAL_REPL_SOCKET:=1}"
  : "${EIKONAL_REPL_LIVE:=1}"
  : "${EIKONAL_AGENT_RUNTIME_WRITE:=1}"
  if [ "$full_mode" = 1 ]; then
    : "${EIKONAL_CHAT_MODE:=runtime-dev}"
    : "${EIKONAL_CHAT_FULL:=1}"
  else
    : "${EIKONAL_CHAT_MODE:=runtime-dev-lite}"
    : "${EIKONAL_CHAT_FULL:=0}"
  fi
else
  # 关掉自开发回路时，动作空间回到产品默认档；显式给的值仍然照用。
  : "${EIKONAL_CHAT_MODE:=editor-act}"
  EIKONAL_CHAT_FULL=0
fi
export EIKONAL_REPL_SOCKET EIKONAL_REPL_LIVE EIKONAL_AGENT_RUNTIME_WRITE
export EIKONAL_CHAT_MODE EIKONAL_CHAT_FULL
export EIKONAL_STRICT

core_is_stale_reason=""
core=""
case "$core_mode" in
  source) ;;
  core)
    if [ "${EIKONAL_CORE:-}" = 0 ]; then
      core_is_stale_reason="EIKONAL_CORE=0"
    else
      core=${EIKONAL_CORE:-$default_core}
      if [ ! -f "$core" ]; then
        echo "没有 core：$core" >&2
        echo "先跑 sbcl --non-interactive --load dev/make-core.lisp，或加 --source" >&2
        exit 1
      fi
    fi
    ;;
  auto)
    if [ "${EIKONAL_CORE:-}" = 0 ]; then
      :
    elif [ -n "${EIKONAL_CORE:-}" ] && [ -f "${EIKONAL_CORE}" ]; then
      core=$EIKONAL_CORE
    elif [ -f "$default_core" ]; then
      core=$default_core
    fi
    ;;
esac

# 源码比 core 新的文件（返回 0 = 有）。core 含 eikonal 与 eikonal.clim 的编译产物，
# 两边都要看；image-status 的 source hash 只覆盖 eikonal，clim 靠 mtime 兜。
newer_than_core() {
  find "$1" \( -name '*.lisp' -o -name '*.asd' \) -newer "$2" -print -quit 2>/dev/null \
    | grep -q .
}

if [ -n "$core" ] && [ -z "$core_is_stale_reason" ]; then
  if [ "$core" = "$default_core" ]; then
    # 1) 默认 core：U7a 用 shell 侧内容哈希判 eikonal 是否变了（mtime 不算数）。
    #    有 meta.txt 时不恢复 core，headless 启动少付一次 core restore；
    #    旧 core（只有 .meta、没有 .meta.txt）回退到恢复一次再问 IMAGE-STATUS。
    if [ -f "${core}.meta.txt" ]; then
      core_status=$("$here/dev/core-status.sh" "$core" 2>&1) || \
        core_is_stale_reason=$(printf '%s\n' "${core_status:-core-status 预检退出}" | head -n 1)
    else
      core_status=$(sbcl --noinform --core "$core" --no-userinit --non-interactive \
        --eval '(let* ((p (find-package "EIKONAL.EDITOR.BASE"))
                       (s (and p (find-symbol "IMAGE-STATUS" p))))
                   (if (not (and s (fboundp s)))
                       (progn (format t "没有 IMAGE-STATUS（旧 core）~%")
                              (uiop:quit 2))
                       (let ((status (funcall s)))
                         (when (getf status :stale)
                           (format t "HEAD ~a -> ~a，source hash ~a~%"
                                   (getf status :core-head)
                                   (getf status :current-head)
                                   (if (equal (getf status :core-source-hash)
                                              (getf status :current-source-hash))
                                       "相同" "不同")))
                         (uiop:quit (if (getf status :stale) 1 0)))))' 2>/dev/null) || \
        core_is_stale_reason=$(printf '%s\n' "${core_status:-core 无法恢复（预检退出）}" | head -n 1)
    fi
  else
    # 自定义 core 没有配套 meta：先确认它能恢复，再退回 mtime。
    if ! sbcl --noinform --core "$core" --no-userinit --non-interactive \
         --eval '(uiop:quit 0)' >/dev/null 2>&1; then
      core_is_stale_reason="core 无法恢复"
    elif newer_than_core "$here/code" "$core"; then
      core_is_stale_reason="eikonal 源码比 core 新"
    fi
  fi
  # 2) core 里也有 eikonal.clim 的编译产物，而 IMAGE-STATUS 只覆盖 eikonal；
  #    clim 用 mtime 兜（改动少，误报方向是「回退源码」，安全）。
  if [ -z "$core_is_stale_reason" ] && [ -d "$here/../eikonal.clim" ] \
     && newer_than_core "$here/../eikonal.clim" "$core"; then
    core_is_stale_reason="eikonal.clim 源码比 core 新"
  fi
fi

if [ -n "$core" ] && [ -z "$core_is_stale_reason" ]; then
  # EIKONAL_CORE 不再导出：子进程自己用 image-status 判新鲜；只告诉 run.lisp
  # 本镜像来自 core，跳过全量 bootstrap。
  export EIKONAL_LAUNCH_CORE=1
  set -- --core "$core" "$@"
else
  # 明确告诉 run.lisp / bootstrap「这次不是 core」：用户可能仍带着
  # EIKONAL_CORE=<path>（给 child 用的），不能让它误以为 bootstrap 已跑过。
  export EIKONAL_LAUNCH_CORE=0
  # AUTO 下过期是常态（改源码后 core 没重建），静默回退；显式 --core 才报原因。
  if [ "$core_mode" = core ]; then
    if [ "$core_is_stale_reason" = "EIKONAL_CORE=0" ]; then
      echo "=== CORE-OFF: EIKONAL_CORE=0；改用源码 ===" >&2
    else
      echo "=== CORE-STALE: ${core_is_stale_reason:-core 不可用}；改用源码 ===" >&2
      echo "=== 重建：sbcl --non-interactive --load dev/make-core.lisp（1–2 分钟） ===" >&2
    fi
  fi
fi

# --no-userinit: bootstrap 自己加载 quicklisp（EIKONAL_QUICKLISP_HOME 可换 home）；
# 避免 .sbclrc + bootstrap 各加载一次 setup。老习惯放不下的设 EIKONAL_USERINIT=1。
userinit_flag=--no-userinit
if [ "${EIKONAL_USERINIT:-0}" = 1 ]; then userinit_flag=; fi

# 开窗默认套 restart supervisor：结构改动写 pending-restart 后，supervisor
# 等 agent 回合并落盘（restart-ready）再重启，新镜像还能续验。子进程/headless
# （EIKONAL_RUN=0）不套；supervisor 自己启动 worker 时导出 EIKONAL_SUPERVISED=1，
# 所以这里不会递归。--no-supervise / EIKONAL_SUPERVISE=0 退出这条路径。
if [ "${EIKONAL_RUN}" = 1 ] \
   && [ "${EIKONAL_SUPERVISED:-0}" != 1 ] \
   && [ "${EIKONAL_SUPERVISE:-1}" != 0 ]; then
  # The worker re-sources this script; carry the effective directory choice.
  export EIKONAL_DIRECTORY EIKONAL_SUPERVISE
  exec "$here/dev/self-supervisor.sh" -- "$here/run.sh"
fi

# 顺序：runtime 选项（--core / --dynamic-space-size）必须在 Lisp 选项之前。
# 源码模式给 8GB 堆（默认）；core 自带堆大小，传 --dynamic-space-size 可能不兼容，
# 所以 --core 模式不传。EIKONAL_DYNAMIC_SPACE_MB 可覆盖。
if [ "${1:-}" = "--core" ]; then
  exec sbcl "$@" $userinit_flag --non-interactive \
       --eval '(declaim (sb-ext:muffle-conditions sb-ext:compiler-note))' \
       --load "$here/run.lisp"
else
  exec sbcl --dynamic-space-size "${EIKONAL_DYNAMIC_SPACE_MB:-8192}" "$@" \
       $userinit_flag --non-interactive \
       --eval '(declaim (sb-ext:muffle-conditions sb-ext:compiler-note))' \
       --load "$here/run.lisp"
fi
