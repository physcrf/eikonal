;;; 取当前 view / 光标 / 缓冲区的便捷函数，以及供命令用的 with-current-cursor 宏。
(cl:in-package #:eikonal.editor.base)

(defun current-view ()
  (let ((clim-view (eikonal.clim:stream-default-view (frame:current-window))))
    (eikonal.view clim-view)))

(defun current-cursor ()
  (edit:point (base:site (current-view))))

(defun current-buffer ()
  (eikonal.cluffer:buffer (current-cursor)))

(defmacro with-current-cursor ((cursor-var) &body body)
  `(let ((,cursor-var (current-cursor)))
     ,@body))
