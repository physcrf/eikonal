#!/usr/bin/env bash
# core-status.sh --- U7a: decide core freshness without restoring the core.
#
#   dev/core-status.sh [CORE]
#
# Exit 0 when CORE exists and its recorded source hash matches the current
# tracked .lisp/.asd content; otherwise print one reason and exit 1.  This is
# the shell-side replacement for the old "restore the core, then ask
# IMAGE-STATUS" precheck: a headless start should not pay for a core restore
# just to decide whether to use the core.
#
# The hash is the same git content hash IMAGE-STATUS computes (paths from
# `git ls-files`, contents via `git hash-object`, then sha256 of the digest
# lines).  It is a superset of the core's inputs, so a false "stale" only falls
# back to source; it never accepts a stale core.
set -u

root=$(cd "$(dirname "$0")/.." && pwd)
core=${1:-"$root/_eikonal-fasl/eikonal.core"}
meta_text="${core}.meta.txt"

fail() { printf '%s\n' "$1"; exit 1; }

[ -f "$core" ] || fail "core 不存在：$core"
[ -f "$meta_text" ] || fail "core 缺 meta.txt：$meta_text"

recorded=$(sed -n 's/^source-hash //p' "$meta_text" | head -n 1)
[ -n "$recorded" ] || fail "meta.txt 没有 source-hash"

# Command substitution strips the trailing newline, matching %IMAGE-SOURCE-HASH
# (it trims the same string before hashing).
hash_lines=$(cd "$root" && git ls-files -- '*.lisp' '*.asd' | git hash-object --stdin-paths)
current=$(printf '%s' "$hash_lines" | sha256sum | awk '{print $1}')

[ "$recorded" = "$current" ] || fail "eikonal 源码内容哈希与 core 不同"

exit 0
