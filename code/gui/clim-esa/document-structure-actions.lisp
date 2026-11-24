;;; 结构化文本命令：标题升降、列表缩进、块移动、代码语言、link-open。
;;;
;;; 命令层只认 document 节点与块属性，不认格式；Markdown 的 codec 在写盘时按
;;; `:ATTRIBUTES-EDITED` / `:EDITED` 重建被改过的块（见 eikonal.markdown/tree.lisp）。
;;; M-x 与右键 translator 调同一条用户命令；`M-<方向键>` 只是先取光标所在块，再调同一条
;;; 命令函数。
(cl:in-package #:eikonal.editor.base)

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
  (loop for index below (eikonal.document:document-node-count document)
        when (eq node (eikonal.document:document-node-at document index))
          return index))

(defun replace-top-level-block (document index new-block)
  "把 DOCUMENT 顶层第 INDEX 个节点换成 NEW-BLOCK，返回 NEW-BLOCK。"
  (eikonal.document:document-replace
   document
   (eikonal.document:make-document-range
    (eikonal.document:make-document-position index 0)
    (eikonal.document:make-document-position (1+ index) 0))
   (list new-block))
  new-block)

(defun mark-block-attributes-edited (attributes)
  "标一块的「属性改过」：Markdown 同步时纯文本没变也要重建源码。"
  (plist-set-key attributes :attributes-edited t))

(defun block-with-attributes (block attributes)
  "克隆 BLOCK，换成 ATTRIBUTES，并保证子节点列表原样。"
  (eikonal.document:make-block (eikonal.document:node-block-kind block)
                                (eikonal.document:node-children block)
                                :attributes attributes))

(defun block-at-caret (&optional (session nil))
  "光标所在顶层块；不在块里给 NIL。

先查节点数再取节点：空文档上 `(0,0)` 是合法位置，但 `DOCUMENT-NODE-AT` 会越界。"
  (let* ((session (or session
                      (nth-value 2 (%document-editor-session-and-pane))))
         (document (and session (base:session-document session)))
         (caret (and session
                     (base:view-state-caret (base:session-view-state session))))
         (path (and caret (eikonal.document:document-position-path caret)))
         (index (and path (plusp (length path)) (aref path 0))))
    (and document index
         (< index (eikonal.document:document-node-count document))
         (let ((node (eikonal.document:document-node-at document index)))
           (and (eq (eikonal.document:node-kind node) :block) node)))))

(defun refresh-after-structure-edit (pane)
  (when pane
    (with-noted-errors () (document-surface-refresh pane))))

(defun structure-edit-target ()
  "命令执行时的 (values FRAME PANE SESSION)；没有编辑 session 时报错。"
  (multiple-value-bind (frame pane session)
      (%document-editor-session-and-pane)
    (unless session
      (error "当前没有编辑中的文档。"))
    (values frame pane session)))

;;; ---------------------------------------------------------------------------
;;; 标题：promote / demote / set-level
;;; ---------------------------------------------------------------------------

(defun heading-level (block)
  "标题块的级别（1–6）；坏值退回 1。"
  (let ((level (getf (eikonal.document:node-attributes block) :level)))
    (if (and (integerp level) (<= 1 level 6)) level 1)))

(defun heading-with-level (block level)
  "克隆标题 BLOCK，把块与子 text-run 的级别都设成 LEVEL（1–6）。"
  (let* ((level (max 1 (min 6 level)))
         (attributes (mark-block-attributes-edited
                      (plist-set-key (eikonal.document:node-attributes block)
                                     :level level)))
         (children
           (mapcar (lambda (child)
                     (if (eq (eikonal.document:node-kind child) :text)
                         (eikonal.document:node-with-attributes
                          child
                          (plist-set-key (eikonal.document:node-attributes child)
                                         :heading-level level))
                         child))
                   (eikonal.document:node-children block))))
    (eikonal.document:make-block :heading children :attributes attributes)))

(defun change-heading-level (block delta &optional absolute)
  "把 BLOCK 的级别改到 ABSOLUTE，或加上 DELTA；替换进文档并返回新块。"
  (multiple-value-bind (frame pane session) (structure-edit-target)
    (declare (ignore frame))
    (let* ((document (base:session-document session))
           (index (top-level-block-index document block)))
      (unless index
        (error "这个标题不在文档顶层；先选父块。"))
      (let* ((old-level (heading-level block))
             (new-level (if absolute absolute (+ old-level delta))))
        (when (= old-level (max 1 (min 6 new-level)))
          (mini:display-message "标题已经是 ~d 级。" old-level)
          (return-from change-heading-level block))
        (let ((new-block (heading-with-level block new-level)))
          (replace-top-level-block document index new-block)
          (refresh-after-structure-edit pane)
          (mini:display-message "标题级别 ~d → ~d。"
                                old-level (heading-level new-block))
          new-block)))))

(define-user-command (heading-promote :name "Promote heading"
                       :command-table global-table
                       :safety :write :approval :never :undo-group t
                       :agent-callable :yes)
    ((heading 'heading :prompt "单击一个标题"))
  "标题升一级（1 级最小）。"
  (change-heading-level heading -1))

(define-user-command (heading-demote :name "Demote heading"
                       :command-table global-table
                       :safety :write :approval :never :undo-group t
                       :agent-callable :yes)
    ((heading 'heading :prompt "单击一个标题"))
  "标题降一级（6 级最大）。"
  (change-heading-level heading 1))

(define-user-command (heading-set-level :name "Set heading level"
                       :command-table global-table
                       :safety :write :approval :never :undo-group t
                       :agent-callable :yes)
    ((heading 'heading :prompt "单击一个标题")
     (level 'integer :prompt "标题级别 1–6"))
  "把标题设成指定级别。"
  (change-heading-level heading 0 (max 1 (min 6 level))))

;;; ---------------------------------------------------------------------------
;;; 列表项缩进
;;; ---------------------------------------------------------------------------

(defparameter +list-indent-step+ 2
  "列表缩进一步的列数；与 Markdown 源码里的两格缩进一致。")

(defun list-item-indent-value (item)
  (or (getf (eikonal.document:node-attributes item) :indent) 0))

(defun list-item-with-indent (item new-indent)
  "克隆列表项 ITEM，把 :INDENT 设成 NEW-INDENT（非负）。"
  (let* ((new-indent (max 0 new-indent))
         (attributes (mark-block-attributes-edited
                      (plist-set-key (eikonal.document:node-attributes item)
                                     :indent new-indent))))
    (block-with-attributes item attributes)))

(defun change-list-item-indent (item delta)
  "把列表项 ITEM 的缩进加 DELTA；替换进文档并返回新块。"
  (multiple-value-bind (frame pane session) (structure-edit-target)
    (declare (ignore frame))
    (let* ((document (base:session-document session))
           (index (top-level-block-index document item)))
      (unless index
        (error "这个列表项不在文档顶层；先选父块。"))
      (let* ((old (list-item-indent-value item))
             (new (max 0 (+ old delta)))
             (new-block (list-item-with-indent item new)))
        (replace-top-level-block document index new-block)
        (refresh-after-structure-edit pane)
        (mini:display-message "列表缩进 ~d → ~d。" old new)
        new-block))))

(define-user-command (list-indent :name "Indent list item"
                       :command-table global-table
                       :safety :write :approval :never :undo-group t
                       :agent-callable :yes)
    ((item 'list-item :prompt "单击一个列表项"))
  "列表项缩进一级。"
  (change-list-item-indent item +list-indent-step+))

(define-user-command (list-outdent :name "Outdent list item"
                       :command-table global-table
                       :safety :write :approval :never :undo-group t
                       :agent-callable :yes)
    ((item 'list-item :prompt "单击一个列表项"))
  "列表项缩出一级（0 最小）。"
  (change-list-item-indent item (- +list-indent-step+)))

;;; ---------------------------------------------------------------------------
;;; 块移动：与相邻顶层块交换，保留中间的空行/换行节点
;;; ---------------------------------------------------------------------------

(defun adjacent-top-level-block-index (document index direction)
  "INDEX 的块在 DIRECTION（:UP/:DOWN）方向上对应的顶层块下标；没有给 NIL。

中间只允许 line-break（空行）节点；夹着正文/其他节点时不移动，避免把块搬到
不相关段落的两侧。"
  (let* ((count (eikonal.document:document-node-count document))
         (step (if (eq direction :up) -1 1)))
    (loop for candidate = (+ index step) then (+ candidate step)
          while (<= 0 candidate (1- count))
          for node = (eikonal.document:document-node-at document candidate)
          do (cond
               ((eq (eikonal.document:node-kind node) :block)
                (return candidate))
               ((eq (eikonal.document:node-kind node) :line-break)
                nil)
               (t (return nil))))))

(defun move-block-in-document (document block direction)
  "把 DOCUMENT 顶层 BLOCK 与 DIRECTION 方向相邻块交换；返回新下标。"
  (let ((index (top-level-block-index document block)))
    (unless index
      (error "只移动顶层块；这个块在别的块里。"))
    (let ((other (adjacent-top-level-block-index document index direction)))
      (unless other
        (error "这个方向没有可交换的顶层块。"))
      (let* ((nodes (coerce (eikonal.document:document-nodes document) 'vector))
             (copy (copy-seq nodes))
             (lo (min index other))
             (hi (max index other))
             (node-a (aref nodes index))
             (node-b (aref nodes other))
             ;; 交换的是**源码区间**，不是节点内容：序列化按区间写原文，只换节点对象
             ;; 不会改变字节顺序。B 内容放到 A 原来的区间，A 内容放到 B 原来的区间；
             ;; 两块都标 :ATTRIBUTES-EDITED，让 Markdown 按当前内容重建。
             (attrs-a (eikonal.document:node-attributes node-a))
             (attrs-b (eikonal.document:node-attributes node-b))
             (b-at-a (block-with-attributes
                      node-b
                      (mark-block-attributes-edited
                       (plist-set-key
                        (plist-set-key attrs-b
                                       :source-start (getf attrs-a :source-start))
                        :source-end (getf attrs-a :source-end)))))
             (a-at-b (block-with-attributes
                      node-a
                      (mark-block-attributes-edited
                       (plist-set-key
                        (plist-set-key attrs-a
                                       :source-start (getf attrs-b :source-start))
                        :source-end (getf attrs-b :source-end))))))
        (setf (aref copy index) b-at-a
              (aref copy other) a-at-b)
        (eikonal.document:document-replace
         document
         (eikonal.document:make-document-range
          (eikonal.document:make-document-position lo 0)
          (eikonal.document:make-document-position (1+ hi) 0))
         (coerce (subseq copy lo (1+ hi)) 'list))
        other))))

(defun move-top-level-block (block direction)
  "把顶层 BLOCK 与 DIRECTION 方向相邻的块交换；返回新位置下标。"
  (multiple-value-bind (frame pane session) (structure-edit-target)
    (declare (ignore frame))
    (let* ((document (base:session-document session))
           (new-index (move-block-in-document document block direction)))
      (refresh-after-structure-edit pane)
      (mini:display-message "块已~a移。" (if (eq direction :up) "上" "下"))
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

(defun code-block-with-language (block language)
  "克隆代码块 BLOCK，把语言设成 LANGUAGE（空串表示清除）。"
  (let* ((attributes (eikonal.document:node-attributes block))
         (language (string-trim '(#\Space #\Tab #\Return #\Newline) (or language "")))
         (attributes (mark-block-attributes-edited
                      (if (zerop (length language))
                          (plist-without-key
                           (plist-without-key attributes :language) :code-language)
                          (plist-set-key
                           (plist-set-key attributes :language language)
                           :code-language language)))))
    (block-with-attributes block attributes)))

(defun change-code-block-language (block language)
  (multiple-value-bind (frame pane session) (structure-edit-target)
    (declare (ignore frame))
    (let* ((document (base:session-document session))
           (index (top-level-block-index document block)))
      (unless index
        (error "这个代码块不在文档顶层；先选父块。"))
      (let* ((old (getf (eikonal.document:node-attributes block) :language))
             (new-block (code-block-with-language block language))
             (new (getf (eikonal.document:node-attributes new-block) :language)))
        (replace-top-level-block document index new-block)
        (refresh-after-structure-edit pane)
        (mini:display-message "代码语言 ~a → ~a。"
                              (or old "（无）") (or new "（无）"))
        new-block))))

(define-user-command (code-set-language :name "Set code block language"
                       :command-table global-table
                       :safety :write :approval :never :undo-group t
                       :agent-callable :yes)
    ((block 'code-block :prompt "单击一个代码块")
     (language 'string :prompt "语言（空串清除）"))
  "设置代码块语言；空串表示清除。"
  (change-code-block-language block language))

(define-user-command (code-clear-language :name "Clear code block language"
                       :command-table global-table
                       :safety :write :approval :never :undo-group t
                       :agent-callable :yes)
    ((block 'code-block :prompt "单击一个代码块"))
  "清除代码块语言。"
  (change-code-block-language block ""))

;;; ---------------------------------------------------------------------------
;;; link-open
;;; ---------------------------------------------------------------------------

(defun link-target-of-node (node)
  "文本 run 的 :LINK 或行内对象的链接目标；不是链接给 NIL。"
  (case (eikonal.document:node-kind node)
    (:text (getf (eikonal.document:node-attributes node) :link))
    (:inline-object
     (let ((object (eikonal.document:node-object node)))
       (or (eikonal.document:document-object-link-target object)
           (and (eq :link (eikonal.document:document-object-kind object))
                object))))
    (t nil)))

(define-user-command (link-open :name "Open link"
                       :command-table global-table
                       :safety :read :approval :never :agent-callable :yes)
    ((link 'link :prompt "单击一个链接"))
  "打开（或复制）链接目标。"
  (let ((target (link-target-of-node link)))
    (unless target
      (error "这个节点没有链接目标。"))
    (open-link target)
    (mini:display-message "链接：~a" target)))

;;; 右键一个链接 → link-open；与 M-x 同一条命令。
(eikonal.clim:define-presentation-to-command-translator
    document-link->link-open
    (eikonal.presentation.types:link link-open global-table
     :gesture :menu :priority 1)
    (handle)
  "右键一个链接：打开它。"
  (list (presentation-argument-value handle 'link)))

;;; ---------------------------------------------------------------------------
;;; 键位：光标所在块上工作
;;; ---------------------------------------------------------------------------

(define-internal-command (com-structure-left
                          :name "Structure left (promote/outdent)"
                          :command-table document-surface-table)
    ()
  "M-<left>：标题升一级；列表项缩出一级；其他块报消息。"
  (let ((block (block-at-caret)))
    (cond ((null block) (mini:display-message "光标不在结构块里。"))
          ((eq (eikonal.document:node-block-kind block) :heading)
           (heading-promote block))
          ((eq (eikonal.document:node-block-kind block) :list-item)
           (list-outdent block))
          (t (mini:display-message "这个块没有「左」动作。")))))

(define-internal-command (com-structure-right
                          :name "Structure right (demote/indent)"
                          :command-table document-surface-table)
    ()
  "M-<right>：标题降一级；列表项缩进一级；其他块报消息。"
  (let ((block (block-at-caret)))
    (cond ((null block) (mini:display-message "光标不在结构块里。"))
          ((eq (eikonal.document:node-block-kind block) :heading)
           (heading-demote block))
          ((eq (eikonal.document:node-block-kind block) :list-item)
           (list-indent block))
          (t (mini:display-message "这个块没有「右」动作。")))))

(define-internal-command (com-structure-move-up
                          :name "Move block up at point"
                          :command-table document-surface-table)
    ()
  (let ((block (block-at-caret)))
    (if block (block-move-up block) (mini:display-message "光标不在块里。"))))

(define-internal-command (com-structure-move-down
                          :name "Move block down at point"
                          :command-table document-surface-table)
    ()
  (let ((block (block-at-caret)))
    (if block (block-move-down block) (mini:display-message "光标不在块里。"))))

(bind-key 'document-surface-table '((:left :meta)) 'com-structure-left)
(bind-key 'document-surface-table '((:right :meta)) 'com-structure-right)
(bind-key 'document-surface-table '((:up :meta)) 'com-structure-move-up)
(bind-key 'document-surface-table '((:down :meta)) 'com-structure-move-down)
