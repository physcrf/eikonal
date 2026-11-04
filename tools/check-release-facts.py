#!/usr/bin/env python3
"""发布前的事实核对（Q1-D4）：把「季度核对」从口头流程变成一条命令。

回答十个能从仓库本身判定、但很容易过期的发布事实：

   1. documentation/status.md 顶部有「最后核对：YYYY-MM-DD」，且日期不比最近一次
      发布说明的日期更早；
   2. status.md 写的核心版本 `vX.Y.Z` 在 git tag 里真的存在；
   3. CHANGELOG.md 有该版本的段；
   4. documentation/releases/X.Y.Z.md 存在（发布说明不能只活在 CHANGELOG 里）；
   5. CHANGELOG、status、releases 三处的版本号一致；
   6. 运行时 API 版本与代码一致（调 tools/check-doc-facts.py）；
   7. 审计计数与源码一致（同上）；
   8. 九个同级包的清单齐全（eikonal-package.sexp 且带 :api-version）；
   9. 文档链接与 Makefile 目标都存在（调 tools/check-doc-links.py）；
  10. 最近一份发布说明里记了 `CHECK-ALL-OK` 或 `release-check` 的验证结果。

前九条是机器能判的；第十条只确认**记录在不在**，不替人判断这次到底跑没跑。

用法：
    python3 tools/check-release-facts.py
    python3 tools/check-release-facts.py --verbose
"""

import datetime
import re
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
SIBLINGS = ROOT.parent
issues = []


def read(path):
    return (ROOT / path).read_text(encoding="utf-8")


def add(message):
    issues.append(message)


def status_file():
    return read("documentation/status.md")


def latest_release_version():
    """status.md 顶部「核心（含内置主题与 `eikonal.typesetting`）为 `0.3.1`」那一句。"""
    match = re.search(r"核心（含内置主题与 `eikonal\.typesetting`）为 `(\d+\.\d+\.\d+)`",
                      status_file())
    if not match:
        match = re.search(r"版本：核心（[^`]*）为 `v?(\d+\.\d+\.\d+)`", status_file())
    return match.group(1) if match else None


def fact_check_date():
    match = re.search(r"最后核对：(\d{4})-(\d{2})-(\d{2})", status_file())
    if not match:
        add("status.md：找不到「最后核对：YYYY-MM-DD」")
        return None
    try:
        return datetime.date(int(match.group(1)), int(match.group(2)), int(match.group(3)))
    except ValueError:
        add(f"status.md：最后核对日期不合法：{match.group(0)}")
        return None


def fact_release_date(version):
    path = ROOT / "documentation" / "releases" / f"{version}.md"
    if not path.exists():
        return None
    match = re.search(r"(\d{4})-(\d{2})-(\d{2})\s*发布", path.read_text(encoding="utf-8"))
    if not match:
        add(f"releases/{version}.md：找不到「YYYY-MM-DD 发布」")
        return None
    return datetime.date(int(match.group(1)), int(match.group(2)), int(match.group(3)))


def fact_tag(version):
    tags = subprocess.run(["git", "-C", str(ROOT), "tag", "-l"], capture_output=True,
                          text=True, check=False).stdout.split()
    if f"v{version}" not in tags:
        add(f"git tag 里没有 v{version}（status.md 说核心就是这个版本）")


def fact_changelog(version):
    text = read("CHANGELOG.md")
    if not re.search(rf"^\#\#.*{re.escape(version)}", text, re.M):
        add(f"CHANGELOG.md：没有 {version} 的段")


def fact_release_doc(version):
    path = ROOT / "documentation" / "releases" / f"{version}.md"
    if not path.exists():
        add(f"documentation/releases/{version}.md：不存在")
    return path if path.exists() else None


def fact_versions_agree(version):
    text = read("CHANGELOG.md")
    changelog_versions = re.findall(r"^\#\#.*?\b(\d+\.\d+\.\d+)\b", text, re.M)
    if changelog_versions and changelog_versions[0] != version:
        add(f"CHANGELOG 最新段是 {changelog_versions[0]}，status.md 是 {version}")
    release_docs = sorted(p.stem for p in (ROOT / "documentation" / "releases").glob("*.md"))
    if release_docs and release_docs[-1] != version:
        add(f"releases/ 里最新发布说明是 {release_docs[-1]}，status.md 是 {version}")


def fact_tool(script, label):
    result = subprocess.run([sys.executable, str(ROOT / "tools" / script)],
                            capture_output=True, text=True, check=False)
    if result.returncode != 0:
        for line in result.stdout.splitlines():
            if line.strip():
                add(f"{label}：{line.strip()}")


def fact_package_manifests():
    manifests = sorted(SIBLINGS.glob("eikonal.*/eikonal-package.sexp"))
    if len(manifests) != 9:
        add(f"九个同级包清单：找到 {len(manifests)} 个（期望 9）")
    for manifest in manifests:
        if ":api-version" not in manifest.read_text(encoding="utf-8"):
            add(f"{manifest}：没有 :api-version")


def fact_release_verification(release_doc):
    if release_doc is None:
        return
    text = release_doc.read_text(encoding="utf-8")
    if "CHECK-ALL-OK" not in text and "release-check" not in text:
        add(f"{release_doc.name}：没有记 CHECK-ALL-OK / release-check 的验证结果")


def main():
    verbose = "--verbose" in sys.argv
    version = latest_release_version()
    if version is None:
        add("status.md：读不出核心版本")
    checked = 0
    if version:
        check_date = fact_check_date()
        release_date = fact_release_date(version)
        if check_date and release_date and check_date < release_date:
            add(f"status.md 的最后核对 {check_date} 早于 {version} 的发布日 {release_date}")
        fact_tag(version)
        fact_changelog(version)
        release_doc = fact_release_doc(version)
        fact_versions_agree(version)
        fact_tool("check-doc-facts.py", "文档事实")
        fact_package_manifests()
        fact_tool("check-doc-links.py", "文档链接")
        fact_release_verification(release_doc)
        checked = 10
    if issues:
        for issue in issues:
            print(f"@@@ 失败 {issue}")
        return 1
    print(f"@@@ 发布事实核对通过（{checked} 条，版本 {version}）")
    if verbose:
        print(f"最后核对：{fact_check_date()}；发布说明：releases/{version}.md")
    return 0


if __name__ == "__main__":
    sys.exit(main())
