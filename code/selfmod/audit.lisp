;;; audit.lisp --- append-only self-modification audit and modification records.
;;;
;;; The in-image store is a best-effort record.  It is deliberately a separate
;;; append-only file, not mixed into the image state: an agent change must not
;;; silently disappear from the history when the image restarts.  A future
;;; external TCB (SE1.1 target shape) owns the same files and makes them
;;; unwritable from the worker; until then this is tool-level evidence.

(in-package #:eikonal.selfmod)

(defvar *selfmod-agent-operation* nil
  "Bound to T around an agent tool execution; NIL for the owner's UI commands.

In-image checks use it to keep a user-requested agent edit on the same
no-agent-write side of the boundary as every other agent path.  The external
TCB is still the real boundary (SE1.1).")

(defvar *selfmod-audit-lock*
  (bt:make-lock "eikonal selfmod audit")
  "Serializes append-only audit writes across worker/frame threads.")

(defun selfmod-state-directory ()
  "State directory used by eikonal: EIKONAL_STATE_DIR, else ~/.eikonal.d/."
  (let ((env (uiop:getenv "EIKONAL_STATE_DIR")))
    (uiop:ensure-directory-pathname
     (if (and env (plusp (length env)))
         (uiop:parse-native-namestring env)
         (merge-pathnames ".eikonal.d/" (user-homedir-pathname))))))

(defun selfmod-audit-directory ()
  "Directory that holds the self-modification audit, restart and approval data."
  (merge-pathnames "selfmod/" (selfmod-state-directory)))

(defun selfmod-audit-file ()
  (merge-pathnames "audit.sexp" (selfmod-audit-directory)))

(defun selfmod-modification-file ()
  (merge-pathnames "modifications.sexp" (selfmod-audit-directory)))

(defun selfmod-approval-file ()
  (merge-pathnames "approvals.sexp" (selfmod-audit-directory)))

(defun %selfmod-append-sexp (file plist)
  "Append one readable plist to FILE under the selfmod lock."
  (ensure-directories-exist file)
  (bt:with-lock-held (*selfmod-audit-lock*)
    (with-open-file (out file :direction :output :if-exists :append
                              :if-does-not-exist :create
                              :external-format :utf-8)
      (let ((*print-readably* t)
            (*print-circle* t)
            (*print-pretty* nil))
        (prin1 plist out)
        (terpri out))))
  plist)

(defun %selfmod-read-sexps (file limit)
  "Read up to the last LIMIT top-level forms from FILE; newest last.
Malformed tails are ignored instead of breaking the whole history."
  (when (probe-file file)
    (handler-case
        (with-open-file (in file :direction :input :external-format :utf-8)
          (let ((*read-eval* nil)
                (forms '()))
            (loop for form = (read in nil :eof)
                  until (eq form :eof)
                  do (push form forms))
            (let ((ordered (nreverse forms)))
              (if (and limit (> (length ordered) limit))
                  (last ordered limit)
                  ordered))))
      (error () '()))))

(defun selfmod-record-audit (plist)
  "Append audit entry PLIST (a plist) to the self-modification audit.

The entry gets an :AT universal time unless present.  This is intentionally
called on both denials and owner-side changes: a denial must be visible, not
only an allowed edit."
  (let ((entry (if (getf plist :at)
                   plist
                   (append plist (list :at (get-universal-time))))))
    (%selfmod-append-sexp (selfmod-audit-file) entry)
    entry))

(defun selfmod-read-audit (&key (limit 50))
  "Return up to LIMIT newest audit entries, newest last."
  (let ((entries (%selfmod-read-sexps (selfmod-audit-file) limit)))
    (if (and limit (> (length entries) limit))
        (last entries limit)
        entries)))

(defun selfmod-record-modification (plist)
  "Append one structured modification record (SE1.6 provenance).

PLIST should carry at least :operation, :initiator, :reason, :target,
:generation and :evidence; missing keys remain NIL rather than being invented."
  (let ((entry (append (list :format 1 :at (get-universal-time))
                       plist)))
    (%selfmod-append-sexp (selfmod-modification-file) entry)
    entry))

(defun selfmod-modification-log (&key (limit 50))
  "Return up to LIMIT newest modification records, newest last."
  (let ((entries (%selfmod-read-sexps (selfmod-modification-file) limit)))
    (if (and limit (> (length entries) limit))
        (last entries limit)
        entries)))

(defun selfmod-loop-log-file ()
  "Local self-development loop record (repair-attempt / repair-verify events)."
  (merge-pathnames "loop-log.sexp" (selfmod-audit-directory)))

(defun selfmod-record-loop-event (plist)
  "Append one local loop event to selfmod-loop-log-file; never sends anything."
  (let ((entry (append (list :format 1 :at (get-universal-time)) plist)))
    (%selfmod-append-sexp (selfmod-loop-log-file) entry)
    entry))

(defun selfmod-loop-log (&key (limit 200))
  "Return up to LIMIT loop events, newest last."
  (let ((entries (%selfmod-read-sexps (selfmod-loop-log-file) limit)))
    (if (and limit (> (length entries) limit))
        (last entries limit)
        entries)))

(defun %selfmod-count-by-key (events key)
  (let ((counts (make-hash-table :test #'equal)))
    (dolist (event events)
      (when (getf event key)
        (incf (gethash (getf event key) counts 0))))
    (loop for value being the hash-keys of counts
          collect (cons value (gethash value counts)))))

(defun %selfmod-restart-request-count ()
  "How many restart-request-*.sexp files the supervisor has consumed."
  ;; swallow-ok: optional local log/file probe; missing or unreadable log yields an empty result
  (length (ignore-errors
            (directory (merge-pathnames "restart-request-*.sexp"
                                        (selfmod-audit-directory))))))

(defun selfmod-loop-summary (&key (limit 500))
  "Aggregate the local loop log for the owner: rollback rate, restarts,
failure shapes, live/cold split and the recent raw events."
  (let* ((events (selfmod-loop-log :limit limit))
         (attempts (remove-if-not
                    (lambda (event)
                      (eq (getf event :kind) :repair-attempt))
                    events))
         (verifies (remove-if-not
                    (lambda (event)
                      (eq (getf event :kind) :repair-verify))
                    events))
         (rollbacks (count-if (lambda (event) (getf event :rolled-back))
                              attempts))
         (live (count-if (lambda (event) (getf event :live)) attempts)))
    (list :events (length events)
          :repair-attempts (length attempts)
          :repair-verifies (length verifies)
          :rollbacks rollbacks
          :rollback-rate (if (plusp (length attempts))
                             (/ rollbacks (float (length attempts)))
                             0.0)
          :live-attempts live
          :cold-attempts (- (length attempts) live)
          :restarts (%selfmod-restart-request-count)
          :by-rollback-status
          (%selfmod-count-by-key
           (remove-if-not (lambda (event) (getf event :rollback-status))
                          attempts)
           :rollback-status)
          :by-verify-outcome
          (let ((counts (make-hash-table :test #'equal)))
            (dolist (event verifies)
              (incf (gethash (list (getf event :head-pass)
                                   (getf event :parent-pass)
                                   (getf event :tests-ok)
                                   (getf event :ok))
                             counts 0)))
            (loop for value being the hash-keys of counts
                  collect (cons value (gethash value counts))))
          :recent (last events (min 5 (length events))))))

(defun selfmod-loop-summary-text (&key (limit 500))
  "Human-readable local loop summary; no network, no automatic decisions."
  (let* ((summary (selfmod-loop-summary :limit limit))
         (attempts (getf summary :repair-attempts))
         (rate (getf summary :rollback-rate)))
    (with-output-to-string (out)
      (format out "SELF-DEV LOOP: ~d events (repair-attempt ~d, repair-verify ~d)~%"
              (getf summary :events) attempts
              (getf summary :repair-verifies))
      (format out "rollback: ~d/~d (~,1f%%), live/cold attempt: ~d/~d; restarts observed: ~d~%"
              (getf summary :rollbacks) attempts (* 100.0 rate)
              (getf summary :live-attempts) (getf summary :cold-attempts)
              (getf summary :restarts))
      (when (getf summary :by-rollback-status)
        (format out "rollback status: ~{~a~^, ~}~%"
                (mapcar (lambda (pair)
                          (format nil "~a=~d" (car pair) (cdr pair)))
                        (getf summary :by-rollback-status))))
      (when (getf summary :by-verify-outcome)
        (format out "verify outcomes (head/parent/tests/ok): ~{~a~^, ~}~%"
                (mapcar (lambda (pair)
                          (format nil "~s=~d" (car pair) (cdr pair)))
                        (getf summary :by-verify-outcome))))
      (format out "raw log: ~a~%"
              (namestring (selfmod-loop-log-file))))))
