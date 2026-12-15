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

(defmethod eikonal.editor.surface:document-surface-measure-cap-p ((pane eikonal.editor.chat:chat-input-pane))
  "输入框不吃 36em 版心。

输入框本来就在 composer 卡片里（卡片自己已有 16px 留白 + 1px 边框），再套一层
「版心居中」会把它当阅读面：编辑器面板一关、面板铺满整窗，可用宽过了版心，版心
偏移就把正文和光标推到卡片中间——最前面那段空白永远进不去（用户 2026-12-08 报
「光标在输入框无法到最前面」）。输入框是写作位，不是阅读面。"
  (declare (ignore pane))
  nil)

(defmethod eikonal.editor.surface::document-surface-body-padding ((pane eikonal.editor.chat:chat-input-pane))
  "输入框内容的内边距比正文留白小一档。

原来卡片边框到字是 5px（1 边框 + 4 圆角垫）+ 15px（UI-BODY-PADDING）= 20px，
用户 2026-12-15 报「输入框输入位置离边框距离稍微大了一点」。10 个设计像素 = 7px，
边框到字 12px，和常见的 composer 内边距一致。"
  (declare (ignore pane))
  (round (* 10 *ui-scale*)))

(defun chat-input-after-edit (frame)
  "编辑之后：光标跟着走、重画输入框。"
  (let ((pane (frame-chat-input frame)))
    (when (and pane (eikonal.editor.surface:document-surface-session pane))
      ;; 人正在输入框里动：记下时刻，流式刷新在接下来 0.4 秒内让路（见
      ;; CHAT-LIVE-REFRESH-INTERVAL）。光标移一格只该等自己那次重画，不该排在整段
      ;; 对话区重排后面。
      (with-noted-errors ()
        (setf (frame-chat-caret-activity-at frame) (get-internal-real-time)))
      ;; 光标只有一个真值（session cursor，UC1.3）。
      (with-noted-errors () (eikonal.editor.surface:document-surface-ensure-caret-visible pane))
      (eikonal.clim:redisplay-frame-pane frame pane :force-p t))))
