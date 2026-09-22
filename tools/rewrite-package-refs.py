#!/usr/bin/env python3
"""把包前缀引用换成新包名（S2/S3）。

只改**包前缀**：`clim:foo`、`clim::foo` 里的 `clim` ✓。
**绝不碰**：
  * `#:clim`、`(:export #:clim)`  —— 那是**符号名**，不是包 ✗；
  * `:clim`（裸关键字）—— 在 defpackage 的 :use 里是包指示符 ✓，但在别处可能是
    任意关键字 ✗，纯文本替换会误伤 ✗；这类由 S3 的上下文感知那一遍处理 ✓；
  * 短昵称（climi、climb、cst、print-items …）—— 它们是刻意的别名 ✓，保留 ✓。

匹配方式：名字大小写不敏感（CL 的 reader 会把 `clim:` 读成包 "CLIM" ✓），
**最长优先**（clim-internals 必须先于 clim 命中 ✓），并要求名字后面紧跟 `:` 或 `::`
且名字前面不是包名字符 ✓。

用法：
    python3 tools/rewrite-package-refs.py --scope=main --dry-run
    python3 tools/rewrite-package-refs.py --scope=main     # S2：只改主体
    python3 tools/rewrite-package-refs.py --scope=all      # S3：改全树
"""

import argparse
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
MIGRATION = ROOT / "MIGRATION.md"


def load_mapping():
    text = MIGRATION.read_text(encoding="utf-8")
    section = text.split("## 3. 包名", 1)[1].split("\n## ", 1)[0]
    mapping = {}
    for m in re.finditer(r"^\| `([^`]+)` \| `([^`]+)` \|", section, re.M):
        old, new = m.group(1), m.group(2)
        if old != new:
            mapping[old] = new
    return mapping


def compile_patterns(mapping):
    """最长优先的 (正则, 替换) 列表。"""
    patterns = []
    for old in sorted(mapping, key=len, reverse=True):
        new = mapping[old]
        # 前面不能是包名字符，后面必须是 : 或 ::（消费掉那个冒号 ✓）
        pat = re.compile(r"(?<![\w.:#-])" + re.escape(old) + r"(::?)", re.IGNORECASE)
        patterns.append((pat, new + r"\1"))
    return patterns


def is_main_body(path: Path):
    """主体 = eikonal/ 下、不属于任何 eikonal.* 子项目的文件 ✓。"""
    rel = path.relative_to(ROOT)
    return not any(part.startswith("eikonal.") for part in rel.parts)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--scope", choices=("main", "all"), default="main")
    ap.add_argument("--dry-run", action="store_true")
    args = ap.parse_args()

    mapping = load_mapping()
    patterns = compile_patterns(mapping)
    print(f"映射表：{len(mapping)} 个包；模式按最长优先排序 ✓")

    hits = {}
    for path in sorted(ROOT.rglob("*.lisp")):
        if "TeXmacs" in path.parts or ".git" in path.parts:
            continue
        if (ROOT / "tools") in path.parents:
            continue
        if args.scope == "main" and not is_main_body(path):
            continue
        text = path.read_text(encoding="utf-8", errors="replace")
        new, n = text, 0
        for pat, repl in patterns:
            new, k = pat.subn(repl, new)
            n += k
        if n:
            hits[str(path.relative_to(ROOT))] = n
            if not args.dry_run:
                path.write_text(new, encoding="utf-8")

    for k, v in list(sorted(hits.items(), key=lambda kv: -kv[1]))[:12]:
        print(f"  {v:5d} 处  {k}")
    print(f"共 {len(hits)} 个文件、{sum(hits.values())} 处前缀"
          + ("（dry-run，没有写盘）" if args.dry_run else "，已写盘 ✓"))


if __name__ == "__main__":
    main()
