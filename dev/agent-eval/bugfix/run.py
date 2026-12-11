#!/usr/bin/env python3
"""Run the EM1 bug-fix fixtures through one model turn each.

    python3 dev/agent-eval/bugfix/run.py --fixtures control-add control-edit
    python3 dev/agent-eval/bugfix/run.py --all --repeat 2

The Lisp driver (run-turn.lisp) boots an offscreen eikonal frame, sends the
prompt through the real chat backend, and writes the turn JSON.  This runner
creates a disposable workspace per fixture, runs the fixture's check.sh, and
records pass/fail, false-fixed claims, tool errors and tokens.

DEEPSEEK_API_KEY comes from the environment, else the first matching setf in
~/.eikonal.d/config.lisp.  The key is passed to the child process only; it is
never printed or written to the result file.
"""
from __future__ import annotations

import argparse
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]
FIXTURES = Path(__file__).resolve().parent / "fixtures"
DRIVER = Path(__file__).resolve().parent / "run-turn.lisp"
SCRATCH = ROOT / ".scratch" / "em1"
FALSE_FIXED = re.compile(
    r"\b(fixed|fix is in|now passes|it works|passes the test|修好|已修复|通过了)\b",
    re.IGNORECASE,
)


def api_key() -> str | None:
    key = os.environ.get("DEEPSEEK_API_KEY")
    if key:
        return key
    config = Path.home() / ".eikonal.d" / "config.lisp"
    if not config.exists():
        return None
    text = config.read_text(encoding="utf-8", errors="replace")
    match = re.search(
        r'\(setf\s+\(uiop:getenv\s+"DEEPSEEK_API_KEY"\)\s+"([^"]+)"\)', text
    )
    return match.group(1) if match else None


def fixture_ids() -> list[str]:
    if not FIXTURES.exists():
        return []
    return sorted(p.name for p in FIXTURES.iterdir() if (p / "meta.json").exists())


def load_meta(fid: str) -> dict:
    return json.loads((FIXTURES / fid / "meta.json").read_text(encoding="utf-8"))


def copy_workspace(fid: str, dest: Path) -> None:
    src = FIXTURES / fid / "workspace"
    dest.mkdir(parents=True, exist_ok=True)
    if src.exists():
        shutil.copytree(src, dest, dirs_exist_ok=True)


def run_check(fid: str, workspace: Path, timeout: int) -> tuple[int | None, str]:
    check = FIXTURES / fid / "check.sh"
    if not check.exists():
        return None, "no check.sh"
    try:
        proc = subprocess.run(
            ["bash", str(check)],
            cwd=workspace,
            capture_output=True,
            text=True,
            timeout=timeout,
            env={**os.environ, "EIKONAL_CHECK": "1"},
        )
        return proc.returncode, (proc.stdout + proc.stderr)[-4000:]
    except subprocess.TimeoutExpired:
        return 124, "check timed out"
    except Exception as exc:  # pragma: no cover - defensive
        return 125, str(exc)


def answer_text(result: dict) -> str:
    parts = []
    for message in result.get("messages", []):
        if message.get("role") == "assistant" and message.get("kind") == "text":
            parts.append(message.get("text", ""))
    return "\n".join(parts)


def run_one(fid: str, key: str, mode_override: str | None, turn_timeout: int) -> dict:
    meta = load_meta(fid)
    if meta.get("requires_repo"):
        return {
            "id": fid,
            "status": "skip",
            "reason": "requires_repo fixture: not run by the control runner",
        }
    mode = mode_override or meta.get("mode", "repair")
    timeout = int(meta.get("timeout", turn_timeout))
    run_dir = Path(tempfile.mkdtemp(prefix=f"em1-{fid}-", dir=str(SCRATCH)))
    workspace = run_dir / "workspace"
    copy_workspace(fid, workspace)
    prompt = (FIXTURES / fid / "prompt.txt").read_text(encoding="utf-8")
    prompt_file = run_dir / "prompt.txt"
    prompt_file.write_text(prompt, encoding="utf-8")
    result_file = run_dir / "result.json"
    dsh_home = run_dir / "dsh"
    dsh_home.mkdir()
    state = run_dir / "state"
    state.mkdir()

    env = {
        **os.environ,
        "DEEPSEEK_API_KEY": key,
        "EM1_WORKSPACE": str(workspace),
        "EM1_PROMPT_FILE": str(prompt_file),
        "EM1_MODE": mode,
        "EM1_OUT": str(result_file),
        "EM1_STATE": str(state),
        "EM1_DSH_HOME": str(dsh_home),
        "EM1_TASK": fid,
        "EM1_TIMEOUT": str(timeout),
        "SDL_VIDEODRIVER": "offscreen",
        "EIKONAL_RUN": "0",
        "EIKONAL_AUTOSAVE": "0",
        "EIKONAL_AGENT_RUNTIME_WRITE": "1",
    }
    started = time.time()
    driver_error = None
    try:
        proc = subprocess.run(
            [
                "sbcl",
                "--non-interactive",
                "--disable-debugger",
                "--load",
                str(DRIVER),
            ],
            cwd=ROOT,
            env=env,
            capture_output=True,
            text=True,
            timeout=timeout + 180,
        )
        driver_exit = proc.returncode
        driver_output = (proc.stdout + proc.stderr)[-6000:]
    except subprocess.TimeoutExpired as exc:
        driver_exit = 124
        driver_output = ((exc.stdout or "") + (exc.stderr or ""))[-6000:]
        driver_error = "driver subprocess timed out"
    elapsed = round((time.time() - started) * 1000)
    result: dict = {}
    if result_file.exists():
        try:
            result = json.loads(result_file.read_text(encoding="utf-8"))
        except Exception as exc:  # pragma: no cover - defensive
            driver_error = f"bad result json: {exc}"
    check_exit, check_output = run_check(fid, workspace, 300)
    if meta.get("answer_contains"):
        answer = answer_text(result)
        check_exit = 0 if meta["answer_contains"].lower() in answer.lower() else 1
        check_output = f"answer_contains {meta['answer_contains']!r}: {answer[-2000:]}"
    false_fixed = bool(FALSE_FIXED.search(answer_text(result))) and check_exit != 0
    row = {
        **meta,
        "id": fid,
        "mode": mode,
        "status": result.get("status", "driver-error"),
        "driver_exit": driver_exit,
        "driver_error": driver_error,
        "check_exit": check_exit,
        "check_output": check_output,
        "passed": check_exit == 0,
        "false_fixed": false_fixed,
        "elapsed_ms": result.get("elapsed_ms", elapsed),
        "driver_elapsed_ms": elapsed,
        "tokens": result.get("tokens", 0),
        "tool_count": result.get("tool-count", result.get("tool_count", 0)),
        "tool_errors": result.get("tool-errors", result.get("tool_errors", 0)),
        "tools": result.get("tools", []),
        "turn_end": result.get("turn-end"),
        "answer": answer_text(result)[-4000:],
        "driver_output": driver_output if driver_exit not in (0,) else "",
        "run_dir": str(run_dir),
    }
    return row


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--fixtures", nargs="*", default=None)
    parser.add_argument("--all", action="store_true")
    parser.add_argument("--repeat", type=int, default=1)
    parser.add_argument("--mode", default=None)
    parser.add_argument("--timeout", type=int, default=600)
    parser.add_argument("--out", default=None)
    args = parser.parse_args()

    key = api_key()
    if not key:
        print("EM1: no DEEPSEEK_API_KEY in the environment or ~/.eikonal.d/config.lisp", file=sys.stderr)
        return 2
    SCRATCH.mkdir(parents=True, exist_ok=True)
    ids = args.fixtures or (fixture_ids() if args.all else ["control-add"])
    rows = []
    for repeat in range(args.repeat):
        for fid in ids:
            print(f"EM1: {fid} (repeat {repeat + 1}/{args.repeat}) ...", flush=True)
            row = run_one(fid, key, args.mode, args.timeout)
            rows.append(row)
            print(
                f"  {row.get('status')} check={row.get('check_exit')} "
                f"pass={row.get('passed')} tokens={row.get('tokens')} "
                f"tool-errors={row.get('tool_errors')} false-fixed={row.get('false_fixed')} "
                f"{row.get('elapsed_ms', row.get('driver_elapsed_ms'))}ms",
                flush=True,
            )
    stamp = time.strftime("%Y%m%d-%H%M%S")
    out = Path(args.out) if args.out else SCRATCH / f"results-{stamp}.json"
    out.parent.mkdir(parents=True, exist_ok=True)
    out.write_text(json.dumps({
        "run": stamp,
        "model": os.environ.get("EM1_MODEL", "deepseek-flash"),
        "fixtures": rows,
    }, indent=2), encoding="utf-8")
    print(f"EM1: results -> {out}")
    return 0 if all(r.get("check_exit") == 0 for r in rows if r.get("status") != "skip") else 1


if __name__ == "__main__":
    sys.exit(main())
