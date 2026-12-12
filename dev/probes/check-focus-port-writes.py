#!/usr/bin/env python3
"""check-focus-port-writes.py --- 谁在直接写 port-keyboard-input-focus？

FM1.6 的口径：binding 实现之外不应再有新的直接写点。现在还有 ask-pane/M-x 的
历史路径和“编辑区尚未成为 binding”的过渡写点；这个脚本把它们列清楚并做棘轮，
只降不升（报告，不是门禁）。

Usage:
  python3 dev/probes/check-focus-port-writes.py [--list] [--strict] [--update]

--strict 与 dev/focus-port-writes.json 比较，任何文件/类别增长都 exit 1；
--update 在故意减少之后重写基线。
"""
from __future__ import annotations

import json
import re
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
BASELINE = ROOT / "dev" / "focus-port-writes.json"

# `(setf (eikonal.clim:port-keyboard-input-focus port) ...)` / `(setf (clim:...)`
# / 不带包前缀的写法。
PATTERN = re.compile(
    r"\(\s*setf\s*\(\s*(?:eikonal\.clim:|clim:)?port-keyboard-input-focus\b"
)

# 允许/预期的写点。BINDING 是 FM1 的合法实现；LEGACY 是还没迁完的路径，
# 只允许减少。
CATEGORIES = {
    "code/gui/clim-esa/question-focus.lisp": "binding",
    "code/gui/clim-esa/isearch.lisp": "binding",
    "code/gui/clim-esa/gui-layout.lisp": "binding",
    "code/gui/clim-esa/gui-events.lisp": "os-focus-restore",
    "code/gui/clim-esa/document-surface-hit-test.lisp": "legacy-or-transitional",
    "code/smex/smex.lisp": "binding",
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
        # 探针里的 setf 是模拟操作，不算产品写点。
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
            f"@@@ 失败 port-focus 写点增长：{baseline['total']} -> {grand_total}",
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
    print(f"@@@ 通过 port-focus 写点未增长（基线 {baseline['total']}）")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
