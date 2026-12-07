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

(defun collect-text (box)
  "盒树里所有文字盒的字符串，按深度优先拼起来（扁平表没有行结构，
   文字在块盒的子行里，不能只看顶层行盒）。"
  (typecase box
    (eikonal.typesetting:text-box
     (eikonal.typesetting:text-box-string box))
    (eikonal.typesetting:line-box
     (format nil "~{~a~}"
             (mapcar #'collect-text
                     (eikonal.typesetting:line-box-boxes box))))
    (eikonal.typesetting:vbox
     (format nil "~{~a~}"
             (mapcar #'collect-text
                     (eikonal.typesetting:vbox-children box))))
    (eikonal.typesetting:hbox
     (format nil "~{~a~}"
             (mapcar #'collect-text
                     (eikonal.typesetting:hbox-children box))))
    (t "")))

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

;;; RF1.0.1 回归：扁平 `:table` 块（子节点是文本 + LINE-BREAK，没有 :TABLE-ROW）
;;; 也要能排版。V4 把 `%paragraphs` 的返回值改成 vector 后，列宽计算还在用
;;; `dolist`，任何这种页面都直接 TYPE-ERROR（2026-12-07 日终复核 §1.1）。
(let* ((flat (eikonal.document:make-block
              :table
              (list (eikonal.document:make-text-run "A | B")
                    (eikonal.document:make-line-break)
                    (eikonal.document:make-text-run "11 | 222"))))
       (document (eikonal.document:make-simple-document :nodes (list flat)))
       (metrics (eikonal.typesetting:make-fixed-metrics))
       (layout (handler-case
                   (eikonal.typesetting:typeset-document
                    document metrics :width 300)
                 (error (e) (check "扁平表格排版不崩" nil (format nil "~a" e))
                        nil))))
  (when layout
    (check "扁平表格排版不崩" t)
    (let* ((line (aref (eikonal.typesetting:layout-lines layout) 0))
           (box (find-block (first (eikonal.typesetting:line-box-boxes line))
                            :table))
           (columns (and box (eikonal.typesetting:block-box-columns box)))
           (text (and box (collect-text box))))
      (check "扁平表格产出 :table 块盒" (not (null box)))
      (check "扁平表格按 | 切出两列" (eql 2 (and columns (length columns))))
      (check "扁平表格列宽取各行最大值"
             (and columns
                  (plusp (aref columns 0))
                  (plusp (aref columns 1))
                  (> (aref columns 1) (aref columns 0)))
             (and columns (format nil "~S" (coerce columns 'list))))
      (check "扁平表格的行文本仍被排版"
             (and text (search "222" text)))
      (check "扁平表格盒宽覆盖整行文本"
             (and box
                  (plusp (eikonal.typesetting:box-width box)))))))

(report-audit :label "表格网格（含扁平表）")
