#!/usr/bin/env python3
"""Package-surface ratchet: exports / :use / local nicknames only go down.

Why: eikonal.api's 80-symbol tiers are a shop window; the real plugin surface is
eikonal.editor.api (387 exports) plus eikonal.base (454) and
eikonal.editor.base's local nicknames.  This script records those counts so a
change cannot silently grow the boundary again.  It is deliberately manual
(seconds, no image): `make check` stays about behavior.

    python3 tools/package-boundary.py
    python3 tools/package-boundary.py --write   # only lowers/removes entries

The baseline is tools/package-boundary-baseline.txt.  It is a ratchet, not a
compatibility promise: if an export is genuinely needed, add it and explain the
boundary change in the commit; do not raise the baseline to hide it.
"""
import argparse
import re
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
PACKAGE_FILES = sorted((ROOT / "code").rglob("packages.lisp"))
BASELINE = ROOT / "tools" / "package-boundary-baseline.txt"

DEFPACKAGE = re.compile(r"defpackage\s+#:([^\s()]+)")
CLAUSE = re.compile(r"\((:[a-z-]+)")


def clause_bodies(chunk, tag):
    """Yield the body of every `(TAG ...)` clause in CHUNK."""
    for match in re.finditer(r"\(" + re.escape(tag) + r"\b", chunk):
        body = chunk[match.end():]
        next_clause = body.find("(:")
        yield body if next_clause < 0 else body[:next_clause]


def count_symbols(chunk, tag, exclude=()):
    return sum(len([symbol for symbol in re.findall(r"#:([^\s()]+)", body)
                    if symbol not in exclude])
               for body in clause_bodies(chunk, tag))


def count_nicknames(chunk):
    total = 0
    for body in clause_bodies(chunk, ":local-nicknames"):
        total += len(re.findall(r"#:[^\s()]+\s+#:[^\s()]+", body))
    return total


def count_imports(chunk):
    """Symbols imported from other packages (the package designator excluded)."""
    total = 0
    for body in clause_bodies(chunk, ":import-from"):
        symbols = re.findall(r"#:([^\s()]+)", body)
        total += max(0, len(symbols) - 1)
    return total


def scan():
    rows = {}
    for path in PACKAGE_FILES:
        if not path.is_file():
            continue
        text = path.read_text(encoding="utf-8", errors="replace")
        starts = [match.start() for match in DEFPACKAGE.finditer(text)]
        names = [match.group(1) for match in DEFPACKAGE.finditer(text)]
        for index, start in enumerate(starts):
            end = starts[index + 1] if index + 1 < len(starts) else len(text)
            chunk = text[start:end]
            name = names[index]
            rows[name] = {
                "exports": count_symbols(chunk, ":export"),
                "use": count_symbols(chunk, ":use", {"common-lisp"}),
                "nicknames": count_nicknames(chunk),
                "imports": count_imports(chunk),
            }
    return rows


def read_baseline():
    rows = {}
    if not BASELINE.is_file():
        return rows
    for line in BASELINE.read_text(encoding="utf-8").splitlines():
        line = line.strip()
        if not line or line.startswith(";"):
            continue
        parts = line.split()
        if len(parts) not in (4, 5):
            raise SystemExit(
                f"{BASELINE}: expected `name exports use nicknames [imports]`: {line}")
        name, exports, use, nicknames = parts[:4]
        rows[name] = {"exports": int(exports), "use": int(use),
                      "nicknames": int(nicknames),
                      "imports": int(parts[4]) if len(parts) == 5 else 0}
    return rows


def write_baseline(rows):
    lines = [";; 由 tools/package-boundary.py --write 生成；只降不升。",
             ";; name exports use nicknames imports"]
    for name in sorted(rows):
        row = rows[name]
        lines.append(f"{name} {row['exports']} {row['use']} {row['nicknames']} "
                     f"{row['imports']}")
    BASELINE.write_text("\n".join(lines) + "\n", encoding="utf-8")


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--write", action="store_true",
                        help="只允许下调已有计数/删除条目")
    args = parser.parse_args()
    current = scan()
    baseline = read_baseline()
    problems = []
    for name, row in sorted(current.items()):
        old = baseline.get(name)
        if old is None:
            problems.append(f"新包 {name}（exports {row['exports']}）")
            continue
        for key, label in (("exports", "exports"), ("use", ":use"),
                           ("nicknames", "nicknames"), ("imports", "imports")):
            if row[key] > old[key]:
                problems.append(f"{name} {label} {old[key]} -> {row[key]}")
    for name in sorted(set(baseline) - set(current)):
        problems.append(f"基线里的包不见了：{name}")

    if args.write:
        merged = {}
        for name, row in current.items():
            old = baseline.get(name)
            if old is None:
                merged[name] = row
            else:
                merged[name] = {key: min(old[key], row[key]) for key in row}
        write_baseline(merged)
        print(f"@@@ package-boundary: wrote {BASELINE.relative_to(ROOT)} "
              f"({len(merged)} packages)")
        return 0

    if problems:
        print("@@@ package-boundary 超了：")
        for problem in problems:
            print("  -", problem)
        print("先问：新符号真的需要跨包吗？需要就把理由写进提交；"
              "不需要就删掉，别调高基线。")
        return 1

    total = sum(row["exports"] for row in current.values())
    print(f"@@@ package-boundary: OK（{len(current)} 个包，{total} 个导出；"
          "exports / :use / nicknames / imports 只降不升）")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
