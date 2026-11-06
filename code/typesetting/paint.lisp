;;;; 绘制协议：子系统不认识 CLIM，具体 painter 由 GUI 侧实现。
(cl:in-package #:eikonal.typesetting)

(defgeneric paint-box (painter box)
  (:documentation "把 BOX 画到 PAINTER；盒子已带几何，绘制不得度量。"))

(defvar *paint-block-frames* t
  "是否让 `PAINT-BOX` 画块框。聊天窗格自己画代码卡/表格框（背景层），要绑成 NIL
避免双重绘制；编辑器/预览的 document 窗口保持默认 T。")

(defun block-frame-paint-enabled-p (kind)
  "KIND 的块框要不要画：`*PAINT-BLOCK-FRAMES*` 为 T 全画，为列表只画列出的 kind。"
  (let ((enabled *paint-block-frames*))
    (if (eq enabled t)
        t
        (and (listp enabled) (member kind enabled :test #'eq)))))

(defgeneric paint-block-frame (painter box)
  (:documentation
   "画块的外框/底色（代码卡、表格框、引用条）。默认不画；GUI 侧按 block-kind 特化。

只有**外框**在这里，正文仍由 `PAINT-BOX` 递归画；实现必须把 frame 画在子盒**下面**
（先调它、再画 children）。")
  (:method ((painter t) (box block-box))
    (declare (ignore painter box))
    nil))
