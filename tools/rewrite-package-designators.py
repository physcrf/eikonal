#!/usr/bin/env python3
"""包指示符改写（S3b）：只改**位置明确是包**的地方。

S3a 已经把 `clim:foo` 这类**前缀**改完了 ✓，但下面这些**没有前缀**的写法还指着
旧名（现在靠 S1 留下的兼容昵称还能用 ✓，可一旦 S4 删昵称就会断 ✗）：

  * (in-package :clim) / (in-package #:clim) / (in-package "clim")
  * defpackage / define-package 里的**设计符子句**：
      (:use …) (:import-from PKG …) (:shadowing-import-from PKG …)
      (:mix …) (:mix-reexport …) (:reexport-from PKG …) (:lock …)
  * (find-package "clim") / (find-package :clim) 这类运行期查包

**绝不碰**（那是符号名，不是包 ✗）：
  * (:export #:name …) (:shadow #:name …) (:intern #:name …)
  * (:nicknames …) —— 里面的旧主名正是 S4 要删的兼容昵称 ✓，别动 ✓
  * 任何裸关键字 / 裸符号（:foo 在别处可能是任意关键字 ✗）

写法镜像原名 ✓（字符串→字符串、#:→#:、:→:），大小写也照旧 ✓ —— 字符串包名
区分大小写 ✗，这一点在 S3a 已经踩过一次 ✗。

用法：
    python3 tools/rewrite-package-designators.py --dry-run
    python3 tools/rewrite-package-designators.py
"""

import argparse
import re
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
MIGRATION = ROOT / "MIGRATION.md"

DEFPKG_RE = re.compile(
    r"\(\s*(?:(?:\w+:)?(?:defpackage|define-package))\s+", re.I
)
IN_PACKAGE_RE = re.compile(r"\(\s*(?:(?:\w+:)?in-package)\s+", re.I)
FIND_PACKAGE_RE = re.compile(r"\(\s*(?:(?:\w+:)?find-package)\s+", re.I)

# 子句开头是包指示符的
DESIGNATOR_CLAUSES = (
    "use", "import-from", "shadowing-import-from", "mix", "mix-reexport",
    "reexport-from", "lock", "use-package", "unuse-package",
)
NAME_RE = re.compile(r'#?:?"?([^\s()"]+)"?')


def load_mapping():
    text = MIGRATION.read_text(encoding="utf-8")
    section = text.split("## 3. 包名", 1)[1].split("\n## ", 1)[0]
    mapping = {}
    for m in re.finditer(r"^\| `([^`]+)` \| `([^`]+)` \|", section, re.M):
        old, new = m.group(1), m.group(2)
        if old != new:
            mapping[old] = new
    return mapping


def balance(text, start):
    depth, i, in_string = 0, start, False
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


def new_token(token, name, mapping):
    """把 token 里的包名换成新名，写法与原 token 一致 ✓（含大小写 ✓）。"""
    raw = token.lstrip("#:").strip('"')
    if raw not in mapping and raw.lower() not in {k.lower(): k for k in mapping}:
        return None
    key = raw if raw in mapping else {k.lower(): k for k in mapping}[raw.lower()]
    new = mapping[key]
    # 字符串包名区分大小写 ✗：原名全大写 → 新名也全大写 ✓
    if token.startswith('"') and raw == raw.upper():
        new = new.upper()
    if token.startswith('"'):
        return '"%s"' % new
    if token.startswith("#:"):
        return "#:" + new
    if token.startswith(":"):
        return ":" + new
    return new


def rewrite_designator_list(inner, mapping):
    """改一串指示符（:use 那一行里的那些）✓。"""
    def sub(m):
        token = m.group(0)
        fixed = new_token(token, token, mapping)
        return fixed if fixed else token

    return re.sub(r'"[^"]+"|#:[^\s()]+|:[^\s()]+', sub, inner)


def rewrite_defpackage(form, mapping):
    """只改设计符子句，:export/:shadow/:nicknames 一律不碰 ✗。"""
    out, pos = [], 0
    for m in re.finditer(r"\(:([a-zA-Z-]+)\b", form):
        clause = m.group(1).lower()
        if clause not in DESIGNATOR_CLAUSES:
            continue
        start = m.start()
        if start < pos:
            continue
        sub = balance(form, start)
        # 子句只有一个括号层级，直接改里面的 toeken；第一个 token（:import-from 的包名）
        # 与其余指示符都按同一规则处理 ✓
        fixed = rewrite_designator_list(sub, mapping)
        out.append(form[pos:start])
        out.append(fixed)
        pos = start + len(sub)
    if not out:
        return form
    out.append(form[pos:])
    return "".join(out)


def rewrite_simple_call(text, regex, mapping, changed):
    """改 (in-package X) / (find-package X) 的第一个参数 ✓。"""
    out, pos = [], 0
    for m in regex.finditer(text):
        if m.start() < pos:
            continue
        form = balance(text, m.start())
        fixed = rewrite_designator_list(form[m.end() - m.start() :], mapping)
        head = form[: m.end() - m.start()]
        if fixed == form[m.end() - m.start() :]:
            continue
        out.append(text[pos : m.start()])
        out.append(head + fixed)
        pos = m.start() + len(form)
        changed[0] += 1
    if not out:
        return text
    out.append(text[pos:])
    return "".join(out)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--dry-run", action="store_true")
    args = ap.parse_args()

    mapping = load_mapping()
    print(f"映射表：{len(mapping)} 个包")

    files, total = {}, 0
    for path in sorted(ROOT.rglob("*.lisp")):
        if "TeXmacs" in path.parts or ".git" in path.parts:
            continue
        if (ROOT / "tools") in path.parents:
            continue
        text = path.read_text(encoding="utf-8", errors="replace")
        new = text
        counter = [0]
        for regex in (IN_PACKAGE_RE, FIND_PACKAGE_RE):
            new = rewrite_simple_call(new, regex, mapping, counter)
        # defpackage：逐个 form 处理 ✓
        out, pos = [], 0
        for m in DEFPKG_RE.finditer(new):
            if m.start() < pos:
                continue
            form = balance(new, m.start())
            fixed = rewrite_defpackage(form, mapping)
            if fixed != form:
                out.append(new[pos : m.start()])
                out.append(fixed)
                pos = m.start() + len(form)
                counter[0] += 1
        if out:
            out.append(new[pos:])
            new = "".join(out)
        if new != text:
            files[str(path.relative_to(ROOT))] = counter[0]
            total += counter[0]
            if not args.dry_run:
                path.write_text(new, encoding="utf-8")

    for k, v in list(sorted(files.items(), key=lambda kv: -kv[1]))[:12]:
        print(f"  {v:4d} 处  {k}")
    print(f"共 {len(files)} 个文件、{total} 处包指示符"
          + ("（dry-run，没有写盘）" if args.dry_run else "，已写盘 ✓"))


if __name__ == "__main__":
    main()
