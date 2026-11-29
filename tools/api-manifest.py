#!/usr/bin/env python3
"""Generate the `eikonal.api` export list and stability layers from one source.

`code/api/api-manifest.sexp` is the single hand-written source: it carries the
symbols and their `:stable` / `:experimental` / `:internal` layers.  Two Lisp
files are generated from it:

  code/api/packages.lisp   the `:export` clause
  code/api/surface.lisp    the `*api-surface*` table

    python3 tools/api-manifest.py --check       # compare manifest and code
    python3 tools/api-manifest.py --write       # regenerate both blocks
    python3 tools/api-manifest.py --bootstrap   # one-off: manifest from surface.lisp

`--check` is a pure text check (no Lisp image).  It is a manual tool now; the
daily gate does not run it.  Exit codes: 0 ok, 1 mismatch, 2 usage/parse error.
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

LAYERS = ("stable", "experimental", "internal")

EXPORT_HEADER = (
    "   ;; Generated from code/api/api-manifest.sexp by "
    "tools/api-manifest.py --write.\n"
    "   ;; Do not edit this block by hand; edit the manifest and regenerate.\n"
    "   ;; Stability layers live in the same manifest; docstrings live in "
    "code/api/surface.lisp.\n"
)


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
    return [token.group(1).upper()
            for token in re.finditer(r"#:([^\s()]+)", body)]


def surface_layers(text: str) -> dict[str, list[str]]:
    clean = strip_comments_and_strings(text)
    match = re.search(r"\(defparameter\s+\*api-surface\*", clean)
    if not match:
        raise ValueError("no *api-surface* defparameter in surface.lisp")
    quote = clean.index("'", match.end())
    open_ = clean.index("(", quote)
    open_, close = balanced_region(clean, open_)
    body = text[open_: close + 1]
    layers: dict[str, list[str]] = {}
    for layer in LAYERS:
        marker = f"(:{layer}"
        at = body.find(marker)
        if at < 0:
            raise ValueError(f"layer :{layer} not found in *api-surface*")
        lo, hi = balanced_region(body, at)
        names = [m.group(0) for m in re.finditer(
            r"[+*A-Z][A-Z0-9*+/<>=!?._-]*", body[lo + len(marker):hi])]
        layers[layer] = names
    return layers


def read_manifest(path: Path) -> dict[str, list[str]]:
    text = path.read_text(encoding="utf-8")
    clean = strip_comments_and_strings(text)
    fmt = re.search(r":format\s+(\d+)", clean)
    if fmt and fmt.group(1) != "2":
        raise ValueError(f"unsupported manifest format {fmt.group(1)}")
    layers: dict[str, list[str]] = {}
    for layer in LAYERS:
        match = re.search(rf":{layer}\s*\(", clean)
        if not match:
            raise ValueError(f"manifest has no :{layer} list")
        open_ = clean.index("(", match.end() - 1)
        open_, close = balanced_region(clean, open_)
        body = text[open_ + 1: close]
        names = [token.upper() for token in
                 re.findall(r"[^\s()]+", strip_comments_and_strings(body))]
        layers[layer] = names
    return layers


def manifest_symbols(layers: dict[str, list[str]]) -> list[str]:
    seen: set[str] = set()
    symbols: list[str] = []
    for layer in LAYERS:
        for name in layers[layer]:
            if name in seen:
                raise ValueError(f"duplicate symbol in manifest: {name}")
            seen.add(name)
            symbols.append(name)
    return symbols


def render_manifest(layers: dict[str, list[str]]) -> str:
    lines = [
        ";;; eikonal.api 的导出与分层（v2）。",
        ";;;",
        ";;; 这个文件是 eikonal.api 导出面与 :stable/:experimental/:internal 的",
        ";;; 唯一手写来源：",
        ";;;   python3 tools/api-manifest.py --write    # 重写两个生成块",
        ";;;   python3 tools/api-manifest.py --check    # 手动核对",
        ";;;",
        ";;; code/api/packages.lisp 的 :export 与 code/api/surface.lisp 的",
        ";;; *api-surface* 都由 --write 生成，不要手改。",
        "",
        "(:format 2",
    ]
    for layer in LAYERS:
        lines.append(f" :{layer}")
        lines.append(" (")
        lines.extend(f"  {name.lower()}" for name in layers[layer])
        lines.append("  )")
    lines.append(" )")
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
    return head + "\n".join(block) + tail


def render_surface_table(layers: dict[str, list[str]]) -> str:
    lines = ["((:stable"]
    for layer in LAYERS:
        if layer != "stable":
            lines.append(f"    (:{layer}")
        names = layers[layer]
        for index in range(0, len(names), 4):
            lines.append("     " + " ".join(names[index:index + 4]))
        # Close the layer on the last symbol line; a lone ')' line violates the
        # project's style rule.  The final layer also closes the outer list.
        lines[-1] += ")"
    lines[-1] += ")"
    return "\n".join(lines)


def render_surface(text: str, layers: dict[str, list[str]]) -> str:
    clean = strip_comments_and_strings(text)
    match = re.search(r"\(defparameter\s+\*api-surface\*", clean)
    if not match:
        raise ValueError("no *api-surface* defparameter in surface.lisp")
    quote = clean.index("'", match.end())
    open_ = clean.index("(", quote)
    open_, close = balanced_region(clean, open_)
    return text[:open_] + render_surface_table(layers) + text[close + 1:]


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
        surface_text = surface.read_text(encoding="utf-8")
        surface_table = surface_layers(surface_text)
        current = export_symbols(packages.read_text(encoding="utf-8"))
    except (OSError, ValueError) as error:
        print(f"api-manifest: {error}", file=sys.stderr)
        return 2

    if args.bootstrap:
        manifest.write_text(render_manifest(surface_table), encoding="utf-8")
        print(f"api-manifest: wrote {manifest.relative_to(ROOT)} "
              f"(from surface.lisp; {sum(len(v) for v in surface_table.values())} symbols)")
        return 0

    try:
        layers = read_manifest(manifest)
        declared = manifest_symbols(layers)
    except (OSError, ValueError) as error:
        print(f"api-manifest: {error}", file=sys.stderr)
        return 2

    if args.write:
        packages.write_text(render_packages(
            packages.read_text(encoding="utf-8"), declared), encoding="utf-8")
        surface.write_text(render_surface(surface_text, layers), encoding="utf-8")
        print(f"api-manifest: regenerated :export and *api-surface* "
              f"({len(declared)} symbols: "
              + ", ".join(f"{layer}={len(layers[layer])}" for layer in LAYERS)
              + ")")
        return 0

    problems: list[str] = []

    def diff(left: list[str], right: list[str]) -> tuple[list[str], list[str]]:
        left_set, right_set = set(left), set(right)
        return (sorted(left_set - right_set), sorted(right_set - left_set))

    if set(declared) != set(current):
        missing, extra = diff(current, declared)
        if missing:
            problems.append(f"manifest 缺 {len(missing)} 个：{missing[:8]}")
        if extra:
            problems.append(f"manifest 多 {len(extra)} 个：{extra[:8]}")
    for layer in LAYERS:
        if set(layers[layer]) != set(surface_table[layer]):
            missing, extra = diff(surface_table[layer], layers[layer])
            if missing:
                problems.append(f"{layer} 表缺 {len(missing)} 个：{missing[:8]}")
            if extra:
                problems.append(f"{layer} 表多 {len(extra)} 个：{extra[:8]}")
        if len(set(layers[layer])) != len(layers[layer]):
            problems.append(f"manifest 的 {layer} 层有重复符号")

    if problems:
        print("api-manifest: FAILED")
        for problem in problems:
            print(f"  - {problem}")
        return 1

    print(f"api-manifest: OK ({len(declared)} exports; "
          + " ".join(f"{layer}={len(layers[layer])}" for layer in LAYERS)
          + ")")
    return 0


if __name__ == "__main__":
    raise SystemExit(main(sys.argv[1:]))
