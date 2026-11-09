;;;; line-utilities.lisp --- Utilities for finding lines.
;;;;
;;;; Copyright (C) 2023, 2024 Jan Moringen <jmoringe@techfak.uni-bielefeld.de>
;;;;
;;;; The Cluffer line protocol is gone; document cursors answer line numbers
;;;; directly (CURSOR-LINE-NUMBER).  The generics stay for callers in motion.lisp.

(cl:in-package #:eikonal.text.editing)

(defgeneric next-line (thing)
  (:documentation "The line after THING, or NIL at the last line.")
  (:method ((cursor t))
    (let* ((buffer (cursor-buffer cursor))
           (line   (1+ (cursor-line-number cursor))))
      (when (< line (buffer-line-count buffer))
        line))))

(defgeneric previous-line (thing)
  (:documentation "The line before THING, or NIL at the first line.")
  (:method ((cursor t))
    (let ((line (1- (cursor-line-number cursor))))
      (when (>= line 0)
        line))))
