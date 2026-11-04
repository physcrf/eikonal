#!/usr/bin/env bash
# 变异自检：把已知 bug 注入源码，跑对应审计，要求它变红（Q1-A2）。
#
#   dev/mutation-check.sh                 # 全部种子
#   dev/mutation-check.sh --list          # 只列种子，不跑
#   dev/mutation-check.sh --seeds a,b     # 只跑指定种子
#   dev/mutation-check.sh --here          # 不建 worktree，直接在本 checkout 跑
#
# 为什么要 worktree：变异会改被跟踪的源码，主 checkout 里同时可能有别的窗口在
# 跑门禁/编译。副本里改，主 checkout 不受影响，也保证每颗种子都从同一个 HEAD 出发。
# 副本在工作区的 `.mutation-worktree/`（主 checkout 之外），编译缓存留着，第二次起
# 不用全量重编。
#
# 注意：副本从 **HEAD** 建。改了源码还没提交时，跑的是上一个提交；先提交再跑，
# 否则种子可能匹配不到 :find（脚本会明确报「种子漂了」，不会假装变红）。
#
# 退出码：0 = 变红率达标且没有跑不起来的种子；1 = 有种子没变红/跑不起来/变红率不够。
set -uo pipefail

here=$(cd "$(dirname "$0")" && pwd)
eikonal=$(cd "$here/.." && pwd)
workspace=$(cd "$eikonal/.." && pwd)
# 副本放在**工作区**里、和主 checkout 平级：审计用 `../../..` 找同级包
# （九个包、harness），嵌在 eikonal/ 里面会算错层级。
worktree="$workspace/.mutation-worktree"
seeds_file="$eikonal/dev/audits/mutation-seeds.sexp"
results="$eikonal/dev/audits/mutation-results.jsonl"
report="$eikonal/dev/audits/mutation-report.md"

mode=worktree
only=""
while [ $# -gt 0 ]; do
    case "$1" in
        --list)
            grep -oE ':id "[^"]+"' "$seeds_file" | sed 's/:id "//; s/"$//' | nl
            exit 0
            ;;
        --seeds)
            [ $# -ge 2 ] || { echo "--seeds 需要一个 id 列表" >&2; exit 2; }
            only="$2"
            shift
            ;;
        --seeds=*) only="${1#--seeds=}" ;;
        --here) mode=here ;;
        -h|--help) sed -n '2,20p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
        *) echo "未知参数：$1" >&2; exit 2 ;;
    esac
    shift
done

if [ "$mode" = here ]; then
    echo "=== 变异自检（本 checkout；会临时改源码再还原）==="
    # 关键：编译产物必须隔离到 .mutation-fasl/。否则变异版本的 fasl 会留在主缓存里，
    # 而「同一秒内还原」让 ASDF 认为它还是最新的 —— 之后主 checkout 的所有审计都在跑
    # **被改过的**代码（2026-11-04 实测：revision 断言在别的审计里红了，清缓存才好）。
    cd "$eikonal" || exit 2
    EIKONAL_FASL_DIR="$eikonal/.mutation-fasl/" \
    MUTATION_ONLY="$only" MUTATION_RESULTS="$results" MUTATION_REPORT="$report" \
        sbcl --non-interactive --load dev/audits/mutation-check.lisp
    exit $?
fi

head=$(git -C "$eikonal" rev-parse HEAD) || exit 2
if git -C "$eikonal" worktree list --porcelain | grep -qx "worktree $worktree"; then
    # 复用副本与它的编译缓存；先强制回到当前 HEAD（上轮崩溃留下的改动一并清掉）。
    git -C "$worktree" checkout -f --detach "$head" >/dev/null 2>&1 \
        || git -C "$worktree" checkout -f --detach HEAD >/dev/null 2>&1 \
        || { echo "=== 不能把 worktree 恢复到 $head ===" >&2; exit 2; }
else
    git -C "$eikonal" worktree add --detach "$worktree" "$head" >/dev/null 2>&1 \
        || { echo "=== git worktree add 失败：$worktree ===" >&2; exit 2; }
fi

if [ -n "$(git -C "$eikonal" status --porcelain)" ] && [ "${MUTATION_ALLOW_DIRTY:-0}" != 1 ]; then
    echo "注意：主 checkout 有未提交改动；变异跑的是 HEAD ($head)。" >&2
fi

echo "=== 变异自检：worktree=$worktree head=$head ==="
cd "$worktree" || exit 2
EIKONAL_WORKSPACE="$workspace" \
MUTATION_ONLY="$only" \
MUTATION_RESULTS="$results" \
MUTATION_REPORT="$report" \
    sbcl --non-interactive --load dev/audits/mutation-check.lisp
exit $?
