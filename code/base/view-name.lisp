;;; 泛函数 VIEW-NAME：给出视图的可读名字，默认方法返回 "Unknown"。
(cl:in-package #:eikonal.base)

(defgeneric view-name (view)
  (:method (view) "Unknown"))
