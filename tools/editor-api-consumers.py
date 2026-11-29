#!/usr/bin/env python3
"""Which eikonal.editor.api exports have no consumer outside the facade?

editor.api is a transitional 351-symbol surface.  A symbol can be there for a
future extension, but a *dead* export (no :import-from, no alias, no qualified
reference in any checkout) is a candidate for removal.  This script records
that set as a ratchet: adding a new dead export is a failure; removing one is
progress, and `--write` records the smaller set.

    python3 tools/editor-api-consumers.py
    python3 tools/editor-api-consumers.py --write   # after removals

It is a heuristic over package definitions and source text, not a Lisp image;
it intentionally errs on the side of "used" (it scans tests too).
"""
import argparse
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
WORKSPACE = ROOT.parent
PACKAGES = ROOT / "code" / "api" / "editor" / "packages.lisp"
BASELINE = ROOT / "tools" / "editor-api-consumers-baseline.txt"
TARGET = "eikonal.editor.api"


def exports():
    text = PACKAGES.read_text(encoding="utf-8", errors="replace")
    body = text[text.rfind("(:export"):]
    return set(re.findall(r"#:([^\s()]+)", body))


def imports():
    text = PACKAGES.read_text(encoding="utf-8", errors="replace")
    body = text[:text.rfind("(:export)")]
    found = set()
    for match in re.finditer(r"\(:import-from\s+#:[^\s()]+", body):
        clause = body[match.end():]
        next_clause = clause.find("(:")
        if next_clause >= 0:
            clause = clause[:next_clause]
        found.update(re.findall(r"#:([^\s()]+)", clause))
    return found


def editor_api_code_symbols():
    text = "\n".join(path.read_text(encoding="utf-8", errors="replace")
                      for path in sorted((ROOT / "code" / "api" / "editor").glob("*.lisp"))
                      if path.name != "packages.lisp")
    return {symbol.lower() for symbol in
            re.findall(r"[A-Za-z0-9*+/<>=!?._-]+", text)}


def package_files():
    for path in sorted(WORKSPACE.glob("eikonal*/**/packages.lisp")):
        if path.is_file() and ".git" not in path.parts:
            yield path


def source_files():
    for path in sorted(WORKSPACE.glob("eikonal*/**/*.lisp")):
        if path.is_file() and ".git" not in path.parts:
            yield path


def imported_symbols(text):
    found = set()
    for match in re.finditer(r"\(:import-from\s+#:" + re.escape(TARGET), text):
        body = text[match.end():]
        next_clause = body.find("(:")
        if next_clause >= 0:
            body = body[:next_clause]
        found.update(re.findall(r"#:([^\s()]+)", body))
    return found


def aliases(text):
    found = set()
    # (:local-nicknames (#:api #:eikonal.editor.api) ...)
    for match in re.finditer(r"#:([A-Za-z0-9._-]+)\s+#:" + re.escape(TARGET), text):
        found.add(match.group(1))
    for match in re.finditer(r"#:" + re.escape(TARGET) + r"\s+#:([A-Za-z0-9._-]+)", text):
        found.add(match.group(1))
    return found


def consumers(exports_set):
    imported, nicknames = set(), set()
    for path in package_files():
        text = path.read_text(encoding="utf-8", errors="replace")
        imported |= imported_symbols(text)
        nicknames |= aliases(text)

    qualified = set()
    patterns = [r"eikonal\.editor\.api::?([A-Za-z0-9*+/<>=!?._-]+)",
                r"(?<![A-Za-z0-9_.-])editor\.api::?([A-Za-z0-9*+/<>=!?._-]+)"]
    for path in source_files():
        text = path.read_text(encoding="utf-8", errors="replace")
        for pattern in patterns:
            qualified.update(re.findall(pattern, text))
        for alias in nicknames:
            qualified.update(re.findall(
                r"(?<![A-Za-z0-9_.-])" + re.escape(alias)
                + r":([A-Za-z0-9*+/<>=!?._-]+)", text))
    used = (imported | qualified) & exports_set
    return used, exports_set - used, imported, qualified


def read_baseline():
    dead = set()
    if not BASELINE.is_file():
        return dead
    for line in BASELINE.read_text(encoding="utf-8").splitlines():
        line = line.strip()
        if not line or line.startswith(";"):
            continue
        dead.add(line)
    return dead


def write_baseline(dead, used_count, total):
    lines = [f";; 由 tools/editor-api-consumers.py --write 生成；dead 只减不增。",
             f";; exports {total} used {used_count} dead {len(dead)}"]
    lines.extend(sorted(dead))
    BASELINE.write_text("\n".join(lines) + "\n", encoding="utf-8")


GROUPS = (
    (":eval", ("eval-", "make-eval-request")),
    (":platform", ("platform-", "find-platform-provider")),
    (":theme", ("theme-", "custom-", "face-", "deftheme",
                "enable-theme", "disable-theme", "find-theme", "load-theme")),
    (":mode", ("define-", "mode-")),
    (":core", ("buffer-", "document-", "file-format-", "tree-document-",
               "load-document", "placeholder-")),
    (":command", ("bind-user-key", "user-command-p", "*link-opened-hook*")),
    (":image", ("image-",)),
)


def group_of(name):
    for group, prefixes in GROUPS:
        if any(name.startswith(prefix) for prefix in prefixes):
            return group
    return ":other"


def report_dead(dead):
    buckets = {}
    for name in dead:
        buckets.setdefault(group_of(name), []).append(name)
    print(f"@@@ editor.api dead exports: {len(dead)}")
    for group in sorted(buckets):
        names = sorted(buckets[group])
        print(f"  {group:10} {len(names):2}  {' '.join(names)}")


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--write", action="store_true")
    parser.add_argument("--report", action="store_true",
                        help="只按前缀分组打印 dead exports，不检查基线")
    args = parser.parse_args()

    all_exports = exports()
    all_imports = imports()
    code_symbols = editor_api_code_symbols()
    unused_imports = sorted(
        name for name in all_imports
        if name not in all_exports and name.lower() not in code_symbols)
    if unused_imports:
        print("@@@ editor-api-consumers: editor.api 里既不 export、也不被自身代码使用的 import：")
        for name in unused_imports:
            print("  -", name)
        print("删掉它；facade 不要 import 半个 image。")
        return 1

    used, dead, imported, qualified = consumers(all_exports)
    baseline = read_baseline()

    if args.report:
        report_dead(dead)
        return 0
    if args.write:
        write_baseline(dead, len(used), len(all_exports))
        print(f"@@@ editor-api-consumers: wrote {BASELINE.relative_to(ROOT)} "
              f"({len(all_exports)} exports, {len(used)} used, {len(dead)} dead)")
        return 0

    new_dead = sorted(dead - baseline)
    removed = sorted(baseline - dead)
    if new_dead:
        print("@@@ editor-api-consumers: 新的无消费者导出：")
        for name in new_dead:
            print("  -", name)
        print("要么给它一个消费者，要么不要 export；确认要留就 --write 并说明理由。")
        return 1
    if removed:
        print(f"@@@ editor-api-consumers: 少了 {len(removed)} 个 dead export；"
              "确认后跑 --write 下调基线。")
    print(f"@@@ editor-api-consumers: OK（{len(all_exports)} exports，"
          f"{len(used)} used，{len(dead)} dead；"
          f"imports {len(imported)} / qualified+alias {len(qualified)}）")
    return 0


if __name__ == "__main__":
    sys.exit(main())
