;;; 2026-11-02 LF1：本文件保留常量、info/minibuffer、pane 类、frame 定义与槽构造；
;;; 事件/几何见 GUI-EVENTS.LISP，frame 协议见 GUI-FRAME.LISP，
;;; 启动/命令执行/重画见 GUI-COMMANDS.LISP。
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
   ;; Bottom bars are exactly one line.  The CLIM default is :WRAP; when the
   ;; editor opens the chat half narrows, and a long model/path line used to
   ;; wrap into a second line.  The pane kept its fixed height, so the wrapped
   ;; line was clipped below the viewport and the status looked empty (user
   ;; 2026-11-23).  Never wrap: fit/truncate the text instead.
   :end-of-line-action :allow
   :end-of-page-action :allow
   :incremental-redisplay t))

(defun buffer-object (buffer)
  "BUFFER 这个标签页对应的对象：它的 filepath 是个目录就是目录对象，是个文件就是文件
对象；没有 filepath 的临时缓冲区给 NIL。

聊天面板按这个对象决定挂哪条对话（见 chat.lisp），模式行也拿它的名字显示当前对象。"
  (let ((path (and buffer (with-noted-errors () (buffer-filepath buffer)))))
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
  (let ((path (and buffer (with-noted-errors () (buffer-filepath buffer)))))
    (if path
        (display-directory-name path)
        (utils:name buffer))))

(defun buffer-mode-label (buffer fallback)
  "当前缓冲区的主模式名；没有主模式时退回视图名（FALLBACK）。"
  (let ((mode (with-noted-errors () (base:buffer-mode buffer))))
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
     ;; 这一段也必须按**实际看得见的宽度**截，不能只靠 info-pane 不折行 —— 长模型名
     ;; 被裁在右沿会直接看不见，截出省略号至少让人知道后面还有。
     (let* ((text (chat-header-model-name (frame-chat-session frame)))
            (page (with-noted-errors ()
                    (chat-visible-line-width
                     pane (eikonal.clim.extensions:stream-line-width pane))))
            (space (or (with-noted-errors ()
                         (eikonal.clim:stream-character-width pane #\Space))
                       0))
            (room (and page space (- page space)))
            (text (if (and text room (plusp room))
                      (chat-fit-text pane text room)
                      text)))
       (format pane " ~@[~a~]" text)))
    (t
     (format pane "~a"
             (chat-directory-and-model-line pane (frame-chat-session frame))))))

(defun editor-info-text-width (pane text)
  "TEXT 在 PANE 的 info 字号下有多宽；量不到按等宽估算。"
  (or (with-noted-errors () (eikonal.clim:stream-string-width pane text))
      (* (length text) (round (* 0.5 *font-size*)))))

(defun editor-info-visible-width (pane)
  "编辑 info 这一行**实际看得见**的宽度：窗格页宽与「窗口右缘 - 窗格左沿」取小。

`STREAM-LINE-WIDTH` 在 ESC 反复开/收聊天列后可能还留着上一次布局的宽度；只按它右对齐，
缓冲区名会被推到窗口外面，看起来就是「*scratch* 没了」。这里再拿顶层 sheet 截一刀。
"
  (let* ((page (with-noted-errors () (eikonal.clim.extensions:stream-line-width pane)))
         (frame (with-noted-errors () (eikonal.clim:pane-frame pane)))
         (top (and frame (with-noted-errors ()
                          (eikonal.clim:frame-top-level-sheet frame))))
         (x (with-noted-errors ()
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
         (space (or (with-noted-errors () (eikonal.clim:stream-character-width pane #\Space))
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

(defun editor-info-labels (frame)
  "底部 info 右半段的 (values LEFT RIGHT)；没有可显示的就给 NIL。

tree 文档不是 BASE:BUFFER：身份在 document + session 上（路径 / 主模式），不能只问
WINDOW-BUFFER（2026-11-16 GUI 审查 §1.3）。"
  (when (typep frame 'eikonal)
    (let* ((window (editor-window frame))
           (session (and window (document-surface-session window)))
           (document (and session (base:session-document session)))
           (buffer (and window (window-buffer window))))
      (cond
        ((or (null window) (not (frame-editor-visible-p frame)))
         (values nil nil))
        ((and document (not (typep document 'base:buffer)))
         (let* ((path (base:document-pathname document))
                (left (format nil " ~a"
                              (if path
                                  (display-directory-name path)
                                  "<tree document>")))
                (mode (base:session-mode session))
                (right (format nil "~a "
                               (or (and mode
                                        (or (base:mode-description mode)
                                            (base:mode-lighter mode)
                                            (base:mode-name mode)))
                                   "fundamental"))))
           (values left right)))
        ((null buffer)
         (values nil nil))
        (t
         (let* ((minor-modes (base:active-minor-mode-names buffer))
                (left (format nil " ~a" (buffer-info-label buffer)))
                (right (format nil "~a~@[ [~{~a~^, ~}]~] "
                               (buffer-mode-label buffer "fundamental")
                               minor-modes)))
           (values left right)))))))

(defun display-editor-info (frame pane)
  "底部 info 条**右半边**：左边缓冲区名/文件路径，右边主模式。

- 临时缓冲区（*scratch*）左边写名字；
- 明确打开了文件或文件夹才写它的路径；
- tree 文档写 document 的路径 + session 的主模式；
- 主模式（及 minor mode）在右沿。

它不跟 PRESENT-WINDOW 走：字在聊天输入框里时，编辑区那块仍然要显示**编辑窗格**正在看的
缓冲区（见 EDITOR-WINDOW / WINDOW-BUFFER）。"
  (multiple-value-bind (left right) (editor-info-labels frame)
    (if left
        (format pane "~a" (editor-info-line pane left right))
        (format pane ""))))

(defun refresh-info-panes (&optional (frame eikonal.clim:*application-frame*))
  "重画底部两段 info；打开文件/切缓冲区后调用，别等下一次整帧刷新才更新。

打开 tree 文档只换 window 的 session，不会自动让 info 窗格过期；不显式刷一次的话
底部会保留上一个缓冲区的名字，或者空白（2026-11-16 GUI 审查 §1.3）。"
  (when (typep frame 'eikonal)
    (dolist (pane (list (frame-chat-info frame)
                        (frame-editor-info frame)))
      (when (and pane (eikonal.clim:sheet-grafted-p pane))
        (with-noted-errors ()
          (eikonal.clim:redisplay-frame-pane frame pane :force-p t))))))

(defparameter *minibuffer-pane-text-style*
  (eikonal.clim:make-text-style :fix :roman *font-size*))

(defclass minibuffer-pane (mini:minibuffer-pane)
  ()
  (:default-initargs
   :text-style *minibuffer-pane-text-style*
   :end-of-line-action :allow
   :end-of-page-action :allow
   :height *bottom-bar-height*
   :max-height *bottom-bar-height*
   :min-height *bottom-bar-height*))

;;; T8d-3：MAKE-GUTTER-PANE / MAKE-EIKONAL-PANE / ATTACH-VIEW 与整个语法视图层已删除
;;; （渲染器在 T8d-2 删掉了）。主编区与聊天面板都是 document surface，按 session 显示；
;;; frame 的标签表来自 FRAME-BUFFER-ORDER（见 FRAME:BUFFERS）。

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
;;;
;;; **不能照抄 *STATUS-PANE-HEIGHT***：那只有 1.4×字号 = 36 像素，而 26pt 字体的
;;; 行盒是 ascent 30.16 + descent 7.49 ≈ 37.65 像素 —— 状态行底部会被窗格下沿
;;; 裁掉（用户 2026-11-01 报「C-c C-c 打断下面似乎被挡住」）。这里多给 4 像素；
;;; *CHAT-SCROLL-HEIGHT* 会同步少 4 像素，面板总高不变。
(defparameter *chat-status-height*
  (+ *status-pane-height* (round (* 4 *ui-scale*))))
(defparameter *chat-scroll-height*
  ;; 再留出输入卡片那 18 像素：chat rack 实际高度 = 对话区 + status + 输入卡片，
  ;; 不减这一笔时 rack 会顶到窗口底，把 minibuffer 挤到可视区外（启动时看不到）。
  (- *window-scroll-height* *chat-input-height* *chat-status-height*
     (round (* 18 *ui-scale*))))
(defparameter *editor-pane-width* (- *window-width* *chat-panel-width*))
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
                                        eikonal.clim:standard-application-frame)
  ((split-rack :accessor frame-split-rack :initform nil
               :documentation "装着文本窗格分组的 rack；窗口分区命令往里加分组。")
   (first-window-group :accessor frame-first-window-group :initform nil
                       :documentation "第一块窗格的分组，等 frame 建好再挂进 split-rack。")
   ;; T8d 之后主窗格**从开窗起就是 document surface**（见 main-surface.lisp）；
   ;; 这两个槽记它当前那块窗格与 session，line view 是它的只读逃生口（C-x C-v）。
   (main-surface-pane :accessor frame-main-surface-pane :initform nil)
   (main-surface-session :accessor frame-main-surface-session :initform nil)
   (main-surface-old-window :accessor frame-main-surface-old-window :initform nil)
   (main-surface-old-command-table :accessor frame-main-surface-old-command-table
                                    :initform nil)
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
   (chat-clock-thread :accessor frame-chat-clock-thread :initform nil
                      :documentation "回合状态时钟线程；关窗/新回合时要让它退出。")
   (chat-clock-token :accessor frame-chat-clock-token :initform 0
                     :documentation "时钟代次：新回合/关窗递增，旧线程看到就退出。")
   (chat-input :accessor frame-chat-input :initform nil
               :documentation "输入框那块**文本窗格**（不是迷你缓冲，见 chat.lisp）。")
   (chat-composer :accessor frame-chat-composer :initform nil
                  :documentation "输入框外面那张圆角卡片（收起/展开、任务条都画在它上面）。")
   (chat-input-buffer :accessor frame-chat-input-buffer :initform nil
                      :documentation "输入框自己的缓冲区。它不是一个标签页，也没有对象。")
   ;; 输入框当前的「非聊天」用途：NIL = 普通发消息，:GOAL = 正在输入/编辑目标。
   ;; M-x goal 不再开迷你缓冲，而是把焦点交给输入框、只换占位提示；回车提交目标，
   ;; Esc 取消并恢复原有草稿（见 CHAT-INPUT 的 CHAT-GOAL-BEGIN-EDIT）。
   (chat-input-intent :accessor frame-chat-input-intent :initform nil
                      :documentation "输入框用途：NIL 普通消息，:GOAL 输入目标。")
   (chat-input-intent-draft :accessor frame-chat-input-intent-draft :initform nil
                            :documentation "进入 GOAL 用途前的输入框草稿；取消时恢复。")
   ;; 输入框只有一块，会话却有多条：切会话时把当前草稿按会话存起来、把目标会话的
   ;; 草稿放回去，别让 A 的半句话在 B 里被回车发出去（2026-11-16 全量审查）。
   (chat-input-drafts :accessor frame-chat-input-drafts
                      :initform (make-hash-table :test #'eq)
                      :documentation "会话 -> 输入框草稿；切会话时换进换出。")
   ;; 输入框的展开状态：发出去之后收成一行（有目标等任务时那一行换成任务条），
   ;; 点任务条 / C-M-R 再展回三行。见 CHAT-COMPOSER 与 CHAT-TASK-BAR。
   (chat-composer-expanded-p :accessor frame-chat-composer-expanded-p :initform t
                             :documentation "为真时输入卡片是三行；NIL 时收成一行（任务条或单行输入）。")
   ;; 后端状态（目标 / 计划 / 待办）的缓存：AI 顶栏与任务条共用一份，最多每秒问后端一次。
   (chat-status-cache :accessor frame-chat-status-cache :initform nil
                      :documentation "(:TIME 内部时间 :SESSION 会话 :STATUS 后端状态)。")
   ;; 任务条上一拍的内容指纹：变了才重画 composer，别每秒都重画。
   (chat-task-bar-signature :accessor frame-chat-task-bar-signature :initform nil
                            :documentation "任务条内容的指纹（见 CHAT-TASK-BAR-SIGNATURE）。")
   ;; 聊天面板按窗口索引的状态：以前是三张全局哈希表，2026-10-19 搬进 frame 槽。
   ;; 窗格自己那些更细的缓存在 CHAT-TRANSCRIPT-BUFFER-PANE / CHAT-STATUS-PANE 的槽里。
   (chat-refresh-queued :accessor frame-chat-refresh-queued :initform nil
                        :documentation "是不是已经排了一次面板重画（合并连发的刷新）。")
   (chat-pane-lock :accessor frame-chat-pane-lock
                   :initform (eikonal.clim.sys:make-lock "eikonal chat panel")
                   :documentation "面板整段重画的那把锁；每窗口一把。")
   ;; CH1-E：回合线程与 frame 线程共享的 UI 状态（刷新排队、焦点/浮层开关）用一把
   ;; 专门的锁；CHAT-PANE-LOCK 护的是整段重画，粒度不同，别混用。
   (chat-ui-lock :reader frame-chat-ui-lock
                 :initform (eikonal.clim.sys:make-lock "eikonal chat ui")
                 :documentation "护 CHAT-REFRESH-QUEUED 与浮层/焦点这类 UI 状态。")
   ;; CH1-E：逻辑浮层栈，最上层在前。每项是 plist：
   ;; (:KIND :PANE :MODAL :COMMAND-TABLE :FOCUS-KIND)，由 OVERLAY-LAYER.LISP 维护。
   (chat-overlays :accessor frame-chat-overlays :initform '()
                   :documentation "聊天区浮层栈（最上层在前）；见 OVERLAY-LAYER.LISP。")
   (chat-live-reasoning-seen :accessor frame-chat-live-reasoning-seen :initform nil
                             :documentation "上一拍看到的实时思考/回答正文，用来只在变了时重画。")
   (chat-caret-activity-at :accessor frame-chat-caret-activity-at :initform 0
                           :documentation "聊天输入框/对话区最后一次编辑或移光标的时刻（内部时间单位）。流式刷新据此临时让路。")
   ;; 主聊天 surface 的 document 与它所属的会话：刷新时原地同步节点，让未变的消息
   ;; 复用同一批节点对象（版面段落缓存因此能命中）。
   (chat-transcript-document :accessor frame-chat-transcript-document :initform nil)
   (chat-transcript-document-session :accessor frame-chat-transcript-document-session
                                      :initform nil)
   ;; 字现在打给谁：:INPUT（输入框）/ :TRANSCRIPT（对话区）/ NIL（编辑器）。
   ;;
   ;; **只能有一个焦点**。以前这里存成 CHAT-INPUT-ACTIVE / CHAT-TRANSCRIPT-ACTIVE 两个
   ;; 互斥布尔，但没有任何东西保证互斥：写的人要记得成对写，读的人要记得两个都看。
   ;; 今天修输入框时已经撞到「两个都为 T」的中间态（状态行 ↑ 直接执行 COM-CHAT-SEND，
   ;; 只立了 INPUT-ACTIVE）。现在改成一个槽，下面两个旧访问器由它派生；所有调用点
   ;; 不用改，写入自动互斥。
   (chat-focus :accessor frame-chat-focus :initform nil
               :documentation "聊天焦点：:INPUT / :TRANSCRIPT / NIL（编辑器）。")
   ;; 模态 owner 栈，最上层在前：(:KIND :PANE ...)。临时窗口/帮助这类整页层
   ;; push，关闭 pop；FOCUS-TARGET 的 OWNER 先看栈顶，再看聊天/编辑焦点。
   (focus-owners :accessor frame-focus-owners :initform '()
                 :documentation "模态 owner 栈；见 FOCUS-TARGET.LISP。")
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
                :documentation "PENDING-EDITOR-EDIT，或 NIL。")
   ;; 模型调用一条编辑器命令（E2）也走 EDITOR-READ 的帧入口（命令/读/编辑同一条交接），
   ;; 不再有独立的 PENDING-EDITOR-COMMAND 槽。
   ;; Cut 2：最近一条命令的结果（COMMAND-OUTCOME）。键盘/脚本没有外部结果对象时
   ;; 由命令边界写这里；agent 走 EXECUTE-COMMAND 时读返回值，不依赖这个槽。
   (last-command-outcome :accessor frame-last-command-outcome :initform nil)
   ;; 编辑器桥的只读查询（列缓冲区 / 读正文 / 当前缓冲区）在 frame 线程上跑；
   ;; 回合线程填它、排队、等 done（见 EDITOR-TOOLS.LISP）。
   (editor-read :accessor frame-editor-read :initform nil
                :documentation "PENDING-EDITOR-READ，或 NIL。"))
  ;; 应用名（窗口标题、窗口管理器里的名字）：默认取 frame 类名 EIKONAL → "Eikonal"，
  ;; 这里显式写成 Eikonal。标题不再带 git hash；要确认跑的是哪份源码，看
  ;; `M-x image-status` 或进程命令行，不要靠窗口标题。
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
    ;;
    ;; 空 scratch 走 MAKE-SCRATCH-BUFFER：外部表示是 `:DOCUMENT`（eikon 页面），
    ;; 与 MAKE-NEW-BUFFER 造的临时缓冲区一致（见 buffer-switch.lisp）。模式也跟着
    ;; 格式走（DEFAULT-SCRATCH-MODE）：eikon 包在就是 eikon-mode，否则 text-mode。
    (let* ((buffer (base:make-scratch-buffer :mode (default-scratch-mode)))
           (pane (eikonal.clim:make-pane 'document-surface-pane
                                         :name 'stuff
                                         :display-function 'document-surface-display
                                         :width eikonal.clim:+fill+
                                         :height eikonal.clim:+fill+)))
      ;; 模式已经在 buffer 上（info 行读的就是 BUFFER-MODE），session 沿用同一个。
      (let ((session (eikonal.base:make-buffer-document-session buffer)))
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

;;; ---------------------------------------------------------------------------
;;; 聊天焦点：一个槽 + 两个兼容访问器
;;; ---------------------------------------------------------------------------
;;;
;;; 旧代码按两个互斥布尔读写（CHAT-INPUT-ACTIVE / CHAT-TRANSCRIPT-ACTIVE），调用点很多，
;;; 改起来不划算。这里保留那两个名字，但都从 CHAT-FOCUS 派生，写入自动互斥：
;;;
;;;   (setf input-active t)        -> :INPUT
;;;   (setf input-active nil)      -> 只在当前是 :INPUT 时回到 NIL
;;;   (setf transcript-active t)   -> :TRANSCRIPT
;;;   (setf transcript-active nil) -> 只在当前是 :TRANSCRIPT 时回到 NIL
;;;
;;; 这样 `(setf input t transcript nil)` 与 `(setf input nil transcript t)` 两种顺序都
;;; 得到正确结果；也不会再出现两个都为 T 的中间态。

(defun frame-chat-input-active (frame)
  "焦点是不是在聊天输入框（兼容旧名字，真值看 FRAME-CHAT-FOCUS）。"
  (eq (frame-chat-focus frame) :input))

(defun (setf frame-chat-input-active) (value frame)
  (cond (value
         (setf (frame-chat-focus frame) :input))
        ((eq (frame-chat-focus frame) :input)
         (setf (frame-chat-focus frame) nil)))
  value)

(defun frame-chat-transcript-active (frame)
  "焦点是不是在对话区（兼容旧名字，真值看 FRAME-CHAT-FOCUS）。"
  (eq (frame-chat-focus frame) :transcript))

(defun (setf frame-chat-transcript-active) (value frame)
  (cond (value
         (setf (frame-chat-focus frame) :transcript))
        ((eq (frame-chat-focus frame) :transcript)
         (setf (frame-chat-focus frame) nil)))
  value)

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

