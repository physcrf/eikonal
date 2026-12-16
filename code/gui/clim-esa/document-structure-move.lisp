;;; 块移动（GB1：从 DOCUMENT-STRUCTURE-ACTIONS.LISP 拆出）。
(cl:in-package #:eikonal.editor.surface)

(defun adjacent-top-level-block-index (document index direction)
  "INDEX 的块在 DIRECTION（:UP/:DOWN）方向上对应的顶层块下标；没有给 NIL。

中间只允许 line-break（空行）节点；夹着正文/其他节点时不移动，避免把块搬到
不相关段落的两侧。"
  (let* ((count (doc:document-node-count document))
         (step (if (eq direction :up) -1 1)))
    (loop for candidate = (+ index step) then (+ candidate step)
          while (<= 0 candidate (1- count))
          for node = (doc:document-node-at document candidate)
          do (cond
               ((eq (doc:node-kind node) :block)
                (return candidate))
               ((eq (doc:node-kind node) :line-break)
                nil)
               (t (return nil))))))

(defun move-block-in-document (document block direction)
  "把 DOCUMENT 顶层 BLOCK 与 DIRECTION 方向相邻块交换；返回新下标。"
  (let ((index (eikonal.editor.surface:top-level-block-index document block)))
    (unless index
      (error "只移动顶层块；这个块在别的块里。"))
    (let ((other (adjacent-top-level-block-index document index direction)))
      (unless other
        (error "这个方向没有可交换的顶层块。"))
      (let* ((nodes (coerce (doc:document-nodes document) 'vector))
             (copy (copy-seq nodes))
             (lo (min index other))
             (hi (max index other))
             (node-a (aref nodes index))
             (node-b (aref nodes other))
             ;; 交换的是**源码区间**，不是节点内容：序列化按区间写原文，只换节点对象
             ;; 不会改变字节顺序。B 内容放到 A 原来的区间，A 内容放到 B 原来的区间；
             ;; 两块都标 :ATTRIBUTES-EDITED，让 Markdown 按当前内容重建。
             (attrs-a (doc:node-attributes node-a))
             (attrs-b (doc:node-attributes node-b))
             (b-at-a (eikonal.editor.surface:block-with-attributes
                      node-b
                      (eikonal.editor.surface:mark-block-attributes-edited
                       (eikonal.editor.surface:plist-set-key
                        (eikonal.editor.surface:plist-set-key attrs-b
                                       :source-start (getf attrs-a :source-start))
                        :source-end (getf attrs-a :source-end)))))
             (a-at-b (eikonal.editor.surface:block-with-attributes
                      node-a
                      (eikonal.editor.surface:mark-block-attributes-edited
                       (eikonal.editor.surface:plist-set-key
                        (eikonal.editor.surface:plist-set-key attrs-a
                                       :source-start (getf attrs-b :source-start))
                        :source-end (getf attrs-b :source-end))))))
        (setf (aref copy index) b-at-a
              (aref copy other) a-at-b)
        (doc:document-replace
         document
         (doc:make-document-range
          (doc:make-document-position lo 0)
          (doc:make-document-position (1+ hi) 0))
         (coerce (subseq copy lo (1+ hi)) 'list))
        other))))

(defun move-top-level-block (block direction)
  "把顶层 BLOCK 与 DIRECTION 方向相邻的块交换；返回新位置下标。

走 session 事务并盖 session 章：`MOVE-BLOCK-IN-DOCUMENT` 的 `DOCUMENT-REPLACE`
本身会建文档事务，但不带 session 的撤销记录时 `undo` 看不到它（2026-12-12 的
reorder 任务实测：命令返回 OK，undo 两次顺序不变）。这里与其它结构命令的统一
写法对齐：一个事务、一个 session 撤销条目。
"
  (multiple-value-bind (frame pane session) (eikonal.editor.surface:structure-edit-target)
    (declare (ignore frame))
    ;; Structure commands are user commands in global-table; MOVE-BLOCK-IN-DOCUMENT
    ;; writes directly, so gate read-only/mode-editable here just like SESSION-EDIT.
    (base::ensure-document-editable session :insert-nodes)
    (let* ((document (base:session-document session))
           (new-index nil))
      (doc:with-document-transaction (document)
        (base::%stamp-session-transaction session document)
        (setf new-index (move-block-in-document document block direction))
        (base::%session-note-edit session (doc:make-document-position new-index 0)))
      (eikonal.editor.surface:refresh-after-structure-edit pane)
      (display-message "块已~a移。" (if (eq direction :up) "上" "下"))
      new-index)))

(define-user-command (block-move-up :name "Move block up"
                       :command-table global-table
                       :safety :write :approval :never :undo-group t
                       :agent-callable :yes)
    ((block 'block :prompt "单击一个块"))
  "把块与上方相邻顶层块交换。"
  (move-top-level-block block :up))

(define-user-command (block-move-down :name "Move block down"
                       :command-table global-table
                       :safety :write :approval :never :undo-group t
                       :agent-callable :yes)
    ((block 'block :prompt "单击一个块"))
  "把块与下方相邻顶层块交换。"
  (move-top-level-block block :down))

;;; ---------------------------------------------------------------------------
;;; 代码块语言
;;; ---------------------------------------------------------------------------
