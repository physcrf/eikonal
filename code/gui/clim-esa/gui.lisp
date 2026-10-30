;;; eikonal frame 本身：窗口尺寸、窗格（文本区 + info + minibuffer）的构建、
;;; 「Buffers」菜单表、滚动时的光标跟随，以及命令执行与重画的各个 method。
;;; 窗口分区用的 rack 子类也在这里（见下面 HRACK-PANE 的说明）。
(cl:in-package #:eikonal.editor.base)


;;; 初始窗口大小。frame 的尺寸来自布局的首选尺寸，也就是各窗格首选尺寸之和，
;;; 所以真正决定开窗高度的是下面 :PANES 里 scroller 的高度。显示器是
;;; 8192x2304，这两个值都还有很大上调空间。
;; CHAT.LISP 比这个文件后加载（见 ASDF 的顺序：gui → buffer-switch → windows → mode → chat），
;; 而 `chat' 那一项要它搭面板 —— 先说一声，免得编译时当成没这个函数。
(declaim (ftype (function (t) t) make-chat-rack))
;; 同理：DISPLAY-INFO 要它写「目录 + 模型名」那一行（见 CHAT-DIRECTORY-AND-MODEL-LINE）。
(declaim (ftype (function (t t) t) chat-directory-and-model-line))
(declaim (ftype (function (t) t) chat-header-model-name))
(declaim (ftype (function (t) t) editor-window window-buffer))
;; 窗口位置（WINDOW-POSITION.LISP）比这个文件后加载（ASDF 顺序：gui → … →
;; window-position），而 EIKONAL 要读/写它 —— 先说一声，免得编译时当成没这个函数。
(declaim (ftype (function () t) read-window-position))
(declaim (ftype (function (t) t) restore-window-position-at-startup))
(declaim (ftype (function () t) flush-window-position))

(defparameter *window-width* (round (* 1600 *ui-scale*)))

;;; 1300 是文本区 + info + minibuffer 的总高。窗口顶部那条浏览器式标签栏已经去掉，
;;; 所以窗口高度就是这份内容的高度：开窗比带标签栏时矮一条，文本区像素高度不变。
;;; 缓冲区名现在由底部 info 窗格那条 mode line 承担（Emacs 惯例，见 DISPLAY-INFO）。
(defparameter *window-height* (round (* 1300 *ui-scale*)))

;;; 一行的高度，给**面板内部**那几条用：输入框 3 行、底下那行回合状态（见
;;; *CHAT-INPUT-HEIGHT* / *CHAT-STATUS-HEIGHT*）。写死数字的话，*FONT-SIZE* 一变大
;;; 就会把文字裁掉。
;;;
;;; **不要拿它当 info / minibuffer 的高度**：1.4×26=36 比 26pt 的行高 39.648 还矮，
;;; 最底下那条消息会被窗格自己裁掉（用户 2026-10-19 报的「位置偏低」）。窗口最底下
;;; 两条用下面的 *BOTTOM-BAR-HEIGHT*。
(defparameter *status-pane-height* (round (* 1.4 *font-size*)))

;;; 窗口**最底下那两条**（info / minibuffer）的高度要按**行高**算，不能按字号比例猜：
;;; minibuffer 的 COMPOSE-SPACE 认死 `:HEIGHT`，写 36 就只给 36，比它自己那行字还矮。
;;; 1.8×26=47 留得下两行空白（0.625 缩放、16pt 那一档行高 25.17：1.7×16=27 只剩
;;; 一行、字的尾巴仍贴到底；1.8×16=29 与那边 info 窗格被撑到的 29 一致）。面板内部
;;; 那几行（输入框 3 行、回合状态行）仍按 *STATUS-PANE-HEIGHT* 算，字号和布局各自
;;; 独立，不跟着这条变。
(defparameter *bottom-bar-height* (round (* 1.8 *font-size*)))

;;; 窗口**顶上**那条 AI 状态栏的高度。和底下那两条一样按行高算（见上面那段）；
;;; 它的内容与绘制见 AI-STATUS-BAR.LISP。
(defparameter +ai-status-bar-height+ (round (* 1.8 *font-size*)))

;;; 聊天面板与右侧编辑区之间那条**竖分界线**的宽。编辑区收起来时 SET-EDITOR-VISIBLE /
;;; SYNC-PANE-WIDTHS 把它压成 0，面板照旧铺满整幅。
(defparameter +panel-separator-width+ (max 1 (round *ui-scale*)))

(defparameter *info-pane-text-style*
  (eikonal.clim:make-text-style :fix :roman *font-size*))

(defclass info-pane (info:info-pane)
  ()
  (:default-initargs
   :height *bottom-bar-height*
   :max-height *bottom-bar-height*
   :min-height *bottom-bar-height*
   :text-style *info-pane-text-style*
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

(defun display-directory-name (directory)
  "把目录写成给人看的样子：HOME 底下的缩成 `~/...`，其余保留全路径。"
  (let* ((full (namestring directory))
         (home (namestring (user-homedir-pathname))))
    (if (and home
             (<= (length home) (length full))
             (string= home full :end2 (length home)))
        (concatenate 'string "~" (subseq full (1- (length home))))
        full)))

(defun buffer-info-label (buffer)
  "编辑 info 左边写什么：有 filepath 就写文件/文件夹路径；临时缓冲区（*scratch*）写名字。"
  (let ((path (and buffer (ignore-errors (buf:filepath buffer)))))
    (if path
        (display-directory-name path)
        (utils:name buffer))))

(defun buffer-mode-label (buffer fallback)
  "当前缓冲区的主模式名；没有主模式时退回视图名（FALLBACK）。"
  (let ((mode (ignore-errors (base:buffer-mode buffer))))
    (or (and mode
             (or (base:mode-description mode)
                 (base:mode-lighter mode)
                 (base:mode-name mode)))
        fallback)))

(defun display-chat-info (frame pane)
  "底部 info 条**左半边**：聊天面板自己的信息。

编辑区收着时写「目录 + 模型名」（整条都是聊天面板的）；编辑区展开时左半边只写模型名，
目录让给右边编辑区那一段。没有会话时仍然是那句「写一条给 AI」。
"
  (cond
    ((not (typep frame 'eikonal))
     (format pane " "))
    ((not (frame-chat-visible-p frame))
     (format pane ""))
    ((null (frame-chat-session frame))
     ;; 会话还没挂上（布局早期/异常路径）：也用当前目录和默认后端撑住 info，
     ;; 不写「写一条给 AI」那种占位提示 —— 用户要的是目录 + 模型。
     (let ((session (eikonal.chat:chat-session-for-anchor
                     (uiop:ensure-directory-pathname (uiop:getcwd)))))
       (format pane "~a" (chat-directory-and-model-line pane session))))
    ((frame-editor-visible-p frame)
     ;; 编辑区展开时聊天只剩窄窄一条：只写模型 + 思考强度；目录由右边编辑 info 承担。
     (format pane " ~@[~a~]" (chat-header-model-name (frame-chat-session frame))))
    (t
     (format pane "~a"
             (chat-directory-and-model-line pane (frame-chat-session frame))))))

(defun editor-info-text-width (pane text)
  "TEXT 在 PANE 的 info 字号下有多宽；量不到按等宽估算。"
  (or (ignore-errors (eikonal.clim:stream-string-width pane text))
      (* (length text) (round (* 0.5 *font-size*)))))

(defun editor-info-visible-width (pane)
  "编辑 info 这一行**实际看得见**的宽度：窗格页宽与「窗口右缘 - 窗格左沿」取小。

`STREAM-LINE-WIDTH` 在 ESC 反复开/收聊天列后可能还留着上一次布局的宽度；只按它右对齐，
缓冲区名会被推到窗口外面，看起来就是「*scratch* 没了」。这里再拿顶层 sheet 截一刀。
"
  (let* ((page (ignore-errors (eikonal.clim.extensions:stream-line-width pane)))
         (frame (ignore-errors (eikonal.clim:pane-frame pane)))
         (top (and frame (ignore-errors
                          (eikonal.clim:frame-top-level-sheet frame))))
         (x (ignore-errors
             (round (nth-value
                     0
                     (eikonal.clim:transform-position
                      (eikonal.clim:sheet-native-transformation pane) 0 0)))))
         (visible (and top x
                       (- (round (eikonal.clim:bounding-rectangle-width
                                  (eikonal.clim:sheet-region top)))
                          x))))
    (cond ((and page visible) (min page visible))
          (page page)
          (visible visible)
          (t nil))))

(defun editor-info-line (pane left right)
  "把 LEFT 放左沿、RIGHT 放右沿，中间用空格填满；空间不够时两段仍都留着。

LEFT 是缓冲区名（*scratch*）或文件/文件夹路径，RIGHT 是主模式。左侧是识别「这是哪块
缓冲区」的第一信息，放不下时不能把它丢掉。
"
  (let* ((page (editor-info-visible-width pane))
         (space (or (ignore-errors (eikonal.clim:stream-character-width pane #\Space))
                    (round (* 0.5 *font-size*))))
         (left-width (editor-info-text-width pane left))
         (right-width (editor-info-text-width pane right))
         (gaps (if (and page (plusp space)
                        (> page (+ left-width right-width)))
                   (max 1 (floor (- page left-width right-width) space))
                   1)))
    (if (and page (> page (+ left-width right-width)))
        (format nil "~a~a~a" left (make-string gaps :initial-element #\Space) right)
        ;; 窄到放不下两段：左边名字/路径优先，右边模式跟在后面。
        (format nil "~a ~a" (string-left-trim " " left) right))))

(defun display-editor-info (frame pane)
  "底部 info 条**右半边**：左边缓冲区名/文件路径，右边主模式。

- 临时缓冲区（*scratch*）左边写名字；
- 明确打开了文件或文件夹才写它的路径；
- 主模式（及 minor mode）在右沿。

它不跟 PRESENT-WINDOW 走：字在聊天输入框里时，编辑区那块仍然要显示**编辑窗格**正在看的
缓冲区（见 EDITOR-WINDOW / WINDOW-BUFFER）。"
  (when (typep frame 'eikonal)
    (let* ((window (editor-window frame))
           (buffer (and window (window-buffer window)))
           (clim-view (and window (eikonal.clim:stream-default-view window)))
           (view (and clim-view (ignore-errors (eikonal.view clim-view))))
           (fallback (if view (base:view-name view) "fundamental")))
      (if (or (null buffer) (not (frame-editor-visible-p frame)))
          (format pane "")
          (let* ((minor-modes (base:active-minor-mode-names buffer))
                 (left (format nil " ~a" (buffer-info-label buffer)))
                 (right (format nil "~a~@[ [~{~a~^, ~}]~] "
                                (buffer-mode-label buffer fallback)
                                minor-modes)))
            (format pane "~a" (editor-info-line pane left right)))))))

(defparameter *minibuffer-pane-text-style*
  (eikonal.clim:make-text-style :fix :roman *font-size*))

(defclass minibuffer-pane (mini:minibuffer-pane)
  ()
  (:default-initargs
   :text-style *minibuffer-pane-text-style*
   :height *bottom-bar-height*
   :max-height *bottom-bar-height*
   :min-height *bottom-bar-height*))

(defun make-gutter-pane ()
  "窗格左边那条窄边（见 WINDOWS.LISP：它顺便也是左右两块的竖分界）。

这里**不设 :BACKGROUND** —— 让它跟正文用同一个底色。原来是 `+GRAY+`，于是正文左边
贴着一条灰墙（实测 (190 190 190)），光标打在第一列时就像撞在墙上。Emacs 的 fringe
就是**底色的一条空白**（实测它窗口里正文左边、右边全是同一个底色，没有任何色条），
这里照它来。"
  (eikonal.clim:make-pane 'eikonal.clim:application-pane
                  :max-width 12
                  :width 12
                  :display-time nil))

(defun make-eikonal-pane (gutter)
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
                  ;;   1. :DISPLAY-TIME 不能是 NIL，否则 CLIM 的
                  ;;      PANE-NEEDS-REDISPLAY 会跳过这个窗格，display 函数
                  ;;      根本不会被调用（静默跳过，不报错）。
                  ;;   2. 窗格必须 RECORD 自己的输出：不记录的话，增量路径做的
                  ;;      WINDOW-CLEAR 之后没变的 record 无法重放，
                  ;;      只有被判为变化的那几行能留下来。
                  ;;   3. 缓存值要按内容比较（item 向量得先 COERCE 成字符串——
                  ;;      对数组来说 EQUAL 就是 EQL）。
                  :display-time nil))

(defun pane-has-attached-view-p (pane)
  (typep (eikonal.clim:stream-default-view pane) 'eikonal.clim.view))

(defun attach-view (pane view &key replace)
  "把 VIEW 挂到 PANE 上。REPLACE 为真时替换窗格上已有的 view。

替换必须是一次 SETF：不能先把窗格拆回 +TEXTUAL-VIEW+ 再挂，中间那一瞬间窗格是个
普通文本视图，而窗格的重画可能在别的线程上跑——它问视图要几何信息，+textual-view+
没有方法，于是报 "no applicable method for VIEW-POSITION-AT-PIXEL"。
所以旧 view 只在最后 HIDE 一下（那只是把 window 槽清掉）。"
  (assert (or replace (not (pane-has-attached-view-p pane))))
  (let ((previous (and replace
                       (pane-has-attached-view-p pane)
                       (eikonal.view (eikonal.clim:stream-default-view pane)))))
  (base:expose-view view pane)
  (let* ((eikonal.clim.view (make-eikonal.clim.view view))
         (history (output-history eikonal.clim.view)))
    (reinitialize-instance history :stream pane)
    ;; **让这个视图忘掉「屏幕上已经画过什么」**：视图是长期存在的（每个缓冲区一个，
    ;; 切标签只是复用已有的那个），它记的行指纹与 PAINTED-TOP/WIDTH/STYLE 说的是
    ;; **上一次显示它时**那块屏幕，而现在窗格上留着的是**别的**缓冲区的内容。
    ;; 不清掉的话，重放里那三道判断会全部落空（PAINTED-TOP/宽/字型和上次一样 → 不清屏；
    ;; 每行指纹也没变 → 不重画），于是新视图一个像素都不画、窗格上留着上一个缓冲区的字。
    ;; 实测（用户真鼠标点标签）：白底与模式行都跟着换了，正文**没变**。见 VIEW.LISP 的
    ;; FORGET-PAINTED-STATE —— 它就是为「屏幕被别人擦过/换过」这种情况准备的。
    (eikonal.editor.fundamental-view:forget-painted-state history)
    (setf (eikonal.clim:stream-default-view pane) eikonal.clim.view)
    (when previous (ignore-errors (base:hide-view previous)))
    ;; 挂上窗格的 view 就是这个 frame 的一个 view：frame:buffers（mode line 等读它）从
    ;; (BASE:VIEWS FRAME) 来。这里必须和 ADOPT-FRAME 推**同一种对象**
    ;; （它推 (EIKONAL.VIEW CLIM-VIEW)），否则列表里混两种 view，帧的两个方法
    ;; （frame:buffers 走 base:analyzer、frame:windows 走 base:window）就各自按
    ;; 自己认的那种去找方法，另一半会抛 NO-APPLICABLE-METHOD。
    ;; 问窗格要 frame，不读 eikonal.clim:*APPLICATION-FRAME*：attach-view 可能被
    ;; 不在 frame 上下文里的代码调到（REPL、脚本），那时那个变量是别的应用。
    (let ((frame (eikonal.clim:pane-frame pane))
          (entry (eikonal.view eikonal.clim.view)))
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
;;;
;;; 顶部标签栏去掉之后，窗口高度就是内容高度：这里减掉底下两条（info + minibuffer，
;;; 见 *BOTTOM-BAR-HEIGHT*）。这两条 2026-10-19 从 36 改成 47 —— 26pt 的字行高
;;; 39.648，写在 36 的窗格里会把最下面那行字裁掉；文本区跟着矮一截（1228 → 1206）。
(defparameter *window-scroll-height*
  (- *window-height* (* 2 *bottom-bar-height*) +ai-status-bar-height+))

;;; 右侧编辑区从窗口顶一直伸到底下两条之前：AI 状态栏只属于左边的聊天列，不在编辑区
;;; 头顶，所以编辑区比聊天列里那块对话区多出状态栏那一条的高度。
(defparameter *editor-scroll-height*
  (- *window-height* (* 2 *bottom-bar-height*)))

;;; 左侧聊天面板（见 chat.lisp）：宽固定，高与文本区一样（滚动区 + 输入行两条），
;;; 于是面板与文本编辑并排时上下都对齐。文本区拿剩下的宽 —— **两边都要给具体值**：
;;; 只给一边的话，横向 rack 会把多出来的空间按 +FILL+ 分掉，实测面板拿到了 912 而不是
;;; 指定的 560（文本区被挤到 652）。
;;;
;;; 面板在左，于是文本区那块 rack 要**右移一个面板的宽**——那笔偏移在 WINDOWS.LISP 的
;;; PLACE-WINDOWS 里（这个文件上的布局引擎摆放不一致，文本区的位置是手工摆的，见那里）。
(defparameter *chat-panel-width* (round (* 560 *ui-scale*)))
;;; 输入框给三行高：它是块真文本窗格，写长了会自己滚（见 chat.lisp）。
;;; 2026-10-17 起外面多包了一张 composer 卡片（上下各 8 像素 + 1 像素边框），
;;; 所以这个数要再加上卡片的 18 像素；否则 vrack 只分到 3 行高，卡片底边会被裁掉。
(defparameter *chat-input-height* (+ (* 3 *status-pane-height*)
                                      (round (* 18 *ui-scale*))))
;;; 面板底下那行状态（这一回合跑了多久 / 上一个回合的 token 用量）只占一行，见 chat.lisp。
(defparameter *chat-status-height* *status-pane-height*)
(defparameter *chat-scroll-height*
  ;; 再留出输入卡片那 18 像素：chat rack 实际高度 = 对话区 + status + 输入卡片，
  ;; 不减这一笔时 rack 会顶到窗口底，把 minibuffer 挤到可视区外（启动时看不到）。
  (- *window-scroll-height* *chat-input-height* *chat-status-height*
     (round (* 18 *ui-scale*))))
(defparameter *editor-pane-width* (- *window-width* *chat-panel-width*))

(defun make-scrolled-window (pane)
  "把文本窗格装进它自己的 scroller，返回那个 scroller。

渲染代码（view/fundamental/view.lisp 的 REPLAY-OUTPUT-RECORD）用
`(eikonal.clim:PANE-VIEWPORT-REGION (eikonal.clim:SHEET-PARENT stream))` 找可视区——它假定窗格的父级就是
scroller。分区之后窗格的父级是 rack，viewport 就取错了：于是只有一块窗格画得出来，
而且是哪一块会翻来覆去（量出来两块的位置其实都对）。所以每块文本窗格都自带一个
scroller，父级永远是 viewport。"
  (eikonal.clim:scrolling (:height *editor-scroll-height* :scroll-bar nil) pane))

;;; ---------------------------------------------------------------------------
;;; 通用的外层“视口槽”：宽度可以是 0，child 保持自然宽度并被裁剪
;;; ---------------------------------------------------------------------------
;;;
;;; 为什么需要它：聊天列自己压不到 0 —— 它的孩子有最小宽（实测 403），
;;; CHANGE-SPACE-REQUIREMENTS 的用户宽度在 vrack 上传不到底。整窗帮助/窄窗口
;;; 需要“这一列不占地方、但正文别重排”，于是外面套一层自己可以 0 宽的槽：
;;; 槽按给定宽度排；宽度小于 child 的自然宽时，child 保持自然宽（不重排），
;;; 槽自己 0 宽、靠 region 裁剪。
(defclass clipping-slot-pane (eikonal.clim.internals::single-child-composite-pane
                         eikonal.clim.internals::layout-protocol-mixin
                         eikonal.clim.internals::standard-space-requirement-options-mixin)
  ()
  (:documentation "Clipping slot: can be 0 wide while the child keeps its natural width."))

(defmethod eikonal.clim::compose-space ((pane clipping-slot-pane) &key width height)
  (declare (ignore width height))
  (let ((child (first (eikonal.clim:sheet-children pane))))
    (if child
        (let ((cs (eikonal.clim::compose-space child)))
          ;; **min-width 必须是 0**：MERGE-USER-SPECIFIED-OPTIONS 会把用户宽度
          ;; clamp 在算出来的 min/max 之间；这里若照抄 child 的 min（1600/560），
          ;; 就永远压不到 0。自然宽仍由 child 的 requirement 决定，见 ALLOCATE-SPACE。
          (eikonal.clim::make-space-requirement
           :width (eikonal.clim::space-requirement-width cs)
           :min-width 0
           :max-width eikonal.clim:+fill+
           :height (eikonal.clim::space-requirement-height cs)
           :min-height (eikonal.clim::space-requirement-min-height cs)
           :max-height (eikonal.clim::space-requirement-max-height cs)))
        (call-next-method))))

(defmethod eikonal.clim::allocate-space ((pane clipping-slot-pane) width height)
  (let ((child (first (eikonal.clim:sheet-children pane))))
    (when child
      (let* ((req (eikonal.clim::compose-space child))
             (natural (eikonal.clim::space-requirement-width req)))
        ;; 槽 0 宽：child 保持自然宽、不重排正文（裁剪掉）。
        ;; 槽有宽度：正常 reflow（窄窗口也把正文排到槽宽，而不是切掉一截）。
        (eikonal.clim::resize-sheet child
                                    (if (plusp width) width natural)
                                    height)))))

(declaim (ftype (function (t) t) make-chat-slot))

(eikonal.clim:define-application-frame eikonal (frame:frame-mixin
                                        eikonal.clim:standard-application-frame
                                        base:application)
  ((split-rack :accessor frame-split-rack :initform nil
               :documentation "装着文本窗格分组的 rack；窗口分区命令往里加分组。")
   (first-window-group :accessor frame-first-window-group :initform nil
                       :documentation "第一块窗格的分组，等 frame 建好再挂进 split-rack。")
   ;; Phase F：主编辑区当前窗格临时换成 document surface 时记下原窗格/session/view。
   ;; 默认仍是 line view；见 main-surface.lisp。
   (main-surface-pane :accessor frame-main-surface-pane :initform nil)
   (main-surface-session :accessor frame-main-surface-session :initform nil)
   (main-surface-old-window :accessor frame-main-surface-old-window :initform nil)
   (main-surface-old-command-table :accessor frame-main-surface-old-command-table
                                    :initform nil)
   (main-surface-view :accessor frame-main-surface-view :initform nil)
   (main-surface-auto-p :accessor frame-main-surface-auto-p :initform t
                        :documentation "显示 txt/md 缓冲区时是否默认走 document surface；line view 回退后置 NIL。")
   ;; tree 文档从 surface 回 line view 时显示一份只读源码；再 C-x C-v 回到同一棵树。
   (main-surface-fallback-buffer :accessor frame-main-surface-fallback-buffer
                                  :initform nil)
   (main-surface-tree-document :accessor frame-main-surface-tree-document
                               :initform nil)
   ;; D1：buffer 文档回只读源码视图时，记住原 buffer，C-x C-v 从源码恢复 surface。
   (main-surface-original-buffer :accessor frame-main-surface-original-buffer
                                  :initform nil)
   ;; surface 分窗出的额外窗格；它们共享主 session，回 line view 时一起摘掉。
   ;; T8b-2a：line view 现在是**同一块 surface 换只读 session**，这里记原 session 与状态。
   (main-surface-line-view-p :accessor frame-main-surface-line-view-p :initform nil)
   (main-surface-original-session :accessor frame-main-surface-original-session
                                  :initform nil)
   (main-surface-extra-panes :accessor frame-main-surface-extra-panes
                              :initform nil)
   ;; 左侧聊天面板（见 chat.lisp）：面板正在显示哪个会话，以及它那两个窗格。
   ;; 窗格在 CHAT.LISP 的 MAKE-CHAT-RACK 里建（`chat' 那一项就是它），槽在这里存，
   ;; 逻辑全在 chat.lisp。
   (chat-session :accessor frame-chat-session :initform nil
                 :documentation "聊天面板正在显示的那个会话。")
   ;; 唯一的对话窗格：只读 document surface（T8c-3③ 之后不再有旧自绘窗格）。
   (chat-buffer-scroller :accessor frame-chat-buffer-scroller :initform nil)
   (chat-transcript-surface-pane :accessor frame-chat-transcript-surface-pane
                                 :initform nil)
   (chat-transcript-surface-session :accessor frame-chat-transcript-surface-session
                                     :initform nil)
   (chat-transcript-surface-active-p :accessor frame-chat-transcript-surface-active-p
                                      :initform nil)
   (chat-transcript-surface-old-command-table
    :accessor frame-chat-transcript-surface-old-command-table :initform nil)
   (ai-status-bar :accessor frame-ai-status-bar :initform nil
                  :documentation "窗口顶上那条 AI 状态栏窗格（见 AI-STATUS-BAR.LISP）。")
   (chat-status :accessor frame-chat-status :initform nil
                :documentation "面板底下那行状态：回合计时 / token 用量（见 chat.lisp）。")
   (chat-input :accessor frame-chat-input :initform nil
               :documentation "输入框那块**文本窗格**（不是迷你缓冲，见 chat.lisp）。")
   (chat-input-buffer :accessor frame-chat-input-buffer :initform nil
                      :documentation "输入框自己的缓冲区。它不是一个标签页，也没有对象。")
   ;; 聊天面板按窗口索引的状态：以前是三张全局哈希表，2026-10-19 搬进 frame 槽。
   ;; 窗格自己那些更细的缓存在 CHAT-TRANSCRIPT-BUFFER-PANE / CHAT-STATUS-PANE 的槽里。
   (chat-refresh-queued :accessor frame-chat-refresh-queued :initform nil
                        :documentation "是不是已经排了一次面板重画（合并连发的刷新）。")
   (chat-pane-lock :accessor frame-chat-pane-lock
                   :initform (eikonal.clim.sys:make-lock "eikonal chat panel")
                   :documentation "面板整段重画的那把锁；每窗口一把。")
   (chat-live-reasoning-seen :accessor frame-chat-live-reasoning-seen :initform nil
                             :documentation "上一拍看到的实时思考/回答正文，用来只在变了时重画。")
   ;; 字现在打给谁：为真时 PRESENT-WINDOW 就是输入框那块窗格（见下面的
   ;; FRAME:PRESENT-WINDOW）。于是插入、退格、移动全按平常那套走 —— 输入框是一个真缓冲区。
   (chat-input-active :accessor frame-chat-input-active :initform nil)
   ;; 字现在是不是交给**输出面板**（对话区）。它与 CHAT-INPUT-ACTIVE 是互斥的两个
   ;; 焦点，但**不改变 PRESENT-WINDOW**：面板不是文本窗格，没有缓冲区，也不该让
   ;; frame:present-buffer / 光标可见性这些老代码去猜。按键查哪张表、输入框的光标画
   ;; 不画、面板上那根光标画在哪儿，都看这个开关（见 CHAT.LISP 的
   ;; CHAT-TRANSCRIPT-FOCUS 与 CHAT-TRANSCRIPT-TABLE）。
   (chat-transcript-active :accessor frame-chat-transcript-active :initform nil
                           :documentation "焦点在输出面板上：按键走 chat-surface-table。")
   ;; 当前这一轮补全（见 COMPLETION.LISP）。会话活着时按键查 completion-table，
   ;; 候选框由 VIEW 画在光标下面；NIL 表示没有会话。
   (completion-session :accessor frame-completion-session :initform nil
                       :documentation "正在进行的补全会话，或 NIL（见 COMPLETION.LISP）。")
   ;; 会话变化后要重画的窗格。命令执行期间只记下来，等命令循环把视口挪到光标之后再
   ;; 强制重画一次 —— 否则候选框会按**挪动前**的坐标画一版，滚动/布局再把它挪走，
   ;; 屏幕上就留下两份。
   (completion-repaint-pane :accessor frame-completion-repaint-pane :initform nil
                            :documentation "补全会话变化后待重画的窗格，或 NIL。")
   ;; 右侧编辑区显不显示：NIL 时聊天面板铺满整幅（**开窗默认如此**，见 SET-EDITOR-VISIBLE
   ;; 与 C-x e）。PLACE-WINDOWS 按它摆编辑区，MAKE-CHAT-RACK 按它给聊天面板定宽。
   (editor-visible-p :accessor frame-editor-visible-p :initform nil
                     :documentation "为真时右侧编辑区可见；NIL 时聊天面板铺满整幅。")
   (chat-visible-p :accessor frame-chat-visible-p :initform t
                   :documentation "为真时左侧聊天列可见；NIL 时编辑区铺满整幅（编辑区里按 Escape 关掉它）。")
   (help-full-window-p :accessor frame-help-full-window-p :initform nil
                       :documentation "帮助页临时占满整窗：聊天列不拆树，只在几何上压成 0 宽。")
   ;; 上一次布局用的窗口 (宽 高)：窗口被窗口管理器缩放时按它判断尺寸是否真变了
   ;; （见 WINDOWS.LISP 的 ON-WINDOW-RESIZE）。:MOVED 那类事件很频繁，每次都全量重排会拖慢拖动。
   (window-size :accessor frame-window-size
                :initform (list *window-width* *window-height*)
                :documentation "上一次布局用的窗口 (宽 高)；用来挡住尺寸没变的配置事件。")
   (chat-rack :accessor frame-chat-rack :initform nil
              :documentation "聊天面板那条 vrack（MAKE-CHAT-RACK 建，SET-EDITOR-VISIBLE 调宽）。")
   (chat-slot :accessor frame-chat-slot :initform nil
              :documentation "聊天列外面的视口槽（0 宽时裁剪、child 保持自然宽）。")
   (chat-content-width :accessor frame-chat-content-width :initform nil
                       :documentation "聊天 rack / ai-status 上一次设过的宽度；同宽不重复 CHANGE-SPACE-REQUIREMENTS，减少无谓的缓存失效。")
   (panel-separator :accessor frame-panel-separator :initform nil
                    :documentation "聊天面板与编辑区之间的竖分界线（宽 1 或 0，见 +PANEL-SEPARATOR-WIDTH+）。")
   (chat-info :accessor frame-chat-info :initform nil
              :documentation "底部 info 条左半边（聊天面板信息）。")
   (chat-info-slot :accessor frame-chat-info-slot :initform nil
                   :documentation "chat-info 的 0 宽裁剪槽。")
   (editor-info :accessor frame-editor-info :initform nil
                :documentation "底部 info 条右半边（编辑区目录 + 主模式）。")
   (editor-info-slot :accessor frame-editor-info-slot :initform nil
                     :documentation "editor-info 的 0 宽裁剪槽。")
   (info-separator :accessor frame-info-separator :initform nil
                   :documentation "底部 info 条中间那条竖分界（宽度跟主分界线一致）。")
   (chat-layout-column :accessor frame-chat-layout-column :initform nil
                       :documentation "聊天列视口槽（CHAT-SLOT-PANE）的句柄；拆/接树拆的是它。")
   (chat-layout-main :accessor frame-chat-layout-main :initform nil
                     :documentation "主行（聊天列 | 分界线 | 编辑区）的父 pane 句柄。")
   (chat-layout-info-row :accessor frame-chat-layout-info-row :initform nil
                         :documentation "底部 info 行（左段 | 分界 | 右段）的父 pane 句柄。")
   ;; 最近显示过的缓冲区，最近的在前（SHOW-BUFFER 里挪，见 BUFFER-SWITCH.LISP 的
   ;; NOTE-BUFFER-SHOWN）。`C-x b` 空输入时的默认值就是这里第一个不是当前那个 ——
   ;; Emacs 的 other-buffer 用一张全局 MRU 表，我们这张挂在 frame 上（见 BUFFERS.LISP）。
   ;; T8d：主窗格没有视图之后，「显示过的缓冲区」不能再只从 view 表推导。
   (buffer-order :accessor frame-buffer-order :initform '())
   (buffer-history :accessor frame-buffer-history :initform '()
                   :documentation "最近显示过的缓冲区，最近的在前；C-x b 的默认值看它。")
   ;; 模型正在问人的那个问题（没有就是 NIL）：见 QUESTIONS.LISP。回合线程把它填进来、
   ;; 用 EXECUTE-FRAME-COMMAND 请 frame 线程去问，然后自己等答案。
   (user-question :accessor frame-user-question :initform nil
                  :documentation "模型正在问人的问题（PENDING-QUESTION），没有就是 NIL。")
   ;; 同一个窗口可以同时跑几条会话的回合（切缓冲区再发）。第二条问题不能覆盖第一条，
   ;; 否则第一条的回合线程等到超时；排队，一次只显示/回答队头。
   (user-question-queue :accessor frame-user-question-queue :initform '()
                        :documentation "还没轮到显示的 PENDING-QUESTION 队列（FIFO）。")
   (user-question-lock :initform (eikonal.clim.sys:make-lock "eikonal user questions")
                       :reader frame-user-question-lock
                       :documentation "护 USER-QUESTION / USER-QUESTION-QUEUE 的读写。")
   ;; 模型请求改一块缓冲区（EDITOR_WRITE 工具）的那个待办；见 EDITOR-TOOLS.LISP。
   ;; 回合线程填它、用 EXECUTE-FRAME-COMMAND 请 frame 线程改，然后等 done。
   (editor-edit :accessor frame-editor-edit :initform nil
                :documentation "PENDING-EDITOR-EDIT，或 NIL。"))
  ;; 应用名（窗口标题、窗口管理器里的名字）：默认取 frame 类名 EIKONAL → "Eikonal"，
  ;; 这里显式改成 eikonal。窗口探测脚本（dev/repl）按这个名字找窗口，改这里也要同步。
  (:pretty-name "Eikonal")
  ;; 聊天列顶上那条不再是菜单栏：用户 2026-10-22 要把它换成 AI 状态栏（身份 / 模式 /
  ;; 模型 / 子代理 / 后台任务 / 回合状态，见 AI-STATUS-BAR.LISP）。所以这里是 NIL，
  ;; 不要再给 BUFFER-MENU 之类填菜单。缓冲区切换仍有 C-x b、C-M-N / C-M-W、C-x C-f
  ;; 这些键，不依赖那条菜单。
  (:menu-bar nil)
  ;; 顶部的浏览器式标签栏也去掉了：缓冲区名由底部 info 那条 mode line 承担（Emacs 惯例）。
  ;; 切缓冲区走 C-x b / C-M-N / C-M-W / C-x C-f / C-M-O 这些命令（见 BUFFER-SWITCH.LISP）。
  (:panes
   ;; AI 状态栏（身份 / 模式 / 模型 / 子代理 / 后台 / 回合状态）。它**只属于左边的
   ;; 聊天列**：宽度跟聊天面板一样，编辑区头顶没有这一条，所以编辑区从窗口顶开始。
   (ai-status
    (let* ((visible (frame-editor-visible-p eikonal.clim:*application-frame*))
           (width (if visible *chat-panel-width* *window-width*))
           (pane (eikonal.clim:make-pane 'ai-status-pane
                                         :width width
                                         :min-width width
                                         :max-width width
                                         :height +ai-status-bar-height+)))
      (setf (frame-ai-status-bar eikonal.clim:*application-frame*) pane)
      pane))
   (window
    ;; T8d：主窗格**从创建起就是 document surface**（空 scratch 缓冲区、可编辑
    ;; session），不再有「text-pane + fundamental 视图」这一层。gutter 由 surface
    ;; 自己的页边距代替；滚动仍交给 scroller。
    (let* ((buffer (base::make-empty-standard-buffer))
           (pane (eikonal.clim:make-pane 'document-surface-pane
                                         :name 'stuff
                                         :display-function 'document-surface-display
                                         :width eikonal.clim:+fill+
                                         :height eikonal.clim:+fill+)))
      ;; scratch 缓冲区没有模式；主窗格要能编辑，显式给 text-mode。
      (let ((session (eikonal.base:make-buffer-document-session
                      buffer :mode (eikonal.base:find-mode "text-mode"))))
        (setf (eikonal.editor.base:document-surface-session pane) session))
      (setf (frame:windows eikonal.clim:*application-frame*) (list pane))
      (let ((rack (eikonal.clim:make-pane 'hrack-pane :width *editor-pane-width*))
            (group (eikonal.clim:make-pane 'hrack-pane)))
        ;; 不套 scroller：document surface 自己按滚动偏移画（聊天 surface 也是这么摆的），
        ;; 套一层 scroller 反而让 CLIM 用 viewport 的首选宽 400 去压 surface。
        (eikonal.clim:sheet-adopt-child group pane)
        (eikonal.clim:sheet-adopt-child rack group)
        (setf (frame-split-rack eikonal.clim:*application-frame*) rack)
        rack)))
   ;; 左侧常驻的聊天面板（逻辑见 chat.lisp）：对话区 + 输入框，竖着摞在 MAKE-CHAT-RACK
   ;; 造的那个 rack 里。
   (chat (make-chat-rack eikonal.clim:*application-frame*))
   ;; 面板与编辑区之间的竖分界线。编辑区默认收着，所以开局宽度就是 0；C-x e / Escape
   ;; 打开编辑区时由 SYNC-PANE-WIDTHS 放到 +PANEL-SEPARATOR-WIDTH+。
   (separator
    (let* ((visible (frame-editor-visible-p eikonal.clim:*application-frame*))
           (width (if visible +panel-separator-width+ 0))
           (pane (eikonal.clim:make-pane
                  'eikonal.clim:application-pane
                  :background eikonal.clim:+gray+
                  :width width
                  :min-width width
                  :max-width width
                  ;; 必须给**具体**高度：+FILL+ 放进 VERTICALLY 的顶层会让整帧高度算成
                  ;; 1e18（实测 set-mirror-geometry 直接报 unsigned-byte 44 溢出）。
                  :height *editor-scroll-height*
                  :min-height *editor-scroll-height*
                  :max-height *editor-scroll-height*
                  :display-time nil)))
      (setf (frame-panel-separator eikonal.clim:*application-frame*) pane)
      pane))
   (chat-info
    (let* ((visible (frame-editor-visible-p eikonal.clim:*application-frame*))
           (width (if visible *chat-panel-width* *window-width*))
           (pane (eikonal.clim:make-pane 'info-pane
                                         :width width
                                         :min-width width
                                         :max-width width
                                         :text-margins '(:left 0 :top 0 :right 0 :bottom 0)
                                         :display-function 'display-chat-info)))
      (setf (frame-chat-info eikonal.clim:*application-frame*) pane)
      pane))
   (info-separator
    (let* ((visible (frame-editor-visible-p eikonal.clim:*application-frame*))
           (width (if visible +panel-separator-width+ 0))
           (height (if visible *bottom-bar-height* 0))
           (pane (eikonal.clim:make-pane
                  'eikonal.clim:application-pane
                  :background eikonal.clim:+gray+
                  :width width
                  :min-width width
                  :max-width width
                  :height height
                  :min-height height
                  :max-height height
                  :display-time nil)))
      (setf (frame-info-separator eikonal.clim:*application-frame*) pane)
      pane))
   (editor-info
    (let* ((visible (frame-editor-visible-p eikonal.clim:*application-frame*))
           (width (if visible
                      (- *window-width* *chat-panel-width*
                         +panel-separator-width+)
                      0))
           (height (if visible *bottom-bar-height* 0))
           (pane (eikonal.clim:make-pane 'info-pane
                                         :width width
                                         :min-width width
                                         :max-width width
                                         :height height
                                         :min-height height
                                         :max-height height
                                         :text-margins '(:left 0 :top 0 :right 0 :bottom 0)
                                         :display-function 'display-editor-info)))
      (setf (frame-editor-info eikonal.clim:*application-frame*) pane)
      pane))
   (minibuffer (eikonal.clim:make-pane 'minibuffer-pane :width *window-width*)))
  (:layouts
   (default (eikonal.clim:vertically ()
              ;; 左边一列：AI 状态栏压在聊天面板头上；右边编辑区从窗口顶开始，
              ;; 中间那条竖分界线因此能一直连到窗口上缘。
              (eikonal.clim:horizontally ()
                (make-chat-slot
                 (eikonal.clim:vertically ()
                   ai-status
                   chat))
                separator
                window)
              (eikonal.clim:horizontally ()
                (make-info-slot chat-info :chat)
                info-separator
                (make-info-slot editor-info :editor))
              minibuffer)))
  (:top-level (top:top-level)))

(defun make-chat-slot (column)
  "把聊天列（AI 状态栏 + 聊天面板那一竖列）装进一个可 0 宽裁剪的槽。"
  (let ((slot (eikonal.clim:make-pane 'clipping-slot-pane)))
    (eikonal.clim:sheet-adopt-child slot column)
    (setf (frame-chat-slot eikonal.clim:*application-frame*) slot)
    slot))

(defun make-info-slot (pane which)
  "把一段 info 行（chat-info / editor-info）装进可 0 宽裁剪的槽。"
  (let ((slot (eikonal.clim:make-pane 'clipping-slot-pane)))
    (eikonal.clim:sheet-adopt-child slot pane)
    (ecase which
      (:chat (setf (frame-chat-info-slot eikonal.clim:*application-frame*) slot))
      (:editor (setf (frame-editor-info-slot eikonal.clim:*application-frame*) slot)))
    slot))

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

(defmethod eikonal.clim:adopt-frame :after (frame-manager (frame eikonal))
  (declare (ignore frame-manager))
  ;; 记成「最近接管的窗口」：模型向人提问时（见 QUESTIONS.LISP）按会话找不到窗口就回落
  ;; 到它。
  (note-chat-frame frame)
  ;; T8d：主窗格是 document surface，**不是输出流**。帧的标准输出要单独有一块真的
  ;; 流窗格（提示/消息的输出目标），否则 CLIM 会拿 surface 当输出窗格去录/重放，
  ;; 在 (SETF GRAPHICS-STATE) 上撞 NIL。这块窗格不挂进布局，只做输出目标。
  (unless (eikonal.clim:frame-standard-output frame)
    (setf (eikonal.clim:frame-standard-output frame)
          (eikonal.clim:make-pane 'eikonal.clim:application-pane
                                  :width 1 :height 1)))
  ;; **先把宽度要求按初始状态对齐**（编辑区默认收着）：不然 split rack 还带着
  ;; MAKE-PANE 时给的 *EDITOR-PANE-WIDTH* / 孩子最小宽，布局会把它撑到 309 宽放在
  ;; 窗口右缘外，整棵树的最小宽也跟着变大（帮助整窗时尤其明显）。
  (sync-pane-widths frame *window-width*)
  ;; 按**目标**尺寸排一次，再手工摆一次（见 WINDOWS.LISP 的 PLACE-WINDOWS：
  ;; 这个 frame 上的布局引擎摆放不一致，不能只靠它）。
  (eikonal.clim:layout-frame frame *window-width* *window-height*)
  (layout-after-change frame)
  ;; 初始化文件里可能已经 (load-theme ...)；EIKONAL_THEME 也要在开窗前读。把当前主题
  ;; 落到刚布好的窗格上，深色主题从第一帧起就是深底。
  (ignore-errors (apply-theme-to-frame frame))
  (let ((pane (ignore-errors (eikonal.clim:find-pane-named frame 'stuff))))
    (when (and (typep pane 'document-surface-pane)
               (not (frame-main-surface-pane frame)))
      (setf (frame-main-surface-pane frame) pane
            (frame-main-surface-session frame)
            (document-surface-session pane))))
  (let* ((pane (eikonal.clim:find-pane-named frame 'stuff))
         (clim-view (and pane (eikonal.clim:stream-default-view pane)))
         (entry (and clim-view
                     (typep clim-view 'eikonal.clim.view)
                     (eikonal.view clim-view))))
    ;; ATTACH-VIEW 挂上窗格时已经登记过这个 view 了。这里再推一次的话，同一个 view
    ;; 会在 (BASE:VIEWS FRAME) 里出现两次，于是 frame:windows 把同一个窗格数两次
    ;; （刚开一个 frame 就报「两块窗格」，窗口分区因此立刻以为已经分过区）。
    (when (and entry (not (member entry (base:views frame) :test #'eq)))
      (push entry (base:views frame)))))

(defun caret-shown-p (pane)
  "PANE 上该不该画光标：**字打给谁就画在谁那儿**（谁收字由 PRESENT-WINDOW 说了算，
见上面那条方法）。

光标是「字会打到这里」的那个记号，而一个缓冲区的 point 属于缓冲区，凡是显示它的窗格
都会照着它画一个。这对编辑区的分窗是对的（同一个缓冲区、同一个位置），对聊天输入框
就不对了 —— 它是一块真文本窗格，自己的 point 会亮起第二个光标，而编辑区那个还在，
两个光标同时亮着，看不出字到底会打到哪里（实测就是这样，用户也报了「两个窗口都有
光标」）。所以只留当前窗格那一块：分区出来的其它窗格是**被动视图**（这棵树里
PRESENT-WINDOW 认的是第一块，切标签也只换它），它们本来就不收字。

**焦点在输出面板上时，文本窗格一个光标也不画**：面板自己那根光标由 CHAT.LISP 画
（见 CHAT-TRANSCRIPT-BUFFER-DRAW-CARET）。输入框/编辑区这时只是「上一次的焦点」，再亮一个
块光标就等于说「字还会打到这里」，与面板上那根冲突。"
  (let ((frame (eikonal.clim:pane-frame pane)))
    (or (not (typep frame 'eikonal))
        ;; surface 自己画光标（DOCUMENT-SURFACE-DISPLAY）；这里只要回答「这块窗格现在
        ;; 该不该有光标」，surface 与文本窗格同一套焦点规则。
        (and (not (frame-chat-transcript-active frame))
             (eq pane (frame:present-window frame))))))

(defun editor-window (frame)
  "编辑器那一块当前窗格。

**与 PRESENT-WINDOW 分开**：字交给聊天输入框之后，PRESENT-WINDOW 指的是输入框（打字要
打到那儿），而「当前页面」「当前标签页」「往哪块分区」说的都是**编辑区** —— 它们都该看
这个。窗口分区出来的多块窗格里，「当前那一块」这棵树原本认的就是第一块（见 BUFFER-SWITCH.LISP
的 FRAME:PRESENT-BUFFER 那段说明）。"
  (first (frame:windows frame)))

(defun window-column-widths (width chat-visible editor-visible &optional help-full)
  "窗口宽 WIDTH 时，左聊天列 / 中分界线 / 右编辑区各应占多宽。

**纯函数，三个调用方共用**：SYNC-PANE-WIDTHS 按它设 space requirement，
PLACE-WINDOWS 按它摆 region，PRESENT-WINDOW 按它判断编辑区是不是**真的**还有地方。
以前三处各算一遍，窗口缩到 500 时 `(- width 560 1)` 是 -61，直接传给 CLIM，最后得到
「聊天列仍 560 宽、编辑区从 x=561 起伸出窗口」的怪状态。

宽度先夹到 >= 0；编辑区藏起来时聊天列整幅，聊天列藏起来时编辑区整幅。"
  (let* ((separator (if (and chat-visible editor-visible (not help-full))
                        +panel-separator-width+
                        0))
         (chat (cond ((or (not chat-visible) help-full) 0)
                     ((not editor-visible) width)
                     (t (min *chat-panel-width*
                             (max 0 (- width separator))))))
         (editor (if editor-visible
                     (max 0 (- width chat separator))
                     0)))
    (values chat separator editor)))

(defun editor-area-visible-p (frame)
  "编辑区这一侧**真的**还有宽度可分吗（EDITOR-VISIBLE-P 只是“想显示”）。

窗口窄到编辑区只剩 0 宽时，焦点必须落回聊天输入框：否则字会打进一块看不见的窗格，
屏幕上什么也不动。窗口拉宽之后这里自然又为真，编辑区不用重新开关。"
  (let* ((sheet (eikonal.clim:frame-top-level-sheet frame))
         (width (if (and sheet (eikonal.clim:sheet-grafted-p sheet))
                    (round (eikonal.clim:bounding-rectangle-width sheet))
                    *window-width*)))
    (multiple-value-bind (chat separator editor)
        (window-column-widths width
                              (frame-chat-visible-p frame)
                              (frame-editor-visible-p frame)
                              (frame-help-full-window-p frame))
      (declare (ignore chat separator))
      (plusp editor))))

(defmethod frame:present-window ((frame eikonal))
  "当前窗格：字现在打给谁就是谁。

平时是第一块编辑窗格（ESCLADOS 的老行为）；**人把字交给聊天输入框之后**就是那块输入
窗格（见 chat.lisp 的 CHAT-INPUT-FOCUS）—— 这一跳就是「直接输入」的全部机关：编辑器
的命令都作用于当前窗格，于是插入、退格、移动、多行一条都不用为输入框另写。

**为什么不用 CLIM 的键盘焦点**（set-keyboard-focus / sheet-with-keyboard-focus）：
这棵树里按键事件是**整个 frame 共享**的一条队列，读它的是命令循环
（`READ-GESTURE`，见 chat.lisp 文件头），事件根本到不了窗格的 HANDLE-EVENT。所以
「谁收字」这件事只能由这里这个变量说了算。

**编辑区藏起来时**（EDITOR-VISIBLE-P 为 NIL，开窗默认，见 WINDOWS.LISP 的 SET-EDITOR-VISIBLE）
字没有别处可去：直接给聊天输入框 —— 否则会打进那块看不见的编辑区，屏幕上什么也不动。
**编辑区被窗口宽度挤成 0 宽时同理**（EDITOR-AREA-VISIBLE-P 为 NIL）。

**焦点在输出面板上不在这里体现**：面板没有缓冲区，PRESENT-WINDOW 仍指输入框/编辑区，
面板自己的焦点是 FRAME-CHAT-TRANSCRIPT-ACTIVE（见上面的槽与 CHAT.LISP）。"
  (cond ((not (frame-chat-visible-p frame))
         (editor-window frame))
        ((and (frame-chat-input-active frame) (frame-chat-input frame))
         (frame-chat-input frame))
        ((and (not (frame-editor-visible-p frame)) (frame-chat-input frame))
         (frame-chat-input frame))
        ;; **编辑区“想显示”但宽度是 0**（窗口比聊天列还窄）：不能把字送进看不见的
        ;; 窗格。焦点先落回输入框；窗口拉宽后 EDITOR-AREA-VISIBLE-P 自然恢复，字又
        ;; 回到编辑区（见 WINDOW-COLUMN-WIDTHS）。
        ((and (frame-editor-visible-p frame)
              (not (editor-area-visible-p frame))
              (frame-chat-input frame))
         (frame-chat-input frame))
        (t (editor-window frame))))

(defmethod frame:windows ((frame eikonal))
  ;; (BASE:VIEWS FRAME) 装的是语法 view（ADOPT-FRAME 就是 push 它的），而
  ;; BASE:WINDOW 只对 eikonal 的 clim-view 有方法：直接调会在语法 view 上抛
  ;; NO-APPLICABLE-METHOD，于是「走命令」这条路上的重画整个挂掉（点标签、开新
  ;; 缓冲区都要走它）。没有窗口的 view 跳过就是。
  ;;
  ;; **输入框那块窗格要排掉**：它是块文本窗格、也确实挂着视图，但它是面板的一部分，
  ;; 不是一块编辑窗口 —— 留在里面的话 C-M-1 / C-M-2 会去关它、分它。
  (remove-duplicates
   (append
    ;; 主窗格现在没有视图（surface），光靠 view 表会把它漏掉。
    (let ((main (frame-main-surface-pane frame)))
      (if main (list main) '()))
    (loop for view in (base:views frame)
          for window = (ignore-errors (base:window view))
          unless (or (null window)
                     (eq window (frame-chat-input frame))
                     (eq window (frame-chat-transcript-surface-pane frame)))
            collect window)
    (frame-main-surface-extra-panes frame))
   :test #'eq))

(defmethod frame:buffers ((frame eikonal))
  ;; :FROM-END T 保留**第一次**出现，标签顺序因此是稳定的——默认保留最后一次，
  ;; 于是每切一次缓冲区，那个标签就跳到最前面（浏览器不这样）。
  ;;
  ;; **输入框那块要排掉**：它是面板的一部分（挂视图时 ATTACH-VIEW 会把它推进
  ;; BASE:VIEWS，而那张表就是标签表），不是标签页、没有对象、也不该被存盘。
  (remove-duplicates
   (append (remove-if (lambda (buffer)
                        (eq buffer (frame-chat-input-buffer frame)))
                      (frame-buffer-order frame))
           (loop for view in (base:views frame)
                 for analyzer = (base:analyzer view)
                 for buffer = (base:buffer analyzer)
                 unless (eq buffer (frame-chat-input-buffer frame))
                   collect buffer))
   :test #'eq :from-end t))

(defun editor-buffer-description (buffer frame)
  "One open buffer as the editor bridge describes it (see EIKONAL.CHAT)."
  (let ((path (ignore-errors (buf:filepath buffer))))
    (list :name (ignore-errors (utils:name buffer))
          :path (and path (namestring path))
          :modified (ignore-errors (base:buffer-modified-p buffer))
          :format (ignore-errors (base:buffer-file-format buffer))
          :current (eq buffer (editor-page-buffer frame)))))

(defun editor-buffer-by-designator (designator frame)
  "The open buffer named DESIGNATOR (name first, then file path), or NIL."
  (let ((buffers (remove (frame-chat-input-buffer frame) (frame:buffers frame))))
    (or (find designator buffers
              :key (lambda (buffer) (ignore-errors (utils:name buffer)))
              :test #'equal)
        (find (namestring (uiop:ensure-pathname designator))
              buffers
              :key (lambda (buffer)
                     (let ((path (ignore-errors (buf:filepath buffer))))
                       (and path (namestring path))))
              :test #'equal))))

(defun editor-bridge-for-frame (frame)
  "Build the read-only bridge the chat backend exposes to the model.

Only reads: see EIKONAL.CHAT's EDITOR-BRIDGE.  TEXT is BUFFER-AI-TEXT, so an
object-bearing buffer is shown as its runnable document form rather than the
printed `#<FORMULA …>`.
"
  (eikonal.chat:make-editor-bridge
   :list-buffers (lambda ()
                   (mapcar (lambda (buffer)
                             (editor-buffer-description buffer frame))
                           (remove (frame-chat-input-buffer frame)
                                   (frame:buffers frame))))
   :read-buffer (lambda (designator)
                  (let ((buffer (editor-buffer-by-designator designator frame)))
                    (when buffer
                      (append (editor-buffer-description buffer frame)
                              (list :text (buffer-ai-text buffer))))))
   :current-buffer (lambda ()
                     (let ((buffer (editor-page-buffer frame)))
                       (when buffer
                         (append (editor-buffer-description buffer frame)
                                 (list :text (buffer-ai-text buffer))))))
   :replace-text (lambda (designator old new)
                   (editor-replace-text-in-frame designator old new))))

(defun run-package-startup ()
  "跑包系统的启动钩子（`PACKAGE-STARTUP`）；没有包系统就什么都不做，返回 T。

FIND-SYMBOL 的第二个参数是**包指示符**：包不存在时它会直接报 PACKAGE-DOES-NOT-EXIST，
而不是答 NIL。核心编辑器本来就不加载包系统（见 DEV/CHECK-STRUCTURE.LISP），所以先
FIND-PACKAGE 兜住 —— 否则启动第一下就崩（用户 2026-10-26 报
「The name "EIKONAL.PACKAGE" does not designate any package」）。"
  (let* ((package (find-package "EIKONAL.PACKAGE"))
         (startup (and package (find-symbol "PACKAGE-STARTUP" package))))
    (when (and startup (fboundp startup))
      (handler-case (funcall startup)
        (error (condition)
          (warn "包启动初始化失败：~a" condition))))
    t))

(defun eikonal (&key new-process (process-name "Eikonal"))
  ;; 用户初始化文件（~/.eikonal.d/config.lisp，像 .emacs）：在造 frame 之前读，配置才来得及生效。
  ;; 里面可以设凭据、改键表等；出错只报告不挡启动（见 init-file.lisp）。
  (load-init-file)
  ;; 初始化文件可以自己 (load-theme ...)；EIKONAL_THEME 是启动时的环境入口，放在
  ;; init-file 之后读，环境变量因此能盖过配置文件里的默认主题。
  (load-configured-theme)
  ;; 包系统只在 EIKONAL_PACKAGES=1 等按需场景下存在。它自己决定 selected/all/none，
  ;; 单个包加载失败只 warn，不挡编辑器启动。
  (run-package-startup)
  ;; 把上次的会话接回来（见 code/chat/store.lisp）。放在这儿的理由：初始化文件已经读完，
  ;; dsh 后端也已经被 run.lisp 加载并登记好了 —— 这时 DEFAULT-CHAT-BACKEND 才是 harness，恢复
  ;; 出来的会话才接得上真后端。文件不在/读不动都当没有，不挡启动。
  (eikonal.chat:chat-store-load)
  ;; 日常保存按会话分文件；旧版单文件只在退出时镜像一次（见 CHAT:SHUTDOWN-CHAT）。
  (setf eikonal.chat::*chat-store-write-legacy-p* nil)
  ;; 上次退出时窗口在屏幕上的位置（见 window-position.lisp）：分两道摆。先交给 frame 的
  ;; 几何槽 `:LEFT` / `:TOP`，让窗口**显示时就靠近**目标位置；再由窗口位置那一层在窗口
  ;; 显示出来后精确摆一次。只走几何槽会被窗口管理器按标题栏加一道偏移，每重启一次就往下漂
  ;; 一点；只等显示出来再摆则窗口会先从窗口管理器的默认位置跳过去。两道都做，起点近、
  ;; 终点准。没有上次的位置（第一次开、或文件读不回来）就什么都不做，照旧由窗口管理器摆。
  (let ((position (read-window-position)))
    (restore-window-position-at-startup position)
    (let ((frame (if position
                     (eikonal.clim:make-application-frame 'eikonal
                                                          :left (first position)
                                                          :top (second position))
                     (eikonal.clim:make-application-frame 'eikonal))))
      ;; 让模型能读到/改**没落盘**的缓冲区。多窗口时按会话找 frame，全局那只作回落。
      (let ((bridge (editor-bridge-for-frame frame)))
        (setf eikonal.chat:*editor-bridge* bridge)
        (note-editor-bridge frame bridge)
        (install-editor-bridge-selector))
      (flet ((run ()
               ;; 退出前给聊天后端一次整体收尾的机会（dsh 在这里拆掉它装过的树、删掉临时
               ;; 文件）；放 UNWIND-PROTECT 里，窗口异常关掉也不会漏。核心只依赖
               ;; EIKONAL.CHAT 的协议，具体后端注册在那边。窗口位置也在这时兜底写一次：
               ;; 拖动时按秒节流，最后一下可能还没落盘（见 FLUSH-WINDOW-POSITION）。
               (unwind-protect (eikonal.clim:run-frame-top-level frame)
                 (flush-window-position)
                 (eikonal.chat:shutdown-chat))))
        (if new-process
            (eikonal.clim.sys:make-process #'run :name process-name)
            (run))))))

(defmethod eikonal.clim:frame-standard-input ((frame eikonal))
  (eikonal.clim:find-pane-named frame 'minibuffer))

(defmethod eikonal.clim:redisplay-frame-panes :after ((frame eikonal) &key force-p)
  (declare (ignore force-p))
  ;; 用传进来的 FRAME，**不读 `*APPLICATION-FRAME*`**：这条路也会从没有那个绑定的地方
  ;; 被调到（脚本、或者直接从窗格的事件处理里推一次重画）—— 那时查出来的是 NIL 窗格，
  ;; 而 UPDATE-VIEW 对 NIL 没有方法，那个错误会把整次重画打断（实测：合成一次「点输入框」
  ;; 就崩在这里）。frame 自己就知道它的窗格。
  (let ((pane (eikonal.clim:find-pane-named frame 'stuff)))
    (when pane
      (let ((clim-view (eikonal.clim:stream-default-view pane)))
        (when (typep clim-view 'eikonal.clim.view)
          (update-view pane clim-view)))))
  ;; 聊天输入框那块窗格也要跟着每一次命令走一遍同一条路：文本窗格都是
  ;; `:DISPLAY-TIME NIL`，REDISPLAY-FRAME-PANES 不碰它们，而 UPDATE-VIEW 才是把缓冲区
  ;; 并进分析器再重放输出记录的那一步 —— 少了它，打进去的字在屏幕上一个都不出现
  ;; （实测：合成按键打完，缓冲区里有、输入框里看不见）。
  (let ((input (frame-chat-input frame)))
    (when (and input (eikonal.clim:sheet-grafted-p input))
      (ignore-errors
        (let ((clim-view (eikonal.clim:stream-default-view input)))
          (when (typep clim-view 'eikonal.clim.view)
            (update-view input clim-view)))))))
  ;; 缓冲区面板的 UPDATE-VIEW 不放在这里：它是整块长文本，每次按键/光标移动都
  ;; 重新分析会把编辑区拖卡。只在聊天内容真的变了时由 CHAT-COMMANDS 显式调用
  ;; REFRESH-CHAT-BUFFER-PANE。

(defmethod eikonal.clim:redisplay-frame-panes :around ((frame eikonal) &key force-p)
  (declare (ignore force-p))
  ;; 重画期间不记撤销：这里跑的是分析器与扩展（重新着色、重算布局），改的是**派生**
  ;; 状态，不是用户的编辑。富文本扩展就会在这条路上重新铺装饰（见 RICH-TEXT.LISP），
  ;; 记进历史的话，一次 C-_ 会撤出一堆用户根本没做过的「编辑」。
  (base:with-undo-suppressed
    (call-next-method)))

(defmethod eikonal.clim:execute-frame-command :around ((frame eikonal) command)
  ;; 命令边界就是撤销的分组边界（见 CODE/BASE/UNDO.LISP）：命令期间记，结束时封口。
  ;; 连续打字的普通字符不封口 —— 于是打一个词再 C-_ 撤的是整个词。命令报错也要封口
  ;; （UNWIND-PROTECT）：报错前已经改掉的那部分照样得是一条能撤销的历史。
  (let ((base:*undo-recording*      t)
        (base:*undo-touched-buffers* '())
        (base:*undo-direction*      :undo)
        ;; 模式生命周期（MODE-ENTER/LEAVE、状态创建）出错时报到迷你缓冲，别只落在
        ;; stderr —— 见 BASE:*MODE-ERROR-REPORTER*。
        (base:*mode-error-reporter*
          (lambda (control &rest arguments)
            (apply #'mini:display-message control arguments))))
    (unless (undo-amalgamating-command-p command)
      ;; 打字攒着那一组要在命令**执行之前**封口：不然这条命令自己的编辑会先并进
      ;; 「上一段打字」，再在末尾连它一起封成一组 —— 实测「打 ab、回车、再打 cd」，
      ;; 第二次 C-_ 会把 ab 也撤掉。
      (let ((buffer (ignore-errors (current-buffer))))
        (when buffer (base:seal-undo-group buffer))))
    (unwind-protect
         (handler-case
             (progn
               ;; 命令里的 document 编辑并进一个事务（一次通知、一个 document 撤销
               ;; 条目）；出错不回滚，交给 Cluffer 的 undo（与旧行为一致）。
               (labels ((run-command () (call-next-method)))
                 (let ((buffer (ignore-errors (current-buffer))))
                   (cond
                     ((null buffer) (run-command))
                     ;; 撤销/重做自己重放编辑，不能再包事务（否则反向编辑会被记进
                     ;; 新事务）。
                     ((member (first command) '(undo redo com-undo com-redo))
                      (run-command))
                     (t
                      (let ((base:*document-command-context-p* t))
                        (eikonal.document:call-with-document-command-transaction
                         buffer #'run-command
                         :amalgamate (undo-amalgamating-command-p command)
                         :commit-on-error t))))))
               ;; 这里大概是错的：可能所有窗口都该照顾到，不只是当前那个。
               ;; CURRENT-WINDOW 在布局早期、或者窗格树正在重排时可能是 NIL（同文件别处也为它
               ;; 设过防），而 MOVE-VIEWPORT-TO-CURSOR 对 NIL 没有方法 —— 那个错误不在下面
               ;; handler-case 捕获的类型里，会逃出命令循环把窗口冻住。
               (let ((pane (frame:current-window)))
                 (when pane (move-viewport-to-cursor pane))))
           ((or eikonal.cluffer:cluffer-error
                eikonal.text.editing:editing-condition
                base:eikonal.error)
                (condition)
             (mini:display-message "~a" condition)))
      ;; 每条命令之后给扩展一个观察点；钩子出错不能把命令循环带崩。
      (let ((name (first command)))
        ;; kill ring 的「连续 kill 才接上」靠这一条：命令执行时读到的
        ;; *LAST-COMMAND* 还是上一条，执行完才换成这一条（见 KILL-RING.LISP）。
        (setf base:*last-command* name)
        ;; C-M-w（APPEND-NEXT-KILL）只对紧接着的**下一条**命令有效；那条命令不是
        ;; kill 就把旗子放掉。COM-APPEND-NEXT-KILL 自己刚立起旗子，不能在这里清。
        (unless (or (eikonal.editor.base::kill-command-p name)
                    (eq name 'eikonal.editor.base::com-append-next-kill))
          (setf base:*kill-ring-append-next* nil))
        (ignore-errors
          (base:run-hook base:after-command-hook name frame)))
      (unless (undo-amalgamating-command-p command)
        (dolist (buffer base:*undo-touched-buffers*)
          (base:seal-undo-group buffer))))))

(defmethod frame:find-applicable-command-table ((frame eikonal))
  ;; 按键查哪张表，由**当前窗格上那个视图**说了算，而视图是照缓冲区的模式给的
  ;; （见 MAKE-VIEW-FOR-BUFFER；表在 fundamental 的 COMMAND-TABLE 里解出来）。
  ;; 于是「人待在聊天输入框里就查聊天那张表」这件事不用在这里判 —— 输入框那块缓冲区
  ;; 带 CHAT-INPUT-MODE，而当前窗格换到输入框时这一问自然就换了答案（见 PRESENT-WINDOW）。
  ;; 这条方法**每轮命令循环都会被调一次**（esclados 顶层把
  ;; `(command-table frame:applicable-command-table)` 写在循环体里）。
  ;;
  ;; **输出面板是例外**：它不是文本窗格、没有视图，也不改 PRESENT-WINDOW（那里仍
  ;; 指向输入框/编辑区，frame:present-buffer 与光标可见性照旧），所以焦点在面板上时
  ;; 直接查它自己的那张表。表在 CHAT.LISP 里定义（比本文件后加载），因此按名字找，
  ;; 找不到就落回原来的答案 —— 启动早期那一轮不能因为表还没建就报错。
  (let ((session (frame-completion-session frame)))
    (cond
      ;; 补全会话活着：按键先归 completion-table。它继承 fundamental-table，所以打字、
      ;; 退格照旧；RET/TAB/C-n/C-p/ESC 被会话命令盖掉。
      ((and session
            (eq (frame:present-window frame)
                (base:completion-session-pane session)))
       (or (ignore-errors (eikonal.clim:find-command-table 'completion-table))
           (let* ((pane (frame:present-window frame))
                  (eikonal.clim.view (eikonal.clim:stream-default-view pane))
                  (eikonal.view (eikonal.view eikonal.clim.view)))
             (command-table eikonal.view))))
      ;; 帮助占满窗口时，按键必须回到帮助页自己的表；surface 激活标记是常驻的
      ;; （它表示主聊天面板用 surface，不表示焦点现在在聊天上）。
      ((frame-help-full-window-p frame)
       ;; 帮助页现在显示在主 surface 里（没有视图）：OLD view 路径给不出表时，按 session
       ;; 的模式取 —— 这一条**必须返回非 NIL**，否则 cond 会在这一支返回 NIL，整张表没了
       ;; （q 就完全没人处理）。
       (or (let* ((pane (ignore-errors (editor-window frame)))
                  (view (and pane (ignore-errors
                                    (eikonal.clim:stream-default-view pane)))))
             (and view
                  (ignore-errors (command-table (eikonal.view view)))))
           (let* ((pane (eikonal.editor.base::main-surface-current-pane frame))
                  (session (and pane (eikonal.editor.base:document-surface-session pane)))
                  (mode (and session (eikonal.base:session-mode session))))
             (and mode (eikonal.base:mode-command-table mode)))
           (eikonal.clim:find-command-table
            'eikonal.editor.base::document-surface-table)))
      ;; 帮助整幅时**帮助页优先于聊天输入框**：q / RET / 链接绑在 help-mode 的表上，
      ;; 焦点还记在输入框时（help 保留了原焦点）不能让输入框把 q 当普通输入吃掉。
      ((and (frame-help-full-window-p frame)
            (eikonal.editor.base::main-surface-current-pane frame)
            (let* ((pane (eikonal.editor.base::main-surface-current-pane frame))
                   (session (eikonal.editor.base:document-surface-session pane))
                   (mode (and session (eikonal.base:session-mode session))))
              (and mode (eikonal.base:mode-command-table mode))))
       (let* ((pane (eikonal.editor.base::main-surface-current-pane frame))
              (session (eikonal.editor.base:document-surface-session pane))
              (mode (eikonal.base:session-mode session)))
         (eikonal.base:mode-command-table mode)))
      ((and (frame-chat-transcript-surface-active-p frame)
            (frame-chat-transcript-active frame))
       (or (ignore-errors
            (eikonal.clim:find-command-table 'chat-surface-table))
           (let ((pane (frame:present-window frame)))
             (command-table
              (eikonal.view (eikonal.clim:stream-default-view pane))))))
      ;; 字交给聊天输入框（T8b-2c：它是 document surface）：按键查输入框自己的表。
      ((and (frame-chat-input frame)
            (or (frame-chat-input-active frame)
                (eq (frame:present-window frame) (frame-chat-input frame))))
       (or (ignore-errors
             (eikonal.clim:find-command-table 'chat-input-table))
           (eikonal.clim:frame-command-table frame)))
      ;; 主窗格已经是 document surface（T8b-2a）：按键表按**这块窗格的 session** 选，
      ;; 不再去问它背后那块早已不在 scroller 里的 text-pane 的视图。
      ((and (eikonal.editor.base::main-surface-current-pane frame)
            (eikonal.editor.base:document-surface-session
             (eikonal.editor.base::main-surface-current-pane frame)))
       ;; surface 的 session 也有**模式**：帮助页要查 help-mode 那张表（q/链接/RET），
       ;; 不能一律用可编辑表，否则 q 会被当成普通输入。
       (or (ignore-errors
             (eikonal.editor.base::document-editor-command-table-override frame))
           (let* ((pane (eikonal.editor.base::main-surface-current-pane frame))
                  (session (eikonal.editor.base:document-surface-session pane))
                  (mode (and session (eikonal.base:session-mode session))))
             (or (and mode (eikonal.base:mode-command-table mode))
                 (if (eikonal.editor.base:document-surface-editable-p pane)
                     (eikonal.clim:find-command-table
                      'eikonal.editor.base::main-document-surface-table)
                     (eikonal.clim:find-command-table
                      'eikonal.editor.base::document-surface-table))))))
      ((frame-chat-transcript-active frame)
       ;; 焦点在输出面板上、但没有 surface（理论上不再发生）：退回当前窗格的表，
       ;; 至少不会把按键交给一张已经不存在的命令表。
       (let ((pane (frame:present-window frame)))
         (command-table
          (eikonal.view (eikonal.clim:stream-default-view pane)))))
      (t
       ;; 兜底：窗格没有 eikonal 视图（document surface 就是）时用 frame 自己的表，
       ;; 不要在这里报 NO-APPLICABLE-METHOD 把命令循环打断。
       (or (ignore-errors
             (let* ((pane (frame:present-window frame))
                    (eikonal.clim.view (eikonal.clim:stream-default-view pane))
                    (eikonal.view (eikonal.view eikonal.clim.view)))
               (command-table eikonal.view)))
           (eikonal.clim:frame-command-table frame))))))

;;; 文本窗格四周那圈 1 像素黑框，是 CLIM 的 presentation 高亮，不是重画留下的。
;;;
;;; 指针在窗格上时，CLIM 会挑出指针下最内层的 presentation 并高亮它。文本区没有被
;;; PRESENT 过的东西，挑中的就是它给「没有 presentation 的地方」准备的那个
;;; BLANK-AREA，它的区域正是整块可视文本区。CLIM 的 SET-HIGHLIGHTED-PRESENTATION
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
