;;; 文件扩展名 → 视图类的注册表 *VIEW-CLASSES*，以及读写它的 VIEW-CLASS 与 (SETF VIEW-CLASS)。
(cl:in-package #:eikonal.base)

(defparameter *view-classes* (make-hash-table :test #'equal))

(defun view-class (file-extension)
  (gethash file-extension *view-classes*))

(defun (setf view-class) (view-class file-extension)
  (setf (gethash file-extension *view-classes*) view-class))
