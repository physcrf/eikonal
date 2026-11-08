;;; 让 base:buffer 具备 ESCLADOS 的缓冲区协议：用 stealth mixin 把 buf:buffer-mixin
;;; 混入 base:buffer。
(cl:in-package #:eikonal.editor.base)

(eikonal.stealth-mixin:define-stealth-mixin
    buffer (buf:buffer-mixin)
  base:buffer
  ())

;;; ---------------------------------------------------------------------------
;;; 文件元数据（DS1 P2）：应用层问 BUFFER-FILEPATH 等，不再直接写 BUF:
;;;
;;; 这些槽目前由上面混入的 buf:buffer-mixin 提供；P3 把 buffer 语义迁到
;;; document/session 时只改这里的实现，files/platform/autosave 的调用点不动。
;;; ---------------------------------------------------------------------------

(defgeneric buffer-filepath (buffer)
  (:documentation "BUFFER 关联的文件路径（没有就是 NIL）。"))

(defgeneric (setf buffer-filepath) (path buffer))

(defgeneric buffer-file-write-time (buffer)
  (:documentation "载入/保存时记录的文件修改时间；用于判断外部改动。"))

(defgeneric (setf buffer-file-write-time) (time buffer))

(defgeneric buffer-file-saved-p (buffer)
  (:documentation "BUFFER 的内容是否与磁盘一致。"))

(defgeneric (setf buffer-file-saved-p) (saved-p buffer))

(defmethod buffer-filepath ((buffer base:buffer))
  (buf:filepath buffer))

(defmethod (setf buffer-filepath) (path (buffer base:buffer))
  (setf (buf:filepath buffer) path))

(defmethod buffer-file-write-time ((buffer base:buffer))
  (buf:file-write-time buffer))

(defmethod (setf buffer-file-write-time) (time (buffer base:buffer))
  (setf (buf:file-write-time buffer) time))

(defmethod buffer-file-saved-p ((buffer base:buffer))
  (buf:file-saved-p buffer))

(defmethod (setf buffer-file-saved-p) (saved-p (buffer base:buffer))
  (setf (buf:file-saved-p buffer) saved-p))
