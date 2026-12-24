;;; 转录里的消息 presentation（GB1：从 CHAT-COMMANDS.LISP 拆出）。
(cl:in-package #:eikonal.editor.chat)

(defmethod inline-object-presentation-type ((object eikonal.chat:chat-message))
  "消息的 decoration 用 CHAT-MESSAGE-PRESENTATION，点击才能走 translator。"
  'chat-message-presentation)

;; 不给普通左键挂 translator：点击由 CHAT-TRANSCRIPT-BUFFER-PANE 的 HANDLE-EVENT
;; 直接按画出来的记录/行区间处理（它还要做重画与兜底）。挂了 :SELECT 之后，CLIM
;; 的 input context 会先吃掉点击，窗格的 HANDLE-EVENT 根本收不到 —— 第一次切换
;; 时 presentation 命中又用的是旧坐标，表现就是“偏两行且调不到”。
;; Shift+左键 describe 仍走上面的 :DESCRIBE-CHAT-MESSAGE。

(eikonal.editor.base:define-internal-command (com-new-chat :name "Start a new chat"
                                           :command-table global-table) ()
  "为当前页面所在的工作区开一条**新对话**：面板清空，模型侧的上下文从头开始（M-x 里叫
\"Start a new chat\"，也可按 C-x n）。

锚点走 FRAME-CHAT-ANCHOR：缓冲区标签页按文件/目录算，`.md`/`.eikon` 的 tree 文档按
它自己的路径算 —— 以前这里只问 `EDITOR-PAGE-BUFFER`，tree 文档上是 NIL，命令就只提示
一句「没有可用的标签页」然后什么都不做（用户 2026-11-19：「执行了 eikonal.editor.chat:new-chat，没有出现
新的对话窗口」）。

旧的那条对话不删，仍留在登记表里（照常落盘，见 CHAT 的 NEW-CHAT-SESSION）；旧对话还在
跑回合时也能开新对话，旧回合继续在后台跑。"
  (let ((frame eikonal.clim:*application-frame*))
    (if (not (typep frame 'eikonal))
        (display-message "没有可用的窗口，开不了新对话")
        (let ((session (eikonal.chat:new-chat-session (eikonal.editor.chat:frame-chat-anchor frame))))
          (if (null session)
              (display-message "开不了新对话")
              (progn
                (eikonal.editor.chat:show-chat-session frame session)
                ;; C-x n 从对话区发出时，新会话没有消息，焦点若留在只读的转录区，
                ;; C-y/M-y 和普通字符都会报未绑定/被吞掉（2026-12-23 用户报）。
                ;; 新对话是「要开始写」的动作，把焦点交给输入框；从编辑区发出时不抢。
                (when (eq (eikonal.editor.surface:focus-target-kind
                           (eikonal.editor.surface:focus-target frame))
                          :transcript)
                  (eikonal.editor.chat:chat-layout-intent frame :type))
                (display-message "开了一条新对话")))))))

(eikonal.editor.base:define-internal-command (com-chat-interrupt :name "Interrupt the running turn"
                                                 :command-table global-table) ()
  "请后端打断当前会话正在跑的那一个回合（M-x 里叫 \"Interrupt the running turn\"，也可按 C-c C-c）。

回合线程不会被硬杀：请求送给后端的 AGENT-CANCEL 那条路（见 DSH 后端），它清掉排队的工作、
中止当前活动的信号，跑回合那个线程在下一个检查点收尾；面板接着显示已经产出的部分，并落一条
打断说明。没有在跑的回合、或者后端接不了这一请求，就只提示一下，什么也不动。"
  (let* ((frame eikonal.clim:*application-frame*)
         (session (and (typep frame 'eikonal) (frame-chat-session frame))))
    (cond
      ((null session)
       (display-message "还没有对话：C-M-O 先打开一个目录或文件"))
      ((not (eq (eikonal.chat:chat-session-state session) :running))
       (display-message "现在没有在跑的回合"))
      ((eikonal.chat:chat-interrupt-turn session)
       ;; 记号已经立起来，底下那行状态立刻写成「打断中……」；真正收尾后由回合线程
       ;; 排队刷新（见 SEND-CHAT-MESSAGE 的收尾）。
       (eikonal.editor.chat:refresh-chat-status frame)
       (display-message "已请求打断这一回合，等它收尾"))
      (t
       (display-message "这一回合已经收尾，没打断成")))
    t))

;;; 输入框自己那张命令表：**继承共享文本编辑表 text-editing-table**（motion + insert +
;;; delete + kill + undo），所以 C-d/C-w/M-d/M-BS/Delete/Home/End 与编辑区解析到同一族
;;; 命令。这里只覆盖真正不同的键：Return 发送、Escape 开/收编辑区、C-上/C-下 翻历史
;;; （上下方向键留给多行输入里的光标移动）。
;;;
;;; 以前它继承 document-surface-table，另外每个键绑一个 `com-chat-input-*`；同一手势
;;; 在两边是两套命令，C-d / C-w / M-d / M-BS / Delete 在输入框里干脆没有（CH1-B）。
(eikonal.clim:define-command-table chat-input-table
  :inherit-from (text-editing-table))

;;; 字号键在输入框里也要能用：chat-input-table 不继承 global-table，之前 C-+ / C-- / C-0
;;; 在输入框焦点下是未绑定（2026-12-06 状态栏报 C-0 is not bound）。
(bind-key 'chat-input-table '(#\+ :control) 'set-font-size :larger)
(bind-key 'chat-input-table '(#\- :control) 'set-font-size :smaller)
(bind-key 'chat-input-table '(#\0 :control) 'set-font-size :normal)

(eikonal.editor.base:define-command (com-chat-send :name "Send chat message"
                                            :command-table chat-input-table) ()
  (eikonal.editor.chat:chat-input-send eikonal.clim:*application-frame*))

(eikonal.editor.base:define-command (com-chat-toggle-editor :name "Toggle the editor panel (Escape)"
                                                   :command-table chat-input-table) ()
  "Escape：目标编辑里取消目标并恢复草稿；否则编辑区收着就先打开，展开就收起。"
  (let ((frame eikonal.clim:*application-frame*))
    (if (eikonal.editor.chat:chat-goal-input-mode-p frame) (eikonal.editor.chat:chat-goal-input-cancel frame)
        (eikonal.editor.chat:chat-input-toggle-editor frame))))
;;; 上/下：走共享的「按显示行移动」。输入框是多行文本框，粘贴/换行之后上下必须还是
;;; 编辑器光标；历史换到 C-上 / C-下，只在输入框表里覆盖。
;;; 手势是**键名** `(:up)` / `(:down)`：SDL3 把箭头键报成没有字符的键名。
(eikonal.editor.base:define-command (com-chat-history-previous :name "Previous chat input history"
                                                        :command-table chat-input-table) ()
  (eikonal.editor.chat:chat-input-history eikonal.clim:*application-frame* :previous))

(eikonal.editor.base:define-command (com-chat-history-next :name "Next chat input history"
                                                    :command-table chat-input-table) ()
  (eikonal.editor.chat:chat-input-history eikonal.clim:*application-frame* :next))

(bind-key 'chat-input-table '(#\Return) 'com-chat-send)
(bind-key 'chat-input-table '(#\Newline) 'com-chat-send)
;;; 输入框的 Esc 由 ESCAPE-COMMAND.LISP 统一分派：目标编辑时取消目标，否则
;;; 开/收编辑区（COM-CHAT-TOGGLE-EDITOR 仍是这个动作的实现）。
;; 多行输入里上下键先服务光标（粘贴长文后要能上下走）；历史换到 C-上 / C-下
;; （只在输入框这张表里覆盖；编辑区的 C-上/下仍是按段移动）。
(bind-key 'chat-input-table '(:up) 'eikonal.editor.surface:com-document-surface-up)
(bind-key 'chat-input-table '(:down) 'eikonal.editor.surface:com-document-surface-down)
(bind-key 'chat-input-table '(:up :control) 'com-chat-history-previous)
(bind-key 'chat-input-table '(:down :control) 'com-chat-history-next)

(eikonal.editor.base:define-internal-command (com-chat-copy-markdown
                                :name "Copy chat as Markdown"
                                :command-table global-table) ()
  "把当前会话按 Markdown 复制到 kill ring（每条消息一个角色标题）。"
  (let* ((frame eikonal.clim:*application-frame*)
         (session (and (typep frame 'eikonal) (frame-chat-session frame))))
    (if (null session)
        (display-message "当前没有聊天会话")
        (let ((text (eikonal.chat:chat-session-markdown session)))
          (base:kill-ring-push text)
          (display-message "已复制 Markdown（~d 字）。" (length text))))))

(set-key 'eikonal.editor.chat:chat-transcript-buffer 'global-table
             '((#\c :control) (#\t :control)))
(set-key 'eikonal.editor.chat:chat-copy-markdown 'global-table
             '((#\c :control) (#\m :control)))
(set-key 'eikonal.editor.chat:chat-transcript-follow 'global-table '((#\c :control) (#\f :control)))
(set-key 'eikonal.editor.chat:chat-transcript-buffer-scroll-up 'global-table
             '((#\c :control) (#\u :control)))
(set-key 'eikonal.editor.chat:chat-transcript-buffer-scroll-down 'global-table
             '((#\c :control) (#\n :control)))
(set-key 'eikonal.editor.chat:chat-transcript-buffer-scroll-bottom 'global-table
             '((#\c :control) (#\e :control)))

;;; 输入框那个缓冲区的模式：它给的就是上面那张表，所以「按键查哪张表」这件事跟着
;;; 当前窗格的 session/焦点走，GUI 那边不用为输入框判任何开关（见 FOCUS-TARGET）。
(base:define-mode chat-input-mode
    (:description "Chat input"
     :documentation "聊天输入模式：回车发送，换行用别的键。"
     :command-table 'chat-input-table))

;;; 输入框也是 document surface，所以它也得声明自己的能力边界：默认能力是
;;; fundamental 那一档（:text.edit / :selection / :copy），`SESSION-EDIT` 的能力检查
;;; 会把 :INSERT-OBJECT 直接拒掉 —— 在输入框里按 C-c C-m 只能得到「模式 chat-input-mode
;;; 不允许 document 操作 :INSERT-OBJECT」（用户 2026-11-29 要求输入框能数学输入）。
;;;
;;; 只放到「行内对象」这一档：消息本身仍是纯文本，公式靠 MATH 登记的**显示**投影变成
;;; LaTeX 片段（见 eikonal.math 里 FORMULA 的 DOCUMENT-OBJECT-DISPLAY-TEXT；CM3 T5
;;; 起 PLAIN-TEXT 是空串，发送/占位走 DOCUMENT-RENDERED-TEXT）。块结构与
;;; markdown 标记不开放：输入框不是页面。
(defmethod base:mode-document-capabilities ((mode chat-input-mode))
  (declare (ignore mode))
  '(:text.edit :inline.object :object.edit :selection :copy))

(defun prepare-chat-input-buffer (buffer)
  "把输入框那个缓冲区设成它该有的样子（见 CHAT-INPUT-MODE），返回它。"
  (set-buffer-mode buffer chat-input-mode)
  buffer)

;;; C-M-R 写一条（打开路径那几条键在 files.lisp：C-M-O / C-x C-f / C-x C-s / C-x C-w）。
;;; 面板自己跟着当前标签页走，所以不再有「切到哪条会话」的按键。
;;; （C-M-B 是 backward-expression、C-M-T 是 transpose，都已有主，避开。）
(bind-key 'global-table '(#\r :control :meta) 'eikonal.editor.chat:chat-write)

;;; C-x t：略缩消息（思考 + 超限的工具/正文）「全部展开 / 全部收起」。C-x 那一族里 t 还
;;; 空着（b 切缓冲区、e 收放编辑区、C-f/C-s/C-w 文件、u 撤销、x 换光标与 mark 都已有主）。
(set-key 'eikonal.editor.chat:chat-toggle-folded 'global-table '((#\x :control) (#\t)))

;;; C-x n：开一条新对话（n = new；M-x 里那条命令叫 "Start a new chat"）。C-x 那一族里
;;; n 也空着 —— C-M-N 是新缓冲区，两回事。
(set-key 'eikonal.editor.chat:new-chat 'global-table '((#\x :control) (#\n)))

;;; C-c C-c：打断正在跑的那个回合（照终端里 Ctrl-C 的习惯）。C-c 此前**整条都空着**
;;; （C-x C-c 是退出，那是另一条前缀），所以给它开一个 C-c 前缀、下面只挂这一条。
;;; 绑在 global-table 上，编辑区（fundamental-table）与输入框（chat-input-table）都继承
;;; 得到，字打在哪儿都按得动。
(set-key 'eikonal.editor.chat:chat-interrupt 'global-table '((#\c :control) (#\c :control)))
