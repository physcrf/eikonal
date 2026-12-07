#!/usr/bin/env python3
"""RH1.2 probe: the editor chat harness must not call native.* directly.

Lisp code may mention `eikonal.harness.native` in comments (history/docs), but a
call site outside a comment is a regression. The .asd may still name the five
tree-row systems the deployment mounts by hand.
"""

import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parents[2]
HARNESS = ROOT / "code" / "chat" / "harness"
ALLOWED_ASD = {
    "eikonal.harness.native.subagent-spawn-in-process",
    "eikonal.harness.native.subagent-fork-in-process",
    "eikonal.harness.native.tool-subagent-control",
    "eikonal.harness.native.workflow-ptc",
    "eikonal.harness.native.tool-workflow",
}
PATTERN = re.compile(r"eikonal\.harness\.native\.[a-z0-9.-]*:([a-z0-9+-]+)")


def code_refs(path):
    for number, line in enumerate(path.read_text().splitlines(), 1):
        stripped = line.lstrip()
        if stripped.startswith(";"):
            continue
        for match in PATTERN.finditer(line):
            yield number, match.group(0)


def main():
    failures = []
    for path in sorted(HARNESS.glob("*.lisp")):
        for number, ref in code_refs(path):
            failures.append(f"{path.relative_to(ROOT)}:{number}: {ref}")
    asd = HARNESS / "eikonal.chat.harness.asd"
    for number, line in enumerate(asd.read_text().splitlines(), 1):
        stripped = line.strip()
        if stripped.startswith(";") or not stripped.startswith('"eikonal.harness.native.'):
            continue
        name = stripped.strip('",')
        if name not in ALLOWED_ASD:
            failures.append(f"{asd.relative_to(ROOT)}:{number}: {name}")
    if failures:
        print("API-ONLY-FAILED")
        for failure in failures:
            print(failure)
        return 1
    print("API-ONLY-OK: Lisp call sites use eikonal.harness.api; 5 tree rows in .asd")
    return 0


if __name__ == "__main__":
    sys.exit(main())
