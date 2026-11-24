#!/usr/bin/env python3
"""File-size ratchet for `code/**.lisp` (LF1 Phase 5).

Rules (LF1 已归档；现行规则见 tools/file-size-allowlist.txt 的头注释与
documentation/archive/README.md 里的 LF1 条目):

1. `tools/file-size-allowlist.txt` lists every file that is currently over the
   limits (or is a known exception), with its `max-lines max-defs`.
2. Files in the allowlist may not exceed those caps.  Caps only go down, and
   new entries are not allowed: the allowlist is compared with `--base`
   (default `HEAD`).
3. A file *not* in the allowlist must stay at or below 800 lines and 25
   top-level definitions.
4. `code/api/packages.lisp` is an export table: its `max-defs` is fixed at 0.

Definition count follows §1: column-0 `(defun|defmethod|defgeneric|defmacro|
defclass|defstruct|define-*)`; `defvar`/`defparameter` and indented local
definitions do not count.

The allowlist is intentionally data, not code: after a split, lower the entry
(or remove it when the file drops under both limits) in the same commit.

Usage:
  python3 tools/check-file-size.py             # gate: nonzero on violation
  python3 tools/check-file-size.py --list      # print measured sizes
  python3 tools/check-file-size.py --no-base   # skip the monotonic check
  python3 tools/check-file-size.py --base REV  # compare against REV
"""
import re
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
CODE = ROOT / "code"
ALLOWLIST = ROOT / "tools" / "file-size-allowlist.txt"
LINE_LIMIT = 800
DEF_LIMIT = 25
DEF_RE = re.compile(
    r"^\((defun|defmethod|defgeneric|defmacro|defclass|defstruct|define-)")

# A defpackage export table cannot be split without duplicating the package;
# these files may be added to the allowlist as one-time known exceptions.
PACKAGE_EXPORT_TABLES = {
    "code/api/packages.lisp",
    "code/api/editor/packages.lisp",
    "code/base/packages.lisp",
}


def measure(path):
    text = path.read_text(encoding="utf-8", errors="replace")
    lines = len(text.splitlines())
    defs = sum(1 for line in text.splitlines() if DEF_RE.match(line))
    return lines, defs


def parse_allowlist(text, source):
    allowed = {}
    for number, raw in enumerate(text.splitlines(), 1):
        line = raw.strip()
        if not line or line.startswith("#"):
            continue
        parts = line.split()
        if len(parts) != 3:
            raise SystemExit(f"{source}:{number}: expected `path max-lines max-defs`")
        path, max_lines, max_defs = parts
        try:
            allowed[path] = (int(max_lines), int(max_defs))
        except ValueError:
            raise SystemExit(f"{source}:{number}: max-lines/max-defs must be integers")
    return allowed


def load_allowlist():
    return parse_allowlist(ALLOWLIST.read_text(encoding="utf-8"), str(ALLOWLIST))


def load_base_allowlist(rev):
    """The allowlist at REV, or None when there is no such file/revision."""
    try:
        result = subprocess.run(
            ["git", "-C", str(ROOT), "show", f"{rev}:tools/file-size-allowlist.txt"],
            capture_output=True, text=True, check=False)
    except OSError:
        return None
    if result.returncode != 0:
        return None
    return parse_allowlist(result.stdout, f"{rev}:tools/file-size-allowlist.txt")


def main():
    argv = sys.argv[1:]
    files = sorted(CODE.rglob("*.lisp"))
    if "--list" in argv:
        for path in files:
            lines, defs = measure(path)
            if lines > LINE_LIMIT or defs > DEF_LIMIT:
                print(f"{lines:5d} {defs:4d} {path.relative_to(ROOT).as_posix()}")
        return 0

    base_rev = "HEAD"
    if "--no-base" in argv:
        base_rev = None
    if "--base" in argv:
        index = argv.index("--base")
        if index + 1 >= len(argv):
            raise SystemExit("--base needs a git revision")
        base_rev = argv[index + 1]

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

    if base_rev:
        base = load_base_allowlist(base_rev)
        if base is not None:
            for rel, (base_lines, base_defs) in base.items():
                if rel not in allowed:
                    continue          # removed is always fine
                max_lines, max_defs = allowed[rel]
                if max_lines > base_lines:
                    problems.append(
                        f"{rel}: allowlist max-lines {max_lines} > {base_rev} 的 "
                        f"{base_lines}（上限只能下调）")
                if max_defs > base_defs:
                    problems.append(
                        f"{rel}: allowlist max-defs {max_defs} > {base_rev} 的 "
                        f"{base_defs}（上限只能下调）")
            for rel in sorted(set(allowed) - set(base)):
                if rel in PACKAGE_EXPORT_TABLES and allowed[rel][1] == 0:
                    continue
                problems.append(
                    f"{rel}: 新增 allowlist 条目（只能删除或下调既有条目）")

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
