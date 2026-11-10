#!/usr/bin/env python3
"""`dev/check-all.sh --changed` 的审计选择器。

流程：git diff → 文件 → dev/audits/manifest.sexp → 审计名。

  stdout  每行一个要跑的审计名（可能为空：只改了文档）
  stderr  未映射的文件与回落说明
  退出码  0 = 已映射（空集合法）；3 = 有未映射文件，调用方应回落 --full；
          2 = 用法或清单错误

清单只映射「承重」审计；没列进 `:audits` 的审计自动算未映射，命中它们的改动
（以及任何没映射的文件）会让调用方回落 `--full`。门禁是唯一注册表，新增审计
只需接进 `check-all.sh`；`check-audit-contract` 会拦 README / groups / manifest 的漂移。
"""

import argparse
import fnmatch
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
MANIFEST = ROOT / "dev" / "audits" / "manifest.sexp"


def tokenize(text):
    tokens = []
    i, n = 0, len(text)
    while i < n:
        c = text[i]
        if c in " \t\r\n":
            i += 1
        elif c == ";":
            while i < n and text[i] != "\n":
                i += 1
        elif c in "()":
            tokens.append(c)
            i += 1
        elif c == '"':
            i += 1
            buf = []
            while i < n and text[i] != '"':
                if text[i] == "\\" and i + 1 < n:
                    i += 1
                buf.append(text[i])
                i += 1
            i += 1
            tokens.append("".join(buf))
        else:
            j = i
            while j < n and text[j] not in ' \t\r\n()";':
                j += 1
            tokens.append(text[i:j])
            i = j
    return tokens


def read_form(tokens, pos=0):
    token = tokens[pos]
    if token == "(":
        pos += 1
        items = []
        while tokens[pos] != ")":
            item, pos = read_form(tokens, pos)
            items.append(item)
        return items, pos + 1
    if token == ")":
        raise ValueError("unexpected )")
    return token, pos + 1


def plist(items):
    if not isinstance(items, list) or len(items) % 2:
        raise ValueError(f"不是 plist：{items!r}")
    return {items[i]: items[i + 1] for i in range(0, len(items), 2)}


def load_manifest():
    data = read_form(tokenize(MANIFEST.read_text(encoding="utf-8")))[0]
    meta = plist(data)
    if meta.get(":format") != "1":
        raise ValueError("manifest 的 :format 不是 1")
    audits = []
    for entry in meta.get(":audits", []):
        item = plist(entry)
        audits.append(
            {
                "name": item[":name"],
                "paths": item.get(":paths", []),
                "reason": item.get(":reason", ""),
            }
        )
    return audits, meta.get(":no-audit-paths", [])


def changed_files(base, paths_file):
    if paths_file:
        raw = Path(paths_file).read_text(encoding="utf-8").splitlines()
        return [line.strip() for line in raw if line.strip() and not line.startswith("#")]
    result = subprocess.run(
        ["git", "-C", str(ROOT), "diff", "--name-only", "--no-renames", base],
        capture_output=True,
        text=True,
    )
    if result.returncode != 0:
        raise SystemExit(f"@@@ git diff 失败：{result.stderr.strip()}")
    # 未跟踪的新文件也算改动：新模块往往就是先出现、还没 git add。
    untracked = subprocess.run(
        ["git", "-C", str(ROOT), "ls-files", "--others", "--exclude-standard"],
        capture_output=True,
        text=True,
    )
    if untracked.returncode != 0:
        raise SystemExit(f"@@@ git ls-files 失败：{untracked.stderr.strip()}")
    return sorted(set(result.stdout.splitlines()) | set(untracked.stdout.splitlines()))


def path_matches(path, pattern):
    if "*" in pattern or "?" in pattern:
        return fnmatch.fnmatch(path, pattern)
    if pattern.endswith("/"):
        return path.startswith(pattern)
    return path == pattern


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--base", default="HEAD", help="git 基线（默认 HEAD，含工作区改动）")
    parser.add_argument(
        "--paths-file",
        help="不跑 git，直接从文件读改动列表（一行一个；测试用）",
    )
    args = parser.parse_args()

    try:
        audits, no_audit = load_manifest()
    except (OSError, ValueError, IndexError) as error:
        print(f"@@@ 读 manifest 失败：{error}", file=sys.stderr)
        return 2

    try:
        files = changed_files(args.base, args.paths_file)
    except (OSError, SystemExit) as error:
        print(f"@@@ 取改动列表失败：{error}", file=sys.stderr)
        return 2
    if not files:
        return 0

    def audit_paths():
        for audit in audits:
            for pattern in audit["paths"]:
                yield pattern

    selected = sorted(
        {
            audit["name"]
            for audit in audits
            if any(
                path_matches(path, pattern)
                for path in files
                for pattern in audit["paths"]
            )
        }
    )

    known = list(audit_paths())
    unmapped = [
        path
        for path in files
        if not any(path_matches(path, pattern) for pattern in known)
        and not any(path_matches(path, pattern) for pattern in no_audit)
    ]
    if unmapped:
        for path in unmapped:
            print(f"@@@ 未映射 {path}", file=sys.stderr)
        print(
            f"@@@ --changed：{len(unmapped)} 个文件没有映射，回落 --full",
            file=sys.stderr,
        )
        return 3

    for name in selected:
        print(name)
    return 0


if __name__ == "__main__":
    sys.exit(main())
