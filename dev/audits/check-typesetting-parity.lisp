;;; 审计：typeset 内核的冻结几何 fixture。
;;;
;;; T5b 后不再以旧 LAYOUT-DOCUMENT 作参照（旧实现要删）；这里用固定度量 + 已知
;;; 文本，把行数、每行 y、每个 text-box 的 (text x width) 冻结成 fixture。
;;; 改引擎若改变断行/几何，这里会直接报出来，而不是跟着旧实现一起漂。
;;;
;;;   sbcl --non-interactive --load check-typesetting-parity.lisp
(cl:in-package #:cl-user)

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(load (merge-pathnames "audit-support.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.typesetting" :silent t))

(defun text-boxes (line)
  (remove-if-not #'eikonal.typesetting:text-box-p
                 (eikonal.typesetting:line-box-boxes line)))

(defun text-fixture (layout)
  (loop for line across (eikonal.typesetting:layout-lines layout)
        collect (list (eikonal.typesetting:line-box-y line)
                      (loop for box in (text-boxes line)
                            collect (list (eikonal.typesetting:text-box-string box)
                                          (eikonal.typesetting:box-x box)
                                          (eikonal.typesetting:box-width box))))))

(let* ((document (eikonal.document:make-text-document
                  (format nil "alpha beta gamma delta")))
       (layout (eikonal.typesetting:typeset-document
                document (eikonal.typesetting:make-fixed-metrics)
                :width 70))
       (expected '((0.0 (("alpha" 0.0 40.0)))
                   (14.0 (("beta" 0.0 32.0)))
                   (28.0 (("gamma" 0.0 40.0)))
                   (42.0 (("delta" 0.0 40.0))))))
  (check "窄宽度 4 行且几何与 fixture 一致"
         (equal expected (text-fixture layout))
         (format nil "~s" (text-fixture layout)))
  (check "总高度 = 4 行 × 14"
         (= 56.0 (eikonal.typesetting:layout-height layout))
         (format nil "~a" (eikonal.typesetting:layout-height layout)))
  (check "总宽度 = 最宽行 40"
         (= 40.0 (eikonal.typesetting:layout-width layout))))

(let* ((document (eikonal.document:make-text-document
                  (format nil "alpha~%beta")))
       (layout (eikonal.typesetting:typeset-document
                document (eikonal.typesetting:make-fixed-metrics)
                :width 1000))
       (expected '((0.0 (("alpha" 0.0 40.0)))
                   (14.0 (("beta" 0.0 32.0))))))
  (check "显式换行 2 行且几何与 fixture 一致"
         (equal expected (text-fixture layout))
         (format nil "~s" (text-fixture layout))))

(let* ((document (eikonal.document:make-text-document "中文ab"))
       (layout (eikonal.typesetting:typeset-document
                document (eikonal.typesetting:make-fixed-metrics)
                :width 24)))
  (check "CJK 双宽：24px 宽度折成多行"
         (> (length (eikonal.typesetting:layout-lines layout)) 1))
  (check "CJK 每行不超过 24px"
         (every (lambda (line)
                  (<= (eikonal.typesetting:box-width line) 24.0))
                (eikonal.typesetting:layout-lines layout))))

(unless (report-audit :label "typeset 冻结 fixture") (uiop:quit 1))
(format t "@@@ TYPESETTING-PARITY-OK~%")
(finish-output)
