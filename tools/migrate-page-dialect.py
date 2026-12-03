#!/usr/bin/env python3
"""把 .eikon 页面里已退役的 `make-…` 构造器迁移成现行短名（A2）。

页面方言只剩一种：块、公式、图片等对象在 `.eikon` 里写成
`(eikonal.base:block-page …)` / `(eikonal.math:math-formula …)`，不再写
`make-block-page` / `make-math-formula`。`make-…` 仍是 Lisp 构造器，但**不是**
页面操作符：编辑器读旧页面会得到占位（并按 A4 打退役告警）。

用法：

    python3 tools/migrate-page-dialect.py --root ../../../eikonal.knowledge --dry-run
    python3 tools/migrate-page-dialect.py --root ../../../eikonal.knowledge --write
    python3 tools/migrate-page-dialect.py --root ../../../eikonal.knowledge --write \
        --backup /tmp/page-dialect-backup

`--dry-run` 是默认值；只有 `--write` 才改文件。`--backup DIR` 在改写前把每份原文件
按相对路径复制到 DIR。仓库本身的 git 是主要备份；`--backup` 给不在 git 里的语料用。

只迁移 `.eikon`；生成器（`.lisp`）与文档里的模板由 A3/A7 单独改，本脚本会把它们
列出来提醒，不改（避免误改 Lisp 函数定义）。
"""

import argparse
import re
import shutil
import sys
from pathlib import Path

# 旧页面操作符 -> 现行短名。`make-…` 函数本身保留，只是不再是页面操作符。
RENAMES = {
    "make-block-page": "block-page",
    "make-hyperlink": "hyperlink",
    "make-math-formula": "math-formula",
    "make-image": "image",
    "make-drawing": "drawing",
    "make-embedded-document": "embedded-document",
    "make-citation": "citation",
    "make-tex-block": "tex-block",
    "make-latex-document": "latex-document",
    "make-pdf-image": "pdf-image",
}

# 只替换操作符位置：紧跟在 `(` 或包限定 `:` 之后，后面是空白或 `)`。
# 这样不会改到字符串里的说明文字、`#'make-…` 或 Lisp 函数定义。
OLD_NAMES = "|".join(RENAMES)
# 旧名字出现在生成器/文档里的形态；`make-hyperlink-node` 这类派生函数不算。
REFERRER = re.compile(r"(?<![\w-])(" + OLD_NAMES + r")(?![\w-])")


def replace_page_dialect(text):
    """返回 (新文本, 替换次数)。"""
    pattern = re.compile(r"(?<=[(:])(" + OLD_NAMES + r")(?=[\s)])")

    def substitute(match):
        return RENAMES[match.group(1)]

    new_text, count = pattern.subn(substitute, text)
    return new_text, count


def iter_eikon_files(root):
    for path in sorted(root.rglob("*.eikon")):
        if any(part in {".git", "_fasl", "_eikonal-fasl", "dist", "_test-tmp"} for part in path.parts):
            continue
        yield path


def iter_referrers(root):
    """列出还可能写旧名字的生成器/测试/文档（只报告，不改）。"""
    suffixes = {".lisp", ".py", ".sh", ".md"}
    for path in sorted(root.rglob("*")):
        if path.suffix not in suffixes:
            continue
        if any(part in {".git", "_fasl", "_eikonal-fasl", "dist", "_test-tmp",
                        "documentation/archive", "documentation/history"}
               for part in path.parts):
            continue
        try:
            text = path.read_text(encoding="utf-8")
        except (UnicodeDecodeError, OSError):
            continue
        hits = [(number, line)
                for number, line in enumerate(text.splitlines(), 1)
                if REFERRER.search(line)]
        if hits:
            yield path, hits


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--root", default=".", help="要迁移的 checkout（默认当前目录）")
    parser.add_argument("--write", action="store_true", help="真的改文件（默认 dry-run）")
    parser.add_argument("--backup", metavar="DIR", help="改写前把原文件复制到这里")
    parser.add_argument("--quiet", action="store_true", help="只打印汇总")
    args = parser.parse_args(argv)

    root = Path(args.root).resolve()
    if not root.is_dir():
        parser.error(f"--root 不是目录：{root}")

    changed = []
    total = 0
    for path in iter_eikon_files(root):
        text = path.read_text(encoding="utf-8")
        new_text, count = replace_page_dialect(text)
        if not count:
            continue
        total += count
        changed.append((path, count))
        if not args.quiet:
            print(f"{path.relative_to(root)}: {count}")
        if args.write:
            if args.backup:
                target = Path(args.backup) / path.relative_to(root)
                target.parent.mkdir(parents=True, exist_ok=True)
                shutil.copy2(path, target)
            path.write_text(new_text, encoding="utf-8")

    verb = "已改写" if args.write else "将改写（dry-run）"
    print(f"\n{verb} {len(changed)} 个 .eikon，共 {total} 处构造器。")
    if changed and not args.write:
        print("加 --write 落盘；加 --backup DIR 先存原文件。")

    referrers = list(iter_referrers(root))
    if referrers:
        print("\n这些文件里还提到旧名字（生成器/测试/文档；本脚本不改，A3/A7 单独处理）：")
        for path, hits in referrers:
            print(f"  {path.relative_to(root)}")
            if not args.quiet:
                for number, line in hits[:5]:
                    print(f"    {number}: {line.strip()[:120]}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
