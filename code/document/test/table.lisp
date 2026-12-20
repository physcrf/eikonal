;;; 表格语义表头（DE1.1）：:HEADER-ROWS 的默认/兼容规则与表格操作。
;;; 设计理由见 documentation/document-model.md；文中的 FM/UC/DE/EL 等前缀是历史任务标识，不用于定位设计理由。
;;;
;;; 纯层测试，不加载 CLIM；表格操作只依赖 node/document 协议。
(in-package #:eikonal.document.tests)

(in-suite :document)

(defun table-with-rows (rows &key attributes)
  (make-block
   :table
   (loop for row in rows
         collect (make-block
                  :table-row
                  (loop for text in row
                        collect (make-block
                                 :table-cell
                                 (list (make-text-run text))))))
   :attributes attributes))

(defun table-document (rows &key attributes)
  (let* ((table (table-with-rows rows :attributes attributes))
         (document (make-simple-document :nodes (list table))))
    (values document table)))

(defun first-cell-in-row (table row-index)
  (first (table-row-cells (nth row-index (table-block-rows table)))))

(defun row-first-text (row)
  (node-text (first (node-children (first (table-row-cells row))))))

(test table-header-rows-default-and-legacy
  "缺省 1；:HEADER-ROWS 优先；旧 :HEADER 布尔值兼容；非法值按 1。"
  (flet ((table (attributes)
           (table-with-rows '(("a")) :attributes attributes)))
    (is (= 1 (eikonal.document::table-header-rows (table nil))))
    (is (= 0 (eikonal.document::table-header-rows
              (table '(:header-rows 0)))))
    (is (= 2 (eikonal.document::table-header-rows
              (table '(:header-rows 2)))))
    (is (= 0 (eikonal.document::table-header-rows
              (table '(:header nil)))))
    (is (= 1 (eikonal.document::table-header-rows
              (table '(:header t)))))
    (is (= 0 (eikonal.document::table-header-rows
              (table '(:header-rows 0 :header t)))))
    (is (= 1 (eikonal.document::table-header-rows
              (table '(:header-rows -1)))))))

(test table-insert-row-after-header-rows
  "在表头块内部插入行使表头行数加一；在最后表头之后插入数据行不加。"
  (let ((data '(("h1") ("h2") ("data"))))
    (multiple-value-bind (document table)
        (table-document data :attributes '(:header-rows 2))
      (let ((new (table-insert-row-after
                  document (first-cell-in-row table 0))))
        (is (= 3 (eikonal.document::table-header-rows new)))
        (is (= 4 (length (table-block-rows new))))
        (is (= 3 (eikonal.document::table-header-rows
                  (document-node-at document 0))))))
    (multiple-value-bind (document table)
        (table-document data :attributes '(:header-rows 2))
      (let ((new (table-insert-row-after
                  document (first-cell-in-row table 1))))
        (is (= 2 (eikonal.document::table-header-rows new)))
        (is (= 4 (length (table-block-rows new))))))
    (multiple-value-bind (document table)
        (table-document data :attributes '(:header-rows 1))
      (let ((new (table-insert-row-after
                  document (first-cell-in-row table 0))))
        (is (= 1 (eikonal.document::table-header-rows new)))
        (is (= 4 (length (table-block-rows new))))))))

(test table-delete-row-honors-header-rows
  "语义表头行拒绝删除；:HEADER-ROWS 0 时第 0 行可删，但最后一列/行保留。"
  (multiple-value-bind (document table)
      (table-document '(("h1") ("h2") ("data"))
                      :attributes '(:header-rows 2))
    (signals error
      (table-delete-row-at document (first-cell-in-row table 0)))
    (signals error
      (table-delete-row-at document (first-cell-in-row table 1)))
    (let ((new (table-delete-row-at
                document (first-cell-in-row table 2))))
      (is (= 2 (length (table-block-rows new))))
      (is (= 2 (eikonal.document::table-header-rows new)))))
  (multiple-value-bind (document table)
      (table-document '(("a") ("b")) :attributes '(:header-rows 0))
    (let ((new (table-delete-row-at
                document (first-cell-in-row table 0))))
      (is (= 1 (length (table-block-rows new))))
      (is (= 0 (eikonal.document::table-header-rows new)))))
  (multiple-value-bind (document table)
      (table-document '(("only")) :attributes '(:header-rows 0))
    (signals error
      (table-delete-row-at document (first-cell-in-row table 0)))))

(test table-sort-preserves-header-rows
  "排序只动数据行；前 :HEADER-ROWS 行保持在顶部。"
  (multiple-value-bind (document table)
      (table-document '(("H1") ("H2") ("b") ("a"))
                      :attributes '(:header-rows 2))
    (let ((new (table-sort-rows-by
                document (first-cell-in-row table 2))))
      (is (= 4 (length (table-block-rows new))))
      (is (equal (mapcar #'row-first-text (table-block-rows new))
                 '("H1" "H2" "a" "b"))))))
