;;; backend 分发、SESSION-EDIT 入口、codec 与撤销/重做。
;;; session/能力见 DOCUMENT-SESSION.LISP，tree 写路径见 DOCUMENT-SESSION-TREE.LISP。
(cl:in-package #:eikonal.base)

;;; ---------------------------------------------------------------------------
;;; backend 分发
;;; ---------------------------------------------------------------------------

(defgeneric backend-insert (backend document position nodes)
  (:documentation "Insert NODES at POSITION through BACKEND; answers the new position."))

(defmethod backend-insert ((backend buffer-session-backend) document position nodes)
  (doc:document-insert document position nodes))

(defmethod backend-insert ((backend tree-session-backend) document position nodes)
  (%tree-document-insert document position nodes))

(defmethod backend-insert ((backend builder-session-backend) document position nodes)
  (declare (ignore position nodes))
  (error 'doc:document-immutable-error :document document :operation :insert))

(defgeneric backend-delete (backend document range)
  (:documentation "Delete RANGE through BACKEND; answers the deletion point."))

(defmethod backend-delete ((backend buffer-session-backend) document range)
  (doc:document-delete document range))

(defmethod backend-delete ((backend tree-session-backend) document range)
  (%tree-document-delete document range))

(defmethod backend-delete ((backend builder-session-backend) document range)
  (declare (ignore range))
  (error 'doc:document-immutable-error :document document :operation :delete))

(defgeneric backend-replace (backend document range nodes)
  (:documentation "Replace RANGE with NODES through BACKEND; answers the new position."))

(defmethod backend-replace ((backend buffer-session-backend) document range nodes)
  (doc:document-replace document range nodes))

(defmethod backend-replace ((backend tree-session-backend) document range nodes)
  (%tree-document-replace document range nodes))

(defmethod backend-replace ((backend builder-session-backend) document range nodes)
  (declare (ignore range nodes))
  (error 'doc:document-immutable-error :document document :operation :replace))

(defun %session-insert (session position nodes)
  "在 POSITION 插入 NODES；返回插入后的位置。"
  (backend-insert (session-backend-object session)
                  (session-document session) position nodes))

(defun %session-delete (session range)
  "删除 RANGE；返回删除发生的位置。"
  (backend-delete (session-backend-object session)
                  (session-document session) range))

(defun %session-replace (session range nodes)
  "用 NODES 替换 RANGE；返回替换后的位置。"
  (backend-replace (session-backend-object session)
                   (session-document session) range nodes))

;;; ---------------------------------------------------------------------------
;;; 光标 = live cursor 的 location（UC1.3）
;;; ---------------------------------------------------------------------------
;;;
;;; session 创建时 cursor 已经建好；所有 caret 写点只写 cursor location，不再同步
;;; buffer 的 document point。GUI 命令读当前光标一律走 CURRENT-CURSOR；buffer
;;; point 只在没有 session 的 headless/后台路径使用。

(defgeneric session-caret-changed (session position)
  (:documentation
   "SESSION 的 caret 已写入 POSITION。GUI 可以据此清理显示侧的每窗呈现状态
（软换行侧/goal/前缀）；base 默认什么都不做。")
  (:method ((session document-session) position)
    (declare (ignore session position))
    nil))

(defun %session-note-caret (session position)
  "写 caret 并同步 buffer point；返回规范化的 POSITION。

FM1.5：内部调用点（self-insert/undo/surface）可能算出 `(line, column)` 的原始位置；
view-state 只收 document 协议认可的规范位置，否则下一次
DOCUMENT-POSITION-LINE-COLUMN 会报 “not a node boundary”。"
  (let* ((state (session-view-state session))
         (document (session-document session))
         (position (if document
                       (%canonical-document-position document position)
                       position)))
    (setf (view-state-caret state) position)
    position))

(defun session-set-caret (session position)
  "Set SESSION's caret and keep a buffer backend's POINT in sync.

Public entry point for GUI/packages: SETF VIEW-STATE-CARET directly skips the
point projection, so line numbers and search read a stale point (2026-11-30
LR10).  Tree/builder sessions have no point to sync; the caret still moves.

2026-12-11: the position is folded to the protocol's canonical spelling before
it enters view state.  Direct callers used to be able to store `(run, len)`
while the GUI stored the next gap; the same gap then had two states and keyboard
behaviour depended on the arrival path (S1).  Invalid positions signal
DOCUMENT-BOUNDARY-ERROR here instead of being stored."
  (let* ((document (session-document session))
         (position (if document
                       (doc:document-position-canonical document position)
                       position)))
    (prog1 (%session-note-caret session position)
      ;; SESSION-SET-CARET 是跳转/恢复的外部入口；每次文本编辑也会走
      ;; %SESSION-NOTE-CARET，但编辑命令自己已经清过呈现状态，不能在这里对每个
      ;; 按键都遍历 frame 的窗格树。
      (session-caret-changed session position))))

(defun session-preview-caret (session position)
  "把 SESSION 的 caret 预览到 POSITION（不改文档）；第一次预览开 cursor 事务。

返回规范位置。提交用 SESSION-COMMIT-CARET，取消用 SESSION-ROLLBACK-CARET。
"
  (let ((cursor (session-focus-cursor session)))
    (unless (eikonal.focus:cursor-transaction-active-p cursor)
      (eikonal.focus:cursor-begin-transaction cursor))
    (setf (view-state-caret (session-view-state session)) position)
    (view-state-caret (session-view-state session))))

(defun session-commit-caret (session)
  "提交当前 caret 预览事务；没有事务时幂等。"
  (let ((cursor (session-focus-cursor session)))
    (when (eikonal.focus:cursor-transaction-active-p cursor)
      (eikonal.focus:cursor-commit cursor)))
  (view-state-caret (session-view-state session)))

(defun session-rollback-caret (session)
  "取消当前 caret 预览事务，caret 回到预览前；返回回滚后的 caret。"
  (let ((cursor (session-focus-cursor session)))
    (when (eikonal.focus:cursor-transaction-active-p cursor)
      (eikonal.focus:cursor-rollback cursor)))
  (view-state-caret (session-view-state session)))

;;; ---------------------------------------------------------------------------
;;; Session 的编辑入口
;;; ---------------------------------------------------------------------------

(defun %session-caret-range (session)
  "以当前光标为中心的空 range；没有 range 参数时的缺省。"
  (let ((caret (view-state-caret (session-view-state session))))
    (doc:make-document-range caret caret)))

(defun %session-edit-range (session range)
  "RANGE 缺省取选区；没有选区就取光标处的空 range。"
  (or range
      (view-state-selection (session-view-state session))
      (%session-caret-range session)))

(defun %session-note-edit (session position)
  "把编辑后的位置写进 view state：光标移动，选区清掉。"
  (let ((state (session-view-state session)))
    (setf (view-state-selection state) nil)
    (%session-note-caret session position)))

(defun %document-top-undo-transaction (document)
  (doc:document-top-undo-transaction document))

(defun %document-top-redo-transaction (document)
  (doc:document-top-redo-transaction document))

(defun %session-owns-transaction-p (session transaction)
  "This session may undo/redo TRANSACTION (the document's global top).

Sessions only walk back entries **they produced**: the undo stack is per document,
and a second pane showing the same document must not undo the first pane's edit.
Ownership is stamped on the transaction by %WITH-SESSION-TRANSACTION.

A :TOOL-owned transaction is the exception: the agent edited an open but not
currently displayed buffer, so there is no page session to stamp.  The edit is
document-scoped; whichever session shows that document may undo it (otherwise the
entry is stuck at the top of the stack and blocks earlier history, 2026-11-21)."
  (and transaction
       (let ((owner (doc:document-transaction-owner transaction)))
         (or (eq owner session)
             (eq owner :tool)))))

(defun %stamp-session-transaction (session document)
  "Mark DOCUMENT's open transaction as SESSION's, unless someone already did.

The command loop may have opened the transaction before the first SESSION-EDIT
(the normal command case); the first edit through a session decides who owns the
resulting undo entry.  A later edit through another pane on the same document
must not steal it."
  (let ((transaction (doc:current-document-transaction document)))
    (when (and transaction
               (null (doc:document-transaction-owner transaction)))
      (setf (doc:document-transaction-owner transaction) session))
    transaction))

(defmacro %with-session-transaction ((session document) &body body)
  "在 DOCUMENT 上开事务执行 BODY，并把事务记成 SESSION 的（撤销归属）。

没有外层事务时自己开一条；有（命令循环开的）就并进去。两种情况都把当前事务的
OWNER 标成 SESSION，SESSION-UNDO 据此判断能不能撤全局栈顶。"
  `(doc:with-document-transaction (,document)
     (%stamp-session-transaction ,session ,document)
     ,@body))

(defgeneric session-edit (session operation &key range nodes attributes caret-after)
  (:documentation
   "在 SESSION 上执行一个 document 操作。

顺序固定：能力检查 → 位置/节点规范化 → 打开 document 事务 → 通过 document 协议
改内容 → 提交 → 更新光标/选区。被拒绝或位置非法的操作在打开事务之前就报错，不产生
半截修改。ATTRIBUTES 留给结构操作（:WRAP-INLINE 等），文本操作目前忽略。

CARET-AFTER 覆盖这次编辑最终的文档光标（包括事务里记录的 redo 光标）。对象编辑
替换节点后要把光标放回“对象内部位置”时用它；否则事务只记得通用的“节点之后”。"))

(defun %note-session-caret (session before after)
  "把这次编辑前后的光标记到当前事务上；同一命令的多次编辑保留第一个 before、
最后一个 after。"
  (let* ((document (session-document session))
         (transaction (doc:current-document-transaction document)))
    (when (and transaction before after)
      (unless (doc:document-transaction-caret-before transaction)
        (setf (doc:document-transaction-caret-before transaction) before))
      (setf (doc:document-transaction-caret-after transaction) after))))

(defmethod session-edit ((session document-session) operation
                         &key range nodes attributes caret-after)
  (declare (ignore attributes))
  ;; TX1.3：GUI 编辑入口只该在 editor 线程调用；strict 报
  ;; THREAD-OWNERSHIP-ERROR，平时第一次跨线程 warn。
  (check-editor-thread 'session-edit)
  ;; 能力检查在最前：被拒绝的操作连位置都不读，更不会打开事务。
  ;; :INSERT-NODES 逐节点检查能力（文本/块/对象的操作各不相同），但只读与
  ;; mode 可编辑性不能跳过 —— 粘贴是写操作，只读页面也必须拒绝。
  (restart-case
      (if (eq operation :insert-nodes)
          (ensure-document-editable session operation)
          (ensure-document-operation session operation))
    (:abort-edit ()
      :report "取消这次编辑，document 不变"
      (return-from session-edit nil)))
  (unless (member operation '(:insert-text :delete-text :replace-text
                              :insert-object :insert-block :insert-nodes)
                  :test #'eq)
    (error 'document-operation-unsupported
           :mode (session-mode session)
           :operation operation))
  (let* ((document (session-document session))
         (state (session-view-state session))
         (nodes (%coerce-session-nodes nodes))
         (canonical-range
           (%canonical-document-range
            document
            (if (member operation '(:insert-text :insert-nodes) :test #'eq)
                (or range (%session-caret-range session))
                (%session-edit-range session range)))))
    ;; NB1: pasted code cells/outputs are mode-gated like any other structured
    ;; node.  Generic :insert-nodes intentionally stays permissive for legacy
    ;; rich-text paste; only these two kinds carry the stricter :code.execute
    ;; boundary here.
    (when (eq operation :insert-nodes)
      (let ((code-cell-p nil))
        (dolist (node nodes)
          (when (eikonal.code-cell:code-cell-node-p node)
            (setf code-cell-p t))
          (when (or (eikonal.code-cell:code-cell-node-p node)
                    (eikonal.code-cell:code-output-node-p node))
            (ensure-document-operation session :insert-block :node node)))
        ;; A paste is a copy: give pasted code cells fresh identity so results
        ;; cannot land on the source cell (moves do not go through :insert-nodes).
        (when code-cell-p
          (setf nodes
                (eikonal.code-cell:reassign-code-cell-ids nodes document)))))
    (let ((caret-before (and state (view-state-caret state))))
      (doc:with-document-transaction (document)
       (prog1 (ecase operation
         (:insert-nodes
          (unless (doc:range-empty-p canonical-range)
            (error "~s 的 RANGE 必须是空区间。" operation))
          (unless nodes
            (error "~s 需要至少一个节点。" operation))
          ;; 节点来自同一棵 document 的合法片段（kill ring）。这里不再按 mode 的
          ;; 对象白名单逐节点拒绝：buffer 文档本来就能装公式/富文本，而 tree 后端
          ;; 会在 %SESSION-INSERT 里做结构检查并由调用方回退纯文本。
          (let ((position (doc:document-range-start canonical-range)))
            (let ((new (%with-session-transaction (session document)
                         (%session-insert session position nodes))))
              (%session-note-edit session new))))
         (:insert-text
          (%ensure-text-nodes session operation nodes)
          (unless (doc:range-empty-p canonical-range)
            (error "~s 的 RANGE 必须是空区间；替换请用 :REPLACE-TEXT。" operation))
          (let ((position (doc:document-range-start canonical-range)))
            (if (null nodes)
                (%session-note-edit session position)
                (let ((new (%with-session-transaction (session document)
                             (%session-insert session position nodes))))
                  (%session-note-edit session new)))))
         (:delete-text
          (%ensure-text-range session operation canonical-range)
          (if (doc:range-empty-p canonical-range)
              (%session-note-edit session (doc:document-range-start canonical-range))
              (let ((new (%with-session-transaction (session document)
                           (%session-delete session canonical-range))))
                (%session-note-edit session new))))
         (:replace-text
          (%ensure-text-range session operation canonical-range)
          (%ensure-text-nodes session operation nodes)
          (cond
            ((and (doc:range-empty-p canonical-range) (null nodes))
             (%session-note-edit session (doc:document-range-start canonical-range)))
            ((doc:range-empty-p canonical-range)
             (let ((new (%with-session-transaction (session document)
                          (%session-insert
                           session
                           (doc:document-range-start canonical-range)
                           nodes))))
               (%session-note-edit session new)))
            ((null nodes)
             (let ((new (%with-session-transaction (session document)
                          (%session-delete session canonical-range))))
               (%session-note-edit session new)))
            (t
             (let ((new (%with-session-transaction (session document)
                          (%session-replace session canonical-range nodes))))
               (%session-note-edit session new)))))
         ((:insert-object :insert-block)
          (unless (= 1 (length nodes))
            (error "~s 一次只能插入一个节点，收到 ~d 个。"
                   operation (length nodes)))
          (let ((node (first nodes)))
            (unless (eq (doc:node-kind node)
                        (if (eq operation :insert-object)
                            :inline-object
                            :block))
              (error "~s 的节点种类不对：~s。" operation (doc:node-kind node)))
            ;; 操作能力之外还要过节点能力（链接/图片/公式/块种类）。
            (ensure-document-operation session operation :node node)
            (let ((new (%with-session-transaction (session document)
                         (%session-replace session canonical-range
                                           (list node)))))
              (%session-note-edit session new)))))
        (when (and state caret-after)
          (%session-note-caret session caret-after))
        (%note-session-caret
         session caret-before
         (or caret-after (and state (view-state-caret state)))))))))

;;; DI1：严格模式下，每次成功的 session-edit 之后查一遍结构/行索引不变量。
;;; 默认 *EIKONAL-STRICT* 为 NIL，所以这不是每个按键的固定开销。
(defmethod session-edit :after ((session document-session) operation
                                &key range nodes attributes caret-after)
  (declare (ignore operation range nodes attributes caret-after))
  (when eikonal.document:*eikonal-strict*
    (eikonal.base:check-document-invariants-strict (session-document session)))
  ; swallow-ok: session-edit 后的其他 session caret clamp 是 post-commit UI 修正
  (ignore-errors
    (map-document-sessions (session-document session) session)))

;;; ---------------------------------------------------------------------------
;;; codec 与撤销
;;; ---------------------------------------------------------------------------
