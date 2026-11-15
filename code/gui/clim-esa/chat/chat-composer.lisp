;;; 聊天 rack、composer 卡片与输入框的重绘。
;;; 对话 surface 见 CHAT-TRANSCRIPT-FOLLOW.LISP。
(cl:in-package #:eikonal.editor.base)

(defun make-chat-rack (frame)
  "把聊天面板搭出来：缓冲区窗格在上、状态行与输入框在下，竖着摞在一个 rack 里。

输入框那个缓冲区在这里造、模式在这里设，输入框本身是一块独立的 document surface
（有自己的 session）。它不是 frame 的编辑窗格，所以 FRAME:BUFFERS 与 FRAME:WINDOWS
都要把它滤掉（见 GUI.LISP），否则面板底下那块会变成一个标签页。
"
  (let* ((status (eikonal.clim:make-pane 'chat-status-pane))
         (dock (make-chat-dock-pane))
         (input (make-chat-input-pane))
         (buffer (prepare-chat-input-buffer (make-new-buffer frame "*chat*")))
         ;; 宽要 min = max = 指定的宽：只写 :WIDTH 的话这一侧就成了「剩下多少给我多少」，
         ;; 分区之后文本区那块 rack 会被换成一个没有宽度提示的新 rack，布局引擎于是把
         ;; 多出来的空间全塞给面板（实测收成一块之后：面板 981、文本只剩 583）。
         ;;
         ;; **编辑区藏起来时面板铺满整幅**（EDITOR-VISIBLE-P，开窗默认就是藏）：宽度跟着
         ;; 定，否则面板只占左边 560、右边空一大块（见 SET-EDITOR-VISIBLE）。
         (width (cond ((not (frame-chat-visible-p frame)) 0)
                      ((frame-editor-visible-p frame) *chat-panel-width*)
                      (t *window-width*)))
         (rack (eikonal.clim:make-pane 'vrack-pane
                                       :width width
                                       :max-width width
                                       :min-width width)))
    (setf (frame-chat-rack frame) rack
          (frame-chat-status frame) status
          (frame-chat-dock frame) dock
          (frame-chat-input frame) input
          (frame-chat-input-buffer frame) buffer)
    ;; T8b-2c：输入框是**可编辑的 document surface**（不再是 text-pane + 视图）。
    ;; 模式先设好，session 按它建；占位由 CHAT-INPUT-DISPLAY 画。
    (setf (eikonal.editor.base:document-surface-session input)
          (eikonal.base:make-buffer-document-session
           buffer :mode (eikonal.base:buffer-mode buffer)))
    ;; 对话区只有这一块：surface（没有会话时是空白占位），不再有旧自绘窗格。
    (eikonal.clim:sheet-adopt-child rack (install-chat-transcript-pane frame))
    ;; 状态那行紧贴对话区（scroller）的下缘，**中间不留缝**；上下滑动块也不要。
    (eikonal.clim:sheet-adopt-child rack status)
    ;; 状态行与输入框之间是 dock（目标 / 计划 / 待办）：固定一行，没有内容时写用法提示。
    (eikonal.clim:sheet-adopt-child rack dock)
    ;; dock 下面直接就是输入框；输入框照 dsh web 的 composer 做一张圆角卡片。
    (eikonal.clim:sheet-adopt-child
     rack (eikonal.clim:make-pane
           'chat-composer-pane
           :contents
           (list (eikonal.clim:scrolling
                     (:height (- *chat-input-height* 18) :scroll-bar nil)
                   input))))
    rack))

;;; ---------------------------------------------------------------------------
;;; 画一段对话
;;; ---------------------------------------------------------------------------

(defun chat-session-label (session)
  "这条对话管着哪儿：它的锚点目录（后端就拿它当工作目录）。"
  (let ((anchor (eikonal.chat:chat-session-anchor session)))
    (if anchor
        (namestring anchor)
        "（没有锚点）")))
(defparameter +chat-composer-border-ink+ (eikonal.clim:make-gray-color 0.76)
  "输入框那张卡片的 1 像素边框色（dsh web 的 composer 有一圈很淡的边）。0.86 时在
白底上几乎看不见，0.80 在真窗里仍偏淡（2026-10-17 真窗截图），改成 0.76。")


(defun chat-composer-border-ink ()
  (or (ignore-errors (theme:face-ink :chat-composer-border :foreground nil))
      +chat-composer-border-ink+))

(defparameter +chat-composer-inset+ (round (* 16 *ui-scale*))
  "输入框卡片**左边**离面板左沿的留白（像素）。照 dsh web 的
`--harness-composer-side-clearance: 16px`；2026-10-17 从 8 改成 16。")

(defparameter +chat-composer-right-inset+
    (+ +chat-composer-inset+ +chat-transcript-right-ink-slack+)
  "输入框卡片**右边**离面板右沿的留白（像素）：16 + 8 = 24。

对话区的页区左边距是 16，右边距是 16 + 那份墨外溢余量 8（见
+CHAT-TRANSCRIPT-RIGHT-INK-SLACK+）；卡片原来两边都按 16 缩，于是右边比正文页区
多探出 8 像素 —— 用户 2026-10-19 要「输入框的边界和面板文字的边界对齐」。右边补上
这 8 像素之后，卡片的外沿正好落在正文页区的两条竖边上（左 16、右 24），
卡片里的输入区仍按左右各 1 像素边框内缩。")

(defparameter +chat-composer-inset-y+ (round (* 8 *ui-scale*))
  "输入框卡片离面板上 / 下两沿的留白（像素）。横向 16、竖向 8，竖向把高度还给输入区。")

(defparameter +chat-composer-radius+ (round (* 16 *ui-scale*))
  "输入框卡片的圆角半径（照 dsh web composer 的 `--dsw-radius-lg: 16px`）。")


(defclass chat-composer-pane (eikonal.clim:spacing-pane)
  ()
  (:default-initargs :thickness 9 :background eikonal.clim:+white+)
  (:documentation
   "输入框外面的圆角卡片：左右各留 16 像素、上下各留 8 像素，边框画在留白的内沿
（1 像素线）。横向和纵向分开，所以不用 SPACING-PANE 那个两向相同的 THICKNESS。
用 HANDLE-REPAINT 直接画，而不是在 display-function 里 DRAW-RECTANGLE* ——
后者 2026-10-17 在状态行上实测会让 `C-x e` 的重新布局不生效。"))

(defmethod eikonal.clim:compose-space ((pane chat-composer-pane)
                                       &key (width 100) (height 100))
  "输入框那张卡片的高度**永远是 `*CHAT-INPUT-HEIGHT*`**，不跟着 vrack 多分到的高度走。

SPACING-PANE 默认把孩子的空间要求照抄上来，而孩子是 scroller —— scroller 的
`max-height` 永远是 `+FILL+`（见 CLIM 的 `compose-space`），于是窗口一拉高，vrack
把多出来的高度按 `(max - 当前)` 分给**所有**还能长的孩子：对话区该长（它本来就该
跟着窗口长），可输入框也跟着长。用户 2026-10-19 报「输入框的高度随着窗口拉伸而变化」
就是这条。

这里只把**高度**钉死；宽度的 min/max 仍照 SPACING-PANE 算（vrack 会按面板宽把卡片
撑满，孩子 scroller 的宽度要求里还带着输入区的折行信息）。卡片的 `ALLOCATE-SPACE`
随后把子 scroller 的高度算成 `高 - 18`，与 `MAKE-CHAT-RACK` 里给的
`(- *CHAT-INPUT-HEIGHT* 18)` 对得上。"
  (declare (ignore width height))
  (let* ((child (first (eikonal.clim:sheet-children pane)))
         (sr (and child (eikonal.clim:compose-space child)))
         (extra (+ +chat-composer-inset+ +chat-composer-right-inset+ 2)))
    (if sr
        (eikonal.clim:make-space-requirement
         :width (+ (eikonal.clim:space-requirement-width sr) extra)
         :min-width (+ (eikonal.clim:space-requirement-min-width sr) extra)
         :max-width (eikonal.clim:space-requirement-max-width sr)
         :height *chat-input-height*
         :min-height *chat-input-height*
         :max-height *chat-input-height*)
        (eikonal.clim:make-space-requirement
         :width extra :min-width extra :max-width eikonal.clim:+fill+
         :height *chat-input-height*
         :min-height *chat-input-height*
         :max-height *chat-input-height*))))

(defmethod eikonal.clim:allocate-space ((pane chat-composer-pane) width height)
  (let* ((child (first (eikonal.clim:sheet-children pane)))
         (left (1+ +chat-composer-inset+))
         (right (1+ +chat-composer-right-inset+)))
    (eikonal.clim:resize-sheet child
                               (- width left right)
                               (- height (* 2 (1+ +chat-composer-inset-y+))))
    (eikonal.clim:move-sheet child
                             left
                             (1+ +chat-composer-inset-y+)))
  ;; 布局落定后**再排一次重绘**：发完一轮时状态行 / 输入框的行高会变一点点，composer
  ;; 在布局**中途**按当时的矩形画一次边框，随后输入窗格又把自己的第一行清掉，边框（尤其
  ;; 是上沿与上圆角）就停在了中间位置。这里不比较新旧尺寸 —— composer 也可能只是被**挪**
  ;; 了一像素（状态行高度变了），尺寸没变；那种情况同样要重画（2026-10-19 实测：不排这
  ;; 一次，上沿在发出去之后整条不见）。
  (when (and (plusp width) (plusp height))
    ;; 同上：DISPATCH-REPAINT 对非镜像 pane 不生效，必须走 REDISPLAY-FRAME-PANE。
    (let ((frame (ignore-errors (eikonal.clim:pane-frame pane))))
      (when frame
        (ignore-errors (eikonal.clim:redisplay-frame-pane frame pane :force-p t))))))

(defun chat-sheet-x-at-device-x (pane device-x)
  "设备坐标 DEVICE-X 换成 PANE 的窗格坐标。"
  (nth-value 0
             (eikonal.clim:untransform-position
              (eikonal.clim:sheet-native-transformation pane) device-x 0)))

(defun chat-sheet-y-at-device-y (pane device-y)
  "设备坐标 DEVICE-Y 换成 PANE 的窗格坐标。"
  (nth-value 1
             (eikonal.clim:untransform-position
              (eikonal.clim:sheet-native-transformation pane) 0 device-y)))

(defun chat-composer-ring-device-rect (pane)
  "卡片外沿 / 内沿的**设备像素**矩形：8 个值。

    OUTER-L OUTER-T OUTER-R OUTER-B INNER-L INNER-T INNER-R INNER-B

内沿按 **composer 自己的矩形 + 固定留白**算：子窗格在 ALLOCATE-SPACE 里放在
`(1+ INSET, 1+ INSET-Y)`，宽高各减两倍，所以子窗格的四边到 composer 边沿正好差
`INSET+1`。外沿再由它推出来：左 / 右 / 下各外扩一像素；上沿外扩**两像素**，其中一像素
是灰边、另一像素是白圈上方的空白（让开空输入框第一行的反白光标块），所以白圈上边取
`TOP - 1`（`TOP` 是子窗格的上边）。

**不能拿输入 viewport 的变换来定位**：发完一轮面板重排时 viewport 会在 691 与 692 之间
抖一下，按它算出来的上沿也跟着跳一行 —— 跳到 690 就正好落进光标块清掉的那一行，上沿整条
不见（用户 2026-10-19 报「输入框四个角没了」时上沿也一起消失）。composer 的矩形由布局
给定、留白是常数，内沿因此不随 viewport 的分数坐标抖。
"
  (let* ((width (eikonal.clim:bounding-rectangle-width
                 (eikonal.clim:sheet-region pane)))
         (height (eikonal.clim:bounding-rectangle-height
                  (eikonal.clim:sheet-region pane))))
    (when (and (plusp width) (plusp height))
      (multiple-value-bind (px py)
          (eikonal.clim:transform-position
           (eikonal.clim:sheet-native-transformation pane) 0 0)
        (let ((left (round (+ px 1 +chat-composer-inset+)))
              (top (round (+ py 1 +chat-composer-inset-y+)))
              (right (round (- (+ px width) 1 +chat-composer-right-inset+)))
              (bottom (round (- (+ py height) 1 +chat-composer-inset-y+))))
          ;; 返回的是**外沿**与**白圈的内沿**（外沿各缩一像素）：白圈上边的上面还要留
          ;; 一像素空白（`TOP - 1`），让开输入框第一行的反白光标块，所以白圈上边取
          ;; `TOP - 1` 而不是子窗格的 `TOP`。灰边因此正好一像素，不会被画成两像素。
          (values (- left 1) (- top 2) (+ right 1) (+ bottom 1)
                  left (1- top) right bottom))))))

(defun chat-fill-device-rect (pane x1 y1 x2 y2)
  "在 PANE 上填一个**设备像素**矩形（半开区间：X1..X2、Y1..Y2）。
设备坐标先按 PANE 的变换换成窗格坐标，宽度 / 高度仍然正好是整数个像素。"
  (eikonal.clim:draw-rectangle*
   pane
   (chat-sheet-x-at-device-x pane x1)
   (chat-sheet-y-at-device-y pane y1)
   (chat-sheet-x-at-device-x pane x2)
   (chat-sheet-y-at-device-y pane y2)
   :filled t
   :ink (chat-composer-border-ink)))

(defun chat-draw-composer-corner-ring
    (pane center-x center-y step-x step-y radius &key exclude)
  "补画卡片圆角那一段 1 像素边框（CENTER-X / CENTER-Y 是圆角圆心，STEP-X / STEP-Y 是 ±1）。

**为什么单独补**：边框整体是「外圈填灰、内圈填白」两个圆角矩形，直边是整像素、很干净；
可圆角处那圈灰只有一像素宽，内圈白的抗锯齿会往灰里渗，45° 附近几乎把灰洗成白 —— 用户
2026-10-19 报「输入框的四个角没了」就是它。这里按**设备像素**把外圈那道弧重新用实灰描
一遍：直边不碰，圆角一定是 0.76 的实像素，不受抗锯齿影响。

用整数中点圆（Bresenham）走**一个八分圆**，再 (X,Y) / (Y,X) 各画一次拼成四分之一圆。
每个点只填 1×1 设备像素，弧是 1 像素宽、八连通、不断线；按列或按行单独取都会在 45°
附近漏行（2026-10-19 实测 R=16 时按列取空掉五行，按行列并集又会在切线附近堆成两三像素
厚）。"
  (flet ((plot (dx dy)
           (let ((x (+ center-x (* step-x dx)))
                 (y (+ center-y (* step-y dy))))
             ;; EXCLUDE 是「已经由输入窗格那一遍画过」的设备矩形（输入窗格的矩形）；
             ;; 在 composer 上补画时跳过它，免得弧压到输入框里的文字上。
             (unless (and exclude
                          (<= (first exclude) x) (< x (third exclude))
                          (<= (second exclude) y) (< y (fourth exclude)))
               (chat-fill-device-rect pane x y (1+ x) (1+ y))))))
    (let ((x 0) (y radius) (d (- 1 radius)))
      (loop while (<= x y)
            do (plot x y)
               (plot y x)
               (incf x)
               (if (minusp d)
                   (incf d (+ (* 2 x) 1))
                   (progn (decf y)
                          (incf d (+ (* 2 (- x y)) 1))))))))

(defun chat-composer-corner-radius (outer-l outer-t outer-r outer-b)
  "卡片四个角的半径（整数像素）：正常取 `+CHAT-COMPOSER-RADIUS+`，卡片太窄或太矮时
按尺寸收缩，**永远不退回方角**。

以前半径放不下就退回整条直边，于是同一个卡片上既有圆弧、又有方角。输入的尺寸由布局
决定，窗口极小或缩放很大时确实可能小于两倍半径；这时缩半径仍然是一个圆角卡片。"
  (max 1
       (min +chat-composer-radius+
            (floor (- outer-r outer-l) 2)
            (floor (- outer-b outer-t) 2))))

(defun chat-draw-composer-decoration (pane)
  "把 composer 的边框与阴影画在**子树之后**（装饰层）。

CH1-C：以前边框分两处补 —— composer 的 `HANDLE-REPAINT :AFTER` 画直边与填充圆角，
输入窗格的 `HANDLE-REPAINT :AROUND` 再补四角弧。输入框每打一个字整行重画，补画顺序
就决定「上沿/四角还在不在」，所以总要在某个 repaint 钩子里再加一层。现在合成一个
**装饰 pass**：`REPAINT-SHEET :AFTER` 在 composer 的整棵子树重画完之后调用这里，
只画 1 像素环（四条设备像素直边 + 四个 Bresenham 弧），不再碰输入窗格。

只画像素环，不填内圈白：装饰画在输入框之上，填白会把正文盖掉。"
  (multiple-value-bind (outer-l outer-t outer-r outer-b
                        inner-l inner-t inner-r inner-b)
      (chat-composer-ring-device-rect pane)
    (declare (ignore inner-l inner-t))
    (when (and outer-l
               (>= (- outer-r outer-l) 2)
               (>= (- outer-b outer-t) 2))
      (let* ((radius (chat-composer-corner-radius
                      outer-l outer-t outer-r outer-b))
             ;; 直边只画两个切点之间。画满整条会把圆角那一段也填成直角，外圈于是
             ;; 看起来仍是一个方框，和里面补画的圆弧凑成「两个边框」（用户
             ;; 2026-11-04 报「一个圆角、一个方角」）。
             (edge-left (+ outer-l radius))
             (edge-right (- outer-r radius))
             (edge-top (+ outer-t radius))
             (edge-bottom (- outer-b radius))
             ;; 右边线占的是 `(1- OUTER-R)`（填充矩形半开区间），右弧圆心因此也要比
             ;; 外沿再缩一像素。不缩的话弧的最右点落在 OUTER-R 上，比右边线多探出
             ;; 一像素，右边两个圆角和竖边之间出现一个 1 像素的小台阶。
             (cx-left (+ outer-l radius))
             (cx-right (- outer-r 1 radius))
             (cy-top (+ outer-t radius))
             ;; 下边线同样占 `(1- OUTER-B)`，下弧圆心也要再缩一像素，否则弧会比下边线
             ;; 多探出一行，底边两个圆角看起来往下坠了一像素。
             (cy-bottom (- outer-b 1 radius)))
        ;; 阴影先画：它落在卡片下沿之外，边框随后盖在上面。反过来的话，阴影的抗锯齿
        ;; 会吃掉下边线的一截（左端从切点起、右端差一像素），两个下圆角看起来一边深
        ;; 一边浅。
        (loop for step from 1 to 3
              for level in '(0.90 0.92 0.94)
              do (eikonal.clim:with-drawing-options
                     (pane :ink (eikonal.clim:make-gray-color level))
                   (eikonal.clim:draw-line*
                    pane
                    (chat-sheet-x-at-device-x pane
                                              cx-left)
                    (chat-sheet-y-at-device-y pane
                                              (+ outer-b step -1))
                    (chat-sheet-x-at-device-x pane
                                              edge-right)
                    (chat-sheet-y-at-device-y pane
                                              (+ outer-b step -1))
                    :line-thickness 1)))
        ;; 四条直边：整像素矩形，不受抗锯齿影响。
        (chat-fill-device-rect pane edge-left outer-t edge-right (1+ outer-t))
        (chat-fill-device-rect pane edge-left (1- outer-b) edge-right outer-b)
        (chat-fill-device-rect pane outer-l edge-top (1+ outer-l) edge-bottom)
        (chat-fill-device-rect pane (1- outer-r) edge-top outer-r edge-bottom)
        ;; 四个圆角：Bresenham 八分圆，1 像素八连通。
        (chat-draw-composer-corner-ring
         pane cx-left cy-top -1 -1 radius)
        (chat-draw-composer-corner-ring
         pane cx-right cy-top 1 -1 radius)
        (chat-draw-composer-corner-ring
         pane cx-left cy-bottom -1 1 radius)
        (chat-draw-composer-corner-ring
         pane cx-right cy-bottom 1 1 radius)))))

(defmethod eikonal.clim:repaint-sheet :after ((pane chat-composer-pane) region)
  "整棵子树画完之后补装饰（CH1-C 的 decoration pass）。

`:after` 是**子树之后**：默认 REPAINT-SHEET 会先画自己、再递归画孩子，输入框的行级
清除与文字都已经落盘，这里画的环不会再被盖掉。裁剪到这次重绘区域，滚动/局部重绘
只补那一小段。"
  (when (and (eikonal.clim:sheet-grafted-p pane)
             (eikonal.clim:sheet-medium pane))
    (let ((clip (eikonal.clim:region-intersection
                 (eikonal.clim:sheet-region pane) region)))
      (unless (eikonal.clim:region-equal clip eikonal.clim:+nowhere+)
        (eikonal.clim:with-sheet-medium
            (medium pane)
          (let ((old-clip (eikonal.clim:medium-clipping-region medium)))
            (unwind-protect
                 (progn
                   (setf (eikonal.clim:medium-clipping-region medium) clip)
                   (chat-draw-composer-decoration pane))
              (setf (eikonal.clim:medium-clipping-region medium)
                    old-clip))))))))
