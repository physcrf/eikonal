;;; FUNDAMENTAL-VIEW：最基础的视图；实例化时自建一个空的标准缓冲区与 NULL-ANALYZER。
(cl:in-package #:eikonal.base)

;;; A FUNDAMENTAL-VIEW contains a NULL-ANALYZER.

(defclass fundamental-view (view) ())

(defmethod initialize-instance :after ((instance fundamental-view) &key)
  (let* ((buffer (make-empty-standard-buffer))
         (cursor (edit:point buffer))
         (analyzer (make-instance 'null-analyzer :buffer buffer)))
    (reinitialize-instance instance :cursor cursor :analyzer analyzer)))
