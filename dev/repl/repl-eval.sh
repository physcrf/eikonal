#!/bin/sh
# 把 .lisp 文件安全地送进常驻 REPL：先做括号配平检查，再发送，最后打印新增输出。
#
#   ./repl-eval.sh diag.lisp
#   ./repl-eval.sh diag.lisp _repl.fifo _repl.out
#
# 为什么要先检查：REPL 的 reader 在括号不配对时会一直等输入，同时把后续所有
# form 都吞进那个未完成的 form 里，表面上就像"REPL 卡死了"。这里提前拦住。
set -eu
file=$1
here=$(cd "$(dirname "$0")" && pwd)
fifo=${2:-$here/_eikonal-repl.fifo}
out=${3:-$here/_eikonal-repl.out}

python3 - "$file" <<'PY'
import sys

src = open(sys.argv[1], encoding='utf-8').read()
i, n, line = 0, len(src), 1
depth, stack = 0, []

while i < n:
    c = src[i]
    if c == '\n':
        line += 1; i += 1; continue
    if c == ';':                                   # 行注释
        while i < n and src[i] != '\n':
            i += 1
        continue
    if src.startswith('#|', i):                     # 块注释（可嵌套）
        d = 1; i += 2
        while i < n and d > 0:
            if src.startswith('#|', i):
                d += 1; i += 2
            elif src.startswith('|#', i):
                d -= 1; i += 2
            else:
                if src[i] == '\n':
                    line += 1
                i += 1
        continue
    if c == '"':                                    # 字符串
        i += 1
        while i < n:
            if src[i] == '\\':
                i += 2; continue
            if src[i] == '"':
                i += 1; break
            if src[i] == '\n':
                line += 1
            i += 1
        continue
    if c == '|':                                   # |A#| 多字母转义符号
        # 整段吞掉：|#| 里的 #| 长着块注释开头的脸 ✗，交给上面那条 #| 规则
        # 会一路吃到文件尾，把后面的 `)` 一起吞掉 → 假报「还缺 1 个 )」✗
        # （与 tools/check-style.py 的扫描同源 ✓）。
        i += 1
        while i < n:
            if src[i] == '\\':
                i += 2; continue
            if src[i] == '|':
                i += 1; break
            if src[i] == '\n':
                line += 1
            i += 1
        continue
    if src.startswith('#\\', i):                    # 字符字面量，如 #\a #\(
        i += 2
        j = i
        while j < n and (src[j].isalnum() or src[j] in '-+'):
            j += 1
        i = j if j > i else i + 1
        continue
    if c == '(':
        depth += 1; stack.append(line)
    elif c == ')':
        depth -= 1
        if depth < 0:
            sys.exit(f"括号检查失败：第 {line} 行出现多余的 `)`")
        stack.pop()
    i += 1

if depth:
    sys.exit(f"括号检查失败：还缺 {depth} 个 `)`，最后一个未闭合的 `(` 在第 {stack[-1]} 行")
print("括号配平 OK")
PY

before=$(wc -c < "$out")
cat "$file" >> "$fifo"
sleep 3
tail -c +"$((before + 1))" "$out"
