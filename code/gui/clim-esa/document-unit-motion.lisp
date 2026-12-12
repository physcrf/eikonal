;;; DOCUMENT-UNIT-MOTION：point 投影写入（CM2.1）。
;;;
;;; 句 / 段 / 整缓冲区单位的光标移动已经由 DC1 的 `EIKONAL.BUFFER:DOCUMENT-MOTION`
;;; 回答，`EDIT:MOVE` 的 document-cursor 通用方法（`document-cursor-move.lisp`）
;;; 是唯一适配器。FM1.7.1 删掉了这里原来为 sentence/paragraph/buffer/semi-buffer
;;; 各写一份的 `EDIT:MOVE` 方法和它们自己的扁平文本扫描 —— 它们和纯层引擎各算
;;; 一套边界，正是「运动两套实现」的最后一个 GUI 副本。
;;;
;;; 这里只剩一件事：命令要把点放到某行某列时，走 session caret（位置真相），
;;; buffer 的 `EDIT:POINT` 只是投影。
(cl:in-package #:eikonal.editor.surface)

;;; ---------------------------------------------------------------------------
;;; point 投影写入（CM2.1）
;;; ---------------------------------------------------------------------------
;;;
;;; 位置真相是 session 的 `VIEW-STATE-CARET`，buffer 的 `EDIT:POINT` 只是投影。
;;; 命令要把点放到某行某列时走这里：BUFFER 正显示在 document surface 上就写
;;; session caret（point 由 session 同步），否则才写 point。直接写 point 的
;;; 回退只发生在后台 buffer / line view，不是第二份投影。

(defun %buffer-shown-in-surface-p (buffer)
  "BUFFER 是否显示在当前焦点的 document surface 上；是则返回该 pane。"
  (let ((pane (with-noted-errors ()
                (eikonal.editor.surface:document-surface-current-pane))))
    (and pane
         (typep pane 'eikonal.editor.surface:document-surface-pane)
         (eq (buffer-of-pane pane) buffer)
         pane)))

(defun goto-buffer-line-column (buffer line column)
  "Set BUFFER's point to LINE/COLUMN, through the session caret when it is shown.

Returns (values line column)."
  (let* ((pane (%buffer-shown-in-surface-p buffer))
         (session (and pane
                       (eikonal.editor.surface:document-surface-session pane))))
    (if session
        (eikonal.base:session-set-caret
         session (base:document-line-column-position buffer line column))
        ;; CM2-ALLOW: BUFFER 没有显示中的 surface（后台/line view 回退），只有 point 投影。
        (edit:move-cursor-to-line (edit:point buffer) line column))
    (values line column)))
;;; FM1-LEGACY: direct caret/point writes remain; see dev/cursor-writes.json.
