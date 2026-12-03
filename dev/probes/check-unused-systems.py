#!/usr/bin/env python3
"""check-unused-systems.py --- systems nobody depends on (E7 report).

Reads documentation/project-index.sexp, builds the reverse dependency graph, and
lists systems with zero dependents that are not obvious entry points.  Report-only:
a system can be a deliberate entry (tests, themes, tools) without dependents.

Usage: python3 dev/probes/check-unused-systems.py
"""
from __future__ import annotations

import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
INDEX = ROOT / "documentation" / "project-index.sexp"

ENTRY = {
    "eikonal.editor",
    "eikonal.editor.api",
    "eikonal.eikon",
    "eikonal.ebib",
    "eikonal.latex",
    "eikonal.markdown",
    "eikonal.math",
    "eikonal.pdf",
}


def main() -> int:
    text = INDEX.read_text(encoding="utf-8", errors="replace")
    entries = []
    for block in re.split(r"\(\:NAME ", text)[1:]:
        name = re.match(r'"([^"]+)"', block)
        deps = re.search(r":DEPS \(([^()]*)\)", block)
        if not name:
            continue
        entries.append((name.group(1),
                        re.findall(r'"([^"]+)"', deps.group(1)) if deps else []))
    reverse = {name: set() for name, _ in entries}
    for name, deps in entries:
        for dep in deps:
            reverse.setdefault(dep, set()).add(name)
    unused = sorted(name for name, users in reverse.items()
                    if not users and name not in ENTRY and not name.endswith("/tests"))
    print(f"systems: {len(entries)}; no-dependent systems: {len(unused)}")
    for name in unused:
        print(name)
    return 0


if __name__ == "__main__":
    sys.exit(main())
