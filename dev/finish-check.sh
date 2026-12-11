#!/bin/sh
# 收口检查：HEAD / 工作树 / 锁 / 探针数 / test-fast；EV1 证据 trailer。
# 不是门禁；只是把「提交或回退、锁、探针、测试、证据」一次打印出来。
#
#   dev/finish-check.sh                 # 摘要 + 最近一条证据的 trailer
#   dev/finish-check.sh --evidence P    # 只打印 P 的 commit trailer
#   dev/finish-check.sh --audit REV     # 检查 REV 的 Evidence trailer 能否指回文件
set -u
root=$(git rev-parse --show-toplevel 2>/dev/null) || {
  echo "not a git checkout"; exit 1
}
cd "$root" || exit 1

# 链接工作树里 .git 是文件；证据属于整个仓库，所以问 git 要 common dir。
git_dir=$(git rev-parse --git-common-dir 2>/dev/null) || git_dir=.git
case "$git_dir" in
    /*) ;;
    *) git_dir="$root/$git_dir" ;;
esac
evidence_dir="$git_dir/eikonal-evidence"

evidence_trailer() {
    python3 - "$1" <<'PY'
import json, sys
try:
    with open(sys.argv[1], encoding="utf-8") as handle:
        data = json.load(handle)
except (OSError, ValueError) as error:
    print(f"EVIDENCE-UNREADABLE: {error}", file=sys.stderr)
    sys.exit(1)
scene = ((data.get("scene") or {}).get("image") or {}).get("id") or "?"
sha = ((data.get("screenshot") or {}).get("sha256")) or "?"
probe = data.get("probe") or {}
name = probe.get("name") or "?"
parent = probe.get("parent") or "?"
head = probe.get("head") or "?"
print(f"Evidence: scene={scene} finish={sha[:12]} probe={name} parent={parent} head={head}")
PY
}

latest_evidence() {
    ls -t "$evidence_dir"/*.json 2>/dev/null | head -n 1
}

case "${1:-}" in
    --evidence)
        [ $# -ge 2 ] || { echo "usage: $0 --evidence PATH" >&2; exit 2; }
        evidence_trailer "$2" || exit 1
        exit 0
        ;;
    --audit)
        [ $# -ge 2 ] || { echo "usage: $0 --audit REV" >&2; exit 2; }
        rev=$2
        body=$(git log -1 --format=%B "$rev" 2>/dev/null) || {
            echo "EVIDENCE-RED: no such commit $rev" >&2; exit 1
        }
        trailer=$(printf '%s\n' "$body" | sed -n 's/^Evidence: //p' | tail -n 1)
        if [ -z "$trailer" ]; then
            echo "EVIDENCE-RED: $rev has no Evidence: trailer" >&2
            exit 1
        fi
        finish=$(printf '%s\n' "$trailer" | sed -n 's/.*finish=\([0-9a-f]*\).*/\1/p')
        found=""
        for evidence in "$evidence_dir"/*.json; do
            [ -e "$evidence" ] || continue
            sha=$(python3 - "$evidence" <<'PY'
import json, sys
try:
    data = json.load(open(sys.argv[1], encoding="utf-8"))
except (OSError, ValueError):
    print("")
else:
    print(((data.get("screenshot") or {}).get("sha256") or ""))
PY
)
            case "$sha" in
                "$finish"*) found=$evidence ;;
            esac
        done
        if [ -n "$found" ]; then
            echo "EVIDENCE-OK: $rev -> $found"
            echo "$trailer"
            exit 0
        fi
        echo "EVIDENCE-RED: $rev trailer points at finish=$finish but no evidence file matches" >&2
        exit 1
        ;;
esac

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
    # 2026-12-11：UI/重绘的 fix 要有台账（documentation/tasks/bugs/README.md）。
    # 一个症状修第二次时，假设表比提交信息更值钱；只提示，不阻断。
    if git show --stat --format= HEAD 2>/dev/null | grep -q 'code/gui/'; then
      case "$last" in
        *"Ledger:"*) : ;;
        *) echo "UI fix without a 'Ledger: documentation/tasks/bugs/<date>-<slug>.md' line: add one if this is the second attempt at the same symptom." ;;
      esac
    fi
    ;;
esac
echo "== evidence"
recent=$(latest_evidence)
if [ -n "$recent" ]; then
    evidence_trailer "$recent" || true
else
    echo "no $evidence_dir/*.json yet"
fi
echo "== probes"
ls dev/probes/*.lisp 2>/dev/null | wc -l
echo "== test-fast"
make test-fast 2>&1 | tail -2
