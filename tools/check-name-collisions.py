#!/usr/bin/env python3
"""检查两类静态命名冲突：宏/函数同名、defvar/defparameter 重复定义。

2026-11-11 的真实 bug：`platform-runtime.lisp` 里有个去重上报的宏
`platform-query`，`platform-command.lisp` 里又有个同名函数
`(defun platform-query (op args ...))`。函数后加载，把宏覆盖掉；编译期展开过的
代码照常工作，晚编译的代码却把 `(platform-query ("ctx") ...)` 当函数调用——门禁
一直绿，直到新审计炸出来。

规则：

  * 同一个符号名（去掉包限定、大小写不敏感）**不能**同时出现在 `DEFMACRO` 与
    `DEFUN` / `DEFGENERIC` 里（宏与函数共用名字在 CL 里没有合法语义）；
  * 同一个 `DEFVAR` / `DEFPARAMETER` 不能定义两次（后加载的会悄悄覆盖先前的值；
    2026-11-11 的 `+package-manifest-name+` 就是两份一模一样的定义）。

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
VAR_RE = re.compile(
    r"\((defvar|defparameter)\s+([^\s()]+)",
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


def quasiquoted(name):
    return any(ch in name for ch in ",`'")


def definitions(text):
    masked = mask_source(text)
    for match in DEF_RE.finditer(masked):
        kind = KIND[match.group(1).lower()]
        name = normalize(match.group(2))
        if not name:
            continue
        line = masked.count("\n", 0, match.start()) + 1
        yield name, kind, line


def variable_definitions(text):
    masked = mask_source(text)
    for match in VAR_RE.finditer(masked):
        name = normalize(match.group(2))
        if not name or quasiquoted(match.group(2)):
            continue
        line = masked.count("\n", 0, match.start()) + 1
        yield name, match.group(1).lower(), line


def scan(sources):
    """SOURCES 是 (路径, 文本)；返回 (宏/函数冲突, 变量重复, 定义表)。"""
    table = {}
    variables = {}
    for path, text in sources:
        for name, kind, line in definitions(text):
            table.setdefault(name, []).append((str(path), kind, line))
        for name, kind, line in variable_definitions(text):
            variables.setdefault(name, []).append((str(path), kind, line))
    collisions = []
    for name, defs in sorted(table.items()):
        kinds = {kind for _, kind, _ in defs}
        if "macro" in kinds and kinds & {"function", "generic"}:
            collisions.append((name, defs))
    duplicates = [(name, defs) for name, defs in sorted(variables.items())
                  if len(defs) > 1]
    return collisions, duplicates, table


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
        ("e.lisp", "(defparameter +manifest+ \"x\")"),
        ("f.lisp", "(defparameter +manifest+ \"x\")"),
        ("g.lisp", "(defparameter +unique+ \"y\")"),
    ]
    collisions, duplicates, _ = scan(sources)
    names = [name for name, _ in collisions]
    dup_names = [name for name, _ in duplicates]
    ok = names == ["platform-query"] and dup_names == ["+manifest+"]
    print(f"self-test: {'OK' if ok else 'FAIL'}"
          f"（冲突 {names}，重复变量 {dup_names}）")
    return 0 if ok else 1


def main():
    if "--self-test" in sys.argv:
        return self_test()
    verbose = "--verbose" in sys.argv
    sources = repo_sources()
    collisions, duplicates, table = scan(sources)
    if verbose:
        print(f"扫描 {len(sources)} 个文件，{sum(len(v) for v in table.values())} 个定义")
    ok = not collisions and not duplicates
    if ok:
        print(f"@@@ name-collisions: OK（{len(sources)} 个文件，0 冲突 / 0 重复变量）")
        return 0
    if collisions:
        print("@@@ name-collisions: FAIL——同一个名字既是宏又是函数/泛型：")
        for name, defs in collisions:
            print(f"  {name}:")
            for path, kind, line in defs:
                print(f"    {path}:{line}  {kind}")
    if duplicates:
        print("@@@ name-collisions: FAIL——defvar/defparameter 重复定义：")
        for name, defs in duplicates:
            print(f"  {name}:")
            for path, kind, line in defs:
                print(f"    {path}:{line}  {kind}")
    return 1


if __name__ == "__main__":
    sys.exit(main())
