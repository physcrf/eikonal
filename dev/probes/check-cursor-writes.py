#!/usr/bin/env python3
"""check-cursor-writes.py --- FM1.5：view-state-caret / edit:point 直写清单与棘轮。

FM1.5 的硬规则：FM1.3 之后新代码不得再直接写 `view-state-caret` 或 `edit:point`；
旧路径标 `FM1-LEGACY`，清单只降不升。这个脚本只报告，不是门禁（--strict 才非零）。

Usage:
  python3 dev/probes/check-cursor-writes.py [--list] [--strict] [--update]
"""
from __future__ import annotations

import json
import re
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
BASELINE = ROOT / "dev" / "cursor-writes.json"

PATTERNS = [
    ("view-state-caret", re.compile(r"\(setf\s+\(?(?:eikonal\.base:)?view-state-caret\b")),
    ("edit-point", re.compile(r"\(setf\s+\(?edit:point\b")),
    ("move-cursor-to-line", re.compile(r"\bedit:move-cursor-to-line\b")),
]

ALLOWED = {
    # 唯一合法的写入口：session 的 setter、surface 的 set-caret 包装，以及
    # FM1.7.2 的 base 级入口 SET-BUFFER-CARET-LINE-COLUMN（后台 buffer 的
    # point 回退只在这一处）。
    "code/base/document-session-edit.lisp",
    "code/base/document-session.lisp",
    "code/gui/clim-esa/document-surface-caret.lisp",
    "code/gui/clim-esa/document-surface-paint.lisp",
    "code/gui/clim-esa/base/with-current-cursor.lisp",
    # DOCUMENT-CURSOR 的 `EDIT:MOVE-CURSOR-TO-LINE` 方法定义：它就是适配器本身
    # （游标位置的原子写），不是 GUI 的直写调用点。
    "code/buffer/storage/document-cursor.lisp",
    # UC1.4：DOCUMENT-SITE 的 `(setf edit:point)` 是 vendored site 的换绑方法
    # 定义（point = live cursor），不是 caret 的第二写点。
    "code/buffer/storage/document-site.lisp",
}

CATEGORIES = {
    "code/gui/clim-esa/base/with-current-cursor.lisp": "caret-entry",
    "code/buffer/storage/document-cursor.lisp": "cursor-adapter",
    "code/gui/clim-esa/document-surface-caret.lisp": "surface-wrapper",
    "code/gui/clim-esa/document-surface-paint.lisp": "surface-paint",
    "code/gui/clim-esa/isearch-document.lisp": "isearch-legacy",
    "code/gui/clim-esa/isearch.lisp": "isearch-legacy",
    "code/gui/clim-esa/question-focus.lisp": "question",
    "code/gui/clim-esa/gui-events.lisp": "focus-events",
    "code/base/document-session-edit.lisp": "session-core",
    "code/base/document-session.lisp": "session-core",
}


def lisp_files() -> list[str]:
    out = subprocess.check_output(
        ["git", "-C", str(ROOT), "ls-files", "-z"], stderr=subprocess.DEVNULL
    )
    return [item for item in out.decode("utf-8").split("\0") if item.endswith(".lisp")]


def scan():
    by_file: dict[str, dict[str, int]] = {}
    details: list[str] = []
    for relative in lisp_files():
        if relative.startswith("dev/probes/") or relative.startswith("dev/checks/"):
            continue
        if relative in ALLOWED:
            continue
        text = (ROOT / relative).read_text(encoding="utf-8", errors="replace")
        for name, pattern in PATTERNS:
            for match in pattern.finditer(text):
                line = text.count("\n", 0, match.start()) + 1
                category = CATEGORIES.get(relative, "unclassified")
                by_file.setdefault(relative, {})
                by_file[relative][name] = by_file[relative].get(name, 0) + 1
                details.append(f"{relative}:{line}: {name} [{category}]")
    return by_file, details


def main() -> int:
    args = set(sys.argv[1:])
    by_file, details = scan()
    total = sum(sum(c.values()) for c in by_file.values())
    if "--list" in args:
        for detail in details:
            print(detail)
        print(f"@@@ total: {total}")
    if "--update" in args:
        BASELINE.write_text(
            json.dumps(
                {"total": total,
                 "by_file": {f: dict(sorted(c.items())) for f, c in sorted(by_file.items())}},
                ensure_ascii=False, indent=2) + "\n",
            encoding="utf-8")
        print(f"@@@ wrote {BASELINE.relative_to(ROOT)} (total {total})")
        return 0
    if "--strict" not in args:
        return 0
    if not BASELINE.exists():
        print("@@@ 缺少基线；先跑 --update", file=sys.stderr)
        return 1
    baseline = json.loads(BASELINE.read_text(encoding="utf-8"))
    failed = total > baseline["total"]
    unannotated = []
    for relative in by_file:
        text = (ROOT / relative).read_text(encoding="utf-8", errors="replace")
        if "FM1-LEGACY" not in text:
            unannotated.append(relative)
    if unannotated:
        print("@@@ 失败 legacy 文件未标 FM1-LEGACY: " + ", ".join(unannotated),
              file=sys.stderr)
        failed = True
    if failed:
        print(f"@@@ 失败 caret/point 直写增长：{baseline['total']} -> {total}",
              file=sys.stderr)
    for relative, counts in by_file.items():
        old = baseline["by_file"].get(relative, {})
        for name, count in counts.items():
            if count > old.get(name, 0):
                print(f"@@@ 失败 {relative} {name}: {old.get(name, 0)} -> {count}",
                      file=sys.stderr)
                failed = True
    if failed:
        return 1
    print(f"@@@ 通过 caret/point 直写未增长（基线 {baseline['total']}）")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
