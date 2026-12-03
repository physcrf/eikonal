#!/usr/bin/env python3
"""扫描页面方言：还有没有旧 `make-…` 构造器（A5，探针，不阻断提交）。

现行 `.eikon` 只写短名：`(eikonal.base:block-page …)`、`(eikonal.math:math-formula …)`。
`make-…` 仍是 Lisp 构造器，但**不是**页面操作符；旧页面读进来会变占位，并在读入时
打一次退役告警。

用法：

    python3 tools/check-page-dialect.py                 # 扫本仓的上一级（所有同级仓）
    python3 tools/check-page-dialect.py --root .        # 只扫一个 checkout
    python3 tools/check-page-dialect.py --strict-writers  # 把生成器/测试里的旧模板也算失败

判定：

  * `.eikon` 里出现旧构造器 → **违规**，退出码 1（语料/测试夹具还没迁移完）；
  * `.lisp` / `.py` / `.sh` 的**字符串模板**里出现旧构造器 → 提示（生成器下次生成
    又会写回旧方言）。默认只提示；`--strict-writers` 时也算失败。
  * Lisp 函数定义/调用（`defun make-…`、`(make-… …)`）不算：`make-…` 仍是合法
    的 Lisp 构造器，只是不再是页面操作符。
"""

import argparse
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]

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

OLD_NAMES = "|".join(RENAMES)
# 页面文本里的旧构造器：前面是 `(` 或包限定 `:`，后面是空白/`)`。
PAGE_CALL = re.compile(r"(?<=[(:])(" + OLD_NAMES + r")(?=[\s)])")
# Lisp/Python/Shell 的字符串字面量里的旧名字（排除 make-hyperlink-node 这类派生函数）。
STRING_LITERAL = re.compile(r'"(?:[^"\\]|\\.)*"')
STRING_NAME = re.compile(r"(?<![\w-])(" + OLD_NAMES + r")(?![\w-])")

SKIP_FILES = {
    "tools/check-page-dialect.py",  # 本工具自己的表
    "tools/migrate-page-dialect.py",  # 迁移脚本自己的表
}
SKIP_DIRS = {
    ".git", "_fasl", "_eikonal-fasl", "dist", "_test-tmp", "_test-state",
    "documentation/archive", "documentation/history", "documentation/releases",
    "node_modules", "__pycache__", ".dsh-scratch", ".mutation-worktree",
    "_reference", "docs/archive",
}
TEXT_SUFFIXES = {".lisp", ".py", ".sh"}


def skipped(path):
    return any(part in SKIP_DIRS for part in path.parts)


def scan_eikon(path):
    hits = []
    try:
        text = path.read_text(encoding="utf-8")
    except (UnicodeDecodeError, OSError):
        return hits
    for number, line in enumerate(text.splitlines(), 1):
        for match in PAGE_CALL.finditer(line):
            hits.append((number, match.group(1), line.strip()))
    return hits


def scan_script(path):
    hits = []
    try:
        text = path.read_text(encoding="utf-8")
    except (UnicodeDecodeError, OSError):
        return hits
    for number, line in enumerate(text.splitlines(), 1):
        if 'search "' in line or 'not (search "' in line:
            continue  # 断言「写出去的页面里没有旧名字」不是写旧方言。
        for literal in STRING_LITERAL.finditer(line):
            for match in STRING_NAME.finditer(literal.group(0)):
                hits.append((number, match.group(1), line.strip()))
    return hits


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--root", default=str(ROOT.parent),
                        help="要扫描的目录（默认本仓的上一级，即所有同级仓）")
    parser.add_argument("--strict-writers", action="store_true",
                        help="生成器/测试字符串模板里的旧名字也算失败")
    args = parser.parse_args(argv)

    root = Path(args.root).resolve()
    if not root.is_dir():
        parser.error(f"--root 不是目录：{root}")

    page_hits = []
    writer_hits = []
    for path in sorted(root.rglob("*")):
        if not path.is_file() or skipped(path.relative_to(root)):
            continue
        if path.name in {Path(name).name for name in SKIP_FILES} and path.parent.name == "tools":
            continue
        if path.suffix == ".eikon":
            for number, name, line in scan_eikon(path):
                page_hits.append((path, number, name, line))
        elif path.suffix in TEXT_SUFFIXES:
            for number, name, line in scan_script(path):
                writer_hits.append((path, number, name, line))

    for path, number, name, line in page_hits:
        print(f"页面  {path}:{number}: {name} -> {RENAMES[name]}  | {line[:100]}")
    for path, number, name, line in writer_hits:
        print(f"模板  {path}:{number}: {name} -> {RENAMES[name]}  | {line[:100]}")

    print(f"\n扫描完成：{len(page_hits)} 处旧页面调用，{len(writer_hits)} 处生成器/测试模板。")
    if page_hits:
        print("提示：迁移脚本 python3 tools/migrate-page-dialect.py --root <checkout> --write")
        return 1
    if writer_hits and args.strict_writers:
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
