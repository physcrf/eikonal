;;; 取当前 view / 光标 / 缓冲区的便捷函数，以及供命令用的 with-current-cursor 宏。
(cl:in-package #:eikonal.editor.base)

(defun current-surface-window ()
  "当前窗格是 document surface 时返回它，否则 NIL。

T8b-2c：聊天输入框也是 surface 之后，`current-view` 不能再无条件向窗格要
eikonal 视图（surface 的 default-view 是 textual-view，会报 no applicable method），
命令循环在 `execute-frame-command :around` 里就会踩到。
"
  (let ((window (ignore-errors (frame:current-window))))
    (and (typep window 'document-surface-pane) window)))

(defun current-view ()
  (let ((surface (current-surface-window)))
    (if surface
        (let ((document (document-surface-document surface)))
          (and (typep document 'base:standard-buffer) document))
        (let ((clim-view (eikonal.clim:stream-default-view
                          (frame:current-window))))
          (eikonal.view clim-view)))))

(defun current-cursor ()
  (let ((view (current-view)))
    (and view (edit:point (base:site view)))))

(defun current-buffer ()
  (let ((cursor (current-cursor)))
    (and cursor (eikonal.cluffer:buffer cursor))))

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
