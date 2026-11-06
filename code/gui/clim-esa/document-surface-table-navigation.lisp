;;; 表格单元格导航：Tab / Shift-Tab 在表格里走格，行尾到下一行行首。
;;;
;;; 与具体文档格式无关：只认 document 的 :table-row / :table-cell 块节点，
;;; 所以 `.md` 树文档和其他用块表格的文档都能用。
(cl:in-package #:eikonal.editor.base)

;;; ---------------------------------------------------------------------------
;;; 表格单元格导航（Tab / Shift-Tab）
;;; ---------------------------------------------------------------------------

(defun %table-cell-node (document path)
  (let ((node (eikonal.document:document-node-at-path document path)))
    (when (and node
               (eq (eikonal.document:node-kind node) :block)
               (eq (eikonal.document:node-block-kind node) :table-cell))
      node)))

(defun %table-cell-child-count (document path)
  (let ((node (eikonal.document:document-node-at-path document path)))
    (if node (length (eikonal.document:node-children node)) 0)))

(defun %table-cell-position (document cell-path)
  "光标落在 CELL-PATH 的第一个文字子节点上；空单元格落到单元格起点。"
  (if (plusp (%table-cell-child-count document cell-path))
      (eikonal.document:make-document-position-path
       (concatenate 'vector cell-path (vector 0)) 0)
      (eikonal.document:make-document-position-path cell-path 0)))

(defun %table-cell-targets (document caret direction)
  "从 CARET 的单元格算 前/后 一个单元格的路径；不在表格里给 NIL。"
  (let* ((path (eikonal.document:document-position-path caret))
         (table-index (aref path 0)))
    (when (>= (length path) 3)
      (let* ((table (eikonal.document:document-node-at document table-index))
             (row-index (aref path 1))
             (column (aref path 2)))
        (when (and table
                   (eq (eikonal.document:node-kind table) :block)
                   (eq (eikonal.document:node-block-kind table) :table))
          (let* ((rows (remove-if-not
                        (lambda (child)
                          (and (eq (eikonal.document:node-kind child) :block)
                               (eq (eikonal.document:node-block-kind child)
                                   :table-row)))
                        (eikonal.document:node-children table)))
                 (cells (lambda (row)
                          (remove-if-not
                           (lambda (child)
                             (and (eq (eikonal.document:node-kind child) :block)
                                  (eq (eikonal.document:node-block-kind child)
                                      :table-cell)))
                           (eikonal.document:node-children row))))
                 (row-count (length rows))
                 (column-at (lambda (r) (length (funcall cells (nth r rows))))))
            (flet ((cell-path (r c)
                     (concatenate 'vector (vector table-index) (vector r) (vector c))))
              (labels ((clamp (r c)
                         (cond ((< r 0) (values 0 0))
                               ((>= r row-count) (values (1- row-count)
                                                         (1- (funcall column-at
                                                                      (1- row-count)))))
                               ((< c 0) (if (plusp r)
                                            (values (1- r)
                                                    (1- (funcall column-at (1- r))))
                                            (values 0 0)))
                               ((>= c (funcall column-at r))
                                (if (< (1+ r) row-count)
                                    (values (1+ r) 0)
                                    (values r (1- (funcall column-at r)))))
                               (t (values r c)))))
                (multiple-value-bind (r c)
                    (if (eq direction :forward)
                        (clamp row-index (1+ column))
                        (clamp row-index (1- column)))
                  (%table-cell-position document (cell-path r c)))))))))))

(defun %document-surface-move-table-cell (pane direction)
  (let* ((session (document-surface-session pane))
         (document (and session (base:session-document session)))
         (caret (and session
                     (base:view-state-caret (base:session-view-state session)))))
    (when (and document caret)
      (let ((target (%table-cell-targets document caret direction)))
        (when target
          (document-surface-set-caret pane target)
          (document-surface-refresh pane)
          t)))))

(define-internal-command (com-document-editor-next-table-cell
                          :name "Next table cell"
                          :command-table document-editor)
    ()
  "光标在表格单元格里时移到下一个单元格（行尾换到下一行行首）。"
  (multiple-value-bind (frame pane session)
      (%document-editor-session-and-pane)
    (declare (ignore frame session))
    (when pane
      (%document-surface-move-table-cell pane :forward))))

(define-internal-command (com-document-editor-previous-table-cell
                          :name "Previous table cell"
                          :command-table document-editor)
    ()
  "光标在表格单元格里时移到上一个单元格。"
  (multiple-value-bind (frame pane session)
      (%document-editor-session-and-pane)
    (declare (ignore frame session))
    (when pane
      (%document-surface-move-table-cell pane :backward))))

(tbl:set-key 'com-document-editor-next-table-cell 'document-editor
             (list #\Tab))
(tbl:set-key 'com-document-editor-previous-table-cell 'document-editor
             (list (list #\Tab :shift)))


