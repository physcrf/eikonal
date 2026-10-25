#!/usr/bin/env bash
# The project-level gate: three checkouts, one command.
#
#   dev/check-all.sh          structure + editor build (fast, no window)
#   dev/check-all.sh --full   also runs the audits (chat, editor, plugins, help, …)
#
# The three checkouts are eikonal/, ../mcclim/ (the SDL2 bindings live in its sdl2/)
# and ../cl-deepseek-harness/; ASDF finds them through the workspace source registry
# that dev/bootstrap.lisp registers.
# Stages:
#
#   1. cl-deepseek-harness/tools/generate-umbrellas.py --check
#        The two umbrella files are generated from the tree; a stale one fails.
#   2. dev/check-structure.lisp
#        Core umbrella loads (no tests), editor builds without the process
#        host, optional host umbrella loads.
#   3. run.sh EIKONAL_RUN=0
#        The editor's own build entry, including its chat backend.
#   4. --full only: dev/audits/check-document-model.lisp
#        The EIKONAL.DOCUMENT protocol: nodes, positions/ranges, insert/delete/
#        replace, annotations, fragments, and the buffer projection (no window).
#   5. --full only: dev/audits/check-document-eik.lisp
#        Phase 2: the annotation protocol on buffers and `.eik` as the document
#        layer's serialization (rich text styles/links, formulas, images,
#        buffer-modified-p; no network, no window).
#   6. --full only: dev/audits/check-render-nodes.lisp
#        Phase 3: the node renderer registry (NODE-METRICS / RENDER-NODE) and
#        DRAW-DOCUMENT - metrics, text/annotation ink, inline objects, blocks,
#        and the same document rendered into two streams (offscreen).
#   7. --full only: dev/audits/check-document-window.lisp
#        The read-only document window (M-x show-document-window): a frame whose
#        pane draws a buffer or a document through DRAW-DOCUMENT, with scrolling
#        (offscreen SDL window).
#   8. --full only: dev/audits/check-document-transaction.lisp
#        Phase 4 protocol: document transactions (one revision/notification/undo
#        step, nesting, rollback) and document-level undo/redo on SIMPLE-DOCUMENT
#        (no window).
#   9. --full only: dev/audits/check-chat-document.lisp
#        Phase 5 first step: chat messages as message-nodes, a chat session as a
#        simple-document, and DRAW-DOCUMENT's block layout (offscreen raster).
#   10. --full only: dev/audits/check-chat-harness.lisp
#        The editor/harness wiring audit (scripted adapter, no network).
#   11. --full only: dev/audits/check-editor-tools.lisp
#        The editor bridge -> dsh tool wiring audit (unsaved buffers, no window).
#   12. --full only: dev/audits/check-image-object.lisp
#        The image object's persistence and placeholder metrics (no bitmap reader).
#   13. --full only: dev/audits/check-chat-transcript-pane.lisp
#        The buffer-backed chat pane's rich view (Markdown / code card / table /
#        user bubble / live line), cursor, selection and fold logic (headless;
#        rendering is covered by the dev/repl probes).
#  14. --full only: dev/audits/check-isearch.lisp
#        C-s / C-r literal incremental search (input buffer and chat history),
#        driven through the real command loop on an offscreen SDL window.
#  15. --full only: dev/audits/check-help.lisp
#        The C-h help system (help buffer, links, describe-*, apropos, history),
#        driven through the real command loop on an offscreen SDL window.
#  16. --full only: dev/audits/check-plugins.lisp + check-markdown.lisp
#        Plugin discovery/manifest/API version/lifecycle/load-unload, the public
#        EIKONAL.API surface, M-x list-plugins, and the Markdown plugin's mode and
#        file-type wiring.
#  17. --full only: dev/audits/check-kill-ring.lisp
#        The fragment kill ring: global ring, cross-buffer paste of text,
#        formulas, images and rich text, annotations, origins/viewer data,
#        M-y and undo (no window).
#  18. --full only: dev/audits/check-chat-markdown.lisp
#        The Markdown parser/serializer round trip, including inline and block
#        math, tables, links and the canonical form (no window).
#  19. --full only: dev/audits/check-smex.lisp
#        The M-x smex selector: history/usage ranking, fuzzy matching, key
#        display, persistence, and the real M-x/TAB/RET/C-g loop (offscreen SDL).
set -euo pipefail

here=$(cd "$(dirname "$0")" && pwd)
eikonal=$(cd "$here/.." && pwd)
workspace=$(cd "$eikonal/.." && pwd)
dsh="$workspace/cl-deepseek-harness"

echo "=== 1/19 umbrella freshness ==="
python3 "$dsh/tools/generate-umbrellas.py" --check

echo "=== 2/19 structure: umbrellas, editor, host split ==="
( cd "$eikonal" && sbcl --non-interactive --load "$here/check-structure.lisp" )

echo "=== 3/19 editor build (no window) ==="
( cd "$eikonal" && EIKONAL_RUN=0 ./run.sh ) | tail -n 4

if [ "${1:-}" = "--full" ]; then
    echo "=== 4/19 document model audit ==="
    ( cd "$eikonal/dev/audits" && sbcl --non-interactive --load check-document-model.lisp ) \
        | grep -E '@@@' | tail -n 3
    echo "=== 5/19 document eik audit ==="
    ( cd "$eikonal/dev/audits" && sbcl --non-interactive --load check-document-eik.lisp ) \
        | grep -E '@@@' | tail -n 3
    echo "=== 6/19 render node audit ==="
    ( cd "$eikonal/dev/audits" && sbcl --non-interactive --load check-render-nodes.lisp ) \
        | grep -E '@@@' | tail -n 3
    echo "=== 7/19 document window audit ==="
    ( cd "$eikonal/dev/audits" && SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load check-document-window.lisp ) \
        | grep -E '@@@' | tail -n 8
    echo "=== 8/19 document transaction audit ==="
    ( cd "$eikonal/dev/audits" && sbcl --non-interactive --load check-document-transaction.lisp ) \
        | grep -E '@@@' | tail -n 3
    echo "=== 9/19 chat document audit ==="
    ( cd "$eikonal/dev/audits" && sbcl --non-interactive --load check-chat-document.lisp ) \
        | grep -E '@@@' | tail -n 3
    echo "=== 10/19 chat backend audit ==="
    ( cd "$eikonal/dev/audits" && sbcl --non-interactive --load check-chat-harness.lisp ) | tail -n 3
    echo "=== 11/19 editor tools audit ==="
    ( cd "$eikonal/dev/audits" && sbcl --non-interactive --load check-editor-tools.lisp ) | tail -n 3
    echo "=== 12/19 image object audit ==="
    ( cd "$eikonal/dev/audits" && sbcl --non-interactive --load check-image-object.lisp ) | tail -n 3
    echo "=== 13/19 chat transcript pane audit ==="
    ( cd "$eikonal/dev/audits" && sbcl --non-interactive --load check-chat-transcript-pane.lisp ) | tail -n 3
    echo "=== 14/19 isearch audit ==="
    ( cd "$eikonal/dev/audits" && SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load check-isearch.lisp ) \
        | grep -E '@@@' | tail -n 3
    echo "=== 15/19 help audit ==="
    ( cd "$eikonal/dev/audits" && SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load check-help.lisp ) \
        | grep -E '@@@' | tail -n 3
    echo "=== 16/19 plugin audits ==="
    ( cd "$eikonal/dev/audits" && sbcl --non-interactive --load check-plugins.lisp ) \
        | grep -E '@@@' | tail -n 3
    ( cd "$eikonal/dev/audits" && sbcl --non-interactive --load check-markdown.lisp ) \
        | grep -E '@@@' | tail -n 3
    echo "=== 17/19 kill ring audit ==="
    ( cd "$eikonal/dev/audits" && sbcl --non-interactive --load check-kill-ring.lisp ) \
        | grep -E '@@@' | tail -n 3
    echo "=== 18/19 chat Markdown codec audit ==="
    ( cd "$eikonal/dev/audits" && sbcl --non-interactive --load check-chat-markdown.lisp ) \
        | grep -E '@@@' | tail -n 3
    echo "=== 19/19 smex audit ==="
    ( cd "$eikonal/dev/audits" && SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load check-smex.lisp ) \
        | grep -E '@@@' | tail -n 5
else
    echo "=== 4/19 … 19/19 skipped (pass --full for the audits) ==="
fi

echo "=== CHECK-ALL-OK ==="
