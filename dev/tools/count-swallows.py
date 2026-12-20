#!/usr/bin/env python3
"""Show how many `ignore-errors` sites in code/ carry a reason.

A reason may be on the same line (`... ignore-errors ... ; swallow-ok: why`) or
on the line immediately before the `ignore-errors` line.  `swallow-ok` means
the point is approved; `swallow-debt` means it is a known debt that still
needs a handler-case/restart or an author decision.  Manual probe, not a gate;
the count is information for the LQ1.1 triage, not a build failure.

    python3 dev/tools/count-swallows.py [--list] [--debt-list]
"""
from __future__ import annotations

import pathlib
import sys

ROOT = pathlib.Path(__file__).resolve().parents[2]
CODE = ROOT / "code"


def main() -> int:
    show = "--list" in sys.argv[1:]
    show_debt = "--debt-list" in sys.argv[1:]
    total = 0
    approved = 0
    debt = 0
    rows = []
    debt_rows = []
    for path in sorted(CODE.rglob("*.lisp")):
        if "test" in path.parts or "_eikonal-fasl" in path.parts:
            continue
        lines = path.read_text(errors="replace").splitlines()
        for index, line in enumerate(lines):
            if "ignore-errors" not in line:
                continue
            # A comment that merely mentions the operator is not a swallow site.
            if line.lstrip().startswith(";"):
                continue
            total += 1
            previous = lines[index - 1] if index else ""
            if "swallow-ok" in line or "swallow-ok" in previous:
                approved += 1
            elif "swallow-debt" in line or "swallow-debt" in previous:
                debt += 1
                debt_rows.append(f"{path.relative_to(ROOT)}:{index + 1}")
            else:
                rows.append(f"{path.relative_to(ROOT)}:{index + 1}")
    print(f"SWALLOWS total={total} approved={approved} debt={debt} "
          f"unannotated={total-approved-debt}")
    if show:
        print("\n".join(rows))
    if show_debt:
        print("\n".join(debt_rows))
    return 0


if __name__ == "__main__":
    sys.exit(main())
