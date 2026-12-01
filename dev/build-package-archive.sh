#!/usr/bin/env bash
# 把同级包 checkout 的 make dist 汇总成一个目录归档。
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
eikonal=$(cd "$here/.." && pwd)
workspace=$(cd "$eikonal/.." && pwd)
archive="$eikonal/dist/archive"
names="markdown math image eikon latex ebib pdf"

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
    make -C "$dir" dist
    if [ ! -d "$dir/dist/$name-0.1.0" ]; then
        echo "缺少 $dir/dist/$name-0.1.0" >&2
        exit 1
    fi
    cp -R "$dir/dist/$name-0.1.0" "$archive/"
    entries="$entries
  (:name \"$name\" :version \"0.1.0\" :directory \"$name-0.1.0\")"
done

cat > "$archive/archive-contents.sexp" <<SEXP
(:format 1
 :packages ($entries))
SEXP

echo "archive: $archive"
EIKONAL_ARCHIVE="$archive" sbcl --non-interactive \
     --load "$here/check-package-archive.lisp"
