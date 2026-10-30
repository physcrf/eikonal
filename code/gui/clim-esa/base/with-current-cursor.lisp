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
  "当前窗格的 eikonal 视图；窗格是 document surface 时给 NIL（它没有视图）。

**不能在这里返回缓冲区**：调用方（如 `base:site`）要的是视图。
"
  (let* ((window (ignore-errors (frame:current-window)))
         (clim-view (and window
                         (ignore-errors (eikonal.clim:stream-default-view window)))))
    (and (typep clim-view 'eikonal.clim.view)
         (eikonal.view clim-view))))

(defun current-cursor ()
  (if (current-surface-window)
      ;; surface 的字符光标在 session 的 view state；cluffer 光标只在 buffer 文档上
      ;; 有意义（模式行、按词移动等仍在用它）。
      (let* ((session (document-surface-session (current-surface-window)))
             (document (and session (eikonal.base:session-document session))))
        (and (typep document 'base:standard-buffer)
             (eikonal.text.editing:point document)))
      (let ((view (current-view)))
        (and view (edit:point (base:site view))))))

(defun current-buffer ()
  (if (current-surface-window)
      (let ((document (document-surface-document (current-surface-window))))
        (and (typep document 'base:standard-buffer) document))
      (let ((cursor (current-cursor)))
        (and cursor (eikonal.cluffer:buffer cursor)))))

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
