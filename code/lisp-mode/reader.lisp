;;; READER.LISP --- form bounds and IN-PACKAGE scanning for LISP-MODE.
(cl:in-package #:eikonal.lisp-mode)

(defparameter +space-chars+ '(#\Space #\Tab #\Newline #\Return #\Page))

(defun %skip-space (text start)
  (position-if-not (lambda (character)
                     (member character +space-chars+ :test #'char=))
                   text :start start))

(defun read-buffer-form (text point)
  "Answer (VALUES START END) of the top-level form that contains POINT.

POINT is a character offset into TEXT.  Forms are read with *READ-EVAL* NIL;
the answer is the source span, not the form."
  (let ((position 0)
        (length (length text))
        (last nil)
        (eof (list :eof))
        (*read-eval* nil))
    (loop
      (let ((start (%skip-space text position)))
        (when (or (null start) (>= start length))
          (return (if last (values (car last) (cdr last)) (values 0 0))))
        (multiple-value-bind (form end)
            (read-from-string text nil eof :start start)
          (when (eq form eof)
            (return (if last (values (car last) (cdr last)) (values 0 0))))
          (when (<= point end)
            (return (values start end)))
          (setf last (cons start end)
                position end))))))

(defun buffer-package-from-text (text)
  "The package named by the last top-level IN-PACKAGE before the end of TEXT."
  (let ((position 0)
        (length (length text))
        (package (find-package :cl-user))
        (eof (list :eof))
        (*read-eval* nil))
    (loop
      (let ((start (%skip-space text position)))
        (when (or (null start) (>= start length))
          (return package))
        (multiple-value-bind (form end)
            (read-from-string text nil eof :start start)
          (when (eq form eof)
            (return package))
          (when (and (consp form)
                     (eq (first form) 'in-package)
                     (second form))
            (let ((found (find-package (second form))))
              (when found (setf package found))))
          (setf position end))))))
