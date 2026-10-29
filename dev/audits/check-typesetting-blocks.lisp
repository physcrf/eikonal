;;; 审计：quote/code/list 的块盒样式与几何（T9b）。
(cl:in-package #:cl-user)
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(load (merge-pathnames "audit-support.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.typesetting" :silent t))

(defun block-box-of (kind)
  (let* ((block (eikonal.document:make-block
                 kind (list (eikonal.document:make-text-run "body"))))
         (layout (eikonal.typesetting:typeset-document
                  (eikonal.document:make-simple-document :nodes (list block))
                  (eikonal.typesetting:make-fixed-metrics) :width 200))
         (line (aref (eikonal.typesetting:layout-lines layout) 0)))
    (first (eikonal.typesetting:line-box-boxes line))))

(let ((quote (block-box-of :quote))
      (code (block-box-of :code))
      (list (block-box-of :list)))
  (check "quote 是 block-box"
         (and (typep quote 'eikonal.typesetting:block-box)
              (eq (eikonal.typesetting:block-box-kind quote) :quote)))
  (check "quote 有缩进与上下间距"
         (and (plusp (eikonal.typesetting:block-box-indent quote))
              (plusp (eikonal.typesetting:block-box-spacing-before quote))
              (plusp (eikonal.typesetting:block-box-spacing-after quote))))
  (check "code 有背景标记"
         (eq (eikonal.typesetting:block-box-background code) :code))
  (check "list 有缩进"
         (plusp (eikonal.typesetting:block-box-indent list)))
  (check "块高度包含缩进和间距"
         (> (eikonal.typesetting:box-height quote) 14.0)))

(let* ((table (eikonal.document:make-block
               :table (list (eikonal.document:make-text-run "cell"))))
       (layout (eikonal.typesetting:typeset-document
                (eikonal.document:make-simple-document :nodes (list table))
                (eikonal.typesetting:make-fixed-metrics) :width 200))
       (line (aref (eikonal.typesetting:layout-lines layout) 0))
       (box (first (eikonal.typesetting:line-box-boxes line))))
  (check "table 保留 block-kind"
         (eq (eikonal.typesetting:block-box-kind box) :table))
  (check "table columns 是空向量（列宽策略留给后续）"
         (zerop (length (eikonal.typesetting:block-box-columns box)))))

(unless (report-audit :label "typeset 块盒检查") (uiop:quit 1))
(format t "@@@ TYPESETTING-BLOCKS-OK~%")
(finish-output)
