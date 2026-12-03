#!/usr/bin/env python3
"""check-focus-writes.py --- where does the GUI write focus/layout state directly?

D5 wants one entry (`CHAT-LAYOUT-INTENT`) for focus/visibility changes.  Until the
bypasses are gone, this lists them: report-only, no gate, so the number can be
watched down instead of guessed.

Usage: python3 dev/probes/check-focus-writes.py [--list]
"""
from __future__ import annotations

import re
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
PATTERNS = {
    "focus-target": re.compile(r"\(setf \(focus-target\b"),
    "chat-input-active": re.compile(r"\(setf \(chat-input-active\b"),
    "editor-visible": re.compile(r"\(setf \(frame-editor-visible-p\b"),
    "chat-visible": re.compile(r"\(setf \(frame-chat-visible-p\b"),
    "help-full-window": re.compile(r"\(setf \(frame-help-full-window-p\b"),
}


def lisp_files() -> list[str]:
    out = subprocess.check_output(
        ["git", "-C", str(ROOT), "ls-files", "-z"], stderr=subprocess.DEVNULL
    )
    return [item for item in out.decode("utf-8").split("\0") if item.endswith(".lisp")]


def main() -> int:
    show_sites = "--list" in sys.argv
    rows: list[tuple[str, int, dict[str, int]]] = []
    totals = {name: 0 for name in PATTERNS}
    for path in lisp_files():
        text = (ROOT / path).read_text(encoding="utf-8", errors="replace")
        counts = {name: len(pattern.findall(text)) for name, pattern in PATTERNS.items()}
        if sum(counts.values()):
            rows.append((path, sum(counts.values()), counts))
            for name, count in counts.items():
                totals[name] += count
    rows.sort(key=lambda row: (-row[1], row[0]))
    for path, total, counts in rows:
        detail = " ".join(f"{name}={count}" for name, count in counts.items() if count)
        print(f"{total:3d}  {path:52} {detail}")
    print()
    print(f"direct focus/layout writes: {sum(totals.values())} "
          f"({', '.join(f'{name}={count}' for name, count in totals.items())})")
    if show_sites:
        for path, _, _ in rows:
            for number, line in enumerate(
                    (ROOT / path).read_text(encoding="utf-8").splitlines(), 1):
                if any(pattern.search(line) for pattern in PATTERNS.values()):
                    print(f"{path}:{number}: {line.strip()}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
