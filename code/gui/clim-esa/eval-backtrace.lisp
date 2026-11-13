;;; EVAL-BACKTRACE --- structured frames for failed eval results (RP1 A2).
;;;
;;; The agent should not have to parse PRINT-BACKTRACE prose.  Frames are
;;; (:index :function :source :line :form); SBCL debug info carries the source
;;; file and the top-level form number, not a line, so :LINE stays NIL when the
;;; implementation cannot answer it.  Capture happens inside the handler, while
;;; the condition is still active.
(cl:in-package #:eikonal.editor.base)

(defparameter *eval-backtrace-limit* 20)

(defmacro %eval-probe (&body body)
  "Read optional debug info; a frame without it is normal, not an error."
  `(handler-case (progn ,@body)
     (error () nil)))

#+sbcl
(defun %eval-frame-function (debug-fun)
  (let ((name (and debug-fun
                   (%eval-probe (sb-di:debug-fun-name debug-fun)))))
    (when name
      (let ((text (princ-to-string name)))
        (subseq text 0 (min (length text) 120))))))

#+sbcl
(defun %eval-frame-source (location)
  (and location
       (not (sb-di:code-location-unknown-p location))
       (%eval-probe
        (let ((source (sb-di:code-location-debug-source location)))
          (and source (sb-di:debug-source-namestring source))))))

#+sbcl
(defun %eval-frame-plist (frame index)
  (let ((debug-fun (%eval-probe (sb-di:frame-debug-fun frame)))
        (location (%eval-probe (sb-di:frame-code-location frame))))
    (list :index index
          :function (%eval-frame-function debug-fun)
          :source (%eval-frame-source location)
          :line nil
          :form (and location
                     (not (sb-di:code-location-unknown-p location))
                     (%eval-probe (sb-di:code-location-form-number location))))))

(defun %eval-backtrace-frames (&key (limit *eval-backtrace-limit*))
  "Structured frames for the current stack, innermost first.

Answers NIL when SBCL debug internals are unavailable; callers fall back to
the printed text."
  #+sbcl
  (handler-case
      (let ((frames '())
            (frame (sb-di:top-frame)))
        (dotimes (index limit (nreverse frames))
          (unless frame
            (return (nreverse frames)))
          (push (%eval-frame-plist frame index) frames)
          (setf frame (%eval-probe (sb-di:frame-down frame)))))
    (error () nil))
  #-sbcl
  nil)

;;; ---------------------------------------------------------------------------
;;; Blocking restart choice (RP1 A4)
;;;
;;; When *EVAL-DEBUGGER-P* is true and *EVAL-DEBUGGER-CHOICE-FUNCTION* is
;;; installed (DEBUGGER.LISP installs the minibuffer reader), an error prompts
;;; for a restart while the condition is still active.  The chooser returns an
;;; index into the restart list, :ABORT, or :RETRY.  Headless callers leave the
;;; flag NIL, so audits never block.
;;; ---------------------------------------------------------------------------

(defvar *eval-debugger-p* nil
  "When true, EVAL-FORM asks for a restart instead of just returning a failure.")

(defvar *eval-debugger-choice-function* nil
  "Function (CONDITION RESTARTS) -> index | :ABORT | :RETRY.

RESTARTS is the plist list EVAL-RESULT carries; the index maps to the same
order.  DEBUGGER.LISP installs the minibuffer reader when it loads.")

(defparameter *eval-debugger-retry-limit* 3
  "How many times :RETRY may re-run the form before the debugger gives up.")

(defun debugger-choice (line restart-count)
  "Parse one debugger answer.

Answers an integer index, :ABORT for Q/empty, :RETRY for R, or NIL when the
line is not a valid choice.  Out-of-range numbers are NIL so the caller can
re-prompt or abort."
  (let ((text (string-trim '(#\Space #\Tab #\Newline #\Return)
                           (or line ""))))
    (cond
      ((zerop (length text)) :abort)
      ((or (string-equal text "q") (string-equal text "quit")) :abort)
      ((or (string-equal text "r") (string-equal text "retry")) :retry)
      (t
       (let ((index (handler-case (parse-integer text :junk-allowed t)
                      (error () nil))))
         (and (integerp index)
              (<= 0 index)
              (< index restart-count)
              index))))))

(defun %eval-live-restarts (condition)
  "Restart objects in the same order as %EVAL-RESTARTS.

The debugger prompt shows names from %EVAL-RESTARTS; invoking the Nth object
here is therefore the Nth choice the user saw."
  (let ((seen '())
        (result '()))
    (dolist (restart (base:with-optional-value (compute-restarts condition)))
      (let ((name (base:with-optional-value (restart-name restart))))
        (when (and name (not (member name seen)))
          (push name seen)
          (push restart result))))
    (nreverse result)))

(defun %eval-ask-debugger (condition restarts)
  "Ask *EVAL-DEBUGGER-CHOICE-FUNCTION* what to do; NIL when it is not installed.

A chooser that signals is treated as :ABORT: a broken prompt must not replace
the original error."
  (let ((chooser *eval-debugger-choice-function*))
    (and chooser
         (handler-case (funcall chooser condition restarts)
           (error () :abort)))))
