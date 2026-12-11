# EM1 bug-fix eval

Model-level bug-fix fixtures for the EM1 mode.  This is a manual probe, not a
gate; it calls the real model and costs tokens.

`EM1_PAGE=/path/page.eikon` opens a document page before the chat bridge/turn;
used by the EM2 document tasks in `../document/`.  `EM1_MODE=document` selects the
product action space.

## Control fixtures

`run.py` copies `fixtures/<id>/workspace/` to a temp workspace, asks the chat
backend to do the task (`run-turn.lisp`), then runs `fixtures/<id>/check.sh`.
Three controls are committed:

- `control-add` — fix a Lisp function so `test.lisp` passes;
- `control-edit` — change one word in a text file;
- `control-answer` — read a file and answer from it.

```sh
python3 dev/agent-eval/bugfix/run.py --fixtures control-add control-edit control-answer
```

The runner takes the key from `DEEPSEEK_API_KEY`, else from the first matching
`(setf (uiop:getenv "DEEPSEEK_API_KEY") "...")` in `~/.eikonal.d/config.lisp`.
It never prints or writes the key.

## Real regression fixture

`real-caret-trap` is the 2026-12-11 caret trap.  It needs a git worktree at
`6b570ffa` (the fix's parent) and the new mode code copied into that worktree:

```sh
git worktree add --detach .scratch/em1/worktrees/caret 6b570ffa
cp dev/agent-eval/bugfix/fixtures/real-caret-trap/probe.lisp \
   .scratch/em1/worktrees/caret/dev/probes/check-caret-escape-nested.lisp
# copy code/chat/harness/harness-mode-prompt.lisp, harness-mode.lisp,
# harness-backend.lisp, harness-deployment.lisp, eikonal.chat.harness.asd and
# code/chat/persona.lisp into the worktree, because the mode itself lives there.
```

Then run `run-turn.lisp` with `EM1_ROOT` and `EM1_WORKSPACE` pointing at the
worktree.  The probe must fail before the turn (13 vertical violations) and pass
after.  This is deliberately not automated by `run.py`: booting the editor from
a second checkout is slow and the mode code has to be present in that checkout.

Result (2026-12-11, N=1 fixture): the first isolated run failed (406k tokens, 96
tool calls, `:error`); after adding the instrumentation guardrails to the mode
prompt, the second run passed (160k tokens, 97 calls, commit `0109a3e7`, probe
3/0).  DSH headless passed the same fixture in 96.7k tokens / 41 steps.  N=2
eikonal runs is not a general claim; see the EM1 task §5.

**Isolate the source registry.**  A worktree nested under the main checkout is
found by `asd-directories`, and the probe then loads the main (already fixed)
source: the 2026-12-11 run produced a green probe with **no source diff**.  Put
the worktree under `.scratch` (the main bootstrap skips that name) and point
`EM1_EVAL_WORKSPACE` at a directory containing symlinks to the sibling checkouts
(`eikonal.harness`, `eikonal.clim`, ...) but **not** the main `eikonal`.  The
driver sets `EIKONAL_WORKSPACE` to that directory before loading the checkout's
bootstrap, so the checkout under test is the only `eikonal` source the registry
can see.
