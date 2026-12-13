#!/usr/bin/env python3
"""check-focus-context-writes.py --- FM4 F4.7: context/active/owner/goal 写点棘轮。

静态审计（报告，不是门禁）：只统计产品代码里的直接 setf 写点，探针不算。

  context        (setf (focus-context-* ...))
  active-id      (setf (focus-manager-active-id ...))
  active-path    (setf (focus-manager-active-path ...))
  owner          (setf (frame-focus-owners ...))
  goal           (setf (text-cursor-goal ...))
  chat-focus     (setf (frame-chat-focus ...))

只降不升；F4.7 迁移后重写基线。

基线在 `dev/focus-context-writes.json`。**不要**和 D5 的 `check-focus-writes.py`
共用 `dev/focus-writes.json`：2026-12-13 之前两个脚本写同一路径，后跑的
`--update` 会用自己的 schema 覆盖前一个，导致 `check-focus-writes.py --strict`
读不到 `files` 而崩（不是写点增长）。

Usage: python3 dev/probes/check-focus-context-writes.py [--list] [--strict] [--update]
"""
from __future__ import annotations

import json
import re
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
BASELINE = ROOT / "dev" / "focus-context-writes.json"

PATTERNS = {
    "context": re.compile(r"\(\s*setf\s*\(\s*(?:eikonal\.focus:)?focus-context-[a-z0-9-]+"),
    "active-id": re.compile(r"\(\s*setf\s*\(\s*(?:eikonal\.focus:)?focus-manager-active-id\b"),
    "active-path": re.compile(r"\(\s*setf\s*\(\s*(?:eikonal\.focus:)?focus-manager-active-path\b"),
    "owner": re.compile(r"\(\s*setf\s*\(\s*(?:eikonal\.editor\.surface:)?frame-focus-owners\b"),
    "goal": re.compile(r"\(\s*setf\s*\(\s*(?:eikonal\.focus:)?text-cursor-goal\b"),
    "chat-focus": re.compile(r"\(\s*setf\s*\(\s*(?:eikonal\.editor\.surface:)?frame-chat-focus\b"),
}


def lisp_files() -> list[str]:
    out = subprocess.check_output(
        ["git", "-C", str(ROOT), "ls-files", "-z"], stderr=subprocess.DEVNULL
    )
    return [item for item in out.decode("utf-8").split("\0") if item.endswith(".lisp")]


def scan() -> tuple[dict[str, dict[str, int]], list[str]]:
    by_file: dict[str, dict[str, int]] = {}
    details: list[str] = []
    for relative in lisp_files():
        if relative.startswith("dev/probes/") or relative.startswith("dev/checks/"):
            continue
        path = ROOT / relative
        try:
            text = path.read_text(encoding="utf-8")
        except (UnicodeDecodeError, OSError):
            continue
        for category, pattern in PATTERNS.items():
            for match in pattern.finditer(text):
                line = text.count("\n", 0, match.start()) + 1
                by_file.setdefault(relative, {})
                by_file[relative][category] = by_file[relative].get(category, 0) + 1
                details.append(f"{relative}:{line}: {category}")
    return by_file, details


def totals(by_file: dict[str, dict[str, int]]) -> dict[str, int]:
    result: dict[str, int] = {}
    for categories in by_file.values():
        for category, count in categories.items():
            result[category] = result.get(category, 0) + count
    return result


def main() -> int:
    args = set(sys.argv[1:])
    by_file, details = scan()
    grand_total = sum(sum(c.values()) for c in by_file.values())

    if "--list" in args:
        for detail in sorted(details):
            print(detail)
        for category, count in sorted(totals(by_file).items()):
            print(f"@@@ {category}: {count}")
        print(f"@@@ total: {grand_total}")

    if "--update" in args:
        snapshot = {
            "total": grand_total,
            "by_file": {f: dict(sorted(c.items())) for f, c in sorted(by_file.items())},
            "categories": dict(sorted(totals(by_file).items())),
        }
        BASELINE.write_text(json.dumps(snapshot, ensure_ascii=False, indent=2) + "\n",
                            encoding="utf-8")
        print(f"@@@ wrote {BASELINE.relative_to(ROOT)} (total {grand_total})")
        return 0

    if "--strict" not in args:
        return 0

    if not BASELINE.exists():
        print("@@@ 缺少基线；先跑 --update", file=sys.stderr)
        return 1
    baseline = json.loads(BASELINE.read_text(encoding="utf-8"))
    growth = False
    if grand_total > baseline["total"]:
        print(f"@@@ 失败 context 写点增长：{baseline['total']} -> {grand_total}",
              file=sys.stderr)
        growth = True
    for relative, categories in by_file.items():
        old = baseline["by_file"].get(relative, {})
        for category, count in categories.items():
            if count > old.get(category, 0):
                print(f"@@@ 失败 {relative} {category}: {old.get(category, 0)} -> {count}",
                      file=sys.stderr)
                growth = True
    if not growth:
        print(f"@@@ 通过 context/active/owner/goal 写点未增长（基线 {baseline['total']}）")
    return 1 if growth else 0


if __name__ == "__main__":
    raise SystemExit(main())
