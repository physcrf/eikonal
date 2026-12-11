#!/bin/sh
# Acceptance for the formula-append task: a real math-formula node must exist in
# the saved page (not just a literal "$...$" text run).  The page writer uses
# the short form (math-formula (seq ... )) with a sup node.
set -e
page=${1:-page.eikon}
grep -q '(math-formula ' "$page"
grep -q 'sup' "$page"
echo "FORMULA-APPEND-OK: $page"
