;;; state.lisp --- registry state providers for live-image rollback (RG1).
;;;
;;; selfmod must stay below mode/document/editor and therefore cannot know their
;;; registry variables.  Upper systems register a provider here: SNAPSHOT returns
;;; an in-memory value and RESTORE puts that value back.  Snapshot capture is
;;; all-or-nothing; restore keeps going after one provider fails and reports each
;;; provider's result instead of hiding a partial rollback behind a boolean.

(in-package #:eikonal.selfmod)

(define-condition selfmod-state-snapshot-error (error)
  ((provider-id :initarg :provider-id :reader selfmod-state-snapshot-error-provider-id)
   (cause :initarg :cause :reader selfmod-state-snapshot-error-cause))
  (:report
   (lambda (condition stream)
     (format stream "SELFMOD_STATE_SNAPSHOT: provider ~s failed: ~a"
             (selfmod-state-snapshot-error-provider-id condition)
             (selfmod-state-snapshot-error-cause condition)))))

(defstruct (state-provider
             (:constructor %make-state-provider (id owner snapshot restore))
             (:copier nil)
             (:predicate state-provider-p))
  "One upper-system registry pair: SNAPSHOT captures state, RESTORE reinstates it."
  (id nil :read-only t)
  (owner nil :read-only t)
  (snapshot nil :read-only t)
  (restore nil :read-only t))

(defun selfmod-state-provider-p (object)
  (state-provider-p object))

(defun selfmod-state-provider-id (provider)
  (state-provider-id provider))

(defun selfmod-state-provider-owner (provider)
  (state-provider-owner provider))

(defun selfmod-state-provider-snapshot (provider)
  (state-provider-snapshot provider))

(defun selfmod-state-provider-restore (provider)
  (state-provider-restore provider))

(defvar *state-providers* '()
  "State providers in registration order.  Restore walks this list backwards.")

(defvar *state-snapshot-generation* 0
  "Monotonic in-memory snapshot generation; never persisted across restarts.")

(defun selfmod-register-state-provider (id &key owner snapshot restore)
  "Register (or replace) the state provider for ID.

Replacing an existing ID keeps its registration position, so a hot reload of the
provider code does not reorder dependencies.  SNAPSHOT and RESTORE must be
functions of zero/one argument respectively."
  (unless (or (keywordp id) (symbolp id) (and (stringp id) (plusp (length id))))
    (error "SELFMOD_STATE_PROVIDER: id 必须是关键字、符号或非空字符串：~s" id))
  (unless (functionp snapshot)
    (error "SELFMOD_STATE_PROVIDER: ~s 的 snapshot 不是函数：~s" id snapshot))
  (unless (functionp restore)
    (error "SELFMOD_STATE_PROVIDER: ~s 的 restore 不是函数：~s" id restore))
  (let* ((provider (%make-state-provider id owner snapshot restore))
         (existing (find id *state-providers*
                         :key #'selfmod-state-provider-id :test #'equal)))
    (if existing
        (setf *state-providers*
              (loop for item in *state-providers*
                    collect (if (eq item existing) provider item)))
        (setf *state-providers* (append *state-providers* (list provider))))
    provider))

(defun selfmod-unregister-state-provider (id)
  "Remove the provider for ID.  Returns true when one was registered."
  (let ((before (length *state-providers*)))
    (setf *state-providers*
          (remove id *state-providers*
                  :key #'selfmod-state-provider-id :test #'equal))
    (/= before (length *state-providers*))))

(defun selfmod-list-state-providers ()
  "Registered providers as read-only rows for introspection."
  (loop for provider in *state-providers*
        collect (list :id (selfmod-state-provider-id provider)
                      :owner (selfmod-state-provider-owner provider)
                      :snapshot (and (functionp
                                      (selfmod-state-provider-snapshot provider))
                                     t)
                      :restore (and (functionp
                                     (selfmod-state-provider-restore provider))
                                    t))))

(defstruct (state-snapshot
             (:constructor %make-state-snapshot (entries taken-at generation))
             (:copier nil)
             (:predicate state-snapshot-p))
  "In-memory registry snapshot: ordered (provider-id . value) entries."
  (entries nil :read-only t)
  (taken-at 0 :read-only t)
  (generation 0 :read-only t))

(defun selfmod-state-snapshot-p (object)
  (state-snapshot-p object))

(defun selfmod-state-snapshot-entries (snapshot)
  (state-snapshot-entries snapshot))

(defun selfmod-state-snapshot-taken-at (snapshot)
  (state-snapshot-taken-at snapshot))

(defun selfmod-state-snapshot-generation (snapshot)
  (state-snapshot-generation snapshot))

(defun selfmod-snapshot-live-state ()
  "Capture every registered provider's state, in registration order.

If any provider's snapshot signals, the whole snapshot signals
SELFMOD-STATE-SNAPSHOT-ERROR; partial snapshots are never returned."
  (let ((entries '()))
    (dolist (provider *state-providers*)
      (let ((id (selfmod-state-provider-id provider)))
        (handler-case
            (push (cons id (funcall (selfmod-state-provider-snapshot provider)))
                  entries)
          (error (condition)
            (error 'selfmod-state-snapshot-error
                   :provider-id id :cause condition)))))
    (%make-state-snapshot (nreverse entries)
                          (get-universal-time)
                          (incf *state-snapshot-generation*))))

(defun selfmod-restore-live-state (snapshot)
  "Restore SNAPSHOT's providers in reverse registration order.

Returns a plist (:STATUS :COMPLETE/:PARTIAL/:FAILED :PROVIDERS results
:TAKEN-AT time).  Every result row has :ID, :STATUS (:RESTORED, :FAILED or
:MISSING-PROVIDER), and a :CONDITION/:MESSAGE when it did not restore.  Failure
does not stop the remaining providers, and missing providers are reported
rather than skipped."
  (unless (state-snapshot-p snapshot)
    (error "SELFMOD_STATE_RESTORE: ~s 不是 state-snapshot" snapshot))
  (let ((results '()))
    (dolist (entry (reverse (copy-list (selfmod-state-snapshot-entries snapshot))))
      (let* ((id (car entry))
             (value (cdr entry))
             (provider (find id *state-providers*
                             :key #'selfmod-state-provider-id :test #'equal)))
        (push
         (if (null provider)
             (list :id id :status :missing-provider
                   :message "no registered provider at restore time")
             (handler-case
                 (progn
                   (funcall (selfmod-state-provider-restore provider) value)
                   (list :id id :status :restored))
               (error (condition)
                 (list :id id :status :failed
                       :condition (princ-to-string condition)))))
         results)))
    (let* ((results (nreverse results))
           (bad (remove-if (lambda (row)
                             (eq :restored (getf row :status)))
                           results)))
      (list :status (cond
                      ((null results) :complete)
                      ((null bad) :complete)
                      ((= (length bad) (length results)) :failed)
                      (t :partial))
            :providers results
            :taken-at (selfmod-state-snapshot-taken-at snapshot)
            :generation (selfmod-state-snapshot-generation snapshot)))))

(defun selfmod-state-coverage (snapshot result)
  "Classify registry-state rollback for repair output.

Returns :NOT-CAPTURED when no snapshot exists, otherwise maps the restore result
to :RESTORED / :PARTIAL / :FAILED.  This is independent of
SELFMOD-DEFINITION-COVERAGE: function definitions and registry tables are two
separate layers and must be reported separately."
  (cond
    ((null snapshot) :not-captured)
    ((null result) :failed)
    (t (case (getf result :status)
         (:complete :restored)
         (:partial :partial)
         (:failed :failed)
         (t :not-captured)))))
