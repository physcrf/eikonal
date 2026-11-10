#!/usr/bin/env python3
"""`ignore-errors` ratchet for `code/**.lisp` (Q2-B1).

背景：`ignore-errors` 在重绘/可选功能边界上是合理的，但它也是唯一一种「连错误
对象都不留」的吞法。655 处里很多可以换成 `handler-case` + 一条消息，或者干脆
让错误冒出去。这条棘轮只做一件事：**数量不许涨**。

规则（见 documentation/engineering-roadmap.md §4 B1）：

1. `tools/error-swallowing-allowlist.txt` 列出每个含 `ignore-errors` 的文件与
   它的现有处数（2026-11-11 基线 652 处 / 115 个文件）。
2. 文件的实际处数不得高于 allowlist；allowlist 条目只减不增：与 `--base`
   （默认 `HEAD`）比，任何条目上调或新增条目都失败。
3. 文件不再含 `ignore-errors` 时，用 `--write` 把条目删掉；处数降了用 `--write`
   下调（`--write` 只会下调/删除，想新增必须显式 `--allow-new` 并写理由）。
4. 新文件引入 `ignore-errors` 直接失败——先想清楚能不能不吞；真要吞，就在
   allowlist 里加一行并在提交信息里写理由（门禁会要求）。

用法：
  python3 tools/check-error-swallowing.py              # 门禁：涨了就红
  python3 tools/check-error-swallowing.py --list       # 按处数排行
  python3 tools/check-error-swallowing.py --write      # 只下调/删除条目
  python3 tools/check-error-swallowing.py --write --allow-new  # 允许新增条目
  python3 tools/check-error-swallowing.py --no-base    # 跳过单调性比较
  python3 tools/check-error-swallowing.py --base REV   # 与某个 revision 比
"""
import re
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
CODE = ROOT / "code"
ALLOWLIST = ROOT / "tools" / "error-swallowing-allowlist.txt"
PATTERN = re.compile(r"\(ignore-errors\b")


def measure(path):
    """文件里 `(ignore-errors` 的出现次数。"""
    return len(PATTERN.findall(path.read_text(encoding="utf-8", errors="replace")))


def relative(path):
    return path.relative_to(ROOT).as_posix()


def measured():
    rows = {}
    for path in sorted(CODE.rglob("*.lisp")):
        count = measure(path)
        if count:
            rows[relative(path)] = count
    return rows


def parse_allowlist(text, source):
    allowed = {}
    for number, raw in enumerate(text.splitlines(), 1):
        line = raw.strip()
        if not line or line.startswith("#"):
            continue
        parts = line.split()
        if len(parts) != 2:
            raise SystemExit(f"{source}:{number}: expected `count path`")
        count, path = parts
        try:
            allowed[path] = int(count)
        except ValueError:
            raise SystemExit(f"{source}:{number}: count must be an integer")
    return allowed


def load_allowlist():
    if not ALLOWLIST.is_file():
        return {}
    return parse_allowlist(ALLOWLIST.read_text(encoding="utf-8"), str(ALLOWLIST))


def load_base_allowlist(rev):
    try:
        result = subprocess.run(
            ["git", "-C", str(ROOT), "show",
             f"{rev}:tools/error-swallowing-allowlist.txt"],
            capture_output=True, text=True, check=False)
    except OSError:
        return None
    if result.returncode != 0:
        return None
    return parse_allowlist(result.stdout, f"{rev}:tools/error-swallowing-allowlist.txt")


def write_allowlist(allowed, allow_new):
    """把 allowlist 重写成实测值，但只下调/删除（除非 ALLOW_NEW）。"""
    lines = [
        "# Q2-B1 `ignore-errors` ratchet 的 allowlist（见 tools/check-error-swallowing.py）。",
        "#",
        "# 格式：count path。count 是 2026-11-11 的实测基线，之后只减不增：",
        "# 清掉一处就 --write 下调；文件清零就删掉整行。新增条目必须显式 --allow-new，",
        "# 并在提交信息里写清楚为什么这个错误可以吞。",
        "#",
        "# 目标（方向，不是门禁）：季度末总数 ≤ 400；每两周至少清空一个文件。",
        "# count path",
    ]
    for path in sorted(allowed, key=lambda p: (-allowed[p], p)):
        lines.append(f"{allowed[path]} {path}")
    ALLOWLIST.write_text("\n".join(lines) + "\n", encoding="utf-8")


def main():
    argv = sys.argv[1:]
    actual = measured()

    if "--list" in argv:
        for path, count in sorted(actual.items(), key=lambda item: (-item[1], item[0])):
            print(f"{count:4d} {path}")
        print(f"总计 {sum(actual.values())} 处 / {len(actual)} 个文件")
        return 0

    if "--write" in argv:
        allow_new = "--allow-new" in argv
        current = load_allowlist()
        updated = {}
        for path, count in actual.items():
            if path in current:
                updated[path] = min(count, current[path])   # 只下调
            elif allow_new:
                updated[path] = count
            else:
                print(f"error-swallowing: 新文件 {path} 含 ignore-errors；"
                      f"先消除，或 --allow-new 并写理由", file=sys.stderr)
                return 1
        write_allowlist(updated, allow_new)
        print(f"error-swallowing: 重写 allowlist（{sum(updated.values())} 处 / "
              f"{len(updated)} 个文件）")
        return 0

    allowed = load_allowlist()
    problems = []
    for path, count in actual.items():
        if path not in allowed:
            problems.append(f"{path}: {count} 处 ignore-errors，不在 allowlist（新入口）")
        elif count > allowed[path]:
            problems.append(
                f"{path}: {count} 处 > allowlist {allowed[path]}（只减不增）")
    for path in sorted(set(allowed) - set(actual)):
        problems.append(f"{path}: allowlist 里的文件已经没有 ignore-errors（删掉这一行）")

    base_rev = "HEAD"
    if "--no-base" in argv:
        base_rev = None
    if "--base" in argv:
        index = argv.index("--base")
        if index + 1 >= len(argv):
            raise SystemExit("--base needs a git revision")
        base_rev = argv[index + 1]

    if base_rev:
        base = load_base_allowlist(base_rev)
        if base is not None:
            for path, count in allowed.items():
                if path not in base:
                    problems.append(f"{path}: 新增 allowlist 条目（只能删除或下调既有条目）")
                elif count > base[path]:
                    problems.append(
                        f"{path}: allowlist {count} > {base_rev} 的 {base[path]}（上限只能下调）")

    if problems:
        print("error-swallowing ratchet: FAIL", file=sys.stderr)
        for problem in problems:
            print(f"  {problem}", file=sys.stderr)
        print(f"  当前总计 {sum(actual.values())} 处 / {len(actual)} 个文件；"
              f"allowlist {sum(allowed.values())} 处 / {len(allowed)} 个文件",
              file=sys.stderr)
        print(f"allowlist: {ALLOWLIST.relative_to(ROOT)}", file=sys.stderr)
        return 1

    print(f"error-swallowing ratchet: OK（{sum(actual.values())} 处 / "
          f"{len(actual)} 个文件；allowlist {sum(allowed.values())} 处）")
    return 0


if __name__ == "__main__":
    sys.exit(main())
