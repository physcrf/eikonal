;;; 聊天 rack、composer 卡片与输入框的重绘。
;;; 对话 surface 见 CHAT-TRANSCRIPT-FOLLOW.LISP。
(cl:in-package #:eikonal.editor.chat)

(defclass chat-rack-pane (eikonal.clim:vrack-pane)
  ((height-ceiling :accessor chat-rack-height-ceiling :initform nil
                   :documentation "上一帧真正分到的高度；COMPOSE-SPACE 把它当上限。"))
  (:documentation "聊天列那根竖 rack：高度**跟着分到的那一格**，多出来的由对话区让。

标准 VRACK-PANE 把孩子的高度要求加起来当自己的要求。这里四个孩子有两个会长：输入卡片
展开多要 *CHAT-INPUT-HEIGHT*，实时回答窗格在流式期间按内容长高。加起来超过这一格时没有
谁让 —— 上级（CLIPPING-SLOT-PANE → 顶层 VRACK）不裁，整列就长高，超出的那一截被槽剪掉，
输入卡片整块消失（用户 2026-12-11：「看不见卡片，只剩底部一条任务条」）。同一时刻 frame
sheet 比窗口高，SDL 后端把整张 texture **缩放**拷到 output（见 EIKONAL.CLIM 的
COPY-TEXTURE-TO-OUTPUT），1 像素的圆角弧被重采样抹平、整行同色的直边还在 —— 用户说的
「四个圆角断了，缝在接合处」。

所以这里只改分配，不改画法（圆弧仍是一像素）：COMPOSE-SPACE 的高度上限钉在上一帧分到
的那一格、最低要求 0；ALLOCATE-SPACE 从下往上分，对话区拿剩下的。四个孩子的总高因此
恒等于 HEIGHT，rack 不可能再把整列顶出去。窗口真的变高时，下一轮布局会把上限抬上去
（多一轮，用户看不出来）。"))

(defmethod eikonal.clim:compose-space ((pane chat-rack-pane) &key width height)
  "孩子之和当「想要的高度」，但不超过上一帧分到的那一格；最低要求 0。

最低要求归 0 是有意的：窗口矮下来时先压聊天列，而不是让整列顶出裁剪槽。"
  (declare (ignore width height))
  (let* ((req (call-next-method))
         (want (eikonal.clim:space-requirement-height req))
         (ceiling (chat-rack-height-ceiling pane)))
    (eikonal.clim:make-space-requirement
     :width (eikonal.clim:space-requirement-width req)
     :min-width (eikonal.clim:space-requirement-min-width req)
     :max-width (eikonal.clim:space-requirement-max-width req)
     :height (if ceiling (min want ceiling) want)
     :min-height 0
     :max-height eikonal.clim:+fill+)))

(defun chat-rack-want-height (child)
  "CHILD 自己想要多高：停用的、摘下来的都按 0 算。"
  (if (and child (eikonal.clim:sheet-enabled-p child))
      (max 0 (round (eikonal.clim:space-requirement-height
                     (eikonal.clim:compose-space child))))
      0))

(defun chat-rack-fixed-row-p (child)
  "CHILD 是不是**固定高度的行**（状态行）：一行字，压一压就读不出来，最后才让步。

它的高度是「一行字」这个事实给的，不是从余量里分出来的。对话区在它上面、实时回答在它
下面，都有地方可让。"
  (and child (typep child 'eikonal.editor.chat:chat-status-pane)))

(defun chat-rack-trim-order (tail)
  "装不下时的让步顺序（TAIL 里那些孩子的下标）：实时回答 → 输入卡片 → 固定行。

固定行排最后**不是**细节：状态行只有一行二十几像素，被挤到 9 像素就只剩半截字，看着
就是「那一行掉到 info 栏后面去了」（用户 2026-12-11 报的原话）。真正会无限长大的是实时
回答那一块（流式思考一行一行往上堆），该让的是它。"
  (let ((elastic '()) (fixed '()))
    (loop for child in tail
          for index from 0
          do (if (chat-rack-fixed-row-p child)
                 (push index fixed)
                 (push index elastic)))
    (nconc (nreverse elastic) (nreverse fixed))))

(defmethod eikonal.clim:allocate-space ((pane chat-rack-pane) width height)
  "从下往上分：输入卡片、状态行、实时回答各按自己想要的高度，对话区拿剩下的。

四个孩子的总高**恒等于** HEIGHT —— 这是「输入卡片不会跑到窗口外面」的全部保证。装不下
时按 CHAT-RACK-TRIM-ORDER 让步（实时回答先让，固定行最后）：对话区可以只剩一行，输入框
和状态行要一直在。"
  (let* ((children (reverse (eikonal.clim:sheet-children pane)))
         ;; 任务卡（CHAT-TASK-HEADER-PANE）固定在最上面一条，自己不参与"余量"分配：
         ;; 先扣掉它的高度，剩下的照旧从下往上分，对话区拿剩下的。
         (header (and (typep (first children) 'chat-task-header-pane)
                      (first children)))
         (main (if header (rest children) children))
         (tail (rest main))
         (budget (max 0 (round height)))
         (header-cell (if header (min budget (chat-rack-want-height header)) 0))
         (budget (max 0 (- budget header-cell)))
         (granted (mapcar #'chat-rack-want-height tail)))
    (setf (chat-rack-height-ceiling pane) (+ header-cell budget))
    (let ((excess (max 0 (- (reduce #'+ granted :initial-value 0) budget))))
      (dolist (index (chat-rack-trim-order tail))
        (when (plusp excess)
          (let ((give (min excess (nth index granted))))
            (decf (nth index granted) give)
            (decf excess give)))))
    (let ((cells (cons (max 0 (- budget (reduce #'+ granted :initial-value 0))) granted))
          (y 0))
      ;; `sheet-children` 是后进先出：后挂的子窗格排在前面。这里先恢复成挂载顺序
      ;; （任务卡 → 对话区 → 实时回答 → 状态行 → 输入卡片），所以下面的 CELLS 与它
      ;; 同向；Y=0 在顶部，输入卡片拿最后一段（底部）。
      (when header
        (when (eikonal.clim:sheet-enabled-p header)
          (eikonal.clim:resize-sheet header width header-cell)
          (eikonal.clim:move-sheet header 0 y))
        (incf y header-cell))
      (loop for child in main
            for cell-height in cells
            do (when (and child (eikonal.clim:sheet-enabled-p child))
                 (eikonal.clim:resize-sheet child width cell-height)
                 (eikonal.clim:move-sheet child 0 y))
               (incf y cell-height)))
    nil))

(defun make-chat-rack (frame)
  "把聊天面板搭出来：缓冲区窗格在上、状态行与输入框在下，竖着摞在一个 rack 里。

输入框那个缓冲区在这里造、模式在这里设，输入框本身是一块独立的 document surface
（有自己的 session）。它不是 frame 的编辑窗格，所以 FRAME:BUFFERS 与 FRAME:WINDOWS
都要把它滤掉（见 GUI.LISP），否则面板底下那块会变成一个标签页。
"
  (let* ((status (eikonal.clim:make-pane 'eikonal.editor.chat:chat-status-pane))
         (input (eikonal.editor.chat:make-chat-input-pane))
         (buffer (eikonal.editor.chat:prepare-chat-input-buffer (make-new-buffer frame "*chat*")))
         ;; 宽要 min = max = 指定的宽：只写 :WIDTH 的话这一侧就成了「剩下多少给我多少」，
         ;; 分区之后文本区那块 rack 会被换成一个没有宽度提示的新 rack，布局引擎于是把
         ;; 多出来的空间全塞给面板（实测收成一块之后：面板 981、文本只剩 583）。
         ;;
         ;; **编辑区藏起来时面板铺满整幅**（EDITOR-VISIBLE-P，开窗默认就是藏）：宽度跟着
         ;; 定，否则面板只占左边 560、右边空一大块（见 SET-EDITOR-VISIBLE）。
         (width (cond ((not (frame-chat-visible-p frame)) 0)
                      ((frame-editor-visible-p frame) *chat-panel-width*)
                      (t *window-width*)))
         ;; CHAT-RACK-PANE（不是裸 VRACK-PANE）：高度由分到的那一格决定，见那个类的说明。
         (rack (eikonal.clim:make-pane 'chat-rack-pane
                                       :width width
                                       :max-width width
                                       :min-width width)))
    (setf (frame-chat-rack frame) rack
          (frame-chat-status frame) status
          (frame-chat-input frame) input
          (frame-chat-input-buffer frame) buffer)
    ;; T8b-2c：输入框是**可编辑的 document surface**（不再是 text-pane + 视图）。
    ;; 模式先设好，session 按它建；占位由 CHAT-INPUT-DISPLAY 画。
    (setf (eikonal.editor.base:document-surface-session input)
          (base:make-buffer-document-session
           buffer :mode (base:buffer-mode buffer)))
    ;; 没有 DeepSeek 凭据时输入窗格停用：卡片原位改成配置提示（见
    ;; CHAT-COMPOSER-PROMPT-P / CHAT-DRAW-COMPOSER-DECORATION），不让焦点落进
    ;; 一个看不见的输入框。
    (unless (chat-deepseek-configured-p)
      (setf (eikonal.clim:sheet-enabled-p input) nil))
    ;; 对话区上方那条「当前任务」卡片（思考/工作期间占一行，静止时高度 0）：
    ;; 第一个孩子 = rack 最上面，见 CHAT-TASK-HEADER.LISP。
    (eikonal.clim:sheet-adopt-child rack (install-chat-task-header-pane frame))
    ;; 对话区只有这一块：surface（空对话时显示品牌占位），不再有旧自绘窗格。
    (eikonal.clim:sheet-adopt-child rack (eikonal.editor.chat:install-chat-transcript-pane frame))
    ;; 实时思考/回答的小窗格：转录区下面、状态行上面。没内容时高度为 0（见
    ;; CHAT-LIVE-PANE.LISP），所以平时看不见，流式期间也只重画这一块。
    (eikonal.clim:sheet-adopt-child rack (eikonal.editor.chat:install-chat-live-pane frame))
    ;; 状态那行紧贴对话区（scroller）的下缘，**中间不留缝**；上下滑动块也不要。
    (eikonal.clim:sheet-adopt-child rack status)
    ;; 状态行下面直接就是输入框；输入框照 dsh web 的 composer 做一张圆角卡片。
    ;; 目标 / 计划 / 待办平时显示在窗口顶上那条 AI 状态栏（见 AI-STATUS-BAR.LISP）；
    ;; 输入框**收起来**的时候，卡片原位换成一条任务条（见 CHAT-TASK-BAR.LISP）。
    (let ((composer (eikonal.clim:make-pane
                     'chat-composer-pane
                     :contents
                     (list (eikonal.clim:scrolling
                               (:height (- *chat-input-height* 18) :scroll-bar nil)
                             input)))))
      (setf (frame-chat-composer frame) composer)
      (eikonal.clim:sheet-adopt-child rack composer))
    rack))

;;; ---------------------------------------------------------------------------
;;; 画一段对话
;;; ---------------------------------------------------------------------------

(defparameter +chat-composer-border-ink+ (eikonal.clim:make-gray-color 0.76)
  "输入框那张卡片的 1 像素边框色（dsh web 的 composer 有一圈很淡的边）。0.86 时在
白底上几乎看不见，0.80 在真窗里仍偏淡（2026-10-17 真窗截图），改成 0.76。")


(defun chat-composer-focus-p (pane)
  "焦点是不是正在这张卡片里的输入框上（决定边框颜色）。

`FRAME-CHAT-FOCUS` 是唯一真值；PANE 还没挂进 frame（启动早期）时按没焦点算。"
  (let ((frame (with-noted-errors () (eikonal.clim:pane-frame pane))))
    (and (typep frame 'eikonal)
         (eq (frame-chat-focus frame) :input))))

(defun chat-composer-border-ink (&optional pane)
  "卡片边框色：有焦点时用强调色，否则用主题的淡灰。

聚焦环是 1 像素、和原来同宽，只是换成强调色 —— 卡片在布局里占的像素不变，不会因为
聚焦/失焦让整块面板重排。"
  (if (and pane (chat-composer-focus-p pane))
      (or (with-noted-errors () (eikonal.theme:face-ink :link :foreground nil))
          (eikonal.clim:make-rgb-color 0.29 0.55 0.96))
      (or (with-noted-errors () (eikonal.theme:face-ink :chat-composer-border :foreground nil))
          +chat-composer-border-ink+)))

(defparameter +chat-composer-inset+ (round (* 16 *ui-scale*))
  "输入框卡片**左边**离面板左沿的留白（像素）。照 dsh web 的
`--harness-composer-side-clearance: 16px`；2026-10-17 从 8 改成 16。")

(defparameter +chat-composer-right-inset+
    (+ +chat-composer-inset+ eikonal.editor.chat:+chat-transcript-right-ink-slack+)
  "输入框卡片**右边**离面板右沿的留白（像素）：16 + 8 = 24。

对话区的页区左边距是 16，右边距是 16 + 那份墨外溢余量 8（见
+CHAT-TRANSCRIPT-RIGHT-INK-SLACK+）；卡片原来两边都按 16 缩，于是右边比正文页区
多探出 8 像素 —— 用户 2026-10-19 要「输入框的边界和面板文字的边界对齐」。右边补上
这 8 像素之后，卡片的外沿正好落在正文页区的两条竖边上（左 16、右 24），
卡片里的输入区仍按左右各 1 像素边框内缩。")

(defparameter +chat-composer-inset-y+ (round (* 8 *ui-scale*))
  "输入框卡片离面板上 / 下两沿的留白（像素）。横向 16、竖向 8，竖向把高度还给输入区。")

(defparameter +chat-composer-radius+ (round (* 12 *ui-scale*))
  "输入框卡片的圆角半径。

dsh web composer 用 `--dsw-radius-lg: 16px`；这里取 12 —— 用户 2026-11-16 觉得四个角
太圆了，要「稍微收一点」。只有一个常数，再收/再放都改这里。")

(defparameter +chat-composer-corner-pad+
    (+ 1 (ceiling (* +chat-composer-radius+ (- 1 (/ (sqrt 2) 2)))))
  "卡片边框与输入区之间**额外**的留白（像素）：让四段圆角弧整块落在输入区之外。

为什么非要有它：卡片边框是一圈 1 像素环，而圆角弧在几何上**落在输入窗格的矩形里** ——
输入区从卡片内沿（外沿 + 1）起，弧比内沿还往里拐 `半径 × (1 - 1/√2)` 像素（半径 12 时
约 3.5 像素）。输入窗格每打一个字、每次光标闪动都会重画自己那一条矩形，落在里面的那半
段弧就被擦成白：用户 2026-10-19 起反复报的「上面两个圆角断了」正是上面这两段（下面两个
弧不在任何一行文字的行带里，所以看着是好的）。

以前的办法是**追着擦**：composer 的 `REPAINT-SHEET :AFTER` 加上输入窗格 / 视图口 /
滚条三处的 `HANDLE-REPAINT` 补画（见 CHAT-INPUT），可是重画路径是开放集合（document
surface 从流式线程直接画、光标闪烁、滚条合成…），补不完 —— 连修 8 轮之后真窗里照旧断。

这里改成**不让它们重叠**：输入区整体往里缩 PAD（外沿 + 1 + 内边距 + PAD），弧的最内点
按构造离外沿 `PAD - 1` 像素，永远够不着输入区。跟画法无关，也就跟重画顺序无关。

PAD 跟着半径走（半径放大时自动跟着变）；`CHAT-COMPOSER-CARD-HEIGHT` 同步加 2×PAD，
输入区因此一行不少、也不会被挤扁。")


;;; 卡片高度三档：展开（三行输入，`*CHAT-INPUT-HEIGHT*`）、收起占一行（任务条或没发
;;; 出去的草稿）、收起 0 行（整块消失，见 CHAT-COMPOSER-COLLAPSED-ROWS）。一行时
;;; 里面放的是单行输入框还是任务条由 CHAT-TASK-BAR.LISP 决定。
(defparameter +chat-composer-collapsed-height+
  (+ *status-pane-height* (round (* 18 *ui-scale*)))
  "收起时卡片的高度：一行字 + 卡片上下各 8 像素留白 + 2 像素边框。

dsh web 的 composer 收起后是 36px（13px 正文）；这里按**一行文字**算，26pt 的行盒
比 36 高，照抄 36 会把字裁掉。展开时仍是 *CHAT-INPUT-HEIGHT*（三行 + 18）。")

(defun chat-composer-expanded-p (pane)
  "卡片是不是展开着；还没有 frame（启动早期的第一次布局）按展开算。"
  (let ((frame (eikonal.clim:pane-frame pane)))
    (if (typep frame 'eikonal)
        (frame-chat-composer-expanded-p frame)
        t)))

(defun chat-composer-frame (pane)
  (let ((frame (eikonal.clim:pane-frame pane)))
    (and (typep frame 'eikonal) frame)))

(defun chat-composer-prompt-p (pane)
  "是不是把输入卡片换成了「配置 DeepSeek」提示。"
  (let ((frame (chat-composer-frame pane)))
    (and frame (not (chat-input-usable-p frame)))))

(defun chat-composer-collapsed-rows (pane)
  "收起时卡片占几行：**任务条**或**没发出去的草稿**要占一行；都没有就 0 行。

0 行 = 整块消失（用户 2026-11-15：「输入框并没有完全收起来」——发完之后那块地方就该
还给对话区）。有草稿时留一行，不然字被藏进零行的窗格里看不见。
`CHAT-TASK-BAR-VISIBLE-P` 用 `:PEEK T` 只读缓存 —— 这里在 COMPOSE-SPACE /
ALLOCATE-SPACE 里，不能去问后端。"
  (let ((frame (chat-composer-frame pane)))
    (if (and frame
             (or (eikonal.editor.chat:chat-task-bar-visible-p frame :peek t)
                 (not (eikonal.editor.chat:chat-composer-input-empty-p frame))))
        1
        0)))

(defun chat-composer-input-lines (pane)
  "输入区占几行：展开三行；收起时只有「有草稿、又没有任务条占位」才留一行。

任务条占位时是 0 行（整个藏起来）：动作按钮要接住点击，输入窗格只要还占着那一条，
点击就被它抢走。"
  (if (chat-composer-prompt-p pane)
      0
      (cond
        ((chat-composer-expanded-p pane) 3)
        ((let ((frame (chat-composer-frame pane)))
           (and frame (eikonal.editor.chat:chat-task-bar-visible-p frame :peek t)))
         0)
        ((let ((frame (chat-composer-frame pane)))
           (and frame (not (eikonal.editor.chat:chat-composer-input-empty-p frame))))
         1)
        (t 0))))

(defun chat-composer-card-height (pane)
  "卡片高度：展开三行；收起时有东西要显示就一行，否则 0（整块消失）。

有内容时再各加两倍的 `+CHAT-COMPOSER-CORNER-PAD+`：输入区往里缩了那么多（见那个常数），
卡片必须同步长高，输入的行数才一行不少。0 行就是 0，不加 —— 整块要消失。"
  (cond
    ((chat-composer-prompt-p pane)
     ;; 配置提示按原输入卡片的高度占位，不随收起/展开缩成 0，免得窗口高度抖动。
     (+ *chat-input-height* (* 2 +chat-composer-corner-pad+)))
    ((chat-composer-expanded-p pane)
     (+ *chat-input-height* (* 2 +chat-composer-corner-pad+)))
    (t
     (* (chat-composer-collapsed-rows pane)
        (+ +chat-composer-collapsed-height+ (* 2 +chat-composer-corner-pad+))))))

(defclass chat-composer-pane (eikonal.clim:overlay-pane)
  ((task-regions :accessor chat-composer-task-regions :initform nil
                 :documentation
                 "任务条上动作按钮的布局区：((X1 Y1 X2 Y2 ACTION) …)，窗格坐标。
每次重画任务条时重算（见 CHAT-TASK-BAR-DRAW），并据此同步 ICON-BUTTON-PANE 子窗格。")
   (task-buttons :accessor chat-composer-task-buttons :initform nil
                 :documentation "任务条动作按钮的 ICON-BUTTON-PANE 子窗格。")
   (focus-state :accessor chat-composer-focus-state :initform :unknown
                :documentation
                "上一帧输入框有没有焦点：焦点切换时只重画一次边框，不重画整帧。"))
  (:default-initargs :background eikonal.clim:+white+)
  (:documentation
   "输入框外面的圆角卡片：左右各留 16 像素、上下各留 8 像素，边框画在留白的内沿
（1 像素线）。横向和纵向分开，所以不用 SPACING-PANE 那个两向相同的 THICKNESS。
用 HANDLE-REPAINT 直接画，而不是在 display-function 里 DRAW-RECTANGLE* ——
后者 2026-10-17 在状态行上实测会让 `C-x e` 的重新布局不生效。"))

(defmethod (setf frame-chat-focus) :after (value frame)
  "输入框拿到/失去焦点时重画卡片边框（聚焦环）。

只重画 composer 这一块，不碰整帧：焦点切换在聊天里很频繁，整帧重放会卡。
VALUE 不用读 —— 新值已经在槽里，重画时由 CHAT-COMPOSER-BORDER-INK 去读。"
  (declare (ignore value))
  (when (typep frame 'eikonal)
    (let ((composer (frame-chat-composer frame)))
      (when (and composer (eikonal.clim:sheet-grafted-p composer))
        (let ((focused (eq (frame-chat-focus frame) :input)))
          (unless (eq focused (chat-composer-focus-state composer))
            (setf (chat-composer-focus-state composer) focused)
            (eikonal.clim:redisplay-frame-pane frame composer :force-p t)))))))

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
按 `(MIN (* 输入行数 (UI-BOTTOM-BAR-HEIGHT)) 卡片内高)` 给子 scroller，保证展开的
三行输入区真能放下三行文字。"
  (declare (ignore width height))
  (let* ((child (first (eikonal.clim:sheet-children pane)))
         (sr (and child (eikonal.clim:compose-space child)))
         (extra (+ +chat-composer-inset+ +chat-composer-right-inset+ 2))
         (card-height (chat-composer-card-height pane)))
    (if sr
        (eikonal.clim:make-space-requirement
         :width (+ (eikonal.clim:space-requirement-width sr) extra)
         :min-width (+ (eikonal.clim:space-requirement-min-width sr) extra)
         :max-width (eikonal.clim:space-requirement-max-width sr)
         :height card-height
         :min-height card-height
         :max-height card-height)
        (eikonal.clim:make-space-requirement
         :width extra :min-width extra :max-width eikonal.clim:+fill+
         :height card-height
         :min-height card-height
         :max-height card-height))))

(defmethod eikonal.clim:allocate-space ((pane chat-composer-pane) width height)
  (let* ((child (first (eikonal.clim:sheet-children pane)))
         ;; 输入区整体往里缩 `+CHAT-COMPOSER-CORNER-PAD+`：卡片边框的四个圆角弧因此整段
         ;; 落在输入区**之外**，输入窗格怎么重画都擦不到它（见那个常数的说明）。
         (pad +chat-composer-corner-pad+)
         (left (+ 1 +chat-composer-inset+ pad))
         (right (+ 1 +chat-composer-right-inset+ pad))
         ;; 收起时输入区可能是**零行**：任务条占住了那一行，输入框整个藏起来。
         ;; 只按卡片内高算的话，任务条那一行会被一块隐形输入框盖住（命中被
         ;; 输入窗格抢走，动作按钮点不到）。展开时每行按 UI-BOTTOM-BAR-HEIGHT 留。
         (input-height (* (chat-composer-input-lines pane) (ui-bottom-bar-height))))
    (when child
      (eikonal.clim:resize-sheet child
                                 (- width left right)
                                 (max 0 (min input-height
                                             (- height (* 2 (+ 1 +chat-composer-inset-y+ pad))))))
      (eikonal.clim:move-sheet child
                               left
                               (+ 1 +chat-composer-inset-y+ pad))))
  ;; 布局落定后**再排一次重绘**：发完一轮时状态行 / 输入框的行高会变一点点，composer
  ;; 在布局**中途**按当时的矩形画一次边框，随后输入窗格又把自己的第一行清掉，边框（尤其
  ;; 是上沿与上圆角）就停在了中间位置。这里不比较新旧尺寸 —— composer 也可能只是被**挪**
  ;; 了一像素（状态行高度变了），尺寸没变；那种情况同样要重画（2026-10-19 实测：不排这
  ;; 一次，上沿在发出去之后整条不见）。
  (when (and (plusp width) (plusp height))
    ;; 同上：DISPATCH-REPAINT 对非镜像 pane 不生效，必须走 REDISPLAY-FRAME-PANE。
    (let ((frame (with-noted-errors () (eikonal.clim:pane-frame pane))))
      (when frame
        (eikonal.clim:redisplay-frame-pane frame pane :force-p t)))))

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
         ;; 卡片高度**不能**只看 SHEET-REGION：rack 分给 composer 的高度经常是 0
         ;; （余量给了别的孩子），卡片照样按 `CHAT-COMPOSER-CARD-HEIGHT` 画出来。
         ;; 只看 region 的后果：这段返回 NIL → 整个装饰 pass 直接不画 → 屏幕上只剩基卡
         ;; 那条抗锯齿边框：直边在、四个圆角（尤其上面两个）看着就是断的。这正是用户
         ;; 2026-12-11「前两轮热装载时是好的、重启之后又断了」—— 热装载那次 composer
         ;; 的 region 早被别的布局过程改成非零了。
         (height (max (eikonal.clim:bounding-rectangle-height
                       (eikonal.clim:sheet-region pane))
                      (chat-composer-card-height pane))))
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
   :ink (chat-composer-border-ink pane)))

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

(defparameter +chat-deepseek-config-prompt+
  '("尚未配置 DeepSeek API key"
    "设置 DEEPSEEK_API_KEY 后重启 eikonal"
    "（~/.eikonal.d/config.lisp 或环境变量）")
  "没有 DeepSeek 凭据时，原位替换输入框的那三行提示。")

(defun chat-draw-composer-config-prompt (pane inner-l inner-t inner-r inner-b)
  "把配置提示画在卡片内沿以内；INNER-* 是设备像素矩形。"
  (let* ((title-style eikonal.editor.base::*ui-bold-text-style*)
         (detail-style eikonal.editor.base::*ui-text-style*)
         (x (chat-sheet-x-at-device-x
             pane (+ inner-l (round (* 16 *ui-scale*)))))
         (line-height (round (* eikonal.editor.base::*ui-font-size* 1.7)))
         (lines +chat-deepseek-config-prompt+)
         (total-height (* (max 0 (1- (length lines))) line-height))
         (middle (round (/ (+ (chat-sheet-y-at-device-y pane inner-t)
                                (chat-sheet-y-at-device-y pane inner-b))
                             2)))
         (first-y (- middle (round (/ total-height 2))))
         (title-ink (or (with-noted-errors ()
                          (eikonal.theme:face-ink :default :foreground nil))
                        eikonal.clim:+black+))
         (detail-ink (or (with-noted-errors ()
                           (eikonal.theme:face-ink :shadow :foreground nil))
                         eikonal.clim:+gray+)))
    (loop for line in lines
          for y from first-y by line-height
          for style = (if (eq line (first lines)) title-style detail-style)
          for ink = (if (eq line (first lines)) title-ink detail-ink)
          do (eikonal.clim:draw-text* pane line x y
                                      :text-style style
                                      :align-y :center
                                      :ink ink))))

(defvar *chat-composer-decorating* nil
  "True while CHAT-RESTROKE-COMPOSER-DECORATION is drawing.

Moving/resizing the task-bar action buttons inside the decoration pass sets their
sheet transformation, which CLIM repaints; the composer's REPAINT-SHEET :after
then asks for the decoration again.  The geometry can differ by a pixel each pass
(the buttons are moved before the repaint settles), so without this guard the
chain is unbounded: 2026-12-13 typing 继续 then Enter exhausted the control stack
in CHAT-DRAW-COMPOSER-DECORATION → CHAT-COMPOSER-SYNC-TASK-BUTTONS → REPAINT-SHEET.
The outer pass owns the decoration; nested passes are a no-op.")

(defun chat-draw-composer-decoration (pane &key (task-bar t))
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
    (when (and outer-l
               (>= (- outer-r outer-l) 2)
               (>= (- outer-b outer-t) 2))
      ;; **任务条先画**：输入的卡片收起时它占住卡片里那一行，而它自己会把卡片上沿那几行
      ;; 重新填一遍（反白底）。以前它是最后画的，于是每次重画都把**上沿和上面两个圆角**
      ;; 又盖掉一次 —— 下面两个圆角旁边没有东西再画，所以只剩上面断（用户 2026-12-11 连报
      ;; 「输入框上面两个圆角还是断的」）。装饰层（边框 + 圆弧）永远最后落笔。
      (when task-bar (chat-draw-composer-task-bar pane))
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
         pane cx-right cy-bottom 1 1 radius)))
    (when (and inner-l inner-t inner-r inner-b
               (chat-composer-prompt-p pane))
      (chat-draw-composer-config-prompt
       pane inner-l inner-t inner-r inner-b))))

(defun chat-composer-do-task-action (pane action)
  (let ((frame (eikonal.clim:pane-frame pane)))
    (when (typep frame 'eikonal)
      (case action
        (:pause (eikonal.editor.chat:chat-goal-action frame :pause))
        (:resume (eikonal.editor.chat:chat-goal-action frame :resume))
        (:edit (eikonal.editor.chat:chat-goal-edit frame))
        (:clear (eikonal.editor.chat:chat-goal-action frame :clear))))))

(defun chat-composer-sync-task-buttons (pane regions)
  "Create/move/disown ICON-BUTTON-PANE children for the task-bar actions in REGIONS."
  (let* ((pairs (loop for region in regions
                      for action = (fifth region)
                      when action collect (cons action region)))
         (old (chat-composer-task-buttons pane))
         (buttons '()))
    (dolist (pair pairs)
      (let* ((action (car pair))
             (region (cdr pair))
             (button (find action old :key #'eikonal.editor.chat::chat-task-action-button-action
                           :test #'eq)))
        (unless button
          (setf button
                (make-instance 'eikonal.editor.chat::chat-task-action-button
                               :action action
                               :activate-callback
                               (lambda (b)
                                 (declare (ignore b))
                                 (chat-composer-do-task-action pane action)))))
        (unless (eq (eikonal.clim:sheet-parent button) pane)
          (eikonal.clim:sheet-adopt-child pane button))
        (eikonal.clim:move-sheet button (first region) (second region))
        (eikonal.clim:resize-sheet button
                                    (- (third region) (first region))
                                    (- (fourth region) (second region)))
        (eikonal.clim:raise-sheet button)
        (push button buttons)))
    (dolist (button old)
      (unless (member button buttons)
        (when (eikonal.clim:sheet-parent button)
          ; swallow-ok: composer 任务栏按钮同步/清理；按钮可重建
          (ignore-errors
            (eikonal.clim:sheet-disown-child (eikonal.clim:sheet-parent button)
                                             button :errorp nil)))))
    (setf (chat-composer-task-buttons pane) (nreverse buttons))))

(defun chat-draw-composer-task-bar (pane)
  "画卡片里的任务条，并把动作按钮的命中区记在 PANE 上（见 CHAT-TASK-BAR）。

内沿就用边框那张函数的白圈内边：任务条的字与输入框第一行左沿对齐（都是
`+CHAT-COMPOSER-INSET+` 再一像素边框）。"
  (let ((frame (eikonal.clim:pane-frame pane)))
    (if (and (typep frame 'eikonal)
             (eikonal.editor.chat:chat-task-bar-visible-p frame :peek t))
        (multiple-value-bind (outer-l outer-t outer-r outer-b
                              inner-l inner-t inner-r inner-b)
            (chat-composer-ring-device-rect pane)
          (declare (ignore outer-l outer-t outer-r outer-b))
          (when (and inner-l (< inner-l inner-r) (< inner-t inner-b))
            (let ((regions
                    (eikonal.editor.chat:chat-task-bar-draw
                     pane frame
                     (chat-sheet-x-at-device-x pane inner-l)
                     (chat-sheet-y-at-device-y pane inner-t)
                     (chat-sheet-x-at-device-x pane inner-r)
                     (chat-sheet-y-at-device-y pane inner-b)
                     ;; 卡片自己不是流，量字要借输入窗格（它有 medium）。
                     :measure (frame-chat-input frame))))
              ;; 只有命中区变了才动子窗格：MOVE-SHEET/RESIZE-SHEET 会触发
              ;; REPAINT-SHEET，而这里本身就在 REPAINT-SHEET :AFTER 里面。命中区
              ;; 相同的重复同步会把装饰 pass 推进下一轮（2026-12-13 栈爆），见
              ;; `*CHAT-COMPOSER-DECORATING*`。
              (unless (equal regions (chat-composer-task-regions pane))
                (setf (chat-composer-task-regions pane) regions)
                (chat-composer-sync-task-buttons pane regions)))))
        (progn
          (unless (null (chat-composer-task-regions pane))
            (setf (chat-composer-task-regions pane) nil)
            (chat-composer-sync-task-buttons pane nil))))))

(defmethod eikonal.clim:repaint-sheet :after ((pane chat-composer-pane) region)
  "整棵子树画完之后补装饰（CH1-C 的 decoration pass）。

`:after` 是**子树之后**：默认 REPAINT-SHEET 会先画自己、再递归画孩子，输入框的行级
清除与文字都已经落盘，这里画的环不会再被盖掉。

**装饰 pass 不带裁剪区（`+EVERYWHERE+`）**。环是几十个 1×1 设备像素矩形，而端口的
`FILL-IMAGE` 对非常量墨色（`MAKE-GRAY-COLOR` 与主题 `NAMED-COLOR` 都是）会走逐像素
`DO-REGIONS*`；那条路径先把矩形和 `MEDIUM-CLIPPING-REGION` 求交，裁剪区只要不是
「整条环都在里面」，45° 附近那一段 1×1 像素就整段不落盘 —— 四条直边一个不缺、四个
圆角各缺一整段弧，正是用户 2026-12-11 截图里的样子。

以前试过「把环自己的矩形并进裁剪区」，在离屏探针里成立，真窗里仍然断：真窗的
`REGION` 来自帧缓冲重绘区域，和 `SHEET-REGION` 未必同源，并出来的矩形未必落在屏幕上
那条环上。环只有几十个像素，每次整条重画最省事，所以干脆不裁 —— 这个 pass 画的只有
卡片自己的边框、圆角和下沿阴影，本来就该在那儿。

REGION 因此不再使用。"
  (declare (ignore region))
  (chat-restroke-composer-decoration pane))

(defmethod eikonal.clim:repaint-sheet :around ((pane chat-composer-pane) region)
  "任务条占位时，卡片的任何局部重画都升级成整张卡片重画。

任务条（`CHAT-DRAW-COMPOSER-TASK-BAR`）是**直接写像素**的，而且装饰 pass 为了补回
圆角故意不按脏区裁剪（见上面 `CHAT-RESTROKE-COMPOSER-DECORATION`）。只清除脏区、
却把整条任务条重画一遍，字变了的时候旧字就会留在脏区外面，和新字叠在一起（用户
2026-12-21 截图：底部待办条里两条待办正文重影）。卡片收起时整张卡片就是一行任务条，
把重画区域并成 `SHEET-REGION` 的代价可以忽略；这样清底、子树（动作按钮）和装饰
永远按同一块完整区域走。"
  (let ((frame (eikonal.clim:pane-frame pane)))
    (if (and (typep frame 'eikonal)
             (eikonal.editor.chat:chat-task-bar-visible-p frame :peek t))
        (call-next-method pane (eikonal.clim:sheet-region pane))
        (call-next-method))))

(defun chat-composer-ancestor (sheet)
  "往上层找 CHAT-COMPOSER-PANE；找不到就 NIL。"
  (loop for parent = (eikonal.clim:sheet-parent sheet)
          then (eikonal.clim:sheet-parent parent)
        while parent
        when (typep parent 'chat-composer-pane)
          return parent))

(defun chat-restroke-composer-decoration (pane &key (task-bar t))
  "把卡片装饰层（任务条 + 四条直边 + 四个圆角弧 + 下沿阴影）整条重画一遍。

PANE 是 `CHAT-COMPOSER-PANE`。裁剪区为什么不要，见下面 `REPAINT-SHEET :AFTER` 的说明。
composer 自己的重绘和**输入窗格**的重绘都要叫它 —— 输入窗格那一遍会把上两个圆角的弧
擦成白（见 `CHAT-INPUT-PANE` 的同名方法）。"
  (unless *chat-composer-decorating*
    (let ((*chat-composer-decorating* t))
      (when (and (eikonal.clim:sheet-grafted-p pane)
                 (eikonal.clim:sheet-medium pane))
        (multiple-value-bind (outer-l outer-t outer-r outer-b)
            (chat-composer-ring-device-rect pane)
          (when (and outer-l
                     (>= (- outer-r outer-l) 2)
                     (>= (- outer-b outer-t) 2))
            ;; CG6.6：装饰层的临时裁剪走 CLIM 的 WITH-DRAWING-CLIP（不继承旧
            ;; clip，和原来把 clip 设成 +EVERYWHERE+ 等价）。
            (eikonal.clim:with-drawing-clip
                (pane eikonal.clim:+everywhere+ :intersect nil)
              (chat-draw-composer-decoration pane :task-bar task-bar))))))))
