;;; 审计：MI1 M4 —— 500 节点以内击键延迟门槛。
;;;
;;;   sbcl --non-interactive --load check-formula-typing-perf.lisp
;;;
;;; 走真实编辑路径（解析 → 结构替换 → 提交排版）。门槛：p95 < 16ms/键。
(cl:in-package #:cl-user)
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(load (merge-pathnames "audit-support.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.math" :silent t))

(defun wide-formula (arguments)
  (cons '+ (loop repeat arguments collect 'x)))

(defun percentile (sorted fraction)
  (nth (min (1- (length sorted))
            (floor (* fraction (length sorted))))
       sorted))

(defun measure-keystrokes (nodes keys)
  (let* ((formula (eikonal.math:make-math-formula (wide-formula nodes)))
         (state (eikonal.math:ensure-formula-edit-state
                 (eikonal.api:make-view-state))))
    (eikonal.math:formula-editor-focus state formula '(0))
    (dotimes (i 10)
      (eikonal.math:formula-editor-type-character
       state (code-char (+ 97 (mod i 26)))))
    (let ((times '()))
      (dotimes (i keys)
        (let ((start (get-internal-real-time)))
          (eikonal.math:formula-editor-type-character
           state (code-char (+ 97 (mod i 26))))
          (push (/ (* 1000.0 (- (get-internal-real-time) start))
                   internal-time-units-per-second)
                times)))
      (sort times #'<))))

(defun check-budget (label nodes keys limit)
  (let* ((sorted (measure-keystrokes nodes keys))
         (p95 (percentile sorted 0.95))
         (mean (/ (reduce #'+ sorted) (length sorted))))
    (format t "~&@@@ ~a：n=~d keys=~d mean=~,2fms p95=~,2fms max=~,2fms~%"
            label nodes keys mean p95 (first (last sorted)))
    (check (format nil "~a：p95 < ~dms/键" label limit) (< p95 limit)
           (format nil "p95=~,2fms" p95))
    (check (format nil "~a：均值 < ~dms/键" label limit) (< mean limit)
           (format nil "mean=~,2fms" mean))))

(check-budget "500 节点" 500 50 16)
(check-budget "200 节点" 200 40 16)

(report-audit :label "MI1 公式击键延迟")
(if (zerop *failures*)
    (progn (format t "~&@@@ FORMULA-TYPING-PERF-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ FORMULA-TYPING-PERF-FAILED~%") (uiop:quit 1)))
