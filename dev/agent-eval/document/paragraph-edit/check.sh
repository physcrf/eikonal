#!/bin/sh
# Acceptance for the paragraph-edit document task: the page must say "sleepy"
# and no longer say "lazy". Run it with the page path as $1 or from the page dir.
set -e
page=${1:-page.eikon}
grep -q 'sleepy' "$page"
if grep -q 'lazy' "$page"; then
    echo "FAIL: page still contains lazy" >&2
    exit 1
fi
echo "PARAGRAPH-EDIT-OK: $page"
