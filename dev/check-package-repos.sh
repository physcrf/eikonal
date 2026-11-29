#!/usr/bin/env bash
# 逐个跑同级包 checkout 的 make test；仓库缺席时明确 skip。
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
eikonal=$(cd "$here/.." && pwd)
workspace=$(cd "$eikonal/.." && pwd)

# 与 dev/check-all.sh 共用一把锁：audit/check 与 packages 不能同时跑。
if [ "${EIKONAL_GATE_LOCK_HELD:-0}" != 1 ] && command -v flock >/dev/null 2>&1; then
    exec 9>"$eikonal/.eikonal-gate.lock"
    if ! flock -n 9; then
        echo "=== 另一个门禁正在跑；等待锁 ===" >&2
        flock 9
    fi
    export EIKONAL_GATE_LOCK_HELD=1
fi
status=0

# EIKONAL_PACKAGES_FRESH=1：先清掉同级包的 fasl 再跑测试。过期 fasl 会把
# “class/slot 已经存在”之类的编译期状态伪装成回归（2026-11-29 eikon 的
# CROSS-REFERENCE-DISPLAY-TEXT 就是清除 _eikonal-fasl/eikonal.eikon 后恢复的）。
if [ "${EIKONAL_PACKAGES_FRESH:-0}" = 1 ]; then
    echo "=== packages-fresh：清掉同级包 fasl ==="
    for name in markdown math image smex eikon pdf ebib latex; do
        rm -rf "$eikonal/_eikonal-fasl/eikonal.$name"
        if [ -d "$eikonal/_eikonal-fasl/user-cache" ]; then
            find "$eikonal/_eikonal-fasl/user-cache" -type d \
                 -name "eikonal.$name" -exec rm -rf {} + 2>/dev/null || true
        fi
    done
fi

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
