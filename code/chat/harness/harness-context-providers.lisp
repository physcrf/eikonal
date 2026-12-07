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

(eikonal.harness.api:define-context-provider :repl-history
  :priority 60
  :max-tokens 300
  :collect
  (lambda (ctx)
    (declare (ignore ctx))
    (ignore-errors
      (let ((history eikonal.editor.base::*lisp-repl-history*))
        (when history
          (with-output-to-string (out)
            (dolist (entry (subseq history 0 (min 10 (length history))))
              (format out "~a~%" entry))))))))

(eikonal.harness.api:define-context-provider :major-mode
  :priority 75
  :max-tokens 32
  :collect
  (lambda (ctx)
    (declare (ignore ctx))
    (ignore-errors
      (let* ((buffer (eikonal.editor.base:current-buffer))
             (mode (and buffer (eikonal.mode:buffer-mode buffer))))
        (and mode (eikonal.mode:mode-name mode))))))

(defun install-editor-context-section (agent)
  "Register the editor context as one scoped system-prompt section for AGENT.

The section is scoped to the agent's context, so its effect disposes with the
agent.  Returns the disposer, or NIL when the tree has no system-prompt service."
  (let* ((ctx (eikonal.harness.api.values:agent-ctx agent))
         (registry (eikonal.harness.api.values:context-service
                    ctx
                    eikonal.harness.api.values:+system-prompt-service-name+
                    :errorp nil)))
    (when registry
      (eikonal.harness.api.values:system-prompt-section
       registry ctx
       (list :name "editor-context"
             :order 450
             :text (lambda (assemble-context)
                     (declare (ignore assemble-context))
                     (eikonal.harness.api:context-prompt
                      (eikonal.harness.api:context-sections ctx))))))))

(eikonal.harness.api:define-context-provider :buffer-name
  :priority 95
  :max-tokens 32
  :collect
  (lambda (ctx)
    (declare (ignore ctx))
    (ignore-errors
      (let ((buffer (eikonal.editor.base:current-buffer)))
        (and buffer (eikonal.buffer:buffer-name buffer))))))
