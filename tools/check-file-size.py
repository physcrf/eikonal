#!/usr/bin/env python3
"""File-size ratchet for `code/**.lisp` (LF1 Phase 5).

Rules (see documentation/tasks/LF1-large-file-split.md §8):

1. `tools/file-size-allowlist.txt` lists every file that is currently over the
   limits (or is a known exception), with its `max-lines max-defs`.
2. Files in the allowlist may not exceed those caps.  Caps only go down.
3. A file *not* in the allowlist must stay at or below 800 lines and 25
   top-level definitions.
4. `code/api/packages.lisp` is an export table: its `max-defs` is fixed at 0.

Definition count follows §1: column-0 `(defun|defmethod|defgeneric|defmacro|
defclass|defstruct|define-*)`; `defvar`/`defparameter` and indented local
definitions do not count.

The allowlist is intentionally data, not code: after a split, lower the entry
(or remove it when the file drops under both limits) in the same commit.

Usage:
  python3 tools/check-file-size.py          # gate: nonzero on violation
  python3 tools/check-file-size.py --list   # print measured sizes
"""
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
CODE = ROOT / "code"
ALLOWLIST = ROOT / "tools" / "file-size-allowlist.txt"
LINE_LIMIT = 800
DEF_LIMIT = 25
DEF_RE = re.compile(
    r"^\((defun|defmethod|defgeneric|defmacro|defclass|defstruct|define-)")


def measure(path):
    text = path.read_text(encoding="utf-8", errors="replace")
    lines = len(text.splitlines())
    defs = sum(1 for line in text.splitlines() if DEF_RE.match(line))
    return lines, defs


def load_allowlist():
    allowed = {}
    for number, raw in enumerate(ALLOWLIST.read_text(encoding="utf-8").splitlines(), 1):
        line = raw.strip()
        if not line or line.startswith("#"):
            continue
        parts = line.split()
        if len(parts) != 3:
            raise SystemExit(f"{ALLOWLIST}:{number}: expected `path max-lines max-defs`")
        path, max_lines, max_defs = parts
        try:
            allowed[path] = (int(max_lines), int(max_defs))
        except ValueError:
            raise SystemExit(f"{ALLOWLIST}:{number}: max-lines/max-defs must be integers")
    return allowed


def main():
    files = sorted(CODE.rglob("*.lisp"))
    if "--list" in sys.argv:
        for path in files:
            lines, defs = measure(path)
            if lines > LINE_LIMIT or defs > DEF_LIMIT:
                print(f"{lines:5d} {defs:4d} {path.relative_to(ROOT).as_posix()}")
        return 0

    allowed = load_allowlist()
    problems = []
    seen = set()
    for path in files:
        rel = path.relative_to(ROOT).as_posix()
        lines, defs = measure(path)
        if rel in allowed:
            seen.add(rel)
            max_lines, max_defs = allowed[rel]
            if lines > max_lines:
                problems.append(
                    f"{rel}: {lines} lines > allowlist {max_lines}（只减不增）")
            if defs > max_defs:
                problems.append(
                    f"{rel}: {defs} defs > allowlist {max_defs}（只减不增）")
        else:
            if lines > LINE_LIMIT:
                problems.append(
                    f"{rel}: {lines} lines > {LINE_LIMIT} and not in allowlist")
            if defs > DEF_LIMIT:
                problems.append(
                    f"{rel}: {defs} defs > {DEF_LIMIT} and not in allowlist")
    for rel in sorted(set(allowed) - seen):
        problems.append(f"{rel}: allowlisted but no longer exists（删掉这一行）")

    if problems:
        print("file-size ratchet: FAIL", file=sys.stderr)
        for problem in problems:
            print(f"  {problem}", file=sys.stderr)
        print(f"allowlist: {ALLOWLIST.relative_to(ROOT)}", file=sys.stderr)
        return 1
    print(f"file-size ratchet: OK（{len(files)} 个文件，{len(allowed)} 条 allowlist）")
    return 0


if __name__ == "__main__":
    sys.exit(main())
