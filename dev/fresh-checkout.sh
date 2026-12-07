#!/bin/sh
# fresh-checkout.sh --- 从零构建这个 checkout（F1）：没有 _eikonal-fasl、
# 没有 ~/.eikonal.d、没有本机的同级状态，只有声明的外部前提。
#
#   dev/fresh-checkout.sh              # 构建到临时目录，成功即清理
#   dev/fresh-checkout.sh --keep       # 保留临时目录（失败时总是保留）
#   dev/fresh-checkout.sh --dir DIR    # 用指定目录（必须不存在或为空）
#
# 前提（缺一个就失败并说清楚是哪个）：
#   * sbcl（SBCL 2.6；`sbcl --version` 可跑）
#   * Quicklisp：本机 ~/.quicklisp/setup.lisp，或 EIKONAL_QUICKLISP_HOME
#   * 与本 checkout 并列的 eikonal.clim（与可选的 eikonal.harness）；
#     脚本用符号链接放进去，不复制它们的内容
#   * 网络不要求：构建只用已安装的 Quicklisp 发行版
#
# 这不是门禁：它回答「换台机器按脚本能不能起、要多久」。
set -eu

here=$(cd "$(dirname "$0")/.." && pwd -P)
keep=no
dir=""
while [ $# -gt 0 ]; do
    case "$1" in
        --keep) keep=yes; shift ;;
        --dir) dir=$2; shift 2 ;;
        -h|--help) sed -n '2,22p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
        *) echo "unknown option: $1" >&2; exit 2 ;;
    esac
done

say() { printf '== %s\n' "$*"; }
fail() { printf '!! %s\n' "$*" >&2; exit 1; }

# --- 前提 ---------------------------------------------------------------
command -v sbcl >/dev/null 2>&1 || fail "缺 sbcl（SBCL 2.6+）"
sbcl_version=$(sbcl --version 2>/dev/null | head -n 1) || fail "sbcl --version 失败"
say "SBCL: $sbcl_version"

ql_home=${EIKONAL_QUICKLISP_HOME:-$HOME/.quicklisp}
[ -f "$ql_home/setup.lisp" ] || fail "缺 Quicklisp：$ql_home/setup.lisp（或设 EIKONAL_QUICKLISP_HOME）"
say "Quicklisp: $ql_home"

deps_pin() { python3 "$here/dev/tools/deps.py" commit "$1" 2>/dev/null || true; }

siblings=$(dirname "$here")
[ -d "$siblings/eikonal.clim" ] || fail "缺同级 eikonal.clim（在 $siblings）"
say "eikonal.clim: $siblings/eikonal.clim（pin $(deps_pin eikonal.clim)）"
eikonal_pin=$(deps_pin eikonal)
if [ -n "$eikonal_pin" ]; then
    source_head=$(git -C "$here" rev-parse HEAD 2>/dev/null || true)
    case "$eikonal_pin" in
        *[!0-9a-f]*) expected=$(git -C "$here" rev-parse "$eikonal_pin^{commit}" 2>/dev/null || echo "$eikonal_pin") ;;
        *) expected=$eikonal_pin ;;
    esac
    case "$source_head" in
        "$expected"*) say "eikonal: HEAD=$source_head（与 deps pin $eikonal_pin 一致）" ;;
        *) say "eikonal: HEAD=${source_head:-?} 与 deps pin=${eikonal_pin} 不一致（按工作树复制）" ;;
    esac
fi
if [ -d "$siblings/eikonal.harness" ]; then
    say "eikonal.harness: $siblings/eikonal.harness"
else
    say "eikonal.harness: 缺（EIKONAL_CHAT=0，不构建聊天后端）"
fi

# --- 临时工作区 ---------------------------------------------------------
if [ -n "$dir" ]; then
    root=$dir
    [ -e "$root" ] && fail "$root 已存在；fresh-checkout 要一个空目录"
else
    root=$(mktemp -d "${TMPDIR:-/tmp}/eikonal-fresh-XXXXXX")
fi
cleanup() {
    if [ "$keep" = no ] && [ "${failed:-no}" = no ]; then rm -rf "$root"; fi
}
trap cleanup EXIT INT TERM

mkdir -p "$root/home" "$root/local-projects"
say "临时工作区: $root"

# 复制 checkout，但**不要**任何构建产物/本机状态（_eikonal-fasl、_harness-fasl、
# dist、.git、临时日志）。.git 不参与构建，复制只会白花时间。
mkdir -p "$root/local-projects/eikonal"
( cd "$here" && tar -cf - \
      --exclude='./.git' \
      --exclude='./_eikonal-fasl' \
      --exclude='./_harness-fasl' \
      --exclude='./dist' \
      --exclude='./.tmp-*' \
      --exclude='./dev/.tmp-*' \
      --exclude='./dev/snapshots' \
      --exclude='./_agent-logs' \
      . ) | ( cd "$root/local-projects/eikonal" && tar -xf - )
say "已复制 checkout（无 _eikonal-fasl / .git）"

clone_pinned() {
    src=$1; dst=$2; pin=$3
    if [ -n "$pin" ] && git -C "$src" rev-parse --git-dir >/dev/null 2>&1; then
        git clone -q "$src" "$dst" || fail "clone $src 失败"
        if git -C "$dst" checkout -q "$pin" 2>/dev/null; then
            say "$(basename "$dst"): $pin（clone 自 $src）"
        else
            fail "$src 里没有 pin $pin"
        fi
    else
        ln -s "$src" "$dst"
        say "$(basename "$dst"): 符号链接 $src（无 pin）"
    fi
}

clone_pinned "$siblings/eikonal.clim" "$root/local-projects/eikonal.clim" \
    "$(deps_pin eikonal.clim)"
if [ -d "$siblings/eikonal.harness" ]; then
    clone_pinned "$siblings/eikonal.harness" "$root/local-projects/eikonal.harness" \
        "$(deps_pin eikonal.harness)"
fi

# --- 从零构建 -----------------------------------------------------------
log="$root/build.log"
say "开始构建（HOME=$root/home，EIKONAL_RUN=0，无包系统、无聊天后端）"
start=$(date +%s)
set +e
( cd "$root/local-projects/eikonal" && \
  env HOME="$root/home" \
      XDG_CACHE_HOME="$root/home/.cache" \
      EIKONAL_QUICKLISP_HOME="$ql_home" \
      EIKONAL_RUN=0 \
      EIKONAL_CHAT=0 \
      EIKONAL_PACKAGES=0 \
      ./run.sh ) >"$log" 2>&1
status=$?
set -e
elapsed=$(( $(date +%s) - start ))

if [ $status -ne 0 ]; then
    failed=yes
    say "构建失败（${elapsed}s）；日志 $log"
    tail -n 40 "$log" >&2 || true
    exit $status
fi

grep -q 'BUILD-OK' "$log" || fail "run.sh 退出 0 但日志没有 BUILD-OK（$log）"
say "BUILD-OK，从零构建 ${elapsed}s"
[ -d "$root/local-projects/eikonal/_eikonal-fasl" ] || fail "构建成功但没有 _eikonal-fasl"
say "fasl 目录: $root/local-projects/eikonal/_eikonal-fasl"
if [ "$keep" = yes ]; then say "--keep：保留 $root"; fi
