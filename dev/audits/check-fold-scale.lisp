;;; 审计：EL1 P3 的折叠表代价（大页只有标题/块时也要能快速全展/全收）。
;;;
;;;   sbcl --non-interactive --load check-fold-scale.lisp
(cl:in-package #:cl-user)

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(load (merge-pathnames "audit-support.lisp" *load-truename*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.fold" :silent t))

(defun ms (start)
  (/ (* 1000.0 (- (get-internal-real-time) start))
     internal-time-units-per-second))

(let* ((count 100000)
       (keys (loop repeat count collect (list :fold-key)))
       (state (eikonal.fold:make-fold-state :weakness nil)))
  (let* ((start (get-internal-real-time))
         (expanded (eikonal.fold:fold-expand-all state keys)))
    (check "100k 项全展 <1s" (and expanded (< (ms start) 1000.0))
           (format nil "~,1fms" (ms start))))
  (let ((start (get-internal-real-time))
        (seen 0))
    (dolist (key keys)
      (when (eikonal.fold:fold-expanded-p state key) (incf seen)))
    (check "100k 项查展开状态 <100ms 且全为真"
           (and (= seen count) (< (ms start) 100.0))
           (format nil "~d 项 ~,1fms" seen (ms start))))
  (let* ((start (get-internal-real-time))
         (collapsed (eikonal.fold:fold-collapse-all state keys)))
    (check "100k 项全收 <1s" (and (null collapsed) (< (ms start) 1000.0))
           (format nil "~,1fms" (ms start))))
  (check "全收后状态表为空"
         (null (eikonal.fold:fold-expanded-keys state))))

(unless (report-audit :label "折叠表规模")
  (uiop:quit 1))
