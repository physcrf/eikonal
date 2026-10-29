;;;; 绘制协议：子系统不认识 CLIM，具体 painter 由 GUI 侧实现。
(cl:in-package #:eikonal.typesetting)

(defgeneric paint-box (painter box)
  (:documentation "把 BOX 画到 PAINTER；盒子已带几何，绘制不得度量。"))
