;;; 基础视图：VIEW 是 BASE:VIEW 的子类，构造时建立基础 ANALYZER，
;;; 视图名为 "fundamental"。
(cl:in-package #:eikonal.syntax.fundamental)

(defclass view (base:view) ())

(defmethod initialize-instance :after ((instance view) &key buffer)
  (let ((analyzer (make-instance 'analyzer :buffer buffer)))
    (reinitialize-instance instance :analyzer analyzer)))

(defmethod base:view-name ((view view))
  "fundamental")
