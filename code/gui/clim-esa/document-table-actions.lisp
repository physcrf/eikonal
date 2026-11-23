;;; 表格行的增删：P1 的 typed argument 用例。
;;;
;;; `table-insert-row` 收一个 `TABLE-CELL` presentation 参数：M-x 时由 accept
;;; 让用户点一个单元格（或输入路径），右键 translator 调同一条命令。命令只认文档
;;; 节点，不认格式：Markdown 表格是 `:TABLE` / `:TABLE-ROW` / `:TABLE-CELL` 块，
;;; 由 codec 在写盘时按 `:EDITED` 重建源码。
(cl:in-package #:eikonal.editor.base)

(defun table-block-p (node)
  (and (eq (eikonal.document:node-kind node) :block)
       (eq (eikonal.document:node-block-kind node) :table)))

(defun table-row-block-p (node)
  (and (eq (eikonal.document:node-kind node) :block)
       (eq (eikonal.document:node-block-kind node) :table-row)))

(defun table-cell-block-p (node)
  (and (eq (eikonal.document:node-kind node) :block)
       (eq (eikonal.document:node-block-kind node) :table-cell)))

(defun table-block-rows (table)
  "TABLE 的 :TABLE-ROW 子块（保持顺序）。"
  (remove-if-not #'table-row-block-p
                 (eikonal.document:node-children table)))

(defun table-row-cells (row)
  "ROW 的 :TABLE-CELL 子块（保持顺序）。"
  (remove-if-not #'table-cell-block-p
                 (eikonal.document:node-children row)))

(defun table-cell-location (document cell)
  "在 DOCUMENT 里找 CELL（一个 :TABLE-CELL 块），返回
\(values TABLE-INDEX ROW-INDEX COLUMN-INDEX TABLE ROW)。

只找顶层表格（Markdown 表格就是顶层块）；找不到给 NIL。"
  (loop for table-index below (eikonal.document:document-node-count document)
        for node = (eikonal.document:document-node-at document table-index)
        when (table-block-p node)
          do (loop for row in (table-block-rows node)
                   for row-index from 0
                   do (loop for candidate in (table-row-cells row)
                            for column from 0
                            when (eq candidate cell)
                              do (return-from table-cell-location
                                   (values table-index row-index column node row))))
        finally (return nil)))

(defun make-empty-table-cell (&optional (text ""))
  "一个空的 :TABLE-CELL 块；TEXT 给非空时只放一个 text-run。"
  (eikonal.document:make-block
   :table-cell
   (list (eikonal.document:make-text-run text))))

(defun table-insert-row-after (document cell)
  "在 CELL 所在的表格行之后插一行空单元格；返回新表格块。

CELL 必须仍在 DOCUMENT 里；否则报错（accept 解析出的节点在命令执行前被别的东西
改掉时，不能让命令写到错误的行）。"
  (multiple-value-bind (table-index row-index column-index table row)
      (table-cell-location document cell)
    (declare (ignore row column-index))
    (unless table-index
      (error "这个单元格不在顶层表格里。"))
    (let* ((rows (table-block-rows table))
           (width (max 1 (length (table-row-cells (nth row-index rows)))))
           (new-row (eikonal.document:make-block
                     :table-row
                     (loop repeat width collect (make-empty-table-cell))))
           (new-rows (append (subseq rows 0 (1+ row-index))
                             (list new-row)
                             (subseq rows (1+ row-index))))
           (attributes (eikonal.document:node-attributes table))
           (new-table (eikonal.document:make-block
                       :table new-rows
                       :attributes
                       (list* :edited t
                              (loop for (key value) on attributes by #'cddr
                                    unless (eq key :edited)
                                      append (list key value))))))
      (eikonal.document:document-replace
       document
       (eikonal.document:make-document-range
        (eikonal.document:make-document-position table-index 0)
        (eikonal.document:make-document-position (1+ table-index) 0))
       (list new-table))
      new-table)))

(define-user-command (table-insert-row :name "Insert table row"
                       :command-table global-table
                       :safety :write :approval :never :undo-group t
                       :agent-callable :yes)
    ((cell 'table-cell :prompt "单击一个表格单元格"))
  "在点中的单元格所在行之后插入一行空单元格。"
  (multiple-value-bind (frame pane session)
      (%document-editor-session-and-pane)
    (declare (ignore frame))
    (let* ((document (base:session-document session))
           (table (table-insert-row-after document cell)))
      (declare (ignore table))
      (when pane
        (ignore-errors (document-surface-refresh pane)))
      (mini:display-message "已在下方插入一行。"))))

;;; 右键一个单元格 → table-insert-row；与 M-x + accept 调的是同一条命令。
(eikonal.clim:define-presentation-to-command-translator
    document-table-cell->table-insert-row
    (eikonal.presentation.types:table-cell table-insert-row global-table
     :gesture :menu :priority 2)
    (handle)
  "右键一个表格单元格：在它下面插一行。"
  (list (presentation-argument-value handle 'table-cell)))
