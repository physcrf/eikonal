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

;; 底栏 / 顶栏 / 聊天状态行 / 面板图标共用的字体：界面文字的比例字体，不是正文的
;; 等宽网格（见 ui-scale.lisp 的 *UI-TEXT-STYLE* 与 ui-font.lisp）。
(defparameter *info-pane-text-style*
  *ui-text-style*)

(defclass info-pane (info:info-pane)
  ()
  (:default-initargs
   :height *bottom-bar-height*
   :max-height *bottom-bar-height*
   :min-height *bottom-bar-height*
   :text-style *info-pane-text-style*
   ;; 底栏固定一行。CLIM 默认 :WRAP；编辑器打开后聊天半边变窄，长的模型/路径行
   ;; 会折成第二行，而窗格高度固定，折出来的那行被裁到视口下面，状态栏看起来是空的
   ;; （用户 2026-11-23）。不要折行：改为压缩/截断文本。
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
;;; 聊天焦点：一个槽 + 两个兼容访问器
;;; ---------------------------------------------------------------------------
;;;
;;; 旧代码按两个互斥布尔读写（CHAT-INPUT-ACTIVE / CHAT-TRANSCRIPT-ACTIVE），调用点很多，
;;; 改起来不划算。这里保留那两个名字，但都从 CHAT-FOCUS 派生，写入自动互斥：
;;;
;;;   (setf input-active t)        -> :INPUT（输入框）
;;;   (setf input-active nil)      -> 只在当前是 :INPUT 时回到 NIL
;;;   (setf transcript-active t)   -> :TRANSCRIPT（对话记录）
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

