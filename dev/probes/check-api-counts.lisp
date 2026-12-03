;;; G7/E3：API 分层/导出的唯一数字出口（不再手抄到 status.md）。
;;;
;;;   sbcl --non-interactive --load dev/probes/check-api-counts.lisp
;;;   make api-counts
;;;
;;; 读的是运行中的 eikonal.api：+API-SURFACE-VERSION+、*API-SURFACE* 各层，
;;; 以及包实际外部符号数。三层之和应等于导出数。
(cl:in-package #:cl-user)
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.api" :silent t))

(let* ((package (find-package "EIKONAL.API"))
       (surface eikonal.api::*api-surface*)
       (version eikonal.api::+api-surface-version+)
       (counts (loop for (layer . symbols) in surface
                     collect (cons layer (length symbols))))
       (layered (reduce #'+ counts :key #'cdr))
       (exported (loop for symbol being the external-symbols of package
                       count symbol)))
  (format t "~&api surface version: ~d~%" version)
  (dolist (entry counts)
    (format t "  ~a: ~d~%" (car entry) (cdr entry)))
  (format t "~&layered symbols: ~d / exported: ~d~%" layered exported)
  (assert (= layered exported) () "分层数 ~d 与导出数 ~d 不一致" layered exported)
  (format t "~&@@@ API-COUNTS version=~d exported=~d~%"
          version exported))
