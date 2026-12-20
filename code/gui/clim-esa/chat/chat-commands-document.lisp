;;; 对话 document 窗口（GB1：从 CHAT-COMMANDS.LISP 拆出）。
(cl:in-package #:eikonal.editor.chat)

;;; ---------------------------------------------------------------------------
;;; 会话的 document 视图
;;; ---------------------------------------------------------------------------

(defvar *chat-document-window* nil
  "最近打开的聊天 document 窗口；再按 M-x show-chat-document 时复用。")

(defun chat-document-for-session (session)
  (eikonal.editor.chat:chat-session-document-for-display session))

(defun show-chat-document-window (session)
  "打开或复用 SESSION 的只读 document session，返回那个 frame。

每次重建 builder；面板自己每 0.5 秒把会话 document 投影到 surface。
"
  (let ((frame *chat-document-window*))
    (if (and frame
             (member (eikonal.clim:frame-state frame) '(:enabled :shrunk)))
        (progn
          (setf (document-editor-refresh-builder frame)
                (lambda () (chat-document-for-session session)))
          (eikonal.editor.surface:refresh-read-only-document-session
           frame (chat-document-for-session session))
          (eikonal.clim:raise-frame frame)
          frame)
        (let ((frame
                (eikonal.editor.surface:open-read-only-document-session
                 (chat-document-for-session session)
                 :title "*Chat Document*"
                 :builder (lambda () (chat-document-for-session session)))))
          ;; TF1 #11：C-c C-d 与主转录同族（设了聊天族 :CHAT，否则 :PROSE）。
          (let* ((window-session (eikonal.editor.surface::document-editor-session frame))
                 (state (and window-session
                             (base:session-view-state window-session))))
            (when state
              (setf (base:view-font-profile state)
                    (eikonal.editor.base:chat-transcript-font-profile))))
          (eikonal.editor.surface:document-surface-refresh frame)
          (setf *chat-document-window* frame)))))

(eikonal.editor.base:define-internal-command (com-show-chat-document
                                :name "Show chat document"
                                :command-table global-table) ()
  "把当前会话显示成一个 document 窗口：一条消息一个 message-node（Phase 5 的起点）。

文档窗口的源是 builder：每次按 g 都从会话现取消息，所以新消息一出现就能看到；流式
回答的中间状态还没落成消息，暂时不在这个视图里。
"
  (let* ((frame eikonal.clim:*application-frame*)
         (session (and (typep frame 'eikonal) (frame-chat-session frame))))
    (cond ((null session)
           (display-message "还没有对话。"))
          (t
           (show-chat-document-window session)
           (display-message "聊天 document 窗口已打开。")))))

(set-key 'show-chat-document 'global-table
             '((#\c :control) (#\d :control)))


;;; 聊天用户入口：旧 COM-* 只做实现，M-x 里只出现无前缀名字。
(eikonal.editor.base:define-user-command (chat-copy-markdown :from com-chat-copy-markdown
                                            :name "Copy chat as Markdown"
                                            :command-table global-table) ()
  "用户入口：把当前会话按 Markdown 复制到 kill ring。")

(eikonal.editor.base:define-user-command (chat-refresh-full
                                            :name "Refresh the chat panel (full)"
                                            :command-table global-table) ()
  "用户入口：从会话消息整段重建聊天面板。

流式期间的 live 文档可能把代码围栏拆成多块，或留下旧的折叠/版式；这条命令按最终消息
重新投影一次。"
  (let ((frame eikonal.clim:*application-frame*))
    (when (typep frame 'eikonal)
      (eikonal.editor.chat:refresh-chat-transcript frame :full t)
      ;; 如果当前看的是 C-c C-d 的聊天 document 窗口，那块 surface 也要按新
      ;; document 重排；只刷主面板不会动它。
      (let ((document-window *chat-document-window*)
            (session (frame-chat-session frame)))
        (when (and document-window session
                   (member (eikonal.clim:frame-state document-window)
                           '(:enabled :shrunk)))
          (setf (document-editor-refresh-builder document-window)
                (lambda () (chat-document-for-session session)))
          (eikonal.editor.surface:refresh-read-only-document-session
           document-window (chat-document-for-session session)))))))

(eikonal.editor.base:define-user-command (chat-transcript-follow :from com-chat-transcript-follow
                                            :name "Follow the chat in *chat-transcript*"
                                            :command-table global-table) ()
  "用户入口：开关对话缓冲区的跟随。")

(eikonal.editor.base:define-user-command (chat-transcript-buffer-scroll-up
                                            :name "Scroll the chat panel up"
                                            :command-table global-table) ()
  "用户入口：聊天面板向旧消息方向翻（surface 上滚 400px）。"
  (eikonal.editor.chat:chat-surface-scroll-by eikonal.clim:*application-frame* -400))

(eikonal.editor.base:define-user-command (chat-transcript-buffer-scroll-down
                                            :name "Scroll the chat panel down"
                                            :command-table global-table) ()
  "用户入口：聊天面板向新消息方向翻（surface 上滚 400px）。"
  (eikonal.editor.chat:chat-surface-scroll-by eikonal.clim:*application-frame* 400))

(eikonal.editor.base:define-user-command (chat-transcript-buffer-scroll-bottom
                                            :name "Jump the chat panel to the latest"
                                            :command-table global-table) ()
  "用户入口：聊天面板跳回最新一页。"
  (eikonal.editor.chat:chat-scroll-transcript-to-bottom eikonal.clim:*application-frame*))

(eikonal.editor.base:define-user-command (chat-write :from com-chat-write :name "Write a chat message"
                                                      :command-table global-table) ()
  "用户入口：把字交给聊天输入框。")

(eikonal.editor.base:define-user-command (chat-scroll-to-bottom :from com-chat-scroll-to-bottom
                                            :name "Scroll the chat panel to the bottom"
                                            :command-table global-table) ()
  "用户入口：把对话面板滚回最新一条。")

(eikonal.editor.base:define-user-command (chat-toggle-folded :from com-chat-toggle-folded
                                            :name "Fold or unfold long messages"
                                            :command-table global-table) ()
  "用户入口：全部展开/收起长消息与过程串。")

(eikonal.editor.base:define-user-command (chat-focus-transcript :from com-chat-focus-transcript
                                            :name "Focus the chat output"
                                            :command-table global-table) ()
  "用户入口：把焦点交给聊天输出面板。")

(eikonal.editor.base:define-user-command (focus-chat-input :from com-focus-chat-input
                                            :name "Focus the chat input"
                                            :command-table global-table) ()
  "用户入口：把焦点交给聊天输入框。")


;;; 聊天剩余用户入口。
(eikonal.editor.base:define-user-command (chat-transcript-buffer :from com-chat-transcript-buffer
                                            :name "Open the chat transcript in a buffer"
                                            :command-table global-table) ()
  "用户入口：把当前会话的纯文本副本放进普通缓冲区。")

(eikonal.editor.base:define-user-command (new-chat :from com-new-chat :name "Start a new chat"
                                                    :command-table global-table
                                                    :safety :write :approval :never
                                                    :undo-group nil :agent-callable :yes) ()
  "用户入口：为当前标签页开一条新对话。")

(eikonal.editor.base:define-user-command (chat-interrupt :from com-chat-interrupt :name "Interrupt the running turn"
                                                          :command-table global-table
                                                          :safety :write :approval :never
                                                          :undo-group nil :agent-callable :yes) ()
  "用户入口：打断当前会话正在跑的回合。")

(eikonal.editor.base:define-user-command (describe-chat-message
                                            :name "Describe chat message"
                                            :command-table global-table)
    ((message 'chat-message-presentation :prompt "message"))
  "用户入口：报告一条聊天消息的摘要。"
  (com-describe-chat-message message))

(eikonal.editor.base:define-user-command (show-chat-document :from com-show-chat-document
                                            :name "Show chat document"
                                            :command-table global-table) ()
  "用户入口：把当前会话显示成 document 窗口。")

;;; ---------------------------------------------------------------------------
;;; 手动压缩当前会话的模型上下文
;;; ---------------------------------------------------------------------------

(defun chat-compact-request (frame)
  "请后端手动压缩 FRAME 当前会话的模型上下文；启动成功返回 T。

压缩本身是一次摘要模型请求，不能占着 frame 线程跑：命令线程只记下「正在压缩」并
起一个后台线程；结果回来后作为一条系统消息写进对话区并排队重画。压缩期间
`CHAT-SESSION-COMPACTING-P` 挡住新回合（见 CHAT-BEGIN-TURN），避免和 agent 的
maintenance 阶段抢同一份日志。"
  (let* ((session (and (typep frame 'eikonal) (frame-chat-session frame)))
         (backend (and session (eikonal.chat:chat-session-backend session))))
    (cond
      ((null session)
       (display-message "还没有对话。")
       nil)
      ((null backend)
       (display-message "当前会话没有后端，不能压缩。")
       nil)
      ((eq (eikonal.chat:chat-session-state session) :running)
       (display-message "上一回合还在跑，等它结束再压缩。")
       nil)
      ((eikonal.chat:chat-session-compacting-p session)
       (display-message "正在压缩上下文，等它完成。")
       nil)
      (t
       (setf (eikonal.chat:chat-session-compacting-p session) t)
       (eikonal.chat:chat-append-message
        session :system "正在压缩上下文……" :kind :text)
       (refresh-chat-transcript frame :force-follow t)
       (handler-case
           (progn
             (eikonal.clim.sys:make-process
              (lambda ()
                (let ((*standard-output* (make-broadcast-stream))
                      (*error-output* (make-broadcast-stream)))
                  (with-turn-thread-error-boundary (session)
                    (unwind-protect
                         (handler-case
                             (multiple-value-bind (text error-p)
                                 (eikonal.chat:chat-backend-compact backend session)
                               (eikonal.chat:chat-append-message
                                session :system text
                                :kind (if error-p :error :text)
                                :error-p (and error-p t))
                               ; swallow-ok: compact 后刷新排队是 UI 通知；压缩结果已记录
                               (ignore-errors
                                 (queue-chat-refresh frame :full t)))
                           (error (condition)
                             ; swallow-ok: compact 后刷新排队是 UI 通知；压缩结果已记录
                             (ignore-errors
                               (eikonal.chat:chat-append-message
                                session :system
                                (format nil "压缩失败：~a" condition)
                                :kind :error :error-p t)
                               (queue-chat-refresh frame :full t))))
                      (setf (eikonal.chat:chat-session-compacting-p session) nil)))))
              :name "eikonal chat compact")
             t)
         (error (condition)
           (setf (eikonal.chat:chat-session-compacting-p session) nil)
           (display-message "压缩没有启动：~a" condition)
           nil))))))

(eikonal.editor.base:define-user-command
    (chat-compact :name "Compact the chat context"
                  :command-table global-table)
    ()
  "手动压缩当前会话的模型上下文（即使还没到自动阈值）。"
  (chat-compact-request eikonal.clim:*application-frame*))
