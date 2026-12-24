;;; Document transactions: the unit of change every edit goes through.
;;;
;;; The plan (documentation/document-model.md section 2.7) makes every edit a
;;; transaction: node edits (insert/delete/replace) and in-place object edits,
;;; plus a commit that notifies
;;; listeners once and a rollback that puts the document back.  The transaction
;;; itself is a value: it records the edits so the undo stack (UNDO.LISP) can
;;; apply them backwards later.
;;;
;;; An EDIT normally records node indices, not document positions: inverse application
;;; happens in reverse order, so by the time an edit is undone every later edit
;;; has already been reverted and the indices are the ones the edit saw.
;;; A DOCUMENT-OBJECT-EDIT is the exception: it records revert/redo closures
;;; (plus an optional KEY so consecutive typing coalesces into one undo step),
;;; because an in-place object edit does not change the node vector.
;;;
;;;   :insert   START, END = START + length(NODES); NODES inserted
;;;   :delete   START, END; REMOVED holds what was there
;;;   :replace  START, END; NODES inserted, REMOVED holds what was there
;;;
;;; A transaction also snapshots the annotation list before it starts (and the
;;; committed list, for redo).  Annotation arithmetic alone cannot restore a span
;;; that covered deleted text, so undo restores the snapshot; the trade-off is
;;; documented in UNDO.LISP.
;;;
;;; Transactions nest: an inner WITH-DOCUMENT-TRANSACTION on the same document
;;; joins the outer one (so one command is still one undo step).  A transaction
;;; cannot be opened on one document while another's is active - that would
;;; interleave two edit logs and make "undo one command" meaningless.
(cl:in-package #:eikonal.document)

;;; ---------------------------------------------------------------------------
;;; Edits
;;; ---------------------------------------------------------------------------

(defstruct (document-edit
             (:constructor make-document-edit
                 (&key kind (start 0) (end 0) nodes removed)))
  (kind :insert :read-only t)
  (start 0 :type (integer 0 *) :read-only t)
  (end 0 :type (integer 0 *) :read-only t)
  (nodes '() :type list :read-only t)
  (removed '() :type list :read-only t))

(defmethod print-object ((edit document-edit) stream)
  (print-unreadable-object (edit stream :type t)
    (format stream "~a ~d..~d (~d node~:p inserted, ~d removed)"
            (document-edit-kind edit)
            (document-edit-start edit)
            (document-edit-end edit)
            (length (document-edit-nodes edit))
            (length (document-edit-removed edit)))))

(defstruct (document-object-edit
             (:constructor make-document-object-edit
                 (&key revert redo)))
  "An in-place change to an object that stays in the same node slot.

Some document content mutates itself rather than being replaced as a node: a
formula's structural editor retypesets the same FORMULA object.  The document
core cannot know that object, so the producer supplies two closures; undo calls
REVERT, redo calls REDO.  Keeping the object identity is the whole point -- the
buffer item, its point and any editor state stay put.

KEY identifies that object (EQ).  Consecutive edits with the same non-NIL KEY
are coalesced into one entry by NOTE-DOCUMENT-OBJECT-EDIT and by the undo
amalgamation, so a typing run is one revert/redo instead of one per character."
  (revert nil :read-only t)
  (redo nil :read-only t)
  (key nil))

(defmethod print-object ((edit document-object-edit) stream)
  (print-unreadable-object (edit stream :type t)
    (format stream "object revert/redo ~s/~s"
            (document-object-edit-revert edit)
            (document-object-edit-redo edit))))

(defun make-keyed-document-object-edit (revert redo key)
  "A DOCUMENT-OBJECT-EDIT carrying KEY; the exported constructor keeps its two keys."
  (let ((edit (make-document-object-edit :revert revert :redo redo)))
    (setf (document-object-edit-key edit) key)
    edit))

(declaim (ftype (function (&optional t) t) current-document-transaction))

(defun note-document-object-edit (document revert redo &key key node-index)
  "Record an in-place object change in DOCUMENT's open transaction.

When KEY is non-NIL and the newest edit of the open transaction is an object
edit with the same KEY, keep its REVERT and replace only its REDO: the whole
run stays one undo step, and undo retypesets the object once instead of once per
keystroke.  NODE-INDEX names the edited node when the caller knows it; the
paragraph cache then invalidates only that node's paragraph.  Without it the
document-wide object epoch is advanced instead.  NIL REVERT and REDO means
"cache only": advance the layout fingerprint without recording an edit.

Answers true when a transaction was open (the normal command context); NIL is
fine outside one, e.g. an audit calling an editor function directly."
  (let ((transaction (current-document-transaction document)))
    ;; NIL REVERT/REDO is the cache-only spelling: invalidate layout (undo/redo
    ;; retypesets an object in place) but record no edit.
    (when (and transaction (or revert redo))
      (let ((top (first (document-transaction-edits transaction))))
        (if (and key
                 (document-object-edit-p top)
                 (eq (document-object-edit-key top) key))
            (setf (first (document-transaction-edits transaction))
                  (make-keyed-document-object-edit
                   (document-object-edit-revert top) redo key))
            (push (make-keyed-document-object-edit revert redo key)
                  (document-transaction-edits transaction)))))
    (note-document-edit-epoch document)
    (let ((node (and (integerp node-index)
                     (<= 0 node-index)
                     (< node-index (document-node-count document))
                     (document-node-at document node-index))))
      (if (and node (eq (node-kind node) :inline-object))
          (note-document-object-node-edit document node)
          ;; 调用方点不出节点（预览、外部插入、下标失效）：退回文档级 epoch，
          ;; 所有含行内对象的段落一起失效，宁慢勿脏。
          (note-document-object-edit-epoch document)))
    (not (null transaction))))

(defun merge-amalgamated-edits (new-edits old-edits)
  "NEW-EDITS followed by OLD-EDITS, coalescing the boundary object edits.

Both lists are newest first.  Consecutive typing commands each contribute one
object edit; without this merge the merged transaction would replay one
revert/redo per keystroke.  The merged entry keeps the older REVERT (the state
before the run) and the newer REDO (the state after it)."
  (let ((newest-new (car (last new-edits)))
        (newest-old (first old-edits)))
    (if (and (document-object-edit-p newest-new)
             (document-object-edit-p newest-old)
             (document-object-edit-key newest-new)
             (eq (document-object-edit-key newest-new)
                 (document-object-edit-key newest-old)))
        (append (butlast new-edits)
                (list (make-keyed-document-object-edit
                       (document-object-edit-revert newest-old)
                       (document-object-edit-redo newest-new)
                       (document-object-edit-key newest-new)))
                (rest old-edits))
        (append new-edits old-edits))))

;;; ---------------------------------------------------------------------------
;;; Transactions
;;; ---------------------------------------------------------------------------

(defgeneric document-change-state (document)
  (:documentation
   "An opaque snapshot of the document's changeable side state: the annotation
list for SIMPLE-DOCUMENT, the decoration list for a buffer.  Transactions store
it and undo/rollback put it back; the document core never looks inside.")
  (:method ((document t))
    (document-annotations document)))

(defgeneric (setf document-change-state) (state document)
  (:method (state (document t))
    (setf (document-annotations document) state)))

(defgeneric document-content-snapshot (document)
  (:documentation
   "An O(1) snapshot of DOCUMENT's mutable content: the node vector plus the
change state (annotations for SIMPLE-DOCUMENT, decorations for a buffer).

The storage replaces these objects instead of mutating them in place, so the
snapshot is only two references.  A document that cannot answer NIL is treated
as \"no snapshot\" and rollback falls back to replaying the edit log.")
  (:method ((document t))
    nil))

(defgeneric restore-document-content (document snapshot)
  (:documentation
   "Put DOCUMENT's node vector and change state back to SNAPSHOT.  Only used on
the abnormal path (transaction rollback, failed undo); committed transactions
keep the inverse-edit log instead, so no old vector is retained for undo.")
  (:method ((document t) snapshot)
    (declare (ignore snapshot))
    document))

(defclass document-transaction ()
  ((document :initarg :document :reader document-transaction-document)
   ;; Newest edit first; UNDO.LISP reverses it when walking backwards.
   (edits :initform '() :accessor document-transaction-edits)
   (annotations-before :initarg :annotations-before
                       :reader document-transaction-annotations-before)
   (annotations-after :initform nil
                      :accessor document-transaction-annotations-after)
   (committed-p :initform nil :accessor document-transaction-committed-p)
   ;; 产生这条事务的 session 的光标（提交前/后）。撤销/重做把它放回去，光标不会
   ;; 停在旧偏移上（文本编辑的 edit 只记节点下标，恢复不出字符级位置）。
   (caret-before :initform nil :accessor document-transaction-caret-before)
   (caret-after :initform nil :accessor document-transaction-caret-after)
   ;; The document session that produced this transaction's edits, or NIL when it
   ;; was edited outside a session (a command on a line-view buffer, a script, an
   ;; audit).  SESSION-UNDO uses it to answer "may this pane undo the top entry?":
   ;; the per-document stack is shared, and only its owner may walk it back.
   ;; Consecutive typing is merged by the buffer's commit, which keeps the first
   ;; transaction as the entry; its owner therefore stays the typing session.
   (owner :initarg :owner :initform nil :accessor document-transaction-owner)
   ;; T for transactions created by a typing/amalgamating command; the commit
   ;; may merge consecutive ones into a single undo entry.
   (amalgamate-p :initarg :amalgamate-p :initform nil
                 :reader document-transaction-amalgamate-p)))

(defmethod print-object ((transaction document-transaction) stream)
  (print-unreadable-object (transaction stream :type t)
    (format stream "~d edit~:p~:[~; (committed)~]"
            (length (document-transaction-edits transaction))
            (document-transaction-committed-p transaction))))

(define-condition document-transaction-error (document-error eikonal.conditions:eikonal-bug)
  ((active-document :initarg :active-document :initform nil
                    :reader document-transaction-error-active-document)
   ;; 注意：HANDLER-CASE 的 handler 在栈已经退到 handler 之后才跑，读动态的
   ;; *DOCUMENT-TRANSACTION-STACK* 会看到 0；所以 signal 时把现场存进条件。
   (transaction-depth :initarg :transaction-depth :initform 0
                      :reader document-transaction-error-depth)
   (transaction-stack :initarg :transaction-stack :initform '()
                      :reader document-transaction-error-stack))
  (:report
   (lambda (condition stream)
     (format stream
             "另有一个 document 事务正在运行（~a）；事务不能跨 document 嵌套（当前事务栈深 ~d~@[：~{~a~^ → ~}~]）。"
             (type-of (document-transaction-error-active-document condition))
             (document-transaction-error-depth condition)
             (document-transaction-error-stack condition))))
  (:documentation
   "Signalled when a transaction is opened on one document while another
document's transaction is active.  Two interleaved edit logs cannot be undone
as one command."))

(define-condition document-edit-outside-transaction (document-error)
  ((operation :initarg :operation :initform nil
              :reader document-edit-outside-transaction-operation)
   (call-site :initarg :call-site :initform nil
              :reader document-edit-outside-transaction-call-site))
  (:report
   (lambda (condition stream)
     (let ((document (document-error-document condition)))
       (format stream
               "~a 在 document 事务之外调用（document ~a，revision ~a）；*strict-document-transactions* 要求先开事务。~@[~%调用点：~%~a~]"
               (document-edit-outside-transaction-operation condition)
               (and document (type-of document))
               (and document (ignore-errors (document-revision document))) ; swallow-ok: report path
               (document-edit-outside-transaction-call-site condition)))))
  (:documentation
   "GT1.7（2026-11-30）：dev 模式的严格事务检查。默认关闭；打开后从
`DOCUMENT-INSERT` / `-DELETE` / `-REPLACE` 入口在事务外调用会报这个条件，报告里带
document 类型、revision 与调用点。生产路径仍允许隐式事务（见 WITH-DOCUMENT-EDIT）。"))

(define-condition document-state-error (document-error)
  ((operation :initarg :operation :initform nil
              :reader document-state-error-operation)
   (document :initarg :document :initform nil
             :reader document-state-error-document)
   (revision :initarg :revision :initform nil
             :reader document-state-error-revision))
  (:report
   (lambda (condition stream)
     (format stream
             "document 状态不允许 ~a（document ~s，revision ~a）。"
             (document-state-error-operation condition)
             (document-state-error-document condition)
             (document-state-error-revision condition))))
  (:documentation
   "ER2.1：模型层状态错（无事务时记录编辑、事务内 undo/redo 等）。
字段是 operation/document/revision，调用方按类型捕获，不必解析 :report。"))

(define-condition document-commit-error (document-error eikonal.conditions:eikonal-bug)
  ((original :initarg :original :initform nil :reader document-commit-error-original)
   (commit-error :initarg :commit-error :initform nil
                 :reader document-commit-error-commit-error))
  (:report
   (lambda (condition stream)
     (format stream
             "document 事务提交失败，原始错误被保留：~%  原始：~a~%  提交：~a"
             (document-commit-error-original condition)
             (document-commit-error-commit-error condition))))
  (:documentation
   "TX1.4：COMMIT-ON-ERROR 路径上提交自己 signal 时，两个现场一起留在这个条件里，
不再让提交错误盖掉原始错误。"))

(define-condition thread-ownership-error (document-error eikonal.conditions:eikonal-bug)
  ((operation :initarg :operation :initform nil
              :reader thread-ownership-error-operation)
   (owner-thread :initarg :owner-thread :initform nil
                 :reader thread-ownership-error-owner-thread)
   (current-thread :initarg :current-thread :initform nil
                   :reader thread-ownership-error-current-thread))
  (:report
   (lambda (condition stream)
     (format stream
             "~a 在 document 事务所属线程之外调用：context 建在 ~a，当前 ~a。~
              document 编辑必须留在创建它的线程（TX1.3）。"
             (thread-ownership-error-operation condition)
             (thread-ownership-error-owner-thread condition)
             (thread-ownership-error-current-thread condition))))
  (:documentation
   "TX1.3：strict 模式下，跨线程用同一个 document 事务上下文编辑时报这个条件。
默认模式只在第一次跨线程时 warn 一次。"))

(defvar *thread-ownership-warned-p* nil
  "Non-strict mode warns once for the first cross-thread edit instead of every time.")

(defstruct (document-context
             (:constructor make-document-context
                 (&key transaction stack content-before amalgamate-p strict-p
                       (undo-recording-p t) owner thread)))
  "一次动态绑定的 document 事务上下文：TX1.1 起只有一个 *DOCUMENT-CONTEXT*。

事务、栈、内容快照、命令合并开关、严格检查与 undo 记录都在这一个值里；挂起
（CALL-WITH-DOCUMENT-TRANSACTION-SUSPENDED）就是换一个空 context，不用挑字段。
THREAD 是创建它的线程，TX1.3 的线程归属检查读它。"
  transaction
  (stack '())
  content-before
  (amalgamate-p nil)
  (strict-p nil)
  (undo-recording-p t)
  owner
  thread)

(defvar *document-context* nil
  "当前线程动态绑定的 DOCUMENT-CONTEXT，或 NIL（没有事务上下文）。

仍然是 defvar special（每线程一份动态绑定），不是全局状态；跨文件使用前先
`(declaim (special *document-context*))`。TX1.1 之前这里是四个独立的 special。")

(defun %make-document-context (&key transaction stack content-before
                                    amalgamate-p owner)
  "A context snapshotting the current strict/undo configuration.

Strictness and undo recording are copied in at creation, so a command that starts
strict (or with undo off) keeps that answer even if the globals are later setf'd
in the middle of the transaction."
  (make-document-context
   :transaction transaction
   :stack stack
   :content-before content-before
   :amalgamate-p amalgamate-p
   :strict-p *strict-document-transactions*
   :undo-recording-p *document-undo-recording*
   :owner owner
   :thread sb-thread:*current-thread*))

(defun %context-transaction ()
  (and *document-context* (document-context-transaction *document-context*)))

(defun %context-stack ()
  (if *document-context* (document-context-stack *document-context*) '()))

(defun %context-content-before ()
  (and *document-context* (document-context-content-before *document-context*)))

(defun %context-strict-p ()
  (if *document-context*
      (document-context-strict-p *document-context*)
      *strict-document-transactions*))

(defun %context-undo-recording-p ()
  (if *document-context*
      (document-context-undo-recording-p *document-context*)
      *document-undo-recording*))

(defvar *strict-document-transactions* nil
  "GT1.7：T 时 DOCUMENT-INSERT / -DELETE / -REPLACE 必须在已开的事务里调用。
默认 NIL，保留「implicit transaction」契约（单次 API 调用自己开事务）。")

(defun document-transaction-depth ()
  "当前线程的事务栈深度（没有事务时为 0）。"
  (length (%context-stack)))

(defun %edit-call-site ()
  "调用点的前几帧，只在严格事务检查失败时取（平时不付这个成本）。"
  (with-output-to-string (stream)
    (ignore-errors ; swallow-ok: diagnostic backtrace, not data
      (sb-debug:print-backtrace :stream stream :count 10))))


(defvar *document-undo-recording* t
  "NIL 时提交事务不压撤销栈（派生刷新/只读镜像用）。revision 与通知照常。
事务创建时把这个值复制进 DOCUMENT-CONTEXT；事务内部读 context。")

(defun current-document-transaction (&optional document)
  "The open transaction of DOCUMENT (or of whatever is open when DOCUMENT is NIL)."
  (let ((transaction (%context-transaction)))
    (when (and transaction
               (or (null document)
                   (eq (document-transaction-document transaction) document)))
      transaction)))

(defun check-document-edit-entry (document operation)
  "GT1.7 + TX1.3：严格事务模式下要求 DOCUMENT 已有打开的事务，且编辑留在
context 的线程里。

线程规则：context 创建时记线程；strict 下在不同线程编辑直接报
THREAD-OWNERSHIP-ERROR，非 strict 只在第一次 warn（避免每条命令刷日志）。
没有 context（事务外）时线程检查跳过——事务外本来就会走 implicit transaction。
"
  (let ((context *document-context*))
    (when context
      (let ((owner (document-context-thread context))
            (current sb-thread:*current-thread*))
        (unless (eq owner current)
          (if (%context-strict-p)
              (error 'thread-ownership-error
                     :document document
                     :operation operation
                     :owner-thread owner
                     :current-thread current)
              (unless *thread-ownership-warned-p*
                (setf *thread-ownership-warned-p* t)
                (warn "document 事务上下文建在 ~a，却从 ~a 编辑（~a）；~
                       document 编辑应留在创建它的线程。"
                      owner current operation))))))
    (when (and (%context-strict-p)
               (not (current-document-transaction document)))
      (error 'document-edit-outside-transaction
             :document document
             :operation operation
             :call-site (%edit-call-site)))))

(defmethod document-insert :before (document position nodes)
  (declare (ignore position nodes))
  (check-document-edit-entry document 'document-insert))

(defmethod document-delete :before (document range)
  (declare (ignore range))
  (check-document-edit-entry document 'document-delete))

(defmethod document-replace :before (document range nodes)
  (declare (ignore range nodes))
  (check-document-edit-entry document 'document-replace))

(defgeneric document-transaction-commit (document transaction)
  (:documentation
   "Called once, on the outermost transaction, after its body returns normally.
Runs the change notification and records the transaction in the undo history.")
  (:method ((document t) (transaction document-transaction))
    (declare (ignore transaction))
    (error "~s 不支持 document 事务提交。" (type-of document))))

(defgeneric document-transaction-rollback (document transaction)
  (:documentation
   "Called when the body of a transaction signals.  Applies the inverse edits and
restores the annotation snapshot; must leave the document as it was before.")
  (:method ((document t) (transaction document-transaction))
    (declare (ignore transaction))
    (error "~s 不支持 document 事务回滚。" (type-of document))))

(defun call-with-document-transaction (document function)
  "Run FUNCTION as one transaction on DOCUMENT.

Inside another transaction on the same document this joins the outer one; inside
another document's transaction it signals DOCUMENT-TRANSACTION-ERROR."
  (let ((context *document-context*)
        (current (current-document-transaction document)))
    (cond (current
           ;; 并联进外层事务，但栈里仍记一层，错误报告能看到嵌套深度。
           (let ((*document-context*
                   (%make-document-context
                    :transaction current
                    :stack (cons current (document-context-stack context))
                    :content-before (document-context-content-before context)
                    :amalgamate-p (document-context-amalgamate-p context)
                    :owner (document-context-owner context))))
             ;; %MAKE-DOCUMENT-CONTEXT 复制严格/undo 配置时读的是全局；嵌套时外层
             ;; context 的答案才是准的，显式覆盖。
             (setf (document-context-strict-p *document-context*)
                   (document-context-strict-p context)
                   (document-context-undo-recording-p *document-context*)
                   (document-context-undo-recording-p context))
             (funcall function)))
          ((and context
                (document-context-transaction context)
                (not (eq (document-transaction-document
                          (document-context-transaction context))
                         document)))
           (error 'document-transaction-error
                  :document document
                  :active-document (document-transaction-document
                                    (document-context-transaction context))
                  :transaction-depth (length (document-context-stack context))
                  :transaction-stack (mapcar #'type-of
                                             (document-context-stack context))))
          (t
           (let ((transaction (make-instance 'document-transaction
                                             :document document
                                             :annotations-before
                                             (document-change-state document)))
                 (snapshot (document-content-snapshot document))
                 (completed-p nil))
             (let ((*document-context*
                     (%make-document-context
                      :transaction transaction
                      :stack (list transaction)
                      :content-before snapshot)))
               ;; UNWIND-PROTECT, not HANDLER-CASE: a non-local exit (THROW,
               ;; RETURN-FROM through the body) must roll back too, not leave the
               ;; document changed with no notification and no history.
               (unwind-protect
                    (multiple-value-prog1 (funcall function)
                      (setf completed-p t)
                      (document-transaction-commit document transaction))
                 (unless completed-p
                   (document-transaction-rollback document transaction)))))))))

(defun call-with-document-transaction-suspended (function &optional document)
  "Run FUNCTION with the current document transaction temporarily suspended.

This is for **derived** documents: a projection (the chat transcript document is
one) can be rebuilt while a command's transaction is open on the user's buffer.
The projection then opens and commits its own transaction, and the outer
transaction resumes unchanged afterwards -- the two edit logs never interleave,
so the reason for the cross-document guard does not apply.

When DOCUMENT is given it must differ from the open transaction's document: this
function must never be used to edit the document the outer transaction belongs
to (those edits have to stay in that transaction, or undo grouping breaks).
Passing it makes the contract checkable instead of comment-only."
  (when (and document
             (%context-transaction)
             (eq (document-transaction-document (%context-transaction)) document))
    (error "不能挂起 DOCUMENT 自己的事务：~a 的编辑必须留在外层事务里。"
           (type-of document)))
  ;; G2：挂起是一步 —— 换一个没有事务、没有栈的 context；深度在里面是 0，外层
  ;; 恢复后深度不变。严格/undo 配置沿用外层，避免挂起期间悄悄换语义。
  (let* ((outer *document-context*)
         (*document-context*
           (%make-document-context
            :transaction nil
            :stack '()
            :content-before nil)))
    (when outer
      (setf (document-context-strict-p *document-context*)
            (document-context-strict-p outer)
            (document-context-undo-recording-p *document-context*)
            (document-context-undo-recording-p outer)
            (document-context-amalgamate-p *document-context*)
            (document-context-amalgamate-p outer)))
    (funcall function)))

(defun call-with-document-command-transaction (document function &key amalgamate
                                                                    commit-on-error
                                                                    owner)
  "Run FUNCTION in a transaction that commits on normal return.

The command loop uses this: a command's document edits become one transaction
(one notification, one undo entry).  If the body signals, COMMIT-ON-ERROR
decides: true leaves the half-done edits and commits them (they become one undo
entry, so C-_ still takes them back); false rolls the document back, so an
error never leaves uncommitted edits outside the undo history.

OWNER is the document session that should be allowed to undo/redo the entry
(SESSION-UNDO only walks entries it owns).  A command that edits through a
session must pass it, or C-_ will skip its own edit (2026-11-21)."
  (if (current-document-transaction document)
      (progn
        (when (and owner
                   (null (document-transaction-owner
                          (current-document-transaction document))))
          (setf (document-transaction-owner
                 (current-document-transaction document))
                owner))
        (funcall function))
      (let ((transaction (make-instance 'document-transaction
                                        :document document
                                        :amalgamate-p amalgamate
                                        :owner owner
                                        :annotations-before
                                        (document-change-state document)))
            (snapshot (document-content-snapshot document)))
        (let ((*document-context*
                (%make-document-context
                 :transaction transaction
                 :stack (list transaction)
                 :content-before snapshot
                 :amalgamate-p amalgamate
                 :owner owner))
              (completed nil)
              (body-error nil))
          (unwind-protect
               (handler-case
                   (prog1 (funcall function)
                     (setf completed t))
                 (error (condition)
                   (setf body-error condition)
                   (error condition)))
            (cond (completed
                   (document-transaction-commit document transaction))
                  (commit-on-error
                   ;; TX1.4：提交自己 signal 时不能盖掉原始错误：两个现场都放进
                   ;; DOCUMENT-COMMIT-ERROR，报告里各打印一行。
                   (handler-case
                       (document-transaction-commit document transaction)
                     (error (commit-error)
                       (error 'document-commit-error
                              :document document
                              :original body-error
                              :commit-error commit-error))))
                  (t
                   (document-transaction-rollback document transaction))))))))

(defmacro with-document-command-transaction ((document) &body body)
  "Like WITH-DOCUMENT-TRANSACTION, but COMMIT-ON-ERROR decides the error path
(see CALL-WITH-DOCUMENT-COMMAND-TRANSACTION); the default rolls back."
  `(call-with-document-command-transaction ,document (lambda () ,@body)))

(defmacro with-document-transaction ((document) &body body)
  "Run BODY as one transaction on DOCUMENT: one revision, one notification, one
undo step.  An error rolls the document back and re-signals."
  `(call-with-document-transaction ,document (lambda () ,@body)))

(defmacro with-document-edit ((document) &body body)
  "Run BODY as a transaction when none is open, or as part of the open one.

A document's edit methods use this so an edit outside WITH-DOCUMENT-TRANSACTION
is still one transaction (and one undo step).  DOCUMENT is evaluated once:
the form may be a side-effecting expression, not only a variable."
  (let ((document-var (gensym "DOCUMENT")))
    `(let ((,document-var ,document))
       (if (current-document-transaction ,document-var)
           (progn ,@body)
           (call-with-document-transaction ,document-var (lambda () ,@body))))))

(defun document-note-edit (document edit)
  "Record EDIT in DOCUMENT's open transaction.  Edits never happen outside one."
  (let ((transaction (current-document-transaction document)))
    (unless transaction
      (error 'document-state-error
             :document document
             :operation 'document-note-edit
             :revision (document-revision document)))
    ;; Shape validators run only when the edit adds/removes a block.  Plain
    ;; top-level text typing stays on the fast path; nested block rebuilds and
    ;; structural inserts re-check the whole sequence before the transaction can
    ;; commit (a validator error rolls the transaction back).
    (when (some (lambda (node)
                  (eq (node-kind node) :block))
                (append (document-edit-nodes edit)
                        (document-edit-removed edit)))
      (validate-document-shapes (document-nodes document)))
    (push edit (document-transaction-edits transaction))
    (note-document-edit-epoch document)
    edit))
