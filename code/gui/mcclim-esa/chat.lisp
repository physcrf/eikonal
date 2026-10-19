;;; 聊天面板：编辑器窗口左侧常驻的一块，与文本编辑并排（Trae solo 的构型）。
;;;
;;; 三件事定下了这个文件的样子：
;;;
;;;   1. **面板是 climacs frame 自己的两个窗格**，不是独立的 frame。原来那一套
;;;      （CHAT-FRAME：自己的窗口、自己的顶层循环、自己的线程）没了 —— 聊天与文本编辑
;;;      同处一个窗口，左边聊天、右边编辑。
;;;   2. **一块面板，它跟着当前标签页走**：每个标签页按自己的锚点目录牵一条会话
;;;      （见 BUFFER-CHAT-SESSION 与 CHAT 的 CHAT-ANCHOR-FOR-PATH），切标签就换它显示
;;;      的那条。挂在同一个目录下的标签页共享同一条对话 —— 那就是「打开某目录的 AI
;;;      之后，再打开它下面（或子目录下面）的文件，聊天框继承最上级那个 AI」。另外，
;;;      随回合带给模型的还有**当前页面**那块正文 —— 但只有它跟盘上那份不一样时
;;;      （还没落盘的临时缓冲区、或者改过还没保存的文件），见 CURRENT-PAGE-CONTEXT。
;;;   3. **回合在别的线程上跑**。dsh 这个移植里回合是同步的（没有事件循环，见 dsh 的
;;;      log.md §4.4），在编辑器线程上跑就等于把**整个编辑器**冻住 —— 比原来冻一个
;;;      独立窗口更糟。所以：先记下用户那条并立刻重画，把真正阻塞的那一半丢到另一个
;;;      线程，回来再重画一次（见 SEND-CHAT-MESSAGE）。
;;;
;;; 输入走编辑器的命令循环，而**按键去哪张表查是每轮重新求值的**
;;; （`FRAME:FIND-APPLICABLE-COMMAND-TABLE`，见 gui.lisp 与 esclados 的顶层循环：
;;; `(COMMAND-TABLE FRAME:APPLICABLE-COMMAND-TABLE)` 就在循环体里）。所以「点面板那一行
;;; 就能直接打字」是这样做的：面板的输入行被点中时把一个开关打开，命令循环从下一轮起
;;; 就去查 CHAT-INPUT-TABLE —— 那张表把可打印字符绑到「往聊天输入行里追加一个字」。
;;;
;;; 这棵树里 `READ-GESTURE` 读的那串事件是整个 frame 共享的（不是每个窗格一份），所以
;;; 不能给输入行另起一个读取线程 —— 实测那样做时聊天会把打字全吃掉、编辑器一个字都
;;; 收不到。唯一的读取者是命令循环，这里只是换一下它查哪张表。
(cl:in-package #:eikonal.clim.base)

;;; ---------------------------------------------------------------------------
;;; 面板上的两个窗格
;;; ---------------------------------------------------------------------------

;;; 对话面板。它混 PANE-MIXIN（与文本窗格一样）：frame 的 EXECUTE-FRAME-COMMAND :AFTER
;;; 会把刚执行的命令记到当前窗格上，而那个写入口只有 PANE-MIXIN 有 —— 不混的话每条命令
;;; 都会报 NO-APPLICABLE-METHOD。
;;;
;;; :DISPLAY-TIME T（默认值）而不是 :COMMAND-LOOP 是**必须**的（2026-10-08 改）：
;;;
;;; McCLIM 那边这块窗格的重画规则是（见 frames.lisp 的 REDISPLAY-FRAME-PANE）：
;;; PANE-NEEDS-REDISPLAY 的值就是这里的 :DISPLAY-TIME，而重画一次之后**会把它落回 NIL**
;;; —— 除非那个值是 :COMMAND-LOOP 或 :NO-CLEAR。所以
;;;
;;;   * :COMMAND-LOOP = **每执行一个命令都重画一遍** —— 打字就是每按一个键一遍；
;;;   * T = 第一遍画出来后就不再自动画，等显式刷新（REFRESH-CHAT-TRANSCRIPT 那几处）。
;;;
;;; 原来这里是 :COMMAND-LOOP，短对话时看不出来，会话长到几十条、几千字（这里多半是汉字，
;;; 这个 SDL2 软件端口画一个汉字约 0.37MS）之后，每按一个键都要把整段对话重放一遍：
;;; 实测 34 条 / 3190 字时一次重放 1155MS，而真正插入那个字只要 5MS —— 于是「输入卡顿
;;; 很严重」（聊天输入框与编辑区都一样，因为两块窗格共用一个 frame 的重画）。
;;;
;;; 增量重画（:INCREMENTAL-REDISPLAY T + 显示函数里的 UPDATING-OUTPUT）在这里**靠不住**：
;;; 实测「不强制」的那条路（frames.lisp 里走 REDISPLAY 旧记录）画不出**新追加**的消息
;;; （墨迹一点没变），而强制重画又总是整段重放。所以这里干脆不用增量，只靠显式刷新 ——
;;; 面板内容只在 FOLLOW 那几处变（回合开始/结束、追加一条、切标签、开新对话）。
;;; 对话区正文离面板**左右边沿**各留的空白（像素）。面板铺满整幅时正文原来一直贴到窗口
;;; 左右边上（只有折叠行、你自己那两条各自还留了右边一截），用户 2026-10-16 要「显示区域
;;; 离左右边界稍微留一点距离」。做法是给窗格一条 **TEXT-MARGINS**（CLIM 的页区 = 视口再
;;; 往里缩这么多），于是左沿、自动换行的右沿、Markdown 分隔线、靠右的折叠行 / 你的消息
;;; 全都跟着走，不必在每条绘制路里各自补空格。
;;;
;;; **左边当前是 16**：用户 2026-10-16 看过 32 那一档之后要「离左右两边边界的空白宽度减半」，
;;; 于是 32 → 16。
;;;
;;; **右边另加一档 +CHAT-TRANSCRIPT-RIGHT-INK-SLACK+**：CLIM 的换行是**按一条条输出记录**
;;; 算的，一行里有几段样式不同的 run（行内代码、链接、加粗）时，最后那段的**墨**会探出页区
;;; 右沿几个像素。2026-10-16 换 Noto 字体后实测（offscreen 探针）：单段纯文本不探（最右的墨
;;; 落在页区里 6~7 像素），一行里带行内代码 / 链接那种**多段**的会探出 **8 像素**（1600 宽
;;; 面板下最右的墨到 x=1592，页区右沿 1584）。用户报「正式回答和右边边界撞上了」就是它。
;;; 右边多让这一档，页区右沿提前 8 像素，探出来的那几像素正好被吃掉，**看得见的右边界还是
;;; 16**、与左边一致 —— 这正是原来把整条边距加到 32 在办的事，只是不必把左边也一起加宽。
(defparameter +chat-transcript-side-margin+ (round (* 16 *ui-scale*)))

(defparameter +chat-transcript-vertical-margin+ (round (* 16 *ui-scale*))
  "对话区正文**上下**留的空白（像素）。

dsh web 的滚动区是 `padding:16px <左右>`（见它 ChatView 的 `.EvIC1a_scroll`），上下也各
留一档；面板原来只设了左右，上沿沿用 CLIM 的 5 像素默认值，于是第一条消息（尤其是你自己
那条带边框的）贴着窗格顶边，框的上边被裁掉。这里补成和左右同一档 **16**，上下都留出来。

CLIM 的 `TEXT-MARGINS` 对 `:top` 用 `:absolute`（离窗格顶边多少），对 `:bottom` 用
`:relative`（离窗格底边多少）—— 两个方向都写 `:absolute` 的话底沿会被钉在 y=16，页区
高度直接变负。")

(defparameter +chat-transcript-right-ink-slack+ (round (* 8 *ui-scale*))
  "右边额外让出的「墨外溢」余量（像素）：CLIM 逐输出记录换行时，一行里多段 run 的最后一段
最多探出页区右沿这么多（2026-10-16 实测 8）。见 +CHAT-TRANSCRIPT-SIDE-MARGIN+ 上的长注释。")

(defclass chat-transcript-pane (pane:pane-mixin eikonal.clim:application-pane) ()
  (:default-initargs
   :background eikonal.clim:+white+
   :text-style *info-pane-text-style*
   :end-of-line-action :wrap
   ;; 左右各让一档、右边再加一档墨外溢余量（见 +CHAT-TRANSCRIPT-SIDE-MARGIN+ 与
   ;; +CHAT-TRANSCRIPT-RIGHT-INK-SLACK+）：页区按这两个数缩，左沿、换行宽度、右沿
   ;; （STREAM-TEXT-MARGIN，靠右的东西拿它当基准）全都跟着走。上下也各让一档
   ;; （+CHAT-TRANSCRIPT-VERTICAL-MARGIN+）：第一项不贴着窗格顶边，最后一项下面也留出
   ;; 呼吸的空白，照 dsh web 滚动区那圈 16 像素。
   ;; **右边必须是 `:relative`**：CLIM 的 `:absolute` 在右沿上是「绝对 x 坐标」的意思，
   ;; 写成 `(:absolute 16)` 会把页区右沿钉在 x=16（实测页宽直接变 0、每行都折成一两个字）。
   :text-margins `(:left (:absolute ,+chat-transcript-side-margin+)
                   :top (:absolute ,+chat-transcript-vertical-margin+)
                   :right (:relative ,(+ +chat-transcript-side-margin+
                                         +chat-transcript-right-ink-slack+))
                   :bottom (:relative ,+chat-transcript-vertical-margin+))
   :display-function 'display-chat-transcript
   :display-time t
   :incremental-redisplay nil))

;;; 面板**底下那一行状态**：回合跑着的时候是「深度求索中，用时 12.3 秒」（每半秒走一格；
;;; 照 dsh web 的运行文案），跑完显示上一个回合的 token 用量与总时间（见
;;; DISPLAY-CHAT-STATUS）。它是**输出框（上面那块对话区）的最下面一行**：紧贴对话区
;;; scroller 的下缘，下面直接接输入框（2026-10-18 去掉了中间那条灰线）。
;;;
;;; 与对话区一样 :DISPLAY-TIME T：只在显式刷新时重画（回合线程每半秒排一条，见
;;; START-CHAT-CLOCK），所以底下这行写字不会带着整段对话一起重放。
(defclass chat-status-pane (pane:pane-mixin eikonal.clim:application-pane) ()
  (:default-initargs
   :background eikonal.clim:+white+
   :text-style *info-pane-text-style*
   :height *chat-status-height*
   :max-height *chat-status-height*
   :min-height *chat-status-height*
   :display-function 'display-chat-status
   :display-time t
   :incremental-redisplay nil))

;;; 输入框：一块**真文本窗格**，与编辑窗格同一类（所以光标、插入、退格、移动、
;;; 多行、C-k 这些全都走现成那套命令，一个字都不用另写），只是名字不同
;;; （'STUFF 留给编辑窗格，FIND-PANE-NAMED 会按名字找它）。它在面板底下占三行。
;;;
;;; 它不是迷你缓冲：没有「先起一个提示、再等一行」那回事 —— 点它就进去写，
;;; 按回车就发出去（见下面「输入框」一节）。
(defclass chat-input-pane (text-pane) ())

;;; 输入框**不画提示符**（用户 2026-10-19 要求去掉左边那个 `❯`）：正文和光标直接从
;;; 内边距起，与编辑窗格一样；空着时的「发消息…」占位提示照旧。

;; 定义在文件末尾（模式与它的构造函数在那边，紧挨着命令表读起来顺），这里先说一声。
(declaim (ftype (function (t) t) prepare-chat-input-buffer))

;; 模型问人时那个选择框画在 QUESTIONS.LISP 里（提问那一圈的逻辑都在那儿），这里也先说
;; 一声：CHAT.LISP 排在它前面编（见 eikonal.clim.asd 的 :serial t），可显示函数要调它。
(declaim (ftype (function (t t) t) chat-draw-question-choice))

;; 你的消息要**自己折行**才能保住右沿（见下面「你发的消息」那一节），折行器与实时思考框
;; 共用、定义在本文件靠后那一节。先声明一下，读的人不必往下翻才知道有这个函数。
(declaim (ftype (function (t t t) t) chat-wrap-lines))

;; 「页区右沿」那把小尺子定义在「你发的消息」那一节（紧挨 CHAT-PAGE-WIDTH），而折叠行那
;; 一节排在它前面就要用（摘要截到离右沿留白处为止）。同样先说一声。
(declaim (ftype (function (t) t) chat-page-right-edge))

;; 项的稳定身份（过程串取第一条消息）定义在「折叠项」那一节，比项区间的记录晚；先说
;; 一声，见 CHAT-TRANSCRIPT-NOTE-ITEM-REGION。
(declaim (ftype (function (t) t) chat-fold-item-key))

;; 输出面板那根光标的绘制 / 定位在 HANDLE-EVENT 之前那一节，而显示函数排在它前面。
(declaim (ftype (function (t t) t) chat-draw-transcript-cursor))

(defun make-chat-input-pane ()
  (let ((pane (eikonal.clim:make-pane 'chat-input-pane
                                      :name 'chat-input
                                      :left-gutter (make-gutter-pane)
                                      :default-view eikonal.clim:+textual-view+
                                      :width eikonal.clim:+fill+
                                      :height eikonal.clim:+fill+
                                      :display-time nil)))
    (setf (eikonal.clim:stream-recording-p pane) nil)
    (setf (eikonal.clim:stream-end-of-line-action pane) :allow)
    pane))

(defun make-chat-rack (frame)
  "把聊天面板搭出来：对话区在上、输入框在下，竖着摞在一个 rack 里（逻辑全在本文件）。

输入框那个缓冲区在这里造、模式在这里设、视图在这里挂。挂上的视图会被 ATTACH-VIEW
推给 `(BASE:VIEWS FRAME)`，而那张表就是「标签表」—— 所以 FRAME:BUFFERS 与 FRAME:WINDOWS
都要把输入框滤掉（见 GUI.LISP），否则面板底下那块会变成一个标签页。

**两个窗格都自带 scroller**：渲染代码假定窗格的父级就是 scroller（见 MAKE-SCROLLED-WINDOW）。
输入框的高度是三行，写长了它自己滚。"
  (let* ((transcript (eikonal.clim:make-pane 'chat-transcript-pane))
         (status (eikonal.clim:make-pane 'chat-status-pane))
         (input (make-chat-input-pane))
         (buffer (prepare-chat-input-buffer (make-new-buffer frame "*chat*")))
         ;; 宽要 min = max = 指定的宽：只写 :WIDTH 的话这一侧就成了「剩下多少给我多少」，
         ;; 分区之后文本区那块 rack 会被换成一个没有宽度提示的新 rack，布局引擎于是把
         ;; 多出来的空间全塞给面板（实测收成一块之后：面板 981、文本只剩 583）。
         ;;
         ;; **编辑区藏起来时面板铺满整幅**（EDITOR-VISIBLE-P，开窗默认就是藏）：宽度跟着
         ;; 定，否则面板只占左边 560、右边空一大块（见 SET-EDITOR-VISIBLE）。
         (width (if (frame-editor-visible-p frame) *chat-panel-width* *window-width*))
         (rack (eikonal.clim:make-pane 'vrack-pane
                                       :width width
                                       :max-width width
                                       :min-width width)))
    (setf (frame-chat-rack frame) rack
          (frame-chat-transcript frame) transcript
          (frame-chat-status frame) status
          (frame-chat-input frame) input
          (frame-chat-input-buffer frame) buffer)
    ;; 先设模式再造视图：视图是按缓冲区**当时**的模式给的（见 MAKE-VIEW-FOR-BUFFER）。
    (attach-view input (make-view-for-buffer buffer))
    ;; dsh web 的输入框在空着时有一行灰色占位提示；这里用短版「发消息…」，输入一个字
    ;; 就消失，退光又回来（见 LOW-LEVEL DRAW-LINE 里的 LINE-PLACEHOLDER）。
    (setf (view-placeholder (eikonal.clim:stream-default-view input))
          "发消息…")
    (eikonal.clim:sheet-adopt-child
     rack (eikonal.clim:scrolling (:height *chat-scroll-height* :scroll-bar nil)
             transcript))
    ;; 状态那行紧贴对话区（scroller）的下缘，**中间不留缝**：对话是折行的，那条 12 像素的
    ;; 横条正好卡在对话区与状态行之间 —— 于是「对话 / 状态」看着像两截，状态行倒像是输入框
    ;; 那一块的头（用户要的是「输出框的最下方」）。**上下滑动块也不要**（用户要求，对话区与
    ;; 输入框两条都是，见下面输入框那一处）。滚轮照走：滚动是 scroller 的 SCROLL-EXTENT 走
    ;; 视口那条路（见 mcclim 的 SCROLL-SHEET），不碰滚动条那个 gadget。
    (eikonal.clim:sheet-adopt-child rack status)
    ;; 状态行下面直接就是输入框；用户 2026-10-18 要去掉原先那条 2 像素灰分隔线。
    ;; 输入框照 dsh web 的 composer 做一张圆角卡片：四周留 8 像素、1 像素淡灰边。
    ;; 卡片总高仍是 *CHAT-INPUT-HEIGHT*（子 scroller 少 18），所以
    ;; *CHAT-SCROLL-HEIGHT* 不用动，对话区高度与原来一样。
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
  (let ((anchor (chat:chat-session-anchor session)))
    (if anchor
        (namestring anchor)
        "（没有锚点）")))

(defun chat-message-label (message)
  "一条消息前面的那个词，按它的种类来。"
  (case (chat:chat-message-kind message)
    (:reasoning "思考：")
    (:tool-call "工具：")
    (:tool-result (if (chat:chat-message-error-p message) "工具报错：" "工具结果："))
    (:question "问题：")
    (:error "处理失败：")
    ;; 回合被人打断（C-c C-c）：照 dsh web 的 message.stopped 写「已停止」。
    (:interrupt "已停止：")
    (t (if (eq (chat:chat-message-role message) :user) "你：" "dsh："))))

(defparameter +chat-composer-border-ink+ (eikonal.clim:make-gray-color 0.76)
  "输入框那张卡片的 1 像素边框色（dsh web 的 composer 有一圈很淡的边）。0.86 时在
白底上几乎看不见，0.80 在真窗里仍偏淡（2026-10-17 真窗截图），改成 0.76。")

(defparameter +chat-composer-inset+ (round (* 16 *ui-scale*))
  "输入框卡片**左边**离面板左沿的留白（像素）。照 dsh web 的
`--dsh-composer-side-clearance: 16px`；2026-10-17 从 8 改成 16。")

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
`max-height` 永远是 `+FILL+`（见 McCLIM 的 `compose-space`），于是窗口一拉高，vrack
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
    (eikonal.clim:dispatch-repaint
     pane (eikonal.clim:make-bounding-rectangle 0 0 width height))))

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
   :ink +chat-composer-border-ink+))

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

(defmethod eikonal.clim:handle-repaint :around ((pane chat-input-pane) region)
  "输入窗格重绘完（包括视图把改到的那一行清掉、重画）之后，再把卡片四角的弧补上。

边框的直边画在 composer 上、在输入窗格外面，输入的行级清除碰不到；**圆角**那一段
（半径 10~16 像素）却落在输入窗格的矩形里，composer 先画、子窗格随后按自己的白底
重画，弧就被盖掉了 —— 用户 2026-10-19 报「输入框的四个角没了」在 1.0 缩放下一直是
这个原因（0.625 下子窗格的重绘顺序偶尔反过来，看上去像是好的）。所以四角改在**输入
窗格**的重绘收尾再画一遍：这是 `:around` 的 `CALL-NEXT-METHOD` 之后，视图的 `:after`
也跑完了，弧一定在文字层之上。

输入窗格上方还留着一行**白空隙**（让开第一行的反白光标块），那一行在输入窗格的矩形
**外面**，只画在 pane 上会被裁掉；所以再在 composer 上补一遍，只补输入矩形**外面**
的点（`EXCLUDE`），不会压到输入框里的字。"
  (declare (ignore region))
  (call-next-method)
  (let* ((viewport (ignore-errors (eikonal.clim:sheet-parent pane)))
         (scroller (and viewport (ignore-errors
                                   (eikonal.clim:sheet-parent viewport))))
         (composer (and scroller (ignore-errors
                                   (eikonal.clim:sheet-parent scroller)))))
    (when (typep composer 'chat-composer-pane)
      (multiple-value-bind (outer-l outer-t outer-r outer-b
                            inner-l inner-t inner-r inner-b)
          (chat-composer-ring-device-rect composer)
        (when outer-l
          (let* ((radius +chat-composer-radius+)
                 ;; 输入窗格的设备矩形：白圈上边（INNER-T）下面那一行起。
                 (exclude (list inner-l (1+ inner-t) inner-r inner-b))
                 (draw (lambda (target exclude)
                         (chat-draw-composer-corner-ring
                          target (+ outer-l radius) (+ outer-t radius)
                          -1 -1 radius :exclude exclude)
                         (chat-draw-composer-corner-ring
                          target (- outer-r radius) (+ outer-t radius)
                          1 -1 radius :exclude exclude)
                         (chat-draw-composer-corner-ring
                          target (+ outer-l radius) (- outer-b radius)
                          -1 1 radius :exclude exclude)
                         (chat-draw-composer-corner-ring
                          target (- outer-r radius) (- outer-b radius)
                          1 1 radius :exclude exclude))))
            ;; 先画在输入窗格上（行级清除之后、文字之上），再在 composer 上补上
            ;; 输入矩形外面的那几像素（白空隙那一行与最外那一列）。
            (funcall draw pane nil)
            (let ((medium (eikonal.clim:sheet-medium composer)))
              (eikonal.clim:with-sheet-medium (medium composer)
                (let ((old-clip (eikonal.clim:medium-clipping-region medium)))
                  (unwind-protect
                       (progn
                         (setf (eikonal.clim:medium-clipping-region medium)
                               (eikonal.clim:sheet-region composer))
                         (funcall draw composer exclude))
                    (setf (eikonal.clim:medium-clipping-region medium)
                          old-clip)))))))))))

(defmethod eikonal.clim:handle-repaint :after ((pane chat-composer-pane) region)
  "在留白的内沿画一圈圆角边框，再画卡片底下三道很淡的阴影线。

**边框不能画在输入窗格上**（2026-10-19 从 `CHAT-INPUT-PANE` 挪回来）：输入框每打一个字，
视图就把改到的那一行整行宽清掉再重画（见 view/fundamental/view.lisp 的
REPLAY-OUTPUT-RECORD，B 步 `MEDIUM-CLEAR-AREA` 的框是 `LEFT..RIGHT` 一整行宽），画在输入
窗格里的边框于是被一条一条吃掉 —— 用户 2026-10-19 报「输入框有字时上边界不见了」就是
第一行被清掉那一条。画在 composer 的留白环上则不在输入窗格的可见区里，行级清除碰不到。

2026-10-18 曾把边框挪进输入窗格，因为 scroller 子窗格盖住了画在外层的上沿与四角。现在
边框画在 **scroller 子窗格的外面**（子窗格从 `INSET+1` 起，边框在 `INSET`），子窗格的
背景与重绘都不会盖到它。

边框是**两个填充的圆角矩形**（外圈描边色 + 内圈白）而不是一条描边线：描边在分数坐标上
会抗锯齿摊成两行半透明的灰，宽窄还随布局抖动（用户 2026-10-19 报「边界消失 / 变淡」的
一半原因）。两个填充矩形都对齐到 viewport 的设备像素（见 CHAT-COMPOSER-RING-DEVICE-RECT），
边框就永远是整整一像素、0.76 的灰。内圈的白只在重绘区域里盖住卡片内部，子窗格随后按
同一条重绘区域重画，所以不会吃掉输入框里的字。"
  (declare (ignore region))
  (multiple-value-bind (x1 y1 x2 y2)
      (eikonal.clim:bounding-rectangle* (eikonal.clim:sheet-region pane))
    (multiple-value-bind (outer-l outer-t outer-r outer-b
                          inner-l inner-t inner-r inner-b)
        (chat-composer-ring-device-rect pane)
      (if outer-l
          (let ((radius +chat-composer-radius+))
            (eikonal.clim.extensions:draw-rounded-rectangle*
             pane
             (chat-sheet-x-at-device-x pane outer-l)
             (chat-sheet-y-at-device-y pane outer-t)
             (chat-sheet-x-at-device-x pane outer-r)
             (chat-sheet-y-at-device-y pane outer-b)
             :radius radius
             :filled t
             :ink +chat-composer-border-ink+)
            (eikonal.clim.extensions:draw-rounded-rectangle*
             pane
             (chat-sheet-x-at-device-x pane inner-l)
             (chat-sheet-y-at-device-y pane inner-t)
             (chat-sheet-x-at-device-x pane inner-r)
             (chat-sheet-y-at-device-y pane inner-b)
             :radius (max 1 (1- radius))
             :filled t
             :ink eikonal.clim:+white+)
            ;; 两个填充矩形已经把四条**直边**画成一像素；圆角那圈被内圈白的抗锯齿洗淡，
            ;; 这里按设备像素补回四个 45° 的弧（见 CHAT-DRAW-COMPOSER-CORNER-RING）。
            (when (and (>= (- outer-r outer-l) (* 2 radius))
                       (>= (- outer-b outer-t) (* 2 radius)))
              (chat-draw-composer-corner-ring
               pane (+ outer-l radius) (+ outer-t radius) -1 -1 radius)
              (chat-draw-composer-corner-ring
               pane (- outer-r radius) (+ outer-t radius) 1 -1 radius)
              (chat-draw-composer-corner-ring
               pane (+ outer-l radius) (- outer-b radius) -1 1 radius)
              (chat-draw-composer-corner-ring
               pane (- outer-r radius) (- outer-b radius) 1 1 radius)))
          ;; 布局早期（viewport 还没挂）：照旧画一条线，下一帧就会被填充版替掉。
          (eikonal.clim.extensions:draw-rounded-rectangle*
           pane
           (+ x1 +chat-composer-inset+)
           (- (+ y1 +chat-composer-inset-y+) 1)
           (- x2 +chat-composer-right-inset+)
           (- y2 +chat-composer-inset-y+)
           :radius +chat-composer-radius+
           :filled nil
           :ink +chat-composer-border-ink+
           :line-thickness 1)))
    ;; 卡片底下三道很淡的横线，近似 dsh composer 的 elevation 阴影（不做高斯模糊）。
    ;; 0.93/0.95/0.97 在真窗里几乎看不见，改成 0.90/0.92/0.94。
    (loop for step from 1 to 3
          for level in '(0.90 0.92 0.94)
          do (eikonal.clim:with-drawing-options
                 (pane :ink (eikonal.clim:make-gray-color level))
               (eikonal.clim:draw-line*
                pane
                (+ x1 +chat-composer-inset+ +chat-composer-radius+)
                (+ y2 (- +chat-composer-inset-y+) step)
                (- x2 +chat-composer-right-inset+ +chat-composer-radius+)
                (+ y2 (- +chat-composer-inset-y+) step)
                :line-thickness 1)))))

(defparameter +chat-fold-ink+ (eikonal.clim:make-gray-color 0.50)
  "**过程噪音**（思考 / 工具调用 / 工具结果 / 打断）用的灰：折叠行那一行、展开后的正文、
实时思考框都是它。

原来是 CLIM 的 `+GRAY+`（0.7451，偏「银灰」）。用户 2026-10-15 报「折叠的消息灰色有点淡」
—— 白底上太浅、读着费劲。这里换成自定的中灰 0.50：比正文黑淡（过程噪音不该抢正文的风头），
但读得清。想再深/再浅改这一个数就行（正文黑与报错红都不动）。")

(defun chat-message-ink (message)
  "一条消息用什么颜色画：**报错是红的**（`:error` 那种，以及带 error-p 的「工具报错」），
别的工具过程（思考、工具调用、没出错的工具结果）是折叠灰（见 +CHAT-FOLD-INK+），
问题显眼一点，正文是黑的。"
  (case (chat:chat-message-kind message)
    (:error eikonal.clim:+red+)
    (:tool-result (if (chat:chat-message-error-p message)
                      eikonal.clim:+red+
                      +chat-fold-ink+))
    ((:reasoning :tool-call :interrupt) +chat-fold-ink+)
    (:question eikonal.clim:+blue+)
    (t eikonal.clim:+black+)))

(defun chat-message-text-style (message)
  "用户那条与别的消息同一档正文字重（`:ROMAN`），只靠**靠右 + 浅蓝填充**跟回答分开；别的都随
窗格默认样式。

原来用户那条是 `:BOLD`（与回答分开）。用户 2026-10-16 说「字体不用黑体」——他指的是自己
那条的字重，别的都不动：粗体看着太「黑」、和框一起显得重。正文字重统一之后，用户消息的
身份由排版（靠右、浅蓝填充、时间跟在下面）给，不靠字重。"
  (if (eq (chat:chat-message-role message) :user)
      (eikonal.clim:make-text-style :fix :roman *font-size*)
      *info-pane-text-style*))

;;; ---------------------------------------------------------------------------
;;; 长消息（含思考）：略缩框
;;; ---------------------------------------------------------------------------
;;;
;;; 模型想什么、工具调用的参数与工具结果都可以很长（一个回合几十上百行，会话里工具结果
;;; 能到几万字），全铺在面板上会把对话挤没，也让每次整段重画去排那几十万字符。所以**要
;;; 折的消息一律画成一个框**：默认略缩成一行摘要（单条是「[图标] 标题 · 一句话总结」，那句
;;; 总结由本地模型现生成、等待时先显示正文第一句的本机预览，见 CHAT-FOLD-ITEM-SUMMARY），
;;; **点那个框**展开成全文，再点一下收回。展开状态按**消息对象**记（同一个会话
;;; 里可以只展开你关心的那几段）；键盘另有 `C-x t` 一条「全部展开 / 全部收起」。
;;;
;;; **一串过程内容里还能逐行展开**（用户 2026-10-13 要的，照 dsh web 的行级 DisclosureRow）：
;;; 两个正式回答之间的东西并成一个框（见 CHAT-TRANSCRIPT-ITEMS）—— 具体说是**助手两段
;;; 正文之间**（正式回答与中间叙述都不折，都会把串截断，见 CHAT-MESSAGE-DEFAULT-FOLD-P），
;;; 整串收着时只有一行总账；
;;; 点开整串之后，里面**每一条**各是一个自己的折叠行（图标 + 标题 · 摘要），**作为整串框
;;; 的兄弟接在它下面**、缩进 16 像素（套在里面会拿到局部坐标，点击撞不上 —— 见
;;; CHAT-DRAW-FOLDED），点哪条翻哪条。串自己的状态与成员各自的状态分开两张表
;;; （*CHAT-EXPANDED-GROUPS* / *CHAT-EXPANDED-MESSAGES*）。
;;;
;;; 那一行不跟耗时（2026-10-15 起照 DSH 默认：它的单行没有耗时，用时在回合那一级）；
;;; 原来那句「（点一下展开 / 收起）」用户嫌它没用，早去掉了，之后一直靠行尾那个箭头表示
;;; 「这里能点」——**2026-10-15 连箭头也去掉了**（用户要的）。于是这一行**没有任何「能点」
;;; 的视觉提示**了，只剩点上去会翻；可点区域不受影响，命中只看 y（见 CHAT-FOLDED-REGION-AT）。
;;;
;;; 折哪些、摘要写什么由**语言中立那一层**判断（EIKONAL.CHAT 的
;;; CHAT-MESSAGE-DEFAULT-FOLD-P / CHAT-MESSAGE-FOLD-SUMMARY，见 code/chat/fold.lisp）：
;;; **助手写的正文一律整段铺开** —— 正式回答（助手那步没有工具调用的 text，FINAL-P）与
;;; **中间叙述**（模型在两步工具调用之间写的说明）都不折、也不并进过程块（用户 2026-10-15
;;; 要「中间叙述不折叠，也不放进折叠框」）；**要折的只有过程噪音** —— 思考、工具调用与
;;; 结果；报错、打断、系统消息也不折（DSH 默认把 turn-error 当独立节点），它们整段显示、
;;; 也把过程串截断；你的消息与模型提问照旧整段显示。一串要折的内容里含报错时框画成红色
;;; （见 CHAT-FOLD-ITEM-INK）。这里只管画框、记区间、翻状态 —— 思考框那套原样推广过来。
;;;
;;; **回合跑着时也折，只是先不并串**（用户 2026-10-13 改的口径）：会话状态是 `:RUNNING`
;;; 时，判断在语言中立那一层不并串（CHAT-TRANSCRIPT-ITEMS 的 `:RUNNING` 关键字），每条过程
;;; 各自成一项、由 CHAT-DRAW-ITEM 各折成**自己那一行**摘要；收尾那一下才并成最终那一条
;;; 总账。模型正在生成的那段思考另有一个固定一行的实时框（见 CHAT-DRAW-LIVE-REASONING）。
;;;
;;; 点得到哪一块，靠显示时记下的纵向区间：面板每次整段重画，画每个框 / 每条成员行之后
;;; 取**它那条输出记录**的外接矩形，得到 (item y1 y2)（不是文本光标，理由见
;;; CHAT-DRAW-FOLDED）；HANDLE-EVENT 拿点击的 y 去撞这些区间（有多个同时盖住时取最矮
;;; 那条，见 CHAT-FOLDED-REGION-AT），于是成员行不会跟整串那行总账抢点击。

(defvar *chat-expanded-messages* (make-hash-table :test #'eq)
  "已经展开的略缩消息（消息对象 → T）。表一开始是空的，也就是**默认全部略缩**。

按消息对象认（EQ），不按位置：会话里追加新消息、面板整段重画都不会让某一段的展开状态
跑到别段身上。思考与长消息**共用这一张表**（同一套机制，不另开一份状态）；过程串自己的
展开状态另有一张（见 *CHAT-EXPANDED-GROUPS*）。")

(defvar *chat-expanded-groups* (make-hash-table :test #'eq)
  "已经展开的**过程串**（键 = 那一串的第一条消息 → T）。与 *CHAT-EXPANDED-MESSAGES* 分开记。

分开是必须的：串的键一直是它的第一条消息（串往后长时第一条稳定），而串展开之后**那一条
自己**也是一行、也能单独点开（见 CHAT-DRAW-FOLDED-MEMBER）——两件事要是共用一格状态，
点整串与点第一行就成了同一个开关。")

(defvar *chat-folded-regions* (make-hash-table :test #'eq)
  "面板 → 最近一帧里每个略缩框 / 成员行的纵向区间 (item y1 y2)。

ITEM 是一条消息或一串过程内容（见 CHAT-DRAW-FOLDED 与 CHAT-DRAW-FOLDED-MEMBER）。一串
展开后，那行总账与里面各成员行**各记一个区间**（成员是它的兄弟、画在下面，互不重叠）。
显示函数整段重画，所以它在开头把这条面板的清空、边画边记；HANDLE-EVENT 只用这一份
（不是每次点击都重新算一遍布局）。")

;;; 输出面板上那根光标（2026-10-19 用户要的「光标能放到输出面板上移动、停在折叠框上
;;; 按 Tab 展开」，同日又报「只能在行首」）**不能靠文本光标**：面板是一块
;;; application-pane，画的是一段段输出记录，没有缓冲区、没有 point。它自己的锚是
;;; **项 + 项内第几行 + 行内第几个字**（见 GUI.LISP 的 CHAT-TRANSCRIPT-CURSOR-KEY /
;;; -LINE / -COLUMN），而项画在屏幕上的 y 与行里的字宽只有在画完才知道 ——
;;; 所以每画完一项就记一条区间（见 CHAT-DRAW-TRANSCRIPT-ITEMS），光标位置再从那一项的
;;; 输出记录里反查出来（见本文件「面板光标的文本坐标」那一节）。
;;;
;;; 区间存**向量**不存表：一次整段重放几百项，逐项 NCONC 是平方复杂度；追加那条路
;;; （回合跑着时只续画尾巴）也只 VECTOR-PUSH-EXTEND 一下。
;;;
;;; 每条是 `(KEY ITEM Y1 Y2)`：KEY 是项的稳定身份（过程串取第一条消息，单条就是消息
;;; 自己，见 CHAT-FOLD-ITEM-KEY）—— 整段重放时过程串那个列表对象是**新 cons 的**，
;;; 拿 ITEM 本身当锚会在每次重画后跟丢；ITEM 留着给 Tab 翻状态用。
(defvar *chat-transcript-item-regions* (make-hash-table :test #'eq)
  "面板 → 最近一帧里每一项的 (KEY ITEM Y1 Y2)，按绘制顺序（向量）。")

(defun chat-transcript-regions (pane)
  "PANE 这一帧的项区间向量；还没画过就给 NIL。"
  (gethash pane *chat-transcript-item-regions*))

(defun chat-transcript-note-item-region (pane item y1 y2)
  "记下刚才画完的一项：KEY / ITEM / 上下沿。整段重放与续画尾巴共用这一条路。"
  (let ((regions (gethash pane *chat-transcript-item-regions*)))
    (unless regions
      (setf regions (make-array 0 :adjustable t :fill-pointer 0)
            (gethash pane *chat-transcript-item-regions*) regions))
    (vector-push-extend (list (chat-fold-item-key item) item y1 y2) regions)
    regions))

(defun chat-message-expanded-p (message)
  "这条消息现在是不是展开的。"
  (and (gethash message *chat-expanded-messages*) t))

(defun set-chat-message-expanded (message expanded)
  "把这条消息设成展开 / 略缩，返回它现在是不是展开的。"
  (if expanded
      (setf (gethash message *chat-expanded-messages*) t)
      (remhash message *chat-expanded-messages*))
  (chat-message-expanded-p message))

(defun toggle-chat-message (message)
  "把这条消息在展开 / 略缩之间翻一下，返回翻完之后的状态。"
  (set-chat-message-expanded message (not (chat-message-expanded-p message))))

(defun chat-group-expanded-p (key)
  "这一串过程内容（KEY 是它的第一条消息）现在是不是展开的。"
  (and (gethash key *chat-expanded-groups*) t))

(defun set-chat-group-expanded (key expanded)
  "把这一串过程内容设成展开 / 略缩，返回它现在是不是展开的。"
  (if expanded
      (setf (gethash key *chat-expanded-groups*) t)
      (remhash key *chat-expanded-groups*))
  (chat-group-expanded-p key))

(defun toggle-chat-group (key)
  "把这一串过程内容在展开 / 略缩之间翻一下，返回翻完之后的状态。"
  (set-chat-group-expanded key (not (chat-group-expanded-p key))))

;;; 一个**折叠项**：要么是一条消息（很长的正文，或单独一条过程内容），要么是一串过程内容
;;; （见 EIKONAL.CHAT 的 CHAT-TRANSCRIPT-ITEMS —— 相邻的思考/工具调用/工具结果并成的一个
;;; 消息列表）。状态分两格记：**整串**一格（键是它的第一条消息，串是往后长的，第一条
;;; 稳定）、**每条成员消息**各一格（键就是它自己）。所以点开整串、再点开里面第一条，是
;;; 两个独立的开关。下面这几个是面板画框、命中与 `C-x t` 共用的那套。

(defun chat-fold-item-key (item)
  "折叠项 ITEM 的展开状态键：过程串取第一条消息，单条消息就是它自己。"
  (if (consp item) (first item) item))

(defun chat-fold-item-expanded-p (item)
  "这一项现在是不是展开的：过程串看串自己的状态，单条消息看它自己的。"
  (if (consp item)
      (chat-group-expanded-p (first item))
      (chat-message-expanded-p item)))

(defun set-chat-fold-item-expanded (item expanded)
  "把这一项设成展开 / 略缩，返回它现在是不是展开的。"
  (if (consp item)
      (set-chat-group-expanded (first item) expanded)
      (set-chat-message-expanded item expanded)))

(defun toggle-chat-fold-item (item)
  "把这一项在展开 / 略缩之间翻一下，返回翻完之后的状态。"
  (if (consp item)
      (toggle-chat-group (first item))
      (toggle-chat-message item)))

(defun chat-fold-item-summary (item &key context)
  "这一项的那行摘要。

**一条过程行**是「标题 · 一句话总结」：那句总结由本地模型现生成（见 EIKONAL.CHAT 的
CHAT-MESSAGE-SUMMARY）；还没生成好、或者这台机器没开本地模型时，先显示正文**第一句**的
本机预览（CHAT-SUMMARY-PREVIEW），生成好之后回调会请面板重画、换成模型那句。CONTEXT 随
生成请求一起排队（界面传 frame），见 CHAT-REGISTER-SUMMARY-UPDATED-HOOK。

不用等模型：dsh 那侧的 system prompt 要求模型**第一句先给总结**（见
code/chat/dsh/dsh.lisp），所以这条本机预览通常本来就是那一步的总结。

**一串过程内容**走合并摘要（CHAT-PROCESS-GROUP-SUMMARY，例如「已完成 · 3 次工具调用 · 5 条消息」）
—— 总账只报计数，不给它逐句总结（2026-10-15 起照 DSH 默认笔法）。"
  (if (consp item)
      (chat:chat-process-group-summary item)
      (let ((summary (or (chat:chat-message-summary item :context context)
                         (chat:chat-summary-preview item))))
        (format nil "~a · ~a"
                (chat:chat-message-display-title item)
                (if (zerop (length summary)) "（空）" summary)))))

(defun chat-fold-item-ink (item)
  "这一项用什么颜色画框：一串里**只要含报错就红**（整段之间藏过错误，摘要一行看不出全部，
  红色是最省事的一眼提示）；别的过程串是灰的；单条消息按它自己（见 CHAT-MESSAGE-INK）。"
  (cond
    ((consp item)
     (if (some (lambda (message)
                 (or (eq (chat:chat-message-kind message) :error)
                     (chat:chat-message-error-p message)))
               item)
         eikonal.clim:+red+
         +chat-fold-ink+))
    (t (chat-message-ink item))))

;; 下面这几个 `chat-reasoning-*` 是**旧名字**，现在只包一层：思考框那套的行为与阈值一个
;; 字节没改（dev/audits/check-chat-reasoning.lisp 与 probe-chat-panel 直接按这些名字验），
;; 只是底下跟长消息共用同一份展开状态与同一张区间表。

(defun chat-reasoning-expanded-p (message)
  "这条思考现在是不是展开的（CHAT-MESSAGE-EXPANDED-P 的旧名字）。"
  (chat-message-expanded-p message))

(defun set-chat-reasoning-expanded (message expanded)
  "把这条思考设成展开 / 略缩（SET-CHAT-MESSAGE-EXPANDED 的旧名字）。"
  (set-chat-message-expanded message expanded))

(defun toggle-chat-reasoning (message)
  "把这条思考在展开 / 略缩之间翻一下（TOGGLE-CHAT-MESSAGE 的旧名字）。"
  (toggle-chat-message message))

(defun chat-reasoning-summary (text)
  "思考正文的略缩说法：「N 行 / M 字」。

现在由 EIKONAL.CHAT 的 CHAT-TEXT-FOLD-SUMMARY 算（长消息摘要用的是同一个，免得两处
数法漂开）；旧名字留着，审计按它验。"
  (chat:chat-text-fold-summary text))

(defun reasoning-messages (session)
  "SESSION 里所有思考消息，按时间顺序。"
  (remove-if-not (lambda (message) (eq (chat:chat-message-kind message) :reasoning))
                 (chat:chat-session-messages session)))

(defun foldable-messages (session)
  "SESSION 里所有**要折的消息**，按时间顺序。

判断在语言中立那一层（CHAT-MESSAGE-DEFAULT-FOLD-P）：助手正文（正式回答与中间叙述）/
你的消息 / 模型提问不算，其余一律算。现在**每条过程行各算一个**（面板展开一串之后，
每行都能单独点开，见 CHAT-DRAW-FOLDED-MEMBER），所以 `C-x t` 会把整串里每一条也一起翻。"
  (remove-if-not #'chat:chat-message-default-fold-p
                 (chat:chat-session-messages session)))

(defun foldable-groups (session)
  "SESSION 里所有**过程串**的键（串的第一条消息），按时间顺序。

串自己的展开状态记在 *CHAT-EXPANDED-GROUPS* 上（见 CHAT-GROUP-EXPANDED-P），与成员各自
的状态分开；`C-x t` 也要翻整串，所以单列这一批。"
  (let ((keys '()))
    (dolist (item (chat:chat-transcript-items (chat:chat-session-messages session)))
      (when (consp item) (push (first item) keys)))
    (nreverse keys)))

(defun set-all-chat-message-expanded (session expanded)
  "把 SESSION 里每条要折的消息、以及每个过程串都设成展开 / 略缩，返回 EXPANDED。"
  (dolist (message (foldable-messages session))
    (set-chat-message-expanded message expanded))
  (dolist (key (foldable-groups session))
    (set-chat-group-expanded key expanded))
  (and expanded t))

(defun toggle-all-chat-message-expanded (session)
  "全部展开 / 全部收起：**只要还有收着的就全展开**，否则全收起。

收着的既可能是某条过程行，也可能是某个过程串（串收着时里面的行根本看不见），所以两批
都要看。这样一下是「都给我看」、再一下是「都收起来」，不会翻出一堆半开半合的状态。"
  (set-all-chat-message-expanded
   session
   (or (some (lambda (message) (not (chat-message-expanded-p message)))
             (foldable-messages session))
       (some (lambda (key) (not (chat-group-expanded-p key)))
             (foldable-groups session)))))

(defun set-all-chat-reasoning-expanded (session expanded)
  "把 SESSION 里每一条思考都设成展开 / 略缩（旧名字；只作用于思考消息）。"
  (dolist (message (reasoning-messages session))
    (set-chat-message-expanded message expanded))
  (and expanded t))

(defun toggle-all-chat-reasoning (session)
  "思考的「全部展开 / 全部收起」（旧名字；只作用于思考消息）。"
  (set-all-chat-reasoning-expanded
   session
   (some (lambda (message) (not (chat-reasoning-expanded-p message)))
         (reasoning-messages session))))

;;; ---------------------------------------------------------------------------
;;; 过程行前面那个图标（照 dsh web 的工具行）
;;; ---------------------------------------------------------------------------
;;;
;;; dsh web 每一行是「[图标] 标题 · 摘要 [chevron]」，行首那个图标是 ui-primitives 里
;;; 14–16 px 的**线稿**（VARIANT_ICONS：search=放大镜、read=带横线的文档框、bash=圆角框里的
;;; `>_`、write/edit=铅笔、code=井号、others=四角星；另加 web_search=子午线地球、
;;; reasoning=**交织的环结**（+ 中心一点）、todo_write=清单、提问=圈里的问号）。
;;;
;;; 面板原来拿一个字符顶替它们（⚛ ⌕ ⊕ ▤ ❯ ✎ λ ✦），而字符做不出地球、方框终端、文档框与
;;; 清单 —— 两边一直对不上（用户 2026-10-17：「图标和 dsh web 仍然没有对齐」）。现在这些
;;; 图标是**照那些 SVG 的几何在 16×16 网格上画**的，见 CHAT-ICONS.LISP：这里只负责给
;;; 「哪一档」（CHAT-MESSAGE-DISPLAY-CATEGORY）与把那 16 px 方框排进这一行。
;;;
;;; 图标画在**一条输出记录**里再挂到输出历史（CHAT-DRAW-CATEGORY-ICON-RECORD）：直接画的
;;; 墨不进输出历史，面板一滚动或重绘就没了（同 CHAT-DRAW-USER-MESSAGE-BORDER 那条实测）。

;;; ---------------------------------------------------------------------------
;;; 折叠行的排版：图标 + 标题 · 摘要，靠左一行，超宽截断
;;; ---------------------------------------------------------------------------
;;;
;;; 用户 2026-10-15 定的样子：**行首图标比正文显眼**（见 CHAT-ICONS.LISP 的 16 px 方框）、
;;; **不画边框**、**最右边的箭头去掉**。那之前是 2026-10-13 定的一套：[图标] 标题 · 摘要 …
;;; （空格顶开）箭头贴最右、整条外面套一个圆角框。箭头是这一行里唯一要贴右沿的东西，它一去，
;;; 「用空格把摘要顶开、让整行写满」那半截也跟着去 —— 现在就是靠左的一段文字。
;;;
;;; **行宽缩到文字宽度，点击不受影响**：命中只看 y（见 CHAT-FOLDED-REGION-AT，它不碰 x），
;;; 一行里点哪儿都翻这一项，所以不必再撑满整行去凑可点区域。
;;;
;;; 摘要可能很长（模型那句一般短；本机预览**不设字数上限** —— 正文第一句多长就多长，用户
;;; 2026-10-16 要的「显示长度根据面板宽度来定，不用提前省略号」），放不下就按**像素**截断
;;; 补「…」—— 不能让它自己折行：窗格的 `:END-OF-LINE-ACTION` 是 `:WRAP`，折出来的续行从
;;; 窗格左沿起排，行首那个图标就对不上了。截到哪儿为止由 +CHAT-FOLD-RIGHT-MARGIN+ 说了算。
;;;
;;; **边框不画了，那条框记录还得留着**：这一项的纵向区间（y1 y2）只有它给，点击就靠它
;;; （见 CHAT-DRAW-FOLDED 的注释）。所以还是拿 SURROUNDING-OUTPUT-WITH-BORDER 建记录，只是
;;; 让描边一笔不落：`:filled t` 时 McCLIM 那两遍画法都不描边（bordered-output.lisp 里
;;; `:rounded` 那两条 —— over 那一遍被 `(and (not filled) …)` 挡掉，under 那一遍用的是
;;; **窗格自己的背景色**），面板底是白的，白底上填白＝看不见。

(defparameter +chat-fold-right-margin+ (round (* 56 *ui-scale*))
  "折叠行右侧给面板边沿留的空白（像素）—— 见这一节的注释。

原来这个数是给**框的右沿**留的：用户 2026-10-15 两次提「太贴着边」，而那圈边框自己还往外
撑一截、顶开的空格又只能整格取整，于是离屏量出来 12 时框右沿直接落在窗格右沿上、32 时只剩
14 像素（怎么加都不动），56 是实测选的。**2026-10-15 边框去掉之后**「框贴着边」这回事没有
了，值照旧留着：它是现在唯一的用处 —— 长摘要截到离右沿这么远为止，别顶到窗格边上。")

(defun chat-string-width (stream string)
  "STRING 在 STREAM 上有多宽（像素）。量不到按 0 算 —— **宁可当它很窄，别当它很宽**：
  反过来会把模型名挤出窗格，那正是「窗口一缩模型名就不见了」。"
  (or (ignore-errors (eikonal.clim:stream-string-width stream string)) 0))

(defun chat-fold-fit (stream string max-width)
  "把 STRING 截到不超过 MAX-WIDTH 像素；截了补一个「…」。MAX-WIDTH 非正给空串。"
  (if (<= (chat-string-width stream string) max-width)
      string
      (let* ((ellipsis "…")
             (budget (max 0 (- max-width (chat-string-width stream ellipsis))))
             (out (make-string-output-stream))
             (used 0))
        (loop for char across string
              for width = (or (ignore-errors
                               (eikonal.clim:stream-character-width stream char))
                              0)
              while (<= (+ used width) budget)
              do (write-char char out)
                 (incf used width))
        (concatenate 'string (get-output-stream-string out) ellipsis))))

(defun chat-fold-pad-string (stream pixels)
  "一串宽度尽量接近 PIXELS 的空格（宁可少一个也不越过右沿）。"
  (let ((space-width (or (ignore-errors
                          (eikonal.clim:stream-character-width stream #\Space))
                         0)))
    (if (<= space-width 0)
        ""
        (make-string (max 0 (floor pixels space-width)) :initial-element #\Space))))

(defun chat-draw-fold-line (pane category text)
  "在当前行画一条折叠摘要：CATEGORY（可能是 NIL）那一档的图标画在行首，TEXT 接着画，然后换行。

图标是**画**出来的、占 +CHAT-ICON-BOX+ 见方一个方框（见 CHAT-ICONS.LISP）：dsh web 的
行首就是那套 16 px 线稿，字符做不出地球、方框终端、文档框与清单，两边因此对不上
（用户 2026-10-17 要的）。这一笔先收成一条输出记录再挂上去 —— 直接画不进输出历史，
面板一滚就没了（同 CHAT-DRAW-USER-MESSAGE-BORDER 那条实测）。

**不画箭头、也不拿空格顶到右沿**（用户 2026-10-15 要的，见这一节的注释）：这一行没有要贴
右沿的东西了，就是靠左的一段。TEXT 放不下就按**像素**截断补「…」（CHAT-FOLD-FIT），截到
离右沿 +CHAT-FOLD-RIGHT-MARGIN+ 为止；不能让它自己折行 —— 窗格是 `:END-OF-LINE-ACTION`
`:WRAP`，折出来的续行从窗格左沿起排，行首那个图标就对不上了。

图标那一截的宽度是**方框的宽度**（+CHAT-ICON-BOX+，不是字宽），预算照它算。"
  (multiple-value-bind (x0 y0)
      (eikonal.clim:stream-cursor-position pane)
    ;; 右沿取页区的**绝对 x**（CHAT-PAGE-RIGHT-EDGE）：页区左右都让了一档，拿页宽当右沿
    ;; 会把左边那一档漏掉、预算偏窄（摘要被截早）。原来这里正是拿页宽减光标的 x。
    (let* ((right (chat-page-right-edge pane))
           (inner (max 80 (- right (max 0 x0) +chat-fold-right-margin+)))
           (gap (max 1 (chat-string-width pane " ")))
           (icon-width (if category +chat-icon-box+ 0))
           (shown (chat-fold-fit pane text
                                 (max 0 (- inner icon-width (if category gap 0))))))
      (when category
        ;; 方框在**整行高**里居中。光标 y 是这一行的**顶**、不是基线（McCLIM 的
        ;; STREAM-CURSOR-MOTION 把基线放在 `y + ascent`；2026-10-19 实测字号 16 时
        ;; ascent=18.56、行高=25.17），所以偏移取 (行高 - 方框) / 2 再加到 y 上。
        ;; 原来是 (ascent - 方框) / 2 **减**到 y 上，图标就比正文高 6~10 像素
        ;; （用户 2026-10-19 报「折叠框的图标位置稍微偏上」）。
        (let* ((style *info-pane-text-style*)
               (line-height (eikonal.clim:stream-line-height pane :text-style style))
               (offset (round (- line-height +chat-icon-box+) 2)))
          (chat-draw-category-icon-record pane category x0 (+ y0 offset)))
        (eikonal.clim:stream-increment-cursor-position pane (+ +chat-icon-box+ gap) 0))
      (format pane "~a~%" shown))))

(defun chat-draw-message-unfolded (pane message &key label)
  "把一条消息的全文写出来。LABEL 为真时先写它那个**行内前缀**（「dsh：」「问题：」，
  见 CHAT-MESSAGE-LABEL）—— 走这条路的只有**本来就不折**的那几种消息（助手正文（正式
  回答与中间叙述）、模型提问，见 GUI 的 CHAT-DRAW-ITEM）。**你的消息不在这里**：它靠右
  画、还带一行时间，走 CHAT-DRAW-USER-MESSAGE。要折的过程行（收尾后的成员行、或回合
  跑着时的那一列过程行）各自有一个折叠行，前缀在那里画（见 CHAT-DRAW-FOLDED-MEMBER）；
  单条过程内容展开时正文也不写前缀（框上那行摘要已经报过是哪一种、也画过图标了）。

**助手的正常回答走本地富文本**（与 CHAT-DRAW-MESSAGE 同一条路）；过程性的那些按原文整段
画（它们本来就不是给人「读」的正文）。"
  (eikonal.clim:with-text-style (pane (chat-message-text-style message))
    (eikonal.clim:with-drawing-options (pane :ink (chat-message-ink message))
      (let ((text (string-right-trim '(#\Newline #\Return)
                                     (chat:chat-message-text message))))
        ;; 过程行的图标 + 标题（照 dsh web）由 CHAT-DRAW-FOLDED-MEMBER 画；这里只可能是
        ;; 不折的那几种消息，恢复它们原本的行内前缀（原来这里误写成了图标 + 标题，于是
        ;; 正式回答顶上会多出「• 中间叙述」，2026-10-13 行级折叠这一批改回来）。
        (when label
          ;; dsh web 的出错行前面是一个红点（`turnErrorRow` 的 `turnErrorDot`）；这里用一个
          ;; 小一号的 `●` 文本，而不是直接 DRAW-CIRCLE* —— 直接画在窗格上的墨不进输出历史，
          ;; 一滚就没了（同 CHAT-ICONS.LISP 那条实测）。
          (when (eq (chat:chat-message-kind message) :error)
            (eikonal.clim:with-text-style
                (pane (eikonal.clim:make-text-style nil nil 14))
              (eikonal.clim:with-drawing-options (pane :ink (chat-message-ink message))
                (format pane "● "))))
          (format pane "~a" (chat-message-label message)))
        (if (chat-markdown-message-p message)
            (chat-draw-markdown pane message text)
            (format pane "~a~%" text))))))

;;; ---------------------------------------------------------------------------
;;; 你发的消息：整块靠右，发送时间跟在正文下面
;;; ---------------------------------------------------------------------------
;;;
;;; 用户 2026-10-15 要的：自己发的那条在面板上**靠右**显示，并且带上发送时间；2026-10-16
;;; 又要「我输入的内容用浅蓝色框住」；2026-10-18 进一步要求**只要填充、不要边框**，于是整块
;;; 填一层很淡的浅蓝（见 +CHAT-USER-MESSAGE-FILL-INK+）；同日又说「字体不用黑体」——那条的
;;; 正文字重从粗体改回常规（见 CHAT-MESSAGE-TEXT-STYLE），身份全靠靠右 + 框 + 下面的时间。
;;; 面板仍是纯文本流（没有填色气泡），所以「靠右」这样落实：正文先按可用宽度**自己折行**，
;;; 再整块贴到面板右沿 —— 每行的左沿对齐（块内仍是左对齐），块的右沿与 dsh 那边靠左的正文
;;; 形成对照。一行一行各自右对齐（行尾齐、行首参差）也能叫靠右，可多行正文读起来是散的，
;;; 所以取「整块靠右、块内左对齐」。
;;;
;;; 折行**不能交给窗格自己**：对话区的 :END-OF-LINE-ACTION 是 :WRAP，自动折出来的续行从
;;; 窗格左沿起排，右沿就保不住了。所以像折叠行那样先量宽、再自己写（CHAT-WRAP-LINES 是
;;; 实时思考框那套现成的：按像素贪心折、保留原有换行）。宽度按消息那一档样式量 —— 量宽用
;;; 什么样式就得用什么样式画，不然右沿会漂。
;;;
;;; 时间取自消息自己的时间戳（CHAT-MESSAGE-TIMESTAMP，落盘会 round-trip）：**画在正文
;;; 下面**、只写 `HH:MM`，不写「你」（用户 2026-10-16 要的：我输入的内容不用写「你」，
;;; 时间放内容下面）；旧会话里没有这一格就**整行不画**，不硬编一个时间、也不留占位。
;;; 取的是**本机时区的墙上时间**（DECODE-UNIVERSAL-TIME 不传时区）—— 面板是给人看的，
;;; 人看的是自己墙上的钟。
;;;
;;; 框**不套在正文外面画**（不用 SURROUNDING-OUTPUT-WITH-BORDER）：那会把正文收进一条记录
;;; 里，里面的坐标变成**局部坐标**（见 CHAT-DRAW-FOLDED 的实测），探针与别处量正文位置靠
;;; 的又正是顶层记录的外接矩形。所以正文照旧是顶层记录，框另画（见
;;; CHAT-DRAW-USER-MESSAGE-BOX）：左右按**正文块**算，别按记录量（前导空格也在记录里，
;;; 按记录量框会撑到页区左沿）。**框自己是一条顶层输出记录**，不是直接画在镜像上 ——
;;; 直接画的那几像素不进输出历史，面板一滚就没了（2026-10-16 用户报「没有蓝色框」的原因）。

(defparameter +chat-user-message-right-margin+ (round (* 20 *ui-scale*))
  "你的消息**正文**右边给面板边沿留的空白（像素）。

折叠行那边留 56（见 +CHAT-FOLD-RIGHT-MARGIN+，那是给长摘要截到哪儿为止留的）；你的消息
这里留 20。**2026-10-16 起这条消息外面多了一圈浅蓝边框**（见
+CHAT-USER-MESSAGE-BORDER-INK+），框自己还往外撑 +CHAT-USER-MESSAGE-BORDER-PADDING-X+
像素（14），所以边框离面板右沿其实只剩 6 像素 —— 还是留着了一档，正文没变、靠右的量法
（CHAT-PAGE-RIGHT-EDGE 减这个数）也没变。")

(defparameter +chat-user-message-max-width-fraction+ 0.82
  "你的消息最多占可用宽度的几分之几。

不留这一块空当的话，长消息会铺满整幅、右沿贴着边，「靠右」就看不出来了。0.82 是「短
消息本来就靠右、长消息也留出左边一截」的折中，也正好是 dsh web userStack 的 82% 上限；
算出来是像素，不是字符数。2026-10-17 从 0.85 改成 0.82。")

(defparameter +chat-user-message-fill-ink+ (eikonal.clim:make-rgb-color 0.93 0.96 1.00)
  "你自己那条消息的**浅蓝填充**色（用户 2026-10-16 先要框、2026-10-18 又明确「只要填充
不要边框」）。

填充要很淡：0.93/0.96/1.00 在白底上是一层看得出的浅蓝，正文黑、时间灰都不动；不画任何
描边。要更深/更浅改这一个数就行。")

(defparameter +chat-user-message-border-padding-x+ (round (* 14 *ui-scale*))
  "框的左右两条边离正文各留多少像素（见 CHAT-DRAW-USER-MESSAGE 画的圆角矩形）。
2026-10-17 从 12 改成 14，向 dsh 用户气泡的 16px 横向内边距靠。")

(defparameter +chat-user-message-border-padding-y+ (round (* 5 *ui-scale*))
  "框的上下两条边离正文各留多少像素（见 CHAT-DRAW-USER-MESSAGE 画的圆角矩形）。

上下仍是 5：上面只有对话区 16 像素的上边距，再大框的上边就贴到窗格顶了（见
+CHAT-TRANSCRIPT-VERTICAL-MARGIN+）。")

(defparameter +chat-user-message-border-radius+ (round (* 20 *ui-scale*))
  "框的圆角半径（像素）。7 是 CLIM 默认值，看着还是个直角框；dsh web 的用户气泡是
`--dsw-radius-xl: 20px`（正文 14px），面板正文 26 仍取同一个 token，不按字号放大 ——
再大就会把一条正文框成胶囊。2026-10-17 从 16 改成 20。")

(defun chat-user-message-p (message)
  "这条是不是**你自己发**的那条：`:USER` 的正文（面板把它靠右画，见 CHAT-DRAW-USER-MESSAGE）。"
  (and (eq (chat:chat-message-role message) :user)
       (eq (chat:chat-message-kind message) :text)))

(defun chat-format-message-time (message)
  "这条消息的发送时间，写成 `HH:MM`（本机时区）；没有时间戳（旧会话）就是 NIL。

**纯函数**：给定时间戳就只做格式化，审计直接调它 —— 时间显示不必靠真时钟才能验。"
  (let ((stamp (chat:chat-message-timestamp message)))
    (when stamp
      (multiple-value-bind (second minute hour) (decode-universal-time stamp)
        (declare (ignore second))
        (format nil "~2,'0d:~2,'0d" hour minute)))))

(defun chat-page-width (stream)
  "面板这一块可用的行宽（像素）：STREAM-LINE-WIDTH；量不到或小得不像话按 600。

这是**宽**，不是右沿的坐标 —— 页区左右都让了一档、右边还多让一档墨余量（见
+CHAT-TRANSCRIPT-SIDE-MARGIN+ 与 +CHAT-TRANSCRIPT-RIGHT-INK-SLACK+），
要靠右定位得用 CHAT-PAGE-RIGHT-EDGE。Markdown 分隔线那种只问「多宽」的地方才用它。"
  (let ((page (ignore-errors (eikonal.clim.extensions:stream-line-width stream))))
    (if (and page (numberp page) (> page 80)) page 600)))

(defun chat-page-right-edge (stream)
  "面板页区的**右沿绝对 x**（像素）：STREAM-TEXT-MARGIN；量不到就退回页宽加左边距。

靠右的东西（折叠行摘要截到哪儿为止、你的消息贴哪条边）要的是右沿本身，不是页宽：
页区左右都让了一档、右边还多让一档墨余量（见 +CHAT-TRANSCRIPT-SIDE-MARGIN+ 与
+CHAT-TRANSCRIPT-RIGHT-INK-SLACK+），拿页宽当右沿会把左边让出的那
一段漏掉，于是算出来的右沿偏左、留白比常量说的大。STREAM-TEXT-MARGIN 在 CLIM 里就是
页区外接矩形的 max-x，正好是它。"
  (let ((margin (ignore-errors (eikonal.clim:stream-text-margin stream))))
    (if (and margin (numberp margin) (> margin 80))
        margin
        (+ (chat-page-width stream) +chat-transcript-side-margin+))))

(defun chat-user-message-drawn-extent (pane y-before)
  "你自己那条消息这一块占的**纵向**范围，返回 (VALUES Y1 Y2)；两把尺子都在流坐标里。

**不能按「输出历史里第几条子记录」量**（2026-10-17 用户报长会话里框没了）：输出历史是棵
`STANDARD-TREE-OUTPUT-HISTORY`，`OUTPUT-RECORD-CHILDREN` 的顺序**不是绘制顺序** —— 长会话
里这条消息的文本记录落在下标中间（实测 541 条消息、183 条顶层记录，它在第 69 条），照
「画之前记下条数 N、之后取下标 ≥ N」量到的是别人的记录，框于是画到几百像素以上的旧消息
那儿：实测框记录在 y≈4552，而这条消息在 y≈9425，所以可视区里一个浅蓝像素都没有。
（短会话里碰巧下标就是绘制顺序，所以旧探针没抓到。）

改成量**光标 y**：Y-BEFORE 是画之前那个 y（正文块的上沿），画完正文与时间之后当前光标 y
就是这一块的下沿（正文最后一行 `~%` 之后落在下一行顶上＝时间那行的下沿）。两把尺子都在
流坐标里，与文本记录的外接矩形是同一个坐标系。"
  (values y-before (nth-value 1 (eikonal.clim:stream-cursor-position pane))))

(defun chat-draw-user-message-box (pane x1 y1 x2 y2)
  "把你自己那条消息的**浅蓝填充**画成一条**顶层输出记录**（不含正文；坐标是流坐标）。

**为什么必须走记录**：`DRAW-ROUNDED-RECTANGLE*` 在这个窗格上画出来的墨**不进输出历史**
（2026-10-16 实测：顶层记录里只有文本记录，没有矩形那条）—— 它只挂在「画的那一瞬间」的
镜像上，面板一滚动或重绘就被擦掉、再也画不回来。长会话里发一条消息面板就会滚，于是填充
当场消失。所以这一笔用 `WITH-OUTPUT-TO-OUTPUT-RECORD` 收进一条记录、再
`STREAM-ADD-OUTPUT-RECORD` 挂到输出历史：滚动重放时填充跟着正文一起重画。

**填在正文之前画**：这条记录先挂上，正文/时间随后写在它上面；否则填充会把字盖住。
**只填充、不描边**：用户 2026-10-18 明确「只要填充不要边框」。"
  (let* ((type 'eikonal.clim:standard-sequence-output-record)
         (record
           (eikonal.clim:with-output-to-output-record (pane type)
             (eikonal.clim.extensions:draw-rounded-rectangle*
              pane x1 y1 x2 y2
              :ink +chat-user-message-fill-ink+
              :radius +chat-user-message-border-radius+
              :filled t))))
    (eikonal.clim:stream-add-output-record pane record)
    record))

(defun chat-draw-user-message (pane message)
  "把**你自己发**的那条画在面板**右边**、整块垫在**淡蓝填充**上：正文是一整块贴右沿的
段落，**下面**跟一行发送时间（用户 2026-10-16 要的「我输入的内容用浅蓝色框住」，
2026-10-18 又明确「只要填充不要边框」，墨色见 +CHAT-USER-MESSAGE-FILL-INK+）。

右沿 = 页区右沿（CHAT-PAGE-RIGHT-EDGE） - +CHAT-USER-MESSAGE-RIGHT-MARGIN+；正文的可用宽
再乘 +CHAT-USER-MESSAGE-MAX-WIDTH-FRACTION+（长消息留出左边一截）。正文自己折行（见
CHAT-WRAP-LINES），整块的左沿 = 右沿 - 块宽，每行补空格顶到那个左沿 —— 所以多行正文在
块内仍是左对齐，读起来不散。

**框不套在正文外面画**：`SURROUNDING-OUTPUT-WITH-BORDER` 会把正文收进一条记录里，那条记录
里的坐标是**外层记录的局部坐标**、跟面板的流坐标不是一回事（折叠框那套踩过，见
CHAT-DRAW-FOLDED 的注释）；探针与别处量正文位置靠的又正是**顶层**记录的外接矩形，套起来会
把它们全带偏。所以框另画成**单独一条顶层输出记录**（见 CHAT-DRAW-USER-MESSAGE-BOX），
正文照旧是顶层记录。框的上下沿按**光标 y**（见 CHAT-USER-MESSAGE-DRAWN-EXTENT：**不能按
顶层子记录的下标**量，那个顺序不是绘制顺序）加一圈内边距算，左右两条边按**正文块**算
（`块左沿 - +PADDING-X+` 到 `右沿 + +PADDING-X+`），不是按记录的外接矩形 —— 前导空格也在
记录里，按记录量会把框撑到页区左沿。

时间那一行只写 `14:32`（**不写「你」**，用户 2026-10-16 要的），用灰色画、右沿与正文
一致、跟在正文**下面**；那条消息没有时间戳（旧会话）就整行不画。"
  ;; 先收一下文本记录：下面要用**画之前的光标 y**当上沿（见
  ;; CHAT-USER-MESSAGE-DRAWN-EXTENT）。
  (eikonal.clim:stream-close-text-output-record pane)
  (multiple-value-bind (x0 y0)
      (eikonal.clim:stream-cursor-position pane)
    (let* ((edge (chat-page-right-edge pane))
           (right (max 40 (- edge +chat-user-message-right-margin+)))
           (room (max 40 (- right x0)))
           (avail (max 40 (floor (* room +chat-user-message-max-width-fraction+))))
           (text (string-right-trim '(#\Newline #\Return)
                                    (chat:chat-message-text message))))
      ;; 正文按消息那一档样式量宽、折行（见本函数注释）。
      (eikonal.clim:with-text-style (pane (chat-message-text-style message))
        (let* ((lines (or (chat-wrap-lines pane text avail) (list "")))
               (block (reduce (lambda (width line)
                                (max width (chat-string-width pane line)))
                              lines :initial-value 0))
               (indent (max 0 (- right x0 block)))
               (pad (chat-fold-pad-string pane indent))
               (left (+ x0 (chat-string-width pane pad)))
               ;; 时间那一行用**它自己那一档样式**量宽（不跟着正文）：量宽用什么样式就得用
               ;; 什么样式画，不然量出来的左沿会漂 —— 短消息时时间可能比正文还宽，那时框的
               ;; 左沿得让给时间（见 TIME-LEFT）。
               (time (chat-format-message-time message))
               (time-width (if time
                               (eikonal.clim:with-text-style (pane *info-pane-text-style*)
                                 (chat-string-width pane time))
                               0))
               (time-left (max x0 (- right time-width)))
               (content-left (min left time-left))
               ;; 填充的上下沿先按行高估：正文行数 × 正文行高 + 时间那一行；画在正文
               ;; 之前，文字才会盖在填充上面。
               (text-height (max 1 (or (ignore-errors
                                         (eikonal.clim:stream-line-height pane))
                                       0)))
               (time-height (if time
                                (eikonal.clim:with-text-style (pane *info-pane-text-style*)
                                  (max 1 (or (ignore-errors
                                               (eikonal.clim:stream-line-height pane))
                                             0)))
                                0))
               (fill-top (- y0 +chat-user-message-border-padding-y+))
               (fill-bottom (+ y0 (* (max 1 (length lines)) text-height)
                                time-height
                                +chat-user-message-border-padding-y+)))
          (chat-draw-user-message-box
           pane
           (- content-left +chat-user-message-border-padding-x+)
           fill-top
           (+ right +chat-user-message-border-padding-x+)
           fill-bottom)
          ;; 正文：每行前面补空格，把整块顶到右边那个左沿（块内左对齐）。
          (eikonal.clim:with-drawing-options (pane :ink (chat-message-ink message))
            (dolist (line lines)
              (if (zerop (length line))
                  (terpri pane)
                  (format pane "~a~a~%" pad line))))
          ;; 时间那一行：跟在正文**下面**、只写 `HH:MM`（**不写「你」**，用户 2026-10-16
          ;; 要的），不跟着正文（时间不该抢正文），右沿与正文一致；没有时间戳就整行不画。
          (let ((time-pad (when time
                            (eikonal.clim:with-text-style (pane *info-pane-text-style*)
                              (chat-fold-pad-string
                               pane (max 0 (- right x0 (chat-string-width pane time))))))))
            (when time
              (eikonal.clim:with-text-style (pane *info-pane-text-style*)
                (eikonal.clim:with-drawing-options (pane :ink eikonal.clim:+gray+)
                  (format pane "~a~a~%" time-pad time)))))
          ;; 光标挪到填充下沿：后面的内容才会排在填充下面，不压在填充的下边上。
          (setf (eikonal.clim:stream-cursor-position pane)
                (values x0
                        (max (nth-value 1 (eikonal.clim:stream-cursor-position pane))
                             fill-bottom))))))))

(defun chat-draw-folded-member (pane message)
  "把一串过程内容里的**一条**画成它自己的折叠行（照 dsh web 的 DisclosureRow）。

略缩时是「[图标] 标题 · 一句话总结」（图标放大一档、不画边框、行尾也没有箭头 —— 用户
2026-10-15 要的样子，见「折叠行的排版」那一节）—— 总结是本地模型现生成的（见
CHAT-FOLD-ITEM-SUMMARY）；展开时那行下面跟这条的全文。区间按**这条消息**记进
*CHAT-FOLDED-REGIONS*，于是点它只翻这一条；整串那行总账另有自己的区间（见
CHAT-FOLDED-MEMBER 的调用者 CHAT-DRAW-FOLDED）—— 点整串那行才翻整串。

只在外层那一串**已经展开**时才会被画到（收着时整串只剩一行总账）。它是整串框的**兄弟**
（顶层记录，坐标就是流坐标；套在里面会拿到局部坐标，点击撞不上，见 CHAT-DRAW-FOLDED 的
注释）。整串自己的展开状态另记在 *CHAT-EXPANDED-GROUPS* 上，与这一条的状态分开。"
  (let ((expanded (chat-message-expanded-p message)))
    (eikonal.clim:stream-close-text-output-record pane)
    (multiple-value-bind (cx cy)
        (eikonal.clim:stream-cursor-position pane)
      (declare (ignore cy))
      (let* ((frame (eikonal.clim:pane-frame pane))
             (summary (or (chat:chat-message-summary message :context frame)
                          (chat:chat-summary-preview message)))
             (record
               (eikonal.clim:with-drawing-options (pane :ink (chat-message-ink message))
                 ;; `:filled t` 是「留着记录、别描边」：白底填白看不见，见「折叠行的排版」一节。
                 (eikonal.clim:surrounding-output-with-border
                     (pane :shape :rounded :padding-x 6 :padding-y 2 :filled t)
                   (chat-draw-fold-line
                    pane
                    (chat:chat-message-display-category message)
                    (format nil "~a · ~a"
                            (chat:chat-message-display-title message)
                            (if (zerop (length summary)) "（空）" summary)))
                   (when expanded
                     (chat-draw-message-unfolded pane message))))))
        ;; 收掉文本记录，框记录这时才在流坐标里（见 CHAT-DRAW-FOLDED 的注释）。
        (eikonal.clim:stream-close-text-output-record pane)
        (multiple-value-bind (x1 y1 x2 y2)
            (eikonal.clim:bounding-rectangle* record)
          (declare (ignore x1 x2))
          (push (list message y1 y2) (gethash pane *chat-folded-regions*))
          ;; 光标挪到框下沿：下一条成员 / 后面的内容排在它下面。
          (setf (eikonal.clim:stream-cursor-position pane) (values cx y2)))))))

(defun chat-draw-folded (pane item)
  "把一项要略缩的内容画成一个框：略缩时框里只有一行摘要，展开时框住全文。

ITEM 要么是一条消息（很长的正文，或单独一条过程内容），要么是一串过程内容（相邻的思考/
工具调用/工具结果并成的一个消息列表，见 EIKONAL.CHAT 的 CHAT-TRANSCRIPT-ITEMS）。合并之后
两个回答之间只占**一个**框、报个总账（见 CHAT-FOLD-ITEM-SUMMARY）；展开时框里一条条按
时间顺序各画成一个**自己的折叠行**（见 CHAT-DRAW-FOLDED-MEMBER，行级展开是用户
2026-10-13 要的）。展开状态按**项**记：整串一格（*CHAT-EXPANDED-GROUPS*）、每条成员
各一格（*CHAT-EXPANDED-MESSAGES*），两者分开（见 *CHAT-EXPANDED-GROUPS* 的注释）。

摘要那一行由界面按语言中立那一层造（见 CHAT-FOLD-ITEM-SUMMARY）：单条过程行是「[图标]
标题 · 一句话总结」（总结由本地模型现生成，等待时先显示本机预览），串起来那块是
CHAT-PROCESS-GROUP-SUMMARY 的总账。这一行的**样子**由 CHAT-DRAW-FOLD-LINE 与「折叠行的
排版」那一节说了算（图标放大一档、不画边框、没有行尾箭头 —— 用户 2026-10-15 定的）；
墨色：过程串是灰的，单条按它自己的颜色（见 CHAT-FOLD-ITEM-INK）。展开时一串里的每一条各
画成一个自己的折叠行（见 CHAT-DRAW-FOLDED-MEMBER），**作为整串框的兄弟接在它下面**、缩进
16 像素 —— 不套在整串框里面：内层记录的坐标是外层记录的局部坐标（见下），点击撞的是流
坐标。

**两处区间**：整串那行总账一个区间（只有那一行高）、里面每条成员各自一个（画在它下面，
互不重叠）。命中取**最矮**那条（见 CHAT-FOLDED-REGION-AT）：点总账那行翻整串，点某条
成员翻那一条。

**可点现在没有任何视觉提示**：原来那句「（点一下展开 / 收起）」用户嫌没用先去了，
2026-10-15 连箭头也去了（见「折叠行的排版」那一节）—— 只剩点上去会翻。这一段原来还写着
「耗时顺带画在箭头旁边、算不出来就只留箭头」，那个 `CHAT-FOLD-ITEM-DURATION` 如今源码里
已经没有调用者了（用时显示的正主在回合那一级），一并删掉，免得有人照着它去找一个不存在的
函数。

顺带把框的纵向区间记进 *CHAT-FOLDED-REGIONS*（点击靠它命中）。区间直接取**框那条
输出记录**的外接矩形，**不靠文本光标** —— 在真窗口的重画路上光标靠不住（2026-10-09 实测）：

  1. `FINISH-OUTPUT` 在重画期间可能被推迟：`STREAM-FINISH-OUTPUT` 的 `:AROUND` 方法在
     `*CHANGING-STREAM*` 非 NIL 时把整件事压后，文本输出记录因此不收，
     `STREAM-CURSOR-POSITION` 读到的还是画框之前那个 y —— 于是每个框都记成同一个零高度
     区间，点它永远不中（原来那条「先 FINISH-OUTPUT 就好了」只在某些重画路上成立）。
  2. 就算改用 `STREAM-CLOSE-TEXT-OUTPUT-RECORD` 直接把文本记录收掉，`SURROUNDING-OUTPUT-
     WITH-BORDER` 插进来的那条框记录也**不会让文本光标往下走** —— 实测两个框画在同一行
     上（后一个 x 接着前一个），后面的正文跟着排到框右边。

  3. **记录套记录时坐标不是流坐标**：成员行要是画在整串那条框的 `WITH-OUTPUT-TO-OUTPUT-
     RECORD` 里面，它的外接矩形是**外层记录的局部坐标**（实测：整串 y=(727 891)，成员
     却是 (56 94)），拿它去撞点击的流坐标永远不中。所以成员行是整串框的**兄弟**，各是
     顶层记录。

所以这里：画完框先收掉文本记录（框记录这时才被摆进流坐标，外接矩形才是流坐标；在那之前
读到的是它自己的局部坐标，从负值起算），取它的 `y1`/`y2` 当区间，再把光标显式挪到框
下沿 —— 后面的内容（下一个框、正文）才会排在它下面。"
  (let ((expanded (chat-fold-item-expanded-p item))
        (messages (if (consp item) item (list item))))
    (eikonal.clim:stream-close-text-output-record pane)
    (multiple-value-bind (cx cy)
        (eikonal.clim:stream-cursor-position pane)
      (declare (ignore cy))
      (let* ((frame (eikonal.clim:pane-frame pane))
             (record
               (eikonal.clim:with-drawing-options (pane :ink (chat-fold-item-ink item))
                 ;; `:filled t` 是「留着记录、别描边」：白底填白看不见，见「折叠行的排版」一节。
                 (eikonal.clim:surrounding-output-with-border
                     (pane :shape :rounded :padding-x 6 :padding-y 4 :filled t)
                   ;; 单条过程行跟 dsh web 一样带自己的图标（串起来的那块不加 —— web 那块
                   ;; 总账行本来就没有图标，见 CHAT-DRAW-FOLDED 的注释）。图标与正文是**两段
                   ;; 分开画**的：图标那一截用放大一档的样式（见 CHAT-DRAW-FOLD-LINE）。
                   (chat-draw-fold-line
                    pane
                    (if (consp item) nil (chat:chat-message-display-category item))
                    (chat-fold-item-summary item :context frame))
                   (when (and expanded (not (consp item)))
                     ;; 单独一条：框上那行摘要已经报过是哪一种、也画过图标了，正文不再重复。
                     ;; 一串的成员**不画在这里** —— 它们要作为兄弟框接在整串下面画（理由见
                     ;; 函数注释里那条「内层记录是局部坐标」的实测）。
                     (chat-draw-message-unfolded pane (first messages)))))))
        ;; 收掉文本记录，框记录这时才在流坐标里（见函数注释）。
        (eikonal.clim:stream-close-text-output-record pane)
        (multiple-value-bind (x1 y1 x2 y2)
            (eikonal.clim:bounding-rectangle* record)
          (declare (ignore x1 x2))
          (push (list item y1 y2) (gethash pane *chat-folded-regions*))
          ;; 光标挪到框下沿：后面的内容排在框下面（不这么做会接着画在框右边）。
          (setf (eikonal.clim:stream-cursor-position pane) (values cx y2))
          ;; 一串展开：里面每条各画一个自己的折叠行，作为整串框的**兄弟**接在下面，右边
          ;; 缩进 16 像素表示从属。**不能套在整串框里面**：内层 `SURROUNDING-OUTPUT-WITH-
          ;; BORDER` 记录建在外层那条 `WITH-OUTPUT-TO-OUTPUT-RECORD` 的局部坐标里，它的
          ;; 外接矩形是局部坐标（实测：整串区间 y=(727 891)，成员却是 (56 94)），点击
          ;; 撞的是流坐标，套在里面永远不中。兄弟框各是顶层记录，坐标就是流坐标。
          (when (and expanded (consp item))
            (setf (eikonal.clim:stream-cursor-position pane) (values (+ cx 16) y2))
            (dolist (message messages)
              (chat-draw-folded-member pane message))
            ;; 收尾把 x 挪回这一项的左沿：后面的项不跟着缩进。
            (multiple-value-bind (ex ey)
                (eikonal.clim:stream-cursor-position pane)
              (declare (ignore ex))
              (setf (eikonal.clim:stream-cursor-position pane) (values cx ey)))))))))

;;; ---------------------------------------------------------------------------
;;; 模型此刻正在生成的思考：一行实时行（见 EIKONAL.CHAT 的会话实时槽）
;;; ---------------------------------------------------------------------------
;;;
;;; 轮询那条路只能看到**已经落盘**的消息，而助手那一步要整步跑完才落盘 —— 模型思考的
;;; 几十秒里面板本来是空的（只有底下那行「深度求索中」在走）。dsh 的流式分片
;;; （`:reasoning-delta`）由后端写进会话的实时槽（见 DSH 桥的 WATCH-LIVE-REASONING），
;;; 这里画出来：**不画框、只占一行**，一行里是「⚛ 思考（实时） · 最新那一行」思考（用户
;;; 2026-10-13 要的「思考框留一行滚动思考内容」；2026-10-16 又要「不显式把框画出来，只占
;;; 一行」—— 边框去掉、标题与内容并成一行，与折叠行同一档；再早是固定 6 行看尾部，中间还
;;; 试过整段铺开 —— 都作废）；那一步一落盘就清空、换成正式那条「思考」消息（回合收尾后折
;;; 进过程框，见 DSH 桥的 EMIT-TURN-ROWS）。
;;;
;;; 局部重画：这一行跟选择框（QUESTIONS.LISP）一样包在 UPDATING-OUTPUT 里并记下返回的
;;; 记录，刷新只 REDISPLAY 这一条，不整段重放对话面板 —— 实时内容每 0.25 秒来一段，
;;; 整段重放的代价全出在这儿（长会话尤其）。一行的高度不随内容变，重画的那块尺寸稳定，
;;; 成本比整段铺开时还低。

(defparameter +chat-live-reasoning-tail-chars+ 4000
  "折行前只看正文尾部这么多字符：框里只留一行，用不着每条分片都把整段思考重折一遍。")

(defvar *chat-live-reasoning-records* (make-hash-table :test #'eq)
  "面板 → 最近一帧画出来的那个实时思考框的**输出记录**（见 CHAT-DRAW-LIVE-REASONING）。
面板整段重画时重建，所以显示函数每次都把新的那条记进来；刷新只 REDISPLAY 这一条。

**它非空也是增量续画的一条闸**（见 REFRESH-CHAT-TRANSCRIPT-LIVE）：框在的时候新消息得插到
它前面，那条路不走。")

(defvar *chat-rendered-count* (make-hash-table :test #'eq)
  "面板 → 最近一次**整段重放**画了多少条会话消息。增量续画靠它算「这一帧新来了哪几条」
（见 REFRESH-CHAT-TRANSCRIPT-LIVE）。NIL = 还没整段重放过，只能回落整段。")

(defvar *chat-rendered-running-p* (make-hash-table :test #'eq)
  "面板 → 最近一次整段重放时回合在不在跑。只有**前后都在跑**才敢增量续画：回合收尾要把
本回合的过程行并成一条总账，那会改动前面已经画好的项，必须整段重放。")

(defun chat-wrap-lines (stream text width)
  "把 TEXT 按 WIDTH 像素贪心折成若干行，返回字符串列表。

**按字符折**（不是按词）：这里多半是中文，空格断不开；宽度现量（STREAM-CHARACTER-WIDTH），
量不到按 0 算。空行也保留 —— 模型的思考里有换行时，每一行的形状才对得上。"
  (let ((lines '())
        (buffer (make-string-output-stream))
        (line-width 0))
    (flet ((flush ()
             (push (get-output-stream-string buffer) lines)
             (setf line-width 0)))
      (loop for char across text
            do (cond
                 ((member char '(#\Newline #\Return))
                  (flush))
                 (t
                  (let ((char-width
                          (or (ignore-errors
                               (eikonal.clim:stream-character-width stream char))
                              0)))
                    (when (and (plusp line-width) (> (+ line-width char-width) width))
                      (flush))
                    (write-char char buffer)
                    (incf line-width char-width)))))
      (flush))
    (nreverse lines)))

(defun chat-live-reasoning-tail (text)
  "从尾部取够折出那一行的一截：先找 +CHAT-LIVE-REASONING-TAIL-CHARS+ 之后的第一个换行
（从那里起是新的一段），找不到就从那个位置切。"
  (let* ((limit +chat-live-reasoning-tail-chars+)
         (length (length text)))
    (if (<= length limit)
        text
        (let* ((start (- length limit))
               (newline (position #\Newline text :start start)))
          (subseq text (or newline start))))))

(defun chat-live-reasoning-line (stream text)
  "实时行要画的那**一行**：把尾部一截按窗宽折行，取最后一行（结尾的空行不算）。

用户 2026-10-13 要「思考框留一行滚动思考内容」：内容跟着最新那一行走，整行只有一行高
（2026-10-16 起边框也没了、标题并进这一行；原来固定 6 行看尾部，中间还试过整段铺开，
都作废）。取尾部一截再折是为了不为最后一行把整段思考重折一遍（见
+CHAT-LIVE-REASONING-TAIL-CHARS+）。"
  (let* ((page (ignore-errors (eikonal.clim.extensions:stream-line-width stream)))
         (width (if (and page (> page 80)) (- page 28) 600))
         (lines (chat-wrap-lines stream (chat-live-reasoning-tail text) width))
         (last-nonempty (position-if-not (lambda (line) (zerop (length line)))
                                         lines :from-end t)))
    (or (and last-nonempty (nth last-nonempty lines)) "")))

(defun chat-draw-live-reasoning (pane session)
  "把模型此刻正在生成的思考/回答画成**不画框、只占一行**的实时行。

思考与回答共用这一行：`agent/assistant-stream` 的 `:reasoning-delta` 先来，`:text-delta`
后到；两个槽哪个非空就画哪个（回答优先），标签随之写成「思考（实时）」或「回答（实时）」。
只有一行是这一版面板的排版约束：多行会在生成中不断改高度、把滚动位置和输入框往下推
（2026-10-16 定的一行，见 CHAT-LIVE-REASONING-LINE）；正式回答仍在那一步落盘后整段出现。

行整体包在 UPDATING-OUTPUT 里（固定 UNIQUE-ID），返回的记录记进
*CHAT-LIVE-REASONING-RECORDS*：刷新只 REDISPLAY 这一条（见 REFRESH-LIVE-REASONING）。
收尾与 CHAT-DRAW-FOLDED 同一套（收文本记录、取外接矩形、把光标挪到行下沿），否则后面的
内容会接着画在行右边。

**正文在更新块里现读会话的槽，不是外面传进来的字符串**：UPDATING-OUTPUT 的显示体是一段
闭包，REDISPLAY 时重跑它 —— 闭包捕获的字符串永远是建记录那一刻的旧值（实测局部刷新之后
抠出来的文本一直不动）。传进来的 SESSION 是个可变对象，重跑时读到的就是此刻的槽，与选择框
那套（QUESTIONS.LISP 捕获可变的 CHOICE）同一个道理。"
  (terpri pane)
  (eikonal.clim:stream-close-text-output-record pane)
  (multiple-value-bind (cx cy)
      (eikonal.clim:stream-cursor-position pane)
    (declare (ignore cy))
    (let ((record
            (eikonal.clim:updating-output (pane :unique-id 'chat-live-reasoning)
              (eikonal.clim:with-drawing-options (pane :ink +chat-fold-ink+)
                (let* ((answer (chat:chat-session-live-answer session))
                       (reasoning (chat:chat-session-live-reasoning session))
                       (answer-p (and answer (plusp (length answer))))
                       (text (if answer-p answer reasoning))
                       (category (if answer-p :text :think)))
                  ;; **不显式画框、只占一行**（用户 2026-10-16 要的，与折叠行同一套）：走
                  ;; CHAT-DRAW-FOLD-LINE，超宽按像素截断补「…」，不会自己折成第二行。
                  (chat-draw-fold-line
                   pane
                   category
                   (format nil "~a（实时） · ~a"
                           (if answer-p "回答" "思考")
                           (chat-live-reasoning-line pane text))))))))
      (eikonal.clim:stream-close-text-output-record pane)
      (setf (gethash pane *chat-live-reasoning-records*) record)
      (multiple-value-bind (x1 y1 x2 y2)
          (eikonal.clim:bounding-rectangle* record)
        (declare (ignore x1 x2 y1))
        (setf (eikonal.clim:stream-cursor-position pane) (values cx y2))))))

;;; ---------------------------------------------------------------------------
;;; 助手回答的富文本（本地 Markdown，不请云端模型）
;;; ---------------------------------------------------------------------------
;;;
;;; 模型用 Markdown 写回答（`**粗体**`、`*斜体*`、行内 `代码`、标题、列表、围栏代码、
;;; 引用、链接……）。面板不做完整的 Markdown 渲染，也**不请云端模型再转一遍** —— 解析在
;;; 本机做（EIKONAL.CHAT 的 CHAT-MARKDOWN-BLOCKS，语言中立、无窗可验），这里只按解析出来
;;; 的块与 run 分段画：粗体/斜体换字形、行内代码与代码块换颜色、链接蓝色、引用灰色、标题
;;; 加粗放大、列表加项目符号、分隔线一条灰线。
;;;
;;; **只对助手的正常回答这么做**（CHAT-MARKDOWN-MESSAGE-P）：用户那条、思考、工具过程、
;;; 报错照旧整段纯文本 —— 那些不是给人「读」的正文，转它们只会让日志更难认（过程性的那
;;; 些本来就是折起来的，展开也按原文看）。

(defun chat-markdown-message-p (message)
  "这条消息是不是「助手的正常回答」：只有这种消息渲染 Markdown。"
  (and (eq (chat:chat-message-role message) :assistant)
       (eq (chat:chat-message-kind message) :text)))

;;; ---------------------------------------------------------------------------
;;; 围栏代码块：一整块浅灰底卡片（照 dsh web 的 markdown code block）
;;; ---------------------------------------------------------------------------
;;;
;;; dsh web 的代码块是一整块浅灰卡片：语言标签在左上角，代码行在下面。
;;; 面板原来一行一个 `:CODE` 块、各自缩进四格画成暗红正文，块与块之间没有「这是一整块」的
;;; 视觉边界。这里把相邻的 `:CODE` 块合成一张卡片：**背景是一条输出记录**（直接画不进
;;; 输出历史，滚一下就没了 —— 同 CHAT-DRAW-USER-MESSAGE-BOX 那条实测），代码行照旧是顶层
;;; 文本记录，卡片只负责底色与内边距。
;;;
;;; 字号比正文小一档（正文 26、代码 22）：dsh web 的代码块也是 11px 对正文 14px。语言标签
;;; 再小一档、灰色；代码本身沿用原来的暗红。**不做语法高亮**：那要词法分析器，这一轮
;;; 只对齐「一整块灰底卡片」这个形。

(defparameter +chat-code-font-size+ (max 9 (round (* 22 *ui-scale*)))
  "代码块字号：比正文小一档（dsh web 的代码块也比正文小）。")

(defparameter +chat-code-block-padding-x+ (round (* 12 *ui-scale*)))
(defparameter +chat-code-block-padding-y+ (round (* 8 *ui-scale*)))
(defparameter +chat-code-block-header-height+ (round (* 24 *ui-scale*)))
(defparameter +chat-code-block-radius+ (round (* 8 *ui-scale*)))
(defparameter +chat-code-block-gap+ (round (* 6 *ui-scale*))
  "卡片与上一段 / 下一段之间的空隙（像素）。")

(defparameter +chat-code-block-ink+ (eikonal.clim:make-gray-color 0.955)
  "代码块底色：白底上极浅的一层灰。")

(defparameter +chat-code-block-border-ink+ (eikonal.clim:make-gray-color 0.88)
  "代码块那圈更浅的描边（dsh web 有一圈 0.5px 的边框）。")

(defparameter +chat-code-block-header-ink+ (eikonal.clim:make-gray-color 0.92)
  "代码块 banner 的底色（比代码体 0.955 深一点；0.94 太淡，改成 0.92）。")

(defun chat-code-line-chunks (pane line available style)
  "把一行代码按 AVAILABLE 像素宽切成若干段（每段都放得下），返回字符串列表。

**自己切，不交给窗格的 `:wrap`**：CLIM 折出来的续行从页区左沿（16）起排，不会从卡片
的代码内边距（x0+12）起排；长代码行会贴着卡片左边，看着像漏出去了。按字符量宽自己切，
每一段都从同一个 x 开始画，卡片高度也就等于段数，不必再估折行。
"
  (if (zerop (length line))
      (list "")
      (eikonal.clim:with-text-style (pane style)
        (let ((chunks '())
              (start 0)
              (length (length line)))
          (loop while (< start length)
                do (let ((end start)
                         (width 0))
                     (loop while (< end length)
                           for char = (char line end)
                           for char-width = (or (ignore-errors
                                                 (eikonal.clim:stream-character-width
                                                  pane char))
                                                0)
                           while (<= (+ width char-width) available)
                           do (incf width char-width)
                              (incf end))
                     (when (= end start) (incf end))
                     (push (subseq line start end) chunks)
                     (setf start end)))
          (nreverse chunks)))))

(defun chat-draw-markdown-code-block (pane codes)
  "把相邻的若干 `:CODE` 块画成一整张浅灰卡片；CODES 至少一块。

卡片顶从当前光标 y 往下让 +CHAT-CODE-BLOCK-GAP+，高度按「内边距 + 可选语言标签 + 行数×
行高 + 内边距」算；底是另一条边界。**背景先画**（一条输出记录），代码行后画，于是文字压
在底色上。画完把光标挪到卡片下方，后面的正文不会压到卡片上。"
  (when codes
    (let* ((x0 (nth-value 0 (eikonal.clim:stream-cursor-position pane)))
           (y0 (nth-value 1 (eikonal.clim:stream-cursor-position pane)))
           (right (chat-page-right-edge pane))
           (style (eikonal.clim:make-text-style :fix :roman +chat-code-font-size+))
           (ascent (eikonal.clim:text-style-ascent style pane))
           (descent (eikonal.clim:text-style-descent style pane))
           (line-height (+ ascent descent))
           (language (getf (first codes) :language))
           (label-p (and language (plusp (length language))))
           (header-p label-p)
           (header-style (eikonal.clim:make-text-style :fix :roman
                                                       (max 8 (- +chat-code-font-size+ 4))))
           (header-height (if header-p +chat-code-block-header-height+ 0))
           (available (max 1 (- right x0 (* 2 +chat-code-block-padding-x+))))
           ;; 每一行先按可用宽度切成若干段（见 CHAT-CODE-LINE-CHUNKS）：段数就是卡片里
           ;; 真正的显示行数，长行不会从卡片底下漏出去，续行也从代码内边距起排。
           (code-chunks
             (loop for code in codes
                   append (chat-code-line-chunks
                           pane (getf code :text) available style)))
           (code-rows (length code-chunks))
           (top (+ y0 +chat-code-block-gap+))
           (bottom (+ top +chat-code-block-padding-y+ header-height
                      (* line-height code-rows)
                      +chat-code-block-padding-y+)))
      (eikonal.clim:stream-close-text-output-record pane)
      (let ((record
              (eikonal.clim:with-output-to-output-record
                  (pane 'eikonal.clim:standard-sequence-output-record)
                (eikonal.clim.extensions:draw-rounded-rectangle*
                 pane x0 top right bottom
                 :ink +chat-code-block-ink+
                 :radius +chat-code-block-radius+
                 :filled t)
                (when header-p
                  (eikonal.clim.extensions:draw-rounded-rectangle*
                   pane x0 top right (+ top +chat-code-block-padding-y+ header-height)
                   :ink +chat-code-block-header-ink+
                   :radius 4
                   :filled t))
                (eikonal.clim.extensions:draw-rounded-rectangle*
                 pane x0 top right bottom
                 :ink +chat-code-block-border-ink+
                 :radius +chat-code-block-radius+
                 :filled nil))))
        (eikonal.clim:stream-add-output-record pane record))
      (when header-p
        (setf (eikonal.clim:stream-cursor-position pane)
              (values (+ x0 +chat-code-block-padding-x+)
                      (+ top +chat-code-block-padding-y+)))
        (when label-p
          (eikonal.clim:with-text-style (pane header-style)
            (eikonal.clim:with-drawing-options (pane :ink +chat-fold-ink+)
              (format pane "~a" language)))))
      (setf (eikonal.clim:stream-cursor-position pane)
            (values (+ x0 +chat-code-block-padding-x+)
                    (+ top +chat-code-block-padding-y+ header-height)))
      (eikonal.clim:with-text-style (pane style)
        (eikonal.clim:with-drawing-options (pane :ink eikonal.clim:+dark-red+)
          (dolist (chunk code-chunks)
            (format pane "~a~%" chunk))))
      (setf (eikonal.clim:stream-cursor-position pane)
            (values x0 (+ bottom +chat-code-block-gap+))))))

;;; 标题（用户说的「大字」）用黑体，而且是真正的粗体字重。
;;;
;;; 正文的汉字走 McCLIM 那个全局回退字体 GBSN00LP（宋体，见 documentation/local-progress.md
;;; §6.2），拿它画放大的标题不好看。系统给中文准备的黑体（Noto Sans CJK 那类）是
;;; OpenType/PostScript（CFF）轮廓、还常是 .ttc 集合，zpb-ttf 读不了 —— 但它经
;;; libfreetype 读得进来（见 mcclim 的 freetype-font.lisp），而且自带真正的 Bold。
;;; 这里把 Noto Sans CJK SC 的 Bold 注册成 McCLIM 的 :HEI 族，只给标题用；机器上没有
;;; 就退回纯 .ttf 的黑体 LXGW Neo XiHei（Regular），再没有就不换族（随窗格默认）。
(defparameter *chat-heading-freetype-fonts*
  '((:path #p"/usr/share/fonts/opentype/noto/NotoSansCJK-Bold.ttc" :index 2))
  "标题黑体里走 FreeType 的候选：Noto Sans CJK SC Bold（.ttc 里 SC 那张脸，索引 2）。")

(defparameter *chat-heading-truetype-fonts*
  '(#p"/usr/share/texlive/texmf-dist/fonts/truetype/public/lxgw-fonts/LXGWNeoXiHei.ttf")
  "标题黑体里走 zpb-ttf 的候选（纯 .ttf，作为退回）。")

(defun chat-register-heading-font-family ()
  "把标题黑体注册成 McCLIM 的 :HEI 族；注册到给 T，否则 NIL。

优先 FreeType 那一份（系统里的中文黑体基本是 CFF，zpb-ttf 拒开，而它正好有真 Bold），
再退到 zpb-ttf 能读的 LXGW Neo XiHei（Regular）。除 :ROMAN 外，:BOLD / :ITALIC 也指到
同一份文件：标题里可以嵌 `**加粗**`，不指过去的话，一个粗体 run 会让 TEXT-STYLE-MAPPING
报「can't map the text style」，把整段回答打断。"
  (let ((freetype (find-if (lambda (source) (probe-file (getf source :path)))
                           *chat-heading-freetype-fonts*))
        (truetype (find-if #'probe-file *chat-heading-truetype-fonts*))
        (faces '(:roman :bold :italic (:bold :italic) (:italic :bold))))
    (cond (freetype
           (dolist (face faces t)
             (pushnew (cons (list :hei face) freetype)
                      eikonal.mcclim.truetype:*freetype-families/faces*
                      :test #'equal :key #'car)))
          (truetype
           (dolist (face faces t)
             (pushnew (cons (list :hei face) truetype)
                      eikonal.mcclim.truetype:*families/faces*
                      :test #'equal :key #'car)))
          (t nil))))

(defparameter *chat-heading-font-family*
  (and (chat-register-heading-font-family) :hei)
  "助手回答里 Markdown 标题用的族：:HEI（黑体）。没有那份字体文件就是 NIL，随窗格默认。")

(defun chat-markdown-run-style (run base-style &optional size family)
  "把 RUN 的字形属性并到 BASE-STYLE 上（换族 / face / 字号，缺省都随 BASE-STYLE）。"
  (let ((bold (getf run :bold))
        (italic (getf run :italic)))
    (eikonal.clim:merge-text-styles
     (eikonal.clim:make-text-style
      family
      (cond ((and bold italic) :bold-italic)
            (bold :bold)
            (italic :italic)
            (t nil))
      size)
     base-style)))

(defun chat-draw-markdown-runs (pane runs base-style base-ink &key size ink family)
  "把一串 run 连着画出来。

SIZE 给标题那档放大，FAMILY 给标题那档换族（黑体）；INK 给引用那档换灰，缺省用 BASE-INK。
链接一律蓝、行内代码一律暗红（这两个是「这是链接 / 这是代码」的记号，不跟消息颜色走）。"
  (dolist (run runs)
    (let ((text (getf run :text)))
      (when (plusp (length text))
        (eikonal.clim:with-text-style (pane (chat-markdown-run-style run base-style size family))
          (eikonal.clim:with-drawing-options
              (pane :ink (cond ((getf run :link) eikonal.clim:+blue+)
                               ((getf run :code) eikonal.clim:+dark-red+)
                               ((or ink base-ink))))
            (write-string text pane)))))))

(defun chat-draw-markdown-rule (pane)
  "分隔线：按窗格宽度铺一列灰 `─`（`─` 是单宽，字宽量不到就按 8 像素估）。"
  (let* ((room (or (ignore-errors (eikonal.clim.extensions:stream-line-width pane)) 320))
         (char-width (or (ignore-errors
                          (eikonal.clim:stream-character-width pane #\─))
                         8))
         (count (max 1 (floor room char-width))))
    (eikonal.clim:with-drawing-options (pane :ink eikonal.clim:+gray+)
      (format pane "~a~%" (make-string count :initial-element #\─)))))

(defun chat-draw-markdown-indented-block (pane marker marker-ink thunk &key bar)
  "画一个带悬挂缩进的块：MARKER 画在左边，正文（THUNK）从 MARKER 右边起排。

列表项 / 引用原先只把 `• ` / `1. ` / `│ ` 写在行首，长起来交给窗格 `:wrap`，续行就回到
页区左沿（16），看起来像另起一段、而不是同一项。这里用 CLIM 的 `WITH-TEMPORARY-MARGINS`
把**这一块的页区左沿**挪到正文起点，续行于是和第一行文字对齐；MARKER 在临时页区外面画，
不跟着缩进。画完把光标 x 摆回原处（y 已经由 `TERPRI` 往下走了一行）。

BAR 为真时（引用）不画 `│ ` 那个字，改成在整块左边画一条 2 像素竖线（一条输出记录）：
dsh web 的引用是 CSS `border-left`，每一行都有；只画第一行那个 `│` 会让续行像普通缩进
段落。竖线画在 MARKER 的宽度以内，不会压到正文。"
  (multiple-value-bind (x0 y0)
      (eikonal.clim:stream-cursor-position pane)
    (let* ((marker-width (or (ignore-errors
                              (eikonal.clim:stream-string-width pane marker))
                             0))
           (indent (+ x0 marker-width)))
      (unless bar
        (eikonal.clim:with-drawing-options (pane :ink marker-ink)
          (format pane "~a" marker)))
      (setf (eikonal.clim:stream-cursor-position pane) (values indent y0))
      (eikonal.clim.extensions:with-temporary-margins
          (pane :left `(:absolute ,indent))
        (funcall thunk)
        (terpri pane))
      (when bar
        (let ((y-end (nth-value 1 (eikonal.clim:stream-cursor-position pane))))
          (eikonal.clim:stream-close-text-output-record pane)
          (let ((record
                  (eikonal.clim:with-output-to-output-record
                      (pane 'eikonal.clim:standard-sequence-output-record)
                    (eikonal.clim:draw-rectangle* pane (+ x0 4) y0 (+ x0 6) y-end
                                                  :filled t :ink marker-ink))))
            (eikonal.clim:stream-add-output-record pane record))))
      (setf (eikonal.clim:stream-cursor-position pane)
            (values x0 (nth-value 1 (eikonal.clim:stream-cursor-position pane)))))))

(defparameter +chat-heading-size-steps+
  (mapcar (lambda (n) (round (* n *ui-scale*))) '(13 9 7 0 0 0))
  "Markdown 标题相对正文字号的增量，按 H1…H6。

dsh web 的 markdown 标题是 21/19/18/14 px（正文 14）；面板正文 26，按同一比例就是
39/35/33/26。原来取 +8/+5/+3/+1（34/31/29/27），H1 比 dsh web 的比例小一截、H4 反而
大一档；这里按 dsh web 的比例重排。H4 以下与正文同号（仍用标题黑体，靠字重区分）。")

(defun chat-heading-size (level)
  "H1…H6 的字号（像素）；LEVEL 不合法时按 H1。"
  (let* ((level (or level 1))
         (level (if (and (integerp level) (<= 1 level 6)) level 1)))
    (+ *font-size* (nth (1- level) +chat-heading-size-steps+))))

(defparameter +chat-table-border-ink+ (eikonal.clim:make-gray-color 0.72)
  "Markdown 表格的竖线 / 表头横线颜色。")

(defparameter +chat-table-cell-padding+ (round (* 8 *ui-scale*))
  "表格单元格左右各留的像素。dsh web 的表格单元有横向内边距；4 时文字几乎贴着竖线，
  2026-10-17 改成 8。")

(defparameter +chat-table-outer-border-ink+ (eikonal.clim:make-gray-color 0.78)
  "表格外框的颜色（比内部竖线略深一点，但仍是淡灰）。0.82 在真窗里偏淡，2026-10-17
改成 0.78。")

(defparameter +chat-table-header-ink+ (eikonal.clim:make-gray-color 0.95)
  "表格表头那一行的浅灰底（dsh web 的表头有底色）。0.965 在真窗里几乎和白底一样，
2026-10-17 改成 0.95。")

(defun chat-table-fit-widths (pane widths available)
  "把列宽 WIDTHS 缩到总宽（含竖线）不超过 AVAILABLE；最小每列 8 像素。"
  (let* ((sep-width (chat-string-width pane " │ "))
         (space (max 1 (or (ignore-errors
                             (eikonal.clim:stream-character-width pane #\Space))
                           1))))
    (loop
      for total = (+ (reduce #'+ widths) (* sep-width (1- (length widths))))
      while (> total available)
      do (let* ((widest (reduce #'max widths))
                (index (position widest widths)))
           (when (<= widest 8) (return))
           (decf (nth index widths) space)))
    widths))

(defun chat-runs-text (runs)
  "把 run 表拼回纯文本（量宽 / 截断用）。"
  (with-output-to-string (out)
    (dolist (run runs)
      (write-string (or (getf run :text) "") out))))

(defun chat-table-draw-cell (pane runs text width align style ink)
  "在当前位置画一个单元格：RUNS 有样式就按 run 画，放不下就截纯文本补「…」。

画完把光标摆到「单元格左沿 + WIDTH」，后面的竖线 / 下一列从这个位置起排；这样不管
单元格里是粗体、行内代码还是普通字，列边界都不会漂。
"
  (let* ((x (nth-value 0 (eikonal.clim:stream-cursor-position pane)))
         (y (nth-value 1 (eikonal.clim:stream-cursor-position pane)))
         (text (or text ""))
         (truncated-p nil)
         (shown text)
         (shown-width 0)
         (padding 0)
         (left 0))
    (eikonal.clim:with-text-style (pane style)
      (let ((text-width (chat-string-width pane text)))
        (if (> text-width width)
            (setf truncated-p t
                  shown (chat-fold-fit pane text width)
                  shown-width (chat-string-width pane shown))
            (setf shown-width text-width))
        (setf padding (max 0 (- width shown-width)))
        (setf left (case align
                     (:right padding)
                     (:center (floor padding 2))
                     (t 0)))))
    (setf (eikonal.clim:stream-cursor-position pane) (values (+ x left) y))
    (if (and (not truncated-p) runs)
        (chat-draw-markdown-runs pane runs style ink)
        (eikonal.clim:with-text-style (pane style)
          (eikonal.clim:with-drawing-options (pane :ink ink)
            (format pane "~a" shown))))
    (setf (eikonal.clim:stream-cursor-position pane) (values (+ x width) y))))

(defun chat-draw-markdown-table (pane block base-style base-ink)
  "把 `:TABLE` 块画成一张对齐的表格：表头加粗、竖线 `│`、表头下面一条 `─`。

单元格按**行内 run** 画（粗体 / 行内代码 / 链接保留），列宽按纯文本的像素宽算；总宽超过
页宽就从最宽列开始缩，单元格放不下截纯文本补「…」。列宽是像素，所以中英文混排也能对齐。
"
  (let* ((header (getf block :header))
         (rows (getf block :rows))
         (aligns (getf block :aligns))
         (cols (length header))
         (header-runs (or (getf block :header-runs)
                          (mapcar (lambda (cell) (list (list :text cell))) header)))
         (row-runs (or (getf block :row-runs)
                       (mapcar (lambda (row)
                                 (mapcar (lambda (cell) (list (list :text cell)))
                                         row))
                               rows)))
         (x0 (nth-value 0 (eikonal.clim:stream-cursor-position pane)))
         (right (chat-page-right-edge pane))
         (available (max 40 (- right x0)))
         (widths
           (loop for col below cols
                 collect (+ +chat-table-cell-padding+
                            (loop for runs in (cons header-runs row-runs)
                                  maximize (chat-string-width
                                            pane (chat-runs-text (nth col runs)))))))
         (widths (chat-table-fit-widths pane widths available))
         (header-style (eikonal.clim:merge-text-styles
                        (eikonal.clim:make-text-style nil :bold nil)
                        base-style))
         (total (+ (reduce #'+ widths)
                   (* (chat-string-width pane " │ ") (1- cols))))
         (y0 (nth-value 1 (eikonal.clim:stream-cursor-position pane)))
         (header-height (+ (eikonal.clim:text-style-ascent header-style pane)
                           (eikonal.clim:text-style-descent header-style pane))))
    ;; 表头那一行先铺一层浅灰底；画完再把光标放回表头左上，正文照常排。
    (eikonal.clim:with-drawing-options (pane :ink +chat-table-header-ink+)
      (eikonal.clim.extensions:draw-rounded-rectangle*
       pane x0 y0 (+ x0 total) (+ y0 header-height)
       :radius 4 :filled t))
    ;; 整张表外面再套一个圆角外框；画在表头底色之后、文字之前，边框不会被底色盖住。
    (let* ((line-height (max 1 (or (ignore-errors
                                     (eikonal.clim:stream-line-height pane))
                                   39)))
           (table-bottom (+ y0 (* line-height (+ 2 (length rows))))))
      (eikonal.clim:with-drawing-options (pane :ink +chat-table-outer-border-ink+)
        (eikonal.clim.extensions:draw-rounded-rectangle*
         pane x0 y0 (+ x0 total) table-bottom
         :radius 8 :filled nil :line-thickness 1)))
    (setf (eikonal.clim:stream-cursor-position pane) (values x0 y0))
    (labels ((draw-row (cells cell-runs style)
               (let ((y (nth-value 1 (eikonal.clim:stream-cursor-position pane)))
                     (x x0))
                 (loop for cell in cells
                       for runs in cell-runs
                       for align in aligns
                       for width in widths
                       for index from 0
                       do (setf (eikonal.clim:stream-cursor-position pane)
                                (values x y))
                          (chat-table-draw-cell pane runs (chat-runs-text runs)
                                                width align style base-ink)
                          (when (< index (1- cols))
                            (setf (eikonal.clim:stream-cursor-position pane)
                                  (values (+ x width) y))
                            (eikonal.clim:with-drawing-options
                                (pane :ink +chat-table-border-ink+)
                              (format pane " │ "))
                            (incf x (+ width (chat-string-width pane " │ ")))))
                 (terpri pane))))
      (draw-row header header-runs header-style)
      (let* ((char-width (max 1 (or (ignore-errors
                                      (eikonal.clim:stream-character-width pane #\─))
                                    8))))
        (eikonal.clim:with-drawing-options (pane :ink +chat-table-border-ink+)
          (format pane "~a~%"
                  (make-string (max 1 (floor total char-width))
                               :initial-element #\─))))
      (loop for row in rows
            for runs in row-runs
            do (draw-row row runs base-style)))))


(defun chat-draw-markdown-block (pane block base-style base-ink)
  "画一个块（见 EIKONAL.CHAT 的 CHAT-MARKDOWN-BLOCKS）。"
  (case (getf block :kind)
    (:blank (terpri pane))
    (:rule (chat-draw-markdown-rule pane))
    (:heading
     (let* ((level (or (getf block :level) 1))
            (size (chat-heading-size level)))
       (chat-draw-markdown-runs pane (getf block :runs) base-style base-ink
                                :size size :family *chat-heading-font-family*)
       (terpri pane)))
    (:table
     (chat-draw-markdown-table pane block base-style base-ink))
    (:bullet
     (chat-draw-markdown-indented-block
      pane "• " base-ink
      (lambda ()
        (chat-draw-markdown-runs pane (getf block :runs) base-style base-ink))))
    (:numbered
     (chat-draw-markdown-indented-block
      pane (format nil "~a " (getf block :marker)) base-ink
      (lambda ()
        (chat-draw-markdown-runs pane (getf block :runs) base-style base-ink))))
    (:quote
     (chat-draw-markdown-indented-block
      pane "│ " eikonal.clim:+gray+
      (lambda ()
        (chat-draw-markdown-runs pane (getf block :runs) base-style base-ink
                                 :ink eikonal.clim:+gray+))
      :bar t))
    (:code
     ;; CHAT-DRAW-MARKDOWN 会把相邻的 :CODE 块并成一组交给
     ;; CHAT-DRAW-MARKDOWN-CODE-BLOCK；这一支只兜底单块调用。
     (chat-draw-markdown-code-block pane (list block)))
    (t
     (chat-draw-markdown-runs pane (getf block :runs) base-style base-ink)
     (terpri pane))))

(defun chat-draw-markdown (pane message text)
  "把助手回答的 Markdown 画成富文本：本地解析（EIKONAL.CHAT 的 CHAT-MARKDOWN-BLOCKS），
按块与 run 分段画。**不调用云端模型**，解析全在本机。

相邻的 `:CODE` 块并成一组交给 CHAT-DRAW-MARKDOWN-CODE-BLOCK（一整张灰底卡片）；别的块
逐块画。"
  (declare (ignore text))
  (let ((base-style (chat-message-text-style message))
        (base-ink (chat-message-ink message))
        (blocks (chat:chat-message-markdown-blocks message))
        (previous nil))
    (loop while blocks
          do (let ((block (first blocks)))
               (cond
                 ((eq (getf block :kind) :code)
                  (let ((codes '()))
                    (loop while (and blocks
                                     (eq (getf (first blocks) :kind) :code))
                          do (push (pop blocks) codes))
                    (chat-draw-markdown-code-block pane (nreverse codes))
                    (setf previous (car (last codes)))))
                 (t
                  ;; dsh web 的标题有上下 margin；Markdown 里没写空行时这里补一档空行，
                  ;; 免得标题贴住上一段 / 下一段。已经有 `:BLANK` 的不重复补。
                  (when (and (eq (getf block :kind) :heading)
                             previous
                             (not (eq (getf previous :kind) :blank)))
                    (terpri pane))
                  (pop blocks)
                  (chat-draw-markdown-block pane block base-style base-ink)
                  (when (and (eq (getf block :kind) :heading)
                             blocks
                             (not (eq (getf (first blocks) :kind) :blank)))
                    (terpri pane))
                  (setf previous block)))))))

(defun chat-draw-item (pane item)
  "画面板上的一项。

ITEM 要么是一串过程内容（一个消息列表），要么是一条消息（见 EIKONAL.CHAT 的
CHAT-TRANSCRIPT-ITEMS）。过程串与要略缩的消息走 CHAT-DRAW-FOLDED 的框；别的消息整段
写出来（CHAT-DRAW-MESSAGE-UNFOLDED）。合并之后，两个正式回答之间的过程内容只占**一个**
框，而不是一条消息一个框。

**回合跑着时**由 CHAT-TRANSCRIPT-ITEMS 定切法：那时要折的各自成一项（不并串），于是这里
把它们逐条画成一列一行高的折叠行；收尾之后才回到并串（见 EIKONAL.CHAT 的
CHAT-MESSAGE-DEFAULT-FOLD-P 与 CHAT-TRANSCRIPT-ITEMS）。所以这里不必再分跑着与否。

**助手的正常回答走富文本**（见 CHAT-DRAW-MARKDOWN）：模型用 Markdown 写回答，这里在本地
把 `**粗体**` / 行内代码 / 标题 / 列表那些解析出来分段画，不请云端模型再转一遍。别的消息
（思考、工具过程、报错）整段纯文本 —— 那些不是给人「读」的正文。

**你自己发的那条靠右画、时间跟在正文下面**（见 CHAT-DRAW-USER-MESSAGE，用户 2026-10-15
要的靠右、2026-10-16 要的「不写『你』、时间放内容下面」）：它因此不走
CHAT-DRAW-MESSAGE-UNFOLDED 那条「写前缀 + 正文」的路。**助手写的正文
（正式回答与中间叙述）都不带「dsh：」前缀** —— 直接铺正文（用户 2026-10-15 要的）；只有
模型提问 / 报错 / 打断 / 系统消息那几种才写前缀（见 CHAT-MESSAGE-LABEL）。

**这一项自己不带上下留白**：折叠行与助手正文之间、你自己那条之前、以及回合最后那段正文
之前那道空行由调用方 CHAT-DRAW-TRANSCRIPT-ITEMS 统一加（用户 2026-10-16 与 2026-10-17
要的，见 CHAT-BLANK-LINE-BEFORE-P）—— 这里只画这一项本身。"
  (cond
    ((consp item) (chat-draw-folded pane item))
    ((chat-user-message-p item) (chat-draw-user-message pane item))
    ((chat:chat-message-default-fold-p item) (chat-draw-folded pane item))
    (t (chat-draw-message-unfolded pane item
                                   :label (not (chat-markdown-message-p item))))))

(defun chat-fold-item-p (item)
  "ITEM 是不是画成**折叠行**的那一项：一串过程内容（一个消息列表），或单独一条要折的消息。

判据与 CHAT-DRAW-ITEM 的分派一致 —— 那里正是把这两种交给 CHAT-DRAW-FOLDED。"
  (or (consp item) (chat:chat-message-default-fold-p item)))

(defun chat-turn-closing-item-p (item)
  "ITEM 是不是**回合收尾的那一项**：助手的正式回答，或收尾的说明（出错 / 打断 / 系统消息）。

正式回答是助手那步没有工具调用的 `:text`（FINAL-P 为真，见 EIKONAL.CHAT 的
CHAT-MESSAGE）；中间叙述（同一对 role / kind，但 FINAL-P 显式 NIL）不算 —— 那是两次
工具调用之间的一句说明，属于同一段正文，不是收尾给人读的那段。

出错 / 打断 / 系统消息一落就是这一回合的最后一条（后端在收尾时追加，见
`code/chat/chat.lisp` 的 `CHAT-FINISH-TURN` 与 dsh 那一侧），而且它们不折、整段带标签
显示，于是也算「收尾那一段」—— 前面同样空一行，别贴着上一条。"
  (and (not (consp item))
       (or (and (chat-markdown-message-p item)
                (chat:chat-message-final-p item))
           (member (chat:chat-message-kind item) '(:error :interrupt :system)))))

(defun chat-blank-line-before-p (previous item)
  "要画 ITEM 之前，先空一行吗（PREVIOUS 是刚画过的那一项，会话开头是 NIL）。

三种时候空：

1. **折叠行下面接助手写的正文**（中间叙述 / 正式回答）。用户 2026-10-16 要的：折叠行
   彼此之间本来就隔着一行（折叠行自身带的那道上边距），可折叠行**下面**紧接正文时一点缝
   都没有，正文像粘在折叠行上。
2. **你自己发的那条之前**（靠右的浅蓝框，见 CHAT-DRAW-USER-MESSAGE）。同日要的：上一回合
   的回答与这一问之间始终连着，蓝框像贴在回答尾巴上。只要前面画过东西就空，会话第一句
   之前本来就没东西，不空。
3. **回合收尾那一段之前**（正式回答 / 出错 / 打断 / 系统消息，见
   CHAT-TURN-CLOSING-ITEM-P）。用户 2026-10-17 要的：这一句收尾的总结前面也要空一行。
   于是它不再只管「上一项是折叠行」——上一项是中间叙述（助手自己连着写下来的那段说明）
   时同样空一行，正式回答自成一段；这一问直接得到回答（中间没有过程）时也空，回答不贴着
   蓝框下面的时间。

反方向（正文 → 折叠行）本来就有那道间隔，不重复加；中间叙述与中间叙述之间也不加（那是
同一段正文里的事，用户没要）。"
  (and previous
       (not (consp item))
       (or (chat-user-message-p item)
           (chat-turn-closing-item-p item)
           (and (chat-markdown-message-p item)
                (chat-fold-item-p previous)))))

(defun chat-draw-transcript-items (pane items &optional previous-item)
  "按顺序画 ITEMS，折叠行与助手正文之间、你自己那条之前、以及回合最后那段正文之前先空一行
（见 CHAT-BLANK-LINE-BEFORE-P），返回最后画的那一项。

ITEMS 可以是 CHAT-TRANSCRIPT-ITEMS 切出来的项（消息或消息列表），也可以是**裸的消息表** ——
回合跑着时的增量续画那条路就是这么给的。PREVIOUS-ITEM 是 ITEMS 之前刚画过的最后一项：整段重
放时没有（NIL）；增量续画时要给，否则**第一条**该不该先空一行就判不出来。

  这个函数是三条绘制路（整段重放、追加一条、续画尾巴）共用的唯一排版口 —— 空行的判据只写在
  这里，三条路才不会画出三种间距。

  **每一项画完都记一条区间**（见 *CHAT-TRANSCRIPT-ITEM-REGIONS*）：输出面板那根光标靠
  它把「项 + 行号」换算成屏幕上的 y。画之前先把上一段文本记录收掉再读 y1，画完再收一次
  读 y2 —— 不收的话 `STREAM-CURSOR-POSITION` 读到的可能还是这一段之前的值（同一个坑
  在 CHAT-DRAW-FOLDED 的注释里写过）。"
  (let ((previous previous-item))
    (dolist (item items previous)
      (when (chat-blank-line-before-p previous item)
        (terpri pane))
      ;; 空行**不算进项里**：光标停在项的第一行，不空停在一道分隔线上。
      (eikonal.clim:stream-close-text-output-record pane)
      (let ((y1 (nth-value 1 (eikonal.clim:stream-cursor-position pane))))
        (chat-draw-item pane item)
        (eikonal.clim:stream-close-text-output-record pane)
        (let ((y2 (nth-value 1 (eikonal.clim:stream-cursor-position pane))))
          (chat-transcript-note-item-region pane item y1 y2)))
      (setf previous item))))

(defun chat-reasoning-effort-label (effort)
  "把后端报的思考强度写成中文标签；不认识就原样显示。"
  (let ((key (and effort (string-downcase effort))))
    (cond ((or (null key) (string= key "")) nil)
          ((string= key "off") "关闭")
          ((string= key "low") "低")
          ((string= key "high") "高")
          ((string= key "max") "最高")
          (t effort))))

(defun chat-header-model-name (session)
  "这条会话用的模型名 + 思考强度（后端不报模型就给 NIL，比如自带的 echo 后端）。"
  (let* ((backend (chat:chat-session-backend session))
         (model (and backend (chat:chat-backend-model backend)))
         (effort (and backend (chat:chat-backend-reasoning-effort backend)))
         (label (chat-reasoning-effort-label effort)))
    (cond ((and model label)
           (format nil "~a · 思考强度 ~a" model label))
          (model model)
          (t nil))))

(defun chat-fit-directory (stream directory room)
  "把 DIRECTORY **从前面丢整段**，直到不宽于 ROOM 像素；丢过就冠一个「…」。

末尾那几段才是有用的信息（`/home/crf/…/eikonal/` 里要看的是 eikonal），所以从前面丢。
一个都放不下就给 NIL —— 那就只画模型名（模型名短，留得住）。
没有 `/` 的（比如「（没有锚点）」那种标签）不截：它不是路径，截出来只会是怪字符串。

**为什么非截不可**：info 行只有一行高，那一行只要比窗格宽就会折行，折到第二行的部分
**看不见** —— 实测窗口 1600 时那一行 1420 像素（目录 1060 + 模型名 360）装得下，
缩到 1200（窗格 1248）时退化成「目录 + 两个空格 + 模型名」= 1460 像素，于是模型名被折出去，
看上去就是「缩放一下模型名就不见了」。"
  (if (<= (chat-string-width stream directory) room)
      directory
      (when (position #\/ directory)
        (let ((parts (delete "" (uiop:split-string directory :separator "/")
                             :test #'string=))
              (tail '())
              (best nil))
          (dolist (part (reverse parts) best)
            (push part tail)
            (let ((text (format nil "…/~{~a~^/~}/" tail)))
              (when (<= (chat-string-width stream text) room)
                (setf best text))))))))

(defun chat-visible-line-width (stream page)
  "这一行**看得见**的宽度（像素）：PAGE 与「窗口宽 - 窗格左边距」里小的那个。

PAGE 是 STREAM 自己那份可用宽度（`STREAM-LINE-WIDTH`），可**窗格不一定整条都在窗口里**：
status 窗格比顶层 sheet（就是窗口）宽 **48 像素**（实测 sheet 1600 时窗格 1648、sheet 1000
时 1048、sheet 1400 时 1448），右边那一截落在窗口外面 —— 画在那儿的东西（右对齐的模型名）
就是「不见了」。所以再拿窗口截一次。

量不到（不是流窗格、算不出窗格左边距）就把 PAGE 原样给它 —— 老样子总比不画好。"
  (unless page
    (return-from chat-visible-line-width nil))
  (let* ((frame (ignore-errors (eikonal.clim:pane-frame stream)))
         (top (and frame (ignore-errors
                          (eikonal.clim:frame-top-level-sheet frame))))
         (x (ignore-errors
             (round (nth-value
                     0
                     (eikonal.clim:transform-position
                      (eikonal.clim:sheet-native-transformation stream) 0 0)))))
         (visible (and top x
                       (- (round (eikonal.clim:bounding-rectangle-width
                                  (eikonal.clim:sheet-region top)))
                          x))))
    (if (and visible (plusp visible))
        (min page visible)
        page)))

(defun chat-directory-and-model-line (stream session)
  "「目录在左、模型名在右」这一行的字符串 —— **窗口最下面那条 info 行用它**。

「后端：…    AI 管着：…」那一句不要了（用户要求），面板顶上也不再写任何东西 —— 目录与
模型名只剩 info 行这一处（见 GUI.LISP 的 DISPLAY-INFO）。

宽度是拿 STREAM 量出来的：模型名靠右放，中间的空格按余量摊；**余量不够就把目录从前面截短**
（见 CHAT-FIT-DIRECTORY），免得那一行折行、把模型名折到看不见的地方去。取不到模型名（自带的
echo 后端）就只写目录。

可用宽度走 CHAT-VISIBLE-LINE-WIDTH（不只是窗格自己那份，还有窗口那一刀）。
`STREAM-LINE-WIDTH` 是 McCLIM 扩展（`eikonal.clim` 没导出，在 `eikonal.clim.extensions`
里），所以这里按全名引。"
  (let ((directory (chat-session-label session))
        (model (chat-header-model-name session))
        (page (ignore-errors (eikonal.clim.extensions:stream-line-width stream))))
    (let ((room0 (chat-visible-line-width stream page)))
      (if (null room0)
          ;; 量不到宽度（不是流窗格）：照老样子拼一行就是了。
          (if model (format nil "~a  ~a" directory model) directory)
          (let* ((space (or (ignore-errors
                             (eikonal.clim:stream-character-width stream #\Space))
                            0))
                 ;; 留一格保险：折行是按 PAGE 判的，算到刚好会擦边折出去。
                 (room (- room0 space))
                 (model-px (if model (chat-string-width stream model) 0))
                 (dir (chat-fit-directory stream directory
                                         (if model (max 0 (- room model-px)) room))))
            (cond ((null model) (or dir ""))
                  ((null dir) model)
                  (t (let* ((dir-px (chat-string-width stream dir))
                            (gaps (if (and (plusp space)
                                           (> room (+ dir-px model-px)))
                                      (max 1 (floor (- room dir-px model-px) space))
                                      1)))
                       (format nil "~a~a~a" dir
                               (make-string gaps :initial-element #\Space)
                               model)))))))))

(defun display-chat-transcript (frame pane)
  "把这一块面板的整段对话画出来（重画前 McCLIM 已经清过窗格）。

**只在显式刷新时才被调到**（窗格的 :DISPLAY-TIME 是 T，见上面那段注释）：这里每次都把
整段对话按顺序写一遍，所以跟着「面板内容什么时候变」走 —— 回合开始/结束、追加一条、
切标签、开新对话，都在 REFRESH-CHAT-TRANSCRIPT 那一处收口。

**写入期间必须把 force-output 压住**（`*CHANGING-STREAM*` 非 NIL，见下），否则每条消息都
要付一次整帧重画的代价：

  面板是**活的、可滚动的 CLIM 流窗格**（`standard-extended-output-stream`），每写一次字都会
  走到 `stream-force-output` 的后置方法 → `seos-finish-output` → 滚动/`change-space-
  requirements`/重画那一块。平常一屏几十行看不出来，可这里一帧要写几百条消息（实测用户那条
  288 条的会话），于是**每条都重画一遍**：整段重画 8.4 秒（冷启动第一次 108 秒），而其中
  「建输出记录」其实只要 0.2 秒、最后那一次真正的重画只要 85 毫秒 —— 慢的全是被逐条触发的
  那次重画。`DO-REDISPLAY-PANE` 的 `with-output-buffered` 挡不住它：它对
  `output-recording-stream` 只把缓冲交到 medium（像素），不碰 `*CHANGING-STREAM*`。
  （`:draw nil` 也一样挡不住 —— force-output 走的是另一条路。）

  所以这里绑定 `*CHANGING-STREAM*`：`stream-force-output` 的 `:around` 方法看到它就只把流
  记进 `*DEFERRED-STREAM-CHANGES*`，不再真去刷；记录照建（`stream-add-text-output` 不看
  这个变量），折叠框要读的光标位置、外接矩形也照样对（`CHAT-DRAW-FOLDED` 自己收文本记录）。
  真正的那一次重画由 `DO-REDISPLAY-PANE` 末尾的 `SEOS-FINISH-OUTPUT` + `DISPATCH-REPAINT`
  收口 —— 那时这两个绑定已经出栈，所以它是真刷。列表里攒下的「推迟」故意丢掉：它们要的只是
  「立刻重画一次」，而末尾那一次会把此刻该显示的都画出来。

  实测（用户那条 288 条的会话，`SDL_VIDEODRIVER=offscreen`）：整段重画 12508ms → **286ms**
  （建记录 201ms + 收尾重画 85ms）。"
  (declare (ignore frame))
  (let ((eikonal.clim.internals::*changing-stream* pane)
        (eikonal.clim.internals::*deferred-stream-changes* '()))
    ;; 这一帧的略缩框区间从现在开始重记（见 *CHAT-FOLDED-REGIONS*）：整段重画，旧的区间
    ;; 是上一帧的，留着就会点错。项区间同理（光标靠它换算 y，见
    ;; *CHAT-TRANSCRIPT-ITEM-REGIONS*）。
    (setf (gethash pane *chat-folded-regions*) '())
    (setf (gethash pane *chat-transcript-item-regions*)
          (make-array 0 :adjustable t :fill-pointer 0))
    (let* ((frame (eikonal.clim:pane-frame pane))
           (session (and (typep frame 'climacs) (frame-chat-session frame))))
      (if (null session)
          (format pane "还没有对话。C-M-O 打开一个目录或文件，它的 AI 就接到这里。~%~%")
          (let ((messages (chat:chat-session-messages session)))
            ;; **顶上什么都不写**（目录与模型名只在窗口最下面那条 info 行上，见 GUI.LISP 的
            ;; DISPLAY-INFO）：这一块面板从第一条消息开始。原来顶上有一行「后端：…    AI 管着：…」，
            ;; 后来改成「目录 + 模型名」，用户最后要的是**两处都不要**，面板顶上于是空了。
            ;;
            ;; 「回合进行中」也不写在这里：跑着时的提示与耗时刻在面板**最下面那一行**
            ;; （见 DISPLAY-CHAT-STATUS）。以前这里也写一句「（回合进行中……）」，于是同一件事
            ;; 在顶上和底下各说一遍 —— 用户要的是「都在最下面」。
            ;; 面板按**项**画（EIKONAL.CHAT 的 CHAT-TRANSCRIPT-ITEMS）：收尾后相邻的思考 /
            ;; 工具调用 / 工具结果并成**一个**折叠框（两个回答之间只占一个框），别的消息一项一条。
            ;; **回合跑着时也折、只是不并串**（用户 2026-10-13 改的口径）：那时每条过程各自
            ;; 折成一行，收尾之后才并成最终那一条总账（见 EIKONAL.CHAT 的
            ;; CHAT-MESSAGE-DEFAULT-FOLD-P 与 CHAT-TRANSCRIPT-ITEMS）。
            (let ((running (eq (chat:chat-session-state session) :running)))
              (chat-draw-transcript-items
               pane (chat:chat-transcript-items messages :running running)))))
      ;; 模型此刻正在生成的那段思考接在最后面（见本文件上面那一节）：它不是一条消息、
      ;; 不进会话，所以不跟着消息表画，而按会话上的实时槽画。槽空了就把旧记录摘掉 ——
      ;; 那表示这一步已经落成正式消息了（见 DSH 桥的 EMIT-TURN-ROWS）。
      (let ((live (and session
                       (or (let ((answer (chat:chat-session-live-answer session)))
                             (and answer (plusp (length answer)) answer))
                           (let ((reasoning (chat:chat-session-live-reasoning session)))
                             (and reasoning (plusp (length reasoning)) reasoning))))))
        (if (and live (plusp (length live)))
            (chat-draw-live-reasoning pane session)
            (remhash pane *chat-live-reasoning-records*)))
      ;; 模型正在问人时，选项框接在整段对话后面（见 QUESTIONS.LISP）：它**不是**一条消息，
      ;; 不进会话，所以不跟着消息画，而按 frame 上挂着的那一问画 —— 任何一次重画（不止这一
      ;; 处刷新的那几次）都画得出它，窗口缩放之类也不会把框弄丢。
      (let ((pending (and (typep frame 'climacs) (frame-user-question frame))))
        (when pending
          (chat-draw-question-choice pane pending)))
      ;; 焦点在面板上时把光标画在**最后**：它要在整段内容之后画才盖在上面；位置是正文
      ;; 字与字之间算出来的那个 x（见 CHAT-DRAW-TRANSCRIPT-CURSOR）。
      (when (typep frame 'climacs)
        (chat-draw-transcript-cursor pane frame))
      ;; 记下这一帧画到哪一条消息、当时回合在不在跑：增量续画（见
      ;; REFRESH-CHAT-TRANSCRIPT-LIVE）靠这两个读数算「这一帧新来了哪几条」，只在两个都
      ;; 对得上时才敢只画尾巴。
      (when session
        (setf (gethash pane *chat-rendered-count*)
              (length (chat:chat-session-messages session))
              (gethash pane *chat-rendered-running-p*)
              (eq (chat:chat-session-state session) :running))))))

(defvar *chat-refresh-queued* (make-hash-table :test #'eq)
  "窗口 → 是不是已经排了一次重画。用来把一串消息的重画**合并成一次**。

为什么必须合并：面板重画是**整段重放**（见 CHAT-TRANSCRIPT-PANE 那段注释），长会话一次要
好几秒；实时投影（见 NOTE-CHAT-MESSAGE-LIVE）一个回合能交出十条上下，一条排一次就会让
frame 线程一直陷在重画里 —— 实测那正是「面板看着冻住、后来的结果显示不出来」的样子。
合并之后每个回合最多积压一次，而且每次刷新显示的都是**此刻**的整段内容，不会丢东西。

清掉它的地方只有两个：REFRESH-CHAT-TRANSCRIPT（整段重放）与 REFRESH-CHAT-TRANSCRIPT-LIVE
（只续画尾巴）—— 面板的两条重画出口都在它们那儿。")

(defvar *chat-pane-locks* (make-hash-table :test #'eq)
  "窗口 → 聊天面板重画那把锁（见 REFRESH-CHAT-TRANSCRIPT）。")

(defun chat-pane-lock (frame)
  "FRAME 的面板重画锁：每窗口一把，第一次用时建。"
  (or (gethash frame *chat-pane-locks*)
      (setf (gethash frame *chat-pane-locks*)
            (eikonal.clim.sys:make-lock "eikonal chat panel"))))

(defvar *chat-scrolling-programmatically* nil
  "我们自己把面板滚到底时绑成 T：别让 SCROLL-EXTENT 的后置方法再刷一次状态行。

读者自己滚（滚轮 / 拖动）时不绑，后置方法才会更新状态行上那个「回到底部」箭头。")

(defvar *chat-pane-drawing* nil
  "面板正在重画 / 续画（已经拿着 CHAT-PANE-LOCK）时绑成 T：SCROLL-EXTENT 的后置方法
不要在这里再刷状态行 —— 那会去拿同一把**非递归**锁，直接报 recursive lock。")

(defun chat-transcript-max-scroll-y (pane viewport)
  "PANE 的内容比 VIEWPORT 高多少：滚动位置的最大值（像素）。"
  (max 0 (- (eikonal.clim:bounding-rectangle-height pane)
            (eikonal.clim:bounding-rectangle-height viewport))))

(defun chat-transcript-scroll-state (pane)
  "PANE 现在的滚动状态「(Y MAX-Y AT-BOTTOM-P)」；量不到给 NIL。

Y 是离内容顶部的距离（0 = 顶），MAX-Y 是滚到底时的 Y。**AT-BOTTOM-P 留 2 像素容差**：
scroller 的坐标是分数，贴底时可能差半个像素；不认这一点，每次刷新都会当成「读者在上
面」而把位置钉住，反而永远不跟底。

dsh web 的滚动归属：读者在底部时新内容跟着走；读者翻上去看历史时，新消息**不该把人拽
回底部**（见它 README 的「滚动归属」）。面板原来每次整段重放都会落到新底部 —— 实测
`scroll-extent` 到 5000 之后追加一条再刷新，位置直接跳到新的 MAX-Y。"
  (when (and pane (eikonal.clim:sheet-grafted-p pane))
    (let ((viewport (eikonal.clim:sheet-parent pane)))
      (when viewport
        (let ((position
                (ignore-errors
                 (multiple-value-list
                  (eikonal.clim:untransform-position
                   (eikonal.clim:sheet-delta-transformation pane viewport)
                   0 0)))))
          (when position
            (let ((y (float (second position) 1.0d0))
                  (max-y (chat-transcript-max-scroll-y pane viewport)))
              (list y max-y (<= (- max-y y) 2)))))))))

(defun chat-transcript-restore-scroll (pane state &key follow)
  "把 PANE 的滚动位置恢复成 STATE；FOLLOW 为真、或读者本来就在底部时，跟到新底部。

新内容可能把 MAX-Y 撑大，所以「恢复旧位置」要拿新的上限再夹一次；读者在底部时则要取
**新的** MAX-Y，而不是 STATE 里那个旧值。"
  (when (and pane state (eikonal.clim:sheet-grafted-p pane))
    (let ((viewport (eikonal.clim:sheet-parent pane)))
      (when viewport
        (destructuring-bind (y max-y at-bottom-p) state
          (declare (ignore max-y))
          (let* ((new-max (chat-transcript-max-scroll-y pane viewport))
                 (target (if (or follow at-bottom-p)
                             new-max
                             (min y new-max))))
            (let ((*chat-scrolling-programmatically* t))
              (ignore-errors (eikonal.clim:scroll-extent pane 0 target)))))))))

(defun chat-transcript-scrolled-up-p (frame)
  "读者是不是**翻在上面**（不在底部）。"
  (let* ((pane (and (typep frame 'climacs) (frame-chat-transcript frame)))
         (state (and pane (chat-transcript-scroll-state pane))))
    (and state (not (third state)))))

(defun chat-scroll-transcript-to-bottom (pane)
  "把对话面板滚到当前内容的底部（状态行那个「↓」按钮点下去走这条）。"
  (let ((viewport (and pane (eikonal.clim:sheet-parent pane))))
    (when viewport
      (let ((*chat-scrolling-programmatically* t))
        (ignore-errors
         (eikonal.clim:scroll-extent
          pane 0 (chat-transcript-max-scroll-y pane viewport)))))))

(defun refresh-chat-transcript (frame &key follow)
  "让对话面板**整段重放**一次（先清、再按会话从头画一遍）。

FOLLOW 为真时重画后滚到新底部（切会话 / 开新对话）；缺省**保持读者的滚动位置**，只有
刷新前本来就在底部才跟底（见 CHAT-TRANSCRIPT-SCROLL-STATE 的注释）。

顺带清掉「已经排了一次重画」那个合并标记（见 *CHAT-REFRESH-QUEUED*）：这里与
REFRESH-CHAT-TRANSCRIPT-LIVE 是面板仅有的两条重画出口，标记只会在它们那儿落回去。

**同一块窗格同一时刻只许一个线程重放**：面板是整段重放，两个线程同时跑就会各画一份、
屏幕上的内容成倍 —— 实测四个线程同时刷，2.7 千像素的对话变成 1.1 万（同一段对话画了四
遍），而且下一次干净的刷新才会恢复。所以这里上一把锁；**回合线程更该走
QUEUE-CHAT-REFRESH**（排队请 frame 线程画），锁只是兜底。"
  (setf (gethash frame *chat-refresh-queued*) nil)
  (let ((pane (frame-chat-transcript frame)))
    (when (and pane (eikonal.clim:sheet-grafted-p pane))
      (eikonal.clim.sys:with-lock-held ((chat-pane-lock frame))
        (let ((*chat-pane-drawing* t)
              (state (chat-transcript-scroll-state pane)))
          (eikonal.clim:redisplay-frame-pane frame pane :force-p t)
          (chat-transcript-restore-scroll pane state :follow follow))))))

(defun chat-transcript-deferred-draw (pane thunk)
  "在 PANE 上画一串输出记录：中途把 force-output 压住，末尾只真刷一次。

道理与 DISPLAY-CHAT-TRANSCRIPT 那段长注释一样：不压的话每个 FORMAT 都触发一次
`seos-finish-output`（实测长会话里约 33~37 毫秒），一条用户消息几行就白等几拍 —— 实测
一次追加 73~87ms，压住之后只剩末尾那一次刷（约 35ms）。末尾那次刷**必须在绑定出栈之后**
调，不然 `stream-force-output` 的 :around 会把它也当成「推迟」丢掉、屏上什么都不变。"
  (let ((eikonal.clim.internals::*changing-stream* pane)
        (eikonal.clim.internals::*deferred-stream-changes* '()))
    (funcall thunk))
  (eikonal.clim:stream-finish-output pane))

(defun append-chat-transcript-items (pane items &optional previous-item)
  "把 ITEMS 续画在 PANE 末尾，**不整段重放**（末尾只刷一次，见 CHAT-TRANSCRIPT-DEFERRED-DRAW）。

PREVIOUS-ITEM 是 ITEMS 之前刚画过的最后一项（见 CHAT-DRAW-TRANSCRIPT-ITEMS）：给排版口判
**第一条**该不该先空一行 —— 追加你刚发的那条时正要用它（见 APPEND-CHAT-TRANSCRIPT-MESSAGE）。

调用方已持有面板锁（见 APPEND-CHAT-TRANSCRIPT-MESSAGE）。"
  (chat-transcript-deferred-draw
   pane
   (lambda ()
     (chat-draw-transcript-items pane items previous-item))))

(defun refresh-chat-transcript-live (frame)
  "面板内容变了一下：**能只续画尾巴就只续画**，不行回落整段重放（REFRESH-CHAT-TRANSCRIPT）。

回合跑着时新来的消息一定接在末尾（见 EIKONAL.CHAT 的 CHAT-TRANSCRIPT-ITEMS：跑着时本回合
的过程行各成一项、不并串），所以只要「上一次也是**在跑着时**整段重放过的」就能安全续画。
这很要紧：整段重放在长会话里一次约 0.3 秒（修折叠口径之前跑着时是 2 秒上下），一个回合能来
十几条消息；只画新来的那几条是几十毫秒。

**实时思考框在的时候不走这条**：框画在最后，新消息得接在它**前面**，续画就得先把框摘下
来 —— 那条路在像素级验证里会跟整段重放差出一段（摘框让面板总高变短、滚动位置对不上）。
所以框的出现 / 消失都交回整段重放、框的**内容**变化只局部重画（见 REFRESH-LIVE-REASONING）。
**别的时候也都回落整段**：回合收尾要把过程行并成总账、切会话/切标签、折叠开关、问人选择框
—— 那些都会改动前面已经画好的项。"
  (setf (gethash frame *chat-refresh-queued*) nil)
  (let* ((pane (frame-chat-transcript frame))
         (session (and (typep frame 'climacs) (frame-chat-session frame)))
         (messages (and session (chat:chat-session-messages session)))
         (count (and pane (gethash pane *chat-rendered-count*))))
    (if (and pane session messages
             (eikonal.clim:sheet-grafted-p pane)
             (eq (chat:chat-session-state session) :running)
             (gethash pane *chat-rendered-running-p*)
             (integerp count)
             (<= count (length messages))
             ;; 实时行不在（记录与两个槽都空）：在的话新消息得插到它前面，见上。
             (null (gethash pane *chat-live-reasoning-records*))
             (zerop (length (chat:chat-session-live-reasoning session)))
             (zerop (length (chat:chat-session-live-answer session)))
             ;; 问人选择框画在最后，续画这条路不碰它：有待答问题就整段重放。
             (null (frame-user-question frame)))
        (eikonal.clim.sys:with-lock-held ((chat-pane-lock frame))
          (let ((*chat-pane-drawing* t)
                (state (chat-transcript-scroll-state pane)))
            (chat-transcript-deferred-draw
             pane
             (lambda ()
               ;; 上一条已经画好的消息也要交给绘制口：**第一条新消息**该不该先空一行靠它判
               ;; （见 CHAT-BLANK-LINE-BEFORE-P）。整段重放那条路从会话开头画起，所以不用给。
               (chat-draw-transcript-items
                pane (nthcdr count messages)
                (and (plusp count) (nth (1- count) messages)))))
            (setf (gethash pane *chat-rendered-count*) (length messages))
            ;; 读者翻在上面时别把新消息甩到底部（见 CHAT-TRANSCRIPT-SCROLL-STATE）。
            (chat-transcript-restore-scroll pane state)))
        (refresh-chat-transcript frame))))

(defun append-chat-transcript-message (frame message)
  "把刚追加上的一条消息直接写在面板末尾，**不整段重放**。

只有「新内容一定接在最后、前面那些项已经画好的排版一个字不变」时才走这条。发送那一刻的
**用户消息**正是这样：它接在末尾，而且你自己的消息从不折、也从不并串（见 EIKONAL.CHAT 的
CHAT-TRANSCRIPT-ITEMS 与 CHAT-MESSAGE-DEFAULT-FOLD-P），所以它作为独立一项画出来，与整段
重放的结果一致。整段重放的代价随会话长度走 —— 实测 2461 条消息时一次 1.8 秒，回车那一下
前后两次就是 4.4 秒的卡顿；只画这一条是毫秒级。

顺手把**增量续画**的读数（*CHAT-RENDERED-COUNT*）推到这一条之后：这条用户消息已经在屏上
了，回合跑着时随后来的消息才好在它后面接着画（见 REFRESH-CHAT-TRANSCRIPT-LIVE）。

**你那条之前的那道空行也走同一条判据**（见 CHAT-BLANK-LINE-BEFORE-P）：这一条接在末尾，
紧挨着的那条就是它的「上一项」，取出来交给排版口，追加这条路才与整段重放画得一模一样。

**别的一律走 REFRESH-CHAT-TRANSCRIPT-LIVE / REFRESH-CHAT-TRANSCRIPT**：回合收尾要把相邻
过程内容并成一条总账、折叠展开状态变化要重排，那些都会改动前面已经画好的项的排版，只有
整段重放才收得回来。"
  (let ((pane (frame-chat-transcript frame)))
    (when (and pane (eikonal.clim:sheet-grafted-p pane))
      ;; 与整段重放共用同一把面板锁：别的线程（回合收尾排队那次）也在画这块窗格。
      (eikonal.clim.sys:with-lock-held ((chat-pane-lock frame))
        (let* ((*chat-pane-drawing* t)
               (session (frame-chat-session frame))
               (messages (and session (chat:chat-session-messages session)))
               ;; 这一条之前刚画过的那一条：会话第一句之前没有东西，给 NIL（那时不空行）。
               (previous (and messages
                              (rest messages)
                              (nth (- (length messages) 2) messages)))
               (state (chat-transcript-scroll-state pane)))
          (append-chat-transcript-items pane (list message) previous)
          (when session
            (setf (gethash pane *chat-rendered-count*)
                  (length messages)
                  (gethash pane *chat-rendered-running-p*)
                  (eq (chat:chat-session-state session) :running)))
          ;; 发送本身就是「回到最新」：读者即使翻在上面，发出这一条之后也跟到底部
          ;; （dsh web 的输入提交同样会恢复跟随）。
          (chat-transcript-restore-scroll pane state :follow t))))))

(defun refresh-live-reasoning (frame)
  "实时行（思考或回答）变了一下：只重画那一行所在记录（不整段重放对话面板）。

记录不在（行还没画过）或两个槽都空了（那一步刚落成正式消息）就回落到
REFRESH-CHAT-TRANSCRIPT-LIVE —— 那两种时候面板要收拾成新的样子（行画上 / 行撤走），
跑着时那条路只续画尾巴。局部重画与整段重放共用同一把面板锁（见 REFRESH-CHAT-TRANSCRIPT）；
回落的调用放在锁**外面**，不然同一把不递归的锁会自己等自己。"
  (let* ((pane (frame-chat-transcript frame))
         (session (and (typep frame 'climacs) (frame-chat-session frame)))
         (live (and session
                    (let ((answer (chat:chat-session-live-answer session)))
                      (if (plusp (length answer))
                          answer
                          (chat:chat-session-live-reasoning session)))))
         (record (and pane (gethash pane *chat-live-reasoning-records*))))
    (cond
      ((and pane live (plusp (length live)) record
            (eikonal.clim:sheet-grafted-p pane))
       (eikonal.clim.sys:with-lock-held ((chat-pane-lock frame))
         (let ((*chat-pane-drawing* t))
           (eikonal.clim:redisplay record pane))))
      ((and pane (or (and live (plusp (length live))) record)
            (eikonal.clim:sheet-grafted-p pane))
       (refresh-chat-transcript-live frame)))))

(defun chat-folded-region-at (pane y)
  "Y 落在的那个略缩区间，没有就是 NIL；万一有几个同时盖住 Y，取**最矮**的一条。

一串过程内容展开后，整串那行总账与里面每条成员各记一个区间，它们**互不重叠**（成员画在
整串下面，见 CHAT-DRAW-FOLDED）；取最矮只是兜底：真出现嵌套时也总是点到里面那个更细的
目标。"
  (let ((hit nil)
        (hit-height nil))
    (dolist (region (gethash pane *chat-folded-regions*) hit)
      (destructuring-bind (item y1 y2) region
        (declare (ignore item))
        (when (and (<= y1 y) (< y y2))
          (let ((height (- y2 y1)))
            (when (or (null hit) (< height hit-height))
              (setf hit region hit-height height))))))))

;;; ---------------------------------------------------------------------------
;;; 输出面板上的光标
;;; ---------------------------------------------------------------------------
;;;
;;; 用户 2026-10-19 要的：「目前光标只能在输入框，我希望光标能放到输出面板上移动；
;;; 当光标移动到折叠框的时候可以按 Tab 展开。」面板不是文本缓冲区，所以光标的锚是
;;; **项 + 第几行 + 行内第几个字**（同日又报「只能在行首」，所以从像素偏移改成了
;;; 行 / 列）：上下方向键在一项里逐行走，走到头就跨到相邻项（一串展开后里面几十行也
;;; 走得进去），左右方向键在一行里逐字走；Tab 拿光标当前 y 去撞
;;; *CHAT-FOLDED-REGIONS*，撞上哪个折叠框就翻哪个。
;;;
;;; **为什么锚项不锚 y**：新消息总是追加在末尾，但折叠框展开/收起、实时思考框出现/
;;; 消失、切会话，都会让同一项在屏幕上的 y 变；只记 y 的话一次重画之后光标就跑到
;;; 别的消息上去了。项的身份用 CHAT-FOLD-ITEM-KEY（过程串取第一条消息）—— 整段重放
;;; 会把过程串那个列表重新 CONS 出来，ITEM 本身不能当锚。行 / 列对同一段内容稳定，
;;; 整段重放之后也还落回原处；行与字宽从这一项的输出记录里反查（见下面「面板光标的
;;; 文本坐标」）。
;;;
;;; 光标画在**正文的字与字之间**（一根 3 像素宽的蓝竖条），不是页区左边那条留白里；
;;; 它是一条自己的顶层输出记录（同 CHAT-DRAW-USER-MESSAGE-BOX 的理由：直接画在镜像上
;;; 的像素不进输出历史，一滚就没了），在显示函数最后画，所以盖在别的东西上面。

(defparameter +chat-transcript-cursor-ink+ (eikonal.clim:make-rgb-color 0.28 0.47 1.00)
  "面板光标的颜色：与编辑区/输入框那块实心光标同一个蓝（见 view/fundamental/view.lisp
的 *CARET-INK*），一眼认得出「现在字/按键在这里」。")

;;; --- 面板光标的「文本坐标」：一项里的行与字 ------------------------------
;;;
;;; 用户 2026-10-19 报「面板光标只能在行首」：原来的锚是「项 + 项内像素偏移」，只够
;;; 上下走，横向永远停在页区左边。要让它在**一行里**左右走，就得知道这一行有哪些字、
;;; 每个字画在哪个 x。面板没有缓冲区，但输出记录里有：一条 DRAW-TEXT-OUTPUT-RECORD
;;; 就是一段文本 run（同一 text-style 的一串字），位置是绝对的流坐标。
;;;
;;; 所以这里把「这一项 y 区间里的文本 run」按 y 归成行、按 x 排好；字宽不自己猜 ——
;;; 走 McCLIM 内部的 POSITION-FROM-TEXT-INDEX / TEXT-INDEX-FROM-POSITION（CLIM 选择与
;;; 拖拽用的同一套，按 run 的 text-style 逐字量，中文全宽、粗体/行内代码各按自己那档）。

(defstruct (chat-transcript-run (:constructor make-chat-transcript-run
                                             (record string x1 y1 x2 y2)))
  "面板里一个文本 run：一条 DRAW-TEXT-OUTPUT-RECORD 的字符串与屏幕矩形。"
  record string x1 y1 x2 y2)

(defstruct (chat-transcript-line (:constructor make-chat-transcript-line (y1 y2 runs)))
  "面板里的一行：同一 y 上的文本 run（表格一行里的几个单元格也归成一行）。"
  y1 y2
  runs                                 ; 从左到右
  (length 0 :type fixnum)              ; 这一行一共多少字（run 串接起来）
  (indent 0 :type fixnum))             ; 第一个非空白字在第几列（右对齐那类前导空格）

(defun chat-transcript-text-run-p (record)
  (typep record 'eikonal.clim.internals::draw-text-output-record))

(defun chat-transcript-collect-runs (record accum)
  "把 RECORD 底下（含自己）的文本 run 收进 ACCUM 的 CAR（倒序）。非文本记录往孩子里钻。

ACCUM 是一个**共享的 CONS**、不是列表本身：递归里 `push` 改的必须是同一个单元，传列表
的话每个递归层各改各的局部绑定，外层什么也收不到（2026-10-19 踩过）。

折叠行、代码卡这些是**复合记录**（框、图标、正文各自成记录），文本 run 藏在里面，
不能只看输出历史的直接孩子。"
  (if (chat-transcript-text-run-p record)
      (multiple-value-bind (x y) (eikonal.clim:output-record-position record)
        (push (make-chat-transcript-run
               record
               (or (ignore-errors (slot-value record 'string)) "")
               x y
               (eikonal.clim:bounding-rectangle-max-x record)
               (eikonal.clim:bounding-rectangle-max-y record))
              (car accum)))
      (eikonal.clim:map-over-output-records
       (lambda (child) (chat-transcript-collect-runs child accum))
       record)))

(defun chat-transcript-make-line (runs)
  "RUNS（同一 y 上、从左到右）→ 一行；算总字数与第一个非空白字的列。"
  (let ((line (make-chat-transcript-line
               (reduce #'min runs :key #'chat-transcript-run-y1)
               (reduce #'max runs :key #'chat-transcript-run-y2)
               runs))
        (base 0)
        (indent nil))
    (dolist (run runs)
      (let* ((text (chat-transcript-run-string run))
             (count (length text)))
        (unless indent
          (let ((first (position-if-not
                        (lambda (char) (member char '(#\Space #\Tab)))
                        text)))
            (when first
              (setf indent (+ base first)))))
        (incf base count)))
    (setf (chat-transcript-line-length line) base
          (chat-transcript-line-indent line) (or indent base))
    line))

(defun chat-transcript-item-lines (pane y1 y2)
  "PANE 上落在 [Y1, Y2) 这一项里的文本行，按屏幕从上到下（向量）。

面板这一帧的输出记录刚画完（见 DISPLAY-CHAT-TRANSCRIPT），输出历史是一棵按矩形剪枝的
树（STANDARD-TREE-OUTPUT-HISTORY），所以拿这一项的 y 区间做一次区域查询即可 —— 不用
在画的时候另记一份。同一 y 上的 run 归一行：表格一行里的单元格是几条独立的文本记录，
归在一起光标才会整行走，而不是逐格跳。"
  (let ((runs (list '()))
        (history (eikonal.clim:stream-output-history pane)))
    (when history
      (eikonal.clim:map-over-output-records-overlapping-region
       (lambda (record) (chat-transcript-collect-runs record runs))
       history
       (eikonal.clim:make-rectangle* 0 y1
                                     (max 1 (eikonal.clim:bounding-rectangle-width pane))
                                     y2)))
    (let ((runs (delete-if (lambda (run)
                             (or (< (chat-transcript-run-y1 run) y1)
                                 (>= (chat-transcript-run-y1 run) y2)
                                 (zerop (length (chat-transcript-run-string run)))))
                           (car runs)))
          (lines '()))
      (dolist (run (sort runs (lambda (a b)
                                (let ((ay (chat-transcript-run-y1 a))
                                      (by (chat-transcript-run-y1 b)))
                                  (if (< (abs (- ay by)) 2)
                                      (< (chat-transcript-run-x1 a)
                                         (chat-transcript-run-x1 b))
                                      (< ay by))))))
        (let ((line (first lines)))
          (if (and line
                   (<= (abs (- (chat-transcript-run-y1 run)
                               (chat-transcript-run-y1 (first line))))
                       2))
              (setf (first lines) (nconc line (list run)))
              (push (list run) lines))))
      (coerce (mapcar #'chat-transcript-make-line (nreverse lines))
              'vector))))

(defun chat-transcript-line-at-y (lines y)
  "LINES（向量）里离 Y 最近的那一行的下标；落在行里就是它。"
  (let ((best 0)
        (best-distance nil))
    (loop for index from 0 below (length lines)
          for line = (aref lines index)
          for distance = (cond ((< y (chat-transcript-line-y1 line))
                                (- (chat-transcript-line-y1 line) y))
                               ((> y (chat-transcript-line-y2 line))
                                (- y (chat-transcript-line-y2 line)))
                               (t 0))
          when (or (null best-distance) (< distance best-distance))
            do (setf best index best-distance distance))
    best))

(defun chat-transcript-column-at-x (pane line x)
  "LINE 里 X 落在第几个字上（0..LENGTH；落在字缝里取后一个字）。

前导空白（右对齐的用户消息）里点/放，落到第一个可见字上（见 CHAT-TRANSCRIPT-LINE-
INDENT）。"
  (let ((base 0)
        (column nil))
    (loop for run in (chat-transcript-line-runs line)
          while (null column)
          do (let ((count (length (chat-transcript-run-string run))))
               (if (<= x (chat-transcript-run-x2 run))
                   (setf column (if (< x (chat-transcript-run-x1 run))
                                    base
                                    (+ base
                                       (eikonal.clim.internals::text-index-from-position
                                        pane (chat-transcript-run-record run)
                                        x (chat-transcript-run-y1 run)))))
                   (incf base count))))
    (max (chat-transcript-line-indent line)
         (or column (chat-transcript-line-length line)))))

(defun chat-transcript-column-position (pane line column)
  "LINE 里第 COLUMN 个字（0..LENGTH）的屏幕位置：返回 (VALUES X Y HEIGHT)。"
  (let* ((runs (chat-transcript-line-runs line))
         (column (max 0 (min column (chat-transcript-line-length line))))
         (height (max 1 (- (chat-transcript-line-y2 line)
                           (chat-transcript-line-y1 line))))
         (base 0)
         (last nil))
    (dolist (run runs)
      (let ((count (length (chat-transcript-run-string run))))
        (if (< column (+ base count))
            (multiple-value-bind (x y)
                (eikonal.clim.internals::position-from-text-index
                 pane (chat-transcript-run-record run) (- column base))
              (return-from chat-transcript-column-position
                (values x y height)))
            (setf last run)))
      (incf base))
    (if last
        (values (chat-transcript-run-x2 last)
                (chat-transcript-run-y1 last)
                height)
        (values (if runs (chat-transcript-run-x1 (first runs)) 0)
                (chat-transcript-line-y1 line)
                height))))

(defun chat-transcript-cursor-state (frame)
  "光标现在在 (VALUES REGION-INDEX REGION LINES LINE-INDEX LINE COLUMN)。

锚是（项身份、行号、列号），越界就夹回来：折叠框展开 / 收起、窗口改宽之后行数会变，
但同一段内容的行与列是稳定的。"
  (multiple-value-bind (index region) (chat-transcript-current-region frame)
    (when region
      (let* ((pane (frame-chat-transcript frame))
             (lines (chat-transcript-item-lines pane (third region) (fourth region))))
        (when (plusp (length lines))
          (let* ((line-index (max 0 (min (frame-chat-transcript-cursor-line frame)
                                         (1- (length lines)))))
                 (line (aref lines line-index))
                 (column (max 0 (min (frame-chat-transcript-cursor-column frame)
                                     (chat-transcript-line-length line)))))
            (values index region lines line-index line column)))))))

(defun chat-transcript-region-index (pane key)
  "KEY 在 PANE 这一帧的项区间里的下标；找不到给 NIL。"
  (let ((regions (chat-transcript-regions pane)))
    (when (and key regions)
      (loop for index from 0 below (length regions)
            when (eq (first (aref regions index)) key)
              return index))))

(defun chat-transcript-current-region (frame)
  "面板光标现在停的那一项，返回 (VALUES 下标 区间)；还没有区间给 NIL。

锚项找不到（切了会话、那一项被并进别的串、或者光标从来没放过）就落到**最后一项**：
面板的默认阅读位置就是最新那条。"
  (let* ((pane (frame-chat-transcript frame))
         (regions (and pane (chat-transcript-regions pane))))
    (when (and regions (plusp (length regions)))
      (let* ((key (frame-chat-transcript-cursor-key frame))
             (index (or (chat-transcript-region-index pane key)
                        (1- (length regions))))
             (region (aref regions index)))
        ;; 把锚修正到这一项：下一帧重画之后还找得到。
        (setf (frame-chat-transcript-cursor-key frame) (first region))
        (values index region)))))

(defun chat-transcript-region-at-y (pane y)
  "离 Y 最近的一项（落在项里就是它，落在两道间隔之间就取近的那边）。"
  (let ((regions (chat-transcript-regions pane))
        (best nil)
        (best-distance nil))
    (when regions
      (loop for region across regions
            for y1 = (third region)
            for y2 = (fourth region)
            for distance = (cond ((< y y1) (- y1 y))
                                 ((> y y2) (- y y2))
                                 (t 0))
            when (or (null best) (< distance best-distance))
              do (setf best region best-distance distance)))
    best))

(defun chat-transcript-place-cursor-at-y (frame y &key x bottom-p)
  "把面板光标放到 Y（给了 X 时再按 X 选字）所在的那一行。

不给 X 时落在这一项的第一个可见字（前导空白不算，见 CHAT-TRANSCRIPT-LINE-INDENT）；
BOTTOM-P 为真时落在最后一行（翻到面板底部按 C-c C-p 时用），列同样取第一个可见字。

光标不再只锚 y：行与列都从**这一帧真画出来的文本 run** 里反查（见
CHAT-TRANSCRIPT-ITEM-LINES），所以「点在哪儿就停在哪个字上」，左右键也走得动。"
  (let* ((pane (frame-chat-transcript frame))
         (region (and pane (chat-transcript-region-at-y pane y))))
    (when region
      (let ((lines (chat-transcript-item-lines pane (third region) (fourth region))))
        (when (plusp (length lines))
          (let* ((line-index (if bottom-p
                                 (1- (length lines))
                                 (chat-transcript-line-at-y lines y)))
                 (line (aref lines line-index))
                 (column (cond (bottom-p (chat-transcript-line-indent line))
                               (x (chat-transcript-column-at-x pane line x))
                               (t (chat-transcript-line-indent line)))))
            (setf (frame-chat-transcript-cursor-key frame) (first region)
                  (frame-chat-transcript-cursor-line frame) line-index
                  (frame-chat-transcript-cursor-column frame) column
                  (frame-chat-transcript-cursor-goal-column frame) column)
            t))))))

(defun chat-transcript-cursor-position (pane frame)
  "面板光标的屏幕位置：返回 (VALUES X Y HEIGHT)；没有光标给 NIL。"
  (multiple-value-bind (index region lines line-index line column)
      (chat-transcript-cursor-state frame)
    (declare (ignore index region lines line-index))
    (chat-transcript-column-position pane line column)))

(defun chat-transcript-cursor-y (pane frame)
  "面板光标在流坐标里的上沿与行高，返回 (VALUES Y LINE-HEIGHT)；没有光标给 NIL。

上下滚动（CHAT-TRANSCRIPT-SCROLL-CURSOR-INTO-VIEW）与 Tab 撞折叠框（
CHAT-TRANSCRIPT-TOGGLE-FOLD-AT-CURSOR）都要这个 y。"
  (multiple-value-bind (x y height) (chat-transcript-cursor-position pane frame)
    (declare (ignore x))
    (when y (values y height))))

(defun chat-draw-transcript-cursor (pane frame)
  "把面板光标画出来（焦点在面板上才画）：一根落在字与字之间的淡蓝竖条。

位置来自 CHAT-TRANSCRIPT-COLUMN-POSITION（这一行第几个字画在哪），所以光标会跟着正文
走，不再钉在页区左边。它是一条自己的顶层输出记录（同用户消息那块填充：直接画在镜像上
的像素不进输出历史，一滚就没了），在显示函数最后画，盖在正文上面。"
  (when (and (typep frame 'climacs)
             (frame-chat-transcript-active frame))
    (multiple-value-bind (x y height) (chat-transcript-cursor-position pane frame)
      (when (and x y)
        ;; 先收掉这一帧最后那段文本记录：下面的记录要按流坐标摆。
        (eikonal.clim:stream-close-text-output-record pane)
        (let* ((scale *ui-scale*)
               (width (max 2 (round (* 3 scale))))
               ;; 上下各收进一小档：整档行高贴着上下两行，看着像一根柱子。
               (inset (max 1 (round (* 0.10 height))))
               (top (+ y inset))
               (bottom (- (+ y height) inset))
               (x (max 0 (min (round x)
                              (max 0 (- (round (eikonal.clim:bounding-rectangle-width pane))
                                        width)))))
               (record
                 (eikonal.clim:with-output-to-output-record
                     (pane 'eikonal.clim:standard-sequence-output-record)
                   (eikonal.clim.extensions:draw-rounded-rectangle*
                    pane x top (+ x width) bottom
                    :ink +chat-transcript-cursor-ink+
                    :radius (max 1 (round (* 1.5 scale)))
                    :filled t))))
          (eikonal.clim:stream-add-output-record pane record))))))

(defun chat-transcript-scroll-cursor-into-view (frame)
  "光标跑出视口就把它拉回来（与编辑区的 MOVE-VIEWPORT-TO-CURSOR 同一个意思）。"
  (let* ((pane (frame-chat-transcript frame))
         (state (and pane (chat-transcript-scroll-state pane))))
    (when (and pane state (eikonal.clim:sheet-grafted-p pane))
      (multiple-value-bind (y line-height) (chat-transcript-cursor-y pane frame)
        (when y
          (destructuring-bind (top max-top at-bottom) state
            (declare (ignore max-top at-bottom))
            (let* ((viewport (eikonal.clim:sheet-parent pane))
                   (height (and viewport
                                (eikonal.clim:bounding-rectangle-height viewport)))
                   (margin (* 2 line-height)))
              (when (and height (plusp height))
                (let ((target
                        (cond ((< y (+ top margin))
                               (- y margin))
                              ((> (+ y line-height) (- (+ top height) margin))
                               (- (+ y line-height) height (- margin)))
                              (t nil))))
                  (when target
                    (let ((*chat-scrolling-programmatically* t))
                      (ignore-errors
                       (eikonal.clim:scroll-extent
                        pane 0
                        (max 0 (min target
                                    (chat-transcript-max-scroll-y pane viewport))))))))))))))))

(defun chat-transcript-focus (frame &key x y)
  "把焦点交给输出面板（也可以直接点面板，见 HANDLE-EVENT）。

X / Y 给定时光标落在点中的那一行那个字上（鼠标点下去的位置）；只给 Y 时落在那一行第一个
可见字；都不给时保留原来的锚，从来没有锚就落在**视口顶部**那一项 —— 读者翻到上面按
C-c C-p，不该被甩回底部。"
  (when (typep frame 'climacs)
    (setf (frame-chat-input-active frame) nil
          (frame-chat-transcript-active frame) t)
    (let ((pane (frame-chat-transcript frame)))
      (cond
        ((and x y) (chat-transcript-place-cursor-at-y frame y :x x))
        (y (chat-transcript-place-cursor-at-y frame y))
        ((null (chat-transcript-region-index
                pane (frame-chat-transcript-cursor-key frame)))
         (let* ((state (and pane (chat-transcript-scroll-state pane)))
                (top (if state (first state) 0))
                (at-bottom (and state (third state))))
           (chat-transcript-place-cursor-at-y
            frame (if at-bottom most-positive-fixnum (+ top 30))
            :bottom-p at-bottom))))
    ;; 整帧重画一次：文本窗格那块光标这次要灭（见 GUI.LISP 的 CARET-SHOWN-P），
    ;; 面板这根要亮。之后只动面板就够了（见 CHAT-TRANSCRIPT-MOVE）。
    (eikonal.clim:redisplay-frame-panes frame :force-p t)
    (chat-transcript-scroll-cursor-into-view frame)
    t)))

(defun chat-transcript-move (frame direction)
  "面板光标上/下走一行、左/右走一个字；走到边界就跨到相邻行 / 相邻项。返回 T 表示位置变了。

上下保留**目标列**（GOAL-COLUMN，见 GUI.LISP）：行长不一样时先夹到行尾，再往下还回原来
那一列，跟编辑区一样。左右越过行首 / 行尾时跨到上一行末尾 / 下一行开头；纵向落到一行上
时跳过前导空白（右对齐的用户消息、缩进代码），落在第一个可见字上。"
  (multiple-value-bind (index region lines line-index line column)
      (chat-transcript-cursor-state frame)
    (when region
      (let* ((pane (frame-chat-transcript frame))
             (regions (chat-transcript-regions pane))
             (goal (max (frame-chat-transcript-cursor-goal-column frame)
                        (chat-transcript-line-indent line)))
             (goal-p nil)
             (moved nil))
        (labels ((cross-to-region (new-index at-end-p)
                   "把光标挪到第 NEW-INDEX 项的第一行 / 最后一行；那一项没有文本给 NIL。"
                   (let* ((new-region (aref regions new-index))
                          (new-lines (chat-transcript-item-lines
                                      pane (third new-region) (fourth new-region))))
                     (when (plusp (length new-lines))
                       (setf index new-index
                             region new-region
                             lines new-lines
                             line-index (if at-end-p (1- (length new-lines)) 0)
                             line (aref new-lines line-index)
                             column (if at-end-p
                                        (chat-transcript-line-length line)
                                        (chat-transcript-line-indent line)))
                       t))))
          (ecase direction
            (:previous
             (cond
               ((plusp line-index)
                (decf line-index)
                (setf line (aref lines line-index)
                      column (min goal (chat-transcript-line-length line))
                      moved t))
               ((plusp index)
                (setf moved (cross-to-region (1- index) t)))))
            (:next
             (cond
               ((< line-index (1- (length lines)))
                (incf line-index)
                (setf line (aref lines line-index)
                      column (min goal (chat-transcript-line-length line))
                      moved t))
               ((< index (1- (length regions)))
                (setf moved (cross-to-region (1+ index) nil)))))
            (:left
             (cond
               ((plusp column)
                (decf column)
                (setf goal-p t moved t))
               ((plusp line-index)
                (decf line-index)
                (setf line (aref lines line-index)
                      column (chat-transcript-line-length line)
                      goal-p t moved t))
               ((plusp index)
                (when (cross-to-region (1- index) t)
                  (setf goal-p t moved t)))))
            (:right
             (cond
               ((< column (chat-transcript-line-length line))
                (incf column)
                (setf goal-p t moved t))
               ((< line-index (1- (length lines)))
                (incf line-index)
                (setf line (aref lines line-index)
                      column 0
                      goal-p t moved t))
               ((< index (1- (length regions)))
                (when (cross-to-region (1+ index) nil)
                  (setf column 0
                        goal-p t
                        moved t))))))
          (when moved
            (setf (frame-chat-transcript-cursor-key frame) (first region)
                  (frame-chat-transcript-cursor-line frame) line-index
                  (frame-chat-transcript-cursor-column frame) column)
            (when goal-p
              (setf (frame-chat-transcript-cursor-goal-column frame) column))
            (refresh-chat-transcript frame)
            (chat-transcript-scroll-cursor-into-view frame)
            t))))))

(defun chat-transcript-toggle-fold-at-cursor (frame)
  "Tab：把光标当前 `y` 撞到的折叠框展开 / 收起；没撞到就试光标停在的那一项。

用户 2026-10-19 要的是「光标移到折叠框时按 Tab 展开」。用 `y` 去撞而不是只看当前项，
是因为一串过程内容展开后里面每条成员各占一个折叠行，光标停在某条成员上时 Tab 该翻
**那一条**（与鼠标点它一样），不是翻整串。

返回 T 表示真翻了一个折叠框；NIL 表示这里没有可翻的东西（调用方提示一下）。"
  (let* ((pane (frame-chat-transcript frame))
         (hit (multiple-value-bind (y line-height)
                  (chat-transcript-cursor-y pane frame)
                (declare (ignore line-height))
                (and y (chat-folded-region-at pane y))))
         (item (if hit
                   (first hit)
                   (multiple-value-bind (index region)
                       (chat-transcript-current-region frame)
                     (declare (ignore index))
                     (and region (second region))))))
    (cond
      ((null item) nil)
      ((not (chat-fold-item-p item)) nil)
      (t
       ;; 收起一串时，光标可能正停在里面某条成员上 —— 那条会跟着消失，于是把锚挪到
       ;; 整串自己那一行（键就是它的第一条消息，见 CHAT-FOLD-ITEM-KEY）。
       (let ((key (chat-fold-item-key item)))
         (toggle-chat-fold-item item)
          (setf (frame-chat-transcript-cursor-key frame) key
                (frame-chat-transcript-cursor-line frame) 0
                (frame-chat-transcript-cursor-column frame) 0
                (frame-chat-transcript-cursor-goal-column frame) 0)
         (refresh-chat-transcript frame)
         (chat-transcript-scroll-cursor-into-view frame)
         t)))))

(defmethod eikonal.clim:handle-event ((pane chat-transcript-pane)
                                      (event eikonal.clim:pointer-button-press-event))
  "点面板：把焦点交给它、光标放到点中的那一行；点在折叠框上再顺手翻那个框。

2026-10-19 之前面板不接受键盘焦点（只有输入框有光标），点击唯二的作用是翻折叠框；
现在点哪儿都先把焦点与光标拿过来（见 CHAT-TRANSCRIPT-FOCUS），**点到折叠框仍然翻它**
（用户原有的手感不变）。命中靠最近一帧记下的区间（见 *CHAT-FOLDED-REGIONS*）。
整串展开后里面每条成员各有一个区间（见 CHAT-FOLDED-REGION-AT）：点某条成员只翻那一条，
点整串那行总账才翻整串。"
  (let* ((frame (eikonal.clim:pane-frame pane))
         (x (eikonal.clim:pointer-event-x event))
         (y (eikonal.clim:pointer-event-y event))
         (hit (chat-folded-region-at pane y)))
    (chat-transcript-focus frame :x x :y y)
    (when hit
      ;; 命中项是**项**（一串过程内容时是那个列表，见 CHAT-DRAW-FOLDED 与
      ;; CHAT-FOLD-ITEM-KEY）；用 TOGGLE-CHAT-FOLD-ITEM 分派到串 / 单条那两格状态。
      (toggle-chat-fold-item (first hit))
      ;; 焦点刚才落在 y/x 那个字上；翻完重新排版，锚挪到被翻的这一项本身（第一行第一字）。
      (setf (frame-chat-transcript-cursor-key frame)
            (chat-fold-item-key (first hit))
            (frame-chat-transcript-cursor-line frame) 0
            (frame-chat-transcript-cursor-column frame) 0
            (frame-chat-transcript-cursor-goal-column frame) 0)
      (refresh-chat-transcript frame)
      (chat-transcript-scroll-cursor-into-view frame))))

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
分子是**最后一次请求**的 prompt 侧 token（见 DSH.LISP 的 TURN-LAST-PROMPT-TOKENS），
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

(defvar *chat-status-send-regions* (make-hash-table :test #'eq)
  "状态行 → 「发送」箭头所在的横向区间 (X1 X2)；没有箭头就是 NIL。

状态行空闲时在右端画一个蓝色 `↑`，点它执行 COM-CHAT-SEND（和回车同一个命令）。读者翻在
上面时右端显示的是回到底部 `↓`，两者不同时出现。")

(defvar *chat-status-button-regions* (make-hash-table :test #'eq)
  "状态行 → 最近一帧「回到底部」箭头所在的横向区间 (X1 X2)；没有箭头就是 NIL。

箭头是**状态行上的一个文字按钮**（不是浮动圆钮）：dsh web 在读者翻上去时显示一个
回到底部按钮，这里把它放在始终可见的状态行右端，省掉一块浮动窗格。区间按流坐标记，
HANDLE-EVENT 拿点击的 x/y 来撞；显示函数每次重画先清空，画上了才记。")

(defun display-chat-status (frame pane)
  "把底下那行状态写进 PANE（只在显式刷新时被调到，见 REFRESH-CHAT-STATUS）。

**只写字，不画框**：在这块窗格的显示函数里 `DRAW-RECTANGLE*` 会让 `C-x e` 那次布局
不生效（实测：编辑区收不回来、面板一直铺满整幅；画面里也不报错），所以「它是输出框的
最后一行」这件事靠**位置**表达 —— 状态行紧贴对话区 scroller 的下缘（那边原来那条 12 像素
的横向滚动条已经关掉，见 MAKE-CHAT-RACK），中间不留缝。

读者翻在上面时，行尾多一个 `↓`（见 *CHAT-STATUS-BUTTON-REGIONS*）：点到它就把对话滚回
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
    (setf (gethash pane *chat-status-button-regions*) nil
          (gethash pane *chat-status-send-regions*) nil)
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
          (setf (gethash pane *chat-status-send-regions*)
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
            (setf (gethash pane *chat-status-button-regions*) (list x1 x2))))))))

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
        (send (gethash pane *chat-status-send-regions*))
        (region (gethash pane *chat-status-button-regions*)))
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
     (ignore-errors (queue-chat-refresh context :full t)))))

(defparameter +chat-clock-interval+ 0.25
  "那一拍多久走一格（秒）。

0.5 → 0.25：底下那行「跑了多久」只要跟得上眼睛，可**实时思考框**要更勤地看会话上那个
槽（模型吐字比 0.5 秒密得多），0.25 是「看着实时」与「frame 线程别太忙」之间的折中。
每一拍只重画一行状态；实时框只在槽真变了的那一拍请 frame 线程局部重画。")

(defvar *chat-live-reasoning-seen* (make-hash-table :test #'eq)
  "窗口 → 上一拍看到的实时思考正文。用来只在**真变了**的时候请 frame 线程重画。")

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
                (unless (equal live (gethash frame *chat-live-reasoning-seen*))
                  (setf (gethash frame *chat-live-reasoning-seen*) live)
                  (ignore-errors
                   (eikonal.clim:execute-frame-command frame '(com-chat-refresh-live)))))
              (ignore-errors
               (eikonal.clim:execute-frame-command frame '(com-chat-refresh-status))))
     (ignore-errors
      (eikonal.clim:execute-frame-command frame '(com-chat-refresh-status)))
     (remhash frame *chat-live-reasoning-seen*))
   :name "eikonal chat clock"))

;;; ---------------------------------------------------------------------------
;;; 会话：按当前标签页的对象（锚点目录）取
;;; ---------------------------------------------------------------------------
;;;
;;; 一个目录一条会话，会话由 CHAT 的登记表按锚点去重。标签页到会话这一跳分两步：
;;; 「这个标签页是哪个对象」由 BUFFER-OBJECT 从 filepath 读出来（见 gui.lisp），
;;; 「这个对象该挂哪条会话」交给 CHAT-ANCHOR-FOR-PATH（目录挂自己，文件继承最靠根的
;;; 祖先会话）。所以本层不用自己攒任何会话表。

(defun buffer-anchor (buffer)
  "BUFFER 这个标签页的 AI 锚点目录。

有 filepath 就按它是目录还是文件算（目录对象挂它自己，文件对象按继承规则找最靠根的
祖先会话）；没有 filepath 的临时缓冲区挂在进程当前目录下。"
  (let ((object (buffer-object buffer)))
    (if object
        (chat:chat-anchor-for-path (base:object-path object) (base:object-kind object))
        (uiop:ensure-directory-pathname (uiop:getcwd)))))

(defun buffer-chat-session (buffer)
  "BUFFER 这个标签页的那条会话：按它的锚点目录取（同一个锚点共享同一条对话）。"
  (chat:chat-session-for-anchor (buffer-anchor buffer)))

;;; ---------------------------------------------------------------------------
;;; 当前页面的正文：随回合带给 AI 的那一块
;;; ---------------------------------------------------------------------------
;;;
;;; 两条门槛，缺一不附：
;;;
;;;   1. **只有当前页面**（PRESENT-BUFFER）那一块。别的标签页的正文一律不传给 AI ——
;;;      会话有可能被好几块标签页共用（挂在同一个锚点目录下），但那不代表它们的正文该
;;;      一起送出去。
;;;   2. 只有**跟盘上那份不一样**的（BUFFER-MODIFIED-P）：还没落盘的临时缓冲区，或者
;;;      打开的文件改了还没保存。刚落盘的文件不附 —— AI 的工作目录就是它的锚点目录，
;;;      要看那份就自己去读（`cat`）；附一份一样的只是白占地方。改了就必须附，否则 AI
;;;      按盘上那份旧的回答，等于骗人。
;;;
;;; 空白正文也不附。附上去之后由 CHAT 的 CHAT-ATTACH-CONTEXT 去重（同一段不重复堆进
;;; 会话历史）。

(defun current-page-label (buffer)
  "这一段正文在给模型的那句话里叫什么：缓冲区名字；有改动而盘上还是旧的，就点明
「还没保存」—— 不然模型会以为自己看到的就是盘上那份。"
  (let ((name (utils:name buffer)))
    (if (buffer-file buffer)
        (format nil "~a，改动还没保存" name)
        name)))

(defun editor-page-buffer (frame)
  "编辑器那一块当前页面的缓冲区：**聊天输入框不算**（见 GUI.LISP 的 EDITOR-WINDOW）。

「随回合带给 AI 的正文」「面板跟着哪个标签页」问的都是它 —— 人把字交给输入框之后，
这两件事不该跟着变。"
  (let ((window (editor-window frame)))
    (and window (buffer-of-pane window))))

(defun current-page-context (frame)
  "当前页面那一块要随回合带给 AI 的正文；不该附就给 NIL。

返回两个值：正文与它的名字（写在给模型的那句话里）。判定见本节开头那两条门槛。"
  ;; **问编辑器那一块，不问 PRESENT-WINDOW**：发送那一刻字正打在输入框里，当前窗格是
  ;; 输入框，而它不是我正在编辑的那个页面 —— 那正是我发出去的这句话本身。所以页面
  ;; 指的是编辑区那一块（见 GUI.LISP 的 EDITOR-WINDOW）。
  (let ((buffer (editor-page-buffer frame)))
    (when (and buffer
               (base:buffer-modified-p buffer))
      (let ((text (base:buffer-text buffer)))
        (when (plusp (length (string-trim '(#\Space #\Tab #\Newline #\Return) text)))
          (values text (current-page-label buffer)))))))

;;; ---------------------------------------------------------------------------
;;; 读一行、发出去
;;; ---------------------------------------------------------------------------

(defun longest-common-prefix (strings)
  "STRINGS 的最长公共前缀（空表给空串）。

按**字符**比，不按字节：候选里有汉字时按 `STRING=` 一段段砍会砍出半个字符。"
  (if (null strings)
      ""
      (let ((first (reduce (lambda (a b) (if (< (length a) (length b)) a b)) strings)))
        (subseq first 0
                ;; 比的是 STRINGS 全体，不是 (REST STRINGS)：FIRST 是从里面挑出来的那一个，
                ;; 它自己也在其中 —— 拿 `(rest strings)` 当被比的一侧，当 FIRST 恰好就是
                ;; 第二个元素时（两个候选等长时 REDUCE 返回后一个）会变成「自己跟自己比」，
                ;; 于是永远相等、前缀算成整个字符串（实测："abc"/"def" 得到 "def"）。
                ;; 自己跟自己比一次没有代价，也改不了结果。
                (loop for i from 0 below (length first)
                      while (every (lambda (string) (char= (char string i) (char first i)))
                                   strings)
                      finally (return i))))))

(defun complete-string (input completions)
  "把 INPUT 按 COMPLETIONS 补全，返回（补好的字符串，补动了吗）两个值。

规则就是迷你缓冲的通用规则：候选里以 INPUT 开头的那些，若只剩一个就整个补上，否则补到
它们的最长公共前缀。**补不动时第一个值原样返回、第二个值是 NIL**，调用方去 BEEP、去列
候选。大小写敏感（Emacs 的缓冲区名也是敏感的）。"
  (let ((matches (remove-if-not
                  (lambda (candidate)
                    (and (<= (length input) (length candidate))
                         (string= input candidate :end2 (length input))))
                  completions)))
    (cond ((null matches) (values input nil))
          ((null (cdr matches))
           (values (first matches) (not (string= (first matches) input))))
          (t (let ((prefix (longest-common-prefix matches)))
               (values prefix (not (string= prefix input))))))))

(defun gesture-character (gesture)
  "GESTURE 里那个**字符**；不是字符手势（键名、没有字符的事件）给 NIL。

**别只看 `CHARACTERP`**：真键盘上带 Shift 的字符（`#\\A`、`#\\!`，以及输入法在按住
Shift 时交出来的 `（`）在后端那边是**事件对象**，字符挂在 `KEYBOARD-EVENT-CHARACTER`
上而不是手势本身 —— SDL2 的 textinput 事件按当时的修饰键态构造，Shift 还按着就带着
Shift 位；命令表匹配会把 Shift 位清掉（见 McCLIM 的 `EVENT-MATCHES-GESTURE-P`），
可「没人绑过的字符」这条回调拿到的是事件对象。只认 `CHARACTERP` 的话，按住 Shift 打
出来的非 ASCII 字（中文全角括号就是）会被当成认不出，报成「NIL is not bound」。"
  (typecase gesture
    (character gesture)
    (eikonal.clim:keyboard-event (eikonal.clim:keyboard-event-character gesture))
    (t nil)))

(defun gesture-char-or-key-name (gesture)
  "把手势规整成「字符或键名关键字」；认不出给 NIL。

**真键盘与合成按键送来的形状不一样**，读行那条路三种都要认：

  * 合成按键（`PUSH-KEY` / `DISTRIBUTE-EVENT`）自己带着 `:KEY-CHARACTER`，读手势直接拿到
    **字符**（`#\\Return` 之类）；
  * 真键盘上，SDL2 后端只给**编辑键**补字符（它自己的 `*KEY-NAME->CHARACTER*`：Return /
    Backspace / Tab / Delete），**小键盘回车之类没有那一格** —— 那种手势就是**键名**
    （`:KP-ENTER`），而且 `ACTIVATION-GESTURE-P` 也未必认；
  * 别的后端（或 CLIM 直接把事件交出来时）还可能是**事件对象**本身。

少了这一手，前两种里没被认出的那一半会被 `COND` 默默丢掉 —— 表现就是「字打进去了、
按回车没反应」（用户报的正是这个：那一问的答案是 `selected: []`、`custom: \"111111\"`，
前面几次回车全被吃掉，最后一次才把攒着的一行交上去）。"
  (cond ((gesture-character gesture))
        ((and (symbolp gesture) (keywordp gesture)) gesture)
        ((typep gesture 'eikonal.clim:keyboard-event)
         (eikonal.clim:keyboard-event-key-name gesture))
        (t nil)))

(defun read-minibuffer-line (pane prompt &key default completions)
  "在 PANE 上读一整行（先显示 PROMPT）：可打印字符累积、退格删一个、Return 结束、Escape 取消。

返回（读到的字符串，取消了吗）两个值；取消时第一个值是 NIL。

- DEFAULT 非 NIL 时，空输入按 Return 得到它（Emacs 的默认值：`C-x b` 空输入就是「上一个
  缓冲区」）。**空串和 NIL 是两件事**：空串是「读到了空输入」，NIL 才是取消 —— `C-x b`
  的空输入有意义，所以不能把空串也当取消。
- COMPLETIONS 是一串候选字符串：TAB 按 `COMPLETE-STRING` 补；补不动就 BEEP，并把候选
  列在迷你缓冲上（下一次按键重画时会擦掉）—— 不为它另开一扇窗。

每读一个手势就把整行重画一遍（窗格只有一行，重画最省事也最不会错）。结束时不擦提示：
调用方接着 `MINI:DISPLAY-MESSAGE` 之类会自己擦。

**这是本树里读「自由文本」的唯一一条路**，谁要提示用户敲一段文字都用它。理由见文件头
那段：CLIM 的 `ACCEPT` 在迷你缓冲上不可用（走命令循环会把调用它的那次 Return 漏成
「空输入」而插进默认值的打印形式，不走命令循环则每次都在内部报
『The function COMMON-LISP:STREAM is undefined』）。

**只能在命令里调**（也就是在编辑器的命令循环线程上）：它读的那串事件是**整个 frame
共享的**，另起一个线程去读就会和命令循环抢键 —— 实测聊天面板的读取线程把打字全吃掉了，
编辑器一个字都没收到。"
  (let ((chars (make-array 0 :adjustable t :fill-pointer 0)))
    ;; LABELS 而不是 FLET：这几个局部函数互相调用（REDRAW 调 TEXT、TRY-COMPLETE 调
    ;; TEXT 与 REPLACE-TEXT）—— FLET 的名字只在 body 里可见，**不在彼此的定义里**，
    ;; 于是那些调用会被编成对全局函数的调用（实测：运行时 "The function
    ;; EIKONAL.CLIM.BASE::TEXT is undefined"，C-x b 看着像「什么都没发生」）。
    (labels ((text () (coerce chars 'string))
             (redraw ()
               (eikonal.clim:window-clear pane)
               (format pane "~a~a" prompt (text))
               (finish-output pane))
             (replace-text (string)
               (setf (fill-pointer chars) 0)
               (loop for char across string do (vector-push-extend char chars)))
             (try-complete ()
               (multiple-value-bind (completed changed-p)
                   (complete-string (text) completions)
                 (when changed-p (replace-text completed))
                 (redraw)
                 (unless changed-p
                   (eikonal.clim:beep)
                   (when completions
                     (mini:display-message
                      "补全候选：~{~a~^  ~}~:[~;  …~]"
                      (subseq completions 0 (min 10 (length completions)))
                      (> (length completions) 10)))))))
      (redraw)
      (loop
        (let* ((raw (eikonal.clim:read-gesture :stream pane))
               (gesture (gesture-char-or-key-name raw)))
          (cond
            ;; Escape 取消：返回 NIL，让调用方知道「什么都没输入」和「输入了空串」的区别。
            ((or (and (characterp gesture) (char= gesture #\Escape))
                 (eq gesture :escape))
             (return (values nil t)))
            ;; Return／Newline／小键盘回车都当结束。这里**三种形状都要认**（见
            ;; GESTURE-CHAR-OR-KEY-NAME 的注释）：光认字符时，小键盘回车那种「只有键名、
            ;; 没有字符」的手势会被整个丢掉，表现就是「按回车没反应」（用户报的正是这个）。
            ;; `ACTIVATION-GESTURE-P` 对自己判一次（它对裸字符手势未必可靠 —— esclados
            ;; 的输入层注释里记着同一件事），所以两个都留着。
            ((or (eikonal.clim:activation-gesture-p raw)
                 (and (characterp gesture)
                      (or (char= gesture #\Return) (char= gesture #\Newline)))
                 (member gesture '(:return :newline :enter :kp-enter :linefeed)
                         :test #'eq))
             (let ((line (text)))
               (return (values (if (and (zerop (length line)) default) default line)
                               nil))))
            ((or (and (characterp gesture)
                      (or (char= gesture #\Backspace) (char= gesture #\Rubout)))
                 (member gesture '(:backspace :delete) :test #'eq))
             (when (plusp (fill-pointer chars))
               (decf (fill-pointer chars))
               (redraw)))
            ;; TAB 补全。字符与控制键两种写法都收：SDL2 那边 Tab 既可能是 `#\Tab`，
            ;; 也可能是键名 `:TAB`（见 McCLIM 的 *KEY-NAME->CHARACTER* 一族）；Shift-Tab
            ;; 在 SDL2 那边是 `:BACKTAB`，一样当补全（补的方向相反没有意义 —— 候选只有
            ;; 一列）。
            ((or (and (characterp gesture) (char= gesture #\Tab))
                 (eq gesture :tab)
                 (eq gesture :backtab)
                 (eq gesture :iso-left-tab))
             (try-complete))
            ((and (characterp gesture) (graphic-char-p gesture))
             (vector-push-extend gesture chars)
             (redraw))))))))

;;; ---------------------------------------------------------------------------
;;; 输入框：一块真窗格，点进去就能写（Trae 的输入框）
;;; ---------------------------------------------------------------------------
;;;
;;; 它**不是**「先起个提示、再等一行」的迷你缓冲，也没有另一个模式开关：输入框自己就是
;;; 一块文本窗格加一个缓冲区。「打进哪个光标、按键查哪张表」只由**当前窗格**一件事决定
;;; （见 GUI.LISP 的 PRESENT-WINDOW 与下面的 CHAT-INPUT-FOCUS）—— 于是插入、退格、
;;; 移动、多行、C-k 全都走编辑器现成那套命令，这里一个字都不用另写。
;;;
;;; 输入框那个缓冲区带 `CHAT-INPUT-MODE`（见文件末尾），于是按键查的是 CHAT-INPUT-TABLE：
;;; 它继承 fundamental-table（编辑键照旧有效），只把回车换成「发出去」、Escape 换成
;;; 「交给编辑器」。
;;;
;;; 它在面板里占三行，前面那条 12 像素的窄边与编辑窗格一样（底色的一条空白，
;;; 见 MAKE-GUTTER-PANE）；正文从那条窄边右边 6 像素的内边距起，没有提示符。

(defun chat-input-focus (frame)
  "把字交给输入框：PRESENT-WINDOW 从此指向它（见 GUI.LISP 的同名方法）。

顺带把**输出面板的焦点**摘掉（两者互斥）：面板上那根光标由 CHAT.LISP 画，不摘的话
一次 POST 之后输入框与面板各亮一根，看不出字会打到哪里。"
  (setf (frame-chat-input-active frame) t
        (frame-chat-transcript-active frame) nil)
  (let ((pane (frame-chat-input frame)))
    (when (and pane (eikonal.clim:sheet-grafted-p pane))
      (update-view pane (eikonal.clim:stream-default-view pane))))
  ;; 模式行显示的是当前缓冲区，换焦点它就该跟着变；它不是文本窗格，走整帧那一路最省事。
  (eikonal.clim:redisplay-frame-panes frame :force-p t))

(defun chat-input-leave (frame)
  "交回编辑器：字再打进编辑窗格那块缓冲区（点编辑区也一样）。

输出面板的焦点也在这里一并摘掉 —— 点编辑区是「两边都不要」的那个动作。"
  (let ((changed (or (frame-chat-input-active frame)
                     (frame-chat-transcript-active frame))))
    (when changed
      (setf (frame-chat-input-active frame) nil
            (frame-chat-transcript-active frame) nil)
      (eikonal.clim:redisplay-frame-panes frame :force-p t))))

(defun chat-input-refresh (frame)
  "把输入框重画一次（光标与刚打的字要立刻看得见）。"
  (let ((pane (frame-chat-input frame)))
    (when (and pane (eikonal.clim:sheet-grafted-p pane))
      (update-view pane (eikonal.clim:stream-default-view pane)))))

(defun chat-input-clear (buffer)
  "清空输入缓冲区（只留一个空行），光标回到开头。

不用编辑命令 `COM-ERASE-BUFFER`：它按 UNIT 走，而这里要的是「**无论光标停在哪**都清干净」。
往前删到末尾、再往后删到开头，两条终止条件都是光标协议自己的谓词，停得住。"
  (let ((cursor (edit:point buffer)))
    (loop until (eikonal.cluffer:end-of-buffer-p cursor)
          do (edit:delete-item-forward cursor))
    (loop until (eikonal.cluffer:beginning-of-buffer-p cursor)
          do (edit:delete-item-backward cursor))))

;;; ---------------------------------------------------------------------------
;;; 输入框历史：上下方向键像 bash 那样翻
;;; ---------------------------------------------------------------------------
;;;
;;; 翻历史的**语义**全在语言中立那一层（见 CHAT 的 HISTORY.LISP）：这一层只做三件事 ——
;;; 按键时把输入框当前文本喂进去、拿回该显示什么；发送成功 / 换会话时复位；游标按输入框
;;; 缓冲区存。历史条目就是这条会话里已经发出去的用户消息（会话落盘，所以跨重启保留）。

(defvar *chat-input-history* (make-hash-table :test #'eq)
  "输入框缓冲区 → 它的翻历史游标（见 CHAT 的 CHAT-HISTORY-CURSOR）。

按缓冲区认（EQ）：一个 frame 的输入框只有一个缓冲区，换了会话还是同一个缓冲区 —— 所以
换会话时要显式复位（见 SHOW-CHAT-SESSION），不能等游标自己发现。")

(defun chat-input-history-cursor (buffer session)
  "BUFFER 的翻历史游标；没有就照 SESSION 当前的历史造一个。"
  (or (gethash buffer *chat-input-history*)
      (setf (gethash buffer *chat-input-history*)
            (chat:make-chat-history-cursor
             :entries (and session (chat:chat-history-entries session))))))

(defun reset-chat-input-history (frame)
  "把 FRAME 输入框的翻历史状态复位（发送成功、换会话时调）。

历史条目此时**重新照当前会话取一遍**：刚发出去的那条用户消息因此立刻能翻到。游标还没
造过（人还没按过上/下）就什么都不做 —— 第一次按的时候自然照那时取的历史造。"
  (let ((buffer (and frame (frame-chat-input-buffer frame))))
    (when buffer
      (let ((cursor (gethash buffer *chat-input-history*)))
        (when cursor
          (chat:chat-history-reset
           cursor
           (let ((session (frame-chat-session frame)))
             (and session (chat:chat-history-entries session)))))))))

(defun chat-input-set-text (buffer text)
  "把输入框缓冲区的内容整个换成 TEXT，光标留在**末尾**（翻出来就能接着改）。"
  (chat-input-clear buffer)
  (edit:insert-items (edit:point buffer) text)
  text)

(defun chat-input-history (frame direction)
  "输入框里按上/下：问翻历史那层该显示什么，**变了才**动输入框。

DIRECTION 是 `:previous`（上）或 `:next`（下）。光标落在新内容的末尾（bash 就是这样）。
翻之前那一行若有改动，改动由那一层记在工作副本上 —— 会话里真正的用户消息一个字不动。"
  (let ((buffer (and frame (frame-chat-input-buffer frame))))
    (when buffer
      (let* ((session (and frame (frame-chat-session frame)))
             (cursor (chat-input-history-cursor buffer session)))
        (multiple-value-bind (text changed-p)
            (ecase direction
              (:previous (chat:chat-history-previous cursor (base:buffer-text buffer)))
              (:next     (chat:chat-history-next cursor (base:buffer-text buffer))))
          (when changed-p
            (chat-input-set-text buffer text)
            (chat-input-refresh frame)))))))

(defun chat-input-send (frame)
  "把输入框里的正文发给 AI（全是空白就不发），发出去了才清空它、光标留在里面。"
  (let* ((buffer (frame-chat-input-buffer frame))
         (text (and buffer (base:buffer-text buffer)))
         (trimmed (and text
                       (string-trim '(#\Space #\Tab #\Newline #\Return) text))))
    (let ((sent (when (and trimmed (plusp (length trimmed)))
                  (send-chat-message frame (string-right-trim '(#\Newline #\Return) text)))))
      ;; 回合没开成（上一回合还在跑）就把字留在输入框里，别让它悄悄消失。
      (when (and buffer sent)
        (chat-input-clear buffer)
        ;; 发出去了：翻历史的状态复位（index 回 draft、draft 清空），并重新取一遍历史 ——
        ;; 刚发的这条立刻能翻到。
        (reset-chat-input-history frame))
      (when buffer
        ;; **这里以前调 CHAT-INPUT-FOCUS**：它做的是 `REDISPLAY-FRAME-PANES :FORCE-P T`
        ;; —— 整个 frame（含整段对话面板）又重放一遍，于是回车那一下前后两次整段重放
        ;; （实测 2461 条消息时共 4.4 秒）。输入框本来就是焦点，回车只需要把清空后的
        ;; 那一行更新一下（下面的 CHAT-INPUT-REFRESH），所以只把焦点标记立住、不整帧重画。
        (setf (frame-chat-input-active frame) t)))
    (chat-input-refresh frame)))

(defmethod eikonal.clim:handle-event ((pane chat-input-pane)
                                      (event eikonal.clim:pointer-button-press-event))
  "点输入框就进去写。光标落在哪儿由文本窗格那套命中测试另管（这一下只管焦点）。"
  (declare (ignore event))
  (chat-input-focus (eikonal.clim:pane-frame pane)))

(defmethod eikonal.clim:handle-event :before
    ((pane text-pane) (event eikonal.clim:pointer-button-press-event))
  "点编辑区就把字交回编辑器（与 Trae 一样：点哪儿就谁收字）。

输入框自己也是文本窗格，所以要把它跳过去 —— 它那个方法紧跟着会把焦点收回来。"
  (declare (ignore event))
  (unless (typep pane 'chat-input-pane)
    (let ((frame (eikonal.clim:pane-frame pane)))
      (when (typep frame 'climacs)
        (chat-input-leave frame)))))

(defmethod cmd:command-for-unbound-gestures ((frame climacs) gestures)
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
能不能把候选字交给 SDL2 的 textinput 事件 —— 那一段没验过。

**字符要从事件里取（见 `GESTURE-CHARACTER`），不能只看 `CHARACTERP`**：中文全角括号
`（`/`）` 是在按住 Shift 敲 `(`/`)` 时由输入法交出来的，后端把它做成**带字符的事件
对象**，只看 `CHARACTERP` 会落空、报成「NIL is not bound」。"
  ;; 焦点在输出面板上：打的字**不该**悄悄跑进输入框（面板上根本看不见它们）。吞掉，
  ;; 什么也不做 —— 用户按 Tab 是想翻折叠框，按别的字多半是误触。
  (when (frame-chat-transcript-active frame)
    (return-from cmd:command-for-unbound-gestures
      (list 'com-chat-transcript-ignore)))
  (let ((character (gesture-character (car (last gestures)))))
    (when (and character (graphic-char-p character))
      (list 'com-insert-item character))))

(eikonal.clim:define-command (com-chat-refresh :name "Refresh the chat panel"
                                               ;; global-table 的道理同
                                               ;; COM-ANSWER-USER-QUESTION：这条命令由
                                               ;; 回合线程排队请 frame 线程执行，而命令循环
                                               ;; 按焦点窗格那张表筛。
                                               :command-table global-table) ()
  "把对话面板重画一次（frame 线程）。回合线程收到新的思考/工具结果时排一条。

**能只续画尾巴就只续画**（见 REFRESH-CHAT-TRANSCRIPT-LIVE）：回合跑着时一个回合能来十几
条消息，整段重放在长会话里一次要好几秒。"
  (let ((frame eikonal.clim:*application-frame*))
    (when (typep frame 'climacs)
      ;; 排在后面的那些合并成这一次：一次刷新就把此刻该显示的都显示出来了（清标记在
      ;; REFRESH-CHAT-TRANSCRIPT / REFRESH-CHAT-TRANSCRIPT-LIVE 里）。
      (refresh-chat-transcript-live frame))))

(eikonal.clim:define-command (com-chat-refresh-all :name "Refresh the chat panel (full)"
                                                   ;; 同 COM-CHAT-REFRESH：由别的线程（折叠摘要
                                                   ;; 生成那条）排队请 frame 线程执行。
                                                   :command-table global-table) ()
  "把对话面板**整段重放**一次（frame 线程）。折叠摘要有新内容时排这条（见
QUEUE-CHAT-REFRESH 的 FULL）：那改的是已经画好的那一行的字，续画尾巴碰不到。"
  (let ((frame eikonal.clim:*application-frame*))
    (when (typep frame 'climacs)
      (refresh-chat-transcript frame))))

(eikonal.clim:define-command (com-chat-refresh-status :name "Refresh the chat status line"
                                                      ;; global-table 的道理同 COM-CHAT-REFRESH：
                                                      ;; 这条命令由回合线程（那口钟）排队请
                                                      ;; frame 线程执行。
                                                      :command-table global-table) ()
  "把面板底下那行状态重画一次（回合计时每 0.25 秒排一条，见 START-CHAT-CLOCK）。"
  (let ((frame eikonal.clim:*application-frame*))
    (when (typep frame 'climacs)
      (refresh-chat-status frame))))

(eikonal.clim:define-command (com-chat-refresh-live :name "Refresh the live thinking view"
                                                   ;; 同 COM-CHAT-REFRESH-STATUS：由那口钟排队
                                                   ;; 请 frame 线程执行。
                                                   :command-table global-table) ()
  "把实时思考框重画一次（那口钟看到会话上的槽变了才排，见 START-CHAT-CLOCK）。"
  (let ((frame eikonal.clim:*application-frame*))
    (when (typep frame 'climacs)
      (refresh-live-reasoning frame))))

(eikonal.clim:define-command (com-chat-reclaim-trees :name "Reclaim idle agent trees"
                                                    :command-table global-table) ()
  "手动拆掉没有 agent 的空闲树（dsh 后端；自动回收见 EIKONAL_DSH_TREE_IDLE_SECONDS）。

传 0 意思是「现在就拆所有没有 agent 的」：正在跑或在等下一句的会话有 agent，不会被拆。
拆完再打开同一个目录会重新装树，会话按 BACKEND-SESSION 续上，对话不丢。"
  (let ((frame eikonal.clim:*application-frame*))
    (when (typep frame 'climacs)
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
  (declare (ignore message))
  (unless (gethash frame *chat-refresh-queued*)
    (setf (gethash frame *chat-refresh-queued*) t)
    (ignore-errors
     (eikonal.clim:execute-frame-command frame '(com-chat-refresh))))
  message)

(defvar *chat-session-frames* (make-hash-table :test #'eq)
  "正在跑回合的会话 → 它的窗口。SEND-CHAT-MESSAGE 进回合时登记、出来时摘。

模型向人提问时（见 QUESTIONS.LISP）只有 agent，后端反查出会话，界面再靠这张表找到该问
哪扇窗口。")

(defvar *last-chat-frame* nil
  "最近一次接管的 climacs 窗口：认不出会话时的回落目标（见 QUESTIONS.LISP）。")

(defun note-chat-frame (frame)
  (setf *last-chat-frame* frame)
  frame)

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
    (if (null session)
        nil
        (multiple-value-bind (context label) (current-page-context frame)
          (let ((prompt (chat:chat-begin-turn session text)))
            (if (null prompt)
                (progn
                  (mini:display-message "上一回合还在跑，等它答完再发")
                  nil)
                (progn
                  ;; 刚发的那条接在最后，只画它一条就够 —— **不整段重放**（长会话下那是
                  ;; 好几秒的卡顿，见 APPEND-CHAT-TRANSCRIPT-MESSAGE）。
                  (let ((message (car (last (chat:chat-session-messages session)))))
                    (when (chat-user-message-p message)
                      (append-chat-transcript-message frame message)))
                  ;; 底下那行状态立刻转成「深度求索中，用时 0.0 秒」，并由那口钟接着走（见
                  ;; START-CHAT-CLOCK）：模型想事儿时可能几十秒不吐一个字，没有它那一行
                  ;; 就冻着。
                  (refresh-chat-status frame)
                  (start-chat-clock frame session)
                  ;; 这一回合期间，模型可能问人（QUESTIONS.LISP）：把会话与窗口的对应
                  ;; 登记上，会话结束再摘掉。
                  (setf (gethash session *chat-session-frames*) frame)
                  (eikonal.clim.sys:make-process
                   (lambda ()
                     (unwind-protect
                          ;; ON-MESSAGE = 边跑边画：后端每交出一条就请 frame 重画一次。
                          ;; 消息本身由 CHAT-FINISH-TURN 先记进会话（见那边 ON-MESSAGE
                          ;; 那段），这里只管「让面板立刻看见」；模型在想什么、调了什么
                          ;; 工具因此实时可见，而不是等整个回合跑完才一起蹦出来。
                          (chat:chat-finish-turn session prompt
                                                 :context context :label label
                                                 :on-message
                                                 (lambda (message)
                                                   (note-chat-message-live
                                                    frame message)))
                       (remhash session *chat-session-frames*)
                       ;; 收尾：状态那行这时候才拿得到用量与总时间。**排队请 frame 线程
                       ;; 画**，不在这儿直接 redisplay（回合线程直接画会和命令循环那次
                       ;; 撞上，面板内容成倍，见 QUEUE-CHAT-REFRESH）。
                       (queue-chat-refresh frame)))
                   :name "eikonal chat turn")
                  t)))))))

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

(eikonal.clim:define-command (com-chat-write :name "Write a chat message"
                                             :command-table global-table) ()
  "把字交给输入框（也可以直接点它那三行）。

这时**当前窗格就是输入框**（见 GUI.LISP 的 PRESENT-WINDOW），于是打的字进它；回车
发出、Escape 或点一下编辑区就交回编辑器。"
  (let ((frame eikonal.clim:*application-frame*))
    (if (null (frame-chat-session frame))
        (mini:display-message "还没有对话：C-M-O 先打开一个目录或文件")
        (chat-input-focus frame))))

(eikonal.clim:define-command (com-chat-scroll-to-bottom
                                :name "Scroll the chat panel to the bottom"
                                :command-table global-table) ()
  "把对话面板滚回最新一条（与状态行右端那个 `↓` 同一个动作）。"
  (let ((frame eikonal.clim:*application-frame*))
    (when (typep frame 'climacs)
      (let ((transcript (frame-chat-transcript frame)))
        (when transcript
          (chat-scroll-transcript-to-bottom transcript)
          (refresh-chat-status frame))))))

(eikonal.clim:define-command (com-chat-toggle-folded :name "Fold or unfold long messages"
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

(eikonal.clim:define-command (com-new-chat :name "Start a new chat"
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

(eikonal.clim:define-command (com-chat-interrupt :name "Interrupt the running turn"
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

(eikonal.clim:define-command (com-chat-send :name "Send chat message"
                                            :command-table chat-input-table) ()
  (chat-input-send eikonal.clim:*application-frame*))

(eikonal.clim:define-command (com-chat-leave-input :name "Leave the chat input"
                                                   :command-table chat-input-table) ()
  (chat-input-leave eikonal.clim:*application-frame*))

;;; 上/下：翻历史。这张表继承 fundamental-table，而上下在 motion-table 里绑的是「按显示行
;;; 移动」—— 在这里直接绑就**覆盖**了那一对，编辑区照旧按显示行移动（见
;;; BASE/MOTION-TABLE.LISP，那里一个字不动）。手势是**键名** `(:up)` / `(:down)`：SDL2
;;; 把箭头键报成没有字符的键名，写成字符手势永远匹配不上。
(eikonal.clim:define-command (com-chat-history-previous :name "Previous chat input history"
                                                        :command-table chat-input-table) ()
  (chat-input-history eikonal.clim:*application-frame* :previous))

(eikonal.clim:define-command (com-chat-history-next :name "Next chat input history"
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

(eikonal.clim:define-command (com-chat-transcript-previous
                              :name "Move the chat cursor up"
                              :command-table chat-transcript-table) ()
  "面板光标上移一行（到项首再按就跨到上一项的最后一行）。"
  (chat-transcript-move eikonal.clim:*application-frame* :previous))

(eikonal.clim:define-command (com-chat-transcript-next
                              :name "Move the chat cursor down"
                              :command-table chat-transcript-table) ()
  "面板光标下移一行（到项尾再按就跨到下一项的第一行）。"
  (chat-transcript-move eikonal.clim:*application-frame* :next))

(eikonal.clim:define-command (com-chat-transcript-left
                              :name "Move the chat cursor left"
                              :command-table chat-transcript-table) ()
  "面板光标左移一个字（到行首再按就跨到上一行的行尾）。"
  (chat-transcript-move eikonal.clim:*application-frame* :left))

(eikonal.clim:define-command (com-chat-transcript-right
                              :name "Move the chat cursor right"
                              :command-table chat-transcript-table) ()
  "面板光标右移一个字（到行尾再按就跨到下一行的行首）。"
  (chat-transcript-move eikonal.clim:*application-frame* :right))

(eikonal.clim:define-command (com-chat-transcript-toggle-fold
                              :name "Unfold the message under the chat cursor"
                              :command-table chat-transcript-table) ()
  "Tab：展开 / 收起光标下面的那个折叠框（键是用户 2026-10-19 点名的）。

光标停在一串过程内容里展开出来的某条成员行上时，翻的是**那一条**（与鼠标点它一样）；
停在整串的总账行上才翻整串。停在不能折的正文上时提示一下，什么也不改。"
  (let ((frame eikonal.clim:*application-frame*))
    (unless (chat-transcript-toggle-fold-at-cursor frame)
      (mini:display-message "光标下面没有可展开的内容"))))

(eikonal.clim:define-command (com-chat-transcript-leave
                              :name "Leave the chat output"
                              :command-table chat-transcript-table) ()
  "Escape：把焦点交回输入框（接着打字；再按 Escape 才回编辑区）。"
  (chat-input-focus eikonal.clim:*application-frame*))

(eikonal.clim:define-command (com-chat-transcript-ignore
                              :name "Ignore the key"
                              :command-table chat-transcript-table) ()
  "焦点在面板上时打出来的普通字符：什么也不做（见
CMD:COMMAND-FOR-UNBOUND-GESTURES 上的方法）。"
  nil)

;;; 输出面板 / 输入框之间那道门：C-c C-p 去面板（p = panel），面板里 Escape / C-M-R 回
;;; 输入框。C-c C-p 在 C-c 前缀下还没有主（那条前缀目前只有 C-c C-c）。
(eikonal.clim:define-command (com-chat-focus-transcript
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
