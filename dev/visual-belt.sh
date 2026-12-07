#!/usr/bin/env bash
# visual-belt.sh --- T5: a 60-90 second visual safety belt (not a gate).
#
#   ./dev/visual-belt.sh
#
# Build -> smoke -> docs -> render the fixed scenes -> pixel-diff against
# dev/snapshots/baseline/.  Diffs are reported per image and make the script
# exit non-zero (a manual probe, still not a gate); a missing baseline or font
# is printed, not silently green.  Update the baseline explicitly with
# `make visuals-baseline` after looking at the images.
set -u

root=$(cd "$(dirname "$0")/.." && pwd)
cd "$root" || exit 2
start=$(date +%s%N)
status=0

step() {
    local name=$1; shift
    printf '\n=== visual-belt: %s ===\n' "$name"
    if ! "$@"; then
        printf '=== visual-belt: %s FAILED（继续下一步，最后统一报告）===\n' "$name" >&2
        status=1
    fi
}

step "build (EIKONAL_RUN=0 ./run.sh --no-dev)" \
    env EIKONAL_RUN=0 ./run.sh --no-dev
step "smoke (make smoke)" make smoke
step "docs (make docs)" make docs
step "visuals (make visuals)" make visuals

if command -v fc-match >/dev/null 2>&1; then
    family=$(fc-match "Noto Sans Mono CJK SC" -f '%{family}' 2>/dev/null || true)
    printf '\n=== visual-belt: font fc-match Noto Sans Mono CJK SC -> %s ===\n' "${family:-（无）}"
    if [ -z "$family" ]; then
        printf '=== visual-belt: 缺字体，截图可能落回别的族（显式记录，不静默）===\n'
    fi
else
    printf '\n=== visual-belt: 没有 fc-match，跳过字体检查 ===\n'
fi

if [ -d dev/snapshots/baseline ] && [ -n "$(find dev/snapshots/baseline -name '*.png' -print -quit)" ]; then
    printf '\n=== visual-belt: 基线 diff（只报告）===\n'
    changed=0
    total=0
    for before in dev/snapshots/baseline/*.png; do
        name=$(basename "$before")
        after="dev/snapshots/current/$name"
        total=$((total + 1))
        if [ ! -f "$after" ]; then
            printf 'missing current: %s\n' "$name"
            changed=$((changed + 1))
            continue
        fi
        if ! python3 dev/metrics/snap-diff.py "$before" "$after" --tolerance 2 --max-ratio 0.001; then
            changed=$((changed + 1))
        fi
    done
    printf '=== visual-belt: %d/%d 张有差异（基线需人工复核）===\n' "$changed" "$total"
    if [ "$changed" -gt 0 ]; then
        printf '=== visual-belt: 有差异，脚本按非零退出（手动探针，不是门禁）===\n' >&2
        status=1
    fi
else
    printf '\n=== visual-belt: 没有基线（先 make visuals-baseline 并人工看图）===\n'
fi

end=$(date +%s%N)
elapsed=$(( (end - start) / 1000000 ))
printf '\n=== visual-belt: %d ms（目标 <90000ms）===\n' "$elapsed"
if [ "$elapsed" -gt 90000 ]; then
    printf '=== visual-belt: 超过 90s，不是门禁，只说明这条安全带变慢 ===\n' >&2
fi
exit "$status"
