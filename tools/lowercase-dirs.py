#!/usr/bin/env python3
"""把 eikonal/ 下的目录名统一成小写（TeXmacs/ 除外，它是只读的源码参考）。

用户要求：122 个带大写的目录**全改**（含上游子树 ✓），TeXmacs 不动 ✓。

三件事，顺序不能反：
  1. **算映射 + 查冲突** ✓ —— 若同时存在 `Tests` 与 `tests` ✗，直接小写化会撞车，
     必须先报出来（本脚本拒绝在有冲突时继续 ✓）。
  2. **深度优先改名** ✓ —— 先改最深的目录，父目录改名后子路径就失效了 ✗。
  3. **改引用** ✓ —— 这是真正的难点 ✗：
       * `.asd` 里只有 `:module` 与 `:pathname` 指向**目录** ✓（`:file` 指向文件 ✗，不动 ✓）；
         ASDF 在大小写敏感的文件系统上按字符串找目录，不改就断 ✗。
       * 其它文件里只改**路径形态**的出现 ✓：形如 `Foo/`、`/Foo/`、`"Foo/…"`、`#p"…/Foo/…"` ✓。
         绝不能全局替换 ✗ —— `Tests` 可能是符号名、包名或数据 ✗。

用法：
    python3 tools/lowercase-dirs.py --plan        # 只算映射与冲突
    python3 tools/lowercase-dirs.py --apply       # 改名 + 改引用
"""

import argparse
import os
import re
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
SKIP_TOP = {"TeXmacs"}          # 只读的源码参考，用户明确不动 ✓
TEXT_SUFFIXES = {".asd", ".lisp", ".sh", ".md", ".py", ".txt", ".yml", ".yaml",
                 ".json", ".in", ".org", ".texi"}


def dirs_to_rename():
    """返回 [(目录 Path, 新名)]，深度优先排序（深的在前 ✓）。"""
    out = []
    for path in ROOT.rglob("*"):
        if not path.is_dir():
            continue
        parts = path.relative_to(ROOT).parts
        if ".git" in parts or (parts and parts[0] in SKIP_TOP):
            continue
        name = path.name
        if name == name.lower():
            continue
        out.append(path)
    return sorted(out, key=lambda p: len(p.parts), reverse=True)


def plan():
    targets = dirs_to_rename()
    mapping = {p: p.with_name(p.name.lower()) for p in targets}
    # 冲突：改名后与既有目录同名 ✗
    existing = {p for p in ROOT.rglob("*") if p.is_dir()}
    collisions = []
    for old, new in mapping.items():
        if new in existing and new != old:
            collisions.append((old, new))
    # 同一父目录下两个名字只差大小写 ✗
    seen = {}
    for old, new in mapping.items():
        seen.setdefault(new, []).append(old)
    for new, olds in seen.items():
        if len(olds) > 1:
            collisions.append((tuple(olds), new))
    return mapping, collisions


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--plan", action="store_true")
    ap.add_argument("--apply", action="store_true")
    args = ap.parse_args()

    mapping, collisions = plan()
    print(f"需要小写化的目录：{len(mapping)} 个")
    if collisions:
        print(f"✗ 发现 {len(collisions)} 处冲突，先解决再继续：")
        for old, new in collisions[:20]:
            print(f"    {old}  →  {new}")
        return 2

    if args.plan or not args.apply:
        for old, new in list(sorted(mapping.items(),
                                    key=lambda kv: str(kv[0])))[:12]:
            print(f"    {old.relative_to(ROOT)}  →  {new.relative_to(ROOT)}")
        print("（--plan；加 --apply 才会真改 ✓）")
        return 0

    # 2) 深度优先改名 ✓
    renamed = 0
    for old in sorted(mapping, key=lambda p: len(p.parts), reverse=True):
        new = mapping[old]
        if old.exists() and not new.exists():
            old.rename(new)
            renamed += 1
        elif old.exists() and new.exists():
            print(f"  跳过（目标已存在）：{old.relative_to(ROOT)}")
    print(f"已改名 {renamed} 个目录 ✓")

    # 3) 改引用 ✓
    # 目录名 → 小写名（只保留“原名含大写”的那些 ✓）
    name_map = {}
    for old, new in mapping.items():
        name_map[old.name] = new.name
        # 相对根的多段路径也一并支持 ✓
        name_map[str(old.relative_to(ROOT))] = str(new.relative_to(ROOT))

    # 3a) .asd：只改 :module 与 :pathname 的字符串值 ✓
    ASDF_VAL = re.compile(r'((?::module|:pathname)\s+)"([^"]+)"')
    fixed_asd = 0
    for path in ROOT.rglob("*.asd"):
        parts = path.relative_to(ROOT).parts
        if ".git" in parts or (parts and parts[0] in SKIP_TOP):
            continue
        text = path.read_text(encoding="utf-8", errors="replace")

        def sub(m):
            head, val = m.group(1), m.group(2)
            segs = val.split("/")
            segs = [name_map.get(s, s) for s in segs]
            newval = "/".join(segs)
            return head + '"%s"' % newval

        new = ASDF_VAL.sub(sub, text)
        if new != text:
            path.write_text(new, encoding="utf-8")
            fixed_asd += 1
    print(f"改了 {fixed_asd} 个 .asd 的 :module/:pathname ✓")

    # 3b) 其它文本文件：只改**路径形态**的出现 ✓
    fixed_other = 0
    for path in ROOT.rglob("*"):
        if not path.is_file() or path.suffix.lower() not in TEXT_SUFFIXES:
            continue
        parts = path.relative_to(ROOT).parts
        if ".git" in parts or (parts and parts[0] in SKIP_TOP):
            continue
        if (ROOT / "tools") in path.parents:
            continue
        text = path.read_text(encoding="utf-8", errors="replace")
        new = text
        for old_name, low_name in sorted(name_map.items(),
                                         key=lambda kv: -len(kv[0])):
            if "/" in old_name or old_name == low_name:
                continue
            # 只把**紧邻 /** 的出现当作路径段 ✓ —— 单独的 "SDL2" 是头文件前缀、
            # macOS 框架名之类，不是目录 ✗。实测：把它改成 "sdl2" 之后
            # autowrap 找不到 SDL2 头文件，生成的常量全没了，构建报
            # 「Symbol "+SDL-PIXELFORMAT-UNKNOWN+" not found」✗。
            new = re.sub(r"(?<=[/\"'#:p])" + re.escape(old_name) + r"(?=/)",
                         low_name, new)
            new = re.sub(r"(?<=/)" + re.escape(old_name) + r"(?=/|\"|$)",
                         low_name, new, flags=re.M)
        if new != text:
            path.write_text(new, encoding="utf-8")
            fixed_other += 1
    print(f"改了 {fixed_other} 个文件里的路径引用 ✓")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
