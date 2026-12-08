;;;; chat-goal-input.lisp --- 把聊天输入框借去写目标（M-x goal）。
;;;;
;;;; M-x goal 不再开迷你缓冲：焦点仍在聊天输入框，只把占位提示从「发消息…」换成
;;;; 目标提示。回车提交目标，Esc 取消并恢复进入前的草稿。这里只放这条输入用途；
;;;; 输入框本身、历史与发送在 CHAT-INPUT.LISP，目标命令在 CHAT-GOAL-COMMANDS.LISP。
;;;;
;;;; 加载顺序：CHAT-INPUT-INVALIDATE 之后、CHAT-COMMANDS 之前（后者在 Escape 命令里
;;;; 调 CHAT-GOAL-INPUT-CANCEL）。
(cl:in-package #:eikonal.editor.chat)

;;; ---------------------------------------------------------------------------
;;; 输入框的第二种用途：写目标（M-x goal）
;;; ---------------------------------------------------------------------------
;;;
;;; M-x goal 不再开迷你缓冲：焦点仍在聊天输入框，只把占位提示从「发消息…」换成
;;; 「输入目标，回车确认，Esc 取消」。回车走 CHAT-GOAL-EXECUTE（建/改目标），
;;; Esc 取消并恢复进入前的草稿。目标不是聊天消息，所以提交成功也不走
;;; SEND-CHAT-MESSAGE / 输入卡片收起。

(defun chat-goal-input-mode-p (frame)
  "FRAME 的输入框是不是正被 M-X GOAL 借去写目标。"
  (and (typep frame 'eikonal)
       (eq (frame-chat-input-intent frame) :goal)))

(defun chat-goal-begin-edit (frame)
  "把焦点交给聊天输入框，进入目标编辑；返回输入框缓冲区，进不去给 NIL。

已经处在目标编辑里就只重新聚焦，不覆盖用户刚敲的字。进入前把普通草稿记在
`CHAT-INPUT-INTENT-DRAFT`，取消时恢复。"
  (unless (typep frame 'eikonal)
    (return-from chat-goal-begin-edit nil))
  (let ((buffer (frame-chat-input-buffer frame)))
    (unless (and buffer (nth-value 0 (eikonal.editor.chat:chat-goal-context frame)))
      (display-message "没有可用的会话")
      (return-from chat-goal-begin-edit nil))
    (if (chat-goal-input-mode-p frame)
        (eikonal.editor.chat:chat-input-start-typing frame)
        (let ((draft (base:buffer-text buffer))
              (goal (getf (eikonal.editor.chat:chat-goal-status frame) :goal)))
          ;; 先改正文，成功后再写 frame 槽：跨 document / 只读等失败时不能留下
          ;; 「intent = :GOAL、正文还是旧草稿」的半截状态（下一次回车会把草稿当目标）。
          (eikonal.editor.chat:chat-input-set-text buffer
                               (or (and goal (getf goal :objective)) "")
                               frame)
          (setf (frame-chat-input-intent-draft frame) draft
                (frame-chat-input-intent frame) :goal)
          (eikonal.editor.chat:chat-input-start-typing frame)
          (eikonal.editor.chat:chat-input-refresh-full frame)
          (display-message "输入目标，回车确认，Esc 取消")))
    buffer))

(defun chat-goal-input-restore-draft (buffer frame)
  "把进入目标编辑前的草稿放回 BUFFER；空草稿就清空。

先恢复正文，成功后再清 frame 槽：编辑失败时 intent/draft 还在，用户可以重试，
不会出现「草稿槽已经丢掉、正文还是目标文本」的状态。
"
  (let ((draft (frame-chat-input-intent-draft frame)))
    (if (and draft
             (plusp (length (string-trim '(#\Space #\Tab #\Newline #\Return)
                                         draft))))
        (eikonal.editor.chat:chat-input-set-text buffer draft frame)
        (eikonal.editor.chat:chat-input-clear buffer))
    (setf (frame-chat-input-intent frame) nil
          (frame-chat-input-intent-draft frame) nil)
    (eikonal.editor.chat:chat-input-refresh-full frame)))

(defun chat-goal-input-cancel (frame &key (focus t))
  "Esc：退出目标编辑，恢复进入前的草稿（默认把焦点留在输入框）。"
  (when (chat-goal-input-mode-p frame)
    (let ((buffer (frame-chat-input-buffer frame)))
      (when buffer
        (chat-goal-input-restore-draft buffer frame))
      (when focus
        (eikonal.editor.chat:chat-input-start-typing frame))
      (display-message "取消目标编辑")))
  t)

(defun chat-goal-cancel-if-active (frame)
  "切会话/离开输入框时取消目标编辑，恢复草稿，但不抢焦点。"
  (when (chat-goal-input-mode-p frame)
    (chat-goal-input-cancel frame :focus nil)))

(defun chat-goal-input-send (frame)
  "目标编辑里的回车：把输入框正文提交成 create/edit，成功才退出目标模式。"
  (let* ((buffer (frame-chat-input-buffer frame))
         (text (and buffer (base:buffer-text buffer)))
         (trimmed (and text
                       (string-trim '(#\Space #\Tab #\Newline #\Return) text))))
    (cond
      ((null buffer) nil)
      ((or (null trimmed) (zerop (length trimmed)))
       (display-message "目标不能为空")
       nil)
      (t
       (let* ((goal (getf (eikonal.editor.chat:chat-goal-status frame) :goal))
              (ok (eikonal.editor.chat:chat-goal-execute
                   frame
                   (list :action (if goal :edit :create)
                         :objective trimmed))))
         (when ok
           (chat-goal-input-restore-draft buffer frame)
           (eikonal.editor.chat:chat-input-start-typing frame))
         ok)))))

