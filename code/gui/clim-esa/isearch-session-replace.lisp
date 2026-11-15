;;; ISEARCH-SESSION-REPLACE --- caret-relative start for query replace on a session.
;;;
;;; Split out of ISEARCH.LISP to keep it under the file-size ratchet.  Loaded before
;;; ISEARCH so COM-QUERY-REPLACE can call it without a forward declaration.
(cl:in-package #:eikonal.editor.base)

(defun %query-replace-session-start (session)
  "SESSION 光标处的扁平字符偏移（没有光标就给 0）。

M-r 在 surface 上从光标处开始问，不能永远从文档开头（2026-11-16 全量审查）。
"
  (let* ((document (and session (eikonal.base:session-document session)))
         (state (and session (eikonal.base:session-view-state session)))
         (caret (and state (eikonal.base:view-state-caret state))))
    (or (and document caret
             (handler-case (document-surface-flat-position document caret) (error () nil)))
        0)))

(defun search-case-fold-p (query)
  "True when QUERY has no uppercase character (smart-case)."
  (notany #'upper-case-p query))

(defun search-test-for (query)
  (if (search-case-fold-p query) #'char-equal #'char=))

(defun scan-smart (pattern text &key (start 0))
  "CL-PPCRE scan with the same smart-case rule as literal search."
  (funcall (cl-ppcre:create-scanner
            pattern :case-insensitive-mode (search-case-fold-p pattern))
           text start (length text)))

