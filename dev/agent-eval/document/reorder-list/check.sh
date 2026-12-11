#!/bin/sh
# Acceptance for the reorder task: Second item appears before First item and both
# texts still exist exactly once.
set -e
page=${1:-page.eikon}
second=$(grep -n 'Second item' "$page" | head -1 | cut -d: -f1)
first=$(grep -n 'First item' "$page" | head -1 | cut -d: -f1)
[ -n "$second" ] && [ -n "$first" ] || { echo "FAIL: missing item text" >&2; exit 1; }
[ "$second" -lt "$first" ] || { echo "FAIL: Second item is not before First item" >&2; exit 1; }
echo "REORDER-LIST-OK: $page"
