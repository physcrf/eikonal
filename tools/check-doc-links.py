#!/usr/bin/env python3
"""检查文档里的链接与命令能不能真的落地（Q1-D3）。

只查能从仓库本身判定的东西：

  * Markdown 相对链接指向的文件/目录存在（外部 URL、页内锚点、绝对路径不查；
    归档包里的旧文档不查 —— 它们按设计留在 tarball 里）；
  * `sh` / `bash` 代码块里出现的 `./dev/xxx`、`dev/xxx` 脚本存在；
  * `make <target>` 的目标在 Makefile 里真的定义了（`.PHONY` 与规则都算）。

不修文档、不联网。有问题非零退出，让门禁拦住。

用法：
    python3 tools/check-doc-links.py            # 查本仓（门禁用这个）
    python3 tools/check-doc-links.py --root .   # 查指定 checkout（包仓共用）
    python3 tools/check-doc-links.py --verbose  # 打印检查过的文件数
    python3 tools/check-doc-links.py --self-test
        临时造一个带坏链的 md，确认它真的会报错（证明这条门禁不是永远绿）
"""

import argparse
import re
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]

# 归档目录：文档已经打包/移走，链接按设计可能指向旧路径；不参与检查。
SKIP_DIRS = ("documentation/archive", "documentation/history",
             "documentation/releases", "docs/archive", "docs/history")
# 历史记录按设计保留旧命令（CHANGELOG/MIGRATION/COMPATIBILITY）。
SKIP_FILES = {"CHANGELOG.md", "MIGRATION.md", "COMPATIBILITY.md"}
# 跨仓目标（在 ../eikonal.* 的 Makefile 里）与已拆的周检；不是本仓的 make 目标。
EXTERNAL_TARGETS = {"packages", "audit-weekly", "..."}

LINK = re.compile(r"\[[^\]]*\]\(([^)\s]+)(?:\s+\"[^\"]*\")?\)")
FENCE = re.compile(r"^\s*(```+|~~~+)\s*([A-Za-z0-9_+-]*)")
SCRIPT_COMMAND = re.compile(r"(?:^|\s)(?:\./)?(dev/[A-Za-z0-9_.-]+\.sh)\b")
MAKE_COMMAND = re.compile(r"(?:^|\s)make\s+(?:-[A-Za-z]\s+\S+\s+)*([A-Za-z0-9_.-]+)")
CD_MAKE = re.compile(r"cd\s+([A-Za-z0-9_./-]+)\s*&&\s*make\s+"
                     r"(?:-[A-Za-z]\s+\S+\s+)*([A-Za-z0-9_.-]+)")
INLINE_CODE = re.compile(r"`([^`]+)`")

# 这些不是路径，是文档里的占位符（例如 `[URL](URL)` 这种模板行）。
NOT_A_PATH = re.compile(r"^[A-Z][A-Z_]+$")


def tracked_markdown():
    """跟踪的 md；不是 git 树（包归档、解包出来的副本）时退化成按目录扫。"""
    try:
        out = subprocess.check_output(["git", "-C", str(ROOT), "ls-files", "-z", "*.md"],
                                      stderr=subprocess.DEVNULL)
        return [item for item in out.decode("utf-8").split("\0") if item]
    except (OSError, subprocess.CalledProcessError):
        return [str(path.relative_to(ROOT)) for path in ROOT.rglob("*.md")
                if ".git" not in path.parts]


MAKEFILE = None  # main() sets this when --makefile is given; default ROOT/Makefile


def makefile_targets(makefile):
    if not makefile.exists():
        return set()
    text = makefile.read_text(encoding="utf-8")
    targets = set()
    for line in text.splitlines():
        match = re.match(r"^([A-Za-z0-9_.-]+)\s*:", line)
        if match:
            targets.add(match.group(1))
    phony = re.search(r"^\.PHONY:(.*)$", text, re.M)
    if phony:
        targets.update(phony.group(1).split())
    return targets


def make_targets():
    return makefile_targets(MAKEFILE or (ROOT / "Makefile"))


def iter_code_blocks(text):
    """产出 (是否代码块, 语言, 行)。围栏行本身算代码块开始/结束标记，一并产出。"""
    fence = None
    language = ""
    for number, line in enumerate(text.splitlines(), 1):
        match = FENCE.match(line)
        if fence is None:
            if match:
                fence = match.group(1)
                language = (match.group(2) or "").lower()
                yield number, True, language, line
            else:
                yield number, False, "", line
        else:
            if match and match.group(1).startswith(fence):
                yield number, True, language, line
                fence = None
                language = ""
            else:
                yield number, True, language, line


def local_make_targets(base, targets):
    """主 Makefile targets + 文档所在子项目最近的 Makefile targets。"""
    result = set(targets)
    directory = base
    while True:
        makefile = directory / "Makefile"
        if makefile.exists():
            result.update(makefile_targets(makefile))
            break
        if directory == ROOT or directory.parent == directory:
            break
        directory = directory.parent
    return result


def check_file(relative, problems, targets):
    if relative in SKIP_FILES:
        return
    path = ROOT / relative
    text = path.read_text(encoding="utf-8", errors="replace")
    base = path.parent
    local_targets = local_make_targets(base, targets)
    for number, in_code, language, line in iter_code_blocks(text):
        if in_code:
            if language in ("sh", "bash", "shell", "console"):
                for match in SCRIPT_COMMAND.finditer(line):
                    script = match.group(1)
                    if not (ROOT / script).is_file():
                        problems.append(f"{relative}:{number} 命令引用了不存在的脚本：{script}")
                cd_matches = list(CD_MAKE.finditer(line))
                if cd_matches:
                    for match in cd_matches:
                        directory, target = match.group(1), match.group(2)
                        sub_targets = makefile_targets(ROOT / directory / "Makefile")
                        if target not in sub_targets:
                            problems.append(
                                f"{relative}:{number} {directory}/Makefile 没有目标：{target}")
                else:
                    for match in MAKE_COMMAND.finditer(line):
                        target = match.group(1)
                        if target not in local_targets:
                            problems.append(f"{relative}:{number} make 目标不存在：{target}")
            continue
        for span in INLINE_CODE.findall(line):
            span = span.strip()
            if not span.startswith("make "):
                continue
            match = MAKE_COMMAND.search(span)
            if (match and match.group(1) not in local_targets
                    and match.group(1) not in EXTERNAL_TARGETS):
                problems.append(f"{relative}:{number} 行内 make 目标不存在："
                                f"{match.group(1)}")
        for match in LINK.finditer(line):
            target = match.group(1).strip()
            if target.startswith(("http://", "https://", "mailto:", "ftp://", "#")):
                continue
            if NOT_A_PATH.match(target):
                continue
            if target.startswith("/"):
                continue
            target = target.split("#", 1)[0].strip()
            if not target or "/" not in target and "." not in target:
                continue
            # 指向同级 checkout（../eikonal.harness 等）的链接是刻意的跨仓引用：
            # 只要那个文件真的在，就算合法；找不到才算坏链。
            resolved = (base / target).resolve()
            if not resolved.exists():
                problems.append(f"{relative}:{number} 链接目标不存在：{target}")


def self_test():
    """造一个带坏链的文档，确认检查器会报错；跑完删掉。"""
    probe = ROOT / ".doc-links-selftest.md"
    probe.write_text(
        "临时探针，不参与提交。\n\n[坏链](documentation/definitely-not-here.md)\n"
        "\n```sh\n./dev/definitely-not-a-script.sh\n```\n",
        encoding="utf-8")
    try:
        problems = []
        check_file(probe.name, problems, make_targets())
    finally:
        probe.unlink()
    missing_link = any("链接目标不存在" in problem for problem in problems)
    missing_script = any("不存在的脚本" in problem for problem in problems)
    for problem in problems:
        print(problem)
    print(f"@@@ 自检：坏链 {'被抓住' if missing_link else '没被抓住'}；"
          f"坏脚本 {'被抓住' if missing_script else '没被抓住'}")
    return 0 if (missing_link and missing_script) else 1


def main(argv=None):
    global ROOT, MAKEFILE
    parser = argparse.ArgumentParser(description="检查文档链接、脚本与 make 目标。")
    parser.add_argument("--root", default=None,
                        help="要检查的 checkout（默认是本脚本所在仓库）")
    parser.add_argument("--makefile", default=None,
                        help="make 目标所在的 Makefile（默认 ROOT/Makefile）")
    parser.add_argument("--verbose", action="store_true")
    parser.add_argument("--self-test", action="store_true")
    args = parser.parse_args(argv)
    if args.root:
        ROOT = Path(args.root).resolve()
        if not (ROOT / "Makefile").exists() and not (ROOT / ".git").exists():
            print(f"@@@ 不是 checkout：{ROOT}")
            return 2
    if args.makefile:
        MAKEFILE = Path(args.makefile).resolve()
    if args.self_test:
        return self_test()
    targets = make_targets()
    problems = []
    files = [name for name in tracked_markdown()
             if not any(name.startswith(prefix) for prefix in SKIP_DIRS)]
    for name in files:
        check_file(name, problems, targets)
    for problem in problems:
        print(problem)
    if args.verbose:
        print(f"\n检查 {len(files)} 个 Markdown 文件；{len(problems)} 处问题；"
              f"Makefile 目标 {len(targets)} 个；root={ROOT}")
    if problems:
        return 1
    print(f"@@@ 文档链接与命令一致（{ROOT.name}）")
    return 0


if __name__ == "__main__":
    sys.exit(main())
