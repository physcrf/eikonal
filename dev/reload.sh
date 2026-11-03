#!/usr/bin/env bash
# 热加载：把改过的 .lisp 直接 load 进正在运行的 eikonal 实例，不用重启应用。
#
#   ./dev/reload.sh up                    后台起镜像 + 开一个 eikonal 窗口
#   ./dev/reload.sh up --no-window        只起镜像，不开窗（跑检查/审计用）
#   ./dev/reload.sh code/gui/clim-esa/x.lisp    load 指定文件（可给多个）
#   ./dev/reload.sh --changed             按 git status 把改过的 .lisp 都 load 一遍
#   ./dev/reload.sh eval '(foo)'          直接送一个 form
#   ./dev/reload.sh status                在不在跑
#   ./dev/reload.sh down                  退出镜像
#
# 为什么要它：eikonal 是 Lisp 镜像，改完只有重启进程才生效；「改一行、看一眼」的
# 循环里重启最贵。这里用一个常驻 SBCL（窗口在自己的进程里跑，命令循环不吃 REPL
# 线程），把文件 load 进去就生效。
#
# 括号配平会先检查：REPL 的 reader 在括号不配对时会一直等输入，把后续 form 全吞进
# 那个未完成的 form 里，看上去就是「REPL 卡死」。
set -euo pipefail

here=$(cd "$(dirname "$0")" && pwd)
eikonal=$(cd "$here/.." && pwd)
state="$here/.reload"
fifo="$state/in.fifo"
out="$state/out.log"
pidfile="$state/pid"

usage() { awk 'NR>1 && /^#/ {sub(/^# ?/,""); print; next} NR>1 {exit}' "$0"; }

running() { [ -p "$fifo" ] && [ -s "$pidfile" ] && kill -0 "$(cat "$pidfile")" 2>/dev/null; }

wait_ready() {
    local i=0
    while [ "$i" -lt 600 ]; do
        if grep -q ';;; reload: ready' "$out" 2>/dev/null; then return 0; fi
        i=$((i + 1))
        sleep 0.5
    done
    echo "镜像 5 分钟没就绪，看 $out" >&2
    return 1
}

send() {
    # SEND 'FORM'：送一个 form，等一会儿把新增输出打出来。
    local form=$1 before
    before=$(wc -c < "$out")
    printf '%s\n' "$form" >> "$fifo"
    sleep 1.2
    tail -c +"$((before + 1))" "$out"
}

check_parens() {
    # 括号配平（含字符串 / 行注释 / 嵌套块注释 / |符号| / #\字符 的扫描）。
    python3 - "$1" <<'PY'
import sys
src = open(sys.argv[1], encoding='utf-8').read()
i, n, line = 0, len(src), 1
depth, stack = 0, []
while i < n:
    c = src[i]
    if c == '\n':
        line += 1; i += 1; continue
    if c == ';':
        while i < n and src[i] != '\n':
            i += 1
        continue
    if src.startswith('#|', i):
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
    if c == '"':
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
    if c == '|':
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
    if src.startswith('#\\', i):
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
PY
}

load_file() {
    local file=$1
    [ -f "$file" ] || { echo "没有这个文件：$file" >&2; return 2; }
    case "$file" in
        *.lisp) check_parens "$file" ;;
        *) echo "跳过（不是 .lisp）：$file" >&2; return 0 ;;
    esac
    local abs
    abs=$(cd "$(dirname "$file")" && pwd)/$(basename "$file")
    echo "=== load $file"
    send "(load \"$abs\")"
}

start() {
    local window=${1:-yes}
    if running; then echo "已经在跑（pid $(cat "$pidfile")），输出 $out"; return 0; fi
    mkdir -p "$state"
    rm -f "$fifo" "$out"
    mkfifo "$fifo"
    echo "启动镜像（首次会编译，日志 $out）"
    # FD 9 由 sbcl 进程自己持有 FIFO 的读写两端：只保留读端的话，脚本一退出
    # 写端就关了，SBCL 的 REPL 读到 EOF 会直接退出。
    ( exec 9<>"$fifo"
      exec sbcl --noinform --load "$here/reload/init.lisp" <"$fifo" >>"$out" 2>&1 ) &
    echo $! > "$pidfile"
    wait_ready
    if [ "$window" = yes ]; then
        send '(start-eikonal)' > /dev/null
        echo "窗口已开（frame 在镜像里；关掉用 ./dev/reload.sh down）"
    else
        echo "镜像就绪（--no-window）"
    fi
}

case "${1:-}" in
    ""|-h|--help) usage ;;
    up)
        shift
        if [ "${1:-}" = "--no-window" ]; then start no; else start yes; fi
        ;;
    down)
        if running; then send '(uiop:quit)' > /dev/null || true; sleep 1; fi
        rm -f "$fifo" "$pidfile"
        echo "镜像已退出"
        ;;
    status)
        if running; then echo "在跑（pid $(cat "$pidfile")），日志 $out"; else echo "没在跑"; fi
        ;;
    eval)
        shift
        [ $# -ge 1 ] || { echo "用法：./dev/reload.sh eval '(form)'" >&2; exit 2; }
        running || { echo "镜像没在跑：先 ./dev/reload.sh up" >&2; exit 2; }
        send "$1"
        ;;
    --changed)
        running || { echo "镜像没在跑：先 ./dev/reload.sh up" >&2; exit 2; }
        changed=$(git -C "$eikonal" status --porcelain | awk '{print $2}' | grep '\.lisp$' || true)
        if [ -z "$changed" ]; then echo "没有改过的 .lisp"; exit 0; fi
        while IFS= read -r file; do
            load_file "$eikonal/$file"
        done <<< "$changed"
        ;;
    *)
        running || { echo "镜像没在跑：先 ./dev/reload.sh up" >&2; exit 2; }
        for file in "$@"; do load_file "$file"; done
        ;;
esac
