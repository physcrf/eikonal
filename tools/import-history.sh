#!/bin/sh
# 把各个子项目的历史抓进 eikonal 仓库。
#
# 为什么要先 fetch 再搬：用户要「合并成一个 eikonal 仓库、不另存备份」。直接
# rm -rf 子仓库的 .git 会丢掉全部历史；先把每个仓库的对象 fetch 进 eikonal 并打上
# import/<名字> 标签，历史就落在这个仓库里了 —— 这既是「合并」，也不是额外的备份。
#
# 用法： sh eikonal/tools/import-history.sh          （在 local-projects/ 下执行）
set -eu

ROOT=$(cd "$(dirname "$0")/../.." && pwd)   # local-projects/
EIKONAL="$ROOT/eikonal"

REPOS="Second-Climacs McCLIM esclados cluffer cluffer-emacs-compatibility \
concrete-syntax-tree eclector incrementalist spell stealth-mixin text.editing \
trucler typesetting utilities.print-items utilities.print-tree"

cd "$EIKONAL"

for name in $REPOS; do
    src="$ROOT/$name"
    [ -d "$src/.git" ] || { echo "跳过 $name（没有 .git）"; continue; }
    remote="import/$name"
    git remote remove "$remote" 2>/dev/null || true
    git remote add "$remote" "$src"
    # --update-shallow：有几个仓库是浅克隆 ✗，不加这个参数 git 会拒绝更新
    # refs/remotes/... （「shallow roots are not allowed to be updated」✗）。
    # 浅克隆本身提交就少（有的只有 1 个），抓进来不丢东西 ✓。
    git fetch --quiet --no-tags --update-shallow "$remote" \
        "+refs/heads/*:refs/remotes/$remote/*"
    # HEAD 可能处于游离状态，退而取第一个本地分支 ✓。
    head_branch=$(git -C "$src" symbolic-ref --short -q HEAD 2>/dev/null || true)
    if [ -z "$head_branch" ]; then
        head_branch=$(git -C "$src" for-each-ref --format='%(refname:short)' refs/heads | head -1)
    fi
    if git rev-parse --verify --quiet "refs/remotes/$remote/$head_branch" >/dev/null; then
        git tag -f "import/$name" "refs/remotes/$remote/$head_branch" >/dev/null
        n=$(git rev-list --count "refs/remotes/$remote/$head_branch")
        echo "$name: 抓到 $n 个提交（标签 import/$name）"
    else
        echo "$name: 抓取后找不到分支 $head_branch"
    fi
    git remote remove "$remote"
done

echo
echo "eikonal 仓库现有标签："
git tag -l 'import/*' | sed 's/^/  /'
