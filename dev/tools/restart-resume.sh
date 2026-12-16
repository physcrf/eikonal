#!/usr/bin/env bash
# restart-resume.sh --- run one continuation prompt in a fresh eikonal child image.
#
#   dev/tools/restart-resume.sh STATE_DIR WORKSPACE PROMPT_FILE OUT_JSON
#
# STATE_DIR must be the EIKONAL_STATE_DIR a previous turn used; the child boots a
# fresh image, restores the chat store, resumes the same chat/harness session
# (EM1_RESUME=1) and sends PROMPT_FILE.  Source edits already on disk and the
# conversation history stay; the model is not asked to replay them.
#
# Set EM1_PROBE to a shell command to run in WORKSPACE after the continuation
# (for example "bash dev/probes/check-xxx.lisp"); its exit status is the script's.
# Set EM1_FIRST=1 when STATE_DIR has no session yet (a fresh first turn).
set -euo pipefail

if [ "$#" -ne 4 ]; then
  sed -n '2,10p' "$0" >&2
  exit 2
fi

state=$1
workspace=$2
prompt=$3
out=$4
here=$(cd "$(dirname "$0")/../.." && pwd)
runner="$here/dev/agent-eval/bugfix/run-turn.lisp"

if [ -z "${DEEPSEEK_API_KEY:-}" ]; then
  echo "restart-resume: DEEPSEEK_API_KEY is not set" >&2
  exit 2
fi

resume=1
if [ "${EM1_FIRST:-0}" = "1" ]; then
  resume=0
fi

EM1_STATE="$state" \
EM1_WORKSPACE="$workspace" \
EM1_PROMPT_FILE="$prompt" \
EM1_OUT="$out" \
EM1_TASK=restart-resume \
EM1_RESUME="$resume" \
EM1_KEEP_STATE=1 \
EM1_TIMEOUT="${EM1_TIMEOUT:-600}" \
  sbcl --non-interactive --disable-debugger --load "$runner"

if [ -n "${EM1_PROBE:-}" ]; then
  (cd "$workspace" && timeout "${EM1_PROBE_TIMEOUT:-600}" bash -lc "$EM1_PROBE")
fi
