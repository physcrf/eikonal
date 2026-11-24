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

(defun table-rebuild-with-rows (table rows &key aligns)
  "用 ROWS 重建 TABLE，保留属性并标 `:EDITED`；ALIGNS 给了就替换对齐向量。"
  (let ((attributes (list* :edited t
                           (plist-without-key
                            (eikonal.document:node-attributes table)
                            :edited))))
    (when aligns
      (setf attributes (plist-set-key attributes :aligns aligns)))
    (eikonal.document:make-block :table rows :attributes attributes)))

(defun table-replace (document table-index new-table)
  "把 DOCUMENT 顶层第 TABLE-INDEX 个表格换成 NEW-TABLE。"
  (eikonal.document:document-replace
   document
   (eikonal.document:make-document-range
    (eikonal.document:make-document-position table-index 0)
    (eikonal.document:make-document-position (1+ table-index) 0))
   (list new-table))
  new-table)

(defun table-location-or-error (document cell)
  "定位 CELL；不是在顶层表格里就报错，返回
\(values TABLE-INDEX ROW-INDEX COLUMN-INDEX TABLE ROW)。"
  (multiple-value-bind (table-index row-index column-index table row)
      (table-cell-location document cell)
    (unless table-index
      (error "这个单元格不在顶层表格里。"))
    (values table-index row-index column-index table row)))

(defun table-insert-row-after (document cell)
  "在 CELL 所在的表格行之后插一行空单元格；返回新表格块。

CELL 必须仍在 DOCUMENT 里；否则报错（accept 解析出的节点在命令执行前被别的东西
改掉时，不能让命令写到错误的行）。"
  (multiple-value-bind (table-index row-index column-index table row)
      (table-location-or-error document cell)
    (declare (ignore column-index row))
    (let* ((rows (table-block-rows table))
           (width (max 1 (length (table-row-cells (nth row-index rows)))))
           (new-row (eikonal.document:make-block
                     :table-row
                     (loop repeat width collect (make-empty-table-cell))))
           (new-rows (append (subseq rows 0 (1+ row-index))
                             (list new-row)
                             (subseq rows (1+ row-index))))
           (new-table (table-rebuild-with-rows table new-rows)))
      (table-replace document table-index new-table))))

(defun table-insert-column-after (document cell)
  "在 CELL 所在的列之后插一列空单元格；返回新表格块。"
  (multiple-value-bind (table-index row-index column-index table row)
      (table-location-or-error document cell)
    (declare (ignore row-index row))
    (let* ((rows (table-block-rows table))
           (width (max 1 (length (table-row-cells (first rows)))))
           (column (min column-index (1- width)))
           (new-rows
             (mapcar
              (lambda (row)
                (let* ((cells (table-row-cells row))
                       (new-cells (append (subseq cells 0 (1+ column))
                                          (list (make-empty-table-cell))
                                          (subseq cells (1+ column)))))
                  (eikonal.document:make-block
                   :table-row new-cells
                   :attributes (eikonal.document:node-attributes row))))
              rows))
           (aligns (getf (eikonal.document:node-attributes table) :aligns))
           (new-aligns
             (when aligns
               (let ((vector (coerce aligns 'vector)))
                 (concatenate 'simple-vector
                              (subseq vector 0 (min (1+ column) (length vector)))
                              (vector :left)
                              (subseq vector (min (1+ column) (length vector)))))))
           (new-table (table-rebuild-with-rows table new-rows :aligns new-aligns)))
      (table-replace document table-index new-table))))

(defun table-delete-row-at (document cell)
  "删掉 CELL 所在的表格行；表头行（第 0 行）拒绝删除。"
  (multiple-value-bind (table-index row-index column-index table row)
      (table-location-or-error document cell)
    (declare (ignore column-index row))
    (when (zerop row-index)
      (error "不能删表头行。"))
    (let* ((rows (table-block-rows table))
           (new-rows (append (subseq rows 0 row-index)
                             (subseq rows (1+ row-index))))
           (new-table (table-rebuild-with-rows table new-rows)))
      (table-replace document table-index new-table))))

(defun table-delete-column-at (document cell)
  "删掉 CELL 所在的列；只剩一列时拒绝。"
  (multiple-value-bind (table-index row-index column-index table row)
      (table-location-or-error document cell)
    (declare (ignore row-index row))
    (let* ((rows (table-block-rows table))
           (width (max 1 (length (table-row-cells (first rows)))))
           (column (min column-index (1- width))))
      (when (<= width 1)
        (error "表格至少保留一列。"))
      (let* ((new-rows
               (mapcar
                (lambda (row)
                  (let* ((cells (table-row-cells row))
                         (new-cells (append (subseq cells 0 column)
                                            (subseq cells (1+ column)))))
                    (eikonal.document:make-block
                     :table-row new-cells
                     :attributes (eikonal.document:node-attributes row))))
                rows))
             (aligns (getf (eikonal.document:node-attributes table) :aligns))
             (new-aligns
               (when aligns
                 (let ((vector (coerce aligns 'vector)))
                   (concatenate 'simple-vector
                                (subseq vector 0 (min column (length vector)))
                                (subseq vector (min (1+ column) (length vector)))))))
             (new-table (table-rebuild-with-rows table new-rows
                                                  :aligns new-aligns)))
        (table-replace document table-index new-table)))))

(defun table-sort-rows-by (document cell)
  "按 CELL 所在列的纯文本升序排数据行；表头行留在最上面。"
  (multiple-value-bind (table-index row-index column-index table row)
      (table-location-or-error document cell)
    (declare (ignore row-index row))
    (let* ((rows (table-block-rows table))
           (data (rest rows))
           (header (first rows)))
      (unless data
        (error "表格没有数据行可排序。"))
      (let* ((sorted (stable-sort (copy-list data) #'string-lessp
                                  :key (lambda (data-row)
                                         (let ((cells (table-row-cells data-row)))
                                           (if (< column-index (length cells))
                                               (string-downcase
                                                (eikonal.document:node-plain-text
                                                 (nth column-index cells)))
                                               "")))))
             (new-table (table-rebuild-with-rows
                         table (cons header sorted))))
        (table-replace document table-index new-table)))))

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
        (with-noted-errors () (document-surface-refresh pane)))
      (mini:display-message "已在下方插入一行。"))))

(defun run-table-structure-command (cell function message)
  "在 CELL 所在表格上跑 FUNCTION，刷新并报 MESSAGE。"
  (multiple-value-bind (frame pane session)
      (%document-editor-session-and-pane)
    (declare (ignore frame))
    (let ((document (base:session-document session)))
      (funcall function document cell)
      (when pane
        (with-noted-errors () (document-surface-refresh pane)))
      (mini:display-message "~a" message))))

(define-user-command (table-insert-column :name "Insert table column"
                       :command-table global-table
                       :safety :write :approval :never :undo-group t
                       :agent-callable :yes)
    ((cell 'table-cell :prompt "单击一个表格单元格"))
  "在点中的单元格所在列之后插入一列空单元格。"
  (run-table-structure-command cell #'table-insert-column-after
                               "已在右侧插入一列。"))

(define-user-command (table-delete-row :name "Delete table row"
                       :command-table global-table
                       :safety :write :approval :never :undo-group t
                       :agent-callable :yes)
    ((cell 'table-cell :prompt "单击一个表格单元格"))
  "删除点中的单元格所在的表格行（表头行拒绝）。"
  (run-table-structure-command cell #'table-delete-row-at
                               "已删除这一行。"))

(define-user-command (table-delete-column :name "Delete table column"
                       :command-table global-table
                       :safety :write :approval :never :undo-group t
                       :agent-callable :yes)
    ((cell 'table-cell :prompt "单击一个表格单元格"))
  "删除点中的单元格所在的列（只剩一列时拒绝）。"
  (run-table-structure-command cell #'table-delete-column-at
                               "已删除这一列。"))

(define-user-command (table-sort-rows :name "Sort table rows"
                       :command-table global-table
                       :safety :write :approval :never :undo-group t
                       :agent-callable :yes)
    ((cell 'table-cell :prompt "单击要排序的表格列"))
  "按点中的列升序排数据行；表头行留在最上面。"
  (run-table-structure-command cell #'table-sort-rows-by
                               "已按这一列排序。"))

;;; 右键一个单元格 → table-insert-row；与 M-x + accept 调的是同一条命令。
(eikonal.clim:define-presentation-to-command-translator
    document-table-cell->table-insert-row
    (eikonal.presentation.types:table-cell table-insert-row global-table
     :gesture :menu :priority 2)
    (handle)
  "右键一个表格单元格：在它下面插一行。"
  (list (presentation-argument-value handle 'table-cell)))
