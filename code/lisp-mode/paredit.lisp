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
  ((report :initarg :report :reader paredit-unbalanced-report))
  (:report
   (lambda (condition stream)
     (format stream "PAREDIT_UNBALANCED: ~a；这次编辑已回滚。"
             (delimiter-report-message
              (paredit-unbalanced-report condition)))))
  (:documentation
   "The AI batch edit left a Lisp buffer with unbalanced parentheses, an
unterminated string or an unterminated block comment.  Signalled inside the
document transaction, so the caller's whole batch is rolled back."))

(defun ensure-paredit-mode (buffer)
  "Make PAREDIT-MODE active on BUFFER; answer the mode object."
  (let ((mode (base:find-mode 'paredit-mode)))
    (unless mode
      (error "PAREDIT_MODE_REQUIRED: paredit-mode 没有注册。"))
    (unless (base:minor-mode-active-p buffer mode)
      (base:enable-minor-mode buffer mode))
    mode))

(defun validate-lisp-edit-for-tool (document)
  "Validate an AI batch edit's final text in DOCUMENT.

No-op for a non-buffer or non-Lisp target.  For a Lisp buffer: force
PAREDIT-MODE on, then scan the whole plain-text projection.  Signal
PAREDIT-UNBALANCED when a parenthesis, string or block comment is left open or
mismatched.

Called inside EDITOR-APPLY-EDIT's transaction; the caller opens it with
:COMMIT-ON-ERROR NIL, so the error rolls the batch back and leaves no undo
entry.  The check runs after all ops, not after each one: a legal batch may be
temporarily unbalanced between its insertions.
"
  (when (and (typep document 'base:buffer)
             (eq (base:buffer-mode document) lisp-mode))
    (let* ((mode (ensure-paredit-mode document))
           (report (lisp-delimiter-scan
                    (doc:document-plain-text document))))
      (when report
        (let ((state (base:buffer-mode-state document mode)))
          (when state
            (setf (paredit-mode-state-last-report state) report)))
        (error 'paredit-unbalanced :report report))))
  document)
