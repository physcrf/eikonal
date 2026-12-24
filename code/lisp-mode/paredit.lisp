;;; PAREDIT.LISP --- the AI-facing structural policy for Lisp buffers.
;;;
;;; This is the enforcement half of paredit, not the interactive half.  The mode
;;; is a policy object that owns the delimiter scan; EDITOR-APPLY-EDIT calls
;;; VALIDATE-LISP-EDIT-FOR-TOOL after a batch has been applied and before the
;;; transaction commits.  A failed scan signals PAREDIT-UNBALANCED, which rolls
;;; the whole batch back -- the buffer is never left half-balanced.
;;;
;;; Human editing does not consult this mode.  The AI gate enables it on demand,
;;; so opening a .lisp file does not change the human keymap or mode line.
(cl:in-package #:eikonal.lisp-mode)

(defclass paredit-mode-state (base:mode-state)
  ((last-report :initform nil
                :accessor paredit-mode-state-last-report))
  (:documentation
   "Per-buffer PAREDIT-MODE state.  LAST-REPORT is the most recent structural
problem, kept for diagnostics; the first slice rescans on every AI batch, which
is cheap enough for writes that are not per-keystroke."))

(base:define-minor-mode paredit-mode
    (:description "Paredit"
     :lighter "Par"
     :state-class 'paredit-mode-state
     :documentation
     "AI Lisp edit policy: every batch edit must leave parentheses balanced.

This slice has no electric keys, slurp/barf or structural navigation.  It is
enabled by the editor's AI edit bridge for Lisp buffers, and it validates the
final text inside the edit transaction.  The mode line may show it; hiding it is
a separate, later concern.")
  nil)

(define-condition paredit-unbalanced (base:eikonal.error)
  ((code :initform "PAREDIT_UNBALANCED"
         :reader paredit-unbalanced-code)
   (report :initarg :report :reader paredit-unbalanced-report)
   (before-report :initarg :before-report
                  :initform nil
                  :reader paredit-unbalanced-before-report)
   (operation :initarg :operation :initform :edit
              :reader paredit-unbalanced-operation)
   (label :initarg :label :initform nil
          :reader paredit-unbalanced-label))
  (:report
   (lambda (condition stream)
     (let ((operation (paredit-unbalanced-operation condition))
           (label (paredit-unbalanced-label condition)))
       (format stream "PAREDIT_UNBALANCED: ~a；~a~@[（~a）~]~@[ 编辑前缓冲区已经不平衡（~a），这次编辑也没有把它修好。~]"
               (delimiter-report-message
                (paredit-unbalanced-report condition))
               (case operation
                 (:edit "这次编辑已回滚。")
                 (:eval "这次求值没有执行。")
                 (:compile "这次编译没有执行。")
                 (:source "这次源码修改没有执行。")
                 (otherwise "这次操作没有执行。"))
               label
               (and (eq operation :edit)
                    (paredit-unbalanced-before-report condition))
               (and (eq operation :edit)
                    (paredit-unbalanced-before-report condition)
                    (let ((before (paredit-unbalanced-before-report condition)))
                      (and before (delimiter-report-message before))))))))
  (:documentation
   "The AI batch edit left a Lisp buffer with unbalanced parentheses, an
unterminated string or an unterminated block comment.  Signalled inside the
document transaction, so the caller's whole batch is rolled back.

CODE is the stable contract string.  BEFORE-REPORT is the same scan of the
text as it was before the batch, when the caller could supply it: a non-NIL
value means the buffer was already unbalanced, so the message distinguishes
\"still broken\" from \"this edit broke it\"."))

(defun ensure-paredit-mode (buffer)
  "Make PAREDIT-MODE active on BUFFER; answer the mode object."
  (let ((mode (base:find-mode 'paredit-mode)))
    (unless mode
      (error "PAREDIT_MODE_REQUIRED: paredit-mode 没有注册。"))
    (unless (base:minor-mode-active-p buffer mode)
      (base:enable-minor-mode buffer mode))
    mode))

(defun validate-lisp-form-for-tool (text &key (operation :eval) label)
  "Reject an unbalanced Lisp form string before an eval/compile-side effect.

TEXT is scanned as a whole with the same tolerant delimiter scanner that
PAREDIT-MODE uses for buffer edits.  An unclosed string/comment, an extra `)`
or leftover opens signal PAREDIT-UNBALANCED with line/column and the count of
remaining opens; no evaluator or compiler is entered.  OPERATION selects the
report sentence (:eval/:compile); LABEL can name the form in a batch."
  (let ((report (lisp-delimiter-scan text)))
    (when report
      (error 'paredit-unbalanced
             :report report
             :operation operation
             :label label)))
  text)

(defun validate-lisp-edit-for-tool (document &key before-text)
  "Validate an AI batch edit's final text in DOCUMENT.

No-op for a non-buffer or non-Lisp target.  For a Lisp buffer: force
PAREDIT-MODE on, then scan the whole plain-text projection.  Signal
PAREDIT-UNBALANCED when a parenthesis, string or block comment is left open or
mismatched.

BEFORE-TEXT, when the caller has it, is scanned too.  Its report lands on the
condition so the message can say whether the buffer was already broken before
this batch or the batch introduced the imbalance.  The policy is still \"the
final text must balance\": an already-broken buffer is not a licence to leave it
broken.

Called inside EDITOR-APPLY-EDIT's transaction; the caller opens it with
:COMMIT-ON-ERROR NIL, so the error rolls the batch back and leaves no undo
entry.  The check runs after all ops, not after each one: a legal batch may be
temporarily unbalanced between its insertions.
"
  (when (and (typep document 'base:buffer)
             (eq (base:buffer-mode document) lisp-mode))
    (let* ((mode (ensure-paredit-mode document))
           (before-report (and before-text (lisp-delimiter-scan before-text)))
           (report (lisp-delimiter-scan
                    (doc:document-plain-text document))))
      (when report
        (let ((state (base:buffer-mode-state document mode)))
          (when state
            (setf (paredit-mode-state-last-report state) report)))
        (error 'paredit-unbalanced :report report :before-report before-report))))
  document)

(defun paredit-status (buffer)
  "PAREDIT-MODE status of BUFFER as a plist, for editor-mode / lisp-state.

Answers (:ACTIVE BOOLEAN :LAST-REPORT PLIST-OR-NIL).  The report is flattened
to the fields a model can read (kind/line/column/count/message); the struct
itself stays internal.  A nil report means the last AI batch passed.
"
  (let* ((mode (base:find-mode 'paredit-mode))
         (state (and mode (base:buffer-mode-state buffer mode)))
         (report (and state (paredit-mode-state-last-report state))))
    (list :active (and mode (base:minor-mode-active-p buffer mode) t)
          :last-report
          (when report
            (list :kind (delimiter-report-kind report)
                  :line (delimiter-report-line report)
                  :column (delimiter-report-column report)
                  :count (delimiter-report-count report)
                  :message (delimiter-report-message report))))))
