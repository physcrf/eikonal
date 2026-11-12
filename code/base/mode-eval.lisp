;;; MODE-EVAL: host eval protocol generics shared by modes and the editor.
;;;
;;; The editor owns the eval plumbing (EVAL.LISP); a mode only answers how to
;;; read/evaluate its text and where a defun starts.  These generics live in
;;; EIKONAL.BASE so a core-shipped mode (eikonal.lisp-mode) can specialize them
;;; without depending on the GUI.
(cl:in-package #:eikonal.base)

(defgeneric buffer-package (buffer)
  (:documentation
   "The package a buffer's source belongs to.  Defaults to CL-USER; a Lisp
mode may scan IN-PACKAGE and set it.")
  (:method ((buffer buffer))
    (or (%buffer-package buffer)
        (find-package :cl-user))))

(defgeneric (setf buffer-package) (package buffer)
  (:documentation "Set BUFFER's source package; PACKAGE is a package or name.")
  (:method (package (buffer buffer))
    (setf (%buffer-package buffer) (find-package package))))

(defgeneric mode-evaluate (mode text package)
  (:documentation
   "Read and evaluate TEXT in PACKAGE; answer (VALUES values printed).")
  (:method ((mode t) text package)
    (declare (ignore mode text package))
    (error "MODE-EVALUATE is not implemented for ~s." (type-of mode))))

(defgeneric mode-defun-bounds (mode buffer point)
  (:documentation
   "Answer (VALUES start end) of the form around POINT in BUFFER.
POINT is a character offset into the buffer's plain text.")
  (:method ((mode t) buffer point)
    (declare (ignore mode buffer point))
    (error "MODE-DEFUN-BOUNDS is not implemented for ~s." (type-of mode))))
