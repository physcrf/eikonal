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
(defparameter *eval-log-max-bytes* (* 1024 1024)
  "Rotate to <file>.1 once the log passes this size; also EIKONAL_EVAL_LOG_MAX_BYTES.")
(defvar *eval-log-lock* (bt:make-lock "eikonal eval log")
  "Appends and rotation are serialized; concurrent evals share one file.")



(defun eval-log-enabled-p ()
  "EIKONAL_EVAL_LOG: unset/empty/0 means off; anything else means on."
  (let ((value (uiop:getenv "EIKONAL_EVAL_LOG")))
    (and value (plusp (length value)) (not (string= value "0")) t)))

(defun eval-log-path ()
  (merge-pathnames *eval-log-file-name* (eikonal.chat:chat-state-directory)))

(defun eval-log-max-bytes ()
  (let ((value (uiop:getenv "EIKONAL_EVAL_LOG_MAX_BYTES")))
    (or (and value (plusp (length value))
             (handler-case (parse-integer value :junk-allowed t) (error () nil)))
        *eval-log-max-bytes*)))

(defun eval-log-backup-path ()
  (merge-pathnames (concatenate 'string (file-namestring (eval-log-path)) ".1")
                   (uiop:pathname-directory-pathname (eval-log-path))))

(defun %eval-log-rotate (path max)
  "Move PATH to its .1 backup when it is larger than MAX; answers T when rotated."
  (when (and (probe-file path)
             (> (with-open-file (in path :element-type '(unsigned-byte 8))
                  (file-length in))
                max))
    (let ((backup (eval-log-backup-path)))
      (when (probe-file backup)
        (handler-case (delete-file backup) (error () nil)))
      (handler-case (rename-file path backup) (error () nil))
      t)))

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
        :approval *eval-approval*
        :duration-ms (eval-result-duration result)))

(defun record-eval-log (result form-text)
  "Append RESULT to the shared log when EIKONAL_EVAL_LOG is on."
  (when (eval-log-enabled-p)
    (handler-case
        (bt:with-lock-held (*eval-log-lock*)
          (let ((path (eval-log-path)))
            (ensure-directories-exist (uiop:pathname-directory-pathname path))
            (%eval-log-rotate path (eval-log-max-bytes))
            (with-open-file (out path
                                 :direction :output
                                 :if-exists :append
                                 :if-does-not-exist :create
                                 :external-format :utf-8)
              ;; 表单与输出可能带路径、环境变量和工具结果；eval log 只给本用户看。
              (handler-case (sb-posix:chmod (namestring path) #o600) (error () nil))
              (let ((*print-readably* t)
                    (*print-circle* t)
                    (*print-pretty* nil))
                (write (eval-log-entry result form-text) :stream out)
                (terpri out)))))
      (error () nil))))

(defun %eval-log-file-entries (path)
  "Entries in PATH, oldest first; unreadable lines are skipped."
  (let ((entries '()))
    (when (probe-file path)
      (with-open-file (in path :external-format :utf-8)
        (loop for line = (read-line in nil nil)
              while line
              do (let ((entry (handler-case
                                  (let ((*read-eval* nil))
                                    (read-from-string line nil nil))
                                (error () nil))))
                   (when entry (push entry entries))))))
    (nreverse entries)))

(defun eval-log-entries (&key (limit 20))
  "The last LIMIT entries, oldest first, including the .1 backup after rotation."
  (let* ((entries (append (%eval-log-file-entries (eval-log-backup-path))
                          (%eval-log-file-entries (eval-log-path))))
         (count (min (or limit 20) (length entries))))
    (if (zerop count)
        nil
        (subseq entries (- (length entries) count)))))

(setf *eval-log-hook* #'record-eval-log)
