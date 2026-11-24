;;; 树路径位置的光标移动（GB1：从 DOCUMENT-SURFACE-MOTION.LISP 拆出）。
(cl:in-package #:eikonal.editor.base)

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
                (t (doc:make-document-position-path
                    sibling-path 0)))))
           ((plusp top)
            (let* ((previous (doc:document-node-at
                              document (1- top)))
                   (length (if (and previous
                                    (eq (doc:node-kind previous)
                                        :text))
                               (length (doc:node-text previous))
                               0)))
              (doc:make-document-position (1- top) length)))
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
              (doc:make-document-position-path
               (concatenate 'vector prefix (vector (1+ child-index))) 0))
             (t (doc:make-document-position (1+ top) 0)))))
        (t caret)))))
