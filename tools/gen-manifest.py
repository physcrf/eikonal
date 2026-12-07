#!/usr/bin/env python3
"""gen-manifest.py --- one generated manifest for E1.

Aggregates facts that used to live in separate documents: the project index
(systems/files), the API counts, the six package manifests, and a documentation
count.  It is *generated*: edit the sources, not this file.

Usage: python3 tools/gen-manifest.py [--check]
"""
from __future__ import annotations

import re
import subprocess
import sys
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
INDEX = ROOT / "documentation" / "project-index.sexp"
API = ROOT / "documentation" / "api-counts.sexp"
OUT = ROOT / "documentation" / "manifest.sexp"
PACKAGES = ("eikonal.math", "eikonal.pdf", "eikonal.latex",
            "eikonal.markdown", "eikonal.eikon", "eikonal.ebib")


def read(path: Path) -> str:
    return path.read_text(encoding="utf-8", errors="replace")


def git_head() -> str:
    return subprocess.run(
        ["git", "-C", str(ROOT), "rev-parse", "--short", "HEAD"],
        capture_output=True, text=True, check=False).stdout.strip() or "unknown"


def released_version() -> str:
    """The highest version with a release note, e.g. 1.0.0.

    Was hardcoded to 0.8.0, so the manifest reported 0.8.0 after the 1.0.0
    release (RF1.4).  Release notes are the only hand-written version source;
    version tuples sort numerically, not lexically.
    """
    notes = []
    for path in (ROOT / "documentation" / "releases").glob("*.md"):
        match = re.fullmatch(r"(\d+(?:\.\d+)*)\.md", path.name)
        if not match:
            continue
        version = tuple(int(part) for part in match.group(1).split("."))
        notes.append((version, match.group(1)))
    return max(notes)[1] if notes else "unknown"


def parse_api() -> dict:
    text = read(API)
    def value(key: str) -> int:
        match = re.search(rf":{key}\s+(\d+)", text)
        return int(match.group(1)) if match else 0
    return {"surface-version": value("surface-version"),
            "exported": value("exported"),
            "stable": value("stable"),
            "experimental": value("experimental"),
            "internal": value("internal")}


def parse_packages() -> list[dict]:
    rows = []
    for name in PACKAGES:
        path = ROOT.parent / name / "eikonal-package.sexp"
        if not path.is_file():
            continue
        text = read(path)
        def value(key: str, default: str = "") -> str:
            match = re.search(rf":{key}\s+(\"[^\"]*\"|-?\d+)", text)
            return match.group(1).strip('"') if match else default
        rows.append({"name": name.split(".")[-1],
                     "version": value("version", "?"),
                     "api-version": int(value("api-version", "0") or 0)})
    return rows


def main() -> int:
    if not INDEX.is_file() or not API.is_file():
        print("missing project-index.sexp or api-counts.sexp; run make index api-counts")
        return 2
    index = read(INDEX)
    systems = len(re.findall(r":NAME\s+", index))
    files = len(re.findall(r":PATH\s+", index))
    docs = len(list((ROOT / "documentation").glob("*.md")))
    api = parse_api()
    packages = parse_packages()
    versions = {row["version"] for row in packages}
    product = versions.pop() if len(versions) == 1 else "mixed"
    package_api = max((row["api-version"] for row in packages), default=0)
    released = released_version()
    lines = [
        "(:format 1",
        f' :generated "{time.strftime("%Y-%m-%dT%H:%M:%S")}"',
        f' :commit "{git_head()}"',
        f' :product-version "{product}"',
        f' :released-version "{released}"',
        f" :package-api {package_api}",
        f" :systems {systems}",
        f" :files {files}",
        f" :documents {docs}",
        " :api ("
        + " ".join(f":{key} {value}" for key, value in api.items())
        + ")",
        " :packages (",
    ]
    for row in packages:
        lines.append(f'   (:name "{row["name"]}" :version "{row["version"]}" '
                     f':api-version {row["api-version"]})')
    lines.append(" ))")
    content = "\n".join(lines) + "\n"

    def stable(text: str) -> str:
        # The timestamp and commit are expected to move; facts are not.
        return "\n".join(line for line in text.splitlines()
                         if not line.startswith((" :generated", " :commit")))

    if "--check" in sys.argv:
        current = read(OUT) if OUT.is_file() else ""
        if stable(current) != stable(content):
            print("manifest drift; run python3 tools/gen-manifest.py")
            return 1
        print("manifest OK")
        return 0
    OUT.write_text(content, encoding="utf-8")
    print(f"wrote {OUT} (systems={systems} files={files} docs={docs} "
          f"api=v{api['surface-version']}/{api['exported']} "
          f"packages={len(packages)})")
    return 0


if __name__ == "__main__":
    sys.exit(main())
