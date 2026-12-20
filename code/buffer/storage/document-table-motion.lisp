;;; document-table-motion.lisp --- FM2 S4b CE2：表格单位的纯层移动。
;;;
;;; 从 GUI 的 `%TABLE-CELL-TARGETS` 提取：只认 document 的 :table / :table-row /
;;; :table-cell 块结构，回答「从 POSITION 按 UNIT/DIRECTION 走到哪个位置」。
;;; 单元边界返回 NIL（由 table-navigable 翻译成 :exit）；GUI 不再自己算一份。
;;;
;;; 单位（FM2 D3）：
;;;   :cell    行主序相邻格（Tab/Shift-Tab）
;;;   :row     上/下一行同列（目标行少了该列就落到该行最后一格）
;;;   :column  同行左/右
;;;   :table   整表首/尾（方向 :forward/:down → 尾，:backward/:up → 首）
(cl:in-package #:eikonal.buffer)

(defun document-table-path-at (document position)
  "POSITION 所在的 :table block 路径；不在表格里给 NIL（只取最外层）。"
  (let ((path (and position
                   ; swallow-ok: 表格路径/单元格/退出位置查询回落；文档数据不变
                   (ignore-errors
                     (doc:document-position-path position)))))
    (loop for length from 1 to (and path (length path))
          for prefix = (and path (subseq path 0 length))
          for node = (and prefix
                          ; swallow-ok: 表格路径/单元格/退出位置查询回落；文档数据不变
                          (ignore-errors
                            (doc:document-node-at-path document prefix)))
          when (and node
                    (eq (doc:node-kind node) :block)
                    (eq (doc:node-block-kind node) :table))
            return prefix)))

(defun document-table-row-nodes (document table-path)
  "TABLE-PATH 下的 :table-row 节点（跳过非行子节点）。"
  ; swallow-ok: 表格路径/单元格/退出位置查询回落；文档数据不变
  (let ((table (ignore-errors
                 (doc:document-node-at-path document table-path))))
    (when table
      (coerce (remove-if-not
               (lambda (child)
                 (and (eq (doc:node-kind child) :block)
                      (eq (doc:node-block-kind child) :table-row)))
               (doc:node-children table))
              'vector))))

(defun document-table-cell-nodes (document row-path)
  ; swallow-ok: 表格路径/单元格/退出位置查询回落；文档数据不变
  (let ((row (ignore-errors
               (doc:document-node-at-path document row-path))))
    (when row
      (coerce (remove-if-not
               (lambda (child)
                 (and (eq (doc:node-kind child) :block)
                      (eq (doc:node-block-kind child) :table-cell)))
               (doc:node-children row))
              'vector))))

(defun document-table-cell-path (table-path row cell)
  (concatenate 'vector table-path (vector row) (vector cell)))

(defun document-table-coordinates (document position)
  "POSITION 的 (values TABLE-PATH ROW CELL)；不在单元格里给 NIL。"
  (let* ((table-path (document-table-path-at document position))
         (path (and table-path
                    ; swallow-ok: 表格路径/单元格/退出位置查询回落；文档数据不变
                    (ignore-errors
                      (doc:document-position-path position))))
         (depth (and table-path (length table-path))))
    (when (and table-path path
               (<= (+ depth 2) (length path))
               (plusp (length (document-table-cell-nodes
                               document
                               (concatenate 'vector table-path
                                            (vector (aref path depth)))))))
      (values table-path
              (aref path depth)
              (aref path (1+ depth))))))

(defun document-table-cell-position (document cell-path)
  "单元格里第一个可停位置：第一个文字/对象子节点的起点；空单元格落到格起点。"
  ; swallow-ok: 表格路径/单元格/退出位置查询回落；文档数据不变
  (let ((node (ignore-errors
                (doc:document-node-at-path document cell-path))))
      (labels ((descend (path node)
                 (cond
                   ((null node) nil)
                   ((member (doc:node-kind node)
                            '(:text :line-break :inline-object))
                    (doc:make-document-position-path path 0))
                   (t
                    (loop for index below (length (doc:node-children node))
                          for child = (nth index (doc:node-children node))
                          for child-path = (concatenate 'vector path (vector index))
                          for position = (descend child-path child)
                          when position return position)))))
      (or (descend cell-path node)
          (doc:make-document-position-path cell-path 0)))))

(defun document-table-cell-paths (document table-path)
  "行主序的单元格路径列表（含非矩形行）。"
  (let ((result '())
        (rows (document-table-row-nodes document table-path)))
    (loop for row below (length rows)
          for row-path = (concatenate 'vector table-path (vector row))
          do (loop for cell below (length (document-table-cell-nodes
                                           document row-path))
                   do (push (document-table-cell-path table-path row cell)
                            result)))
    (nreverse result)))

(defun document-table-last-cell-path (document table-path)
  (let ((paths (document-table-cell-paths document table-path)))
    (and paths (car (last paths)))))

(defun %table-cell-at (document table-path row cell)
  (let ((row-path (concatenate 'vector table-path (vector row))))
    (when (< cell (length (document-table-cell-nodes document row-path)))
      (document-table-cell-position
       document (document-table-cell-path table-path row cell)))))

(defun document-table-target (document position unit direction)
  "POSITION 按 UNIT/DIRECTION 的目标位置；越界给 NIL（调用方译成 :exit/:end）。"
  (multiple-value-bind (table-path row cell)
      (document-table-coordinates document position)
    (when table-path
      (let* ((forward-p (member direction '(:forward :down) :test #'eq))
             (row-path (concatenate 'vector table-path (vector row)))
             (cell-count (length (document-table-cell-nodes document row-path)))
             (row-count (length (document-table-row-nodes document table-path))))
        (flet ((cell-position (r c)
                 (%table-cell-at document table-path r c))
               (row-last-cell (r)
                 (1- (length (document-table-cell-nodes
                              document (concatenate 'vector table-path (vector r)))))))
          (ecase unit
            (:cell
             (cond
               ((and forward-p (< (1+ cell) cell-count))
                (cell-position row (1+ cell)))
               ((and forward-p (< (1+ row) row-count))
                (cell-position (1+ row) 0))
               ((and (not forward-p) (plusp cell))
                (cell-position row (1- cell)))
               ((and (not forward-p) (plusp row))
                (cell-position (1- row) (row-last-cell (1- row))))
               (t nil)))
            (:row
             (let ((target (+ row (if forward-p 1 -1))))
               (when (and (<= 0 target) (< target row-count))
                 (cell-position target (min cell (row-last-cell target))))))
            (:column
             (let ((target (+ cell (if forward-p 1 -1))))
               (when (and (<= 0 target) (< target cell-count))
                 (cell-position row target))))
            (:table
             (if forward-p
                 (let* ((last-row (1- row-count))
                        (last-cell (row-last-cell last-row)))
                   (cell-position last-row last-cell))
                 (cell-position 0 0)))))))))

(defun document-table-exit-position (document position)
  "从 POSITION 退出表格：首格给表前、最后一格给表后的第一个可停位置。

单格表按“向后退出”处理（先给表后），与 forward Tab 的直觉一致。
"
  (multiple-value-bind (table-path row cell)
      (document-table-coordinates document position)
    (when table-path
      (let* ((row-path (concatenate 'vector table-path (vector row)))
             (cell-count (length (document-table-cell-nodes document row-path)))
             (row-count (length (document-table-row-nodes document table-path)))
             (first-p (and (zerop row) (zerop cell)))
             (last-p (and (= row (1- row-count))
                          (= cell (1- cell-count)))))
        (cond
          (last-p
           ;; 表后：整块结束后的下一个缝隙（块路径 + 子节点数，offset 0）。
           (let ((end (doc:make-document-position-path
                       (concatenate 'vector table-path
                                    (vector (length (doc:node-children
                                                     (doc:document-node-at-path
                                                      document table-path)))))
                       0)))
             ;; 块的末尾缝隙 (#(table-path child-count) 0) 与下一个根缝隙是同一个
             ;; gap；退出要落在表外，取它的下一个缝隙（块后第一个可停位置）。
             ; swallow-ok: 表格路径/单元格/退出位置查询回落；文档数据不变
             (let ((canonical (ignore-errors
                                (doc:document-position-canonical document end))))
               (and canonical
                    ; swallow-ok: 表格路径/单元格/退出位置查询回落；文档数据不变
                    (or (ignore-errors (doc:document-gap-next document canonical))
                        canonical)))))
          (first-p
           ;; 表前：表格块起点之前的缝隙（块路径 + 0，再取前一个缝隙）。
           (let* ((block-start (doc:make-document-position-path table-path 0))
                  ; swallow-ok: 表格路径/单元格/退出位置查询回落；文档数据不变
                  (folded (ignore-errors
                            (doc:document-position-canonical document block-start))))
             (and folded
                  ; swallow-ok: 表格路径/单元格/退出位置查询回落；文档数据不变
                  (ignore-errors (doc:document-gap-prev document folded)))))
          (t nil))))))

;;; 这里只回答位置；scope 的 :exit 翻译与 GUI 接线在 eikonal.base /
;;; document-surface 层。
