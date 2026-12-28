;;; 聊天实时刷新节流/动画（GB1：从 CHAT-SURFACE-SUPPORT.LISP 拆出）。
(cl:in-package #:eikonal.editor.chat)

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
  "最后一次用户操作（编辑/移光标/滚轮/翻页/拖选/点击）之后，流式刷新让路多久（秒），任何窗格都算。

只让这一小段：手停下来 0.4 秒就恢复 60ms 的高频刷新，实时思考不会长期变成 4 帧/秒，
也不必等焦点离开某块窗格。")

(defun chat-caret-busy-p (frame)
  "FRAME 上是不是刚有人操作过（编辑/移光标/滚轮/翻页/拖选/点击；任何 surface）。

活动时间戳由 `DOCUMENT-SURFACE-NOTE-USER-ACTIVITY`、`CHAT-INPUT-AFTER-EDIT` 等写入；
鼠标操作也算，不能让整段重排插在滚轮/拖选事件前面。"
  (let ((at (with-noted-errors () (frame-chat-caret-activity-at frame))))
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
   (with-noted-errors () (eikonal.editor.surface:focus-target-kind (eikonal.editor.surface:focus-target frame)))
   (chat-caret-busy-p frame)
   (chat-live-refresh-duration frame)))

(defclass chat-live-refresh-tick-event (eikonal.clim:timer-event) ())

(defvar *chat-live-refresh-times* (make-hash-table :test #'eq)
  "FRAME -> (上次刷新时刻 . 是否已经排了补拍)。")

(defun chat-live-schedule-hide-check (frame deadline)
  "在实时小窗格的宽限期 DEADLINE 到点时排一拍刷新，让空窗格收起。

不另起一套定时器：复用实时刷新的补拍链，人还在动时它会继续让路，停手后再收起。"
  (let* ((now (get-internal-real-time))
         (seconds (max 0.01 (/ (- deadline now)
                               (float internal-time-units-per-second))))
         (state (gethash frame *chat-live-refresh-times*)))
    (%chat-live-refresh-defer frame seconds state)))

(defun chat-live-refresh-due-p (frame now)
  "现在允许整段重画吗；不允许就把补拍排上。"
  (let* ((seconds (chat-live-refresh-interval frame))
         (interval (* seconds internal-time-units-per-second))
         (state (gethash frame *chat-live-refresh-times*)))
    (cond
      ;; M-x 正在读命令名：这一步**让路**（提示刚画出来就会被整段重画刷掉），但把补拍排上，
      ;; 读完立刻补一帧。
      ((and (boundp '*reading-extended-command*) *reading-extended-command*)
       (eikonal.editor.chat:%chat-live-refresh-defer frame seconds state))
      ;; 人刚动过光标/打过字：这一帧让路。**不要求队列里此刻还有按键** ——
      ;; 队列在两键之间会短暂为空，旧条件会趁这个缝插进一次整段重排，下一次按键
      ;; 又排在它后面，连续移动时仍然一顿一顿（用户 2026-11-23 报「思考时光标
      ;; 还是卡顿」）。安静满 +CHAT-LIVE-REFRESH-CARET-BUSY-WINDOW+ 之前一律不画。
      ((eikonal.editor.chat:chat-live-refresh-yield-p (chat-caret-busy-p frame)
                                  (eikonal.editor.chat:chat-pending-input-p frame))
       (eikonal.editor.chat:%chat-live-refresh-defer frame
                                 (max +chat-live-refresh-caret-busy-interval+
                                      seconds)
                                 state))
      ((or (null state) (>= (- now (car state)) interval))
       (setf (gethash frame *chat-live-refresh-times*) (cons now nil))
       t)
      ;; 落后的那一次用一次性定时器补上：不补的话最后一段永远画不出来。
      (t (eikonal.editor.chat:%chat-live-refresh-defer frame seconds state)))))

(defun chat-live-refresh-tick (frame)
  "补拍那一帧：记下刷新时刻，再重画实时小窗格。

**必须先记时刻**：以前这里 REMHASH 掉节流状态，画完之后下一片流式分片看到「没有
上一次刷新」，立刻又排一整段 —— 于是补拍和分片刷新背靠背各画一次，frame 线程实际
干了两倍的活，方向键更排不上队。

补拍也可能落在人还在连续移动光标的时候：这时继续让路，再排一拍。否则旧定时器会
绕过 `CHAT-LIVE-REFRESH-DUE-P` 的忙碌判断，正好在两次按键之间插一次刷新。
"
  (if (or (chat-caret-busy-p frame) (eikonal.editor.chat:chat-pending-input-p frame))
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
               (eikonal.editor.chat:refresh-chat-live-pane frame)
            (note-chat-live-refresh-duration frame start)))
        ;; 顺手补画被限下来的那一帧转录区（见 +CHAT-TRANSCRIPT-REFRESH-MIN-INTERVAL+）：
        ;; 已经在跑的那口钟就够了，不必另起一套定时器。
        (eikonal.editor.chat::chat-transcript-refresh-flush frame))))

(defmethod eikonal.clim:handle-event ((sheet eikonal.clim:sheet)
                                      (event chat-live-refresh-tick-event))
  (declare (ignore event))
  (let ((frame (with-noted-errors () (eikonal.clim:pane-frame sheet))))
    (when (typep frame 'eikonal)
      ;; M-x 正在读命令名：补拍也得等它读完 —— 否则这一帧正好把提示刷掉
      ;; （用户 2026-11-03 报「点开就被刷走」）。
      (when (and (boundp '*reading-extended-command*) *reading-extended-command*)
        (return-from eikonal.clim:handle-event nil))
      (with-noted-errors () (chat-live-refresh-tick frame)))))

(defun refresh-chat-live-throttled (frame)
  "实时内容到了：重画小窗格，**限流**到 `CHAT-LIVE-REFRESH-INTERVAL` 一次；刚有人动
光标/打字时降到 `+CHAT-LIVE-REFRESH-CARET-BUSY-INTERVAL+`（不按焦点区分）。

限流本来是为整段重排（长会话几十毫秒）设的；实时小窗格现在只画四行，一次一两毫秒，
这条限流留着是为了不跟着分片速率空转，也保留「人在打字就让路」的手感。落后的最后一次
由一次性定时器补上，保证最后一段也画出来。

**排队标记一进函数就清**（不是画完才清）：它只表示「队列里还有一条
COM-CHAT-REFRESH-LIVE」。不清的话，一次「还不到点」的限流会让标记永远立着，之后
每一片分片都以为已经排过了，实时窗格就此停更（用户 2026-11-26 报「思考过程刷新变慢」）。"
  (eikonal.clim.sys:with-lock-held ((frame-chat-ui-lock frame))
    (setf (frame-chat-live-refresh-queued frame) nil))
  (when (chat-live-refresh-due-p frame (get-internal-real-time))
    (let ((start (get-internal-real-time)))
      (unwind-protect
           (eikonal.editor.chat:refresh-chat-live-pane frame)
        (note-chat-live-refresh-duration frame start)))))

(defun append-chat-transcript-message (frame message)
  "刚追加了一条消息：刷新；读者还在末尾时跟底，读历史时别把视图拽走。"
  (declare (ignore message))
  ;; 这是用户刚按回车交出来的那条：即使他刚打完字（CHAT-CARET-BUSY-P 为真），也要
  ;; 立刻出现在转录区；让路只该让给自动的流式/消息提交刷新。
  (eikonal.editor.chat:refresh-chat-transcript frame :follow t :immediate t))

(defun refresh-live-reasoning (frame)
  "实时思考/回答变了：重画聊天列里的实时小窗格。

**不再重画转录区**：转录 document 里已经没有 live 节点（见
CHAT-TRANSCRIPT-SURFACE-DOCUMENT 的 `:LIVE NIL`），每片分片只碰这块四行窗格。
落后的最后一次由限流的补拍定时器补上。"
  (refresh-chat-live-throttled frame))

;;; ---------------------------------------------------------------------------
;;; 主题化外观的悬停与复制
;;; ---------------------------------------------------------------------------

(defmethod eikonal.clim:handle-event :after
    ((pane eikonal.editor.chat:chat-transcript-surface-pane) (event eikonal.clim:pointer-motion-event))
  "指针移到代码卡的“复制”按钮上时高亮它。"
  (let* ((x (eikonal.clim:pointer-event-x event))
         (y (eikonal.clim:pointer-event-y event))
         (region (chat-presentation-region-at pane x y))
         (key (getf region :key))
         (old (eikonal.editor.surface:document-surface-hover-action pane)))
    (unless (equal key old)
      (setf (eikonal.editor.surface:document-surface-hover-action pane) key)
      (let ((frame (with-noted-errors () (eikonal.clim:pane-frame pane))))
        (when frame
          (eikonal.clim:redisplay-frame-pane frame pane :force-p t))))))

(defmethod eikonal.clim:handle-event :after
    ((pane eikonal.editor.chat:chat-transcript-surface-pane) (event eikonal.clim:pointer-button-press-event))
  "点对话区：焦点交给它，另把点到「复制」的代码卡内容推进 kill ring。

**焦点必须在这里（`:after`）立**：`DOCUMENT-SURFACE-PANE` 那条 `:before`（CHAT-INPUT-LEAVE）
比本方法先跑，会把两个焦点标记都摘掉；而 `DOCUMENT-SURFACE-CARET-SHOWN-P` 只在
`FRAME-CHAT-TRANSCRIPT-ACTIVE` 为真时才画对话区那根光标。少了这一步，点一下对话区，光标
在模型里动了、屏幕上却不出现，方向键也不再归它（用户 2026-11-02 报「鼠标点击不能把光标
移动到对话框」）。

焦点切换重画**旧/新光标窗格**：编辑区点进对话区时，旧编辑区也要从活动蓝光标变成失焦
灰光标，不能只重画输入框与对话区 —— 否则两边同时亮蓝光标（用户 2026-12-28 报）。
`REFRESH-FOCUS-PANES` 同时负责旧/新窗格与两个 info 条。"
  ;; **先在重画之前取命中区**：点「复制」时这同一次点击也可能把光标挪走、顺带滚动，
  ;; 重画之后命中区按新滚动重算，拿点击时的 (X, Y) 去比就落空了 —— 按钮看上去
  ;; 「没绑定」（用户 2026-11-03 报）。坐标和命中区都必须是点击那一刻的。
  (let ((pressed (chat-presentation-region-at
                  pane (eikonal.clim:pointer-event-x event)
                  (eikonal.clim:pointer-event-y event))))
   (let ((frame (eikonal.clim:pane-frame pane)))
    (when (typep frame 'eikonal)
      (let ((old (focus-target-caret-pane
                  (eikonal.editor.surface:focus-target frame))))
        (eikonal.editor.surface:focus-frame-on frame :transcript)
        (eikonal.editor.surface:refresh-focus-panes
         frame old
         (focus-target-caret-pane (eikonal.editor.surface:focus-target frame))))))
  (let ((text (getf pressed :copy)))
    (when text
      (base:kill-ring-push text)
      (display-message "已复制 ~d 字。" (length text))))))

;;; ---------------------------------------------------------------------------
;;; 转录区整段重画的限流（用户 2026-12-11 报「弹出选择框，卡顿太严重，按了很多键隔
;;; 很久才开始反应」）
;;;
;;; 上面那套 `CHAT-LIVE-REFRESH-*` 限的是**实时小窗格**（四行，实测 4ms）。转录区的
;;; `REFRESH-CHAT-TRANSCRIPT` 一直没限：一条流式记录一次整段重画，真窗口量到一次
;;; **87ms**（1679 条 record）。分片比 87ms 密，frame 线程就被占满，按键全排在后面。
;;;
;;; 这里给它同一套算法，但**用另一张表**：转录区一次 87ms、实时窗格一次 4ms，混在
;;; 一起算出来的间隔会把两边都算错。间隔 = max(60ms, 4 × 上次耗时)；人刚编辑/移
;;; 光标时整帧让路，停手后再补画。被限下来的那一帧记成 pending，由已经在跑的那口钟顺手补画
;;; （`CHAT-LIVE-REFRESH-TICK`），所以不必另起一套定时器；回合收尾的 :FULL 刷新是
;;; 显式的，永远立刻画，最后一段不会丢。

(defparameter +chat-transcript-refresh-min-interval+ 0.06
  "转录区整段重画最快多久一次（秒）；还没测到耗时前的下限。")

(defparameter +chat-transcript-refresh-max-interval+ 2.0
  "转录区整段重画间隔的上限（秒）：极慢的会话也别完全不更新。")

(defparameter +chat-transcript-refresh-duration-factor+ 4.0
  "转录区间隔 = 这个倍数 × 上次整段重画耗时。

比实时窗格的 2 倍狠：真窗口量到一次整段重画 **197ms**（2617 条 record），2 倍
（≈400ms）意味着 frame 线程有一半时间在画，方向键平均要等 200ms —— 用户
2026-12-11 报「光标在对话区移动卡顿」就是这个。4 倍把占用压到 ~25%。")

(defvar *chat-transcript-refresh-state* (make-hash-table :test #'eq)
  "FRAME -> (上次整段重画时刻 . 上次耗时秒 . 有没有被限下来的那一帧)。")

(defun chat-transcript-refresh-interval (frame)
  "转录区现在该用的最短重画间隔（秒）。

纯策略：max(60ms, 4 × 上次耗时)，人刚动过光标/打过字时保底 250ms，上限 2s。
和 `CHAT-LIVE-REFRESH-INTERVAL' 分开算 —— 两边的单次耗时差一个数量级。"
  (let* ((state (gethash frame *chat-transcript-refresh-state*))
         (duration (or (second state) 0.0))
         (base (if (chat-caret-busy-p frame)
                   +chat-live-refresh-caret-busy-interval+
                   +chat-transcript-refresh-min-interval+)))
    (min +chat-transcript-refresh-max-interval+
         (max base (* +chat-transcript-refresh-duration-factor+ duration)))))

(defun chat-transcript-refresh-pending-p (frame)
  "有没有被限下来、还没补画的那一帧。"
  (third (gethash frame *chat-transcript-refresh-state*)))

(defun chat-transcript-refresh-defer (frame &key busy-p)
  "把这一帧记成 pending，并按剩余间隔排一颗补拍时钟。

BUSY-P 为真时（人正在编辑/移光标）只等让路窗口过去再看，不按整段重画间隔等：
用户很可能停手 0.4 秒后就恢复 60ms 级别的实时刷新。

补拍走 `CHAT-LIVE-REFRESH-TICK` 那口钟（它本来就会在空闲时调用
`CHAT-TRANSCRIPT-REFRESH-FLUSH`），不另起一套定时器；`%CHAT-LIVE-REFRESH-DEFER`
只排一颗，避免每个流式分片各排一颗。"
  (let* ((state (gethash frame *chat-transcript-refresh-state*))
         (now (get-internal-real-time))
         (first (first state))
         (interval (* (chat-transcript-refresh-interval frame)
                      internal-time-units-per-second))
         (remaining (cond
                      ((null first) 0)
                      ((>= (- now first) interval) 0)
                      (t (- interval (- now first)))))
         (delay (if busy-p
                    +chat-live-refresh-caret-busy-interval+
                    (max 0.05
                         (/ remaining
                            (float internal-time-units-per-second))))))
    (setf (gethash frame *chat-transcript-refresh-state*)
          (list first (second state) t))
    (%chat-live-refresh-defer
     frame delay
     (gethash frame *chat-live-refresh-times*))
    nil))

(defun note-chat-transcript-refresh-duration (frame start)
  "记一次整段重画的耗时（秒），并清掉 pending（这一帧已经画了）。"
  (let ((seconds (/ (- (get-internal-real-time) start)
                    (float internal-time-units-per-second))))
    (setf (gethash frame *chat-transcript-refresh-state*)
          (list (get-internal-real-time) seconds nil))))

(defun chat-transcript-refresh-due-p (frame now)
  "现在允许整段重画转录区吗；不允许就把这一帧记成 pending 并回答 NIL。

人刚在编辑/移光标/滚轮/翻页/拖选时先让路：整段重画一次 100~300ms，按键/鼠标全排在后面
（用户 2026-12-17 报「思考的时候在编辑面板操作卡顿」）。停手之后由补拍时钟
把 pending 那帧画出来；FULL / FORCE-FOLLOW 的显式刷新不经过这里，照旧立刻画。"
  (let* ((state (gethash frame *chat-transcript-refresh-state*))
         (interval (* (chat-transcript-refresh-interval frame)
                      internal-time-units-per-second)))
    (cond
      ((chat-caret-busy-p frame)
       (chat-transcript-refresh-defer frame :busy-p t)
       nil)
      ((or (null state) (null (first state)) (>= (- now (first state)) interval))
       (setf (gethash frame *chat-transcript-refresh-state*)
             (list now (second state) nil))
       t)
      (t (chat-transcript-refresh-defer frame)
         nil))))

(defun chat-transcript-refresh-flush (frame)
  "补画被限下来的那一帧；只在「时钟」里调（见 `CHAT-LIVE-REFRESH-TICK`）。

先清 pending 再画：画的当中又排进来的一帧不该被这一次顺手清掉。
"
  (when (chat-transcript-refresh-pending-p frame)
    (let ((state (gethash frame *chat-transcript-refresh-state*)))
      (setf (gethash frame *chat-transcript-refresh-state*)
            (list (first state) (second state) nil)))
    (eikonal.editor.chat:refresh-chat-transcript frame :follow t)))
