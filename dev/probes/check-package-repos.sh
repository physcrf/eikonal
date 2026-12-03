#!/usr/bin/env bash
# 逐个跑同级包 checkout 的 make test 与 make docs（六个包，2026-12-01 起统一入口；
# SM1 起 smex 已并入 core，MG1 起 image 并入 eikonal.eikon，都不再是同级包）；
# 仓库缺席时明确 skip。`make docs` 不存在时只跑 test。
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
eikonal=$(cd "$here/../.." && pwd)
workspace=$(cd "$eikonal/.." && pwd)

# GT1（2026-11-30）：门禁已拆，本脚本降级为手动探针；不再抢门禁锁。
status=0

for name in markdown math eikon pdf ebib latex; do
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
    if grep -q '^docs:' "$dir/Makefile" && ! make -C "$dir" docs; then
        status=1
    fi
done

# 2026-12-01：六个包都有 Makefile，统一跑 `make test`；不再有逐脚本特例。
# ebib 的 page/ui 离屏检查需要同级 eikonal checkout，放在 `make -C eikonal.ebib test-ui`，
# 不进门禁。

exit "$status"
