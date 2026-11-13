#!/bin/sh
# dev/startup-matrix.sh --- 交互启动的 warm / cold 耗时表（ST1-A）。
#
#   ./dev/startup-matrix.sh          # warm：源码 / core × 包 0/1 × chat 0/1
#   ./dev/startup-matrix.sh --cold   # 另测一次冷编译（独立 EIKONAL_FASL_DIR，跑完删）
#
# 计时用 EIKONAL_RUN=0（构建 + 加载 + 包 + chat，不开窗），所以数字里不含 frame
# 初始化；真实开窗会再多约 1 秒。core 档包含 run.sh 的 0.2s 预检，过期会回退
# 源码（脚本会把 CORE-STALE 标出来）。
set -eu
here=$(cd "$(dirname "$0")/.." && pwd)
cold=0
if [ "${1:-}" = "--cold" ]; then cold=1; fi

run_cell() {
    label=$1
    shift
    start=$(date +%s%N)
    if ! ( cd "$here" && "$@" ) >"$log" 2>&1; then
        printf '%-40s %s\n' "$label" "FAILED（见 $log）"
        return 1
    fi
    end=$(date +%s%N)
    ms=$(( (end - start) / 1000000 ))
    note=""
    if grep -q 'CORE-STALE' "$log"; then note="  [CORE-STALE → 源码]"; fi
    printf '%-40s %d.%03ds%s\n' "$label" $((ms / 1000)) $((ms % 1000)) "$note"
}

log="$here/_eikonal-fasl/startup-matrix.log"
printf '=== 启动矩阵（EIKONAL_RUN=0，warm）===\n'

run_cell "源码  包0 chat0" env EIKONAL_RUN=0 EIKONAL_PACKAGES=0 EIKONAL_CHAT=0 ./run.sh
run_cell "源码  包1 chat0" env EIKONAL_RUN=0 EIKONAL_PACKAGES=1 EIKONAL_CHAT=0 ./run.sh
run_cell "源码  包1 chat1（默认）" env EIKONAL_RUN=0 ./run.sh
run_cell "core  包0 chat0" env EIKONAL_RUN=0 EIKONAL_PACKAGES=0 EIKONAL_CHAT=0 ./run.sh --core
run_cell "core  包1 chat0" env EIKONAL_RUN=0 EIKONAL_PACKAGES=1 EIKONAL_CHAT=0 ./run.sh --core
run_cell "core  包1 chat1（默认）" env EIKONAL_RUN=0 ./run.sh --core

if [ "$cold" = 1 ]; then
    cold_dir="$here/_eikonal-fasl/cold-$$"
    rm -rf "$cold_dir"
    printf '=== 冷编译（独立 EIKONAL_FASL_DIR；首次源码启动）===\n'
    run_cell "冷     包1 chat1（默认）" \
        env EIKONAL_RUN=0 EIKONAL_FASL_DIR="$cold_dir" ./run.sh || true
    rm -rf "$cold_dir"
fi

printf '注：不含 frame 初始化；真开窗约 +1s。core 行含 run.sh 预检。\n'
