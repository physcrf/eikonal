#!/usr/bin/env python3
"""check-compatibility.py --- compare COMPATIBILITY.md baselines with HEADs.

The compatibility table is hand-verified, so it can drift silently.  This probe
reads each `eikonal*/` row's baseline commit and prints the sibling checkout's
current HEAD plus how many commits separate them.  It reports only: it never
fails, because a newer HEAD is normal until the matrix is re-verified.
"""
from __future__ import annotations

import re
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
TABLE = ROOT / "COMPATIBILITY.md"
ROW = re.compile(r"\|\s*`(eikonal(?:\.clim|\.harness)?)/`.*?`([0-9a-f]{7,40})`")


def git(repo: Path, *args: str) -> tuple[int, str]:
    proc = subprocess.run(["git", "-C", str(repo), *args],
                          capture_output=True, text=True)
    return proc.returncode, proc.stdout.strip()


def main() -> int:
    if not TABLE.exists():
        print(f"missing {TABLE}")
        return 0
    rows = ROW.findall(TABLE.read_text(encoding="utf-8"))
    if not rows:
        print("no eikonal*/ baseline rows found")
        return 0
    print(f"{'checkout':16} {'baseline':10} {'HEAD':10} state")
    for name, baseline in rows:
        repo = ROOT.parent / name
        if not repo.is_dir():
            print(f"{name:16} {baseline:10} {'-':10} missing checkout")
            continue
        code, head = git(repo, "rev-parse", "--short", "HEAD")
        if code != 0:
            print(f"{name:16} {baseline:10} {'?':10} not a git checkout")
            continue
        code, _ = git(repo, "cat-file", "-e", baseline)
        if code != 0:
            print(f"{name:16} {baseline:10} {head:10} baseline unknown here")
            continue
        code, ahead = git(repo, "rev-list", "--count", f"{baseline}..HEAD")
        state = "same" if head.startswith(baseline) or baseline.startswith(head) else f"DRIFT (+{ahead or '?'} commits)"
        print(f"{name:16} {baseline:10} {head:10} {state}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
