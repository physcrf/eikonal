#!/usr/bin/env python3
"""把旧 `.eikon` 的 `;;;` 注释头迁移成 `(preamble …)` 导言（PF1.6）。

格式（PF1.1/PF1.4）：

    ;;; eikonal-version: 1                  (preamble :version 1
    ;;; eikonal-requires: eikonal.math          :requires ("eikonal.math")
    ;;; eikonal-style: generic                  :style :generic)
    (eikonal.base:document "body")          (document "body")

本工具只改**头部**：导言之后的字节原样保留（正文、空行、注释都不动）。它不进格式、
不进读路径、不进 `make test`；是一次性语料迁移。

用法：

    python3 tools/migrate-page-preamble.py ~/Nutstore/Notes/sf/*.eikon
    python3 tools/migrate-page-preamble.py --write --backup /tmp/preamble-backup \\
        ~/Nutstore/Notes/sf/*.eikon

`--dry-run` 是默认值；只有 `--write` 才改文件。已经是新格式的文件跳过（幂等）。
"""

import argparse
import json
import re
import shutil
import sys
from pathlib import Path

HEADER_RE = re.compile(r"^;;;\s*([A-Za-z0-9_.-]+):\s*(.*)$")
PREAMBLE_RE = re.compile(r"^\s*\(preamble\b", re.M)
STYLE_RE = re.compile(r"^[A-Za-z0-9][A-Za-z0-9_.-]*$")


def lisp_string(value):
    """Lisp 字符串字面量；JSON 的转义规则与 CL 字符串兼容。"""
    return json.dumps(value, ensure_ascii=False)


def lisp_keyword(value):
    value = value.strip().lower()
    return ":" + value if STYLE_RE.match(value) else lisp_string(value)


def parse_header(lines):
    """-> (fields, requires, comments, header_count) 或 None（不是旧页头）。"""
    fields = {}
    comments = []
    requires = []
    header_count = 0
    saw_version = False
    for line in lines:
        if not line.startswith(";;;"):
            break
        header_count += 1
        match = HEADER_RE.match(line.rstrip("\n").rstrip("\r"))
        if not match:
            comments.append(line)
            continue
        key, value = match.group(1).lower(), match.group(2).strip()
        if key == "eikonal-version":
            saw_version = True
            fields["version"] = value
        elif key == "eikonal-requires":
            requires = value.split() if value else []
        elif key == "eikonal-use":
            # PF1.5 删除的旧导入列表：新导言不写，命名空间由 requires 推导。
            continue
        elif key == "eikonal-read-only":
            fields["read-only"] = value
        elif key == "eikonal-style":
            fields["style"] = value
        elif key == "eikonal-title":
            fields["title"] = value
        elif key.startswith("eikonal-"):
            fields[key[len("eikonal-"):]] = value
        else:
            comments.append(line)
    if not saw_version:
        return None
    return fields, requires, comments, header_count


def build_preamble(fields, requires):
    parts = ["(preamble :version 1"]
    parts.append(" :requires (" + " ".join(lisp_string(item) for item in requires) + ")")
    style = fields.get("style")
    if style:
        parts.append(" :style " + lisp_keyword(style))
    title = fields.get("title")
    if title:
        parts.append(" :title " + lisp_string(title))
    read_only = fields.get("read-only", "").lower()
    if read_only in {"t", "true", "yes", "1"}:
        parts.append(" :read-only t")
    for key in sorted(fields):
        if key in {"version", "style", "title", "read-only"}:
            continue
        parts.append(f" :{key} " + lisp_string(fields[key]))
    parts.append(")")
    return "".join(parts)


def migrate_text(text):
    """返回 (新文本, 旧头行数, 导言) 或 None（不是旧页头/已是新格式）。"""
    bom = ""
    if text.startswith("\ufeff"):
        bom, text = "\ufeff", text[1:]
    if PREAMBLE_RE.search(text[:4000]):
        return None
    lines = text.splitlines(keepends=True)
    parsed = parse_header(lines)
    if parsed is None:
        return None
    fields, requires, comments, header_count = parsed
    try:
        version = int(fields.get("version", "1"))
    except ValueError:
        raise ValueError(f"版本不是整数：{fields.get('version')!r}")
    if version != 1:
        raise ValueError(f"版本是 {version}，只迁移版本 1")
    preamble = build_preamble(fields, requires)
    body = "".join(lines[header_count:])
    # 旧头里的普通注释（非 eikonal-*）保留在导言之后、正文之前。
    kept_comments = "".join(comments)
    return bom + preamble + "\n" + kept_comments + body, header_count, preamble


def iter_paths(paths):
    for path in paths:
        path = Path(path).expanduser()
        if path.is_dir():
            yield from sorted(path.rglob("*.eikon"))
        else:
            yield path


def backup_path(path, backup_dir):
    try:
        relative = path.resolve().relative_to(Path.cwd().resolve())
    except ValueError:
        relative = Path(path.name)
    target = Path(backup_dir).expanduser() / relative
    target.parent.mkdir(parents=True, exist_ok=True)
    return target


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("paths", nargs="+", help=".eikon 文件或目录")
    parser.add_argument("--write", action="store_true", help="真正改写（默认 dry-run）")
    parser.add_argument("--backup", metavar="DIR", help="改写前按相对路径复制原文件")
    args = parser.parse_args(argv)

    migrated = 0
    skipped = 0
    failed = 0
    for path in iter_paths(args.paths):
        if not path.is_file():
            print(f"跳过（不存在/不是文件）：{path}", file=sys.stderr)
            failed += 1
            continue
        try:
            text = path.read_text(encoding="utf-8")
        except (OSError, UnicodeDecodeError) as error:
            print(f"读不了 {path}：{error}", file=sys.stderr)
            failed += 1
            continue
        try:
            result = migrate_text(text)
        except ValueError as error:
            print(f"跳过 {path}：{error}", file=sys.stderr)
            failed += 1
            continue
        if result is None:
            skipped += 1
            print(f"已跳过（不是旧页头或已是新格式）：{path}")
            continue
        new_text, header_count, preamble = result
        migrated += 1
        print(f"{path}: 头 {header_count} 行 -> {preamble}")
        if not args.write:
            continue
        if args.backup:
            target = backup_path(path, args.backup)
            shutil.copy2(path, target)
            print(f"  备份 -> {target}")
        mode = path.stat().st_mode
        path.write_text(new_text, encoding="utf-8")
        path.chmod(mode)

    print(f"\n合计：迁移 {migrated}，跳过 {skipped}，失败 {failed}"
          + ("（dry-run，未写文件）" if not args.write else ""))
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
