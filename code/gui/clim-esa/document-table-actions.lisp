;;; 表格行/列的增删与排序：命令层只做 presentation/选区包装。
;;;
;;; 纯文档操作在 `eikonal.document`（TABLE-INSERT-ROW-AFTER 等），
;;; `eikonal.eikon` 与 Markdown 等 codec 共用同一套；本文件只保留命令与提示。
(cl:in-package #:eikonal.editor.surface)

(define-user-command (table-insert-row :name "Insert table row"
                       :command-table global-table
                       :safety :write :approval :never :undo-group t
                       :agent-callable :yes)
    ((cell 'table-cell :prompt "单击一个表格单元格"))
  "在点中的单元格所在行之后插入一行空单元格。"
  (multiple-value-bind (frame pane session)
      (eikonal.editor.surface:%document-editor-session-and-pane)
    (declare (ignore frame))
    (let* ((document (base:session-document session)))
      (doc:table-insert-row-after document cell)
      (when pane
        (eikonal.editor.surface:document-surface-refresh pane))
      (display-message "已在下方插入一行。"))))

(defun run-table-structure-command (cell function message)
  "在 CELL 所在表格上跑 FUNCTION，刷新并报 MESSAGE。"
  (multiple-value-bind (frame pane session)
      (eikonal.editor.surface:%document-editor-session-and-pane)
    (declare (ignore frame))
    (let ((document (base:session-document session)))
      (funcall function document cell)
      (when pane
        (eikonal.editor.surface:document-surface-refresh pane))
      (display-message "~a" message))))

(define-user-command (table-insert-column :name "Insert table column"
                       :command-table global-table
                       :safety :write :approval :never :undo-group t
                       :agent-callable :yes)
    ((cell 'table-cell :prompt "单击一个表格单元格"))
  "在点中的单元格所在列之后插入一列空单元格。"
  (run-table-structure-command cell #'doc:table-insert-column-after
                               "已在右侧插入一列。"))

(define-user-command (table-delete-row :name "Delete table row"
                       :command-table global-table
                       :safety :write :approval :never :undo-group t
                       :agent-callable :yes)
    ((cell 'table-cell :prompt "单击一个表格单元格"))
  "删除点中的单元格所在的表格行（表头行拒绝）。"
  (run-table-structure-command cell #'doc:table-delete-row-at
                               "已删除这一行。"))

(define-user-command (table-delete-column :name "Delete table column"
                       :command-table global-table
                       :safety :write :approval :never :undo-group t
                       :agent-callable :yes)
    ((cell 'table-cell :prompt "单击一个表格单元格"))
  "删除点中的单元格所在的列（只剩一列时拒绝）。"
  (run-table-structure-command cell #'doc:table-delete-column-at
                               "已删除这一列。"))

(define-user-command (table-sort-rows :name "Sort table rows"
                       :command-table global-table
                       :safety :write :approval :never :undo-group t
                       :agent-callable :yes)
    ((cell 'table-cell :prompt "单击要排序的表格列"))
  "按点中的列升序排数据行；表头行留在最上面。"
  (run-table-structure-command cell #'doc:table-sort-rows-by
                               "已按这一列排序。"))

;;; 右键一个单元格 → table-insert-row；与 M-x + accept 调的是同一条命令。
(eikonal.clim:define-presentation-to-command-translator
    document-table-cell->table-insert-row
    (eikonal.presentation.types:table-cell table-insert-row global-table
     :gesture :menu :priority 2)
    (handle)
  "右键一个表格单元格：在它下面插一行。"
  (list (presentation-argument-value handle 'table-cell)))
