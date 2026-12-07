(cl:in-package #:cl-user)
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.typesetting" :silent t))
(load (merge-pathnames "support.lisp" *load-truename*))

(defun cell (text)
  (eikonal.document:make-block
   :table-cell (list (eikonal.document:make-text-run text))))

(defun row (&rest texts)
  (eikonal.document:make-block
   :table-row (mapcar #'cell texts)))

(defun find-block (box kind)
  (cond
    ((and (typep box 'eikonal.typesetting:block-box)
          (eq kind (eikonal.typesetting:block-box-kind box)))
     box)
    ((typep box 'eikonal.typesetting:vbox)
     (loop for child in (eikonal.typesetting:vbox-children box)
           for found = (find-block child kind)
           when found return found))
    (t nil)))

(let* ((table (eikonal.document:make-block
               :table (list (row "A" "B") (row "1" "2"))))
       (document (eikonal.document:make-simple-document :nodes (list table)))
       (layout (eikonal.typesetting:typeset-document
                document (eikonal.typesetting:make-fixed-metrics) :width 200))
       (line (aref (eikonal.typesetting:layout-lines layout) 0))
       (box (find-block (first (eikonal.typesetting:line-box-boxes line)) :table)))
  (check "表格仍排版成 :table 块盒" (not (null box)))
  (check "表格盒记录列宽（网格线可用）"
         (plusp (length (eikonal.typesetting:block-box-columns box))))
  (check "单元格仍产出 :table-cell 块盒"
         (not (null (find-block (first (eikonal.typesetting:line-box-boxes line))
                                :table-cell)))))

(report-audit :label "表格网格")
