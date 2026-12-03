#!/usr/bin/env python3
"""check-thread-sites.py --- inventory of thread/process creation sites.

B5 needs to know what a supervisor would have to own before anything is killed.
Report-only: lists where this checkout creates threads or processes and the names
it gives them.

Usage: python3 dev/probes/check-thread-sites.py
"""
from __future__ import annotations

import re
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
CREATE = re.compile(r"\b(?:bt:make-thread|bordeaux-threads:make-thread|make-process|make-thread)\b")
NAME = re.compile(r":name\s+\"([^\"]+)\"")


def lisp_files() -> list[str]:
    out = subprocess.check_output(
        ["git", "-C", str(ROOT), "ls-files", "-z"], stderr=subprocess.DEVNULL
    )
    return [item for item in out.decode("utf-8").split("\0") if item.endswith(".lisp")]


def main() -> int:
    rows = []
    for path in lisp_files():
        text = (ROOT / path).read_text(encoding="utf-8", errors="replace")
        hits = CREATE.findall(text)
        if not hits:
            continue
        names = sorted(set(NAME.findall(text)))
        rows.append((path, len(hits), names))
    rows.sort(key=lambda row: (-row[1], row[0]))
    for path, count, names in rows:
        print(f"{count:3d}  {path:55} {', '.join(names)}")
    print()
    print(f"thread/process creation sites: {sum(row[1] for row in rows)} "
          f"in {len(rows)} files")
    return 0


if __name__ == "__main__":
    sys.exit(main())
