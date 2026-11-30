#!/usr/bin/env bash
# 安装仓库内的 git 钩子（目前只有 commit-msg）。
#
# 为什么要有钩子：承重提交的 Invariant/Verified 与删除类提交的 Removed 只在
# 这一次提交上判断，落在写提交的那一刻；GT1（2026-11-30）拆掉批处理门禁之后，
# 这条约定仍然由钩子和 tools/check-commit-msg.py 守。
#
# 用法：make hooks   （或 ./dev/install-hooks.sh）
# 卸载：rm .git/hooks/commit-msg
set -euo pipefail

here=$(cd "$(dirname "$0")" && pwd)
root=$(cd "$here/.." && pwd)
hooks_dir=$(cd "$root" && git rev-parse --git-path hooks)
case "$hooks_dir" in
    /*) ;;
    *) hooks_dir="$root/$hooks_dir" ;;
esac
mkdir -p "$hooks_dir"

configured=$(cd "$root" && git config --get core.hooksPath || true)
if [ -n "$configured" ]; then
    echo "注意：core.hooksPath=$configured；钩子会装到 $hooks_dir" >&2
fi

for source in "$here"/hooks/*; do
    name=$(basename "$source")
    target="$hooks_dir/$name"
    if [ -e "$target" ] && ! grep -q "eikonal-hook" "$target" 2>/dev/null; then
        backup="$target.before-eikonal-$(date +%Y%m%d%H%M%S)"
        cp "$target" "$backup"
        echo "已有非 eikonal 的 $name，备份到 $backup"
    fi
    cp "$source" "$target"
    chmod +x "$target"
    echo "已安装 $target"
done

echo
echo "试试：git commit 时承重改动缺 Invariant/Verified 会被拒绝。"
echo "跳过：EIKONAL_SKIP_COMMIT_RULES=1 git commit ..."
