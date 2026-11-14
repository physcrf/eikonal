#!/usr/bin/env python3
"""Regenerate dev/audits/core-safe.txt by running each non-serial audit twice.

For every audit that is not in the serial list, not SDL/UI-specific, and does
not force its own environment (EIKONAL_PACKAGES / EIKONAL_CHAT / --eval), run
it once from source and once from _eikonal-fasl/eikonal.core; keep it only when
both exit 0, both report zero failures, and the number of `@@@ 通过` lines is
equal (and positive).

The list is deliberately a whitelist: an audit that asserts "loading X does not
pull in the editor" is *expected* to fail on core and must not be added just
because it passes elsewhere. Re-run this after changing an audit or rebuilding
the core.
"""
import concurrent.futures
import os
import re
import shutil
import subprocess
import sys
import tempfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
AUDITS = os.path.join(ROOT, "dev", "audits")
CACHE = os.path.join(ROOT, "_eikonal-fasl", "user-cache")
CORE = os.path.join(ROOT, "_eikonal-fasl", "eikonal.core")
OUT = os.path.join(AUDITS, "core-safe.txt")

SERIAL = {"self-hosting", "runtime-recovery", "perf-budget", "layout-perf",
          "file-io", "text-mode", "package-runtime", "runtime-registry",
          "agent-eval", "platform-self"}
SKIP_ENV = ("EIKONAL_PACKAGES", "EIKONAL_AGENT", "EIKONAL_CHAT", "--eval")
KNOWN_UNSAFE = {"fold", "chat-stall", "eval-log", "decoration-editing",
                "extended-command", "keybindings", "image", "bootstrap",
                "self-hosting", "audit-contract"}


def candidates():
    text = open(os.path.join(ROOT, "dev", "check-all.sh")).read()
    blocks = []
    for match in re.finditer(r"run_audit\s+([a-z0-9-]+)", text):
        name = match.group(1)
        nxt = text.find("run_audit ", match.end())
        blocks.append((name, text[match.start(): nxt if nxt != -1 else len(text)]))
    seen, result = set(), []
    for name, block in blocks:
        if name in seen:
            continue
        seen.add(name)
        if name in SERIAL or name in KNOWN_UNSAFE or "SDL_VIDEODRIVER" in block:
            continue
        if any(marker in block for marker in SKIP_ENV):
            continue
        if os.path.exists(os.path.join(AUDITS, "check-%s.lisp" % name)):
            result.append(name)
    return result


def run(name, kind):
    tmp = tempfile.mkdtemp(prefix="core-safe-")
    fasl = os.path.join(tmp, "fasl")
    subprocess.run(["cp", "-al", CACHE, fasl], capture_output=True)
    env = dict(os.environ)
    env.update({"EIKONAL_STATE_DIR": tmp + "/", "EIKONAL_FASL_DIR": fasl + "/"})
    command = ["sbcl", "--non-interactive", "--load", "check-%s.lisp" % name]
    if kind == "core":
        env["EIKONAL_CORE"] = CORE
        command = ["sbcl", "--core", CORE, "--non-interactive",
                   "--load", "check-%s.lisp" % name]
    try:
        proc = subprocess.run(command, cwd=AUDITS, env=env, capture_output=True,
                              text=True, timeout=180)
        out = proc.stdout + proc.stderr
        return name, kind, proc.returncode, out.count("@@@ 通过"), out.count("@@@ 失败")
    except subprocess.TimeoutExpired:
        return name, kind, "timeout", 0, 0
    finally:
        shutil.rmtree(tmp, ignore_errors=True)


def main():
    names = candidates()
    results = {}
    with concurrent.futures.ThreadPoolExecutor(max_workers=8) as pool:
        futures = [pool.submit(run, name, kind)
                   for name in names for kind in ("src", "core")]
        for future in concurrent.futures.as_completed(futures):
            row = future.result()
            results[(row[0], row[1])] = row
    safe = []
    for name in names:
        src = results[(name, "src")]
        core = results[(name, "core")]
        if (src[2] == 0 and core[2] == 0 and src[4] == 0 and core[4] == 0
                and src[3] == core[3] and src[3] > 0):
            safe.append(name)
        else:
            print("drop %s src=%s core=%s" % (name, src[2:], core[2:]), file=sys.stderr)
    with open(OUT, "w") as out:
        out.write(";; Audits verified to run from _eikonal-fasl/eikonal.core with\n")
        out.write(";; the same pass count as source.  Regenerate with\n")
        out.write(";; dev/probe-core-safe.py after changing an audit or the core.\n")
        out.write(";; \n")
        for name in safe:
            out.write(name + "\n")
    print("safe %d/%d" % (len(safe), len(names)), file=sys.stderr)


if __name__ == "__main__":
    main()
