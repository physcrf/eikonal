#!/usr/bin/env python3
"""承重提交的「不变量 + 验证」trailer 检查（Q2-C3）。

风格有 check-style.py，行为有门禁；缺的是「这次改动碰了哪条不变量」的复核记录。
规则见 dev/review-invariants.md 与 engineering-roadmap.md §2（C3）：

  * 承重提交 = 改到 document / 事务 / 缓存 / 绘制 / 门禁 / API 的提交；
  * 每条承重提交的信息里要有 `Invariant:` 和 `Verified:` 两行（也认中文
    `不变量：` / `验证：`）；
  * 判据：最近 20 个承重提交里，缺 trailer 的 ≤ 2。

现在默认**只告警**（退出码 0），门禁里也只告警。2026-11-20 起，新提交由
`dev/hooks/commit-msg`（`make hooks` 安装）在写提交那一刻强制；历史窗口里的
缺口随「最近 20 个承重提交」滚动自然清掉，不再用 `--strict` 卡住整条门禁——
那会把一次打字改动挡在结构段，且与「开发期不跑门禁」的规矩互相打架。

用法：
  tools/check-commit-trailers.py               # 告警：打印最近 20 个承重提交的缺口
  tools/check-commit-trailers.py --strict      # 缺口 > 2 时非零退出（发版前可手动跑）
  tools/check-commit-trailers.py --last 30     # 看更多
  tools/check-commit-trailers.py --all         # 不限承重路径（看全仓）
"""
import argparse
import subprocess
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from commit_rules import (HEAVY_PREFIXES, INVARIANT_RE, REMOVED_RE,
                          VERIFIED_RE, is_heavy)

ROOT = Path(__file__).resolve().parents[1]


def git(*args):
    result = subprocess.run(["git", "-C", str(ROOT), *args],
                            capture_output=True, text=True, check=False)
    if result.returncode != 0:
        raise SystemExit(f"git {' '.join(args)} 失败：{result.stderr.strip()}")
    return result.stdout


def commits(limit, since=None):
    args = ["log", f"-n{limit}", "--format=%H"]
    if since:
        args.append(f"--since={since}")
    for line in git(*args).splitlines():
        yield line.strip()


def message(sha):
    return git("show", "-s", "--format=%B", sha)


def changed_files(sha):
    out = git("show", "--name-only", "--format=", sha)
    return [line.strip() for line in out.splitlines() if line.strip()]


def heavy(files):
    return is_heavy(files)


def subject(sha):
    return git("show", "-s", "--format=%s", sha).strip()


def deleted_files(sha):
    out = git("show", "--name-status", "--format=", sha)
    result = []
    for line in out.splitlines():
        parts = line.split("\t")
        if len(parts) >= 2 and parts[0].startswith("D"):
            result.append(parts[1])
    return result


def main():
    parser = argparse.ArgumentParser(description=__doc__,
                                     formatter_class=argparse.RawTextHelpFormatter)
    parser.add_argument("--strict", action="store_true",
                        help="缺口 > 2 时退出 1")
    parser.add_argument("--last", type=int, default=20,
                        help="看最近多少个承重提交（默认 20）")
    parser.add_argument("--scan", type=int, default=400,
                        help="最多往下翻多少个提交去找承重提交（默认 400）")
    parser.add_argument("--all", action="store_true",
                        help="不按承重路径过滤，检查所有提交")
    parser.add_argument("--since", metavar="DATE",
                        help="只看 DATE 之后的提交（钩子安装后立的新账）")
    args = parser.parse_args()

    checked = 0
    missing = []
    removals = 0
    removal_missing = []
    for sha in commits(args.scan, args.since):
        files = changed_files(sha)
        if not args.all and not heavy(files):
            continue
        checked += 1
        text = message(sha)
        gaps = []
        if not INVARIANT_RE.search(text):
            gaps.append("Invariant")
        if not VERIFIED_RE.search(text):
            gaps.append("Verified")
        if gaps:
            missing.append((sha[:10], subject(sha), gaps))
        deleted = deleted_files(sha)
        if deleted:
            removals += 1
            if not REMOVED_RE.search(text):
                removal_missing.append((sha[:10], subject(sha), deleted))
        if checked >= args.last:
            break

    print(f"commit trailers: 承重提交 {checked} 个，缺 trailer {len(missing)} 个"
          f"（判据 ≤ 2，{dev_note(args)}）")
    for sha, title, gaps in missing:
        print(f"  {sha} 缺 {'/'.join(gaps)}  {title}")
    print(f"commit trailers: 删除类提交 {removals} 个，缺 Removed 说明 "
          f"{len(removal_missing)} 个（判据 ≤ 2）")
    for sha, title, deleted in removal_missing:
        print(f"  {sha} 删了 {len(deleted)} 个文件但没写 Removed:  {title}")

    if args.strict and (len(missing) > 2 or len(removal_missing) > 2):
        print("commit trailers: FAIL（承重提交缺 trailer 或删除类缺 Removed 说明超过 2 个）",
              file=sys.stderr)
        return 1
    return 0


def dev_note(args):
    return "全仓" if args.all else "只数承重路径"


if __name__ == "__main__":
    sys.exit(main())
