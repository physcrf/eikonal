;;;; surface-packages.lisp --- GP1.1: eikonal.editor.surface.
;;;;
;;;; The document-surface module gets its own package so new surface code cannot
;;;; reach for editor.base internals by accident. Files move here batch by
;;;; batch; the module imports the base helpers it still shares and base call
;;;; sites name `eikonal.editor.surface:' explicitly.
(cl:in-package #:cl-user)

(defpackage #:eikonal.editor.surface
  (:use #:cl)
  (:local-nicknames (#:base #:eikonal.base)
                    (#:doc #:eikonal.document)
                    (#:edit #:eikonal.text.editing))
  (:import-from #:eikonal.editor.base
                #:define-user-command
                #:global-table
                #:bind-key
                #:set-key
                #:define-internal-command
                #:document-surface-caret
                #:document-surface-click
                #:document-surface-mark
                #:document-surface-refresh
                #:document-surface-scroll
                #:document-editor
                #:document-surface-table
                #:document-surface-pane
                #:register-document-surface-motion-unit
                #:document-surface-session
                #:document-surface-copy
                #:document-surface-line-edge
                #:document-surface-move-by-paragraph
                #:document-surface-select-all
                #:document-surface-set-selection
                #:document-surface-unit-range
                #:inline-object-copy-object
                #:document-surface-caret
                #:document-surface-layout
                #:read-minibuffer-line
                #:document-surface-invalidate-layout
                #:document-surface-object-editable-p
                #:document-surface-request-refresh
                #:document-surface-ensure-caret-visible
                #:document-surface-position-from-flat
                #:document-surface-refresh
                #:document-surface-set-caret
                #:inline-object-delete
                #:inline-object-insert-character
                #:inline-object-newline
                #:document-surface-refresh-pending-p
                #:document-surface-set-mark
                #:document-surface-repaint-inline-object
                #:inline-object-at-position
                #:inline-object-caret-p
                #:inline-object-enter
                #:inline-object-extend-selection
                #:inline-object-move
                #:document-surface-select-object
                #:document-surface-selection
                #:inline-object-click
                #:typeset-object-box
                #:typeset-object-box-object
                #:document-surface-object-box-at-pixel
                #:document-surface-pane-of-frame
                #:document-surface-scroll-limit)
  (:export
   ;; document-surface-object-input.lisp
   #:document-surface-try-inline-object-insert
   #:document-surface-try-inline-object-delete
   #:document-surface-try-inline-object-newline
   ;; document-surface-goto.lisp
   #:%goto-document-lines
   #:%goto-document-line-position
   #:%goto-document-position
   #:%goto-document-session
   #:goto-document-line
   #:goto-document-percent
   ;; document-surface-pointer.lisp
   #:+document-surface-drag-threshold+
   ;; document-surface-table-navigation.lisp
   #:%table-cell-child-count
   #:%table-cell-position
   #:%table-cell-targets
   #:%document-surface-table-cell-target
   #:%document-surface-move-table-cell
   #:com-document-editor-next-table-cell
   #:com-document-editor-previous-table-cell
   #:document-surface-copy-selection-or-node
   #:com-document-surface-select-all
   #:com-document-surface-copy-selection-or-node
   #:com-document-surface-copy
   #:com-document-surface-line-start
   #:com-document-surface-line-end
   #:com-document-surface-forward-paragraph
   #:com-document-surface-backward-paragraph
   #:%document-surface-move-left-flat
   #:%document-surface-move-up
   #:%document-surface-move-down
   #:%document-surface-move-right-flat
   #:%document-surface-move-left
   #:%document-surface-move-right
   #:%document-surface-display-row-target-p
   #:%document-surface-line-continuation-p
   #:%document-surface-innermost-block
   #:%document-surface-row-position
   #:%document-surface-move-block-row
   #:%display-row-clamped-x
   #:%display-row-path-position
   #:%document-surface-move-display-row
   #:%document-surface-page-clamp
   #:document-surface-goto-position
   #:%document-surface-page-target
   #:document-surface-page
   #:presentation-accept-candidate-segments
   #:presentation-accept-candidate-handles
   #:presentation-accept-content-y
   #:presentation-accept-object-click
   #:presentation-candidate-ink
   #:%accept-redraw-prompt
   #:%parse-internal-path-string
   #:%accept-object-internal-handle
   #:%accept-handle-for-path
   #:%accept-resolve-typed
   #:accept-presentation
   #:presentation-accept-target-pane
   #:read-presentation-argument
   #:%typeset-box-at
   #:%box-absolute-rect
   #:box-depth-of
   #:%typeset-link-at
   #:document-layout-has-blocks-p
   #:document-surface-position-at-pixel-position
   #:document-surface-position-at-pixel
   #:document-surface-position-at-pixel-near
   #:document-surface-object-box-at-pixel
   #:document-surface-link-at
   #:document-surface-object-editable-p
   #:document-surface-card-choice-at-pixel
   #:document-surface-click
   #:document-surface-drag-to
   #:document-surface-inline-object-at-caret
   #:document-surface-inline-object-before-caret
   #:document-surface-inline-object-adjacent-p
   #:document-surface-move-caret-with-object
   #:document-surface-try-inline-object-enter
   #:document-surface-try-inline-object-move
   #:document-surface-try-inline-object-extend-selection
   #:document-surface-caret-rect
   #:%repaint-erase-region
   #:%rect-with-margin
   #:%call-with-pane-clip
   #:repaint-pane-rects
   #:document-surface-repaint-rect
   #:document-surface-inline-object-rect
   #:document-surface-repaint-inline-object
   #:%document-surface-selection-change-rects
   #:document-surface-repaint-caret-move
   #:%document-range-difference
   #:%document-surface-range-rects
   #:document-surface-repaint-drag-move
   #:document-surface-goal-x
   #:*document-surface-motion-units*
   #:register-document-surface-motion-unit
   #:document-surface-motion-unit
   #:document-surface-apply-caret
   #:document-surface-move
   #:%document-surface-character-target
   #:%document-surface-display-line-target
   #:document-surface-move-caret
)
)
