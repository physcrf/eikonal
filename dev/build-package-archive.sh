#!/usr/bin/env bash
# 把同级包 checkout 的 make dist 汇总成一个目录归档。
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
eikonal=$(cd "$here/.." && pwd)
workspace=$(cd "$eikonal/.." && pwd)
archive="$eikonal/dist/archive"
names="markdown math eikon latex ebib pdf"

rm -rf "$archive"
mkdir -p "$archive"

entries=""
for name in $names; do
    dir="$workspace/eikonal.$name"
    if [ ! -d "$dir" ]; then
        echo "SKIP $name：$dir 不存在"
        continue
    fi
    echo "=== dist: $name ==="
    version=$(sed -n 's/^VERSION[[:space:]]*:=[[:space:]]*//p' "$dir/Makefile" | head -1)
    if [ -z "$version" ]; then
        echo "读不到 $dir/Makefile 的 VERSION" >&2
        exit 1
    fi
    make -C "$dir" dist
    if [ ! -d "$dir/dist/$name-$version" ]; then
        echo "缺少 $dir/dist/$name-$version" >&2
        exit 1
    fi
    cp -R "$dir/dist/$name-$version" "$archive/"
    entries="$entries
  (:name \"$name\" :version \"$version\" :directory \"$name-$version\")"
done

cat > "$archive/archive-contents.sexp" <<SEXP
(:format 1
 :packages ($entries))
SEXP

echo "archive: $archive"
EIKONAL_ARCHIVE="$archive" sbcl --non-interactive \
     --load "$here/probes/check-package-archive.lisp"
