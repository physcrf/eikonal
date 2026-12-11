#!/bin/sh
# move-system.sh --- move a system between the eikonal checkouts in the one order
# that keeps dependencies continuous (DR1 S3).
#
#   dev/move-system.sh --plan  <system> <source> <target> <relative-file>...
#   dev/move-system.sh --apply <system> <source> <target> <relative-file>...
#
# Why the order is fixed: 80093352 (2026-12-11) deleted 13 code/sketch files from
# `eikonal` under a chat-rack title; 827b425 added them to `eikonal.eikon` 59 s
# later, so in between the dependency was broken.  A move must always be
#
#   target: add the files and commit first
#   source: delete the files and commit second
#   pin:    make pin in eikonal so the two new HEADs are recorded together
#
# SOURCE / TARGET are git checkout directories; the files are relative to SOURCE
# and land at the same relative path under TARGET.  --apply refuses to run on a
# dirty checkout so a failed half-move is not hidden in unrelated edits.
#
# The commit subjects use the fixed template
#   move: <system> → <repo> (adds N, deletes N)
# so `git log --grep` can find both halves.
set -eu

usage() {
    sed -n '2,24p' "$0" | sed 's/^# \{0,1\}//'
    exit 2
}

mode=""
case "${1:-}" in
    --plan|--apply) mode=$1; shift ;;
    *) usage ;;
esac
[ $# -ge 3 ] || usage
system=$1; source=$2; target=$3; shift 3
files="$*"
[ -n "$files" ] || { echo "move-system.sh: need at least one relative file" >&2; exit 2; }

git_ok() { git -C "$1" rev-parse --git-dir >/dev/null 2>&1; }
git_ok "$source" || { echo "not a git checkout: $source" >&2; exit 2; }
git_ok "$target" || { echo "not a git checkout: $target" >&2; exit 2; }

repo_name=$(basename "$(cd "$target" && pwd)")
count=$(printf '%s\n' $files | wc -l | tr -d ' ')
target_subject="move: $system → $repo_name (adds $count, deletes 0)"
source_subject="move: $system → $repo_name (adds 0, deletes $count)"

plan() {
    echo "== move $system: $source -> $target"
    echo "target: $target"
    echo "  git add $(printf '%s ' $files)"
    echo "  git commit -m \"$target_subject\""
    echo "source: $source"
    echo "  git rm -r $(printf '%s ' $files)"
    echo "  git commit -m \"$source_subject\""
    echo "pin:    (cd eikonal && make pin)  # target and source HEADs in dev/deps.sexp"
}

if [ "$mode" = "--plan" ]; then
    plan
    echo "== target status"
    git -C "$target" status --porcelain
    echo "== source status"
    git -C "$source" status --porcelain
    echo "== files"
    for file in $files; do
        if [ -e "$source/$file" ]; then
            echo "  $file  $(wc -c < "$source/$file") bytes"
        else
            echo "  $file  MISSING in source" >&2
            exit 1
        fi
    done
    exit 0
fi

if [ -n "$(git -C "$target" status --porcelain)" ] || [ -n "$(git -C "$source" status --porcelain)" ]; then
    echo "move-system.sh: both checkouts must be clean before --apply" >&2
    exit 1
fi

plan
# 1. target first: add + commit, so the new dependency exists before the old one
# disappears.
for file in $files; do
    dest="$target/$file"
    mkdir -p "$(dirname "$dest")"
    cp -a "$source/$file" "$dest"
done
git -C "$target" add -- $files
git -C "$target" commit -q -m "$target_subject"
echo "== target committed $(git -C "$target" rev-parse --short HEAD)"

# 2. source second: delete + commit.
for file in $files; do
    git -C "$source" rm -r -q -- "$file"
done
git -C "$source" commit -q -m "$source_subject"
echo "== source committed $(git -C "$source" rev-parse --short HEAD)"

# 3. pin the two HEADs in the same close-out (only when this script lives in an
# eikonal checkout that has `make pin`).
here=$(cd "$(dirname "$0")/.." && pwd)
if [ -f "$here/Makefile" ] && grep -q '^pin:' "$here/Makefile"; then
    ( cd "$here" && make pin )
    echo "== pin updated in $here/dev/deps.sexp (review and commit it)"
fi
