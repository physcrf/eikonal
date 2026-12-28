#!/usr/bin/env python3
"""Show how many `ignore-errors` sites in code/ carry a reason.

A reason may be on the same line (`... ignore-errors ... ; swallow-ok: why`) or
on the line immediately before the `ignore-errors` line.  `swallow-ok` means
the point is approved; `swallow-debt` means it is a known debt that still
needs a handler-case/restart or an author decision.  Manual probe, not a gate;
the count is information for the LQ1.1 triage, not a build failure.

Production and test code are reported separately: paths with a `test` or
`tests` directory component are test scope.  The production line keeps the
historical `SWALLOWS` name so existing humans/scripts can still read it.

    python3 dev/tools/count-swallows.py [--list] [--debt-list]
                                        [--test-list] [--test-debt-list]
"""
from __future__ import annotations

import pathlib
import sys

ROOT = pathlib.Path(__file__).resolve().parents[2]
CODE = ROOT / "code"


def main() -> int:
    show = "--list" in sys.argv[1:]
    show_debt = "--debt-list" in sys.argv[1:]
    show_test = "--test-list" in sys.argv[1:]
    show_test_debt = "--test-debt-list" in sys.argv[1:]
    counts = {"production": [0, 0, 0], "tests": [0, 0, 0]}
    rows = {"production": [], "tests": []}
    debt_rows = {"production": [], "tests": []}
    for path in sorted(CODE.rglob("*.lisp")):
        if "_eikonal-fasl" in path.parts:
            continue
        scope = ("tests" if any(part in ("test", "tests") for part in path.parts)
                 else "production")
        lines = path.read_text(errors="replace").splitlines()
        for index, line in enumerate(lines):
            if "ignore-errors" not in line:
                continue
            # A comment that merely mentions the operator is not a swallow site.
            if line.lstrip().startswith(";"):
                continue
            counts[scope][0] += 1
            previous = lines[index - 1] if index else ""
            if "swallow-ok" in line or "swallow-ok" in previous:
                counts[scope][1] += 1
            elif "swallow-debt" in line or "swallow-debt" in previous:
                counts[scope][2] += 1
                debt_rows[scope].append(f"{path.relative_to(ROOT)}:{index + 1}")
            else:
                rows[scope].append(f"{path.relative_to(ROOT)}:{index + 1}")
    for scope, label in (("production", "SWALLOWS"), ("tests", "TESTS")):
        total, approved, debt = counts[scope]
        print(f"{label} total={total} approved={approved} debt={debt} "
              f"unannotated={total-approved-debt}")
    if show:
        print("\n".join(rows["production"]))
    if show_debt:
        print("\n".join(debt_rows["production"]))
    if show_test:
        print("\n".join(rows["tests"]))
    if show_test_debt:
        print("\n".join(debt_rows["tests"]))
    return 0


if __name__ == "__main__":
    sys.exit(main())
