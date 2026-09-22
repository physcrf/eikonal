#!/usr/bin/env python3
"""盘点 eikonal 要收编的各个项目：目录、系统名、包名与昵称。

为什么要它：这一轮要把目录名、**系统名**和**包名**三层一起改名，而
包名和昵称散落在上百个文件里，靠肉眼会漏。这里把现状全量抓出来，
作为改名脚本的输入与校验基准。

用法：
    python3 eikonal/tools/inventory.py            # 写到 eikonal/inventory.txt
    python3 eikonal/tools/inventory.py --stdout   # 打到标准输出
"""

import argparse
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2] / "eikonal"  # 项目根：local-projects/eikonal/

# 收编范围：climacs-2（主体）、McCLIM、cl-sdl2 的本地副本，以及它依赖的辅助项目。
# svg / dsh 是别的项目，明确不动；lem 是另一个编辑器，也不动。
PROJECTS = [
    ".",                       # 项目主体（原 Second-Climacs，铺在项目根下）
    "mcclim",
    "sdl2",
    "esclados",
    "cluffer",
    "cluffer-emacs-compatibility",
    "concrete-syntax-tree",
    "eclector",
    "incrementalist",
    "spell",
    "stealth-mixin",
    "text.editing",
    "trucler",
    "typesetting",
    "utilities.print-items",
    "utilities.print-tree",
    "bitfield",
    "clouseau-stub",
]

# cl-sdl2 不在 local-projects 下，它在 Quicklisp 的 dist 里。
SDL2_DIR = None  # 已复制进树里（sdl2/），不再单独处理

DEFSYSTEM = re.compile(r"\(\s*(?:asdf:)?defsystem\s+([^\s()]+)", re.I)
DEFPACKAGE = re.compile(
    r"\(\s*(?:cl:)?(?:(?:uiop:)?defpackage|(?:uiop:)?define-package)\s+([^\s()]+)", re.I
)
NAME_TOKEN = re.compile(r'^#?[:]?([^\s()"]+)')
STRING_TOKEN = re.compile(r'^"([^"]+)"')


# 顶层子项目目录（去掉了 eikonal. 前缀 ✓）—— 主体扫描要排除它们 ✓
SUBPROJECT_DIRS = {
    "mcclim", "sdl2", "esclados", "cluffer", "cluffer-emacs-compatibility",
    "concrete-syntax-tree", "eclector", "incrementalist", "spell",
    "stealth-mixin", "text.editing", "trucler", "typesetting",
    "utilities.print-items", "utilities.print-tree", "bitfield", "clouseau-stub",
}


def lisp_files(root: Path, exclude_subprojects=False, exclude_texmacs=False):
    """列出要盘点的 .lisp/.asd。

    EXCLUDE-SUBPROJECTS 只在扫**主体**（eikonal/ 根）时为真 ✓：主体的 rglob 会把
    mcclim/ 等子项目也扫进来 ✗。扫子项目自己时必须关掉，否则它们全都以
    eikonal. 开头，会被自己误伤 ✗（上一版就是这样，合计只剩 13 个系统 ✗）。
    EXCLUDE-TEXMACS 同理：TeXmacs/ 是 788M 的参考实现，里面有几百个无关的 .lisp。
    """
    for path in list(root.rglob("*.lisp")) + list(root.rglob("*.asd")):
        if exclude_subprojects and any(part in SUBPROJECT_DIRS for part in path.parts):
            continue
        if exclude_texmacs and "TeXmacs" in path.parts:
            continue
        yield path


def strip_comment(line: str):
    """行内注释粗剪：不影响本盘点的精度，因为我们要的是 form 开头的 token。"""
    out = []
    in_string = False
    i = 0
    while i < len(line):
        c = line[i]
        if in_string:
            if c == "\\":
                out.append(line[i : i + 2])
                i += 2
                continue
            if c == '"':
                in_string = False
            out.append(c)
            i += 1
            continue
        if c == '"':
            in_string = True
            out.append(c)
            i += 1
            continue
        if c == ";":
            break
        out.append(c)
        i += 1
    return "".join(out)


def first_token(rest: str):
    """取出 form 名字后面的第一个 token：可以是 "foo"、#:foo、:foo 或 foo。"""
    rest = rest.lstrip()
    m = STRING_TOKEN.match(rest)
    if m:
        return m.group(1)
    m = NAME_TOKEN.match(rest)
    if not m:
        return None
    name = m.group(1)
    return name.strip(":")


def balance(text: str, start: int):
    """从 text[start] 的 '(' 开始，返回配平的整段 form（含注释与字符串）。"""
    depth = 0
    in_string = False
    i = start
    while i < len(text):
        c = text[i]
        if in_string:
            if c == "\\":
                i += 2
                continue
            if c == '"':
                in_string = False
            i += 1
            continue
        if c == '"':
            in_string = True
        elif c == ";":
            while i < len(text) and text[i] != "\n":
                i += 1
            continue
        elif c == "(":
            depth += 1
        elif c == ")":
            depth -= 1
            if depth == 0:
                return text[start : i + 1]
        i += 1
    return text[start:]


def scan_project(root: Path, exclude_subprojects=False, exclude_texmacs=False):
    systems, packages, nicknames = set(), {}, set()
    if not root.is_dir():
        return systems, packages, nicknames
    for path in lisp_files(root, exclude_subprojects, exclude_texmacs):
        try:
            text = path.read_text(encoding="utf-8", errors="replace")
        except OSError:
            continue
        for regex, bucket in ((DEFSYSTEM, "system"), (DEFPACKAGE, "package")):
            for m in regex.finditer(text):
                form = balance(text, m.start())
                # 名字就在正则的捕获组里 ✓ —— 前面两版分别错在：
                # ① 剥注释后再按原下标切片（长度变了，下标错位 ✗）；
                # ② 忽略捕获组、拿 match-end 之后再切一刀（切到了下一个 token ✗）。
                name = first_token(m.group(1))
                if not name:
                    continue
                if bucket == "system":
                    systems.add(name)
                    continue
                packages.setdefault(name, set())
                # 昵称写在 (:nicknames ...) 里
                nm = re.search(r"\(:nicknames\b(.*?)\)", form, re.I | re.S)
                if nm:
                    for tok in re.findall(r"#?:?([^\s()]+)", nm.group(1)):
                        tok = tok.strip('"')
                        if tok:
                            nicknames.add(tok)
                            packages[name].add(tok)
    return systems, packages, nicknames


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--stdout", action="store_true")
    args = ap.parse_args()

    lines = ["# eikonal 收编清单（由 tools/inventory.py 生成）", ""]
    all_systems, all_packages, all_nicknames = set(), set(), set()
    for name in PROJECTS:
        root = ROOT / name
        is_main = name == "eikonal"
        systems, packages, nicknames = scan_project(
            root, exclude_subprojects=is_main, exclude_texmacs=is_main)
        all_systems |= systems
        all_packages |= set(packages)
        all_nicknames |= nicknames
        lines.append(f"## {name}")
        lines.append(f"- asd: {len(list(root.rglob('*.asd'))) if root.is_dir() else 0}")
        lines.append(f"- systems ({len(systems)}): {' '.join(sorted(systems))}")
        for pkg in sorted(packages):
            nicks = " ".join(sorted(packages[pkg]))
            lines.append(f"- package: {pkg}" + (f"  (nicknames: {nicks})" if nicks else ""))
        lines.append("")

    if SDL2_DIR is not None and SDL2_DIR.is_dir():
        systems, packages, nicknames = scan_project(SDL2_DIR)
        all_systems |= systems
        all_packages |= set(packages)
        all_nicknames |= nicknames
        lines.append("## cl-sdl2（Quicklisp dist 内）")
        lines.append(f"- systems ({len(systems)}): {' '.join(sorted(systems))}")
        for pkg in sorted(packages):
            nicks = " ".join(sorted(packages[pkg]))
            lines.append(f"- package: {pkg}" + (f"  (nicknames: {nicks})" if nicks else ""))
        lines.append("")

    lines.append("## 合计")
    lines.append(f"- 系统 {len(all_systems)} 个")
    lines.append(f"- 包 {len(all_packages)} 个；昵称 {len(all_nicknames)} 个")
    lines.append("")
    lines.append("### 全部系统名")
    lines.append("\n".join(sorted(all_systems)))
    lines.append("")
    lines.append("### 全部包名（含昵称，同一行内）")
    for pkg in sorted(all_packages):
        lines.append(pkg)
    lines.append("")
    lines.append("### 全部昵称")
    lines.append("\n".join(sorted(all_nicknames)))

    out = "\n".join(lines) + "\n"
    if args.stdout:
        sys.stdout.write(out)
    else:
        (ROOT / "inventory.txt").write_text(out, encoding="utf-8")
        print(f"写入 eikonal/inventory.txt：{len(all_systems)} 个系统，{len(all_packages)} 个包，{len(all_nicknames)} 个昵称")


if __name__ == "__main__":
    main()
