;;; LISP-INDENT-COMMAND --- M-x entry point for MODE-INDENT-LINE in lisp-mode.
;;;
;;; lisp-mode owns the indentation algorithm (and stays CLIM-free); this file is
;;; the command-layer adapter.  It is deliberately a user command rather than a
;;; TAB binding: TAB is not bound in the document surface, and choosing that
;;; interaction is a separate UI decision.
(cl:in-package #:eikonal.editor.base)

(define-user-command (lisp-indent-line
                      :name "Indent Lisp line"
                      :command-table global-table)
    ()
  "Indent the current line with the major mode's MODE-INDENT-LINE.

Only lisp-mode implements it today; other modes answer a message instead of
guessing.  The session's document transaction is opened by the cursor edit."
  (let* ((buffer (current-buffer))
         (cursor (and buffer (current-buffer-cursor buffer)))
         (mode (and buffer (buffer-mode buffer))))
    (cond ((null buffer)
           (display-message "没有当前缓冲区"))
          ((null cursor)
           (display-message "当前没有可用的 session 光标"))
          ((typep mode 'eikonal.lisp-mode:lisp-mode)
           (base:mode-indent-line mode buffer cursor))
          (t
           (display-message "当前模式 ~a 没有缩进实现"
                            (if mode (mode-name mode) "fundamental"))))))
