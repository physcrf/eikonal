#!/usr/bin/env bash
# F1 浸泡周检：一行一个事实，不替人判断。
set -uo pipefail
here=$(cd "$(dirname "$0")" && pwd)
root=$(cd "$here/../.." && pwd)
cd "$root" || exit 2

echo "== F1 foundation status =="
echo "HEAD: $(git log -1 --format='%h %ci %s')"

report=dev/gate-report.sexp
if [ -f "$report" ] && ! grep -q ':args "--full' "$report"; then
    latest=$(ls -t dev/reports/*.sexp 2>/dev/null | head -n 1 || true)
    if [ -n "$latest" ]; then
        report=$latest
    fi
fi
if [ -f "$report" ]; then
    args=$(grep -m1 '^ *:args' "$report" | sed 's/^ *:args //')
    exit_code=$(grep -m1 '^ *:exit' "$report" | sed 's/^ *:exit //')
    selected=$(grep -m1 '^ *:selected' "$report" | sed 's/^ *:selected //')
    total=$(grep -m1 '^ *:total' "$report" | sed 's/^ *:total //')
    retried=$(grep -o ':retried [0-9]*' "$report" | awk '{s+=$2} END {print s+0}')
    entries=$(grep -c '(:name "' "$report" || true)
    echo "gate: source=$report args=$args exit=$exit_code selected=$selected/$total entries=$entries retried=$retried"
else
    echo "gate: no full gate report"
fi

echo "nightly:"
python3 dev/tools/nightly-gate.py --status 2>&1 | sed 's/^/  /' || true

if [ -f dev/audits/mutation-report.md ]; then
    echo "mutation: $(grep -m1 '结果' dev/audits/mutation-report.md | sed 's/^ *- //')"
else
    echo "mutation: no report"
fi

echo "frozen churn since 2026-11-14:"
git log --since=2026-11-14 --oneline -- \
    code/document code/base/text-document.lisp code/base/tree-document.lisp \
    code/base/mode-document.lisp code/api/surface.lisp code/api/api-manifest.sexp \
    | sed 's/^/  /' || true
