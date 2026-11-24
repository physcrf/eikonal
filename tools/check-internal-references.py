#!/usr/bin/env python3
"""`::` 预算：项目内包的 internal 引用只减不增（PB1 Phase D）。

只统计 **项目自己的包**（`eikonal.*`），不统计 `sb-*` / `clim` fork 的内部符号。
`BUDGET` 是 2026-11-24 PB1 Phase A/B 之后的基线；新增一处就失败。要加，必须在
PB1/后续任务的提交里说明理由并同时下调别处，或者把它变成公开符号/局部 nickname。

用法：
    python3 tools/check-internal-references.py
    python3 tools/check-internal-references.py --write   # 只允许下调基线
"""
import argparse
import re
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
PATTERN = re.compile(r"\b(eikonal\.[a-z0-9.-]+)::([A-Za-z0-9*+/<>=!?._-]+)")
BUDGET = {
    # 2026-11-24 Phase A/B 基线（只减不增）。CLIM fork 的 internals 是 vendored
    # 边界；chat 的 legacy store 闸门与 frame 类名是已知临时桥。
    "eikonal.chat": 2,
    "eikonal.clim": 11,
    "eikonal.clim.internals": 16,
    "eikonal.editor.base": 2,
    "eikonal.typesetting": 3,
    # harness 的 web/subagent 工具桥；不是 eikonal 自己的包，先记基线。
    "eikonal.harness.subagent.tool-subagent": 1,
}


def tracked_lisp_files():
    """Only product code under code/; dev/audits may deliberately spell internals."""
    out = subprocess.check_output(["git", "-C", str(ROOT), "ls-files", "-z", "*.lisp"],
                                  stderr=subprocess.DEVNULL)
    files = [ROOT / item for item in out.decode("utf-8").split("\0")
             if item.startswith("code/")]
    extra = subprocess.check_output(
        ["git", "-C", str(ROOT), "ls-files", "-z", "--others", "--exclude-standard", "*.lisp"],
        stderr=subprocess.DEVNULL)
    for item in extra.decode("utf-8").split("\0"):
        if item and item.startswith("code/"):
            files.append(ROOT / item)
    return list(dict.fromkeys(files))


def scan():
    counts = {}
    for path in tracked_lisp_files():
        text = path.read_text(encoding="utf-8", errors="replace")
        for package, name in PATTERN.findall(text):
            counts[package] = counts.get(package, 0) + 1
    return counts


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--write", action="store_true", help="只允许把预算下调")
    args = ap.parse_args()
    counts = scan()
    problems = []
    for package, count in sorted(counts.items()):
        allowed = BUDGET.get(package, 0)
        if count > allowed:
            problems.append(f"{package}::{count} 处（预算 {allowed}）")
    if args.write:
        for package, count in counts.items():
            BUDGET[package] = min(BUDGET.get(package, count), count)
        print("预算：", BUDGET)
        return 0
    if problems:
        print("@@@ `::` 预算超了：")
        for problem in problems:
            print("  -", problem)
        print("把符号变成公开面，或在提交里下调别处并说明理由。")
        return 1
    print("@@@ `::` 预算未超（当前：%s）" %
          ", ".join(f"{p}={n}" for p, n in sorted(counts.items())))
    return 0


if __name__ == "__main__":
    sys.exit(main())
