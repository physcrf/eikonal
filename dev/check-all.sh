#!/usr/bin/env bash
# The eikonal gate.  Two scopes, so a sibling checkout cannot hide an
# eikonal regression (or the other way around):
#
#   dev/check-all.sh              eikonal dependency closure + editor build
#   dev/check-all.sh --full       also runs the headless audits
#   dev/check-all.sh --workspace  also checks the sibling harness umbrellas
#
# The eikonal closure is eikonal.editor + eikonal.chat.harness: the chat
# backend pulls the harness systems it actually uses, not the whole
# eikonal.harness umbrella.  The three checkouts are eikonal/,
# ../eikonal.clim/ (the SDL2 bindings live in its sdl2/) and
# ../eikonal.harness/; ASDF finds them through the workspace source registry
# that dev/bootstrap.lisp registers.
#
# --workspace is the integration check: it runs the harness umbrella freshness
# generator and loads the whole core/host umbrellas.  Keep it separate: those
# 186+22 systems are not part of the editor's dependency closure, and a
# work-in-progress harness system must not block an editor change.
set -euo pipefail

# 审计输出的失败汇总（--full 时由 run_audit 填）；非 --full 也要有定义。
audit_failures=""

here=$(cd "$(dirname "$0")" && pwd)
eikonal=$(cd "$here/.." && pwd)
workspace=$(cd "$eikonal/.." && pwd)
harness="$workspace/eikonal.harness"

# 门禁密闭：check / audit / workspace / packages 共用同一套 fasl 与 checkout。
# 用一把 flock 串行化整个 gate；子 gate（check-self-hosting 里嵌的 make check）
# 通过 EIKONAL_GATE_LOCK_HELD 跳过重复加锁，避免自锁。
if [ "${EIKONAL_GATE_LOCK_HELD:-0}" != 1 ] && command -v flock >/dev/null 2>&1; then
    exec 9>"$eikonal/.eikonal-gate.lock"
    if ! flock -n 9; then
        echo "=== 另一个门禁正在跑；等待锁（最多 ${EIKONAL_GATE_LOCK_TIMEOUT:-1800}s） ===" >&2
        if ! flock -w "${EIKONAL_GATE_LOCK_TIMEOUT:-1800}" 9; then
            echo "=== 等待门禁锁超时；放弃本次运行 ===" >&2
            exit 2
        fi
    fi
    export EIKONAL_GATE_LOCK_HELD=1
fi

full=0
workspace_check=0
for arg in "$@"; do
    case "$arg" in
        --full) full=1 ;;
        --workspace) workspace_check=1 ;;
        -h|--help)
            sed -n '2,18p' "$0" | sed 's/^# \{0,1\}//'
            exit 0
            ;;
        *)
            echo "unknown argument: $arg" >&2
            exit 2
            ;;
    esac
done

echo "=== 1/2 eikonal structure: document, editor, narrow chat backend ==="
# LF1 文件大小 ratchet：allowlist 只减不增（tools/check-file-size.py）。
python3 "$eikonal/tools/check-file-size.py"
( cd "$eikonal" && sbcl --non-interactive --load "$here/check-structure.lisp" )
python3 "$eikonal/tools/check-doc-facts.py"

echo "=== 2/2 editor build (no window) ==="
( cd "$eikonal" && EIKONAL_PACKAGES=0 EIKONAL_PACKAGE_AUTO_LOAD=none \
    EIKONAL_RUN=0 ./run.sh ) | tail -n 4

if [ "$workspace_check" = 1 ]; then
    echo "=== workspace: harness umbrella freshness ==="
    python3 "$harness/tools/generate-umbrellas.py" --check

    echo "=== workspace: full harness core + host umbrellas ==="
    ( cd "$eikonal" && sbcl --non-interactive --load "$here/check-workspace.lisp" )
fi

if [ "$full" = 1 ]; then
    # 审计的失败以**两种方式**暴露：非零退出，或输出里带「失败数 = N（N>0）」/
    # 「@@@ 失败 ...」/「@@@ 出错」/「@@@ xxx-FAILED」。以前只看退出码，脚本自己
    # 打印「失败数 = 2」却正常退出时整条门禁仍绿（check-package-runtime 就红过一阵）。
    #
    # 每个审计都有超时；状态目录指到临时目录，避免窗口位置/聊天落盘写进真实
    # ~/.eikonal.d。审计一律串行：它们共用 _eikonal-fasl，并行跑会互相踩。
    audit_state=$(mktemp -d "${TMPDIR:-/tmp}/eikonal-audit-state.XXXXXX")
    trap 'rm -rf "$audit_state"' EXIT
    run_audit() {
        local name=$1
        shift
        echo "=== audit: $name ==="
        local out code attempts=0
        local retries="${EIKONAL_AUDIT_RETRIES:-1}"
        # SDL2/CLIM 的离屏 teardown 偶尔在全部断言通过后 abort（这是 C 侧的
        # double-free，不是断言失败）。退出码失败重跑一次；断言失败不重跑。
        while :; do
            attempts=$((attempts + 1))
            # 审计可能非零退出；用 `|| code=$?` 接住，否则 set -e 会在打印输出前中止。
            out=$( cd "$eikonal/dev/audits" && \
                   EIKONAL_STATE_DIR="$audit_state/" \
                   timeout "${EIKONAL_AUDIT_TIMEOUT:-300}" "$@" 2>&1 ) && code=0 || code=$?
            # 没有 @@@ 行时 grep 返回 1；不要让 pipefail 把整条门禁提前打断。
            printf '%s\n' "$out" | grep -E '@@@' | tail -n 5 || true
            [ "$code" -eq 0 ] && break
            if [ "$attempts" -le "$retries" ]; then
                echo "--- $name exit $code；重跑（$attempts/$retries）---" >&2
                sleep 1
            else
                break
            fi
        done
        if [ "$code" -ne 0 ]; then
            # 非零退出但可能没有 @@@ 失败行：把失败行与输出末尾留下，别只报一个 (exit)。
            printf '%s\n' "$out" | grep -E '@@@ 失败|@@@ 出错' | tail -n 10 >&2 || true
            echo "--- $name failed (exit $code); last 30 lines ---" >&2
            printf '%s\n' "$out" | tail -n 30 >&2
            # 完整输出留在 dev/audits/_failure-<name>.log（*.log 已 gitignore）。
            printf '%s\n' "$out" > "$eikonal/dev/audits/_failure-$name.log"
            echo "--- full output: dev/audits/_failure-$name.log" >&2
            audit_failures="$audit_failures $name(exit)"
        elif printf '%s\n' "$out" | grep -qE \
                '@@@ 失败 |@@@ 出错|失败数 = [1-9]|@@@ FAILED|@@@ [A-Z][A-Z-]*-FAIL'; then
            printf '%s\n' "$out" | grep -E \
                '@@@ 失败 |@@@ 出错|失败数 = [1-9]|@@@ FAILED|@@@ [A-Z][A-Z-]*-FAIL' \
                | tail -n 10 >&2
            audit_failures="$audit_failures $name"
        fi
    }

    run_audit audit-contract sbcl --non-interactive --load check-audit-contract.lisp
    run_audit fold sbcl --non-interactive --load check-fold.lisp
    run_audit font-metrics sbcl --non-interactive --load check-font-metrics.lisp
    run_audit glyph-dump sbcl --non-interactive --load check-glyph-dump.lisp
    run_audit info sbcl --non-interactive --load check-info.lisp
    run_audit markdown-images env SDL_VIDEODRIVER=offscreen \
        sbcl --non-interactive --load check-markdown-images.lisp
    run_audit document-model sbcl --non-interactive --load check-document-model.lisp
    run_audit document-write-paths sbcl --non-interactive \
        --load check-document-write-paths.lisp
    run_audit annotation-authority sbcl --non-interactive \
        --load check-annotation-authority.lisp
    run_audit layout-authority sbcl --non-interactive \
        --load check-layout-authority.lisp
    run_audit extension-neutrality sbcl --non-interactive \
        --load check-extension-neutrality.lisp
    run_audit document-format-retire sbcl --non-interactive --load check-document-format-retire.lisp
    run_audit document-projection sbcl --non-interactive \
        --load check-document-projection.lisp
    run_audit typesetting-parity sbcl --non-interactive \
        --load check-typesetting-parity.lisp
    run_audit typesetting-pages sbcl --non-interactive \
        --load check-typesetting-pages.lisp
    run_audit typesetting-blocks sbcl --non-interactive \
        --load check-typesetting-blocks.lisp
    run_audit typeset-surface env SDL_VIDEODRIVER=offscreen \
        sbcl --non-interactive --load check-typeset-surface.lisp
    run_audit layout-incremental env SDL_VIDEODRIVER=offscreen \
        sbcl --non-interactive --load check-layout-incremental.lisp
    run_audit layout-perf sbcl --non-interactive --load check-layout-perf.lisp
    run_audit dired env SDL_VIDEODRIVER=offscreen \
        sbcl --non-interactive --load check-dired.lisp
    run_audit document-capabilities sbcl --non-interactive \
        --load check-document-capabilities.lisp
    run_audit document-eik sbcl --non-interactive --load check-document-eik.lisp
    run_audit foreign-objects sbcl --non-interactive --load check-foreign-objects.lisp
    run_audit link-open sbcl --non-interactive --load check-link-open.lisp
    run_audit render-nodes sbcl --non-interactive --load check-render-nodes.lisp
    run_audit caret-repaint sbcl --non-interactive \
        --load check-caret-repaint.lisp
    run_audit document-window env SDL_VIDEODRIVER=offscreen \
        sbcl --non-interactive --load check-document-window.lisp
    run_audit window-position sbcl --non-interactive --load check-window-position.lisp
    run_audit document-editor sbcl --non-interactive --load check-document-editor.lisp
    run_audit document-editor-window env SDL_VIDEODRIVER=offscreen \
        sbcl --non-interactive --load check-document-editor-window.lisp
    run_audit document-surface env SDL_VIDEODRIVER=offscreen \
        sbcl --non-interactive --load check-document-surface.lisp
    run_audit main-surface env SDL_VIDEODRIVER=offscreen \
        sbcl --non-interactive --load check-main-surface.lisp
    run_audit document-transaction sbcl --non-interactive --load check-document-transaction.lisp
    run_audit tree-annotations sbcl --non-interactive --load check-tree-annotations.lisp
    run_audit chat-document sbcl --non-interactive --load check-chat-document.lisp
    run_audit chat-surface env SDL_VIDEODRIVER=offscreen \
        sbcl --non-interactive --load check-chat-surface.lisp
    run_audit chat-presentation sbcl --non-interactive \
        --load check-chat-presentation.lisp
    run_audit chat-harness sbcl --non-interactive --load check-chat-harness.lisp
    run_audit editor-tools sbcl --non-interactive --load check-editor-tools.lisp
    run_audit platform-query sbcl --non-interactive --load check-platform-query.lisp
    run_audit action-space sbcl --non-interactive --load check-action-space.lisp
    run_audit platform-page sbcl --non-interactive --load check-platform-page.lisp
    run_audit ai-status-bar sbcl --non-interactive --load check-ai-status-bar.lisp
    run_audit platform-command env SDL_VIDEODRIVER=offscreen \
        sbcl --non-interactive --load check-platform-command.lisp
    run_audit platform-edit env SDL_VIDEODRIVER=offscreen \
        sbcl --non-interactive --load check-platform-edit.lisp
    run_audit platform-runtime sbcl --non-interactive --load check-platform-runtime.lisp
    run_audit platform-write sbcl --non-interactive --load check-platform-write.lisp
    run_audit runtime-recovery bash check-runtime-recovery.sh
    run_audit agent-eval env SDL_VIDEODRIVER=offscreen \
        sbcl --non-interactive --load check-agent-eval.lisp
    run_audit platform-self sbcl --non-interactive --load check-platform-self.lisp
    # 这条审计会临时改 platform-self.lisp 再还原；被 timeout 杀掉时 unwind-protect
    # 不一定跑。先备份，审计结束（无论成败）再恢复，避免留脏文件。
    self_source="$eikonal/code/gui/clim-esa/platform-self.lisp"
    cp "$self_source" "$audit_state/platform-self.lisp.bak"
    run_audit self-hosting sbcl --non-interactive --load check-self-hosting.lisp
    cp "$audit_state/platform-self.lisp.bak" "$self_source"
    run_audit self-dev sbcl --non-interactive --load check-self-dev.lisp
    run_audit approval-bridge sbcl --non-interactive --load check-approval-bridge.lisp
    run_audit modes sbcl --non-interactive --load check-modes.lisp
    run_audit text-mode sbcl --non-interactive --load check-text-mode.lisp
    run_audit undo sbcl --non-interactive --load check-undo.lisp
    run_audit session-undo sbcl --non-interactive --load check-session-undo.lisp
    run_audit file-io sbcl --non-interactive --load check-file-io.lisp
    run_audit completion sbcl --non-interactive --load check-completion.lisp
    run_audit init-file sbcl --non-interactive --load check-init-file.lisp
    run_audit chat-render-cache sbcl --non-interactive --load check-chat-render-cache.lisp
    run_audit chat-fold sbcl --non-interactive --load check-chat-fold.lisp
    run_audit chat-history sbcl --non-interactive --load check-chat-history.lisp
    run_audit chat sbcl --non-interactive --load check-chat.lisp
    run_audit chat-empty-reply sbcl --non-interactive --load check-chat-empty-reply.lisp
    run_audit chat-interrupt sbcl --non-interactive --load check-chat-interrupt.lisp
    run_audit chat-live-reasoning sbcl --non-interactive --load check-chat-live-reasoning.lisp
    run_audit chat-questions sbcl --non-interactive --load check-chat-questions.lisp
    run_audit chat-resume sbcl --non-interactive --load check-chat-resume.lisp
    run_audit chat-stall sbcl --non-interactive --load check-chat-stall.lisp
    run_audit chat-store sbcl --non-interactive --load check-chat-store.lisp
    run_audit chat-stream sbcl --non-interactive --load check-chat-stream.lisp
    run_audit chat-summary sbcl --non-interactive --load check-chat-summary.lisp
    run_audit chat-heading-font sbcl --non-interactive --load check-chat-heading-font.lisp
    run_audit chat-icons sbcl --non-interactive --load check-chat-icons.lisp
    run_audit chat-inspect sbcl --non-interactive --load check-chat-inspect.lisp
    run_audit chat-status sbcl --non-interactive --load check-chat-status.lisp
    run_audit body-font sbcl --non-interactive --load check-body-font.lisp
    run_audit chat-frame-cleanup sbcl --non-interactive --load check-chat-frame-cleanup.lisp
    run_audit decoration-editing sbcl --non-interactive --load check-decoration-editing.lisp
    run_audit extended-command sbcl --non-interactive --load check-extended-command.lisp
    run_audit runtime-registry sbcl --non-interactive --load check-runtime-registry.lisp
    run_audit transcript-buffer sbcl --non-interactive --load check-transcript-buffer.lisp
    run_audit buffer-switch sbcl --non-interactive --load check-buffer-switch.lisp
    run_audit chat-reasoning sbcl --non-interactive --load check-chat-reasoning.lisp
    run_audit ime sbcl --non-interactive --load check-ime.lisp
    run_audit chat-transcript-pane sbcl --non-interactive --load check-chat-transcript-pane.lisp
    run_audit chat-input env SDL_VIDEODRIVER=offscreen \
        sbcl --non-interactive --load check-chat-input.lisp
    run_audit isearch env SDL_VIDEODRIVER=offscreen \
        sbcl --non-interactive --load check-isearch.lisp
    run_audit help env SDL_VIDEODRIVER=offscreen \
        sbcl --non-interactive --load check-help.lisp
    run_audit xref sbcl --non-interactive --load check-xref.lisp
    run_audit window-switch env SDL_VIDEODRIVER=offscreen \
        sbcl --non-interactive --load check-window-switch.lisp
    run_audit package-runtime sbcl --non-interactive --load check-package-runtime.lisp
    run_audit packages sbcl --non-interactive --load check-packages.lisp
    run_audit package-lock sbcl --non-interactive --load check-package-lock.lisp
    run_audit theme env SDL_VIDEODRIVER=offscreen \
        sbcl --non-interactive --load check-theme.lisp
    run_audit package-document env SDL_VIDEODRIVER=offscreen \
        sbcl --non-interactive --load check-package-document.lisp
    run_audit keybindings sbcl --non-interactive --load check-keybindings.lisp
    run_audit command-layer sbcl --non-interactive --load check-command-layer.lisp
    run_audit kill-ring sbcl --non-interactive --load check-kill-ring.lisp
    run_audit chat-markdown sbcl --non-interactive --load check-chat-markdown.lisp
    run_audit chat-send env SDL_VIDEODRIVER=offscreen \
        sbcl --non-interactive --load check-chat-send.lisp
    run_audit extended-command-fallback env SDL_VIDEODRIVER=offscreen \
        sbcl --non-interactive \
        --load "$eikonal/dev/audits/check-extended-command-fallback.lisp"
fi

if [ -n "$audit_failures" ]; then
    echo "=== AUDIT-FAILURES:$audit_failures ==="
    exit 1
fi

echo "=== CHECK-ALL-OK ==="
