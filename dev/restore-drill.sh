#!/usr/bin/env bash
# 恢复演练（Q1-B3）：在一块干净目录 + 干净 HOME 里，把 documentation/restore-drill.md
# 那套步骤脚本化跑一遍，记下每步耗时与卡点。
#
#   dev/restore-drill.sh            # 跑；日志落 dev/.restore-drill.log
#   dev/restore-drill.sh --keep     # 跑完不删演练目录（进去看现场）
#   dev/restore-drill.sh --dry-run  # 只打印步骤，不动文件
#
# 和 dev/bootstrap-container.sh 的分工：
#   * bootstrap-container.sh 验「操作系统层」（apt 依赖、镜像、真·空机器）；
#   * 这个脚本验「Lisp 层」：干净 HOME（没有 ~/.quicklisp、没有 ~/.eikonal.d）、
#     复制出来的三个 checkout、从零下载 Quicklisp 依赖、从零编译、离屏冒烟。
#   两个都能过，才算「换机器能续上」。
#
# 判据（Q1-B3）：总卡点 ≤ 3，全部步骤 exit 0，总耗时有真实数字（≤ 60 分钟）。
set -uo pipefail

here=$(cd "$(dirname "$0")" && pwd)
eikonal=$(cd "$here/.." && pwd)
workspace=$(cd "$eikonal/.." && pwd)
scratch="$workspace/.restore-drill"
log="$eikonal/dev/.restore-drill.log"
keep=0
dry_run=0

while [ $# -gt 0 ]; do
    case "$1" in
        --keep) keep=1 ;;
        --dry-run) dry_run=1 ;;
        -h|--help) sed -n '2,18p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
        *) echo "未知参数：$1" >&2; exit 2 ;;
    esac
    shift
done

steps=(
    "0 依赖检查（sbcl/sdl2/字体/git/curl）"
    "1 复制三个 checkout 到干净目录"
    "2 干净 HOME 里装 Quicklisp"
    "3 EIKONAL_RUN=0 ./run.sh（从零编译）"
    "4 离屏冒烟（一条审计）"
)
if [ "$dry_run" = 1 ]; then
    printf '%s\n' "${steps[@]}"
    echo "演练目录：$scratch"
    exit 0
fi

say() { printf '%s %s\n' "$(date '+%H:%M:%S')" "$*"; }

# 卡点计数与记录：卡点 = 需要人介入才能继续的地方（缺依赖/要手工改文件）。
blockers=0
blocker_list=()
note_blocker() {
    blockers=$((blockers + 1))
    blocker_list+=("$1")
    say "  !! 卡点：$1"
}

rm -rf "$scratch"
mkdir -p "$scratch/home" "$scratch/ws"

run_steps() {
    local start step_start

    say "=== 0/4 依赖检查 ==="
    step_start=$(date +%s)
    local missing=0
    command -v sbcl >/dev/null 2>&1 || { note_blocker "没有 sbcl"; missing=1; }
    command -v git >/dev/null 2>&1 || { note_blocker "没有 git"; missing=1; }
    command -v curl >/dev/null 2>&1 || { note_blocker "没有 curl"; missing=1; }
    sdl2-config --version >/dev/null 2>&1 \
        || pkg-config --modversion sdl2 >/dev/null 2>&1 \
        || { note_blocker "没有 SDL2（sdl2-config/pkg-config 都问不到）"; missing=1; }
    fc-match "Noto Sans CJK SC" >/dev/null 2>&1 || note_blocker "fontconfig 找不到 Noto Sans CJK"
    say "  sbcl=$(sbcl --version 2>/dev/null | sed 's/^SBCL //')"
    say "  sdl2=$(sdl2-config --version 2>/dev/null || pkg-config --modversion sdl2 2>/dev/null)"
    [ "$missing" = 1 ] && { say "=== 依赖缺失，演练无法继续 ==="; return 1; }
    step_seconds[0]=$(( $(date +%s) - step_start ))

    say "=== 1/4 复制三个 checkout（不含 .git 与编译缓存）==="
    step_start=$(date +%s)
    # 九个运行时包也要复制：文档链接与 check-doc-facts 会去 ../eikonal.* 找清单，
    # 少一个就让「新机器」的文档门禁红掉（这不是真恢复问题，是我们自己的检查假设）。
    for repo in "$workspace"/eikonal*; do
        [ -d "$repo" ] || continue
        rsync -a --exclude '.git' --exclude '_eikonal-fasl' --exclude '_eikonal-fasl-cold' \
              --exclude '.dsh-scratch' --exclude 'dist' \
              "$repo" "$scratch/ws/" || return 1
    done
    step_seconds[1]=$(( $(date +%s) - step_start ))

    say "=== 2/4 干净 HOME 里装 Quicklisp ==="
    step_start=$(date +%s)
    curl -sSL https://beta.quicklisp.org/quicklisp.lisp -o "$scratch/quicklisp.lisp" || return 1
    # 注意：不要用 (ql:add-to-init-file)，它会问 "Press Enter to continue"，
    # 非交互 sbcl 直接 END-OF-FILE。这里自己写 ~/.sbclrc。
    HOME="$scratch/home" sbcl --non-interactive \
        --load "$scratch/quicklisp.lisp" \
        --eval "(quicklisp-quickstart:install :path \"$scratch/home/.quicklisp/\")" \
        >>"$log" 2>&1 \
        || { note_blocker "Quicklisp 安装失败（完整输出见 $log）"; return 1; }
    printf '%s\n' \
        ';;; The following lines added by dev/restore-drill.sh:' \
        '#-quicklisp' \
        '(let ((quicklisp-init (merge-pathnames ".quicklisp/setup.lisp"' \
        '                                       (user-homedir-pathname))))' \
        '  (when (probe-file quicklisp-init)' \
        '    (load quicklisp-init)))' \
        > "$scratch/home/.sbclrc"
    step_seconds[2]=$(( $(date +%s) - step_start ))

    say "=== 3/4 从零编译（EIKONAL_RUN=0 ./run.sh）==="
    step_start=$(date +%s)
    ( cd "$scratch/ws/eikonal" && HOME="$scratch/home" EIKONAL_RUN=0 ./run.sh ) \
        >>"$log" 2>&1 || { note_blocker "从零编译失败（完整输出见 $log）"; return 1; }
    step_seconds[3]=$(( $(date +%s) - step_start ))

    say "=== 4/4 离屏冒烟 ==="
    step_start=$(date +%s)
    # 直接跑一条审计，不走 check-all 的结构段：干净副本刻意不含 .git，
    # 而结构段里的 commit-trailers 需要 git 历史；离屏冒烟要验的是「能加载、能画」。
    ( cd "$scratch/ws/eikonal/dev/audits" && HOME="$scratch/home" \
        SDL_VIDEODRIVER=offscreen sbcl --non-interactive \
        --load check-caret-repaint.lisp ) >>"$log" 2>&1 \
        || { note_blocker "离屏冒烟失败（完整输出见 $log）"; return 1; }
    step_seconds[4]=$(( $(date +%s) - step_start ))
    return 0
}

declare -a step_seconds=(0 0 0 0 0)
start=$(date +%s)
{
    say "=== restore drill start $(date '+%Y-%m-%d %H:%M:%S') ==="
    if run_steps; then status=0; else status=1; fi
    total=$(( $(date +%s) - start ))
    say ""
    say "=== 恢复演练耗时 ==="
    printf '| 步骤 | 秒 |\n| --- | --- |\n'
    for index in "${!steps[@]}"; do
        printf '| %s | %s |\n' "${steps[$index]}" "${step_seconds[$index]}"
    done
    printf '| **合计** | **%s** |\n' "$total"
    say "卡点数：$blockers"
    for blocker in "${blocker_list[@]}"; do say "  - $blocker"; done
    if [ "$status" = 0 ] && [ "$blockers" -le 3 ]; then
        say "=== RESTORE-DRILL-OK（${total}s，卡点 $blockers ≤ 3）==="
    else
        say "=== RESTORE-DRILL-FAILED（${total}s，卡点 $blockers）==="
    fi
} 2>&1 | tee -a "$log"
status=${PIPESTATUS[0]}

if [ "$keep" = 1 ]; then
    say "演练目录保留：$scratch"
else
    rm -rf "$scratch"
fi
exit "$status"
