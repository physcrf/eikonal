#!/bin/sh
# self-dev.sh --- 人机结对自修改：一轮 = 一个回合 + 一道门禁。
#
#   dev/self-dev.sh --prompt dev/self-dev/prompt.example.md
#   dev/self-dev.sh --prompt ... --dry-run          # 不跑模型，只验门禁/回滚
#
# 默认**不提交**：agent 只改工作树，门禁通过也只是候选；人看过 diff、确认接受后自己
# git commit。没有"代"、没有自动回代，也没有无人值守多轮。
#
# 每一轮起一个**全新的 SBCL 进程**跑一个回合（结构性改动只能靠重启；会话落盘，下一轮
# 按 session id 续聊），然后跑门禁（默认 make check）。门禁红了：把这次尝试提交到
# refs/self-dev/failed/<时间> 留档，再 reset 回本轮基线；门禁绿了：改动留在工作树，
# 等 review。
#
# 选项：
#   --prompt FILE      这一轮要模型做什么（必填）
#   --gate CMD         门禁命令（默认 "make check"；空串跳过）
#   --workspace DIR    被改的仓库（默认本 checkout）
#   --state DIR        状态目录（默认 ~/.eikonal.d/self-dev/<仓库名>）
#   --allow-dirty      允许脏树（跳过回滚，只在调试时用）
#   --dry-run          不跑模型，只验门禁/回滚
#   -h, --help         这一页
set -eu

here=$(cd "$(dirname "$0")" && pwd)
repo=$(cd "$here/.." && pwd)

prompt=""
gate="make check"
workspace="$repo"
state=""
allow_dirty=0
dry=0

usage() { sed -n '2,22p' "$0" | sed 's/^# \{0,1\}//'; }
die() { echo "$@" >&2; exit 2; }

while [ $# -gt 0 ]; do
    case "$1" in
        --prompt) prompt=${2:?--prompt 需要一个文件}; shift 2 ;;
        --gate) gate=${2-}; shift 2 ;;
        --workspace) workspace=${2:?--workspace 需要一个目录}; shift 2 ;;
        --state) state=${2:?--state 需要一个目录}; shift 2 ;;
        --allow-dirty) allow_dirty=1; shift ;;
        --dry-run) dry=1; shift ;;
        -h|--help) usage; exit 0 ;;
        *) die "未知选项：$1（--help 看用法）" ;;
    esac
done

[ -n "$prompt" ] || die "缺少 --prompt FILE（这一轮要模型做什么）"
[ -f "$prompt" ] || die "找不到提示词文件：$prompt"
[ -d "$workspace" ] || die "工作目录不存在：$workspace"

workspace=$(cd "$workspace" && pwd -P)
state=${state:-${SELF_DEV_STATE:-$HOME/.eikonal.d/self-dev/$(basename "$workspace")}}
mkdir -p "$state"
state=$(cd "$state" && pwd -P)

if git -C "$workspace" rev-parse --git-dir >/dev/null 2>&1; then
    is_git=1
else
    is_git=0
    [ "$dry" = 1 ] || [ "$allow_dirty" = 1 ] \
        || die "工作目录不是 git 仓库：失败时没有回滚落点（用 --allow-dirty 或 --dry-run）"
fi

# 一把锁：同一个状态目录同时只跑一轮。
if [ "$is_git" = 1 ] && command -v flock >/dev/null 2>&1; then
    exec 9>"$state/lock"
    flock -n 9 || die "另一个自修改轮次正在跑（锁：$state/lock）"
fi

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
            die "工作树不干净：门禁失败时它会 reset/clean，先把现有改动处理掉（或用 --allow-dirty）。"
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

# harness 的会话与日志关进状态目录：自修改的聊天不该混进日常那本 ~/.dsh。
DSH_HOME=${SELF_DEV_DSH_HOME:-$state/dsh-home}
mkdir -p "$DSH_HOME"
export DSH_HOME

stamp=$(date +%Y%m%d-%H%M%S)-$$
log="$state/round-$stamp.log"
base=$(git -C "$workspace" rev-parse HEAD 2>/dev/null || echo -)

echo "=== 一轮：$stamp ==="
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
        if [ "$is_git" = 1 ] && [ "$allow_dirty" = 0 ] && [ -n "$(G status --porcelain)" ]; then
            G add -A
            G commit -q --no-verify -m "self-dev: 失败尝试 $stamp"
            attempt=$(G rev-parse HEAD)
            G update-ref "refs/self-dev/failed/$stamp" "$attempt"
            echo "失败尝试留档：refs/self-dev/failed/$stamp（$attempt）" >&2
            G reset --hard "$base" >/dev/null
            G clean -fd >/dev/null
            printf '%s\n' "$base" > "$state/last-rollback"
        fi
        exit 1
    fi
    echo "门禁通过：$gate"
fi

echo "=== 通过：改动留在工作树，review 后自己提交（log：$log） ==="
