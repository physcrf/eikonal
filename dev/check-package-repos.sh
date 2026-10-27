#!/usr/bin/env bash
# 逐个跑同级包 checkout 的 make test；仓库缺席时明确 skip。
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
workspace=$(cd "$here/.." && pwd)
workspace=$(cd "$workspace/.." && pwd)
status=0
for name in markdown math image link smex eikon; do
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

if [ "$status" -eq 0 ]; then
    echo "=== package workspace audit: 六包发现/递归依赖/卸载保护 ==="
    ( cd "$workspace/eikonal/dev/audits" \
      && SDL_VIDEODRIVER=offscreen sbcl --non-interactive \
             --load check-package-workspace.lisp ) | grep -E '@@@' | tail -n 6
    status=${PIPESTATUS[0]}
fi

if [ "$status" -eq 0 ]; then
    echo "=== P6 cross-package audit: 六包 + latex/ebib/pdf 的 .eikon ==="
    ( cd "$workspace/eikonal/dev/audits" \
      && SDL_VIDEODRIVER=offscreen sbcl --non-interactive \
             --load check-eikon-cross.lisp ) | grep -E '@@@' | tail -n 6
    status=${PIPESTATUS[0]}
fi

if [ "$status" -eq 0 ]; then
    echo "=== auto-load audit: selected/all/禁用 ==="
    ( cd "$workspace/eikonal/dev/audits" \
      && SDL_VIDEODRIVER=offscreen sbcl --non-interactive \
             --load check-auto-load.lisp ) | grep -E '@@@' | tail -n 6
    status=${PIPESTATUS[0]}
fi
exit "$status"
