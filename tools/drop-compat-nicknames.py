#!/usr/bin/env python3
"""包名第四小步（S4）：删掉 S1 塞进去的**兼容昵称**。

S1 把旧主名放进 :nicknames ✓，让整棵树在引用未改时也能编译 ✓；S2/S3 已经把
前缀引用与包指示符都换成新名 ✓，所以现在可以删掉它们 ✗ —— 若还有任何地方在用
旧名，构建会立刻报「Package XXX does not exist」✗，从而**证明确实没有遗漏** ✓。

只删「旧主名」✗：
  * (defpackage #:eikonal.clim (:nicknames :clim))       → 删掉 :clim ✓
  * (defpackage #:eikonal.clim.null (:nicknames #:clim-null #:eikonal.clim.null))
        前者是原来就有的短别名 ✓ 保留；后者是 S1 加的旧主名 ✗ 删掉 ✓

用法：
    python3 tools/drop-compat-nicknames.py --dry-run
    python3 tools/drop-compat-nicknames.py
"""

import argparse
import re
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
MIGRATION = ROOT / "MIGRATION.md"

DEFPKG_RE = re.compile(r"\(\s*(?:(?:\w+:)?(?:defpackage|define-package))\s+", re.I)
NICK_RE = re.compile(r"\(:nicknames\b([^()]*)\)", re.I)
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


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--dry-run", action="store_true")
    args = ap.parse_args()

    mapping = load_mapping()
    reverse = {v.lower(): k for k, v in mapping.items()}
    print(f"映射表：{len(mapping)} 个包")

    files, removed = {}, 0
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
            head = form[m.end() - m.start() :]
            nm = NAME_RE.match(head.lstrip())
            if not nm:
                continue
            old = reverse.get(nm.group(1).lower())
            if not old:
                continue
            nick = NICK_RE.search(form)
            if not nick:
                continue
            inner = nick.group(1)
            toks = list(re.finditer(r'#?:?"?[^\s()"]+"?', inner))
            keep = [t.group(0) for t in toks
                    if t.group(0).lstrip('#:"').lower() != old.lower()]
            if len(keep) == len(toks):
                continue
            new_clause = "(:nicknames " + " ".join(keep) + ")" if keep else ""
            fixed = form[: nick.start()] + new_clause + form[nick.end() :]
            out.append(text[pos : m.start()])
            out.append(fixed)
            pos = m.start() + len(form)
            hits += 1
        if hits:
            out.append(text[pos:])
            files[str(path.relative_to(ROOT))] = hits
            removed += hits
            if not args.dry_run:
                path.write_text("".join(out), encoding="utf-8")

    for k, v in list(sorted(files.items()))[:10]:
        print(f"  {v} 处  {k}")
    print(f"共 {len(files)} 个文件、{removed} 个兼容昵称"
          + ("（dry-run，没有写盘）" if args.dry_run else "，已写盘 ✓"))


if __name__ == "__main__":
    main()
