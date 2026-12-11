#!/bin/sh
# 收口检查：HEAD / 工作树 / 锁 / 探针数 / test-fast。
# 不是门禁；只是把「提交或回退、锁、探针、测试」一次打印出来。
set -u
root=$(git rev-parse --show-toplevel 2>/dev/null) || {
  echo "not a git checkout"; exit 1
}
cd "$root" || exit 1
echo "== HEAD"; git log -1 --oneline
echo "== worktree"
if [ -n "$(git status --porcelain)" ]; then
  git status --porcelain
  echo "NOT done: commit or revert the files above."
else
  echo "clean"
fi
echo "== lock"
./dev/agent-lock.sh status 2>&1 || true
echo "== claim"
echo "L1 offscreen probe / L2 hot-loaded live / L3 cold-start live (startup/layout/repaint needs L3)."
subject=$(git log -1 --format=%s 2>/dev/null || true)
last=$(git log -1 --format=%B 2>/dev/null || true)
case "$subject" in
  fix*)
    case "$last" in
      *"未在真实窗口"*|*"未在真窗"*|*"留待真窗"*|*"unverified"*)
        echo "last commit is a fix and says it was not verified in the real window: do not call it fixed."
        ;;
    esac
    ;;
esac
echo "== probes"
ls dev/probes/*.lisp 2>/dev/null | wc -l
echo "== test-fast"
make test-fast 2>&1 | tail -2
