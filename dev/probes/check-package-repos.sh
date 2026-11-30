#!/usr/bin/env bash
# 逐个跑同级包 checkout 的 make test；仓库缺席时明确 skip。
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
eikonal=$(cd "$here/.." && pwd)
workspace=$(cd "$eikonal/.." && pwd)

# GT1（2026-11-30）：门禁已拆，本脚本降级为手动探针；不再抢门禁锁。
status=0

for name in markdown math image smex eikon; do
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

# 没有 Makefile 的三个包（pdf/ebib/latex）：测试是独立 sbcl --load 脚本。
# 以前它们只在手工跑，make packages 看不见；这里补进门禁。
run_package_script() {
    local name=$1 dir=$2 script=$3
    shift 3
    if [ ! -d "$dir" ]; then
        echo "SKIP $name：$dir 不存在"
        return
    fi
    if [ ! -f "$dir/$script" ]; then
        echo "SKIP $name：没有 $script"
        return
    fi
    echo "=== package: $name ($script) ==="
    local out code
    out=$( cd "$dir" && "$@" sbcl --non-interactive --load "$script" 2>&1 ) \
        && code=0 || code=$?
    printf '%s\n' "$out" | tail -n 3 || true
    if [ "$code" -ne 0 ]; then
        status=1
        echo "--- $name/$script failed ---" >&2
        printf '%s\n' "$out" | tail -n 20 >&2
    fi
}

run_package_script pdf "$workspace/eikonal.pdf" tests/check-pdf-write.lisp
run_package_script pdf "$workspace/eikonal.pdf" tests/check-pdf.lisp
run_package_script ebib "$workspace/eikonal.ebib" tests/run-tests.lisp
run_package_script ebib "$workspace/eikonal.ebib" tests/check-ebib-ui.lisp \
    env SDL_VIDEODRIVER=offscreen EIKONAL_CHAT=0
run_package_script latex "$workspace/eikonal.latex" tests/check-latex.lisp

exit "$status"
