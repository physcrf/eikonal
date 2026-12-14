;;; 审计：矩阵向导的模板构造（P4 状态缺口之一）。
;;;
;;;   sbcl --non-interactive --load check-matrix-wizard.lisp
(cl:in-package #:cl-user)

(defparameter *tests-directory*
  (uiop:pathname-directory-pathname *load-truename*))
(defparameter *root*
  (uiop:pathname-parent-directory-pathname *tests-directory*))

(load (merge-pathnames "load-system.lisp" *tests-directory*))
(asdf:load-asd (merge-pathnames "eikonal.math.asd" *root*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (asdf:load-system "eikonal.math"))

(let* ((node (eikonal.math::matrix-template-node 2 3 "pmatrix"))
       (latex (eikonal.math:node->latex node)))
  (check "2×3 pmatrix 用 \left( 定界"
         (and (search "\\left(" latex)
              (search "\\begin{matrix}" latex)
              (search "\\right)" latex))
         latex)
  (check "两行三列共有 4 个 & 分隔"
         (= 4 (count #\& latex))
         latex)
  ;; 空槽在 LaTeX 里是 \square；数它。
  (check "2×3 的 6 个空槽写成 \\square"
         (= 6 (loop with start = 0
                    for position = (search "\\square" latex :start2 start)
                    while position
                    count 1
                    do (setf start (+ position 7))))
         latex))

(dolist (case '(("matrix" "\\begin{matrix}")
                ("bmatrix" "\\left[")
                ("vmatrix" "\\left|")))
  (destructuring-bind (delimiter marker) case
    (let ((latex (eikonal.math:node->latex
                  (eikonal.math::matrix-template-node 1 1 delimiter))))
      (check (format nil "~a 的定界形式" delimiter)
             (search marker latex)
             latex))))

(dolist (case '((0 2 "pmatrix") (2 0 "pmatrix") (2 2 "paren")))
  (destructuring-bind (rows columns delimiter) case
    (let ((message (handler-case
                       (progn (eikonal.math::matrix-template-node rows columns delimiter)
                              nil)
                     (error (condition) (princ-to-string condition)))))
      (check (format nil "非法矩阵参数 ~s 报错" case)
             (not (null message)) message))))

(check "命令已定义"
       (fboundp (find-symbol "FORMULA-INSERT-MATRIX-WIZARD" :eikonal.math))
       nil)

(report-audit :label "矩阵向导")
(if (zerop *failures*)
    (progn (format t "~&@@@ MATRIX-WIZARD-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ MATRIX-WIZARD-FAILED~%") (uiop:quit 1)))
