;;; 树路径位置的光标移动（GB1）：块内左右邻居与块边界进出。
(cl:in-package #:eikonal.editor.base)

;;; 块边界的左右邻居：块不是原子，进块落在第一折，出块/往前落在最后一折。
;;;
;;; `%DOCUMENT-SURFACE-MOVE-RIGHT` / `-LEFT` 只回答 `(index offset)`，表达不了
;;; 块内路径；所以这里在文档层找「第一个/最后一个文字叶」，再由 character 单位
;;; 用 path 位置写 caret。

(defun %document-first-leaf-position (document path)
  "PATH 所指块/节点的第一个可编辑叶位置（text 起点、line-break 起点）。"
  (let ((node (doc:document-node-at-path document path)))
    (labels ((walk (node path)
               (case (doc:node-kind node)
                 ((:text :line-break :inline-object)
                  (doc:make-document-position-path path 0))
                 (:block
                  (loop for child in (doc:node-children node)
                        for index from 0
                        for position = (walk child
                                             (concatenate 'vector path
                                                          (vector index)))
                        when position
                          do (return position)))
                 (t nil))))
      (when node (walk node path)))))

(defun %document-last-leaf-position (document path)
  "PATH 所指块/节点的最后一个可编辑叶位置（文本末尾、line-break 起点）。"
  (let ((node (doc:document-node-at-path document path)))
    (labels ((walk (node path)
               (case (doc:node-kind node)
                 (:text
                  (doc:make-document-position-path
                   path (length (doc:node-text node))))
                 ((:line-break :inline-object)
                  (doc:make-document-position-path path 0))
                 (:block
                  (loop for child in (reverse (doc:node-children node))
                        for index downfrom (1- (length (doc:node-children node)))
                        for position = (walk child
                                             (concatenate 'vector path
                                                          (vector index)))
                        when position
                          do (return position)))
                 (t nil))))
      (when node (walk node path)))))

(defun %document-position-before-top (document index)
  "顶层第 INDEX 个节点之前的位置；前一个块要落在它的最后一折。"
  (if (plusp index)
      (let ((previous (doc:document-node-at document (1- index))))
        (case (and previous (doc:node-kind previous))
          (:text
           (doc:make-document-position
            (1- index) (length (doc:node-text previous))))
          (:block
           (or (%document-last-leaf-position
                document (vector (1- index)))
               (doc:make-document-position (1- index) 0)))
          (t (doc:make-document-position (1- index) 0))))
      (doc:make-document-position 0 0)))

;;; 树路径位置的光标移动（GB1：从 DOCUMENT-SURFACE-MOTION.LISP 拆出）。
(defun %document-surface-move-path-position (document caret direction)
"块内光标（路径多于一层）的左/右邻居；到块边界就回到顶层相邻节点。

回答一个 document position。扁平位置（路径一层）不归这里管。
"
  (let* ((path (doc:document-position-path caret))
         (offset (doc:document-position-offset caret))
         (last-index (1- (length path)))
         (prefix (subseq path 0 last-index))
         (child-index (aref path last-index))
         (top (aref path 0)))
    (flet ((child-count (node)
             (if node (length (doc:node-children node)) 0)))
      (case direction
        (:left
         (cond
           ((plusp offset)
            (doc:make-document-position-path path (1- offset)))
           ((plusp child-index)
            (let* ((sibling-path (concatenate 'vector prefix
                                              (vector (1- child-index))))
                   (node (doc:document-node-at-path
                          document sibling-path)))
              (cond
                ((null node)
                 (doc:make-document-position top 0))
                ((eq (doc:node-kind node) :text)
                 (doc:make-document-position-path
                  sibling-path (length (doc:node-text node))))
                ((eq (doc:node-kind node) :block)
                 (or (%document-last-leaf-position document sibling-path)
                     (doc:make-document-position-path sibling-path 0)))
                (t (doc:make-document-position-path
                    sibling-path 0)))))
           ((plusp top)
            (%document-position-before-top document top))
           (t caret)))
        (:right
         (let ((node (doc:document-node-at-path document path)))
           (cond
             ((and node (eq (doc:node-kind node) :text)
                   (< offset (length (doc:node-text node))))
              (doc:make-document-position-path path (1+ offset)))
             ((< (1+ child-index)
                 (child-count (doc:document-node-at-path
                               document prefix)))
              (let* ((sibling-path (concatenate 'vector prefix
                                                (vector (1+ child-index))))
                     (sibling (doc:document-node-at-path
                               document sibling-path)))
                (if (and sibling (eq (doc:node-kind sibling) :block))
                    (or (%document-first-leaf-position document sibling-path)
                        (doc:make-document-position-path sibling-path 0))
                    (doc:make-document-position-path sibling-path 0))))
             (t (doc:make-document-position (1+ top) 0)))))
        (t caret)))))
