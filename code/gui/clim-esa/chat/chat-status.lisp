;;; 聊天面板底下那行状态：回合计时、token 用量、「回到底部」箭头。
;;;
;;; 从 chat.lisp 拆出来：状态行只读会话槽与 frame 上的状态，和对话绘制是两件事。
;;; 状态函数在 chat.lisp 之后加载；chat.lisp 里对它们的调用有 ftype 声明。
(cl:in-package #:eikonal.editor.base)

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

(defparameter +chat-status-whale-drop+
  (round (* +chat-icon-box+ 0.24))
  "状态行鲸鱼在「窗格垂直居中」之外再往下挪多少像素。

状态行高 28px（1.0 缩放 40px）时文字墨迹落在窗格中下部，鲸鱼的墨迹（APNG/SVG 的上下
留白）又比方框矮；按窗格中心画会高约 5–7px。0.24 是拿 18px/26px 两种缩放的帧缓冲量
出来的（2026-11-04 量 0.28；聊天输入上方加 dock 后状态行文字墨迹上移约 1px，鲸鱼也
上移 1px 保持墨心对齐，2026-11-15 改成 0.24）。用户 2026-11-04 报「折叠行图标都略微
靠上，包括鲸鱼尾巴」。")

(defparameter +chat-status-icon-gap+ (round (* 10 *ui-scale*))
  "跑着时鲸鱼方框与「深度求索中」之间留多少像素。

原来是 6（照 dsh web `.runningContent` 的 `gap: 6px` 抄的），可那边图标只有 14px，这边
方框是 +CHAT-ICON-BOX+（26 × UI 缩放）—— 6 摆在 26px 的图标旁边看着贴太近（用户
2026-10-20 要「深度求索中几个字稍微右移一点」）。10 与 web 那边「缝约等于图标高的四分之
一」的观感相当；1.0 缩放下比原来的 6 只多 4 像素。")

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
    (let ((elapsed (eikonal.chat:chat-session-turn-elapsed session)))
      (cond
        ((null elapsed) "")
        ((eq (eikonal.chat:chat-session-state session) :running)
         (if (eikonal.chat:chat-session-interrupt-requested-p session)
             (format nil "打断中…… ~a" (chat-format-duration elapsed))
             (format nil "深度求索中，用时 ~a" (chat-format-duration elapsed))))
        (t
         (let* ((usage (eikonal.chat:chat-session-turn-usage session))
                (steps (eikonal.chat:chat-session-turn-steps session))
                (context (eikonal.chat:chat-session-turn-context session))
                (end (eikonal.chat:chat-session-turn-ended-at session))
                (speed (chat-format-speed usage elapsed))
                (cache (chat-format-cache-hit usage))
                (context-percent (chat-format-context-percent context))
                (total (and usage (getf usage :total-tokens)))
                (parts '()))
           (when steps
             (push (format nil "~d步" steps) parts))
           ;; **跑完要把用时写出来**：dsh web 的统计行里「用时」是主角，这儿原来只在
           ;; 没有其它统计（假后端）时才写 —— 真回合永远看不到自己跑了多久（用户
           ;; 2026-11-02 报）。放在步数后面，读起来是「3步 · 用时 45.6 秒 · 12.3 tok/s …」。
           (push (format nil "用时 ~a" (chat-format-duration elapsed)) parts)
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

;;; ---------------------------------------------------------------------------
;;; 跑着时那只鲸鱼：照 dsh web 的 60 帧 APNG 逐帧动
;;; ---------------------------------------------------------------------------
;;;
;;; dsh web 的 `RunningWhaleTail` 用一个 28×28、60 帧、每帧 50 ms 的 APNG 当蒙版，浏览器
;;; 自己播。面板现在直接复用 EIKONAL.IMAGE 的 APNG 解码（CHAT-WHALE-APNG.LISP）；只有
;;; 没有 image 包 / 资源时才退回 CHAT-WHALE-FRAMES 的向量帧。这里负责「现在该第几帧」与
;;; 「把那一帧挂成一条输出记录」。

(defun chat-whale-frame-index-for-elapsed (elapsed)
  "回合跑了 ELAPSED 秒时该播第几帧（20 fps，0–59 循环；NIL 给 0）。

APNG 是 60 帧、每帧 1/20 秒、3 秒一轮，所以帧号就是「过了几个 50 毫秒」对 60 取模。
从 0 开始意味着开回合那一刻是**静止帧**，与静态图标逐点重合 —— 和 web 那边刚挂上组件
时一样，不会一出现就已经游到一半。"
  (if elapsed
      (mod (floor elapsed +chat-whale-frame-duration+) +chat-whale-loop-frames+)
      0))

(defun chat-whale-frame-index (session)
  "这一回合此刻该播第几帧；没有会话 / 还没跑过就当第 0 帧。"
  (chat-whale-frame-index-for-elapsed
   (and session (eikonal.chat:chat-session-turn-elapsed session))))

(defclass chat-status-whale-icon-record (eikonal.clim:standard-sequence-output-record)
  ((x :initarg :x :reader chat-status-whale-icon-x)
   (y :initarg :y :reader chat-status-whale-icon-y))
  (:documentation "状态行左边那只鲸鱼的一帧（一条输出记录）。

记录自己记着方框左上角 (X, Y)：动画那一拍要删掉旧帧、在**同一位置**画下一帧，而输出
记录的 POSITION 是 (0, 0)（画的时候用的是绝对坐标，同 CHAT-DRAW-CATEGORY-ICON-RECORD），
拿 BOUNDING-RECTANGLE 的左上角当方框起点会每帧往右下漂一点 —— 墨迹的包围盒不是方框。"))

(defun chat-draw-status-whale-record (pane x y frame-index)
  "把第 FRAME-INDEX 帧的鲸鱼画成一条输出记录挂到 PANE 上，返回它。

显示函数（DISPLAY-CHAT-STATUS）与动画那一拍（ANIMATE-CHAT-STATUS-WHALE）都走这里；
颜色与状态行正文的运行色一样是蓝的。"
  (let* ((ink (eikonal.rich-text:content-face-ink
               :link eikonal.clim:+blue+))
         (animation (chat-whale-animation ink))
         (record (eikonal.clim:with-output-to-output-record
                     (pane 'chat-status-whale-icon-record nil :x x :y y)
                   (eikonal.clim:with-drawing-options (pane :ink ink)
                     (unless (and animation
                                  (chat-draw-whale-apng
                                   pane x y +chat-icon-box+
                                   animation frame-index))
                       (chat-draw-whale-frame pane x y +chat-icon-box+
                                              frame-index))))))
    (eikonal.clim:stream-add-output-record pane record)
    record))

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
         (session (and (typep frame 'eikonal) (frame-chat-session frame)))
         (status (and session (chat-status-text session)))
         (hint-p (or (null status) (zerop (length status))))
         (status (if hint-p +chat-status-hint+ status))
         (running (and session (eq (eikonal.chat:chat-session-state session) :running)
                       (not (eikonal.chat:chat-session-interrupt-requested-p session))))
         (stats-p (and session (not running) (not hint-p)))
         (page (with-noted-errors ("display-chat-status:246")
                 (eikonal.clim.extensions:stream-line-width pane)))
         (right (with-noted-errors ("display-chat-status:248") (eikonal.clim:stream-text-margin pane)))
         (left (and page right (- right page)))
         ;; 跑着时整块（鲸鱼 + 字）对齐到对话区正文的左沿（+CHAT-TRANSCRIPT-SIDE-MARGIN+）：
         ;; 状态窗格自己的页区左沿只有 5 像素，不对齐的话鲸鱼会比上面的正文探出 11 像素。
         ;; 用户 2026-10-20 连着要「字右移一点」「鲸鱼尾巴也一起」「多移动一点」，最后
         ;; 就落到正文那一列 —— 和折叠行的「[图标] 标题」同一条左沿。
         (run-indent (if (and running left)
                         (max 0 (- +chat-transcript-side-margin+ left))
                         0))
         (icon-gap +chat-status-icon-gap+)
         (text-offset (if running (+ run-indent +chat-icon-box+ icon-gap) 0))
         (text (if running (or status "")
                   (format nil " ~a" (or status ""))))
         ;; 统计行那一档字号按**这一帧的页区宽度**挑（见 CHAT-STATUS-STATS-STYLE）：
         ;; 面板铺满整幅时是 22pt，编辑区开着、面板 560 时退到 16/14，不会折行被裁。
         (stats-style (and stats-p
                           (chat-status-stats-style pane text page)))
         (text-x (and left (+ left text-offset))))
    (setf (chat-status-button-region pane) nil
          (chat-status-send-region pane) nil)
    ;; 鲸鱼单独挂一条记录（动画那一拍要删它重画，见 ANIMATE-CHAT-STATUS-WHALE）；不跑
    ;; 回合时把这格清掉，动画那一拍据此知道没有可推进的东西。
    (if (and running left)
        (setf (chat-status-whale-record pane)
              (chat-draw-status-whale-record
               pane (+ left run-indent)
               (round (+ (/ (- (eikonal.clim:bounding-rectangle-height pane)
                               +chat-icon-box+)
                           2)
                        +chat-status-whale-drop+))
               (chat-whale-frame-index session)))
        (setf (chat-status-whale-record pane) nil))
    (when text-x
      (setf (eikonal.clim:stream-cursor-position pane)
            (values text-x (nth-value 1 (eikonal.clim:stream-cursor-position pane)))))
    (eikonal.clim:with-drawing-options
        (pane :ink (cond (running (eikonal.rich-text:content-face-ink
                                   :link eikonal.clim:+blue+))
                         (hint-p (eikonal.rich-text:content-face-ink
                                  :shadow eikonal.clim:+gray+))
                         (t (eikonal.rich-text:content-face-ink
                             :default eikonal.clim:+black+))))
      (if stats-p
          (eikonal.clim:with-text-style (pane stats-style)
            (format pane "~a" text))
          (format pane "~a" text)))
    (unless (or (chat-transcript-scrolled-up-p frame) running stats-p)
      (let* ((arrow "↑")
             (arrow-width (or (with-noted-errors ("display-chat-status:296")
                                (eikonal.clim:stream-string-width pane arrow))
                              0))
             (x (nth-value 0 (eikonal.clim:stream-cursor-position pane))))
        (when (plusp arrow-width)
          (eikonal.clim:with-drawing-options
              (pane :ink (eikonal.rich-text:content-face-ink
                          :link eikonal.clim:+blue+))
            (format pane " ~a" arrow))
          (setf (chat-status-send-region pane)
                (list (+ x (eikonal.clim:stream-character-width pane #\Space))
                      (+ x (eikonal.clim:stream-character-width pane #\Space)
                         arrow-width))))))
    (when (chat-transcript-scrolled-up-p frame)
      (let* ((space (or (with-noted-errors ("display-chat-status:310")
                         (eikonal.clim:stream-character-width pane #\Space))
                        0))
             (arrow "↓")
             (arrow-width (or (with-noted-errors ("display-chat-status:314")
                               (eikonal.clim:stream-string-width pane arrow))
                              0))
             (text-width (or (with-noted-errors ("display-chat-status:317")
                              (eikonal.clim:stream-string-width pane text))
                             0))
             (available (and page (- page text-offset text-width arrow-width)))
             (gaps (and available (plusp space)
                        (floor available space))))
        (when (and page right left gaps (>= gaps 1) (plusp arrow-width))
          (eikonal.clim:with-drawing-options
              (pane :ink (eikonal.rich-text:content-face-ink
                          :shadow eikonal.clim:+gray+))
            (format pane "~a~a" (make-string gaps :initial-element #\Space) arrow))
          (let* ((x1 (+ left text-offset text-width (* gaps space)))
                 (x2 (+ x1 arrow-width)))
            (setf (chat-status-button-region pane) (list x1 x2))))))))

(defun chat-status-pane-height (pane)
  "状态行现在多高（像素）；量不出来给 NIL。布局一变它就变，见 REFRESH-CHAT-STATUS。"
  (and pane
       (with-noted-errors ("chat-status-pane-height:335") (round (eikonal.clim:bounding-rectangle-height pane)))))

(defun refresh-chat-status (frame)
  "让底下那行状态重画一次（回合跑着时每半秒调一次，见 START-CHAT-CLOCK）。

与对话区用**同一把锁**：两块窗格整段重放的道理一样，跨线程撞上一样会把内容画成几份。

**这一行的高度会跟着内容变，一变就得把对话区也重画一次**。这行没有固定的高度：
`CLIM.STREAM-PANE' 的 COMPOSE-SPACE 按**输出历史**算高度，跑着时是 26pt 那一行（44），
跑完换成小一档的统计行（38）。矮下去的那几像素归了上面的对话区，而对话区这一趟并没有
重画 —— 那块现在归它了，得让它自己画。

（用户 2026-10-26 报「回答完成之后，最后一行下面冒出一条很细的花线」。当时以为就是这条
窄带里剩下的旧状态行墨迹；后来离屏量了帧缓冲，那条窄带本来就是白的 —— 真因是末行被
窗格底边切掉、只露出顶上几像素，见 CHAT-TRANSCRIPT-VIEW 的 DISPLAY-CHAT-TRANSCRIPT-
DOCUMENT 里「底边只画整行」那段，那里才是修这条线的地方。这段高度变化补画留着：状态行
换档时对话区确实多出几像素没人画，补一次是对的。）"
  (let ((pane (frame-chat-status frame)))
    (when (and pane (eikonal.clim:sheet-grafted-p pane))
      (with-chat-pane-lock (frame)
        (let ((before (chat-status-pane-height pane)))
          (eikonal.clim:redisplay-frame-pane frame pane :force-p t)
          (unless (eql before (chat-status-pane-height pane))
            (refresh-chat-buffer-pane frame))))))
    ;; 目标条 / 计划徽章 / 待办卡片跟状态行同一拍重算：回合跑着的时候目标轮次也可能
    ;; 变（goal-round-driver 自动续跑），跑完那一拍更要把新状态摆上来。
    ;; (refresh-chat-dock frame)
    nil)

(defun animate-chat-status-whale (frame)
  "把状态行左边那只鲸鱼推进到当前这一帧（跑在 frame 线程上，那口钟每 50 ms 排一条）。

**只碰图标那一条记录**：删掉上一帧、按同一左上角画这一帧，再 REPAINT-SHEET 两块墨迹合
起来的那块小矩形（26 见方）。状态行那行字一个字都不重画 —— 时间那个数字照旧每 0.25 秒
刷一次（见 START-CHAT-CLOCK），两者互不拖累。

没有记录（还没刷过状态行、或上一次显示时已经不在跑）就什么都不做：那行字下一次刷新
会把鲸鱼连同记录一起建好。请求了打断也一样 —— 显示函数那时已经不画鲸鱼了。"
  (let ((pane (frame-chat-status frame)))
    (when (and pane (eikonal.clim:sheet-grafted-p pane))
      (let ((session (and (typep frame 'eikonal) (frame-chat-session frame))))
        (when (and session
                   (eq (eikonal.chat:chat-session-state session) :running)
                   (not (eikonal.chat:chat-session-interrupt-requested-p session)))
          (with-chat-pane-lock (frame)
            (let ((old (chat-status-whale-record pane)))
              (when old
                (let* ((old-box (multiple-value-list
                                 (eikonal.clim:bounding-rectangle* old)))
                       (x (chat-status-whale-icon-x old))
                       (y (chat-status-whale-icon-y old)))
                  (eikonal.clim:delete-output-record
                   old (eikonal.clim:stream-output-history pane) nil)
                  (setf (chat-status-whale-record pane) nil)
                  (let* ((new (chat-draw-status-whale-record
                               pane x y (chat-whale-frame-index session)))
                         (new-box (multiple-value-list
                                   (eikonal.clim:bounding-rectangle* new))))
                    (setf (chat-status-whale-record pane) new)
                    (eikonal.clim:repaint-sheet
                     pane
                     (eikonal.clim:make-rectangle*
                      (min (first old-box) (first new-box))
                      (min (second old-box) (second new-box))
                      (max (third old-box) (third new-box))
                      (max (fourth old-box) (fourth new-box))))))))))))))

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
                                            '(eikonal.editor.base::com-chat-send))
        (return-from eikonal.clim:handle-event nil)))
    (when (and region
               (<= (first region) x (second region))
               (<= 0 y (eikonal.clim:bounding-rectangle-height pane)))
      (chat-scroll-transcript-to-bottom (eikonal.clim:pane-frame pane))
      (refresh-chat-status (eikonal.clim:pane-frame pane)))))

(defun queue-chat-refresh (frame &key full)
  "请 frame 线程把面板与底下那行状态各重画一次。

**回合线程只能用这条**：`REDISPLAY-FRAME-PANE` 得跑在 frame 线程上（它要碰窗口系统与
输出记录）；跨线程直接调就会和命令循环那次撞上 —— 面板整段重放，两个线程各画一份，屏上
内容成倍（见 REFRESH-CHAT-TRANSCRIPT 里实测的数字）。
`EXECUTE-FRAME-COMMAND` 跨线程是排队，由命令循环接走（同 NOTE-CHAT-MESSAGE-LIVE）。

FULL 为真时排**整段重放**那条（COM-CHAT-REFRESH-ALL）；缺省排能增量续画尾巴的那条
（COM-CHAT-REFRESH，见 REFRESH-CHAT-TRANSCRIPT-LIVE）。"
  (with-noted-errors ("queue-chat-refresh:432")
   (eikonal.clim:execute-frame-command frame
                                       (if full
                                           '(com-chat-refresh-all)
                                           '(com-chat-refresh))))
  (with-noted-errors ("queue-chat-refresh:437") (eikonal.clim:execute-frame-command frame '(com-chat-refresh-status)))
  frame)

;;; 折叠行上那句总结生成好了：请 frame 线程把面板重画一次（把本机预览换成模型那句）。
;;; CONTEXT 就是请求时随消息一起排队的那个对象 —— CHAT-FOLD-ITEM-SUMMARY 传的是 frame。
;;; 回调在**那条后台生成线程**上跑（见 EIKONAL.CHAT 的 CHAT-SUMMARY-STORE），所以只能走
;;; QUEUE-CHAT-REFRESH 这条跨线程排队的路，不能自己去碰输出记录。
;;;
;;; **要走整段重放**（FULL）：总结换的是已经排好的一行摘要，必须重排视图。
(eikonal.chat:chat-register-summary-updated-hook
 (lambda (context message summary)
   (declare (ignore message summary))
   (when context
     (with-noted-errors ("queue-chat-refresh:450") (queue-chat-refresh context :full t)))))

(defparameter +chat-clock-interval+ 0.25
  "那一拍里「字」多久走一格（秒）。

0.5 → 0.25：底下那行「跑了多久」只要跟得上眼睛，所以状态行与鲸鱼之外的东西不用每拍都碰。
**实时正文不按这一拍走**：那口钟每醒一次就看一眼会话上的实时槽（见
+CHAT-WHALE-CLOCK-INTERVAL+），长度变了就排一次重画，真正画不画由
REFRESH-LIVE-REASONING 的 60ms 限流裁定。状态行仍然每 0.25 秒刷一次。")

(defparameter +chat-whale-clock-interval+ +chat-whale-frame-duration+
  "鲸鱼那一拍（秒）：与 +CHAT-WHALE-FRAME-DURATION+ 同一个数（20 fps，照 dsh web 的 APNG）。

那口钟按这个间隔醒：每一拍推一帧鲸鱼、看一眼实时槽；每 5 拍（0.25 秒）才刷一次状态行。
鲸鱼那一帧只删/画一条输出记录，重放的是一块 26×26 的小矩形（见
ANIMATE-CHAT-STATUS-WHALE）；实时槽只在长度变了的那一拍排重画。")

(defun queue-chat-live-refresh (frame)
  "排一次实时正文重画；**已经有一次排队就不再排**。

那口钟每 50ms 就可能看到实时槽变长；一次重画是整段重排（长会话几十毫秒）。每条都排
`COM-CHAT-REFRESH-LIVE` 的话，frame 线程忙不过来时命令越积越多，实时内容反而迟迟上不了
屏，等回合收尾、实时槽清空之后才轮到那些命令 —— 看上去就是「思考完才一起出来」
（用户 2026-11-04 报）。和 NOTE-CHAT-MESSAGE-LIVE 共用 `FRAME-CHAT-REFRESH-QUEUED`
这一个标记：一次重画就会把此刻该显示的都显示出来。"
  (let ((first
          (eikonal.clim.sys:with-lock-held ((frame-chat-ui-lock frame))
            (unless (frame-chat-refresh-queued frame)
              (setf (frame-chat-refresh-queued frame) t)
              t))))
    (when first
      (with-noted-errors ("queue-chat-live-refresh:481")
       (eikonal.clim:execute-frame-command frame '(com-chat-refresh-live))))))

(eikonal.chat:chat-register-live-updated-hook
 (lambda (session kind)
   ;; 实时分片一到就排重画，别等那口 50ms 的钟（它可能正被长会话的重排拖住）。
   (declare (ignore kind))
   (let ((frame (eikonal.clim.sys:with-lock-held (*chat-registry-lock*)
                  (gethash session *chat-session-frames*))))
     (when (and frame (typep frame 'eikonal))
       (queue-chat-live-refresh frame)))))

(defun start-chat-clock (frame session)
  "回合跑着的时候，让底下那行状态自己走、鲸鱼逐帧游，并盯着实时思考框。

模型想事儿时可能几十秒不吐一个字，没有这一拍那行时间就冻在开始那一刻；实时正文（思考
与回答）也靠这一拍搬上屏幕：**每一拍**核对一次实时槽的长度，变了就排一次重画（每
+CHAT-WHALE-CLOCK-INTERVAL+ 一拍，见 REFRESH-LIVE-REASONING 的 60ms 限流）。状态行与
用量仍按 +CHAT-CLOCK-INTERVAL+ 刷。回合结束（状态不再是 :RUNNING）或窗口关掉就自己停，
并补最后一拍 —— 用量与总时间到那时才定下来。

每次启动都递增 FRAME 的 CHAT-CLOCK-TOKEN；旧回合留下的线程看到代次变了就退出，
不会在新回合状态又变成 :RUNNING 之后接着跑。"
  (let ((token (incf (frame-chat-clock-token frame))))
    (setf (frame-chat-clock-thread frame)
          (eikonal.clim.sys:make-process
           (lambda ()
             (loop with status-every = (max 1 (round +chat-clock-interval+
                                                    +chat-whale-clock-interval+))
                   for tick from 1
                   while (and (eq token (frame-chat-clock-token frame))
                              (eq (eikonal.chat:chat-session-state session) :running))
                   do (sleep +chat-whale-clock-interval+)
                      ;; 鲸鱼每一拍都推一帧；只有 frame 线程能碰输出记录，所以排成命令。
                      (with-noted-errors ("start-chat-clock:515")
                       (eikonal.clim:execute-frame-command
                        frame '(com-chat-animate-whale)))
                      ;; 实时正文**每一拍都看**：流式分片只追加，长度变了就是有新字。
                      ;; 重画本身由 REFRESH-LIVE-REASONING 按 +CHAT-LIVE-REFRESH-INTERVAL+
                      ;; 限流，所以这里排得勤只会让字更连贯，不会把 frame 线程压满。
                      (let ((live (list (length (eikonal.chat:chat-session-live-reasoning session))
                                        (length (eikonal.chat:chat-session-live-answer session)))))
                        (unless (equal live (frame-chat-live-reasoning-seen frame))
                          (setf (frame-chat-live-reasoning-seen frame) live)
                          (queue-chat-live-refresh frame)))
                      (when (zerop (mod tick status-every))
                        (with-noted-errors ("start-chat-clock:527")
                         (eikonal.clim:execute-frame-command
                          frame '(com-chat-refresh-status)))))
             ;; 只让当前代次补最后一拍，避免旧线程覆盖新回合的状态。
             (when (eq token (frame-chat-clock-token frame))
               (with-noted-errors ("start-chat-clock:532")
                (eikonal.clim:execute-frame-command frame '(com-chat-refresh-status)))
               (setf (frame-chat-live-reasoning-seen frame) nil
                     (frame-chat-clock-thread frame) nil)))
           :name "eikonal chat clock"))))

(defun stop-chat-clock (frame)
  "让 FRAME 的时钟线程退出：递增代次，线程在下一拍（≤50ms）自行结束。"
  (when (typep frame 'eikonal)
    (incf (frame-chat-clock-token frame))
    (setf (frame-chat-clock-thread frame) nil))
  frame)

;;; ---------------------------------------------------------------------------
;;; 诊断：把对话区每一行的属性倒到文件里
;;; ---------------------------------------------------------------------------

(defun chat-dump-layout-file ()
  "诊断输出放在哪：状态目录下的 `chat-layout-dump.txt'。"
  (merge-pathnames "chat-layout-dump.txt" (eikonal.chat:chat-state-directory)))

(defun chat-write-layout-dump (frame)
  "把对话区版面的每一行（y / 消息 / 种类 / :CODE-BLOCK / 文本）倒进一个文件。

排查「代码卡把整条消息都框住了」这类问题用：绘制层是拿「一行第一个盒的节点属性」认
代码卡的，光看代码猜不出来，得看那一行到底是什么属性（用户 2026-11-03 要的）。"
  (let* ((pane (and (typep frame 'eikonal) (frame-chat-transcript-surface-pane frame)))
         (session (and pane (document-surface-session pane)))
         (document (and session (eikonal.base:session-document session)))
         (layout (and pane (document-surface-layout pane)))
         (path (chat-dump-layout-file)))
    (unless (and pane document layout)
      (return-from chat-write-layout-dump nil))
    (with-open-file (out path :direction :output :if-exists :supersede
                              :if-does-not-exist :create
                              :external-format :utf-8)
      (let ((state (eikonal.base:session-view-state session)))
        (format out "光标 ~a  mark ~a  选区 ~a~%"
                (eikonal.base:view-state-caret state)
                (document-surface-mark pane)
                (eikonal.base:view-state-selection state)))
      (format out "窗格宽 ~a，滚动 ~a，行数 ~a~%"
              (document-surface-wrap-width pane)
              (with-noted-errors ("chat-write-layout-dump:575")
                (eikonal.base:view-state-scroll
                 (eikonal.base:session-view-state session)))
              (length (eikonal.typesetting:layout-lines layout)))
      (loop for line across (eikonal.typesetting:layout-lines layout)
            for attributes = (chat-presentation-line-attributes document line)
            for node = (chat-presentation-line-node document line)
            for text = (and node (eikonal.document:node-plain-text node))
            do (format out "y=~8,2f h=~6,2f msg=~a kind=~a code=~a first=~a |~a|~%"
                       (eikonal.typesetting:line-box-y line)
                       (eikonal.typesetting:box-height line)
                       (getf attributes :message)
                       (getf attributes :kind)
                       (getf attributes :code-block)
                       (getf attributes :block-first)
                       ;; 文本里的换行要**转义**：节点的 :TEXT 可能是多行（整段消息），
                       ;; 直接写会把一行 dump 拆成好几行，读的人（和我）会把后面那些
                       ;; 行当成独立的版面行 —— 之前就因此追了一个并不存在的
                       ;; 「h=651 怪行」（用户 2026-11-03）。
                       (if text
                           (substitute #\Space #\Newline
                                       (subseq text 0 (min 60 (length text))))
                           "")))
      (format out "~%代码卡分组 ~s~%"
              (mapcar (lambda (group)
                        (let ((lines (cdr group)))
                          (list (eikonal.typesetting:line-box-y (first lines))
                                (eikonal.typesetting:line-box-y (car (last lines))))))
                      (chat-presentation-code-groups document layout))))
    path))

(eikonal.editor.base:define-user-command (chat-dump-layout
                                          :name "Dump chat layout to a file"
                                          :command-table eikonal.editor.base::global-table)
    ()
  "把对话区版面每一行的属性倒到文件里（诊断代码卡用）。"
  (let ((path (chat-write-layout-dump eikonal.clim:*application-frame*)))
    (if path
        (eikonal.esclados.minibuffer:display-message "已写到 ~a" path)
        (eikonal.esclados.minibuffer:display-message "当前没有对话区"))))
