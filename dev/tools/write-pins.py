#!/usr/bin/env python3
"""Rewrite `dev/deps.sexp` from the three checkouts' current HEADs (SD1).

    python3 dev/tools/write-pins.py            # write dev/deps.sexp
    python3 dev/tools/write-pins.py --dry-run  # print the would-be file

The pin is the reproducible run combination: a fresh checkout built from
`dev/deps.sexp` should see the same clim/harness image tools the author sees.
It is updated by hand on purpose (no hook, no gate); this script only makes the
manual edit less error-prone by keeping the existing format and versions.
"""
import argparse
import datetime
import pathlib
import re
import subprocess
import sys

ROOT = pathlib.Path(__file__).resolve().parents[2]
CHECKOUTS = [
    ("eikonal", ROOT),
    ("eikonal.clim", ROOT.parent / "eikonal.clim"),
    ("eikonal.harness", ROOT.parent / "eikonal.harness"),
]

HEADER = """\
;;; 三仓 + 工具链的当前 pin（V3）。人工更新；check-compatibility 只报告。
;;; EIKONAL_EIKONAL_COMMIT 等环境变量可覆盖单个值（fresh-checkout 用）。
"""


def git(path, *args):
    return subprocess.run(
        ["git", "-C", str(path), *args],
        check=False, capture_output=True, text=True,
    ).stdout.strip()


def existing_versions(deps_path):
    """Keep :version from the current file; the pin script is not a version bump."""
    versions = {}
    if not deps_path.exists():
        return versions
    text = deps_path.read_text(encoding="utf-8")
    for line in text.splitlines():
        for name, _ in CHECKOUTS:
            match = re.search(
                rf'\(:name\s+"{re.escape(name)}".*?:version\s+"([^"]*)"', line)
            if match:
                versions[name] = match.group(1)
    return versions


def read_field(deps_path, field):
    if not deps_path.exists():
        return ""
    for line in deps_path.read_text(encoding="utf-8").splitlines():
        stripped = line.strip()
        if stripped.startswith(f":{field}"):
            parts = stripped.split('"')
            if len(parts) >= 3:
                return parts[1]
    return ""


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--dry-run", action="store_true",
                        help="print the new file instead of writing it")
    args = parser.parse_args()

    deps_path = ROOT / "dev/deps.sexp"
    versions = existing_versions(deps_path)
    rows = []
    problems = []
    for name, path in CHECKOUTS:
        head = git(path, "rev-parse", "--short", "HEAD")
        if not head:
            problems.append(f"{name}: not a git checkout at {path}")
            head = "missing"
        dirty = bool(git(path, "status", "--porcelain"))
        if dirty:
            problems.append(f"{name}: uncommitted changes; pin records HEAD only")
        rows.append((name, head, versions.get(name, "")))

    created = datetime.date.today().isoformat()
    lines = [
        HEADER.rstrip("\n"),
        f'(:format {read_field(deps_path, "format") or "1"}',
        f' :created "{created}"',
        f' :sbcl "{read_field(deps_path, "sbcl")}"',
        f' :sdl2 "{read_field(deps_path, "sdl2")}"',
        f' :sdl3 "{read_field(deps_path, "sdl3")}"',
        f' :quicklisp-dist "{read_field(deps_path, "quicklisp-dist")}"',
        " :checkouts",
        "  ("
        + "\n   ".join(
            f'(:name "{name}" :commit "{head}" :version "{version}")'
            for name, head, version in rows
        )
        + "))",
        "",
    ]
    text = "\n".join(lines)

    for problem in problems:
        print(f"@@@ warning: {problem}", file=sys.stderr)
    if args.dry_run:
        print(text, end="")
        return 0

    deps_path.write_text(text, encoding="utf-8")
    print(f"@@@ wrote {deps_path.relative_to(ROOT)} ({created}):")
    for name, head, version in rows:
        print(f"@@@   {name} {head} {version}".rstrip())
    return 0


if __name__ == "__main__":
    sys.exit(main())
