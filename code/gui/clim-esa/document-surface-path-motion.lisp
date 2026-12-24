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
