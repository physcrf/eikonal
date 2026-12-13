#!/usr/bin/env python3
"""check-doc-links.py --- 当前文档的相对链接与任务路径检查（按需探针）。

不是门禁：只报告当前文档里的相对 Markdown 链接是否指向存在的文件，以及是否还在
引用已经移进 `documentation/archive/` 的任务页路径。归档/历史包不检查（包内链接
解包后才有效），`CHANGELOG.md` 只查链接、不查任务路径（它是历史记录）。

扫描面：根 README / AGENTS / CHANGELOG、`documentation/`（不含 archive/history）
与 `dev/` 下的 Markdown。2026-12-13 起把 `dev/**/*.md` 也纳入，避免探针/调试文档
里的相对链接悄悄失效。

用法：
  python3 dev/probes/check-doc-links.py
  python3 dev/probes/check-doc-links.py --list
"""
from __future__ import annotations

import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
SCAN = [Path("README.md"), Path("AGENTS.md"), Path("CHANGELOG.md")]
SCAN += [p for p in Path("documentation").rglob("*.md")
         if "archive" not in p.parts and "history" not in p.parts]
SCAN += [p for p in Path("dev").rglob("*.md")]
LINK = re.compile(r"\]\(([^)\s]+)(?:\s+\"[^\"]*\")?\)")
TASK_REF = re.compile(r"tasks/((?:bugs/)?[0-9A-Za-z][\w.-]*\.md)")


def line_of(text: str, index: int) -> int:
    return text.count("\n", 0, index) + 1


def task_ref_exists(path: Path, name: str) -> bool:
    candidates = [
        path.parent / "tasks" / name,
        ROOT / "documentation" / "tasks" / name,
        ROOT / "tasks" / name,
        ROOT / name,
    ]
    return any(candidate.exists() for candidate in candidates)


def check_file(path: Path) -> list[tuple[str, str]]:
    problems: list[tuple[str, str]] = []
    text = path.read_text(encoding="utf-8", errors="replace")
    for match in LINK.finditer(text):
        target = match.group(1)
        if target.startswith(("http://", "https://", "mailto:", "#")):
            continue
        target = target.split("#", 1)[0]
        if not target:
            continue
        resolved = (path.parent / target).resolve()
        if not resolved.exists():
            problems.append((f"{path}:{line_of(text, match.start())}",
                             f"missing link: {target}"))
    if path.name != "CHANGELOG.md":
        for match in TASK_REF.finditer(text):
            name = match.group(1)
            if "..." in name:
                continue
            if not task_ref_exists(path, name):
                problems.append((f"{path}:{line_of(text, match.start())}",
                                 f"stale task path: {match.group(0)}"))
    return problems


def main() -> int:
    all_problems: list[tuple[str, str]] = []
    for path in SCAN:
        if path.exists():
            all_problems.extend(check_file(path))
    if "--list" in sys.argv[1:]:
        for where, problem in all_problems:
            print(f"{where}: {problem}")
    if all_problems:
        print(f"@@@ 文档链接/归档引用检查：失败 {len(all_problems)} 项", file=sys.stderr)
        return 1
    print(f"@@@ 文档链接/归档引用检查：通过（扫描 {len(SCAN)} 份当前文档）")
    return 0


if __name__ == "__main__":
    sys.exit(main())
