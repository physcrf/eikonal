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
         ;; document 光标的方块按实际排版宽度画，量宽的两个函数在
         ;; CHAT-TRANSCRIPT-VIEW.LISP（比本文件晚加载）。
         (ftype (function (t t t &optional t t) t) chat-transcript-text-width)
         (ftype (function (t t t) t) chat-transcript-char-width)
         (ftype (function (t t) t) chat-transcript-run-style-at)
         (ftype (function (t t t t t) t) chat-transcript-draw-runs)
         (ftype (function (t t t) t) chat-document-draw-caret)
         (ftype (function (t t t t) t) chat-document-fast-caret-move))

(defparameter +chat-transcript-cursor-ink+ (eikonal.clim:make-rgb-color 0.28 0.47 1.00)
  "聊天面板光标的颜色：与编辑区/输入框那块实心光标同一个蓝。

document 与旧的分页视图共用这一个常量；定义放在 CHAT.LISP，因为 CHAT-TRANSCRIPT-VIEW.LISP
比它晚加载。")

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

(defclass chat-transcript-buffer-pane (pane:pane-mixin eikonal.clim:application-pane)
  ((buffer :initarg :buffer :accessor chat-transcript-buffer-pane-buffer
           :documentation "这块窗格显示的只读 transcript 缓冲区。")
   ;; 这一帧的折叠视图（见 BUILD-CHAT-TRANSCRIPT-BUFFER-VIEW）：文本、行、消息区间、
   ;; 折叠行。光标/选区都活在这份**视图文本**的 (行, 列) 里，而不是 cluffer 光标。
   (view :initform nil :accessor chat-transcript-buffer-view)
   ;; 建 VIEW 时的会话指纹。方向键只动光标，会话没变就复用这份视图。
   (view-stamp :initform nil :accessor chat-transcript-buffer-view-stamp)
   (point-line :initform nil :accessor chat-transcript-buffer-point-line)
   (point-column :initform 0 :accessor chat-transcript-buffer-point-column)
   (goal-column :initform 0 :accessor chat-transcript-buffer-goal-column)
   ;; 选区的另一端；NIL 表示没有选区。point 与 anchor 谁前谁后无所谓，用时归一。
   (anchor-line :initform nil :accessor chat-transcript-buffer-anchor-line)
   (anchor-column :initform 0 :accessor chat-transcript-buffer-anchor-column)
   ;; 鼠标左键按下后正在拖：位移时更新 point，松开时结束。
   (dragging-p :initform nil :accessor chat-transcript-buffer-dragging-p)
   ;; 这一帧画出来的屏幕行：(LINE-INDEX START-COLUMN X1 X2 Y1 Y2 CHUNK RUNS META
   ;; INDENT ASCENT)，点鼠标时按它反查 (行, 列)。
   (page-entry-boxes :initform nil :accessor chat-transcript-buffer-page-entry-boxes)
   (page-top :initform 0 :accessor chat-transcript-buffer-page-top)
   ;; 这一帧画的光标记录：方向键只动它，不整页重画。
   (caret-record :initform nil :accessor chat-transcript-buffer-caret-record)
   (caret-geometry :initform nil :accessor chat-transcript-buffer-caret-state)
   ;; 页偏移：从最新一页往上数几段（0 = 最新）。
   (buffer-scroll-lines :initform 0 :accessor chat-transcript-buffer-scroll)
   ;; 屏幕行 chunk 的缓存：宽度 / 文本 / 视图任一变化就失效。
   (chunk-cache-text :initform nil :accessor chat-transcript-chunk-text)
   (chunk-cache-width :initform nil :accessor chat-transcript-chunk-width)
   (chunk-cache-view :initform nil :accessor chat-transcript-chunk-view)
   (chunk-cache :initform nil :accessor chat-transcript-chunks)
   ;; 默认走 document 视图（一条消息一个 message-node）。document 的**显示**复用上一版
   ;; 富文本/折叠视图的排版（右侧用户气泡、折叠摘要、Markdown 表格/代码卡），所以开窗
   ;; 外观与上一版面板一致；像素滚动、消息/字符级选区与 isearch 仍走 document 状态。
   (document-mode :initform t :accessor chat-transcript-document-mode-p)
   (document-scroll :initform 0 :accessor chat-transcript-document-scroll)
   (document-content-height :initform 0
                            :accessor chat-transcript-document-content-height)
   (document-follow :initform t :accessor chat-transcript-document-follow-p)
   ;; draw-document 记下的每个 message-node 的框 (index node x y width height)；
   ;; document 模式按消息选择/复制，鼠标 y 在这里反查。
   (document-boxes :initform nil :accessor chat-transcript-document-boxes)
   (document-anchor :initform nil :accessor chat-transcript-document-anchor)
   (document-point :initform nil :accessor chat-transcript-document-point)
   ;; 字符级：text-run 的绘制框与 (消息下标 . 偏移) 光标/选区；消息级选区仍保留给
   ;; 点击角色行/整条消息。
   (document-text-boxes :initform nil
                        :accessor chat-transcript-document-text-boxes)
   ;; 文字盒 → 它的 RUNS（EQ 表）。光标方块要按**这一行实际的字体**量字宽：时间行是
   ;; 小一号的字，拿正文样式去量会让方块宽出一截、压到后面的数字上。
   (document-text-box-runs :initform (make-hash-table :test #'eq)
                           :accessor chat-transcript-document-text-box-runs)
   ;; 折叠摘要行的光标下标 → ( :item 折叠项 :message 消息)。摘要行不是消息正文，
   ;; 所以在 document 坐标里给它一个**半整数下标**（见 DISPLAY-CHAT-TRANSCRIPT-DOCUMENT），
   ;; 光标才能停在它上面并按 Tab 翻框。
   (document-fold-items :initform (make-hash-table :test #'eql)
                        :accessor chat-transcript-document-fold-items)
   (document-caret :initform nil :accessor chat-transcript-document-caret)
   ;; 光标所在**屏幕行**（CHAT-TRANSCRIPT-BUFFER-ENTRIES 的 LINE-INDEX）。位置
   ;; `(消息下标 . 偏移)` 在折行/时间行的边界上会撞车（上一行末尾与下一行开头是同一个
   ;; 偏移），只靠它判断，光标按上/下会看起来停在原地。这个槽专门记住「现在算哪一行」。
   (document-caret-line :initform nil :accessor chat-transcript-document-caret-line)
   ;; 上一帧光标方块画在哪（几何含它盖住的字符/样式/墨色）。方向键只擦这一小格，
   ;; 不去重放整页。
   (document-caret-drawn :initform nil :accessor chat-transcript-document-caret-drawn)
   (document-mark :initform nil :accessor chat-transcript-document-mark))
  (:default-initargs
   :background eikonal.clim:+white+
   :text-style *info-pane-text-style*
   :end-of-line-action :wrap
   ;; 页区左右各让一档、右边再加一档墨外溢余量；上下也各让一档。
   :text-margins `(:left (:absolute ,+chat-transcript-side-margin+)
                   :top (:absolute ,+chat-transcript-vertical-margin+)
                   :right (:relative ,(+ +chat-transcript-side-margin+
                                         +chat-transcript-right-ink-slack+))
                   :bottom (:relative ,+chat-transcript-vertical-margin+))
   :display-function 'display-chat-transcript-buffer-view
   :display-time t
   :incremental-redisplay nil))

(defun chat-transcript-buffer-pane-p (pane)
  (typep pane 'chat-transcript-buffer-pane))

;;; ---------------------------------------------------------------------------
;;; 面板的尺寸：跟着 viewport 走，不跟着输出历史走
;;; ---------------------------------------------------------------------------
;;;
;;; 对话区是块**流窗格**，但滚动是它**自己**在显示函数里做的（document 视图按
;;; CHAT-TRANSCRIPT-DOCUMENT-SCROLL 把整段对话铺在同一条坐标轴上，见
;;; CHAT-TRANSCRIPT-VIEW.LISP 的 DISPLAY-CHAT-TRANSCRIPT-DOCUMENT）。外面那层 scroller
;;; 只该负责裁剪。可这个 CLIM 的 `CLIM.STREAM-PANE` 默认按 `STREAM-OUTPUT-HISTORY` 的
;;; 外接矩形决定尺寸（见 eikonal.clim/toolkits/clim/panes/stream-panes.lisp），而 document 视图
;;; 的输出从负坐标开始、一直铺到内容末尾 —— 于是：
;;;
;;;   * viewport 把窗格放大到「整段对话那么高」，显示函数再按这个放大后的高度算页底，
;;;     真正看得见的地方却只有 viewport 那么高，最下面几行就被状态行 / 输入框挡住
;;;     （用户 2026-10-25 报的「处理失败」停在最下面一行、后面几行看不见）；
;;;   * 每次重画输出历史的最小 y 变一点，窗格高度和 scroller 的二次平移跟着变，
;;;     画面于是一会儿蹦出来一会儿缩回去。
;;;
;;; 两条方法把它钉死：COMPOSE-SPACE 用外面给的 WIDTH / HEIGHT（viewport 的分派尺寸），
;;; RESIZE-SHEET 把 region 的左上角钉回 (0,0)。这样窗格永远和 viewport 一样大，滚动只剩
;;; 显示函数那一套。
;;;
;;; COMPOSE-SPACE 的 WIDTH / HEIGHT **缺省时不能用 100 那种占位值**：显示函数的
;;; WINDOW-CLEAR 会调 (CHANGE-SPACE-REQUIREMENTS PANE)（不带尺寸），占位值会把窗格的要求
;;; 缩成 100×100，再往上传给 rack —— 画面于是每重画一次就矮一截。缺省就取窗格**当前**
;;; 的 region；还没排过（0×0）再退回 opens 时的常量。
(defmethod eikonal.clim:compose-space ((pane chat-transcript-buffer-pane)
                                       &key width height)
  "聊天窗格的尺寸跟着 viewport 的 WIDTH / HEIGHT，不按自己的输出历史算（理由见上）。"
  (multiple-value-bind (current-width current-height)
      (eikonal.clim:bounding-rectangle-size pane)
    (let* ((width (or width
                      (and (realp current-width) (plusp current-width) current-width)
                      *window-width*))
           (height (or height
                       (and (realp current-height) (plusp current-height) current-height)
                       *chat-scroll-height*)))
      (eikonal.clim:make-space-requirement
       :width width :min-width 1 :max-width eikonal.clim:+fill+
       :height height :min-height 1 :max-height height))))

(defmethod eikonal.clim:resize-sheet ((pane chat-transcript-buffer-pane) width height)
  "聊天窗格的 region 永远是 (0,0)-(WIDTH,HEIGHT)，不跟着输出历史挪原点（理由见上）。"
  (setf (eikonal.clim:sheet-region pane)
        (eikonal.clim:make-rectangle* 0 0 width height)))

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

(defun install-chat-transcript-buffer-pane (frame)
  "给 FRAME 造唯一的缓冲区聊天窗格（缓冲区 + 窗格 + 裁剪用 scroller），返回 scroller。

缓冲区名字带 `-pane`，与 `C-c C-t` 导出的 `*chat-transcript*` 分开：它只属于这块窗格，
不能出现在标签页、`C-x b` 或模型看到的缓冲区表里（见 GUI.LISP 的 FRAME:BUFFERS）。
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
        ;; 必须包一层 SCROLLING 做**裁剪**：窗格固定高度，放进 rack 之后按 viewport 裁。
        ;; 页的滚动仍由 CHAT-TRANSCRIPT-BUFFER-SCROLL 负责，scroller 只做 clip。
        (let ((scroller (eikonal.clim:scrolling
                            (:height *chat-scroll-height* :scroll-bar nil)
                          pane)))
          (setf (frame-chat-buffer-scroller frame) scroller)
          scroller))))

(defun make-chat-rack (frame)
  "把聊天面板搭出来：缓冲区窗格在上、状态行与输入框在下，竖着摞在一个 rack 里。

输入框那个缓冲区在这里造、模式在这里设、视图在这里挂。挂上的视图会被 ATTACH-VIEW
推给 `(BASE:VIEWS FRAME)`，而那张表就是「标签表」—— 所以 FRAME:BUFFERS 与 FRAME:WINDOWS
都要把输入框滤掉（见 GUI.LISP），否则面板底下那块会变成一个标签页。
"
  (let* ((status (eikonal.clim:make-pane 'chat-status-pane))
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
          (frame-chat-input frame) input
          (frame-chat-input-buffer frame) buffer)
    ;; 先设模式再造视图：视图是按缓冲区**当时**的模式给的（见 MAKE-VIEW-FOR-BUFFER）。
    (attach-view input (make-view-for-buffer buffer))
    ;; dsh web 的输入框在空着时有一行灰色占位提示；这里用短版「发消息…」，输入一个字
    ;; 就消失，退光又回来（见 LOW-LEVEL DRAW-LINE 里的 LINE-PLACEHOLDER）。
    (setf (view-placeholder (eikonal.clim:stream-default-view input))
          "发消息…")
    ;; 对话区只有这一块缓冲区窗格，不再有旧面板 / 切换器。
    (eikonal.clim:sheet-adopt-child rack (install-chat-transcript-buffer-pane frame))
    ;; 状态那行紧贴对话区（scroller）的下缘，**中间不留缝**；上下滑动块也不要。
    (eikonal.clim:sheet-adopt-child rack status)
    ;; 状态行下面直接就是输入框；输入框照 dsh web 的 composer 做一张圆角卡片。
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

(defun chat-fold-item-expanded-p (item)
  "这一项现在是不是展开的：过程串看串自己的状态，单条消息看它自己的。"
  (if (consp item)
      (chat-group-expanded-p (first item))
      (chat-message-expanded-p item)))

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

不用等模型：先拿正文**第一句**做本机预览；eikonal 不再通过 system prompt 要求模型
「第一句先给总结」，所以这句不一定就是概括，只是等本地摘要生成前的占位。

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

(defun chat-reasoning-expanded-p (message)
  "这条思考现在是不是展开的（CHAT-MESSAGE-EXPANDED-P 的旧名字，审计用）。"
  (chat-message-expanded-p message))

(defun set-chat-reasoning-expanded (message expanded)
  "把这条思考设成展开 / 略缩（旧名字，审计用）。"
  (set-chat-message-expanded message expanded))

(defun toggle-chat-reasoning (message)
  "把这条思考在展开 / 略缩之间翻一下（旧名字，审计用）。"
  (toggle-chat-message message))

(defun chat-reasoning-summary (text)
  "思考正文的略缩说法：「N 行 / M 字」（旧名字，审计用）。"
  (chat:chat-text-fold-summary text))

(defun reasoning-messages (session)
  "SESSION 里所有思考消息，按时间顺序（旧名字，审计用）。"
  (remove-if-not (lambda (message) (eq (chat:chat-message-kind message) :reasoning))
                 (chat:chat-session-messages session)))

(defun set-all-chat-reasoning-expanded (session expanded)
  "把 SESSION 里每一条思考都设成展开 / 略缩（旧名字，审计用）。"
  (dolist (message (reasoning-messages session))
    (set-chat-message-expanded message expanded))
  (and expanded t))

(defun toggle-all-chat-reasoning (session)
  "思考的「全部展开 / 全部收起」（旧名字，审计用）。"
  (set-all-chat-reasoning-expanded
   session
   (some (lambda (message) (not (chat-reasoning-expanded-p message)))
         (reasoning-messages session))))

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

(defun chat-string-width (stream string)
  "STRING 在 STREAM 上有多宽（像素）。量不到按 0 算。"
  (or (ignore-errors (eikonal.clim:stream-string-width stream string)) 0))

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

「后端：…    AI 管着：…」那一句不要了（用户要求）；目录与模型名在窗口底下这条 info
行里（见 GUI.LISP 的 DISPLAY-INFO），顶上的 AI 状态栏另有模型身份/思考强度。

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

;;; ---------------------------------------------------------------------------
;;; 新窗格的折叠视图：项 → 文本 + 区间 + 折叠行
;;; ---------------------------------------------------------------------------
;;;
;;; 视图把 `CHAT-TRANSCRIPT-ITEMS` 的项排成带样式的行：正式回答整段铺开，过程内容
;;; 收成一行摘要，点摘要展开。光标、选区、点击、Tab 翻折都只认这份视图的 (行, 列)，
;;; 不碰 cluffer，也不给 2 万行做全量布局；具体样式在 CHAT-TRANSCRIPT-VIEW.LISP。
;;;
;;; 视图文本是**每次重画现拼**的：每条消息的文本已有缓存（CHAT-MESSAGE-TRANSCRIPT-TEXT），
;;; 拼 740k 字符是毫秒级；真正贵的是按窗格宽度折行，那一步本来就要做。

(defparameter +chat-transcript-selection-ink+ (eikonal.clim:make-rgb-color 0.80 0.88 1.00)
  "缓冲区窗格选区的底色（浅蓝，和用户消息的填充区分开：这里是不透明的一层，画在字下面）。")

(defstruct (chat-transcript-buffer-view
             (:constructor %make-chat-transcript-buffer-view))
  text lines intervals fold-lines line-intervals
  ;; 与 LINES 平行的样式数据：每一行一串 run（:START/:END/:TEXT/:STYLE/:INK/:KIND）
  ;; 与一份行级元数据（:MESSAGE/:FOLD-ITEM/:ICON/:ALIGN/:CARD/:TABLE ...）。新窗格
  ;; 这一层先把 Markdown、代码卡、表格、用户气泡、折叠灰排好，再按页画。
  line-runs line-meta line-lines)

(defun chat-transcript-buffer-line-length (view line)
  "视图第 LINE 行的字符数（没有这一行给 0）。"
  (let ((lines (chat-transcript-buffer-view-lines view)))
    (if (and lines (< -1 line (length lines)))
        (length (aref lines line))
        0)))

(defun chat-transcript-buffer-visible-line-length (pane view line)
  "视图第 LINE 行**看得见**的字符数。

截断的折叠摘要行只画到省略号前，后头的摘要还在缓冲区里但看不见；光标 / 选区按这个
长度算，方向键才不会走进省略号后面那截（用户 2026-10-22 报的）。"
  (let ((full (chat-transcript-buffer-line-length view line)))
    (if (and pane
             (< -1 line (length (chat-transcript-buffer-view-line-meta view)))
             (getf (aref (chat-transcript-buffer-view-line-meta view) line)
                   :truncate))
        (let ((chunks (chat-transcript-chunks pane))
              (end full))
          ;; 截断行只有一个屏幕段：看得见的缓冲区字符数是段长减掉那个 `…`。
          (dolist (entry chunks)
            (when (= (second entry) line)
              (setf end (+ (third entry) (1- (length (first entry)))))))
          (max 0 (min full end)))
        full)))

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

(defun chat-transcript-buffer-redraw (frame pane)
  "重画缓冲区窗格；它还没挂到窗口上时（离屏测试 / 刚造出来）什么也不做。"
  (when (and pane (eikonal.clim:sheet-grafted-p pane))
    (eikonal.clim:redisplay-frame-pane frame pane :force-p t)))

(defun chat-transcript-buffer-shown-p (frame)
  "FRAME 的聊天窗格是不是已经挂在窗口上。"
  (let ((pane (and (typep frame 'eikonal) (frame-chat-buffer-pane frame))))
    (and pane (eikonal.clim:sheet-grafted-p pane))))

(defun chat-transcript-buffer-discard-caret (pane)
  "把上一帧的光标输出记录和几何丢掉。

局部重画会重放旧记录；不丢的话，光标准确移动到新位置之后，旧位置那块方块还留在
屏幕上（用户看到的是旧字符，例如「什」）。整页重画随后会画新的光标。"
  (when pane
    (let ((record (chat-transcript-buffer-caret-record pane)))
      (when record
        (ignore-errors (eikonal.clim:delete-output-record record pane)))
      (setf (chat-transcript-buffer-caret-record pane) nil
            (chat-transcript-buffer-caret-state pane) nil))))

(defun chat-transcript-buffer-focus (frame &key line column)
  "把焦点交给缓冲区窗格；LINE / COLUMN 给了就把光标放到那里。

焦点沿用面板的 `FRAME-CHAT-TRANSCRIPT-ACTIVE` 开关：GUI 的
`FIND-APPLICABLE-COMMAND-TABLE` 看到它就把按键交给 `CHAT-TRANSCRIPT-TABLE`，输入框/编辑区的
光标也会在这一帧重画时灭掉（见 GUI 的 CARET-SHOWN-P）。
"
  (when (typep frame 'eikonal)
    ;; 面板被 Escape 收起来时，先把聊天列放回来，否则焦点标记指向一块看不见的窗格。
    (unless (frame-chat-visible-p frame)
      (set-chat-visible frame t))
    (setf (frame-chat-input-active frame) nil
          (frame-chat-transcript-active frame) t)
    (let ((pane (frame-chat-buffer-pane frame)))
      (when pane
        (chat-transcript-buffer-discard-caret pane)
        (when line
          (let* ((view (chat-transcript-buffer-view pane))
                 (column (max 0 (or column 0)))
                 (column (if view
                             (min column (chat-transcript-buffer-visible-line-length
                                          pane view line))
                             column)))
            (setf (chat-transcript-buffer-point-line pane) line
                  (chat-transcript-buffer-point-column pane) column
                  (chat-transcript-buffer-goal-column pane) column
                  (chat-transcript-buffer-anchor-line pane) nil)))
        ;; document 模式：从命令/方向键**第一次**把焦点交给面板时也要先落一根字符
        ;; 光标，否则要等按下方向键或点到字上才看得见 —— 用户报的「聊天框应该允许
        ;; 光标进入」就是这一下。落在最后一条有文字的消息末尾（和 Ctrl-P 进只读
        ;; 缓冲区的落点一样）；点击路径自己带了 LINE，不走这里。
        (when (and (null line)
                   (chat-transcript-document-mode-p pane)
                   (null (chat-transcript-document-caret pane)))
          (let ((boxes (chat-transcript-document-text-boxes pane)))
            (when boxes
              (let ((last-box (car (last boxes))))
                (setf (chat-transcript-document-caret pane)
                      (cons (first last-box) (third last-box))
                      (chat-transcript-document-caret-line pane)
                      (nth 7 last-box))))))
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

(defun chat-document-text-boxes-sorted (pane)
  (sort (copy-list (chat-transcript-document-text-boxes pane))
        (lambda (a b)
          (or (< (nth 7 a) (nth 7 b))
              (and (= (nth 7 a) (nth 7 b))
                   (< (third a) (third b)))))))

(defun chat-document-text-boxes-at-position (pane position)
  "所有满足 CARET 的 (消息下标 . 偏移) 的文字盒。"
  (remove-if-not (lambda (box)
                   (and (= (first box) (car position))
                        (<= (second box) (cdr position) (third box))))
                 (chat-transcript-document-text-boxes pane)))

(defun chat-document-preferred-text-box (boxes position &optional line)
  "在 BOXES 里给 POSITION 选一个盒子。

LINE 是光标当前所在的屏幕行；给了就优先选那一行。没有行信息时优先选**不是行尾**的
那个盒子：折行 / 时间行的边界上，上一行末尾和下一行开头是同一个偏移，选错就会让光标
看起来停在上一行。"
  (or (and line
           (find-if (lambda (box) (eql (nth 7 box) line)) boxes))
      (find-if (lambda (box) (< (cdr position) (third box))) boxes)
      (first boxes)))

(defun chat-document-box-at-position (pane position &optional line)
  (chat-document-preferred-text-box
   (chat-document-text-boxes-at-position pane position)
   position line))

(defun chat-document-fold-item-at (pane index)
  "INDEX 是折叠摘要行时，返回 (:item 折叠项 :message 消息)；否则 NIL。"
  (and pane index
       (gethash index (chat-transcript-document-fold-items pane))))

(defun chat-document-box-x-at (box offset)
  (destructuring-bind (index start end x y width height line text &optional link) box
    (declare (ignore index y height line text link))
    (let ((length (max 1 (- end start))))
      (+ x (* width (/ (- offset start) length))))))

(defun chat-document-reveal-caret (pane)
  "把 document 滚动到光标所在行看得见的位置，并停止「跟随底部」。

方向键移动时调用：向上走过可视区上沿时页要跟着往上滚，向下走过下沿时跟着往下滚。
只在光标真的出界时挪，界内不抖。"
  (let* ((caret (chat-transcript-document-caret pane))
         (line (chat-transcript-document-caret-line pane))
         (box (and caret (chat-document-box-at-position pane caret line))))
    (when box
      (let* ((pane-height (or (ignore-errors
                                (round (eikonal.clim:bounding-rectangle-height pane)))
                              0))
             (content-height (chat-transcript-document-content-height pane))
             (limit (max 0 (- (+ content-height
                                 (* 2 +chat-transcript-vertical-margin+))
                              pane-height)))
             (scroll (max 0 (min limit (chat-transcript-document-scroll pane))))
             (top (fifth box))
             (bottom (+ top (seventh box)))
             (line-height (max 1 (round (seventh box))))
             ;; 触发器与滚动步长分开：贴到底/顶才滚，但一次挪 4 行，给后面的方向键
             ;; 留出快速路径的空间；否则每走一行都整页重画，就是「略卡顿」的来源。
             (trigger (max (* 2 line-height) (round (* pane-height 0.10))))
             (step (* 4 line-height)))
        ;; 光标方块左沿/上沿在窗格坐标里：screen = content + margin - scroll。
        (when (< (+ top +chat-transcript-vertical-margin+ (- scroll)) trigger)
          (setf scroll (max 0 (- (+ top +chat-transcript-vertical-margin+)
                                 trigger step))))
        (when (> (+ bottom +chat-transcript-vertical-margin+ (- scroll))
                 (- pane-height trigger))
          (setf scroll (max 0 (+ bottom +chat-transcript-vertical-margin+
                                 (- pane-height) trigger step))))
        (setf (chat-transcript-document-scroll pane) (max 0 (min limit scroll))
              (chat-transcript-document-follow-p pane) nil)))))

(defun chat-document-move-caret (frame direction &key extend)
  "Move the character caret in document space; EXTEND keeps a selection.

方向键按**屏幕行**走：`(消息下标 . 偏移)` 在折行 / 时间行的边界上可能相同（上一行
末尾就是下一行开头），所以另用 `CHAT-TRANSCRIPT-DOCUMENT-CARET-LINE` 记住当前行；
左右跨行也按文字盒的视觉顺序走，不按偏移比较。"
  (let* ((pane (and (typep frame 'eikonal) (frame-chat-buffer-pane frame)))
         (boxes (and pane (chat-document-text-boxes-sorted pane))))
    (unless (and pane boxes)
      (return-from chat-document-move-caret nil))
    (let* ((hint (chat-transcript-document-caret-line pane))
           (old (or (chat-transcript-document-caret pane)
                    (cons (first (first boxes)) (second (first boxes)))))
           (box (chat-document-box-at-position pane old hint))
           (line (or (and box (nth 7 box)) hint))
           (old-scroll (chat-transcript-document-scroll pane))
           (new old)
           (new-line line))
      (when box
        (ecase direction
          (:left
           (if (> (cdr old) (second box))
               (setf new (cons (first box) (1- (cdr old)))
                     new-line line)
               (let* ((position (position box boxes :test #'eq))
                      (previous (and position (plusp position)
                                     (nth (1- position) boxes))))
                 (when previous
                   (setf new (cons (first previous) (third previous))
                         new-line (nth 7 previous))))))
          (:right
           (if (< (cdr old) (third box))
               (setf new (cons (first box) (1+ (cdr old)))
                     new-line line)
               (let* ((position (position box boxes :test #'eq))
                      (next (and position
                                 (< (1+ position) (length boxes))
                                 (nth (1+ position) boxes))))
                 (when next
                   (setf new (cons (first next) (second next))
                         new-line (nth 7 next))))))
          ((:previous :next)
           (let* ((caret-x (chat-document-box-x-at box (cdr old)))
                  (candidates
                    (remove-if-not
                     (lambda (candidate)
                       (if (eq direction :previous)
                           (< (nth 7 candidate) line)
                           (> (nth 7 candidate) line)))
                     boxes)))
             (when candidates
               (let* ((target-line
                        (if (eq direction :previous)
                            (loop for candidate in candidates
                                  maximize (nth 7 candidate))
                            (loop for candidate in candidates
                                  minimize (nth 7 candidate))))
                      (row (remove-if-not
                            (lambda (candidate)
                              (= (nth 7 candidate) target-line))
                            candidates))
                      (nearest
                        (first (sort (copy-list row)
                                     (lambda (a b)
                                       (< (abs (- (nth 3 a) caret-x))
                                          (abs (- (nth 3 b) caret-x))))))))
                 (when nearest
                   (setf new (cons (first nearest) (second nearest))
                         new-line target-line)))))))
        (unless (and (equal old new)
                     (or (null new-line)
                         (eql new-line line)))
          (setf (chat-transcript-document-caret pane) new
                (chat-transcript-document-caret-line pane) new-line)
          (if (or extend (chat-transcript-document-mark pane))
              (unless (chat-transcript-document-mark pane)
                (setf (chat-transcript-document-mark pane) old))
              (setf (chat-transcript-document-mark pane) nil))
          (setf (chat-transcript-document-anchor pane) nil
                (chat-transcript-document-point pane) nil)
          ;; 光标走出可视区就跟着滚（并停止跟随底部）；界内不动。
          (chat-document-reveal-caret pane)
          ;; 滚动没变、旧/新行都是普通正文时只重画那一行 + 新光标；否则整页重画。
          (unless (and (= old-scroll (chat-transcript-document-scroll pane))
                       (chat-document-fast-caret-move frame pane line old-scroll))
            (when (eikonal.clim:sheet-grafted-p pane)
              (eikonal.clim:redisplay-frame-pane frame pane :force-p t)))
          t)))))

(defun chat-document-word-char-p (character)
  (and (not (edit:whitespacep character))
       (not (edit:punctuationp character))))

(defun chat-document-move-paragraph (frame direction)
  "Move the character caret to the start of the next/previous message."
  (let* ((pane (and (typep frame 'eikonal) (frame-chat-buffer-pane frame)))
         (boxes (and pane (chat-document-text-boxes-sorted pane))))
    (unless (and pane boxes)
      (return-from chat-document-move-paragraph nil))
    (let* ((hint (chat-transcript-document-caret-line pane))
           (old (or (chat-transcript-document-caret pane)
                    (cons (first (first boxes)) (second (first boxes)))))
           (box (chat-document-box-at-position pane old hint))
           (current-line (or (and box (nth 7 box)) hint))
           (index (car old))
           (new nil)
           (new-line nil))
      (ecase direction
        (:forward
         (let ((next (loop for candidate in boxes
                           when (> (first candidate) index)
                             minimize (first candidate))))
           (when next
             (let ((first-box (find-if (lambda (candidate)
                                         (= (first candidate) next))
                                       boxes)))
               (setf new (cons next (second first-box))
                     new-line (nth 7 first-box))))))
        (:backward
         (let ((start (second (find-if (lambda (candidate)
                                        (= (first candidate) index))
                                      boxes))))
           (if (> (cdr old) start)
               (setf new (cons index start)
                     new-line current-line)
               (let ((previous (loop for candidate in boxes
                                     when (< (first candidate) index)
                                       maximize (first candidate))))
                 (when previous
                   (let ((first-box (find-if
                                     (lambda (candidate)
                                       (= (first candidate) previous))
                                     boxes)))
                     (setf new (cons previous (second first-box))
                           new-line (nth 7 first-box)))))))))
      (when new
        (setf (chat-transcript-document-caret pane) new
              (chat-transcript-document-caret-line pane) new-line
              (chat-transcript-document-mark pane) nil
              (chat-transcript-document-anchor pane) nil
              (chat-transcript-document-point pane) nil)
        (chat-document-reveal-caret pane)
        (when (eikonal.clim:sheet-grafted-p pane)
          (eikonal.clim:redisplay-frame-pane frame pane :force-p t))
        t))))

(defun chat-document-move-word (frame direction &key extend)
  "Move the character caret by one word forward/backward."
  (let* ((pane (and (typep frame 'eikonal) (frame-chat-buffer-pane frame)))
         (boxes (and pane (chat-document-text-boxes-sorted pane))))
    (unless (and pane boxes)
      (return-from chat-document-move-word nil))
    (let* ((hint (chat-transcript-document-caret-line pane))
           (old (or (chat-transcript-document-caret pane)
                    (cons (first (first boxes)) (second (first boxes)))))
           (box (chat-document-box-at-position pane old hint))
           (current-line (or (and box (nth 7 box)) hint))
           (old-scroll (chat-transcript-document-scroll pane))
           (new old)
           (new-line current-line))
      (when box
        (let* ((start-index (position box boxes :test #'eq))
               (text (nth 8 box))
               (offset (- (cdr old) (second box))))
          (ecase direction
            (:forward
             (loop for candidate in (subseq boxes start-index)
                   for candidate-text = (nth 8 candidate)
                   for from = (if (eq candidate box) offset 0)
                   do (let ((position from))
                        (loop while (and (< position (length candidate-text))
                                         (not (chat-document-word-char-p
                                               (char candidate-text position))))
                              do (incf position))
                        (when (< position (length candidate-text))
                          (loop while (and (< position (length candidate-text))
                                           (chat-document-word-char-p
                                            (char candidate-text position)))
                                do (incf position))
                          (setf new (cons (first candidate)
                                          (+ (second candidate) position))
                                new-line (nth 7 candidate))
                          (return)))))
            (:backward
             (loop for candidate in (reverse (subseq boxes 0 (1+ start-index)))
                   for candidate-text = (nth 8 candidate)
                   for from = (if (eq candidate box) offset (length candidate-text))
                   do (let ((position from))
                        (loop while (and (plusp position)
                                         (not (chat-document-word-char-p
                                               (char candidate-text (1- position)))))
                              do (decf position))
                        (when (plusp position)
                          (loop while (and (plusp position)
                                           (chat-document-word-char-p
                                            (char candidate-text (1- position))))
                                do (decf position))
                          (setf new (cons (first candidate)
                                          (+ (second candidate) position))
                                new-line (nth 7 candidate))
                          (return)))))))
        (unless (and (equal old new)
                     (or (null new-line) (eql new-line current-line)))
          (setf (chat-transcript-document-caret pane) new
                (chat-transcript-document-caret-line pane) new-line)
          (if (or extend (chat-transcript-document-mark pane))
              (unless (chat-transcript-document-mark pane)
                (setf (chat-transcript-document-mark pane) old))
              (setf (chat-transcript-document-mark pane) nil))
          (setf (chat-transcript-document-anchor pane) nil
                (chat-transcript-document-point pane) nil)
          ;; 光标走出可视区就跟着滚（并停止跟随底部）；界内不动。
          (chat-document-reveal-caret pane)
          ;; 滚动没变、旧/新行都是普通正文时只重画那一行 + 新光标；否则整页重画。
          (unless (and (= old-scroll (chat-transcript-document-scroll pane))
                       (chat-document-fast-caret-move frame pane current-line old-scroll))
            (when (eikonal.clim:sheet-grafted-p pane)
              (eikonal.clim:redisplay-frame-pane frame pane :force-p t)))
          t)))))

(defun chat-document-toggle-mark (frame)
  "C-SPC in document mode: anchor a selection at the caret, or clear it."
  (let* ((pane (and (typep frame 'eikonal) (frame-chat-buffer-pane frame)))
         (caret (and pane (chat-transcript-document-caret pane))))
    (when caret
      (if (chat-transcript-document-mark pane)
          (setf (chat-transcript-document-mark pane) nil)
          (setf (chat-transcript-document-mark pane) caret))
      (when (eikonal.clim:sheet-grafted-p pane)
        (eikonal.clim:redisplay-frame-pane frame pane :force-p t))
      t)))

(defun chat-document-select-all (frame)
  "Select the whole visible document text in document mode."
  (let* ((pane (and (typep frame 'eikonal) (frame-chat-buffer-pane frame)))
         (boxes (and pane (chat-document-text-boxes-sorted pane))))
    (when boxes
      (let ((first-box (first boxes))
            (last-box (car (last boxes))))
        (setf (chat-transcript-document-mark pane)
              (cons (first first-box) (second first-box))
              (chat-transcript-document-caret pane)
              (cons (first last-box) (third last-box))
              (chat-transcript-document-caret-line pane) (nth 7 last-box)
              (chat-transcript-document-anchor pane) nil
              (chat-transcript-document-point pane) nil)
        (chat-document-reveal-caret pane)
        (when (eikonal.clim:sheet-grafted-p pane)
          (eikonal.clim:redisplay-frame-pane frame pane :force-p t))
        t))))

(defun chat-document-move-to-line-edge (frame edge)
  "Move the character caret to the start/end of the current visual line."
  (let* ((pane (and (typep frame 'eikonal) (frame-chat-buffer-pane frame)))
         (caret (and pane (chat-transcript-document-caret pane)))
         (box (and pane caret (chat-document-box-at-position
                               pane caret
                               (chat-transcript-document-caret-line pane)))))
    (when box
      (let* ((line (nth 7 box))
             (row (remove-if-not
                   (lambda (candidate)
                     (and (= (first candidate) (first box))
                          (= (nth 7 candidate) line)))
                   (chat-transcript-document-text-boxes pane)))
             (position
               (if (eq edge :start)
                   (cons (first box) (loop for candidate in row
                                           minimize (second candidate)))
                   (cons (first box) (loop for candidate in row
                                           maximize (third candidate))))))
        (setf (chat-transcript-document-caret pane) position
              (chat-transcript-document-caret-line pane) line
              (chat-transcript-document-mark pane) nil
              (chat-transcript-document-anchor pane) nil
              (chat-transcript-document-point pane) nil)
        (chat-document-reveal-caret pane)
        (when (eikonal.clim:sheet-grafted-p pane)
          (eikonal.clim:redisplay-frame-pane frame pane :force-p t))
        t))))

(defun chat-transcript-buffer-move (frame direction &key extend)
  "移动缓冲区窗格的光标；EXTEND 为真、或已经设了 mark（C-SPC）时选区跟着长。

方向是 :previous / :next / :left / :right。上下保留目标列（行长不同时先夹到行尾，
再往下还回原来的那一列，跟编辑区一样）；左右越过行首/行尾时跨到相邻行。
"
  (let* ((pane (and (typep frame 'eikonal) (frame-chat-buffer-pane frame)))
         (view (and pane (chat-transcript-buffer-view pane))))
    (when (and pane (chat-transcript-document-mode-p pane))
      (return-from chat-transcript-buffer-move
        (chat-document-move-caret frame direction :extend extend)))
    (when (and pane view)
      ;; 不要在这里丢光标记录：快路径要拿旧记录算旧/新两块矩形，再自己删掉重画。
      ;; 只有整页重画那条路才需要先丢（DISPLAY 会清空整块窗格）。
      (let* ((lines (chat-transcript-buffer-view-lines view))
             (last (1- (length lines)))
             (line (max 0 (min (or (chat-transcript-buffer-point-line pane) last) last)))
             (column (max 0 (min (chat-transcript-buffer-point-column pane)
                                 (chat-transcript-buffer-visible-line-length
                                  pane view line))))
             (goal (max (chat-transcript-buffer-goal-column pane) column))
             (old-line line)
             (old-column column)
             (moved nil))
        (labels ((line-length (line)
                   (chat-transcript-buffer-visible-line-length pane view line)))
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
  "选中整份视图文本（document 模式选中全部消息）。"
  (let ((pane (and (typep frame 'eikonal) (frame-chat-buffer-pane frame))))
    (when (and pane (chat-transcript-document-mode-p pane))
      (when (chat-document-select-all frame)
        (return-from chat-transcript-buffer-select-all t))
      (let* ((session (frame-chat-session frame))
             (document (and session (chat:chat-session-document session)))
             (count (and document
                         (length (eikonal.document:document-nodes document)))))
        (when (and count (plusp count))
          (setf (chat-transcript-document-anchor pane) 0
                (chat-transcript-document-point pane) (1- count))
          (when (eikonal.clim:sheet-grafted-p pane)
            (eikonal.clim:redisplay-frame-pane frame pane :force-p t))
          (return-from chat-transcript-buffer-select-all t)))))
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

(defun chat-transcript-document-selection-text (pane &optional session)
  "document 模式下选中消息的纯文本；没有选区时当前消息；都没有给 NIL。"
  (let* ((frame (and (null session) (eikonal.clim:pane-frame pane)))
         (session (or session
                      (and (typep frame 'eikonal) (frame-chat-session frame)))))
    (when session
      (let* ((document (chat:chat-session-document session))
             (nodes (coerce (eikonal.document:document-nodes document) 'list))
             (range (or (chat-document-selection-range pane)
                        (let ((point (chat-transcript-document-point pane)))
                          (and point (cons point point))))))
        (when range
          (with-output-to-string (out)
            (loop for index from (car range) to (cdr range)
                  do (let ((node (nth index nodes)))
                       (when node
                         (write-string (eikonal.document:node-plain-text node) out)
                         (unless (= index (cdr range))
                           (write-string (format nil "~%~%") out)))))))))))

(defun chat-transcript-current-line-text (pane view line)
  (and view line
       (aref (chat-transcript-buffer-view-lines view)
             (max 0 (min line (1- (length (chat-transcript-buffer-view-lines
                                           view))))))))

(defun chat-transcript-buffer-copy (frame)
  "把选区（没有选区时当前行/当前消息）放进系统剪贴板。"
  (let* ((pane (and (typep frame 'eikonal) (frame-chat-buffer-pane frame)))
         (view (and pane (chat-transcript-buffer-view pane)))
         (line (and pane (chat-transcript-buffer-point-line pane)))
         (text (and pane
                    (if (chat-transcript-document-mode-p pane)
                        (or (chat-document-character-selection-text pane)
                            (chat-transcript-document-selection-text pane))
                        (or (chat-transcript-buffer-selection-text pane)
                            (chat-transcript-current-line-text pane view line))))))
    (if (and text (plusp (length text)))
        (progn
          ;; 进全局 kill ring：C-c C-w 复制出来的正文随后可以在输入框或编辑区 C-y
          ;; 粘回去。环变化钩子顺手把它发布到系统剪贴板（见 DELETE-TABLE.LISP）。
          (base:kill-ring-push text)
          (mini:display-message "已复制 ~d 字。" (length text))
          t)
        (progn
          (mini:display-message "没有可复制的内容。")
          nil))))

(defun chat-transcript-buffer-item-key (item)
  "折叠项的稳定身份（过程串取第一条消息）。"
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
  (let ((pane (and (typep frame 'eikonal) (frame-chat-buffer-pane frame))))
    (when (and pane (chat-transcript-document-mode-p pane))
      ;; 光标停在折叠摘要行上（含组合折叠块）：按光标指向的那一项翻。摘要行在
      ;; document 坐标里用的是半整数下标（见 DISPLAY-CHAT-TRANSCRIPT-DOCUMENT），
      ;; 查这张表就知道它对应哪条消息 / 哪一串过程内容。
      (let* ((caret (chat-transcript-document-caret pane))
             (fold (and caret (chat-document-fold-item-at pane (car caret)))))
        (when fold
          (toggle-chat-fold-item (getf fold :item))
          (when (eikonal.clim:sheet-grafted-p pane)
            (eikonal.clim:redisplay-frame-pane frame pane :force-p t))
          (return-from chat-transcript-buffer-toggle-fold-at-point t)))
      ;; 点击角色行 / 空白时走消息级选择，没有字符光标；旧路仍然管用。
      (let* ((session (frame-chat-session frame))
             (index (chat-transcript-document-point pane))
             (message (and session (integerp index)
                           (nth index (chat:chat-session-messages session)))))
        (when (and message (chat:chat-message-default-fold-p message))
          (toggle-chat-message message)
          (when (eikonal.clim:sheet-grafted-p pane)
            (eikonal.clim:redisplay-frame-pane frame pane :force-p t))
          (return-from chat-transcript-buffer-toggle-fold-at-point t)))))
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

(defun chat-document-node-at-y (pane y)
  "Y（document 坐标系，从内容顶部算）落在哪个 message-node 的框里。"
  (let ((boxes (chat-transcript-document-boxes pane)))
    (find-if (lambda (box)
               (destructuring-bind (index node x box-y width height) box
                 (declare (ignore index node x width))
                 (and (<= box-y y) (< y (+ box-y height)))))
             boxes)))

(defun chat-document-node-at-pane-y (pane pane-y)
  "把窗格坐标 PANE-Y 换成 document 坐标，返回命中的消息节点下标。"
  (let ((box (chat-document-node-at-y
              pane
              (+ (- pane-y +chat-transcript-vertical-margin+)
                 (chat-transcript-document-scroll pane)))))
    (and box (first box))))

(defun chat-document-text-box-at (pane x y)
  "Text box under pane coordinates (X, Y); Y is document-space after scroll."
  (find-if (lambda (box)
             (destructuring-bind (index start end box-x box-y width height line text &optional link) box
               (declare (ignore index start end width line text link))
               (and (<= box-x x (+ box-x width))
                    (<= box-y y (+ box-y height)))))
           (chat-transcript-document-text-boxes pane)))

(defun chat-document-position-at (pane x y)
  "Pane coordinates -> (values (MESSAGE-INDEX . OFFSET) VISUAL-LINE), or NIL.

第二个值是该文字盒所在的屏幕行；点击/拖动要把它存进 DOCUMENT-CARET-LINE，
否则折行边界上的同一偏移分不清是上一行末尾还是下一行开头。"
  (let ((box (chat-document-text-box-at
              pane x
              (+ (- y +chat-transcript-vertical-margin+)
                 (chat-transcript-document-scroll pane)))))
    (when box
      (destructuring-bind (index start end box-x box-y width height line text
                           &optional link)
          box
        (declare (ignore end box-y height link))
        (let* ((length (length text))
               (fraction (if (plusp width) (/ (- x box-x) width) 0))
               (char (max 0 (min length (round (* length fraction))))))
          (values (cons index (+ start char)) line))))))

(defun chat-document-position< (first second)
  (or (< (car first) (car second))
      (and (= (car first) (car second))
           (< (cdr first) (cdr second)))))

(defun chat-document-character-selection-text (pane)
  "Text between DOCUMENT-MARK and DOCUMENT-CARET, or NIL."
  (let ((mark (chat-transcript-document-mark pane))
        (caret (chat-transcript-document-caret pane)))
    (when (and mark caret (not (equal mark caret)))
      (let* ((start (if (chat-document-position< mark caret) mark caret))
             (end (if (chat-document-position< mark caret) caret mark))
             (boxes (sort (copy-list (chat-transcript-document-text-boxes pane))
                          (lambda (a b)
                            (or (< (first a) (first b))
                                (and (= (first a) (first b))
                                     (< (second a) (second b)))))))
             (previous-line nil)
             (previous-index nil)
             (result '()))
        (dolist (box boxes)
          (destructuring-bind (index start-offset end-offset x y width height line text &optional link) box
            (declare (ignore x y width height link))
            (when (and (>= index (car start))
                       (<= index (car end)))
              (let* ((local-start (if (= index (car start))
                                       (max start-offset (cdr start))
                                       start-offset))
                     (local-end (if (= index (car end))
                                     (min end-offset (cdr end))
                                     end-offset)))
                (when (< local-start local-end)
                  (when (and result
                           (or (not (eql index previous-index))
                               (not (eql line previous-line))))
                    (push (string #\Newline) result))
                  (push (subseq text (- local-start start-offset)
                                (- local-end start-offset))
                        result)
                  (setf previous-line line
                        previous-index index))))))
        (when result
          (apply #'concatenate 'string (nreverse result)))))))

(defun chat-document-draw-character-selection (pane mark caret scroll)
  "Outline the text between MARK and CARET (both (INDEX . OFFSET))."
  (let ((start (if (chat-document-position< mark caret) mark caret))
        (end (if (chat-document-position< mark caret) caret mark)))
    (dolist (box (chat-transcript-document-text-boxes pane))
      (destructuring-bind (index box-start box-end x y width height line text &optional link) box
        (declare (ignore line text link))
        (when (and (>= index (car start))
                   (<= index (car end)))
          (let* ((local-start (if (= index (car start))
                                  (max box-start (cdr start))
                                  box-start))
                 (local-end (if (= index (car end))
                                (min box-end (cdr end))
                                box-end)))
            (when (< local-start local-end)
              (let* ((length (max 1 (- box-end box-start)))
                     (x1 (+ x (* width (/ (- local-start box-start) length))))
                     (x2 (+ x (* width (/ (- local-end box-start) length))))
                     (top (+ y (- +chat-transcript-vertical-margin+ scroll))))
                (eikonal.clim:draw-rectangle*
                 pane x1 top x2 (+ top height)
                 :ink +chat-transcript-selection-ink+ :filled t)))))))))

(defun chat-document-caret-geometry (pane caret scroll)
  "document 字符光标的实心方块几何。

返回 (LEFT TOP RIGHT BOTTOM CHARACTER BASELINE STYLE)，光标不在可见文本盒里时给 NIL。
CARET 是 (消息下标 . 字符偏移)；SCROLL 是 document 像素滚动量。

几何和旧的分页视图保持一致：宽度按**这一个字**的实际排版步进量，行尾取一个空格宽；
上下各留一点边（10% / 5%），不是一根 1 像素竖线。"
  (let* ((line (chat-transcript-document-caret-line pane))
         (candidates (chat-document-text-boxes-at-position pane caret))
         (box (chat-document-preferred-text-box candidates caret line)))
    (when box
      (destructuring-bind (index box-start box-end x y width height line text
                           &optional link)
          box
        (declare (ignore index box-end line link))
        (let* ((runs (gethash box (chat-transcript-document-text-box-runs pane)))
               (offset (max 0 (min (- (cdr caret) box-start) (length text))))
               (style (or (chat-transcript-run-style-at runs offset)
                          *info-pane-text-style*))
               (ink (or (and runs (chat-transcript-run-ink-at runs offset))
                        eikonal.clim:+black+))
               (character (and (< offset (length text)) (char text offset)))
               ;; 盒子宽度已经是整段文本按各自 RUN 排出来的宽度；前缀宽度按同一比例
               ;; 缩放到盒子里，字体混排（粗体 / 代码 / 汉字）时也不会走到盒子外面。
               (prefix (subseq text 0 offset))
               (full-width (chat-transcript-text-width pane text runs))
               (prefix-width (chat-transcript-text-width pane prefix runs))
               (scale (if (and (plusp full-width) (plusp width))
                          (/ width full-width)
                          1))
               (left (+ x (* prefix-width scale)))
               (cell (max 2 (round (* scale
                                      (chat-transcript-char-width
                                       pane (or character #\Space) style)))))
               (screen-top (+ y (- +chat-transcript-vertical-margin+ scroll)))
               (top (+ screen-top (round (* height 0.10))))
               (bottom (+ screen-top height (- (round (* height 0.05)))))
               (baseline (+ screen-top
                            (or (ignore-errors
                                  (eikonal.clim:text-style-ascent style pane))
                                (round (* height 0.8))))))
          (list left top (+ left cell) bottom character baseline style ink))))))

(defun chat-document-draw-caret (pane caret scroll)
  "画 document 的实心方块光标（与编辑区 / 输入框同一档大小与反白方式）。"
  (let ((geometry (chat-document-caret-geometry pane caret scroll)))
    (when geometry
      (destructuring-bind (left top right bottom character baseline style ink) geometry
        (declare (ignore ink))
        (eikonal.clim:draw-rectangle* pane left top right bottom
                                      :ink +chat-transcript-cursor-ink+
                                      :filled t)
        (when character
          (eikonal.clim:with-drawing-options (pane :ink eikonal.clim:+white+
                                                   :text-style style)
            (eikonal.clim:draw-text* pane (string character) left baseline)))
        (setf (chat-transcript-document-caret-drawn pane) geometry)))))

(defun chat-document-row-boxes (pane line)
  "这一屏幕行（LINE-INDEX）的页面盒子。"
  (remove-if-not (lambda (box) (= (first box) line))
                 (chat-transcript-buffer-page-entry-boxes pane)))

(defun chat-document-row-repaintable-p (pane line)
  "这一行是不是纯白背景、没有图标 / 链接 / 表格 / 折叠框，可以整行重画。

只放行普通正文行：用户气泡、代码卡、表格、折叠摘要、时间行都有自己的底色/图标，
整行重画会漏掉它们，走整页重画。"
  (let ((boxes (chat-document-row-boxes pane line)))
    (and boxes
         (every (lambda (box)
                  (let ((meta (nth 8 box))
                        (runs (nth 7 box)))
                    (and (null (getf meta :group))
                         (null (getf meta :icon))
                         (null (getf meta :fold))
                         (null (getf meta :time))
                         (not (eq (getf meta :align) :right))
                         (notany (lambda (run) (getf run :link)) runs))))
                boxes))))

(defun chat-document-fast-caret-move (frame pane old-line old-scroll)
  "只擦旧光标那一小格、画新光标，不整段重放。

返回 T 表示已经画完；NIL 表示需要调用方走整页重画。"
  (let* ((new (chat-transcript-document-caret pane))
         (new-line (chat-transcript-document-caret-line pane))
         (scroll (chat-transcript-document-scroll pane))
         (old (chat-transcript-document-caret-drawn pane)))
    (when (and (eikonal.clim:sheet-grafted-p pane)
               new new-line old-line old
               (= old-scroll scroll)
               (null (frame-user-question frame))
               (null (chat-transcript-document-mark pane))
               (null (chat-transcript-document-anchor pane))
               (null (chat-transcript-document-point pane))
               (chat-document-row-repaintable-p pane old-line)
               (chat-document-row-repaintable-p pane new-line)
               (chat-document-caret-geometry pane new scroll))
      ;; 旧方块盖住的是一个字符格；白底重画那个字，比整行重画还便宜。
      (destructuring-bind (left top right bottom character baseline style ink) old
        (eikonal.clim:draw-rectangle* pane left top right bottom
                                      :ink eikonal.clim:+white+ :filled t)
        (when character
          (eikonal.clim:with-drawing-options (pane :ink ink :text-style style)
            (eikonal.clim:draw-text* pane (string character) left baseline))))
      (chat-document-draw-caret pane new scroll)
      (eikonal.clim:stream-finish-output pane)
      t)))

(defun chat-document-selection-range (pane)
  "document 模式的消息下标区间 (START . END)，没有选区给 NIL。"
  (let ((anchor (chat-transcript-document-anchor pane))
        (point (chat-transcript-document-point pane)))
    (when (and anchor point)
      (cons (min anchor point) (max anchor point)))))

(defmethod eikonal.clim:handle-event ((pane chat-transcript-buffer-pane)
                                      (event eikonal.clim:pointer-button-press-event))
  "左键：落光标（Shift 时 describe 那条消息）；拖动开始选区；点折叠摘要翻框。"
  (let ((frame (eikonal.clim:pane-frame pane)))
    (when (chat-transcript-document-mode-p pane)
      (let* ((pointer-x (eikonal.clim:pointer-event-x event))
             (pointer-y (eikonal.clim:pointer-event-y event))
             (position (chat-document-position-at pane pointer-x pointer-y))
             (position-line (nth-value 1 (chat-document-position-at
                                          pane pointer-x pointer-y)))
             (shift (logtest (eikonal.clim:event-modifier-state event)
                             eikonal.clim.internals::+shift-key+)))
        (when position
          (setf (chat-transcript-document-caret pane) position
                (chat-transcript-document-caret-line pane) position-line)
          (if shift
              (unless (chat-transcript-document-mark pane)
                (setf (chat-transcript-document-mark pane) position))
              (setf (chat-transcript-document-mark pane) position))
          (setf (chat-transcript-document-anchor pane) nil
                (chat-transcript-document-point pane) nil
                (chat-transcript-buffer-dragging-p pane) t)
          (chat-transcript-buffer-focus frame :line 0 :column 0)
          ;; 点折叠摘要行：光标落上去的同时翻框（和 Tab 一致，见 README）。拖选
          ;; 摘要行文字用 Shift，那一路不翻。
          (let ((fold (and (not shift)
                           (chat-document-fold-item-at pane (car position)))))
            (when fold
              (toggle-chat-fold-item (getf fold :item))
              (when (eikonal.clim:sheet-grafted-p pane)
                (eikonal.clim:redisplay-frame-pane frame pane :force-p t))))
          (return-from eikonal.clim:handle-event t))
        (let ((index (chat-document-node-at-pane-y pane pointer-y)))
          (cond
            ((null index)
             (setf (chat-transcript-document-anchor pane) nil
                   (chat-transcript-document-point pane) nil))
            (shift
             (unless (chat-transcript-document-anchor pane)
               (setf (chat-transcript-document-anchor pane) index))
             (setf (chat-transcript-document-point pane) index))
            (t
             (setf (chat-transcript-document-anchor pane) index
                   (chat-transcript-document-point pane) index)))
          ;; 点角色行/空白时是消息级选择，清掉字符级光标。
          (setf (chat-transcript-document-mark pane) nil
                (chat-transcript-document-caret pane) nil
                (chat-transcript-document-caret-line pane) nil
                (chat-transcript-buffer-dragging-p pane) t)
          (chat-transcript-buffer-focus frame :line 0 :column 0)
          t)))
    (cond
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
  (when (and (chat-transcript-buffer-dragging-p pane)
             (chat-transcript-document-mode-p pane))
    (multiple-value-bind (position line)
        (chat-document-position-at
         pane
         (eikonal.clim:pointer-event-x event)
         (eikonal.clim:pointer-event-y event))
      (if position
          (setf (chat-transcript-document-caret pane) position
                (chat-transcript-document-caret-line pane) line)
          (let ((index (chat-document-node-at-pane-y
                        pane (eikonal.clim:pointer-event-y event))))
            (when index
              (setf (chat-transcript-document-point pane) index))))
      (eikonal.clim:redisplay-frame-pane (eikonal.clim:pane-frame pane)
                                         pane :force-p t))
    (return-from eikonal.clim:handle-event t))
  (when (chat-transcript-buffer-dragging-p pane)
    (multiple-value-bind (line column)
        (chat-transcript-buffer-position-at-pane
         pane (eikonal.clim:pointer-event-x event) (eikonal.clim:pointer-event-y event))
      (when line
        (chat-transcript-buffer-discard-caret pane)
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

(defmethod eikonal.clim:handle-event ((pane chat-transcript-buffer-pane)
                                      (event eikonal.clim.extensions:pointer-scroll-event))
  "滚轮：document 模式按像素滚；富文本模式向上/下翻旧/新消息（每格 3 段）。"
  (let* ((frame (eikonal.clim:pane-frame pane))
         (button (eikonal.clim:pointer-event-button event)))
    (if (chat-transcript-document-mode-p pane)
        (let* ((delta (cond ((= button eikonal.clim:+pointer-wheel-up+) -45)
                            ((= button eikonal.clim:+pointer-wheel-down+) 45)
                            (t 0)))
               (pane-height (or (ignore-errors
                                  (round (eikonal.clim:bounding-rectangle-height
                                          pane)))
                                0))
               (limit (max 0 (- (+ (chat-transcript-document-content-height pane)
                                   (* 2 +chat-transcript-vertical-margin+))
                                pane-height)))
               (scroll (max 0 (min limit
                                   (+ (chat-transcript-document-scroll pane)
                                      delta)))))
          (when (/= delta 0)
            (setf (chat-transcript-document-scroll pane) scroll)
            (setf (chat-transcript-document-follow-p pane) (>= scroll limit))
            (refresh-chat-buffer-pane frame))
          t)
        (let ((delta (cond ((= button eikonal.clim:+pointer-wheel-up+) 3)
                           ((= button eikonal.clim:+pointer-wheel-down+) -3)
                           (t 0))))
          (when (/= delta 0)
            (setf (chat-transcript-buffer-scroll pane)
                  (max 0 (+ (chat-transcript-buffer-scroll pane) delta)))
            (refresh-chat-buffer-pane frame)
            (refresh-chat-status frame))
          t))))

(defun chat-pane-lock (frame)
  "FRAME 的面板重画锁：每窗口一把，frame 造出来时就建好（见 GUI.LISP 的 frame 槽）。"
  (frame-chat-pane-lock frame))

(defmacro with-chat-pane-lock ((frame) &body body)
  "在 FRAME 的面板锁下运行 BODY。

对话区、状态行、问题选择框共用同一把不递归的锁；用这个宏把「拿哪把锁」收在一处，
调用点只写语义。锁**不递归**：持锁时不要再调会拿同一把锁的刷新函数。
"
  `(eikonal.clim.sys:with-lock-held ((chat-pane-lock ,frame))
     ,@body))

(defvar *chat-pane-drawing* nil
  "面板正在重画时绑成 T：避免重画路径里再触发一次状态行刷新。")

(defun chat-transcript-scrolled-up-p (frame)
  "读者是不是**翻在旧消息上**（不在最新一页）。"
  (let ((pane (and (typep frame 'eikonal)
                   (frame-chat-buffer-pane frame))))
    (and pane (plusp (chat-transcript-buffer-scroll pane)))))

(defun refresh-chat-buffer-pane (frame &key follow)
  "重画 FRAME 的聊天窗格；FOLLOW 为真时回到最新一页。

这块窗格不在 FRAME:WINDOWS 里（它不是编辑窗口），显示内容变了必须显式重画。
"
  (let ((pane (and (typep frame 'eikonal)
                   (frame-chat-buffer-pane frame))))
    (when (and pane (eikonal.clim:sheet-grafted-p pane))
      (when follow
        (setf (chat-transcript-buffer-scroll pane) 0))
      (let ((*chat-pane-drawing* t))
        (eikonal.clim:redisplay-frame-pane frame pane :force-p t))
      ;; 顶上状态栏跟着这条会话走（身份 / 模式 / 回合状态）。
      (ignore-errors (refresh-ai-status-bar frame)))
    pane))

(defun refresh-chat-transcript (frame &key follow)
  "刷新聊天窗格与 `C-c C-f` 的纯文本镜像。

视图按会话指纹缓存，刷新一次只重排
变化了的那一页。FOLLOW 为真时回到最新一页。"
  (setf (frame-chat-refresh-queued frame) nil)
  (when (fboundp 'update-chat-transcript-buffer)
    (update-chat-transcript-buffer frame))
  (let ((pane (and (typep frame 'eikonal)
                   (frame-chat-buffer-pane frame))))
    (when pane
      (setf (chat-transcript-buffer-view pane) nil
            (chat-transcript-buffer-view-stamp pane) nil)
      (refresh-chat-buffer-pane frame :follow follow)))
  frame)

(defun refresh-chat-transcript-live (frame)
  "新内容到了：重画聊天窗格（保留 / 跟底由调用方决定）。"
  (refresh-chat-transcript frame))

(defun append-chat-transcript-message (frame message)
  "刚追加了一条消息：刷新聊天窗格并回到最新一页。"
  (declare (ignore message))
  (refresh-chat-buffer-pane frame :follow t))

(defun refresh-live-reasoning (frame)
  "实时思考/回答行变了：重画聊天窗格末尾那一页。"
  (when (and (typep frame 'eikonal)
             (chat-transcript-buffer-shown-p frame))
    (let ((pane (frame-chat-buffer-pane frame)))
      (refresh-chat-buffer-pane
       frame :follow (and pane
                          (zerop (chat-transcript-buffer-scroll pane)))))))

(defun chat-scroll-transcript-to-bottom (frame)
  "把聊天窗格回到最新一页（状态行 `↓` / M-x 命令共用）。"
  (when (typep frame 'eikonal)
    (refresh-chat-buffer-pane frame :follow t)
    (refresh-chat-status frame)))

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
