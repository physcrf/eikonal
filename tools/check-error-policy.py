#!/usr/bin/env python3
"""Error-policy ratchet: where may the code catch, and how much?

The policy (2026-12-01, after the `eikonal.conditions` move):

  * model zone  -- code/document, page, buffer, base, file-io, conditions:
    `WITH-NOTED-ERRORS` is forbidden; `IGNORE-ERRORS` is allowed only with a
    `swallow-ok:` tag on the same or previous line, because those are cleanup /
    report / optional-probe paths, not data.
  * gui zone    -- code/gui: one boundary per pane redisplay may degrade; the
    count is a ratchet (only decrease).  New helper-level catches are rejected.
  * typesetting -- its own zone; face/theme fallbacks are allowed but counted.

The baseline lives in dev/error-policy.json.  After a deliberate reduction run
`python3 tools/check-error-policy.py --update`, and say so in the commit message.

Usage:
    python3 tools/check-error-policy.py            # ratchet check (exit 1 on growth)
    python3 tools/check-error-policy.py --list     # per-file counts
    python3 tools/check-error-policy.py --update   # rewrite the baseline
"""

import json
import re
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
BASELINE = ROOT / "dev" / "error-policy.json"
LEDGER = ROOT / "dev" / "error-sites.sexp"

MODEL_PREFIXES = (
    "code/document/",
    "code/page/",
    "code/buffer/",
    "code/base/",
    "code/file-io/",
    "code/conditions/",
)
TYPESETTING_PREFIX = "code/typesetting/"
GUI_PREFIX = "code/gui/"

# The macro definition itself is not a call site.
EXCLUDED_FILES = {"code/conditions/error-policy.lisp"}

CALL_WNE = re.compile(r"\(with-noted-errors\b")
CALL_IE = re.compile(r"\(ignore-errors\b")
TAG = "swallow-ok:"


def git_files(suffix):
    out = subprocess.check_output(
        ["git", "-C", str(ROOT), "ls-files", "-z"], stderr=subprocess.DEVNULL
    )
    return [
        item
        for item in out.decode("utf-8").split("\0")
        if item.endswith(suffix) and item not in EXCLUDED_FILES
    ]


def zone(path):
    if path.startswith(MODEL_PREFIXES):
        return "model"
    if path.startswith(TYPESETTING_PREFIX):
        return "typesetting"
    if path.startswith(GUI_PREFIX):
        return "gui"
    return "other"


def scan_ledger():
    """Read dev/error-sites.sexp (V2a: the checker trusts the one ledger)."""
    result = {}
    if not LEDGER.exists():
        raise SystemExit(f"missing {LEDGER}; run dev/tools/classify-error-sites.py")
    for line in LEDGER.read_text(encoding="utf-8").splitlines():
        if not line.strip().startswith("(:file"):
            continue
        file_match = re.search(r':file "([^"]+)"', line)
        line_match = re.search(r":line (\d+)", line)
        kind_match = re.search(r':kind "([^"]+)"', line)
        if not (file_match and line_match and kind_match):
            continue
        kind = kind_match.group(1)
        if kind not in ("with-noted-errors", "ignore-errors"):
            continue
        row = result.setdefault(
            file_match.group(1),
            {"with-noted": 0, "ignore": 0, "untagged-ignore": []})
        if kind == "with-noted-errors":
            row["with-noted"] += 1
        else:
            row["ignore"] += 1
            if ":swallow-ok t" not in line:
                row["untagged-ignore"].append(int(line_match.group(1)))
    return result


def scan_source():
    """-> {path: {"with-noted": n, "ignore": n, "untagged-ignore": [lines]}}"""
    result = {}
    for path in git_files(".lisp"):
        lines = (ROOT / path).read_text(encoding="utf-8", errors="replace").splitlines()
        wne = 0
        ie = 0
        untagged = []
        for index, line in enumerate(lines):
            wne += len(CALL_WNE.findall(line))
            for _ in CALL_IE.finditer(line):
                ie += 1
                window = " ".join(lines[max(0, index - 1) : index + 1])
                if TAG not in window:
                    untagged.append(index + 1)
        if wne or ie:
            result[path] = {"with-noted": wne, "ignore": ie,
                            "untagged-ignore": untagged}
    return result


def load_baseline():
    if not BASELINE.exists():
        return None
    return json.loads(BASELINE.read_text(encoding="utf-8"))


def counts(data):
    totals = {"model": 0, "typesetting": 0, "gui": 0, "other": 0}
    for path, row in data.items():
        totals[zone(path)] += row["with-noted"]
    return {
        "format": 1,
        "total": sum(row["with-noted"] for row in data.values()),
        "by_zone": totals,
        "files": {path: row["with-noted"]
                  for path, row in sorted(data.items()) if row["with-noted"]},
    }


def print_list(data):
    rows = sorted(data.items(), key=lambda item: (-item[1]["with-noted"],
                                                  item[0]))
    for path, row in rows:
        if row["with-noted"]:
            print(f"{row['with-noted']:4d}  {path}")
    print()


def scan():
    return scan_source() if "--scan" in sys.argv else scan_ledger()


def main(argv):
    data = scan()
    current = counts(data)

    violations = []

    # Hard rules: the model zone signals, it does not swallow.
    for path, row in data.items():
        if zone(path) != "model":
            continue
        if row["with-noted"]:
            violations.append(
                f"model zone uses with-noted-errors: {path} "
                f"({row['with-noted']}) -- move it to the command/pane boundary")
        for line in row["untagged-ignore"]:
            violations.append(
                f"model zone ignore-errors without `; {TAG} reason`: "
                f"{path}:{line}")

    if "--list" in argv:
        print_list(data)

    if "--update" in argv:
        BASELINE.write_text(json.dumps(current, indent=2, ensure_ascii=False) + "\n",
                            encoding="utf-8")
        print(f"@@@ error-policy: baseline written ({current['total']} "
              f"with-noted-errors)")
        return 0

    baseline = load_baseline()
    if baseline is None:
        violations.append(
            f"missing {BASELINE.relative_to(ROOT)}; run --update once")

    if baseline:
        if current["total"] > baseline["total"]:
            violations.append(
                f"with-noted-errors grew: {current['total']} > {baseline['total']}")
        for key, value in current["by_zone"].items():
            old = baseline["by_zone"].get(key, 0)
            if value > old:
                violations.append(
                    f"{key} with-noted-errors grew: {value} > {old}")
        for path, count in current["files"].items():
            old = baseline["files"].get(path, 0)
            if count > old:
                violations.append(
                    f"{path}: with-noted-errors grew {old} -> {count}")

    total_ie = sum(row["ignore"] for row in data.values())
    print(f"@@@ error-policy: with-noted {current['total']} "
          f"(gui {current['by_zone']['gui']}, "
          f"typesetting {current['by_zone']['typesetting']}, "
          f"model {current['by_zone']['model']}), ignore-errors {total_ie}")
    if violations:
        for message in violations:
            print(f"@@@ 失败 {message}")
        print(f"@@@ error-policy: {len(violations)} violation(s)")
        return 1
    print("@@@ ERROR-POLICY-OK")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
