#!/usr/bin/env bash
# check-core-precheck.sh --- U7a manual probe (not part of make test).
#
#   dev/probes/check-core-precheck.sh
#
# Verifies DEV/CORE-STATUS.SH: a fresh core exits 0 without restoring the core;
# a changed recorded hash, a missing meta.txt and a missing core each exit 1 with
# a reason.  It temporarily edits the sidecar and restores it on exit.
set -u

root=$(cd "$(dirname "$0")/../.." && pwd)
core="$root/_eikonal-fasl/eikonal.core"
meta="${core}.meta.txt"
status="$root/dev/core-status.sh"
checks=0
failures=0

check() {
  checks=$((checks + 1))
  if [ "$2" = 1 ]; then
    printf '@@@ 通过 %s\n' "$1"
  else
    failures=$((failures + 1))
    printf '@@@ 失败 %s  %s\n' "$1" "${3:-}"
  fi
}

[ -f "$core" ] || { echo "没有 core：先 make core"; exit 1; }
[ -f "$meta" ] || { echo "没有 $meta：先 make core"; exit 1; }

backup=$(mktemp "${meta}.bak.XXXXXX") || exit 1
cp "$meta" "$backup"
restore() { [ -f "$backup" ] || return 0; cp "$backup" "$meta"; rm -f "$backup"; }
trap restore EXIT

# 1. Fresh core: exit 0 and no output.
out=$("$status" "$core" 2>&1); code=$?
check "fresh core exits 0" "$([ "$code" = 0 ] && echo 1 || echo 0)" "exit=$code out=$out"
check "fresh core prints no reason" "$([ -z "$out" ] && echo 1 || echo 0)" "out=$out"

# 2. Changed recorded hash: exit 1, reason mentions a hash difference.
sed -i 's/^source-hash .*/source-hash 0000000000000000000000000000000000000000000000000000000000000000/' "$meta"
out=$("$status" "$core" 2>&1); code=$?
check "changed hash exits 1" "$([ "$code" = 1 ] && echo 1 || echo 0)" "exit=$code"
check "changed hash reason" "$(printf '%s' "$out" | grep -q '哈希' && echo 1 || echo 0)" "$out"
restore

# 3. Missing meta.txt: exit 1 and says so.
mv "$meta" "${meta}.probe-away"
out=$("$status" "$core" 2>&1); code=$?
mv "${meta}.probe-away" "$meta"
check "missing meta exits 1" "$([ "$code" = 1 ] && echo 1 || echo 0)" "exit=$code"
check "missing meta reason" "$(printf '%s' "$out" | grep -q 'meta.txt' && echo 1 || echo 0)" "$out"

# 4. Missing core: exit 1 and says so.
out=$("$status" "$root/_eikonal-fasl/no-such.core" 2>&1); code=$?
check "missing core exits 1" "$([ "$code" = 1 ] && echo 1 || echo 0)" "exit=$code"
check "missing core reason" "$(printf '%s' "$out" | grep -q 'core 不存在' && echo 1 || echo 0)" "$out"

printf '@@@ CORE-PRECHECK checks=%d failures=%d\n' "$checks" "$failures"
[ "$failures" = 0 ] && exit 0 || exit 1
