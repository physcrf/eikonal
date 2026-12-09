;;; 树路径位置的光标移动（GB1）：块内左右邻居与块边界进出。
(cl:in-package #:eikonal.editor.surface)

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

(defun %document-child-count-at (document parent-path)
  "PARENT-PATH（空向量=根）下的子节点数；找不到给 0。"
  (if (zerop (length parent-path))
      (doc:document-node-count document)
      (let ((parent (doc:document-node-at-path document parent-path)))
        (if (and parent (eq (doc:node-kind parent) :block))
            (length (doc:node-children parent))
            0))))

;;; RF1.6：CURSOR 的左右邻居按 PREFIX 逐层找，**先看同一父容器里的兄弟**，
;;; 一路向上到最外层才回顶层相邻节点。原实现从块内第一折直接跳顶层，嵌套块会
;;; 跳过中间层的兄弟（CM1 的「端点都在 text-run 不等于在同一顶层容器」）。
(defun %document-previous-sibling-position (document path)
  "PATH 左侧最近的可编辑兄弟位置；同一父容器内逐层向外找，没有给 NIL。"
  (loop for depth downfrom (length path) above 1
        for child-index = (aref path (1- depth))
        when (plusp child-index)
          do (let* ((prefix (subseq path 0 (1- depth)))
                    (sibling (concatenate 'vector prefix
                                          (vector (1- child-index)))))
               (return (or (%document-last-leaf-position document sibling)
                           (doc:make-document-position-path sibling 0))))))

(defun %document-next-sibling-position (document path)
  "PATH 右侧最近的可编辑兄弟位置；同一父容器内逐层向外找，没有给 NIL。"
  (loop for depth downfrom (length path) above 1
        for child-index = (aref path (1- depth))
        for prefix = (subseq path 0 (1- depth))
        when (< (1+ child-index) (%document-child-count-at document prefix))
          do (let ((sibling (concatenate 'vector prefix
                                         (vector (1+ child-index)))))
               (return (or (%document-first-leaf-position document sibling)
                           (doc:make-document-position-path sibling 0))))))

(defun %document-same-top-p (left right)
  "两个位置是否落在同一个顶层容器里（`%TREE-BLOCK-EDIT` 的要求）。"
  (and left right
       (= (aref (doc:document-position-path left) 0)
          (aref (doc:document-position-path right) 0))))

(defun %document-range-editable-p (start end)
  "START/END 之间的 range 能否交给树后端的删除路径。

两个**扁平**位置（路径一层）走 SIMPLE-DOCUMENT 的整节点删除，跨顶层也合法
（顶层 line-break 就是这么删的）；只要有一个端点在块内（路径多于一层），就必须
和另一个端点同顶层容器，否则 `%TREE-BLOCK-EDIT` 会报「跨块编辑未支持」。
"
  (and start end
       (let ((start-nested
               (plusp (1- (length (doc:document-position-path start)))))
             (end-nested
               (plusp (1- (length (doc:document-position-path end))))))
         (cond ((and start-nested end-nested)
                (%document-same-top-p start end))
               ((or start-nested end-nested) nil)
               (t t)))))

(defun %document-surface-move-path-position (document caret direction)
"块内光标（路径多于一层）的左/右邻居；逐层找同一父容器里的兄弟，
到最外层才回到顶层相邻节点。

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
           (t (or (%document-previous-sibling-position document path)
                  (and (plusp top)
                       (%document-position-before-top document top))
                  caret))))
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
             (t (or (%document-next-sibling-position document path)
                    (doc:make-document-position (1+ top) 0))))))
        (t caret)))))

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
  "断点前的文字末尾位置；紧挨着的不是文字就给 NIL。

顶层断点只认**同一层**的前一个节点：前一个块要落到它最后一折才能取位置，但那是
另一个容器，不能和断点后的顶层文字拼成跨容器 range（RF1.6 的边界，2026-12-09 补）。
块内断点仍用同父兄弟，路径深度自然一致。"
  (let* ((path (doc:document-position-path break-position))
         (previous
           (if (= (length path) 1)
               (%document-position-before-top
                document (doc:document-position-index break-position))
               (%document-surface-move-path-position
                document break-position :left))))
    (when (and previous
               (%document-text-position-p document previous)
               (or (> (length path) 1)
                   (= (length (doc:document-position-path previous)) 1)))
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

(defun %document-flat-line-break-range (document position)
  "POSITION 那个顶层 LINE-BREAK 节点自己的 range（整节点删除）。

空行专用：两行之间夹着空行时，第二个断点前后都不是文字，「端点在 TEXT-RUN 上」
的规则一条也给不出，用户在空行行首按退格只看到「光标已在文档或块开头」
（2026-12-08 报）。一层路径的整节点删除在 SIMPLE-DOCUMENT 上是合法的
（见 %DOCUMENT-RANGE-EDITABLE-P），所以这里按节点删；块内断点不在这里猜边界
（长度不是一层就给 NIL），末尾那个断点删到 END-POSITION。"
  (let ((path (doc:document-position-path position)))
    (when (= (length path) 1)
      (let* ((index (aref path 0))
             (start (doc:make-document-position index 0))
             (end (if (< (1+ index) (doc:document-node-count document))
                      (doc:make-document-position (1+ index) 0)
                      (doc:document-end-position document))))
        (when (and (doc:position< start end)
                   (%document-range-editable-p start end))
          (doc:make-document-range start end))))))

(defun %document-flat-line-break-range-after (document position)
  "Delete 的 range：删掉紧挨着 POSITION 的那个顶层 LINE-BREAK 节点，只这一个。

端点是「光标 → 断点后面那个节点的起点」。不能用「下一段文字的起点」：空行连着
空行时那个起点会跳过好几个断点，一次 Delete 吃掉两个换行（两行正文之间夹一个
空行时，行末 Delete 会把文末那个换行也一起吃掉）。不是一层路径就给 NIL —— 块内
跨容器的删除不在这里猜，交给 %DOCUMENT-TEXT-START-AFTER-BREAK 的老规则。"
  (let ((path (doc:document-position-path position)))
    (when (= (length path) 1)
      (let* ((break-index (1+ (aref path 0)))
             (node (and (< break-index (doc:document-node-count document))
                        (doc:document-node-at-path document (vector break-index)))))
        (when (and node (eq (doc:node-kind node) :line-break))
          (let ((node-range
                  (%document-flat-line-break-range
                   document (doc:make-document-position break-index 0))))
            (when (and node-range (doc:position< position
                                                 (doc:document-range-end node-range)))
              (doc:make-document-range position
                                       (doc:document-range-end node-range)))))))))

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
         (or (and start end (doc:position< start end)
                  (%document-range-editable-p start end)
                  (doc:make-document-range start end))
             ;; 空行：光标这个断点两边都不是文字（空行行首按退格），按节点删掉
             ;; 光标所在的断点；0 号节点是文档开头，退格不动它。
             (and (plusp (aref path 0))
                  (%document-flat-line-break-range document position)))))
      (t
       (let ((previous (eikonal.editor.surface:%document-surface-move-left document position)))
         (when previous
           (let ((previous-node
                   (doc:document-node-at-path
                    document (doc:document-position-path previous))))
             (when (and previous-node
                        (eq (doc:node-kind previous-node) :line-break))
               (setf previous
                     (%document-text-end-before-break document previous))))
         (when (and previous (%document-text-position-p document previous)
                    (doc:position< previous position)
                    ;; RF1.6：块内端点跨顶层容器不是可做的编辑，退格是 no-op，
                    ;; 不要把它交给 %TREE-BLOCK-EDIT 报「跨块编辑未支持」。
                    (%document-range-editable-p previous position))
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
         (or (and start end (doc:position< start end)
                  (%document-range-editable-p start end)
                  (doc:make-document-range start end))
             ;; 空行：Delete 落在断点上时删的也是这个断点节点自己（与退格对称）。
             (%document-flat-line-break-range document position))))
      ((and node (eq (doc:node-kind node) :text)
            (< offset (length (doc:node-text node))))
       (doc:make-document-range
        position
        (doc:make-document-position-path path (1+ offset))))
      (t
       (let ((next (eikonal.editor.surface:%document-surface-move-right document position)))
         (when (and next (doc:position< position next))
           (let ((next-node
                   (doc:document-node-at-path
                    document (doc:document-position-path next))))
             (cond
               ((and next-node (eq (doc:node-kind next-node) :line-break))
                (or ;; 扁平文档：删紧挨着光标的那个断点，一次只吃一个换行。
                    (%document-flat-line-break-range-after document position)
                    (let ((end (%document-text-start-after-break document next)))
                      (and end (doc:position< position end)
                           (%document-range-editable-p position end)
                           (doc:make-document-range position end)))))
               ((and next-node (eq (doc:node-kind next-node) :text)
                     (%document-range-editable-p position next))
                (doc:make-document-range position next))
               (t nil)))))))))
