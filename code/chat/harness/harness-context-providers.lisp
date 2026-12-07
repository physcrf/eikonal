;;;; harness-context-providers.lisp --- editor context for prompt sections (RH1.3)
;;;;
;;;; Registers the first editor-side context providers. Collection is read-only
;;;; and failure-tolerant: a chat turn without an editor window simply answers
;;;; NIL for the buffer provider.

(in-package #:eikonal.chat.harness)

(eikonal.harness.api:define-context-provider :current-buffer
  :priority 100
  :max-tokens 800
  :collect
  (lambda (ctx)
    (declare (ignore ctx))
    (ignore-errors
      (let ((buffer (eikonal.editor.base:current-buffer)))
        (when buffer
          (eikonal.file-io:buffer-text buffer))))))

(eikonal.harness.api:define-context-provider :buffer-file
  :priority 90
  :max-tokens 32
  :collect
  (lambda (ctx)
    (declare (ignore ctx))
    (ignore-errors
      (let ((buffer (eikonal.editor.base:current-buffer)))
        (when buffer
          (let ((path (eikonal.buffer:buffer-filepath buffer)))
            (and path (namestring path))))))))

(eikonal.harness.api:define-context-provider :diagnostics
  :priority 80
  :max-tokens 200
  :collect
  (lambda (ctx)
    (declare (ignore ctx))
    (ignore-errors
      (let ((entries (eikonal.conditions:error-inbox)))
        (when entries
          (with-output-to-string (out)
            (dolist (entry (subseq entries 0 (min 5 (length entries))))
              (format out "~a: ~a~%"
                      (getf entry :context)
                      (getf entry :message)))))))))

(eikonal.harness.api:define-context-provider :project-root
  :priority 70
  :max-tokens 64
  :collect
  (lambda (ctx)
    (declare (ignore ctx))
    (ignore-errors
      (let ((root (eikonal.project:project-root)))
        (and root (namestring root))))))
