;;; 取当前 view / 光标 / 缓冲区的便捷函数，以及供命令用的 with-current-cursor 宏。
(cl:in-package #:eikonal.editor.base)

(defun current-surface-window ()
  "当前窗格是 document surface 时返回它，否则 NIL。

T8b-2c：聊天输入框也是 surface 之后，`current-view` 不能再无条件向窗格要
eikonal 视图（surface 的 default-view 是 textual-view，会报 no applicable method），
命令循环在 `execute-frame-command :around` 里就会踩到。
"
  (let ((window (with-noted-errors () (eikonal.clim.esa.frame:current-window))))
    (and (%surface-typep window "DOCUMENT-SURFACE-PANE") window)))

(defun current-cursor ()
  ;; surface 的字符光标在 session 的 view state；buffer 的 document cursor 只在 buffer 文档上
  ;; 有意义（模式行、按词移动等仍在用它）。
  (let ((window (current-surface-window)))
    (when window
      (let* ((session (document-surface-session window))
             (document (and session (base:session-document session))))
        (and (typep document 'base:buffer)
             (eikonal.text.editing:point document))))))

(defun current-buffer ()
  (if (current-surface-window)
      (let ((document (%surface-call "DOCUMENT-SURFACE-DOCUMENT" (current-surface-window))))
        (and (typep document 'base:buffer) document))
      (let ((cursor (current-cursor)))
        (and cursor (edit:cursor-buffer cursor)))))

(defun current-line-number (&optional (buffer (current-buffer)))
  "Cursor's 0-based line in BUFFER."
  (and buffer (edit:cursor-line-number (edit:point buffer))))

(defun current-column (&optional (buffer (current-buffer)))
  "Cursor's 0-based column in BUFFER."
  (and buffer (edit:cursor-column (edit:point buffer))))

(defun cursor-line-number (cursor)
  "CURSOR 的 0 起行号；mark 也可以用。"
  (and cursor (edit:cursor-line-number cursor)))

(defun cursor-column (cursor)
  "CURSOR 的 0 起列号；mark 也可以用。"
  (and cursor (edit:cursor-column cursor)))

(defun buffer-line-string (buffer line-number)
  "Text of LINE-NUMBER in BUFFER, or NIL when the line holds non-character objects."
  (base:completion-line-string buffer line-number))

(defmacro with-current-cursor ((cursor-var) &body body)
  `(let ((,cursor-var (current-cursor)))
     ,@body))
