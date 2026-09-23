;;; 应用（APPLICATION）对象：只保存自己含有的视图列表（VIEWS 槽）；窗口由界面管理器提供。
(cl:in-package #:eikonal.base)

(defclass application ()
  ((%views :initform '() :accessor views)))
