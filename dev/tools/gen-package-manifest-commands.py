#!/usr/bin/env python3
"""gen-package-manifest-commands.py --- keep `:commands` in package manifests honest.

The package runtime uses `:commands` at unload time: `retire-package` removes
each listed command symbol from the command tables.  The field is therefore not
diagnostic; a missing entry leaks a command into the image after unload, and an
entry that names a plain function is a silent no-op.  It has to match the
commands the package actually defines.

This tool derives the list from the source of each archived package checkout
(locations in `dev/package-locations.tsv`; ebib lives under eikonal.knowledge)
and either reports a drift (`--check`, default) or rewrites the manifest
(`--write`).  It recognises the three definition macros the runtime uses:
`define-user-command`, `define-internal-command`, and `define-command`.

    dev/tools/gen-package-manifest-commands.py           # report drift only
    dev/tools/gen-package-manifest-commands.py --write   # rewrite manifests
"""
from __future__ import annotations

import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
WORKSPACE = ROOT.parent
LOCATIONS = ROOT / "dev" / "package-locations.tsv"
COMMAND = re.compile(
    r"\((?:[\w.-]+:)?define-(?:user-command|internal-command|command)(?![-\w])\s+"
    r"\(?([a-zA-Z0-9*+!?<>=/_-]+)")
# Loom defines one macro that expands NAME into NAME, NAME-INSERT, NAME-SHOW.
LOOM_OPERATION = re.compile(
    r"\(define-loom-operation-commands\s+([a-zA-Z0-9*+!?<>=/_-]+)")
SKIP_DIRS = {"tests", "dist", "_test-state", "_test-tmp", "_fasl", ".git"}


def archived_locations() -> list[tuple[str, Path]]:
    """(name, directory) for the archive/installable packages, in table order."""
    packages: list[tuple[str, Path]] = []
    for raw in LOCATIONS.read_text(encoding="utf-8").splitlines():
        if not raw.strip() or raw.startswith("#"):
            continue
        fields = raw.split("\t")
        if len(fields) < 3:
            raise SystemExit(f"bad line in {LOCATIONS}: {raw!r}")
        name, relative, role = fields[:3]
        if role == "archive":
            packages.append((name, WORKSPACE / relative))
    return packages


def source_commands(package_dir: Path) -> list[str]:
    names: set[str] = set()
    for path in package_dir.rglob("*.lisp"):
        if not path.is_file() or any(part in SKIP_DIRS for part in path.parts):
            continue
        text = path.read_text(encoding="utf-8", errors="ignore")
        names.update(COMMAND.findall(text))
        for base in LOOM_OPERATION.findall(text):
            names.update((base, f"{base}-insert", f"{base}-show"))
    return sorted(names)


def _top_level_end(text: str) -> tuple[int, int]:
    """The (start, end) offsets of the manifest's single top-level list."""
    depth = 0
    start = -1
    in_string = False
    escaped = False
    comment = False
    for index, char in enumerate(text):
        if comment:
            if char == "\n":
                comment = False
            continue
        if in_string:
            if escaped:
                escaped = False
            elif char == "\\":
                escaped = True
            elif char == '"':
                in_string = False
            continue
        if char == ";":
            comment = True
        elif char == '"':
            in_string = True
        elif char == "(":
            if depth == 0:
                start = index
            depth += 1
        elif char == ")":
            depth -= 1
            if depth == 0 and start >= 0:
                return start, index
    raise SystemExit("manifest has no closed top-level list")


def _commands_block(body: str) -> tuple[int, int, list[str]] | None:
    """(keyword start, block end offset, names) for the :commands value."""
    match = re.search(r":commands\s*\(", body)
    if not match:
        return None
    open_index = match.end() - 1
    depth = 0
    for index in range(open_index, len(body)):
        if body[index] == "(":
            depth += 1
        elif body[index] == ")":
            depth -= 1
            if depth == 0:
                names = re.findall(r"[a-zA-Z0-9*+!?<>=/_-]+", body[open_index + 1:index])
                return match.start(), index + 1, sorted(set(names))
    raise SystemExit("unbalanced :commands list")


def manifest_commands(package_dir: Path) -> list[str] | None:
    path = package_dir / "eikonal-package.sexp"
    body = path.read_text(encoding="utf-8")
    found = _commands_block(body)
    return found[2] if found else None


def rewrite(package_dir: Path, names: list[str]) -> None:
    path = package_dir / "eikonal-package.sexp"
    text = path.read_text(encoding="utf-8")
    block = ":commands ()\n" if not names else (
        ":commands (" + names[0] + "\n" +
        "\n".join("            " + name for name in names[1:]) + ")\n")
    existing = _commands_block(text)
    if existing:
        start, end, _ = existing
        text = text[:start] + block.rstrip("\n") + text[end:]
    else:
        open_index, close_index = _top_level_end(text)
        prefix = text[:close_index].rstrip()
        text = prefix + "\n " + block.rstrip("\n") + "\n" + text[close_index:]
    path.write_text(text, encoding="utf-8")


def main() -> int:
    write = "--write" in sys.argv[1:]
    failures = 0
    for name, package_dir in archived_locations():
        if not package_dir.is_dir():
            print(f"{name:9} SKIP (checkout absent: {package_dir})")
            continue
        source = source_commands(package_dir)
        manifest = manifest_commands(package_dir)
        if manifest is None:
            print(f"{name:9} no :commands field ({len(source)} commands in source)")
            failures += 1
            if write:
                rewrite(package_dir, source)
                print(f"{name:9} added {len(source)} commands")
            continue
        missing = [item for item in source if item not in manifest]
        extra = [item for item in manifest if item not in source]
        if missing or extra:
            failures += 1
            print(f"{name:9} missing={missing} extra={extra}")
            if write:
                rewrite(package_dir, source)
                print(f"{name:9} rewrote to {len(source)} commands")
        else:
            print(f"{name:9} ok ({len(source)} commands)")
    return 1 if (failures and not write) else 0


if __name__ == "__main__":
    sys.exit(main())
