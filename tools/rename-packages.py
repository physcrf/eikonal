#!/usr/bin/env python3
"""包名第一小步：改 defpackage / define-package 的**主名**，旧名降为昵称。

为什么这样分步（用户要求 187 个包全改 ✓，但一次性改引用必然踩坑）：

  S1（本脚本）：主名改成 eikonal.*，**旧名塞进 :nicknames** ✓。
       于是树里所有 `clim:` / `in-package :clim` / `"CLIM"` 引用**原样可用** ✓，
       整棵树必须还能编译 —— 这就是最强的一次验证 ✓。
  S2：把**我们自己的代码**里的前缀引用换成新名 ✓。
  S3：把**全树**（McCLIM / cl-sdl2 / 第三方）的引用换成新名 ✓。
  S4：**删掉兼容昵称** ✗ —— 如果还有任何地方在用旧名，这一步会立刻报错 ✓，
       从而证明没有遗漏 ✓。

只动包定义本身，不动任何 `pkg:` 前缀 ✗ —— 那是 S2/S3 的事 ✓。

用法：
    python3 tools/rename-packages.py --dry-run
    python3 tools/rename-packages.py
"""

import argparse
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
MIGRATION = ROOT / "MIGRATION.md"

DEFPKG_RE = re.compile(
    r"\(\s*(?:(?:cl:)?(?:uiop:)?define-package|(?:cl:)?(?:uiop:)?defpackage)\s+", re.I
)
NICK_RE = re.compile(r"\(:nicknames\b([^()]*)\)", re.I)


def load_mapping():
    """从 MIGRATION.md 的「## 3. 包名」表取映射 —— 它是唯一依据 ✓。"""
    text = MIGRATION.read_text(encoding="utf-8")
    section = text.split("## 3. 包名", 1)[1].split("\n## ", 1)[0]
    mapping = {}
    for m in re.finditer(r"^\| `([^`]+)` \| `([^`]+)` \|", section, re.M):
        old, new = m.group(1), m.group(2)
        if old != new and old.lower() != new.lower():
            mapping[old] = new
    return mapping


def name_token(text, start):
    """读出包名 token（#:foo / :foo / "foo" / foo），返回 (名字, token 起止)。"""
    i = start
    while i < len(text) and text[i] in " \t\n":
        i += 1
    m = re.match(r'#?:?"([^"]+)"|#?:?([^\s()]+)', text[i:])
    if not m:
        return None, None, None
    name = m.group(1) or m.group(2)
    return name, i, i + m.end()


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


def rewrite_form(form, old, new):
    """把一个 defpackage form 的主名换成 NEW，并把 OLD 加进昵称。"""
    m = DEFPKG_RE.match(form)
    name, start, end = name_token(form, m.end())
    if name is None or name != old:
        return None
    token = form[start:end]
    # 保留原有写法风格（#: 前缀、引号等）✓
    if token.startswith("#:"):
        new_token = "#:" + new
    elif token.startswith('"'):
        new_token = '"%s"' % new
    elif token.startswith(":"):
        new_token = ":" + new
    else:
        new_token = new
    body = form[:start] + new_token + form[end:]

    # 旧名进 :nicknames ✓
    #
    # 两个坑都在这里 ✗：
    #  1) 不能用 `old in body` 判断「已经加过」——"clim" 是 "eikonal.clim" 的
    #     **子串** ✗，于是 clim 这个包被跳过、昵称从没加上，构建直接报
    #     The name "CLIM" does not designate any package ✗。改成 token 级比较 ✓。
    #  2) 插入的昵称要**镜像原 token 的写法** ✓：原写法是字符串 → 用字符串
    #     （名字大小写原样保留 ✓）；是 #:foo → 用 #:foo；是 :foo → 用 :foo；
    #     是裸符号 → 用裸符号（reader 会转成大写 ✓，与原包名一致 ✓）。
    def has_nick(clause_text):
        for tok in re.findall(r'#?:?"?([^\s()"]+)"?', clause_text):
            if tok.lower() == old.lower():
                return True
        return False

    nick = NICK_RE.search(body)
    if nick and has_nick(nick.group(1)):
        return body
    if token.startswith('"'):
        nick_token = '"%s"' % old
    elif token.startswith("#:"):
        nick_token = "#:" + old
    elif token.startswith(":"):
        nick_token = ":" + old
    else:
        nick_token = old
    if nick:
        body = body[: nick.start(1)] + " " + nick_token + body[nick.start(1) :]
    else:
        insert_at = len(form[:start] + new_token)
        body = body[:insert_at] + " (:nicknames %s)" % nick_token + body[insert_at:]
    return body


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--dry-run", action="store_true")
    args = ap.parse_args()

    mapping = load_mapping()
    print(f"映射表：{len(mapping)} 个包改名")

    changed = {}
    for path in sorted(ROOT.rglob("*.lisp")):
        if "TeXmacs" in path.parts or ".git" in path.parts:
            continue
        if (ROOT / "tools") in path.parents:
            continue
        text = path.read_text(encoding="utf-8", errors="replace")
        out, pos, hits = [], 0, 0
        for m in DEFPKG_RE.finditer(text):
            if m.start() < pos:
                continue
            form = balance(text, m.start())
            name, _, _ = name_token(form, m.end() - m.start())
            if name is None or name not in mapping:
                continue
            fixed = rewrite_form(form, name, mapping[name])
            if fixed is None:
                continue
            out.append(text[pos : m.start()])
            out.append(fixed)
            pos = m.start() + len(form)
            hits += 1
        if hits:
            out.append(text[pos:])
            changed[str(path.relative_to(ROOT))] = hits
            if not args.dry_run:
                path.write_text("".join(out), encoding="utf-8")

    for k, v in sorted(changed.items())[:10]:
        print(f"  {v} 个包定义  {k}")
    print(f"共 {len(changed)} 个文件、{sum(changed.values())} 个包定义"
          + ("（dry-run，没有写盘）" if args.dry_run else "，已写盘 ✓"))


if __name__ == "__main__":
    main()
