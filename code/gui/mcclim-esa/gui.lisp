;;; climacs frame 本身：窗口尺寸、窗格（文本区 + info + minibuffer）的构建、
;;; 「Buffers」菜单栏、滚动时的光标跟随，以及命令执行与重画的各个 method。
;;; 窗口分区用的 rack 子类也在这里（见下面 HRACK-PANE 的说明）。
(cl:in-package #:eikonal.clim.base)

;;; 初始窗口大小。frame 的尺寸来自布局的首选尺寸，也就是各窗格首选尺寸之和，
;;; 所以真正决定开窗高度的是下面 :PANES 里 scroller 的高度。显示器是
;;; 8192x2304，这两个值都还有很大上调空间。
(defparameter *window-width* 1600)

;;; 标签栏的高度：一行字加一点边距。它和 info 窗格、minibuffer 一样是「由字号推导的
;;; 固定高度」，而且 frame 的布局要按它给文本区留位置，所以定义放在这里、和它们一起
;;; （窗格类 TAB-BAR-PANE 仍在 TAB-BAR.LISP）。
(defparameter *tab-bar-height* (round (* 1.6 *font-size*)))

;;; 1300 是「标签栏接进来之前」文本区 + info + minibuffer 的总高。标签栏是从上面
;;; **加**上去的，所以窗口跟着长高这么多——文本区因此和以前一样大。
(defparameter *window-height* (+ 1300 *tab-bar-height*))

;;; info 窗格和 minibuffer 只放一行，高度就是当前字体的一行加一点内边距——
;;; 写死数字的话，*FONT-SIZE* 一变大就会把文字裁掉。
(defparameter *status-pane-height* (round (* 1.4 *font-size*)))

(defparameter *info-pane-text-style*
  (eikonal.clim:make-text-style :fix :roman *font-size*))

(defclass info-pane (info:info-pane)
  ()
  (:default-initargs
   :height *status-pane-height*
   :max-height *status-pane-height*
   :min-height *status-pane-height*
   :text-style *info-pane-text-style*
   :display-function 'display-info
   :incremental-redisplay t))

(defun buffer-object (buffer)
  "BUFFER 这个标签页对应的对象：它的 filepath 是个目录就是目录对象，是个文件就是文件
对象；没有 filepath 的临时缓冲区给 NIL。

聊天面板按这个对象决定挂哪条对话（见 chat.lisp），模式行也拿它的名字显示当前对象。"
  (let ((path (and buffer (ignore-errors (buf:filepath buffer)))))
    (when path
      (if (base:directory-pathname-p path)
          (base:make-object path :kind :directory)
          (base:make-object path :kind :file)))))

(defun display-info (frame info-pane)
  ;; PRESENT-WINDOW / CURRENT-BUFFER 在布局早期、或者窗格树正在重排时可能是 NIL
  ;; （frame 还没就绪）。原来这里直接往下用，会报「PRESENT-WINDOW NIL」——info pane
  ;; 是 :INCREMENTAL-REDISPLAY T，会被重画，那个错误**把重画/布局链打断**，于是窗格树
  ;; 有一部分没被摆放（实测：split rack 在 y=66，而第一块分组停在 y=29，正好压在
  ;; modeline 底下）。
  (let ((pane (frame:present-window frame)))
    (if (or (null pane) (null (frame:current-buffer)))
        (format info-pane " ")
        (let* ((clim-view (eikonal.clim:stream-default-view pane))
               (climacs-view (climacs-view clim-view))
               (object (buffer-object (frame:current-buffer))))
          (format info-pane
                  " ~@[~a · ~]~a (~a)"
                  (and object (base:object-name object))
                  (utils:name (frame:current-buffer))
                  (base:view-name climacs-view))))))

(defparameter *minibuffer-pane-text-style*
  (eikonal.clim:make-text-style :fix :roman *font-size*))

(defclass minibuffer-pane (mini:minibuffer-pane)
  ()
  (:default-initargs
   :text-style *minibuffer-pane-text-style*
   :height *status-pane-height*
   :max-height *status-pane-height*
   :min-height *status-pane-height*))

(defun make-gutter-pane ()
  (eikonal.clim:make-pane 'eikonal.clim:application-pane
                  :background eikonal.clim:+gray+
                  :max-width 12
                  :width 12
                  :display-time nil))

(defun make-climacs-pane (gutter)
  (eikonal.clim:make-pane 'text-pane
                  :name 'stuff
                  :left-gutter gutter
                  :default-view eikonal.clim:+textual-view+
                  ;; 窗格的首选尺寸用 +FILL+：它要能**被分**。
                  ;;
                  ;; 以前这里是 *WINDOW-WIDTH* × *WINDOW-HEIGHT*（整窗大小），于是
                  ;; 一块窗格在 rack 里会把宽度全占掉，另一块被挤成 0——窗口分区就是
                  ;; 卡在这里（两块各 800×614 只在数字上成立，画面上仍是一块）。
                  ;; +FILL+ 让 rack 把可用空间平分给各块。
                  ;;
                  ;; 注意：scroller 的注释里说「+FILL+ 到后端会变成 10^18 像素、
                  ;; MAKE-IMAGE 不接受」——那是说 **scroller 自己**的 :HEIGHT 必须给
                  ;; 具体值（下面 :PANES 里就是这样），不是说内容窗格不能用 +FILL+：
                  ;; 布局会把算好的实际尺寸传下去。
                  :width eikonal.clim:+fill+ :height eikonal.clim:+fill+
                  ;; 注意（增量重画，未完成）：需要三件事，还差两件——
                  ;;   1. :DISPLAY-TIME 不能是 NIL，否则 McCLIM 的
                  ;;      PANE-NEEDS-REDISPLAY 会跳过这个窗格，display 函数
                  ;;      根本不会被调用（静默跳过，不报错）。
                  ;;   2. 窗格必须 RECORD 自己的输出：不记录的话，增量路径做的
                  ;;      WINDOW-CLEAR 之后没变的 record 无法重放，
                  ;;      只有被判为变化的那几行能留下来。
                  ;;   3. 缓存值要按内容比较（item 向量得先 COERCE 成字符串——
                  ;;      对数组来说 EQUAL 就是 EQL）。
                  :display-time nil))

(defun pane-has-attached-view-p (pane)
  (typep (eikonal.clim:stream-default-view pane) 'climacs-clim-view))

(defun detach-view (pane)
  (assert (pane-has-attached-view-p pane))
  (base:hide-view (climacs-view (eikonal.clim:stream-default-view pane)))
  (setf (eikonal.clim:stream-default-view pane) eikonal.clim:+textual-view+))

(defun attach-view (pane view &key replace)
  "把 VIEW 挂到 PANE 上。REPLACE 为真时替换窗格上已有的 view。

替换必须是一次 SETF：先 DETACH-VIEW（它把窗格设回 +TEXTUAL-VIEW+）再挂，中间那一
瞬间窗格是个普通文本视图，而窗格的重画可能在别的线程上跑——它问视图要几何信息，
+textual-view+ 没有方法，于是报 "no applicable method for VIEW-POSITION-AT-PIXEL"。
所以旧 view 只在最后 HIDE 一下（那只是把 window 槽清掉）。"
  (assert (or replace (not (pane-has-attached-view-p pane))))
  (let ((previous (and replace
                       (pane-has-attached-view-p pane)
                       (climacs-view (eikonal.clim:stream-default-view pane)))))
  (base:expose-view view pane)
  (let* ((climacs-clim-view (make-climacs-clim-view view))
         (history (output-history climacs-clim-view)))
    (reinitialize-instance history :stream pane)
    ;; **让这个视图忘掉「屏幕上已经画过什么」**：视图是长期存在的（每个缓冲区一个，
    ;; 切标签只是复用已有的那个），它记的行指纹与 PAINTED-TOP/WIDTH/STYLE 说的是
    ;; **上一次显示它时**那块屏幕，而现在窗格上留着的是**别的**缓冲区的内容。
    ;; 不清掉的话，重放里那三道判断会全部落空（PAINTED-TOP/宽/字型和上次一样 → 不清屏；
    ;; 每行指纹也没变 → 不重画），于是新视图一个像素都不画、窗格上留着上一个缓冲区的字。
    ;; 实测（用户真鼠标点标签）：白底与模式行都跟着换了，正文**没变**。见 VIEW.LISP 的
    ;; FORGET-PAINTED-STATE —— 它就是为「屏幕被别人擦过/换过」这种情况准备的。
    (eikonal.clim.view.fundamental:forget-painted-state history)
    (setf (eikonal.clim:stream-default-view pane) climacs-clim-view)
    (when previous (ignore-errors (base:hide-view previous)))
    ;; 挂上窗格的 view 就是这个 frame 的一个 view：frame:buffers（标签栏、modeline
    ;; 都读它）从 (BASE:VIEWS FRAME) 来。这里必须和 ADOPT-FRAME 推**同一种对象**
    ;; （它推 (CLIMACS-VIEW CLIM-VIEW)），否则列表里混两种 view，帧的两个方法
    ;; （frame:buffers 走 base:analyzer、frame:windows 走 base:window）就各自按
    ;; 自己认的那种去找方法，另一半会抛 NO-APPLICABLE-METHOD。
    ;; 问窗格要 frame，不读 eikonal.clim:*APPLICATION-FRAME*：attach-view 可能被
    ;; 不在 frame 上下文里的代码调到（REPL、脚本），那时那个变量是别的应用。
    (let ((frame (eikonal.clim:pane-frame pane))
          (entry (climacs-view climacs-clim-view)))
      (when (and frame
                 (not (member entry (base:views frame) :test #'eq)))
        (push entry (base:views frame)))))))

;;; 我们给 CLIM 提供的 HRACK-PANE 定一个自己的子类，为的是能把
;;; eikonal.clim:NOTE-SHEET-TRANSFORMATION-CHANGED 的 :AFTER 方法特化到这个
;;; 新类上。那个 :AFTER 方法负责察觉滚动，再检查光标是否落在可视区之外——
;;; 是的话就把光标移过去。
(defclass hrack-pane (eikonal.clim:hrack-pane) ())

;;; 上下分区用同一个理由要有本包子类：HRACK-PANE 的 :AFTER 方法靠这个类认滚动。
(defclass vrack-pane (eikonal.clim:vrack-pane) ())

;;; 文本窗格的可视区高度。scroller 的高度必须给具体值：eikonal.clim:+FILL+ 到后端会变成
;;; 10^18 像素，MAKE-IMAGE 不接受。这个值也决定窗口开多高（见 *WINDOW-HEIGHT*）。
(defparameter *window-scroll-height*
  (- *window-height* (* 2 *status-pane-height*) *tab-bar-height*))

;;; 左侧聊天面板（见 chat.lisp）：宽固定，高与文本区一样（滚动区 + 输入行两条），
;;; 于是面板与文本编辑并排时上下都对齐。文本区拿剩下的宽 —— **两边都要给具体值**：
;;; 只给一边的话，横向 rack 会把多出来的空间按 +FILL+ 分掉，实测面板拿到了 912 而不是
;;; 指定的 560（文本区被挤到 652）。
;;;
;;; 面板在左，于是文本区那块 rack 要**右移一个面板的宽**——那笔偏移在 WINDOWS.LISP 的
;;; PLACE-WINDOWS 里（这个文件上的布局引擎摆放不一致，文本区的位置是手工摆的，见那里）。
(defparameter *chat-panel-width* 560)
(defparameter *chat-input-height* *status-pane-height*)
(defparameter *chat-scroll-height* (- *window-scroll-height* *chat-input-height*))
(defparameter *editor-pane-width* (- *window-width* *chat-panel-width*))

(defun make-scrolled-window (pane)
  "把文本窗格装进它自己的 scroller，返回那个 scroller。

渲染代码（view/fundamental/view.lisp 的 REPLAY-OUTPUT-RECORD）用
`(eikonal.clim:PANE-VIEWPORT-REGION (eikonal.clim:SHEET-PARENT stream))` 找可视区——它假定窗格的父级就是
scroller。分区之后窗格的父级是 rack，viewport 就取错了：于是只有一块窗格画得出来，
而且是哪一块会翻来覆去（量出来两块的位置其实都对）。所以每块文本窗格都自带一个
scroller，父级永远是 viewport。"
  (eikonal.clim:scrolling (:height *window-scroll-height*) pane))

(eikonal.clim:define-application-frame climacs (frame:frame-mixin
                                        eikonal.clim:standard-application-frame
                                        base:application)
  ((split-rack :accessor frame-split-rack :initform nil
               :documentation "装着文本窗格分组的 rack；窗口分区命令往里加分组。")
   (first-window-group :accessor frame-first-window-group :initform nil
                       :documentation "第一块窗格的分组，等 frame 建好再挂进 split-rack。")
   ;; 右侧聊天面板（见 chat.lisp）：面板正在显示哪个会话，以及它那两个窗格。
   ;; 窗格在这里建（`chat' 那一项），槽在这里存，逻辑全在 chat.lisp。
   (chat-session :accessor frame-chat-session :initform nil
                 :documentation "聊天面板正在显示的那个会话。")
   (chat-transcript :accessor frame-chat-transcript :initform nil)
   (chat-input :accessor frame-chat-input :initform nil)
   ;; 输入行是不是「进去写」的状态：为真时命令循环查的是 CHAT-INPUT-TABLE（见 chat.lisp）。
   (chat-input-active :accessor frame-chat-input-active :initform nil)
   (chat-input-text :accessor frame-chat-input-text :initform ""
                    :documentation "输入行上已经打了的字。"))
  ;; 「Buffers」菜单（每项一个缓冲区，点了切过去）+ 开/关；见 tab-bar.lisp。
  (:menu-bar buffer-menu)
  (:panes
   ;; 浏览器式的标签栏：窗口顶部一行标签，每个缓冲区一个（见 tab-bar.lisp）。
   ;; 它是**独立的 frame pane**（不在下面那个 rack 里）：分区命令只动 rack，标签栏
   ;; 与分区无关，永远横跨整个窗口。
   (tab-bar (eikonal.clim:make-pane 'tab-bar-pane :width *window-width*))
   (window
    (let ((buffer (base::make-empty-standard-buffer)))
      (let* ((gutter (make-gutter-pane))
             (my-pane (make-climacs-pane gutter))
             ;; 视图按缓冲区的模式挑（见 base/mode.lisp）：scratch 缓冲区还没有
             ;; 模式，所以拿到的是默认的纯文本 fundamental view —— 它不做语法分析，
             ;; 也不像 Common Lisp view 那样经过 INCREMENTALIST（拼写检查在那里面），
             ;; 所以这里没有任何单词会被查拼写。
             (view (make-view-for-buffer buffer)))
        (setf (eikonal.clim:stream-recording-p my-pane) nil)
        (setf (eikonal.clim:stream-end-of-line-action my-pane) :allow)
        (setf (frame:windows eikonal.clim:*application-frame*) (list my-pane))
        (attach-view my-pane view)
        ;; 只有窗格 rack。**modeline 不在这里**：塞进这个 VERTICALLY 的话它会被摆到
        ;; rack **上面**（实测 modeline 拿到 y=29、rack 被放到 y=66，正好把第一块窗格
        ;; 盖住），所以它是**独立的 frame pane**，由 :LAYOUTS 排在 rack 之后。
        ;;
        ;; 第一块分组在这里就挂进 rack（不延后到 ADOPT-FRAME）：延后的话 rack 在当时是
        ;; 空的，frame 的首选尺寸会缩到只有 modeline 那么高；而且挂进去之后那个分组
        ;; 的位置也不会被重算（实测它一直停在 y=29，而行就画在 modeline 底下）。
        (let ((rack (eikonal.clim:make-pane 'hrack-pane :width *editor-pane-width*))
              (group (eikonal.clim:make-pane 'hrack-pane)))
          (eikonal.clim:sheet-adopt-child group gutter)
          (eikonal.clim:sheet-adopt-child group (make-scrolled-window my-pane))
          (eikonal.clim:sheet-adopt-child rack group)
          (setf (frame-split-rack eikonal.clim:*application-frame*) rack)
          rack))))
   ;; 左侧常驻的聊天面板（逻辑见 chat.lisp）：对话面板 + 输入行，竖着摞在自己这个 rack 里。
   ;; 对话面板也自带 scroller（理由同 MAKE-SCROLLED-WINDOW：渲染代码假定窗格的父级就是
   ;; scroller），高度取「文本区的高减去输入行那一条」，与文本区正好齐。
   (chat
    (let* ((transcript (eikonal.clim:make-pane 'chat-transcript-pane))
           (input (eikonal.clim:make-pane 'chat-input-pane :width *chat-panel-width*))
           ;; **宽要 min = max = 指定的宽**：只写 :WIDTH 的话，那一侧就成了「剩下多少
           ;; 给我多少」——分区之后文本区那块 rack 会被换成一个没有宽度提示的新 rack
           ;; （见 WINDOWS.LISP 的 SPLIT-WINDOW），布局引擎于是把多出来的空间全塞给面板
           ;; （实测收成一块之后：面板 981、文本只剩 583 ✗，而面板本该一直是 560）。
           ;; 钉死上下限，面板就不会再去跟文本区抢宽。
           (rack (eikonal.clim:make-pane 'vrack-pane
                                         :width *chat-panel-width*
                                         :max-width *chat-panel-width*
                                         :min-width *chat-panel-width*)))
      (setf (frame-chat-transcript eikonal.clim:*application-frame*) transcript
            (frame-chat-input eikonal.clim:*application-frame*) input)
      (eikonal.clim:sheet-adopt-child
       rack (eikonal.clim:scrolling (:height *chat-scroll-height*) transcript))
      (eikonal.clim:sheet-adopt-child rack input)
      rack))
   (status (eikonal.clim:make-pane 'info-pane
                           :width *window-width*
                           :height *status-pane-height*))
   (minibuffer (eikonal.clim:make-pane 'minibuffer-pane :width *window-width*)))
  (:layouts
   (default (eikonal.clim:vertically ()
              tab-bar
              ;; 聊天面板在左、文本编辑在右，同处一个窗口（Trae solo 的构型，见 chat.lisp）。
              (eikonal.clim:horizontally ()
                chat
                window)
              status
              minibuffer)))
  (:top-level (top:top-level)))

(defmethod eikonal.clim:note-sheet-transformation-changed :after
    ((pane hrack-pane))
  ;; FRAME:CURRENT-WINDOW 在布局早期可能是 NIL（frame 还没就绪，或者刚分区完窗格树
  ;; 正在重排）。原来这里直接往下传，MOVE-CURSOR-TO-VIEWPORT 会报
  ;; 「PRESENT-WINDOW NIL」—— 那个错误**把整次布局打断**，于是有一部分分组根本没被
  ;; 摆放（实测：第一块窗格的分组停在 y=29，而 rack 在 y=66，差了整整一个 modeline
  ;; 的高度，它画出来的行就压在 modeline 底下）。
  (let ((window (frame:current-window)))
    (when window
      (move-cursor-to-viewport window))))

(defmethod eikonal.clim:adopt-frame :after (frame-manager (frame climacs))
  (declare (ignore frame-manager))
  ;; 按**目标**尺寸排一次，再手工摆一次（见 WINDOWS.LISP 的 PLACE-WINDOWS：
  ;; 这个 frame 上的布局引擎摆放不一致，不能只靠它）。
  (eikonal.clim:layout-frame frame *window-width* *window-height*)
  (layout-after-change frame)
  ;; 菜单栏上每个缓冲区一个条目（浏览器式标签），启动时也要刷一次。
  (refresh-buffer-menu frame)
  (let* ((pane (eikonal.clim:find-pane-named frame 'stuff))
         (clim-view (eikonal.clim:stream-default-view pane))
         (entry (climacs-view clim-view)))
    ;; ATTACH-VIEW 挂上窗格时已经登记过这个 view 了。这里再推一次的话，同一个 view
    ;; 会在 (BASE:VIEWS FRAME) 里出现两次，于是 frame:windows 把同一个窗格数两次
    ;; （刚开一个 frame 就报「两块窗格」，窗口分区因此立刻以为已经分过区）。
    (unless (member entry (base:views frame) :test #'eq)
      (push entry (base:views frame)))))

(defmethod frame:windows ((frame climacs))
  ;; (BASE:VIEWS FRAME) 装的是语法 view（ADOPT-FRAME 就是 push 它的），而
  ;; BASE:WINDOW 只对 climacs 的 clim-view 有方法：直接调会在语法 view 上抛
  ;; NO-APPLICABLE-METHOD，于是「走命令」这条路上的重画整个挂掉（点标签、开新
  ;; 缓冲区都要走它）。没有窗口的 view 跳过就是。
  (loop for view in (base:views frame)
        for window = (ignore-errors (base:window view))
        unless (null window)
          collect window))

(defmethod frame:buffers ((frame climacs))
  ;; :FROM-END T 保留**第一次**出现，标签顺序因此是稳定的——默认保留最后一次，
  ;; 于是每切一次缓冲区，那个标签就跳到最前面（浏览器不这样）。
  (remove-duplicates (loop for view in (base:views frame)
                           for analyzer = (base:analyzer view)
                           collect (base:buffer analyzer))
                     :test #'eq :from-end t))

(defun climacs (&key new-process (process-name "Climacs"))
  (with-open-file (stream
                   (uiop:xdg-config-home "eikonal" "init.lisp")
                   :if-does-not-exist nil)
    (unless (null stream)
      (load stream)))
  (let ((frame (eikonal.clim:make-application-frame 'climacs)))
    (flet ((run () (eikonal.clim:run-frame-top-level frame)))
      (if new-process
          (eikonal.clim.sys:make-process #'run :name process-name)
          (run)))))

(defmethod eikonal.clim:frame-standard-input ((frame climacs))
  (eikonal.clim:find-pane-named frame 'minibuffer))

(defmethod eikonal.clim:redisplay-frame-panes :after ((frame climacs) &key force-p)
  (declare (ignore force-p))
  (let* ((pane (eikonal.clim:find-pane-named eikonal.clim:*application-frame* 'stuff))
         (clim-view (eikonal.clim:stream-default-view pane)))
    (update-view pane clim-view)))

(defmethod eikonal.clim:execute-frame-command :around ((frame climacs) command)
  (handler-case
      (progn
        (call-next-method)
        ;; 这里大概是错的：可能所有窗口都该照顾到，不只是当前那个。
        (let ((pane (frame:current-window)))
          (move-viewport-to-cursor pane)))
    ((or eikonal.cluffer:cluffer-error
         eikonal.text.editing:editing-condition
         base:climacs-error)
        (condition)
      (mini:display-message "~a" condition))))

(defmethod frame:find-applicable-command-table ((frame climacs))
  ;; 人正待在聊天输入行里时，按键查聊天那张表 —— 于是打出来的字落到输入行上，而不是
  ;; 缓冲区里（见 chat.lisp 的「输入行」一节）。这条方法**每轮命令循环都会被调一次**
  ;; （esclados 顶层把 `(command-table frame:applicable-command-table)` 写在循环体里），
  ;; 所以在这里判一次开关就够了，进出输入行不用另外去动任何东西。
  (if (frame-chat-input-active frame)
      (eikonal.clim:find-command-table 'chat-input-table)
      (let* ((pane (frame:present-window frame))
             (climacs-clim-view (eikonal.clim:stream-default-view pane))
             (climacs-view (climacs-view climacs-clim-view)))
        (command-table climacs-view))))

;;; 文本窗格四周那圈 1 像素黑框，是 CLIM 的 presentation 高亮，不是重画留下的。
;;;
;;; 指针在窗格上时，CLIM 会挑出指针下最内层的 presentation 并高亮它。文本区没有被
;;; PRESENT 过的东西，挑中的就是它给「没有 presentation 的地方」准备的那个
;;; BLANK-AREA，它的区域正是整块可视文本区。McCLIM 的 SET-HIGHLIGHTED-PRESENTATION
;;; 直接调 HIGHLIGHT-OUTPUT-RECORD（不走按 presentation 类型分派的
;;; HIGHLIGHT-PRESENTATION），于是 BLANK-AREA 自己那个「什么都不画」的方法
;;; （见 STANDARD-PRESENTATIONS.LISP 的 DEFINE-PRESENTATION-METHOD HIGHLIGHT-PRESENTATION）
;;; 被绕过了，落到默认实现上：在记录的形状上描一圈前景色 —— 就是那圈黑框。
;;;
;;; 编辑器不需要这种提示，而且在文本区里它永远只是 BLANK-AREA（行内对象的高亮
;;; 另有 presentation 类型，不在这里被挡掉）。所以只把 BLANK-AREA 的高亮吃掉。
(defmethod eikonal.clim:highlight-output-record :around
    ((record eikonal.clim:standard-presentation) stream state)
  (if (eikonal.clim:presentation-subtypep
       (eikonal.clim:presentation-type record)
       'eikonal.clim:blank-area)
      nil
      (call-next-method)))
