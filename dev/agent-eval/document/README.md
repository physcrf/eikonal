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

`EM1_PAGE` is optional support in `run-turn.lisp` (2026-12-12): it opens the page
before the bridge/turn so the `:document` action space and its
`eikonal:document-context` section see a real document page.

First run (2026-12-12, deepseek-flash): completed, 17 tool calls / 16 steps /
30,471 tokens / 40s; tools were editor/editor-act/read/grep only (no bash, no
lisp); the page was edited through `editor-act {op:"edit"}` with
`expect_revision: 0` and saved with `save-buffer`; check passed.  Four tool
errors were transient editor query timeouts and the model recovered.
