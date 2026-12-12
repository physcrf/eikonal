#!/usr/bin/env python3
"""CG6.0: the CLIM/eikonal projection-runtime boundary.

Scans the two checkouts (no gates, a manual probe):

  * CLIM code must have zero eikonal domain references
    (eikonal.document / eikonal.focus / eikonal.typesetting / eikonal.editor);
  * the standard-repainting QUEUE-REPAINT must no longer be unimplemented;
  * the CG6 CLIM files and the public entry points must exist;
  * report (do not fail) the remaining medium/clip and port-focus write counts
    that CG6.6 and FM4 still own.

Usage:
  python3 dev/probes/check-clim-boundary.py [--strict]

--strict also fails when the eikonal GUI still names medium-clipping-region,
with-sheet-medium, SURFACE-REFRESH-EVENT or writes the port focus directly.
That is the CG6.6/FM4 end state, not the CG6.1 end state.
"""
import os
import re
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
EIKONAL = os.path.abspath(os.path.join(HERE, "..", ".."))
CLIM = os.path.abspath(os.path.join(EIKONAL, "..", "eikonal.clim"))

CHECKS = 0
FAILURES = 0


def check(name, ok, detail=""):
    global CHECKS, FAILURES
    CHECKS += 1
    if not ok:
        FAILURES += 1
    print(f"@@@ {'失败' if not ok else '通过'} {name}" + (f"  {detail}" if detail else ""))


def lisp_files(root):
    for dirpath, dirnames, filenames in os.walk(root):
        dirnames[:] = [d for d in dirnames if d not in (".git", "_eikonal-fasl", "dist")]
        for name in filenames:
            if name.endswith(".lisp"):
                yield os.path.join(dirpath, name)


def code_lines(path):
    """Yield (line_number, code) with strings/comments roughly stripped."""
    try:
        with open(path, encoding="utf-8", errors="replace") as handle:
            for number, line in enumerate(handle, 1):
                # Drop a ;-comment unless it is inside a string.  Good enough
                # for boundary accounting; a false positive is visible.
                code = re.sub(r';.*$', '', line)
                # Drop simple double-quoted strings.
                code = re.sub(r'"(?:\\.|[^"\\])*"', '""', code)
                yield number, code
    except OSError:
        return


def count_token(root, pattern, exclude_dirs=()):
    rx = re.compile(pattern)
    hits = []
    for path in lisp_files(root):
        if any(os.sep + d + os.sep in path for d in exclude_dirs):
            continue
        for number, code in code_lines(path):
            if rx.search(code):
                hits.append(f"{os.path.relpath(path, EIKONAL)}:{number}")
    return hits


def main():
    strict = "--strict" in sys.argv

    # --- CLIM must stay domain-free -------------------------------------
    domain = count_token(
        os.path.join(CLIM, "silex"),
        r"eikonal[.-](document|focus|typesetting|editor)",
    )
    domain += count_token(
        os.path.join(CLIM, "toolkits", "clim"),
        r"eikonal[.-](document|focus|typesetting|editor)",
    )
    domain += count_token(
        os.path.join(CLIM, "backends"),
        r"eikonal[.-](document|focus|typesetting|editor)",
    )
    check("CLIM 代码零 eikonal domain 引用", not domain,
          ", ".join(domain[:6]) + (" ..." if len(domain) > 6 else ""))

    # --- the one damage queue is implemented -----------------------------
    repaint = os.path.join(CLIM, "silex", "windowing", "repaint.lisp")
    damage = os.path.join(CLIM, "silex", "windowing", "damage.lisp")
    projection = os.path.join(CLIM, "toolkits", "clim", "panes", "projection.lisp")
    decoration = os.path.join(CLIM, "toolkits", "clim", "extended-output",
                              "decoration.lisp")
    interaction = os.path.join(CLIM, "toolkits", "clim", "extended-input",
                               "interaction.lisp")
    public_api = os.path.join(CLIM, "toolkits", "clim", "frames", "public-api.lisp")

    repaint_text = open(repaint, encoding="utf-8").read() if os.path.exists(repaint) else ""
    check("CLIM 不再有 QUEUE-REPAINT 'Not implemented yet!' 错误",
          '(error "Not implemented yet!")' not in repaint_text)

    for name, path in [
        ("silex/windowing/damage.lisp", damage),
        ("toolkits/clim/panes/projection.lisp", projection),
        ("toolkits/clim/extended-output/decoration.lisp", decoration),
        ("toolkits/clim/extended-input/interaction.lisp", interaction),
    ]:
        check(f"CG6 文件存在：{name}", os.path.exists(path))

    public_text = open(public_api, encoding="utf-8").read() if os.path.exists(public_api) else ""
    for symbol in ("activate-sheet-input-focus", "deactivate-sheet-input-focus",
                   "current-input-focus"):
        check(f"CG6.5 公共 API 存在：{symbol}", symbol in public_text)

    # --- report the remaining eikonal internals (CG6.6 / FM4) ------------
    clip = count_token(os.path.join(EIKONAL, "code"),
                       r"medium-clipping-region")
    sheet_medium = count_token(os.path.join(EIKONAL, "code"),
                               r"\bwith-sheet-medium")
    refresh_event = count_token(os.path.join(EIKONAL, "code"),
                                r"SURFACE-REFRESH-EVENT|surface-refresh-event",
                                exclude_dirs=("document-surface-paint.lisp",))
    port_writes = count_token(os.path.join(EIKONAL, "code"),
                              r"setf\s*\(\s*(?:eikonal\.clim:)?port-keyboard-input-focus")
    print(f"@@@ 信息 eikonal medium-clipping-region = {len(clip)}  {clip[:6]}")
    print(f"@@@ 信息 eikonal with-sheet-medium = {len(sheet_medium)}  {sheet_medium[:6]}")
    print(f"@@@ 信息 eikonal SURFACE-REFRESH-EVENT（定义文件外）= {len(refresh_event)}  {refresh_event[:6]}")
    print(f"@@@ 信息 eikonal port focus 直写 = {len(port_writes)}  {port_writes[:6]}")

    if strict:
        check("eikonal GUI 零 medium-clipping-region（CG6.6）", not clip,
              ", ".join(clip[:6]))
        check("eikonal GUI 零 with-sheet-medium（CG6.6）", not sheet_medium,
              ", ".join(sheet_medium[:6]))
        check("eikonal 零 SURFACE-REFRESH-EVENT（CG6.6）", not refresh_event,
              ", ".join(refresh_event[:6]))
        check("eikonal port focus 直写 ≤3（FM4）", len(port_writes) <= 3,
              ", ".join(port_writes[:6]))
    else:
        print("@@@ 信息 medium/clip 与 SURFACE-REFRESH-EVENT 已清零；剩余 port 直写归 FM4（≤3）")

    print(f"@@@ CLIM boundary：检查数 = {CHECKS}，失败数 = {FAILURES}")
    if FAILURES:
        print("@@@ CLIM-BOUNDARY-FAILED")
        return 1
    print("@@@ CLIM-BOUNDARY-OK")
    return 0


if __name__ == "__main__":
    sys.exit(main())
