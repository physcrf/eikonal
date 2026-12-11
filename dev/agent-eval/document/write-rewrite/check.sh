#!/bin/sh
# Acceptance for the writing task: the direct wording is in the saved page and
# the wordy forms are gone; the rest of the sentence is unchanged.
set -e
page=${1:-page.eikon}
grep -q 'use a variety of methods to analyze the data' "$page"
if grep -q 'utilize' "$page"; then
    echo "FAIL: page still contains utilize" >&2
    exit 1
fi
if grep -q 'in order to' "$page"; then
    echo "FAIL: page still contains in order to" >&2
    exit 1
fi
echo "WRITE-REWRITE-OK: $page"
