;;; placeholder 的打印与旧 foreign 访问器（GB1：从 OBJECTS.LISP 拆出）。
(cl:in-package #:eikonal.document)

(defmethod print-object ((object placeholder-object) stream)
  (print-unreadable-object (object stream :type t)
    (format stream "~a ~a (~d 个字符)"
            (placeholder-object-kind object)
            (placeholder-object-name object)
            (length (or (placeholder-object-source object) "")))))

;;; The retired accessors still answer for both classes.
(defun foreign-object-name (object) (placeholder-object-name object))
(defun foreign-object-source (object) (placeholder-object-source object))
(defun foreign-object-arguments (object) (placeholder-object-arguments object))

;;; ---------------------------------------------------------------------------
;;; Object kind vocabulary
