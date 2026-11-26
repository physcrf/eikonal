;;; 审计：EL1 P3 的 20k 行版面基线（不折叠、普通段落）。
;;;
;;;   sbcl --non-interactive --load check-layout-perf.lisp
(cl:in-package #:cl-user)

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(load (merge-pathnames "audit-support.lisp" *load-truename*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.typesetting" :silent t))

(defun ms (start)
  (/ (* 1000.0 (- (get-internal-real-time) start))
     internal-time-units-per-second))

(defparameter *document*
  (eikonal.document:make-simple-document
   :nodes (loop repeat 20000
                collect (eikonal.document:make-block
                         :paragraph
                         (list (eikonal.document:make-text-run
                                (make-string 80 :initial-element #\x)))))))

(let* ((start (get-internal-real-time))
       (layout (eikonal.typesetting:typeset-document
                *document* (eikonal.typesetting:make-fixed-metrics)
                :width 800))
       (elapsed (ms start))
       (lines (eikonal.typesetting:layout-lines layout)))
  (check "20k 行版面 <2s" (< elapsed 2000.0)
         (format nil "~,1fms / ~d 行" elapsed (length lines)))
  (check "20k 行版面行数" (= 20000 (length lines))
         (format nil "~d" (length lines))))
(let* ((layout (eikonal.typesetting:typeset-document
                *document* (eikonal.typesetting:make-fixed-metrics)
                :width 800))
       (start (get-internal-real-time))
       (boxes (eikonal.typesetting:layout-boxes-in layout 0 400)))
  (check "20k 行首屏盒 <50ms 且非空"
         (and (plusp (length boxes)) (< (ms start) 50.0))
         (format nil "~d 盒 ~,1fms" (length boxes) (ms start)))
  (let* ((start (get-internal-real-time))
         (caret (multiple-value-list
                 (eikonal.typesetting:layout-caret
                  layout (eikonal.document:make-document-position 19999 40)))))
    (check "20k 行末行 caret 可用"
           (and (first caret) (second caret) (< (ms start) 50.0))
           (format nil "~s ~,1fms" caret (ms start)))))

(unless (report-audit :label "版面性能")
  (uiop:quit 1))
