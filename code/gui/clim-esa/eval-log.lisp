;;; EVAL-LOG --- append-only shared eval log (RP1 A5).
;;;
;;; EVAL-STRING and EVAL-BATCH call *EVAL-LOG-HOOK* after every result; this
;;; file installs a hook that appends one plist per line to
;;; <state-dir>/eval-log.sexp.  Off unless EIKONAL_EVAL_LOG is non-empty and
;;; not "0"; a failed write never breaks the eval it was recording.
;;;
;;; The log is the shared, replayable trace of human REPL forms, agent evals and
;;; socket clients.  No rotation yet: the file grows until the user removes it.
(cl:in-package #:eikonal.editor.base)

(defparameter *eval-log-file-name* "eval-log.sexp")

(defun eval-log-enabled-p ()
  "EIKONAL_EVAL_LOG: unset/empty/0 means off; anything else means on."
  (let ((value (uiop:getenv "EIKONAL_EVAL_LOG")))
    (and value (plusp (length value)) (not (string= value "0")) t)))

(defun eval-log-path ()
  (merge-pathnames *eval-log-file-name* (eikonal.chat:chat-state-directory)))

(defun %eval-log-shorten (value &optional (limit 1000))
  "Printed VALUE, bounded and forced onto one line.

One plist per line is the file format; a form/condition that prints a newline
would otherwise split an entry in two and the second half would read as junk."
  (when value
    (let* ((text (princ-to-string value))
           (text (subseq text 0 (min (length text) limit))))
      (substitute #\Space #\Newline
                  (substitute #\Space #\Return
                              (substitute #\Space #\Tab text))))))

(defun eval-log-entry (result &optional form-text)
  "The plist appended for RESULT; strings are bounded so one huge value cannot
blow up the log line."
  (list :time (get-universal-time)
        :source (eval-result-source result)
        :status (eval-result-status result)
        :form (or form-text
                  (and (eval-result-form result)
                       (platform-runtime-print (eval-result-form result) 1000)))
        :printed (%eval-log-shorten (eval-result-printed result))
        :output (%eval-log-shorten (eval-result-output result))
        :condition (let ((condition (eval-result-condition result)))
                     (and condition (princ-to-string condition)))
        :duration-ms (eval-result-duration result)))

(defun record-eval-log (result form-text)
  "Append RESULT to the shared log when EIKONAL_EVAL_LOG is on."
  (when (eval-log-enabled-p)
    (handler-case
        (let ((path (eval-log-path)))
          (ensure-directories-exist (uiop:pathname-directory-pathname path))
          (with-open-file (out path
                               :direction :output
                               :if-exists :append
                               :if-does-not-exist :create
                               :external-format :utf-8)
            (let ((*print-readably* t)
                  (*print-circle* t)
                  (*print-pretty* nil))
              (write (eval-log-entry result form-text) :stream out)
              (terpri out))))
      (error () nil))))

(defun eval-log-entries (&key (limit 20))
  "The last LIMIT entries, oldest first.  Unreadable lines are skipped."
  (let ((path (eval-log-path))
        (entries '()))
    (when (probe-file path)
      (with-open-file (in path :external-format :utf-8)
        (loop for line = (read-line in nil nil)
              while line
              do (let ((entry (handler-case
                                  (let ((*read-eval* nil))
                                    (read-from-string line nil nil))
                                (error () nil))))
                   (when entry (push entry entries))))))
    (let ((count (min (or limit 20) (length entries))))
      (loop for index downfrom (1- count) to 0
            collect (nth index entries)))))

(setf *eval-log-hook* #'record-eval-log)
