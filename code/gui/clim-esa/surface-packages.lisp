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
                #:inline-object-newline)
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
   #:goto-document-percent))
