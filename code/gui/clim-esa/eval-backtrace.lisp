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
