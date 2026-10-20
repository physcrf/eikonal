;;; 聊天面板的命令、命令表与按键绑定。
;;;
;;; 从 chat.lisp 拆出来：命令是界面入口，不参与对话排版；加载顺序在 chat.lisp 与
;;; chat-status.lisp 之后。
(cl:in-package #:eikonal.clim.base)

;;; ---------------------------------------------------------------------------
;;; 命令
;;; ---------------------------------------------------------------------------

(defun show-chat-session (frame session)
  "让面板显示 SESSION，并重画一遍（对话、底下那行状态、输入行）。"
  ;; 换了会话：输入框的翻历史状态要复位，否则会把上一条会话的历史串过来（游标按输入框
  ;; 缓冲区存，会话换了它自己发现不了）。还是同一条会话就别动 —— 用户在翻历史时面板
  ;; 因为重画/切回同一个锚点又走一遍这里，复位会把正在翻的位置清掉。
  (let ((changed (not (eq (frame-chat-session frame) session))))
    (setf (frame-chat-session frame) session)
    (when changed
      (reset-chat-input-history frame)
      ;; 换了会话，面板光标原来锚的那一项不在新会话里了：清掉锚，下一次重画/聚焦时
      ;; 落到最新一项（见 CHAT-TRANSCRIPT-CURRENT-REGION）。
      (setf (frame-chat-transcript-cursor-key frame) nil
            (frame-chat-transcript-cursor-line frame) 0
            (frame-chat-transcript-cursor-column frame) 0
            (frame-chat-transcript-cursor-goal-column frame) 0))
    ;; 换了会话就从新会话的底部看起；还是同一条会话（切回同一个锚点、面板重画）则保持
    ;; 读者当前的位置（见 REFRESH-CHAT-TRANSCRIPT 的 FOLLOW）。
    (refresh-chat-transcript frame :follow changed))
  ;; 底下那行状态也跟着换（每会话各记各的回合计时与用量）。
  (refresh-chat-status frame)
  ;; 输入行同样只在挂载之后才重画：ENABLE-FRAME 那一次它可能还没挂上（同
  ;; REFRESH-CHAT-TRANSCRIPT 的道理）。
  (let ((input (frame-chat-input frame)))
    (when (and input (eikonal.clim:sheet-grafted-p input))
      (eikonal.clim:redisplay-frame-pane frame input :force-p t)))
  session)

(defun refresh-chat-panel (frame)
  "让面板显示 FRAME **当前标签页**的那条会话。

切标签（SHOW-BUFFER）与 frame 刚启用时都调它；面板因此永远跟着当前标签页走，不再需要
「看项目聊天 / 看本标签页聊天」这样两条命令。"
  ;;
  ;; 当前标签页取 `PRESENT-BUFFER FRAME`，不是 `FRAME:CURRENT-BUFFER`：后者不收参数，
  ;; 读的是 **动态变量** `*ESCLADOS-INSTANCE*`，而这两条调用路（`ENABLE-FRAME` 钩子与
  ;; `SHOW-BUFFER`）里它未必绑在这个 frame 上 —— 实测 `ENABLE-FRAME` 那一趟传 frame 进去
  ;; 直接报「invalid number of arguments: 1」，窗口还没显示就整个崩掉。frame 自己就是
  ;; esclados 实例，直接问它。
  (when (typep frame 'climacs)
    ;; 同样问编辑区那一块（见 EDITOR-PAGE-BUFFER）：字在输入框里时，面板该显示的还是
    ;; 那块页面所属的会话。
    (let ((buffer (editor-page-buffer frame)))
      (when buffer
        (show-chat-session frame (buffer-chat-session buffer))))))

(eikonal.clim.base:define-command (com-chat-write :name "Write a chat message"
                                             :command-table global-table) ()
  "把字交给输入框（也可以直接点它那三行）。

这时**当前窗格就是输入框**（见 GUI.LISP 的 PRESENT-WINDOW），于是打的字进它；回车
发出、Escape 或点一下编辑区就交回编辑器。"
  (let ((frame eikonal.clim:*application-frame*))
    (if (null (frame-chat-session frame))
        (mini:display-message "还没有对话：C-M-O 先打开一个目录或文件")
        (chat-input-focus frame))))

(eikonal.clim.base:define-command (com-chat-scroll-to-bottom
                                :name "Scroll the chat panel to the bottom"
                                :command-table global-table) ()
  "把对话面板滚回最新一条（与状态行右端那个 `↓` 同一个动作）。"
  (let ((frame eikonal.clim:*application-frame*))
    (when (typep frame 'climacs)
      (let ((transcript (frame-chat-transcript frame)))
        (when transcript
          (chat-scroll-transcript-to-bottom transcript)
          (refresh-chat-status frame))))))

(eikonal.clim.base:define-command (com-chat-toggle-folded :name "Fold or unfold long messages"
                                                     :command-table global-table) ()
  "全部展开 / 全部收起这条会话里**要略缩的消息与过程串**（思考 + 超限的工具/正文；串打开
后里面每条也一起翻）。

一条一条地翻也可以：**点那个框 / 那条行**（见「长消息（含思考）：略缩框」）。这条键是
「都给我看 / 都收起来」那个整体开关 —— 思考框那套推广过来之后，它管的就不只是思考了。"
  (let* ((frame eikonal.clim:*application-frame*)
         (session (and (typep frame 'climacs) (frame-chat-session frame))))
    (when session
      (toggle-all-chat-message-expanded session)
      (refresh-chat-transcript frame))))

;; Shift + 左键点一条消息：走它的 presentation，不翻折叠框。普通左键的手感不变。
(eikonal.clim:define-gesture-name :describe-chat-message :pointer-button-press
  (:left :shift))

(eikonal.clim.base:define-command (com-describe-chat-message
                                :name "Describe chat message"
                                :command-table global-table)
    ((message 'chat-message-presentation :prompt "message"))
  "在迷你缓冲里报一条消息的 role/kind/字数/工具名与前 80 个字。"
  (let* ((text (chat:chat-message-text message))
         (preview (if (> (length text) 80)
                      (concatenate 'string (subseq text 0 80) "…")
                      text)))
    (mini:display-message "~(~a~)/~(~a~) · ~d 字~@[ · ~a~]：~a"
                          (chat:chat-message-role message)
                          (chat:chat-message-kind message)
                          (length text)
                          (chat:chat-message-tool-name message)
                          preview)))

(eikonal.clim:define-presentation-to-command-translator
    chat-message->com-describe-chat-message
    (chat-message-presentation com-describe-chat-message global-table
     :gesture :describe-chat-message
     :priority 1)
    (object)
  (list object))

(eikonal.clim.base:define-command (com-new-chat :name "Start a new chat"
                                           :command-table global-table) ()
  "为当前标签页的目录开一条**新对话**：面板清空，模型侧的上下文从头开始（M-x 里叫
\"Start a new chat\"，也可按 C-x n）。

旧的那条对话不删，仍留在登记表里（照常落盘，见 CHAT 的 NEW-CHAT-SESSION）；上一回合还在
跑时不开，提示等它答完。"
  (let* ((frame eikonal.clim:*application-frame*)
         (buffer (and (typep frame 'climacs) (editor-page-buffer frame))))
    (if (null buffer)
        (mini:display-message "没有可用的标签页，开不了新对话")
        (let ((session (chat:new-chat-session (buffer-anchor buffer))))
          (if (null session)
              (mini:display-message "上一回合还在跑，等它答完再开新对话")
              (progn
                (show-chat-session frame session)
                (mini:display-message "开了一条新对话")))))))

(eikonal.clim.base:define-command (com-chat-interrupt :name "Interrupt the running turn"
                                                 :command-table global-table) ()
  "请后端打断当前会话正在跑的那一个回合（M-x 里叫 \"Interrupt the running turn\"，也可按 C-c C-c）。

回合线程不会被硬杀：请求送给后端的 AGENT-CANCEL 那条路（见 DSH 后端），它清掉排队的工作、
中止当前活动的信号，跑回合那个线程在下一个检查点收尾；面板接着显示已经产出的部分，并落一条
打断说明。没有在跑的回合、或者后端接不了这一请求，就只提示一下，什么也不动。"
  (let* ((frame eikonal.clim:*application-frame*)
         (session (and (typep frame 'climacs) (frame-chat-session frame))))
    (cond
      ((null session)
       (mini:display-message "还没有对话：C-M-O 先打开一个目录或文件"))
      ((not (eq (chat:chat-session-state session) :running))
       (mini:display-message "现在没有在跑的回合"))
      ((chat:chat-interrupt-turn session)
       ;; 记号已经立起来，底下那行状态立刻写成「打断中……」；真正收尾后由回合线程
       ;; 排队刷新（见 SEND-CHAT-MESSAGE 的收尾）。
       (refresh-chat-status frame)
       (mini:display-message "已请求打断这一回合，等它收尾"))
      (t
       (mini:display-message "这一回合已经收尾，没打断成")))
    t))

;;; 输入框自己那张命令表：它**继承 fundamental-table**，所以打字、退格、移动、C-k
;;; 这些编辑键照旧有效（输入框是一个真缓冲区，那些命令本来就作用于当前窗格），
;;; 这里只挑出两个键换掉 —— 回车改成「发出去」、Escape 改成「交给编辑器」。
(eikonal.clim:define-command-table chat-input-table
  :inherit-from (eikonal.clim.view.fundamental:fundamental-table))

(eikonal.clim.base:define-command (com-chat-send :name "Send chat message"
                                            :command-table chat-input-table) ()
  (chat-input-send eikonal.clim:*application-frame*))

(eikonal.clim.base:define-command (com-chat-leave-input :name "Leave the chat input"
                                                   :command-table chat-input-table) ()
  (chat-input-leave eikonal.clim:*application-frame*))

;;; 上/下：翻历史。这张表继承 fundamental-table，而上下在 motion-table 里绑的是「按显示行
;;; 移动」—— 在这里直接绑就**覆盖**了那一对，编辑区照旧按显示行移动（见
;;; BASE/MOTION-TABLE.LISP，那里一个字不动）。手势是**键名** `(:up)` / `(:down)`：SDL2
;;; 把箭头键报成没有字符的键名，写成字符手势永远匹配不上。
(eikonal.clim.base:define-command (com-chat-history-previous :name "Previous chat input history"
                                                        :command-table chat-input-table) ()
  (chat-input-history eikonal.clim:*application-frame* :previous))

(eikonal.clim.base:define-command (com-chat-history-next :name "Next chat input history"
                                                    :command-table chat-input-table) ()
  (chat-input-history eikonal.clim:*application-frame* :next))

(bind-key 'chat-input-table '(#\Return) 'com-chat-send)
(bind-key 'chat-input-table '(#\Newline) 'com-chat-send)
(bind-key 'chat-input-table '(#\Escape) 'com-chat-leave-input)
(bind-key 'chat-input-table '(:up) 'com-chat-history-previous)
(bind-key 'chat-input-table '(:down) 'com-chat-history-next)

;;; 输入框那个缓冲区的模式：它给的就是上面那张表，所以「按键查哪张表」这件事跟着
;;; 当前窗格走，GUI 那边不用为输入框判任何开关（见 MAKE-VIEW-FOR-BUFFER 与
;;; fundamental 的 COMMAND-TABLE）。
(base:define-mode chat-input-mode
    (:description "Chat input"
     :command-table 'chat-input-table))

(defun prepare-chat-input-buffer (buffer)
  "把输入框那个缓冲区设成它该有的样子（见 CHAT-INPUT-MODE），返回它。"
  (set-buffer-mode buffer chat-input-mode)
  buffer)

;;; C-M-R 写一条（打开路径那几条键在 files.lisp：C-M-O / C-x C-f / C-x C-s / C-x C-w）。
;;; 面板自己跟着当前标签页走，所以不再有「切到哪条会话」的按键。
;;; （C-M-B 是 backward-expression、C-M-T 是 transpose，都已有主，避开。）
(bind-key 'global-table '(#\r :control :meta) 'com-chat-write)

;;; C-x t：略缩消息（思考 + 超限的工具/正文）「全部展开 / 全部收起」。C-x 那一族里 t 还
;;; 空着（b 切缓冲区、e 收放编辑区、C-f/C-s/C-w 文件、u 撤销、x 换光标与 mark 都已有主）。
(tbl:set-key 'com-chat-toggle-folded 'global-table '((#\x :control) (#\t)))

;;; C-x n：开一条新对话（n = new；M-x 里那条命令叫 "Start a new chat"）。C-x 那一族里
;;; n 也空着 —— C-M-N 是新缓冲区，两回事。
(tbl:set-key 'com-new-chat 'global-table '((#\x :control) (#\n)))

;;; C-c C-c：打断正在跑的那个回合（照终端里 Ctrl-C 的习惯）。C-c 此前**整条都空着**
;;; （C-x C-c 是退出，那是另一条前缀），所以给它开一个 C-c 前缀、下面只挂这一条。
;;; 绑在 global-table 上，编辑区（fundamental-table）与输入框（chat-input-table）都继承
;;; 得到，字打在哪儿都按得动。
(tbl:set-key 'com-chat-interrupt 'global-table '((#\c :control) (#\c :control)))

;;; ---------------------------------------------------------------------------
;;; 输出面板那张命令表：光标在对话区上时按键查它
;;; ---------------------------------------------------------------------------
;;;
;;; 面板不是文本窗格（没有缓冲区、没有 point），所以不继承 fundamental-table：那里
;;; 的插入/删除/按词移动对它没有意义。它只继承 global-table（C-x 一族、C-c C-c 这些
;;; 全局键照旧），另加下面那一组（上下左右四个方向、Tab、Escape、吞字符）。焦点怎么
;;; 落到面板上见 CHAT-TRANSCRIPT-FOCUS：
;;; 点面板、或者按 C-c C-p；从面板按 Escape 回输入框。
(eikonal.clim:define-command-table chat-transcript-table
  :inherit-from (global-table))

(eikonal.clim.base:define-command (com-chat-transcript-previous
                              :name "Move the chat cursor up"
                              :command-table chat-transcript-table) ()
  "面板光标上移一行（到项首再按就跨到上一项的最后一行）。"
  (chat-transcript-move eikonal.clim:*application-frame* :previous))

(eikonal.clim.base:define-command (com-chat-transcript-next
                              :name "Move the chat cursor down"
                              :command-table chat-transcript-table) ()
  "面板光标下移一行（到项尾再按就跨到下一项的第一行）。"
  (chat-transcript-move eikonal.clim:*application-frame* :next))

(eikonal.clim.base:define-command (com-chat-transcript-left
                              :name "Move the chat cursor left"
                              :command-table chat-transcript-table) ()
  "面板光标左移一个字（到行首再按就跨到上一行的行尾）。"
  (chat-transcript-move eikonal.clim:*application-frame* :left))

(eikonal.clim.base:define-command (com-chat-transcript-right
                              :name "Move the chat cursor right"
                              :command-table chat-transcript-table) ()
  "面板光标右移一个字（到行尾再按就跨到下一行的行首）。"
  (chat-transcript-move eikonal.clim:*application-frame* :right))

(eikonal.clim.base:define-command (com-chat-transcript-toggle-fold
                              :name "Unfold the message under the chat cursor"
                              :command-table chat-transcript-table) ()
  "Tab：展开 / 收起光标下面的那个折叠框（键是用户 2026-10-19 点名的）。

光标停在一串过程内容里展开出来的某条成员行上时，翻的是**那一条**（与鼠标点它一样）；
停在整串的总账行上才翻整串。停在不能折的正文上时提示一下，什么也不改。"
  (let ((frame eikonal.clim:*application-frame*))
    (unless (chat-transcript-toggle-fold-at-cursor frame)
      (mini:display-message "光标下面没有可展开的内容"))))

(eikonal.clim.base:define-command (com-chat-transcript-leave
                              :name "Leave the chat output"
                              :command-table chat-transcript-table) ()
  "Escape：把焦点交回输入框（接着打字；再按 Escape 才回编辑区）。"
  (chat-input-focus eikonal.clim:*application-frame*))

(eikonal.clim.base:define-command (com-chat-transcript-ignore
                              :name "Ignore the key"
                              :command-table chat-transcript-table) ()
  "焦点在面板上时打出来的普通字符：什么也不做（见
CMD:COMMAND-FOR-UNBOUND-GESTURES 上的方法）。"
  nil)

;;; 输出面板 / 输入框之间那道门：C-c C-p 去面板（p = panel），面板里 Escape / C-M-R 回
;;; 输入框。C-c C-p 在 C-c 前缀下还没有主（那条前缀目前只有 C-c C-c）。
(eikonal.clim.base:define-command (com-chat-focus-transcript
                              :name "Focus the chat output"
                              :command-table global-table) ()
  "把焦点交给输出面板：方向键移动光标（上下按行、左右按字），Tab 展开光标下的折叠框。"
  (let ((frame eikonal.clim:*application-frame*))
    (if (and (typep frame 'climacs) (frame-chat-transcript frame))
        (chat-transcript-focus frame)
        (mini:display-message "还没有对话面板"))))

(tbl:set-key 'com-chat-focus-transcript 'global-table '((#\c :control) (#\p :control)))

;;; 方向键在面板上：上下按**行**走（不是按项）；左右按**字**走。正式回答可能几十行，
;;; 一项一项跳会把中间全略过；一行里也要能停到某个字上（用户 2026-10-19 报「光标只能
;;; 在行首」之后补的）。
(bind-key 'chat-transcript-table '(:up) 'com-chat-transcript-previous)
(bind-key 'chat-transcript-table '(:down) 'com-chat-transcript-next)
(bind-key 'chat-transcript-table '(:left) 'com-chat-transcript-left)
(bind-key 'chat-transcript-table '(:right) 'com-chat-transcript-right)

;;; Tab 展开 / 收起。SDL2 那边 Tab 既可能是字符 `#\Tab`，也可能是键名 `:TAB`；Shift-Tab
;;; 是 `:BACKTAB` —— 三种都收（与输入框那套读手势的写法一致，见 CHAT-READ-LINE 的补全）。
(bind-key 'chat-transcript-table '(#\Tab) 'com-chat-transcript-toggle-fold)
(bind-key 'chat-transcript-table '(:tab) 'com-chat-transcript-toggle-fold)
(bind-key 'chat-transcript-table '(:backtab) 'com-chat-transcript-toggle-fold)
(bind-key 'chat-transcript-table '(:iso-left-tab) 'com-chat-transcript-toggle-fold)

(bind-key 'chat-transcript-table '(#\Escape) 'com-chat-transcript-leave)

;;; Shift-Tab 从输入框直接上到面板（Tab 在输入框里是补全/缩进，不动它）。这样不开鼠标
;;; 也能进面板：C-c C-p，或者 Shift-Tab。
(bind-key 'chat-input-table '(:backtab) 'com-chat-focus-transcript)
(bind-key 'chat-input-table '(:iso-left-tab) 'com-chat-focus-transcript)
