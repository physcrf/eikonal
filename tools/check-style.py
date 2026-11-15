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
    python3 tools/check-style.py --scope=all     # 连 clim/、sdl2/、辅助项目一起查
    python3 tools/check-style.py --quiet         # 只打印汇总
    python3 tools/check-style.py --tracked       # git 跟踪 + code/、dev/audits/ 新文件（门禁用）
    python3 tools/check-style.py --fix           # 自动修机械问题

退出码：0 = 机械类与结构类都是 0；1 = 至少有一处（结构类也算，2026-11-04 起）。
"""

import argparse
import re
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]

MECHANICAL = ("crlf", "tab", "trailing-ws", "no-final-newline", "unbalanced")
STRUCTURAL = ("no-header", "no-in-package", "long-line", "mixed-comment-lang",
              "lone-paren", "dup-package-symbol", "dup-definition")

MAX_LINE = 120
CJK = re.compile(r"[\u4e00-\u9fff]")

# 「主体」= 我们自己的代码：CODE/ 与 DEV/，外加根目录下的脚本（run.lisp）。
# 其余顶层目录（CLIM/、SDL2/、CLUFFER/、ECLECTOR/ …）是 vendored 的上游项目，
# 只有 --scope=all 才查它们。
#
# 别再用「路径段不以 eikonal. 开头」这类判据 ✗ —— 目录改名把 eikonal. 前缀去掉
# 之后，那个判据对每个文件都成立，--scope=main 静默退化成 --scope=all（947 个
# 文件全算主体，退出码恒为 1，还顺带让 --fix 去改写上游代码 ✗）。
MAIN_BODY_DIRS = ("code", "dev")


def is_main_body(path: Path):
    parts = path.relative_to(ROOT).parts
    return len(parts) == 1 or parts[0] in MAIN_BODY_DIRS


def tracked_lisp_files():
    """Git-indexed .lisp files, plus new files under code/ and dev/audits/.

    The gate must not trip on arbitrary untracked probes elsewhere under dev/,
    but a new source or audit file must be checked **before** it is committed:
    otherwise a syntactically broken new audit can ride a green report into HEAD
    (2026-11-15: check-chat-list.lisp had an extra close parenthesis because the
    gate only saw git ls-files while the file was still untracked).
    """
    try:
        out = subprocess.check_output(
            ["git", "-C", str(ROOT), "ls-files", "-z", "*.lisp"],
            stderr=subprocess.DEVNULL)
    except (OSError, subprocess.CalledProcessError):
        return None
    files = [ROOT / item for item in out.decode("utf-8").split("\0") if item]
    try:
        extra = subprocess.check_output(
            ["git", "-C", str(ROOT), "ls-files", "-z", "--others",
             "--exclude-standard", "*.lisp"],
            stderr=subprocess.DEVNULL)
        for item in extra.decode("utf-8").split("\0"):
            if not item:
                continue
            path = ROOT / item
            parts = path.relative_to(ROOT).parts
            if (not parts
                    or parts[0] == "code"
                    or (len(parts) > 1 and parts[0] == "dev"
                        and parts[1] == "audits")):
                files.append(path)
    except (OSError, subprocess.CalledProcessError):
        pass
    return list(dict.fromkeys(files))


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


PACKAGE_SYMBOL_CLAUSES = (":export", ":import-from", ":shadow",
                          ":shadowing-import-from")


def skip_noise(text, i):
    """If TEXT[I] starts a comment/string/char/bar symbol, return past it."""
    n = len(text)
    if i >= n:
        return i
    if text[i] == ";":
        while i < n and text[i] != "\n":
            i += 1
        return i
    if text.startswith("#|", i):
        depth, i = 1, i + 2
        while i < n and depth:
            if text.startswith("#|", i):
                depth, i = depth + 1, i + 2
            elif text.startswith("|#", i):
                depth, i = depth - 1, i + 2
            else:
                i += 1
        return i
    if text[i] == '"':
        i += 1
        while i < n:
            if text[i] == "\\":
                i += 2
                continue
            if text[i] == '"':
                return i + 1
            i += 1
        return i
    if text[i] == "|":
        i += 1
        while i < n:
            if text[i] == "\\":
                i += 2
                continue
            if text[i] == "|":
                return i + 1
            i += 1
        return i
    if text.startswith("#\\", i):
        i += 2
        j = i
        while j < n and (text[j].isalnum() or text[j] in "-+"):
            j += 1
        return j if j > i else i + 1
    return i


def matching_paren(text, start):
    """START points at '('.  Return the index one past its matching ')'."""
    depth, i, n = 0, start, len(text)
    while i < n:
        j = skip_noise(text, i)
        if j != i:
            i = j
            continue
        if text[i] == "(":
            depth += 1
        elif text[i] == ")":
            depth -= 1
            if depth == 0:
                return i + 1
        i += 1
    return n


def clause_designator_end(body):
    """End of the package designator after :IMPORT-FROM, or 0."""
    i = 0
    while i < len(body) and body[i] in " \t\n\r":
        i += 1
    if i >= len(body):
        return i
    if body[i] == '"':
        i += 1
        while i < len(body):
            if body[i] == "\\":
                i += 2
                continue
            if body[i] == '"':
                return i + 1
            i += 1
        return i
    if body.startswith("#:", i):
        i += 2
    while i < len(body) and body[i] not in " \t\n\r()":
        i += 1
    return i


def package_duplicates(text):
    """Return (clause, symbol, line) for repeated symbols in DEFPACKAGE clauses."""
    found = []
    i, n = 0, len(text)
    while i < n:
        j = skip_noise(text, i)
        if j != i:
            i = j
            continue
        if text[i] == "(":
            k = i + 1
            while k < n and text[k] in " \t\n\r":
                k += 1
            h = k
            while h < n and text[h] not in " \t\n\r()":
                h += 1
            head = text[k:h].lower()
            if head in PACKAGE_SYMBOL_CLAUSES:
                end = matching_paren(text, i)
                body = text[h:end - 1]
                skip_to = clause_designator_end(body) if head == ":import-from" else 0
                seen, counts = set(), {}
                for m in re.finditer(r"#:([^\s()]+)", body):
                    if m.start() < skip_to:
                        continue
                    sym = m.group(1).upper()
                    counts[sym] = counts.get(sym, 0) + 1
                    if counts[sym] > 1:
                        line = text.count("\n", 0, h + m.start()) + 1
                        found.append((head, m.group(1), line, counts[sym]))
                i = end
                continue
        i += 1
    return found


DEFINITION_KINDS = ("defun", "defgeneric", "defclass", "defparameter", "defvar",
                    "defmacro")


def definition_duplicates(text):
    """Case-insensitive duplicate top-level definitions in one file.

    Reader-conditional forms (#+ / #- on the preceding non-blank line) are
    skipped: two alternates for different implementations are intentional.
    DEFMETHOD overloads are not checked; same-name methods are normal.
    """
    lines = text.splitlines()
    seen, found = {}, []
    for index, line in enumerate(lines):
        m = re.match(r"\s*\((%s)\s+([^\s()]+)" % "|".join(DEFINITION_KINDS), line)
        if not m:
            continue
        p = index - 1
        while p >= 0 and not lines[p].strip():
            p -= 1
        if p >= 0 and re.match(r"\s*#[-+]", lines[p]):
            continue
        kind, name = m.group(1).lower(), m.group(2)
        if name.startswith(",") or name.startswith("#:"):
            continue
        key = (kind, name.lower())
        if key in seen:
            found.append((kind, name, index + 1, seen[key]))
        else:
            seen[key] = index + 1
    return found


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

    for clause, symbol, line, count in package_duplicates(text):
        issues.append(("dup-package-symbol", line,
                       f"{clause} 里 {symbol} 重复（第 {count} 次）；"
                       "大小写不敏感，变体请用 * 或 + 后缀"))

    for kind, name, line, first in definition_duplicates(text):
        issues.append(("dup-definition", line,
                       f"{kind} {name} 与第 {first} 行同名（大小写不敏感）；"
                       "变体请用 * 或 + 后缀"))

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
    ap.add_argument("--tracked", action="store_true",
                    help="only check git-tracked files")
    ap.add_argument("--fix", action="store_true")
    args = ap.parse_args()

    files = 0
    counts = {}
    per_file = {}
    candidates = tracked_lisp_files() if args.tracked else sorted(ROOT.rglob("*.lisp"))
    if candidates is None:
        candidates = sorted(ROOT.rglob("*.lisp"))
    for path in candidates:
        # git 索引里可能有一条「已登记但工作树已删」的 rename（并发重构中途），
        # 读不到就跳过，不让风格门禁因此报 FileNotFoundError。
        if not path.is_file():
            continue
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
    # 结构类也计入退出码：只报数不失败的规则，等于没有规则（Q1-D1）。
    # 存量已在 2026-11-04 清零；新写的结构问题应当当场挡住，而不是慢慢攒。
    return 1 if counts else 0


if __name__ == "__main__":
    sys.exit(main())
