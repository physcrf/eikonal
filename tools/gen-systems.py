#!/usr/bin/env python3
"""Generate documentation/systems.md from the ASDF definitions.

The system graph is the truth; this page is its projection.  That is the same
rule the editor applies to documents, and it is the reason the layer table in
architecture.md kept drifting: it was hand-written.

Usage:
    python3 tools/gen-systems.py --write    # regenerate (make systems)
    python3 tools/gen-systems.py --check    # fail when the page is stale (make docs)

Only systems under code/ are listed.  Sibling checkouts (eikonal.clim,
eikonal.harness, the eight packages) and the test-only systems are out of scope
and named at the bottom of the page.
"""

import re
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
TARGET = ROOT / "documentation" / "systems.md"
PROJECT_MODEL = ROOT / "code" / "project" / "model.lisp"

TEST_SYSTEMS = {"eikonal.test", "eikonal.checks"}

# Order is the conceptual stack, bottom first.  A system is assigned by the
# first matching prefix.
LAYERS = [
    ("code/conditions/", "条件"),
    ("code/document/", "document"),
    ("code/buffer/", "存储与编辑协议"),
    ("code/page/", "存储与编辑协议"),
    ("code/mode/", "存储与编辑协议"),
    ("code/file-io/", "存储与编辑协议"),
    ("code/base/", "编辑内核"),
    ("code/gui/clim-esa/base/", "GUI 工具箱"),
    ("code/gui/clim-esa/", "应用"),
    ("code/typesetting/clim/", "排版绘制"),
    ("code/typesetting/", "排版"),
    ("code/chat/", "聊天"),
    ("code/fold/", "折叠"),
    ("code/theme/", "主题"),
    ("code/rich-text/", "内容样式"),
    ("code/presentation/", "presentation"),
    ("code/lisp-mode/", "宿主 Lisp 模式"),
    ("code/package/", "包系统"),
    ("code/api/", "公共 API"),
    # PJ1：开发工具（按需加载，不参与运行时分层）。
    ("code/project/", "工具"),
]

LAYER_ORDER = [name for _, name in LAYERS]


def form_span(text, open_paren):
    """End index (exclusive) of the form starting at OPEN_PAREN."""
    depth = 0
    index = open_paren
    while index < len(text):
        char = text[index]
        if char == "(":
            depth += 1
        elif char == ")":
            depth -= 1
            if depth == 0:
                return index + 1
        index += 1
    return len(text)


def read_systems():
    systems = {}
    for path in sorted((ROOT / "code").rglob("*.asd")):
        text = path.read_text(encoding="utf-8", errors="replace")
        for match in re.finditer(r'\(defsystem\s+"([^"]+)"', text):
            name = match.group(1)
            if name in TEST_SYSTEMS or name.endswith("/tests"):
                continue
            start = match.start()
            form = text[start:form_span(text, start)]
            systems[name] = {
                "dir": str(path.parent.relative_to(ROOT)) + "/",
                "deps": depends_on(form),
            }
    return systems


def depends_on(text):
    match = re.search(r":depends-on\s*\(", text)
    if not match:
        return []
    start = match.end() - 1
    depth = 0
    index = start
    while index < len(text):
        char = text[index]
        if char == "(":
            depth += 1
        elif char == ")":
            depth -= 1
            if depth == 0:
                break
        index += 1
    block = re.sub(r";.*", "", text[start:index + 1])
    return [item for item in re.findall(r'"([^"]+)"', block)
            if not item.startswith("eikonal.clim")]


def layer_of(directory):
    for prefix, layer in LAYERS:
        if directory.startswith(prefix):
            return layer
    return "其他"


def project_layers():
    """The code/ prefixes of the viewer's +PROJECT-LAYERS+, in their order."""
    if not PROJECT_MODEL.exists():
        return []
    text = PROJECT_MODEL.read_text(encoding="utf-8", errors="replace")
    return [(prefix, layer) for prefix, layer
            in re.findall(r'\("(code/[^"]+)" \. "([^"]+)"\)', text)]


def layer_mismatches(systems):
    """Pairs whose layer differs between this generator and the viewer table.

    Both tables are explicit path-prefix maps; the viewer uses its own one for
    `project-systems`, this script for systems.md.  If they disagree, the two
    documentation surfaces describe the tree differently.
    """
    project = project_layers()
    if not project:
        return []
    bad = []
    for name, info in sorted(systems.items()):
        here = layer_of(info["dir"])
        there = next((layer for prefix, layer in project
                      if info["dir"].startswith(prefix)), "其他")
        if here != there:
            bad.append((name, info["dir"], here, there))
    return bad


def render(systems):
    rows = []
    for name, info in systems.items():
        internal = [dep for dep in info["deps"] if dep in systems]
        rows.append((LAYER_ORDER.index(layer_of(info["dir"]))
                     if layer_of(info["dir"]) in LAYER_ORDER else 99,
                     layer_of(info["dir"]), name, info["dir"], internal))
    rows.sort()

    lines = [
        "# 系统图（自动生成）",
        "",
        "> 由 `make systems` 从 `code/**/*.asd` 的 `:depends-on` 生成，"
        "**不要手改**。",
        "> `make docs` 会跑 `--check`：新加/删系统或改依赖后不同步，这一页会红。",
        "> 概念分层见 [architecture.md](architecture.md) §2；这里是逐系统的构建事实。",
        "",
        "| 层 | 系统 | 目录 | 直接依赖（本仓） |",
        "| :--- | :--- | :--- | :--- |",
    ]
    for _, layer, name, directory, internal in rows:
        deps = ", ".join(f"`{dep}`" for dep in sorted(internal)) or "—"
        lines.append(f"| {layer} | `{name}` | `{directory}` | {deps} |")

    lines += [
        "",
        "## 不在这张表里的",
        "",
        "- **渲染层**：`eikonal.clim` / `eikonal.sdl2` 在隔壁 `../eikonal.clim/`，"
        "本仓只依赖。",
        "- **聊天后端**：`eikonal.harness` 在隔壁 `../eikonal.harness/`，"
        "`eikonal.chat.harness` 是同进程桥。",
        "- **八个可安装包**：`eikonal.markdown` / `math` / `image` / `smex` / "
        "`eikon` / `pdf` / `ebib` / `latex`，见 [package-index.md](package-index.md)。",
        "- **收编部件**：`esclados/`、`text-editing/`、`utilities/print-items/` "
        "各有自己的 `.asd`，按 vendored 依赖处理。",
        "- **测试系统**：`eikonal.test`、`eikonal.checks`、`eikonal.*/tests` "
        "只服务 `make test`，不参与运行时分层。",
        "",
        "## 怎么改",
        "",
        "1. 改 `.asd` 的 `:depends-on`（不要靠传递依赖；`packages.lisp` 里 "
        "`:import-from` 的每个系统都要写全）。",
        "2. `make systems` 重生成这一页。",
        "3. 移动目录时同时改 `tools/gen-systems.py` 的 `LAYERS` 与 "
        "`code/project/model.lisp` 的 `+PROJECT-LAYERS+`；`--check` 会比较两张表，"
        "不一致即失败。",
        "4. `make docs` 确认没有漂移；`make test` 确认加载顺序仍然成立。",
        "",
    ]
    return "\n".join(lines)


def main(argv):
    systems = read_systems()
    mismatches = layer_mismatches(systems)
    if mismatches:
        for name, directory, here, there in mismatches:
            print(f"@@@ 失败 {name}（{directory}）：systems.md {here} / viewer {there}")
        print("@@@ 失败 两张层表不一致：改 tools/gen-systems.py 或 "
              "code/project/model.lisp 后重跑")
        return 1
    content = render(systems)
    if "--check" in argv:
        if not TARGET.exists():
            print(f"@@@ 失败 {TARGET.relative_to(ROOT)} 不存在；先 make systems")
            return 1
        current = TARGET.read_text(encoding="utf-8")
        if current != content:
            print("@@@ 失败 documentation/systems.md 与 .asd 不一致；跑 make systems")
            return 1
        print(f"@@@ 系统图：{len(systems)} 个系统，与 .asd 一致")
        return 0
    TARGET.write_text(content, encoding="utf-8")
    print(f"@@@ 系统图：写入 {TARGET.relative_to(ROOT)}（{len(systems)} 个系统）")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
