;;; D7 探针：模型层错误都在 eikonal.error 之下（eikonal-bug 除外）。
;;;
;;;   sbcl --non-interactive --load dev/probes/check-error-hierarchy.lisp
(cl:in-package #:cl-user)
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t))

(defun under-eikonal-error-p (name)
  (subtypep name 'eikonal.conditions:eikonal.error))

(dolist (name '(eikonal.document:document-error
                eikonal.document:document-boundary-error
                eikonal.document:document-immutable-error
                eikonal.document:document-transaction-error
                eikonal.document:document-edit-outside-transaction
                eikonal.page:page-error
                eikonal.file-io:document-too-complex
                eikonal.file-io:document-too-large
                eikonal.buffer:document-cursor-boundary-error
                eikonal.buffer:document-cursor-range-error))
  (format t "~&~a under eikonal.error: ~a~%" name (under-eikonal-error-p name))
  (assert (under-eikonal-error-p name)))
(format t "~&@@@ D7-ERROR-HIERARCHY-PROBE-OK~%")
