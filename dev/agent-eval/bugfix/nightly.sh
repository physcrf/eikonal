#!/usr/bin/env bash
# nightly.sh --- run the fixed EM1 model-level smoke set through a real model.
#
#   DEEPSEEK_API_KEY=... dev/agent-eval/bugfix/nightly.sh
#   EM1_REPEAT=2 ... dev/agent-eval/bugfix/nightly.sh
#
# The document fixtures are intentionally not in this fixed set: they take tens
# of seconds each and are run manually for a document change.  This set covers
# the controls, probe recovery, both real repo regressions, restart/resume and a
# tool-error recovery.  Results go under .scratch/em1/nightly-<stamp>.json; a
# failing fixture makes the command non-zero only after all fixtures ran.
set -euo pipefail
here=$(cd "$(dirname "$0")/../../.." && pwd)
cd "$here"
if [ -z "${DEEPSEEK_API_KEY:-}" ]; then
  echo "nightly: DEEPSEEK_API_KEY is not set" >&2
  exit 2
fi
fixtures=(control-add control-edit control-answer probe-recovery
          real-caret-blank-width real-editor-act-schema restart-resume
          tool-error-recover)
stamp=$(date +%Y%m%d-%H%M%S)
python3 dev/agent-eval/bugfix/run.py \
  --fixtures "${fixtures[@]}" \
  --repeat "${EM1_REPEAT:-1}" \
  --out ".scratch/em1/nightly-${stamp}.json"
