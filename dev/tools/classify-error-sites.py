#!/usr/bin/env python3
"""S1: static inventory of swallowed-error sites.

Writes dev/error-sites.sexp.  This is a report, not a gate: categories are
heuristics and the :review list marks the first ten optional-looking GUI sites
for a human pass.  Runtime matching in dev/traces/run.lisp is by file name, so a
context that names the file is enough to suppress the "unclassified" note.

Usage: python3 dev/tools/classify-error-sites.py [--check]
  --check  exit 1 if the file on disk differs from what would be written.
"""
import argparse
import datetime
import pathlib
import re
import subprocess
import sys

ROOT = pathlib.Path(__file__).resolve().parents[2]
OUT = ROOT / "dev" / "error-sites.sexp"

# Files/functions whose swallowed errors are deliberately optional: metadata
# probes, theme/font lookup, autosave, package/help/project introspection.
OPTIONAL_MARKERS = (
    "theme", "autosave", "help", "project", "package", "completion",
    "startup", "font", "metadata", "probe", "os-", "os.lisp", "dired",
    "debug-report", "workspace",
)
BUG_MARKERS = ("eikonal-bug", "invariant")
CALL_WNE = re.compile(r"\(with-noted-errors\b")
CALL_IE = re.compile(r"\(ignore-errors\b")
CALL_OPT = re.compile(r"\([A-Za-z0-9_.-]*:with-optional-value\b")
EXCLUDED_FILES = {"code/conditions/error-policy.lisp"}


def _parse_sexp(text: str, index: int):
    """Minimal sexp reader for finding handler-case forms (no eval)."""
    n = len(text)
    while index < n:
        char = text[index]
        if char.isspace():
            index += 1
        elif char == ";":
            index = text.find("\n", index)
            if index < 0:
                return None, n
        else:
            break
    if index >= n:
        return None, n
    char = text[index]
    if char == "(":
        items = []
        index += 1
        while True:
            while index < n and text[index].isspace():
                index += 1
            if index >= n:
                return items, n
            if text[index] == ")":
                return items, index + 1
            item, index = _parse_sexp(text, index)
            if item is None:
                return items, index
            items.append(item)
    if char == ")":
        return None, index + 1
    if char == '"':
        index += 1
        out = []
        while index < n:
            if text[index] == "\\":
                out.append(text[index:index + 2])
                index += 2
            elif text[index] == '"':
                return ("str", "".join(out)), index + 1
            else:
                out.append(text[index])
                index += 1
        return ("str", "".join(out)), n
    start = index
    while index < n and not text[index].isspace() and text[index] not in "()":
        index += 1
    return text[start:index], index


def _symbol(node):
    return isinstance(node, str) and not node.startswith('"')


def _walk_handlers(node, out):
    if not isinstance(node, list) or not node:
        return
    head = node[0]
    if _symbol(head) and head.lower() == "handler-case":
        for clause in node[1:]:
            if not isinstance(clause, list) or len(clause) < 2:
                continue
            body = clause[2:]
            if body == ["nil"]:
                out.append(True)
                return
    for child in node:
        if isinstance(child, list):
            _walk_handlers(child, out)


def handler_case_nil_lines(text: str):
    """Line numbers of handler-case forms with a handler body that is just NIL."""
    lines = []
    index = 0
    n = len(text)
    while True:
        found = text.find("(handler-case", index)
        if found < 0:
            break
        form, _ = _parse_sexp(text, found)
        out = []
        _walk_handlers(form, out)
        if out:
            lines.append(text.count("\n", 0, found) + 1)
        index = found + len("(handler-case")
    return sorted(set(lines))


def category_for(path: str, line_text: str) -> tuple[str, str]:
    hay = (path + " " + line_text).lower()
    if any(marker in hay for marker in BUG_MARKERS):
        return ":bug", "call site mentions a bug/invariant"
    if any(marker in hay for marker in OPTIONAL_MARKERS):
        return ":optional", "metadata/probe/UI lookup; absence is a valid answer"
    return ":unknown", "not classified yet; look at the site"


def tracked_lisp():
    out = subprocess.check_output(["git", "-C", str(ROOT), "ls-files", "-z"],
                                  stderr=subprocess.DEVNULL)
    return [item for item in out.decode("utf-8").split("\0")
            if item.endswith(".lisp") and item not in EXCLUDED_FILES]


def main() -> int:
    sites = []
    optional_seen = 0
    for rel in tracked_lisp():
        path = ROOT / rel
        content = path.read_text(errors="replace")
        file_lines = content.splitlines()
        for number, text in enumerate(file_lines, 1):
            kinds = []
            if CALL_WNE.search(text):
                kinds.append("with-noted-errors")
            if CALL_IE.search(text):
                kinds.append("ignore-errors")
            if CALL_OPT.search(text):
                kinds.append("with-optional-value")
            for kind in kinds:
                category, reason = category_for(rel, text)
                entry = {
                    "file": rel,
                    "line": number,
                    "kind": kind,
                    "category": category,
                    "reason": reason,
                }
                if kind == "ignore-errors":
                    window = " ".join(file_lines[max(0, number - 2):number])
                    if "swallow-ok" in window:
                        entry["swallow_ok"] = True
                sites.append(entry)

    for rel in tracked_lisp():
        path = ROOT / rel
        text = path.read_text(errors="replace")
        file_lines = text.splitlines()
        for line in handler_case_nil_lines(text):
            category, reason = category_for(rel, file_lines[line - 1])
            sites.append({"file": rel, "line": line, "kind": "handler-case-nil",
                          "category": category,
                          "reason": "handler clause returns NIL"})

    # Mark one site in each of the ten GUI files with the most optional sites:
    # the human pass starts where the density is highest, not at file A.
    counts = {}
    for site in sites:
        if site["category"] == ":optional" and "/gui/" in site["file"]:
            counts[site["file"]] = counts.get(site["file"], 0) + 1
    top = [name for name, _ in sorted(counts.items(), key=lambda kv: (-kv[1], kv[0]))[:10]]
    marked = set()
    for site in sites:
        if site["file"] in top and site["file"] not in marked:
            site["review"] = True
            marked.add(site["file"])

    lines = [
        ";;; S1 static inventory (generated by dev/tools/classify-error-sites.py;",
        ";;; not a gate).  Categories are heuristics; :review marks ten optional-",
        ";;; looking GUI sites for a human pass.",
        f"(:generated-at \"{datetime.date.today().isoformat()}\"",
        f" :count {len(sites)}",
        " :sites (",
    ]
    for entry in sites:
        parts = [f':file "{entry["file"]}"',
                 f':line {entry["line"]}',
                 f':kind "{entry["kind"]}"',
                 f':category {entry["category"]}',
                 f':reason "{entry["reason"]}"']
        if entry.get("swallow_ok"):
            parts.append(":swallow-ok t")
        if entry.get("review"):
            parts.append(":review t")
        lines.append("  (" + " ".join(parts) + ")")
    lines.append("))")
    content = "\n".join(lines) + "\n"

    if "--check" in sys.argv:
        return 0 if OUT.exists() and OUT.read_text() == content else 1
    OUT.write_text(content)
    optional = sum(1 for site in sites if site["category"] == ":optional")
    unknown = sum(1 for site in sites if site["category"] == ":unknown")
    print(f"error-sites: {len(sites)} sites, optional={optional}, unknown={unknown}"
          f" -> {OUT.relative_to(ROOT)}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
