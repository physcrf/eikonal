#!/usr/bin/env python3
"""扫尾检查：还有哪些地方用**旧包名**（S4 删昵称之后会断的那些）。

S3a 改的是**前缀**（clim:foo）✓，S3b 改的是位置明确的**包指示符**
（in-package / :use / find-package）✓。剩下的漏网之鱼是**其它位置**的运行期
包指示符 ✗，例如

    (intern "X" :clim-internals)          ; 第三方的运行期查包
    SLOT-ACCESSOR-NAME::|CLIM-INTERNALS …|  ; 名字里带包名的符号 ✗

这类**不能盲目全局替换** ✗：`#:clim`、`(:export #:clim)` 里的名字是**符号名**
而不是包 ✗，改了会导出另一个符号 ✗。所以这里只**报告**（并区分「代码」与「注释」），
由人确认后逐个改 ✓。

用法：
    python3 tools/find-stale-package-refs.py            # 全部
    python3 tools/find-stale-package-refs.py --code-only # 只看代码（跳过注释）
"""

import argparse
import re
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
MIGRATION = ROOT / "MIGRATION.md"


def load_mapping():
    text = MIGRATION.read_text(encoding="utf-8")
    section = text.split("## 3. 包名", 1)[1].split("\n## ", 1)[0]
    mapping = {}
    for m in re.finditer(r"^\| `([^`]+)` \| `([^`]+)` \|", section, re.M):
        old, new = m.group(1), m.group(2)
        if old != new:
            mapping[old] = new
    return mapping


def strip_strings_and_comments(line):
    """返回 (代码部分, 这一行是否以注释开头)。粗略但够用 ✓。"""
    out, i, in_string = [], 0, False
    while i < len(line):
        c = line[i]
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
            out.append(c)
            i += 1
            continue
        if c == ";":
            return "".join(out), True
        out.append(c)
        i += 1
    return "".join(out), False


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--code-only", action="store_true")
    args = ap.parse_args()

    mapping = load_mapping()
    # 旧名 → 匹配「裸关键字 / 字符串 / #:」形式
    patterns = []
    for old in sorted(mapping, key=len, reverse=True):
        patterns.append((re.compile(r'[:#]' + re.escape(old) + r'\b', re.I), old))
        patterns.append((re.compile(r'"' + re.escape(old) + r'"', re.I), old))

    hits, comments = {}, 0
    for path in sorted(ROOT.rglob("*.lisp")):
        if "TeXmacs" in path.parts or ".git" in path.parts:
            continue
        if (ROOT / "tools") in path.parents:
            continue
        for lineno, line in enumerate(path.read_text(encoding="utf-8",
                                                     errors="replace").splitlines(), 1):
            code, is_comment = strip_strings_and_comments(line)
            matched = False
            for pat, old in patterns:
                if pat.search(code) or pat.search(line):
                    matched = True
                    break
            if not matched:
                continue
            if is_comment or line.lstrip().startswith(";;"):
                comments += 1
                if args.code_only:
                    continue
                hits.setdefault(str(path.relative_to(ROOT)), []).append(
                    (lineno, "注释", line.strip()[:90]))
            else:
                hits.setdefault(str(path.relative_to(ROOT)), []).append(
                    (lineno, "代码", line.strip()[:90]))

    n = sum(len(v) for v in hits.values())
    for path in sorted(hits):
        for lineno, kind, text in hits[path][:4]:
            print(f"{kind}  {path}:{lineno}  {text}")
    print(f"\n共 {n} 处（另 {comments} 处在注释里）")


if __name__ == "__main__":
    main()
