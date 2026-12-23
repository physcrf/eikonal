;;; 输入历史/发送/事件/消息（GB1：从 CHAT-INPUT.LISP 拆出）。
(cl:in-package #:eikonal.editor.chat)

;;; ---------------------------------------------------------------------------
;;; 输入框历史：上下方向键像 bash 那样翻
;;; ---------------------------------------------------------------------------
;;;
;;; 翻历史的**语义**全在语言中立那一层（见 CHAT 的 HISTORY.LISP）：这一层只做三件事 ——
;;; 按键时把输入框当前文本喂进去、拿回该显示什么；发送成功 / 换会话时复位；游标按输入框
;;; 缓冲区存。历史条目就是这条会话里已经发出去的用户消息（会话落盘，所以跨重启保留）。

(defvar *chat-input-history* (make-hash-table :test #'eq :weakness :key)
  "输入框缓冲区 → 它的翻历史游标（见 CHAT 的 CHAT-HISTORY-CURSOR）。

按缓冲区认（EQ）：一个 frame 的输入框只有一个缓冲区，换了会话还是同一个缓冲区 —— 所以
换会话时要显式复位（见 SHOW-CHAT-SESSION），不能等游标自己发现。")

(defun chat-input-history-cursor (buffer session)
  "BUFFER 的翻历史游标；没有就照 SESSION 当前的历史造一个。"
  (or (gethash buffer *chat-input-history*)
      (setf (gethash buffer *chat-input-history*)
            (eikonal.chat:make-chat-history-cursor
             :entries (and session (eikonal.chat:chat-history-entries session))))))

(defun reset-chat-input-history (frame)
  "把 FRAME 输入框的翻历史状态复位（发送成功、换会话时调）。

历史条目此时**重新照当前会话取一遍**：刚发出去的那条用户消息因此立刻能翻到。游标还没
造过（人还没按过上/下）就什么都不做 —— 第一次按的时候自然照那时取的历史造。"
  (let ((buffer (and frame (frame-chat-input-buffer frame))))
    (when buffer
      (let ((cursor (gethash buffer *chat-input-history*)))
        (when cursor
          (eikonal.chat:chat-history-reset
           cursor
           (let ((session (frame-chat-session frame)))
             (and session (eikonal.chat:chat-history-entries session)))))))))

(defun chat-input-set-text (buffer text &optional frame)
  "把输入框缓冲区的内容整个换成 TEXT，光标留在**末尾**（翻出来就能接着改）。

清空 + 插入在同一个事务里；外层事务属于另一块 document 时先挂起（见
CALL-WITH-CHAT-INPUT-EDIT）。
"
  (eikonal.editor.chat:call-with-chat-input-edit
   buffer
   (lambda ()
     (doc:with-document-transaction (buffer)
       (eikonal.editor.chat:chat-input-clear buffer)
       (insert-characters buffer (edit:point buffer) text))
     (eikonal.editor.chat:chat-input-sync-session-caret buffer t frame)
     text)))

(defun chat-input-history (frame direction)
  "输入框里按 C-上/C-下：问翻历史那层该显示什么，**变了才**动输入框。

DIRECTION 是 `:previous`（C-上）或 `:next`（C-下）。光标落在新内容的末尾（bash 就是这样）。
翻之前那一行若有改动，改动由那一层记在工作副本上 —— 会话里真正的用户消息一个字不动。
上下方向键不在这里：它们是输入框里的多行光标移动（见 CHAT-INPUT-TABLE）。"
  (let ((buffer (and frame (frame-chat-input-buffer frame))))
    (when buffer
      (let* ((session (and frame (frame-chat-session frame)))
             (cursor (chat-input-history-cursor buffer session)))
        (multiple-value-bind (text changed-p)
            (ecase direction
              (:previous (eikonal.chat:chat-history-previous cursor (base:buffer-text buffer)))
              (:next     (eikonal.chat:chat-history-next cursor (base:buffer-text buffer))))
          (when changed-p
            (chat-input-set-text buffer text)
            (eikonal.editor.chat:chat-input-refresh frame)))))))

(defun chat-input-send (frame)
  "把输入框里的正文发给 AI（全是空白就不发），发出去了才清空它。

发完输入卡片收起，焦点交给对话区末尾（见 CHAT-COMPOSER-COLLAPSE）。

输入框被 M-X GOAL 借去写目标时（`CHAT-INPUT-INTENT` 为 `:GOAL`）不发给模型，
改走 `CHAT-GOAL-INPUT-SEND`：提交目标后输入卡片不收起，占位恢复成「发消息…」。
"
  (if (eikonal.editor.chat:chat-goal-input-mode-p frame)
      (eikonal.editor.chat:chat-goal-input-send frame)
      (let* ((buffer (frame-chat-input-buffer frame))
             (text (chat-input-text buffer))
             (trimmed (and text
                           (string-trim '(#\Space #\Tab #\Newline #\Return) text))))
        (let ((sent (when (and trimmed (plusp (length trimmed)))
                      (send-chat-message frame (string-right-trim '(#\Newline #\Return) text)))))
          ;; 回合没开成（上一回合还在跑）就把字留在输入框里，别让它悄悄消失。
          (when (and buffer sent)
            (eikonal.editor.chat:chat-input-clear buffer)
            ;; 发出去了：翻历史的状态复位（index 回 draft、draft 清空），并重新取一遍历史 ——
            ;; 刚发的这条立刻能翻到。
            (reset-chat-input-history frame))
          (when buffer
            ;; 不调 CHAT-INPUT-START-TYPING（它整帧重放，长会话下回车要 4 秒）；只立焦点标记。
            ;; **两个标记必须一起写**：状态行「↑」直接执行 COM-CHAT-SEND 时焦点可能还在
            ;; 对话区，只立 INPUT-ACTIVE 会留下两个都为 T 的中间态，发完字仍打进对话区。
            (eikonal.editor.surface:focus-frame-on frame :input))
          ;; 发出去了就整块擦一遍：清空后增量重画只认变短的行，旧行尾的光标可能留在原处。
          (if sent
              (progn
                (eikonal.editor.chat:chat-input-refresh-full frame)
                ;; 输入完成：卡片收起（有目标等任务时原位换成任务条），焦点交给对话区末尾。
                (chat-composer-collapse frame))
              (eikonal.editor.chat:chat-input-refresh frame))))))

(defun chat-composer-collapse (frame)
  "发完一条：输入卡片收起。**整块消失**，有任务时原位留一条任务条。

用户 2026-11-15：「输入框并没有完全收起来」—— 没有目标/待办/计划时，收起的卡片高度是
0（对话区补上那几行），不是一个还戳在那里的单行输入框；有任务时那一行换成任务条。

收起后**把焦点交给对话区并放到文档末尾**，让人接着看模型输出；回合结束时
`COM-CHAT-COMPOSER-RESTORE` 再把卡片放回来，此时光标原在对话区就交回输入框。
"
  ;; 先把后端状态问一遍（`CHAT-TASK-BAR-MODEL` 不带 `:PEEK`，最多一秒缓存一次）：
  ;; 任务条要**立刻**出现，不能等下一拍 tick，否则先按「什么都没有」收起、焦点也按
  ;; 那个判断走，下一秒才补上任务条。
  (eikonal.editor.chat:chat-task-bar-model frame)
  (let ((changed (eikonal.editor.chat:chat-layout-transition frame :stop-typing)))
    ;; 已经收着时 SET-EXPANDED 不会再重排，可「一行 → 0 行」的差别必须自己排。
    (unless changed
      (eikonal.editor.chat:chat-composer-relayout frame))
    ;; 收发完就到对话区末尾：把光标放到最新一条，并重新打开跟底。
    (when (eikonal.editor.chat:chat-layout-to-transcript frame)
      (eikonal.editor.chat:chat-scroll-transcript-to-bottom frame))
    t))

(defmethod eikonal.clim:handle-event ((pane eikonal.editor.chat:chat-input-pane)
                                      (event eikonal.clim:pointer-button-press-event))
  "点输入框：先把光标放到点中的字上，再把焦点交给输入框。

**必须 CALL-NEXT-METHOD**：DOCUMENT-SURFACE-PANE 的点击方法做的是命中测试 +
DOCUMENT-SURFACE-SET-CARET；这里原来只有 CHAT-INPUT-FOCUS，于是点输入框只换焦点、
光标永远停在原处（用户 2026-11-01 报「鼠标点不进聊天框、光标在聊天框里动不了」）。
先移光标再聚焦：聚焦最后做，CHAT-INPUT-START-TYPING 会把输入框整块重画一次，刚点的位置
立刻看得见。"
  (call-next-method)
  (eikonal.editor.chat:chat-input-start-typing (eikonal.clim:pane-frame pane)))

(defmethod eikonal.clim:handle-event :before
    ((pane eikonal.editor.surface:document-surface-pane) (event eikonal.clim:pointer-button-press-event))
  "点编辑区就把字交回编辑器（与 Trae 一样：点哪儿就谁收字）。
输入框与对话面板要跳过去：它们各自有方法管焦点，这里再摘一遍会把刚立起来的焦点清掉
（点对话区光标不出现／不再移动，用户 2026-11-02 报）。"
  (declare (ignore event))
  (unless (or (typep pane 'eikonal.editor.chat:chat-input-pane)
              (typep pane 'eikonal.editor.chat:chat-transcript-surface-pane))
    (let ((frame (eikonal.clim:pane-frame pane)))
      (when (typep frame 'eikonal) (eikonal.editor.chat:chat-input-leave frame)))))

(defmethod eikonal.clim.esa.command-processor:command-for-unbound-gestures ((frame eikonal) gestures)
  "**没人绑过的按键**：只要它是个打得出来的字符，就当成「把这个字插进去」。

命令表里只有 ASCII 32–126 逐个绑了（见 insert-table.lisp），所以汉字以及别的非 ASCII
可打印字符走到这里是「一个命令都没匹配上」。ESA 留了这个口子专门给这种情形
（`COMMAND-FOR-UNBOUND-GESTURES`，它自己的文档字符串就写着子类该实现它），于是汉字
不再是「is not bound」。

**一律插进当前窗格那块缓冲区**：编辑区与聊天输入框现在都是缓冲区（输入框也是真文本
窗格），所以这里不必再分两路 —— 原来那一路「人在输入行里就接到输入行尾巴上」随着
输入行换成真窗格一并没了。

**这里是本树唯一一处「输入汉字」的路**：渲染那一侧早就通了（见 §6.2），输入这一侧原先
两边都缺。合成按键能验到这条路（探针里送一个 `#\\中` 过去），但真键盘上还取决于输入法
能不能把候选字交给 SDL3 的 text-editing 事件 —— 那一段没验过。

**字符要从事件里取（见 `GESTURE-CHARACTER`），不能只看 `CHARACTERP`**：中文全角括号
`（`/`）` 是在按住 Shift 敲 `(`/`)` 时由输入法交出来的，后端把它做成**带字符的事件
对象**，只看 `CHARACTERP` 会落空、报成「NIL is not bound」。"
  ;; C-f / C-b / M-f / ... 没有绑定命令时绝不能把修饰键丢掉、当成裸字符插入。
  ;; 让默认的 UNBOUND-GESTURE-SEQUENCE 路径报 “C-f is not bound”。这条要在
  ;; 面板的「吞掉普通字符」之前：面板焦点下按 C-f 也应该得到同一条提示。
  (when (some #'gesture-command-modifier-p gestures)
    (return-from eikonal.clim.esa.command-processor:command-for-unbound-gestures nil))
  ;; 焦点在输出面板上：打的字**不该**悄悄跑进输入框（面板上根本看不见它们）。吞掉，
  ;; 什么也不做 —— 用户按 Tab 是想翻折叠框，按别的字多半是误触。
  (when (eq (frame-chat-focus frame) :transcript)
    (return-from eikonal.clim.esa.command-processor:command-for-unbound-gestures
      (list 'com-chat-transcript-ignore)))
  (let ((character (gesture-character (car (last gestures)))))
    (when (and character (graphic-char-p character))
      ;; 主编辑区正在 surface 上时，汉字/IME 提交的字符也要走 session-edit，不能
      ;; 落回缓冲区的文本插入（那会绕过 document transaction）。
      ;;
      ;; **判据必须是 CHAT-INPUT-FOCUSED-P，不能只看 FRAME-CHAT-INPUT-ACTIVE**：
      ;; 编辑区收着时 PRESENT-WINDOW 本来就指向输入框，但那个开关仍是 NIL。只看
      ;; 开关会把汉字路由到 COM-DOCUMENT-EDITOR-INSERT —— 它改的是主编辑区的
      ;; document，而命令事务开在当前缓冲区（输入框）上，于是当场报「另有一个
      ;; document 事务正在运行」，中文一个字都进不去（用户 2026-11-01 报的）。
      ;;
      ;; 输入框与编辑区共用同一条插入命令：它作用于**焦点 pane**（
      ;; DOCUMENT-SURFACE-CURRENT-PANE 先问焦点），所以汉字/IME 提交的字也会
      ;; 落进当前输入框，不再需要一份 chat 专用实现。
      (list 'eikonal.editor.surface:com-document-editor-insert character))))

(eikonal.editor.base:define-internal-command (com-chat-transcript-ignore
                                               :name "Ignore a key in the chat transcript"
                                               :command-table global-table) ()
  "焦点在对话区时吞掉未绑定的可打印字符（什么都不做）。

COMMAND-FOR-UNBOUND-GESTURES 把这类按键映射到本命令；T8c 迁移时命令随旧窗格被删，
映射还在，于是按一个字母会执行一个不存在的函数（2026-11-16 全量审查）。
"
  nil)

(eikonal.editor.base:define-internal-command (com-chat-refresh :name "Refresh the chat panel"
                                               ;; global-table 的道理同
                                               ;; COM-ANSWER-USER-QUESTION：这条命令由
                                               ;; 回合线程排队请 frame 线程执行，而命令循环
                                               ;; 按焦点窗格那张表筛。
                                               :command-table global-table) ()
  "把对话面板重画一次（frame 线程）。回合线程交出一条**已落盘**的消息时排一条。

实时分片不走这里（它们只重画 CHAT-LIVE-PANE，见 REFRESH-LIVE-REASONING）：这条是
「会话真的长了」，要重投影转录 document，整段重放。一个回合里这类事件是秒级的几条，
不是每片都有。"
  (let ((frame eikonal.clim:*application-frame*))
    (when (typep frame 'eikonal)
      ;; 排在后面的那些合并成这一次：一次刷新就把此刻该显示的都显示出来了（清标记在
      ;; REFRESH-CHAT-TRANSCRIPT 里）。
      (eikonal.editor.chat:refresh-chat-transcript frame))))

(eikonal.editor.base:define-internal-command (com-chat-refresh-all :name "Refresh the chat panel (full)"
                                                   ;; 同 COM-CHAT-REFRESH：由别的线程（折叠摘要
                                                   ;; 生成那条）排队请 frame 线程执行。
                                                   :command-table global-table) ()
  "把对话面板**整段重放**一次（frame 线程）。折叠摘要有新内容时排这条（见
QUEUE-CHAT-REFRESH 的 FULL）：那改的是已经画好的那一行的字，续画尾巴碰不到。"
  (let ((frame eikonal.clim:*application-frame*))
    (when (typep frame 'eikonal)
      (eikonal.editor.chat:refresh-chat-transcript frame :full t))))

(eikonal.editor.base:define-internal-command (com-chat-refresh-status :name "Refresh the chat status line"
                                                      ;; global-table 的道理同 COM-CHAT-REFRESH：
                                                      ;; 这条命令由回合线程（那口钟）排队请
                                                      ;; frame 线程执行。
                                                      :command-table global-table) ()
  "把面板底下那行状态重画一次（回合计时每 0.25 秒排一条，见 START-CHAT-CLOCK）。"
  (let ((frame eikonal.clim:*application-frame*))
    (when (typep frame 'eikonal)
      (eikonal.editor.chat:refresh-chat-status frame))))

(eikonal.editor.base:define-internal-command (com-chat-composer-restore :name "Restore the chat composer"
                                                   ;; 同 COM-CHAT-REFRESH：由回合线程
                                                   ;; （收尾那一趟）排队请 frame 线程执行。
                                                   :command-table global-table) ()
  "回合结束：把收起的输入卡片放回来（三行）；光标原来在对话区就交回输入框。

收起只属于「这一回合在跑」：发出消息 → 卡片消失 / 换成任务条；模型答完 → 输入框回来，
接着打下一句（用户 2026-11-15 要「结束之后恢复完全」）。

**人已经把字交给编辑区时不抢焦点**：回合期间去改代码，回来时卡片照样放回来，但焦点
留在编辑器里 —— 自动抢焦点会把人正在敲的字打断。思考时人在对话区则由
`CHAT-LAYOUT-TURN-END` 交回输入框。
"
  (eikonal.editor.chat:chat-layout-intent eikonal.clim:*application-frame* :turn-end))

(eikonal.editor.base:define-internal-command (com-chat-store-error :name "Report a chat store error"
                                                      :command-table global-table)
    ((message string))
  "把后台线程发现的落盘错误显示在迷你缓冲（frame 线程）。"
  (eikonal.clim.esa.minibuffer:display-message "~a" message))

(eikonal.editor.base:define-internal-command (com-chat-refresh-live :name "Refresh the live thinking view"
                                                   ;; 同 COM-CHAT-REFRESH-STATUS：由那口钟排队
                                                   ;; 请 frame 线程执行。
                                                   :command-table global-table) ()
  "把实时思考框重画一次（那口钟看到会话上的槽变了才排，见 START-CHAT-CLOCK）。"
  (let ((frame eikonal.clim:*application-frame*))
    (when (typep frame 'eikonal)
      (eikonal.editor.chat:refresh-live-reasoning frame))))

(eikonal.editor.base:define-internal-command (com-chat-animate-whale :name "Advance the running whale"
                                                     ;; 同 COM-CHAT-REFRESH-STATUS：那口钟每
                                                     ;; 50 毫秒排一条，由 frame 线程画。
                                                     :command-table global-table) ()
  "把状态行左边那只鲸鱼推到当前帧（照 dsh web 的 20 fps，见 ANIMATE-CHAT-STATUS-WHALE）。"
  (let ((frame eikonal.clim:*application-frame*))
    (when (typep frame 'eikonal)
      (eikonal.editor.chat:animate-chat-status-whale frame))))

(eikonal.editor.base:define-internal-command (com-chat-reclaim-trees :name "Reclaim idle agent trees"
                                                    :command-table global-table) ()
  "手动拆掉没有 agent 的空闲树（harness 后端；自动回收见 EIKONAL_HARNESS_TREE_IDLE_SECONDS）。

传 0 意思是「现在就拆所有没有 agent 的」：正在跑或在等下一句的会话有 agent，不会被拆。
拆完再打开同一个目录会重新装树，会话按 BACKEND-SESSION 续上，对话不丢。"
  (let ((frame eikonal.clim:*application-frame*))
    (when (typep frame 'eikonal)
      (let* ((session (frame-chat-session frame))
             (backend (and session (eikonal.chat:chat-session-backend session))))
        (when backend
          (eikonal.chat:chat-backend-reclaim-idle backend 0))))))

(defun note-chat-message-live (frame message)
  "回合跑着的时候后端交出的一条消息：请 frame 线程重画一次（**合并**，见下）。

**消息本身不用在这里记**：CHAT-FINISH-TURN 已经先记进会话再转给回调（见 CHAT.LISP 的
ON-MESSAGE 那段），这里只负责「让面板立刻看见」。

**在回合线程上跑**：重画必须交给 frame 线程 —— 排一条 COM-CHAT-REFRESH 就够（跨线程
EXECUTE-FRAME-COMMAND 会排队，由命令循环接走，见 QUESTIONS.LISP 里同一条路）。

**合并**：已经排过一次就不再排（标记由 REFRESH-CHAT-TRANSCRIPT 清掉）—— 一次重画就把
此刻该显示的都显示出来了，而面板重画是整段重放的，一条消息排一次会把 frame 线程压死。"
  ;; 窗口已经拆掉（frame-manager 为 NIL）就别再排队：否则回合线程收尾时会往
  ;; FRAME-CHAT-REFRESH-QUEUED 里给死窗口补一条，CHAT-FORGET-FRAME 刚摘完又长回来。
  (when (eikonal.clim:frame-manager frame)
    ;; CH1-E：check-then-set 必须和 frame 线程清标记用同一把锁，否则高频刷新时
    ;; 两边各自读到 NIL/T，要么丢一次刷新、要么排两条。
    (let ((first
            (eikonal.clim.sys:with-lock-held ((frame-chat-ui-lock frame))
              (unless (frame-chat-refresh-queued frame)
                (setf (frame-chat-refresh-queued frame) t)
                t))))
      (when first
        (eikonal.clim:execute-frame-command frame '(com-chat-refresh)))))
  message)

(defvar *chat-session-frames* (make-hash-table :test #'eq)
  "正在跑回合的会话 → 它的窗口。SEND-CHAT-MESSAGE 进回合时登记、出来时摘。

模型向人提问时（见 QUESTIONS.LISP）只有 agent，后端反查出会话，界面再靠这张表找到该问
哪扇窗口。")

(defvar *chat-registry-lock*
  (eikonal.clim.sys:make-lock "eikonal chat registry")
  "保护 *CHAT-SESSION-FRAMES* / *EDITOR-BRIDGES* 这类跨线程登记表。")

(defvar *last-chat-frame* nil
  "最近一次接管的 eikonal 窗口：认不出会话时的回落目标（见 QUESTIONS.LISP）。")

(defun note-chat-frame (frame)
  (setf *last-chat-frame* frame)
  frame)

(defun %note-turn-thread-error (condition)
  "把回合线程里漏出来的条件写进崩溃日志（与 RUN.LISP 的 debugger hook 同一个落盘入口）。

回合线程的 *ERROR-OUTPUT* 是广播流（见 SEND-CHAT-MESSAGE 里那个绑定：ASDF 的编译输出
不能画进聊天面板），所以不能靠 PRINT 留证据；EIKONAL.CRASH-LOG 由 RUN.LISP 启动时加载，
找不到它（比如只加载了 chat 系统的测试）就安静跳过。"
  (let* ((package (find-package "EIKONAL.CRASH-LOG"))
         (fn (and package (find-symbol "WRITE-CRASH-LOG" package))))
    (when (and fn (fboundp fn))
      ; swallow-ok: 回合错误已由调用方报告；这里只补充线程名/状态，失败不影响错误本身
      (ignore-errors
        (funcall fn condition
                 ; swallow-ok: 回合错误已由调用方报告；这里只补充线程名/状态，失败不影响错误本身
                 :thread (ignore-errors
                           (bordeaux-threads:thread-name
                            (bordeaux-threads:current-thread)))
                 :how "chat turn thread")))))

(defmacro with-turn-thread-error-boundary ((session) &body body)
  "回合线程的最后一道错误边界：BODY 漏出来的错误不带走整个编辑器。

RUN.LISP 的 debugger hook 对任何线程的未处理条件都会 `uiop:quit`；回合线程里除了
CHAT-FINISH-TURN（它自己会把后端错误落成一条 :error）还有存盘、记账和排队重画，那些一
出错窗口就消失（2026-12-11 两次「回合进行中退出」）。这里写一份崩溃日志，再把会话从
:RUNNING 复位（CHAT-ABORT-TURN 在状态已回 :IDLE 时什么都不做），然后让线程结束。"
  `(handler-case (progn ,@body)
     (error (condition)
       (%note-turn-thread-error condition)
       ; swallow-ok: 回合线程错误边界；复位/通知失败不能掩盖已经报告的原错误
       (ignore-errors (eikonal.chat:chat-abort-turn ,session condition))
       nil)))

(defun send-chat-message (frame text)
  "把 TEXT 送进当前会话：立刻记下用户那条并重画，回合本身交给另一个线程。

当前页面那一块正文若**跟盘上那份不一样**（还没落盘，或者改了没保存），随这一回合一并
带上（见 CURRENT-PAGE-CONTEXT）。用户那条消息显示的仍是 TEXT 本身，正文是拼在**发给
后端的**那一份里（见 CHAT 的 CHAT-ATTACH-CONTEXT）。

回合是**同步**的（dsh 这个移植里没有事件循环），在编辑器线程上跑会把整个编辑器冻住
（打字、切标签、滚动全不响应），所以真正阻塞的那一半走 `CHAT-FINISH-TURN`，在另一个
线程上跑完再重画一次。

返回 T 表示回合已经开出去，NIL 表示没有会话、或者**上一回合还在跑**（CHAT-BEGIN-TURN
拒绝重入）—— 调用方据此把输入框里的字留住，不要让它们被悄悄吞掉。"
  (let ((session (frame-chat-session frame)))
    (when session
      ;; 这一回合的 auto 身份按发送那一刻的编辑页算；显式选择在 persona 槽里，优先于它。
      (setf (eikonal.chat:chat-session-page-persona session)
            (eikonal.editor.chat:current-page-persona frame))
      (multiple-value-bind (context label) (eikonal.editor.chat:current-page-context frame)
        (let ((prompt (eikonal.chat:chat-begin-turn session text)))
          (cond
            ((null prompt)
             (display-message "~a"
                              (if (eikonal.chat:chat-session-compacting-p session)
                                  "正在压缩上下文，等它完成再发"
                                  "上一回合还在跑，等它答完再发"))
             nil)
            (t
             ;; 刚发的那条接在最后，只画它一条就够 —— **不整段重放**（长会话下那是
             ;; 好几秒的卡顿，见 APPEND-CHAT-TRANSCRIPT-MESSAGE）。
             (let ((message (car (last (eikonal.chat:chat-session-messages session)))))
               (when (eikonal.editor.chat:chat-user-message-p message)
                 (eikonal.editor.chat:append-chat-transcript-message frame message)))
             ;; 底下那行状态立刻转成「深度求索中，用时 0.0 秒」，并由那口钟接着走（见
             ;; START-CHAT-CLOCK）：模型想事儿时可能几十秒不吐一个字，没有它那一行就冻着。
             (eikonal.editor.chat:refresh-chat-status frame)
             (eikonal.editor.chat:start-chat-clock frame session)
             ;; 这一回合期间，模型可能问人（QUESTIONS.LISP）：把会话与窗口的对应登记上，
             ;; 会话结束再摘掉。
             (eikonal.clim.sys:with-lock-held (*chat-registry-lock*)
               (setf (gethash session *chat-session-frames*) frame))
             ;; 起线程失败时**必须**把会话复位：BEGIN-TURN 已经把用户那条记下、状态置成
             ;; :RUNNING 并落盘。不复位的话之后每次发送都被「上一回合还在跑」拒掉，重启后
             ;; 又只剩一条「上次被打断」（见 CHAT-ABORT-TURN）。
             ;; B6：这一回合里的源码替换会先存整文件快照；回合结束 disarm。
             (eikonal.editor.platform:begin-source-checkpoint-turn)
             (handler-case
                 (progn
                   (eikonal.clim.sys:with-lock-held (*chat-registry-lock*)
                     (setf (eikonal.chat:chat-session-turn-thread session)
                           (eikonal.clim.sys:make-process
                            (lambda ()
                              ;; 回合线程的最后一道错误边界：RUN.LISP 的 debugger hook 对任何线程的未处理
                              ;; 条件都 `uiop:quit`，所以「后端调用之后」的收尾（存盘、记账、排队重画）
                              ;; 漏出来的错误也会带走整个编辑器（2026-12-11 两次「回合进行中退出」）。
                              ;; 后端调用本身的错误 CHAT-FINISH-TURN 已经会落成一条 :error，这里只兜底。
                              (with-turn-thread-error-boundary (session)
                                ;; 回合线程不能继承父线程的窗口 stream：第一次开树时
                                ;; ASDF 的编译输出会被写进聊天面板（用户看到的
                                ;; “fasl 编译信息把界面冲掉”）。输出归终端。
                                ;; 别让 ASDF 编译输出画进 pane。
                                (let ((*standard-output* (make-broadcast-stream))
                                      (*error-output* (make-broadcast-stream)))
                                ;; 先拿登记锁再写：父线程在创建线程时也持这把锁并先写好
                                ;; TURN-THREAD，子线程会在这里等一拍，不会抢在登记之前开跑。
                                (eikonal.clim.sys:with-lock-held (*chat-registry-lock*)
                                  (setf (eikonal.chat:chat-session-turn-thread session)
                                        (bordeaux-threads:current-thread)))
                                (unwind-protect
                                     ;; ON-MESSAGE = 边跑边画：后端每交出一条就请 frame 重画一次。
                                     ;; 消息本身由 CHAT-FINISH-TURN 先记进会话（见那边 ON-MESSAGE
                                     ;; 那段），这里只管「让面板立刻看见」；模型在想什么、调了什么
                                     ;; 工具因此实时可见，而不是等整个回合跑完才一起蹦出来。
                                     (eikonal.chat:chat-finish-turn session prompt
                                                            :context context :label label
                                                            :on-message
                                                            (lambda (message)
                                                              ;; 后台对话的增量消息不能刷到
                                                              ;; 当前显示的另一条对话上。
                                                              (when (eq (frame-chat-session frame)
                                                                        session)
                                                                (note-chat-message-live
                                                                 frame message))))
                                  (eikonal.clim.sys:with-lock-held (*chat-registry-lock*)
                                    (remhash session *chat-session-frames*)
                                    ;; 只清自己：上一回合的收尾不能把下一回合的线程清成 NIL。
                                    (when (eq (eikonal.chat:chat-session-turn-thread session)
                                              (bordeaux-threads:current-thread))
                                      (setf (eikonal.chat:chat-session-turn-thread session)
                                            nil)))
                                  (eikonal.editor.platform:end-source-checkpoint-turn)
                                  ;; 只有这条对话仍是当前显示的那条，才刷新面板/恢复输入
                                  ;; 卡片；后台跑完的对话不能抢走另一条对话的界面。
                                  (when (eq (frame-chat-session frame) session)
                                    ;; 收尾：状态那行这时候才拿得到用量与总时间。**排队请
                                    ;; frame 线程画**，不在这儿直接 redisplay（回合线程直接
                                    ;; 画会和命令循环那次撞上，面板内容成倍，见
                                    ;; QUEUE-CHAT-REFRESH）。
                                    ;;
                                    ;; **整段重放**：流式期间面板画的是逐块长出来的 live
                                    ;; 文档，代码围栏可能被拆成多块（行距看着多出一截）；
                                    ;; 正式消息已经在会话里，重放一次才会按最终 Markdown
                                    ;; 重新分块。
                                    (eikonal.editor.chat:queue-chat-refresh
                                     frame :full t)
                                    ;; 回合结束：把收起的输入卡片放回来（用户 2026-11-15
                                    ;; 要「结束之后恢复完全」）。同样交给 frame 线程执行。
                                    (eikonal.clim:execute-frame-command
                                     frame '(com-chat-composer-restore)))))))
                            :name "eikonal chat turn")))
                   t)
               (error (condition)
                 (eikonal.editor.platform:end-source-checkpoint-turn)
                 (eikonal.clim.sys:with-lock-held (*chat-registry-lock*)
                   (remhash session *chat-session-frames*))
                 (eikonal.chat:chat-abort-turn session condition)
                 (eikonal.editor.chat:queue-chat-refresh frame)
                 ;; 回合没跑起来：卡片也放回来（同正常收尾，见上面的
                 ;; COM-CHAT-COMPOSER-RESTORE）。
                 (eikonal.clim:execute-frame-command frame '(com-chat-composer-restore))
                 (display-message "回合线程起不来：~a" condition)
                 nil)))))))))


;;; ---------------------------------------------------------------------------
;;; Restart the last turn (B5)
;;; ---------------------------------------------------------------------------

(defun %last-user-message (session)
  (find-if (lambda (message)
             ; swallow-ok: 查找最后一条用户消息是可选扫描；失败时返回 NIL
             (eq :user (ignore-errors (eikonal.chat:chat-message-role message))))
           (reverse (eikonal.chat:chat-session-messages session))))

(defun %restart-last-turn (frame &key (sender #'send-chat-message))
  "Re-send the last user message of FRAME's session through SENDER.

Answers SENDER's value, or NIL with a message when there is nothing to restart:
no session, no user message, or a turn still running.  SENDER is a seam for the
probe; the command uses the real SEND-CHAT-MESSAGE."
  ; swallow-ok: restart-last-turn 的 frame/session 状态探测回落；重启路径另行报告
  (let ((session (and frame (ignore-errors (frame-chat-session frame)))))
    (cond
      ((null session)
       (display-message "没有可重开的聊天会话")
       nil)
      ; swallow-ok: restart-last-turn 的 frame/session 状态探测回落；重启路径另行报告
      ((eq :running (ignore-errors (eikonal.chat:chat-session-state session)))
       (display-message "回合还在跑；等它结束或先 M-x eikonal.editor.platform:stop-all")
       nil)
      (t
       (let ((last (%last-user-message session)))
         (if (null last)
             (progn (display-message "没有可重开的用户消息") nil)
             (funcall sender frame
                      (eikonal.chat:chat-message-text last))))))))

(eikonal.editor.base:define-user-command (restart-last-turn
                                          :name "Restart last chat turn"
                                          :command-table global-table
                                          :safety :write
                                          :approval :never
                                          :undo-group nil
                                          :agent-callable :no)
    ()
  "Re-send the last user message as a new turn (B5).  Refuses while a turn is
running; the backend gets a fresh request, the previous attempt stays in the
transcript."
  (%restart-last-turn eikonal.clim:*application-frame*))
