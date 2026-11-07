#!/usr/bin/env python3
"""grouped-audits.py --- 读 dev/audits/groups.sexp，给门禁的分组 runner 供数据。

Cut 3b 的一小块：把能共用一个镜像的审计编成组，由 dev/grouped-audits.lisp
一次加载、顺序执行，省掉每个审计一次的 SBCL 启动与 quickload。

用法：

    dev/grouped-audits.py --list            组名
    dev/grouped-audits.py --files NAME      组内审计文件（空格分隔）
    dev/grouped-audits.py --names NAME      组内审计名（去掉 check- 与 .lisp）
    dev/grouped-audits.py --all-names       所有组内审计名

groups.sexp 的格式：

    (:format 1
     :groups
     ((:name "document-core"
       :audits ("check-document-model.lisp" ...))))

组是**手工策展**的：只有验证过「能共用一个镜像、不互相污染」的审计才进组。
"""

from __future__ import annotations

import argparse
import os
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
GROUPS = os.path.join(ROOT, "dev", "audits", "groups.sexp")


def read_groups(path: str = GROUPS) -> dict[str, list[str]]:
    text = open(path, encoding="utf-8").read()
    groups: dict[str, list[str]] = {}
    # 只解析本文件用到的两键结构；注释先剥掉。
    lines = [line.split(";")[0] for line in text.splitlines()]
    body = "\n".join(lines)
    start = 0
    while True:
        name_at = body.find(':name "', start)
        if name_at < 0:
            break
        name_end = body.find('"', name_at + len(':name "'))
        name = body[name_at + len(':name "'):name_end]
        audits_at = body.find(":audits", name_end)
        if audits_at < 0:
            break
        open_paren = body.find("(", audits_at)
        close = body.find(")", open_paren)
        chunk = body[open_paren + 1:close]
        files = [part.strip().strip('"') for part in chunk.replace("\n", " ").split()
                 if part.strip().strip('"')]
        groups[name] = files
        start = close
    return groups


def audit_name(filename: str) -> str:
    base = os.path.basename(filename.strip())
    if base.endswith(".lisp"):
        base = base[:-len(".lisp")]
    if base.startswith("check-"):
        base = base[len("check-"):]
    return base


def main(argv: list[str]) -> int:
    parser = argparse.ArgumentParser()
    group = parser.add_mutually_exclusive_group(required=True)
    group.add_argument("--list", action="store_true")
    group.add_argument("--files")
    group.add_argument("--names")
    group.add_argument("--all-names", action="store_true")
    args = parser.parse_args(argv)

    groups = read_groups()
    if args.list:
        for name in groups:
            print(name)
        return 0
    if args.all_names:
        for files in groups.values():
            for filename in files:
                print(audit_name(filename))
        return 0
    if args.files:
        if args.files not in groups:
            print(f"grouped-audits: 未登记的组 {args.files!r}", file=sys.stderr)
            return 2
        print(" ".join(groups[args.files]))
        return 0
    if args.names:
        if args.names not in groups:
            print(f"grouped-audits: 未登记的组 {args.names!r}", file=sys.stderr)
            return 2
        for filename in groups[args.names]:
            print(audit_name(filename))
        return 0
    return 2


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
