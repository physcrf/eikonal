;;; F4 探针：长会话资源曲线的采样/节流/摘要（不要求开窗）。
;;;
;;;   sbcl --non-interactive --load dev/probes/check-resource-history.lisp
(cl:in-package #:cl-user)
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t))

(eikonal.editor.base::clear-resource-history)
(dotimes (i 5)
  (assert (eikonal.editor.base::record-resource-sample :force t)))
(let ((summary (eikonal.editor.base::resource-history-summary)))
  (format t "~&history summary: ~s~%" summary)
  (assert (= 5 (getf summary :samples)))
  (assert (= 0 (getf summary :span-seconds)))
  (assert (integerp (getf summary :rss-last)))
  (assert (integerp (getf summary :fds-last)))
  (assert (integerp (getf summary :threads-last))))
;; 不 force 时按 30s 节流。
(assert (null (eikonal.editor.base::record-resource-sample)))
(format t "~&throttled: ~d samples~%"
        (getf (eikonal.editor.base::resource-history-summary) :samples))
(format t "~&@@@ F4-RESOURCE-HISTORY-PROBE-OK~%")
