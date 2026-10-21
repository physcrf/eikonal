;;; 聊天面板：编辑器窗口左侧常驻的一块，与文本编辑并排（Trae solo 的构型）。
;;;
;;; 三件事定下了这个文件的样子：
;;;
;;;   1. **面板是 eikonal frame 自己的两个窗格**，不是独立的 frame。原来那一套
;;;      （CHAT-FRAME：自己的窗口、自己的顶层循环、自己的线程）没了 —— 聊天与文本编辑
;;;      同处一个窗口，左边聊天、右边编辑。
;;;   2. **一块面板，它跟着当前标签页走**：每个标签页按自己的锚点目录牵一条会话
;;;      （见 BUFFER-CHAT-SESSION 与 CHAT 的 CHAT-ANCHOR-FOR-PATH），切标签就换它显示
;;;      的那条。挂在同一个目录下的标签页共享同一条对话 —— 那就是「打开某目录的 AI
;;;      之后，再打开它下面（或子目录下面）的文件，聊天框继承最上级那个 AI」。另外，
;;;      随回合带给模型的还有**当前页面**那块正文 —— 但只有它跟盘上那份不一样时
;;;      （还没落盘的临时缓冲区、或者改过还没保存的文件），见 CURRENT-PAGE-CONTEXT。
;;;   3. **回合在别的线程上跑**。eikonal.harness 这个移植里回合是同步的（没有事件循环，见 dsh 的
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
(cl:in-package #:eikonal.editor.base)

;;; 状态行与排队刷新在 CHAT-STATUS.LISP / CHAT-COMMANDS.LISP 里，本文件先声明签名，
;;; 免得编译时把它们当未定义函数（运行时它们都已加载）。
(declaim (ftype (function (t) t) refresh-chat-status)
         (ftype (function (t t) t) start-chat-clock)
         (ftype (function (t &key (:full t)) t) queue-chat-refresh)
         ;; 富内容渲染在 CHAT-RENDER.LISP 里（加载在本文件之后）。
         (ftype (function (t t) t) chat-draw-user-message)
         (ftype (function (t t t) t) chat-draw-markdown)
         (ftype (function (t t) t) chat-draw-live-reasoning))

;;; ---------------------------------------------------------------------------
;;; 面板上的两个窗格
;;; ---------------------------------------------------------------------------

;;; 对话面板。它混 PANE-MIXIN（与文本窗格一样）：frame 的 EXECUTE-FRAME-COMMAND :AFTER
;;; 会把刚执行的命令记到当前窗格上，而那个写入口只有 PANE-MIXIN 有 —— 不混的话每条命令
;;; 都会报 NO-APPLICABLE-METHOD。
;;;
;;; :DISPLAY-TIME T（默认值）而不是 :COMMAND-LOOP 是**必须**的（2026-10-08 改）：
;;;
;;; CLIM 那边这块窗格的重画规则是（见 frames.lisp 的 REDISPLAY-FRAME-PANE）：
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

(defclass chat-transcript-pane (pane:pane-mixin eikonal.clim:application-pane)
  ((folded-regions :initform '() :accessor chat-transcript-folded-regions)
   (item-regions :initform (make-array 0 :adjustable t :fill-pointer 0)
                 :accessor chat-transcript-item-regions)
   (live-reasoning-record :initform nil
                          :accessor chat-transcript-live-reasoning-record)
   ;; 这一帧画的那条光标记录：移动光标时只删它、重画它，不整段重放（见
   ;; CHAT-TRANSCRIPT-REDRAW-CURSOR）。
   (cursor-output-record :initform nil :accessor chat-transcript-cursor-output-record)
   (rendered-count :initform nil :accessor chat-transcript-rendered-count)
   (rendered-running-p :initform nil :accessor chat-transcript-rendered-running-p)
   ;; When true, DISPLAY-CHAT-TRANSCRIPT draws the *chat-transcript* buffer text
   ;; instead of replaying message records.  Experimental step 2 of the buffer
   ;; migration; see documentation/chat-transcript-buffer.md.
   (buffer-mode-p :initform nil :accessor chat-transcript-buffer-mode-p)
   ;; Lines scrolled away from the bottom in buffer mode (0 = latest).
   (buffer-scroll-lines :initform 0 :accessor chat-transcript-buffer-scroll)
   ;; 屏幕行 chunk 的缓存：宽度变化失效，文本变化用 STRING= 检测；每次重画都量所有行
   ;; 是慢路径。
   (chunk-cache-text :initform nil :accessor chat-transcript-chunk-text)
   (chunk-cache-width :initform nil :accessor chat-transcript-chunk-width)
   (chunk-cache :initform nil :accessor chat-transcript-chunks))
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
;;;
;;; 跑着时头像那只鲸鱼**逐帧动**（照 dsh web 的 60 帧 APNG，见 CHAT-STATUS.LISP 的
;;; ANIMATE-CHAT-STATUS-WHALE）：它单独是一条输出记录，动画那一拍只删它、画它、重放它那块
;;; 小矩形，不带着这行字重画。WHALE-RECORD 记的就是这一帧挂在历史上的那条记录。
(defclass chat-status-pane (pane:pane-mixin eikonal.clim:application-pane)
  ((send-region :initform nil :accessor chat-status-send-region)
   (button-region :initform nil :accessor chat-status-button-region)
   (whale-record :initform nil :accessor chat-status-whale-record))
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

(defclass chat-transcript-buffer-pane (chat-transcript-pane)
  ((buffer :initarg :buffer :accessor chat-transcript-buffer-pane-buffer
           :documentation "这块窗格显示的只读 transcript 缓冲区。")
   ;; 这一帧的折叠视图（见 BUILD-CHAT-TRANSCRIPT-BUFFER-VIEW）：文本、行、消息区间、
   ;; 折叠行。光标/选区都活在这份**视图文本**的 (行, 列) 里，而不是 cluffer 光标。
   (view :initform nil :accessor chat-transcript-buffer-view)
   ;; 建 VIEW 时的会话指纹。方向键只动光标，会话没变就复用这份视图 —— 每一步重拼
   ;; 整段 700k 字的文本会把移动拖成 100ms 级（见 CHAT-TRANSCRIPT-BUFFER-VIEW-SIGNATURE）。
   (view-stamp :initform nil :accessor chat-transcript-buffer-view-stamp)
   (point-line :initform nil :accessor chat-transcript-buffer-point-line)
   (point-column :initform 0 :accessor chat-transcript-buffer-point-column)
   (goal-column :initform 0 :accessor chat-transcript-buffer-goal-column)
   ;; 选区的另一端；NIL 表示没有选区。point 与 anchor 谁前谁后无所谓，用时归一。
   (anchor-line :initform nil :accessor chat-transcript-buffer-anchor-line)
   (anchor-column :initform 0 :accessor chat-transcript-buffer-anchor-column)
   ;; 鼠标左键按下后正在拖：位移时更新 point，松开时结束。
   (dragging-p :initform nil :accessor chat-transcript-buffer-dragging-p)
   ;; 这一帧画出来的屏幕行：((LINE-INDEX CHUNK-START X1 X2 Y1 Y2 CHUNK) ...)，
   ;; 点鼠标时按它反查 (行, 列)，不靠逐字 presentation 命中框。
   (page-entry-boxes :initform nil :accessor chat-transcript-buffer-page-entry-boxes)
   (page-top :initform 0 :accessor chat-transcript-buffer-page-top)
   ;; 这一帧画的光标记录：方向键只动它，不整页重画（见
   ;; CHAT-TRANSCRIPT-BUFFER-REDRAW-CARET）。
   (caret-record :initform nil :accessor chat-transcript-buffer-caret-record)
   ;; 光标方块的几何（LEFT TOP RIGHT BOTTOM CHARACTER BASELINE STYLE）。方向键快路径
   ;; 拿它把旧方块擦掉、把旧字补回去，不碰输出历史（见 CHAT-TRANSCRIPT-BUFFER-REDRAW-CARET）。
   (caret-geometry :initform nil :accessor chat-transcript-buffer-caret-state))
  (:default-initargs
   ;; 不挂 eikonal view：这块窗格直接从缓冲区文本画一个个屏幕行。 这样做有两个原因：
   ;; 1) 它不能把缓冲区推进 BASE:VIEWS，否则会多出一个标签页；2) eikonal view 量整段
   ;;    文本（2 万行要十几秒），而这里只画可见的几屏。
   :display-function 'display-chat-transcript-buffer
   :display-time t
   :incremental-redisplay nil))

(defun chat-transcript-buffer-pane-p (pane)
  (typep pane 'chat-transcript-buffer-pane))

;;; 输入框**不画提示符**（用户 2026-10-19 要求去掉左边那个 `❯`）：正文和光标直接从
;;; 内边距起，与编辑窗格一样；空着时的「发消息…」占位提示照旧。

;; 定义在文件末尾（模式与它的构造函数在那边，紧挨着命令表读起来顺），这里先说一声。
(declaim (ftype (function (t) t) prepare-chat-input-buffer))

;; 模型问人时那个选择框画在 QUESTIONS.LISP 里（提问那一圈的逻辑都在那儿），这里也先说
;; 一声：CHAT.LISP 排在它前面编（见 eikonal.editor.asd 的 :serial t），可显示函数要调它。
(declaim (ftype (function (t t) t) chat-draw-question-choice))

;; 你的消息要**自己折行**才能保住右沿（见下面「你发的消息」那一节），折行器与实时思考框
;; 共用、定义在本文件靠后那一节。先声明一下，读的人不必往下翻才知道有这个函数。
(declaim (ftype (function (t t t) t) chat-wrap-lines))
;; 命中 presentation 的那一步在 chat-render.lisp 里（它比本文件晚编）。
(declaim (ftype (function (t t) t) chat-dispatch-presentation-click))

;; 「页区右沿」那把小尺子定义在「你发的消息」那一节（紧挨 CHAT-PAGE-WIDTH），而折叠行那
;; 一节排在它前面就要用（摘要截到离右沿留白处为止）。同样先说一声。
(declaim (ftype (function (t) t) chat-page-right-edge))

;; 项的稳定身份（过程串取第一条消息）定义在「折叠项」那一节，比项区间的记录晚；先说
;; 一声，见 CHAT-TRANSCRIPT-NOTE-ITEM-REGION。
(declaim (ftype (function (t) t) chat-fold-item-key))

;; 输出面板那根光标的绘制 / 定位在 HANDLE-EVENT 之前那一节，而显示函数排在它前面。
(declaim (ftype (function (t t) t) chat-draw-transcript-cursor))
(declaim (ftype (function (t t) t) chat-transcript-buffer-scroll-by))
(declaim (ftype (function (t t) t) update-chat-transcript-buffer))
(declaim (ftype (function (t) t) chat-transcript-text))
(declaim (ftype (function (t) t) com-describe-chat-message))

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

(defparameter *chat-transcript-buffer-pane-enabled* t
  "缓冲区窗格总开关。NIL 时 C-c C-v 只提示、不做布局切换。

2026-10-20：切换路径改成「只画最后一页 + 增量追加」之后重新打开。2026-10-21 起
`*CHAT-TRANSCRIPT-BUFFER-PANE-DEFAULT*` 为 T，开窗默认就是它；旧消息面板用 C-c C-v 回退。
")

(defparameter *chat-transcript-buffer-pane-default* t
  "开窗时默认显示真正的缓冲区窗格；NIL 则仍显示旧消息面板。

**注意**：这块窗格用的是自己的只读缓冲区 `*chat-transcript-pane*`，不是 `C-c C-t`
导出用的 `*chat-transcript*`。两者分开，前者才不会被当成普通标签页（见 GUI.LISP 的
FRAME:BUFFERS）。
")

(defun chat-transcript-pane-enabled-p ()
  "这次启动要不要把缓冲区窗格搭起来：总开关或默认显示任一为真。"
  (or *chat-transcript-buffer-pane-enabled*
      *chat-transcript-buffer-pane-default*))

(defun install-chat-transcript-pane (frame)
  "给 FRAME 造缓冲区窗格（缓冲区 + 窗格 + 裁剪用 scroller），返回 scroller。

只造一次；不把窗格塞进 switcher —— 显示哪一块由调用方决定。缓冲区名字带
`-pane`，与 `C-c C-t` 导出的 `*chat-transcript*` 分开：它只属于这块窗格，不能出现在
标签页、`C-x b` 或模型看到的缓冲区表里（见 GUI.LISP 的 FRAME:BUFFERS）。
"
  (or (frame-chat-buffer-scroller frame)
      (let* ((buffer (make-new-buffer frame "*chat-transcript-pane*"))
             (pane (eikonal.clim:make-pane
                    'chat-transcript-buffer-pane
                    :name 'chat-transcript-buffer
                    :buffer buffer
                    ;; 宽度必须给具体值：+FILL+ 放进 SCROLLING 会变成 1e18，
                    ;; 第一次重画会报 no applicable method。高度同样固定。
                    :width *window-width*
                    :max-width *window-width*
                    :min-width *window-width*
                    :height *chat-scroll-height*
                    :max-height *chat-scroll-height*
                    :min-height *chat-scroll-height*)))
        (setf (frame-chat-buffer-pane frame) pane
              (frame-chat-buffer-buffer frame) buffer)
        (setf (eikonal.clim:stream-recording-p pane) t)
        (setf (eikonal.clim:stream-end-of-line-action pane) :allow)
        ;; 必须包一层 SCROLLING 做**裁剪**：第一次切换时 switcher 可能还没拿到
        ;; 最终高度，窗格固定 1044 会伸到 status/input 下面；点击 input 区域也会
        ;; 落到那块窗格上，表现就是“鼠标在下面两行、响应在上面”。
        ;; 页的滚动仍由 CHAT-TRANSCRIPT-BUFFER-SCROLL 负责，scroller 只做 clip
        ;; （窗格高度 = viewport 高度，正常情况下不会滚）。
        (let ((scroller (eikonal.clim:scrolling
                            (:height *chat-scroll-height* :scroll-bar nil)
                          pane)))
          (setf (frame-chat-buffer-scroller frame) scroller)
          scroller))))

(defun make-chat-rack (frame)
  "把聊天面板搭出来：对话区在上、输入框在下，竖着摞在一个 rack 里（逻辑全在本文件）。

输入框那个缓冲区在这里造、模式在这里设、视图在这里挂。挂上的视图会被 ATTACH-VIEW
推给 `(BASE:VIEWS FRAME)`，而那张表就是「标签表」—— 所以 FRAME:BUFFERS 与 FRAME:WINDOWS
都要把输入框滤掉（见 GUI.LISP），否则面板底下那块会变成一个标签页。

输入框自带 scroller（写长了它自己滚）；缓冲区窗格也包一层 scroller 只做裁剪，
页的滚动由 CHAT-TRANSCRIPT-BUFFER-SCROLL 负责。"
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
                                       :min-width width))
         ;; 对话区只放一个孩子：旧面板或缓冲区窗格。切换时只动这个 vrack 的孩子，
         ;; 不会改变 status / input 在 rack 里的顺序。
         (switcher (eikonal.clim:make-pane 'vrack-pane
                                           :height *chat-scroll-height*
                                           :max-height *chat-scroll-height*
                                           :min-height *chat-scroll-height*)))
    (setf (frame-chat-rack frame) rack
          (frame-chat-transcript frame) transcript
          (frame-chat-status frame) status
          (frame-chat-input frame) input
          (frame-chat-input-buffer frame) buffer
          (frame-chat-buffer-pane frame) nil
          (frame-chat-buffer-buffer frame) nil
          (frame-chat-buffer-scroller frame) nil)
    ;; 先设模式再造视图：视图是按缓冲区**当时**的模式给的（见 MAKE-VIEW-FOR-BUFFER）。
    (attach-view input (make-view-for-buffer buffer))
    ;; dsh web 的输入框在空着时有一行灰色占位提示；这里用短版「发消息…」，输入一个字
    ;; 就消失，退光又回来（见 LOW-LEVEL DRAW-LINE 里的 LINE-PLACEHOLDER）。
    (setf (view-placeholder (eikonal.clim:stream-default-view input))
          "发消息…")
    (setf (frame-chat-transcript-switcher frame) switcher)
    (let ((transcript-scroller
            (eikonal.clim:scrolling (:height *chat-scroll-height* :scroll-bar nil)
              transcript)))
      (setf (frame-chat-transcript-scroller frame) transcript-scroller)
      (eikonal.clim:sheet-adopt-child switcher transcript-scroller))
    ;; 缓冲区窗格按开关搭。不搭的时候连缓冲区都不造：它一旦挂上视图就会被
    ;; FRAME:BUFFERS 当成标签页（见 GUI.LISP），哪怕原型从没显示过。
    (when (chat-transcript-pane-enabled-p)
      (let ((buffer-scroller (install-chat-transcript-pane frame)))
        (when *chat-transcript-buffer-pane-default*
          (eikonal.clim:sheet-disown-child
           switcher (frame-chat-transcript-scroller frame))
          (eikonal.clim:sheet-adopt-child switcher buffer-scroller))))
    (eikonal.clim:sheet-adopt-child rack switcher)
    ;; 状态那行紧贴对话区（scroller）的下缘，**中间不留缝**：对话是折行的，那条 12 像素的
    ;; 横条正好卡在对话区与状态行之间 —— 于是「对话 / 状态」看着像两截，状态行倒像是输入框
    ;; 那一块的头（用户要的是「输出框的最下方」）。**上下滑动块也不要**（用户要求，对话区与
    ;; 输入框两条都是，见下面输入框那一处）。滚轮照走：滚动是 scroller 的 SCROLL-EXTENT 走
    ;; 视口那条路（见 clim 的 SCROLL-SHEET），不碰滚动条那个 gadget。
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
    (t (if (eq (chat:chat-message-role message) :user) "你：" "harness："))))

(defparameter +chat-composer-border-ink+ (eikonal.clim:make-gray-color 0.76)
  "输入框那张卡片的 1 像素边框色（dsh web 的 composer 有一圈很淡的边）。0.86 时在
白底上几乎看不见，0.80 在真窗里仍偏淡（2026-10-17 真窗截图），改成 0.76。")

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
(defun chat-transcript-regions (pane)
  "PANE 这一帧的项区间向量；还没画过就给 NIL。"
  (chat-transcript-item-regions pane))

(defun chat-transcript-note-item-region (pane item y1 y2)
  "记下刚才画完的一项：KEY / ITEM / 上下沿。整段重放与续画尾巴共用这一条路。"
  (let ((regions (chat-transcript-item-regions pane)))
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

不用等模型：eikonal.harness 那侧的 system prompt 要求模型**第一句先给总结**（见
code/chat/harness/harness.lisp），所以这条本机预览通常本来就是那一步的总结。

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
;;; 让描边一笔不落：`:filled t` 时 CLIM 那两遍画法都不描边（bordered-output.lisp 里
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
        ;; 方框在**整行高**里居中。光标 y 是这一行的**顶**、不是基线（CLIM 的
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
  "把一条消息的全文写出来。LABEL 为真时先写它那个**行内前缀**（「harness：」「问题：」，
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

;;; 用户消息、实时思考、Markdown / 代码块 / 标题渲染：见 chat-render.lisp。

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
（正式回答与中间叙述）都不带「harness：」前缀** —— 直接铺正文（用户 2026-10-15 要的）；只有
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
`code/chat/chat.lisp` 的 `CHAT-FINISH-TURN` 与 eikonal.harness 那一侧），而且它们不折、整段带标签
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

;;; 项级输出记录缓存
;;; =================
;;;
;;; 面板每次显式刷新仍是整段重放；长会话里最贵的是把同一批项重新排版成输出记录。
;;; 消息正文、Markdown 块、折叠摘要都是只读的，所以**每一项**（一条消息，或一串过程
;;; 内容）可以只排一次：之后整段重放只把记录按当前 y 重新挂回输出历史，不再量字、
;;; 不再建子记录。
;;;
;;; 缓存键包含：项的稳定身份、当前页宽、展开状态（整串 + 每个成员）、每条消息的耗时。
;;; 宽度变了、点开/收起、回合收尾补上耗时，键就变，自然重排。总结语句异步生成好之后
;;; 由 CHAT-STATUS 的 hook 清空整表（那种变化不体现在键里）。
;;;
;;; 记录用 WITH-OUTPUT-TO-PARENT-RECORD 在真实流上下文里排版：pristine viewport 会把
;;; 行宽算成窗格全宽，右边距会顶到窗格沿（2026-10-19 实测踩过）。记录的 y 归一到 0，
;;; 重放时再 SETF 到当前 y；折叠区间同时存一份相对 y，重放时跟着推回面板的表。

(defparameter +chat-item-record-cache-limit+ 256
  "缓存最多多少项；超过就整表清掉重来（长会话别把旧记录攒成内存）。")

(defvar *chat-item-record-cache* (make-hash-table :test #'equal)
  "项键 → (输出记录 . 相对折叠区间表)。见上面的说明。")

(defun chat-item-record-cache-key (pane item)
  "ITEM 在当前页宽与展开/耗时状态下的缓存键。"
  (let ((width (chat-page-width pane)))
    (if (consp item)
        (list :group (first item) width
              (chat-group-expanded-p (first item))
              (mapcar #'chat-message-expanded-p item)
              (mapcar #'chat:chat-message-duration item))
        (list :message item width
              (and (or (chat:chat-message-default-fold-p item)
                       (chat-message-expanded-p item))
                   (chat-message-expanded-p item))
              (chat:chat-message-duration item)))))

(defun chat-cached-item-record (pane item)
  "取 ITEM 可复用的记录与相对区间；没有/宽度或状态变了/记录还在历史里就给 NIL。"
  (let* ((key (chat-item-record-cache-key pane item))
         (entry (gethash key *chat-item-record-cache*))
         (record (and entry (car entry))))
    (if (and record
             ;; 记录还在输出历史里（增量追加那条路）就别复用；调用方直接重画。
             (null (eikonal.clim:output-record-parent record)))
        (values record (cdr entry) key)
        ;; 未命中也要把 KEY 交出去，调用方画完要按这个键缓存（以前这里漏了，键变成
        ;; NIL，所有项共用一格 —— 探针抓到 cache entries=1）。
        (values nil nil key))))

(defun chat-item-record-capture-regions (pane old-count y0)
  "取本次画项新压进来的折叠区间，把绝对 y 换成相对记录顶的 y。"
  (let* ((all (chat-transcript-folded-regions pane))
         (new (subseq all 0 (- (length all) old-count))))
    (mapcar (lambda (region)
              (destructuring-bind (item y1 y2) region
                (list item (- y1 y0) (- y2 y0))))
            new)))

(defun chat-draw-item-record (pane item key y0)
  "把 ITEM 画进一条新输出记录，按 Y0 挂上，并缓存；返回记录。"
  (let* ((old-count (length (chat-transcript-folded-regions pane)))
         (record (make-instance 'eikonal.clim:standard-sequence-output-record)))
    (eikonal.clim.internals::with-output-to-parent-record (pane record)
      (eikonal.clim:stream-close-text-output-record pane)
      (chat-draw-item pane item)
      (eikonal.clim:stream-close-text-output-record pane))
    (let ((regions (chat-item-record-capture-regions pane old-count y0)))
      ;; 子记录按绝对 y 画，parent 归一到 0；重放时再整体移到当前 y。
      (setf (eikonal.clim:output-record-position record) (values 0 (- y0)))
      (when (> (hash-table-count *chat-item-record-cache*)
               +chat-item-record-cache-limit+)
        (clrhash *chat-item-record-cache*))
      (setf (gethash key *chat-item-record-cache*) (cons record regions))
      (chat-draw-cached-item-record pane record y0)
      record)))

(defun chat-draw-cached-item-record (pane record y)
  "把记录挂到 PANE 的 Y 处（记录内部坐标已归一到 0），并把光标推到它下面。"
  (let ((height (eikonal.clim:bounding-rectangle-height record)))
    ;; 记录内部坐标从 0 起（PARENT-RECORD 在真实流里画时子是相对 0 的），所以挂回去
    ;; 要把页区左边距补上；否则整块会左移 16 像素（2026-10-19 探针抓到用户消息 x1=0）。
    (setf (eikonal.clim:output-record-position record)
          (values eikonal.editor.base::+chat-transcript-side-margin+ y))
    (eikonal.clim:stream-add-output-record pane record)
    (setf (eikonal.clim:stream-cursor-position pane) (values 0 (+ y height)))
    record))

(defun chat-push-cached-item-regions (pane regions y)
  "把相对区间按当前 Y 推回面板的折叠区间表。"
  (dolist (region regions)
    (destructuring-bind (item y1 y2) region
      (push (list item (+ y y1) (+ y y2))
            (chat-transcript-folded-regions pane)))))

(defun chat-draw-transcript-items (pane items &optional previous-item)
  "按顺序画 ITEMS，折叠行与助手正文之间、你自己那条之前、以及回合最后那段正文之前先空一行
（见 CHAT-BLANK-LINE-BEFORE-P），返回最后画的那一项。

ITEMS 可以是 CHAT-TRANSCRIPT-ITEMS 切出来的项（消息或消息列表），也可以是**裸的消息表** ——
回合跑着时的增量续画那条路就是这么给的。PREVIOUS-ITEM 是 ITEMS 之前刚画过的最后一项：整段重
放时没有（NIL）；增量续画时要给，否则**第一条**该不该先空一行就判不出来。

  这个函数是三条绘制路（整段重放、追加一条、续画尾巴）共用的唯一排版口 —— 空行的判据只写在
  这里，三条路才不会画出三种间距。

  **每一项画完都记一条区间**（见 CHAT-TRANSCRIPT-ITEM-REGIONS）：输出面板那根光标靠
  它把「项 + 行号」换算成屏幕上的 y。画之前先把上一段文本记录收掉再读 y1，画完再收一次
  读 y2 —— 不收的话 `STREAM-CURSOR-POSITION` 读到的可能还是这一段之前的值（同一个坑
  在 CHAT-DRAW-FOLDED 的注释里写过）。

  **项的输出记录会缓存**（见上面的「项级输出记录缓存」）：命中时只把记录按当前 y 挂回
  去，并把相对折叠区间推回面板；没命中才真正排一次。"
  (let ((previous previous-item))
    (dolist (item items previous)
      (when (chat-blank-line-before-p previous item)
        (terpri pane))
      ;; 空行**不算进项里**：光标停在项的第一行，不空停在一道分隔线上。
      (eikonal.clim:stream-close-text-output-record pane)
      (let ((y1 (nth-value 1 (eikonal.clim:stream-cursor-position pane))))
        (multiple-value-bind (record regions key)
            (chat-cached-item-record pane item)
          (let ((record (if record
                            (progn
                              (chat-draw-cached-item-record pane record y1)
                              (chat-push-cached-item-regions pane regions y1)
                              record)
                            (chat-draw-item-record pane item key y1))))
            (eikonal.clim:stream-close-text-output-record pane)
            (let ((y2 (nth-value 1 (eikonal.clim:stream-cursor-position pane))))
              (chat-transcript-note-item-region pane item y1 y2)))))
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
`STREAM-LINE-WIDTH` 是 CLIM 扩展（`eikonal.clim` 没导出，在 `eikonal.clim.extensions`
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

(defvar *chat-character-column-cache* (make-hash-table :test #'eql)
  "char code → how many monospace columns it occupies (1 or 2).

The transcript font is Noto Sans Mono CJK: Latin is half-width, Han is
full-width.  Measuring every candidate substring with STREAM-STRING-WIDTH (the
old implementation) was O(line²) per line and made wrapping a 10k-line
transcript take tens of seconds; asking the stream once per distinct character
is O(line).
")

(defun %character-columns (pane character half)
  (let* ((code (char-code character))
         (cached (gethash code *chat-character-column-cache*)))
    (or cached
        (let* ((width (eikonal.clim:stream-character-width pane character))
               (columns (max 1 (round (/ width half)))))
          (setf (gethash code *chat-character-column-cache*) columns)))))

(defun %wrap-line-chunks (pane line width)
  "Split LINE into chunks no wider than WIDTH pixels, preferring spaces.

Uses the monospace column grid (Latin 1 column, Han 2) instead of measuring
every substring: a transcript line is one row of that grid.
"
  (if (zerop (length line))
      (list "")
      (let* ((half (max 1 (eikonal.clim:stream-character-width pane #\x)))
             (max-columns (max 1 (floor width half)))
             (length (length line)))
        (loop with start = 0
              with chunks = '()
              while (< start length)
              do (let ((end start)
                       (columns 0)
                       (last-space nil))
                   (loop while (< end length)
                         for character = (char line end)
                         for columns-here = (if (char= character #\Space)
                                                1
                                                (%character-columns pane character half))
                         while (<= (+ columns columns-here) max-columns)
                         do (when (char= character #\Space)
                              (setf last-space end))
                            (incf columns columns-here)
                            (incf end))
                   (when (= end start)       ; one character wider than the row
                     (incf end)
                     (setf columns 1))
                   (let ((break (if (and last-space
                                         (> last-space start)
                                         (< end length))
                                    (1+ last-space)
                                    end)))
                     (push (subseq line start break) chunks)
                     (setf start break)))
              finally (return (nreverse chunks))))))

;;; ---------------------------------------------------------------------------
;;; 新窗格的折叠视图：项 → 文本 + 区间 + 折叠行
;;; ---------------------------------------------------------------------------
;;;
;;; 旧面板按项画（富文本、图标、折叠框、用户消息靠右）；缓冲区窗格则只有一条文本流：
;;; **正式回答整段铺开，过程内容收成一行摘要**，点摘要展开。这里把
;;; `CHAT-TRANSCRIPT-ITEMS` 的项变成纯文本，同时记下每个消息 / 折叠行占哪几行 ——
;;; 光标、选区、点击、Tab 翻折都只认这份视图，不碰 cluffer，也不给 2 万行做全量布局。
;;;
;;; 视图文本是**每次重画现拼**的：每条消息的文本已有缓存（CHAT-MESSAGE-TRANSCRIPT-TEXT），
;;; 拼 740k 字符是毫秒级；真正贵的是按窗格宽度折行，那一步本来就要做。

(defvar +chat-transcript-cursor-ink+)

(defparameter +chat-transcript-selection-ink+ (eikonal.clim:make-rgb-color 0.80 0.88 1.00)
  "缓冲区窗格选区的底色（浅蓝，和用户消息的填充区分开：这里是不透明的一层，画在字下面）。")

(defstruct (chat-transcript-buffer-view
             (:constructor %make-chat-transcript-buffer-view))
  text lines intervals fold-lines line-intervals)

(defun chat-transcript-buffer-entries (pane text width)
  "把 TEXT 按 WIDTH 折成屏幕行，返回 ((CHUNK LINE-INDEX START-COLUMN) ...)。

和旧缓冲区原型共用窗格的 chunk 缓存：文本或宽度变了才重新折行；每一段还记下它在
**原行**里的起始列，光标/选区按列反查 x 时不用再数一遍整个前缀。
"
  (if (and (chat-transcript-chunk-text pane)
           (string= text (chat-transcript-chunk-text pane))
           (equal width (chat-transcript-chunk-width pane))
           (chat-transcript-chunks pane))
      (chat-transcript-chunks pane)
      (let* ((computed
               (loop for line in (uiop:split-string text :separator '(#\Newline))
                     for line-index from 0
                     append (let ((start-column 0))
                              (loop for chunk in (%wrap-line-chunks pane line width)
                                    collect (list chunk line-index start-column)
                                    do (incf start-column (length chunk))))))
             ;; 文末的空行留着会让最后一页多出几行空白，最新一条停在半空。
             (last-visible
               (position-if-not
                (lambda (entry)
                  (plusp (length (string-trim '(#\Space #\Tab)
                                              (first entry)))))
                computed :from-end t))
             (computed (if last-visible
                           (subseq computed 0 (1+ last-visible))
                           computed)))
        (setf (chat-transcript-chunk-text pane) text
              (chat-transcript-chunk-width pane) width
              (chat-transcript-chunks pane) computed)
        computed)))

(defun chat-transcript-buffer-advance-position (line column string)
  "Where (LINE, COLUMN) ends after writing STRING."
  (loop for character across string
        do (if (char= character #\Newline)
               (progn (incf line) (setf column 0))
               (incf column)))
  (values line column))

(defun chat-transcript-buffer-view-signature (frame)
  "当前会话里会影响视图文本的那几样：消息数、各条文本的总长、回合状态与实时槽。

方向键每走一步都会重画一次窗格；没有这份指纹的话每次都要把整段对话重新折成文本。
指纹只做 O(消息数) 的 LENGTH 求和，不拼字符串；折叠状态的变化由各切换命令显式
把 VIEW 置空（见 CHAT-TRANSCRIPT-BUFFER-TOGGLE-FOLD-AT-POINT 与刷新路径）。
"
  (let ((session (and (typep frame 'eikonal) (frame-chat-session frame))))
    (when session
      (let ((messages (chat:chat-session-messages session)))
        (list (length messages)
              (eq (chat:chat-session-state session) :running)
              (loop for message in messages
                    sum (length (chat:chat-message-text message)))
              (length (chat:chat-session-live-answer session))
              (length (chat:chat-session-live-reasoning session)))))))

(defun build-chat-transcript-buffer-view (frame)
  "把 FRAME 的当前会话折成新窗格要显示的纯文本视图。

返回 `CHAT-TRANSCRIPT-BUFFER-VIEW`：

  - TEXT / LINES：屏幕文本与按行切开的结果；
  - INTERVALS：消息或折叠行的 `(:MESSAGE :FOLD-ITEM :FOLD-KIND :START-LINE ...)` 向量，
    按出现顺序；
  - FOLD-LINES：行号 → `(:ITEM ... :KIND :GROUP/:MESSAGE :MESSAGE ...)`，Tab / 点击用；
  - LINE-INTERVALS：行号 → 那条区间，画 presentation 与命中用。

折叠口径与旧面板共用 `CHAT-TRANSCRIPT-ITEMS` / `CHAT-FOLD-ITEM-SUMMARY`：正式回答整段铺开，
过程内容收成 `【过程】…` 一行；一串过程展开后，里面每条收起的成员各占一行摘要，展开的成员
写全文。
"
  (let* ((session (and (typep frame 'eikonal) (frame-chat-session frame)))
         (messages (and session (chat:chat-session-messages session)))
         (running (and session (eq (chat:chat-session-state session) :running)))
         (items (if session
                    (chat:chat-transcript-items messages :running running)
                    '()))
         (line 0)
         (column 0)
         (intervals '())
         (fold-lines (make-hash-table :test #'eql))
         (line-intervals (make-hash-table :test #'eql))
         (out (make-string-output-stream)))
    (labels ((emit (string &key message fold-item fold-kind)
               (let ((start-line line)
                     (start-column column))
                 (write-string string out)
                 (multiple-value-setq (line column)
                   (chat-transcript-buffer-advance-position line column string))
                 (when (or message fold-item)
                   (let* ((end-line line)
                          (interval (list :message message
                                          :fold-item fold-item
                                          :fold-kind fold-kind
                                          :start-line start-line
                                          :start-column start-column
                                          :end-line end-line
                                          :end-column column)))
                     (push interval intervals)
                     (loop for row from start-line
                             below (max (1+ start-line) end-line)
                           do (setf (gethash row line-intervals) interval))
                     (when fold-item
                       (setf (gethash start-line fold-lines)
                             (list :item fold-item
                                   :kind fold-kind
                                   :message message))))))))
      (dolist (item items)
        (cond
          ((consp item)
           (let ((expanded (chat-group-expanded-p (first item))))
             (emit (format nil "【过程】~a~%" (chat:chat-process-group-summary item))
                   :fold-item item :fold-kind :group)
             (when expanded
               (dolist (member item)
                 (if (chat-message-expanded-p member)
                     (emit (chat-message-transcript-text member) :message member)
                     (emit (format nil "  【过程】~a~%~%"
                                   (chat-fold-item-summary member :context frame))
                           :fold-item member :fold-kind :message))))))
          ((chat:chat-message-default-fold-p item)
           (if (chat-message-expanded-p item)
               (emit (chat-message-transcript-text item) :message item)
               (emit (format nil "【过程】~a~%~%"
                             (chat-fold-item-summary item :context frame))
                     :fold-item item :fold-kind :message)))
          (t
           (emit (chat-message-transcript-text item) :message item))))
      (let* ((text (get-output-stream-string out))
             (all-lines (coerce (uiop:split-string text :separator '(#\Newline))
                                'vector))
             ;; 视图文本每条消息都以空行收尾，最后会多出一两行空白。把它们从光标/选区的行表里
             ;; 去掉：否则聚焦时 point 落在最后一**空**行上，光标块悬在正文下面，方向键也要先
             ;; 越过空白才动得了。页的折行本来就会截掉尾部空行（见
             ;; CHAT-TRANSCRIPT-BUFFER-ENTRIES），这里让视图与页对齐。
             (last (position-if-not
                    (lambda (line)
                      (zerop (length (string-trim '(#\Space #\Tab) line))))
                    all-lines :from-end t))
             (lines (if last
                        (subseq all-lines 0 (1+ last))
                        (vector ""))))
        (%make-chat-transcript-buffer-view
         :text text
         :lines lines
         :intervals (coerce (nreverse intervals) 'vector)
         :fold-lines fold-lines
         :line-intervals line-intervals)))))

(defun chat-transcript-buffer-line-length (view line)
  "视图第 LINE 行的字符数（没有这一行给 0）。"
  (let ((lines (chat-transcript-buffer-view-lines view)))
    (if (and lines (< -1 line (length lines)))
        (length (aref lines line))
        0)))

(defun chat-transcript-buffer-position< (a-line a-column b-line b-column)
  "视图坐标 (A-LINE, A-COLUMN) 是否在 (B-LINE, B-COLUMN) 之前。"
  (or (< a-line b-line)
      (and (= a-line b-line) (< a-column b-column))))

(defun chat-transcript-buffer-line-selection (pane view line)
  "这一行被选中的 [START, END) 列区间；没有选区或这一行不在选区里给 NIL。

选区按 point / anchor 归一：先比行、再比列。END 是半开的，正好落在行尾时整行选上。
"
  (let ((anchor-line (chat-transcript-buffer-anchor-line pane))
        (anchor-column (chat-transcript-buffer-anchor-column pane))
        (point-line (chat-transcript-buffer-point-line pane))
        (point-column (chat-transcript-buffer-point-column pane)))
    (when (and anchor-line point-line)
      (multiple-value-bind (start-line start-column end-line end-column)
          (if (chat-transcript-buffer-position< anchor-line anchor-column
                                                point-line point-column)
              (values anchor-line anchor-column point-line point-column)
              (values point-line point-column anchor-line anchor-column))
        (when (and (<= start-line line end-line)
                   (not (and (= start-line end-line)
                             (= start-column end-column))))
          (let* ((line-length (chat-transcript-buffer-line-length view line))
                 (start (if (= line start-line) start-column 0))
                 (end (if (= line end-line) end-column line-length)))
            (setf start (max 0 (min start line-length))
                  end (max 0 (min end line-length)))
            (when (< start end)
              (values start end))))))))

(defun display-chat-transcript-buffer-view (frame pane)
  "Draw the folded view of CHAT-TRANSCRIPT-BUFFER-PANE, with caret and selection."
  (eikonal.clim:window-clear pane)
  (setf (chat-transcript-buffer-caret-record pane) nil
        (chat-transcript-buffer-caret-state pane) nil)
  (ignore-errors (eikonal.clim:stream-set-cursor-position pane 0 0))
  (ignore-errors
    (setf (eikonal.clim:window-viewport-position pane) (values 0 0)))
  (let* ((frame (or frame (eikonal.clim:pane-frame pane)))
         (session (and (typep frame 'eikonal) (frame-chat-session frame))))
    (if (null session)
        (eikonal.clim:draw-text* pane
                                 "没有对话。"
                                 +chat-transcript-side-margin+
                                 +chat-transcript-vertical-margin+)
        (let* ((signature (chat-transcript-buffer-view-signature frame))
               (cached (chat-transcript-buffer-view pane))
               (view (if (and cached
                              (equal signature
                                     (chat-transcript-buffer-view-stamp pane)))
                         cached
                         (build-chat-transcript-buffer-view frame)))
               (text (chat-transcript-buffer-view-text view))
               (lines (chat-transcript-buffer-view-lines view))
               (x +chat-transcript-side-margin+)
               (line-height (or (ignore-errors (eikonal.clim:stream-line-height pane))
                                (round (* 18 *ui-scale*))))
               (line-ascent (or (ignore-errors
                                 (eikonal.clim:text-style-ascent
                                  (eikonal.clim:medium-text-style pane) pane))
                                (round (* 0.8 line-height))))
               (width (max 80 (- (or (ignore-errors
                                       (eikonal.clim:stream-text-margin pane))
                                     (+ x 640))
                                 x)))
               (entries (chat-transcript-buffer-entries pane text width))
               (height *chat-scroll-height*)
               (page-lines (max 1 (floor (- height
                                            (* 2 +chat-transcript-vertical-margin+))
                                         line-height)))
               (total (length entries))
               (scroll (max 0 (chat-transcript-buffer-scroll pane)))
               (start (max 0 (- total page-lines scroll)))
               (page-entries (nthcdr start entries))
               (rows (min page-lines (length page-entries)))
               (y (if (zerop scroll)
                      (max +chat-transcript-vertical-margin+
                           (- height +chat-transcript-vertical-margin+
                              (* rows line-height)))
                      +chat-transcript-vertical-margin+))
               (boxes '()))
          (setf (chat-transcript-buffer-view pane) view
                (chat-transcript-buffer-view-stamp pane) signature
                (chat-transcript-buffer-page-top pane) y)
          ;; 光标越界就夹回来（折叠 / 新消息都会让行数变）。
          (let ((point-line (chat-transcript-buffer-point-line pane)))
            (when point-line
              (setf point-line (max 0 (min point-line (1- (length lines))))
                    (chat-transcript-buffer-point-line pane) point-line
                    (chat-transcript-buffer-point-column pane)
                    (max 0 (min (chat-transcript-buffer-point-column pane)
                                (chat-transcript-buffer-line-length view point-line))))))
          ;; 先排几何：选区要在字下面铺色，光标要按字格落在上面。
          (loop for (chunk line-index start-column) in page-entries
                repeat rows
                for x2 = (+ x (eikonal.clim:stream-string-width pane chunk))
                do (push (list line-index start-column x x2 y (+ y line-height) chunk)
                         boxes)
                   (incf y line-height))
          (setf boxes (nreverse boxes)
                (chat-transcript-buffer-page-entry-boxes pane) boxes)
          ;; 选区先画，正文后画：底色不能盖住字。
          (dolist (box boxes)
            (destructuring-bind (line-index start-column x1 x2 y1 y2 chunk) box
              (declare (ignore x2))
              (multiple-value-bind (sel-start sel-end)
                  (chat-transcript-buffer-line-selection pane view line-index)
                (when sel-start
                  (let ((a (max sel-start start-column))
                        (b (min sel-end (+ start-column (length chunk)))))
                    (when (< a b)
                      (let* ((prefix-a (subseq chunk 0 (- a start-column)))
                             (prefix-b (subseq chunk 0 (- b start-column)))
                             (left (+ x1 (eikonal.clim:stream-string-width pane prefix-a)))
                             (right (+ x1 (eikonal.clim:stream-string-width pane prefix-b))))
                        (eikonal.clim:draw-rectangle* pane left y1 right y2
                                                      :ink +chat-transcript-selection-ink+
                                                      :filled t))))))))
          ;; 正文 + presentation（Shift+左键走消息 presentation）。
          (let ((eikonal.clim.internals::*changing-stream* pane)
                (eikonal.clim.internals::*deferred-stream-changes* '()))
            (dolist (box boxes)
              (destructuring-bind (line-index start-column x1 x2 y1 y2 chunk)
                  box
                (declare (ignore start-column x2))
                (let* ((interval (gethash line-index
                                          (chat-transcript-buffer-view-line-intervals view)))
                       (message (getf interval :message)))
                  (when (and message
                             (plusp (length (string-trim '(#\Space #\Tab) chunk))))
                    (eikonal.clim:with-output-as-presentation
                        (pane message 'chat-message-presentation)
                      (eikonal.clim:draw-text* pane chunk x1 (+ y1 line-ascent))))
                  (unless message
                    (eikonal.clim:draw-text* pane chunk x1 (+ y1 line-ascent)))))))
          ;; 光标最后画，盖在字上。
          (when (and (frame-chat-transcript-active frame)
                     (chat-transcript-buffer-point-line pane))
            (chat-transcript-buffer-draw-caret
             pane view boxes line-height line-ascent))
          (eikonal.clim:stream-finish-output pane)))))

(defun chat-transcript-buffer-caret-geometry (pane view boxes line-height)
  "光标方块在这一页上的几何；point 不在本页时给 NIL。

返回 `(LEFT TOP RIGHT BOTTOM CHARACTER BASELINE STYLE)`。CHARACTER 可能在行尾为 NIL；
BASELINE 是字原来的基线（方块上的反白字照它画）。"
  (let ((point-line (chat-transcript-buffer-point-line pane))
        (point-column (chat-transcript-buffer-point-column pane)))
    (when point-line
      (let ((box (find-if (lambda (box)
                            (and (= (first box) point-line)
                                 (<= (second box) point-column)
                                 (<= point-column
                                     (+ (second box) (length (seventh box))))))
                          boxes)))
        (when box
          (destructuring-bind (line-index start-column x1 x2 y1 y2 chunk) box
            (declare (ignore line-index x2))
            (let* ((offset (- point-column start-column))
                   (prefix (subseq chunk 0 (min offset (length chunk))))
                   (prefix-width (eikonal.clim:stream-string-width pane prefix))
                   (left (+ x1 prefix-width))
                   (character (and (< offset (length chunk)) (char chunk offset)))
                   ;; 格宽 = **下一个前缀宽度 - 这个前缀宽度**，也就是窗格真正排出来的
                   ;; 步进。不能用 STREAM-CHARACTER-WIDTH：在中文等宽字体里它对拉丁字
                   ;; 会报整个字体 em 宽（26 而不是 13），方块于是盖住右边的字；左移时
                   ;; 擦掉邻字的一半、只补回旧字，屏幕上就少一笔（用户 2026-10-21 报的
                   ;; 「路过过程两个字之后，过字不见了」）。
                   (width (max 1 (round
                                  (- (eikonal.clim:stream-string-width
                                      pane (if character
                                               (subseq chunk 0 (1+ offset))
                                               (concatenate 'string prefix " ")))
                                     prefix-width))))
                   (top (+ y1 (round (* line-height 0.10))))
                   (bottom (- y2 (round (* line-height 0.05))))
                   (pane-width (round (eikonal.clim:bounding-rectangle-width pane)))
                   (left (max 0 (min (round left) (max 0 (- pane-width width))))))
              (list left top (+ left width) bottom character
                    (+ y1 (round (* line-height 0.80)))
                    (eikonal.clim:medium-text-style pane)))))))))

(defun chat-transcript-buffer-draw-caret (pane view boxes line-height line-ascent)
  "Draw the block caret as its own output record; return the record (or NIL).

独立记录是为了让方向键只删/画这一小块（见 CHAT-TRANSCRIPT-BUFFER-REDRAW-CARET），
不用把整页几十条输出记录重放一遍。"
  (declare (ignore line-ascent))
  (let ((geometry (chat-transcript-buffer-caret-geometry pane view boxes line-height)))
    (when geometry
      (destructuring-bind (left top right bottom character baseline style) geometry
        (let ((record
                (eikonal.clim:with-output-to-output-record
                    (pane 'chat-transcript-cursor-record)
                  (eikonal.clim:draw-rectangle* pane left top right bottom
                                                :ink +chat-transcript-cursor-ink+
                                                :filled t)
                  (when character
                    (eikonal.clim:with-drawing-options
                        (pane :ink eikonal.clim:+white+ :text-style style)
                      (eikonal.clim:draw-text* pane (string character) left baseline))))))
          (eikonal.clim:stream-add-output-record pane record)
          (setf (chat-transcript-buffer-caret-record pane) record
                (chat-transcript-buffer-caret-state pane) geometry)
          record)))))

(defmethod eikonal.clim:handle-repaint :after ((pane chat-transcript-buffer-pane) region)
  "窗口暴露后把光标补回来。

方向键快路径直接画到 medium 上、不建输出记录（见 CHAT-TRANSCRIPT-BUFFER-REDRAW-CARET），
所以历史里没有光标；重放完这一帧的正文之后，按记下的几何再画一遍。
"
  (declare (ignore region))
  (let* ((frame (eikonal.clim:pane-frame pane))
         (state (chat-transcript-buffer-caret-state pane)))
    (when (and state
               (null (chat-transcript-buffer-caret-record pane))
               (typep frame 'eikonal)
               (frame-chat-transcript-active frame))
      (destructuring-bind (left top right bottom character baseline style) state
        (eikonal.clim:with-output-recording-options (pane :record nil :draw t)
          (eikonal.clim:draw-rectangle* pane left top right bottom
                                        :ink +chat-transcript-cursor-ink+ :filled t)
          (when character
            (eikonal.clim:with-drawing-options
                (pane :ink eikonal.clim:+white+ :text-style style)
              (eikonal.clim:draw-text* pane (string character) left baseline))))))))

(defun chat-transcript-buffer-redraw-caret (frame)
  "只重画缓冲区窗格的光标：擦旧方块、补回旧字、画新方块。

方向键每走一步整页 REDISPLAY 实测约 100ms；`REPAINT-SHEET` 走一遍输出历史也要几十
毫秒（小矩形也会重放整页的文本记录）。这里直接画到 medium 上（不记录），只碰两个
字格：旧方块擦成底色、旧字用黑字补回，新方块盖上去。选区变化不走这条路（那一行/
那几行的底色要重铺），仍由调用方整页重画。
"
  (let* ((pane (and (typep frame 'eikonal) (frame-chat-buffer-pane frame)))
         (view (and pane (chat-transcript-buffer-view pane)))
         (old (and pane (chat-transcript-buffer-caret-state pane)))
         (boxes (and pane (chat-transcript-buffer-page-entry-boxes pane))))
    (when (and pane old view boxes
               (frame-chat-transcript-active frame)
               (eikonal.clim:sheet-grafted-p pane))
      (let ((line-height (or (ignore-errors (eikonal.clim:stream-line-height pane))
                             (round (* 18 *ui-scale*))))
            (old-record (chat-transcript-buffer-caret-record pane)))
        (when old-record
          (eikonal.clim:delete-output-record
           old-record (eikonal.clim:stream-output-history pane) nil)
          (setf (chat-transcript-buffer-caret-record pane) nil))
        (let ((new (chat-transcript-buffer-caret-geometry pane view boxes line-height)))
          (when new
            (destructuring-bind (left top right bottom character baseline style) new
              (eikonal.clim:with-output-recording-options
                  (pane :record nil :draw t)
                ;; 旧方块连同那个反白的字一起擦掉，再把原来的字用黑字补回去。
                (destructuring-bind (old-left old-top old-right old-bottom
                                     old-character old-baseline old-style)
                    old
                  (eikonal.clim:draw-rectangle* pane old-left old-top old-right old-bottom
                                                :ink eikonal.clim:+white+ :filled t)
                  (when old-character
                    (eikonal.clim:with-drawing-options
                        (pane :ink eikonal.clim:+black+ :text-style old-style)
                      (eikonal.clim:draw-text* pane (string old-character)
                                               old-left old-baseline))))
                ;; 新方块 + 反白字。
                (eikonal.clim:draw-rectangle* pane left top right bottom
                                              :ink +chat-transcript-cursor-ink+ :filled t)
                (when character
                  (eikonal.clim:with-drawing-options
                      (pane :ink eikonal.clim:+white+ :text-style style)
                    (eikonal.clim:draw-text* pane (string character) left baseline)))))
            (setf (chat-transcript-buffer-caret-state pane) new)
            t))))))

;;; ---------------------------------------------------------------------------
;;; 新窗格的焦点、光标移动、选区与折叠切换
;;; ---------------------------------------------------------------------------

(defun chat-transcript-buffer-redraw (frame pane)
  "重画缓冲区窗格；它还没挂到窗口上时（离屏测试 / 刚造出来）什么也不做。"
  (when (and pane (eikonal.clim:sheet-grafted-p pane))
    (eikonal.clim:redisplay-frame-pane frame pane :force-p t)))

(defun chat-transcript-buffer-shown-p (frame)
  "FRAME 现在是不是真的显示着缓冲区窗格（而不是旧消息面板 / C-c C-b 原型）。"
  (let ((pane (and (typep frame 'eikonal) (frame-chat-buffer-pane frame)))
        (scroller (and (typep frame 'eikonal) (frame-chat-buffer-scroller frame)))
        (switcher (and (typep frame 'eikonal) (frame-chat-transcript-switcher frame))))
    (and pane scroller switcher
         (eikonal.clim:sheet-grafted-p pane)
         (eq (eikonal.clim:sheet-parent scroller) switcher))))

(defun chat-transcript-buffer-focus (frame &key line column)
  "把焦点交给缓冲区窗格；LINE / COLUMN 给了就把光标放到那里。

焦点沿用旧面板那套 `FRAME-CHAT-TRANSCRIPT-ACTIVE`：GUI 的
`FIND-APPLICABLE-COMMAND-TABLE` 看到它就把按键交给 `CHAT-TRANSCRIPT-TABLE`，输入框/编辑区的
光标也会在这一帧重画时灭掉（见 GUI 的 CARET-SHOWN-P）。
"
  (when (typep frame 'eikonal)
    (setf (frame-chat-input-active frame) nil
          (frame-chat-transcript-active frame) t)
    (let ((pane (frame-chat-buffer-pane frame)))
      (when pane
        (when line
          (setf (chat-transcript-buffer-point-line pane) line
                (chat-transcript-buffer-point-column pane) (max 0 (or column 0))
                (chat-transcript-buffer-goal-column pane) (max 0 (or column 0))
                (chat-transcript-buffer-anchor-line pane) nil))
        (unless (chat-transcript-buffer-point-line pane)
          (let* ((view (or (chat-transcript-buffer-view pane)
                           (build-chat-transcript-buffer-view frame)))
                 (lines (chat-transcript-buffer-view-lines view))
                 (last (max 0 (1- (length lines)))))
            (let ((column (chat-transcript-buffer-line-length view last)))
              (setf (chat-transcript-buffer-point-line pane) last
                    (chat-transcript-buffer-point-column pane) column
                    (chat-transcript-buffer-goal-column pane) column))))
        ;; 整帧重画一次：输入框那根光标要灭；之后只动这一块。
        (eikonal.clim:redisplay-frame-panes frame :force-p t)
        (eikonal.clim:redisplay-frame-pane frame pane :force-p t))
      t)))

(defun chat-transcript-buffer-column-at-x (pane chunk start-column x1 x)
  "CHUNK 从 START-COLUMN 起、左沿 X1：X 落在这个 chunk 的第几列（0 基，右越界给行尾）。"
  (let ((best start-column)
        (count (length chunk)))
    (loop for index from 1 to count
          for prefix = (subseq chunk 0 index)
          for px = (+ x1 (eikonal.clim:stream-string-width pane prefix))
          while (<= px x)
          do (setf best (+ start-column index)))
    best))

(defun chat-transcript-buffer-position-at-pane (pane px py)
  "窗格坐标 (PX, PY) 落在视图的哪一行哪一列，返回 (VALUES LINE COLUMN)；没有内容给 NIL。

按这一帧画出来的屏幕行反查（见 CHAT-TRANSCRIPT-BUFFER-PAGE-ENTRY-BOXES）：折行后的
续行、空行、行间空隙都算得准，不依赖逐字 presentation 的命中框。
"
  (let ((boxes (chat-transcript-buffer-page-entry-boxes pane)))
    (when boxes
      (let* ((box (or (find-if (lambda (box)
                                 (and (<= (fifth box) py) (< py (sixth box))))
                               boxes)
                      (let ((nearest (first boxes))
                            (distance most-positive-fixnum))
                        (dolist (candidate boxes)
                          (let ((d (min (abs (- py (fifth candidate)))
                                        (abs (- py (sixth candidate))))))
                            (when (< d distance)
                              (setf distance d nearest candidate))))
                        nearest))))
        (when box
          (destructuring-bind (line-index start-column x1 x2 y1 y2 chunk) box
            (declare (ignore y1 y2))
            (values line-index
                    (max start-column
                         (min (+ start-column (length chunk))
                              (if (< px x1)
                                  start-column
                                  (if (>= px x2)
                                      (+ start-column (length chunk))
                                      (chat-transcript-buffer-column-at-x
                                       pane chunk start-column x1 px))))))))))))

(defun chat-transcript-buffer-reveal-point (frame)
  "把页偏移挪到能看见 point 的位置（折行后的屏幕行，不是源行）。"
  (let* ((pane (and (typep frame 'eikonal) (frame-chat-buffer-pane frame)))
         (view (and pane (chat-transcript-buffer-view pane)))
         (point-line (and pane (chat-transcript-buffer-point-line pane))))
    (when (and pane view point-line (eikonal.clim:sheet-grafted-p pane))
      (let ((scroll-before (chat-transcript-buffer-scroll pane)))
      (let* ((text (chat-transcript-buffer-view-text view))
             (width (max 80 (- (or (ignore-errors
                                     (eikonal.clim:stream-text-margin pane))
                                   (+ +chat-transcript-side-margin+ 640))
                               +chat-transcript-side-margin+)))
             (entries (chat-transcript-buffer-entries pane text width))
             (point-column (chat-transcript-buffer-point-column pane))
             (index (or (loop for entry in entries
                              for i from 0
                              when (and (= (second entry) point-line)
                                        (<= (third entry) point-column)
                                        (<= point-column
                                            (+ (third entry) (length (first entry)))))
                                return i)
                        (loop for entry in entries
                              for i from 0
                              when (= (second entry) point-line)
                                return i)))
             (line-height (or (ignore-errors (eikonal.clim:stream-line-height pane))
                              (round (* 18 *ui-scale*))))
             (page-lines (max 1 (floor (- *chat-scroll-height*
                                          (* 2 +chat-transcript-vertical-margin+))
                                       line-height)))
             (total (length entries))
             (scroll (max 0 (min (chat-transcript-buffer-scroll pane)
                                 (max 0 (- total page-lines)))))
             (start (max 0 (- total page-lines scroll))))
        (when index
          (cond
            ((< index start)
             (setf scroll (- total page-lines index)))
            ((>= index (+ start page-lines))
             (setf scroll (- total index 1))))
          (setf (chat-transcript-buffer-scroll pane)
                (max 0 (min scroll (max 0 (- total page-lines)))))
          (/= scroll-before (chat-transcript-buffer-scroll pane))))))))

(defun chat-transcript-buffer-move (frame direction &key extend)
  "移动缓冲区窗格的光标；EXTEND 为真、或已经设了 mark（C-SPC）时选区跟着长。

方向是 :previous / :next / :left / :right。上下保留目标列（行长不同时先夹到行尾，
再往下还回原来的那一列，跟编辑区一样）；左右越过行首/行尾时跨到相邻行。
"
  (let* ((pane (and (typep frame 'eikonal) (frame-chat-buffer-pane frame)))
         (view (and pane (chat-transcript-buffer-view pane))))
    (when (and pane view)
      (let* ((lines (chat-transcript-buffer-view-lines view))
             (last (1- (length lines)))
             (line (max 0 (min (or (chat-transcript-buffer-point-line pane) last) last)))
             (column (max 0 (min (chat-transcript-buffer-point-column pane)
                                 (chat-transcript-buffer-line-length view line))))
             (goal (max (chat-transcript-buffer-goal-column pane) column))
             (old-line line)
             (old-column column)
             (moved nil))
        (labels ((line-length (line) (chat-transcript-buffer-line-length view line)))
          (ecase direction
            (:previous
             (when (plusp line)
               (decf line)
               (setf column (min goal (line-length line))
                     moved t)))
            (:next
             (when (< line last)
               (incf line)
               (setf column (min goal (line-length line))
                     moved t)))
            (:left
             (cond
               ((plusp column) (decf column) (setf moved t))
               ((plusp line)
                (decf line)
                (setf column (line-length line) moved t))))
            (:right
             (cond
               ((< column (line-length line)) (incf column) (setf moved t))
               ((< line last)
                (incf line)
                (setf column 0 moved t)))))
          (when moved
            (let ((extending (or extend
                                 (chat-transcript-buffer-anchor-line pane))))
              (if (and extending
                       (null (chat-transcript-buffer-anchor-line pane)))
                  (setf (chat-transcript-buffer-anchor-line pane) old-line
                        (chat-transcript-buffer-anchor-column pane) old-column)
                  (unless extending
                    (setf (chat-transcript-buffer-anchor-line pane) nil)))
              (setf (chat-transcript-buffer-point-line pane) line
                    (chat-transcript-buffer-point-column pane) column
                    (chat-transcript-buffer-goal-column pane)
                    (if (member direction '(:left :right))
                        column
                        (if (and (plusp goal) (member direction '(:previous :next)))
                            goal
                            column))))
            (let ((scrolled (chat-transcript-buffer-reveal-point frame)))
              (if (and (not scrolled)
                       (null (chat-transcript-buffer-anchor-line pane))
                       (chat-transcript-buffer-redraw-caret frame))
                  t
                  (chat-transcript-buffer-redraw frame pane)))
            t))))))

(defun chat-transcript-buffer-select-all (frame)
  "选中整份视图文本。"
  (let* ((pane (and (typep frame 'eikonal) (frame-chat-buffer-pane frame)))
         (view (and pane (or (chat-transcript-buffer-view pane)
                             (build-chat-transcript-buffer-view frame)))))
    (when (and pane view)
      (let* ((lines (chat-transcript-buffer-view-lines view))
             (last (max 0 (1- (length lines)))))
        (setf (chat-transcript-buffer-anchor-line pane) 0
              (chat-transcript-buffer-anchor-column pane) 0
              (chat-transcript-buffer-point-line pane) last
              (chat-transcript-buffer-point-column pane)
              (chat-transcript-buffer-line-length view last)
              (chat-transcript-buffer-goal-column pane) 0)
        (chat-transcript-buffer-reveal-point frame)
        (chat-transcript-buffer-redraw frame pane)
        t))))

(defun chat-transcript-buffer-selection-text (pane)
  "选区里的文本；没有选区给 NIL。"
  (let ((view (chat-transcript-buffer-view pane))
        (anchor-line (chat-transcript-buffer-anchor-line pane))
        (point-line (chat-transcript-buffer-point-line pane)))
    (when (and view anchor-line point-line)
      (let* ((anchor-column (chat-transcript-buffer-anchor-column pane))
             (point-column (chat-transcript-buffer-point-column pane))
             (start-line (if (chat-transcript-buffer-position<
                              anchor-line anchor-column point-line point-column)
                             anchor-line point-line))
             (start-column (if (= start-line anchor-line) anchor-column point-column))
             (end-line (if (= start-line anchor-line) point-line anchor-line))
             (end-column (if (= end-line point-line) point-column anchor-column))
             (lines (chat-transcript-buffer-view-lines view))
             ;; 视图会因为折叠/新消息变短变长；锚点可能落在旧行号上（比如刚做过全选，
             ;; 又在别处用 C-x t 把一串过程收了起来）。复制时按当前视图夹一次，
             ;; 不要因为一个过期的行号把整个命令打崩。
             (last (max 0 (1- (length lines))))
             (start-line (max 0 (min start-line last)))
             (end-line (max 0 (min end-line last)))
             (start-column (max 0 (min start-column (length (aref lines start-line)))))
             (end-column (max 0 (min end-column (length (aref lines end-line))))))
        (when (or (< start-line end-line)
                  (< start-column end-column))
          (with-output-to-string (out)
            (loop for line from start-line to end-line
                  for text = (aref lines line)
                  do (write-string
                      (cond
                        ((= start-line end-line)
                         (subseq text start-column (min end-column (length text))))
                        ((= line start-line) (subseq text start-column))
                        ((= line end-line) (subseq text 0 (min end-column (length text))))
                        (t text))
                      out)
                     (when (< line end-line)
                       (write-char #\Newline out)))))))))

(defun chat-transcript-buffer-copy (frame)
  "把选区（没有选区时当前行）放进系统剪贴板。"
  (let* ((pane (and (typep frame 'eikonal) (frame-chat-buffer-pane frame)))
         (view (and pane (chat-transcript-buffer-view pane)))
         (line (and pane (chat-transcript-buffer-point-line pane)))
         (text (or (and pane (chat-transcript-buffer-selection-text pane))
                   (and view line
                        (aref (chat-transcript-buffer-view-lines view)
                              (max 0 (min line (1- (length
                                                    (chat-transcript-buffer-view-lines view))))))))))
    (if (and pane text (plusp (length text)))
        (progn
          (clime:publish-selection pane :clipboard text 'string)
          (mini:display-message "已复制 ~d 字。" (length text))
          t)
        (progn
          (mini:display-message "没有可复制的内容。")
          nil))))

(defun chat-transcript-buffer-item-key (item)
  "折叠项的稳定身份（过程串取第一条消息，与旧面板 CHAT-FOLD-ITEM-KEY 一致）。"
  (if (consp item) (first item) item))

(defun chat-transcript-buffer-item-line (view item)
  "ITEM（消息或过程串）在 VIEW 里的摘要行；找不到给 NIL。"
  (let ((key (chat-transcript-buffer-item-key item))
        (intervals (chat-transcript-buffer-view-intervals view)))
    (loop for interval across intervals
          for fold-item = (getf interval :fold-item)
          for message = (getf interval :message)
          when (or (and fold-item
                        (eq (chat-transcript-buffer-item-key fold-item) key))
                   (eq message key))
            return (getf interval :start-line))))

(defun chat-transcript-buffer-toggle-fold-at-point (frame)
  "Tab / 点击：翻光标所在行的折叠摘要；不是折叠行就什么也不做。"
  (let* ((pane (and (typep frame 'eikonal) (frame-chat-buffer-pane frame)))
         (view (and pane (chat-transcript-buffer-view pane)))
         (line (and pane (chat-transcript-buffer-point-line pane))))
    (when (and pane view line)
      (let ((fold (gethash line (chat-transcript-buffer-view-fold-lines view))))
        (when fold
          (let ((item (getf fold :item)))
            (toggle-chat-fold-item item)
            (let* ((new-view (build-chat-transcript-buffer-view frame))
                   (target (chat-transcript-buffer-item-line new-view item)))
              (setf (chat-transcript-buffer-view pane) new-view
                    (chat-transcript-buffer-view-stamp pane)
                    (chat-transcript-buffer-view-signature frame)
                    (chat-transcript-buffer-anchor-line pane) nil
                    (chat-transcript-buffer-goal-column pane) 0)
              (when target
                (setf (chat-transcript-buffer-point-line pane) target
                      (chat-transcript-buffer-point-column pane) 0))
              (chat-transcript-buffer-reveal-point frame)
              (chat-transcript-buffer-redraw frame pane)
              t)))))))

(defun display-chat-transcript-buffer (frame pane)
  "Draw one screenful of the rendered transcript buffer into PANE.

This is the display function of CHAT-TRANSCRIPT-BUFFER-PANE (and of the older
C-c C-b prototype on the message pane).  It does not use a eikonal view and it
does not draw the whole transcript either: it wraps the buffer text once,
caches the rows, and draws only the page selected by
CHAT-TRANSCRIPT-BUFFER-SCROLL (0 = newest page).  A 20k-row transcript would
otherwise cost seconds per redraw just to create output records.

Each row that belongs to a message carries a `chat-message-presentation`, so a
click can describe it.
"
  ;; 真正的缓冲区窗格显示折叠视图（光标/选区/折叠）；旧面板的 C-c C-b 纯文本原型仍走
  ;; 下面这段按消息镜像的代码。
  (when (typep pane 'chat-transcript-buffer-pane)
    (return-from display-chat-transcript-buffer
      (display-chat-transcript-buffer-view frame pane)))
  (eikonal.clim:window-clear pane)
  ;; WINDOW-CLEAR 只清记录，不保证光标回到原点；第一次切换时残留的光标
  ;; 会把新页整体画低（行表仍是新 y，屏幕上却偏了一截）。
  (ignore-errors (eikonal.clim:stream-set-cursor-position pane 0 0))
  ;; 第一次显示时 scroller 可能已经把窗格滚到一个非零 viewport 位置，
  ;; 画面整体上移，而行表还是逻辑 y。把 viewport 归零。
  (ignore-errors
    (setf (eikonal.clim:window-viewport-position pane) (values 0 0)))
  (let* ((frame (or frame (eikonal.clim:pane-frame pane)))
         (session (and (typep frame 'eikonal) (frame-chat-session frame)))
         (buffer (or (and (typep pane 'chat-transcript-buffer-pane)
                          (chat-transcript-buffer-pane-buffer pane))
                     (and (typep frame 'eikonal)
                          (buffer-for-name "*chat-transcript*"
                                           (frame:buffers frame))))))
    (if (null buffer)
        (eikonal.clim:draw-text* pane
                                 "没有 transcript 缓冲区。"
                                 +chat-transcript-side-margin+
                                 +chat-transcript-vertical-margin+)
        ;; 从会话直接拼文本：BUFFER-TEXT 对 1 万行要逐行 FIND-LINE 再串起来，
        ;; 实测 1 秒；消息文本已经有缓存，这里只做拼接。
        (let* ((text (if session
                         (chat-transcript-text session)
                         (base:buffer-text buffer)))
               (x +chat-transcript-side-margin+)
               (line-height (or (ignore-errors (eikonal.clim:stream-line-height pane))
                                (round (* 18 *ui-scale*))))
               ;; DRAW-TEXT* 的 Y 是**基线**，不是行顶。之前把行顶当基线画，
               ;; presentation 的框（按墨迹算）比命中的行区间高出一个 ascent，
               ;; 于是「点到的行」比「看到的行」低一截。
               (line-ascent (or (ignore-errors
                                 (eikonal.clim:text-style-ascent
                                  (eikonal.clim:medium-text-style pane) pane))
                                (round (* 0.8 line-height))))
               (width (max 80 (- (or (ignore-errors
                                       (eikonal.clim:stream-text-margin pane))
                                     (+ x 640))
                                 x)))
               (line-list (uiop:split-string text :separator '(#\Newline)))
               (entries (if (and (chat-transcript-chunk-text pane)
                                 (string= text (chat-transcript-chunk-text pane))
                                 (equal width (chat-transcript-chunk-width pane))
                                 (chat-transcript-chunks pane))
                            (chat-transcript-chunks pane)
                            (let ((computed
                                    (loop for line in line-list
                                          for line-index from 0
                                          append (mapcar (lambda (chunk)
                                                           (cons chunk line-index))
                                                         (%wrap-line-chunks
                                                          pane line width)))))
                              (setf (chat-transcript-chunk-text pane) text
                                    (chat-transcript-chunk-width pane) width
                                    (chat-transcript-chunks pane) computed)
                              computed)))
               ;; 窗格高度是固定的 *CHAT-SCROLL-HEIGHT*；不要问父级 region：
               ;; 第一次 C-c C-v 时父级还没排完，量到的高度可能是 0/旧值，
               ;; 画出来的页和记下的行区间就会错一截，第二次切换才正常。
               (height *chat-scroll-height*)
               ;; 文末本来就有空行；留着它们会让最后一页多出几行空白，最新一条
               ;; 停在半空。截掉尾巴上的空行再算页，最新的字才贴着底边。
               (last-visible (position-if-not
                              (lambda (entry)
                                (plusp (length (string-trim '(#\Space #\Tab)
                                                            (car entry)))))
                              entries :from-end t))
               (entries (if last-visible
                            (subseq entries 0 (1+ last-visible))
                            entries))
               (page-lines (max 1 (floor (- height
                                            (* 2 +chat-transcript-vertical-margin+))
                                         line-height)))
               (start (max 0 (- (length entries) page-lines
                                (chat-transcript-buffer-scroll pane))))
               (page-entries (nthcdr start entries))
               (rows (min page-lines (length page-entries)))
               ;; 最后一页贴着窗格底边画：最新一条应该紧挨着下面的状态行，而不是让
               ;; 页面从顶端开始、底下空一大块（截图里就是这样）。
               (y (if (zerop (chat-transcript-buffer-scroll pane))
                      (max +chat-transcript-vertical-margin+
                           (- height +chat-transcript-vertical-margin+
                              (* rows line-height)))
                      +chat-transcript-vertical-margin+)))
          ;; 一页几十行：把 force-output 压住，但**不要把整页包进一个复合记录**。
          ;; presentation 的命中测试只沿着输出的直接子记录找；包一层之后 Shift+左键就
          ;; 找不到任何消息（点击像是飘的/没反应）。这里每行直接进历史。
          (let ((eikonal.clim.internals::*changing-stream* pane)
                (eikonal.clim.internals::*deferred-stream-changes* '()))
            (loop for (chunk . line-index) in page-entries
                  repeat rows
                  for interval = (ignore-errors
                                  (chat-message-at-position buffer line-index 0))
                  for message = (and interval (getf interval :message))
                  do (if message
                         (eikonal.clim:with-output-as-presentation
                             (pane message 'chat-message-presentation)
                           (eikonal.clim:draw-text* pane chunk x (+ y line-ascent)))
                         (eikonal.clim:draw-text* pane chunk x (+ y line-ascent)))
                     (incf y line-height))
          (eikonal.clim:stream-finish-output pane))))))

;;; 下面三个方法**覆盖**上面原型里的左键行为：新窗格现在先落光标，拖动选字；Shift+左键
;;; 仍走消息 presentation（describe），点折叠摘要仍翻框。

(defmethod eikonal.clim:handle-event ((pane chat-transcript-buffer-pane)
                                      (event eikonal.clim:pointer-button-press-event))
  "左键：落光标（Shift 时 describe 那条消息）；拖动开始选区；点折叠摘要翻框。"
  (let ((frame (eikonal.clim:pane-frame pane)))
    (cond
      ;; Shift + 左键：presentation（CHAT-MESSAGE-PRESENTATION）在 chat-render 里绑的就是它。
      ((logtest (eikonal.clim:event-modifier-state event)
                eikonal.clim.internals::+shift-key+)
       (chat-dispatch-presentation-click pane event)
       t)
      (t
       (multiple-value-bind (line column)
           (chat-transcript-buffer-position-at-pane
            pane (eikonal.clim:pointer-event-x event)
            (eikonal.clim:pointer-event-y event))
         (when line
           (chat-transcript-buffer-focus frame :line line :column column)
           (let* ((view (chat-transcript-buffer-view pane))
                  (fold (and view
                             (gethash line
                                      (chat-transcript-buffer-view-fold-lines view)))))
             (cond
               ;; 折叠摘要：点一下翻框，不进入拖选。
               (fold
                (chat-transcript-buffer-toggle-fold-at-point frame))
               (t
                (setf (chat-transcript-buffer-anchor-line pane) line
                      (chat-transcript-buffer-anchor-column pane) column
                      (chat-transcript-buffer-dragging-p pane) t)
                (chat-transcript-buffer-redraw frame pane)))))
         t)))))

(defmethod eikonal.clim:handle-event ((pane chat-transcript-buffer-pane)
                                      (event eikonal.clim:pointer-motion-event))
  "按住左键拖：point 跟着鼠标走，选区从按下的那一格长出来。"
  (when (chat-transcript-buffer-dragging-p pane)
    (multiple-value-bind (line column)
        (chat-transcript-buffer-position-at-pane
         pane (eikonal.clim:pointer-event-x event) (eikonal.clim:pointer-event-y event))
      (when line
        (setf (chat-transcript-buffer-point-line pane) line
              (chat-transcript-buffer-point-column pane) column
              (chat-transcript-buffer-goal-column pane) column)
        (chat-transcript-buffer-reveal-point (eikonal.clim:pane-frame pane))
        (chat-transcript-buffer-redraw (eikonal.clim:pane-frame pane) pane)))
    t))

(defmethod eikonal.clim:handle-event ((pane chat-transcript-buffer-pane)
                                      (event eikonal.clim:pointer-button-release-event))
  "松开左键：拖过就留下选区；只是点一下就把 anchor 收掉。"
  (declare (ignore event))
  (when (chat-transcript-buffer-dragging-p pane)
    (setf (chat-transcript-buffer-dragging-p pane) nil)
    (when (and (chat-transcript-buffer-anchor-line pane)
               (= (chat-transcript-buffer-anchor-line pane)
                  (chat-transcript-buffer-point-line pane))
               (= (chat-transcript-buffer-anchor-column pane)
                  (chat-transcript-buffer-point-column pane)))
      (setf (chat-transcript-buffer-anchor-line pane) nil))
    (chat-transcript-buffer-redraw (eikonal.clim:pane-frame pane) pane))
  t)

(defun display-chat-transcript (frame pane)
  "把这一块面板的整段对话画出来（重画前 CLIM 已经清过窗格）。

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
  (when (chat-transcript-buffer-mode-p pane)
    (return-from display-chat-transcript
      (display-chat-transcript-buffer frame pane)))
  (let ((eikonal.clim.internals::*changing-stream* pane)
        (eikonal.clim.internals::*deferred-stream-changes* '()))
    ;; 这一帧的略缩框区间从现在开始重记（见 CHAT-TRANSCRIPT-FOLDED-REGIONS）：整段重画，旧的区间
    ;; 是上一帧的，留着就会点错。项区间同理（光标靠它换算 y，见
    ;; CHAT-TRANSCRIPT-ITEM-REGIONS）。光标记录也作废：窗格已经清空，旧记录不在历史里了
    ;; （见 CHAT-TRANSCRIPT-REDRAW-CURSOR）。
    (setf (chat-transcript-folded-regions pane) '())
    (setf (chat-transcript-item-regions pane)
          (make-array 0 :adjustable t :fill-pointer 0))
    (setf (chat-transcript-cursor-output-record pane) nil)
    (let* ((frame (eikonal.clim:pane-frame pane))
           (session (and (typep frame 'eikonal) (frame-chat-session frame))))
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
            (setf (chat-transcript-live-reasoning-record pane) nil)))
      ;; 模型正在问人时，选项框接在整段对话后面（见 QUESTIONS.LISP）：它**不是**一条消息，
      ;; 不进会话，所以不跟着消息画，而按 frame 上挂着的那一问画 —— 任何一次重画（不止这一
      ;; 处刷新的那几次）都画得出它，窗口缩放之类也不会把框弄丢。
      (let ((pending (and (typep frame 'eikonal) (frame-user-question frame))))
        (when pending
          (chat-draw-question-choice pane pending)))
      ;; 焦点在面板上时把光标画在**最后**：它要在整段内容之后画才盖在上面；位置是正文
      ;; 字与字之间算出来的那个 x（见 CHAT-DRAW-TRANSCRIPT-CURSOR）。
      (when (typep frame 'eikonal)
        (chat-draw-transcript-cursor pane frame))
      ;; 记下这一帧画到哪一条消息、当时回合在不在跑：增量续画（见
      ;; REFRESH-CHAT-TRANSCRIPT-LIVE）靠这两个读数算「这一帧新来了哪几条」，只在两个都
      ;; 对得上时才敢只画尾巴。
      (when session
        (setf (chat-transcript-rendered-count pane)
              (chat:chat-session-message-count session)
              (chat-transcript-rendered-running-p pane)
              (eq (chat:chat-session-state session) :running))))))

(defun chat-pane-lock (frame)
  "FRAME 的面板重画锁：每窗口一把，frame 造出来时就建好（见 GUI.LISP 的 frame 槽）。"
  (frame-chat-pane-lock frame))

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
  (let* ((pane (and (typep frame 'eikonal) (frame-chat-transcript frame)))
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

(defun refresh-chat-buffer-pane (frame &key follow)
  "重画 FRAME 的缓冲区窗格；FOLLOW 为真时滚到最新一行。

这块窗格不在 FRAME:WINDOWS 里（它不是编辑窗口），所以 REFRESH-PANE-CONTENTS
的 UPDATE-VIEW 那一圈走不到它；显示内容变了必须显式重画。
"
  (let ((pane (and (typep frame 'eikonal)
                   (frame-chat-buffer-pane frame))))
    (when (and pane (eikonal.clim:sheet-grafted-p pane))
      ;; 不要拿 CHAT-PANE-LOCK：那块锁护的是旧消息面板；这里在持有它的时候
      ;; 调 REDISPLAY，会和 frame 线程的 repaint 锁形成 ABBA 死锁（实测）。
      ;; 缓冲区窗格只在自己这条刷新路径上被重画，不需要那把锁。
      (when follow
        (setf (chat-transcript-buffer-scroll pane) 0))
      (let ((*chat-pane-drawing* t))
        (eikonal.clim:redisplay-frame-pane frame pane :force-p t)))
    pane))

(defun update-chat-transcript-pane (frame &key refresh)
  "把 FRAME 的缓冲区窗格同步到当前会话；REFRESH 为真时重画可见那一页。

窗格隐藏时也同步缓冲区（只追加尾巴），这样再次切过来不用把整段重新倒一遍。
"
  (let ((pane (and (typep frame 'eikonal)
                   (frame-chat-buffer-pane frame)))
        (buffer (and (typep frame 'eikonal)
                     (frame-chat-buffer-buffer frame))))
    (when (and pane buffer (frame-chat-session frame))
      ;; 读者翻在上面时别把新消息甩到底部（与旧面板的滚动归属一致）。
      (let ((at-bottom (zerop (chat-transcript-buffer-scroll pane))))
        (update-chat-transcript-buffer frame :buffer buffer :force t)
        ;; 消息变了，视图必须重建（指纹只看总长度，流式里等长替换 / 摘要换字看不出来）。
        (setf (chat-transcript-buffer-view pane) nil
              (chat-transcript-buffer-view-stamp pane) nil)
        (when (and refresh (eikonal.clim:sheet-grafted-p pane))
          (refresh-chat-buffer-pane frame :follow at-bottom))))
    pane))

(defun refresh-chat-transcript (frame &key follow)
  "让对话面板**整段重放**一次（先清、再按会话从头画一遍）。

FOLLOW 为真时重画后滚到新底部（切会话 / 开新对话）；缺省**保持读者的滚动位置**，只有
刷新前本来就在底部才跟底（见 CHAT-TRANSCRIPT-SCROLL-STATE 的注释）。

顺带清掉「已经排了一次重画」那个合并标记（见 FRAME-CHAT-REFRESH-QUEUED）：这里与
REFRESH-CHAT-TRANSCRIPT-LIVE 是面板仅有的两条重画出口，标记只会在它们那儿落回去。

**同一块窗格同一时刻只许一个线程重放**：面板是整段重放，两个线程同时跑就会各画一份、
屏幕上的内容成倍 —— 实测四个线程同时刷，2.7 千像素的对话变成 1.1 万（同一段对话画了四
遍），而且下一次干净的刷新才会恢复。所以这里上一把锁；**回合线程更该走
QUEUE-CHAT-REFRESH**（排队请 frame 线程画），锁只是兜底。"
  (setf (frame-chat-refresh-queued frame) nil)
  (let* ((pane (frame-chat-transcript frame))
         (scroller (frame-chat-transcript-scroller frame))
         (shown (and scroller
                     (eq (eikonal.clim:sheet-parent scroller)
                         (frame-chat-transcript-switcher frame)))))
    (when (and shown pane (not (frame-chat-transcript-drawing-p frame)))
      ;; 不再在 CHAT-PANE-LOCK 里重画：持锁调用 REDISPLAY 会和 frame 线程的
      ;; repaint 锁形成 ABBA 死锁（实测）。用一个每 frame 的「正在画」标记挡住
      ;; 并发重放，标记是普通槽，进不去就跳过，不会等锁。
      (setf (frame-chat-transcript-drawing-p frame) t)
      (unwind-protect
           (let ((*chat-pane-drawing* t)
                 (state (chat-transcript-scroll-state pane)))
             (eikonal.clim:redisplay-frame-pane frame pane :force-p t)
             (chat-transcript-restore-scroll pane state :follow follow))
        (setf (frame-chat-transcript-drawing-p frame) nil))))
  ;; 跟随模式：面板重放完，顺手把纯文本镜像也刷一遍（没有开关时什么也不做）。
  (when (fboundp 'update-chat-transcript-buffer)
    (update-chat-transcript-buffer frame))
  ;; 只在缓冲区窗格真的显示着时同步它。隐藏时什么都不做：切过去那一瞬间
  ;; TOGGLE 会自己补上这段时间的新消息，启动时也不必为一块没打开的窗格先倒一遍。
  (let ((scroller (and (frame-chat-buffer-pane frame)
                       (frame-chat-buffer-scroller frame))))
    (when (and scroller
               (eq (eikonal.clim:sheet-parent scroller)
                   (frame-chat-transcript-switcher frame)))
      (update-chat-transcript-pane frame :refresh t))))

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
  (setf (frame-chat-refresh-queued frame) nil)
  (let* ((pane (frame-chat-transcript frame))
         (session (and (typep frame 'eikonal) (frame-chat-session frame)))
         (messages (and session (chat:chat-session-messages session)))
         (count (and pane (chat-transcript-rendered-count pane))))
    (if (and pane session messages
             (eikonal.clim:sheet-grafted-p pane)
             (eq (chat:chat-session-state session) :running)
             (chat-transcript-rendered-running-p pane)
             (integerp count)
             (<= count (chat:chat-session-message-count session))
             ;; 实时行不在（记录与两个槽都空）：在的话新消息得插到它前面，见上。
             (null (chat-transcript-live-reasoning-record pane))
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
            (setf (chat-transcript-rendered-count pane)
                  (chat:chat-session-message-count session))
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

顺手把**增量续画**的读数（CHAT-TRANSCRIPT-RENDERED-COUNT）推到这一条之后：这条用户消息已经在屏上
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
            (setf (chat-transcript-rendered-count pane)
                  (chat:chat-session-message-count session)
                  (chat-transcript-rendered-running-p pane)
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
         (session (and (typep frame 'eikonal) (frame-chat-session frame)))
         (live (and session
                    (let ((answer (chat:chat-session-live-answer session)))
                      (if (plusp (length answer))
                          answer
                          (chat:chat-session-live-reasoning session)))))
         (record (and pane (chat-transcript-live-reasoning-record pane))))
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
    (dolist (region (chat-transcript-folded-regions pane) hit)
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
;;; CHAT-TRANSCRIPT-FOLDED-REGIONS，撞上哪个折叠框就翻哪个。
;;;
;;; **为什么锚项不锚 y**：新消息总是追加在末尾，但折叠框展开/收起、实时思考框出现/
;;; 消失、切会话，都会让同一项在屏幕上的 y 变；只记 y 的话一次重画之后光标就跑到
;;; 别的消息上去了。项的身份用 CHAT-FOLD-ITEM-KEY（过程串取第一条消息）—— 整段重放
;;; 会把过程串那个列表重新 CONS 出来，ITEM 本身不能当锚。行 / 列对同一段内容稳定，
;;; 整段重放之后也还落回原处；行与字宽从这一项的输出记录里反查（见下面「面板光标的
;;; 文本坐标」）。
;;;
;;; 光标画在**正文的字上**：一块与输入框同款的实心方块（盖住整个字、字反白，见
;;; CHAT-DRAW-TRANSCRIPT-CURSOR），不是页区左边那条留白里的细竖条；它是一条自己的
;;; 顶层输出记录（同 CHAT-DRAW-USER-MESSAGE-BOX 的理由：直接画在镜像上的像素不进输出
;;; 历史，一滚就没了），在显示函数最后画，所以盖在别的东西上面。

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
;;; 走 CLIM 内部的 POSITION-FROM-TEXT-INDEX / TEXT-INDEX-FROM-POSITION（CLIM 选择与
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

(defclass chat-transcript-cursor-record (eikonal.clim:standard-sequence-output-record)
  ()
  (:documentation "面板光标那一条顶层输出记录。

光标画成实心方块之后，方块上的字要在记录里用白字反白重画一遍（见
CHAT-DRAW-TRANSCRIPT-CURSOR），于是这条记录里也有一条文本记录。收行（见
CHAT-TRANSCRIPT-ITEM-LINES）时必须**跳过这一条**：不然那个反白的字会被当成正文的
一个字，行长度每次重画都多一，光标在行尾就会多走一格。"))

(defun chat-transcript-item-lines (pane y1 y2)
  "PANE 上落在 [Y1, Y2) 这一项里的文本行，按屏幕从上到下（向量）。

面板这一帧的输出记录刚画完（见 DISPLAY-CHAT-TRANSCRIPT），输出历史是一棵按矩形剪枝的
树（STANDARD-TREE-OUTPUT-HISTORY），所以拿这一项的 y 区间做一次区域查询即可 —— 不用
在画的时候另记一份。同一 y 上的 run 归一行：表格一行里的单元格是几条独立的文本记录，
归在一起光标才会整行走，而不是逐格跳。

光标自己那条记录要跳过（见 CHAT-TRANSCRIPT-CURSOR-RECORD）：它里面反白重画的那个字
不是正文。"
  (let ((runs (list '()))
        (history (eikonal.clim:stream-output-history pane)))
    (when history
      (eikonal.clim:map-over-output-records-overlapping-region
       (lambda (record)
         (unless (typep record 'chat-transcript-cursor-record)
           (chat-transcript-collect-runs record runs)))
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

(defun chat-transcript-column-cell (pane line column)
  "LINE 里第 COLUMN 个字（0..LENGTH）的屏幕位置与字符格：返回
(VALUES X Y HEIGHT WIDTH CHAR STYLE BASELINE)。

X、Y 是字符格的左上角（Y 是行顶），HEIGHT 是行高；WIDTH 是这一格的字宽 —— 有字就量
这个字（中文全宽、粗体/行内代码各按自己那档），行尾（COLUMN = LENGTH）取一个空格宽。
CHAR 是格里的字（行尾为 NIL），STYLE 是这一格所在 run 的 text-style，BASELINE 是同一个
run 的基线。

面板光标画成与输入框一样的实心方块（用户 2026-10-19 要「和输入框一致」），所以除了
左上角还得知道格宽与字体：方块盖住的那个字要在上面用白字照原位重画一遍，才是反白。"
  (let* ((runs (chat-transcript-line-runs line))
         (column (max 0 (min column (chat-transcript-line-length line))))
         (height (max 1 (- (chat-transcript-line-y2 line)
                           (chat-transcript-line-y1 line))))
         (base 0)
         (last nil))
    (dolist (run runs)
      (let* ((string (chat-transcript-run-string run))
             (count (length string)))
        (if (< column (+ base count))
            (let* ((record (chat-transcript-run-record run))
                   (index (- column base))
                   (style (eikonal.clim.internals::graphics-state-text-style record))
                   (glyph (char string index))
                   ;; 位置与格宽都用**这一行自己的前缀宽度**量，不查记录里的
                   ;; POSITION-FROM-TEXT-INDEX：后者对「汉字标点后面跟数字」这类混排用的是
                   ;; 另一套字宽（实测「：62/62。」把 6 报在 280、行里真正画在 272~282），
                   ;; 方块因此盖不住字、白字也错位（用户 2026-10-20 报的 6 / 2 / / / 。）。
                   ;; 前缀宽度与窗格实际排版一致（只差字形自身的 bearing，方块两边另留 2px）。
                   (prefix-width (if (plusp index)
                                     (eikonal.clim:with-drawing-options
                                         (pane :text-style style)
                                       (eikonal.clim:stream-string-width
                                        pane (subseq string 0 index)))
                                     0))
                   ;; 格宽 = 下一个前缀宽度 - 这个前缀宽度（就是窗格真正排出来的步进）；
                   ;; 行内最后一个字没有「下一个」，退回这个字的名义宽度。
                   (advance (max 1 (round
                                    (eikonal.clim:with-drawing-options
                                        (pane :text-style style)
                                      (eikonal.clim:stream-character-width pane glyph)))))
                   (next-width (if (< (1+ index) count)
                                   (eikonal.clim:with-drawing-options
                                       (pane :text-style style)
                                     (eikonal.clim:stream-string-width
                                      pane (subseq string 0 (1+ index))))
                                   (+ prefix-width advance)))
                   (descent (nth-value 3 (eikonal.clim.internals::text-metrics
                                          pane record))))
              (return-from chat-transcript-column-cell
                (values (+ (chat-transcript-run-x1 run) prefix-width)
                        (chat-transcript-run-y1 run)
                        height
                        (max 1 (round (- next-width prefix-width)))
                        glyph style
                        (- (chat-transcript-run-y2 run) descent))))
             (setf last run))
      ;; 累加的是**这一段 run 的字数**，不是 1：一行里有行内代码 / 粗体时会切成多条 run，
      ;; 加 1 的话从第二段起列号全落进行尾那一支 —— 光标停在那儿不动、走到第一段末尾才
      ;; 跳回去（用户 2026-10-20 报「左移不动，然后突然飞到前面去」）。
      (incf base count)))
    ;; 行尾：这里没有字，格宽取最后一个 run 里一个空格的宽度（字体也用它）；整行没有
    ;; run（空行）就退回窗格当前字体，光标画一个空格宽的方块。
    (if last
        (let* ((record (chat-transcript-run-record last))
               (style (eikonal.clim.internals::graphics-state-text-style record))
               (descent (nth-value 3 (eikonal.clim.internals::text-metrics pane record)))
               (width (max 1 (eikonal.clim:with-drawing-options (pane :text-style style)
                                (eikonal.clim:stream-character-width pane #\Space)))))
          (values (chat-transcript-run-x2 last)
                  (chat-transcript-run-y1 last)
                  height
                  width
                  nil
                  style
                  (- (chat-transcript-run-y2 last) descent)))
        (values 0
                (chat-transcript-line-y1 line)
                height
                (max 1 (eikonal.clim:stream-character-width pane #\Space))
                nil
                nil
                (+ (chat-transcript-line-y1 line) height)))))

(defun chat-transcript-column-position (pane line column)
  "LINE 里第 COLUMN 个字（0..LENGTH）的屏幕位置：返回 (VALUES X Y HEIGHT)。

只要位置的老接口（滚动、Tab 撞折叠框、探针都按三个值解构），要画方块光标用
CHAT-TRANSCRIPT-COLUMN-CELL。"
  (multiple-value-bind (x y height)
      (chat-transcript-column-cell pane line column)
    (values x y height)))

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

(defun chat-transcript-cursor-cell (pane frame)
  "面板光标的字符格：返回 (VALUES X Y HEIGHT WIDTH CHAR STYLE BASELINE)；没有光标给 NIL。

后四个值是画「与输入框一致的实心方块」用的：格宽、格里的字、字所在 run 的 text-style
与基线（见 CHAT-TRANSCRIPT-COLUMN-CELL）。"
  (multiple-value-bind (index region lines line-index line column)
      (chat-transcript-cursor-state frame)
    (declare (ignore index region lines line-index))
    (chat-transcript-column-cell pane line column)))

(defun chat-transcript-cursor-y (pane frame)
  "面板光标在流坐标里的上沿与行高，返回 (VALUES Y LINE-HEIGHT)；没有光标给 NIL。

上下滚动（CHAT-TRANSCRIPT-SCROLL-CURSOR-INTO-VIEW）与 Tab 撞折叠框（
CHAT-TRANSCRIPT-TOGGLE-FOLD-AT-CURSOR）都要这个 y。"
  (multiple-value-bind (x y height) (chat-transcript-cursor-position pane frame)
    (declare (ignore x))
    (when y (values y height))))

(defun chat-draw-transcript-cursor (pane frame)
  "把面板光标画出来（焦点在面板上才画）：与输入框一样的实心方块光标。

位置与字符格来自 CHAT-TRANSCRIPT-CURSOR-CELL（这一行第几个字、那个字多宽）：方块
盖住那个字（行尾则盖住一个空格宽），上下按输入框同样的比例收一点（顶 10%、底 5%，见
VIEW/FUNDAMENTAL/VIEW.LISP 的 CARET-BLOCK-INSETS），颜色同一个蓝；方块上的字照原基线
用白字重画一遍 —— 就是输入框那种 Emacs 式反白光标（见同文件的 DRAW-CURSOR）。

它是一条自己的顶层输出记录（同用户消息那块填充：直接画在镜像上的像素不进输出历史，
一滚就没了），在显示函数最后画，盖在正文上面；移动光标时这条记录会被
CHAT-TRANSCRIPT-REDRAW-CURSOR 删掉重画，所以返回它、并记在窗格上。"
  (when (and (typep frame 'eikonal)
             (frame-chat-transcript-active frame))
    (multiple-value-bind (x y height width char style baseline)
        (chat-transcript-cursor-cell pane frame)
      (when (and x y)
        ;; 先收掉这一帧最后那段文本记录：下面的记录要按流坐标摆。
        (eikonal.clim:stream-close-text-output-record pane)
        (let* ((width (max 1 (round width)))
               ;; 字的墨会探出名义步进一点点（字形的左右 bearing）；方块左右各让 1px，
               ;; 盖住那一线，又不至于压到相邻的字（用户 2026-10-20 报的 6 / 2 / / / 。）。
               (pad (max 0 (round (* 1 *ui-scale*))))
               ;; 与输入框的 CARET-BLOCK-INSETS 同一套比例：整档行高贴着上下两行，
               ;; 方块看着像一堵墙。
               (top (+ y (round (* height 0.10))))
               (bottom (- (+ y height) (round (* height 0.05))))
               (pane-width (round (eikonal.clim:bounding-rectangle-width pane)))
               (text-x (max 0 (min (round x) (max 0 (- pane-width width)))))
               (left (max 0 (- text-x pad)))
               (right (min pane-width (+ text-x width pad)))
               (record
                 (eikonal.clim:with-output-to-output-record
                     (pane 'chat-transcript-cursor-record)
                   (eikonal.clim:draw-rectangle* pane left top right bottom
                                                 :ink +chat-transcript-cursor-ink+
                                                 :filled t)
                   ;; 反白：方块盖住了原来那个字，照原基线用白字再画一遍（与输入框的
                   ;; DRAW-CURSOR 一样），不然光标落上去那个字就看不见了。
                   (when (characterp char)
                     (eikonal.clim:with-drawing-options
                         (pane :ink eikonal.clim:+white+ :text-style style)
                       (eikonal.clim:draw-text* pane (string char) text-x baseline))))))
          (eikonal.clim:stream-add-output-record pane record)
          (setf (chat-transcript-cursor-output-record pane) record)
          record)))))

(defun chat-transcript-redraw-cursor (frame)
  "只重画面板光标：删掉旧记录、在新位置画一条，再只重放旧、新两块矩形覆盖的输出历史。

**为什么不整段重放**：光标每走一步都 `REFRESH-CHAT-TRANSCRIPT` 的话，整条会话要从头画
一遍 —— 实测 160 条回答的会话一步 59ms，真会话更长，按住方向键就像卡住（用户
2026-10-19 报「在面板移动光标的时候卡顿严重」）。光标移动不改正文，所以这里只动方块：
删除旧记录后，旧位置那块的正文由 `REPAINT-SHEET` 重放输出历史补回来（`STREAM-REPLAY`
只走与那块矩形相交的记录，几十条以内），新记录盖上去。

没有旧记录（面板刚聚焦、这一帧还没重画过）或焦点已经不在面板上时回落到整段重放。"
  (let* ((pane (frame-chat-transcript frame))
         (old (and pane (chat-transcript-cursor-output-record pane))))
    (if (and pane old
             (frame-chat-transcript-active frame)
             (eikonal.clim:sheet-grafted-p pane))
        (eikonal.clim.sys:with-lock-held ((chat-pane-lock frame))
          (let ((old-box (multiple-value-list
                          (eikonal.clim:bounding-rectangle* old))))
            (eikonal.clim:delete-output-record
             old (eikonal.clim:stream-output-history pane) nil)
            (setf (chat-transcript-cursor-output-record pane) nil)
            (let* ((new (chat-draw-transcript-cursor pane frame))
                   (new-box (if new
                                (multiple-value-list
                                 (eikonal.clim:bounding-rectangle* new))
                                old-box)))
              (eikonal.clim:repaint-sheet
               pane
               (eikonal.clim:make-rectangle*
                (min (first old-box) (first new-box))
                (min (second old-box) (second new-box))
                (max (third old-box) (third new-box))
                (max (fourth old-box) (fourth new-box)))))
            t))
        (progn (refresh-chat-transcript frame) t))))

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
  (when (typep frame 'eikonal)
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
            ;; 先滚动（可能把视口挪到光标上），再只重画光标 —— 不整段重放，见
            ;; CHAT-TRANSCRIPT-REDRAW-CURSOR。
            (chat-transcript-scroll-cursor-into-view frame)
            (chat-transcript-redraw-cursor frame)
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
（用户原有的手感不变）。命中靠最近一帧记下的区间（见 CHAT-TRANSCRIPT-FOLDED-REGIONS）。
整串展开后里面每条成员各有一个区间（见 CHAT-FOLDED-REGION-AT）：点某条成员只翻那一条，
点整串那行总账才翻整串。

**Shift + 左键**点一条消息不翻，而是走它的 presentation 命令（目前是
COM-DESCRIBE-CHAT-MESSAGE）：presentation 的 translator 只绑在这个手势上，
所以普通左键的手感与命中逻辑完全不变。"
  (let* ((frame (eikonal.clim:pane-frame pane))
         (x (eikonal.clim:pointer-event-x event))
         (y (eikonal.clim:pointer-event-y event))
         (hit (chat-folded-region-at pane y)))
    (chat-transcript-focus frame :x x :y y)
    (unless (chat-dispatch-presentation-click pane event)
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
        (chat-transcript-scroll-cursor-into-view frame)))))

;;; 底下那行状态与「回到底部」按钮：见 chat-status.lisp（本文件只留面板与对话绘制）。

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

;;; 当前页面正文、输入框、读一行与发送：见 chat-input.lisp。
