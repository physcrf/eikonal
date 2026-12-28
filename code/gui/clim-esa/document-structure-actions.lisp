;;; 结构化文本命令：标题升降、列表缩进、块移动、代码语言、eikonal.editor.surface:link-open。
;;;
;;; 命令层只认 document 节点与块属性，不认格式；Markdown 的 codec 在写盘时按
;;; `:ATTRIBUTES-EDITED` / `:EDITED` 重建被改过的块（见 code/markdown/tree.lisp）。
;;; M-x 与右键 translator 调同一条用户命令；`M-<方向键>` 只是先取光标所在块，再调同一条
;;; 命令函数。
(cl:in-package #:eikonal.editor.surface)

;;; ---------------------------------------------------------------------------
;;; plist / 顶层块工具
;;; ---------------------------------------------------------------------------

(defun plist-without-key (plist key)
  "去掉 PLIST 里的 KEY 和它的值（`remove` 只删键会留下值，拼出畸形 plist）。"
  (loop for (name value) on plist by #'cddr
        unless (eq name key)
          append (list name value)))

(defun plist-set-key (plist key value)
  "PLIST 里 KEY 的值换成 VALUE；已有重复键只保留一个。"
  (list* key value (plist-without-key plist key)))

(defun top-level-block-index (document node)
  "NODE 在 DOCUMENT 顶层列表里的下标；不在顶层给 NIL。"
  (loop for index below (doc:document-node-count document)
        when (eq node (doc:document-node-at document index))
          return index))

(defun replace-top-level-block (document index new-block &optional session)
  "把 DOCUMENT 顶层第 INDEX 个节点换成 NEW-BLOCK，返回 NEW-BLOCK。

走 `DOCUMENT-SWAP-NODE`：块路径不变，块里的注解（`.eikon` 富文本
`:PRESENTATION`）不会被删除范围连带丢掉。

给了 SESSION 就按结构命令的统一写法开 session 事务、盖 session 章并记撤销位置；
否则只做 document 层交换（纯工具/测试用）。2026-12-12 的列表重排任务发现
`block-move-down` 没盖 session 章导致 undo 无效；同一写法的标题/列表缩进/代码语言
也走这里，一并修。
"
  (when session
    ;; Structure commands are user commands in global-table; they can be invoked
    ;; on a read-only page too.  Keep the same read-only/mode-editable gate as
    ;; SESSION-EDIT before swapping nodes directly.
    (base::ensure-document-editable session :insert-nodes))
  (if session
      (doc:with-document-transaction (document)
        (base::%stamp-session-transaction session document)
        (doc:document-swap-node document index new-block)
        (base::%session-note-edit session (doc:make-document-position index 0)))
      (doc:document-swap-node document index new-block))
  new-block)

(defun mark-block-attributes-edited (attributes)
  "标一块的「属性改过」：Markdown 同步时纯文本没变也要重建源码。"
  (plist-set-key attributes :attributes-edited t))

(defun block-with-attributes (block attributes)
  "克隆 BLOCK，换成 ATTRIBUTES，并保证子节点列表原样。"
  (doc:make-block (doc:node-block-kind block)
                                (doc:node-children block)
                                :attributes attributes))

(defun block-at-caret (&optional (session nil))
  "光标所在顶层块；不在块里给 NIL。

先查节点数再取节点：空文档上 `(0,0)` 是合法位置，但 `DOCUMENT-NODE-AT` 会越界。"
  (let* ((session (or session
                      (nth-value 2 (eikonal.editor.surface:%document-editor-session-and-pane))))
         (document (and session (base:session-document session)))
         (caret (and session
                     (base:view-state-caret (base:session-view-state session))))
         (path (and caret (doc:document-position-path caret)))
         (index (and path (plusp (length path)) (aref path 0))))
    (and document index
         (< index (doc:document-node-count document))
         (let ((node (doc:document-node-at document index)))
           (and (eq (doc:node-kind node) :block) node)))))

(defun refresh-after-structure-edit (pane)
  (when pane
    ;; 结构命令已经移动/改写了光标位置；呈现侧（软换行侧、goal、前缀）必须作废。
    (document-surface-clear-caret-presentation pane)
    (eikonal.editor.surface:document-surface-refresh pane)))

(defun structure-edit-target ()
  "命令执行时的 (values FRAME PANE SESSION)；没有编辑 session 时报错。"
  (multiple-value-bind (frame pane session)
      (eikonal.editor.surface:%document-editor-session-and-pane)
    (unless session
      (error "当前没有编辑中的文档。"))
    (values frame pane session)))

;;; ---------------------------------------------------------------------------
;;; 标题：promote / demote / set-level
;;; ---------------------------------------------------------------------------

(defun heading-level (block)
  "标题块的级别（1–6）；坏值退回 1。"
  (let ((level (getf (doc:node-attributes block) :level)))
    (if (and (integerp level) (<= 1 level 6)) level 1)))

(defun heading-with-level (block level)
  "克隆标题 BLOCK，把块与子 text-run 的级别都设成 LEVEL（1–6）。"
  (let* ((level (max 1 (min 6 level)))
         (attributes (mark-block-attributes-edited
                      (plist-set-key (doc:node-attributes block)
                                     :level level)))
         (children
           (mapcar (lambda (child)
                     (if (eq (doc:node-kind child) :text)
                         (doc:node-with-attributes
                          child
                          (plist-set-key (doc:node-attributes child)
                                         :heading-level level))
                         child))
                   (doc:node-children block))))
    (doc:make-block :heading children :attributes attributes)))
