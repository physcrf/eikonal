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

(defun %document-child-count-at (document parent-path)
  "PARENT-PATH（空向量=根）下的子节点数；找不到给 0。"
  (if (zerop (length parent-path))
      (doc:document-node-count document)
      (let ((parent (doc:document-node-at-path document parent-path)))
        (if (and parent (eq (doc:node-kind parent) :block))
            (length (doc:node-children parent))
            0))))

(defun %document-position-after-path (document path)
  "PATH 这个叶节点之后的位置；它后面没有兄弟就给 NIL。

只给退格用：行内断点节点要整节点删掉，端点取「下一个兄弟的起点」。
最后一个兄弟不给端点（不跨块猜边界）。
"
  (let* ((depth (length path))
         (last-index (aref path (1- depth)))
         (parent (subseq path 0 (1- depth)))
         (count (%document-child-count-at document parent)))
    (when (< (1+ last-index) count)
      (let ((sibling (concatenate 'vector parent (vector (1+ last-index)))))
        (or (%document-first-leaf-position document sibling)
            (doc:make-document-position-path sibling 0))))))

(defun %document-text-position-p (document position)
  "POSITION 是否落在 TEXT-RUN 上。"
  (let ((node (doc:document-node-at-path
               document (doc:document-position-path position))))
    (and node (eq (doc:node-kind node) :text))))

(defun %document-text-end-before-break (document break-position)
  "断点前的文字末尾位置；紧挨着的不是文字就给 NIL。"
  (let* ((path (doc:document-position-path break-position))
         (previous
           (if (= (length path) 1)
               (%document-position-before-top
                document (doc:document-position-index break-position))
               (%document-surface-move-path-position
                document break-position :left))))
    (when (and previous (%document-text-position-p document previous))
      previous)))

(defun %document-text-start-after-break (document break-position)
  "断点后第一段文字的起点；没有（块尾）给 NIL。"
  (let* ((path (doc:document-position-path break-position))
         (after (%document-position-after-path document path)))
    (cond
      ((null after)
       (and (= (length path) 1) (doc:document-end-position document)))
      ((%document-text-position-p document after) after)
      (t nil))))

(defun document-surface-backspace-range (document position)
  "Backspace 在 POSITION 应删的 range；文档/块开头没有可删的给 NIL。

规则只有一条：范围的两个端点都必须落在 TEXT-RUN 上（树后端的块编辑要求）。
普通位置取「前一个文字位置」到光标；LINE-BREAK 取「断点前文字末尾」到
「断点后文字起点」，于是删掉的是断点本身，两行拼起来。扁平和块内路径都走这里，
命令层不再自己判 `:line-break` 或块内分支。
"
  (let* ((path (doc:document-position-path position))
         (offset (doc:document-position-offset position))
         (node (doc:document-node-at-path document path)))
    (cond
      ((and node (eq (doc:node-kind node) :line-break) (zerop offset))
       (let ((start (%document-text-end-before-break document position))
             (end (%document-text-start-after-break document position)))
         (when (and start end (doc:position< start end))
           (doc:make-document-range start end))))
      (t
       (let ((previous (%document-surface-move-left document position)))
         (when previous
           (let ((previous-node
                   (doc:document-node-at-path
                    document (doc:document-position-path previous))))
             (when (and previous-node
                        (eq (doc:node-kind previous-node) :line-break))
               (setf previous
                     (%document-text-end-before-break document previous))))
         (when (and previous (%document-text-position-p document previous)
                    (doc:position< previous position))
           (doc:make-document-range previous position))))))))

(defun document-caret-description (document position)
  "光标的可诊断描述：路径、偏移、节点种类；没有 document/position 给 NIL。"
  (when (and document position)
    (let* ((path (doc:document-position-path position))
           (node (doc:document-node-at-path document path))
           (kind (and node (doc:node-kind node))))
      (format nil "~{~d~^.~}:~d ~(~a~)"
              (coerce path 'list)
              (doc:document-position-offset position)
              (or kind :none)))))

(defun document-surface-delete-range-after (document position)
  "Delete 在 POSITION 应删的 range；文档/块末尾没有可删的给 NIL。

与退格对称：端点必须落在 TEXT-RUN 上。文字内删下一个字符；行末/断点删到
下一段文字的起点（于是删掉的是断点）；下一个节点是块/对象时不在文本层猜。
"
  (let* ((path (doc:document-position-path position))
         (offset (doc:document-position-offset position))
         (node (doc:document-node-at-path document path)))
    (cond
      ((and node (eq (doc:node-kind node) :line-break) (zerop offset))
       (let ((start (%document-text-end-before-break document position))
             (end (%document-text-start-after-break document position)))
         (when (and start end (doc:position< start end))
           (doc:make-document-range start end))))
      ((and node (eq (doc:node-kind node) :text)
            (< offset (length (doc:node-text node))))
       (doc:make-document-range
        position
        (doc:make-document-position-path path (1+ offset))))
      (t
       (let ((next (%document-surface-move-right document position)))
         (when (doc:position< position next)
           (let ((next-node
                   (doc:document-node-at-path
                    document (doc:document-position-path next))))
             (cond
               ((and next-node (eq (doc:node-kind next-node) :line-break))
                (let ((end (%document-text-start-after-break document next)))
                  (when (and end (doc:position< position end))
                    (doc:make-document-range position end))))
               ((and next-node (eq (doc:node-kind next-node) :text))
                (doc:make-document-range position next))
               (t nil)))))))))
