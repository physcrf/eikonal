#!/usr/bin/env python3
"""S5: print the three-checkout combination next to COMPATIBILITY.md's baseline.

  python3 dev/probes/check-compatibility.py [--write]

Read-only: prints commits, git-describe tags, ASDF :version, quicklisp dist
version and the documented baseline.  It never exits non-zero for a mismatch --
this repository has no gates.  --write stores the same report in dev/compat.sexp
for a later diff; COMPATIBILITY.md keeps only the human baseline.
"""
import argparse
import datetime
import pathlib
import re
import subprocess
import sys

ROOT = pathlib.Path(__file__).resolve().parents[2]
CHECKOUTS = {
    "eikonal": ROOT,
    "eikonal.clim": ROOT.parent / "eikonal.clim",
    "eikonal.harness": ROOT.parent / "eikonal.harness",
}
ASD = {
    "eikonal": ROOT / "code/gui/clim-esa/eikonal.editor.asd",
    "eikonal.clim": ROOT.parent / "eikonal.clim/eikonal.clim.asd",
    "eikonal.harness": ROOT.parent / "eikonal.harness/eikonal.harness.asd",
}


def run(args, cwd):
    try:
        return subprocess.run(args, cwd=cwd, check=False, capture_output=True,
                              text=True).stdout.strip()
    except OSError:
        return ""


def git(checkout, *args):
    return run(["git", *args], checkout)


def baseline_commits():
    """The short hash in the first backticked cell of each table row."""
    text = (ROOT / "COMPATIBILITY.md").read_text(errors="replace")
    found = {}
    for line in text.splitlines():
        for name in CHECKOUTS:
            if f"`{name}/`" in line:
                hashes = re.findall(r"`([0-9a-f]{6,40})`", line)
                if hashes:
                    found[name] = hashes[-1] if name != "eikonal.harness" else hashes[0]
    return found


def deps_field(field, checkout=None):
    args = [sys.executable, str(ROOT / "dev/tools/deps.py"), field]
    if checkout:
        args.append(checkout)
    return run(args, ROOT)


def is_ancestor(path, ancestor, head):
    result = subprocess.run(["git", "-C", str(path), "merge-base", "--is-ancestor",
                             ancestor, head], capture_output=True, text=True,
                            check=False)
    return result.returncode == 0


def pinned_commit(name):
    return deps_field("commit", name) or None


def asdf_version(name):
    path = ASD[name]
    if path.exists():
        match = re.search(r'^\s*:version\s+"([^"]+)"',
                          path.read_text(errors="replace"), re.MULTILINE)
        if match:
            return match.group(1)
    # eikonal.editor.asd is an umbrella without :version; any versioned .asd in
    # the checkout is a better answer than "?" for the report.
    for candidate in sorted(CHECKOUTS[name].rglob("*.asd")):
        match = re.search(r'^\s*:version\s+"([^"]+)"',
                          candidate.read_text(errors="replace"), re.MULTILINE)
        if match:
            return match.group(1)
    return "missing" if not path.exists() else "?"


def quicklisp_dist():
    for home in (pathlib.Path.home() / ".quicklisp",
                 ROOT / ".quicklisp"):
        distinfo = home / "dists/quicklisp/distinfo.txt"
        if distinfo.exists():
            for line in distinfo.read_text(errors="replace").splitlines():
                if line.startswith("version:"):
                    return line.split(":", 1)[1].strip()
    return "unknown"


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--write", action="store_true", help="also write dev/compat.sexp")
    args = parser.parse_args()

    baselines = baseline_commits()
    dist = quicklisp_dist()
    deps_dist = deps_field("quicklisp-dist")
    rows = []
    for name, path in CHECKOUTS.items():
        head = git(path, "rev-parse", "HEAD") or "missing"
        tag = git(path, "describe", "--tags", "--always") or "-"
        dirty = len(git(path, "status", "--porcelain").splitlines())
        base = baselines.get(name, "?")
        delta = "?"
        if head != "missing" and base != "?":
            count = git(path, "rev-list", "--count", f"{base}..{head}")
            delta = f"+{count}" if count.isdigit() else "unknown"
        pin = pinned_commit(name)
        pin_commit = pin
        if pin and not re.fullmatch(r"[0-9a-f]{7,40}", pin):
            pin_commit = git(path, "rev-parse", f"{pin}^{{commit}}") or pin
        if not pin:
            pin_status = "PIN-MISSING"
        elif head.startswith(pin_commit):
            pin_status = "PIN-OK"
        elif (not re.fullmatch(r"[0-9a-f]{7,40}", pin)
              and is_ancestor(path, pin_commit, head)):
            pin_status = "PIN-AHEAD"
        else:
            pin_status = "PIN-MISMATCH"
        rows.append({
            "checkout": name,
            "pin": pin or "-",
            "pin_status": pin_status,
            "head": head,
            "describe": tag,
            "dirty": dirty,
            "baseline": base,
            "delta": delta,
            "asdf_version": asdf_version(name),
        })
    report = {
        "date": datetime.date.today().isoformat(),
        "quicklisp_dist": dist,
        "deps_dist": deps_dist,
        "checkouts": rows,
    }
    print(f"@@@ compatible: 日期 {report['date']}  quicklisp dist {dist}"
          f"  deps dist {deps_dist}")
    for row in rows:
        print(f"@@@ {row['checkout']}: head={row['head']} "
              f"describe={row['describe']} dirty={row['dirty']} "
              f"asdf={row['asdf_version']} baseline={row['baseline']} "
              f"delta={row['delta']} pin={row['pin']} {row['pin_status']}")
    print("@@@ 只报告，不判定；COMPATIBILITY.md 的基线组合需要人工核对。")
    if args.write:
        out = ROOT / "dev/compat.sexp"
        lines = [f'(:date "{report["date"]}"',
                 f' :quicklisp-dist "{report["quicklisp_dist"]}"',
                 f' :deps-dist "{report["deps_dist"]}"',
                 ' :checkouts (']
        for row in report["checkouts"]:
            lines.append(
                f'  (:checkout "{row["checkout"]}" :head "{row["head"]}" '
                f':describe "{row["describe"]}" :dirty {row["dirty"]} '
                f':asdf-version "{row["asdf_version"]}" '
                f':baseline "{row["baseline"]}" :delta "{row["delta"]}")')
        lines.append("))")
        out.write_text("\n".join(lines) + "\n")
        print(f"@@@ wrote {out.relative_to(ROOT)}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
