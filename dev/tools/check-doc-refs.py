#!/usr/bin/env python3
"""Check that documentation references point at real files.

  python3 dev/tools/check-doc-refs.py

Scans source, scripts, the Makefile and the current docs for literal
`documentation/...` paths and for relative Markdown links in
`documentation/*.md`.  Runtime-created paths (anything with a `<...>`
placeholder whose parent directory exists) are allowed.  This is a probe, not
a commit gate; the point is to keep a restored doc set from immediately
rotting into dead links again.
"""
import pathlib
import re
import sys
import urllib.parse

ROOT = pathlib.Path(__file__).resolve().parents[2]
SKIP_PARTS = {".git", ".scratch", "_eikonal-fasl", "dist", "_eikonal-fasl"}
SCAN_SUFFIXES = {".lisp", ".asd", ".sh", ".py", ".md", ".sexp", ".txt"}
DOCS = ROOT / "documentation"
PATH_RE = re.compile(r"(?<![A-Za-z0-9_./-])documentation/[A-Za-z0-9_./<>-]+")
LINK_RE = re.compile(r"!?\[[^\]]*\]\(([^)\s]+)(?:\s+\"[^\"]*\")?\)")
SELF = pathlib.Path(__file__).resolve()


def candidates():
    seen = set()
    for directory in ("code", "dev", "tools", "documentation"):
        base = ROOT / directory
        if base.is_dir():
            for path in base.rglob("*"):
                if (path.is_file() and path.suffix in SCAN_SUFFIXES
                        and not (set(path.parts) & SKIP_PARTS)
                        and path.resolve() != SELF):
                    seen.add(path)
    for name in ("README.md", "Makefile", ".gitattributes", "run.sh", "run.lisp"):
        path = ROOT / name
        if path.is_file():
            seen.add(path)
    return sorted(seen)


def literal_reference_ok(token):
    token = token.rstrip("/.,;:)`")
    target = ROOT / token
    if target.exists():
        return True
    if "<" in token or "*" in token:
        return target.parent.exists()
    return False


def main():
    failures = []
    for path in candidates():
        try:
            text = path.read_text(encoding="utf-8", errors="replace")
        except OSError:
            continue
        for line_number, line in enumerate(text.splitlines(), 1):
            for match in PATH_RE.finditer(line):
                token = match.group(0)
                if not literal_reference_ok(token):
                    failures.append((path, line_number, token))
        if path.suffix == ".md":
            for line_number, line in enumerate(text.splitlines(), 1):
                for match in LINK_RE.finditer(line):
                    target = match.group(1)
                    if target.startswith(("http://", "https://", "mailto:", "#")):
                        continue
                    target = target.split("#", 1)[0].split("?", 1)[0]
                    if not target:
                        continue
                    resolved = (path.parent / urllib.parse.unquote(target)).resolve()
                    if not resolved.exists():
                        failures.append((path, line_number, target))
    for path, line_number, token in failures:
        print(f"{path.relative_to(ROOT)}:{line_number}: missing doc reference: {token}")
    print(f"@@@ 文档引用检查：扫描 {len(candidates())} 个文件，失败 {len(failures)} 项")
    if failures:
        print("@@@ DOC-REFS-FAILED")
        return 1
    print("@@@ DOC-REFS-OK")
    return 0


if __name__ == "__main__":
    sys.exit(main())
