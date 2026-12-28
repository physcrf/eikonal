;;; 2026-11-02 LF1：本文件保留 DOCUMENT-LAYOUT-BOX、surface pane 类、
;;; frame/session 访问器与 DOCUMENT-SURFACE-TABLE（后面 motion 的命令要先用它）；
;;; 布局/光标/滚动/绘制/命中/命令/移动/指针分别在 DOCUMENT-SURFACE-*.LISP。
;;; 可复用的 document surface：节点布局 + 光标 + 选区 + 滚动 + 会话。
;;;
;;; 这是收敛路线图 Phase B 的基座：窗格接收一个 DOCUMENT-SESSION（document + mode +
;;; backend + view state），不再直接接缓冲区。只读和可编辑是同一个类，差别只在
;;; session 的能力与 frame 用哪张命令表（只读表不绑编辑键）。
;;;
;;; 布局按 document revision / edit epoch / 宽度缓存；滚动只改 draw origin，
;;; 不重新量版面。revision 在事务提交时才动，edit epoch 每次编辑就动。
;;; 光标、点击、选区都从 eikonal.editor.surface:layout-document 的框读，像素 ↔ 节点位置仍由
;;; DOCUMENT-LAYOUT 的两条映射负责。行内对象先经 SESSION-OBJECT-AT 命中，再按
;;; mode 的 :OBJECT.EDIT 能力决定交给 INLINE-OBJECT-CLICK 还是只选中。
(cl:in-package #:eikonal.editor.surface)

;;; RD1.0 基线计数：只在审计/探针里绑定为 T，生产路径只多一次特殊变量判断。用它
;;; 数字证明「连打 N 个字符只落 ≤2 次整块刷新」，而不是靠肉眼。
(defvar eikonal.editor.surface:*document-surface-refresh-instrumentation* nil
  "为真时累计下列计数；默认 NIL，零行为影响。")
(defvar eikonal.editor.surface:*document-surface-refresh-count* 0
  "交给 REDISPLAY-FRAME-PANE 的整块刷新次数（强制或队列空时落帧）。")
(defvar eikonal.editor.surface:*document-surface-refresh-defer-count* 0
  "请求时键盘队列非空、只改模型没有落帧的次数（RD1.0 合并掉的帧）。")
(defvar eikonal.editor.surface:*document-surface-last-layout-ms* nil
  "最近一次显示里量版面用的毫秒数；仅为 RD1 基线，生产路径不读。")
(defvar eikonal.editor.surface:*document-surface-last-refresh-ms* nil
  "最近一次整块刷新的毫秒数（含 CLIM 记录/回放/上传）。")
(defvar *document-surface-last-clear-ms* nil
  "最近一次整块刷新里清 history/擦底用的毫秒数（CG2.2 基线拆分）。")
(defvar *document-surface-last-record-ms* nil
  "最近一次整块刷新里 display 记录阶段的毫秒数（含绘制计算）。")
(defvar *document-surface-last-replay-ms* nil
  "最近一次整块刷新里 replay history 的毫秒数。")

;;; RD8：局域重画与整窗刷新分开计数。旧探针只读 LAST-REFRESH-MS，改走行带后那个值
;;; 不会更新，会读到上一次整窗刷新的旧数字；所以行带重画有自己的次数/耗时，回退整窗
;;; 也有计数。只有仪器打开时才更新。
(defvar eikonal.editor.surface:*document-surface-band-repaint-count* 0
  "局部行带重画（DOCUMENT-SURFACE-REPAINT-EDIT / REDRAW-BAND）的次数。")
(defvar eikonal.editor.surface:*document-surface-last-band-ms* nil
  "最后一次局部行带重画的毫秒数（含擦除、重画、overlay 与收尾）。")
(defvar eikonal.editor.surface:*document-surface-last-band-height* nil
  "最后一次局部行带重画在窗格坐标里实际覆盖的高度（像素）；看 band 是否跨整屏。")
(defvar eikonal.editor.surface:*document-surface-repaint-fallback-count* 0
  "内容编辑本想走局部重画、却回退整窗刷新的次数。")

(defun eikonal.editor.surface:%document-surface-milliseconds-since (start)
  (round (* 1000.0 (- (get-internal-real-time) start))
         internal-time-units-per-second))

(defun eikonal.editor.surface:document-surface-reset-refresh-counts ()
  "审计用：把 RD1 计数清零。"
  (setf eikonal.editor.surface:*document-surface-refresh-count* 0
        eikonal.editor.surface:*document-surface-refresh-defer-count* 0
        eikonal.editor.surface:*document-surface-band-repaint-count* 0
        eikonal.editor.surface:*document-surface-last-band-ms* nil
        eikonal.editor.surface:*document-surface-last-band-height* nil
        eikonal.editor.surface:*document-surface-repaint-fallback-count* 0))

(defvar eikonal.editor.surface:*document-surface-clip-band* nil
  "局部重绘时坏掉的那一条带（窗格 Y 的 (TOP . BOTTOM)）；NIL = 不限制。

REPAINT-PANE-RECTS 把它绑成重绘区域的纵向范围，DOCUMENT-SURFACE-DISPLAY 据此把
`PAINT-TYPESET-LAYOUT` 的 CLIP-Y0/CLIP-Y1 收窄 —— 介质裁剪只丢像素，CPU 还是会把每个盒
走一遍，收窄之后一次光标移动只画那几行（实测 9~13ms → 1ms 级）。")

(defparameter eikonal.editor.surface:+document-surface-line-number-gutter+
  (max 24 (round (* 52 *ui-scale*)))
  "编辑区左侧行号列的宽（像素）。0.7 档是 36：五位数字 + 右侧留白。

当前编辑面不启用行号（2026-12-01）；启用时也只给**可编辑的缓冲区**（buffer 文档）画，
树文档、聊天转录、输入框都不画，
所以它们的 content-origin-x 不含这一列。")

(defparameter eikonal.editor.surface:+document-surface-line-number-text-style+
  (eikonal.clim:make-text-style :ui :roman (max 9 (round (* 15 *ui-scale*))))
  "行号用的小一号界面字体（比例字比正文窄，五位数字放得进 36 px）。")

; 正文留白改读 (UI-BODY-PADDING)，见 APPEARANCE-UI.LISP。

(defparameter eikonal.editor.surface:*document-surface-line-break* :greedy
  "surface 的断行策略：:GREEDY（默认）或 :OPTIMAL。")
(defparameter eikonal.editor.surface:*document-surface-justify-p* nil
  "surface 是否两端对齐（段末行除外）。")
(defparameter eikonal.editor.surface:*document-surface-cjk-spacing-p* nil
  "surface 是否在 CJK 与拉丁字母/数字之间加间距。")

(defparameter eikonal.editor.surface:+document-surface-selection-ink+
  (eikonal.clim:make-rgb-color 0.80 0.88 1.00)
  "选区的兜底色；主题有 `region` face 时优先用主题。")

(defstruct (eikonal.editor.surface:document-layout-box
             (:constructor make-document-layout-box
                 (&key kind node-index (start 0) (end 0) text context object
                       (x 0) (y 0) (width 0) (ascent 0) (descent 0))))
  "命中测试的结果框：:TEXT / :OBJECT / :BLOCK 在世界坐标里的位置。

X/Y 是左上角；ASCENT/DESCENT 相对基线。TEXT 是可见子串，START/END 是
text-run 内偏移；OBJECT 是行内对象；BLOCK 的 ASCENT 是整块高度。"
  (kind :text :read-only t)
  (node-index 0 :type (integer 0 *) :read-only t)
  (start 0 :type (integer 0 *) :read-only t)
  (end 0 :type (integer 0 *) :read-only t)
  (text "" :read-only t)
  (context nil :read-only t)
  (object nil :read-only t)
  (x 0 :read-only t)
  (y 0 :read-only t)
  (width 0 :read-only t)
  (ascent 0 :read-only t)
  (descent 0 :read-only t))

;;; ---------------------------------------------------------------------------
;;; 窗格
;;; ---------------------------------------------------------------------------

(defstruct (caret-presentation (:constructor make-caret-presentation))
  "Per-pane presentation state that is NOT the document caret position.

The position lives in the session view state; SIDE is a property of how this pane
draws/moves that position (soft-wrap side).  GOAL is not here: UC1.4 moved it to
`focus:text-cursor` (`cursor-goal`), because it is vertical-movement intent that
must travel with the cursor (A→B→A); the pane accessors below are projections.
"
  (side nil))

(defun eikonal.editor.surface:document-surface-caret-affinity (pane)
  "软换行边界画在哪一侧（:NEXT / NIL）。"
  (caret-presentation-side
   (eikonal.editor.surface::document-surface-caret-presentation pane)))

(defun (setf eikonal.editor.surface:document-surface-caret-affinity) (value pane)
  (setf (caret-presentation-side
         (eikonal.editor.surface::document-surface-caret-presentation pane))
        value))

(defun eikonal.editor.surface:document-surface-caret-goal (pane)
  "上下移动的 goal：(光标位置 . 像素 x) 或 NIL。

UC1.4：goal 是 session cursor 的状态（`focus:cursor-goal`），pane 只投影读写；
两个窗格各自的 cursor 因此各有自己的 goal，不再各存一份。
"
  (let* ((session (eikonal.editor.surface:document-surface-session pane))
         (cursor (and session (base:session-focus-cursor session))))
    (and cursor (eikonal.focus:cursor-goal cursor))))

(defun (setf eikonal.editor.surface:document-surface-caret-goal) (value pane)
  (let* ((session (eikonal.editor.surface:document-surface-session pane))
         (cursor (and session (base:session-focus-cursor session))))
    (when cursor
      (setf (eikonal.focus:cursor-goal cursor) value))
    value))

(defclass eikonal.editor.surface:document-surface-pane
    (eikonal.clim:projection-pane-mixin eikonal.clim:application-pane)
  ((session :initarg :session :initform nil :accessor eikonal.editor.surface:document-surface-session)
   ;; TB1：本窗格显示过的标签→视图快照（光标/选区/滚动/字体）。快照属于窗格，
   ;; 不写回标签或 document；切标签时保存、装回来时恢复。
   (tab-views :initform (make-hash-table :test #'eq)
              :accessor eikonal.editor.surface:document-surface-tab-views)
   ;; UC1.6：每 pane 一个投影适配器（缓存的是 view 对象，不是第二份几何）。
   (focus-view :initform nil :accessor eikonal.editor.surface:document-surface-pane-focus-view)
   ;; 最近一次量出的版面；布局原点固定在内容左上角，滚动只影响绘制原点。
   (layout :initform nil :accessor eikonal.editor.surface:document-surface-pane-layout)
   (eikonal.editor.surface:layout-document :initform nil)
   (eikonal.editor.surface:layout-revision :initform :none)
   ;; 缓存命中时的节点数；revision/epoch 相同却变了就是文档不变量坏了。
   (eikonal.editor.surface:layout-node-count :initform :none)
   ;; 编辑序号：事务提交前 revision 不动，但这个序号每次编辑都动（见
   ;; EIKONAL.DOCUMENT:DOCUMENT-EDIT-EPOCH），命令事务内的重画才知道要重排。
   (eikonal.editor.surface:layout-epoch :initform :none)
   (eikonal.editor.surface:layout-width :initform :none)
   (eikonal.editor.surface:layout-annotation-count :initform :none)
   ;; 字体指纹（profile + *FONT-EPOCH*）：换 profile/装字体后版面要重排。
   (eikonal.editor.surface:layout-font-key :initform :none)
   (eikonal.editor.surface:layout-typeset-p :initform nil)
   (eikonal.editor.surface:layout-line-break :initform :none)
   (eikonal.editor.surface:layout-justify :initform :none)
   (eikonal.editor.surface:layout-cjk-spacing :initform :none)
   ;; 折叠状态指纹：隐藏了哪些顶层节点。切折叠只改这个槽 + 版面缓存键，不改文档。
   (eikonal.editor.surface:layout-hidden-key :initform :none)
   (eikonal.editor.surface:typeset-metrics :initform nil)
   (content-height :initform 0 :accessor eikonal.editor.surface:document-surface-content-height)
   ;; 文档标题带（eikonal/文档投影层，不产生文档节点）：高度/字体的缓存。
   ;; 键含文档、标题、字体样式键与间距 token；样式/标题没变时不重复量字体。
   (title-band-key :initform :none
                   :accessor eikonal.editor.surface::document-surface-title-band-key)
   (title-band-value :initform nil
                     :accessor eikonal.editor.surface::document-surface-title-band-value)
   ;; DE1.3：文末只读注文区（由 document-display-endnotes 派生，不是文档节点）。
   (endnotes-layout :initform nil
                    :accessor eikonal.editor.surface::document-surface-endnotes-layout)
   ;; 聊天等专用外观的绘制钩子：正文之前画背景（气泡/卡片/表格框），正文之后画
   ;; 前景（右侧时间/图标）。默认 NIL = 不画，surface 仍是通用文档窗格。
   (background-painter :initform nil :accessor eikonal.editor.surface:document-surface-background-painter)
   (foreground-painter :initform nil :accessor eikonal.editor.surface:document-surface-foreground-painter)
   ;; 视口级浮层（提问选择框这类，压在正文/光标/前景之上）：坐标按窗格视口算，
   ;; 不参与排版，也不随滚动走。浮层是 surface 自己画的一部分，所以和重画同拍，
   ;; 不会有「另一个 sheet 被盖掉又补回来」的闪烁。
   (overlay-painter :initform nil :accessor eikonal.editor.surface:document-surface-overlay-painter)
   ;; 有背景绘制器时，通用块框默认关（窗格自己画卡片/表格框）；这里可以只放行
   ;; 某些 kind，聊天用它把表格框交给通用绘制器（表格是块节点了）。
   (block-frame-kinds :initform nil :accessor eikonal.editor.surface:document-surface-block-frame-kinds)
   ;; 段落样式（宽度/对齐/间距）；聊天用它把用户消息按主题的 82% 宽右对齐。
   ;; 默认函数把 display 公式段居中；聊天会换成自己的函数。
   (paragraph-style :initform 'eikonal.editor.surface:document-surface-default-paragraph-style
                    :accessor eikonal.editor.surface:document-surface-paragraph-style)
   ;; **底边只画整行**：跨过窗格下沿的行不画。聊天转录用它 —— 压进下边距的半行被窗格
   ;; 裁掉后只剩顶上几像素，看上去就是「末行下面一条残线」（用户 2026-10-26、2026-11-04
   ;; 都报过，见 PAINT-TYPESET-LAYOUT 的 WHOLE-LINES）。编辑区不要这条：滚动时下沿露出
   ;; 半行是正常的。
   (whole-lines-p :initform nil :accessor eikonal.editor.surface:document-surface-whole-lines-p)
   ;; **光标的呈现状态**：软换行画在哪一侧 + 上下移动的 goal column。位置本身在
   ;; session 的 view state 里；两者放在一个结构里，SET-CARET 一处清掉旧侧与旧列。
   (caret-presentation :initform (make-caret-presentation)
                       :reader eikonal.editor.surface::document-surface-caret-presentation)
   ;; 光标停在**生成的行首前缀**（节号、列表圆点）里的第几个字符位；NIL = 停在文字上。
   ;; 文档位置不动（前缀不是文档文字，见 EIKONAL.TYPESETTING:TEXT-BOX-LINE-PREFIX-P），
   ;; 所以它只能挂在窗格上；SET-CARET 一处清掉（任何按位置移动光标的路都会经过那里）。
   (caret-prefix :initform nil
                 :accessor eikonal.editor.surface:document-surface-caret-prefix)
   ;; 启动就带文件（`eikonal mnd.eikon`，MAKE-STARTUP-MAIN-SESSION）不走 OPEN-PATH：
   ;; 装 session 时窗格还没排版，没法判断第一行有没有生成编号；先记下「打开后要停到
   ;; 前缀」，第一次 DISPLAY 量出版面时兑现（见 DOCUMENT-SURFACE-DISPLAY）。
   (caret-prefix-pending-p :initform nil
                           :accessor eikonal.editor.surface::document-surface-caret-prefix-pending-p)
   ;; 浮层滚动条：悬停在 :thumb / :track 上，或正在拖动（值是按下时指针在 thumb 里的
   ;; 偏移像素）。只在内容比视口高时出现，见 DOCUMENT-SURFACE-SCROLL 的滚动条一节。
   ;; 鼠标是否停在窗格里：浮层滚动条只在鼠标进来时出现（见 DOCUMENT-SURFACE-SCROLL）。
   (pointer-inside-p :initform nil :accessor eikonal.editor.surface:document-surface-pointer-inside-p)
   ;; 左侧行号列：默认关闭（2026-12-01 起编辑面不显示行号）；显式置 T 才画，且
   ;; 当前文档是可编辑缓冲区时才画（见 DOCUMENT-SURFACE-GUTTER-WIDTH）。
   (scrollbar-gadget :initform nil :accessor document-surface-scrollbar-gadget
                     :documentation "Thin vertical CLIM scroll-bar child (CG1.6).")
   (line-numbers-p :initform nil :accessor eikonal.editor.surface:document-surface-line-numbers)
   ;; 行号按 layout 缓存：layout 换一次才重算「第 i 行是文档第几行」。
   (line-number-cache-layout :initform nil :accessor eikonal.editor.surface:document-surface-line-number-cache-layout)
   (line-number-cache :initform nil :accessor eikonal.editor.surface:document-surface-line-number-cache)
   ;; 主题化外观的交互区（代码卡的“复制”按钮）与当前悬停项；默认 NIL。
   (action-regions :initform nil :accessor eikonal.editor.surface:document-surface-action-regions)
   (hover-action :initform nil :accessor eikonal.editor.surface:document-surface-hover-action)
   ;; 选区的锚点（Emacs 的 mark）不再存在 pane 上（UC1.4）：唯一状态是 session
   ;; cursor 的 anchor；`DOCUMENT-SURFACE-MARK` 是它的投影访问器。
   ;; 鼠标拖选：按下时的锚点与像素起点。motion 超过几个像素才真正拉 mark，
   ;; 否则普通点击（手抖 1px）会留下一个看不见的 mark，下一按方向键就意外扩选。
   (drag-anchor :initform nil :accessor eikonal.editor.surface:document-surface-drag-anchor)
   (drag-origin-x :initform nil :accessor eikonal.editor.surface:document-surface-drag-origin-x)
   (drag-origin-y :initform nil :accessor eikonal.editor.surface:document-surface-drag-origin-y)
   ;; 行内对象的鼠标捕获（SK1.3）：按下时记下对象与它的版面位置，移动/松开一直
   ;; 送到这个对象（拖到盒外也不夹紧）；期间不拉文本选区。
   (pointer-capture-object :initform nil
                           :accessor eikonal.editor.surface::document-surface-pointer-capture-object)
   (pointer-capture-position :initform nil
                             :accessor eikonal.editor.surface::document-surface-pointer-capture-position)
   (pointer-capture-x :initform nil
                      :accessor eikonal.editor.surface::document-surface-pointer-capture-x)
   (pointer-capture-y :initform nil
                      :accessor eikonal.editor.surface::document-surface-pointer-capture-y)
   ;; 最近一个收过 hover 的对象；进入/离开只在它变化时发。
   (hover-object :initform nil
                 :accessor eikonal.editor.surface::document-surface-hover-object)
   (hover-repaint-time :initform 0
                       :accessor eikonal.editor.surface::document-surface-hover-repaint-time)
   ;; 这一屏真正画到的动画行内对象：(OBJECT X1 Y1 X2 Y2 TOKEN)。
   (animation-objects :initform nil :accessor eikonal.editor.surface:document-surface-animation-objects)
   (animation-pending-p :initform nil :accessor eikonal.editor.surface:document-surface-animation-pending-p)
   (animation-generation :initform 0 :accessor eikonal.editor.surface:document-surface-animation-generation)
   ;; 有一次「队列里还有后续键」的光标移动只改了模型、没落帧。下一次真正画的时候
   ;; 必须整块重画：局部重画只擦「模型上一格」，最早那一帧画过的光标块会留在屏幕上
   ;; （跳帧期间的残影，2026-11-16）。
   (caret-repaint-deferred-p :initform nil
                             :accessor eikonal.editor.surface:document-surface-caret-repaint-deferred-p)
   ;; RD1.0：编辑/结构命令请求整块重画时，如果键盘队列里还有后续事件，先把请求记在
   ;; 这里、只改模型；队列空了（或下一次光标/滚动落帧）再画一次。见
   ;; DOCUMENT-SURFACE-REQUEST-REFRESH。局部重画路径必须先看这个标志，否则一次编辑
   ;; 欠下的帧会被后续光标局部重画「盖过去」，插入的字永远不上屏。
   (refresh-pending-p :initform nil
                      :accessor eikonal.editor.surface:document-surface-refresh-pending-p)
   ;; 滚轮连发时，队列里还有后续事件的那几步只改模型、不落帧（见
   ;; DOCUMENT-SURFACE-SCROLL-PENDING-P）。这时屏上还停在最后画过的那一帧，
   ;; 而模型滚动量已经往前走了；下一次真正落帧要用 retained content 的记录滚动量
   ;; 当像素搬运的起点。只在这个窗口里为真，普通滚动/直接 display 不受影响。
   (scroll-paint-skipped-p :initform nil
                           :accessor eikonal.editor.surface::document-surface-scroll-paint-skipped-p)
   ;; CG4.1：retained content。缓存键覆盖 revision/edit epoch/宽度/折叠/光标/选区；
   ;; 键没变时 `DOCUMENT-SURFACE-REDRAW` 只擦介质并按滚动偏移 replay history，
   ;; 不再 WINDOW-CLEAR + 重录整帧（滚动是主要收益）。
   (content-record-key :initform :none
                       :accessor eikonal.editor.surface::document-surface-content-record-key)
   (content-record-p :initform nil
                     :accessor eikonal.editor.surface::document-surface-content-record-p)
   ;; 本页 retained content 覆盖的内容纵坐标起点（px）。滚动还在这个窗口里时只
   ;; replay 平移；跨页才重建（全文档录制对 735KB 文档不现实，见 CG4 任务文件）。
   (content-window-start :initform 0
                         :accessor eikonal.editor.surface::document-surface-content-window-start)
   (content-window-height :initform 0
                          :accessor eikonal.editor.surface::document-surface-content-window-height)
   ;; 本页记录时的滚动量；replay 前把 history 平移「当前 scroll - 这个值」。
   (content-record-scroll :initform 0
                          :accessor eikonal.editor.surface::document-surface-content-record-scroll)
   ;; RD6.2：滚动快路只记下目标滚动量，把 history 的实际平移延后到需要
   ;; 屏幕坐标（replay/命中/指针/重录）之前；NIL 表示 history 已同步。
   (content-pending-scroll :initform nil
                           :accessor eikonal.editor.surface::document-surface-content-pending-scroll)
   ;; CG4.2：光标/选区自成一档；键只变这一档时删掉旧高亮记录、只重录它们，
   ;; 不 WINDOW-CLEAR 正文。
   (content-chrome-key :initform :none
                       :accessor eikonal.editor.surface::document-surface-content-chrome-key)
   ;; CG5：上一次重录 retained 页时新录/复用了几段（探针读；缓存命中时保留旧值）。
   (last-recorded-paragraph-count :initform 0
                                  :accessor eikonal.editor.surface::document-surface-last-recorded-paragraph-count)
   (last-reused-paragraph-count :initform 0
                                :accessor eikonal.editor.surface::document-surface-last-reused-paragraph-count)
   (content-wrapper :initform nil
                    :accessor eikonal.editor.surface::document-surface-content-wrapper)
   ;; CG5.2b：跨页段落缓存；wrap 后的段落记录离开当前页后仍可复用。
   (paragraph-record-cache :initform (make-hash-table :test #'equal)
                           :accessor eikonal.editor.surface::document-surface-paragraph-record-cache)
   )
  (:default-initargs
   :display-time t
   ;; D6：文字区用 I-beam 指针；SDL3 后端已把 :I-BEAM 映射到系统 ibeam。
   :pointer-cursor :i-beam
   :background eikonal.clim:+white+
   ;; **正文样式必须显式给**：不写就落到 CLIM 的 `:SANS-SERIF :ROMAN :NORMAL`
   ;; （字号表里 :NORMAL = 18），比 eikonal 的 `*DEFAULT-TEXT-STYLE*`（:FIX
   ;; :ROMAN 26）小一大截，字体族也换了。老 `text-pane` 的 default-initargs 里有
   ;; 这一条；surface 取代它之后漏掉了 —— 聊天输入框/对话区/主编辑区一起变小
   ;; （2026-10-31 用户报「聊天框字体比老界面小了很多」）。26 也决定行高，聊天输入
   ;; 卡片的三行高（*CHAT-INPUT-HEIGHT*）本来就是按 26 算的。
   :text-style *default-text-style*
   :width 900
   :height 700)
  (:documentation
   "显示一个 DOCUMENT-SESSION 的窗格：布局、光标、选区、滚动都在这里。

只读会话与可编辑会话共用这个类；`DOCUMENT-SURFACE-EDITABLE-P` 决定命令表，
`SESSION-EDIT` 决定实际能不能写。"))

(defmethod eikonal.clim:compose-space ((pane eikonal.editor.surface:document-surface-pane)
                                        &key width height)
  "surface 的尺寸跟着 viewport，而不是按输出历史长高（T8d：主窗格也用它）。"
  (multiple-value-bind (current-width current-height)
      (eikonal.clim:bounding-rectangle-size pane)
    (let* ((width (or width
                      (and (realp current-width) (plusp current-width)
                           (< current-width 1000000) current-width)
                      *editor-pane-width*))
           (height (or height
                       (and (realp current-height) (plusp current-height)
                            (< current-height 1000000) current-height)
                       (editor-scroll-height))))
      (eikonal.clim:make-space-requirement
       ;; MIN 给 0：编辑区收起时分组宽就是 0（最小 1 会把 rack 撑成 1 像素，
       ;; 「编辑区 rack 宽 0」这条不变量就破了）。
       :width width :min-width 0 :max-width width
       :height height :min-height 0 :max-height height))))

(defmethod eikonal.clim:resize-sheet ((pane eikonal.editor.surface:document-surface-pane) width height)
  "surface 的 region 钉在 (0,0)-(WIDTH,HEIGHT)。"
  (setf (eikonal.clim:sheet-region pane)
        (eikonal.clim:make-rectangle* 0 0 width height)))

(defgeneric eikonal.editor.surface:document-surface-pane-of-frame (frame)
  (:documentation "FRAME 里显示 document 的窗格；非 document frame 返回 NIL。"))

(defmethod eikonal.editor.surface:document-surface-pane-of-frame ((frame t))
  (declare (ignore frame))
  nil)

(defgeneric eikonal.editor.surface:document-surface-frame-session (frame)
  (:documentation "FRAME 持有的 session；窗格还没造好时用它选命令表。"))

(defmethod eikonal.editor.surface:document-surface-frame-session ((frame t))
  (declare (ignore frame))
  nil)

(defgeneric eikonal.editor.surface:document-surface-focus-pane (frame)
  (:documentation
   "FRAME 里焦点所在的 document surface；不是 surface 就给 NIL。

   默认方法给 NIL；EIKONAL frame 在 GUI-FRAME.LISP 里补一条（它知道聊天输入框、
   聊天对话区那几块窗格和焦点开关）。命令按**焦点**找窗格，不按“哪块是主窗格”；
   对话区拿到焦点时返回对话区，和 PRESENT-PANE 不是同一个概念。")
  (:method ((frame t))
    (declare (ignore frame))
    nil))

(defun eikonal.editor.surface:document-surface-current-pane ()
  "当前 frame 里**字现在打给谁**的那块 document surface；没有就 NIL。

以前这里直接返回 frame 的主 surface，于是焦点在聊天对话区时按方向键移动的是编辑区那根
看不见的光标，对话区纹丝不动（用户 2026-11-02 报「光标在聊天框（输入框上面）时无法
移动」）。现在先问焦点，问不到才回落到主 surface。"
  (let ((frame eikonal.clim:*application-frame*))
    (or (and frame (eikonal.editor.surface:document-surface-focus-pane frame))
        (eikonal.editor.surface:document-surface-pane-of-frame frame))))

(defmethod base:view-document-session ((pane eikonal.editor.surface:document-surface-pane))
  "窗格 → 它显示的 session；包（math/link）靠这一条找每窗状态。"
  (eikonal.editor.surface:document-surface-session pane))

(defun eikonal.editor.surface:current-document-session ()
  "当前编辑上下文里的 document session；没有就 NIL。

**先按焦点找**（`DOCUMENT-SURFACE-FOCUS-PANE`），再退回 `FRAME:CURRENT-WINDOW` 上那块
surface。只按 CURRENT-WINDOW 找会漏掉对话区：焦点在对话区时 PRESENT-WINDOW 仍指向
聊天输入框（对话区没有缓冲区），于是 C-_ / query-replace 这些全局命令会悄悄作用到
输入框上，而不是屏幕上那根光标所在的对话区。扩展拿它取 view state，不直接碰 frame
内部槽。"
  (let* ((frame (and (boundp 'eikonal.clim:*application-frame*)
                     eikonal.clim:*application-frame*))
         (focus-pane (and (typep frame 'eikonal)
                          (with-noted-errors () (eikonal.editor.surface:document-surface-focus-pane frame))))
         (window (with-noted-errors () (eikonal.clim.esa.frame:current-window)))
         (view (and window (with-noted-errors () (eikonal.clim:stream-default-view window))))
         (window-session (and view (base:view-document-session view))))
    (or (and focus-pane (eikonal.editor.surface:document-surface-session focus-pane))
        window-session
        (let ((pane (eikonal.editor.surface:document-surface-current-pane)))
          (and pane (eikonal.editor.surface:document-surface-session pane))))))

(defun eikonal.editor.surface:current-view-state ()
  "当前 document session 的 view state；没有 session 就 NIL。"
  (let ((session (eikonal.editor.surface:current-document-session)))
    (and session (base:session-view-state session))))

(defun eikonal.editor.surface:document-surface-document (pane)
  (let ((session (eikonal.editor.surface:document-surface-session pane)))
    (and session (base:session-document session))))

(defun eikonal.editor.surface:%document-surface-session-editable-p (session)
  (and session
       ;; PAGE-READ-ONLY-P 才是「这一页能不能写」的唯一答案：session 标志和
       ;; document 标志一起看。以前只查 session 标志，M-x refresh-read-only /
       ;; read-only-mode / 另一个窗格 C-x C-q 之后仍会选中可编辑表，
       ;; 每次按键都走到 SESSION-EDIT 才报错（2026-11-21）。
       (not (base:page-read-only-p session))
       (let ((mode (base:session-mode session)))
         (and (base:mode-document-editable-p mode)
              (base:mode-allows-operation-p mode :insert-text)))))

(defun eikonal.editor.surface:document-surface-editable-p (pane)
  "PANE 的 session 是否真的可以编辑文本。

只读会话即使能力表里还留着 `:TEXT.EDIT` 也返回 NIL；命令表据此选择只读表。"
  (eikonal.editor.surface:%document-surface-session-editable-p (eikonal.editor.surface:document-surface-session pane)))

(defun eikonal.editor.surface:document-surface-edit-at-caret-p (pane)
  "这条编辑命令现在能不能写：能写回 T。

除了会话可写，还要求光标不在行首**生成前缀**（节号、列表圆点）里。前缀不是文档
文字（`EIKONAL.TYPESETTING:TEXT-BOX-LINE-PREFIX-P`），在它上面打字/删除改的是它后面
的正文 —— 用户看不见改的是哪，所以一律挡掉：把光标退回文字开头，提示一句，返回 NIL。"
  (cond
    ((not (eikonal.editor.surface:document-surface-editable-p pane)) nil)
    ((eikonal.editor.surface:document-surface-caret-prefix pane)
     (document-surface-caret-leave-prefix pane)
     (display-message "节号由排版生成，不能改写")
     nil)
    (t t)))

(defun eikonal.editor.surface:document-surface-buffer-document-p (pane)
  "PANE 现在显示的是不是可编辑缓冲区（树文档/聊天投影不是）。"
  (let* ((session (eikonal.editor.surface:document-surface-session pane))
         (document (and session (base:session-document session))))
    (and document (typep document 'base:buffer))))

(defun eikonal.editor.surface:document-surface-gutter-width (pane)
  "PANE 左侧行号列现在占多宽；NIL / 未启用 / 非缓冲区文档都是 0。"
  (if (and pane
           (typep pane 'eikonal.editor.surface:document-surface-pane)
           (eikonal.editor.surface:document-surface-line-numbers pane)
           (eikonal.editor.surface:document-surface-buffer-document-p pane))
      eikonal.editor.surface:+document-surface-line-number-gutter+
      0))

(defun eikonal.editor.surface:document-surface-wrap-width (pane)
  "正文可用宽度：窗格宽 - 左（留白 + 行号列 + 版心偏移）- 右（留白 + 版心偏移）。

  版心偏移两边都要让：`CONTENT-ORIGIN-X` 把它加进了左原点，右边不减就等于版心
  靠右——正文行一直顶到窗格右沿，左边留一大块（用户 2026-12-08 报页面看着右对齐）。
  不吃版心的窗格（聊天输入框）偏移是 0，行为不变。"
  (let ((width (with-noted-errors ()
                 (round (eikonal.clim:bounding-rectangle-width pane))))
        (left (eikonal.editor.surface:document-surface-content-origin-x pane))
        (right (+ (document-surface-body-padding pane)
                  (or (document-surface-measure-offset pane) 0))))
    (and width
         (> width (+ left right))
         (- width left right))))

;;; ---------------------------------------------------------------------------
;;; 命令表：只读表只有查看/移动/选区/复制；编辑键在 DOCUMENT-EDITOR 表里
;;; ---------------------------------------------------------------------------

(eikonal.clim:define-command-table document-surface-table
  ;; 全局表挂在**这一层**：下面的表（document-editor、chat-surface-table 等）常写
  ;; `(document-surface-table global-table)`，而这套 CLIM 的 :INHERIT-FROM 实际只认
  ;; 第一个设计符——把 global 串进链里，前缀键（C-x、C-c …）才找得到。
  :inherit-from (global-table))
