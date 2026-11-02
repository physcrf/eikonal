#!/bin/sh
# self-dev.sh --- 围着 dev/self-dev.lisp 跑人机结对的自修改循环：一轮 = 一个回合 + 一道门禁。
#
#   dev/self-dev.sh --prompt dev/self-dev/prompt.example.md
#   dev/self-dev.sh --prompt ... --commit          # 门禁通过后自动提交成一代
#   dev/self-dev.sh --list-generations
#   dev/self-dev.sh --rollback-to 7
#
# 默认**不自动提交**：agent 只改工作树，门禁通过也只是候选；人看过 diff、确认接受后，
# 再用 --commit（或自己 git commit）。这样 gate 通过 ≠ 改动被接受，review 不会被绕过。
#
# 每一轮起一个**全新的 SBCL 进程**跑一个回合（结构性改动只能靠重启换代；会话落盘，
# 下一轮按 session id 续聊），然后跑门禁（默认 make check）。
#
# 代（generation）= 一次被人接受（--commit）或明确记录为「通过但未提交」的状态；
# 门禁红了就把这一轮的改动提交到一个旁支 ref（refs/self-dev/failed/<轮次>，可事后看），
# 再 reset 回本轮的落点。eikonal 没有保存的 image：进程每次都从源码重建，所以「代」是
# (提交, 门禁结论)，不是二进制快照。
#
# 选项：
#   --prompt FILE      每一轮的提示词（必填；--list-generations/--rollback-to 除外）
#   --iterations N     跑几轮（默认 1；不提交模式下必须为 1，否则上一轮未提交的通过
#                      改动会被后面的失败回滚连带丢掉）
#   --gate CMD         门禁命令（默认 "make check"；给空串就不跑门禁）
#   --workspace DIR    被改的仓库（默认本 checkout）
#   --state DIR        状态目录（默认 $HOME/.eikonal.d/self-dev/<仓库名>）
#   --commit           门禁通过后自动提交成一代（默认关闭；人 review 后想要自动化再用）
#   --no-commit        显式关闭自动提交（默认；保留给旧脚本）
#   --allow-dirty      允许脏树（放弃提交与回滚）
#   --dry-run          不跑模型，只验循环 / 门禁 / 回滚 / 记代
#   --list-generations 列出已记录的代
#   --rollback-to N    回到第 N 代（要求工作树干净）
#   -h, --help         这一页
#
# 状态目录里：
#   session-id       跨轮续聊的会话 id
#   iter-N.log       第 N 轮的回合输出 + 门禁输出
#   generations.log  每代一行：代号、轮次、结果、提交、基线、保留的失败尝试、时间（制表符分隔）
#   current          当前落在哪一代（提交哈希）
#   last-rollback    一次性提醒：上一轮回滚到了哪个提交
#   dsh-home/        harness 的会话与日志（SELF_DEV_DSH_HOME 可换位置）
set -eu

here=$(cd "$(dirname "$0")" && pwd)
repo=$(cd "$here/.." && pwd)

prompt=""
iterations=1
gate="make check"
workspace="$repo"
state=""
allow_dirty=0
dry=0
do_commit=0
list_gens=0
rollback_to=""

usage() { sed -n '2,33p' "$0" | sed 's/^# \{0,1\}//'; }

die() { echo "$@" >&2; exit 2; }

while [ $# -gt 0 ]; do
    case "$1" in
        --prompt) prompt=${2:?--prompt 需要一个文件}; shift 2 ;;
        --iterations) iterations=${2:?--iterations 需要数字}; shift 2 ;;
        --gate) gate=${2-}; shift 2 ;;
        --workspace) workspace=${2:?--workspace 需要一个目录}; shift 2 ;;
        --state) state=${2:?--state 需要一个目录}; shift 2 ;;
        --commit) do_commit=1; shift ;;
        --no-commit) do_commit=0; shift ;;
        --allow-dirty) allow_dirty=1; shift ;;
        --dry-run) dry=1; shift ;;
        --list-generations) list_gens=1; shift ;;
        --rollback-to) rollback_to=${2:?--rollback-to 需要轮次}; shift 2 ;;
        -h|--help) usage; exit 0 ;;
        *) die "未知选项：$1（--help 看用法）" ;;
    esac
done

if [ "$list_gens" = 0 ] && [ -z "$rollback_to" ]; then
    [ -n "$prompt" ] || die "缺少 --prompt FILE（这一轮要模型做什么）"
    [ -f "$prompt" ] || die "找不到提示词文件：$prompt"
fi
[ -d "$workspace" ] || die "工作目录不存在：$workspace"

workspace=$(cd "$workspace" && pwd -P)
state=${state:-${SELF_DEV_STATE:-$HOME/.eikonal.d/self-dev/$(basename "$workspace")}}
mkdir -p "$state"
state=$(cd "$state" && pwd -P)

gen_log="$state/generations.log"
current_file="$state/current"

if git -C "$workspace" rev-parse --git-dir >/dev/null 2>&1; then
    is_git=1
else
    is_git=0
    [ "$dry" = 1 ] || die "工作目录不是 git 仓库，代与回滚都没有落点：$workspace"
fi

# 一把锁：同一个状态目录同时只跑一个循环。列代/回代也进锁——它们读/写同一批文件。
if [ "$is_git" = 1 ] && command -v flock >/dev/null 2>&1; then
    exec 9>"$state/lock"
    flock -n 9 || die "另一个自举循环正在跑（锁：$state/lock）"
fi

if [ "$list_gens" = 1 ]; then
    if [ -f "$gen_log" ]; then
        printf '代\t轮次\t结果\t提交\t基线\t保留的失败尝试\t时间\n'
        cat "$gen_log"
        printf '当前：%s\n' "$(cat "$current_file" 2>/dev/null || echo -)"
    else
        echo "还没有代。"
    fi
    exit 0
fi

if [ -n "$rollback_to" ]; then
    line=$(awk -F'\t' -v n="$rollback_to" '$1 == n { last = $0 } END { print last }' "$gen_log" 2>/dev/null || true)
    [ -n "$line" ] || die "没有第 $rollback_to 代（--list-generations 看有哪些）"
    commit=$(printf '%s\n' "$line" | cut -f4)
    [ -n "$commit" ] || die "第 $rollback_to 代没有可用的提交"
    [ -z "$(git -C "$workspace" status --porcelain)" ] || die "工作树不干净，先提交或还原再回代"
    git -C "$workspace" reset --hard "$commit" >/dev/null
    git -C "$workspace" clean -fd >/dev/null
    printf '%s\n' "$commit" > "$current_file.tmp"
    mv "$current_file.tmp" "$current_file"
    echo "回到第 $rollback_to 代：$commit"
    exit 0
fi

case "$iterations" in
    ''|*[!0-9]*) die "--iterations 要正整数，收到：$iterations" ;;
esac
[ "$iterations" -ge 1 ] || die "--iterations 要正整数"

if [ "$do_commit" = 0 ] && [ "$iterations" -gt 1 ]; then
    die "不提交模式下 --iterations 必须为 1：上一轮未提交的通过改动会被后面的失败回滚带走；请一轮一跑，或加 --commit。"
fi

# harness 的会话与日志关进状态目录：自举的聊天不该混进日常那本 ~/.dsh。
# 用 SELF_DEV_DSH_HOME 而不是继承外部的 DSH_HOME —— 否则在一个已经设了 DSH_HOME
# 的 shell 里跑，自举会写进那本真账，沙箱下还会直接 EROFS。
DSH_HOME=${SELF_DEV_DSH_HOME:-$state/dsh-home}
mkdir -p "$DSH_HOME"
export DSH_HOME

case "$state/" in
    "$workspace"/*)
        echo "注意：状态目录在仓库里面（$state）。回滚时 git clean 可能把它删掉。" >&2
        ;;
esac

if [ "$is_git" = 1 ]; then
    if [ -n "$(git -C "$workspace" status --porcelain)" ]; then
        if [ "$allow_dirty" = 1 ]; then
            echo "工作树不干净；--allow-dirty 下不提交、不回滚。" >&2
        else
            die "工作树不干净：自举循环会替你提交与回滚，先把现有改动处理掉（或用 --allow-dirty）。"
        fi
    fi
fi

# 没配身份时给一个显眼的兜底；配了就尊重用户的。
git_id=""
if [ "$is_git" = 1 ]; then
    [ -n "$(git -C "$workspace" config user.name 2>/dev/null || true)" ] \
        || git_id="-c user.name=eikonal-self-dev"
    [ -n "$(git -C "$workspace" config user.email 2>/dev/null || true)" ] \
        || git_id="${git_id:+$git_id }-c user.email=self-dev@eikonal.invalid"
fi

G() { git -C "$workspace" $git_id "$@"; }

record_generation() {
    # $1 轮次 $2 结果 $3 提交 $4 基线 $5 保留的失败尝试
    # 代号是全局递增的：`--iterations` 每次从 1 数，代号不能跟着重置，否则
    # `--rollback-to 1` 会撞上后一次运行的「第 1 轮」。
    if [ -f "$gen_log" ]; then lines=$(wc -l < "$gen_log"); else lines=0; fi
    gen=$((lines + 1))
    printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\n' \
           "$gen" "$1" "$2" "$3" "$4" "$5" "$(date -Iseconds)" >> "$gen_log"
    printf '%s\n' "$3" > "$current_file.tmp"
    mv "$current_file.tmp" "$current_file"
}

commit_all() {
    # 把工作树（含未跟踪、不含 .gitignore 的）提交成一条；输出提交哈希。
    G add -A
    G commit -q --no-verify -m "$1"
    G rev-parse HEAD
}

accept_iteration() {
    # $1 轮次 $2 基线
    if [ "$is_git" != 1 ] || [ "$allow_dirty" = 1 ] || [ "$do_commit" != 1 ]; then
        record_generation "$1" "ok（未提交）" "$(git -C "$workspace" rev-parse HEAD)" "$2" "-"
        return 0
    fi
    if [ -n "$(G status --porcelain)" ]; then
        commit=$(commit_all "self-dev: 第 $1 轮（$(basename "$prompt")）")
    else
        commit=$(G rev-parse HEAD)
    fi
    record_generation "$1" "通过" "$commit" "$2" "-"
    echo "第 $1 轮通过：$commit"
}

rollback_iteration() {
    # $1 轮次 $2 基线。先把这个失败的尝试提交到旁支 ref 留档，再 reset。
    if [ "$is_git" != 1 ] || [ "$allow_dirty" = 1 ]; then
        return 0
    fi
    attempt="-"
    if [ -n "$(G status --porcelain)" ]; then
        attempt=$(commit_all "self-dev: 第 $1 轮（门禁失败，保留）")
    else
        attempt=$(G rev-parse HEAD)
    fi
    if [ "$attempt" != "$2" ]; then
        G update-ref "refs/self-dev/failed/$1" "$attempt"
        echo "保留失败尝试：refs/self-dev/failed/$1（$attempt）" >&2
    else
        attempt="-"
    fi
    G reset --hard "$2" >/dev/null
    G clean -fd >/dev/null
    printf '%s\n' "$2" > "$state/last-rollback"
    record_generation "$1" "失败" "$2" "$2" "$attempt"
}

i=1
while [ "$i" -le "$iterations" ]; do
    log="$state/iter-$i.log"
    echo "=== 第 $i/$iterations 轮 ==="

    base=$(git -C "$workspace" rev-parse HEAD 2>/dev/null || echo -)

    if [ "$dry" = 1 ]; then
        echo "（--dry-run：跳过模型回合）" >"$log"
    else
        if ! sbcl --non-interactive --load "$here/self-dev.lisp" -- \
                 --prompt "$prompt" --workspace "$workspace" --state "$state" \
                 >"$log" 2>&1; then
            echo "回合失败：$log" >&2
            grep '^SELF-DEV-' "$log" >&2 || tail -20 "$log" >&2
            exit 1
        fi
        grep '^SELF-DEV-' "$log" || true
    fi

    if [ -n "$gate" ]; then
        if ! ( cd "$workspace" && sh -c "$gate" ) >>"$log" 2>&1; then
            echo "门禁失败：$gate（见 $log）" >&2
            rollback_iteration "$i" "$base"
            exit 1
        fi
        echo "门禁通过：$gate"
    fi

    accept_iteration "$i" "$base"
    i=$((i + 1))
done

echo "=== 完成：$iterations 轮（--list-generations 看记录） ==="
