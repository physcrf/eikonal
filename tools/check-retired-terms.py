#!/usr/bin/env python3
"""检查「已退役部件」的术语有没有以现在时留在文档/注释里。

文档腐化最常见的一种：部件删了，讲它怎么工作的句子还在。链接检查抓不到，
计数检查也抓不到——`Cluffer` 三个字照样是一句通顺的话。这个检查只做一件事：

  * 退役术语表（RETIRED）是唯一真源；删一个部件时**加一行**，不是去全仓搜；
  * 命中所在的段落/注释块里必须有「退役标记」（已删/不再/旧/原先/历史/快照/
    removed/old/legacy …），否则算失败；
  * 归档、发布说明、CHANGELOG、MIGRATION 是历史记录，不查；它们按设计保留旧名。

用法：
    python3 tools/check-retired-terms.py            # 门禁用这个
    python3 tools/check-retired-terms.py --verbose  # 打印查过的文件数
    python3 tools/check-retired-terms.py --self-test
        临时造两段文字，确认「裸术语」被抓、「带标记的术语」被放行。
"""

import re
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]

# 术语 -> 现在该写什么。大小写不敏感；按顺序匹配。
RETIRED = [
    ("cluffer", "DS1 P4 已删除；正文存储是 document 节点树 / text-buffer"),
    ("standard-buffer", "DS1 P4 已删除；用 text-buffer"),
    ("document-adapter", "DS1 P4 已删除；text-buffer 直接实现 document 协议"),
    ("document-edits", "已并入 document 协议（DS1 P4）"),
    ("stealth-mixin", "DS1 P4 已删除；文件元数据是 base:buffer 的槽"),
    ("edit.search", "旧搜索引擎已删；GUI 搜索扫 buffer-text"),
    ("view/fundamental", "T8 后视图层已删；显示走 document surface"),
    ("fundamental-view", "T8 后视图层已删；显示走 document surface"),
    ("line-cache", "T8 后行缓存已删；布局走 document surface"),
    ("eik-document", "P2.6 已移出核心；.eikon 由 eikonal.eikon 包提供"),
    ("dev/repl", "2026-11-04 已删除；入口是 ./run.sh 与 dev/checks"),
    ("repl-eval", "2026-11-04 随 dev/repl 删除"),
    ("eikonal-repl-up", "2026-11-04 随 dev/repl 删除"),
    ("close-stray-windows", "2026-11-04 随 dev/repl 删除"),
    ("file-io-scan", "EF1 已删；读取走 PLACEHOLDER.LISP"),
    ("file-io-foreign", "EF1 已删；机制在 PLACEHOLDER.LISP"),
    ("eikonal.foreign", "EF1 已删；不再 intern ph-N 占位符号"),
    ("legacy-constructors", "EF1 已删；页面只写真实构造名"),
    ("check-document-version", "EF1 换成 READ-PAGE-HEADER"),
    ("eikonal.document:make-link", "EF1 已删；写 EIKONAL.LINK:MAKE-LINK"),
    ("page-header", "PF1.5 已删；页头是 (preamble :version 1 …)"),
    ("eikonal-use:", "PF1.5 已删；命名空间由 preamble 的 :requires 推导"),
    ("page-import-conflict", "PF1.5 已删；操作符冲突是 page-operator-conflict"),
    ("make-page-package", "PF1.5 已删；用 make-page-namespace"),
]

# 段落里出现任意一个，就算「这句话在讲历史」。
MARKERS = re.compile(
    r"已删|删除|删掉|不再|没有|旧|原先|以前|曾经|历史|迁移|替换|退役|废弃|"
    r"回滚|撤销|作废|搬走|快照|基线|当时|之前|P0|P4|DS1|"
    r"removed|retired|no longer|obsolete|old |former|legacy|gone|was |were |"
    r"deleted|dropped|previously",
    re.I,
)

# 历史记录：不查（按设计保留旧名）。
SKIP_PREFIXES = (
    "CHANGELOG.md",
    "MIGRATION.md",
    "documentation/archive/",
    "documentation/history/",
    "documentation/releases/",
    "documentation/tasks/",
)

DOC_SUFFIXES = (".md",)
CODE_SUFFIXES = (".lisp", ".asd")
# 主代码 + 收编部件；dev/ 是审计与探针，允许把退役名字当检查对象。
CODE_PREFIXES = ("code/", "text-editing/", "esclados/", "utilities/")


def tracked_files():
    try:
        out = subprocess.check_output(["git", "-C", str(ROOT), "ls-files", "-z"],
                                      stderr=subprocess.DEVNULL)
        return [item for item in out.decode("utf-8").split("\0") if item]
    except (OSError, subprocess.CalledProcessError):
        return [str(path.relative_to(ROOT)) for path in ROOT.rglob("*")
                if path.is_file() and ".git" not in path.parts]



def find_term(text, term):
    """术语的第一次出现；跳过符号名内部的匹配（MAKE-EMPTY-STANDARD-BUFFER）。

    `.` 也算词内：退役的是 `dev/repl/` 这个 FIFO 旁路，而 `dev/repl.sh` 是
    2026-11-19 起的现役入口（DL1）。2026-11-20 的 input-trace.lisp 注释提到
    `DEV/REPL.SH --trace`，曾被 `dev/repl` 规则误判成退役名。
    """
    lowered = text.lower()
    start = 0
    while True:
        index = lowered.find(term, start)
        if index < 0:
            return -1
        before = text[index - 1] if index else ""
        after = text[index + len(term)] if index + len(term) < len(text) else ""
        if before not in "-_" and after not in "-_.":
            return index
        start = index + 1

def retired_hits(text):
    """产出一个文件里的全部 (行号, 术语, 段落文本)。"""
    paragraphs = []
    start = 1
    block = []
    for number, line in enumerate(text.splitlines(), 1):
        if line.strip():
            if not block:
                start = number
            block.append(line)
        elif block:
            paragraphs.append((start, "\n".join(block)))
            block = []
    if block:
        paragraphs.append((start, "\n".join(block)))

    for start, paragraph in paragraphs:
        for term, hint in RETIRED:
            index = find_term(paragraph, term)
            if index < 0:
                continue
            line = start + paragraph[:index].count("\n")
            yield line, term, hint, paragraph


def code_hits(text):
    """代码注释按行查，允许标记出现在命中行的前两行（多行注释块）。"""
    lines = text.splitlines()
    for index, line in enumerate(lines):
        for term, hint in RETIRED:
            if find_term(line, term) < 0:
                continue
            window = "\n".join(lines[max(0, index - 2):index + 1])
            if not MARKERS.search(window):
                yield index + 1, term, hint, line
            break


def check_file(relative, problems):
    path = ROOT / relative
    text = path.read_text(encoding="utf-8", errors="replace")
    if relative.endswith(DOC_SUFFIXES):
        for line, term, hint, paragraph in retired_hits(text):
            if not MARKERS.search(paragraph):
                problems.append((relative, line, term, hint))
    elif relative.endswith(CODE_SUFFIXES):
        for line, term, hint, source in code_hits(text):
            problems.append((relative, line, term, hint))


def self_test():
    probe = ROOT / ".retired-terms-selftest.md"
    probe.write_text(
        "这个缓冲区仍然是 Cluffer 的。\n\n"
        "Cluffer 已在 DS1 P4 删除。\n",
        encoding="utf-8")
    try:
        problems = []
        check_file(probe.name, problems)
    finally:
        probe.unlink()
    bare = any(line == 1 for _, line, _, _ in problems)
    marked = any(line == 3 for _, line, _, _ in problems)
    for relative, line, term, hint in problems:
        print(f"{relative}:{line}: {term} — {hint}")
    print(f"@@@ 自检：裸术语 {'被抓住' if bare else '没被抓住'}；"
          f"带标记的术语 {'被误报' if marked else '被放行'}")
    return 0 if (bare and not marked) else 1


def main():
    if "--self-test" in sys.argv:
        return self_test()
    verbose = "--verbose" in sys.argv
    problems = []
    files = [name for name in tracked_files()
             if not name.startswith(SKIP_PREFIXES)
             and (name.endswith(DOC_SUFFIXES)
                  or (name.endswith(CODE_SUFFIXES)
                      and name.startswith(CODE_PREFIXES)))]
    for name in files:
        check_file(name, problems)
    for relative, line, term, hint in problems:
        print(f"{relative}:{line}: {term} — {hint}")
    if verbose:
        print(f"\n检查 {len(files)} 个文件；{len(problems)} 处未标记的退役术语")
    if problems:
        return 1
    print("@@@ 退役术语没有以现在时残留")
    return 0


if __name__ == "__main__":
    sys.exit(main())
