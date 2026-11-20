#!/usr/bin/env python3
"""commit-msg 钩子：在**写提交那一刻**检查承重提交的 trailer。

规则与 tools/check-commit-trailers.py 共用 tools/commit_rules.py：

  * 承重提交（改到 document / 事务 / 绘制 / 门禁 / API / chat 等）必须有
    `Invariant:` 与 `Verified:` 两行（中文 `不变量：` / `验证：` 也认）；
  * 有删除的提交必须有 `Removed:`（或 `删除：`）。

为什么放在钩子而不是门禁：门禁是「最近 20 个承重提交缺 ≤ 2」的滚动判据，
历史窗口里已有 11 条缺口，--strict 会让整条门禁红在结构段——这既挡不住历史，
又会把一次打字改动挡在门外。钩子只看**这一次**提交，历史缺口随窗口滚动消失。

安装：`make hooks`（dev/install-hooks.sh）。跳过：EIKONAL_SKIP_COMMIT_RULES=1。

用法：
  tools/check-commit-msg.py .git/COMMIT_EDITMSG
"""

import os
import subprocess
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from commit_rules import INVARIANT_RE, REMOVED_RE, VERIFIED_RE, is_heavy

SKIP_SUBJECT_PREFIXES = (
    "Merge ",
    "Revert ",
    "fixup!",
    "squash!",
    "amend!",
)

TEMPLATE = """\
承重提交缺复核记录：
{missing}

这类改动（{where}）要写清这次碰了哪条不变量、拿什么证据验的。在提交信息里补：

  Invariant: <这次保证/不改哪条不变量；一句就够>
  Verified: <实际跑过的命令与数字>

没跑门禁就如实写，比如：
  Verified: 只跑了 make check（quick，19 项全绿）；未跑 --full

（真不想写：EIKONAL_SKIP_COMMIT_RULES=1 git commit ...）
"""

REMOVED_TEMPLATE = """\
删除类提交缺去处说明：
{files}

在提交信息里补一行，说清删了什么、为什么、现行替代在哪：

  Removed: <删了什么；替代在 X；或「无替代，理由」>
"""


def git(*args, check=True):
    result = subprocess.run(["git", *args], capture_output=True, text=True,
                            check=False)
    if check and result.returncode != 0:
        raise SystemExit(f"git {' '.join(args)} 失败：{result.stderr.strip()}")
    return result.stdout


def repo_root():
    return Path(git("rev-parse", "--show-toplevel").strip())


def message_text(path):
    """提交信息正文：去掉 `#` 注释行（含 git 的模板提示）。"""
    lines = Path(path).read_text(encoding="utf-8", errors="replace").splitlines()
    kept = [line for line in lines if not line.lstrip().startswith("#")]
    return "\n".join(kept).strip()


def staged_files():
    out = git("diff", "--cached", "--name-only")
    return [line.strip() for line in out.splitlines() if line.strip()]


def staged_deletions():
    out = git("diff", "--cached", "--name-only", "--diff-filter=D")
    return [line.strip() for line in out.splitlines() if line.strip()]


def where(files):
    """给提示用的路径摘要：前两个不同目录。"""
    heads = []
    for path in files:
        head = path.split("/")[0] + "/"
        if head not in heads:
            heads.append(head)
    return ", ".join(heads[:3]) + ("…" if len(heads) > 3 else "")


def main():
    if os.environ.get("EIKONAL_SKIP_COMMIT_RULES") == "1":
        return 0
    if len(sys.argv) < 2:
        print("用法: check-commit-msg.py <message-file>", file=sys.stderr)
        return 2
    root = repo_root()
    git_dir = Path(git("rev-parse", "--git-dir").strip())
    if not git_dir.is_absolute():
        git_dir = root / git_dir
    if (git_dir / "MERGE_HEAD").exists():
        return 0

    text = message_text(sys.argv[1])
    if not text:
        return 0
    subject = text.splitlines()[0]
    if any(subject.startswith(prefix) for prefix in SKIP_SUBJECT_PREFIXES):
        return 0

    files = staged_files()
    deleted = staged_deletions()
    status = 0

    if is_heavy(files):
        missing = []
        if not INVARIANT_RE.search(text):
            missing.append("Invariant")
        if not VERIFIED_RE.search(text):
            missing.append("Verified")
        if missing:
            print(TEMPLATE.format(missing="、".join(missing), where=where(files)),
                  file=sys.stderr)
            status = 1

    if deleted and not REMOVED_RE.search(text):
        print(REMOVED_TEMPLATE.format(files="\n".join("  " + f for f in deleted[:10])),
              file=sys.stderr)
        status = 1

    return status


if __name__ == "__main__":
    sys.exit(main())
