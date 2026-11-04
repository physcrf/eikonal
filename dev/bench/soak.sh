#!/bin/sh
# 30 分钟编辑 soak（Q1-A6 的第四个场景，不进常规门禁）。
#
#   dev/bench/soak.sh            # 30 分钟
#   dev/bench/soak.sh 2          # 2 分钟（冒烟）
#
# 在离屏 surface 上持续灌随机编辑事件（插入/删除/换行/移动/撤销/重做），
# 每 1000 个事件打一行事件数/耗时/RSS。判据：
#   * 期间没有未处理条件、非法光标、坏结构；
#   * RSS 不超过 dev/bench/budgets.sexp 的 :soak 上限；
#   * 事件/秒不低于基线的 80%。
# 输出追加到 dev/.soak.log（gitignore）。
set -u

here=$(cd "$(dirname "$0")" && pwd)
eikonal=$(cd "$here/../.." && pwd)
minutes=${1:-30}
log="$eikonal/dev/.soak.log"

case "$minutes" in
    ''|*[!0-9]*) echo "用法: dev/bench/soak.sh [分钟]" >&2; exit 2 ;;
esac

echo "=== soak start $(date '+%Y-%m-%d %H:%M:%S') minutes=$minutes ===" | tee -a "$log"
cd "$eikonal/dev/audits" || exit 2
SDL_VIDEODRIVER=offscreen \
FUZZ_EVENTS=1000 \
FUZZ_SOAK_SECONDS=$((minutes * 60)) \
    sbcl --non-interactive --load check-edit-fuzz.lisp 2>&1 | tee -a "$log" \
    | grep -E "@@@ (SOAK|通过|失败|EDIT-FUZZ)"
status=$?
echo "=== soak end status=$status $(date '+%H:%M:%S') ===" | tee -a "$log"
exit "$status"
