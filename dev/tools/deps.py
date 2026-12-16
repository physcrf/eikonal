#!/usr/bin/env python3
"""Read `dev/deps.sexp` without a Lisp reader (V3).

  python3 dev/tools/deps.py commit eikonal.clim
  python3 dev/tools/deps.py sbcl
  python3 dev/tools/deps.py list
  python3 dev/tools/deps.py sexp        # print a shell-friendly `key=value` table

Only the flat shape written above is supported: top-level string fields and a
`:checkouts` list of `(:name ... :commit ... :version ...)` records.  Keeping the
consumer tiny is deliberate -- the file is the source of truth, not this script.
"""
import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parents[2]
DEPS = ROOT / "dev" / "deps.sexp"
CHECKOUT_RE = re.compile(
    r'\(:name\s+"(?P<name>[^"]+)"\s+:commit\s+"(?P<commit>[^"]+)"'
    r'(?:\s+:version\s+"(?P<version>[^"]*)")?\)')


def load(path=DEPS):
    text = path.read_text(encoding="utf-8")
    data = {"checkouts": []}
    for key in ("format", "created", "sbcl", "sdl2", "sdl3", "quicklisp-dist"):
        match = re.search(rf":{key}\s+\"([^\"]*)\"", text)
        if match:
            data[key] = match.group(1)
    for match in CHECKOUT_RE.finditer(text):
        data["checkouts"].append(match.groupdict(default=""))
    return data


def main(argv):
    data = load()
    if not argv or argv[0] in ("list", "sexp"):
        if not argv or argv[0] == "list":
            for row in data["checkouts"]:
                print(f'{row["name"]} {row["commit"]} {row.get("version", "")}'.strip())
        else:
            for key in ("sbcl", "sdl2", "sdl3", "quicklisp-dist"):
                print(f'{key}={data.get(key, "")}')
            for row in data["checkouts"]:
                print(f'{row["name"]}_commit={row["commit"]}')
                print(f'{row["name"]}_version={row.get("version", "")}')
        return 0
    field = argv[0]
    if field in ("sbcl", "sdl2", "sdl3", "quicklisp-dist"):
        print(data.get(field, ""))
        return 0
    if len(argv) < 2:
        print("usage: deps.py {commit|version} <checkout> | sbcl | sdl2 | sdl3 | quicklisp-dist | list | sexp",
              file=sys.stderr)
        return 2
    name = argv[1]
    for row in data["checkouts"]:
        if row["name"] == name:
            print(row.get(field if field != "commit" else "commit", ""))
            return 0
    print(f"unknown checkout {name}", file=sys.stderr)
    return 1


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
