#!/usr/bin/env python3
"""按 MIGRATION.md 的系统名映射表改系统名（不改包名）。

要改三处，缺一不可：

1. **.asd 文件名**：ASDF 要求「主系统的名字」与「文件名」一致，
   eikonal.clim.asd 必须定义 eikonal.clim；改名之后文件名也得跟着改。
2. **.asd 内容**：defsystem 的名字，以及所有 :depends-on / :defsystem-depends-on /
   :in-order-to 里引用的系统名。.asd 里出现的字符串只要**恰好等于**已知系统名，
   就当作系统引用改掉（组件名如 "package"、"utils" 不会撞上系统名）。
3. **.lisp / .sh / .md 里的调用点**：ql:quickload、asdf:load-system、find-system、
   test-system、component-loaded-p 等第一个字符串参数。

先跑 --dry-run 看清单，再真跑；改完立刻用 run.lisp 的完整构建验证。

用法：
    python3 tools/rename-systems.py --dry-run
    python3 tools/rename-systems.py
"""

import argparse
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]  # eikonal/
MIGRATION = ROOT / "MIGRATION.md"

# 调用点：这些 form 的第一个字符串参数是**系统名** ✓
# 这些 form 的第一个字符串参数是**系统名** ✓。
# system-relative-pathname / system-source-directory / system-source-file /
# component-pathname / locate-system 是漏掉过的一类 ✗：spell 的
# (asdf:system-relative-pathname "spell" …) 写在 #. 读取期求值里 ✗，
# 于是报「READ error during COMPILE-FILE: Component "spell" not found」✗。
CALL_RE = re.compile(
    r"\((?:(?:ql|asdf|uiop|ql-dist):)?(?:quickload|load-system|find-system|"
    r"test-system|component-loaded-p|compile-system|require-system|load-asd|"
    r"system-relative-pathname|system-source-directory|system-source-file|"
    r"component-pathname|locate-system|find-system)\b[^()\"]*\"([^\"]+)\""
)


def load_mapping():
    """从 MIGRATION.md 的「## 2. 系统名」表里取映射 —— 它是唯一依据 ✓。"""
    text = MIGRATION.read_text(encoding="utf-8")
    section = text.split("## 2. 系统名", 1)[1].split("\n## ", 1)[0]
    mapping = {}
    for m in re.finditer(r"^\| `([^`]+)` \| `([^`]+)` \|$", section, re.M):
        old, new = m.group(1), m.group(2)
        if old != new:
            mapping[old] = new
    return mapping


def rewrite_asd(text, mapping):
    """改 .asd 内容：恰好等于系统名的字符串**和关键字**。

    关键字是必须的 ✗：CLIM 的 eikonal.clim.asd 里有
    (defmethod perform :after ((op load-op) (c (eql (find-system :eikonal.clim)))) …)，
    系统名写成 :eikonal.clim —— 只改字符串的话，这里会在加载 eikonal.clim.asd 时报
    「Component "eikonal.clim" not found」✗（实测踩到）。关键字比较不区分大小写 ✓。
    """
    lower = {k.lower(): v for k, v in mapping.items()}

    # **组件位置必须先保护起来** ✗：cl-sdl2 的 :file "sdl2" 既是组件文件名、
    # 又恰好等于一个系统名 —— 不改的话会被误改成 "eikonal.sdl2" ✗，于是
    # 「Failed to find the TRUENAME of .../eikonal.sdl2.lisp」✗（实测踩到两次）。
    # 用占位符挖掉，改完再原样填回 ✓。
    holes = []

    def hole(m):
        holes.append(m.group(0))
        return "\x00%d\x00" % (len(holes) - 1)

    text = re.sub(r'(?::file|:module|:pathname|:static-file|:doc-file)\s+"[^"]*"', hole, text)

    def sub_string(m):
        name = m.group(1)
        return '"%s"' % mapping.get(name, name)

    def sub_keyword(m):
        name = m.group(1)
        return ":%s" % lower.get(name.lower(), name)

    text = re.sub(r'"([^"]+)"', sub_string, text)
    # 只匹配「以字母开头、且由系统名允许的字符组成」的关键字，避免碰到 :test-op 之类 ✓
    text = re.sub(r":([a-zA-Z][a-zA-Z0-9./-]*)", sub_keyword, text)

    # 还有第三种写法：名字是**裸符号** ✗，例如 esclados 的
    # (defsystem esclados-command-processing …) —— 既没有引号也不是关键字，
    # 上面两步都抓不到，于是那个系统名一直没变 ✗（实测：加载时报
    # 「System "eikonal.esclados.command-processing" not found」✗）。
    # 统一改成字符串形式，最稳 ✓。
    def sub_symbol(m):
        head, name = m.group(1), m.group(2)
        if name in mapping:
            return '%s"%s"' % (head, mapping[name])
        return m.group(0)

    text = re.sub(r"(\(defsystem\s+)([a-zA-Z][a-zA-Z0-9./-]*)", sub_symbol, text)

    for i, h in enumerate(holes):
        text = text.replace("\x00%d\x00" % i, h)
    return text


def rewrite_calls(text, mapping):
    """改 .lisp/.sh/.md 里的调用点。"""
    def sub(m):
        name = m.group(1)
        return m.group(0).replace('"%s"' % name, '"%s"' % mapping.get(name, name))

    return CALL_RE.sub(sub, text)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--dry-run", action="store_true")
    args = ap.parse_args()

    mapping = load_mapping()
    print(f"映射表：{len(mapping)} 条系统改名")

    renamed_files, touched = [], []
    for path in sorted(ROOT.rglob("*")):
        if not path.is_file():
            continue
        # 只跳过项目根下的 tools/（那是改名脚本自己）✓；
        # 别用 "tools" in path.parts —— 那会把 dev/tools/** 也误跳过 ✗（踩过）。
        if "TeXmacs" in path.parts or ".git" in path.parts:
            continue
        if path.parent == ROOT / "tools" or (ROOT / "tools") in path.parents:
            continue
        suffix = path.suffix.lower()
        if suffix == ".asd":
            text = path.read_text(encoding="utf-8", errors="replace")
            new = rewrite_asd(text, mapping)
            # 文件名：主系统名与文件名一致；这里按「文件基名恰好是系统名」处理 ✓
            stem = path.stem
            if stem in mapping:
                target = path.with_name(mapping[stem] + ".asd")
                renamed_files.append((path, target))
            if new != text:
                touched.append((path, "asd"))
                if not args.dry_run:
                    path.write_text(new, encoding="utf-8")
        elif suffix in (".lisp", ".sh", ".md"):
            text = path.read_text(encoding="utf-8", errors="replace")
            new = rewrite_calls(text, mapping)
            if new != text:
                touched.append((path, suffix.lstrip(".")))
                if not args.dry_run:
                    path.write_text(new, encoding="utf-8")

    for old, new in renamed_files:
        print(f"  改名文件 {old.relative_to(ROOT)} → {new.relative_to(ROOT)}")
        if not args.dry_run:
            old.rename(new)

    by_kind = {}
    for _, kind in touched:
        by_kind[kind] = by_kind.get(kind, 0) + 1
    print(f"内容改动：{sum(by_kind.values())} 个文件（" +
          "、".join(f"{k} {v}" for k, v in sorted(by_kind.items())) + "）")
    if args.dry_run:
        print("（dry-run，没有写盘）")
    else:
        print("已写盘。下一步：用 run.lisp 完整构建验证 ✓")


if __name__ == "__main__":
    main()
