#!/usr/bin/env bash
# 把归档/可安装集合（pdf/ebib/latex/loom，见 dev/package-locations.tsv 的 archive 行）
# 的 make dist 汇总成一个目录归档；ebib 从 eikonal.knowledge 子目录取。
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
eikonal=$(cd "$here/.." && pwd)
workspace=$(cd "$eikonal/.." && pwd)
archive="$eikonal/dist/archive"
locations="$eikonal/dev/package-locations.tsv"

rm -rf "$archive"
mkdir -p "$archive"

entries=""
while IFS=$'\t' read -r name relative role; do
    case "$name" in
        ''|'#'*) continue ;;
    esac
    [ "$role" = "archive" ] || continue
    dir="$workspace/$relative"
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
    make -C "$dir" dist </dev/null
    if [ ! -d "$dir/dist/$name-$version" ]; then
        echo "缺少 $dir/dist/$name-$version" >&2
        exit 1
    fi
    cp -R "$dir/dist/$name-$version" "$archive/"
    entries="$entries
  (:name \"$name\" :version \"$version\" :directory \"$name-$version\")"
done < "$locations"

cat > "$archive/archive-contents.sexp" <<SEXP
(:format 1
 :packages ($entries))
SEXP

echo "archive: $archive"
EIKONAL_ARCHIVE="$archive" sbcl --non-interactive \
     --load "$here/probes/check-package-archive.lisp"
