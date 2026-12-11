# EM2 document tasks (manual, model-level)

One real model turn per task, like `dev/agent-eval/bugfix/`: an offscreen editor
frame opens the task page, the chat backend runs in `:document` mode, and a shell
check judges the saved page.  Not a gate.

## paragraph-edit

The page says "The quick brown fox jumps over the lazy dog."; the task is to
replace `lazy` with `sleepy` and save.

```sh
tmp=$(mktemp -d)
cp dev/agent-eval/document/paragraph-edit/page.eikon \
   dev/agent-eval/document/paragraph-edit/prompt.txt "$tmp/"
DEEPSEEK_API_KEY=$(python3 - <<'PY'
import re, pathlib
text = pathlib.Path.home().joinpath(".eikonal.d/config.lisp").read_text()
m = re.search(r'\(setf\s+\(uiop:getenv\s+"DEEPSEEK_API_KEY"\)\s+"([^"]+)"\)', text)
print(m.group(1) if m else "")
PY
) \
EM1_ROOT=$PWD \
EM1_WORKSPACE=$tmp \
EM1_PAGE=$tmp/page.eikon \
EM1_PROMPT_FILE=$tmp/prompt.txt \
EM1_MODE=document \
EM1_OUT=$tmp/result.json \
EM1_STATE=$tmp/state \
EM1_DSH_HOME=$tmp/dsh \
EM1_TASK=paragraph-edit \
EM1_TIMEOUT=600 \
SDL_VIDEODRIVER=offscreen EIKONAL_RUN=0 EIKONAL_AUTOSAVE=0 \
EIKONAL_AGENT_RUNTIME_WRITE=1 \
sbcl --non-interactive --disable-debugger --load dev/agent-eval/bugfix/run-turn.lisp
sh dev/agent-eval/document/paragraph-edit/check.sh "$tmp/page.eikon"
```

## reorder-list

Two `block-page :list-item` blocks; swap them with `block-move-down`, keep both
texts, save.  `check.sh` requires Second item before First item.

First run (2026-12-12): 59 calls / 57 steps / 88,086 tokens / 153.2s; the move
and save worked, but the run found that `block-move-down` was not on the undo
stack.  That is fixed (`move-top-level-block` now opens a session transaction
and stamps it); `check-block-move-undo-live` 6/0 covers move → undo → redo.

## read-image

The `.eikon` page embeds a 64×64 PNG (red field, blue disc).  The task is to
find the file, use `read_image`, and report the dominant colour and the middle
shape without editing the page.  `check.sh` takes result.json and requires the
read_image tool plus red and blue in the answer.

First run (2026-12-12): 5 calls / 5 steps / 22,396 tokens / 11.7s; editor×2 /
read / glob / read_image; red field and blue disc reported; page revision 0.

## cross-block-replace

Two paragraphs each contain `colour`; the task is to replace both with `color`,
leave everything else unchanged and save.  `check.sh` requires two `color` and
no `colour`.

First run (2026-12-12): 21 calls / 19 steps / 30,956 tokens / 48.8s; tools were
grep/editor/read/editor-act; one transaction with two range ops, revision
0→1, one undo entry, saved, check passed.

## write-rewrite

The page says "We utilize a variety of methods in order to analyze the data.";
the task is to use `use` and `to`, leave the rest untouched and save.  `check.sh`
requires the direct sentence and rejects `utilize` / `in order to`.

First run (2026-12-12): 18 calls / 19 steps / 34,198 tokens / 28.9s; only
read/grep/editor/editor-act, revision 0→1, saved, check passed.

## formula-append

The page says `Energy: ` and declares `:requires ("eikonal.math")`; the task is
to add a display formula `E = mc^2` below the paragraph with
`editor-act {op:"call-command", name:"page-set-node", argument:"+1 (math-formula
(seq #\\E #\\= #\\m (sup #\\c 2)) :style :display :version 1)"}` and save.
`check.sh` requires a real `(math-formula …)` node with `sup`, not a literal
`$...$` text run.

First successful run (2026-12-12): 64 calls / 48 steps / 70,605 tokens / 109.8s;
one TEXT node plus one FORMULA node, revision 0→1, saved.  The run also exposed
`platform-call-command` signalling a `command-failed` symbol without a class in
the platform package; that is fixed (see the EM2 task §5).

`EM1_PAGE` is optional support in `run-turn.lisp` (2026-12-12): it opens the page
before the bridge/turn so the `:document` action space and its
`eikonal:document-context` section see a real document page.

First run (2026-12-12, deepseek-flash): completed, 17 tool calls / 16 steps /
30,471 tokens / 40s; tools were editor/editor-act/read/grep only (no bash, no
lisp); the page was edited through `editor-act {op:"edit"}` with
`expect_revision: 0` and saved with `save-buffer`; check passed.  Four tool
errors were transient editor query timeouts and the model recovered.
