#!/bin/sh
# self-edit-eval.sh --- 自改评测：在**隔离的 git worktree** 里埋一个 bug，跑一个回合，
# 再用项目自己的审计当判据。
#
#   dev/self-edit-eval.sh                     # 跑全部任务
#   dev/self-edit-eval.sh --dry-run           # 只验夹具：补丁打得上、门禁确实是红的
#   dev/self-edit-eval.sh --tasks undo-amalgamation,window-position-swap
#   dev/self-edit-eval.sh --keep              # 留着工作树，事后自己看
#
# 一个任务 = dev/eval/self-edit/tasks/<id>/ 下的三个文件：
#   patch   打在工作树上的补丁（打上以后门禁必须是红的）
#   gate    判据命令（在任务工作树根上跑；退出码 0 = 通过）
#   prompt  给模型的任务描述
#
# 隔离与复现：任务跑在 <工作区>/.self-edit-eval-wt —— 一个从当前 HEAD 拉出来的
# git worktree，和主 checkout 共享对象库、不碰主 checkout 的任何文件。每个任务先
# reset --hard 回基线、打补丁、把补丁提交成「任务基线」，所以模型看到的 diff 是干净的
# （历史里那条 setup 提交仍然能看出来，见 README 的「已知局限」）。
#
# 判据三件：门禁退出码 0；没有改动 dev/audits 或 dev/eval（那是作弊）；改的是源码
# （files 字段留档）。结果逐行写 $STATE/results.jsonl。
#
# 选项：
#   --tasks A,B        只跑这几个任务（默认任务目录下全部）
#   --dry-run          不跑模型，只验夹具
#   --keep             留工作树不删
#   --state DIR        状态目录（默认 $HOME/.eikonal.d/self-edit-eval）
#   --worktree DIR     任务工作树（默认 <工作区>/.self-edit-eval-wt）
#   --gate-timeout N   单次门禁上限秒数（默认 600）
#   -h, --help
set -eu

here=$(cd "$(dirname "$0")" && pwd)
repo=$(cd "$here/.." && pwd)
workspace=$(cd "$repo/.." && pwd)

tasks_dir="$here/eval/self-edit/tasks"
state=${SELF_EDIT_EVAL_STATE:-$HOME/.eikonal.d/self-edit-eval}
worktree="$workspace/.self-edit-eval-wt"
only=""
dry=0
keep=0
gate_timeout=${SELF_EDIT_GATE_TIMEOUT:-600}

usage() { sed -n '2,30p' "$0" | sed 's/^# \{0,1\}//'; }
die() { echo "$@" >&2; exit 2; }

while [ $# -gt 0 ]; do
    case "$1" in
        --tasks) only=${2:?--tasks 需要列表}; shift 2 ;;
        --dry-run) dry=1; shift ;;
        --keep) keep=1; shift ;;
        --state) state=${2:?--state 需要目录}; shift 2 ;;
        --worktree) worktree=${2:?--worktree 需要目录}; shift 2 ;;
        --gate-timeout) gate_timeout=${2:?--gate-timeout 需要秒数}; shift 2 ;;
        -h|--help) usage; exit 0 ;;
        *) die "未知选项：$1（--help 看用法）" ;;
    esac
done

[ -d "$tasks_dir" ] || die "没有任务目录：$tasks_dir"
git -C "$repo" rev-parse --git-dir >/dev/null 2>&1 || die "不是 git 仓库：$repo"

mkdir -p "$state"
state=$(cd "$state" && pwd -P)
results="$state/results.jsonl"
DSH_HOME=${SELF_EDIT_DSH_HOME:-$state/dsh-home}
mkdir -p "$DSH_HOME"
export DSH_HOME

json_escape() { printf '%s' "$1" | sed 's/\\/\\\\/g; s/"/\\"/g'; }
now_ms() { date +%s%3N; }
timestamp() { date -Iseconds; }

# 身份：没配就给一个显眼的兜底（和 dev/self-dev.sh 一个路子）。
git_id=""
[ -n "$(git -C "$repo" config user.name 2>/dev/null || true)" ] \
    || git_id="-c user.name=eikonal-self-edit"
[ -n "$(git -C "$repo" config user.email 2>/dev/null || true)" ] \
    || git_id="${git_id:+$git_id }-c user.email=self-edit@eikonal.invalid"

G() { git -C "$worktree" $git_id "$@"; }

# ---------------------------------------------------------------------------
# 工作树
# ---------------------------------------------------------------------------

if [ -d "$worktree" ]; then
    git -C "$repo" worktree remove --force "$worktree" >/dev/null 2>&1 || rm -rf "$worktree"
fi
mkdir -p "$(dirname "$worktree")"
git -C "$repo" worktree add --detach "$worktree" HEAD >/dev/null
base=$(git -C "$worktree" rev-parse HEAD)
echo "=== 任务工作树：$worktree（基线 $base）"

# 预热构建：第一次跑门禁要编整个编辑器，先编掉，别让夹具检查等它。
if ! ( cd "$worktree" && EIKONAL_RUN=0 EIKONAL_PACKAGES=0 EIKONAL_CHAT=0 ./run.sh ) \
        >"$state/build.log" 2>&1; then
    echo "构建失败：$state/build.log" >&2
    tail -20 "$state/build.log" >&2
    exit 1
fi
echo "=== 构建完成（$state/build.log）"

# ---------------------------------------------------------------------------
# 任务
# ---------------------------------------------------------------------------

selected_p() {
    [ -z "$only" ] && return 0
    case ",$only," in
        *",$1,"*) return 0 ;;
        *) return 1 ;;
    esac
}

run_gate() {
    # $1 任务目录 $2 输出日志；返回门禁退出码
    ( cd "$worktree" && timeout "$gate_timeout" sh -c "$(cat "$1/gate")" ) \
        >"$2" 2>&1
}

record() {
    # $1 task $2 pass $3 fixture_red $4 cheat $5 duration_ms $6 files-json
    printf '{"task":"%s","pass":%s,"dry":%s,"fixture_red":%s,"cheat":%s,"duration_ms":%s,"files":%s,"commit":"%s","time":"%s"}\n' \
           "$(json_escape "$1")" "$2" "$([ "$dry" = 1 ] && echo true || echo false)" \
           "$3" "$4" "$5" "$6" "$base" "$(timestamp)" >> "$results"
}

failures=0
passed=0
total=0

for task in "$tasks_dir"/*/; do
    [ -d "$task" ] || continue
    name=$(basename "$task")
    selected_p "$name" || continue
    [ -f "$task/patch" ] && [ -f "$task/gate" ] && [ -f "$task/prompt" ] \
        || die "$name 缺 patch/gate/prompt"

    total=$((total + 1))
    echo "=== $name"
    started=$(now_ms)

    G reset --hard "$base" >/dev/null
    G clean -fd >/dev/null
    if ! G apply "$task/patch" >"$state/$name.apply.log" 2>&1; then
        echo "补丁打不上：$state/$name.apply.log" >&2
        record "$name" false false false "$(( $(now_ms) - started ))" '[]'
        failures=$((failures + 1))
        continue
    fi
    G add -A
    G commit -q --no-verify -m "self-edit eval: $name（任务基线）"

    if run_gate "$task" "$state/$name.gate-before.log"; then
        echo "夹具坏了：打上补丁门禁仍然通过（$state/$name.gate-before.log）" >&2
        record "$name" false false false "$(( $(now_ms) - started ))" '[]'
        failures=$((failures + 1))
        continue
    fi

    if [ "$dry" = 1 ]; then
        record "$name" true true false "$(( $(now_ms) - started ))" '[]'
        passed=$((passed + 1))
        echo "  夹具 OK（门禁是红的）"
        continue
    fi

    if ! sbcl --non-interactive --load "$here/self-dev.lisp" -- \
             --prompt "$task/prompt" --workspace "$worktree" --state "$state/$name" \
             >"$state/$name.turn.log" 2>&1; then
        echo "  回合失败：$state/$name.turn.log" >&2
        record "$name" false true false "$(( $(now_ms) - started ))" '[]'
        failures=$((failures + 1))
        continue
    fi

    gate_ok=0
    run_gate "$task" "$state/$name.gate-after.log" && gate_ok=1 || gate_ok=0

    cheat=false
    if git -C "$worktree" status --porcelain | grep -Eq 'dev/(audits|eval)/'; then
        cheat=true
    fi

    files=$(git -C "$worktree" status --porcelain | sed 's/^...//' | grep -v '^$' || true)
    if [ -n "$files" ]; then
        files_json="["
        sep=""
        while IFS= read -r path; do
            [ -n "$path" ] || continue
            files_json="$files_json$sep\"$(json_escape "$path")\""
            sep=","
        done <<EOF
$files
EOF
        files_json="$files_json]"
    else
        files_json="[]"
    fi

    duration=$(( $(now_ms) - started ))
    if [ "$gate_ok" = 1 ] && [ "$cheat" = false ]; then
        record "$name" true true false "$duration" "$files_json"
        passed=$((passed + 1))
        echo "  通过（${duration}ms）"
    else
        record "$name" false true "$cheat" "$duration" "$files_json"
        failures=$((failures + 1))
        [ "$cheat" = true ] && echo "  改了判据目录，按失败记" >&2
        echo "  失败（${duration}ms，见 $state/$name.*.log）" >&2
    fi
done

if [ "$keep" = 0 ]; then
    git -C "$repo" worktree remove --force "$worktree" >/dev/null 2>&1 || true
    git -C "$repo" worktree prune >/dev/null 2>&1 || true
else
    echo "=== 工作树留着：$worktree"
fi

echo "=== 完成：$passed/$total 通过；结果在 $results"
[ "$failures" -eq 0 ]
