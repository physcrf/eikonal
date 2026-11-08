#!/usr/bin/env bash
# DS1（单一存储）P0 盘点：cluffer: / buf: / edit:point / move-cursor-to-line 的调用点。
#
#   dev/bench/ds1-inventory.sh            # 汇总表 + 每组的头几个文件
#   dev/bench/ds1-inventory.sh --full     # 再打印每一处 file:line（供复核，不进门禁）
#
# 口径：*.lisp / *.asd 里**出现该前缀的行数**（不是符号数）。cluffer/ 自身与
# dist/archive（旧发布归档）单独列出，前者 P4 删除，后者不动。
set -euo pipefail

here=$(cd "$(dirname "$0")" && pwd)
root=$(cd "$here/../.." && pwd)
cd "$root"

full=0
[ "${1:-}" = "--full" ] && full=1

count() {
    local pattern=$1
    shift
    local total=0
    for path in "$@"; do
        [ -e "$path" ] || continue
        total=$((total + $(grep -rn "$pattern" --include='*.lisp' --include='*.asd' "$path" 2>/dev/null | wc -l)))
    done
    echo "$total"
}

top() {
    local pattern=$1
    shift
    grep -rn "$pattern" --include='*.lisp' --include='*.asd' "$@" 2>/dev/null \
        | cut -d: -f1 | sort | uniq -c | sort -rn | head -8 \
        | awk '{printf "    %4d  %s\n", $1, $2}'
}

groups=(
    "P2 apps: code/gui|code/gui"
    "P2 apps: text-editing|text-editing"
    "P2 apps: code/rich-text|code/rich-text"
    "P2 apps: base completion|code/base/completion.lisp code/base/completion-sources.lisp"
    "P3 backend: code/base|code/base/document-adapter.lisp code/base/standard-buffer.lisp code/base/derived-buffer.lisp code/base/document-edits.lisp code/base/fragment-buffer.lisp code/base/file-io.lisp code/base/file-io-write.lisp"
    "audits: dev/audits|dev/audits"
    "archive: dist/archive|dist/archive"
)

printf '%-58s %8s %6s %11s %20s\n' area 'cluffer:' 'buf:' 'edit:point' 'move-cursor-to-line'
printf '%-58s %8s %6s %11s %20s\n' '---' '---' '---' '---' '---'
for group in "${groups[@]}"; do
    label=${group%%|*}
    read -r -a paths <<< "${group#*|}"
    printf '%-58s %8s %6s %11s %20s\n' \
        "$label" "$(count 'cluffer:' "${paths[@]}")" "$(count 'buf:' "${paths[@]}")" \
        "$(count 'edit:point' "${paths[@]}")" "$(count 'move-cursor-to-line' "${paths[@]}")"
done

printf '\ncluffer/ 行数：      %s\n' "$(find cluffer -name '*.lisp' | xargs wc -l | tail -1 | awk '{print $1}')"
printf 'stealth-mixin/ 行数： %s\n' "$(find stealth-mixin -name '*.lisp' | xargs wc -l | tail -1 | awk '{print $1}')"
printf 'text-editing/ 行数：  %s\n' "$(find text-editing -name '*.lisp' | xargs wc -l | tail -1 | awk '{print $1}')"
printf 'text-editing 的 c: 昵称引用： %s 处（上表只数 cluffer: 前缀；引擎，P4 随 cluffer 清）\n' \
    "$(grep -rho '\bc:[a-z][a-z0-9-]*' --include='*.lisp' text-editing | wc -l)"

echo
echo "== cluffer: 最多的文件（P2/P3 活代码，不含 cluffer/ 与 dist/）"
top 'cluffer:' code text-editing
echo
echo "== buf:（全部是文件元数据 filepath/file-saved-p/file-write-time）"
top 'buf:' code
echo
echo "== edit:point"
top 'edit:point' code text-editing
echo
echo "== move-cursor-to-line"
top 'move-cursor-to-line' code text-editing

if [ "$full" = 1 ]; then
    for pattern in 'cluffer:' 'buf:' 'edit:point' 'move-cursor-to-line'; do
        echo
        echo "===== $pattern ====="
        grep -rn "$pattern" --include='*.lisp' --include='*.asd' code text-editing dev/audits 2>/dev/null || true
    done
fi
