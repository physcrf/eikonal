#!/bin/bash
# Run the stable, self-contained probes (no external services, offscreen SDL).
# Not a gate: this is the manual sweep referenced by documentation/clim-foundation.md.
# Usage: dev/probes/run-all.sh [probe ...]
set -u
cd "$(dirname "$0")/../.." || exit 2
export SDL_VIDEODRIVER=offscreen
export EIKONAL_AUTOSAVE=0
probes=(
  check-minibuffer-accept
  check-minibuffer-pane-accept
  check-command-accept
  check-command-metadata
  check-dired-confirm
  check-dired-paths
  check-clim-internals
  check-av-keys
  check-read-only-approval
  check-verification-approval
  check-approval-surface
  check-notify
  check-ask
  check-ask-async
  check-av-pane
  check-ask-pane
  check-ask-form
  check-ask-form-pane
  check-chat-live
  check-event-queue
  check-task-bar-buttons
  check-pointer-input-context
  check-block-click-translator
  check-sdl-click-translator
  check-surface-accept
  check-status-permission
  check-small-doc-click
  check-record-draws
  check-document-scrollbar-gadget
  check-split-layout
  check-split-pane-focus
  check-dormant-caret
  check-resize-caret
  check-ui-scale-poll
  check-external-document-map
  check-os-focus
  check-multi-frame-focus
  check-rotate-window
  check-window-close
  check-separator-drag
  check-debugger-choice
  check-focus-protocol
  check-focus-manager
  check-focus-context
  check-focus-scope-algebra
  check-focus-modal-layer
  check-focus-queue
  check-focus-async-matrix
  check-focus-degraded
  check-focus-history
  check-focus-environment
  check-focus-shadow
  check-focus-pane-manager
  check-focus-modal-manager
  check-focus-binding
  check-document-navigable
  check-focus-scope
  check-focus-table
  check-focus-formula
  check-formula-key-path
  check-focus-child-restore
  check-table-cell-tab
  check-document-cursor-units
  check-document-cursor-parity
  check-document-motion-fuzz
  check-structure-read-only
  in1-annotation-revision
  check-focus-unification
  check-focus-transition
  check-caret-point
  check-caret-records
  check-caret-roles
  check-caret-escape
  check-caret-spelling
  check-caret-cell-involution
  check-caret-code-scroll
  check-caret-code-scroll-selection
  check-caret-editor-scroll
  check-scroll-dirty-region
  check-caret-editor-text-scroll
  check-buffer-modified
  check-block-fold-cost
  check-hit-test-fallback
  check-focus-fuzz
  check-picker-i18n
  check-focus-latency
  check-focus-golden
  check-text-pane-focus
  check-focus-bench
  check-question-ask
  check-question-choice
  check-question-focus
  check-object-hit-test
  check-menu-filter
  check-rack-enabled
  check-clipping-slot
  check-typeset-block-record
  check-typeset-highlight-record
  check-block-record-pane
  check-block-record-display
  check-records-replay
  check-status-line
  check-progress-bar
  check-task-bar-progress
  check-thin-scroll-bar
  check-icon-button
  check-updating-output
  check-esa-umbrella
  check-esa-deps
  check-smex-core
  check-smex-focus
  check-completion-focus
  check-completion-pane-focus
  check-isearch-focus
  check-isearch-history-focus
  check-mx-focus
  check-smex-provider
  check-typing-latency
  check-clim-damage
  check-clim-repaint-contract
  check-clim-projection
  check-clim-decoration
  check-clim-interaction
  check-clim-focus-api
  check-interaction-target
)
if [ "$#" -gt 0 ]; then probes=("$@"); fi
fail=0
for probe in "${probes[@]}"; do
  printf '== %s ... ' "$probe"
  if timeout 180 sbcl --non-interactive --disable-debugger \
       --load "dev/probes/${probe}.lisp" >"/tmp/eikonal-probe-${probe}.log" 2>&1; then
    marker=$(grep -E '@@@' "/tmp/eikonal-probe-${probe}.log" | tail -1)
    echo "${marker:-passed}"
  else
    echo "FAILED (see /tmp/eikonal-probe-${probe}.log)"
    fail=$((fail+1))
  fi
done
if [ "$fail" -ne 0 ]; then echo "probes: $fail failed"; exit 1; fi
echo "probes: all passed"
