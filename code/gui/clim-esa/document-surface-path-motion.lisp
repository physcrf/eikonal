;;; 树路径位置的光标移动（GB1）：块内左右邻居与块边界进出。
(cl:in-package #:eikonal.editor.surface)

;;; 块边界的左右邻居：块不是原子，进块落在第一折，出块/往前落在最后一折。
;;;
;;; `%DOCUMENT-SURFACE-MOVE-RIGHT` / `-LEFT` 只回答 `(index offset)`，表达不了
;;; 块内路径；所以这里在文档层找「第一个/最后一个文字叶」，再由 character 单位
;;; 用 path 位置写 caret。

(defun document-surface-backspace-range (document position)
  "Backspace 在 POSITION 应删的 range；没有可删的（文档/块开头、跨容器）给 NIL。

CM3 T4：范围就是 `[GAP-PREV(POSITION), POSITION)`；两个端点必须在同一个容器。
跨容器（块首/块尾、块边界）是结构命令，不在文本编辑里猜，所以返回 NIL。
端点可以是对象/换行/块边界：删对象、删换行都从同一条缝隙规则来。
"
  (let ((start (eikonal.document:document-gap-prev document position)))
    (when (and start
               (eikonal.document:position< start position)
               (eikonal.document:document-position-same-container-p start position))
      (doc:make-document-range start position))))

(defun document-surface-backspace-block-range (document position)
  "Backspace 在 POSITION 该删的**整个顶层块**；只有「空标题块首」这一种，其余给 NIL。

  标题文字删空之后光标只剩块首一个位置（生成编号不是文档字符，退格没有字符可删），
  用户 2026-12-24：「光标在 sec1 的 1 后面，按 backspace 的时候，应该删除 sec 块。
  同时后面的 1.1 应该从 subsec 升级成 sec」。所以引号里的这一退格是结构命令：删掉
  空标题块本身，后面更深的标题由树 codec 自动上提一级
  （`%TREE-PROMOTE-HEADINGS-AFTER-DELETE`，编号由编号层重新推导）。

  紧跟其后的空行节点（零长度 text-run，块与块之间的空白行）一起删：只删块会把那一行
  留在文档开头，光标落在空行上，看着像「光标跑到标题上面去了」。段落首等其它块首
  仍给 NIL（那是文本编辑的边界，不在这里猜）。
  "
  (let* ((path (doc:document-position-path position))
         (index (and (plusp (length path)) (aref path 0)))
         (count (doc:document-node-count document))
         (node (and index (< index count) (doc:document-node-at document index)))
         (next (and index (< (1+ index) count)
                    (doc:document-node-at document (1+ index)))))
    (when (and node
               (eq (doc:node-kind node) :block)
               (eq (doc:node-block-kind node) :heading)
               (zerop (length (doc:node-plain-text node))))
      (let ((end (if (and next
                          (or (eq (doc:node-kind next) :line-break)
                              (and (eq (doc:node-kind next) :text)
                                   (zerop (length (doc:node-text next))))))
                     (+ index 2)
                     (1+ index))))
        (doc:make-document-range
         (doc:document-position-from-path document (vector index) 0)
         (doc:document-position-from-path document (vector end) 0))))))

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
  "Delete 在 POSITION 应删的 range；没有可删的（文档/块末尾、跨容器）给 NIL。

与退格对称：`[POSITION, GAP-NEXT(POSITION))`，同一容器；对象/换行/块边界都算
原子，Delete 在对象位置删掉的就是这个对象。
"
  (let ((end (eikonal.document:document-gap-next document position)))
    (when (and end
               (eikonal.document:position< position end)
               (eikonal.document:document-position-same-container-p position end))
      (doc:make-document-range position end))))

;;; ------------------------------------------------
;;; 列表项（`:list-item` 块）的结构编辑（用户 2026-12-25）：
;;; 项内回车把光标后的内容拆成新的列表项；项首退格取消当前项（并入上一项，
;;; 没有上一项时把内容提成正文顶层节点）。

(defun %list-item-block-p (node)
  "NODE 是不是一个 `:list-item` 块。"
  (and node
       (eq (doc:node-kind node) :block)
       (eq (doc:node-block-kind node) :list-item)))

(defun %block-start-position (document index)
  "顶层第 INDEX 个节点之前的缝隙位置（整块 range 的端点）。"
  (doc:document-position-from-path document (vector index) 0))

(defun %block-around-position (document position)
  "POSITION 所在顶层块：返回 (values INDEX NODE CHILDREN-LIST)；不在块里给 NIL。"
  (let ((path (doc:document-position-path position)))
    (when (plusp (length path))
      (let ((index (aref path 0)))
        (when (< index (doc:document-node-count document))
          (let ((node (doc:document-node-at document index)))
            (when (and node (eq (doc:node-kind node) :block))
              (values index node (coerce (doc:node-children node) 'list)))))))))

(defun document-surface-list-item-split (document position)
  "Enter 在列表项内的结构编辑：把 POSITION 所在的 `:list-item` 拆成两项。

  返回 `(RANGE NODES CARET-AFTER)'：RANGE 覆盖原来的整块，NODES 是光标前/后的两个
  `:list-item`，CARET-AFTER 落在新项开头。光标不在 `:list-item` 块内给 NIL（仍按
  普通换行处理）。"
  (multiple-value-bind (index node children)
      (%block-around-position document position)
    (when (and node
               (%list-item-block-p node)
               (> (length (doc:document-position-path position)) 1))
      (let* ((path (doc:document-position-path position))
             (slot (aref path 1))
             (offset (doc:document-position-offset position))
             (count (length children))
             (cut (min slot count))
             (head (subseq children 0 cut))
             (tail (subseq children cut))
              (child (and (< cut count) (nth cut children))))
        ;; 光标落在文字 run 中间：这一个 run 按 offset 切成前后两段。
        (when (and child (eq (doc:node-kind child) :text))
          (let* ((text (doc:node-text child))
                 (at (max 0 (min offset (length text))))
                 (before (subseq text 0 at))
                 (after (subseq text at)))
            (setf head (if (plusp (length before))
                           (append head (list (doc:make-text-run before)))
                           head)
                  tail (if (plusp (length after))
                           (cons (doc:make-text-run after) (cdr tail))
                           (cdr tail)))))
        (let* ((attributes (doc:node-attributes node))
               (head-block (doc:make-block :list-item head :attributes attributes))
               (tail-block (doc:make-block :list-item tail :attributes attributes))
               (range (doc:make-document-range (%block-start-position document index)
                                               (%block-start-position document (1+ index))))
               (caret-after (if tail
                                (doc:document-position-from-path
                                 document (vector (1+ index) 0) 0)
                                (%block-start-position document (1+ index)))))
          (list range (list head-block tail-block) caret-after))))))

(defun %list-item-start-p (position)
  "POSITION 是不是块内容的开头（块首缝隙，或第 0 个子节点偏移 0）。"
  (let ((path (doc:document-position-path position)))
    (and (zerop (doc:document-position-offset position))
         (or (= (length path) 1)
             (and (= (length path) 2) (zerop (aref path 1)))))))

(defun document-surface-list-item-merge (document position)
  "Backspace 在列表项开头的结构编辑：取消 POSITION 所在的 `:list-item`。

  上一顶层节点也是 `:list-item` 时并入上一项（相邻文字 run 合成一条）；否则内容
  原样提成正文顶层节点。返回 `(RANGE NODES CARET-AFTER)'，不在项首给 NIL。"
  (multiple-value-bind (index node children)
      (%block-around-position document position)
    (when (and node
               (%list-item-block-p node)
               (%list-item-start-p position))
      (let* ((items (coerce children 'list))
             (prev-index (1- index))
             (prev (and (plusp index) (doc:document-node-at document prev-index))))
        (if (and prev (%list-item-block-p prev))
            (let* ((prev-children (coerce (doc:node-children prev) 'list))
                   (prev-last (car (last prev-children)))
                   (item-first (car items))
                   (join-p (and prev-last item-first
                                (eq (doc:node-kind prev-last) :text)
                                (eq (doc:node-kind item-first) :text)))
                   (join-offset (and join-p (length (doc:node-text prev-last))))
                   (merged-children
                     (if join-p
                         (append (butlast prev-children)
                                 (list (doc:make-text-run
                                        (concatenate 'string
                                                     (doc:node-text prev-last)
                                                     (doc:node-text item-first))))
                                 (cdr items))
                         (append prev-children items)))
                   (merged (doc:make-block :list-item merged-children
                                           :attributes (doc:node-attributes prev)))
                   (caret-after
                     (cond
                       (join-p
                        (doc:document-position-from-path
                         document (vector prev-index (1- (length prev-children)))
                         join-offset))
                       ((plusp (length prev-children))
                        (let* ((last (car (last prev-children)))
                               (offset (if (eq (doc:node-kind last) :text)
                                           (length (doc:node-text last))
                                           0)))
                          (doc:document-position-from-path
                           document (vector prev-index (1- (length prev-children)))
                           offset)))
                       ((plusp (length merged-children))
                        (doc:document-position-from-path document (vector prev-index 0) 0))
                       (t (%block-start-position document prev-index)))))
              (list (doc:make-document-range (%block-start-position document prev-index)
                                             (%block-start-position document (1+ index)))
                    (list merged)
                    caret-after))
            (let ((caret-after (if items
                                   (doc:document-position-from-path
                                    document (vector index 0) 0)
                                   (%block-start-position document index))))
              (list (doc:make-document-range (%block-start-position document index)
                                             (%block-start-position document (1+ index)))
                    items
                    caret-after)))))))
