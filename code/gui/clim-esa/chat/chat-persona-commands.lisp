;;; 身份（persona）的命令入口：从 CHAT-COMMANDS 拆出（文件大小棘轮）。
(cl:in-package #:eikonal.editor.base)

;;; ---------------------------------------------------------------------------
;;; 身份（persona）
;;; ---------------------------------------------------------------------------

(eikonal.editor.base:define-internal-command (com-chat-persona
                                              :name "Choose the chat persona"
                                              :command-table global-table) ()
  "选择当前对话的身份（persona）。

可选：`auto`（按当前页面推；推不出用部署默认）或 `lisp-master` / `writing` /
`math` / `mathematician` / `theoretical-physicist` / `research` / `general`
（也接受「数学家」「理论物理学家」等中文别名）。这是**闭集**：只换一段预定义的人设前缀，不接受自由文本
（用户内容不能直接改写 system prompt）。选择落盘，同一条对话重开还用它；下一回合
生效（状态栏下一次刷新时更新）。
"
  (let* ((frame eikonal.clim:*application-frame*)
         (session (and (typep frame 'eikonal) (frame-chat-session frame))))
    (cond
      ((null session)
       (mini:display-message "还没有对话：C-M-O 先打开一个目录或文件"))
      (t
       (let* ((current (eikonal.chat:chat-session-persona session))
              (default (or (eikonal.chat:chat-persona-name current) "auto"))
              (answer (read-minibuffer-line
                       (eikonal.clim:frame-standard-input frame)
                       (format nil "身份（~{~a~^/ ~}）："
                               (eikonal.chat:chat-persona-names))
                       :default default
                       :completions (eikonal.chat:chat-persona-names))))
         (when answer
           (let ((key (eikonal.chat:chat-persona-from-name answer)))
             (cond
               ((eq key :unknown)
                (mini:display-message "没有这个身份：~a" answer))
               (t
                (setf (eikonal.chat:chat-session-persona session) key)
                (eikonal.chat:chat-store-note-change session)
                (mini:display-message "身份：~a（下一回合生效）"
                                      (if key
                                          (eikonal.chat:chat-persona-label key)
                                          "auto（按页面）")))))))))))

(eikonal.editor.base:define-user-command (chat-persona :from com-chat-persona
                                                       :name "Choose the chat persona"
                                                       :command-table eikonal.editor.base::global-table
                                                       :safety :write :approval :never
                                                       :undo-group nil) ()
  "用户入口：选择当前对话的身份（M-x chat-persona）。")
