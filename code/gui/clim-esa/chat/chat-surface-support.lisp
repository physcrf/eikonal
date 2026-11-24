;;; 聊天 surface 的刷新、焦点、锁与镜像（T8c-3③：旧自绘窗格删除后的唯一实现）。
;;;
;;; 原来这一层住在 CHAT-TRANSCRIPT-CARET.LISP 里，围着旧窗格转；现在只剩两条：
;;;   * 把会话重新投影成 surface 的 session（CHAT-TRANSCRIPT-SURFACE-REFRESH）；
;;;   * 焦点/滚动/锁这些和「哪块窗格」无关的杂事。
;;; 旧窗格的方向键、命中、折叠几何随窗格一起删了，这里不再有那些入口。

(cl:in-package #:eikonal.editor.base)

;; CHAT-GOAL-INPUT 在本文件之后加载；焦点进对话区要取消目标编辑。
(declaim (ftype (function (t) t) chat-goal-input-mode-p)
         (ftype (function (t) t) chat-goal-cancel-if-active))

;;; ---------------------------------------------------------------------------
;;; 锁与重画
;;; ---------------------------------------------------------------------------

(defun chat-pane-lock (frame)
  "FRAME 的面板重画锁：每窗口一把，frame 造出来时就建好（见 GUI.LISP 的 frame 槽）。"
  (frame-chat-pane-lock frame))

(defmacro with-chat-pane-lock ((frame) &body body)
  "在 FRAME 的面板锁下运行 BODY。

对话区、状态行、问题选择框共用同一把不递归的锁；调用点只写语义。持锁时不要再调会拿
同一把锁的刷新函数。"
  `(eikonal.clim.sys:with-lock-held ((chat-pane-lock ,frame))
     ,@body))

(defvar *chat-pane-drawing* nil
  "面板正在重画时绑成 T：避免重画路径里再触发一次状态行刷新。")

(defparameter +chat-transcript-selection-ink+ (eikonal.clim:make-rgb-color 0.80 0.88 1.00)
  "选区底色：主题没有 `region' face 时的回落值。")

(defun chat-transcript-selection-ink ()
  "聊天选区底色：优先主题的 `region' face。"
  (or (with-noted-errors ("chat-transcript-selection-ink:34") (theme:face-ink :region :background nil))
      +chat-transcript-selection-ink+))

;;; ---------------------------------------------------------------------------
;;; 窗格
;;; ---------------------------------------------------------------------------

(defun chat-surface-pane (frame)
  "FRAME 的聊天 surface 窗格（没有给 NIL）。"
  (and (typep frame 'eikonal) (frame-chat-transcript-surface-pane frame)))

(defun chat-transcript-buffer-shown-p (frame)
  "FRAME 的聊天转录区是否挂在窗口上。"
  (let ((pane (chat-surface-pane frame)))
    (and pane (eikonal.clim:sheet-grafted-p pane))))

(defun chat-transcript-buffer-redraw (frame pane)
  "重画聊天窗格；它还没挂到窗口上时（离屏测试 / 刚造出来）什么也不做。"
  (when (and pane (eikonal.clim:sheet-grafted-p pane))
    (eikonal.clim:redisplay-frame-pane frame pane :force-p t)))

(defun chat-transcript-buffer-focus (frame)
  "把焦点交给对话面板，返回 T。

焦点沿用 `FRAME-CHAT-TRANSCRIPT-ACTIVE` 开关：GUI 的 FIND-APPLICABLE-COMMAND-TABLE
看到它就把按键交给 `CHAT-SURFACE-TABLE`，输入框/编辑区的光标也会在这一帧重画时灭掉。"
  (when (typep frame 'eikonal)
    ;; 进对话区就是离开输入框：目标编辑要取消并恢复草稿，否则下一次回车会把聊到
    ;; 一半的话当成目标提交（2026-11-16 全量审查）。
    (when (chat-goal-input-mode-p frame)
      (chat-goal-cancel-if-active frame))
    ;; 面板被 Escape 收起来时，先把聊天列放回来，否则焦点标记指向一块看不见的窗格。
    (unless (frame-chat-visible-p frame)
      (set-chat-visible frame t))
    (let ((old (focus-target-caret-pane (focus-target frame))))
      (setf (focus-target frame) :transcript)
      (let ((pane (chat-surface-pane frame)))
      (when pane
        ;; 焦点进来时把光标放到**看得见的地方**：跟底时就是最后一条消息的末尾。
        ;; 光标记在文档开头 (0,0)、而视图滚在底部时，方向键怎么按都在屏幕外，
        ;; 看上去就是「光标不能移动」（用户 2026-11-02 报）。
        ;;
        ;; **但光标已经看得见时别动它**：人刚把光标挪到上面某一行，去输入框打一句、
        ;; 再按 M-↓ 回来，又给跳回末尾 —— 等于白挪（用户 2026-11-02 报）。
        ;;
        ;; 另有一种「看不见」不是滚出视口，而是光标落点根本没有可画的格子
        ;; （(0,0) 这种块起点，CARET-RECT 是 NIL）。只做 ENSURE-VISIBLE 不会把
        ;; 它救回来，所以没有 rect 时直接退回文档末尾（用户 2026-11-24：
        ;; 光标进入对话区就消失）。
        (let ((caret-rect (document-surface-caret-rect pane)))
          (unless (and caret-rect
                       (document-surface-caret-in-viewport-p pane))
            (when (or (chat-transcript-surface-follow-p pane)
                      (null caret-rect))
              (let* ((session (document-surface-session pane))
                     (document (and session (base:session-document session))))
                (when document
                  (with-noted-errors ("chat-transcript-buffer-focus:79")
                    (document-surface-set-caret
                     pane (eikonal.document:document-end-position document))))))
            (document-surface-ensure-caret-visible pane)))
        ;; 旧焦点窗格的光标灭掉、对话区亮起、模式行改过来（CH1-C：不整帧重放）。
        (refresh-focus-panes frame old pane))
      t))))

(defun chat-transcript-scrolled-up-p (frame)
  "读者是不是翻在旧消息上（不在最新一条）。"
  (let ((pane (chat-surface-pane frame)))
    (and pane (not (chat-transcript-surface-follow-p pane)))))

(defmethod document-surface-caret-moved
    ((pane chat-transcript-surface-pane) direction)
  "光标离开文档末尾就停跟底；「人在动」的时刻由默认方法记（`DOCUMENT-SURFACE-PANE`）。

以前只有往**上**走才关 FOLLOW：下一次流式刷新仍把滚动条拉回底部，光标留在上面看不见，
手感就是「按了上，画面又弹回去」（用户 2026-11-11 报）。但左右/下也会把光标移到旧行；
只要它不在文档末尾，下一片流式刷新就不该把视图抢回底部，否则光标会随着刷新消失
（用户 2026-11-24）。往下走不自动恢复跟底 —— 要跟底按 C-c C-f 或滚到底。"
  (declare (ignore direction))
  (let* ((session (document-surface-session pane))
         (document (and session (eikonal.base:session-document session)))
         (caret (and session (eikonal.base:view-state-caret
                              (eikonal.base:session-view-state session)))))
    (unless (and document caret
                 (eikonal.document:position<=
                  (eikonal.document:document-end-position document) caret))
      (setf (chat-transcript-surface-follow-p pane) nil)))
  (call-next-method))

;;; ---------------------------------------------------------------------------
;;; 刷新
;;; ---------------------------------------------------------------------------

(defun chat-minibuffer-reading-p ()
  "minibuffer 那头是不是正在读输入（M-x 读命令名等）。"
  (and (boundp '*reading-extended-command*) *reading-extended-command*))

(defun refresh-chat-transcript (frame &key follow full)
  "重画聊天 surface（并更新 `C-c C-t` 的纯文本镜像）。

FOLLOW 为真时回到最新一条，并重新打开跟底。FULL 为真时先丢掉转录 document
缓存，从会话消息重新建整棵树 —— 流式期间拆开的代码围栏已经写进缓存文档，只重画
不会重新分块。"
  ;; 先清「已排队」标记，再决定画不画：读命令名期间跳过重画时也得把标记放下，
  ;; 否则后面每一次流式刷新都以为还有一条在排队，再也不会排新的（实时框就此冻住）。
  (eikonal.clim.sys:with-lock-held ((frame-chat-ui-lock frame))
    (setf (frame-chat-refresh-queued frame) nil))
  ;; 读命令名期间**一律不重画对话区**：M-x 的提示就在那一块，重画会把它盖掉。
  (when (chat-minibuffer-reading-p)
    (return-from refresh-chat-transcript frame))
  (when full
    (setf (frame-chat-transcript-document frame) nil
          (frame-chat-transcript-document-session frame) nil))
  (with-noted-errors ("refresh-chat-transcript:111") (maybe-enable-chat-transcript-surface frame))
  ;; 表面 document 原地更新、session 不换（CH1-D），所以这里不用再抢在同步前记末尾。
  (with-noted-errors ("refresh-chat-transcript:113") (update-chat-transcript-buffer frame))
  (let ((pane (chat-surface-pane frame)))
    (when pane
      (when follow
        (setf (chat-transcript-surface-follow-p pane) t))
      (let ((*chat-pane-drawing* t))
        (chat-transcript-surface-refresh frame)
        ;; 整段重放再直画一遍：输出记录的裁剪区可能还停在上一帧的几行上，
        ;; 代码块只画第一行、其余留白就是这种残影（用户 2026-11-11 截图）。
        (when full
          (document-surface-repaint-rect pane (eikonal.clim:sheet-region pane))))
      (with-noted-errors ("refresh-chat-transcript:120") (refresh-ai-status-bar frame))))
  frame)

(defun refresh-chat-buffer-pane (frame &key follow)
  "兼容旧名字：重画聊天 surface（FOLLOW 同 `REFRESH-CHAT-TRANSCRIPT`）。"
  (refresh-chat-transcript frame :follow follow))

(defparameter +chat-live-refresh-interval+ 0.06
  "流式刷新最快多久一次（秒）。

60ms（约 16 帧/秒）：一次整段重排实测 20~30ms（300 条消息的会话），再稀疏就会看到内容
「一次跳一大段」（用户 2026-11-03 报）。")

(defparameter +chat-live-refresh-caret-busy-interval+ 0.25
  "任何 surface 刚被移过光标/编辑过时的流式刷新间隔（秒）。

人正在打字或移光标，整段重排会和这些命令抢 frame 线程 —— 每动一格光标都排在一条
20~30ms 的重排后面，看上去就是「思考过程中光标移动卡顿」（用户 2026-11-05 报）。
这段时间降到 4 帧/秒，光标先走。

**不按焦点区分**：以前只认聊天输入框/对话区，编辑区里移光标时仍然 60ms 一次整段
重排，按键照样排队、手停下之后队列还在走（用户 2026-11-16 报的「滑行」）。整段重排
占的是**同一个 frame 线程**，哪块窗格动光标都一样要让它。")

(defparameter +chat-live-refresh-duration-factor+ 2.0
  "上次整段重排耗时 × 这个系数作为最短刷新间隔（把 frame 线程占用压在 ~50% 以下）。")

(defparameter +chat-live-refresh-editor-interval+ 1.0
  "焦点在编辑区时的最短流式刷新间隔（秒）。

长会话一次整段重排可能 300ms（实测 4740 条消息 321ms）；60ms/250ms 的固定间隔会把
frame 线程占满，普通字符输入也在重排后面排队。编辑区优先，聊天流式刷新降到 1 帧/秒。")

(defparameter +chat-live-refresh-max-interval+ 2.0
  "自适应后的刷新间隔上限（秒），避免极慢会话完全不更新。")

(defvar *chat-live-refresh-durations* (make-hash-table :test #'eq)
  "FRAME -> 上一次流式整段重排耗时（秒）。")

(defun chat-live-refresh-duration (frame)
  "FRAME 上一次流式整段重排的耗时（秒）；没测过为 0。"
  (or (gethash frame *chat-live-refresh-durations*) 0.0))

(defun note-chat-live-refresh-duration (frame start)
  (setf (gethash frame *chat-live-refresh-durations*)
        (/ (- (get-internal-real-time) start)
           (float internal-time-units-per-second))))

(defparameter +chat-live-refresh-caret-busy-window+ 0.4
  "最后一次编辑/移光标之后，流式刷新让路多久（秒），任何窗格都算。

只让这一小段：手停下来 0.4 秒就恢复 60ms 的高频刷新，实时思考不会长期变成 4 帧/秒，
也不必等焦点离开某块窗格。")

(defun chat-caret-busy-p (frame)
  "FRAME 上是不是刚有人编辑或移过光标（任何 surface，见 `CHAT-INPUT-AFTER-EDIT` 与
`DOCUMENT-SURFACE-CARET-MOVED` 的默认方法）。"
  (let ((at (with-noted-errors ("chat-caret-busy-p:148") (frame-chat-caret-activity-at frame))))
    (and at
         (plusp at)
         (< (- (get-internal-real-time) at)
            (* +chat-live-refresh-caret-busy-window+
               internal-time-units-per-second)))))

(defun chat-live-refresh-interval-for-focus (kind busy-p &optional (duration 0.0))
  "选流式刷新间隔（秒）。

基础间隔是 60ms（闲聊）/250ms（刚有人动光标）。但长会话一次整段重排可能几百毫秒；
再按 DURATION 自适应，至少给它 `DURATION × 2` 的间隔，避免 frame 线程被刷新占满。
焦点在编辑区时再保底 1 秒一刷：普通字符输入优先。

纯函数，审计直接查策略。"
  (let ((base (if busy-p
                  +chat-live-refresh-caret-busy-interval+
                  +chat-live-refresh-interval+)))
    (min +chat-live-refresh-max-interval+
         (max base
              (* +chat-live-refresh-duration-factor+ duration)
              (if (eq kind :editor)
                  +chat-live-refresh-editor-interval+
                  0)))))

(defun chat-live-refresh-interval (frame)
  "FRAME 现在该用的流式刷新间隔（秒），见 `CHAT-LIVE-REFRESH-INTERVAL-FOR-FOCUS`。"
  (chat-live-refresh-interval-for-focus
   (with-noted-errors ("chat-live-refresh-interval:164") (focus-target-kind (focus-target frame)))
   (chat-caret-busy-p frame)
   (chat-live-refresh-duration frame)))

(defclass chat-live-refresh-tick-event (eikonal.clim:timer-event) ())

(defvar *chat-live-refresh-times* (make-hash-table :test #'eq)
  "FRAME -> (上次刷新时刻 . 是否已经排了补拍)。")

(defun chat-live-refresh-due-p (frame now)
  "现在允许整段重画吗；不允许就把补拍排上。"
  (let* ((seconds (chat-live-refresh-interval frame))
         (interval (* seconds internal-time-units-per-second))
         (state (gethash frame *chat-live-refresh-times*)))
    (cond
      ;; M-x 正在读命令名：这一步**让路**（提示刚画出来就会被整段重画刷掉），但把补拍排上，
      ;; 读完立刻补一帧。
      ((and (boundp '*reading-extended-command*) *reading-extended-command*)
       (%chat-live-refresh-defer frame seconds state))
      ;; 人刚动过光标/打过字：这一帧让路。**不要求队列里此刻还有按键** ——
      ;; 队列在两键之间会短暂为空，旧条件会趁这个缝插进一次整段重排，下一次按键
      ;; 又排在它后面，连续移动时仍然一顿一顿（用户 2026-11-23 报「思考时光标
      ;; 还是卡顿」）。安静满 +CHAT-LIVE-REFRESH-CARET-BUSY-WINDOW+ 之前一律不画。
      ((chat-live-refresh-yield-p (chat-caret-busy-p frame)
                                  (chat-pending-input-p frame))
       (%chat-live-refresh-defer frame
                                 (max +chat-live-refresh-caret-busy-interval+
                                      seconds)
                                 state))
      ((or (null state) (>= (- now (car state)) interval))
       (setf (gethash frame *chat-live-refresh-times*) (cons now nil))
       t)
      ;; 落后的那一次用一次性定时器补上：不补的话最后一段永远画不出来。
      (t (%chat-live-refresh-defer frame seconds state)))))

(defun chat-live-refresh-tick (frame)
  "补拍那一帧：记下刷新时刻，再整段重画。

**必须先记时刻**：以前这里 REMHASH 掉节流状态，画完之后下一片流式分片看到「没有
上一次刷新」，立刻又排一整段 —— 于是补拍和分片刷新背靠背各画一次，frame 线程实际
干了两倍的活，方向键更排不上队。

补拍也可能落在人还在连续移动光标的时候：这时继续让路，再排一拍。否则旧定时器会
绕过 `CHAT-LIVE-REFRESH-DUE-P` 的忙碌判断，正好在两次按键之间插一整段重排。
"
  (if (or (chat-caret-busy-p frame) (chat-pending-input-p frame))
      (progn
        ;; CDR = T：这一拍已经在队列里，DUE-P 不要为同一段忙碌再排一条。
        (setf (gethash frame *chat-live-refresh-times*)
              (cons (get-internal-real-time) t))
        (eikonal.clim.extensions:schedule-event
         (eikonal.clim:frame-top-level-sheet frame)
         (make-instance 'chat-live-refresh-tick-event
                        :sheet (eikonal.clim:frame-top-level-sheet frame))
         (max +chat-live-refresh-caret-busy-interval+
              (chat-live-refresh-interval frame))))
      (progn
        (setf (gethash frame *chat-live-refresh-times*)
              (cons (get-internal-real-time) nil))
        (let ((start (get-internal-real-time)))
          (unwind-protect
               (refresh-chat-transcript frame)
            (note-chat-live-refresh-duration frame start))))))

(defmethod eikonal.clim:handle-event ((sheet eikonal.clim:sheet)
                                      (event chat-live-refresh-tick-event))
  (declare (ignore event))
  (let ((frame (with-noted-errors ("eikonal.clim:handle-event:218") (eikonal.clim:pane-frame sheet))))
    (when (typep frame 'eikonal)
      ;; M-x 正在读命令名：补拍也得等它读完 —— 否则这一帧正好把提示刷掉
      ;; （用户 2026-11-03 报「点开就被刷走」）。
      (when (and (boundp '*reading-extended-command*) *reading-extended-command*)
        (return-from eikonal.clim:handle-event nil))
      (with-noted-errors ("eikonal.clim:handle-event:224") (chat-live-refresh-tick frame)))))

(defun refresh-chat-transcript-live (frame)
  "新内容到了：重画聊天 surface（跟底由调用方决定），**限流**到
`CHAT-LIVE-REFRESH-INTERVAL` 一次；刚有人动光标/打字时降到
`+CHAT-LIVE-REFRESH-CARET-BUSY-INTERVAL+`（不按焦点区分）。

流式生成时每个 chunk 都会排一条 `COM-CHAT-REFRESH`，而一次刷新是整段重排（长会话近千
行、几十毫秒）。不限流的话 frame 线程被这些重排占满，按键（包括 `M-x`）排不上队 ——
用户 2026-11-03 报「思考的时候无法 M-x」。落后的最后一次用一次性定时器补上，保证最后
一段也画出来。"
  (when (chat-live-refresh-due-p frame (get-internal-real-time))
    (let ((start (get-internal-real-time)))
      (unwind-protect
           (refresh-chat-transcript frame)
        (note-chat-live-refresh-duration frame start)))))

(defun append-chat-transcript-message (frame message)
  "刚追加了一条消息：刷新并回到最新一条。"
  (declare (ignore message))
  (refresh-chat-transcript frame :follow t))

(defun refresh-live-reasoning (frame)
  "实时思考/回答变了：重画聊天 surface。

走和普通流式刷新同一条限流（REFRESH-CHAT-TRANSCRIPT-LIVE）：那口钟每 50ms 就可能排
一次，一次刷新却是整段重排，不限流 frame 线程会被实时正文占满（用户 2026-11-03 报
「思考的时候无法 M-x」）。落后的最后一次由限流的补拍定时器补上。"
  (refresh-chat-transcript-live frame))

;;; ---------------------------------------------------------------------------
;;; 主题化外观的悬停与复制
;;; ---------------------------------------------------------------------------

(defmethod eikonal.clim:handle-event :after
    ((pane chat-transcript-surface-pane) (event eikonal.clim:pointer-motion-event))
  "指针移到代码卡的“复制”按钮上时高亮它。"
  (let* ((x (eikonal.clim:pointer-event-x event))
         (y (eikonal.clim:pointer-event-y event))
         (region (chat-presentation-region-at pane x y))
         (key (getf region :key))
         (old (document-surface-hover-action pane)))
    (unless (equal key old)
      (setf (document-surface-hover-action pane) key)
      (let ((frame (with-noted-errors ("eikonal.clim:handle-event:279") (eikonal.clim:pane-frame pane))))
        (when frame
          (with-noted-errors ("eikonal.clim:handle-event:281")
           (eikonal.clim:redisplay-frame-pane frame pane :force-p t)))))))

(defmethod eikonal.clim:handle-event :after
    ((pane chat-transcript-surface-pane) (event eikonal.clim:pointer-button-press-event))
  "点对话区：焦点交给它，另把点到「复制」的代码卡内容推进 kill ring。

**焦点必须在这里（`:after`）立**：`DOCUMENT-SURFACE-PANE` 那条 `:before`（CHAT-INPUT-LEAVE）
比本方法先跑，会把两个焦点标记都摘掉；而 `DOCUMENT-SURFACE-CARET-SHOWN-P` 只在
`FRAME-CHAT-TRANSCRIPT-ACTIVE` 为真时才画对话区那根光标。少了这一步，点一下对话区，光标
在模型里动了、屏幕上却不出现，方向键也不再归它（用户 2026-11-02 报「鼠标点击不能把光标
移动到对话框」）。

只重画**输入框与对话区**这两块：`CHAT-INPUT-START-TYPING` / `CHAT-INPUT-LEAVE` 用整帧重画是为了
模式行跟着变，点一下对话区不需要。"
  ;; **先在重画之前取命中区**：点「复制」时这同一次点击也可能把光标挪走、顺带滚动，
  ;; 重画之后命中区按新滚动重算，拿点击时的 (X, Y) 去比就落空了 —— 按钮看上去
  ;; 「没绑定」（用户 2026-11-03 报）。坐标和命中区都必须是点击那一刻的。
  (let ((pressed (eikonal.editor.base::chat-presentation-region-at
                  pane (eikonal.clim:pointer-event-x event)
                  (eikonal.clim:pointer-event-y event))))
   (let ((frame (eikonal.clim:pane-frame pane)))
    (when (typep frame 'eikonal)
      (setf (focus-target frame) :transcript)
      (let ((input (frame-chat-input frame)))
        (when input
          (with-noted-errors ("eikonal.clim:handle-event:307")
           (eikonal.clim:redisplay-frame-pane frame input :force-p t))))
      (with-noted-errors ("eikonal.clim:handle-event:309")
       (eikonal.clim:redisplay-frame-pane frame pane :force-p t))))
  (let ((text (getf pressed :copy)))
    (when text
      (base:kill-ring-push text)
      (mini:display-message "已复制 ~d 字。" (length text))))))
