;;; 取当前 view / 光标 / 缓冲区的便捷函数，以及供命令用的 with-current-cursor 宏。
(cl:in-package #:eikonal.editor.base)

(defun current-view ()
  (let ((clim-view (eikonal.clim:stream-default-view (frame:current-window))))
    (eikonal.view clim-view)))

(defun current-cursor ()
  (edit:point (base:site (current-view))))

(defun current-buffer ()
  (eikonal.cluffer:buffer (current-cursor)))

(defun current-line-number (&optional (buffer (current-buffer)))
  "Cursor's 0-based line in BUFFER."
  (and buffer (eikonal.cluffer:line-number (edit:point buffer))))

(defun current-column (&optional (buffer (current-buffer)))
  "Cursor's 0-based column in BUFFER."
  (and buffer (eikonal.cluffer:cursor-position (edit:point buffer))))

(defun cursor-line-number (cursor)
  "CURSOR 的 0 起行号；mark 也可以用。"
  (and cursor (eikonal.cluffer:line-number cursor)))

(defun cursor-column (cursor)
  "CURSOR 的 0 起列号；mark 也可以用。"
  (and cursor (eikonal.cluffer:cursor-position cursor)))

(defun buffer-line-string (buffer line-number)
  "Text of LINE-NUMBER in BUFFER, or NIL when the line holds non-character objects."
  (base:completion-line-string buffer line-number))

(defmacro with-current-cursor ((cursor-var) &body body)
  `(let ((,cursor-var (current-cursor)))
     ,@body))
