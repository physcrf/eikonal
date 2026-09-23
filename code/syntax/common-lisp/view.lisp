;;; Common Lisp 模式的视图：用增量分析器构造 VIEW，视图名为
;;; "Common Lisp"，并把 "lisp" / "asd" 后缀注册到该视图类。
(cl:in-package #:eikonal.syntax.common.lisp)

(defmethod base:buffer ((analyzer ip:analyzer))
  (ip:buffer analyzer))

(defclass view (base:view) ())

(defmethod initialize-instance :after ((instance view) &key buffer)
  (let ((analyzer (make-instance 'ip:analyzer :buffer buffer)))
    (reinitialize-instance instance :analyzer analyzer)))

(defmethod base:view-name ((view view))
  "Common Lisp")

(setf (base:view-class "lisp") 'view
      (base:view-class "asd")  'view)
