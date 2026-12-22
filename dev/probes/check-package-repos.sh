#!/usr/bin/env bash
# 逐个跑同级包 checkout 的 make test（四个包，2026-12-01 起统一入口；
# UD3 起 eikonal.eikon / eikonal.math / image / sketch 已并入 core，都不是同级包；
# eikonal.markdown 也已并入 core 的 code/markdown/）；
# 仓库缺席时明确 skip。包侧文档检查随 2026-12-07 的检查器清理一并删除。
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
eikonal=$(cd "$here/../.." && pwd)
workspace=$(cd "$eikonal/.." && pwd)

# GT1（2026-11-30）：门禁已拆，本脚本降级为手动探针；不再抢门禁锁。
status=0

for name in pdf ebib latex loom; do
    dir="$workspace/eikonal.$name"
    if [ ! -d "$dir" ]; then
        echo "SKIP $name：$dir 不存在"
        continue
    fi
    if [ ! -f "$dir/Makefile" ]; then
        echo "SKIP $name：没有 Makefile"
        continue
    fi
    echo "=== package: $name ==="
    if ! make -C "$dir" test; then
        status=1
    fi
done

# 2026-12-01：同级包都有 Makefile，统一跑 `make test`；不再有逐脚本特例。
# 2026-12-07：包侧 `make docs` 目标已删除（不再依赖 ../eikonal/tools 的检查器）。
# ebib 的 page/ui 离屏检查需要同级 eikonal checkout，放在 `make -C eikonal.ebib test-ui`，
# 不进门禁。

exit "$status"
