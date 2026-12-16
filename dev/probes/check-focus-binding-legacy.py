#!/usr/bin/env python3
"""check-focus-binding-legacy.py --- FM4 F4.7: focus-frame binding-stack 存量棘轮。

`focus-frame` 的 binding-stack 是 FM1/FM2 的叶子绑定兼容路径；F4.7 目标是把它
降级为只读兼容层。这个脚本只统计产品代码里的 `frame-binding-stack` /
`focus-frame` 绑定栈引用，只降不升。

Usage: python3 dev/probes/check-focus-binding-legacy.py [--list] [--strict] [--update]
"""
from __future__ import annotations
import json, re, subprocess, sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
BASELINE = ROOT / "dev" / "focus-binding-legacy.json"
PATTERN = re.compile(r"frame-binding-stack|binding-stack")

def lisp_files():
    out = subprocess.check_output(["git", "-C", str(ROOT), "ls-files", "-z"],
                                  stderr=subprocess.DEVNULL)
    return [x for x in out.decode("utf-8").split("\0") if x.endswith(".lisp")]

def scan():
    by_file = {}
    details = []
    for rel in lisp_files():
        if rel.startswith("dev/probes/") or rel.startswith("dev/checks/"):
            continue
        path = ROOT / rel
        # git ls-files 仍列出工作区已删、未暂存的文件；与
        # check-focus-port-writes.py 一样跳过，避免存量棘轮被一个脏删除卡住。
        if not path.is_file():
            continue
        text = path.read_text(encoding="utf-8", errors="ignore")
        for m in PATTERN.finditer(text):
            line = text.count("\n", 0, m.start()) + 1
            by_file[rel] = by_file.get(rel, 0) + 1
            details.append(f"{rel}:{line}")
    return by_file, details

def main():
    args = set(sys.argv[1:])
    by_file, details = scan()
    total = sum(by_file.values())
    if "--list" in args:
        for d in sorted(details):
            print(d)
        print(f"@@@ total: {total}")
    if "--update" in args:
        BASELINE.write_text(json.dumps({"total": total, "by_file": dict(sorted(by_file.items()))},
                                       ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
        print(f"@@@ wrote {BASELINE.relative_to(ROOT)} (total {total})")
        return 0
    if "--strict" in args:
        if not BASELINE.exists():
            print("@@@ missing baseline", file=sys.stderr)
            return 1
        old = json.loads(BASELINE.read_text(encoding="utf-8"))
        if total > old["total"]:
            print(f"@@@ 失败 binding-stack 引用增长：{old['total']} -> {total}", file=sys.stderr)
            return 1
        print(f"@@@ 通过 binding-stack 兼容引用未增长（基线 {old['total']}）")
    return 0

if __name__ == "__main__":
    raise SystemExit(main())
