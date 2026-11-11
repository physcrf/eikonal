#!/usr/bin/env python3
"""检查「同一个名字既被定义成宏、又被定义成函数/泛型」的冲突。

2026-11-11 的真实 bug：`platform-runtime.lisp` 里有个去重上报的宏
`platform-query`，`platform-command.lisp` 里又有个同名函数
`(defun platform-query (op args ...))`。函数后加载，把宏覆盖掉；编译期展开过的
代码照常工作，晚编译的代码却把 `(platform-query ("ctx") ...)` 当函数调用——门禁
一直绿，直到新审计炸出来。

规则：同一个符号名（去掉包限定、大小写不敏感）**不能**同时出现在
`DEFMACRO` 与 `DEFUN` / `DEFGENERIC` 里。宏与函数共用名字在 CL 里没有合法语义。

用法：
    python3 tools/check-name-collisions.py            # 门禁用这个
    python3 tools/check-name-collisions.py --verbose  # 打印扫描的文件数与定义数
    python3 tools/check-name-collisions.py --self-test
"""
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
SCAN_DIRS = ("code", "esclados")

DEF_RE = re.compile(
    r"\((defmacro|defun|defgeneric)\s+([^\s()]+)",
    re.IGNORECASE,
)
KIND = {"defmacro": "macro", "defun": "function", "defgeneric": "generic"}


def mask_source(text):
    """把注释/字符串/字符字面量替换成空格，返回等长文本（保留换行）。"""
    out = list(text)
    i, n = 0, len(text)
    state = "code"
    while i < n:
        c = text[i]
        if state == "code":
            if c == ";":
                state = "line"
            elif c == '"':
                state = "string"
            elif c == "#" and i + 1 < n and text[i + 1] == "|":
                state = "block"
                out[i] = out[i + 1] = " "
                i += 2
                continue
            elif c == "#" and i + 1 < n and text[i + 1] == "\\":
                out[i] = out[i + 1] = " "
                i += 2
                if i < n and text[i] in '()[] "\';':
                    out[i] = " "
                    i += 1
                else:
                    while i < n and (text[i].isalnum() or text[i] in "-_+*/<>=!?."):
                        out[i] = " "
                        i += 1
                continue
        elif state == "line":
            if c == "\n":
                state = "code"
            else:
                out[i] = " "
        elif state == "string":
            if c == "\\":
                out[i] = " "
                if i + 1 < n:
                    out[i + 1] = " "
                i += 2
                continue
            if c == '"':
                state = "code"
            else:
                out[i] = " "
        else:  # block comment
            out[i] = " "
            if text.startswith("|#", i):
                out[i + 1] = " "
                i += 2
                state = "code"
                continue
        i += 1
    return "".join(out)


def normalize(name):
    name = name.split("::")[-1].split(":")[-1]
    return name.strip().lower()


def definitions(text):
    masked = mask_source(text)
    for match in DEF_RE.finditer(masked):
        kind = KIND[match.group(1).lower()]
        name = normalize(match.group(2))
        if not name:
            continue
        line = masked.count("\n", 0, match.start()) + 1
        yield name, kind, line


def scan(sources):
    """SOURCES 是 (路径, 文本)；返回冲突列表 [(name, [(path, kind, line), ...])]。"""
    table = {}
    for path, text in sources:
        for name, kind, line in definitions(text):
            table.setdefault(name, []).append((str(path), kind, line))
    collisions = []
    for name, defs in sorted(table.items()):
        kinds = {kind for _, kind, _ in defs}
        if "macro" in kinds and kinds & {"function", "generic"}:
            collisions.append((name, defs))
    return collisions, table


def repo_sources():
    sources = []
    for directory in SCAN_DIRS:
        for path in sorted((ROOT / directory).rglob("*.lisp")):
            if "/dist/" in str(path) or "_eikonal-fasl" in str(path):
                continue
            sources.append((path.relative_to(ROOT), path.read_text(encoding="utf-8",
                                                                   errors="replace")))
    return sources


def self_test():
    sources = [
        ("a.lisp", "(defmacro platform-query ((ctx) &body body) body)"),
        ("b.lisp", "(defun platform-query (op args) args)"),
        ("c.lisp", "(defun unrelated () 1)"),
        ("d.lisp", ';; (defun platform-query (op args))\n"empty"'),
    ]
    collisions, _ = scan(sources)
    names = [name for name, _ in collisions]
    ok = names == ["platform-query"]
    print(f"self-test: {'OK' if ok else 'FAIL'}（检出 {names}）")
    return 0 if ok else 1


def main():
    if "--self-test" in sys.argv:
        return self_test()
    verbose = "--verbose" in sys.argv
    sources = repo_sources()
    collisions, table = scan(sources)
    if verbose:
        print(f"扫描 {len(sources)} 个文件，{sum(len(v) for v in table.values())} 个定义")
    if not collisions:
        print(f"@@@ name-collisions: OK（{len(sources)} 个文件，0 对）")
        return 0
    print("@@@ name-collisions: FAIL——同一个名字既是宏又是函数/泛型：")
    for name, defs in collisions:
        print(f"  {name}:")
        for path, kind, line in defs:
            print(f"    {path}:{line}  {kind}")
    return 1


if __name__ == "__main__":
    sys.exit(main())
