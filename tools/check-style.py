#!/usr/bin/env python3
r"""eikonal 代码风格检查器（规范见 STYLE.md）。

只报两类问题：
  * **机械问题**（可以放心批量修 ✓）：制表符、行尾空白、文件末尾缺换行、
    括号不配平、CRLF；
  * **结构问题**（需要人看一眼 ✓）：缺文件头注释、前几个 form 里没有
    in-package、行太长、注释语言在同一文件里中英混用、单独成行的右括号。

**括号与字符串必须整文件扫描** ✗ —— 逐行数括号会漏掉 #|块注释|#（可嵌套）、
跨行字符串、#\( 这类字符字面量、|A#| 这类多字母转义符号（里面的 #| 看着像
块注释开头 ✗，实测在 eclector/test/reader/tokens.lisp 上假报「差 4」），
从而误报「括号不配平」✗。
这里的扫描规则与 dev/repl/repl-eval.sh 里的配平检查同源 ✓。

用法：
    python3 tools/check-style.py                 # 只查主体（code/、dev/、根目录）
    python3 tools/check-style.py --scope=all     # 连 mcclim/、sdl2/、辅助项目一起查
    python3 tools/check-style.py --quiet         # 只打印汇总
    python3 tools/check-style.py --fix           # 自动修机械问题

退出码：0 = 没有机械问题；1 = 有（可挂到提交钩子上 ✓）。
"""

import argparse
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]

MECHANICAL = ("crlf", "tab", "trailing-ws", "no-final-newline", "unbalanced")
STRUCTURAL = ("no-header", "no-in-package", "long-line", "mixed-comment-lang",
              "lone-paren")

MAX_LINE = 120
CJK = re.compile(r"[\u4e00-\u9fff]")

# 「主体」= 我们自己的代码：CODE/ 与 DEV/，外加根目录下的脚本（run.lisp）。
# 其余顶层目录（MCCLIM/、SDL2/、CLUFFER/、ECLECTOR/ …）是 vendored 的上游项目，
# 只有 --scope=all 才查它们。
#
# 别再用「路径段不以 eikonal. 开头」这类判据 ✗ —— 目录改名把 eikonal. 前缀去掉
# 之后，那个判据对每个文件都成立，--scope=main 静默退化成 --scope=all（947 个
# 文件全算主体，退出码恒为 1，还顺带让 --fix 去改写上游代码 ✗）。
MAIN_BODY_DIRS = ("code", "dev")


def is_main_body(path: Path):
    parts = path.relative_to(ROOT).parts
    return len(parts) == 1 or parts[0] in MAIN_BODY_DIRS


def scan(text):
    """整文件扫描，返回 (括号深度差, 顶层 form 的名字列表)。"""
    i, n, depth = 0, len(text), 0
    forms = []
    while i < n:
        c = text[i]
        if c == ";":
            while i < n and text[i] != "\n":
                i += 1
            continue
        if text.startswith("#|", i):                    # 块注释（可嵌套）
            d = 1
            i += 2
            while i < n and d > 0:
                if text.startswith("#|", i):
                    d += 1
                    i += 2
                elif text.startswith("|#", i):
                    d -= 1
                    i += 2
                else:
                    i += 1
            continue
        if c == '"':                                    # 字符串（可跨行）
            i += 1
            while i < n:
                if text[i] == "\\":
                    i += 2
                    continue
                if text[i] == '"':
                    i += 1
                    break
                i += 1
            continue
        if c == "|":                                    # |A#| 多字母转义符号
            # 整段吞掉：|#| 里的 #| 长着块注释开头的脸 ✗，交给上面那条
            # #| 规则会一路吃到文件尾，连后面的 `)` 一起吞掉 ✗。
            i += 1
            while i < n:
                if text[i] == "\\":
                    i += 2
                    continue
                if text[i] == "|":
                    i += 1
                    break
                i += 1
            continue
        if text.startswith("#\\", i):                   # 字符字面量 #\( #\a
            i += 2
            j = i
            while j < n and (text[j].isalnum() or text[j] in "-+"):
                j += 1
            i = j if j > i else i + 1
            continue
        if c == "(":
            depth += 1
            if depth == 1:
                j = i + 1
                while j < n and text[j] in " \t\n":
                    j += 1
                k = j
                while k < n and (text[k].isalnum() or text[k] in "-:."):
                    k += 1
                if k > j:
                    forms.append(text[j:k].lower())
            i += 1
            continue
        if c == ")":
            depth -= 1
            i += 1
            continue
        i += 1
    return depth, forms


def comment_langs(text):
    """统计注释行里的中英文；只算“成句的”注释行 ✓（短片段与命令示例不计 ✗）。"""
    cn = en = 0
    for line in text.splitlines():
        st = line.strip()
        if not st.startswith(";"):
            continue
        if CJK.search(st):
            cn += 1
        elif re.search(r"[A-Za-z]{4,}\s+[A-Za-z]{3,}", st) and not st.startswith(";;;  "):
            en += 1
    return cn, en


def check(path: Path):
    raw = path.read_bytes()
    issues = []
    if b"\r\n" in raw:
        issues.append(("crlf", 0, "文件用了 CRLF 换行"))
    text = raw.decode("utf-8", errors="replace")
    lines = text.splitlines()
    if not text.endswith("\n"):
        issues.append(("no-final-newline", len(lines) or 1, "文件末尾缺少换行"))

    for n, line in enumerate(lines, 1):
        if "\t" in line:
            issues.append(("tab", n, "含有制表符"))
        if line != line.rstrip():
            issues.append(("trailing-ws", n, "行尾有空白"))
        if len(line) > MAX_LINE:
            issues.append(("long-line", n, f"行太长（{len(line)} > {MAX_LINE}）"))
        if line.strip() == ")":
            issues.append(("lone-paren", n, "单独成行的右括号"))

    depth, forms = scan(text)
    if depth != 0:
        issues.append(("unbalanced", len(lines), f"括号不配平（差 {depth}）"))

    has_header = False
    for line in lines:
        st = line.strip()
        if not st:
            continue
        has_header = st.startswith(";;;")
        break
    if not has_header:
        issues.append(("no-header", 1, "文件开头没有 ;;; 注释说明用途"))

    # 前 3 个顶层 form 里要有 in-package / defpackage ✓
    # （有的文件先 (eval-when ...) 再 in-package ✓，所以不能只看第一个 ✗）
    def is_pkg_form(f):
        return (f in ("in-package", "defpackage", "define-package")
                or f.endswith(":in-package") or f.endswith(":defpackage")
                or f.endswith(":define-package"))
    if forms and not any(is_pkg_form(f) for f in forms[:3]):
        issues.append(("no-in-package", 1,
                       "前 3 个 form 里没有 in-package/defpackage：%s" % forms[:3]))

    cn, en = comment_langs(text)
    # 阈值放宽 ✓：中文注释里常夹着英文的**用法示例**（命令行、符号名），
    # 那不是「混用」✗。两边都成规模（>=5 行）才算 ✓。
    if cn >= 5 and en >= 5:
        issues.append(("mixed-comment-lang", 0,
                       f"注释中英混用（中文 {cn} 行 / 英文 {en} 行）"))
    return issues


def fix(path: Path):
    text = path.read_text(encoding="utf-8", errors="replace")
    text = text.replace("\r\n", "\n")
    lines = [line.rstrip().replace("\t", "        ") for line in text.split("\n")]
    text = "\n".join(lines)
    if not text.endswith("\n"):
        text += "\n"
    path.write_text(text, encoding="utf-8")


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--scope", choices=("main", "all"), default="main")
    ap.add_argument("--quiet", action="store_true")
    ap.add_argument("--fix", action="store_true")
    args = ap.parse_args()

    files = 0
    counts = {}
    per_file = {}
    for path in sorted(ROOT.rglob("*.lisp")):
        if "TeXmacs" in path.parts or ".git" in path.parts:
            continue
        if (ROOT / "tools") in path.parents:
            continue
        if args.scope == "main" and not is_main_body(path):
            continue
        files += 1
        issues = check(path)
        if args.fix and any(k in MECHANICAL for k, _, _ in issues):
            fix(path)
            issues = check(path)
        if issues:
            per_file[str(path.relative_to(ROOT))] = issues
        for kind, _, _ in issues:
            counts[kind] = counts.get(kind, 0) + 1

    if not args.quiet:
        for i, (path, issues) in enumerate(sorted(per_file.items())):
            if i >= 25:
                print(f"... 还有 {len(per_file) - i} 个文件有问题（--quiet 只看汇总）")
                break
            for kind, n, msg in issues[:3]:
                tag = "机械" if kind in MECHANICAL else "结构"
                print(f"{tag}  {path}:{n}  {msg}")

    print(f"\n检查 {files} 个 .lisp 文件；有问题的 {len(per_file)} 个")
    for kind in sorted(counts, key=lambda k: -counts[k]):
        tag = "机械" if kind in MECHANICAL else "结构"
        print(f"  [{tag}] {kind:22s} {counts[kind]:5d}")
    return 1 if any(k in MECHANICAL for k in counts) else 0


if __name__ == "__main__":
    sys.exit(main())
