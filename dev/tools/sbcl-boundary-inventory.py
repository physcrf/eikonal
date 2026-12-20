#!/usr/bin/env python3
"""Inventory SBCL-specific references in code/ (LQ1.5 boundary list).

    python3 dev/tools/sbcl-boundary-inventory.py [--write]

Read-only by default; --write updates documentation/sbcl-boundaries.md.  This is
a local report, not a gate: it makes the implementation-specific surface
visible for SBCL upgrades / future portability work.
"""
from __future__ import annotations

import pathlib
import re
import sys
from collections import Counter

ROOT = pathlib.Path(__file__).resolve().parents[2]
CODE = ROOT / "code"
OUT = ROOT / "documentation/sbcl-boundaries.md"
PACKAGE = re.compile(r"\b(sb-[a-z0-9-]+):")
FEATURE = re.compile(r"#\+sbcl\b", re.IGNORECASE)


def main() -> int:
    rows = []
    package_totals: Counter[str] = Counter()
    total_refs = 0
    total_files = 0
    for path in sorted(CODE.rglob("*.lisp")):
        if "_eikonal-fasl" in path.parts:
            continue
        text = path.read_text(errors="replace")
        packages = set(PACKAGE.findall(text))
        refs = len(PACKAGE.findall(text))
        features = len(FEATURE.findall(text))
        if not packages and not features:
            continue
        total_files += 1
        total_refs += refs
        package_totals.update(PACKAGE.findall(text))
        rows.append((str(path.relative_to(ROOT)), sorted(packages), refs, features))
    rows.sort(key=lambda row: (-row[2], row[0]))
    lines = [
        "# SBCL 扩展边界清单",
        "",
        "> 状态：current；由 `dev/tools/sbcl-boundary-inventory.py --write` 生成。",
        "> 这是实现相关面的清单，不是门禁；数字是当前源码的粗计。",
        "",
        f"文件数：{total_files}；`sb-*` 包引用：{total_refs}；"
        f"`#+sbcl` 条件：{len(FEATURE.findall(''.join(p.read_text(errors='replace') for p in CODE.rglob('*.lisp'))))}。",
        "",
        "## 包引用分布",
        "",
        "| 包 | 引用数 |",
        "| :--- | ---: |",
    ]
    for name, count in package_totals.most_common():
        lines.append(f"| `{name}` | {count} |")
    lines += [
        "",
        "## 文件清单",
        "",
        "| 文件 | sb-* 包 | 引用 | `#+sbcl` |",
        "| :--- | :--- | ---: | ---: |",
    ]
    for path, packages, refs, features in rows:
        lines.append(
            f"| `{path}` | {', '.join(f'`{p}`' for p in packages) or '-'} | "
            f"{refs} | {features} |"
        )
    text = "\n".join(lines) + "\n"
    if "--write" in sys.argv[1:]:
        OUT.write_text(text)
        print(f"wrote {OUT.relative_to(ROOT)} ({total_files} files, {total_refs} refs)")
    else:
        print(text, end="")
    return 0


if __name__ == "__main__":
    sys.exit(main())
