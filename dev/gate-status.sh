#!/usr/bin/env bash
# 门禁状态速查：一把命令回答「门禁在跑吗？跑到哪了？还是卡住了？」。
#
#   ./dev/gate-status.sh
#
# 只看三件事：flock 有没有人持有、dev/.gate.log 的最后几步、_eikonal-fasl 最近
# 有没有新 fasl。三者合起来能区分三种情况：
#   * 锁被占 + 日志在长 + fasl 在写  -> 正常，只是慢，等就行；
#   * 锁被占 + 日志/fasl 都不动      -> 真卡住了，看日志尾巴定位在哪一步；
#   * 锁空闲                        -> 没有门禁在跑（或刚跑完，看日志尾巴的结果）。
set -uo pipefail

here=$(cd "$(dirname "$0")" && pwd)
eikonal=$(cd "$here/.." && pwd)
lock="$eikonal/.eikonal-gate.lock"
log="${EIKONAL_GATE_LOG:-$eikonal/dev/.gate.log}"

echo "== 门禁锁 =="
if flock -n "$lock" true 2>/dev/null; then
    echo "空闲：现在没有门禁在跑"
else
    echo "占用：有门禁在跑"
    # pgrep 在宿主上能看到门禁进程；在某些隔离环境里看不到，忽略失败。
    holders=$(pgrep -af 'check-all\.sh' 2>/dev/null | grep -v gate-status || true)
    if [ -n "$holders" ]; then
        printf '  进程：%s\n' "$holders"
    fi
fi

echo
echo "== 门禁日志 =="
if [ -s "$log" ]; then
    echo "文件：$log"
    echo "大小：$(wc -c <"$log") 字节，最后写入 $(date -r "$log" '+%Y-%m-%d %H:%M:%S')"

    # 进度：取最后一条 audit 行里的 (i/N)。
    progress=$(grep -E '=== audit: .*\([0-9]+/[0-9]+\)' "$log" 2>/dev/null | tail -n 1 || true)
    if [ -n "$progress" ]; then
        echo "进度：$progress"
    fi

    echo "--- 最后 15 行 ---"
    tail -n 15 "$log"
else
    echo "还没有日志（$log）。门禁从 2026-11-03 起会把整条输出写进这里。"
fi

echo
echo "== 编译活跃度 =="
recent=$(find "$eikonal/_eikonal-fasl" -name '*.fasl' -newermt '-120 seconds' 2>/dev/null | wc -l)
if [ "$recent" -gt 0 ]; then
    echo "最近 120 秒写入 $recent 个 .fasl：正在编译（审计阶段的图像加载也会写 fasl）"
else
    echo "最近 120 秒没有新 .fasl：不在编译；若锁被占且日志也不动，就是卡住了"
fi
