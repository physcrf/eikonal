#!/bin/sh
# dev/tools/repro-flaky.sh --- 反复跑指定的承重审计，记录失败率（Q2-B3）。
#
# 背景：2026-11-10 的 chat-document / document-unification 出现过「首次跑失败、
# 重跑即绿」。重跑通过不能算通过，所以先要能量出失败率；拿不到失败率就不改代码。
#
# 用法：
#   dev/tools/repro-flaky.sh                    # 默认两个审计各跑 10 次
#   dev/tools/repro-flaky.sh -n 20 -j 4         # 次数 / 并行度
#   dev/tools/repro-flaky.sh -a 'chat-*'        # 换成 --only 的通配
#   dev/tools/repro-flaky.sh -a chat-document -a document-unification
#
# 判读：
#   * 每次都是独立进程（check-all 的 --only + --jobs 4），失败日志落在
#     dev/.gate.log 与 dev/audits/_failure-<name>.log；
#   * 任何一次失败，本脚本把它复制到 dev/audits/_flaky/<run>-<name>.log 并
#     在最后以非零退出——失败不是「再跑一遍看看」能抹掉的；
#   * 全绿时打印一行 `@@@ REPRO-OK <n> 次`，可以直接抄进判据。
#
# 不进 make check（会跑十分钟以上）；B3 的判据是「本脚本 10 次零重跑」。
set -eu

here=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
root=$(CDPATH= cd -- "$here/../.." && pwd)
runs=10
jobs=4
only=""

usage() {
    sed -n '2,20p' "$0" | sed 's/^# \{0,1\}//'
    exit "${1:-0}"
}

while [ $# -gt 0 ]; do
    case "$1" in
        -n) runs=${2:?}; shift 2 ;;
        -j) jobs=${2:?}; shift 2 ;;
        -a|--only) only="${only:+$only,}${2:?}"; shift 2 ;;
        -h|--help) usage 0 ;;
        *) echo "repro-flaky: 不认识的参数 $1" >&2; usage 2 ;;
    esac
done

if [ -z "$only" ]; then
    only="chat-document,document-unification"
fi

log_dir="$root/dev/audits/_flaky"
mkdir -p "$log_dir"
: >"$log_dir/last-run.txt"

failures=0
run=0
while [ "$run" -lt "$runs" ]; do
    run=$((run + 1))
    echo "=== repro $run/$runs：--only '$only' --jobs $jobs ==="
    if "$root/dev/check-all.sh" --full --jobs "$jobs" --only "$only" \
            >"$log_dir/run-$run.out" 2>&1; then
        # 「绿」不够：重跑通过（:retried > 0）也算失败，否则等于替 B3 掩盖问题。
        if grep -qE ':retried [1-9]' "$root/dev/gate-report.sexp"; then
            echo "=== repro $run/$runs：有审计重跑通过（:retried > 0） ==="
            grep -E ':retried [1-9]' "$root/dev/gate-report.sexp" \
                | sed 's/^/    /'
            failures=$((failures + 1))
            continue
        fi
        tail -1 "$log_dir/run-$run.out"
        rm -f "$log_dir/run-$run.out"
        continue
    fi
    failures=$((failures + 1))
    echo "=== repro $run/$runs：失败（输出在 $log_dir/run-$run.out）==="
    # 把这次涉及的失败审计日志单独留档：名字来自 check-all 的失败列表。
    for name in $(sed -n 's/^=== AUDIT-FAILURES: //p' "$log_dir/run-$run.out" |
                      tr -d '= ' | tr ',' ' '); do
        src="$root/dev/audits/_failure-$name.log"
        [ -f "$src" ] && cp "$src" "$log_dir/$run-$name.log"
    done
    printf '%s\n' "$run" >>"$log_dir/last-run.txt"
done

if [ "$failures" -eq 0 ]; then
    printf '@@@ REPRO-OK %d 次（--only %s，--jobs %s）\n' "$runs" "$only" "$jobs"
    exit 0
fi

printf '@@@ REPRO-FAILED %d/%d 次（--only %s）；留档在 %s\n' \
       "$failures" "$runs" "$only" "$log_dir"
exit 1
