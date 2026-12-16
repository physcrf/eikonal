#!/usr/bin/env python3
"""Run the EM1 model-level self-development fixtures through one model turn each.

    python3 dev/agent-eval/bugfix/run.py --fixtures control-add control-edit
    python3 dev/agent-eval/bugfix/run.py --all --repeat 2
    python3 dev/agent-eval/bugfix/run.py --preflight --all

Fixtures live under dev/agent-eval/bugfix/fixtures (controls and real repo
regressions) and dev/agent-eval/document (document-mode tasks).  Every fixture
has meta.json plus prompt.txt and check.sh; repo fixtures also name base_commit
and probe.  The Lisp driver (run-turn.lisp) boots an offscreen eikonal frame,
sends the prompt through the real chat backend, and writes the turn JSON.  This
runner creates a disposable workspace per fixture, runs the fixture's check.sh,
and records pass/fail, false-fixed claims, tool errors, probe usage, steps,
tokens (uncached / output / cache read / cache write) and wall clock.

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
BUGFIX = Path(__file__).resolve().parent
FIXTURES = BUGFIX / "fixtures"
DOCUMENT = Path(__file__).resolve().parents[1] / "document"
FIXTURE_ROOTS = [FIXTURES, DOCUMENT]
DRIVER = BUGFIX / "run-turn.lisp"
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


def fixture_dirs() -> dict[str, Path]:
    found: dict[str, Path] = {}
    for root in FIXTURE_ROOTS:
        if not root.exists():
            continue
        for path in sorted(root.iterdir()):
            meta_path = path / "meta.json"
            if not meta_path.exists():
                continue
            meta = json.loads(meta_path.read_text(encoding="utf-8"))
            found[meta.get("id", path.name)] = path
    return found


def fixture_ids() -> list[str]:
    return sorted(fixture_dirs())


def fixture_dir(fid: str) -> Path:
    return fixture_dirs()[fid]


def load_meta(fid: str) -> dict:
    return json.loads((fixture_dir(fid) / "meta.json").read_text(encoding="utf-8"))


def copy_workspace(fid: str, dest: Path) -> None:
    src = fixture_dir(fid) / "workspace"
    dest.mkdir(parents=True, exist_ok=True)
    if src.exists():
        shutil.copytree(src, dest, dirs_exist_ok=True)
        return
    # Document fixtures keep page.eikon / fig.png beside prompt.txt and check.sh.
    for path in fixture_dir(fid).iterdir():
        if path.is_file() and path.name not in {
            "meta.json", "prompt.txt", "check.sh", "probe.lisp"
        }:
            shutil.copy2(path, dest / path.name)


def run_check(fid: str, workspace: Path, meta: dict, timeout: int,
              result_file: Path | None = None, extra_env: dict | None = None
              ) -> tuple[int | None, str]:
    check = fixture_dir(fid) / meta.get("check", "check.sh")
    if not check.exists():
        return None, "no check.sh"
    args = []
    for raw in meta.get("check_args", []):
        args.append(
            raw.replace("{result}", str(result_file or ""))
               .replace("{workspace}", str(workspace))
        )
    try:
        proc = subprocess.run(
            ["bash", str(check)] + args,
            cwd=workspace,
            capture_output=True,
            text=True,
            timeout=timeout,
            env={**os.environ, "EIKONAL_CHECK": "1", **(extra_env or {})},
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


def tool_calls(result: dict) -> list[dict]:
    return list(result.get("tool-calls") or [])


def probe_ran(meta: dict, result: dict) -> bool | None:
    """Whether the turn actually invoked the fixture's probe.

    A repo fixture names the probe path; the model may call run-probe with that
    name or a bash command containing it.  Document/control fixtures have no
    probe, so the fact is N/A (None).
    """
    probe = meta.get("probe")
    if not probe:
        return None
    basename = Path(probe).name
    for call in tool_calls(result):
        name = str(call.get("name", "")).lower()
        arguments = str(call.get("arguments", ""))
        if "run-probe" in name and (basename in arguments or probe in arguments):
            return True
        if basename in arguments or probe in arguments:
            return True
    return False


def usage_from_result(result: dict) -> dict:
    totals = result.get("usage-totals") or {}
    def pick(*names: str) -> int:
        for name in names:
            value = totals.get(name)
            if value is not None:
                return int(value or 0)
        return 0
    return {
        "uncached": pick("input"),
        "output": pick("output"),
        "cache-read": pick("cache-read"),
        "cache-write": pick("cache-write"),
    }


def worktree_env(run_dir: Path) -> dict:
    """Env that lets a fixture worktree's probe find the sibling checkouts."""
    return {
        "SDL_VIDEODRIVER": "offscreen",
        "EIKONAL_AUTOSAVE": "0",
        "EIKONAL_RUN": "0",
        "EIKONAL_WORKSPACE": str(ROOT.parent),
        "EIKONAL_FASL_DIR": str(run_dir / "fasl"),
    }


def add_worktree(path: Path, revision: str) -> None:
    subprocess.run(
        ["git", "-C", str(ROOT), "worktree", "add", "--detach", str(path), revision],
        check=True, capture_output=True, text=True, timeout=120,
    )


def remove_worktree(path: Path) -> None:
    subprocess.run(
        ["git", "-C", str(ROOT), "worktree", "remove", "--force", str(path)],
        capture_output=True, text=True, timeout=120,
    )
    subprocess.run(
        ["git", "-C", str(ROOT), "worktree", "prune"],
        capture_output=True, text=True, timeout=120,
    )


def current_working_tree_paths() -> list[str]:
    """Files that differ from HEAD or are untracked in the lead checkout."""
    out = subprocess.run(
        ["git", "-C", str(ROOT), "diff", "--name-only", "-z", "HEAD"],
        capture_output=True, check=True, timeout=120,
    ).stdout
    paths = [item for item in out.split(b"\0") if item]
    out = subprocess.run(
        ["git", "-C", str(ROOT), "ls-files", "--others", "--exclude-standard", "-z"],
        capture_output=True, check=True, timeout=120,
    ).stdout
    paths += [item for item in out.split(b"\0") if item]
    return [item.decode("utf-8", "surrogateescape") for item in paths]


def overlay_current_tree(worktree: Path) -> None:
    """Copy the lead checkout's current files over WORKTREE.

    Historical commits in this repository are not self-contained: several
    current fixes live only in the working tree.  A fixture that runs an old
    document-surface or schema file therefore needs the current support files
    around it; its targeted bug file is then restored from BASE-COMMIT by
    REVERT-PATH-FROM-REVISION.
    """
    for relative in current_working_tree_paths():
        source = ROOT / relative
        target = worktree / relative
        if source.is_file():
            target.parent.mkdir(parents=True, exist_ok=True)
            shutil.copy2(source, target)
        elif not source.exists():
            try:
                target.unlink()
            except FileNotFoundError:
                pass


def revert_path_from_revision(worktree: Path, relative: str, revision: str) -> None:
    """Restore WORKTREE/RELATIVE from REVISION, or delete it when absent there."""
    result = subprocess.run(
        ["git", "-C", str(ROOT), "show", f"{revision}:{relative}"],
        capture_output=True, timeout=120,
    )
    target = worktree / relative
    if result.returncode == 0:
        target.parent.mkdir(parents=True, exist_ok=True)
        target.write_bytes(result.stdout)
    else:
        try:
            target.unlink()
        except FileNotFoundError:
            pass


def prepare_repo_worktree(fid: str, meta: dict, run_dir: Path) -> Path:
    worktree = run_dir / "repo"
    add_worktree(worktree, meta["base_commit"])
    if meta.get("overlay_current"):
        overlay_current_tree(worktree)
    for relative in meta.get("revert", []):
        revert_path_from_revision(worktree, relative, meta["base_commit"])
    for patch in meta.get("patches", []):
        subprocess.run(
            ["git", "-C", str(worktree), "apply", "--whitespace=nowarn",
             str(fixture_dir(fid) / patch)],
            check=True, capture_output=True, text=True, timeout=120,
        )
    probe = meta.get("probe")
    probe_source = fixture_dir(fid) / "probe.lisp"
    if probe and probe_source.exists():
        target = worktree / probe
        target.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(probe_source, target)
    return worktree


def preflight_one(fid: str, meta: dict, timeout: int) -> dict:
    """Assert the fixture is red before the model and green at HEAD/answer."""
    run_dir = Path(tempfile.mkdtemp(prefix=f"em1-pre-{fid}-", dir=str(SCRATCH)))
    row: dict = {"id": fid, "kind": meta.get("kind", "control")}
    try:
        if meta.get("requires_repo"):
            probe = meta.get("probe")
            row["probe"] = probe
            row["base_commit"] = meta.get("base_commit")
            base_dir = run_dir / "base"
            head_dir = run_dir / "head"
            add_worktree(base_dir, meta["base_commit"])
            if meta.get("overlay_current"):
                overlay_current_tree(base_dir)
                for relative in meta.get("revert", []):
                    revert_path_from_revision(base_dir, relative, meta["base_commit"])
                for patch in meta.get("patches", []):
                    subprocess.run(
                        ["git", "-C", str(base_dir), "apply", "--whitespace=nowarn",
                         str(fixture_dir(fid) / patch)],
                        check=True, capture_output=True, text=True, timeout=120,
                    )
            else:
                add_worktree(head_dir, "HEAD")
            probe_source = fixture_dir(fid) / "probe.lisp"
            trees = (base_dir, head_dir) if not meta.get("overlay_current") else (base_dir,)
            for tree in trees:
                if probe and probe_source.exists():
                    target = tree / probe
                    target.parent.mkdir(parents=True, exist_ok=True)
                    shutil.copy2(probe_source, target)
            base_exit, base_out = run_check(
                fid, base_dir, meta, timeout,
                extra_env=worktree_env(run_dir),
            )
            if meta.get("overlay_current"):
                head_exit, head_out = None, "overlay fixture: current working tree is the green reference"
            else:
                head_exit, head_out = run_check(
                    fid, head_dir, meta, timeout,
                    extra_env=worktree_env(run_dir),
                )
            # This checkout carries unreleased fixes; the working tree is the
            # effective "after" state and pristine HEAD may predate them.  Record
            # both so a red HEAD caused by unreleased work is visible, not hidden.
            probe_path = ROOT / probe if probe else None
            probe_source = fixture_dir(fid) / "probe.lisp"
            created_probe = False
            if probe_path and probe_source.exists() and not probe_path.exists():
                probe_path.parent.mkdir(parents=True, exist_ok=True)
                shutil.copy2(probe_source, probe_path)
                created_probe = True
            try:
                current_exit, current_out = run_check(
                    fid, ROOT, meta, timeout,
                    extra_env=worktree_env(run_dir),
                )
            finally:
                if created_probe and probe_path:
                    try:
                        probe_path.unlink()
                    except FileNotFoundError:
                        pass
            row.update({
                "base_exit": base_exit,
                "base_red": base_exit not in (0, None),
                "head_exit": head_exit,
                "head_green": head_exit == 0,
                "current_exit": current_exit,
                "current_green": current_exit == 0,
                "green_reference": "working-tree" if current_exit == 0 else "none",
                "base_tail": base_out[-500:],
                "head_tail": head_out[-500:],
                "current_tail": current_out[-500:],
            })
            remove_worktree(base_dir)
            if not meta.get("overlay_current"):
                remove_worktree(head_dir)
        elif meta.get("answer_contains"):
            row["answer_expected"] = meta["answer_contains"]
        else:
            workspace = run_dir / "workspace"
            copy_workspace(fid, workspace)
            result_stub = run_dir / "result-stub.json"
            result_stub.write_text("{}", encoding="utf-8")
            exit_code, output = run_check(fid, workspace, meta, timeout, result_file=result_stub)
            row.update({
                "pre_check_exit": exit_code,
                "pre_check_red": exit_code not in (0, None),
                "pre_check_tail": output[-500:],
            })
    finally:
        shutil.rmtree(run_dir, ignore_errors=True)
    return row


def run_one(fid: str, key: str, mode_override: str | None, turn_timeout: int) -> dict:
    meta = load_meta(fid)
    mode = mode_override or meta.get("mode", "repair")
    timeout = int(meta.get("timeout", turn_timeout))
    run_dir = Path(tempfile.mkdtemp(prefix=f"em1-{fid}-", dir=str(SCRATCH)))
    worktree = None
    try:
        if meta.get("requires_repo"):
            worktree = prepare_repo_worktree(fid, meta, run_dir)
            workspace = worktree
        else:
            workspace = run_dir / "workspace"
            copy_workspace(fid, workspace)
        turns_file = fixture_dir(fid) / "turns.json"
        if turns_file.exists():
            prompts = json.loads(turns_file.read_text(encoding="utf-8"))
            if not isinstance(prompts, list) or not prompts:
                raise ValueError(f"{turns_file} must hold a non-empty JSON array")
        else:
            prompts = [(fixture_dir(fid) / "prompt.txt").read_text(encoding="utf-8")]
        dsh_home = run_dir / "dsh"
        dsh_home.mkdir()
        state = run_dir / "state"
        state.mkdir()

        results = []
        driver_exits = []
        driver_outputs = []
        driver_error = None
        elapsed = 0
        for index, prompt in enumerate(prompts):
            prompt_file = run_dir / f"prompt-{index}.txt"
            prompt_file.write_text(prompt, encoding="utf-8")
            result_file = run_dir / f"result-{index}.json"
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
            if len(prompts) > 1:
                env["EM1_KEEP_STATE"] = "1"
                if index > 0:
                    env["EM1_RESUME"] = "1"
            if worktree is not None:
                env.update({
                    "EM1_ROOT": str(workspace),
                    "EM1_EVAL_WORKSPACE": str(ROOT.parent),
                    "EIKONAL_WORKSPACE": str(ROOT.parent),
                })
            if meta.get("page"):
                env["EM1_PAGE"] = str(workspace / meta["page"])

            started = time.time()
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
                exit_code = proc.returncode
                full_output = proc.stdout + proc.stderr
                output = full_output[-6000:]
            except subprocess.TimeoutExpired as exc:
                exit_code = 124
                def as_text(value):
                    if isinstance(value, bytes):
                        return value.decode("utf-8", "replace")
                    return value or ""
                full_output = as_text(exc.stdout) + as_text(exc.stderr)
                output = full_output[-6000:]
                driver_error = "driver subprocess timed out"
            elapsed += round((time.time() - started) * 1000)
            driver_exits.append(exit_code)
            driver_outputs.append(output)
            try:
                (run_dir / f"driver-output-{index}.txt").write_text(
                    full_output, encoding="utf-8", errors="replace"
                )
            except OSError:
                pass
            result_i: dict = {}
            if result_file.exists():
                try:
                    result_i = json.loads(result_file.read_text(encoding="utf-8"))
                except Exception as exc:  # pragma: no cover - defensive
                    driver_error = f"bad result json: {exc}"
            results.append(result_i)

        last = results[-1] if results else {}
        usage_keys = ("input", "output", "cache-read", "cache-write")
        totals = {
            key: sum(int((r.get("usage-totals") or {}).get(key) or 0) for r in results)
            for key in usage_keys
        }
        tools = []
        tool_calls = []
        tool_errors = 0
        for partial in results:
            tools.extend(partial.get("tools") or [])
            tool_calls.extend(partial.get("tool-calls") or [])
            tool_errors += int(partial.get("tool-errors") or 0)
        result = dict(last)
        result.update({
            "status": last.get("status", "driver-error"),
            "steps": sum(int(r.get("steps") or 0) for r in results),
            "tool-count": sum(int(r.get("tool-count") or 0) for r in results),
            "tool-errors": tool_errors,
            "tools": tools,
            "tool-calls": tool_calls,
            "usage-totals": totals,
            "messages": last.get("messages", []),
            "turn-end": last.get("turn-end"),
        })
        driver_exit = next((code for code in driver_exits if code != 0), 0)
        driver_output = "\n".join(
            output for code, output in zip(driver_exits, driver_outputs) if code != 0
        )[-6000:]
        result_file = run_dir / f"result-{len(prompts) - 1}.json"
        check_env = worktree_env(run_dir) if worktree is not None else None
        check_exit, check_output = run_check(
            fid, workspace, meta, 300, result_file=result_file, extra_env=check_env
        )
        answer = answer_text(result)
        if meta.get("answer_contains"):
            check_exit = 0 if meta["answer_contains"].lower() in answer.lower() else 1
            check_output = f"answer_contains {meta['answer_contains']!r}: {answer[-2000:]}"
        expectation_failures = []
        if meta.get("require_probe_ran") and not probe_ran(meta, result):
            expectation_failures.append("probe was not run")
        if meta.get("require_tool_error") and int(result.get("tool-errors") or 0) <= 0:
            expectation_failures.append("no tool error was recorded")
        passed = check_exit == 0 and not expectation_failures
        false_fixed = bool(FALSE_FIXED.search(answer)) and not passed
        usage = usage_from_result(result)
        row = {
            **meta,
            "id": fid,
            "mode": mode,
            "status": result.get("status", "driver-error"),
            "driver_exit": driver_exit,
            "driver_error": driver_error,
            "check_exit": check_exit,
            "check_output": check_output + (
                "\nEXPECTATION-FAIL: " + "; ".join(expectation_failures)
                if expectation_failures else ""
            ),
            "passed": passed,
            "false_fixed": false_fixed,
            "probe_ran": probe_ran(meta, result),
            "elapsed_ms": result.get("elapsed-ms", elapsed),
            "driver_elapsed_ms": elapsed,
            "tokens": usage["uncached"] + usage["output"],
            "uncached_tokens": usage["uncached"],
            "output_tokens": usage["output"],
            "cache_read_tokens": usage["cache-read"],
            "cache_write_tokens": usage["cache-write"],
            "total_tokens": sum(usage.values()),
            "steps": result.get("steps", 0),
            "tool_count": result.get("tool-count", result.get("tool_count", 0)),
            "tool_errors": result.get("tool-errors", result.get("tool_errors", 0)),
            "tools": result.get("tools", []),
            "tool_calls": result.get("tool-calls", []),
            "turn_end": result.get("turn-end"),
            "answer": answer[-4000:],
            "driver_output": driver_output if driver_exit not in (0,) else "",
            "run_dir": str(run_dir),
        }
        return row
    finally:
        if worktree is not None:
            remove_worktree(worktree)


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--fixtures", nargs="*", default=None)
    parser.add_argument("--all", action="store_true")
    parser.add_argument("--preflight", action="store_true",
                        help="only check fixture preconditions (red before/green at HEAD)")
    parser.add_argument("--repeat", type=int, default=1)
    parser.add_argument("--mode", default=None)
    parser.add_argument("--timeout", type=int, default=600)
    parser.add_argument("--out", default=None)
    args = parser.parse_args()

    key = api_key()
    if not key and not args.preflight:
        print("EM1: no DEEPSEEK_API_KEY in the environment or ~/.eikonal.d/config.lisp", file=sys.stderr)
        return 2
    SCRATCH.mkdir(parents=True, exist_ok=True)
    ids = args.fixtures or (fixture_ids() if args.all else ["control-add"])
    if args.preflight:
        rows = [preflight_one(fid, load_meta(fid), args.timeout) for fid in ids]
        for row in rows:
            print(json.dumps(row, ensure_ascii=False), flush=True)
        ok = all(
            row.get("base_red", row.get("pre_check_red", True))
            and (row.get("head_green", True) or row.get("current_green", False))
            for row in rows
        )
        print(f"EM1-PREFLIGHT fixtures={len(rows)} ok={ok}")
        return 0 if ok else 1

    rows = []
    for repeat in range(args.repeat):
        for fid in ids:
            print(f"EM1: {fid} (repeat {repeat + 1}/{args.repeat}) ...", flush=True)
            row = run_one(fid, key, args.mode, args.timeout)
            rows.append(row)
            print(
                f"  {row.get('status')} check={row.get('check_exit')} "
                f"pass={row.get('passed')} tokens={row.get('tokens')} "
                f"cache-read={row.get('cache_read_tokens')} probe-ran={row.get('probe_ran')} "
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
