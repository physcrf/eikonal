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
