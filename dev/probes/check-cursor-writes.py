#!/usr/bin/env python3
"""Static probe: navigation must not write the caret/point directly.

The only caret writer is DOCUMENT-SURFACE-APPLY-CARET (GUI) / SESSION-SET-CARET
(session).  This probe scans the GUI tree and fails if a *navigation* file writes
VIEW-STATE-CARET or calls %SESSION-NOTE-CARET directly.  It is a reporting
probe, not a gate: run it after touching motion code.

    python3 dev/probes/check-cursor-writes.py
"""

from pathlib import Path
import re
import sys

ROOT = Path(__file__).resolve().parents[2]
GUI = ROOT / "code" / "gui" / "clim-esa"

# Files that are allowed to write the caret for non-navigation reasons (setter,
# restore after repaint/focus, undo/redo, edit commit).  Keep this list short and
# explain each entry in the comment.
ALLOWED = {
    "document-surface-caret.lisp",      # the setter itself
    "document-surface-paint.lisp",      # restore caret after repaint
    "focus-target.lisp",                # focus switch sync
    "main-surface.lisp",                # install session snapshot
    "document-editor-commands.lisp",    # caret after edit/kill
    "editor-edit-apply.lisp",           # edit operation commit
    "windows-ops.lisp",                 # clone pane view state
    "document-editor.lisp",             # session switch snapshot
    "chat-transcript-follow.lisp",      # transcript follow (not document nav)
}

# Navigation files we care about most.  A direct write here is a regression.
NAVIGATION = {
    "dired.lisp",
    "chat-list-fold.lisp",
    "document-surface-motion.lisp",
    "document-surface-motion-core.lisp",
    "document-surface-repaint.lisp",
    "document-surface-command-table.lisp",
    "document-surface-goto.lisp",
    "document-surface-paging.lisp",
    "document-surface-path-motion.lisp",
    "word-motion.lisp",
}

PATTERNS = [
    re.compile(r"\(\s*setf\s*\(\s*(?:base:)?view-state-caret"),
    re.compile(r"%session-note-caret"),
]

def main() -> int:
    hits = []
    for path in sorted(GUI.rglob("*.lisp")):
        text = path.read_text(encoding="utf-8", errors="replace")
        for lineno, line in enumerate(text.splitlines(), 1):
            if any(p.search(line) for p in PATTERNS):
                hits.append((path.name, lineno, line.strip()))
    bad = [h for h in hits if h[0] in NAVIGATION]
    print(f"@@@ cursor-write 扫描：{len(hits)} 处直接写 caret；导航文件里 {len(bad)} 处")
    for name, lineno, line in hits:
        mark = "NAV" if name in NAVIGATION else "allowed"
        print(f"  [{mark}] {name}:{lineno}: {line}")
    return 1 if bad else 0

if __name__ == "__main__":
    sys.exit(main())
