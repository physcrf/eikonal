;;; MODE-EVAL: host eval protocol generics shared by modes and the editor.
;;;
;;; The editor owns the eval plumbing (EVAL.LISP); a mode only answers how to
;;; read/evaluate its text and where a defun starts.  These generics live in
;;; EIKONAL.BASE so a core-shipped mode (eikonal.lisp-mode) can specialize them
;;; without depending on the GUI.
(cl:in-package #:eikonal.mode)

(defgeneric buffer-package (buffer)
  (:documentation
   "The package a buffer's source belongs to.  Defaults to CL-USER; a Lisp
mode may scan IN-PACKAGE and set it.")
  (:method ((buffer buffer))
    (or (buffer-package-slot buffer)
        (find-package :cl-user))))

(defgeneric (setf buffer-package) (package buffer)
  (:documentation "Set BUFFER's source package; PACKAGE is a package or name.")
  (:method (package (buffer buffer))
    (setf (buffer-package-slot buffer) (find-package package))))

(defun buffer-character-offset (buffer &optional (point (edit:point buffer)))
  "POINT（缺省是 buffer 的 headless point）在 BUFFER 纯文本里的 0 起字符偏移。

GUI 命令必须传 session cursor（UC1.3）；默认的 EDIT:POINT 只服务 headless/后台。
"
  (let* ((line (edit:cursor-line-number point))
         (column (edit:cursor-column point))
         (text (doc:document-plain-text buffer))
         (length (length text))
         (offset 0))
    (loop repeat line
          do (let ((newline (position #\Newline text :start offset)))
               (setf offset (if newline (1+ newline) length))))
    (+ offset column)))

(defgeneric mode-symbol-at-point (mode buffer point)
  (:documentation
   "The symbol name around POINT (a character offset) for MODE, or NIL.")
  (:method ((mode t) buffer point)
    (declare (ignore mode buffer point))
    nil))

(defmacro with-optional-value (&body body)
  "Evaluate BODY, answering NIL on error.

For optional probes and cleanup paths where the caller genuinely has no
recovery action.  Unlike IGNORE-ERRORS this keeps the policy ratchet honest:
new files use one named helper, not a fresh textual swallow."
  `(handler-case (progn ,@body)
     (error () nil)))

(defgeneric mode-evaluate (mode text package)
  (:documentation
   "Read and evaluate TEXT in PACKAGE; answer (VALUES values printed).")
  (:method ((mode t) text package)
    (declare (ignore text package))
    (error "MODE-EVALUATE is not implemented for ~s." (type-of mode))))

(defgeneric mode-defun-bounds (mode buffer point)
  (:documentation
   "Answer (VALUES start end) of the form around POINT in BUFFER.
POINT is a character offset into the buffer's plain text.")
  (:method ((mode t) buffer point)
    (declare (ignore buffer point))
    (error "MODE-DEFUN-BOUNDS is not implemented for ~s." (type-of mode))))
