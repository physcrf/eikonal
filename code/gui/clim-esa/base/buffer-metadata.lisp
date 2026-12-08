;;; 文件/显示元数据：槽直接长在 base:buffer 上，这里把 esclados 的 UTILS:NAME
;;; 转发过去（缓冲区名/模式行/切缓冲区仍在用）。其余 esclados buffer 协议方法
;;; 没有调用方，已删；新代码一律用 BASE:BUFFER-*。
(cl:in-package #:eikonal.editor.base)

;;; 缓冲区名（esclados 的 eikonal.clim.esa.utils:name）。

(defmethod eikonal.clim.esa.utils:name ((buffer base:buffer))
  (base:buffer-name buffer))

(defmethod (setf eikonal.clim.esa.utils:name) (name (buffer base:buffer))
  (setf (base:buffer-name buffer) name))
