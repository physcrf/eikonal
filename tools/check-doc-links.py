#!/usr/bin/env python3
"""check-doc-links.py --- every relative Markdown link must resolve.

History and archive directories keep their old paths by design and are skipped.
External URLs, absolute paths, and same-page anchors are not checked.
"""

import re
import sys
import urllib.parse
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
SKIP_PARTS = {
    ".git", "archive", "history", "historical-documents", "releases",
    ".test-tmp", "_eikonal-fasl", "_harness-fasl", "_warn-probe",
}
LINK = re.compile(r"\[[^\]]*\]\(([^)\s]+)(?:\s+\"[^\"]*\")?\)")
FENCE = re.compile(r"^\s*(```+|~~~+)")


def main():
    broken = []
    for path in sorted(ROOT.rglob("*.md")):
        if any(part in SKIP_PARTS for part in path.relative_to(ROOT).parts):
            continue
        text = path.read_text(encoding="utf-8", errors="replace")
        in_fence = False
        for lineno, line in enumerate(text.splitlines(), 1):
            if FENCE.match(line):
                in_fence = not in_fence
                continue
            if in_fence:
                continue
            for match in LINK.finditer(line):
                target = match.group(1).strip("<>")
                if target.startswith(("#", "/", "http://", "https://", "mailto:", "tel:")):
                    continue
                target = urllib.parse.unquote(target.split("#", 1)[0])
                if target and not (path.parent / target).exists():
                    broken.append(f"{path.relative_to(ROOT)}:{lineno} -> {target}")
    if broken:
        print("\n".join(broken))
        print(f"DOC-LINKS-FAILED: {len(broken)} broken link(s)")
        return 1
    print("DOC-LINKS-OK")
    return 0


if __name__ == "__main__":
    sys.exit(main())
