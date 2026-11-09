;;; 文件/显示元数据：以前由 stealth-mixin 把 esclados 的 buf:buffer-mixin
;;; 混进 base:buffer 来提供；现在槽直接长在 base:buffer 上，这里只把
;;; esclados 的协议方法显式转发过去。
(cl:in-package #:eikonal.editor.base)

;;; 缓冲区名（esclados 的 utils:name）。

(defmethod utils:name ((buffer base:buffer))
  (base:buffer-name buffer))

(defmethod (setf utils:name) (name (buffer base:buffer))
  (setf (base:buffer-name buffer) name))

;;; esclados buffer 协议：路径/写时间/保存状态/只读/待保存。

(defmethod buf:filepath ((buffer base:buffer))
  (base:buffer-filepath buffer))

(defmethod (setf buf:filepath) (path (buffer base:buffer))
  (setf (base:buffer-filepath buffer) path))

(defmethod buf:file-write-time ((buffer base:buffer))
  (base:buffer-file-write-time buffer))

(defmethod (setf buf:file-write-time) (time (buffer base:buffer))
  (setf (base:buffer-file-write-time buffer) time))

(defmethod buf:file-saved-p ((buffer base:buffer))
  (base:buffer-file-saved-p buffer))

(defmethod (setf buf:file-saved-p) (saved-p (buffer base:buffer))
  (setf (base:buffer-file-saved-p buffer) saved-p))

(defmethod buf:read-only-p ((buffer base:buffer))
  (base:buffer-read-only-p buffer))

(defmethod (setf buf:read-only-p) (read-only-p (buffer base:buffer))
  (setf (base:buffer-read-only-p buffer) read-only-p))

(defmethod buf:needs-saving ((buffer base:buffer))
  (base:buffer-modified-p buffer))
