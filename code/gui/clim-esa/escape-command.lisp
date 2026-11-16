;;; 焦点感知的 Esc：所有交互表面共用一个转移点。
;;;
;;; 以前每张命令表各绑一个 Esc：输入框绑开/收编辑区，编辑面板绑开/收聊天列，line view
;;; 绑回 surface，临时窗口绑关清单，只读文档窗口绑退出。任何一条漏改，Esc 就会落到继承
;;; 链上的其它动作（最严重的是 FRAME-EXIT）。这里把「Esc 现在该做什么」收成一个命令，
;;; 由 FOCUS-TARGET、临时窗口栈、帮助/补全状态决定；具体命令表只负责把键指过来。
;;;
;;; 真键盘的 Esc 是键名 :ESCAPE（SDL2 编辑键没有字符），合成按键/审计是 #\Escape；
;;; 两种形状都绑。
(cl:in-package #:eikonal.editor.base)

(defun %escape-temporary-buffer (frame)
  "FRAME 上打开的临时窗口缓冲区；没有给 NIL。"
  (loop for buffer being the hash-keys of *temporary-window-states*
        using (hash-value state)
        when (eq (first state) frame)
          return buffer))

(defun focus-escape (frame)
  "按当前焦点给 Esc 一个落点；返回实际执行的命令符号（给审计看）。

顺序是**模态优先**：补全/帮助/临时窗口先收；然后是聊天焦点（转录区 → 输入框）；
最后才是编辑区（line view → 可编辑 surface，编辑面板 → 开/收聊天列）。这样
Esc 永远只处理「最上面那一层」，不会从输入框一步退到 frame-exit。"
  (cond
    ((null frame)
     (mini:display-message "Esc：没有活动窗口")
     nil)
    ;; 独立 document 窗口（不是主 frame）：Esc 仍是关窗。
    ((and (not (typep frame 'eikonal))
          (typep frame 'document-editor))
     (com-document-surface-quit)
     'com-document-surface-quit)
    ((not (typep frame 'eikonal))
     (mini:display-message "Esc：这个窗口没有可处理的焦点")
     nil)
    ;; 补全/帮助/临时窗口是模态层，先于焦点 KIND。
    ((frame-completion-session frame)
     (com-completion-cancel)
     'com-completion-cancel)
    ((or (frame-help-full-window-p frame)
         (typep (current-buffer) 'help-buffer))
     (com-help-quit)
     'com-help-quit)
    ((%escape-temporary-buffer frame)
     (let ((buffer (%escape-temporary-buffer frame)))
       (close-temporary-window buffer frame)
       'close-temporary-window))
    ((and (chats-buffer-p (current-buffer))
          (chats-frame))
     ;; 清单被当成普通缓冲区显示（没走临时窗口）时，Esc 至少把它关掉。
     (com-chats-quit)
     'com-chats-quit)
    (t
     (let ((kind (focus-target-kind (focus-target frame))))
       (case kind
         (:transcript
          (com-chat-focus-input)
          'com-chat-focus-input)
         (:input
          (com-chat-toggle-editor)
          'com-chat-toggle-editor)
         (t
          (cond
            ((frame-main-surface-line-view-p frame)
             (open-main-document-surface frame)
             'main-line-view-resume-editing)
            ((typep frame 'document-editor)
             (com-document-surface-quit)
             'com-document-surface-quit)
            (t
             (com-toggle-chat-panel)
             'toggle-chat-panel))))))))

(define-internal-command (com-focus-escape
                          :name "Escape: act on the current focus"
                          :command-table fundamental-table)
    ()
  "焦点感知的 Esc；见 FOCUS-ESCAPE。"
  (focus-escape eikonal.clim:*application-frame*))

;;; 所有会接收 Esc 的交互表都指到同一个命令。补全表保留自己的取消命令：补全会话
;;; 没建立时 Esc 仍应是「取消补全」而不是落到别的层。
(dolist (table '(fundamental-table
                 main-document-surface-table
                 main-line-view-table
                 document-surface-table
                 chat-input-table
                 chat-surface-table
                 chats-table
                 help-table))
  (bind-key table '(:escape) 'com-focus-escape)
  (bind-key table '(#\Escape) 'com-focus-escape))
