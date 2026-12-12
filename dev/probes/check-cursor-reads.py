#!/usr/bin/env python3
"""check-cursor-reads.py --- UC1.0：`edit:point`/`edit:site`/`preferred-column`
的 caret 读点清单与棘轮。

`check-cursor-writes.py` 只数**写点**；UC1 的另一个分叉是 GUI 把 buffer 的
`edit:point` 当成“当前光标”来读（而 session 的 `focus:text-cursor` 才是真相）。
这个脚本把读点数清楚，按文件分类，并做只降不升的棘轮。

口径（tasks/2026-12-12-UC1-document-cursor-projection.md UC0/§D9）：
  * `edit:point` 的**调用**是读点；`(setf (edit:point ...))` 是写点，归
    check-cursor-writes.py，不在这里重复计；
  * `edit:site` 同理：GUI 从 buffer site 读 caret/mark 是读点；
  * `preferred-column` 的读点（goal 的旧位置）也数进来。
  * `dev/probes`、`dev/checks` 里的读点是探针，不算产品读点。

UC1.3 的退出目标是 GUI 0 个 `edit:point`/`edit:site` caret 读点；用
`--target gui` 检查这一条，默认只做基线棘轮。

Usage:
  python3 dev/probes/check-cursor-reads.py [--list] [--strict] [--target gui]
                                          [--update]

`--strict` 与 dev/cursor-reads.json 比较，任何文件/类别增长就 exit 1；
`--update` 在故意减少之后重写基线（UC1 每片收口时用）。
不是门禁。
"""
from __future__ import annotations

import json
import re
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
BASELINE = ROOT / "dev" / "cursor-reads.json"

# 读点：调用形式，不是定义、不是 setf 目标。`(edit:point` 前面紧跟 `setf (` 的
# 归写点；`(defmethod edit:point` / `(defun edit:point` 归定义。
PATTERNS = [
    ("edit-point", re.compile(r"\((?:eikonal\.text\.editing:)?edit:point\b")),
    ("edit-site", re.compile(r"\((?:eikonal\.text\.editing:)?edit:site\b")),
    ("preferred-column", re.compile(
        r"\((?:eikonal\.text\.editing:)?edit:preferred-column\b")),
]

WRITE_PREFIX = re.compile(r"\(\s*setf\s*\(\s*$")
DEFINITION_PREFIX = re.compile(r"\(\s*def(?:method|generic|un|ine)\s+$")

# 文件分类：GUI 的 caret 读点是 UC1.3 要清零的部分；base/buffer 的文件在迁完之后
# 只应剩 headless fallback。
CATEGORIES = {
    # GUI(document) 命令把 buffer point 当当前光标：UC1.3 要清零的“必须迁移”集合。
    # 这些是 base 的通用入口：默认 point 只服务 headless/后台；GUI 调用方
    # 必须显式传 session cursor（UC1.3 已逐个更新）。
    "code/base/completion.lisp": "base-headless",
    "code/base/completion-sources.lisp": "base-headless",
    "code/base/fragment-buffer.lisp": "base-headless",
    "code/mode/mode-eval.lisp": "base-headless",
    # GUI document 命令仍把 buffer point 当当前光标。
    "code/base/document.lisp": "gui-caret",
    "code/gui/clim-esa/comment-commands.lisp": "gui-caret",
    "code/gui/clim-esa/lisp-indent-command.lisp": "gui-caret",
    "code/gui/clim-esa/completion-hooks.lisp": "gui-caret",
    "code/gui/clim-esa/completion-request.lisp": "gui-caret",
    "code/gui/clim-esa/completion.lisp": "gui-caret",
    "code/gui/clim-esa/isearch.lisp": "gui-caret",
    "code/gui/clim-esa/isearch-query-replace.lisp": "gui-caret",
    "code/gui/clim-esa/word-motion.lisp": "gui-fallback",
    "code/gui/clim-esa/document-unit-motion.lisp": "gui-fallback",
    "code/gui/clim-esa/document-yank.lisp": "gui-fallback",
    "code/gui/clim-esa/document-surface-command-table.lisp": "gui-bridge",
    # 无 surface 的 fallback / 列表 / 初始化：允许保留，但要标理由。
    "code/gui/clim-esa/base/with-current-cursor.lisp": "gui-entry",
    "code/gui/clim-esa/files-open.lisp": "gui-fallback",
    "code/gui/clim-esa/files.lisp": "gui-fallback",
    "code/gui/clim-esa/help.lisp": "gui-fallback",
    "code/gui/clim-esa/help-buffer-commands.lisp": "gui-fallback",
    "code/gui/clim-esa/help-document.lisp": "gui-fallback",
    "code/gui/clim-esa/gui.lisp": "gui-fallback",
    "code/gui/clim-esa/kill-ring-view.lisp": "gui-fallback",
    "code/gui/clim-esa/packages-menu.lisp": "gui-fallback",
    "code/gui/clim-esa/buffer-list.lisp": "gui-fallback",
    "code/gui/clim-esa/eval-repl.lisp": "gui-fallback",
    "code/gui/clim-esa/autosave.lisp": "gui-fallback",
    "code/gui/clim-esa/chat/chat-commands-transcript.lisp": "gui-fallback",
    "code/gui/clim-esa/chat/chat-input.lisp": "gui-fallback",
    "code/gui/clim-esa/chat/chat-input-history.lisp": "gui-fallback",
    "code/gui/clim-esa/chat/chat-list.lisp": "gui-fallback",
    "code/gui/clim-esa/chat/chat-transcript-render.lisp": "gui-fallback",
    # buffer 自己的 headless 入口（edit:point/edit:site 的定义与转发）。
    "code/buffer/storage/text-buffer.lisp": "buffer-headless",
    "code/buffer/storage/document-cursor.lisp": "cursor-adapter",
    "code/buffer/storage/document-cursor-edit.lisp": "cursor-adapter",
    "code/buffer/storage/document-cursor-move.lisp": "cursor-adapter",
    # UC1.4：document-site 是 vendored site 在 live cursor 上的适配器；它读
    # edit:point 就是适配器的 point，不是 GUI 的 caret fallback。
    "code/buffer/storage/document-site.lisp": "cursor-adapter",
    # base 的 headless/后台路径（模式行、撤销、保存）。
    "code/base/document-session-edit.lisp": "base-headless",
    "code/base/document-session.lisp": "base-headless",
    "code/base/motion-table.lisp": "base-headless",
    "code/base/insert-table.lisp": "base-headless",
    "code/base/delete-table.lisp": "base-headless",
    "code/base/delete-table-kill.lisp": "base-headless",
    "code/buffer/buffer.lisp": "buffer-headless",
    "code/api/editor/packages.lisp": "api-export",
    "code/base/packages.lisp": "package-export",
    "code/buffer/packages.lisp": "package-export",
}


def category_for(relative: str) -> str:
    if relative in CATEGORIES:
        return CATEGORIES[relative]
    if relative.startswith("text-editing/"):
        return "vendored-protocol"
    if relative.startswith("code/gui/"):
        return "gui-command"
    if relative.startswith("code/base/"):
        return "base-headless"
    if relative.startswith("code/buffer/"):
        return "buffer-headless"
    if relative.startswith("code/mode/"):
        return "mode"
    return "unclassified"


def lisp_files() -> list[str]:
    out = subprocess.check_output(
        ["git", "-C", str(ROOT), "ls-files", "-z"], stderr=subprocess.DEVNULL
    )
    return [item for item in out.decode("utf-8").split("\0") if item.endswith(".lisp")]


def scan() -> tuple[dict[str, dict[str, int]], list[str]]:
    by_file: dict[str, dict[str, int]] = {}
    details: list[str] = []
    for relative in lisp_files():
        if relative.startswith("dev/probes/") or relative.startswith("dev/checks/"):
            continue
        try:
            text = (ROOT / relative).read_text(encoding="utf-8", errors="replace")
        except OSError:
            continue
        for name, pattern in PATTERNS:
            for match in pattern.finditer(text):
                line_start = text.rfind("\n", 0, match.start()) + 1
                prefix = text[line_start:match.start()]
                if WRITE_PREFIX.search(prefix) or DEFINITION_PREFIX.search(prefix):
                    continue
                line = text.count("\n", 0, match.start()) + 1
                category = category_for(relative)
                by_file.setdefault(relative, {})
                by_file[relative][category] = by_file[relative].get(category, 0) + 1
                details.append(f"{relative}:{line}: {name} [{category}]")
    return by_file, details


def main() -> int:
    args = set(sys.argv[1:])
    by_file, details = scan()
    total = sum(sum(c.values()) for c in by_file.values())
    gui = sum(c.get(k, 0) for c in by_file.values()
              for k in c if k.startswith("gui-"))
    must = sum(c.get("gui-caret", 0) for c in by_file.values())
    unclassified = sorted(f for f, c in by_file.items() if "unclassified" in c)
    if "--list" in args:
        for detail in details:
            print(detail)
    print(f"@@@ cursor reads: total {total} (gui {gui}, gui-caret {must})")
    if unclassified:
        print("@@@ 未分类文件（先归到 GUI/headless 再谈棘轮）: "
              + ", ".join(unclassified))
    if "--update" in args:
        BASELINE.write_text(
            json.dumps({"total": total, "gui": gui, "gui_caret": must,
                        "by_file": {f: dict(sorted(c.items()))
                                    for f, c in sorted(by_file.items())}},
                       ensure_ascii=False, indent=2) + "\n",
            encoding="utf-8")
        print(f"@@@ wrote {BASELINE.relative_to(ROOT)} "
              f"(total {total}, gui {gui}, gui-caret {must})")
        return 0
    if "--target" in args:
        target = sys.argv[sys.argv.index("--target") + 1]
        if target in ("gui", "gui-caret"):
            count = must if target == "gui-caret" else gui
            if count:
                print(f"@@@ 失败 {target} 仍有 {count} 个 "
                      "edit:point/edit:site caret 读点", file=sys.stderr)
                return 1
        print(f"@@@ target {target}: ok")
        return 0
    if "--strict" not in args:
        return 0
    if not BASELINE.exists():
        print("@@@ 缺少基线；先跑 --update", file=sys.stderr)
        return 1
    baseline = json.loads(BASELINE.read_text(encoding="utf-8"))
    failed = False
    if total > baseline["total"]:
        print(f"@@@ 失败 caret 读点增长：{baseline['total']} -> {total}",
              file=sys.stderr)
        failed = True
    for relative, counts in by_file.items():
        old = baseline["by_file"].get(relative, {})
        for name, count in counts.items():
            if count > old.get(name, 0):
                print(f"@@@ 失败 {relative}: {name} {old.get(name, 0)} -> {count}",
                      file=sys.stderr)
                failed = True
    for relative, counts in baseline["by_file"].items():
        current = sum(by_file.get(relative, {}).values())
        if current < sum(counts.values()):
            print(f"@@@ 提示 {relative}: 读点 {sum(counts.values())} -> {current}"
                  "（减少后跑 --update 收紧基线）")
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
