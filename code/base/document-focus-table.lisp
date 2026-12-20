;;; document-focus-table.lisp --- FM2 S4b：表格的位置派生 scope。
;;;
;;; 表格不新开 manager 栈（FM2 D1）：caret 落在 :table 的单元格路径下时，
;;; `NAVIGABLE-AT` 返回这个 scope。位置仍是 document position（D2）；这里只声明
;;; 单位（:cell/:row/:column/:table）、默认落点、快照/恢复与描述。
;;;
;;; CE2 才接真正的单位移动与 GUI 单入口；CE1 先把 scope 身份/能力/落点钉住。
(cl:in-package #:eikonal.base)

(defun document-focus-read-only-p (document)
  "DOCUMENT 的只读标志（文档协议/树文档/缓冲区各有一套访问器）。

焦点 scope 的 focus-mode 用它；调用方不需要知道内容后端。
"
  ; swallow-ok: 表格焦点 scope 的节点/单元格/位置查询回落；表格数据不变
  (or (ignore-errors (document-read-only-p document))
      ; swallow-ok: 表格焦点 scope 的节点/单元格/位置查询回落；表格数据不变
      (ignore-errors (tree-document-read-only-p document))
      ; swallow-ok: 表格焦点 scope 的节点/单元格/位置查询回落；表格数据不变
      (ignore-errors (buffer-read-only-p document))
      nil))

(defclass table-navigable ()
  ((document :initarg :document :reader table-navigable-document)
   (path :initarg :path :reader table-navigable-path)
   (view-state :initarg :view-state :initform nil :reader table-navigable-view-state))
  (:documentation
   "一个 :table block 的焦点 scope；位置仍是 document position（路径以 TABLE-PATH 开头）。"))

(defmethod print-object ((navigable table-navigable) stream)
  (print-unreadable-object (navigable stream :type t)
    (format stream "path=~a" (table-navigable-path navigable))))

(defmethod eikonal.focus:navigable-document ((navigable table-navigable))
  (table-navigable-document navigable))

(defmethod eikonal.focus:navigable-identity ((navigable table-navigable))
  "table scope 的身份 = 根 document + :TABLE + table 路径；wrapper 每次新建也相等。"
  (list :scope (table-navigable-document navigable)
        :table (table-navigable-path navigable)))

(defmethod eikonal.focus:navigable-capabilities ((navigable table-navigable))
  (declare (ignore navigable))
  '(:cell :row :column :table))

(defmethod eikonal.focus:navigable-revision ((navigable table-navigable))
  (eikonal.document:document-revision (table-navigable-document navigable)))

(defmethod eikonal.focus:navigable-focus-mode ((navigable table-navigable))
  "只读页仍是 :read-only（可移动/选择/复制，编辑闸在命令层）。"
  (if (document-focus-read-only-p (table-navigable-document navigable))
      :read-only
      :caret))

(defun %table-node (navigable)
  ; swallow-ok: 表格焦点 scope 的节点/单元格/位置查询回落；表格数据不变
  (ignore-errors
    (eikonal.document:document-node-at-path
     (table-navigable-document navigable) (table-navigable-path navigable))))

(defun %table-cell-paths (navigable)
  "所有 (ROW CELL) 的路径（行主序），元素是完整 document 路径。"
  (let* ((document (table-navigable-document navigable))
         (base (table-navigable-path navigable))
         (result '()))
    (when (and (typep (%table-node navigable) 'eikonal.document:block)
               (eq (eikonal.document:node-block-kind (%table-node navigable))
                   :table))
      (loop for row below (length (eikonal.document:node-children
                                   (%table-node navigable)))
            for row-path = (concatenate 'vector base (vector row))
            ; swallow-ok: 表格焦点 scope 的节点/单元格/位置查询回落；表格数据不变
            for row-node = (ignore-errors
                             (eikonal.document:document-node-at-path
                              document row-path))
            when (typep row-node 'eikonal.document:block)
              do (loop for cell below (length (eikonal.document:node-children
                                               row-node))
                       for cell-path = (concatenate 'vector row-path (vector cell))
                       ; swallow-ok: 表格焦点 scope 的节点/单元格/位置查询回落；表格数据不变
                       for cell-node = (ignore-errors
                                         (eikonal.document:document-node-at-path
                                          document cell-path))
                       when (typep cell-node 'eikonal.document:block)
                         do (push (cons row-path cell-path) result))))
    (nreverse result)))

(defun %cell-first-position (document cell-path)
  "单元格里第一个可停位置：第一个叶子（文字/换行/对象）的起点；空单元格给单元块缝隙。"
  (labels ((descend (path)
             ; swallow-ok: 表格焦点 scope 的节点/单元格/位置查询回落；表格数据不变
             (let ((node (ignore-errors
                           (eikonal.document:document-node-at-path document path))))
               (cond
                 ((null node) nil)
                 ((member (eikonal.document:node-kind node)
                          '(:text :line-break :inline-object))
                  (eikonal.document:make-document-position-path path 0))
                 (t
                  (loop for index below (length (eikonal.document:node-children node))
                        for child-path = (concatenate 'vector path (vector index))
                        for position = (descend child-path)
                        when position return position))))))
    (or (descend cell-path)
        (eikonal.document:make-document-position-path cell-path 0))))

(defmethod eikonal.focus:navigable-default-position ((navigable table-navigable))
  "表格的第一个可停位置：第一行第一格里的第一个叶子。"
  (let* ((document (table-navigable-document navigable))
         (cells (%table-cell-paths navigable))
         (first-cell (and cells (cdr (first cells)))))
    (or (and first-cell (%cell-first-position document first-cell))
        (eikonal.document:make-document-position-path
         (table-navigable-path navigable) 0))))

(defmethod eikonal.focus:navigable-item-at ((navigable table-navigable) position)
  "表格 scope 只接受单元格里的位置；表外/块末尾缝隙/非法位置给 NIL。"
  (let ((document (table-navigable-document navigable)))
    (when (and position
               (eikonal.buffer:document-table-coordinates document position)
               ; swallow-ok: 表格焦点 scope 的节点/单元格/位置查询回落；表格数据不变
               (ignore-errors
                 (eikonal.document:document-position-valid-p document position)))
      position)))

(defmethod eikonal.focus:position= ((navigable table-navigable) first second)
  (declare (ignore navigable))
  (and first second (eikonal.document:position= first second)))

(defmethod eikonal.focus:navigable-clamp-position ((navigable table-navigable)
                                                   position)
  (let* ((document (table-navigable-document navigable))
         (canonical (and (eikonal.focus:navigable-item-at navigable position)
                         ; swallow-ok: 表格焦点 scope 的节点/单元格/位置查询回落；表格数据不变
                         (ignore-errors
                           (eikonal.document:document-position-canonical
                            document position)))))
    (or canonical
        (eikonal.focus:navigable-default-position navigable))))

(defmethod eikonal.focus:navigable-focus-state ((navigable table-navigable)
                                                position)
  (let ((canonical (eikonal.focus:navigable-clamp-position navigable position)))
    (and canonical
         (list :table (table-navigable-path navigable)
               :position canonical
               :revision (eikonal.focus:navigable-revision navigable)))))

(defmethod eikonal.focus:navigable-restore-focus-state
    ((navigable table-navigable) state)
  (let* ((document (table-navigable-document navigable))
         (position (getf state :position))
         (path (getf state :table)))
    (when (and (equalp path (table-navigable-path navigable))
               (eikonal.focus:navigable-item-at navigable position))
      ; swallow-ok: 表格焦点 scope 的节点/单元格/位置查询回落；表格数据不变
      (let ((canonical (ignore-errors
                         (eikonal.document:document-position-canonical
                          document position))))
        (when canonical
          (values canonical state))))))

(defun %table-row-column (navigable position)
  "位置在表格里的 (values ROW CELL)（0 起）；不在表格给 NIL。"
  (let* ((table-path (table-navigable-path navigable))
         (path (and position
                    ; swallow-ok: 表格焦点 scope 的节点/单元格/位置查询回落；表格数据不变
                    (ignore-errors
                      (eikonal.document:document-position-path position))))
         (depth (length table-path)))
    (when (and path
               (<= depth (length path))
               (equalp table-path (subseq path 0 depth)))
      (values (aref path depth) (aref path (1+ depth))))))

(defmethod eikonal.focus:navigable-focus-summary ((navigable table-navigable)
                                                   position)
  "状态栏摘要：table + row/column（0 起）+ table 路径。"
  (multiple-value-bind (table-path row cell)
      (eikonal.buffer:document-table-coordinates
       (table-navigable-document navigable) position)
    (if table-path
        (list :kind :table :row row :column cell :path table-path)
        (list :kind :table :path (table-navigable-path navigable)))))

(defmethod eikonal.focus:navigable-describe-focus ((navigable table-navigable))
  (values :table
          (format nil "table ~a" (table-navigable-path navigable))))

(defun %table-scope-provider (navigable position view-state)
  "位置派生的表格 scope：POSITION 的路径穿过 :table block 时返回 table-navigable。"
  (when (typep navigable 'eikonal.document:document)
    (let ((table-path (and position
                           (document-table-path-at navigable position))))
      (when table-path
        (make-instance 'table-navigable
                       :document navigable
                       :path table-path
                       :view-state view-state)))))

;;; ---------------------------------------------------------------------------
;;; 单位移动与退出（CE2）
;;; ---------------------------------------------------------------------------

(defmethod eikonal.focus:navigable-next ((navigable table-navigable) position
                                         (unit (eql :cell)))
  (document-table-target (table-navigable-document navigable) position
                         :cell :forward))

(defmethod eikonal.focus:navigable-prev ((navigable table-navigable) position
                                         (unit (eql :cell)))
  (document-table-target (table-navigable-document navigable) position
                         :cell :backward))

(defmethod eikonal.focus:navigable-next ((navigable table-navigable) position
                                         (unit (eql :row)))
  (document-table-target (table-navigable-document navigable) position
                         :row :down))

(defmethod eikonal.focus:navigable-prev ((navigable table-navigable) position
                                         (unit (eql :row)))
  (document-table-target (table-navigable-document navigable) position
                         :row :up))

(defmethod eikonal.focus:navigable-next ((navigable table-navigable) position
                                         (unit (eql :column)))
  (document-table-target (table-navigable-document navigable) position
                         :column :forward))

(defmethod eikonal.focus:navigable-prev ((navigable table-navigable) position
                                         (unit (eql :column)))
  (document-table-target (table-navigable-document navigable) position
                         :column :backward))

(defmethod eikonal.focus:navigable-next ((navigable table-navigable) position
                                         (unit (eql :table)))
  (document-table-target (table-navigable-document navigable) position
                         :table :forward))

(defmethod eikonal.focus:navigable-prev ((navigable table-navigable) position
                                         (unit (eql :table)))
  (document-table-target (table-navigable-document navigable) position
                         :table :backward))

(defmethod eikonal.focus:navigable-focus-move ((navigable table-navigable)
                                               position direction unit
                                               &key (count 1))
  "表格单位：:cell 走到头返回 :exit（D4）；:row/:column/:table 返回 :beginning/:end。"
  (if (member unit '(:cell :row :column :table) :test #'eq)
      (let ((current position)
            (boundary nil))
        (loop repeat count
              do (let ((next (ecase direction
                               ((:forward) (eikonal.focus:navigable-next
                                            navigable current unit))
                               ((:down) (eikonal.focus:navigable-next
                                         navigable current (if (eq unit :cell) :cell unit)))
                               ((:backward) (eikonal.focus:navigable-prev
                                             navigable current unit))
                               ((:up) (eikonal.focus:navigable-prev
                                       navigable current (if (eq unit :cell) :cell unit))))))
                   (if next
                       (setf current next)
                       (progn
                         (setf boundary
                               (if (eq unit :cell)
                                   :exit
                                   (if (member direction '(:forward :down))
                                       :end
                                       :beginning)))
                         (return)))))
        (eikonal.focus:make-focus-move
         :location (eikonal.focus:make-location
                    :navigable navigable
                    :position current
                    :revision (eikonal.focus:navigable-revision navigable))
         :boundary boundary
         :direction direction))
      (call-next-method)))

(defmethod eikonal.focus:navigable-exit ((navigable table-navigable) position)
  "退出表格：首格 → 表前第一个可停位置，最后一格（或单格）→ 表后第一个可停位置。"
  (let* ((document (table-navigable-document navigable))
         (exit-position (document-table-exit-position document position)))
    (when exit-position
      (values document exit-position))))

(eikonal.focus:register-navigable-scope-provider #'%table-scope-provider
                                                :priority 20)
