#!/usr/bin/env python3
"""检查文档里最容易漂移的事实。

只查能从源码/清单直接算出来的东西：

  * 审计脚本数、--full 的审计数；
  * 运行时 API 版本（+RUNTIME-API-VERSION+）；
  * 九个同级包的清单 :API-VERSION。

不生成文档，也不改文档；不一致就非零退出，让门禁拦住。
"""

import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
AUDITS = ROOT / "dev" / "audits"
SIBLINGS = ROOT.parent

issues = []


def read(path):
    return (ROOT / path).read_text(encoding="utf-8")


def add(message):
    issues.append(message)


def audit_counts():
    lisp = len(list(AUDITS.glob("check-*.lisp")))
    shell = len(list(AUDITS.glob("check-*.sh")))
    gate = len(re.findall(r"^\s+run_audit\s+\S+", read("dev/check-all.sh"), re.M))

    readme = read("dev/audits/README.md")
    match = re.search(
        r"共 (\d+) 个 `check-\*\.lisp` \+ (\d+) 个 `check-\*\.sh`；"
        r"`--full` 跑其中 (\d+) 个",
        readme,
    )
    if not match:
        add("dev/audits/README.md：找不到审计计数行")
    else:
        doc_lisp, doc_shell, doc_gate = map(int, match.groups())
        if (doc_lisp, doc_shell, doc_gate) != (lisp, shell, gate):
            add(
                "dev/audits/README.md 计数过期："
                f"文档 {doc_lisp} lisp / {doc_shell} sh / {doc_gate} 门禁，"
                f"实际 {lisp} lisp / {shell} sh / {gate} 门禁"
            )

    index = re.search(r"## 审计索引（(\d+) 个脚本；`--full` 跑 (\d+) 个）", readme)
    if not index:
        add("dev/audits/README.md：找不到审计索引计数行")
    else:
        doc_total, doc_gate = map(int, index.groups())
        if (doc_total, doc_gate) != (lisp + shell, gate):
            add(
                "dev/audits/README.md 索引计数过期："
                f"文档 {doc_total} / {doc_gate}，实际 {lisp + shell} / {gate}"
            )

    status = read("documentation/status.md")
    status_match = re.search(
        r"`--full` 跑 (\d+) 个（(\d+) 个 `\.lisp` \+ (\d+) 个 `\.sh`）", status
    )
    if not status_match:
        add("documentation/status.md：找不到 --full 审计计数行")
    else:
        doc_gate, doc_lisp, doc_shell = map(int, status_match.groups())
        # 3 个跨仓审计由 make packages 调用，不在 check-all.sh 里。
        if (doc_gate, doc_lisp, doc_shell) != (gate, lisp - 3, shell):
            add(
                "documentation/status.md 审计计数过期："
                f"文档 {doc_gate}/{doc_lisp}/{doc_shell}，"
                f"实际门禁 {gate}，核心 lisp {lisp - 3}，sh {shell}"
            )


def runtime_api():
    manifest = read("code/package/manifest.lisp")
    match = re.search(r"defparameter \+runtime-api-version\+\s+(\d+)", manifest)
    if not match:
        add("code/package/manifest.lisp：找不到 +runtime-api-version+")
        return None
    current = int(match.group(1))

    status = read("documentation/status.md")
    versions = [int(v) for v in re.findall(r"运行时 API \*\*v(\d+)\*\*", status)]
    if not versions:
        add("documentation/status.md：找不到「运行时 API **vN**」")
    elif max(versions) != current:
        add(
            "documentation/status.md 运行时 API 过期："
            f"文档最高 v{max(versions)}，实际 v{current}"
        )

    compatibility = read("COMPATIBILITY.md")
    comp_versions = [int(v) for v in re.findall(r"运行时 API (\d+)", compatibility)]
    if not comp_versions:
        add("COMPATIBILITY.md：找不到运行时 API 版本")
    elif max(comp_versions) != current:
        add(
            "COMPATIBILITY.md 运行时 API 过期："
            f"文档最高 {max(comp_versions)}，实际 {current}"
        )
    return current


def package_api_versions(current):
    manifests = sorted(SIBLINGS.glob("eikonal.*/eikonal-package.sexp"))
    if not manifests:
        print("@@@ 跳过包清单：没有同级 eikonal.* checkout")
        return

    actual = {}
    for path in manifests:
        match = re.search(r":api-version\s+(\d+)", path.read_text(encoding="utf-8"))
        if not match:
            add(f"{path}：找不到 :api-version")
            continue
        name = path.parent.name[len("eikonal.") :]
        actual[name] = int(match.group(1))

    status = read("documentation/status.md")
    line = re.search(r"清单 API 版本：(.+?)。", status)
    if not line:
        add("documentation/status.md：找不到「清单 API 版本」行")
        return

    documented = {}
    for group in line.group(1).split("，"):
        match = re.fullmatch(r"([a-z/]+)\s+(\d+)", group.strip())
        if not match:
            add(f"documentation/status.md：清单 API 版本分组读不懂：{group!r}")
            continue
        for name in match.group(1).split("/"):
            documented[name] = int(match.group(2))

    if documented != actual:
        add(
            "documentation/status.md 清单 API 版本过期："
            f"文档 {documented}，实际 {actual}"
        )

    for name, version in sorted(actual.items()):
        if current is not None and version > current:
            add(f"{name} 的 :api-version {version} 大于运行时 API {current}")


def main():
    audit_counts()
    current = runtime_api()
    package_api_versions(current)

    if issues:
        for issue in issues:
            print(f"@@@ 失败 {issue}")
        return 1
    print("@@@ 通过 文档事实与源码/清单一致")
    return 0


if __name__ == "__main__":
    sys.exit(main())
