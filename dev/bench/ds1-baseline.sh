#!/usr/bin/env bash
# DS1（单一存储）P0 基线：1k / 10k / 100k 行，cluffer buffer + tree document。
#
#   dev/bench/ds1-baseline.sh                      # 默认 1000 10000 100000
#   dev/bench/ds1-baseline.sh "1000 10000"          # 只跑两档
#   dev/bench/ds1-baseline.sh "1000 10000 100000" buffer
#
# 每个 (尺寸, 后端) 起一个**新进程**：内存峰值 / 启动时间才干净。
# 动态空间给 4GB：100k 行的 cluffer isearch 在默认 1GB 里会堆耗尽（见脚本头），
# 这不是脚本的 bug，是 P0 记录到的事实。
#
# 只报告、不判定；结果追加到 dev/bench/ds1-baseline.sexp（每行一条 plist）。
set -euo pipefail

here=$(cd "$(dirname "$0")" && pwd)
checkout=$(cd "$here/../.." && pwd)
sizes=${1:-"1000 10000 100000"}
backends=${2:-"buffer document"}
out=${DS1_BENCH_OUT:-"$here/ds1-baseline.sexp"}
log="$here/.ds1-baseline.log"

export DS1_BENCH_OUT=$out
: > "$out"
: > "$log"

echo "DS1 baseline: sizes=[$sizes] backends=[$backends] out=$out"

for size in $sizes; do
    for backend in $backends; do
        echo "--- size=$size backend=$backend ---"
        if ! DS1_BENCH_SIZE=$size DS1_BENCH_BACKEND=$backend \
             sbcl --dynamic-space-size 4096 --non-interactive \
                  --load "$here/ds1-baseline.lisp" 2>&1 | tee -a "$log" \
                  | grep -E '@@@ DS1|^== DS1|Heap exhausted|fatal error'; then
            echo "!!! size=$size backend=$backend 失败；完整日志：$log"
            exit 1
        fi
    done
done

echo "=== DS1-BASELINE-OK ==="
echo "数据：$out"
