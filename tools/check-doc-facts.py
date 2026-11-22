#!/usr/bin/env python3
"""检查文档里最容易漂移的事实。

只查能从源码/清单直接算出来的东西：

  * 审计脚本数、--full 的审计数；
  * 运行时 API 版本（+RUNTIME-API-VERSION+）；
  * 平台工具数与四档之和（harness-mode.lisp）；
  * B1 的 `ignore-errors` 处数/文件数（error-swallowing allowlist）；
  * 命令调用的白名单条数（check-command-contract 的契约表）；
  * 九个同级包的清单 :API-VERSION；
  * api-stability.md 与 status.md 的导出数/分层数/private 数；
  * api-stability.md 的签名指纹（对 dev/audits/api-surface.sexp）；
  * 当前文档点名的 check-main-surface / mutation 数；
  * 同级包 README/docs/注释里的裸 `.eik`（必须带退役标记）；
  * manifest 的版本史是否写到当前运行时 API。

不一致就非零退出，让门禁拦住；`--fix` 只改写**计数行**（审计数、门禁数、
运行时 API、清单 API 版本、package-index 表格不动），改完再跑一遍确认收敛。
"""

import datetime
import os
import re
import subprocess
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


def note(message):
    """不判红的提示：对账所需的本地产物（full 报告）不在时用。"""
    print(f"@@@ 提示 {message}", file=sys.stderr)


STATUS_FULL_RE = re.compile(
    r"最近一次 full：\*\*(\d{4}-\d{2}-\d{2}) (\d+)/(\d+)\*\*")


def status_full_claim():
    return STATUS_FULL_RE.search(read("documentation/status.md"))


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
        # 门禁里除 .sh 外都是 .lisp；跨仓审计由 make packages 调用，不在门禁里，
        # 所以不能用「全部脚本数减固定 3」。（跨仓名单会变，2026-11-10 是 4 个。）
        if (doc_gate, doc_lisp, doc_shell) != (gate, gate - shell, shell):
            add(
                "documentation/status.md 审计计数过期："
                f"文档 {doc_gate}/{doc_lisp}/{doc_shell}，"
                f"实际门禁 {gate}，核心 lisp {gate - shell}，sh {shell}"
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

    # 这一行以前写「agent 侧 22 个工具 … API v10」，max() 只看别的当前行，
    # 抓不到同一行里的旧版本；单独钉一次。
    for line in status.splitlines():
        if "agent 侧" in line and "个工具" in line:
            stale = re.search(r"API v?(\d+)", line)
            if stale and int(stale.group(1)) != current:
                add(
                    "documentation/status.md 自省行 API 版本过期："
                    f"行内 v{stale.group(1)}，实际 v{current}"
                )

    stale = re.search(r"HEAD 的运行时自省 E0–E6 已升到 (\d+)", status)
    if stale and int(stale.group(1)) != current:
        add(
            "documentation/status.md 发布基线行过期："
            f"HEAD 自省写成 {stale.group(1)}，实际 {current}"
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


def tool_surface():
    """平台工具数：四档列表之和，与 status/chat 的「N 个工具」对账。

    同时核对 status 的四档分解（11/15/21/34）和 chat 的 runtime-dev 数字：
    只对总数会让「档位表写错、总数碰巧对」漏过去。
    """
    text = read("code/chat/harness/harness-mode.lisp")
    by_name = {}
    for match in re.finditer(
        r"\(defparameter \+(action-space-[a-z-]+-tools)\+\s+'\s*\((.*?)\)", text, re.S
    ):
        by_name[match.group(1)] = len(re.findall(r'"[^"]+"', match.group(2)))
    if not by_name:
        add("harness-mode.lisp：找不到四档工具列表")
        return
    total = sum(by_name.values())
    # 四档不是四个列表的简单前缀和：runtime-read 也含 editor-read，
    # runtime-dev 是 editor-act ∪ runtime-read ∪ 写/审计增量。
    try:
        editor = by_name["action-space-editor-read-tools"]
        act = by_name["action-space-editor-act-extra-tools"]
        rread = by_name["action-space-runtime-read-extra-tools"]
        prefix = [editor, editor + act, editor + rread, total]
    except KeyError as missing:
        add(f"harness-mode.lisp：缺工具列表 {missing}")
        return
    status = read("documentation/status.md")
    match = re.search(r"agent 侧 (\d+) 个(?:平台)?工具", status)
    if not match:
        add("documentation/status.md：找不到「agent 侧 N 个平台工具」")
    elif int(match.group(1)) != total:
        add(
            "documentation/status.md 平台工具数过期："
            f"文档 {match.group(1)}，四档之和 {total}"
        )
    tiers = re.search(r"四档 (\d+)/(\d+)/(\d+)/(\d+)", status)
    if not tiers:
        add("documentation/status.md：找不到「四档 a/b/c/d」")
    else:
        documented = [int(group) for group in tiers.groups()]
        if documented != prefix:
            add(
                "documentation/status.md 四档分解过期："
                f"文档 {documented}，源码 {prefix}"
            )
    chat = read("documentation/chat.md")
    match = re.search(r"全部 (\d+) 个工具", chat)
    if match and int(match.group(1)) != total:
        add(
            "documentation/chat.md 平台工具数过期："
            f"文档 {match.group(1)}，四档之和 {total}"
        )
    match = re.search(r"`runtime-dev` (\d+) 个", chat)
    if not match:
        add("documentation/chat.md：找不到「runtime-dev N 个」")
    elif int(match.group(1)) != prefix[-1]:
        add(
            "documentation/chat.md runtime-dev 数过期："
            f"文档 {match.group(1)}，源码 {prefix[-1]}"
        )


def command_contract():
    """命令调用白名单条数：check-command-contract 的契约表 ↔ status。"""
    text = read("dev/audits/check-command-contract.lisp")
    match = re.search(r"\(defparameter \*contract-commands\*\s*'\((.*?)\)\s*\"契约",
                      text, re.S)
    if not match:
        add("check-command-contract.lisp：找不到 *contract-commands* 表")
        return
    count = len(re.findall(r'\("[a-z-]+"', match.group(1)))
    status = read("documentation/status.md")
    match = re.search(r"命令调用限 (\d+) 条白名单", status)
    if match and int(match.group(1)) != count:
        add(
            "documentation/status.md 的命令白名单数过期："
            f"文档 {match.group(1)}，契约表 {count}"
        )


def error_swallowing():
    """B1 的 ignore-errors 处数/文件数与 allowlist 对账。"""
    path = ROOT / "tools" / "error-swallowing-allowlist.txt"
    if not path.exists():
        add("找不到 tools/error-swallowing-allowlist.txt")
        return
    total = 0
    files = 0
    for line in path.read_text(encoding="utf-8").splitlines():
        line = line.strip()
        if not line or line.startswith("#"):
            continue
        parts = line.split()
        if len(parts) != 2:
            add(f"error-swallowing-allowlist.txt 行读不懂：{line!r}")
            continue
        try:
            total += int(parts[0])
            files += 1
        except ValueError:
            add(f"error-swallowing-allowlist.txt 计数不是整数：{line!r}")
    for name, pattern in (
        ("documentation/status.md", r"`ignore-errors`，(\d+) 处 / (\d+) 个文件"),
        ("documentation/engineering-roadmap.md",
         r"`ignore-errors` \d+ → \*\*(\d+) 处 / (\d+) 个文件\*\*"),
    ):
        text = read(name)
        match = re.search(pattern, text)
        if match and tuple(map(int, match.groups())) != (total, files):
            add(f"{name} 的 ignore-errors 计数过期：文档 {match.groups()}，"
                f"allowlist {total}/{files}")


def status_api_surface():
    """status.md 的「API 面」段与 api-stability.md §5 的当前数字对账。"""
    stability = read("documentation/api-stability.md")
    counts = re.search(
        r"\*\*(\d+) 个导出，共享面 (\d+)、\s*实验面 (\d+)、内部面 (\d+)\*\*",
        stability)
    private = re.search(r"另有 \*\*(\d+) 个 `:private`", stability)
    if not counts or not private:
        add("documentation/api-stability.md：找不到当前导出/private 计数")
        return
    expected = tuple(map(int, counts.groups())) + (int(private.group(1)),)
    status = read("documentation/status.md")
    match = re.search(
        r"\*\*API 面\*\*：`eikonal\.api` 导出 (\d+) 个符号（(\d+) / (\d+) / (\d+)，"
        r".*?另有 (\d+) 个 `:private`",
        status, re.S)
    if not match:
        add("documentation/status.md：找不到「API 面」当前计数段")
        return
    actual = tuple(map(int, match.groups()))
    if actual != expected:
        add(
            "documentation/status.md 的 API 面过期："
            f"文档 {actual}，api-stability.md {expected}"
        )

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


def package_index():
    """package-index.md 的表格要与九个清单一致（名/目录/版本/API/系统/入口系统）。"""
    path = ROOT / "documentation" / "package-index.md"
    if not path.exists():
        add("documentation/package-index.md：不存在")
        return
    table = {}
    for line in path.read_text(encoding="utf-8").splitlines():
        if not line.startswith("| "):
            continue
        cells = [cell.strip() for cell in line.strip().strip("|").split("|")]
        if len(cells) < 6 or cells[0] in ("包", "---"):
            continue
        table[cells[0]] = cells
    manifests = sorted(SIBLINGS.glob("eikonal.*/eikonal-package.sexp"))
    if not manifests:
        print("@@@ 跳过包索引：没有同级 eikonal.* checkout")
        return
    actual = {}
    for manifest in manifests:
        text = manifest.read_text(encoding="utf-8")
        name = re.search(r':name\s+"([^"]+)"', text)
        version = re.search(r':version\s+"([^"]+)"', text)
        api = re.search(r":api-version\s+(\d+)", text)
        systems_match = re.search(r":systems\s+\(([^)]*)\)", text)
        entry = re.search(r':entry-system\s+"([^"]+)"', text)
        systems = (
            re.findall(r'"([^"]+)"', systems_match.group(1)) if systems_match else []
        )
        if not (name and version and api and systems and entry):
            add(f"{manifest}：清单字段读不全")
            continue
        actual[name.group(1)] = {
            "dir": manifest.parent.name,
            "version": version.group(1),
            "api": api.group(1),
            "systems": systems,
            "entry": entry.group(1),
        }
    missing = sorted(set(actual) - set(table))
    extra = sorted(set(table) - set(actual))
    if missing or extra:
        add(
            "documentation/package-index.md：包行与清单不一致"
            f"（缺 {missing or '无'}，多 {extra or '无'}）"
        )
    for name in sorted(set(actual) & set(table)):
        cells = table[name]
        expected = actual[name]
        if cells[1] != expected["dir"]:
            add(f"package-index：{name} 目录 {cells[1]!r}，清单 {expected['dir']!r}")
        if cells[2] != expected["version"]:
            add(f"package-index：{name} 版本 {cells[2]!r}，清单 {expected['version']!r}")
        if cells[3] != expected["api"]:
            add(f"package-index：{name} API {cells[3]!r}，清单 {expected['api']!r}")
        documented_systems = [item.strip() for item in cells[4].split("+")]
        if documented_systems != expected["systems"]:
            add(
                f"package-index：{name} 系统 {documented_systems!r}，"
                f"清单 {expected['systems']!r}"
            )
        if cells[5] != expected["entry"]:
            add(f"package-index：{name} 入口系统 {cells[5]!r}，清单 {expected['entry']!r}")


def mutation_counts():
    """当前文档里的 mutation N/N 必须与最近一次报告一致。"""
    report = read("dev/audits/mutation-report.md")
    match = re.search(r"\*\*(\d+)/(\d+) 变红", report)
    if not match:
        add("dev/audits/mutation-report.md：找不到「N/N 变红」")
        return
    expected = (int(match.group(1)), int(match.group(2)))
    for path in ("documentation/status.md",
                 "documentation/engineering-roadmap.md"):
        text = read(path)
        for hit in re.finditer(r"(\d+)/(\d+)\*{0,2}\s*变红", text):
            actual = (int(hit.group(1)), int(hit.group(2)))
            if actual != expected:
                add(f"{path} 的 mutation 计数过期：文档 {actual}，报告 {expected}")


def chat_goal_counts():
    """文档里点名的 check-chat-goal 项数必须等于脚本里的 (check ...) 数。"""
    actual = len(re.findall(r"\(check\s", read("dev/audits/check-chat-goal.lisp")))
    for path in ("CHANGELOG.md", "documentation/status.md"):
        text = read(path)
        matches = re.findall(r"`check-chat-goal`[\s\S]{0,40}?(\d+) 项", text)
        if not matches:
            add(f"{path}：找不到 check-chat-goal 项数")
            continue
        for value in matches:
            if int(value) != actual:
                add(f"{path} 的 check-chat-goal 计数过期：文档 {value}，脚本 {actual}")


def archive_index_coverage():
    """归档 / 任务目录里的每份 .md 都要在对应 README 索引里出现，防漏索引。"""
    for directory, index in (("documentation/archive", "documentation/archive/README.md"),
                             ("documentation/tasks", "documentation/tasks/README.md")):
        text = read(index)
        for path in sorted((ROOT / directory).glob("*.md")):
            if path.name == "README.md":
                continue
            if path.name not in text:
                add(f"{path.relative_to(ROOT)}：没有进 {index} 的索引")


def doc_headers():
    """当前文档必须有状态行和最后核对日期，防止新文档绕过状态登记。"""
    for path in sorted((ROOT / "documentation").glob("*.md")):
        if path.name == "README.md":
            continue
        head = "\n".join(path.read_text(encoding="utf-8", errors="replace").splitlines()[:12])
        if not re.search(r"状态：", head):
            add(f"{path.relative_to(ROOT)}：缺 `状态：` 头")
        if not re.search(r"最后核对：\d{4}-\d{2}-\d{2}", head):
            add(f"{path.relative_to(ROOT)}：缺 `最后核对：YYYY-MM-DD` 头")


def doc_code_paths():
    """当前文档里反引号写的 code/dev/tools 路径必须存在；删除说明可带退役标记。"""
    pattern = re.compile(
        r"`((?:code|dev|tools)/[A-Za-z0-9_./-]+\.(?:lisp|md|sh|py|sexp|asd))`")
    marker = re.compile(r"删|移除|不再|旧|历史|归档|退役|retired|removed", re.I)
    for path in sorted((ROOT / "documentation").glob("*.md")):
        if path.name == "README.md":
            continue
        lines = path.read_text(encoding="utf-8", errors="replace").splitlines()
        for index, line in enumerate(lines):
            for match in pattern.finditer(line):
                target = match.group(1)
                if (ROOT / target).exists():
                    continue
                window = "\n".join(lines[max(0, index - 2): index + 3])
                if not marker.search(window):
                    add(f"{path.relative_to(ROOT)}:{index + 1}: 引用的路径不存在 {target}")


def nested_index_coverage():
    """archive/releases、history、releases、tasks 的每份 .md 都要在索引里。"""
    pairs = (
        ("documentation/archive", "documentation/archive/README.md"),
        ("documentation/archive/releases", "documentation/archive/README.md"),
        ("documentation/history", "documentation/history/README.md"),
        ("documentation/releases", "documentation/releases/README.md"),
        ("documentation/tasks", "documentation/tasks/README.md"),
    )
    for directory, index in pairs:
        text = read(index)
        for path in sorted((ROOT / directory).glob("*.md")):
            if path.name == "README.md":
                continue
            if path.name not in text:
                add(f"{path.relative_to(ROOT)}：没有进 {index} 的索引")


def named_audit_counts():
    """当前文档里点名的 check-main-surface 项数必须等于脚本里的 (check ...) 数。"""
    actual = len(re.findall(r"\(check\s", read("dev/audits/check-main-surface.lisp")))
    for path in ("documentation/autosave.md",):
        text = read(path)
        matches = re.findall(r"`check-main-surface`[^\n]{0,24}?(\d+) 项", text)
        if not matches:
            add(f"{path}：找不到 check-main-surface 项数")
            continue
        for value in matches:
            if int(value) != actual:
                add(f"{path} 的 check-main-surface 计数过期：文档 {value}，脚本 {actual}")


def manifest_version_history(current):
    """+runtime-api-version+ 的 docstring 必须写到当前 vN，避免版本史停更。"""
    if current is None:
        return
    text = read("code/package/manifest.lisp")
    if f"v{current}" not in text:
        add(f"code/package/manifest.lisp 的版本史没写到 v{current}")


def migration_eik_behavior():
    """MIGRATION 必须描述当前行为：旧 .eik 是纯文本，不再有 legacy 只读/另存提示。"""
    text = read("MIGRATION.md")
    for stale in ("只读 legacy", "打开时提示另存", "解除 legacy 只读"):
        if stale in text:
            add(f"MIGRATION.md 仍写着旧的 .eik 行为：{stale}")


def sibling_eik_terms():
    """同级包的 README/docs/注释里，裸 `.eik` 只能是带退役标记的历史说明。"""
    marker = re.compile(r"退役|已删|不再|旧|兼容|历史|legacy|retired|accepted|old", re.I)
    for repo in ("eikonal.latex", "eikonal.image", "eikonal.ebib", "eikonal.eikon",
                 "eikonal.link", "eikonal.math", "eikonal.pdf"):
        base = SIBLINGS / repo
        if not base.is_dir():
            continue
        paths = [base / "README.md"]
        paths += sorted((base / "docs").glob("*.md")) if (base / "docs").is_dir() else []
        paths += sorted(base.glob("*.lisp"))
        for path in paths:
            if not path.is_file():
                continue
            lines = path.read_text(encoding="utf-8", errors="replace").splitlines()
            for index, line in enumerate(lines):
                window = "\n".join(lines[max(0, index - 2): index + 1])
                if re.search(r"eik\s+(package|page|页面|document)", line, re.I):
                    if not marker.search(window):
                        add(f"{path.relative_to(SIBLINGS)}:{index + 1}: 旧 eik 页面措辞没有退役标记")
                if not re.search(r"\.eik(?![a-z])", line):
                    continue
                if not marker.search(window):
                    add(f"{path.relative_to(SIBLINGS)}:{index + 1}: 裸 `.eik` 没有退役标记")


def comment_paths():
    """代码注释里引用的 code/documentation/dev 路径必须存在。"""
    pattern = re.compile(r"(?:code|documentation|dev)/[A-Za-z0-9_./-]+\.(?:lisp|md|sh|py|sexp)")
    for path in sorted((ROOT / "code").rglob("*.lisp")):
        for number, line in enumerate(path.read_text(encoding="utf-8", errors="replace").splitlines(), 1):
            if not line.lstrip().startswith(";"):
                continue
            for match in pattern.finditer(line):
                target = match.group(0).rstrip(".")
                if not (ROOT / target).exists():
                    add(f"{path.relative_to(ROOT)}:{number}: 注释路径不存在 {target}")


def doc_paths():
    """当前文档里反引号包住的 code/documentation/dev 路径必须存在（历史说明除外）。"""
    marker = re.compile(r"删|移除|旧|历史|归档|迁移|retired|removed|archive", re.I)
    paths = sorted((ROOT / "documentation").glob("*.md"))
    paths += [ROOT / "README.md", ROOT / "MIGRATION.md", ROOT / "COMPATIBILITY.md"]
    pattern = re.compile(r"`((?:code|documentation|dev)/[A-Za-z0-9_./-]+\.(?:lisp|md|sh|py|sexp|asd))`")
    for path in paths:
        if not path.is_file():
            continue
        lines = path.read_text(encoding="utf-8", errors="replace").splitlines()
        for index, line in enumerate(lines):
            for match in pattern.finditer(line):
                target = match.group(1)
                if (ROOT / target).exists():
                    continue
                window = "\n".join(lines[max(0, index - 2): index + 2])
                if not marker.search(window):
                    add(f"{path.relative_to(ROOT)}:{index + 1}: 文档路径不存在 {target}")


def eik_terms():
    """eikonal 当前文档里的裸 `.eik` 必须带退役/迁移标记。"""
    marker = re.compile(r"退役|已删|不再|旧|历史|归档|迁移|legacy|retired|removed|old", re.I)
    paths = sorted((ROOT / "documentation").glob("*.md"))
    paths += [ROOT / "README.md", ROOT / "MIGRATION.md", ROOT / "COMPATIBILITY.md"]
    for path in paths:
        if not path.is_file():
            continue
        lines = path.read_text(encoding="utf-8", errors="replace").splitlines()
        for index, line in enumerate(lines):
            if not re.search(r"\.eik(?![a-z])", line):
                continue
            window = "\n".join(lines[max(0, index - 2): index + 2])
            if not marker.search(window):
                add(f"{path.relative_to(ROOT)}:{index + 1}: 裸 `.eik` 没有退役标记")


def documented_commands():
    """当前文档里的 M-x 名字必须是已定义命令，或明确标成“未做/计划”。"""
    docs = sorted((ROOT / "documentation").glob("*.md"))
    docs += [ROOT / "README.md", ROOT / "MIGRATION.md", ROOT / "COMPATIBILITY.md"]
    names = set()
    marker = re.compile(r"未做|不做|尚未|计划|可选|待定|not implemented|planned", re.I)
    for path in docs:
        if not path.is_file():
            continue
        lines = path.read_text(encoding="utf-8", errors="replace").splitlines()
        for index, line in enumerate(lines):
            for match in re.finditer(r"M-x ([A-Za-z0-9_*:./-]+)", line):
                name = match.group(1)
                if name in ("/", "show"):
                    continue
                window = "\n".join(lines[max(0, index - 2): index + 2])
                if marker.search(window):
                    continue
                names.add(name)

    repos = [ROOT] + [p for p in sorted(SIBLINGS.glob("eikonal.*")) if p.is_dir()]
    code = "\n".join(
        p.read_text(encoding="utf-8", errors="replace")
        for repo in repos
        for p in repo.rglob("*.lisp")
        if p.is_file() and "dist" not in p.parts and "_test-state" not in p.parts
    )
    defined = set(re.findall(r"define-user-command\s+\(\s*([a-z0-9-]+)", code))
    defined |= set(re.findall(r"define-internal-command\s+\(\s*(?:com-)?([a-z0-9-]+)", code))
    defined |= set(re.findall(r"define-command\s+\(\s*com-([a-z0-9-]+)", code))
    defined |= {x.lower().replace(" ", "-") for x in re.findall(r':name\s+"([^"]+)"', code)}
    for name in sorted(names - defined):
        add(f"文档里的 M-x {name} 不是已定义命令（也没有未做/计划标记）")


def sibling_readme_versions():
    """同级包 README 里的「包 版本，API vN」必须与清单一致。"""
    for repo in sorted(SIBLINGS.glob("eikonal.*")):
        manifest = repo / "eikonal-package.sexp"
        readme = repo / "README.md"
        if not manifest.is_file() or not readme.is_file():
            continue
        text = readme.read_text(encoding="utf-8", errors="replace")
        manifest_text = manifest.read_text(encoding="utf-8", errors="replace")
        name = re.search(r':name\s+"([^"]+)"', manifest_text)
        version = re.search(r':version\s+"([^"]+)"', manifest_text)
        api = re.search(r":api-version\s+(\d+)", manifest_text)
        if not (name and version and api):
            continue
        for match in re.finditer(r"`?([a-z0-9.-]+)`?\s+(\d+\.\d+\.\d+)，API v(\d+)", text):
            got_name, got_version, got_api = match.groups()
            if (got_version, got_api) != (version.group(1), api.group(1)):
                add(
                    f"{repo.name}/README.md 的清单行过期："
                    f"{got_name} {got_version} API v{got_api}，"
                    f"清单 {name.group(1)} {version.group(1)} API v{api.group(1)}"
                )


def sibling_readme_paths():
    """同级包 README 里的 tests/docs/code 路径必须存在（历史说明除外）。"""
    marker = re.compile(r"删|移除|旧|历史|归档|迁移|retired|removed|archive", re.I)
    repos = [p for p in sorted(SIBLINGS.glob("eikonal.*")) if p.is_dir()]
    for repo in repos:
        readme = repo / "README.md"
        if not readme.is_file():
            continue
        lines = readme.read_text(encoding="utf-8", errors="replace").splitlines()
        for index, line in enumerate(lines):
            for match in re.finditer(r"`((?:tests|docs|code)/[A-Za-z0-9_./-]+\.(?:lisp|md|sh|py|sexp|asd))`", line):
                target = repo / match.group(1)
                if target.exists():
                    continue
                window = "\n".join(lines[max(0, index - 2): index + 2])
                if not marker.search(window):
                    add(f"{repo.name}/README.md:{index + 1}: 路径不存在 {match.group(1)}")


def markdown_test_counts():
    """status/README 里的 markdown 包测试计数必须与脚本里的 (check ...) 数一致。"""
    root = SIBLINGS / "eikonal.markdown" / "tests"
    checks = {
        "check-markdown-table-edges": root / "check-markdown-table-edges.lisp",
        "check-markdown-rewrite": root / "check-markdown-rewrite.lisp",
    }
    actual = {}
    for name, path in checks.items():
        if path.is_file():
            actual[name] = len(re.findall(r"\(check\s", path.read_text(encoding="utf-8")))
    if not actual:
        return
    status = read("documentation/status.md")
    match = re.search(r"`check-markdown-table-edges` (\d+) 项", status)
    if match and actual.get("check-markdown-table-edges") != int(match.group(1)):
        add(
            "documentation/status.md 的 check-markdown-table-edges 计数过期："
            f"文档 {match.group(1)}，脚本 {actual.get('check-markdown-table-edges')}"
        )
    readme = SIBLINGS / "eikonal.markdown" / "README.md"
    if readme.is_file():
        text = readme.read_text(encoding="utf-8", errors="replace")
        match = re.search(r"表格边界 (\d+) 项", text)
        if match and actual.get("check-markdown-table-edges") != int(match.group(1)):
            add(
                "eikonal.markdown/README.md 的表格边界计数过期："
                f"文档 {match.group(1)}，脚本 {actual.get('check-markdown-table-edges')}"
            )
        match = re.search(r"check-markdown-rewrite\.lisp`\s*\n?（(\d+) 项）", text)
        if match and actual.get("check-markdown-rewrite") != int(match.group(1)):
            add(
                "eikonal.markdown/README.md 的 check-markdown-rewrite 计数过期："
                f"文档 {match.group(1)}，脚本 {actual.get('check-markdown-rewrite')}"
            )


def runtime_audit_counts():
    """当前文档里的 check-X N 项，与最近 full 报告的 :checks 对账。"""
    # gate-report.sexp 每次运行都会被重写（--changed / --only 也是）；稳定副本
    # 只由成功的 full 运行更新，优先用它和文档计数对账。
    report = ROOT / "dev" / "gate-report-full.sexp"
    # 冷 checkout / 首次 full 之前没有稳定副本；此时跳过计数对账，让 full 先跑出报告。
    if not report.is_file():
        return
    text = report.read_text(encoding="utf-8")
    checks = {
        m.group(1): int(m.group(2))
        for m in re.finditer(r':name "([^"]+)"[^\n]*?:checks (\d+)', text)
    }
    if not checks:
        return
    for path in (ROOT / "documentation").glob("*.md"):
        if path.name in ("editing-roadmap.md", "formula-nodes.md"):
            continue
        lines = path.read_text(encoding="utf-8", errors="replace").splitlines()
        for index, line in enumerate(lines):
            if "→" in line or "≥" in line:
                continue
            for match in re.finditer(r"check-([a-z0-9-]+)(?:\.lisp)?[^\n]{0,40}?(\d+) 项", line):
                audit, claimed = match.group(1), int(match.group(2))
                if audit not in checks:
                    continue
                if checks[audit] != claimed:
                    add(
                        f"{path.name}:{index + 1}: 的 check-{audit} 计数过期："
                        f"文档 {claimed}，最近 full 报告 {checks[audit]}"
                    )


def full_gate_claims():
    """full 的数字必须是「某一次真实运行」，不是注册表里的当前条数。

    2026-11-20 前这里要求 status 出现 `**<当前注册数>/<当前注册数> CHECK-ALL-OK**`。
    那条判据把「加一个审计」变成了文档债：DL1 的两个新审计因此故意不进
    check-all.sh（见 tasks/DL1-dev-loop.md）。现在改成对账「最近一次 full」：
    加审计不必先伪造一次全绿，而虚报一次不存在的 full 仍然会被抓住。
    """
    claim = status_full_claim()
    if claim is None:
        add("documentation/status.md 没有「最近一次 full：**YYYY-MM-DD N/N**」一行")
        return
    date, ok, total = claim.group(1), int(claim.group(2)), int(claim.group(3))
    if ok != total:
        add(f"documentation/status.md 的「最近一次 full」不是 N/N：{ok}/{total}")
    try:
        age = (datetime.date.today() - datetime.date.fromisoformat(date)).days
    except ValueError:
        add(f"documentation/status.md 的「最近一次 full」日期读不出：{date}")
        return
    if age > 14:
        note(f"「最近一次 full」是 {date}（{age} 天前）；跑一次 --full 再更新")


def last_code_commit_time():
    """最后一次改到代码/门禁/构建入口的提交时间；对账「full 是不是跑过这份代码」。

    文档提交不算：只改 status/CHANGELOG 不该逼着重跑 full。干净 clone 没有 .git 时
    返回 NIL，调用方跳过。
    """
    try:
        out = subprocess.run(
            ["git", "-C", str(ROOT), "log", "-1", "--format=%cI", "--",
             "code", "dev", "tools", "Makefile", "run.sh", "run.lisp"],
            capture_output=True, text=True, check=False)
    except OSError:
        return None
    if out.returncode != 0 or not out.stdout.strip():
        return None
    try:
        return datetime.datetime.fromisoformat(out.stdout.strip())
    except ValueError:
        return None


def latest_gate_run():
    """status 声明的 last full 与 gate-report-full.sexp 必须是同一次运行。"""
    claim = status_full_claim()
    if claim is None:
        return
    report = ROOT / "dev" / "gate-report-full.sexp"
    if not report.is_file():
        # 干净 clone 没有 guide 产物（gitignore）；不能因此判红，但也不能装作对过账。
        note("没有 dev/gate-report-full.sexp（gitignore）——本次跳过 full 对账；"
             "`--full` 成功后会生成稳定副本")
        return
    text = report.read_text(encoding="utf-8")
    started = re.search(r':started "([^"]+)"', text)
    selected = re.search(r":selected (\d+)", text)
    total = re.search(r":total (\d+)", text)
    exit_code = re.search(r":exit (\d+)", text)
    args = re.search(r':args "([^"]*)"', text)
    if not (started and selected and total and exit_code and args):
        add("dev/gate-report-full.sexp 读不出 started/selected/total/exit/args")
        return
    status = read("documentation/status.md")
    date = started.group(1)[:10]
    if claim.group(1) != date:
        add(f"documentation/status.md 的「最近一次 full」是 {claim.group(1)}，"
            f"报告是 {date}")
    claimed = (int(claim.group(2)), int(claim.group(3)))
    actual = (int(selected.group(1)), int(total.group(1)))
    if claimed != actual:
        add("documentation/status.md 的「最近一次 full」计数与报告不符："
            f"文档 {claimed[0]}/{claimed[1]}，报告 {actual[0]}/{actual[1]}")
    if f"`{args.group(1)}`" not in status:
        add(f"documentation/status.md 没写最近 full 报告的门禁参数 `{args.group(1)}`")
    retried = sum(int(n) for n in re.findall(r":retried (\d+)", text))
    if exit_code.group(1) == "0" and f"0 失败 {retried} 重跑" not in status:
        add(f"最近 full 报告 exit 0，但 status.md 没写「0 失败 {retried} 重跑」"
            f"（报告里 :retried 合计 {retried}）")
    # 报告必须是**跑过当前代码**的：只比日期会放过「11-17 的全绿 + 11-21 的代码」。
    # 没有 git 或没有报告时上面的 note 已经说明跳过，这里不假装对过账。
    # 唯一例外：产出第一份报告的 bootstrap 运行（报告还不存在）用环境变量显式放行；
    # 它只跳过这一条新鲜度，所有审计照跑，报告本身仍是真跑出来的。
    if os.environ.get("EIKONAL_DOC_FACTS_ALLOW_STALE") == "1":
        note("EIKONAL_DOC_FACTS_ALLOW_STALE=1：跳过 full 报告新鲜度（bootstrap）")
        return
    last_code = last_code_commit_time()
    if last_code is not None:
        try:
            started_at = datetime.datetime.fromisoformat(started.group(1))
        except ValueError:
            add(f"dev/gate-report-full.sexp 的 started 读不出：{started.group(1)}")
        else:
            if started_at < last_code:
                add("最近 full 报告早于最后一次代码提交（"
                    f"报告 {started.group(1)[:19]}，代码 {last_code.isoformat()[:19]}）；"
                    "跑一次 --full 再更新 status")


def quick_gate():
    """quick-core.txt 必须是已注册的审计，README 的 --quick 计数要一致。"""
    registered = set(re.findall(r"^\s+run_audit\s+(\S+)",
                                read("dev/check-all.sh"), re.M))
    names = []
    for line in read("dev/audits/quick-core.txt").splitlines():
        line = line.strip()
        if not line or line.startswith(";"):
            continue
        names.append(line)
    if len(names) != len(set(names)):
        add("dev/audits/quick-core.txt：有重复审计")
    for name in names:
        if name not in registered:
            add(f"dev/audits/quick-core.txt：{name} 不是 check-all.sh 注册的审计")
    if not names:
        add("dev/audits/quick-core.txt：名单是空的，--quick 会什么都不跑")
    readme = read("dev/audits/README.md")
    match = re.search(r"`--quick` 跑 (\d+) 个核心审计（`quick-core\.txt`）", readme)
    if not match:
        add("dev/audits/README.md：找不到 --quick 计数行")
    elif int(match.group(1)) != len(names):
        add(f"dev/audits/README.md 的 --quick 计数过期：文档 {match.group(1)}，"
            f"实际 {len(names)} 条")


def manifest_mapping_count():
    """dev/audits/README.md 的「只映射了 N 条」必须等于 manifest.sexp 的条目数。"""
    count = len(re.findall(r"^\s*\(:name ", read("dev/audits/manifest.sexp"), re.M))
    readme = read("dev/audits/README.md")
    match = re.search(r"目前只映射了 (\d+) 条承重审计", readme)
    if not match:
        add("dev/audits/README.md 找不到「目前只映射了 N 条承重审计」")
    elif int(match.group(1)) != count:
        add(f"dev/audits/README.md 的映射条数过期：文档 {match.group(1)}，"
            f"manifest.sexp {count}")


def audit_timeouts():
    """status.md 写的单审计/例外/分组超时必须等于 check-all.sh 的默认值。"""
    gate = read("dev/check-all.sh")
    found = {}
    for key, env in (("single", "EIKONAL_AUDIT_TIMEOUT"),
                     ("self", "EIKONAL_SELF_HOSTING_TIMEOUT"),
                     ("recovery", "EIKONAL_RUNTIME_RECOVERY_TIMEOUT"),
                     ("group", "EIKONAL_GROUP_TIMEOUT")):
        match = re.search(env + r":-(\d+)", gate)
        if not match:
            add(f"dev/check-all.sh 里找不到 {env} 的默认值")
        else:
            found[key] = match.group(1)
    if len(found) < 4:
        return
    status = read("documentation/status.md")
    if f"单审计默认 {found['single']}s 超时" not in status:
        add(f"documentation/status.md 没写「单审计默认 {found['single']}s 超时」")
    if found["self"] != found["recovery"]:
        add("check-all.sh 的 self-hosting / runtime-recovery 超时不一致，"
            "文档里的「各 Ns」无法表达")
    elif f"各 {found['self']}s" not in status:
        add(f"documentation/status.md 没写 self-hosting/runtime-recovery「各 {found['self']}s」")
    if f"分组 {found['group']}s" not in status:
        add(f"documentation/status.md 没写「分组 {found['group']}s」超时")


def no_assertion_rows():
    """README 标「无断言」的审计，脚本里不能有 (check ...)；反之会误导人跳过它。"""
    readme = read("dev/audits/README.md")
    for line in readme.splitlines():
        match = re.match(r"\|\s*`check-([a-z0-9-]+)`\s*\|", line)
        if not match or "无断言" not in line:
            continue
        path = AUDITS / f"check-{match.group(1)}.lisp"
        if not path.is_file():
            continue
        text = path.read_text(encoding="utf-8", errors="replace")
        if re.search(r"\(check\s", text):
            add(f"dev/audits/README.md: check-{match.group(1)} 标了「无断言」，"
                "脚本里却有 (check ...)")


def doc_index():
    """当前 documentation/*.md 必须在文档索引里出现，避免孤儿文档。"""
    readme = read("documentation/README.md")
    for path in sorted((ROOT / "documentation").glob("*.md")):
        if path.name == "README.md":
            continue
        if path.name not in readme:
            add(f"documentation/README.md 没有索引 {path.name}")


def fix_counts(files):
    """把审计计数行改写成当前实际值；返回是否改动过。"""
    lisp = len(list(AUDITS.glob("check-*.lisp")))
    shell = len(list(AUDITS.glob("check-*.sh")))
    gate = len(re.findall(r"^\s+run_audit\s+\S+", read("dev/check-all.sh"), re.M))
    changed = False
    readme_path = ROOT / "dev" / "audits" / "README.md"
    readme = readme_path.read_text(encoding="utf-8")
    new_readme = re.sub(
        r"共 \d+ 个 `check-\*\.lisp` \+ \d+ 个 `check-\*\.sh`；`--full` 跑其中 \d+ 个核心审计",
        f"共 {lisp} 个 `check-*.lisp` + {shell} 个 `check-*.sh`；`--full` 跑其中 {gate} 个核心审计",
        readme)
    new_readme = re.sub(
        r"## 审计索引（\d+ 个脚本；`--full` 跑 \d+ 个）",
        f"## 审计索引（{lisp + shell} 个脚本；`--full` 跑 {gate} 个）",
        new_readme)
    if new_readme != readme:
        readme_path.write_text(new_readme, encoding="utf-8")
        changed = True
    status_path = ROOT / "documentation" / "status.md"
    status = status_path.read_text(encoding="utf-8")
    new_status = re.sub(
        r"`--full` 跑 \d+ 个（\d+ 个 `\.lisp` \+ \d+ 个 `\.sh`）",
        f"`--full` 跑 {gate} 个（{gate - shell} 个 `.lisp` + {shell} 个 `.sh`）",
        status)
    if new_status != status:
        status_path.write_text(new_status, encoding="utf-8")
        changed = True
    if changed:
        print("@@@ 已按源码改写文档计数（dev/audits/README.md、documentation/status.md）")
    return changed


def api_surface():
    """api-stability.md 的导出数/分层/签名指纹与 dev/audits/api-surface.sexp 对账。"""
    baseline = ROOT / "dev" / "audits" / "api-surface.sexp"
    if not baseline.exists():
        add("找不到 dev/audits/api-surface.sexp")
        return
    text = baseline.read_text(encoding="utf-8")
    exports = re.search(r":exports\s+(\d+)", text)
    digest = re.search(r':digest\s+"([0-9A-Fa-f]+)"', text)
    if not exports or not digest:
        add("dev/audits/api-surface.sexp：找不到 :exports / :digest")
        return
    actual_exports = int(exports.group(1))
    actual_digest = digest.group(1).upper()

    roadmap = read("documentation/engineering-roadmap.md")
    if f"现 **{actual_exports}**" not in roadmap:
        add("documentation/engineering-roadmap.md：C1 行的「现 **N**」导出数与基线不一致")

    doc = read("documentation/api-stability.md")
    counts = re.search(
        r"\*\*(\d+) 个导出，共享面 (\d+)、\s*实验面 (\d+)、内部面 (\d+)\*\*",
        doc)
    if not counts:
        add("documentation/api-stability.md：找不到导出分层计数行")
    else:
        doc_exports, stable, experimental, internal = map(int, counts.groups())
        if doc_exports != actual_exports:
            add(f"api-stability.md 导出数过期：文档 {doc_exports}，基线 {actual_exports}")
        if stable + experimental + internal != actual_exports:
            add("api-stability.md 分层数之和与导出数不符："
                f"{stable}+{experimental}+{internal} != {actual_exports}")

    fingerprint = re.search(
        r"`dev/audits/api-surface\.sexp`（(\d+) / `([0-9A-Fa-f]+)`）", doc)
    if not fingerprint:
        add("documentation/api-stability.md：找不到签名基线行")
    else:
        doc_exports, doc_digest = int(fingerprint.group(1)), fingerprint.group(2).upper()
        if (doc_exports, doc_digest) != (actual_exports, actual_digest):
            add("api-stability.md 签名基线过期："
                f"文档 {doc_exports}/{doc_digest}，"
                f"基线 {actual_exports}/{actual_digest}")


def audit_check_counts():
    """status.md 里点名审计的 check 数与脚本里的 (check ...) 数量对账。"""
    text = read("dev/audits/check-lisp-mode.lisp")
    actual = len(re.findall(r"^\(check\s", text, re.M))
    status = read("documentation/status.md")
    match = re.search(r"`check-lisp-mode`\s+(\d+)\s+项", status)
    if not match:
        add("documentation/status.md：找不到 check-lisp-mode 计数")
    elif int(match.group(1)) != actual:
        add(
            "documentation/status.md 的 check-lisp-mode 计数过期："
            f"文档 {match.group(1)}，脚本 {actual}"
        )


def core_gate():
    """core-safe 白名单与文档里的命中数必须和注册表一致."""
    gate_text = read("dev/check-all.sh")
    gate = len(re.findall(r"^\s+run_audit\s+\S+", gate_text, re.M))
    registered = set(re.findall(r"^\s+run_audit\s+(\S+)", gate_text, re.M))

    names = []
    for line in read("dev/audits/core-safe.txt").splitlines():
        line = line.strip()
        if not line or line.startswith(";"):
            continue
        names.append(line)
    if len(names) != len(set(names)):
        add("dev/audits/core-safe.txt：有重复审计")
    for name in names:
        if name not in registered:
            add(f"dev/audits/core-safe.txt：{name} 不是 check-all.sh 注册的审计")

    patterns = (
        ("documentation/status.md", r"`--core` 白名单 (\d+)/(\d+)"),
        ("dev/README.md", r"`--core` 命中 (\d+)/(\d+)"),
    )
    for path, pattern in patterns:
        match = re.search(pattern, read(path))
        if not match:
            add(f"{path}：找不到 --core 命中数")
        elif (int(match.group(1)), int(match.group(2))) != (len(names), gate):
            add(
                f"{path} 的 --core 命中数过期："
                f"文档 {match.group(1)}/{match.group(2)}，"
                f"实际 {len(names)}/{gate}"
            )


def fast_gate():
    """--fast 的跳过名单与文档里写的数量必须和 check-all 注册表一致。"""
    gate_text = read("dev/check-all.sh")
    gate = len(re.findall(r"^\s+run_audit\s+\S+", gate_text, re.M))
    registered = set(re.findall(r"^\s+run_audit\s+(\S+)", gate_text, re.M))

    names = []
    for line in read("dev/audits/slow-edge.txt").splitlines():
        line = line.strip()
        if not line or line.startswith(";"):
            continue
        names.append(line)
    if len(names) != len(set(names)):
        add("dev/audits/slow-edge.txt：有重复审计")
    for name in names:
        if name not in registered:
            add(f"dev/audits/slow-edge.txt：{name} 不是 check-all.sh 注册的审计")
    expected = gate - len(names)

    readme = read("dev/audits/README.md")
    match = re.search(
        r"`--fast` 跳过 (\d+) 个慢/边缘审计（`slow-edge\.txt`），"
        r"保留 (\d+) 个核心审计", readme)
    if not match:
        add("dev/audits/README.md：找不到 --fast 计数行")
    elif (int(match.group(1)), int(match.group(2))) != (len(names), expected):
        add(
            "dev/audits/README.md 的 --fast 计数过期："
            f"文档 {match.group(1)} / {match.group(2)}，"
            f"实际 {len(names)} / {expected}"
        )

    dev = re.search(r"保留 (\d+)/(\d+)", read("dev/README.md"))
    if not dev:
        add("dev/README.md：找不到 --fast 的保留数")
    elif (int(dev.group(1)), int(dev.group(2))) != (expected, gate):
        add(
            "dev/README.md 的 --fast 保留数过期："
            f"文档 {dev.group(1)}/{dev.group(2)}，实际 {expected}/{gate}"
        )

    status = re.search(
        r"`--core --fast` 跳过 (\d+) 个慢/边缘审计，\*\*(\d+) 项", 
        read("documentation/status.md"))
    if not status:
        add("documentation/status.md：找不到 --fast 计数")
    elif (int(status.group(1)), int(status.group(2))) != (len(names), expected):
        add(
            "documentation/status.md 的 --fast 计数过期："
            f"文档 {status.group(1)} / {status.group(2)}，"
            f"实际 {len(names)} / {expected}"
        )


def persona_docs():
    """chat.md 的身份清单必须覆盖 persona 注册表里的每个名字。

    身份是闭集，新增一档很容易忘记改文档；这里用源码里的 `(:keyword "name"` 对账，
    防「代码有、文档没有」的漂移。
    """
    source = read("code/chat/persona.lisp")
    names = re.findall(r'\(:([a-z0-9-]+)\s+"([a-z0-9-]+)"', source)
    if not names:
        add("code/chat/persona.lisp：读不出 +CHAT-PERSONAS+ 的身份名")
        return
    chat = read("documentation/chat.md")
    for _key, name in names:
        if f"`{name}`" not in chat:
            add(f"documentation/chat.md：缺少 persona `{name}`（注册表里有）")


def main():
    if "--fix" in sys.argv:
        fix_counts(None)
    audit_counts()
    current = runtime_api()
    tool_surface()
    command_contract()
    error_swallowing()
    status_api_surface()
    package_api_versions(current)
    package_index()
    api_surface()
    audit_check_counts()
    archive_index_coverage()
    nested_index_coverage()
    doc_code_paths()
    doc_headers()
    chat_goal_counts()
    persona_docs()
    named_audit_counts()
    mutation_counts()
    manifest_version_history(current)
    sibling_eik_terms()
    migration_eik_behavior()
    comment_paths()
    doc_paths()
    eik_terms()
    documented_commands()
    sibling_readme_versions()
    sibling_readme_paths()
    markdown_test_counts()
    runtime_audit_counts()
    full_gate_claims()
    quick_gate()
    manifest_mapping_count()
    audit_timeouts()
    no_assertion_rows()
    latest_gate_run()
    doc_index()
    fast_gate()
    core_gate()

    if issues:
        for issue in issues:
            print(f"@@@ 失败 {issue}")
        return 1
    print("@@@ 通过 文档事实与源码/清单一致")
    return 0


if __name__ == "__main__":
    sys.exit(main())
