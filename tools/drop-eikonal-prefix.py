#!/usr/bin/env python3
"""把 eikonal.<名字>/ 这样的**目录**名简化成 <名字>/。

用户要求：文件夹名直接叫 cluffer 就行 ✓。
注意只改**目录名** ✗ —— **系统名与包名保持 eikonal.* 不变** ✓：

  * eikonal.cluffer/            → cluffer/            （目录 ✓）
  * 里面的 eikonal.cluffer.asd  仍是 eikonal.cluffer    （系统名 ✓）
  * 包名 eikonal.cluffer         不变                    （包名 ✓）

ASDF 靠 .asd 里的**系统名**找东西 ✓，目录叫什么无所谓 ✓（source registry 是
递归扫描 ✓），所以这个改名对构建零影响 ✓ —— 但要小心**路径引用**：

  eikonal.spell/test      是**系统名**（次级系统，斜杠是 ASDF 的分隔符）✗ 不能动 ✓
  eikonal.mcclim/foo.lisp 是**路径**（斜杠是目录分隔符）✓ 要改 ✓

两者长得一样 ✗，所以本脚本**只改目录，不动任何文本引用** ✓；
引用由人按已知的几处手工改（工具、STYLE.md、run.lisp），避免误伤系统名 ✓。

用法：
    python3 tools/drop-eikonal-prefix.py --plan
    python3 tools/drop-eikonal-prefix.py --apply
"""

import argparse
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
PREFIX = "eikonal."


def targets():
    """要改名的目录（只顶层 ✓，且必须是**目录** —— eikonal.*.asd 是文件 ✗）。"""
    out = []
    for path in sorted(ROOT.iterdir()):
        if not path.is_dir():
            continue
        if not path.name.startswith(PREFIX):
            continue
        out.append((path, path.with_name(path.name[len(PREFIX):])))
    return out


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--plan", action="store_true")
    ap.add_argument("--apply", action="store_true")
    args = ap.parse_args()

    pairs = targets()
    print(f"要把 {len(pairs)} 个目录去掉 eikonal. 前缀")

    collisions = [(o, n) for o, n in pairs if n.exists()]
    if collisions:
        print(f"✗ {len(collisions)} 处目标已存在，先处理：")
        for o, n in collisions:
            print(f"    {o.name} → {n.name}")
        return 2

    for old, new in pairs:
        print(f"    {old.name}/  →  {new.name}/")

    if not args.apply:
        print("（--plan；加 --apply 才会真改 ✓）")
        return 0

    for old, new in pairs:
        old.rename(new)
    print(f"已改名 {len(pairs)} 个目录 ✓")
    print("记得同步改这几处的**路径**引用（它们的系统名不要动 ✗）：")
    print("  tools/inventory.py 的 PROJECTS、tools/make-migration.py 的 DIRS、")
    print("  STYLE.md 的目录约定、以及任何写着 eikonal.<名字>/ 的脚本 ✓")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
