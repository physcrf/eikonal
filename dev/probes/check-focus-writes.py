#!/usr/bin/env python3
"""check-focus-writes.py --- where does the GUI write focus/layout state directly?

D5 wants one entry (`CHAT-LAYOUT-INTENT`) for focus/visibility changes.  Until the
bypasses are gone, this lists them: report-only, no gate, so the number can be
watched down instead of guessed.

Usage: python3 dev/probes/check-focus-writes.py [--list] [--strict] [--update]

--strict compares against dev/focus-writes.json and exits 1 on growth; --update
rewrites that baseline after a deliberate reduction (D5 P4 ratchet).
"""
from __future__ import annotations

import json
import re
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
BASELINE = ROOT / "dev" / "focus-writes.json"
PATTERNS = {
    "focus-target": re.compile(r"\(setf \(focus-target\s"),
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


def snapshot(rows: list[tuple[str, int, dict[str, int]]]) -> dict:
    totals = {name: 0 for name in PATTERNS}
    for _, _, counts in rows:
        for name, count in counts.items():
            totals[name] += count
    return {
        "format": 1,
        "total": sum(totals.values()),
        "by_kind": totals,
        "files": {path: total for path, total, _ in rows},
    }


def main() -> int:
    show_sites = "--list" in sys.argv
    strict = "--strict" in sys.argv
    update = "--update" in sys.argv
    rows: list[tuple[str, int, dict[str, int]]] = []
    totals = {name: 0 for name in PATTERNS}
    for path in lisp_files():
        source = ROOT / path
        # git ls-files 仍列出工作区已删、未暂存的文件；跳过缺失文件，
        # 与 check-focus-port-writes.py / check-focus-binding-legacy.py 一致。
        if not source.is_file():
            continue
        text = source.read_text(encoding="utf-8", errors="replace")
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

    current = snapshot(rows)
    if update:
        BASELINE.write_text(json.dumps(current, indent=2, sort_keys=True) + "\n",
                            encoding="utf-8")
        print(f"baseline written: {BASELINE}")
        return 0
    if strict:
        if not BASELINE.exists():
            print(f"missing baseline {BASELINE}; run --update")
            return 1
        baseline = json.loads(BASELINE.read_text(encoding="utf-8"))
        if current["total"] > baseline["total"]:
            print(f"FAIL focus/layout writes grew: {baseline['total']} -> {current['total']}")
            return 1
        for path, count in current["files"].items():
            if count > baseline["files"].get(path, 0):
                print(f"FAIL {path}: {baseline['files'].get(path, 0)} -> {count}")
                return 1
        print(f"focus-writes OK: {current['total']} (baseline {baseline['total']})")
    return 0


if __name__ == "__main__":
    sys.exit(main())
