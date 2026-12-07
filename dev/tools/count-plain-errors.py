#!/usr/bin/env python3
"""ER2.4 ratchet: count bare `(error "…")` sites in the model layer.

Model-layer failures should be typed conditions; this probe counts the remaining
plain string errors in code/document, code/buffer, code/base and code/page, so a
change can say whether the number went up or down.  It is a manual probe, not a
gate: red is information.

    python3 dev/tools/count-plain-errors.py
"""
from __future__ import annotations

import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parents[2]
DIRS = ("code/document", "code/buffer", "code/base", "code/page")
PATTERN = re.compile(r'\(error\s+"')

def main() -> int:
    total = 0
    rows = []
    for directory in DIRS:
        for path in sorted((ROOT / directory).rglob("*.lisp")):
            if "test" in path.parts:
                continue
            count = 0
            for number, line in enumerate(path.read_text(errors="replace").splitlines(), 1):
                stripped = line.lstrip()
                if stripped.startswith(";"):
                    continue
                # A string error may be split after the opening quote; the
                # pattern requires the quote on the same line as `error`.
                if PATTERN.search(line):
                    count += 1
                    rows.append((str(path.relative_to(ROOT)), number))
            total += count
    for path, number in rows:
        print(f"{path}:{number}")
    print(f"PLAIN-ERRORS count={total} dirs={','.join(DIRS)}")
    return 0

if __name__ == "__main__":
    sys.exit(main())
