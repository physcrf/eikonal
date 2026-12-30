;;; 聊天状态栏的渲染/动画/刷新（GB1：从 CHAT-STATUS.LISP 拆出）。
(cl:in-package #:eikonal.editor.chat)

(defparameter +chat-status-action-icon-size+
  (max 11 (round (* 18 *ui-scale*)))
  "状态行里可点图标（发送 ↑ / 回到底部 ↓）的方框边长。")

(defparameter +chat-status-action-icon-gap+
  (max 3 (round (* 5 *ui-scale*)))
  "状态文字与发送图标之间的缝。")

(defparameter +chat-status-action-icon-pad+
  (max 4 (round (* 6 *ui-scale*)))
  "回到底部图标离页区右缘的距离。")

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
      (mod (floor elapsed eikonal.editor.chat:+chat-whale-frame-duration+) eikonal.editor.chat:+chat-whale-loop-frames+)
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
         (animation (eikonal.editor.chat:chat-whale-animation ink))
         (record (eikonal.clim:with-output-to-output-record
                     (pane 'chat-status-whale-icon-record nil :x x :y y)
                   (eikonal.clim:with-drawing-options (pane :ink ink)
                     (unless (and animation
                                  (eikonal.editor.chat:chat-draw-whale-apng
                                   pane x y eikonal.editor.chat:+chat-icon-box+
                                   animation frame-index))
                       (eikonal.editor.chat:chat-draw-whale-frame pane x y eikonal.editor.chat:+chat-icon-box+
                                              frame-index))))))
    (eikonal.clim:stream-add-output-record pane record)
    record))

(defun chat-status-whale-y (pane)
  "Running whale's top y: center its box on the status text's line box.

状态文字用 PANE 的 text style（界面档一般比正文字号小），而状态窗格的高度按正文字号
算；按窗格高度居中时，鲸鱼和文字会在不同主题字体下相对漂移。用文字自己的 ascent /
descent 和当前 stream cursor y 居中，字号、字体、窗格留白变化都跟着文字走。
"
  (let* ((box eikonal.editor.chat:+chat-icon-box+)
         (drop eikonal.editor.chat:+chat-status-whale-drop+)
         (style (eikonal.clim:pane-text-style pane))
         (ascent (with-noted-errors ()
                   (eikonal.clim:text-style-ascent style pane)))
         (descent (with-noted-errors ()
                    (eikonal.clim:text-style-descent style pane)))
         (cursor-y (nth-value 1 (eikonal.clim:stream-cursor-position pane)))
         (line-height (and ascent descent (+ ascent descent))))
    (if (and line-height cursor-y)
        (round (+ cursor-y (/ (- line-height box) 2) drop))
        (round (+ (/ (- (eikonal.clim:bounding-rectangle-height pane) box)
                     2)
                  drop)))))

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
         (status (and session (eikonal.editor.chat:chat-status-text session)))
         (hint-p (or (null status) (zerop (length status))))
         (status (if hint-p eikonal.editor.chat:+chat-status-hint+ status))
         (running (and session (eq (eikonal.chat:chat-session-state session) :running)
                       (not (eikonal.chat:chat-session-interrupt-requested-p session))))
         (stats-p (and session (not running) (not hint-p)))
         (page (with-noted-errors ()
                 (eikonal.clim.extensions:stream-line-width pane)))
         (right (with-noted-errors () (eikonal.clim:stream-text-margin pane)))
         (left (and page right (- right page)))
         ;; 跑着时整块（鲸鱼 + 字）对齐到对话区正文的左沿（+CHAT-TRANSCRIPT-SIDE-MARGIN+）：
         ;; 状态窗格自己的页区左沿只有 5 像素，不对齐的话鲸鱼会比上面的正文探出 11 像素。
         ;; 用户 2026-10-20 连着要「字右移一点」「鲸鱼尾巴也一起」「多移动一点」，最后
         ;; 就落到正文那一列 —— 和折叠行的「[图标] 标题」同一条左沿。
         (run-indent (if (and running left)
                         (max 0 (- eikonal.editor.chat:+chat-transcript-side-margin+ left))
                         0))
         (icon-gap eikonal.editor.chat:+chat-status-icon-gap+)
         (text-offset (if running (+ run-indent eikonal.editor.chat:+chat-icon-box+ icon-gap) 0))
         (text (if running (or status "")
                   (format nil " ~a" (or status ""))))
         (context (and session (eikonal.chat:chat-session-turn-context session)))
         (context-tone (and stats-p context
                            (cond ((eikonal.editor.chat:chat-context-urgent-p context)
                                   :urgent)
                                  ((eikonal.editor.chat:chat-context-warning-p context)
                                   :warning))))
         (context-span
           (and context-tone
                (multiple-value-bind (start end)
                    (eikonal.editor.chat:chat-status-context-span text)
                  (and start (list start end)))))
         ;; 统计行那一档字号按**这一帧的页区宽度**挑（见 CHAT-STATUS-STATS-STYLE）：
         ;; 面板铺满整幅时是 22pt，编辑区开着、面板 560 时退到 16/14，不会折行被裁。
         (stats-style (and stats-p
                           (eikonal.editor.chat:chat-status-stats-style pane text page)))
         (text-x (and left (+ left text-offset))))
    ;; 没有 DeepSeek 凭据时输入框被配置提示替换；这一行原来的「Enter 发送」提示
    ;; 会与状态相反，空着即可。已有回合统计仍保留（下面照常画）。
    (when (and hint-p
               (not (chat-input-usable-p frame)))
      (setf (chat-status-button-region pane) nil
            (chat-status-send-region pane) nil
            (chat-status-whale-record pane) nil)
      (return-from display-chat-status nil))
    (setf (chat-status-button-region pane) nil
          (chat-status-send-region pane) nil)
    ;; 鲸鱼单独挂一条记录（动画那一拍要删它重画，见 ANIMATE-CHAT-STATUS-WHALE）；不跑
    ;; 回合时把这格清掉，动画那一拍据此知道没有可推进的东西。
    (if (and running left)
        (setf (chat-status-whale-record pane)
              (chat-draw-status-whale-record
               pane (+ left run-indent)
               (chat-status-whale-y pane)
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
            (if context-span
                ;; 上下文分级：只把「上下文N%」那一段换成警告黄/错误红；其余统计仍是
                ;; 正文色，着色段前后照原字符串续画，不另算字宽/不重排。
                (let ((start (first context-span))
                      (end (second context-span)))
                  (format pane "~a" (subseq text 0 start))
                  (eikonal.clim:with-drawing-options
                      (pane :ink (if (eq context-tone :urgent)
                                     (eikonal.rich-text:content-face-ink
                                      :error eikonal.clim:+red+)
                                     (chat-warning-ink)))
                    (format pane "~a" (subseq text start end)))
                  (format pane "~a" (subseq text end)))
                (format pane "~a" text)))
          (format pane "~a" text)))
    ;; 发送按钮：线稿 ↑（原来是一个字符，字形大小/粗细跟着字体走，和状态栏其它线稿
    ;; 图标对不上）。位置仍按已量好的文字宽算 —— 不要问 STREAM-CURSOR-POSITION，
    ;; 显示函数在记录流里跑，那个 getter 给的是底层流的游标（≈ 页区左沿 5）。
    (unless (or (eikonal.editor.chat:chat-transcript-scrolled-up-p frame) running stats-p)
      (let* ((size +chat-status-action-icon-size+)
             (text-width (if text-x
                             (or (with-noted-errors ()
                                   (eikonal.clim:stream-string-width pane text))
                                 0)
                             0))
             (x (and text-x (+ text-x text-width
                               +chat-status-action-icon-gap+)))
             (pane-height (or (with-noted-errors ()
                                (round (eikonal.clim:bounding-rectangle-height
                                        pane)))
                              0))
             (y (max 0 (round (- pane-height size) 2))))
        (when (and x (plusp size) (plusp pane-height))
          (draw-ui-icon pane :send x y size
                        :ink (eikonal.rich-text:content-face-ink
                              :link eikonal.clim:+blue+))
          (setf (chat-status-send-region pane)
                (list x (+ x size))))))
    ;; 回到底部：右侧线稿 ↓，命中区仍是横向区间（点它和以前一样滚回底部）。
    (when (eikonal.editor.chat:chat-transcript-scrolled-up-p frame)
      (let* ((size +chat-status-action-icon-size+)
             (text-width (or (with-noted-errors ()
                              (eikonal.clim:stream-string-width pane text))
                             0))
             (x (and page right
                     (- right +chat-status-action-icon-pad+ size)))
             (pane-height (or (with-noted-errors ()
                                (round (eikonal.clim:bounding-rectangle-height
                                        pane)))
                              0))
             (y (max 0 (round (- pane-height size) 2))))
        (when (and x
                   (>= x (+ left text-offset text-width))
                   (plusp pane-height))
          (draw-ui-icon pane :arrow-down x y size
                        :ink (eikonal.rich-text:content-face-ink
                              :shadow eikonal.clim:+gray+))
          (setf (chat-status-button-region pane) (list x (+ x size))))))
    ;; 悬停：鼠标停在哪颗可点的箭头上，就给它描一圈。画在文字之后，只描边不填底，
    ;; 不会盖住字形；区域是这一帧刚算出来的，所以鼠标一动、重画一次就跟着走。
    (when (or (chat-status-hover-p pane) (chat-status-pressed-p pane))
      (chat-status-draw-hover-ring
       pane (or (and (eikonal.editor.chat:chat-transcript-scrolled-up-p frame)
                     (chat-status-button-region pane))
                (chat-status-send-region pane))))))

(defun chat-status-draw-hover-ring (pane region)
  "在可点箭头周围描一圈圆角悬停环（X1/X2 来自 REGION，纵向按行框中线）。"
  (when (and region (< (first region) (second region)))
    (let* ((height (or (with-noted-errors ()
                         (round (eikonal.clim:bounding-rectangle-height pane)))
                       0))
           (half (max 6 (round (* *ui-font-size* 0.8))))
           (y (floor height 2))
           (pad (round (* 4 *ui-scale*)))
           (x1 (- (first region) pad))
           (x2 (+ (second region) pad))
           (y1 (- y half))
           (y2 (+ y half))
           ;; **半径必须放得下**：DRAW-ROUNDED-RECTANGLE* 在 2×RADIUS 比边还长时
           ;; 会退回 DRAW-RECTANGLE*，而那个的 FILLED 默认是 T —— 传圆角结果画成
           ;; 一个实心方块（2026-11-29 实测：箭头旁边的悬停环变成蓝块）。这里按
           ;; 实际宽高夹一下，方框再小也是圆角描边。
           (radius (max 2 (min half
                                (floor (- x2 x1) 2)
                                (floor (- y2 y1) 2)))))
      (when (and (> (- x2 x1) 4) (> (- y2 y1) 4))
        (eikonal.clim:with-drawing-options
            (pane :ink (or (with-noted-errors ()
                             (eikonal.theme:face-ink :link :foreground nil))
                           eikonal.clim:+blue+)
                  ;; 按下态用 2 px 环，和悬停区分开（两个箭头都只有十来像素宽，
                  ;; 填充一圈底色会盖住字形，加粗描边最稳）。
                  :line-thickness (if (chat-status-pressed-p pane) 2 1))
          (eikonal.clim.extensions:draw-rounded-rectangle*
           pane x1 y1 x2 y2 :radius radius :filled nil))))))

(defmethod eikonal.clim:handle-event ((pane eikonal.editor.chat:chat-status-pane)
                                      (event eikonal.clim:pointer-motion-event))
  "悬停提示：指针进/出可点箭头的横向区间时，只重画这一行。

箭头只有 10 来像素宽，没有悬停反馈时用户不知道它能点（`↑` 发送 / `↓` 回到底部）。
状态变化才重画，移动过程中不刷帧。"
  (let* ((x (eikonal.clim:pointer-event-x event))
         (send (chat-status-send-region pane))
         (button (chat-status-button-region pane))
         (inside (or (and send (<= (first send) x (second send)))
                     (and button (<= (first button) x (second button))))))
    (unless (eq inside (chat-status-hover-p pane))
      (setf (chat-status-hover-p pane) inside)
      (eikonal.clim:redisplay-frame-pane
         (eikonal.clim:pane-frame pane) pane :force-p t))
    t))

(defun chat-status-pane-height (pane)
  "状态行现在多高（像素）；量不出来给 NIL。布局一变它就变，见 REFRESH-CHAT-STATUS。"
  (and pane
       (with-noted-errors () (round (eikonal.clim:bounding-rectangle-height pane)))))

(defun refresh-chat-status (frame)
  "让底下那行状态重画一次（回合跑着时每 0.25 秒调一次，见 START-CHAT-CLOCK）。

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
      (eikonal.editor.chat:with-chat-pane-lock (frame)
        (let ((before (chat-status-pane-height pane)))
          (eikonal.clim:redisplay-frame-pane frame pane :force-p t)
          (unless (eql before (chat-status-pane-height pane))
            (eikonal.editor.chat:refresh-chat-transcript frame))))
      ;; 任务/待办一变，对话区上方那条「当前任务」卡片跟着换（见 CHAT-TASK-HEADER.LISP）。
      (with-noted-errors () (chat-task-header-sync frame))))
    ;; 清单若正开着，底部会话概览也跟着运行状态/消息数变化刷新；清单没开时是空操作。
    (when (fboundp 'chats-detail-tick)
      (with-noted-errors () (funcall 'chats-detail-tick frame)))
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
          (eikonal.editor.chat:with-chat-pane-lock (frame)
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

(defmethod eikonal.clim:handle-event ((pane eikonal.editor.chat:chat-status-pane)
                                      (event eikonal.clim:pointer-button-press-event))
  "点状态行右端的 `↑` 发送 / `↓` 回到底部。

只有最近一帧真画了箭头、而且点在箭头的横向区间里才算；状态行其余地方照旧什么都不做。
`↑` 执行和回车同一个 COM-CHAT-SEND。
"
  (let ((x (eikonal.clim:pointer-event-x event))
        (y (eikonal.clim:pointer-event-y event))
        (send (chat-status-send-region pane))
        (region (chat-status-button-region pane)))
    (flet ((press ()
             (setf (chat-status-pressed-p pane) t)
             (eikonal.clim:redisplay-frame-pane
                (eikonal.clim:pane-frame pane) pane :force-p t)))
      (when (and send
                 (<= (first send) x (second send))
                 (<= 0 y (eikonal.clim:bounding-rectangle-height pane)))
        (press)
        (let ((frame (eikonal.clim:pane-frame pane)))
          (eikonal.clim:execute-frame-command frame
                                              '(eikonal.editor.chat:com-chat-send))
          (return-from eikonal.clim:handle-event nil)))
      (when (and region
                 (<= (first region) x (second region))
                 (<= 0 y (eikonal.clim:bounding-rectangle-height pane)))
        (press)
        (eikonal.editor.chat:chat-scroll-transcript-to-bottom (eikonal.clim:pane-frame pane))
        (refresh-chat-status (eikonal.clim:pane-frame pane))))))

(defmethod eikonal.clim:handle-event
    ((pane eikonal.editor.chat:chat-status-pane) (event eikonal.clim:pointer-button-release-event))
  "松开可点箭头：去掉按下态，重画这一行。"
  (when (chat-status-pressed-p pane)
    (setf (chat-status-pressed-p pane) nil)
    (eikonal.clim:redisplay-frame-pane
       (eikonal.clim:pane-frame pane) pane :force-p t))
  t)

(defun queue-chat-refresh (frame &key full)
  "请 frame 线程把面板与底下那行状态各重画一次。

**回合线程只能用这条**：`REDISPLAY-FRAME-PANE` 得跑在 frame 线程上（它要碰窗口系统与
输出记录）；跨线程直接调就会和命令循环那次撞上 —— 面板整段重放，两个线程各画一份，屏上
内容成倍（见 REFRESH-CHAT-TRANSCRIPT 里实测的数字）。
`EXECUTE-FRAME-COMMAND` 跨线程是排队，由命令循环接走（同 NOTE-CHAT-MESSAGE-LIVE）。

FULL 为真时排**整段重放**那条（COM-CHAT-REFRESH-ALL）；缺省排能增量续画尾巴的那条
（COM-CHAT-REFRESH，见 REFRESH-CHAT-TRANSCRIPT-LIVE）。"
  (eikonal.clim:execute-frame-command frame
                                       (if full
                                           '(com-chat-refresh-all)
                                           '(com-chat-refresh)))
  (eikonal.clim:execute-frame-command frame '(com-chat-refresh-status))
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
     (with-noted-errors () (queue-chat-refresh context :full t)))))

(defparameter +chat-clock-interval+ 0.25
  "那一拍里「字」多久走一格（秒）。

0.5 → 0.25：底下那行「跑了多久」只要跟得上眼睛，所以状态行与鲸鱼之外的东西不用每拍都碰。
**实时正文不按这一拍走**：那口钟每醒一次就看一眼会话上的实时槽（见
+CHAT-WHALE-CLOCK-INTERVAL+），长度变了就排一次重画，真正画不画由
REFRESH-LIVE-REASONING 的 60ms 限流裁定。状态行仍然每 0.25 秒刷一次。")

(defparameter +chat-whale-clock-interval+ eikonal.editor.chat:+chat-whale-frame-duration+
  "鲸鱼那一拍（秒）：与 +CHAT-WHALE-FRAME-DURATION+ 同一个数（20 fps，照 dsh web 的 APNG）。

那口钟按这个间隔醒：每一拍推一帧鲸鱼、看一眼实时槽；每 5 拍（0.25 秒）才刷一次状态行。
鲸鱼那一帧只删/画一条输出记录，重放的是一块 26×26 的小矩形（见
ANIMATE-CHAT-STATUS-WHALE）；实时槽只在长度变了的那一拍排重画。")

(defun queue-chat-live-refresh (frame)
  "排一次实时正文重画；**已经有一次排队就不再排**。

那口钟每 50ms 就可能看到实时槽变长。每条都排 `COM-CHAT-REFRESH-LIVE` 的话，frame
线程忙不过来时命令越积越多，实时内容反而迟迟上不了屏 —— 已经排过一条就不再排。

**用独立的 `FRAME-CHAT-LIVE-REFRESH-QUEUED`**，不能和 NOTE-CHAT-MESSAGE-LIVE 的
`FRAME-CHAT-REFRESH-QUEUED` 共用：实时窗格只重画自己那四行，不刷新转录区；共用的话
一条落盘消息会误以为「已经排了刷新」而不排队，实时窗格画完又把标记清掉，那条消息的
行就要等到下一条消息才出现（用户 2026-11-26 报「要等一会才显示所有动作」）。"
  (let ((first
          (eikonal.clim.sys:with-lock-held ((frame-chat-ui-lock frame))
            (unless (frame-chat-live-refresh-queued frame)
              (setf (frame-chat-live-refresh-queued frame) t)
              t))))
    (when first
      (eikonal.clim:execute-frame-command frame '(com-chat-refresh-live)))))

(eikonal.chat:chat-register-live-updated-hook
 (lambda (session kind)
   (declare (ignore kind))
   ;; 实时分片一到就排重画，别等那口 50ms 的钟（它可能正被长会话的重排拖住）。
   (let ((frame (eikonal.clim.sys:with-lock-held (eikonal.editor.chat:*chat-registry-lock*)
                  (gethash session eikonal.editor.chat:*chat-session-frames*))))
     (when (and frame (typep frame 'eikonal)
                (eq (frame-chat-session frame) session)
                ;; 人正在编辑/移光标时不再每片排一条 frame 命令：50ms 那口钟还在，
                ;; 它会照常看到长度变化并走 REFRESH-CHAT-LIVE 的让路/补拍。
                ;; 不挡掉的话，快模型每秒几百片就能往 frame 线程塞几百条短命令。
                (not (chat-caret-busy-p frame)))
       (queue-chat-live-refresh frame)))))

(defun start-chat-clock (frame session)
  "回合跑着的时候，让底下那行状态自己走、鲸鱼逐帧游，并盯着实时思考框。

模型想事儿时可能几十秒不吐一个字，没有这一拍那行时间就冻在开始那一刻；实时正文（思考
与回答）也靠这一拍搬上屏幕：**每一拍**核对一次实时槽的长度，变了就排一次重画（每
+CHAT-WHALE-CLOCK-INTERVAL+ 一拍，见 REFRESH-LIVE-REASONING 的 60ms 限流）。状态行与
用量仍按 +CHAT-CLOCK-INTERVAL+ 刷。回合结束（状态不再是 :RUNNING）或窗口关掉就自己停，
并补最后一拍 —— 用量与总时间到那时才定下来。

用户正在打字/移光标/滚动时，鲸鱼帧和状态行计时先让路（`CHAT-CARET-BUSY-P`），
实时槽长度仍每一拍核对，安静 0.4 秒后恢复；这样编辑区不会和 20fps 动画抢 frame 线程。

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
                      ;; 这一拍里每件事都可能碰到正在关 / 正被替换的 frame：任何一处抛出去，
                      ;; RUN.LISP 的 debugger hook 都会 `uiop:quit` —— 整个编辑器跟着消失
                      ;; （2026-12-11 两次「回合进行中退出」就是这种形态：窗口在模型思考时
                      ;; 没了，事后只剩聊天里一条「上一次回合被打断」）。这口钟是装饰性的，
                      ;; 坏了顶多状态行不跳：同一处只记一次，然后接着跑。
                      (with-noted-errors ()
                        ;; 人正在打字/移光标/滚动时，鲸鱼动画和状态行计时都先让路：
                        ;; 20fps 的鲸鱼每帧都要重画并 present，抢的是同一个 frame 线程和
                        ;; 同一扇窗口。安静 0.4 秒后自然恢复；状态行下一次刷新会补上时间。
                        (let ((busy (chat-caret-busy-p frame)))
                          (unless busy
                            ;; 鲸鱼每一拍都推一帧；只有 frame 线程能碰输出记录，所以排成命令。
                            (eikonal.clim:execute-frame-command
                              frame '(com-chat-animate-whale)))
                          ;; 实时正文**每一拍都看**：流式分片只追加，长度变了就是有新字。
                          ;; 重画本身由 REFRESH-LIVE-REASONING 按 +CHAT-LIVE-REFRESH-INTERVAL+
                          ;; 限流，所以这里排得勤只会让字更连贯，不会把 frame 线程压满。
                          (let* ((reasoning-start
                                   (eikonal.chat:chat-session-live-reasoning-start
                                    session))
                                 ;; 只读长度：整串在长思考里每片复制一次就是 O(n²)
                                 ;; （见 CHAT 的 EVENT-LOG 实时投影）。
                                 (reasoning-length
                                   (eikonal.chat:chat-session-live-reasoning-length
                                    session))
                                 (answer-length
                                   (eikonal.chat:chat-session-live-answer-length
                                    session))
                                 ;; 第四个元素只在提示阈值到达后才出现；它每秒变一次，
                                 ;; 让「模型已 N 秒无新输出」在停顿时也跟着走。
                                 (silence
                                   (and (or (plusp reasoning-length)
                                            (plusp answer-length))
                                        (null (eikonal.chat:chat-session-waiting-tool
                                               session))
                                        (not (eikonal.chat:chat-session-awaiting-user-p
                                              session))
                                        (chat-live-silence-tick session)))
                                 (live (list
                                        reasoning-length
                                        answer-length
                                        reasoning-start
                                        silence))
                                 (old (frame-chat-live-reasoning-seen frame)))
                            (unless (equal live old)
                              (setf (frame-chat-live-reasoning-seen frame) live)
                              (queue-chat-live-refresh frame)
                              ;; 实时思考一开始/一结束，转录末尾要加/去掉那条带实时计时的
                              ;; “思考”占位行；内容每来一片由思考框自己滚，这里不整段重排。
                              (when (not (equal (and old (third old)) reasoning-start))
                                (eikonal.clim:execute-frame-command
                                 frame '(com-chat-refresh)))))
                          (when (and (not busy)
                                     (zerop (mod tick status-every)))
                            (eikonal.clim:execute-frame-command
                              frame '(com-chat-refresh-status))))))
             ;; 只让当前代次补最后一拍，避免旧线程覆盖新回合的状态。
             (when (eq token (frame-chat-clock-token frame))
               (with-noted-errors ()
                 (eikonal.clim:execute-frame-command frame '(com-chat-refresh-status))
                 (setf (frame-chat-live-reasoning-seen frame) nil
                       (frame-chat-clock-thread frame) nil))))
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
  "诊断输出放在哪：临时诊断目录下的 `chat-layout-dump.txt'。"
  (merge-pathnames "chat-layout-dump.txt"
                   (eikonal.chat:chat-diagnostic-directory)))

(defun chat-write-layout-dump (frame)
  "把对话区版面每一行（y / x / 宽 / 消息 / 种类 / 文本）和**屏幕那一侧**倒进一个文件。

排查「代码卡把整条消息都框住了」这类问题用：绘制层是拿「一行第一个盒的节点属性」认
代码卡的，光看代码猜不出来，得看那一行到底是什么属性（用户 2026-11-03 要的）。

X 与行宽一起倒（2026-12-11）：用户气泡的矩形和它的文字取的是版面里同一组盒。**但版面
的 x 和屏幕的 x 是两件事** —— 「用户气泡文字跑到最左」查到最后，版面里三条 user 消息
分别是 x=643/932/972、右沿都是 1076，气泡矩形也从同一组盒算，可用户看屏幕就是文字在
左边。只照版面的 dump 永远看不见这件事，所以末尾再倒一节**已经录下来的** `DRAW-TEXT`
记录（x / y / 前 20 字符）：屏幕上那份在哪个 x，和版面一比就知道错位发生在哪一层。

`DRAW-TEXT-OUTPUT-RECORD` 是 `eikonal.clim.internals` 的东西，没有外套 API；诊断沿用
platform.lisp 的先例按类名字符串认，摘文字用 SLOT-VALUE（没有访问器）。"
  (let* ((pane (and (typep frame 'eikonal) (frame-chat-transcript-surface-pane frame)))
         (session (and pane (eikonal.editor.surface:document-surface-session pane)))
         (document (and session (base:session-document session)))
         (layout (and pane (eikonal.editor.surface:document-surface-layout pane)))
         (path (chat-dump-layout-file)))
    (unless (and pane document layout)
      (return-from chat-write-layout-dump nil))
    (flet ((write-painted-text (out)
             (let ((rows '()))
               (labels ((walk (record)
                          (when (string= "DRAW-TEXT-OUTPUT-RECORD"
                                         (with-noted-errors ()
                                           (string (class-name (class-of record)))))
                            (multiple-value-bind (x y)
                                (with-noted-errors ()
                                  (eikonal.clim:output-record-position record))
                              (let ((text (with-noted-errors ()
                                            (slot-value record
                                                        'eikonal.clim.internals::string))))
                                (when (and x y (stringp text))
                                  (push (list (round x) (round y)
                                              (substitute #\Space #\Newline
                                                          (subseq text 0 (min 20 (length text)))))
                                        rows)))))
                          (dolist (child
                                   (with-noted-errors ()
                                     (coerce (eikonal.clim:output-record-children record)
                                             'list)))
                            (walk child))))
                 (walk (with-noted-errors () (eikonal.clim:stream-output-history pane))))
               (format out "~%屏幕上录下的文字 (x y |前 20 字符|) ~a 条~%" (length rows))
               (dolist (row (sort rows #'< :key #'second))
                 (format out "x=~8,2f y=~8,2f |~a|~%"
                         (first row) (second row) (third row))))))
      (ensure-directories-exist path)
      (with-open-file (out path :direction :output :if-exists :supersede
                                :if-does-not-exist :create
                                :external-format :utf-8)
        (let ((state (base:session-view-state session)))
          (format out "光标 ~a  mark ~a  选区 ~a~%"
                  (base:view-state-caret state)
                  (eikonal.editor.surface:document-surface-mark pane)
                  (base:view-state-selection state)))
        (format out "窗格宽 ~a，滚动 ~a，行数 ~a~%"
                (eikonal.editor.surface:document-surface-wrap-width pane)
                (with-noted-errors ()
                  (base:view-state-scroll
                   (base:session-view-state session)))
                (length (eikonal.typesetting:layout-lines layout)))
        (loop for line across (eikonal.typesetting:layout-lines layout)
              for attributes = (eikonal.editor.chat:chat-presentation-line-attributes document line)
              for node = (eikonal.editor.chat:chat-presentation-line-node document line)
              for text = (and node (doc:node-plain-text node))
              do (format out
                         "y=~8,2f h=~6,2f x=~8,2f w=~7,2f msg=~a kind=~a code=~a first=~a |~a|~%"
                         (eikonal.typesetting:line-box-y line)
                         (eikonal.typesetting:box-height line)
                         (eikonal.typesetting:box-x line)
                         (eikonal.typesetting:box-width line)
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
                        (eikonal.editor.chat:chat-presentation-code-groups document layout)))
        (write-painted-text out)))
    path))

(eikonal.editor.base:define-user-command (chat-dump-layout
                                          :name "Dump chat layout to a file"
                                          :command-table global-table)
    ()
  "把对话区版面每一行的属性倒到文件里（诊断代码卡用）。"
  (let ((path (chat-write-layout-dump eikonal.clim:*application-frame*)))
    (if path
        (eikonal.clim.esa.minibuffer:display-message "已写到 ~a" path)
        (eikonal.clim.esa.minibuffer:display-message "当前没有对话区"))))
