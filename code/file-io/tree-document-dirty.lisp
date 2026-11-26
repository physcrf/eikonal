;;; tree document 的按顶层节点脏集合（BK1 P2「只写脏章」）。
;;;
;;; 每个事务提交/撤销/重做都会把受影响的顶层下标标脏；`DOCUMENT-EDIT` 已经带
;;; 顶层下标（块内编辑由 `%TREE-BLOCK-EDIT` 记成顶层 block 的 replace），对象原地
;;; 编辑没有下标，整篇标脏（dirty-all）。保存时树文档清空；include 保存只写被标脏
;;; 且已加载的章。
(cl:in-package #:eikonal.file-io)

(defun tree-document-dirty-roots (document)
  "DOCUMENT 需要重写的顶层下标（排序表）；DOCUMENT-DIRTY-ALL-P 时返回 :ALL。"
  (if (tree-document-dirty-all-p document)
      :all
      (sort (loop for index being the hash-keys of (%tree-document-dirty-roots document)
                  collect index)
            #'<)))

(defun tree-document-mark-modified (document)
  "把 DOCUMENT 标成「有改动」；用于页头/页级元数据这类不经过 document 事务的修改。
保存（NOTE-SAVED）会清掉。"
  (setf (tree-document-force-modified-p document) t)
  document)

(defun tree-document-clear-dirty-root (document index)
  "把单个顶层 INDEX 从脏集合里去掉（加载 include 这类非用户编辑之后）。"
  (remhash index (%tree-document-dirty-roots document))
  document)

(defun tree-document-clear-dirty-roots (document)
  "清掉 DOCUMENT 的脏集合（保存后、或加载 include 这类非用户编辑后）。"
  (clrhash (%tree-document-dirty-roots document))
  (setf (tree-document-dirty-all-p document) nil)
  document)

(defmethod doc:document-note-history-change ((document tree-document)
                                             transaction direction)
  "把事务里受影响的顶层节点标脏；DIRECTION 不影响下标集合。"
  (declare (ignore direction))
  (dolist (edit (doc:document-transaction-edits transaction))
    (etypecase edit
      (doc:document-edit
       (ecase (doc:document-edit-kind edit)
         (:insert
          (loop for index from (doc:document-edit-start edit)
                below (+ (doc:document-edit-start edit)
                         (length (doc:document-edit-nodes edit)))
                do (setf (gethash index (%tree-document-dirty-roots document)) t)))
         ((:delete :replace)
          (loop for index from (doc:document-edit-start edit)
                below (max (doc:document-edit-start edit)
                           (doc:document-edit-end edit))
                do (setf (gethash index (%tree-document-dirty-roots document)) t)))))
      (doc:document-object-edit
       (setf (tree-document-dirty-all-p document) t))))
  document)
