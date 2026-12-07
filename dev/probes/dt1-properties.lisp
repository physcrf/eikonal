;;; DT1 的 10 万例探针（手动，不进 make test）。
;;;
;;;   sbcl --non-interactive --load dev/probes/dt1-properties.lisp
;;;   EIKONAL_PROPERTY_ITERATIONS=10000 sbcl ...（快速档）
;;;
;;; 与 `make test` 里 100 seed 的用例同一套生成器与定律；这里只放大迭代数。
(cl:in-package #:cl-user)
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (asdf:load-system "eikonal.document/tests"))
(let* ((raw (uiop:getenv "EIKONAL_PROPERTY_ITERATIONS"))
       (iterations (if (and raw (plusp (length raw)))
                       (parse-integer raw)
                       25000)))
  (format t "~&DT1 properties seeds=~d laws=~d~%"
          iterations (* 4 iterations))
  (let ((start (get-internal-real-time)))
    (format t "~&DT1 runs=~d~%"
            (eikonal.document.tests::run-document-properties iterations))
    (format t "~&DT1 seconds=~,2f~%"
            (/ (- (get-internal-real-time) start)
               (float internal-time-units-per-second)))))
