#!/usr/bin/env python3
"""check-focus-rederive.py --- 谁在从 current-window / present-window 二次推导焦点？

FM1.6 的静态口径：命令路径不得用 `current-window`/`present-window` 再推一次焦点，
焦点应从 binding 派生。现在还有框架定义/回退/ESA 命令等历史用法；这个脚本列清楚
并做棘轮，只降不升（报告，不是门禁）。

Usage:
  python3 dev/probes/check-focus-rederive.py [--list] [--strict] [--update]
"""
from __future__ import annotations

import json
import re
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
BASELINE = ROOT / "dev" / "focus-rederive.json"

PATTERN = re.compile(r"eikonal\.clim\.esa\.frame:(?:present-window|current-window)\b")

CATEGORIES = {
    # 框架自身的协议定义。
    "code/gui/clim-esa/gui-frame.lisp": "framework-definition",
    # 找不到焦点时的回退路径。
    "code/gui/clim-esa/buffer-switch.lisp": "fallback",
    "code/gui/clim-esa/document-surface.lisp": "fallback",
    # ESA 命令/工具，仍按窗口而不是焦点。
    "code/gui/clim-esa/base/motion-table.lisp": "esa-command",
    "code/gui/clim-esa/base/global-command-table.lisp": "esa-command",
    "code/gui/clim-esa/base/with-current-cursor.lisp": "esa-command",
    # 还没有收进 binding 的交互面。
    "code/gui/clim-esa/help-commands.lisp": "legacy-command",
    "code/gui/clim-esa/completion.lisp": "completion",
    "code/gui/clim-esa/completion-hooks.lisp": "completion",
    "code/gui/clim-esa/isearch.lisp": "isearch",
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
        for match in PATTERN.finditer(text):
            line = text.count("\n", 0, match.start()) + 1
            category = CATEGORIES.get(relative, "unexpected")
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
        for detail in details:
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
        BASELINE.write_text(
            json.dumps(snapshot, ensure_ascii=False, indent=2) + "\n",
            encoding="utf-8",
        )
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
        print(
            f"@@@ 失败 current-window/present-window 二次推导增长："
            f"{baseline['total']} -> {grand_total}",
            file=sys.stderr,
        )
        growth = True
    for relative, categories in by_file.items():
        old = baseline["by_file"].get(relative, {})
        for category, count in categories.items():
            if count > old.get(category, 0):
                print(
                    f"@@@ 失败 {relative} {category}: {old.get(category, 0)} -> {count}",
                    file=sys.stderr,
                )
                growth = True
    if growth:
        return 1
    print(f"@@@ 通过 二次推导未增长（基线 {baseline['total']}）")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
