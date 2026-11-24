;;; TEXT-DOCUMENT-DECORATION-HOOKS：编辑后装饰平移的挂点（DS1 P3）。
;;;
;;; TEXT-DOCUMENT-EDIT 在每次文本编辑前后调用这两个 generic；默认 no-op。
;;; TEXT-BUFFER 用 decorations 当 truth，在 TEXT-BUFFER-DECORATIONS.LISP 里给方法。
(cl:in-package #:eikonal.buffer)

(defgeneric capture-buffer-decorations (document)
  (:documentation "编辑前的装饰快照，供 MAP-BUFFER-DECORATIONS 使用。"))

(defgeneric map-buffer-decorations (document locations mapper)
  (:documentation "按 MAPPER 把装饰快照映射到编辑后的坐标。"))

(defmethod capture-buffer-decorations ((document t))
  (declare (ignore document))
  nil)

(defmethod map-buffer-decorations ((document t) locations mapper)
  (declare (ignore document locations mapper))
  nil)
