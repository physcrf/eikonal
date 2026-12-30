#!/usr/bin/env bash
# 逐个跑六个运行时包的 make test（2026-12-01 起统一入口）：顶层 pdf/latex/loom
# 与 eikonal.knowledge 下的 ebib/wiki/rag；pdf/ebib/latex/loom 是归档/可安装集合，
# wiki/rag 暂不归档。包位置统一来自 dev/package-locations.tsv。
# 仓库缺席时明确 skip。包侧文档检查随 2026-12-07 的检查器清理一并删除。
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
eikonal=$(cd "$here/../.." && pwd)
workspace=$(cd "$eikonal/.." && pwd)
locations="$eikonal/dev/package-locations.tsv"

# GT1（2026-11-30）：门禁已拆，本脚本降级为手动探针；不再抢门禁锁。
status=0

while IFS=$'\t' read -r name relative role; do
    case "$name" in
        ''|'#'*) continue ;;
    esac
    dir="$workspace/$relative"
    if [ ! -d "$dir" ]; then
        echo "SKIP $name：$dir 不存在"
        continue
    fi
    if [ ! -f "$dir/Makefile" ]; then
        echo "SKIP $name：没有 Makefile"
        continue
    fi
    echo "=== package: $name ($relative) ==="
    if ! make -C "$dir" test </dev/null; then
        status=1
    fi
done < "$locations"

# 2026-12-01：同级包都有 Makefile，统一跑 `make test`；不再有逐脚本特例。
# 2026-12-07：包侧 `make docs` 目标已删除（不再依赖 ../eikonal/tools 的检查器）。
# ebib 的 page/ui 离屏检查需要同级 eikonal checkout，放在
# `make -C ../eikonal.knowledge/eikonal.ebib test-ui`，不进门禁。

exit "$status"
