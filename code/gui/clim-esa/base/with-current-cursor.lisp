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
  "当前 surface 的 cursor：session 的 live cursor（UC1.3 唯一真相）。

没有 session 的 surface（极少：未绑定视图）才退到 buffer 的 document point；
headless/后台 buffer 命令没有 surface，仍用 point，但那不是 GUI caret。
"
  (let ((window (current-surface-window)))
    (when window
      (let ((session (document-surface-session window)))
        (if session
            (base:session-focus-cursor session)
            (let ((document (%surface-call "DOCUMENT-SURFACE-DOCUMENT" window)))
              (and (typep document 'base:buffer)
                   (eikonal.text.editing:point document))))))))

(defun current-buffer-cursor (&optional (buffer (current-buffer)))
  "当前 surface 的 cursor，且它属于 BUFFER；否则 NIL。

补全/缩进这类命令既要“当前光标”又要确认它还在这块 buffer 上；不要退到
`EDIT:POINT`（UC1.3 起那是 headless 状态）。
"
  (let ((cursor (current-cursor)))
    (and cursor buffer
         (eq (edit:cursor-buffer cursor) buffer)
         cursor)))

(defun current-buffer ()
  (if (current-surface-window)
      (let ((document (%surface-call "DOCUMENT-SURFACE-DOCUMENT" (current-surface-window))))
        (and (typep document 'base:buffer) document))
      (let ((cursor (current-cursor)))
        (and cursor (edit:cursor-buffer cursor)))))

(defun current-line-number (&optional (buffer (current-buffer)))
  "当前 cursor 的 0 起行号；没有 surface/session 才回落到 BUFFER 的 point。"
  (let ((cursor (current-cursor)))
    (cond (cursor (edit:cursor-line-number cursor))
          (buffer (edit:cursor-line-number (edit:point buffer))))))

(defun current-column (&optional (buffer (current-buffer)))
  "当前 cursor 的 0 起列号；没有 surface/session 才回落到 BUFFER 的 point。"
  (let ((cursor (current-cursor)))
    (cond (cursor (edit:cursor-column cursor))
          (buffer (edit:cursor-column (edit:point buffer))))))

(defun set-buffer-caret-line-column (buffer line column)
  "Put BUFFER's caret at LINE/COLUMN through the one caret entry point.

当前焦点窗格正显示 BUFFER 时走 session setter（cursor 是唯一真相）；
后台 buffer / line view 没有显示中的 session，才退到 point。返回
\(values line column)。

FM1.7.2：原来的 GUI 命令各自 `(EDIT:MOVE-CURSOR-TO-LINE (EDIT:POINT BUFFER) ...)`，
session caret 因此不跟；删除/合并行这类同时改 document 的命令尤其明显。"
  (let* ((window (current-surface-window))
         (session (and window (document-surface-session window))))
    (if (and session (eq (base:session-document session) buffer))
        (base:session-set-caret
         session (base:document-line-column-position buffer line column))
        ;; FM1-LEGACY: 没有显示中的 session（后台 buffer / line view），只有 point 投影。
        (edit:move-cursor-to-line (edit:point buffer) line column)))
  (values line column))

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
