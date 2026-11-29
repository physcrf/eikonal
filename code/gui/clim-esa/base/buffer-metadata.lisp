;;; 文件/显示元数据：槽直接长在 base:buffer 上，这里把 esclados 的协议方法
;;; 显式转发过去。
;;;
;;; UTILS:NAME 是核心仍在用的（缓冲区名/模式行/切缓冲区）；BUF: 那组是给
;;; 外部扩展留的兼容转发——仓内已经没有调用方（GUI 都走 BASE:BUFFER-*），
;;; 但旧扩展可能还在用 (BUF:FILEPATH BUFFER) 这类写法。新代码不要再依赖它。
(cl:in-package #:eikonal.editor.base)

;;; 缓冲区名（esclados 的 eikonal.esclados.utils:name）。

(defmethod eikonal.esclados.utils:name ((buffer base:buffer))
  (base:buffer-name buffer))

(defmethod (setf eikonal.esclados.utils:name) (name (buffer base:buffer))
  (setf (base:buffer-name buffer) name))

;;; esclados buffer 协议：路径/写时间/保存状态/只读/待保存。

(defmethod eikonal.esclados.buffer:filepath ((buffer base:buffer))
  (base:buffer-filepath buffer))

(defmethod (setf eikonal.esclados.buffer:filepath) (path (buffer base:buffer))
  (setf (base:buffer-filepath buffer) path))

(defmethod eikonal.esclados.buffer:file-write-time ((buffer base:buffer))
  (base:buffer-file-write-time buffer))

(defmethod (setf eikonal.esclados.buffer:file-write-time) (time (buffer base:buffer))
  (setf (base:buffer-file-write-time buffer) time))

(defmethod eikonal.esclados.buffer:file-saved-p ((buffer base:buffer))
  (base:buffer-file-saved-p buffer))

(defmethod (setf eikonal.esclados.buffer:file-saved-p) (saved-p (buffer base:buffer))
  (setf (base:buffer-file-saved-p buffer) saved-p))

(defmethod eikonal.esclados.buffer:read-only-p ((buffer base:buffer))
  (base:buffer-read-only-p buffer))

(defmethod (setf eikonal.esclados.buffer:read-only-p) (read-only-p (buffer base:buffer))
  (setf (base:buffer-read-only-p buffer) read-only-p))

(defmethod eikonal.esclados.buffer:needs-saving ((buffer base:buffer))
  (base:buffer-modified-p buffer))
