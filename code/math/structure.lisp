;;;; P3：公式的结构编辑模型。
;;;;
;;;; 公式表达式本身是一棵 Lisp 树。 路径按“参数”编号，而不是按整个列表编号：
;;;;   NIL       整条公式
;;;;   (0)       根形式的第一个参数（(frac a b) 的 a）
;;;;   (0 1)     第一个参数这个形式的第二个参数
;;;; 这样路径与 TeXmacs 的“格”对应，也不会把 head 当成内容。
;;;;
;;;; 这一层是模型、命令和“点到哪一格”的命中测试；直接键入/删除在下一层。
;;;;
;;;; P1（2026-10-27）：结构编辑状态不再挂在 FORMULA 对象或全局变量上。焦点路径、
;;;; 键入串、本地撤销/重做栈都属于一个 FORMULA-EDIT-STATE，挂在
;;;; DOCUMENT-VIEW-STATE 的包私有槽里；于是同一份文档的两个窗格各有自己的
;;;; 焦点/键入/撤销，预览/帮助窗口没有状态，自然不画结构光标。

(in-package #:eikonal.math)

(define-condition formula-edit-error (error)
  ((message :initarg :message :reader formula-edit-error-message))
  (:report (lambda (condition stream)
             (write-string (formula-edit-error-message condition) stream)))
  (:documentation "A structural-edit command cannot run on the current state.

The command layer may still catch this and show the message; the condition type
lets programmatic callers tell a missing/invalid edit state apart from a bug in
the editor itself.  It stays internal until a caller needs to dispatch on it."))

;; Leaving a formula (activate a different one, exit, arrow out) must commit the
;; run that FORMULA-TYPED-TEMPLATE-DEFERRED-P held back; defined later in this
;; file, next to the template installer.
(declaim (ftype (function (t) t)
                commit-formula-token
                formula-editor-flush-typing))

(defun formula-editor-flush-typing (state)
  "Finalize STATE's held-back typed run, if any.

Any command that stops typing into the current cell (navigation, selection,
structure change, leaving the formula) calls this first, so `sin' followed by
Tab/arrow/click does not leave the document showing `SI'.  A failure is
reported to the user instead of being swallowed: the half-typed run is gone
from the document either way, and silence made it look like a lost key."
  (when (and state
             (formula-edit-state-formula state)
             (stringp (formula-edit-state-typing state))
             (plusp (length (formula-edit-state-typing state))))
    (handler-case (commit-formula-token state)
      (error (condition)
        (api:display-message "公式输入收尾失败：~a" condition)
        nil))))

;;; ---------------------------------------------------------------------------
;;; 当前 view 的状态
;;; ---------------------------------------------------------------------------

(defun formula-edit-state-formula-or-error (state)
  "STATE 指向的公式；没有时报错（命令层已经先报“没有活动编辑”，这里是兜底）。"
  (or (formula-edit-state-formula state)
      (error 'formula-edit-error
             :message "没有活动的公式结构编辑。")))

(defun formula-editor-reset-variant (state)
  "Forget the active Tab variant cycle; the next Tab starts from the atom."
  (setf (formula-edit-state-variant-key state) nil
        (formula-edit-state-variant-candidates state) '()
        (formula-edit-state-variant-index state) nil
        (formula-edit-state-variant-path state) nil))

(defun formula-editor-reset-input-substate (state)
  "Forget the transient input context that is not the typed run itself.

Spacing, pending adjacent factors, a just-made postfix (`!` still allowed to
become `!=`), a Unicode script sign and a half-closed norm all belong to one
short key sequence; every leave/recover/focus change must drop them together.
The typed run, offset and selection are cleared separately by the callers."
  (setf (formula-edit-state-space-pending state) nil
        (formula-edit-state-factor-active-p state) nil
        (formula-edit-state-factor-left-path state) nil
        (formula-edit-state-factor-left-value state) nil
        (formula-edit-state-factor-list-p state) nil
        (formula-edit-state-factor-args-added state) 0
        (formula-edit-state-last-postfix-path state) nil
        (formula-edit-state-last-postfix-value state) nil
        (formula-edit-state-script-sign state) nil
        (formula-edit-state-pending-double-bar-close state) nil
        (formula-edit-state-replace-adjacent-p state) nil)
  (formula-editor-reset-variant state)
  state)

(defun formula-editor-clear-gap (state)
  "Drop STATE's transient deletion gap (position, not input token)."
  (setf (formula-edit-state-gap state) nil)
  state)

(defun formula-editor-recover (state)
  "Drop half-finished input state after an error; leave the formula unchanged.

The value-substitution path typesets before it installs anything, so an error
leaves the old expression in place; this clears the draft, typing run, text run
and selection so the next key starts clean."
  (formula-editor-reset-input-substate state)
  (formula-editor-clear-gap state)
  (setf (formula-edit-state-typing-session state) nil
        (formula-edit-state-typing-record-pending state) nil)
  (setf (formula-edit-state-draft state) nil
        (formula-edit-state-typing state) ""
        (formula-edit-state-typing-path state) nil
        (formula-edit-state-pending-text state) ""
        (formula-edit-state-text-run state) nil
        (formula-edit-state-text-entry state) nil
        (formula-edit-state-delete-run state) nil
        (formula-edit-state-anchor state) nil
          (formula-edit-state-anchor-offset state) 0
        (formula-edit-state-extra-selections state) nil)
  ;; An error can leave the focused path pointing into a structure a rejected
  ;; edit (or an undo) removed.  Converging here is what stops the next key from
  ;; failing the same way forever: no state, no path, no repeated error.
  (formula-edit-state-refresh state)
  state)

(defun formula-editor-reset-completion (state)
  "Forget the symbol completion and Tab variant runs."
  (setf (formula-edit-state-completion-prefix state) nil
        (formula-edit-state-completion-candidates state) '()
        (formula-edit-state-completion-index state) 0)
  (formula-editor-reset-variant state))

(defun formula-editable-expression-p (expression)
  "True when EXPRESSION is a Lisp math form the structural editor understands.

A formula read from TeXmacs markup keeps a string source, and MAKE-FORMULA (the
low-level typesetting constructor) keeps a math-tree struct.  Both can be drawn
but cannot be structurally edited; refusing them at activation is better than
failing later inside MATH-NOADS with a message about a structure object.
"
  (or (formula-tree-p expression)
      (consp expression) (symbolp expression) (numberp expression)))

(defun activate-structure-formula (state formula)
  "Make FORMULA the target of STATE's structural editor.

STATE belongs to one view, so activating here does not touch any other pane's
state and does not mutate FORMULA."
  (unless (formula-editable-expression-p (formula-node formula))
    (error 'formula-edit-error
           :message "这条公式的 source 不是 Lisp 表达式（可能是 TeXmacs 原文或 math-tree），只能显示，不能结构编辑。"))
  (let ((current (formula-edit-state-formula state)))
    (unless (and current formula
                 (eql (formula-identity current) (formula-identity formula)))
      ;; Switching to another formula is a leave: do not drop a held-back run
      ;; (`sin' while `sinh' is still possible) just because the focus moved.
      (when current
        (formula-editor-flush-typing state))
      (let ((document (formula-edit-document)))
        (formula-editor-reset-input-substate state)
        (formula-editor-clear-gap state)
        (setf (formula-edit-state-typing-session state) nil)
        (setf (formula-edit-state-formula state) formula
          (formula-edit-state-node-index state)
          (formula-node-index-in document formula)
          (formula-edit-state-node-path state)
          (formula-node-path-in document formula)
          (formula-edit-state-path state) nil
          (formula-edit-state-offset state) 0
          (formula-edit-state-atom-caret-start-p state) nil
          (formula-edit-state-anchor state) nil
          (formula-edit-state-anchor-offset state) 0
          (formula-edit-state-extra-selections state) nil
          (formula-edit-state-text-run state) nil
          (formula-edit-state-text-entry state) nil
          (formula-edit-state-delete-run state) nil
          (formula-edit-state-typing state) ""
          (formula-edit-state-typing-path state) nil)
        (formula-editor-reset-completion state))))
  formula)

(defun deactivate-structure-formula (state &optional formula)
  "Leave STATE's structural editor; with FORMULA only when it is the target."
  (when (or (null formula)
            (eq formula (formula-edit-state-formula state)))
    ;; Deactivation is the common leave path (Enter, Esc, arrow out, C-c C-q):
    ;; commit the run the deferred-prefix rule held back before the state is
    ;; cleared, or `sin' would leave the document showing `SI'.
    (formula-editor-flush-typing state)
    ;; The document caret may still carry the formula's internal coordinate;
    ;; drop it together with the edit state.
    (formula-edit-state-clear-view-caret-internal state)
    (formula-editor-reset-input-substate state)
    (formula-editor-clear-gap state)
    (setf (formula-edit-state-typing-session state) nil)
    (setf (formula-edit-state-formula state) nil
          ;; 下标与 id 也要清：否则读 FORMULA-EDIT-STATE-FORMULA 时会按它重新解析出
          ;; 文档里的对象，看起来像「退出编辑后还挂着公式」。
          (formula-edit-state-node-index state) nil
          (formula-edit-state-node-path state) nil
          (formula-edit-state-identity state) nil
          (formula-edit-state-path state) nil
          (formula-edit-state-offset state) 0
          (formula-edit-state-atom-caret-start-p state) nil
          (formula-edit-state-anchor state) nil
          (formula-edit-state-anchor-offset state) 0
          (formula-edit-state-extra-selections state) nil
          (formula-edit-state-text-run state) nil
          (formula-edit-state-text-entry state) nil
          (formula-edit-state-delete-run state) nil
          (formula-edit-state-typing state) ""
          (formula-edit-state-typing-path state) nil)
    (formula-editor-reset-completion state))
  state)

(defun formula-editor-active-p (state)
  "True when STATE's structural editor owns a formula."
  (and state (not (null (formula-edit-state-formula state)))))

(defun formula-editor-path (state)
  "STATE's focused path (NIL is the formula root); NIL when inactive."
  (and state (formula-edit-state-path state)))

;;; ---------------------------------------------------------------------------
;;; 焦点
;;; ---------------------------------------------------------------------------

(defun formula-editor-current (state)
  "The subexpression currently focused by STATE's editor.

兼容入口：返回旧 quoted-list 视图。引擎内部（MC1c）用
FORMULA-EDITOR-CURRENT-NODE 读节点，减少派生视图的往返。"
  (let ((formula (formula-edit-state-formula-or-error state)))
    (formula-path-value (formula-expression formula)
                        (formula-edit-state-path state))))

(defun formula-editor-current-node (state)
  "STATE 当前焦点的公式节点（MC1c 编辑引擎内部读路径）。"
  (let ((formula (formula-edit-state-formula-or-error state)))
    (formula-path-value (formula-node formula)
                        (formula-edit-state-path state))))

(defvar *formula-preserve-typing-session* nil
  "Dynamically true while the input engine moves focus inside one key press.

A structural key legitimately moves the caret (into a denominator, a new
exponent, a template slot); that must not start a second undo entry.  User
navigation does not bind this, so moving with arrows still starts a new run.")

(defun formula-editor-reset-run (state)
  "Drop the typed run / text entry / delete run: the next character starts fresh.

Used when focus moves to another cell and when a NEW formula is inserted: the
state re-resolves its formula **by node index**, so a formula inserted at the
same index as the one being edited looks like the same target and the previous
run would be appended to (`f', delete, `C-m', `f' typed `ff' — user 2026-11-22)."
  (formula-editor-reset-input-substate state)
  (unless *formula-preserve-typing-session*
    (setf (formula-edit-state-typing-session state) nil
          ;; 一段连续退格的 run 身份也只在**用户**换格时结束；引擎在一个键内部
          ;; 移动焦点（删掉一格后重对 path）不能把它清掉，否则每个退格都变成
          ;; 新的一段（MI3.3）。
          (formula-edit-state-delete-run state) nil
          (formula-edit-state-delete-session state) nil))
  (setf (formula-edit-state-typing state) ""
        (formula-edit-state-typing-path state) nil
        (formula-edit-state-pending-text state) ""
        (formula-edit-state-offset state) 0
        (formula-edit-state-text-run state) nil
        (formula-edit-state-text-entry state) nil)
  state)

(defun formula-editor-focus (state formula path &optional (offset 0 offset-p))
  "Focus PATH after checking it is a real part of FORMULA's expression.

OFFSET is the character position inside a text leaf; without it the current
offset is kept when PATH does not change and reset to 0 when it does."
  (formula-editor-clear-gap state)
  (unless (formula-path-valid-p (formula-node formula) path)
    (error "~s is not a valid path for ~s." path (formula-node formula)))
  (let* ((current (formula-edit-state-formula state))
         (same-formula (and current formula
                            (eql (formula-identity current)
                                 (formula-identity formula))))
         ;; Compare against the cached previous path, not the document internal
         ;; coordinate: a caller (Shift+click, another command) may already have
         ;; moved the document caret before asking the formula to focus.  The
         ;; cache is the "where the typed run was" side; document is the new
         ;; location we are about to install.
         (previous (and same-formula
                        (formula-edit-state-path-slot state)))
         (effective-offset (and same-formula
                               (formula-edit-state-offset state))))
    (activate-structure-formula state formula)
    ;; 换一个格就是新的一轮输入；同一个格继续累加（"12" 是一个字符一个字符打出来的）。
    (unless (equal previous path)
      (formula-editor-reset-run state)
      (formula-editor-reset-completion state))
    (setf (formula-edit-state-path state) path)
    (cond
      (offset-p
       (setf (formula-edit-state-offset state) offset))
      ;; Same cell, no explicit offset: re-assert the effective document offset.
      ;; Otherwise the path setter's sync would write the older cached offset and
      ;; silently undo an external caret move inside the same leaf.
      ((and same-formula (equal previous path))
       (setf (formula-edit-state-offset state) effective-offset))
      (t
       (setf (formula-edit-state-offset state) 0)))
    (multiple-value-bind (text kind)
        (formula-text-leaf-value
         (formula-path-value (formula-node formula) path))
      (declare (ignore text))
      (cond
        ;; 单字形算符格（`=`）没有字符偏移：显式 OFFSET 0 就是它的左缘，
        ;; 光标落在左缘时退格删的是前一格（用户 2026-12-25）。
        ((and offset-p
              (or (member kind '(:symbol :number))
                  (formula-operator-symbol-cell-p
                   (formula-path-value (formula-node formula) path))))
         (setf (formula-edit-state-atom-caret-start-p state)
               (zerop offset)))
        ((or (not same-formula) (not (equal previous path)))
         (setf (formula-edit-state-atom-caret-start-p state) nil))))
    ;; An explicit focus owns the document caret: put it on the formula even if
    ;; the caller had the caret elsewhere (programmatic focus, nested block).
    (formula-edit-state-sync-view-caret state :force t))
  formula)

(defun formula-editor-install-caret (state formula caret)
  "Install one FORMULA-CARET value on FORMULA; true when the path is valid.

The whole value is restored together: path/offset, the glyph left-edge
affinity, and the optional deletion gap.  Invalid paths leave the state alone
so undo/snapshot callers can fall back instead of reviving a stale address."
  (when (and (formula-caret-p caret)
             (formula-path-valid-p (formula-node formula)
                                   (formula-caret-path caret)))
    (formula-editor-focus state formula
                          (formula-caret-path caret)
                          (formula-caret-offset caret))
    (setf (formula-edit-state-atom-caret-start-p state)
          (formula-caret-at-start-p caret))
    (let ((gap (formula-caret-gap caret)))
      (when (and gap (formula-gap-valid-p formula gap))
        (setf (formula-edit-state-gap state) gap)))
    t))

(defun formula-editor-deactivate (state &optional formula)
  (deactivate-structure-formula state formula))

(defun formula-editor-focus-parent (state)
  (formula-editor-flush-typing state)
  (let ((path (formula-edit-state-path state)))
    (formula-editor-focus
     state (formula-edit-state-formula-or-error state)
     (if path (butlast path) nil))))

(defun formula-editor-focus-child (state index)
  (formula-editor-flush-typing state)
  (let* ((formula (formula-edit-state-formula-or-error state))
         (path (formula-edit-state-path state))
         (current (formula-editor-current state))
         (count (formula-child-count current)))
    (unless (< -1 index count)
      (error "~s has no argument ~s." current index))
    (formula-editor-focus state formula (formula-path-append path index))))

(defun formula-editor-focus-first (state)
  "Focus the first typed-content argument of the current node.

Structural arguments (a fence's kind, an accent's name, ...) are skipped: they
are not cells, and focusing one makes the next keystroke try to replace the
kind (`C-c C-f` on a fence used to land on `:PAREN`)."
  (formula-editor-flush-typing state)
  (let* ((formula (formula-edit-state-formula-or-error state))
         (path (formula-edit-state-path state))
         (current (formula-editor-current state))
         (indices (formula-content-argument-indices current)))
    (unless indices
      (error "~s has no content argument." current))
    (formula-editor-focus state formula
                          (formula-path-append path (first indices)))))

(defun formula-editor-focus-last (state)
  "Focus the last typed-content argument of the current node."
  (formula-editor-flush-typing state)
  (let* ((formula (formula-edit-state-formula-or-error state))
         (path (formula-edit-state-path state))
         (current (formula-editor-current state))
         (indices (formula-content-argument-indices current)))
    (unless indices
      (error "~s has no content argument." current))
    (formula-editor-focus state formula
                          (formula-path-append path (first (last indices))))))

(defun formula-editor-focus-sibling (state delta)
  "Focus the next (DELTA 1) or previous (DELTA -1) content argument.

  Metadata arguments are skipped, so `previous` from a fence's content does not
  land on the fence kind."
  (formula-editor-flush-typing state)
  (when (formula-edit-state-gap state)
    (multiple-value-bind (anchor side)
        (formula-gap-anchor-cell (formula-edit-state-formula-or-error state)
                                 (formula-edit-state-gap state))
      (declare (ignore anchor))
      ;; Moving toward the anchor's side lands in that cell; moving away keeps
      ;; the ordinary sibling step from the anchor path.
      (when (or (and (plusp delta) (eq side :before))
                (and (minusp delta) (eq side :after)))
        (formula-editor-resolve-gap-focus state)
        (return-from formula-editor-focus-sibling t))))
  (let* ((formula (formula-edit-state-formula-or-error state))
         (path (formula-edit-state-path state)))
    (unless path
      (error "The root has no siblings."))
    (let* ((parent (butlast path))
           (index (first (last path)))
           (parent-expression (formula-path-value (formula-node formula)
                                                  parent))
           (indices (formula-content-argument-indices parent-expression))
           (position (position index indices))
           (target-index (and position (+ position delta)))
           (target (and target-index
                        (<= 0 target-index)
                        (nth target-index indices))))
      (unless target
        (error "No content sibling at offset ~s." delta))
      (formula-editor-focus state formula (append parent (list target))))))

(defun formula-editor-focus-next (state)
  (formula-editor-focus-sibling state 1))

(defun formula-editor-focus-previous (state)
  (formula-editor-focus-sibling state -1))

;;; ---------------------------------------------------------------------------
;;; 结构编辑
;;; ---------------------------------------------------------------------------

(declaim (ftype (function (t) t) formula-record-edit))
(declaim (ftype (function (t t &optional t) t) formula-note-object-edit))

;; K1b-2c 起 FORMULA-COMMIT-EDIT 多了 &key SESSION/AFTER；旧的 (t t) 声明会让每个
;; 带键调用在编译期变成 program error（ASDF 的 :error 失败行为因此中止整个 math 加载）。
(declaim (ftype (function (t t &key (:session t) (:after t)) t) formula-commit-edit))
;; 节点下标在 FORMULA-NODES.LISP（本文件之后加载）：激活时用它把状态对到文档。
(declaim (ftype (function (t t) t) formula-node-index-in
                formula-node-path-in
                formula-node-object-by-identity
                formula-typed-identifier)
                (ftype (function (t t t) t) formula-node-index-valid-p))

(defun formula-edit-set-expression (state expression)
  "BODY 用**算出来的新表达式**提交这一轮编辑。

写进 STATE 的 draft 槽；`WITH-FORMULA-EDIT` 提交时优先用它，再由
`FORMULA-COMMIT-OBJECT-EDIT` 排进当前公式对象（不再换节点）。"
  (setf (formula-edit-state-draft state) expression)
  expression)

(defun formula-node-for-head (head arguments)
  "编辑器内部构建节点：HEAD（+ - * / FRAC SUP SUB LIST …）+ 参数（节点/原子）。

不解析 quoted-list 语法（那是测试数据构造器的事），只做 head -> 构造器的映射；
未知 head 按函数应用处理。"
  (let ((name (string-upcase (princ-to-string head))))
    (cond
      ((string= name "LIST") (apply #'seq (mapcar #'ensure-formula-node arguments)))
      ((string= name "+") (apply #'plus (mapcar #'ensure-formula-node arguments)))
      ((string= name "-") (apply #'minus (mapcar #'ensure-formula-node arguments)))
      ((string= name "*") (apply #'times (mapcar #'ensure-formula-node arguments)))
      ((string= name "/") (divide (ensure-formula-node (first arguments))
                                  (ensure-formula-node (second arguments))))
      ((string= name "FRAC") (frac (ensure-formula-node (first arguments))
                                   (ensure-formula-node (second arguments))))
      ((member name '("^" "SUP") :test #'string=)
       (sup (ensure-formula-node (first arguments))
            (ensure-formula-node (second arguments))))
      ((member name '("_" "SUB") :test #'string=)
       (sub (ensure-formula-node (first arguments))
            (ensure-formula-node (second arguments))))
      ((string= name "FACTORIAL") (factorial (ensure-formula-node (first arguments))))
      ((string= name "EMPTY") (empty))
      ((string= name "SPACING") (spacing (first arguments)))
      (t (apply #'application
                (if (symbolp head) head
                    (intern (string-upcase (princ-to-string head))))
                (mapcar #'ensure-formula-node arguments))))))

(defun formula-editing-node (value)
  "编辑中间值的节点形态：节点原样；atom 包成 atom；内部 (HEAD …) 列表交给
FORMULA-NODE-FOR-HEAD。不读页面，也不转换旧 quoted-list。"
  (cond
    ((formula-tree-p value) value)
    ((consp value) (formula-node-for-head (first value) (rest value)))
    (t (coerce-formula-node value))))

(defun formula-expression-equal (a b)
  "编辑值的语义相等：节点按 NODE-EQUAL，其它按 EQUAL。"
  (if (and (formula-tree-p a) (formula-tree-p b))
      (node-equal a b)
      (equal a b)))

(defun formula-commit-object-edit (state before after)
  "Commit AFTER onto STATE's formula object and record it in the open transaction."
  (let* ((formula (formula-edit-state-formula-or-error state))
         (before-node (formula-editing-node before))
         (after-node (formula-editing-node after))
         ;; With a document, document undo is authoritative and the local stacks
         ;; must not offer a second history.  Headless callers (tests, audits)
         ;; have no transaction to record into and keep the local stack.
         ; swallow-ok: formula object-edit 的 document 探测与失败回滚 retypeset 是回落/清理；提交错误仍传播
         (document (ignore-errors (formula-edit-document))))
    (unless (formula-expression-equal before-node after-node)
      (handler-case
          (progn
            (retypeset-formula formula after-node)
            ;; The document may refuse the object-edit (read-only projection,
            ;; mode capability, injected failure).  The expression must not stay
            ;; at AFTER when the transaction was never recorded.
            (formula-note-object-edit
             state before
             (let ((entry (first (formula-edit-state-undo-stack state))))
               (and (formula-edit-history-entry-p entry) entry))))
        (error (condition)
          ; swallow-ok: formula object-edit 的 document 探测与失败回滚 retypeset 是回落/清理；提交错误仍传播
          (ignore-errors (retypeset-formula formula before-node))
          (error condition)))
      (when document
        (setf (formula-edit-state-undo-stack state) '()
              (formula-edit-state-redo-stack state) '())))
    formula))

(defmacro with-formula-edit ((state &key (record t)) &body body)
  "Run BODY as one edit of STATE's formula.

BODY either fills the draft (`FORMULA-EDIT-SET-EXPRESSION`) or mutates the
formula object in place; either way FORMULA-COMMIT-OBJECT-EDIT installs the
final expression on the same object and records a document object-edit when a
document exists (headless callers keep the local undo stack)."
  (let ((before (gensym "BEFORE"))
        (undo-before (gensym "UNDO-BEFORE"))
        (redo-before (gensym "REDO-BEFORE")))
    `(let* ((,state ,state)
            (,before (formula-node
                      (formula-edit-state-formula-or-error ,state)))
            (,undo-before (formula-edit-state-undo-stack ,state))
            (,redo-before (formula-edit-state-redo-stack ,state)))
       (setf (formula-edit-state-draft ,state) nil)
       (when ,record
         (formula-record-edit ,state))
       (handler-case
           (prog1 (progn ,@body)
             (let ((after (or (formula-edit-state-draft ,state)
                              (formula-expression
                               (formula-edit-state-formula-or-error ,state)))))
               (setf (formula-edit-state-draft ,state) nil)
               ;; One commit path: mutate the formula object in place and
               ;; record an object-edit in the open document transaction (or
               ;; keep the local undo stack when there is no document).
               (formula-commit-object-edit ,state ,before after)))
         (error (condition)
           ;; 提交前排版失败时公式没变；把这次预先压入的 undo 和清空的 redo
           ;; 还原，半途输入状态也清掉，下一次按键从干净状态开始。
           (setf (formula-edit-state-undo-stack ,state) ,undo-before
                 (formula-edit-state-redo-stack ,state) ,redo-before)
           (formula-editor-recover ,state)
           (error condition))))))

(defun formula-editor-replace (state replacement)
  "Replace the focused subexpression by REPLACEMENT."
  (let* ((formula (formula-edit-state-formula-or-error state))
         (path (formula-edit-state-path state))
         (new (formula-path-replace (formula-node formula) path
                                    (formula-editing-node replacement))))
    (with-formula-edit (state)
      (formula-edit-set-expression state new))
    (formula-editor-focus state (formula-edit-state-formula-or-error state) path)))

(defun formula-editor-insert (state replacement)
  "Insert REPLACEMENT as the next sibling of the focused node."
  (let* ((formula (formula-edit-state-formula-or-error state))
         (path (formula-edit-state-path state)))
    (unless path
      (error "Cannot insert a sibling at the root."))
    (let ((new (formula-path-insert (formula-node formula)
                                    path
                                    (formula-editing-node replacement)))
          (focus-path (append (butlast path)
                              (list (1+ (first (last path)))))))
      (with-formula-edit (state)
        (formula-edit-set-expression state new))
      (formula-editor-focus state (formula-edit-state-formula-or-error state)
                            focus-path))))

(defun formula-empty-slot (formula path)
  "An empty text slot in FORMULA's root package."
  (list (intern "EMPTY" (formula-expression-package formula path))))

(defun formula-text-wrapper-p (value)
  "True when VALUE is a TEXT/UPRIGHT cell, in node or legacy-list form.

Those two node types expose their editable string as argument 0 to the cell
model (caret/navigation paths point at that string), but the node itself is the
replaceable cell: an EMPTY node written into the string slot builds an invalid
node.  Keeping the distinction here lets delete/clear code use one cell path."
  (if (formula-tree-p value)
      (or (typep value 'math-text) (typep value 'math-upright))
      (and (consp value)
           (let ((head (first value)))
             (and (symbolp head)
                  (member (string-upcase (symbol-name head))
                          '("TEXT" "UPRIGHT") :test #'string=))))))

(defun %formula-text-cell-path-in-node (node path)
  "Return the replaceable cell path for PATH inside NODE."
  (let* ((value (formula-path-value node path))
         (parent-path (and (consp path) (butlast path)))
         (parent (and parent-path (formula-path-value node parent-path))))
    (if (and (stringp value)
             parent
             (formula-text-wrapper-p parent))
        parent-path
        path)))

(defun formula-text-cell-path (formula path)
  "Return the replaceable cell path for PATH.

PATH may point at the editable string argument of a TEXT/UPRIGHT wrapper
(PATH ends in 0, e.g. `(0 0)` inside `(upright \"d\")`).  The replaceable cell
is the wrapper node itself; clearing or rebuilding the raw string slot used to
put an EMPTY node or a plain string where the wrapper expected its string.
Every other path is returned unchanged."
  (%formula-text-cell-path-in-node (formula-node formula) path))

(defun formula-expression-package (formula path)
  "The package to intern new form heads in: the root form's head package."
  (declare (ignore path))
  (let* ((source (formula-node formula))
         (package (cond
                    ;; MC1c：节点不保存旧 head 符号；旧视图的 head 都在 CL-USER，
                    ;; 新建的 form 也落这里，保证与已有测试/页面读回一致。
                    ((formula-tree-p source) (find-package :common-lisp-user))
                    ((and (consp source)
                          (symbolp (first source)))
                     (symbol-package (first source))))))
    ;; LIST 之类是 COMMON-LISP 符号；生成的 form 不能 intern 进锁住的 CL 包。
    (if (or (null package)
            (eq package (find-package :common-lisp))
            (eq package (find-package :keyword)))
        (find-package :common-lisp-user)
        package)))

(defun formula-editor-insert-adjacent-fraction (state)
  "Insert an empty fraction next to an operator glyph without wrapping it.

M-f at a binary/relation operator must not turn that operator into the
numerator (ME3.3).  In a sequence the fraction becomes the next sibling after
the operator; elsewhere it becomes an adjacent factor of the focused cell."
  (let* ((formula (formula-edit-state-formula-or-error state))
         (expression (formula-node formula))
         (path (formula-edit-state-path state))
         (current (formula-path-value expression path))
         (parent-path (and path (butlast path)))
         (parent (and path (formula-path-value expression parent-path)))
         (value (frac (empty) (empty)))
         (focus-path nil))
    (cond
      ((and path parent
            (formula-tree-p parent)
            (string= "LIST" (formula-form-head-name parent)))
       (let* ((index (first (last path)))
              (new (node-path-insert expression path value)))
         (with-formula-edit (state)
           (formula-edit-set-expression state new))
         (setf focus-path (append parent-path (list (1+ index) 0)))))
      (t
       (let* ((new (formula-path-replace expression path
                                         (seq current value))))
         (with-formula-edit (state)
           (formula-edit-set-expression state new))
         (setf focus-path (append path (list 1 0))))))
    (formula-editor-focus state
                          (formula-edit-state-formula-or-error state)
                          focus-path)
    t))

(defun formula-editor-wrap-at (state kind path &optional argument
                                                 (focus :slot))
  "Wrap the subexpression at PATH in KIND.

KIND is :FRAC, :SUP, :SUB, :SQRT, :NEG, :ABOVE or :BELOW.

PATH is explicit so the selection commands can wrap a range rather than only the
focused cell (MI1).  FOCUS is :SLOT (default: denominator, exponent, radicand),
or :NUMERATOR for M-f, which lands above the fraction bar."
  (let* ((formula (formula-edit-state-formula-or-error state))
         (current (formula-path-value (formula-node formula) path))
         (argument (and argument (formula-editing-node argument)))
         ;; A binary/relation operator glyph is not an operand.  Wrapping M-f
         ;; around it would turn `+` into the numerator (ME3.3); insert the
         ;; empty fraction next to it instead.
         (operator-fraction-p
           (and (eq kind :frac)
                (formula-operator-symbol-cell-p current))))
    (when operator-fraction-p
      (return-from formula-editor-wrap-at
        (formula-editor-insert-adjacent-fraction state)))
    (let* ((wrapped (case kind
                    (:frac (frac current (or argument (empty))))
                    (:sup (sup current (or argument (empty))))
                    (:sub (sub current (or argument (empty))))
                    (:sqrt (radical current))
                    (:neg (neg current))
                    (:above (above (empty) current))
                    (:below (below (empty) current))
                    (t (error "~s is not a wrapping kind." kind)))))
      (let ((new (formula-path-replace (formula-node formula) path wrapped))
            (focus-path (case kind
                        ((:sqrt :neg :above :below)
                         (append path '(0)))
                        (:frac (if (eq focus :numerator)
                                   (append path '(0))
                                   (append path '(1))))
                        (t (append path '(1))))))
        (with-formula-edit (state)
          (formula-edit-set-expression state new))
        (formula-editor-focus state (formula-edit-state-formula-or-error state)
                              focus-path)))))

(defun formula-editor-wrap (state kind &optional argument (focus :slot))
  "Wrap the focused subexpression in KIND.

KIND is :FRAC, :SUP, :SUB, :SQRT, :NEG, :ABOVE or :BELOW."
  (formula-editor-wrap-at state kind (formula-edit-state-path state) argument
                          focus))

(defstruct formula-edit-history-entry
  "One local undo/redo step: the expression and the caret that goes with it.

The caret is one FORMULA-CARET value captured at the pre-edit address (ME3.1),
so restoring an expression through undo also restores where the caret was,
including its left-edge affinity and deletion gap, instead of falling back to
the root or to the start of a leaf."
  (expression nil)
  (caret nil))

(defparameter +formula-undo-limit+ 200
  "How many in-place formula edits one view's structural editor remembers.")

(defun formula-history-caret (state)
  "The caret value to store in an undo/redo entry.

The transient deletion gap is a position to fill on the *next* key, not part
of the edit history: reviving it after undo/redo would leave a stale gap on
an expression that no longer has the corresponding deleted cell (ME2
check-math-cell-boundary).  Path, offset and left-edge affinity are kept."
  (let ((caret (formula-edit-state-caret state)))
    (setf (formula-caret-gap caret) nil)
    caret))

(defun formula-record-edit (state)
  "Remember the target formula's current expression before an in-place edit."
  (let ((formula (formula-edit-state-formula-or-error state)))
    (push (make-formula-edit-history-entry
           :expression (formula-node formula)
           :caret (formula-history-caret state))
          (formula-edit-state-undo-stack state))
    (when (> (length (formula-edit-state-undo-stack state)) +formula-undo-limit+)
      (setf (formula-edit-state-undo-stack state)
            (subseq (formula-edit-state-undo-stack state)
                    0 +formula-undo-limit+)))
    (setf (formula-edit-state-redo-stack state) nil)
    formula))

(declaim (ftype (function (t t &optional t t) t) formula-restore-expression))

(defun formula-note-object-edit (state before &optional before-caret)
  "Tell the current document's open transaction that the formula changed.

The two closures keep the object identity: undo/redo retypeset the same formula
instead of replacing the buffer item.  They also drop this view's local stacks,
so a document undo cannot be followed by a stale local undo of the same run."
  (let* ((formula (formula-edit-state-formula-or-error state))
         (after (formula-node formula))
         (document (formula-edit-document)))
    (when (and document (not (formula-expression-equal before after)))
      (flet ((install (expression caret)
               (if (formula-editor-active-p state)
                   (formula-restore-expression state expression nil nil caret)
                   ;; Undo/redo after leaving the formula: locate the same
                   ;; logical formula (identity survives node replacement) and
                   ;; retypeset it without touching the inactive edit state.
                   (let ((target (and document
                                      (formula-node-object-by-identity
                                       document (formula-identity formula)))))
                     (when target
                       (formula-restore-expression state expression
                                                   target document))))
               (setf (formula-edit-state-undo-stack state) '()
                     (formula-edit-state-redo-stack state) '())))
        (api:note-document-object-edit
         document
         (lambda () (install before before-caret))
         (lambda () (install after nil))
         ;; MI3.3: the run identity (typing session / delete run) is the
         ;; coalescing key, so one entry per continuous run and a new run
         ;; after navigation/backspace does not merge into the previous one.
         ;; Structural commands without a run fall back to the formula object.
         :key (or (formula-edit-state-typing-session state)
                  (formula-edit-state-delete-session state)
                  formula)
         ;; A valid cached node index lets the paragraph cache invalidate only
         ;; this formula's paragraph.  Stale/missing index falls back to the
         ;; document-wide object epoch (all inline paragraphs).
         :node-index (let ((index (formula-edit-state-node-index state)))
                       (and index
                            document
                            (formula-node-index-valid-p document index formula)
                            index)))))
    ;; Formula typing records an OBJECT-EDIT and does not go through
    ;; SESSION-EDIT, so the command transaction may still have no owner.  Stamp
    ;; it here; otherwise C-_ sees owner NIL and refuses the undo (user
    ;; 2026-11-24: "不能在打开的 document 事务进行").
    ;; Transaction owner/caret synchronization is part of formula editing.
    (let* ((doc (formula-edit-document))
           (transaction (and doc
                             (eikonal.document:current-document-transaction doc)))
           (session (api:current-document-session)))
      (when (and transaction
                 session
                 (null (eikonal.document:document-transaction-owner transaction)))
        (setf (eikonal.document:document-transaction-owner transaction)
              session)))))

(defparameter +formula-typed-two-character-operators+
  '("<=" ">=" "!=" "->")
  "Two-character operators the typed formula language understands.

They are checked before the single-character operators, so `<=` is not read as
`<` followed by `=`.  The spellings are the ones a keyboard writes; the parser
turns them into the canonical formula names (LEQ, GEQ, NEQ, RIGHTARROW), which
the typesetter already knows.")

(defun formula-symbol-from-canonical (canonical package)
  "The Lisp symbol for the table's own spelling CANONICAL.

A capitalised name is a capital glyph (Gamma, Delta); a Lisp symbol cannot
preserve that case, so it is a keyword instead — the same convention NAME-NOADS
uses for a capital letter."
  (if (upper-case-p (char canonical 0))
      (intern (string-upcase canonical) :keyword)
      (intern (string-upcase canonical) package)))

(defparameter +formula-disabled-symbol-names+
  '("aa" "AA" "abovering" "acute" "grave" "tilde" "hat" "check" "breve"
    "bar" "dot" "ddot" "vec")
  "Accent/diacritic names temporarily treated as ordinary identifiers.

Accent input is not implemented yet.  In particular TeXmacs' `aa' is the
precomposed a-ring, so typing `aa' used to render as a small circle over an a;
these names must not take the symbol-table path until accent support lands.")

(defun formula-symbol-for-name (name package)
  "The symbol NAME denotes in the math symbol tables, or NIL.

Typing `alpha` gives the Greek letter, not upright text.  An exact spelling
wins; an ambiguous case-insensitive match (GAMMA) stays text."
  (unless (member name +formula-disabled-symbol-names+ :test #'string-equal)
    (let ((entry (or (assoc name *symbols* :test #'string=)
                     (let ((matches (remove-if-not
                                     (lambda (candidate)
                                       (string-equal name (first candidate)))
                                     *symbols*)))
                       (and (= (length matches) 1) (first matches))))))
      (when entry
        (formula-symbol-from-canonical (first entry) package)))))

(defparameter +formula-completion-names+
  (sort (remove-duplicates
         (loop for entry in (append *symbols*
                                    *extra-symbols*
                                    *composite-symbols*
                                    *symbols-unicode*)
               for name = (first entry)
               when (and (stringp name)
                         (plusp (length name))
                         (not (member name +formula-disabled-symbol-names+
                                      :test #'string-equal))
                         (every (lambda (character)
                                  (or (alpha-char-p character)
                                      (digit-char-p character)))
                                name))
                 collect name)
         :test #'string=)
        #'string< :key #'string-downcase)
  "Symbol names the completion command offers, sorted case-insensitively.

Names containing `-` or other punctuation are left out: the typed language
only reads alphanumeric words, so a candidate the parser cannot produce would
be a dead end.")

(defparameter +unicode-superscript-digits+
  '((#\⁰ . 0) (#\¹ . 1) (#\² . 2) (#\³ . 3) (#\⁴ . 4)
    (#\⁵ . 5) (#\⁶ . 6) (#\⁷ . 7) (#\⁸ . 8) (#\⁹ . 9))
  "Unicode superscript digits and their values.")

(defparameter +unicode-superscript-letters+
  '((#\ⁿ . "n") (#\ⁱ . "i"))
  "Unicode superscript letters that become a one-letter script.")

(defparameter +unicode-subscript-letters+
  '((#\ₐ . "a") (#\ₑ . "e") (#\ₒ . "o") (#\ₓ . "x") (#\ₔ . "schwa")
    (#\ₕ . "h") (#\ₖ . "k") (#\ₗ . "l") (#\ₘ . "m") (#\ₙ . "n")
    (#\ₚ . "p") (#\ₛ . "s") (#\ₜ . "t")
    (#\ᵢ . "i") (#\ᵣ . "r") (#\ᵤ . "u") (#\ᵥ . "v"))
  "Unicode subscript letters that become a one-letter subscript.")

(defparameter +unicode-subscript-digits+
  '((#\₀ . 0) (#\₁ . 1) (#\₂ . 2) (#\₃ . 3) (#\₄ . 4)
    (#\₅ . 5) (#\₆ . 6) (#\₇ . 7) (#\₈ . 8) (#\₉ . 9))
  "Unicode subscript digits and their values.")

(defparameter +unicode-big-operators+
  '((#\∑ . "sum") (#\∏ . "prod") (#\∫ . "int")
    (#\∬ . "iint") (#\∭ . "iiint") (#\∮ . "oint"))
  "Direct Unicode big operators and their template names.")

(defparameter +unicode-character-symbol-names+
  (let ((table (make-hash-table)))
    (dolist (entry *symbols-unicode*)
      (destructuring-bind (name code &rest ignored) entry
        (declare (ignore ignored))
        (when (and code (integerp code))
          (setf (gethash code table) name))))
    table)
  "Codepoint -> TeXmacs symbol name, for direct Unicode typing.")

(defun formula-unicode-symbol-for-token (token package)
  "The symbol for a one-character Unicode math TOKEN, or NIL."
  (when (and (stringp token) (= (length token) 1))
    (let ((name (gethash (char-code (char token 0))
                         +unicode-character-symbol-names+)))
      (and name (formula-symbol-for-name name package)))))

(defparameter +formula-word-binary-operators+
  '("div" "mod")
  "Word binary operators parsed at the same precedence as * and /.")

(defparameter +formula-typed-relation-names+
  '("in" "notin" "subset" "supset" "subseteq" "supseteq"
    "approx" "equiv" "propto" "perp" "parallel" "sim" "simeq"
    "cong" "asymp" "doteq")
  "Word relations accepted by the typed parser.")

(defparameter +unicode-relation-heads+
  (let ((table (make-hash-table))
        (names (append '("leq" "geq" "neq" "rightarrow" "leftarrow"
                         "leftrightarrow" "Rightarrow" "Leftrightarrow")
                       +formula-typed-relation-names+)))
    (dolist (entry *symbols-unicode*)
      (destructuring-bind (name code &rest ignored) entry
        (declare (ignore ignored))
        (when (and code
                   (member name names :test #'string-equal))
          (setf (gethash code table) (string-upcase name)))))
    table)
  "Codepoint -> relation head, for direct Unicode relation input.")

(defun formula-typed-unicode-relation-head (token)
  "The formula head for a one-character Unicode relation TOKEN, or NIL."
  (when (and (stringp token) (= (length token) 1))
    (gethash (char-code (char token 0)) +unicode-relation-heads+)))

(defun formula-symbol-candidates (prefix)
  "Completion candidates for PREFIX, in the table's spelling."
  (when (and (stringp prefix) (plusp (length prefix)))
    (let ((down (string-downcase prefix))
          (length (length prefix)))
      (loop for name in +formula-completion-names+
            for down-name = (string-downcase name)
            when (and (>= (length down-name) length)
                      (string= down down-name :end2 length))
              collect name))))

(defun formula-typed-relation-head (token)
  "The formula head for a typed relation TOKEN."
  (cond
    ((formula-typed-unicode-relation-head token))
    ((member token +formula-typed-relation-names+ :test #'string-equal)
     (string-upcase token))
    ((string= token "<=") "LEQ")
    ((string= token ">=") "GEQ")
    ((string= token "!=") "NEQ")
    ((string= token "->") "RIGHTARROW")
    (t token)))

(defun formula-replacement-focus-path (node path)
  "Focus path after replacing PATH in NODE: an operator atom collapses to its
parent path, a BIG-first sequence keeps its header slot (PATH 0)."
  (multiple-value-bind (operator parent parent-path big-seq-p)
      (formula-operator-head-cell node path)
    (declare (ignore parent))
    (if (and operator (not big-seq-p)) parent-path path)))

(defun formula-editor-replace-content (state value &key (record t))
  "Install VALUE at the focused path and keep the focus there.

MC1c：目标是节点时 VALUE 先转节点；目标是 TEXT/字符串/数字叶的原始参数字符串
时保持原始值（`formula-path-replace` 的终端参数不做节点强转）。

RECORD (the default) pushes the previous expression onto the undo stack.  A
character run records only its first character, so one C-_ takes back the whole
run instead of one keystroke."
  (let* ((formula (formula-edit-state-formula-or-error state))
         (path (formula-edit-state-path state))
         (expression (formula-node formula))
         (target (formula-path-value expression path))
         (replacement
           (if (or (formula-tree-p target) (formula-tree-p value))
               (formula-editing-node value)
               value))
         (new (formula-path-replace expression path replacement))
         ;; Replacing an operator head replaces the whole operator atom: for a
         ;; standalone node the new atom lives at the parent path, while a
         ;; BIG-first sequence keeps (PATH 0) as the header slot.
         (focus-path (formula-replacement-focus-path expression path)))
    (with-formula-edit (state :record record)
      (formula-edit-set-expression state new))
    ;; 提交之后 state 指向进文档的新对象；焦点按路径落在它上面。
    (formula-editor-focus state (formula-edit-state-formula-or-error state)
                          focus-path)
    ;; New content is typed *after* the atom, not before it: even if the caret
    ;; had been clicked at the old atom's left edge, offset 0 now means the
    ;; right edge of the replaced value.
    (setf (formula-edit-state-atom-caret-start-p state) nil
          (formula-edit-state-typing-record-pending state) nil
          (formula-edit-state-replace-adjacent-p state) nil)))

(declaim (ftype (function (t) t) formula-selection-paths formula-selection-values
                formula-editor-clear-mark)
         (ftype (function (t t) t) formula-rebuild-text-leaf
                formula-typed-by-typing))

(defstruct (formula-text-clipboard (:constructor make-formula-text-clipboard))
  "A character range copied from one text/symbol/number leaf."
  (text "" :read-only t))

(defun formula-character-range (state)
  "The character range inside one leaf selected by STATE, or NIL.

Only meaningful when anchor and focus are the same leaf and their offsets differ;
cell-range selection continues to use FORMULA-SELECTION-PATHS."
  (let* ((formula (formula-edit-state-formula state))
         (anchor (formula-edit-state-anchor state))
         (focus (formula-edit-state-path state)))
    (when (and formula anchor focus (equal anchor focus))
      (multiple-value-bind (text kind)
          (formula-text-leaf-value
           (formula-path-value (formula-node formula) focus))
        (declare (ignore kind))
        (let ((anchor-offset (formula-edit-state-anchor-offset state))
              (focus-offset (formula-edit-state-offset state)))
          (when (and text (/= anchor-offset focus-offset))
            (values (min anchor-offset focus-offset)
                    (max anchor-offset focus-offset))))))))

(defun formula-editor-splice-character-range (state replacement &key (record t))
  "Replace STATE's character-range selection with REPLACEMENT (a string).

Only a same-leaf range (anchor and focus share a path, offsets differ) is a
character range; a structural/cell selection returns NIL and is left to
FORMULA-REWRITE-SELECTION.  The caller decides undo grouping through RECORD.
Returns (values NEW-OFFSET T) after the edit, or NIL without a character range.
"
  (multiple-value-bind (start end) (formula-character-range state)
    (when start
      (let* ((formula (formula-edit-state-formula-or-error state))
             (path (formula-edit-state-path state))
             (cell-path (formula-text-cell-path formula path))
             (current (formula-path-value (formula-node formula) cell-path))
             (text (nth-value 0 (formula-text-leaf-value current)))
             (prefix (subseq text 0 start))
             (new-text (concatenate 'string prefix replacement
                                    (subseq text end)))
             (new-value (if (zerop (length new-text))
                            (formula-empty-slot formula cell-path)
                            (formula-rebuild-text-leaf current new-text)))
             (empty-p (zerop (length new-text)))
             (offset (if (zerop (length new-text))
                         0
                         (+ (length prefix) (length replacement)))))
        ;; TEXT/UPRIGHT: replace the wrapper node, not its string argument.
        (let ((*formula-preserve-typing-session* t))
          (unless (equal cell-path path)
            (formula-editor-focus state formula cell-path 0)))
        ;; Deleting the whole text of a cell is a cell deletion, not a clear:
        ;; in a variadic sequence the cell goes away (ME1 §3.1.1); a fixed
        ;; arity/cell outside a sequence still gets EMPTY.  Cut has its own
        ;; implementation above and keeps the slot.
        (if empty-p
            (progn
              (formula-editor-splice-cell state cell-path record)
              (formula-editor-clear-mark state)
              (setf (formula-edit-state-atom-caret-start-p state) nil)
              (values 0 t))
            (progn
              (formula-editor-replace-content state new-value :record record)
              (formula-editor-clear-mark state)
              (formula-editor-focus state
                                    (formula-edit-state-formula-or-error state)
                                    path
                                    offset)
              (setf (formula-edit-state-atom-caret-start-p state) nil)
              (values offset t)))))))

(defun formula-selection-clipboard-value (values)
  "The clipboard node for a selection of VALUES."
  (if (rest values)
      (apply #'seq values)
      (first values)))

(defun formula-push-clipboard-object (formula value)
  "Also put VALUE on the editor kill ring, as a one-formula fragment.

FORMULA supplies scale/ink/style, but the pushed object is a *new* formula with a
new identity: it is a clipboard copy, not the document node.  A document C-y can
then insert a formula, and FORMULA-EDITOR-PASTE can read it back when the
per-view clipboard is empty.
"
  (handler-case
      (api:clipboard-push-inline-object
       (let ((*math-mnsymbol-p* (formula-mnsymbol-p formula)))
         (make-math-formula value
                            :scale (formula-scale formula)
                            :ink (formula-ink formula)
                            :style (or (formula-style formula) :display)
                            :mnsymbol-p (formula-mnsymbol-p formula)
                            :mnsymbol-p-explicit
                            (formula-mnsymbol-p-explicit-p formula))))
    (error () nil)))

(defun formula-editor-copy (state)
  "Copy the focused subexpression, or the marked selection, to the clipboard.

A multi-cell selection becomes a (LIST ...) sequence; a single cell stays the
plain subexpression."
  (multiple-value-bind (start end) (formula-character-range state)
    (if start
        (let* ((formula (formula-edit-state-formula-or-error state))
               (path (formula-edit-state-path state))
               (text (nth-value 0 (formula-text-leaf-value
                                   (formula-path-value (formula-node formula)
                                                       path))))
               (copied (subseq text start end))
               (clip (make-formula-text-clipboard :text copied)))
          (setf (formula-edit-state-clipboard state) clip)
          (api:clipboard-push-text copied)
          copied)
        (let* ((values (formula-selection-values state))
               (value (if values
                          (formula-selection-clipboard-value values)
                          (let* ((node (formula-node
                                        (formula-edit-state-formula-or-error state)))
                                 (path (formula-edit-state-path state)))
                            (if (nth-value 0 (formula-operator-head-cell node path))
                                (formula-path-value node path)
                                (formula-editor-current-node state))))))
          (setf (formula-edit-state-clipboard state) value)
          (formula-push-clipboard-object
           (formula-edit-state-formula-or-error state) value)
          value))))

(defun formula-editor-cut (state)
  "Copy the focused cell or marked selection and empty the cell(s).

Cutting a cell keeps the parent's arity intact (a fraction still has two
arguments), which is what a structural editor wants; deleting the argument is
FORMULA-STRUCTURE-DELETE.  A multi-cell selection is emptied leaf by leaf and
copied as one (LIST ...) sequence."
  (multiple-value-bind (character-start character-end)
      (formula-character-range state)
    (when character-start
      (let* ((formula (formula-edit-state-formula-or-error state))
             (path (formula-edit-state-path state))
             (cell-path (formula-text-cell-path formula path))
             (current (formula-path-value (formula-node formula) cell-path))
             (text (nth-value 0 (formula-text-leaf-value current)))
             (copied (subseq text character-start character-end))
             (new-text (concatenate 'string
                                    (subseq text 0 character-start)
                                    (subseq text character-end)))
             (empty-p (zerop (length new-text)))
             (new-value (if (zerop (length new-text))
                            (formula-empty-slot formula cell-path)
                            (formula-rebuild-text-leaf current new-text)))
             (clip (make-formula-text-clipboard :text copied)))
        (setf (formula-edit-state-clipboard state) clip)
        (api:clipboard-push-text copied)
        (let ((*formula-preserve-typing-session* t))
          (unless (equal cell-path path)
            (formula-editor-focus state formula cell-path 0)))
        (formula-editor-replace-content state new-value)
        (formula-editor-focus state
                              (formula-edit-state-formula-or-error state)
                              (if empty-p cell-path path)
                              (if empty-p 0 character-start))
        (formula-editor-clear-mark state)
        (return-from formula-editor-cut copied)))
    (let ((values (formula-selection-values state)))
    (if values
        (let* ((formula (formula-edit-state-formula-or-error state))
               (paths (formula-selection-paths state))
               (cell-paths
                 (remove-duplicates
                  (mapcar (lambda (path)
                            (formula-text-cell-path formula path))
                          paths)
                  :test #'equal))
               (focus (formula-text-cell-path
                       formula (formula-edit-state-path state)))
               (new (formula-node formula)))
          (dolist (path cell-paths)
            (setf new (formula-path-replace new path (empty))))
          (setf (formula-edit-state-clipboard state)
                (formula-selection-clipboard-value values))
          (formula-push-clipboard-object
           formula (formula-selection-clipboard-value values))
          (with-formula-edit (state)
            (formula-edit-set-expression state new))
          (formula-editor-focus state
                                (formula-edit-state-formula-or-error state)
                                focus)
          (formula-editor-clear-mark state)
          (first values))
        (let* ((formula (formula-edit-state-formula-or-error state))
               (path (formula-edit-state-path state))
               (cell-path (formula-text-cell-path formula path))
               (value (formula-editor-current-node state))
               (slot (formula-empty-slot formula cell-path)))
          (setf (formula-edit-state-clipboard state) value)
          (formula-push-clipboard-object formula value)
          (let ((*formula-preserve-typing-session* t))
            (unless (equal cell-path path)
              (formula-editor-focus state formula cell-path 0)))
          (formula-editor-replace-content state slot)
          (formula-editor-clear-mark state)
          value)))))

(defun %formula-path-prefix-p (prefix path)
  "True when PREFIX is a proper prefix of PATH (both formula paths)."
  (and (< (length prefix) (length path))
       (equal (subseq path 0 (length prefix)) prefix)))

(defun %formula-delete-action-set (table path kind)
  "Merge (PATH . KIND) into TABLE; clear wins over remove on the same path."
  (let ((old (gethash path table)))
    (setf (gethash path table)
          (if (or (eq old :clear) (eq kind :clear)) :clear kind))))

(defun %formula-deletion-plan-for-node (node paths)
  "How to delete the marked cell PATHS while keeping the ME1 §3.1.1 contract.

Each action is `(path . :clear|:remove)`.  A text leaf's string path is folded
to its wrapper cell; an operator head is cleared as a whole operator (never
spliced from the enclosing sequence).  :REMOVE is only used for a direct child
of a variadic LIST; all other cells keep a slot.  Descendants of an action are
dropped, so the replacement pass never writes through a removed parent."
  (let ((table (make-hash-table :test #'equal)))
    (dolist (path paths)
      (let* ((cell-path (%formula-text-cell-path-in-node node path)))
        (multiple-value-bind (operator parent parent-path big-seq-p)
            (formula-operator-head-cell node cell-path)
          (cond
            ((and operator (not big-seq-p))
             (%formula-delete-action-set table parent-path :clear))
            ((and operator big-seq-p)
             (%formula-delete-action-set table cell-path :clear))
            (t
             (let* ((pp (and cell-path (butlast cell-path)))
                    (parent (and cell-path
                                 (formula-path-value node pp))))
               (if (and cell-path
                        (integerp (first (last cell-path)))
                        parent
                        (or (consp parent) (formula-tree-p parent))
                        (string-equal "LIST"
                                      (formula-form-head-name parent)))
                   (%formula-delete-action-set table cell-path :remove)
                   (%formula-delete-action-set table cell-path :clear))))))))
    (let ((sorted (sort (loop for path being the hash-keys of table
                              using (hash-value kind)
                              collect (cons path kind))
                        #'< :key (lambda (action) (length (car action)))))
          (kept '()))
      (dolist (action sorted)
        (unless (some (lambda (kept-action)
                        (%formula-path-prefix-p (car kept-action)
                                                (car action)))
                      kept)
          (push action kept)))
      (sort (nreverse kept) #'formula-path-less-p :key #'car))))

(defun formula-selection-delete-plan (formula paths)
  "How to delete the marked cell PATHS while keeping the ME1 §3.1.1 contract."
  (%formula-deletion-plan-for-node (formula-node formula) paths))

(defun %formula-delete-marker-cleanup (node marker empty)
  "Remove MARKER cells from variadic LISTs and collapse the result.

MARKER is only used for :REMOVE actions; :CLEAR actions already hold a normal
EMPTY.  A one-cell LIST keeps its EMPTY slot; a LIST that loses cells does not
become an empty LIST (it collapses to one remaining child, or EMPTY)."
  (cond
    ((eq node marker) empty)
    ((formula-tree-p node)
     (let* ((arguments (node-arguments node))
            (list-p (string-equal "LIST" (or (formula-form-head-name node) "")))
            (cleaned (mapcar (lambda (argument)
                               (cond
                                 ;; Leave a marker visible to this parent; the
                                 ;; parent removes it from its own argument
                                 ;; list.  Recursing first turned it into EMPTY
                                 ;; and lost the "remove this cell" signal.
                                 ((eq argument marker) marker)
                                 ((formula-tree-p argument)
                                  (%formula-delete-marker-cleanup
                                   argument marker empty))
                                 (t argument)))
                             arguments))
            (changed-p (not (every #'eq arguments cleaned)))
            (removed-p (some (lambda (argument) (eq argument marker))
                             arguments)))
       (cond
         (list-p
          (cond
            ((and removed-p (= (length arguments) 1))
             ;; The sequence was a single editable cell; keep the slot.
             (node-from-arguments node (list empty)))
            (removed-p
             (let ((remaining (remove marker cleaned :test #'eq)))
               (if (formula-tree-p node)
                   (formula-sequence-rebuild-collapsing node remaining)
                   (cond ((null remaining) empty)
                         ((null (rest remaining)) (first remaining))
                         (t (node-from-arguments node remaining))))))
            (changed-p (node-from-arguments node cleaned))
            (t node)))
         (t
          (let ((fixed (mapcar (lambda (argument)
                                 (if (eq argument marker) empty argument))
                               cleaned)))
            (if (or changed-p (not (every #'eq arguments fixed)))
                (node-from-arguments node fixed)
                node))))))
    (t node)))

(defun %formula-focus-valid-path (formula path)
  "PATH or its nearest valid ancestor in FORMULA."
  (let ((node (formula-node formula)))
    (loop for candidate = path then (and candidate (butlast candidate))
          when (or (null candidate)
                   (formula-path-valid-p node candidate))
            return candidate)))

(defun %formula-focus-after-delete-plan (state formula plan &optional original-node)
  "Move the caret after applying PLAN to FORMULA."
  (let* ((first-action (first plan))
         (path (car first-action))
         (kind (cdr first-action))
         (node (formula-node formula)))
    (cond
      ((null first-action)
       (formula-editor-focus state formula nil))
      ((eq kind :clear)
       (let ((target (%formula-focus-valid-path formula path)))
         (formula-editor-focus state formula target
                               (if (equal target path) 0
                                   (formula-editor-cell-end-offset
                                    (formula-path-value node target))))))
      (t
       (let* ((parent (butlast path))
              (index (first (last path)))
              (original-parent
                (and original-node
                     (formula-path-valid-p original-node parent)
                     (formula-path-value original-node parent)))
              (removed
                (and (formula-tree-p original-parent)
                     (remove-duplicates
                      (loop for action in plan
                            when (and (eq (cdr action) :remove)
                                      (equal (butlast (car action))
                                             parent))
                              collect (first (last (car action))))
                      :test #'eql)))
              (cell-index
                (if (and original-parent (formula-tree-p original-parent)
                         removed)
                    (formula-sequence-removed-gap-index
                     original-parent removed)
                    index))
              (virtual-p
                (and original-parent
                     (formula-tree-p original-parent)
                     removed
                     (= (length
                         (remove-if-not
                          #'formula-sequence-cell-child-p
                          (loop for position below
                                (formula-child-count original-parent)
                                unless (member position removed :test #'eql)
                                  collect (formula-child original-parent
                                                         position))))
                        1))))
         (if (formula-path-valid-p node parent)
             (formula-editor-gap-after-removal state parent cell-index
                                               :virtual-p virtual-p)
             (let ((target (%formula-focus-valid-path formula path)))
               (formula-editor-focus
                state formula target
                (formula-editor-cell-end-offset
                 (formula-path-value node target))))))))))

(defun formula-rewrite-selection (state value)
  "Replace the marked selection with VALUE in its first leaf; empty the rest.

VALUE NIL means delete the selected cells per §3.1.1: variadic sequence cells
are removed, fixed-arity slots keep EMPTY, and operator heads clear their
operator.  The edit is still one application/one undo step; the anchor drops."
  (let* ((formula (formula-edit-state-formula-or-error state))
         (paths (formula-selection-paths state)))
    (when paths
      (if value
          (let* ((cell-paths
                   (remove-duplicates
                    (mapcar (lambda (path)
                              (formula-text-cell-path formula path))
                            paths)
                    :test #'equal))
                 (first-path (first cell-paths))
                 (first-value (formula-editing-node value))
                 (new (formula-node formula)))
            (loop for path in cell-paths
                  for firstp = t then nil
                  do (setf new (formula-path-replace
                                new path
                                (if firstp first-value (empty)))))
            (with-formula-edit (state)
              (formula-edit-set-expression state new))
            (formula-editor-focus state
                                  (formula-edit-state-formula-or-error state)
                                  first-path)
            (formula-editor-clear-mark state)
            (setf (formula-edit-state-text-run state) nil)
            t)
          (let* ((plan (formula-selection-delete-plan formula paths))
                 (marker (empty))
                 (blank (empty))
                 (original-node (formula-node formula))
                 (new (formula-node formula)))
            (dolist (action plan)
              (setf new (formula-path-replace
                         new (car action)
                         (if (eq (cdr action) :remove) marker blank))))
            (setf new (%formula-delete-marker-cleanup new marker blank))
            (with-formula-edit (state)
              (formula-edit-set-expression state new))
            (%formula-focus-after-delete-plan
             state (formula-edit-state-formula-or-error state) plan
             original-node)
            (formula-editor-clear-mark state)
            (setf (formula-edit-state-text-run state) nil)
            t)))))

(defun formula-editor-paste (state)
  "Replace the focused subexpression with STATE's clipboard.

Returns (values VALUE REASON): REASON is :OK, :EMPTY (no per-view/global
clipboard and nothing on the kill ring) or :UNPARSED (the kill ring only has
text the typed language cannot parse).  The per-view clipboard wins.  When it
is empty, a formula on the editor kill ring is used: copy in one formula (or a
document) and paste in another view now works through the same ring, not only
through the private structural clipboard.  Plain text on the ring is parsed
with the same typed language, so copying `a+b` out of a document and pasting
into a formula works."
  ; swallow-ok: 剪贴板当前文本/内联对象探测回落；粘贴在无内容时返回 :EMPTY/:UNPARSED
  (let* ((clipboard-text (ignore-errors (api:clipboard-current-text)))
         (trimmed-text
           (and clipboard-text
                (string-trim '(#\Space #\Tab #\Newline #\Return)
                             clipboard-text)))
         (has-text-p (and trimmed-text (plusp (length trimmed-text))))
         (value
           (or (formula-edit-state-clipboard state)
               ; swallow-ok: 剪贴板当前文本/内联对象探测回落；粘贴在无内容时返回 :EMPTY/:UNPARSED
               (let ((objects (ignore-errors
                                (api:clipboard-current-inline-objects))))
                 (let ((formula (find-if (lambda (object)
                                           (typep object 'formula))
                                         objects)))
                   (and formula (formula-node formula))))
               (and has-text-p (formula-typed-by-typing state trimmed-text))))
         (reason (cond (value :ok) (has-text-p :unparsed) (t :empty))))
    (if (null value)
        (values nil reason)
        (let ((gapped-p (not (null (formula-edit-state-gap state)))))
          ;; Pasting at a deletion gap creates the cell at the gap instead of
          ;; replacing/growing the neighbour the anchor points at.
          (when gapped-p
            (formula-editor-materialize-gap-sibling state))
          (let ((result
                (if (formula-text-clipboard-p value)
              (multiple-value-bind (offset spliced)
                  (formula-editor-splice-character-range
                   state (formula-text-clipboard-text value))
                (declare (ignore offset))
                (if spliced
                    (progn
                      (setf (formula-edit-state-typing state) ""
                            (formula-edit-state-typing-path state) nil
                            (formula-edit-state-text-run state) t
                            (formula-edit-state-delete-run state) nil
                            (formula-edit-state-space-pending state) nil)
                      (formula-text-clipboard-text value))
                    (let* ((formula (formula-edit-state-formula-or-error state))
                           (path (formula-edit-state-path state))
                           (current (formula-editor-current-node state))
                           (text (nth-value 0 (formula-text-leaf-value current)))
                           (offset (if text (formula-text-offset state text) 0)))
                      (when (or text (formula-empty-value-p current))
                        (let* ((base (or text ""))
                               (new-text (concatenate 'string
                                                      (subseq base 0 (min offset (length base)))
                                                      (formula-text-clipboard-text value)
                                                      (subseq base (min offset (length base)))))
                               (new-value (if text
                                              (formula-rebuild-text-leaf current new-text)
                                              (text new-text))))
                          (formula-editor-replace-content state new-value)
                          (formula-editor-focus state
                                                (formula-edit-state-formula-or-error state)
                                                path
                                                (+ offset (length (formula-text-clipboard-text value))))
                          (formula-editor-clear-mark state)
                          (formula-text-clipboard-text value))))))
              (progn
                (if (formula-selection-paths state)
                    (formula-rewrite-selection state value)
                    (formula-editor-replace-content state value))
                value))))
            (values result :ok))))))

(defun formula-editor-type (state string)
  "Replace the focused node with typed formula content (explicit command).

Unlike the direct typing path, this command is the user's explicit “type this
as content” action, so a string that parses to nothing becomes upright text.
Simple infix (`a+b`, `x^2`, `a/b`, `(a+b)`) is parsed into the corresponding
structure; incomplete input becomes a partial structure (MI1)."
  (setf (formula-edit-state-typing-session state) nil
        (formula-edit-state-typing-record-pending state) nil)
  (let* ((formula (formula-edit-state-formula-or-error state))
         (path (formula-edit-state-path state))
         (value (or (formula-typed-by-typing state string)
                    ;; Text that has no typed reading stays explicit upright
                    ;; text (the command's documented fallback).
                    (text string))))
    (formula-editor-replace-content state value)))

(defun formula-editor-delete (state)
  "Delete the focused node and focus its parent."
  (let* ((formula (formula-edit-state-formula-or-error state))
         (path (formula-edit-state-path state)))
    (unless path
      (error 'formula-edit-error :message "Cannot delete the root."))
    (let ((new (formula-path-delete (formula-node formula) path))
          (parent (butlast path)))
      (with-formula-edit (state)
        (formula-edit-set-expression state new))
      (formula-editor-focus state (formula-edit-state-formula-or-error state)
                            parent))))

(defun formula-editor-reset-typing (state)
  "Forget the characters typed at the focused cell."
  (setf (formula-edit-state-typing state) ""
        (formula-edit-state-typing-path state) nil))

(defun formula-atomic-value-p (value)
  "True when VALUE is a cell that typing replaces instead of growing a structure.

ME2：分类只读节点角色表——字符原子、TEXT/UPRIGHT 包装、EMPTY、literal
delimiter 与算符头格都是替换格；容器与 metadata 不是。"
  (member (formula-node-editing-role value)
          '(:char-atom :text-atom :empty :literal-delimiter :operator-head)))

(defun formula-empty-value-p (value)
  "True when VALUE is the visible empty-slot form, (EMPTY)."
  (if (formula-tree-p value)
      (typep value 'math-empty)
      (and (consp value)
           (string= (string-upcase (princ-to-string (first value)))
                    "EMPTY"))))

(defun formula-refresh-session-pane (session)
  "Redisplay the pane showing SESSION, not every current pane.

`REFRESH-CURRENT-PANE' uses FRAME-CURRENT-PANES, which can be the chat panes
while the editor still owns SESSION; the new formula then only appears after
the next key redraws the editor.  Find the pane by session and force that one."
  ;; RD8.2：先走文档面的增量入口（行带重画/欠帧合并）；找不到窗格才退回旧整窗路径。
  (when (api:refresh-document-surface-for-session session)
    (return-from formula-refresh-session-pane t))
  ; swallow-ok: 公式刷新当前 pane 是可选 UI 刷新
  (let ((frame (ignore-errors eikonal.clim:*application-frame*)))
    (when frame
      (let ((pane (or (find session
                            ; swallow-ok: 公式刷新当前 pane 是可选 UI 刷新
                            (ignore-errors (eikonal.clim:frame-current-panes frame))
                            :key (lambda (pane)
                                   ; swallow-ok: 公式刷新当前 pane 是可选 UI 刷新
                                   (ignore-errors
                                     (api:document-surface-session pane))))
                      ; swallow-ok: 公式刷新当前 pane 是可选 UI 刷新
                      (ignore-errors (api:frame-main-surface-pane frame)))))
        (if pane
            ; swallow-ok: 公式刷新当前 pane 是可选 UI 刷新
            (ignore-errors
              (eikonal.clim:redisplay-frame-pane frame pane :force-p t))
            ; swallow-ok: 公式刷新当前 pane 是可选 UI 刷新
            (ignore-errors (api:refresh-current-pane frame)))))))

(defun formula-node-delete (formula &key session)
  "Delete FORMULA's inline-object node from the document (top level or in a block).

Returns the gap position the node occupied (where the caret belongs after the
deletion), or NIL when FORMULA is not in the document.  With SESSION (or the
current document session) the deletion goes through SESSION-EDIT so it is one
document undo step; the direct document fallback is for headless tests."
  (let* ((session (or session
                      (api:current-document-session)))
         (document (or (and session (api:session-document session))
                      (formula-edit-document)))
         (path (and document formula
                    (or (formula-node-path-in document formula)
                        (formula-node-path-by-identity
                         document (formula-identity formula))))))
    (when path
      (let* ((start (eikonal.document:document-position-from-path document path 0))
             (end-path (copy-seq path))
             ;; 路径末位 +1：同层最后一个孩子之后也是合法缝隙（CM3 T1 的间隙规则）。
             (_ (incf (aref end-path (1- (length end-path)))))
             (end (eikonal.document:document-position-from-path document end-path 0))
             (range (eikonal.document:make-document-range start end)))
        (if session
            (api:session-edit session :delete-text :range range)
            (eikonal.document:with-document-edit (document)
              (eikonal.document:document-replace document range '())))
        start))))

(defun formula-editor-delete-formula (state &key session)
  "Delete the focused formula from the document when its expression is empty.

Backspace/Delete inside an empty root has nothing left to edit; the next key
removes the math object itself and leaves the document caret where it was.
块内公式（列表项/标题/引用里的公式）和顶层公式一样能删：路径取公式节点在文档里的
完整路径（用户 2026-12-25）。"
  (let* ((formula (formula-edit-state-formula state))
         (view-state (formula-edit-state-view-state state)))
    (when formula
      (let ((start (formula-node-delete formula :session session)))
        (when start
          (deactivate-structure-formula state formula)
          (when view-state
            (%write-view-caret view-state start session))
          (formula-refresh-session-pane
           (or session
               (api:current-document-session)))
          t)))))

(defun formula-editor-clear-cell (state &key (record t))
  "Replace the focused cell with a visible empty slot, keeping the structure.

This primitive keeps the slot (fixed-arity forms such as FRAC/SUP require it).
Delete commands that remove a content cell from a variadic sequence splice it
separately (see FORMULA-EDITOR-SPLICE-CELL in INPUT-ENGINE).  RECORD follows the
typing/delete run when Backspace calls this."
  (formula-editor-flush-typing state)
  (let* ((formula (formula-edit-state-formula-or-error state))
         (path (formula-edit-state-path state))
         ;; TEXT/UPRIGHT leaves expose their string argument for the caret, but
         ;; the wrapper node is the cell to replace (see FORMULA-TEXT-CELL-PATH).
         (cell-path (formula-text-cell-path formula path)))
    (unless (formula-empty-value-p (formula-path-value (formula-node formula)
                                                       cell-path))
      (let* ((focus-path (formula-replacement-focus-path (formula-node formula)
                                                         cell-path))
             (new (formula-path-replace (formula-node formula)
                                        cell-path
                                        (empty))))
        (with-formula-edit (state :record record)
          (formula-edit-set-expression state new))
        (when record
          (setf (formula-edit-state-typing-record-pending state) nil))
        (formula-editor-focus state (formula-edit-state-formula-or-error state)
                              focus-path)
        (formula-editor-reset-typing state)
        t))))

(defparameter +formula-function-template-names+
  '("arccos" "arcsin" "arctan" "cos" "cosh" "cot" "coth" "csc" "deg"
    "det" "dim" "exp" "hom" "ker" "lg" "ln" "log" "sec" "sin" "sinh"
    "tan" "tanh")
  "Upright function names that become (NAME (EMPTY)) templates.")

(defparameter +formula-limit-template-names+
  '("lim" "liminf" "limsup" "varliminf" "varlimsup" "statlim"
    "max" "min" "sup" "inf" "gcd" "lcm" "gcrd" "lclm")
  "Limit-style function names: (NAME LIMIT (EMPTY)).")

(defparameter +formula-binary-function-template-names+
  '("div" "mod")
  "Binary function names: (NAME (EMPTY) (EMPTY)).")

(defparameter +formula-accent-template-names+
  '("hat" "check" "breve" "acute" "grave" "tilde" "bar" "dot" "ddot"
    "vec" "abovering")
  "显式重音模板名（调色板/命令可插入，但不参与自动键入识别）。")

(defun formula-accent-template (name)
  "按 NAME 造一个 (ACCENT kind (EMPTY)) 模板；返回 (values NODE FOCUS-PATH)。"
  (values (accent (intern (string-upcase name) :keyword) (empty))
          '(1)))

(defun formula-typed-template (state string record)
  "Install the input template STRING names, or return NIL.

`sqrt' -> radical, `frac' -> fraction, `binom' -> binomial, `abs' -> vertical
fence, `matrix' -> 2x2 matrix, `pmatrix'/`bmatrix'/`vmatrix'/`cases' -> fenced
matrix, `sum'/`prod'/`int' -> big operator with lower/upper/body slots.  Accent
names are explicit-only templates (+FORMULA-ACCENT-TEMPLATE-NAMES+), not typed
auto-recognition, so `hat` stays an identifier unless the palette/command asks
for it.  The focus moves into the first useful
empty slot so the next typed character fills it (`sqrtx' -> (SQRT X),
`matrixx' -> first cell X).  RECORD controls the undo record of the
replacement (the run's first character already recorded it).

MC1c：模板值直接由节点构造器生成（BIG 体是 SEQ 里的兄弟空槽），焦点 path
仍是旧 form 的编号。"
  (let* ((formula (formula-edit-state-formula-or-error state))
         (path (formula-edit-state-path state))
         (package (formula-expression-package formula path))
         (head (lambda (name) (intern (string-upcase name) package)))
         (matrix2 (lambda ()
                    (matrix (row (empty) (empty))
                            (row (empty) (empty)))))
         (matrix3 (lambda ()
                    (matrix (row (empty) (empty) (empty))
                            (row (empty) (empty) (empty))
                            (row (empty) (empty) (empty)))))
         (big-names '("sum" "prod" "int" "iint" "iiint" "oint"))
         (fenced-matrices '(("pmatrix" . :paren)
                            ("pmatrix3" . :paren)
                            ("bmatrix" . :bracket)
                            ("bmatrix3" . :bracket)
                            ("vmatrix" . :bar)
                            ("vmatrix3" . :bar)
                            ("cases" . :brace)
                            ("cases3" . :brace))))
    (multiple-value-bind (template focus)
        (cond
          ((string-equal string "text")
           (values (text "") nil))
          ((string-equal string "upright")
           (values (upright "") nil))
          ((string-equal string "sqrt")
           (values (radical (empty)) '(0)))
          ((string-equal string "root")
           (values (radical (empty) (empty)) '(0)))
          ((string-equal string "frac")
           (values (frac (empty) (empty)) '(0)))
          ((string-equal string "binom")
           (values (binom (empty) (empty)) '(0)))
          ((string-equal string "abs")
           (values (fence :bar (empty)) '(1)))
          ((string-equal string "floor")
           (values (fence :floor (empty)) '(1)))
          ((string-equal string "ceil")
           (values (fence :ceil (empty)) '(1)))
          ((string-equal string "cancel")
           (values (cancel (empty)) '(0)))
          ((string-equal string "boxed")
           (values (boxed (empty)) '(0)))
          ((string-equal string "overbrace")
           (values (overbrace (empty)) '(0)))
          ((string-equal string "underbrace")
           (values (underbrace (empty)) '(0)))
          ((string-equal string "angle")
           (values (fence :angle (empty)) '(1)))
          ((string-equal string "norm")
           (values (fence :double-bar (empty)) '(1)))
          ((string-equal string "matrix")
           (values (funcall matrix2) '(0 0)))
          ((string-equal string "matrix3")
           (values (funcall matrix3) '(0 0)))
          ;; AT1.0：阵列模板。ARRAY 直接是 MATH-ARRAY（参数 0 是 alignments，
          ;; 第 r 行是参数 1+r，所以单元格 (r c) 的路径是 (1+r c)；焦点 (1 0)
          ;; 是第一行第一格。ALIGNED 是右-左两列的对齐阵列，用来写等号对齐。
          ((string-equal string "array")
           (values (array-form '(:left :left)
                               (row (empty) (empty))
                               (row (empty) (empty)))
                   '(1 0)))
          ((string-equal string "aligned")
           (values (array-form '(:right :left)
                               (row (empty) (empty))
                               (row (empty) (empty)))
                   '(1 0)))
          ((member string +formula-accent-template-names+ :test #'string-equal)
           (formula-accent-template string))
          ((member string +formula-function-template-names+ :test #'string-equal)
           (values (application (funcall head string) (empty))
                   '(0)))
          ((or (member string +formula-limit-template-names+
                       :test #'string-equal)
               (member string +formula-binary-function-template-names+
                       :test #'string-equal))
           (values (application (funcall head string) (empty) (empty))
                   '(0)))
          ((member string big-names :test #'string-equal)
           ;; BIG 是算符原子，上下限/体是参数与兄弟；旧 form 的 focus 3 是体。
           (values (seq (big (intern (string-upcase string) :keyword)
                             (empty) (empty))
                        (empty))
                   '(3)))
          ((assoc string fenced-matrices :test #'string-equal)
           (let ((kind (cdr (assoc string fenced-matrices
                                   :test #'string-equal)))
                 (grid (if (search "3" string)
                           (funcall matrix3)
                           (funcall matrix2))))
             ;; `cases' is a brace on the left only (LaTeX's `\left\{\right.`):
             ;; a symmetric fence would draw a second brace on the right.
             (values (if (eq kind :brace)
                         (delim "lbrace" grid ".")
                         (fence kind grid))
                     '(1 0 0))))
          (t (values nil nil)))
      (when template
        (formula-editor-replace-content state template :record record)
        (let ((focus-path (append path focus)))
          (formula-editor-focus state
                                (formula-edit-state-formula-or-error state)
                                focus-path)
          (when (member string '("text" "upright") :test #'string-equal)
            (setf (formula-edit-state-text-entry state) focus-path)))
        (formula-editor-reset-typing state)
        t))))

(defparameter +formula-template-names+
  (append '("frac" "sqrt" "root" "binom" "abs" "floor" "ceil"
            "cancel" "boxed" "overbrace" "underbrace"
            "angle" "norm"
            "matrix" "matrix3" "pmatrix" "pmatrix3" "bmatrix" "bmatrix3"
            "vmatrix" "vmatrix3"
            "array" "aligned"
            "cases" "cases3" "text" "upright"
            "sum" "prod" "int")
          +formula-function-template-names+
          +formula-limit-template-names+
          +formula-binary-function-template-names+)
  "Template names offered by FORMULA-INSERT-TEMPLATE, in menu order.")

(defun formula-editor-insert-template (state name)
  "Install template NAME at STATE's focus; return true when NAME is a template."
  (formula-editor-flush-typing state)
  (formula-typed-template state name t))

(defun formula-editor-insert-symbol (state name)
  "Replace STATE's focused cell with the symbol table name NAME.

Returns the Lisp symbol installed, or NIL when NAME is not a table symbol."
  (formula-editor-flush-typing state)
  (let* ((formula (formula-edit-state-formula-or-error state))
         (path (formula-edit-state-path state))
         (package (formula-expression-package formula path))
         (symbol (formula-symbol-for-name name package)))
    (when symbol
      (formula-editor-replace-content state symbol)
      (setf (formula-edit-state-offset state) 0)
      symbol)))

(defun formula-completion-prefix (state)
  "The text a completion started now would extend, or NIL.

A typed run wins unless it already parsed to a symbol; otherwise a focused
(TEXT ...) cell gives its text.  A compound cell has no prefix."
  (let* ((formula (formula-edit-state-formula-or-error state))
         (path (formula-edit-state-path state))
         (typing (and (equal path (formula-edit-state-typing-path state))
                      (formula-edit-state-typing state))))
    (cond
      ;; A run that already parsed to a symbol is complete: completing `alpha`
      ;; again must not change it to `Alpha`.
      ((and typing (plusp (length typing)))
       (let* ((current (formula-editor-current state))
              (package (formula-expression-package formula path))
              (complete-symbol
                (and (symbolp current)
                     (string-equal typing (symbol-name current))
                     (formula-symbol-for-name typing package))))
         ;; MI1/M2：连续字母现在是标识符，所以「当前符号 == 键入串」不再表示
         ;; 补全已完成；只有它**是符号表里的名字**（theta、alpha）才算完成。
         (unless complete-symbol
           typing)))
      (t
       (let ((value (formula-editor-current state)))
         (when (and (consp value)
                    (symbolp (first value))
                    (string= (symbol-name (first value)) "TEXT")
                    (stringp (second value)))
           (second value)))))))

(defun formula-editor-complete-symbol (state)
  "Complete the symbol name focused by STATE; return (values NAME COUNT INDEX).

The first call starts a run from the typed/focused prefix; further calls cycle
through the candidates.  A prefix with no candidate returns NIL and leaves the
formula untouched."
  (let ((formula (formula-edit-state-formula-or-error state))
        (prefix (formula-edit-state-completion-prefix state))
        (candidates (formula-edit-state-completion-candidates state)))
    (unless (and prefix candidates)
      (setf prefix (formula-completion-prefix state)
            candidates (formula-symbol-candidates prefix)
            (formula-edit-state-completion-prefix state) prefix
            (formula-edit-state-completion-candidates state) candidates
            (formula-edit-state-completion-index state) 0))
    (when (and prefix candidates)
      (let* ((count (length candidates))
             (index (mod (formula-edit-state-completion-index state) count))
             (name (nth index candidates))
             (path (formula-edit-state-path state))
             (package (formula-expression-package formula path)))
        (formula-editor-replace-content
         state (formula-symbol-from-canonical name package)
         :record (zerop index))
        (setf (formula-edit-state-typing state) ""
              (formula-edit-state-typing-path state) nil
              (formula-edit-state-offset state) 0
              (formula-edit-state-completion-index state) (mod (1+ index) count)
              (formula-edit-state-replace-adjacent-p state) t)
        (values name count (1+ index) candidates)))))

(defparameter +formula-variant-cycles+
  '(("a" "alpha")
    ("b" "beta" "flat")
    ("c" "varsigma" "sigma")
    ("d" "delta" "partial" (:upright "d"))
    ("e" "varepsilon" "mathe" "epsilon" "backepsilon")
    ("f" "varphi" "phi")
    ("g" "gamma" "matheuler")
    ("h" "eta" "hbar")
    ("i" "iota" "mathi" "imath")
    ("j" "theta" "jmath" "vartheta")
    ("k" "kappa" "varkappa")
    ("l" "lambda" "mathlambda" "ell")
    ("m" "mu")
    ("n" "nu")
    ("o" "omicron")
    ("p" "pi" "mathpi" "varpi")
    ("q" "chi")
    ("r" "rho" "varrho")
    ("s" "sigma" "varsigma")
    ("t" "tau")
    ("u" "upsilon")
    ("v" "phi" "varphi")
    ("w" "omega" "Mho")
    ("x" "xi")
    ("y" "psi")
    ("z" "zeta")
    ("A" "Alpha" "forall" "aleph")
    ("B" "Beta" "bot" "beth")
    ("C" "Sigma" "mathcatalan" "complement")
    ("D" "Delta" "mathD" "daleth" "mathLaplace")
    ("E" "Epsilon" "exists" "backepsilon")
    ("F" "Phi")
    ("G" "Gamma" "gimel" "mathGamma" "digamma")
    ("H" "Eta")
    ("I" "Iota" "Im")
    ("J" "Theta")
    ("K" "Kappa")
    ("L" "Lambda")
    ("M" "Mu")
    ("N" "Nu")
    ("O" "Omicron")
    ("P" "Pi" "wp")
    ("Q" "Chi")
    ("R" "Rho" "Re")
    ("S" "Sigma" "Backsigma")
    ("T" "Tau" "top" "bot" "leftthreetimes" "rightthreetimes"
     "lefttimesthree" "righttimesthree")
    ("U" "Upsilon")
    ("V" "Phi" "nabla")
    ("W" "Omega" "Mho")
    ("X" "Xi")
    ("Y" "Psi" "Ydown" "Yup" "Yleft" "Yright")
    ("Z" "Zeta"))
  "Tab variants for a single Latin letter, in TeXmacs' order.

TeXmacs binds Tab to a variant key (`math/math-kbd.scm', ``a var'',
``p var var'', ...): `a' then Tab is alpha, `p' then Tab is pi, and further
Tabs walk the same letter's alternate glyphs.  The names are the symbol
tables' spelling; FORMULA-VARIANT-CANDIDATES drops any the loaded tables do
not have and the first Tab installs the first one.")

(defun formula-variant-name-unicode (name)
  "The Unicode codepoint NAME denotes in the symbol tables, or NIL."
  (let ((entry (or (assoc name *symbols* :test #'string=)
                   (assoc name *symbols* :test #'string-equal)
                   (assoc name *symbols-unicode* :test #'string=)
                   (assoc name *symbols-unicode* :test #'string-equal))))
    (second entry)))

(defun formula-variant-upright-entry-p (name)
  "True when NAME is a Tab variant that installs an upright atom, e.g. `(:upright \"d\")'."
  (and (consp name) (eq (first name) :upright) (stringp (second name))))

(defun formula-variant-upright-node (name)
  "The upright math atom the variant NAME installs: the differential `d' is `(uprt \"d\")'."
  (upright (second name)))

(defun formula-variant-candidate-names (key package)
  "The names one Tab on KEY can install, in cycle order, filtered for PACKAGE.

Names absent from the symbol tables, and alternate names for the same glyph
(`pi' and `mathpi'), are dropped so that every Tab changes what the reader
sees.  The test is the table's Unicode codepoint: comparing Lisp symbols would
keep both spellings because they intern to different symbols.  An upright
variant (`(:upright \"d\")') counts as its own glyph: the page stores it as
`(uprt \"d\")', not as the italic symbol of the same codepoint."
  (let ((seen (make-hash-table :test #'equal))
        (result '()))
    (dolist (name (cdr (assoc key +formula-variant-cycles+ :test #'string=))
                  (nreverse result))
      (cond
        ((formula-variant-upright-entry-p name)
         (let ((glyph (list :upright (second name))))
           (unless (gethash glyph seen)
             (setf (gethash glyph seen) t)
             (push name result))))
        ((member name +formula-completion-names+ :test #'string=)
         ;; 变体按码点去重并安装（节点就是那个字符）：不往包 intern 名字符号。
         (let ((glyph (symbol-char name)))
           (when (and glyph (not (gethash glyph seen)))
             (setf (gethash glyph seen) t)
             (push name result))))))))

(defun formula-variant-key-for-value (value)
  "The Latin-letter variant key VALUE stands for, or NIL.

A plain symbol is a lower-case variable (the Lisp reader upcases it), a keyword
is the upper-case letter; a one-character TEXT/UPRIGHT leaf keeps its own case."
  (cond
    ((symbolp value)
     (let ((name (symbol-name value)))
       (when (and (= (length name) 1)
                  (alpha-char-p (char name 0)))
         (string (if (keywordp value)
                     (char-upcase (char name 0))
                     (char-downcase (char name 0)))))))
    ((formula-tree-p value)
     ;; An upright atom (`(uprt "d")') keeps cycling from its own letter.
     (multiple-value-bind (text kind) (formula-text-leaf-value value)
       (when (and text (member kind '(:text :symbol))
                  (= (length text) 1)
                  (alpha-char-p (char text 0)))
         text)))
    ((consp value)
     ;; An upright atom is the internal `(UPRIGHT "d")' form: Tab on it keeps
     ;; walking the same letter's variants (d -> delta ...).
     (let ((text (if (and (symbolp (first value))
                          (string= "UPRIGHT" (symbol-name (first value)))
                          (stringp (second value)))
                     (second value)
                     (nth-value 0 (formula-text-leaf-value value)))))
       (when (and text
                  (= (length text) 1)
                  (alpha-char-p (char text 0)))
         text)))))

(defun formula-editor-variant-key (state)
  "The letter STATE's focused cell is waiting to expand, or NIL.

A live typed run wins, so `a' before its boundary still expands even though the
cell already holds the provisional symbol A."
  (let ((typing (formula-edit-state-typing state))
        (typing-path (formula-edit-state-typing-path state))
        (path (formula-edit-state-path state)))
    (cond
      ((and (stringp typing)
            (= (length typing) 1)
            (equal typing-path path)
            (alpha-char-p (char typing 0)))
       typing)
      (t (formula-variant-key-for-value (formula-editor-current state))))))

(defun formula-variant-glyph-node (name)
  "变体名 NAME 装出的字形节点：直立变体给 `(uprt \"d\")'，符号表名给它的码点原子。

安装侧不再往包里 intern 名字符号：字形就是字符（或直立节点）。
"
  (cond
    ((formula-variant-upright-entry-p name) (formula-variant-upright-node name))
    (t (let ((char (symbol-char name))) (and char (%character-atom char))))))

(defun formula-variant-same-node-p (node current)
  "CURRENT（当前格子的值）已经是 NODE 表示的那个字形。"
  (and (formula-tree-p current) (node-equal node current)))

(defun formula-editor-complete-variant (state &key previous)
  "Expand or cycle STATE's single Latin letter through its Tab variants.

Returns (values NAME COUNT INDEX CANDIDATES), where INDEX is 1-based like
FORMULA-EDITOR-COMPLETE-SYMBOL, or NIL when the focus is not on a letter with
variants.  PREVIOUS walks the cycle backwards (Shift-Tab).  Only the first Tab
of a run records undo; repeated Tabs replace the symbol it installed."
  (when (formula-edit-state-gap state)
    (return-from formula-editor-complete-variant nil))
  (let* ((formula (formula-edit-state-formula-or-error state))
         (path (formula-edit-state-path state))
         (package (formula-expression-package formula path))
         (stored-key (formula-edit-state-variant-key state))
         (stored-candidates (formula-edit-state-variant-candidates state))
         (reuse (and stored-key
                     stored-candidates
                     (equal (formula-edit-state-variant-path state) path)))
         (key (if reuse stored-key (formula-editor-variant-key state)))
         (candidates (if reuse
                         stored-candidates
                         (and key (formula-variant-candidate-names key package)))))
    ;; TeXmacs' capital-letter big-operator variants: `I' Tab -> integral,
    ;; `S' Tab -> summation.  These are BIG templates, not symbol-table glyphs,
    ;; so they take the template path instead of FORMULA-SYMBOL-FROM-CANONICAL.
    (when (and key (not reuse) (not previous))
      (let ((template (cond ((string= key "I") "int")
                            ((string= key "S") "sum"))))
        (when (and template (formula-editor-insert-template state template))
          (return-from formula-editor-complete-variant
            (values template 1 1 (list template))))))
    (when (and key candidates)
      (let* ((count (length candidates))
             (last (and reuse (formula-edit-state-variant-index state)))
             (index (cond ((null last) (if previous (1- count) 0))
                          (previous (mod (1- last) count))
                          (t (mod (1+ last) count))))
             (name (nth index candidates))
             (symbol (formula-variant-glyph-node name))
             ; swallow-ok: 公式补全变体探测回落
             (current (ignore-errors (formula-editor-current state))))
        (when symbol
          (unless (and reuse (formula-variant-same-node-p symbol current))
            (formula-editor-replace-content
             state symbol :record (null last)))
          (setf (formula-edit-state-typing state) ""
                (formula-edit-state-typing-path state) nil
                (formula-edit-state-pending-text state) ""
                (formula-edit-state-offset state) 0
                (formula-edit-state-variant-key state) key
                (formula-edit-state-variant-candidates state) candidates
                (formula-edit-state-variant-index state) index
                (formula-edit-state-variant-path state) path
                (formula-edit-state-replace-adjacent-p state) t)
          (values name count (1+ index) candidates))))))

(defparameter +formula-multiplication-variants+
  '("*" "times" "ast" "cdot" "star")
  "The `* var` chain from TeXmacs' math-kbd.scm, in cycle order.

The first entry is the structural `*` operator the typed engine installs; the
rest are symbol-table names with Bin class, so `(* a b)` becomes `(times a b)`
and the glyph changes from the asterisk to the multiplication sign without
changing the formula's shape.")

(defun formula-operator-variant-names (package)
  "The multiplication-variant heads available in PACKAGE, in cycle order."
  (let ((result '()))
    (dolist (name +formula-multiplication-variants+ (nreverse result))
      (cond
        ((string= name "*") (push name result))
        ((and (member name +formula-completion-names+ :test #'string=)
              (formula-symbol-for-name name package))
         (push name result))))))

(defun formula-operator-variant-form (state)
  "The multiplication form around STATE's focus, or NIL.

Returns (values FORM PATH HEAD): the form itself, the path it lives at, and its
head as a lower-case string.  The focus may be on the form or on one of its
direct operands; only the immediate parent is considered, so Tab inside a
nested fraction/script does not silently rewrite an outer product."
  (let* ((formula (formula-edit-state-formula-or-error state))
         (expression (formula-node formula))
         (path (formula-edit-state-path state)))
    (labels ((form-at (candidate candidate-path)
               (let ((value (formula-path-value expression candidate)))
                 (when (or (consp value) (formula-tree-p value))
                   (let ((head (string-downcase
                                (or (formula-form-head-name value) ""))))
                     (when (member head +formula-multiplication-variants+
                                   :test #'string=)
                       (values value candidate-path head)))))))
      (multiple-value-bind (form form-path head) (form-at path path)
        (if form
            (values form form-path head)
            (when (and path (plusp (length path)))
              (form-at (butlast path) (butlast path))))))))

(defun formula-editor-cycle-operator-variant (state &key previous)
  "Replace the multiplication form around STATE's focus with the next variant.

TeXmacs binds `*` followed by Tab to `\times`, then further Tabs to `\ast`,
`\cdot` and `\star`; Shift-Tab walks the other way.  The operands and the
caret do not move.  Returns (values NAME COUNT INDEX CANDIDATES), or NIL when
the focus is not in a multiplication form."
  (when (formula-edit-state-gap state)
    (return-from formula-editor-cycle-operator-variant nil))
  (let ((focus-path (formula-edit-state-path state)))
    (multiple-value-bind (form path head)
        (formula-operator-variant-form state)
      (when form
        (let* ((formula (formula-edit-state-formula-or-error state))
               (package (formula-expression-package formula path))
               (names (formula-operator-variant-names package))
               (count (length names))
               (index (or (position head names :test #'string=) 0))
               (new-index (mod (+ index (if previous -1 1)) count))
               (name (nth new-index names))
               (new-head (if (string= name "*")
                             (intern "*" package)
                             (formula-symbol-for-name name package)))
               (new-form (formula-node-for-head new-head
                                                (node-arguments form)))
               (new-expression (formula-path-replace
                                (formula-node formula) path new-form)))
          (when new-head
            (with-formula-edit (state)
              (formula-edit-set-expression state new-expression))
            (formula-editor-focus state
                                  (formula-edit-state-formula-or-error state)
                                  focus-path)
            (setf (formula-edit-state-typing state) ""
                  (formula-edit-state-typing-path state) nil
                  (formula-edit-state-pending-text state) ""
                  (formula-edit-state-offset state) 0
                  (formula-edit-state-replace-adjacent-p state) t)
            (values name count (1+ new-index) names)))))))

(defun formula-template-candidates (prefix)
  "Template names starting with PREFIX."
  (when (and (stringp prefix) (>= (length prefix) 2))
    (let ((down (string-downcase prefix))
          (length (length prefix)))
      (loop for name in +formula-template-names+
            for down-name = (string-downcase name)
            when (and (>= (length down-name) length)
                      (string= down down-name :end2 length))
              collect name))))

(defun formula-completion-hint (state)
  "A one-line candidate hint for the prefix being typed, or NIL.

Symbols are preferred; when a run matches template names instead (sq -> sqrt,
mat -> matrix) the hint lists those.  Only runs of at least two characters
with candidates produce a hint.  A candidate with a codepoint-registry glyph is
shown by that glyph plus its name (alpha reads α alpha), so the status line
speaks the same alphabet as the formula."
  (let* ((prefix (formula-completion-prefix state))
         (symbols (and prefix (formula-symbol-candidates prefix)))
         (templates (and prefix (null symbols)
                         (formula-template-candidates prefix))))
    (cond
      (symbols
       (format nil "符号 ~a：~{~a~^ | ~}~:[~; …~]（C-c C-\\ 补全）"
               prefix
               (mapcar (lambda (name)
                         (let ((char (symbol-char name)))
                           (if (and char (> (char-code char) 127))
                               (format nil "~c ~a" char name)
                               name)))
                       (subseq symbols 0 (min 6 (length symbols))))
               (> (length symbols) 6)))
      (templates
       (format nil "模板 ~a：~{~a~^ | ~}~:[~; …~]（C-c C-; 选模板）"
               prefix
               (subseq templates 0 (min 6 (length templates)))
               (> (length templates) 6))))))

(defun formula-typing-hint (state)
  "A status-line hint for PENDING-TEXT, or NIL when the run is fully parsed.

The document only ever holds complete structures, so without this hint the
characters of an unparsed run exist only in the edit state and the formula looks
dead while the user types."
  (let ((pending (formula-edit-state-pending-text state)))
    (when (and pending (plusp (length pending)))
      (format nil "输入中：~a（尚未构成完整结构；Backspace 可改）" pending))))

(defun formula-text-leaf-value (value)
  "Return (values STRING KIND) when VALUE is an editable character leaf.

KIND is :STRING for a bare string, :TEXT for a (TEXT \"...\") form, :SYMBOL for
an identifier, and :NUMBER for a number.  Symbols and numbers are character
leaves too: a click inside `ABC` or `123` can put the caret between characters
and type there; the rebuild below turns the result back into the right atom."
  (cond
    ((formula-tree-p value)
     (cond
       ((typep value 'math-text)
        (values (first (node-arguments value)) :text))
       ((typep value 'math-upright)
        (values (first (node-arguments value)) :text))
       ((typep value 'math-variable)
        (values (first (node-arguments value)) :symbol))
       ((typep value 'math-number)
        (values (princ-to-string (first (node-arguments value))) :number))
       (t (values nil nil))))
    ((stringp value) (values value :string))
    ((and (consp value)
          (symbolp (first value))
          (string= (symbol-name (first value)) "TEXT")
          (stringp (second value)))
     (values (second value) :text))
    ;; A missing argument is NIL, not the symbol NIL: without this the empty
    ;; slot `(BIG :PROD K NIL)` read as the 3-character name "NIL", so arrows
    ;; walked offsets 0..3 inside an empty cell (formula (7), 2026-11-26).
    ((null value) (values nil nil))
    ((symbolp value) (values (symbol-name value) :symbol))
    ((numberp value) (values (princ-to-string value) :number))
    (t (values nil nil))))

(defun formula-named-symbol-leaf-p (state value)
  "True when VALUE is a symbol leaf standing for one named math glyph.

`varepsilon' installed by Tab completion is one glyph, not ten characters:
Backspace/Delete must remove the whole symbol instead of trimming its name into
a nonsense symbol such as `varepsilo' (user 2026-12-26).  A typed identifier
like `ABC' is not a symbol-table name, so it stays character-editable."
  (multiple-value-bind (text kind) (formula-text-leaf-value value)
    (declare (ignore state))
    (and (eq kind :symbol)
         (stringp text)
         (> (length text) 1)
         ;; 字形判定只看码点登记表：名字只是查表键。新装的字形本身就是一个字符
         ;; （单字符叶子本来就整颗删），这里只兜住旧页面里写成名字的字形（`infty'）。
         (symbol-char text))))

(defun formula-rebuild-text-leaf (original string)
  "A leaf of ORIGINAL's shape and type holding STRING.

Symbols and numbers are parsed back from the edited text: a digit typed into
`123` stays a number, a letter turns it into an identifier, and an invalid
numeric string falls back to an identifier rather than a half-read number."
  (cond
    ((formula-tree-p original)
     (cond
       ((typep original 'math-text)
        (node-from-arguments original (list string)))
       ((typep original 'math-upright)
        (node-from-arguments original (list string)))
       ((typep original 'math-variable)
        (let ((package (or (and (math-variable-origin original)
                                (symbol-package
                                 (math-variable-origin original)))
                           (find-package :eikonal.math))))
          (coerce-formula-node (formula-typed-identifier string package))))
       ((typep original 'math-number)
        (multiple-value-bind (value position)
            (let ((*read-eval* nil))
              (read-from-string string nil nil))
          (coerce-formula-node
           (if (and value (= position (length string)) (numberp value))
               value
               (intern (string-upcase string)
                       (find-package :eikonal.math))))))
       (t original)))
    ((stringp original) string)
    ((consp original) (list (first original) string))
    ((symbolp original)
     (formula-typed-identifier
      string
      (if (keywordp original)
          (find-package :common-lisp-user)
          (or (symbol-package original) (find-package :eikonal.math)))))
    ((numberp original)
     (multiple-value-bind (value position)
         (let ((*read-eval* nil))
           (read-from-string string nil nil))
       (if (and value (= position (length string)) (numberp value))
           value
           (intern (string-upcase string) (find-package :eikonal.math)))))
    (t original)))

(defun formula-text-offset (state text)
  "STATE's offset clamped to TEXT's length (undo/redo can shorten a leaf)."
  (min (formula-edit-state-offset state) (length text)))

(defparameter +formula-completable-prefixes+
  (let ((table (make-hash-table :test #'equal)))
    (dolist (name (append +formula-template-names+
                          +formula-completion-names+))
      (loop for length from 1 below (length name)
            do (setf (gethash (subseq name 0 length) table) t)))
    table)
  "Proper prefixes of template or symbol names; a template word in this set
must wait for the longer name.")

(defun formula-typed-template-deferred-p (string)
  "True when STRING starts with a template name and can still grow.

`sin` must wait for `sinh`; `inf` and `inft` for `infty`; `lim`/`limi` for
`liminf`.  Once the text can no longer be a known name, the caller applies the
longest template prefix instead."
  (and (some (lambda (name)
               (and (<= (length name) (length string))
                    (string= name string :end2 (length name))))
             +formula-template-names+)
       (gethash string +formula-completable-prefixes+)))

(defun formula-typed-template-prefix-split (string package)
  "Longest template name that prefixes STRING, plus the leftover text.

NIL when STRING itself names a symbol (so `infty` stays a symbol) or when no
template is a proper prefix."
  (unless (formula-symbol-for-name string package)
    (let ((best nil))
      (dolist (name +formula-template-names+)
        (when (and (< (length name) (length string))
                   (string= name string :end2 (length name))
                   (or (null best) (> (length name) (length best))))
          (setf best name)))
      (when best
        (values best (subseq string (length best)))))))

(defun formula-editor-insert-root (state index &key (record t))
  "Insert (SQRT (EMPTY) INDEX) at the focused cell and focus the radicand."
  (let* ((formula (formula-edit-state-formula-or-error state))
         (path (formula-edit-state-path state))
         (template (radical (empty) index))
         (focus-path (append path (list 0))))
    (formula-editor-replace-content state template :record record)
    (formula-editor-focus state
                          (formula-edit-state-formula-or-error state)
                          focus-path)
    t))

;;; ---------------------------------------------------------------------------
;;; AT1.1：数学阵列的行/列编辑
;;; ---------------------------------------------------------------------------
;;;
;;; MATH-ARRAY 的参数是 (alignments row…)：第 r 行是参数 1+r，所以单元格
;;; (r, c) 的路径是 (1+r c)（可能后面还跟着格内的子路径）。命令只改阵列节点，
;;; 其余公式树原样保留；焦点按行优先跟随到新格。

(defun formula-array-context (state)
  "Return (values ARRAY ARRAY-PATH ROW COLUMN) for the focused array cell.

ARRAY is the innermost MATH-ARRAY whose arguments contain the focus; ROW/COLUMN
are NIL when the focus is on the array itself or on its alignments (path 0)."
  (let* ((formula (formula-edit-state-formula-or-error state))
         (root (formula-node formula))
         (path (formula-edit-state-path state)))
    (loop for length from (length path) downto 0
          for prefix = (subseq path 0 length)
          ; swallow-ok: 公式阵列上下文值探测回落
          for value = (ignore-errors (formula-path-value root prefix))
          when (typep value 'math-array)
            do (let ((relative (nthcdr length path)))
                 (return-from formula-array-context
                   (values value prefix
                           (and (consp relative)
                                (integerp (first relative))
                                (>= (first relative) 1)
                                (1- (first relative)))
                           (and (consp relative)
                                (second relative))))))
    (values nil nil nil nil)))

(defun formula-array-aligns (array)
  (copy-list (first (node-arguments array))))

(defun formula-array-rows (array)
  (copy-list (rest (node-arguments array))))

(defun formula-array-with-rows (array rows)
  "ARRAY 的同属性副本，行换成 ROWS（alignments 不动，属性槽由
NODE-FROM-ARGUMENTS 的 MATH-ARRAY 方法保留）。"
  (node-from-arguments array
                       (cons (formula-array-aligns array) rows)))

(defun formula-array-with-aligns-and-rows (array aligns rows)
  (node-from-arguments array (cons (copy-list aligns) rows)))

(defun formula-array-row-width (array)
  "阵列的列数：alignments 的长度；没有 alignments 时按最宽的一行算。"
  (let ((aligns (first (node-arguments array)))
        (rows (rest (node-arguments array))))
    (max 1
         (length aligns)
         (loop for row in rows
               maximize (length (node-arguments row))))))

(defun formula-array-normalized-aligns (array)
  "ARRAY 的 alignments 补到列宽（缺列按 :center），写回时一起更新。"
  (let* ((width (formula-array-row-width array))
         (aligns (copy-list (first (node-arguments array)))))
    (append aligns
            (loop repeat (max 0 (- width (length aligns))) collect :center))))

(defun formula-array-normalized-cells (row width)
  "ROW 的参数补齐到 WIDTH 个（用空槽）。"
  (let ((cells (copy-list (node-arguments row))))
    (append cells
            (loop repeat (max 0 (- width (length cells))) collect (empty)))))

(defun formula-array-commit (state array-path new-array focus-path)
  "Replace the array at ARRAY-PATH with NEW-ARRAY and focus FOCUS-PATH."
  (let* ((formula (formula-edit-state-formula-or-error state))
         (expression (formula-node formula))
         (new (formula-path-replace expression array-path new-array)))
    (with-formula-edit (state)
      (formula-edit-set-expression state new))
    (formula-editor-focus state (formula-edit-state-formula-or-error state)
                          focus-path)
    (setf (formula-edit-state-typing-record-pending state) nil)
    t))

(defun formula-array-cell-or-error (state)
  "Resolve STATE to (values ARRAY ARRAY-PATH ROW COLUMN), requiring a cell."
  (multiple-value-bind (array array-path row column)
      (formula-array-context state)
    (cond
      ((null array)
       (error 'formula-edit-error
              :message "焦点不在数学阵列里。"))
      ((null row)
       (error 'formula-edit-error
              :message "先把焦点放到阵列的某个单元格里。"))
      (t (values array array-path row (or column 0))))))

(defun formula-array-insert-row-after (state)
  "Insert an empty row after STATE's array row and focus the new row's cell."
  (multiple-value-bind (array array-path row column)
      (formula-array-cell-or-error state)
    (let* ((rows (formula-array-rows array))
           (width (formula-array-row-width array))
           (new-row (apply #'row (loop repeat width collect (empty))))
           (new-rows (append (subseq rows 0 (1+ row))
                             (list new-row)
                             (subseq rows (1+ row))))
           (new-array (formula-array-with-rows array new-rows)))
      (formula-array-commit state array-path new-array
                            (append array-path (list (+ row 2) column))))))

(defun formula-array-delete-row (state)
  "Delete STATE's array row (the last remaining row is kept)."
  (multiple-value-bind (array array-path row column)
      (formula-array-cell-or-error state)
    (let ((rows (formula-array-rows array)))
      (when (<= (length rows) 1)
        (error 'formula-edit-error :message "阵列至少保留一行。"))
      (let* ((new-rows (append (subseq rows 0 row)
                               (subseq rows (1+ row))))
             (new-array (formula-array-with-rows array new-rows))
             (focus-row (min row (1- (length new-rows)))))
        (formula-array-commit state array-path new-array
                              (append array-path
                                      (list (1+ focus-row) column)))))))

(defun formula-array-insert-column-after (state)
  "Insert an empty column after STATE's array column; keep :aligns in sync."
  (multiple-value-bind (array array-path row column)
      (formula-array-cell-or-error state)
    (let* ((width (formula-array-row-width array))
           (column (min column (1- width)))
           (aligns (formula-array-normalized-aligns array))
           (new-aligns (append (subseq aligns 0 (1+ column))
                               (list :center)
                               (subseq aligns (1+ column))))
           (new-rows
             (mapcar (lambda (row-node)
                       (let* ((cells (formula-array-normalized-cells
                                      row-node width))
                              (new-cells (append
                                          (subseq cells 0 (1+ column))
                                          (list (empty))
                                          (subseq cells (1+ column)))))
                         (apply #'row new-cells)))
                     (formula-array-rows array)))
           (new-array (formula-array-with-aligns-and-rows
                       array new-aligns new-rows)))
      (formula-array-commit state array-path new-array
                            (append array-path
                                    (list (1+ row) (1+ column)))))))

(defun formula-array-delete-column (state)
  "Delete STATE's array column (the last remaining column is kept) and sync :aligns."
  (multiple-value-bind (array array-path row column)
      (formula-array-cell-or-error state)
    (let* ((width (formula-array-row-width array))
           (column (min column (1- width))))
      (when (<= width 1)
        (error 'formula-edit-error :message "阵列至少保留一列。"))
      (let* ((aligns (formula-array-normalized-aligns array))
             (new-aligns (append (subseq aligns 0 (min column (length aligns)))
                                 (subseq aligns (min (1+ column)
                                                     (length aligns)))))
             (new-rows
               (mapcar (lambda (row-node)
                         (let* ((cells (formula-array-normalized-cells
                                        row-node width))
                                (new-cells (append (subseq cells 0 column)
                                                   (subseq cells (1+ column)))))
                           (apply #'row new-cells)))
                       (formula-array-rows array)))
             (new-array (formula-array-with-aligns-and-rows
                         array new-aligns new-rows))
             (focus-column (min column (1- (max 1 (length new-aligns))))))
        (formula-array-commit state array-path new-array
                              (append array-path
                                      (list (1+ row) focus-column)))))))

(defun formula-big-operator-script-path (state character)
  "The lower/upper slot reachable from the focused BIG slot with CHARACTER.

From the body, _ goes to the lower limit and ^ to the upper.  From the lower
limit, ^ goes to the upper; from the upper, _ goes back to the lower."
  (when (member character '(#\_ #\^))
    (let* ((formula (formula-edit-state-formula state))
           (path (and formula (formula-edit-state-path state))))
      (when path
        (let* ((parent (butlast path))
               (index (car (last path)))
               (value (if parent
                          (formula-path-value (formula-node formula) parent)
                          (formula-node formula))))
          (cond
            ;; MC1：BIG 的 body 是 SEQ 里的兄弟；旧编号 3/4… 对应 header 之后的兄弟。
            ((and (formula-tree-p value) (node-big-sequence-p value))
             (case index
               (3 (append parent (list (if (char= character #\_) 1 2))))
               ((1) (when (char= character #\^) (append parent (list 2))))
               ((2) (when (char= character #\_) (append parent (list 1))))
               (t (when (> index 3)
                    (append parent (list (if (char= character #\_) 1 2)))))))
            ((and (consp value)
                  (symbolp (first value))
                  (string= (symbol-name (first value)) "BIG"))
             (case index
               (3 (append parent (list (if (char= character #\_) 1 2))))
               (1 (when (char= character #\^) (append parent (list 2))))
               (2 (when (char= character #\_) (append parent (list 1))))
               (t nil)))))))))

(defun formula-invalidate-object-cache (document formula)
  "Advance FORMULA's paragraph fingerprint without recording an edit.

Used by undo/redo closures: they retypeset an existing object in place, so the
layout cache must know the box changed even though no new edit is being made."
  (when (and document formula)
    (let ((index (formula-node-index-in document formula)))
      (api:note-document-object-edit
       document nil nil
       :key (formula-identity formula)
       :node-index (and index
                        (formula-node-index-valid-p document index formula)
                        index)))))

(defun formula-restore-expression (state expression &optional formula document
                                   caret-entry)
  "Install EXPRESSION and keep the focus on the same path when it still exists.

FORMULA and DOCUMENT let an undo closure restore an object after its edit state
was deactivated (the user left the formula); the state is then left untouched.
CARET-ENTRY, when given (ME3.1), restores the pre-edit path/offset/at-start
address so document undo lands where the edit happened instead of at the root."
  (let ((formula (or formula (formula-edit-state-formula-or-error state)))
        (document (or document (formula-edit-document)))
        (active (formula-editor-active-p state)))
    (retypeset-formula formula expression)
    (when active
      (let* ((entry-caret (and caret-entry
                               (formula-edit-history-entry-caret caret-entry)))
             (caret-valid
               (and entry-caret
                    (formula-path-valid-p
                     expression (formula-caret-path entry-caret)))))
        (if caret-valid
            (formula-editor-install-caret state formula entry-caret)
            (formula-editor-focus
             state formula
             (let ((path (formula-edit-state-path state)))
               (and (formula-path-valid-p expression path) path))
             0))
        (setf (formula-edit-state-text-run state) nil
              (formula-edit-state-text-entry state) nil
              (formula-edit-state-delete-run state) nil)
        (formula-editor-reset-typing state)))
    (formula-invalidate-object-cache document formula)
    formula))

(defun formula-editor-undo (state)
  "Undo STATE's last in-place edit; true when there was one."
  (setf (formula-edit-state-typing-session state) nil
        (formula-edit-state-delete-run state) nil)
  (let ((stack (formula-edit-state-undo-stack state)))
    (when stack
      (let* ((formula (formula-edit-state-formula-or-error state))
             (entry (pop (formula-edit-state-undo-stack state))))
        (push (make-formula-edit-history-entry
               :expression (formula-node formula)
               :caret (formula-history-caret state))
              (formula-edit-state-redo-stack state))
        (formula-restore-expression
         state (formula-edit-history-entry-expression entry)
         nil nil entry)
        t))))

(defun formula-editor-redo (state)
  "Redo STATE's last undone edit; true when there was one."
  (setf (formula-edit-state-typing-session state) nil
        (formula-edit-state-delete-run state) nil)
  (let ((stack (formula-edit-state-redo-stack state)))
    (when stack
      (let* ((formula (formula-edit-state-formula-or-error state))
             (entry (pop (formula-edit-state-redo-stack state))))
        (push (make-formula-edit-history-entry
               :expression (formula-node formula)
               :caret (formula-history-caret state))
              (formula-edit-state-undo-stack state))
        (formula-restore-expression
         state (formula-edit-history-entry-expression entry)
         nil nil entry)
        t))))

;;; ---------------------------------------------------------------------------
;;; 命令
;;; ---------------------------------------------------------------------------

(defun formula-at-point (&optional (context (api:current-document-session)))
  "FORMULA at the current view's caret (or the item at point).

CONTEXT is a document session, a buffer (the old spelling), or NIL for “ask the
current view”.  A document surface resolves the node at the caret, so the same
lookup works for the tree backend and for the buffer backend; a plain text-buffer
asks ITEM-AT-POINT.  This is only the *finding* path -- entering the
structural editor still stores the state in the view state."
  (cond
    ((typep context 'api:document-session)
     (let ((document (api:session-document context)))
       (if (typep document 'api:buffer)
           ; swallow-ok: 公式 at-point 探测回落；未找到公式时返回 NIL
           (let ((item (ignore-errors (api:item-at-point document))))
             (and (typep item 'formula) item))
           (let* ((view-state (api:session-view-state context))
                  (object (api:session-object-at
                           context (api:view-state-caret view-state))))
             (and (typep object 'formula) object)))))
    (context
     ; swallow-ok: 公式 at-point 探测回落；未找到公式时返回 NIL
     (let ((item (ignore-errors (api:item-at-point context))))
       (and (typep item 'formula) item)))
    (t
     ; swallow-ok: 公式 at-point 探测回落；未找到公式时返回 NIL
     (let ((buffer (ignore-errors (api:current-buffer))))
       ; swallow-ok: 公式 at-point 探测回落；未找到公式时返回 NIL
       (let ((item (and buffer (ignore-errors (api:item-at-point buffer)))))
         (and (typep item 'formula) item))))))

(defun structure-state ()
  "The current view's formula edit state when it owns a formula; NIL otherwise.

The document caret must still be on the formula's node: a state left over after
the caret moved into ordinary text must not keep handling structural commands."
  (let* ((state (current-formula-edit-state))
         (formula (and state (formula-edit-state-formula state))))
    (and formula
         (formula-edit-state-caret-on-formula-p state)
         state)))

(defun structure-note (state)
  (api:display-message
   "公式[~a] ~s" (formula-path-string (formula-edit-state-path state))
   (formula-editor-current state)))

(defun structure-refresh (formula &optional (message nil))
  (declare (ignore formula))
  ;; RD8.2：结构命令只改一条公式；优先重画文档面变了的行带，找不到窗格才整窗刷新。
  (unless (api:refresh-document-surface-for-session (api:current-document-session))
    (api:refresh-current-pane eikonal.clim:*application-frame*))
  (if message
      (api:display-message "~a" message)
      (structure-note (current-formula-edit-state))))

(defun structure-refresh-focus (formula &optional (message nil))
  "RD8.2: focus/structural-cursor change repaints just FORMULA's box."
  (formula-refresh-focus-object formula)
  (if message
      (api:display-message "~a" message)
      (structure-note (current-formula-edit-state))))

(defun read-formula-expression (prompt default)
  (let ((text (eikonal.clim:accept 'string :prompt prompt :default default))
        (*read-eval* nil)
        (*package* (find-package '#:cl-user)))
    (read-from-string text)))

(api:define-user-command (formula-structure-enter
                                :name "Enter the structural formula editor"
                                :command-table api:global-table) ()
  "进入公式结构编辑：把光标处的公式树挂到当前视图的结构编辑状态。"
  (let ((state (current-formula-edit-state)))
    (cond ((null state)
           (api:display-message
            "公式结构编辑需要一个 document surface。"))
          (t
           (let ((formula (formula-at-point)))
             (cond ((null formula)
                    (api:display-message "光标处没有公式。"))
                   ((not (consp (formula-expression formula)))
                    (api:display-message
                     "这条公式不是 Lisp 树，不能做结构编辑。"))
                   (t (formula-editor-focus state formula nil)
                      (structure-refresh-focus formula "公式结构编辑：C-c C-q 退出"))))))))

(api:define-user-command (formula-structure-exit
                                :name "Leave the structural formula editor"
                                :command-table api:global-table) ()
  "退出公式结构编辑，恢复普通光标。"
  (let ((state (structure-state)))
    (if state
        (let ((formula (formula-edit-state-formula state)))
          (deactivate-structure-formula state)
          (structure-refresh-focus formula "已退出公式结构编辑"))
        (api:display-message "没有活动的公式结构编辑。"))))

(defmacro define-structure-command (name doc &body body)
  "Define a user command that resolves STRUCTURE-STATE and runs BODY.

BODY sees STATE (the view's formula edit state) and runs only when that state
owns a formula; otherwise the command reports that nothing is active."
  (declare (ignore name doc))
  `(let ((state (structure-state)))
     (if state
         (progn
           ;; A structure command ends the current typed run; commit it before
           ;; the body replaces the focused cell (e.g. `sin' followed by M-f).
           (formula-editor-flush-typing state)
           (setf (formula-edit-state-typing-session state) nil
                 (formula-edit-state-typing-record-pending state) nil
                 (formula-edit-state-delete-run state) nil)
           (handler-case (progn ,@body)
             (error (c)
               (formula-editor-recover state)
               (api:display-message "~a" c))))
         (api:display-message
          "没有活动的公式结构编辑。"))))

(api:define-user-command (formula-structure-parent
                                :name "Formula structure: parent"
                                :command-table api:global-table) ()
  "结构编辑：把焦点移到父形式（根则不动）。"
  (define-structure-command formula-structure-parent "parent"
    (formula-editor-focus-parent state)
    (structure-refresh-focus (formula-edit-state-formula state))))

(api:define-user-command (formula-structure-next
                                :name "Formula structure: next sibling"
                                :command-table api:global-table) ()
  "结构编辑：把焦点移到下一个兄弟参数。"
  (define-structure-command formula-structure-next "next"
    (formula-editor-focus-next state)
    (structure-refresh-focus (formula-edit-state-formula state))))

(api:define-user-command (formula-structure-previous
                                :name "Formula structure: previous sibling"
                                :command-table api:global-table) ()
  "结构编辑：把焦点移到上一个兄弟参数。"
  (define-structure-command formula-structure-previous "previous"
    (formula-editor-focus-previous state)
    (structure-refresh-focus (formula-edit-state-formula state))))

(api:define-user-command (formula-structure-first
                                :name "Formula structure: first child"
                                :command-table api:global-table) ()
  "结构编辑：把焦点移到第一个子参数。"
  (define-structure-command formula-structure-first "first"
    (formula-editor-focus-first state)
    (structure-refresh-focus (formula-edit-state-formula state))))

(api:define-user-command (formula-structure-last
                                :name "Formula structure: last child"
                                :command-table api:global-table) ()
  "结构编辑：把焦点移到最后子参数。"
  (define-structure-command formula-structure-last "last"
    (formula-editor-focus-last state)
    (structure-refresh-focus (formula-edit-state-formula state))))

(api:define-user-command (formula-structure-replace
                                :name "Formula structure: replace"
                                :command-table api:global-table) ()
  "结构编辑：用读进来的表达式替换当前格。"
  (define-structure-command formula-structure-replace "replace"
    (let* ((formula (formula-edit-state-formula state))
           (default (format nil "~s" (formula-editor-current state)))
           (replacement (read-formula-expression "Replacement" default)))
      (formula-editor-replace state replacement)
      (structure-refresh formula (format nil "已替换：~s" replacement)))))

(api:define-user-command (formula-structure-insert
                                :name "Formula structure: insert sibling"
                                :command-table api:global-table) ()
  "结构编辑：在当前格后插入一个兄弟参数。"
  (define-structure-command formula-structure-insert "insert"
    (let ((formula (formula-edit-state-formula state)))
      (if (null (formula-edit-state-path state))
          (api:display-message "根节点没有兄弟可插。")
          (let ((replacement (read-formula-expression "Insert" "x")))
            (formula-editor-insert state replacement)
            (structure-refresh formula (format nil "已插入：~s" replacement)))))))

(api:define-user-command (formula-structure-delete
                                :name "Formula structure: delete"
                                :command-table api:global-table) ()
  "结构编辑：删除当前格（根不可删）。"
  (define-structure-command formula-structure-delete "delete"
    (let ((formula (formula-edit-state-formula state)))
      (if (null (formula-edit-state-path state))
          (api:display-message "不能删整条公式的根。")
          (progn (formula-editor-delete state)
                 (structure-refresh formula "已删除当前结构"))))))

(api:define-user-command (formula-structure-type
                                :name "Formula structure: type content"
                                :command-table api:global-table) ()
  "结构编辑：在当前格键入文本（空文本就是空槽）。"
  (define-structure-command formula-structure-type "type"
    (let ((formula (formula-edit-state-formula state)))
      (let ((text (eikonal.clim:accept 'string :prompt "Type" :default "")))
        (formula-editor-type state text)
        (structure-refresh formula (format nil "已输入：~s" text))))))

(api:define-user-command (formula-structure-fraction
                                :name "Formula structure: wrap fraction"
                                :command-table api:global-table) ()
  "结构编辑：把当前格包成分数，可选填分母。"
  (define-structure-command formula-structure-fraction "fraction"
    (let* ((formula (formula-edit-state-formula state))
           (text (eikonal.clim:accept 'string
                                      :prompt "Denominator (empty for a slot)"
                                      :default ""))
           (denominator (if (zerop (length text))
                            (formula-empty-slot formula
                                                (formula-edit-state-path state))
                            (read-formula-expression "Denominator" text))))
      (formula-editor-wrap state :frac denominator)
      (structure-refresh formula "已包成分数"))))

(api:define-user-command (formula-structure-superscript
                                :name "Formula structure: wrap superscript"
                                :command-table api:global-table) ()
  "结构编辑：把当前格包成上标。"
  (define-structure-command formula-structure-superscript "superscript"
    (let* ((formula (formula-edit-state-formula state))
           (text (eikonal.clim:accept 'string
                                      :prompt "Superscript (empty for a slot)"
                                      :default ""))
           (script (if (zerop (length text))
                       (formula-empty-slot formula
                                           (formula-edit-state-path state))
                       (read-formula-expression "Superscript" text))))
      (formula-editor-wrap state :sup script)
      (structure-refresh formula "已包成上标"))))

(api:define-user-command (formula-structure-subscript
                                :name "Formula structure: wrap subscript"
                                :command-table api:global-table) ()
  "结构编辑：把当前格包成下标。"
  (define-structure-command formula-structure-subscript "subscript"
    (let* ((formula (formula-edit-state-formula state))
           (text (eikonal.clim:accept 'string
                                      :prompt "Subscript (empty for a slot)"
                                      :default ""))
           (script (if (zerop (length text))
                       (formula-empty-slot formula
                                           (formula-edit-state-path state))
                       (read-formula-expression "Subscript" text))))
      (formula-editor-wrap state :sub script)
      (structure-refresh formula "已包成下标"))))

(api:define-user-command (formula-structure-sqrt
                                :name "Formula structure: wrap square root"
                                :command-table api:global-table) ()
  "结构编辑：把当前格包成平方根。"
  (define-structure-command formula-structure-sqrt "sqrt"
    (let ((formula (formula-edit-state-formula state)))
      (formula-editor-wrap state :sqrt)
      (structure-refresh formula "已包成平方根"))))

;;; AT1.1：阵列行列命令。先只做 M-x / 调色板入口，不绑新键（键盘留给输入层）。

(api:define-user-command (formula-structure-insert-array-row-after
                                :name "Formula array: insert row after"
                                :command-table api:global-table) ()
  "在焦点所在阵列行之后插入一行空单元，焦点落新行的同一列。"
  (define-structure-command formula-structure-insert-array-row-after "array-insert-row-after"
    (let ((formula (formula-edit-state-formula state)))
      (formula-array-insert-row-after state)
      (structure-refresh formula "已在下方插入一行"))))

(api:define-user-command (formula-structure-delete-array-row
                                :name "Formula array: delete row"
                                :command-table api:global-table) ()
  "删掉焦点所在的阵列行（至少保留一行）。"
  (define-structure-command formula-structure-delete-array-row "array-delete-row"
    (let ((formula (formula-edit-state-formula state)))
      (formula-array-delete-row state)
      (structure-refresh formula "已删除当前行"))))

(api:define-user-command (formula-structure-insert-array-column-after
                                :name "Formula array: insert column after"
                                :command-table api:global-table) ()
  "在焦点所在阵列列之后插入一列空单元；:aligns 同步插入 :center。"
  (define-structure-command formula-structure-insert-array-column-after "array-insert-column-after"
    (let ((formula (formula-edit-state-formula state)))
      (formula-array-insert-column-after state)
      (structure-refresh formula "已在右侧插入一列"))))

(api:define-user-command (formula-structure-delete-array-column
                                :name "Formula array: delete column"
                                :command-table api:global-table) ()
  "删掉焦点所在的阵列列（至少保留一列）；:aligns 同步删除。"
  (define-structure-command formula-structure-delete-array-column "array-delete-column"
    (let ((formula (formula-edit-state-formula state)))
      (formula-array-delete-column state)
      (structure-refresh formula "已删除当前列"))))

(defun formula-text-offset-at-x (formula path x &optional stream)
  "Character offset in FORMULA's text leaf at PATH for pixel X, or NIL.

X is measured from the formula's left edge, in the same pixels the caller used
to hit-test the formula.  STREAM must be the stream the formula is drawn on when
the formula follows the text size (SCALE is NIL): otherwise the offset is
computed with the 10pt fallback and lands on the wrong character in a larger or
smaller body text.  Only a non-empty text leaf has a character offset;
everything else keeps offset 0."
  (multiple-value-bind (text kind)
      (formula-text-leaf-value (formula-path-value (formula-node formula)
                                                   path))
    (declare (ignore kind))
    (when (and text (plusp (length text)))
      (multiple-value-bind (node sx baseline)
          ;; Character positions follow the text's own box, not a reboxed
          ;; fraction/limit cell that may be wider than the glyphs.
          (formula-ink-box formula path)
        (declare (ignore baseline))
        (when node
          (let* ((scale (formula-effective-scale formula stream))
                 (width (formula-box-width node)))
            (when (plusp width)
              (let ((fraction (/ (- (/ x scale) sx) width)))
                (max 0 (min (length text)
                            (round (* fraction (length text)))))))))))))

(defun focus-formula-at (state formula x y stream)
  "Enter STATE's structural editor at the cell under (X, Y) in FORMULA.

X and Y are pixels from the formula's left edge and top (the click's local
offset).  The deepest tagged source box wins, so the `b' of a fraction's
numerator focuses `(0 1)' rather than the whole numerator; a point no tagged
box covers is the root."
  ;; A click ends the current typed run; COMMIT-EDIT may have replaced the
  ;; object, so keep following the identity-compatible current object.
  (formula-editor-flush-typing state)
  (let* ((current (formula-edit-state-formula state))
         (formula (if (and current
                           (eql (formula-identity current)
                                (formula-identity formula)))
                      current
                      formula))
         (path (formula-path-at-position formula x y stream))
         (offset (formula-text-offset-at-x formula path x stream)))
    (activate-structure-formula state formula)
    (formula-editor-focus state formula path (or offset 0))
    (structure-refresh-focus formula)))

(api:define-internal-command (com-formula-focus-at-pointer
                                :name "Focus the formula structure under the pointer"
                                :command-table api:global-table)
    ((formula 'math-formula) (x 'integer) (y 'integer) (stream 't))
  "Click inside a formula: enter the structural editor at the clicked cell.

The text pane's click handler calls INLINE-OBJECT-CLICK, whose formula method
below is the normal entry point; this command is the programmatic/M-x spelling.
X and Y are pixels from the formula's left edge and top."
  (let ((state (current-formula-edit-state)))
    (if state
        (focus-formula-at state formula x y stream)
        (api:display-message
         "公式结构编辑需要一个 document surface。"))))

(defun formula-edit-state-for-pane (pane)
  "PANE 所属 document surface 的公式编辑状态；不是编辑 surface 就 NIL。"
  (formula-edit-state-for-view pane :create t))

(defmethod api:inline-object-click ((object formula) pane line column x y)
  "A plain left click inside a formula enters the structural editor at that cell.

This is the direct-manipulation path: the text pane resolves the formula from
the layout (there is no presentation record to look up) and hands the object
its local pixel.  LINE and COLUMN name the formula's own buffer item; the
structural editor remembers the object in this pane's view state, so the
commands that follow work even though the text cursor need not be exactly on
it."
  (declare (ignore line column))
  (let ((state (or (formula-edit-state-for-pane pane)
                   (current-formula-edit-state))))
    (if state
        (progn
          (focus-formula-at state object (round x) (round y) pane)
          t)
        (progn
          (api:display-message
           "公式结构编辑需要一个 document surface。")
          nil))))

(defmethod api:inline-object-insert-character ((object formula) character)
  "Type CHARACTER into the focused formula cell instead of the buffer.

The state must also still own the document caret: C-a / C-e / a click can move
the caret off the formula while the structural editor stays active; without this
check the typed character went *into* the formula even though the caret was drawn
after it (found 2026-11-29 while auditing math-mode cursor movement).  The
command table already uses the same predicate (SESSION-COMMAND-TABLE-OVERRIDE)."
  (let ((state (current-formula-edit-state)))
    (when (and state
               (eq object (formula-edit-state-formula state))
               (formula-edit-state-caret-on-formula-p state))
      (handler-case
          (progn
            (formula-editor-type-character state character)
            (let ((hint (or (formula-completion-hint state)
                            (formula-typing-hint state))))
              (when hint
                (api:display-message "~a" hint)))
            t)
        (error (condition)
          (formula-editor-recover state)
          (api:display-message
           "这个输入没被接受：~a" condition)
          t)))))

(defmethod api:inline-object-newline ((object formula))
  "Enter while editing OBJECT: finish the formula and hand the caret past it.

The document editor inserts the line-break at the caret afterwards, so the break
lands *after* the formula instead of before it (user 2026-11-22: the formula was
being pushed onto the next line)."
  (let ((state (current-formula-edit-state)))
    (when (and state
               (eq object (formula-edit-state-formula state))
               (formula-edit-state-caret-on-formula-p state))
      (formula-editor-exit state))))

(defmethod api:inline-object-delete ((object formula) direction)
  "Backspace/Delete inside the focused formula cell.

DIRECTION is :BACKWARD for Backspace and :FORWARD for Delete (MI1 M3): the
forward key removes the character to the *right* of the text offset, or clears
the cell at the end of a leaf.  Once the root is an empty slot there is nothing
left to edit: the next key deletes the formula item itself (user 2026-11-24).

With no active formula editor, Backspace enters OBJECT at its right edge first
and then deletes; the document's plain Backspace must not swallow the whole
formula (user 2026-11-24).  C-Backspace/kill still deletes the item wholesale."
  (flet ((delete-in (state &optional (key direction))
           (when (and (formula-empty-value-p
                       (formula-node (formula-edit-state-formula state)))
                      (formula-editor-delete-formula state))
             (return-from api:inline-object-delete t))
           (handler-case
               (progn
                 (formula-editor-delete-key state key)
                 t)
             (error (condition)
               (formula-editor-recover state)
               (api:display-message
                "删除没被接受：~a" condition)
               t))))
    (let ((state (current-formula-edit-state)))
      (cond
        ;; C-Backspace / M-Backspace：整个数学环境一次删掉，不进去按字符删（用户 2026-12-25）。
        ((eq direction :object)
         (if (and state (eq object (formula-edit-state-formula state)))
             (formula-editor-delete-formula state)
             (let ((start (formula-node-delete object)))
               (when start
                 (let ((view-state (api:current-view-state)))
                   (when view-state
                     (%write-view-caret view-state start)))
                 (formula-refresh-session-pane
                  ; swallow-ok: 刷新 pane 的 session 探测失败只是少一次重画
                  (ignore-errors (api:current-document-session)))
                 t))))
        ((and state (eq object (formula-edit-state-formula state)))
         (delete-in state))
        ;; Backspace just after an unfocused formula: enter at its right edge,
        ;; then delete one cell.  The exact-object case above is the focused
        ;; formula; a caret on the formula's left edge keeps the ordinary
        ;; document behavior, so only the explicit right-side entry uses
        ;; :BACKWARD-ENTER.
        ((eq direction :backward-enter)
         (when (api:inline-object-enter object :left)
           (let ((state (current-formula-edit-state)))
             (when (and state (eq object (formula-edit-state-formula state)))
               (delete-in state :backward)))))
        (t nil)))))

(defun formula-selection-copy-object (state object)
  "A fresh formula for STATE's structural selection, or NIL.

Split from the generic so headless tests can pass the state they own; the
generic only supplies the current view's state."
  (when (and state
             (eq object (formula-edit-state-formula state))
             (formula-selection-paths state))
    (let ((value (formula-selection-clipboard-value
                  (formula-selection-values state))))
      (let ((*math-mnsymbol-p* (formula-mnsymbol-p object)))
        (make-math-formula value
                           :scale (formula-scale object)
                           :ink (formula-ink object)
                           :style (or (formula-style object) :display)
                           :mnsymbol-p (formula-mnsymbol-p object)
                           :mnsymbol-p-explicit
                           (formula-mnsymbol-p-explicit-p object))))))

(defun formula-selection-copy-value (state object)
  "STRING for a character range, a fresh formula for a cell range, or NIL.

Document-level copy uses this value: a string goes to the kill ring as text, a
formula as a one-node fragment."
  (when state
    (multiple-value-bind (start end) (formula-character-range state)
    (if start
        (let* ((formula (formula-edit-state-formula state))
               (path (formula-edit-state-path state))
               (text (nth-value 0 (formula-text-leaf-value
                                   (formula-path-value (formula-node formula)
                                                       path)))))
          (when (and text (eq object formula))
            (subseq text start end)))
        (formula-selection-copy-object state object)))))

(defmethod api:inline-object-undo ((object formula))
  "Undo the focused formula's last in-place edit; NIL lets buffer undo run."
  (let ((state (current-formula-edit-state)))
    (when (and state (eq object (formula-edit-state-formula state)))
      (formula-editor-undo state))))

(defmethod api:inline-object-redo ((object formula))
  "Redo the focused formula's last undone edit; NIL lets buffer redo run."
  (let ((state (current-formula-edit-state)))
    (when (and state (eq object (formula-edit-state-formula state)))
      (formula-editor-redo state))))

(defmethod api:inline-object-kill ((object formula))
  "C-k on a focused formula clears the current cell, keeping the slot.

Consume the key even when the cell is already empty: falling through to the
document kill would look for a visual line and could edit around the item while
the formula still owns its structural focus (CM2.2)."
  (let ((state (current-formula-edit-state)))
    (when (and state
               (eq object (formula-edit-state-formula state))
               (formula-edit-state-caret-on-formula-p state))
      (formula-editor-clear-cell state)
      t)))

(defmethod api:inline-object-paragraph ((object formula) direction)
  "C-UP / C-DOWN on a focused formula leaves the formula, then moves by paragraph.

Paragraph is a document unit, so the formula does not invent a by-cell jump.
Returning NIL lets the document paragraph motion run; deactivating first keeps
the document caret and the structural focus from disagreeing (CM2.2)."
  (declare (ignore direction))
  (let ((state (current-formula-edit-state)))
    (when (and state
               (eq object (formula-edit-state-formula state))
               (formula-edit-state-caret-on-formula-p state))
      (deactivate-structure-formula state)
      nil)))
