;;; 聊天面板底下那行状态：回合计时、token 用量、「回到底部」箭头。
;;;
;;; 从 chat.lisp 拆出来：状态行只读会话槽与 frame 上的状态，和对话绘制是两件事。
;;; 状态函数在 chat.lisp 之后加载；chat.lisp 里对它们的调用有 ftype 声明。
(cl:in-package #:eikonal.clim.base)

;;; ---------------------------------------------------------------------------
;;; 底下那行状态：这一回合跑了多久 / 上一个回合的 token 用量
;;; ---------------------------------------------------------------------------

(defun chat-format-duration (seconds)
  "秒数写成人看的样子：不到一分钟「12.3 秒」，到了就「1 分 05 秒」。"
  (let ((seconds (max 0 seconds)))
    (if (< seconds 60)
        (format nil "~,1f 秒" seconds)
        (multiple-value-bind (minutes rest) (floor seconds 60)
          (format nil "~d 分 ~2,'0d 秒" minutes (round rest))))))

(defun chat-format-usage (usage)
  "token 用量写成一段话：输入 / 输出 / 合计（有思考与缓存那几项也带上）。NIL 给 NIL。"
  (when usage
    (format nil "~@[输入 ~:d~]~@[ / 输出 ~:d~]~@[ / 合计 ~:d~]~@[ / 思考 ~:d~]~@[ / 缓存读 ~:d~]~@[ / 缓存写 ~:d~]"
            (getf usage :uncached-input-tokens)
            (getf usage :output-tokens)
            (getf usage :total-tokens)
            (getf usage :reasoning-tokens)
            (getf usage :cache-read-tokens)
            (getf usage :cache-write-tokens))))

(defun chat-format-compact-tokens (count)
  "Token 数写成紧凑的 `1.2k` / `1.5M`；整数原样。"
  (cond ((null count) nil)
        ((< count 1000) (format nil "~d" count))
        ((< count 1000000) (format nil "~,1fk" (/ count 1000.0)))
        (t (format nil "~,1fM" (/ count 1000000.0)))))

(defun chat-format-speed (usage elapsed)
  "输出速度（tok/s）：OUTPUT / ELAPSED；缺一项就不写。"
  (let ((output (and usage (getf usage :output-tokens))))
    (when (and output (plusp output) elapsed (plusp elapsed))
      (format nil "~,1f tok/s" (/ output (float elapsed 1.0d0))))))

(defun chat-format-cache-hit (usage)
  "缓存命中百分比：CACHE-READ / (UNCACHED + CACHE-READ + CACHE-WRITE)。

没有缓存读数、或分母为 0 就给 NIL；四舍五入到整数，满 100 不写成 99.9。"
  (let* ((read (and usage (getf usage :cache-read-tokens)))
         (billed (and read
                      (+ (or (getf usage :uncached-input-tokens) 0)
                         read
                         (or (getf usage :cache-write-tokens) 0)))))
    (when (and read billed (plusp billed))
      (let ((percent (* 100.0 (/ read billed))))
        (if (>= percent 99.95) 100 (round percent))))))

(defun chat-format-context-percent (context)
  "上下文占用的整数百分比：`:USED` / `:WINDOW`；缺一项就不写。

照 dsh web 的 `contextOccupancy'：`Math.min(100, Math.round(…))' —— 封顶 100。
分子是**最后一次请求**的 prompt 侧 token（见 HARNESS.LISP 的 TURN-LAST-PROMPT-TOKENS），
本来就不该超过窗口；封顶只是防投影/取整把它顶出去（多步回合的**合计**曾经被误当分子，
那种算法会真超出去）。"
  (let ((used (and context (getf context :used)))
        (window (and context (getf context :window))))
    (when (and used window (plusp window))
      (min 100 (round (* 100.0 (/ used window)))))))

(defun chat-format-clock-time (universal-time)
  "UNIVERSAL-TIME 的本机墙上时间，`HH:MM`；NIL 给 NIL。"
  (when universal-time
    (multiple-value-bind (second minute hour)
        (decode-universal-time universal-time)
      (declare (ignore second))
      (format nil "~2,'0d:~2,'0d" hour minute))))

(defparameter +chat-status-hint+ "Enter 发送 · C-c C-c 打断"
  "状态行还没有任何回合数据时显示的灰色操作提示（不是状态本身；见 DISPLAY-CHAT-STATUS）。")

;;; 回合结束后那排统计（`56步 · 28.3 tok/s · 1.5k tok · 缓存命中99% · 上下文19% · 18:42'）
;;; 用小一档的字，但**别小到看不清**（用户 2026-10-19 报「字体太小」，16pt 比正文 26 小
;;; 太多）。dsh web 的统计行是 12px、正文 14px，取同一个比例：26 × 12/14 ≈ 22。
;;;
;;; 22pt 只在面板铺满整幅（编辑区收起，默认状态）时放得下；编辑区开出来时面板只有 560
;;; 像素，统计行会超出页区、折到下一行被裁掉。所以字号**按当下页区宽度挑**：从 22 往下降
;;; 到 14，取第一档放得下的（见 CHAT-STATUS-STATS-STYLE）。窄面板里仍回到 16/14，宽面板
;;; 里就是 22 —— 不再为了 560 那一档把整条行永远钉在 16pt。
(defparameter +chat-status-stats-max-font-size+ (max 14 (round (* 22 *ui-scale*)))
  "统计行最大字号（正文 26 的 12/14，照 dsh web 的 12px / 14px）。")

(defparameter +chat-status-stats-min-font-size+ (max 10 (round (* 14 *ui-scale*)))
  "统计行最小字号：再窄（页区不足 14pt 的行宽）就按这一档画，宁可尾巴被裁也不缩成蚂蚁。")

(defparameter +chat-status-stats-text-style+
  (eikonal.clim:make-text-style :fix :roman +chat-status-stats-max-font-size+)
  "统计行的**最大**那一档（22pt 那一档）；实际用哪一档由 CHAT-STATUS-STATS-STYLE 按宽度挑。
保留这个名字是给审计 / 探针一个「最大字号」的参照。")

(defun chat-status-stats-style (pane text available)
  "在 PANE 里画统计行 TEXT，从最大档往下降，取第一档放得进 AVAILABLE 像素的。
AVAILABLE 为 NIL（页区还没量出来）就用最大档。

**按像素挑，不按字数**：`缓存命中99%` 与 `18:42` 的宽度差得远，而面板可能是 1600（编辑区
收起）也可能是 560（编辑区开着）；同一个 16pt 在前者太小、在后者刚好。"
  (flet ((style (size) (eikonal.clim:make-text-style :fix :roman size)))
    (or (loop for size from +chat-status-stats-max-font-size+ downto
                +chat-status-stats-min-font-size+
              for candidate = (style size)
              when (or (null available)
                       (<= (eikonal.clim:with-text-style (pane candidate)
                             (eikonal.clim:stream-string-width pane text))
                           available))
                return candidate)
        (style +chat-status-stats-min-font-size+))))

(defun chat-status-text (session)
  "底下那行状态写什么。**纯函数**，审计直接调它。

- 没有会话、或者一次回合都还没跑过 → 空串（那行就空着）；
- 回合跑着 → `深度求索中，用时 12.3 秒'（每半秒重算一次，所以数字是走的；文案照 dsh web
  的 `chat.deepDivingFor`）；已经按过 C-c C-c 请求打断就写 `打断中…… 12.3 秒'（见
  CHAT-INTERRUPT-TURN 与那个记号）；
- 跑完 → `输入 … / 输出 … / 合计 …，用时 45.6 秒'；后端没报用量就只写用时。收尾后那行
  不写「已打断」—— 是不是真打断了以会话里那条打断说明为准（见 DSH 后端）。"
  (when session
    (let ((elapsed (chat:chat-session-turn-elapsed session)))
      (cond
        ((null elapsed) "")
        ((eq (chat:chat-session-state session) :running)
         (if (chat:chat-session-interrupt-requested-p session)
             (format nil "打断中…… ~a" (chat-format-duration elapsed))
             (format nil "深度求索中，用时 ~a" (chat-format-duration elapsed))))
        (t
         (let* ((usage (chat:chat-session-turn-usage session))
                (steps (chat:chat-session-turn-steps session))
                (context (chat:chat-session-turn-context session))
                (end (chat:chat-session-turn-ended-at session))
                (speed (chat-format-speed usage elapsed))
                (cache (chat-format-cache-hit usage))
                (context-percent (chat-format-context-percent context))
                (total (and usage (getf usage :total-tokens)))
                (parts '()))
           (when steps
             (push (format nil "~d步" steps) parts))
           (when speed
             (push speed parts))
           (when total
             (push (format nil "~a tok" (chat-format-compact-tokens total)) parts))
           (when cache
             ;; 照 dsh web 的 `stats.cacheHit`：写「缓存命中 N%」，别只写「缓存N%」。
             (push (format nil "缓存命中~d%" cache) parts))
           (when context-percent
             (push (format nil "上下文~d%" context-percent) parts))
           (when end
             (push (chat-format-clock-time end) parts))
           (if parts
               (format nil "~{~a~^ · ~}" (nreverse parts))
               (format nil "用时 ~a" (chat-format-duration elapsed)))))))))

(defun display-chat-status (frame pane)
  "把底下那行状态写进 PANE（只在显式刷新时被调到，见 REFRESH-CHAT-STATUS）。

**只写字，不画框**：在这块窗格的显示函数里 `DRAW-RECTANGLE*` 会让 `C-x e` 那次布局
不生效（实测：编辑区收不回来、面板一直铺满整幅；画面里也不报错），所以「它是输出框的
最后一行」这件事靠**位置**表达 —— 状态行紧贴对话区 scroller 的下缘（那边原来那条 12 像素
的横向滚动条已经关掉，见 MAKE-CHAT-RACK），中间不留缝。

读者翻在上面时，行尾多一个 `↓`（见 CHAT-STATUS-BUTTON-REGION）：点到它就把对话滚回
底部（见 HANDLE-EVENT 与 COM-CHAT-SCROLL-TO-BOTTOM）。"
  (declare (ignore frame))
  (let* ((frame (eikonal.clim:pane-frame pane))
         (session (and (typep frame 'climacs) (frame-chat-session frame)))
         (status (and session (chat-status-text session)))
         (hint-p (or (null status) (zerop (length status))))
         (status (if hint-p +chat-status-hint+ status))
         (running (and session (eq (chat:chat-session-state session) :running)
                       (not (chat:chat-session-interrupt-requested-p session))))
         (stats-p (and session (not running) (not hint-p)))
         (page (ignore-errors
                 (eikonal.clim.extensions:stream-line-width pane)))
         (right (ignore-errors (eikonal.clim:stream-text-margin pane)))
         (left (and page right (- right page)))
         (icon-gap 6)
         (text-offset (if running (+ +chat-icon-box+ icon-gap) 0))
         (text (if running (or status "")
                   (format nil " ~a" (or status ""))))
         ;; 统计行那一档字号按**这一帧的页区宽度**挑（见 CHAT-STATUS-STATS-STYLE）：
         ;; 面板铺满整幅时是 22pt，编辑区开着、面板 560 时退到 16/14，不会折行被裁。
         (stats-style (and stats-p
                           (chat-status-stats-style pane text page)))
         (text-x (and left (+ left text-offset))))
    (setf (chat-status-button-region pane) nil
          (chat-status-send-region pane) nil)
    (when (and running left)
      (eikonal.clim:with-drawing-options (pane :ink eikonal.clim:+blue+)
        (chat-draw-category-icon
         pane :whale left
         (round (/ (- (eikonal.clim:bounding-rectangle-height pane)
                       +chat-icon-box+)
                   2)))))
    (when text-x
      (setf (eikonal.clim:stream-cursor-position pane)
            (values text-x (nth-value 1 (eikonal.clim:stream-cursor-position pane)))))
    (eikonal.clim:with-drawing-options
        (pane :ink (cond (running eikonal.clim:+blue+)
                         (hint-p eikonal.clim:+gray+)
                         (t eikonal.clim:+black+)))
      (if stats-p
          (eikonal.clim:with-text-style (pane stats-style)
            (format pane "~a" text))
          (format pane "~a" text)))
    (unless (or (chat-transcript-scrolled-up-p frame) running stats-p)
      (let* ((arrow "↑")
             (arrow-width (or (ignore-errors
                                (eikonal.clim:stream-string-width pane arrow))
                              0))
             (x (nth-value 0 (eikonal.clim:stream-cursor-position pane))))
        (when (plusp arrow-width)
          (eikonal.clim:with-drawing-options (pane :ink eikonal.clim:+blue+)
            (format pane " ~a" arrow))
          (setf (chat-status-send-region pane)
                (list (+ x (eikonal.clim:stream-character-width pane #\Space))
                      (+ x (eikonal.clim:stream-character-width pane #\Space)
                         arrow-width))))))
    (when (chat-transcript-scrolled-up-p frame)
      (let* ((space (or (ignore-errors
                         (eikonal.clim:stream-character-width pane #\Space))
                        0))
             (arrow "↓")
             (arrow-width (or (ignore-errors
                               (eikonal.clim:stream-string-width pane arrow))
                              0))
             (text-width (or (ignore-errors
                              (eikonal.clim:stream-string-width pane text))
                             0))
             (available (and page (- page text-offset text-width arrow-width)))
             (gaps (and available (plusp space)
                        (floor available space))))
        (when (and page right left gaps (>= gaps 1) (plusp arrow-width))
          (eikonal.clim:with-drawing-options (pane :ink eikonal.clim:+gray+)
            (format pane "~a~a" (make-string gaps :initial-element #\Space) arrow))
          (let* ((x1 (+ left text-offset text-width (* gaps space)))
                 (x2 (+ x1 arrow-width)))
            (setf (chat-status-button-region pane) (list x1 x2))))))))

(defun refresh-chat-status (frame)
  "让底下那行状态重画一次（回合跑着时每半秒调一次，见 START-CHAT-CLOCK）。

与对话区用**同一把锁**：两块窗格整段重放的道理一样，跨线程撞上一样会把内容画成几份。"
  (let ((pane (frame-chat-status frame)))
    (when (and pane (eikonal.clim:sheet-grafted-p pane))
      (eikonal.clim.sys:with-lock-held ((chat-pane-lock frame))
        (eikonal.clim:redisplay-frame-pane frame pane :force-p t)))))

(defmethod eikonal.clim:handle-event ((pane chat-status-pane)
                                      (event eikonal.clim:pointer-button-press-event))
  "点状态行右端的 `↑` 发送 / `↓` 回到底部。

只有最近一帧真画了箭头、而且点在箭头的横向区间里才算；状态行其余地方照旧什么都不做。
`↑` 执行和回车同一个 COM-CHAT-SEND。
"
  (let ((x (eikonal.clim:pointer-event-x event))
        (y (eikonal.clim:pointer-event-y event))
        (send (chat-status-send-region pane))
        (region (chat-status-button-region pane)))
    (when (and send
               (<= (first send) x (second send))
               (<= 0 y (eikonal.clim:bounding-rectangle-height pane)))
      (let ((frame (eikonal.clim:pane-frame pane)))
        (eikonal.clim:execute-frame-command frame
                                            '(eikonal.clim.base::com-chat-send))
        (return-from eikonal.clim:handle-event nil)))
    (when (and region
               (<= (first region) x (second region))
               (<= 0 y (eikonal.clim:bounding-rectangle-height pane)))
      (let* ((frame (eikonal.clim:pane-frame pane))
             (transcript (and (typep frame 'climacs)
                              (frame-chat-transcript frame))))
        (when transcript
          (chat-scroll-transcript-to-bottom transcript)
          (refresh-chat-status frame))))))

(defmethod eikonal.clim:scroll-extent :after ((pane chat-transcript-pane) x y)
  "读者自己滚了面板（滚轮 / 拖动）：状态行上那个 `↓` 跟着出现 / 消失。

我们程序化滚到底时绑着 *CHAT-SCROLLING-PROGRAMMATICALLY*，不在这里再刷一次（避免在
重画/收尾路径里重入状态行的 REDISPLAY-FRAME-PANE）。"
  (declare (ignore x y))
  (unless (or *chat-scrolling-programmatically* *chat-pane-drawing*)
    (let ((frame (ignore-errors (eikonal.clim:pane-frame pane))))
      (when (typep frame 'climacs)
        (refresh-chat-status frame)))))

(defun queue-chat-refresh (frame &key full)
  "请 frame 线程把面板与底下那行状态各重画一次。

**回合线程只能用这条**：`REDISPLAY-FRAME-PANE` 得跑在 frame 线程上（它要碰窗口系统与
输出记录）；跨线程直接调就会和命令循环那次撞上 —— 面板整段重放，两个线程各画一份，屏上
内容成倍（见 REFRESH-CHAT-TRANSCRIPT 里实测的数字）。
`EXECUTE-FRAME-COMMAND` 跨线程是排队，由命令循环接走（同 NOTE-CHAT-MESSAGE-LIVE）。

FULL 为真时排**整段重放**那条（COM-CHAT-REFRESH-ALL）；缺省排能增量续画尾巴的那条
（COM-CHAT-REFRESH，见 REFRESH-CHAT-TRANSCRIPT-LIVE）。"
  (ignore-errors
   (eikonal.clim:execute-frame-command frame
                                       (if full
                                           '(com-chat-refresh-all)
                                           '(com-chat-refresh))))
  (ignore-errors (eikonal.clim:execute-frame-command frame '(com-chat-refresh-status)))
  frame)

;;; 折叠行上那句总结生成好了：请 frame 线程把面板重画一次（把本机预览换成模型那句）。
;;; CONTEXT 就是请求时随消息一起排队的那个对象 —— CHAT-FOLD-ITEM-SUMMARY 传的是 frame。
;;; 回调在**那条后台生成线程**上跑（见 EIKONAL.CHAT 的 CHAT-SUMMARY-STORE），所以只能走
;;; QUEUE-CHAT-REFRESH 这条跨线程排队的路，不能自己去碰输出记录。
;;;
;;; **要走整段重放**（FULL）：总结换的是**已经画好的那一行**的字，增量续画只画末尾、碰
;;; 不到它（见 REFRESH-CHAT-TRANSCRIPT-LIVE）。
(chat:chat-register-summary-updated-hook
 (lambda (context message summary)
   (declare (ignore message summary))
   (when context
     ;; 总结换了字，但项缓存键里没有这句话；整表清掉再重放（总结生成不频繁）。
     (clrhash *chat-item-record-cache*)
     (ignore-errors (queue-chat-refresh context :full t)))))

(defparameter +chat-clock-interval+ 0.25
  "那一拍多久走一格（秒）。

0.5 → 0.25：底下那行「跑了多久」只要跟得上眼睛，可**实时思考框**要更勤地看会话上那个
槽（模型吐字比 0.5 秒密得多），0.25 是「看着实时」与「frame 线程别太忙」之间的折中。
每一拍只重画一行状态；实时框只在槽真变了的那一拍请 frame 线程局部重画。")

(defun start-chat-clock (frame session)
  "回合跑着的时候，让底下那行状态自己走，并盯着实时思考框。

模型想事儿时可能几十秒不吐一个字，没有这一拍那行时间就冻在开始那一刻；实时思考框也靠
这一拍把会话上的槽搬上屏幕（每 +CHAT-CLOCK-INTERVAL+ 看一次，变了才请 frame 线程局部
重画那一块，见 REFRESH-LIVE-REASONING）。回合结束（状态不再是 :RUNNING）就自己停，并补
最后一拍 —— 用量与总时间到那时才定下来。"
  (eikonal.clim.sys:make-process
   (lambda ()
     (loop while (eq (chat:chat-session-state session) :running)
           do (sleep +chat-clock-interval+)
              ;; 实时行上的两样（思考 / 回答）一起看：哪一个变了都要重画那一行。
              (let ((live (list (chat:chat-session-live-reasoning session)
                                (chat:chat-session-live-answer session))))
                (unless (equal live (frame-chat-live-reasoning-seen frame))
                  (setf (frame-chat-live-reasoning-seen frame) live)
                  (ignore-errors
                   (eikonal.clim:execute-frame-command frame '(com-chat-refresh-live)))))
              (ignore-errors
               (eikonal.clim:execute-frame-command frame '(com-chat-refresh-status))))
     (ignore-errors
      (eikonal.clim:execute-frame-command frame '(com-chat-refresh-status)))
     (setf (frame-chat-live-reasoning-seen frame) nil))
   :name "eikonal chat clock"))
