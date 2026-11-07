#!/usr/bin/env python3
"""Generate and check `eikonal.api`'s export table (Cut 3c).

`code/api/api-manifest.sexp` is the declarative source for the 493 symbols the
package exports.  `code/api/packages.lisp` carries the generated `:export`
clause; `code/api/surface.lisp` carries the stability layers and docstrings.

    python3 tools/api-manifest.py --check       # gate: manifest == code
    python3 tools/api-manifest.py --write       # regenerate the :export clause
    python3 tools/api-manifest.py --bootstrap   # one-off: manifest from code

`--check` is a pure text check: it does not load Lisp.  The loaded-image
counterpart lives in `dev/audits/check-api-surface.lisp`, which re-checks the
same manifest against `do-external-symbols` and `*api-surface*`.

Exit codes: 0 ok, 1 mismatch, 2 usage/parse error.
"""

from __future__ import annotations

import argparse
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
PACKAGES = ROOT / "code" / "api" / "packages.lisp"
SURFACE = ROOT / "code" / "api" / "surface.lisp"
MANIFEST = ROOT / "code" / "api" / "api-manifest.sexp"

EXPORT_HEADER = (
    "   ;; Generated from code/api/api-manifest.sexp by "
    "tools/api-manifest.py --write.\n"
    "   ;; Do not edit this block by hand; edit the manifest and regenerate.\n"
    "   ;; Stability layers and docstrings live in code/api/surface.lisp.\n"
)

TOKEN = re.compile(r"[#:]*([+*A-Z][A-Z0-9*+/<>=!?._-]*)")


def strip_comments_and_strings(text: str) -> str:
    """Replace comments and string contents with spaces, preserving offsets."""
    out = []
    in_string = False
    escaped = False
    i = 0
    while i < len(text):
        char = text[i]
        if escaped:
            out.append(" ")
            escaped = False
        elif in_string and char == "\\":
            out.append(" ")
            escaped = True
        elif char == '"':
            in_string = not in_string
            out.append(" ")
        elif in_string:
            out.append(" " if char != "\n" else "\n")
        elif char == ";":
            while i < len(text) and text[i] != "\n":
                out.append(" ")
                i += 1
            continue
        else:
            out.append(char)
        i += 1
    return "".join(out)


def balanced_region(text: str, start: int) -> tuple[int, int]:
    """Return (open, close) offsets of the list beginning at `start`."""
    if text[start] != "(":
        raise ValueError(f"expected '(' at {start}")
    depth = 0
    for index in range(start, len(text)):
        char = text[index]
        if char == "(":
            depth += 1
        elif char == ")":
            depth -= 1
            if depth == 0:
                return start, index
    raise ValueError("unbalanced parens")


def export_symbols(text: str) -> list[str]:
    clean = strip_comments_and_strings(text)
    match = re.search(r"\(:export\b", clean)
    if not match:
        raise ValueError("no (:export ...) clause in packages.lisp")
    open_, close = balanced_region(clean, match.start())
    body = text[open_ + len("(:export"):close]
    names = []
    for token in re.finditer(r"#:([^\s()]+)", body):
        names.append(token.group(1).upper())
    return names


def surface_exports(text: str) -> list[str]:
    """Symbols exported by `(export '(...) :eikonal.api)` at load time."""
    clean = strip_comments_and_strings(text)
    names = []
    for match in re.finditer(r"\(export\s+'\(", clean):
        open_ = clean.index("(", match.end() - 1)
        open_, close = balanced_region(clean, open_)
        names.extend(t.upper() for t in
                     re.findall(r"[+*A-Za-z][A-Za-z0-9*+/<>=!?._-]*",
                                strip_comments_and_strings(text[open_ + 1:close])))
    return names


def surface_layers(text: str) -> dict[str, list[str]]:
    clean = strip_comments_and_strings(text)
    match = re.search(r"\(defparameter\s+\*api-surface\*", clean)
    if not match:
        raise ValueError("no *api-surface* defparameter in surface.lisp")
    open_ = clean.index("(", match.end())
    open_, close = balanced_region(clean, open_)
    body = text[open_: close + 1]
    layers: dict[str, list[str]] = {}
    for layer in ("stable", "experimental", "internal"):
        marker = f"(:{layer}"
        at = body.find(marker)
        if at < 0:
            raise ValueError(f"layer :{layer} not found")
        lo, hi = balanced_region(body, at)
        names = [m.group(0) for m in re.finditer(r"[+*A-Z][A-Z0-9*+/<>=!?._-]*",
                                                 body[lo + len(marker):hi])]
        layers[layer] = names
    return layers


def read_manifest(path: Path) -> list[str]:
    text = path.read_text(encoding="utf-8")
    clean = strip_comments_and_strings(text)
    match = re.search(r":exports\s*\(", clean)
    if not match:
        raise ValueError("manifest has no :exports list")
    open_ = clean.index("(", match.end() - 1)
    open_, close = balanced_region(clean, open_)
    body = text[open_ + 1: close]
    return [t.upper() for t in re.findall(r"[^\s()]+", strip_comments_and_strings(body))]


def render_manifest(symbols: list[str]) -> str:
    lines = [
        ";;; eikonal.api 的导出清单（Cut 3c）。",
        ";;;",
        ";;; 这个文件是 eikonal.api 导出面的唯一手写来源：",
        ";;;   python3 tools/api-manifest.py --write    # 重写 packages.lisp 的 :export",
        ";;;   python3 tools/api-manifest.py --check    # 门禁：manifest == 代码",
        ";;;",
        ";;; 分层与文档字符串仍在 code/api/surface.lisp；门禁要求两边一致。",
        "",
        "(:format 1",
        " :exports",
        " (",
    ]
    lines.extend(f"  {name.lower()}" for name in symbols)
    lines.append("  ))")
    lines.append("")
    return "\n".join(lines)


def render_packages(text: str, symbols: list[str]) -> str:
    clean = strip_comments_and_strings(text)
    match = re.search(r"\(:export\b", clean)
    if not match:
        raise ValueError("no (:export ...) clause in packages.lisp")
    open_, close = balanced_region(clean, match.start())
    head = text[: match.start()].rstrip(" ")
    tail = text[close + 1:]
    block = ["  (:export", EXPORT_HEADER.rstrip("\n")]
    block.extend(f"   #:{name.lower()}" for name in symbols)
    block.append("   )")
    rendered = "\n".join(block)
    # `tail` starts with the `)` that closes DEFPACKAGE.
    return head + rendered + tail


def load_paths(args: argparse.Namespace) -> tuple[Path, Path, Path]:
    return (Path(args.packages), Path(args.surface), Path(args.manifest))


def main(argv: list[str]) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check", action="store_true")
    parser.add_argument("--write", action="store_true")
    parser.add_argument("--bootstrap", action="store_true")
    parser.add_argument("--packages", default=str(PACKAGES))
    parser.add_argument("--surface", default=str(SURFACE))
    parser.add_argument("--manifest", default=str(MANIFEST))
    args = parser.parse_args(argv)

    packages, surface, manifest = load_paths(args)
    try:
        current = export_symbols(packages.read_text(encoding="utf-8"))
        surface_text = surface.read_text(encoding="utf-8")
        current += surface_exports(surface_text)
        layers = surface_layers(surface_text)
    except (OSError, ValueError) as error:
        print(f"api-manifest: {error}", file=sys.stderr)
        return 2

    listed = [name for layer in ("stable", "experimental", "internal")
              for name in layers[layer]]

    if args.bootstrap:
        manifest.write_text(render_manifest(current), encoding="utf-8")
        print(f"api-manifest: wrote {manifest.relative_to(ROOT)} "
              f"({len(current)} exports)")
        return 0

    try:
        declared = read_manifest(manifest)
    except (OSError, ValueError) as error:
        print(f"api-manifest: {error}", file=sys.stderr)
        return 2

    if args.write:
        packages.write_text(render_packages(
            packages.read_text(encoding="utf-8"), declared), encoding="utf-8")
        print(f"api-manifest: regenerated the :export clause ({len(declared)} symbols)")
        return 0

    problems = []

    def diff(left: list[str], right: list[str]) -> tuple[list[str], list[str]]:
        left_set, right_set = set(left), set(right)
        return (sorted(left_set - right_set), sorted(right_set - left_set))

    if len(declared) != len(set(declared)):
        duplicates = sorted({name for name in declared if declared.count(name) > 1})
        problems.append(f"manifest 有重复符号：{duplicates[:8]}")
    if set(declared) != set(current):
        missing, extra = diff(current, declared)
        if missing:
            problems.append(f"manifest 缺 {len(missing)} 个：{missing[:8]}")
        if extra:
            problems.append(f"manifest 多 {len(extra)} 个：{extra[:8]}")
    if set(current) != set(listed):
        missing, extra = diff(listed, current)
        if missing:
            problems.append(f"surface.lisp 缺 {len(missing)} 个：{missing[:8]}")
        if extra:
            problems.append(f"surface.lisp 多 {len(extra)} 个：{extra[:8]}")
    if len(current) != len(listed):
        problems.append(f"导出 {len(current)} 个，分层表 {len(listed)} 个")
    if len(set(listed)) != len(listed):
        problems.append("surface.lisp 有重复归类")

    if problems:
        print("api-manifest: FAILED")
        for problem in problems:
            print(f"  - {problem}")
        return 1

    print(f"api-manifest: OK ({len(declared)} exports; "
          f"stable={len(layers['stable'])} "
          f"experimental={len(layers['experimental'])} "
          f"internal={len(layers['internal'])})")
    return 0


if __name__ == "__main__":
    raise SystemExit(main(sys.argv[1:]))
