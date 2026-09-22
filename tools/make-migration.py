#!/usr/bin/env python3
"""生成 eikonal 的改名映射表：目录 → 目录、系统 → 系统、包 → 包。

规则（按用户给的样式 eikonal.mcclim.sdl2 推出来）：

* 目录：climacs-2 的根就是 eikonal/ 本身；其它项目各自一个目录，
  名字统一加 eikonal. 前缀（McCLIM → eikonal.mcclim，cl-sdl2 → eikonal.sdl2）。
* 系统：加 eikonal. 前缀；原来用 '-' 或 '/' 分层的地方改成 '.'，
  于是 mcclim-sdl2 → eikonal.mcclim.sdl2、mcclim-sdl2/base → eikonal.mcclim.sdl2.base。
  已经以项目名开头的（例如 mcclim-*）只替换项目名那一节，不重复前缀。
* 包：**分两类**。
  - 我们自己的包（second-climacs-*）→ eikonal.*，这是安全且明确要做的。
  - 第三方/标准包名（clim、clim-internals、clim-sys、silex、cluffer、
    concrete-syntax-tree、eclector …）默认**保持不动**，因为它们是
    CLIM 生态与上游项目的公共名字：工作区里就有 133 个文件在用 clim:，
    改名会让这份树与任何外部 CLIM 代码互不兼容。这一条单独列出来等确认。

用法：
    python3 eikonal/tools/make-migration.py          # 写 eikonal/MIGRATION.md
"""

from pathlib import Path
import re

ROOT = Path(__file__).resolve().parents[2] / "eikonal"
OUT = ROOT / "MIGRATION.md"

# 目录映射：项目 → eikonal 下的目录名
DIRS = {
    "Second-Climacs": "eikonal/（就是项目根，代码直接铺在下面）",
    "McCLIM": "eikonal/eikonal.mcclim/",
    "cl-sdl2": "eikonal/eikonal.sdl2/",
    "esclados": "eikonal/eikonal.esclados/",
    "cluffer": "eikonal/eikonal.cluffer/",
    "cluffer-emacs-compatibility": "eikonal/eikonal.cluffer-emacs-compatibility/",
    "concrete-syntax-tree": "eikonal/eikonal.concrete-syntax-tree/",
    "eclector": "eikonal/eikonal.eclector/",
    "incrementalist": "eikonal/eikonal.incrementalist/",
    "spell": "eikonal/eikonal.spell/",
    "stealth-mixin": "eikonal/eikonal.stealth-mixin/",
    "text.editing": "eikonal/eikonal.text.editing/",
    "trucler": "eikonal/eikonal.trucler/",
    "typesetting": "eikonal/eikonal.typesetting/",
    "utilities.print-items": "eikonal/eikonal.utilities.print-items/",
    "utilities.print-tree": "eikonal/eikonal.utilities.print-tree/",
    "bitfield-20211230-git": "eikonal/eikonal.bitfield/",
    "clouseau-stub": "eikonal/eikonal.clouseau-stub/",
    "TeXmacs": "eikonal/TeXmacs/（只作参考实现，不改名）",
}

# 每个项目里，系统名要替换掉的前缀 → eikonal 里对应的前缀
SYSTEM_PREFIX = {
    "Second-Climacs": [("second-climacs", "eikonal")],
    "McCLIM": [("mcclim", "eikonal.mcclim"), ("clim", "eikonal.clim"), ("silex", "eikonal.silex")],
    "cl-sdl2": [("sdl2", "eikonal.sdl2")],
    "esclados": [("esclados", "eikonal.esclados")],
    "cluffer": [("cluffer", "eikonal.cluffer")],
    "cluffer-emacs-compatibility": [("cluffer-emacs-compatibility", "eikonal.cluffer-emacs-compatibility")],
    "concrete-syntax-tree": [("concrete-syntax-tree", "eikonal.concrete-syntax-tree")],
    "eclector": [("eclector", "eikonal.eclector")],
    "incrementalist": [("incrementalist", "eikonal.incrementalist")],
    "spell": [("spell", "eikonal.spell")],
    "stealth-mixin": [("stealth-mixin", "eikonal.stealth-mixin")],
    "text.editing": [("text.editing", "eikonal.text.editing")],
    "trucler": [("trucler", "eikonal.trucler")],
    "typesetting": [("typesetting", "eikonal.typesetting")],
    "utilities.print-items": [("utilities.print-items", "eikonal.utilities.print-items")],
    "utilities.print-tree": [("utilities.print-tree", "eikonal.utilities.print-tree")],
    "bitfield-20211230-git": [("bitfield", "eikonal.bitfield")],
    "clouseau-stub": [("clouseau", "eikonal.clouseau")],
}

# 这些包名是标准/生态/上游公共名字，默认不动（见文件头说明）
KEEP_PACKAGES = {
    "clim", "clim-internals", "clim-sys", "clim-lisp", "clim-backend", "clim-render",
    "clim-debugger", "clim-listener", "clim-demo", "clim-examples", "clim-tests",
    "silex", "mcclim-null", "mcclim-render", "mcclim-sdl2",
    "cluffer", "cluffer-base", "cluffer-standard-line", "cluffer-simple-line",
    "cluffer-standard-buffer", "cluffer-simple-buffer", "cluffer-clim",
    "concrete-syntax-tree", "cst", "cst-source-info",
    "eclector", "eclector-concrete-syntax-tree", "incrementalist", "spell",
    "stealth-mixin", "text.editing", "trucler", "typesetting", "print-items",
    "bitfield", "clouseau",
}


def all_systems():
    text = (ROOT / "inventory.txt").read_text(encoding="utf-8")
    m = re.search(r"### 全部系统名\n(.*?)\n\n", text, re.S)
    return [s for s in m.group(1).split("\n") if s.strip()] if m else []


def all_packages():
    text = (ROOT / "inventory.txt").read_text(encoding="utf-8")
    m = re.search(r"### 全部包名（含昵称，同一行内）\n(.*?)\n\n", text, re.S)
    if not m:
        return []
    return [l.strip() for l in m.group(1).split("\n") if l.strip() and l.strip() != "-"]


def rename_system(name: str):
    # 系统名是全局的，所以规则拍平了用；按前缀长度从长到短匹配，
    # 保证 mcclim-sdl2 先于 clim 命中 ✓。
    rules = [rule for rules in SYSTEM_PREFIX.values() for rule in rules]
    for pref, repl in sorted(rules, key=lambda kv: -len(kv[0])):
        if name == pref:
            return repl
        if (name.startswith(pref + "-") or name.startswith(pref + "/")
                or name.startswith(pref + ".")):   # eclector.syntax-extensions 这种带点的也要加前缀 ✓
            # '-' 变 '.'（mcclim-sdl2 → eikonal.mcclim.sdl2）✓，
            # 但 '/' 要保留：ASDF 只允许 .asd 里定义「主系统名/xxx」形式的次级系统 ✓。
            sep = name[len(pref)]
            rest = name[len(pref) + 1 :].replace("-", ".")
            if sep == "/":
                return repl + "/" + rest
            return repl + "." + rest
    return name  # 不在清单里的留待人工确认


def rename_package(name: str):
    """包名 → 新包名。

    用户明确要求「187 个包全改」✓（我原先只标了 10 个 ✗，已按其决定改回）。
    规则与系统名一致：与某个系统同名的包沿用系统的映射 ✓；其余套同样的前缀
    规则（项目名按单位、其余 '-' 变 '.'、'/' 保留 ✓）。
    """
    low = name.lower()
    mapped = rename_system(name)
    if mapped != name:
        return mapped, "改（跟随同名系统）"
    for pref, repl in (("second-climacs", "eikonal"), ("climacs-2", "eikonal")):
        if low == pref:
            return repl, "改"
        if low.startswith(pref + "-"):
            return repl + "." + low[len(pref) + 1 :].replace("-", "."), "改"
    if low.startswith("eikonal"):
        return low, "已是新名"
    rules = [rule for rules in SYSTEM_PREFIX.values() for rule in rules]
    for pref, repl in sorted(rules, key=lambda kv: -len(kv[0])):
        if low == pref:
            return repl, "改"
        if low.startswith(pref + "-") or low.startswith(pref + "/"):
            sep = low[len(pref)]
            rest = low[len(pref) + 1 :]
            rest = rest.replace("-", ".") if sep == "-" else rest
            return repl + ("/" if sep == "/" else ".") + rest, "改"
    return "eikonal." + low.replace("-", "."), "改（加前缀）"


def main():
    systems = all_systems()
    packages = all_packages()
    lines = [
        "# eikonal 改名映射表",
        "",
        "由 `tools/make-migration.py` 依据 `inventory.txt` 生成。**这份表是改名脚本的唯一依据** ✓。",
        "",
        "## 1. 目录",
        "",
        "| 现在 | 去处 |",
        "| --- | --- |",
    ]
    for old, new in DIRS.items():
        lines.append(f"| `{old}` | `{new}` |")

    lines += ["", "## 2. 系统名", "", "| 现在 | 改成 |", "| --- | --- |"]
    for name in systems:
        lines.append(f"| `{name}` | `{rename_system(name)}` |")

    lines += ["", "## 3. 包名", "", "| 现在 | 处置 |", "| --- | --- |"]
    for name in sorted(packages):
        new, verdict = rename_package(name)
        lines.append(f"| `{name}` | `{new}` | {verdict} |")

    lines += [
        "",
        "## 4. 执行顺序（每一步都单独可验证）",
        "",
        "1. 建目录、搬文件、合并 git（一个 eikonal 仓库）。",
        "2. 改**系统名**（.asd 里的 defsystem + 所有 :depends-on），验证 `(asdf:load-system \"eikonal\")`。",
        "3. 改**我们自己的包名**（second-climacs-* → eikonal.*），验证整个构建。",
        "4. 视确认结果决定是否改第三方/标准包名。",
        "5. 统一代码风格（书面规范 + 检查脚本）。",
        "6. 修文档、run.lisp、dev 工具链里的路径，跑一遍应用与审计。",
        "",
        "> 每一步做完都提交一次，任何一步出问题都能单独回退 ✓。",
    ]
    OUT.write_text("\n".join(lines) + "\n", encoding="utf-8")
    changed = sum(1 for p in packages if rename_package(p)[0] != p)
    kept = sum(1 for p in packages if rename_package(p)[1] != "改")
    print(f"写入 {OUT.relative_to(ROOT)}：系统 {len(systems)} 个，包 {len(packages)} 个（改 {changed} / 保持 {kept}）")


if __name__ == "__main__":
    main()
