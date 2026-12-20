;;; The "noted error" policy: report a failure once per site instead of
;;; unwinding the caller.
;;;
;;; Read-only queries (platform introspection, help, package UI, theme lookup)
;;; should not make the whole query fail, but they must not disappear either.
;;; This file only holds the mechanism; call sites use WITH-NOTED-ERRORS and the
;;; context defaults to their own top-level form.
;;;
;;; Deduplication is global (one table per process): by default a site writes one
;;; line on its first failure, so a redisplay loop does not flood stderr.
;;; CLEAR-NOTED-ERRORS or EIKONAL_NOTED_ERRORS=all+backtrace re-opens it; the
;;; summary/count accessors give repeated failures a number to query.
;;;
;;; History: this used to live in EIKONAL.TYPESETTING.CLIM, i.e. the rendering
;;; backend owned the editor's error policy.  It moved down to the conditions
;;; system so that BASE, TYPESETTING.CLIM and EDITOR.BASE can all depend on it
;;; without one of them defining the policy for the others.
(cl:in-package #:eikonal.conditions)

;;; ---------------------------------------------------------------------------
;;; Strict mode
;;; ---------------------------------------------------------------------------

(defun strict-mode-p ()
  "True when EIKONAL.DOCUMENT:*EIKONAL-STRICT* is bound and true.

Looked up by package name at run time: this file is compiled before
EIKONAL.DOCUMENT exists, so a direct `eikonal.document:*eikonal-strict*`
reference would break the reader (and would make the bottom system depend on
the document protocol)."
  (let* ((package (find-package "EIKONAL.DOCUMENT"))
         (symbol (and package (find-symbol "*EIKONAL-STRICT*" package))))
    (and symbol
         (boundp symbol)
         (symbol-value symbol))))

;;; ---------------------------------------------------------------------------
;;; Source locations without depending on EIKONAL.MODE
;;; ---------------------------------------------------------------------------

;; EIKONAL.MODE:DEFINITION-SOURCE does exactly this macro; it cannot be
;; imported from the bottom system (mode depends on document/buffer).  Keep the
;; expansion identical so both spellings answer the call site's top-level form.
(defmacro %call-site-source ()
  "The source-location object of the form being compiled, or NIL."
  `(sb-c:source-location))

(defun %source-location-string (source)
  "Printable file position for SOURCE, or NIL when SBCL cannot answer."
  (and source
       ;; swallow-ok: source location formatting is diagnostic; fallback NIL
       (ignore-errors
         (sb-c:definition-source-location-namestring source))))

;;; ---------------------------------------------------------------------------
;;; State
;;; ---------------------------------------------------------------------------

(defvar *noted-error-sites* (make-hash-table :test #'equal)
  "Context string -> number of failures seen at that site.")

(defvar *noted-error-last* nil
  "Most recent swallowed condition: (:CONTEXT ... :CLASS ... :MESSAGE ...).")

(defparameter *error-inbox-limit* 50
  "How many swallowed errors the inbox keeps (newest first).

The dedup table answers 「is this site broken」; the inbox answers 「what were
the last N failures and where did they come from」.  Bounded so a redisplay
loop cannot grow it without limit.")

(defvar *error-inbox* '()
  "Newest-first list of plists: :TIME :CONTEXT :CLASS :MESSAGE :BACKTRACE.

BACKTRACE is captured for the first failure at a site only; repeats keep the
entry but reuse NIL, so the expensive SBCL backtrace walk stays bounded.")

#+sbcl
(defvar *noted-error-sites-lock* (sb-thread:make-mutex :name "noted error sites")
  "Lock for the dedup table: the redisplay thread and the command thread both
write it (SBCL reports unsafe concurrent hash-table operations otherwise).")

(defparameter *noted-error-mode*
  (let ((value (uiop:getenv "EIKONAL_NOTED_ERRORS")))
    (cond ((and value (search "all" (string-downcase value))) :all)
          ((and value (search "quiet" (string-downcase value))) :quiet)
          (t :once)))
  "Report policy: :ONCE (default, first line per site), :ALL (every time),
:QUIET (count only).

EIKONAL_NOTED_ERRORS=all / quiet switches it without recompiling; :ALL is also
how you reproduce an error that went quiet after its first occurrence.")

(defparameter *noted-error-backtrace-p*
  (let ((value (uiop:getenv "EIKONAL_NOTED_ERRORS")))
    (and value (not (null (search "backtrace" (string-downcase value))))))
  "T adds eight SBCL backtrace lines after the reported condition.
EIKONAL_NOTED_ERRORS=all+backtrace turns it on.")

;;; ---------------------------------------------------------------------------
;;; Registry
;;; ---------------------------------------------------------------------------

(defmacro with-noted-error-sites-lock (&body body)
  "Run BODY under the dedup lock."
  `(sb-thread:with-mutex (*noted-error-sites-lock*) ,@body))

(defun error-inbox ()
  "Snapshot of the swallowed-error inbox, newest first."
  (with-noted-error-sites-lock
    (copy-list *error-inbox*)))

(defun error-inbox-count ()
  "Number of entries currently in the error inbox."
  (with-noted-error-sites-lock
    (length *error-inbox*)))

(defun clear-error-inbox ()
  "Forget every inbox entry; answers the number of entries removed."
  (with-noted-error-sites-lock
    (let ((count (length *error-inbox*)))
      (setf *error-inbox* '())
      count)))

(defun %capture-backtrace ()
  "A short SBCL backtrace string for the current failure, or NIL."
  ;; swallow-ok: backtrace capture is diagnostic; failure yields NIL
  (ignore-errors
    (with-output-to-string (stream)
      (sb-debug:print-backtrace :stream stream :count 12))))

(defun clear-noted-errors ()
  "Forget every site so the next failure at each site is visible again.
Answers the number of sites that were forgotten."
  (with-noted-error-sites-lock
    (let ((count (hash-table-count *noted-error-sites*)))
      (clrhash *noted-error-sites*)
      (setf *noted-error-last* nil)
      count)))

(defun noted-error-summary ()
  "Snapshot of the dedup table as ((SITE . COUNT) ...), highest count first."
  (with-noted-error-sites-lock
    (sort (loop for key being the hash-keys of *noted-error-sites*
                  using (hash-value count)
                collect (cons key count))
          #'> :key #'cdr)))

(defun noted-error-last ()
  "Most recent swallowed condition plist, or NIL."
  *noted-error-last*)

(defun noted-error-count ()
  "Total number of recorded failures (not the number of distinct sites)."
  (with-noted-error-sites-lock
    (loop for count being the hash-values of *noted-error-sites* sum count)))

(defun noted-error-context-string (context)
  "Turn CONTEXT (a string, a DEFINITION-SOURCE object, or NIL) into a key."
  (cond
    ((stringp context) context)
    ((null context) "未知位置")
    (t (or (%source-location-string context)
           (format nil "~s" context)))))

(defun note-error-once (context condition)
  "Record CONDITION at CONTEXT on *ERROR-OUTPUT* (policy: *NOTED-ERROR-MODE*).

CONTEXT may be a hand-written string or a DEFINITION-SOURCE object; the latter
is printed as a file position.  Table writes are locked; stderr/backtrace stay
outside the lock so slow I/O cannot stall another thread.  Always answers NIL."
  (let ((context (noted-error-context-string context))
        (first-p nil)
        (report-p nil))
    (with-noted-error-sites-lock
      (let ((previous (gethash context *noted-error-sites* 0)))
        (setf (gethash context *noted-error-sites*) (1+ previous)
              first-p (zerop previous)
              report-p (or first-p (eq *noted-error-mode* :all)))))
    (let ((class (prin1-to-string (type-of condition)))
          (message (princ-to-string condition))
          (backtrace (and first-p (%capture-backtrace))))
      (setf *noted-error-last*
            (list :context context :class class :message message))
      (with-noted-error-sites-lock
        (push (list :time (get-universal-time)
                    :context context
                    :class class
                    :message message
                    :backtrace backtrace)
              *error-inbox*)
        (when (> (length *error-inbox*) *error-inbox-limit*)
          (setf *error-inbox*
                (subseq *error-inbox* 0 *error-inbox-limit*)))))
    (when (and report-p (not (eq *noted-error-mode* :quiet)))
      (format *error-output* "~&~a 出错：~a~%" context condition)
      (when *noted-error-backtrace-p*
        ;; swallow-ok: debug backtrace printing is best-effort
        #+sbcl (ignore-errors (sb-debug:print-backtrace :stream *error-output* :count 8))
        (finish-output *error-output*)))
    nil))

(defmacro with-noted-errors ((&optional context) &body body)
  "Like IGNORE-ERRORS, but the first failure at a site writes one line to
*ERROR-OUTPUT* and answers NIL.

CONTEXT may be omitted; the default is the call site's own top-level form
(file/position), not a hand-written \"function:line\" string.  An explicit
string is still accepted for generated code that has no source location.

In strict mode this signals a continuable error instead of swallowing, so
tests and `run.sh --strict` can see what the default path hides.  A condition
that is an EIKONAL-BUG always re-signals: a bug is not an optional value, no
matter which call site it passes through."
  `(handler-case (progn ,@body)
     (error (condition)
       ;; LD1.4: strict mode keeps the failure visible; the default path is the
       ;; historical "one line per site".  EIKONAL-BUG is never degradable.
       (cond
         ((typep condition 'eikonal-bug) (error condition))
         ((strict-mode-p)
          (cerror "继续（吞掉这个错误）" "~a" condition))
         (t (note-error-once (or ,context (%call-site-source)) condition))))))
