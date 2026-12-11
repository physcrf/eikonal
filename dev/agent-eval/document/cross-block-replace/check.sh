#!/bin/sh
# Acceptance for the cross-block replacement: both paragraphs use "color" and
# no "colour" remains.
set -e
page=${1:-page.eikon}
if grep -q 'colour' "$page"; then
    echo "FAIL: page still contains colour" >&2
    exit 1
fi
count=$(grep -o 'color' "$page" | wc -l)
if [ "$count" -lt 2 ]; then
    echo "FAIL: expected color in both paragraphs, found $count" >&2
    exit 1
fi
echo "CROSS-BLOCK-REPLACE-OK: $page (color×$count)"
