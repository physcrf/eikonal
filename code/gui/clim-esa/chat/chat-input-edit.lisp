;;; 编辑后的收尾（GB1：从 CHAT-INPUT.LISP 拆出）。
(cl:in-package #:eikonal.editor.chat)

;;; ---------------------------------------------------------------------------
;;; 编辑后的收尾（T8b-2c：输入框是 document surface）
;;; ---------------------------------------------------------------------------
;;;
;;; 输入框与编辑区共享 text-editing-table：插入、退格、移动、Home/End、C-k、C-y、
;;; C-_ 都作用于焦点 session（见 DOCUMENT-EDITOR 的
;;; %DOCUMENT-EDITOR-SESSION-AND-PANE）；IME/汉字也走 COM-DOCUMENT-EDITOR-INSERT。
;;; 这里只剩「编辑完把 buffer point 对齐、把光标滚进可见区、重画输入框」。

(defmethod eikonal.editor.surface:document-surface-caret-moved ((pane eikonal.editor.chat:chat-input-pane) direction)
  "输入框里移光标也算「人在动」，流式刷新先让路（同 CHAT-INPUT-AFTER-EDIT）。

时刻由默认方法记（`DOCUMENT-SURFACE-PANE`），这里只留这条特化当文档锚点。"
  (declare (ignore direction))
  (call-next-method))

(defun chat-input-after-edit (frame)
  "编辑之后：光标跟着走、重画输入框。"
  (let ((pane (frame-chat-input frame)))
    (when (and pane (eikonal.editor.surface:document-surface-session pane))
      ;; 人正在输入框里动：记下时刻，流式刷新在接下来 0.4 秒内让路（见
      ;; CHAT-LIVE-REFRESH-INTERVAL）。光标移一格只该等自己那次重画，不该排在整段
      ;; 对话区重排后面。
      (with-noted-errors ()
        (setf (frame-chat-caret-activity-at frame) (get-internal-real-time)))
      ;; 光标只有一个真值（view state）；buffer point 在每次编辑收尾对齐到它。
      (eikonal.editor.surface:document-surface-sync-buffer-point pane)
      (with-noted-errors () (eikonal.editor.surface:document-surface-ensure-caret-visible pane))
      (eikonal.clim:redisplay-frame-pane frame pane :force-p t))))
