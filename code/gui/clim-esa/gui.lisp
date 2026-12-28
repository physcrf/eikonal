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
(declaim (ftype (function (t) t) editor-window window-buffer))
;; 窗口位置（WINDOW-POSITION.LISP）比这个文件后加载（ASDF 顺序：gui → … →
;; window-position），而 EIKONAL 要读/写它 —— 先说一声，免得编译时当成没这个函数。
(declaim (ftype (function () t) read-window-position read-window-size read-chat-column-width))
(declaim (ftype (function (t) t) restore-window-position-at-startup restore-window-size-at-startup))
(declaim (ftype (function () t) flush-window-position))
;; 页面位置（PAGE-POSITION.LISP）同样比 GUI-COMMANDS 后加载；退出时兜底写一次。
(declaim (ftype (function (&optional t) t) flush-page-positions))

(defparameter *window-width* (round (* +window-base-width+ *ui-scale*)))

;;; 1300 是文本区 + info + minibuffer 的基准总高。顶部标签条在需要时从编辑区里
;;; 让出自己的高度（见 TAB-BAR.LISP / WINDOWS-LAYOUT.LISP），不改变这个基准。
;;; 缓冲区名同时由底部 info 的 mode line 承担（Emacs 惯例，见 DISPLAY-INFO）。
(defparameter *window-height* (round (* +window-base-height+ *ui-scale*)))

;;; 一行的高度，给**面板内部**的状态行用（见 *CHAT-STATUS-HEIGHT*）。写死数字的话，
;;; *FONT-SIZE* 一变大就会把文字裁掉。输入框的 3 行不用它，见 *CHAT-INPUT-HEIGHT*。
;;;
;;; **不要拿它当 info / minibuffer 的高度**：1.4×26=36 比 26pt 的行高 39.648 还矮，
;;; 最底下那条消息会被窗格自己裁掉（用户 2026-10-19 报的「位置偏低」）。窗口最底下
;;; 两条用下面的 *BOTTOM-BAR-HEIGHT*。
(defparameter *status-pane-height* (round (* 1.4 *font-size*)))

;;; 窗口**最底下那两条**（info / minibuffer）的高度要按**行高**算，不能按字号比例猜：
;;; minibuffer 的 COMPOSE-SPACE 认死 `:HEIGHT`，写 36 就只给 36，比它自己那行字还矮。
;;; 1.8×26=47 留得下两行空白（0.625 缩放、16pt 那一档行高 25.17：1.7×16=27 只剩
;;; 一行、字的尾巴仍贴到底；1.8×16=29 与那边 info 窗格被撑到的 29 一致）。面板内部
;;; 的状态行仍按 *STATUS-PANE-HEIGHT* 算；输入框 3 行也按这条的每行高度留，因为
;;; 1.4×字号装不下真正的行盒。
;;; 底栏高度改读 (UI-BOTTOM-BAR-HEIGHT)，见 APPEARANCE-UI.LISP。

;;; 窗口**顶上**那条 AI 状态栏的高度。和底下那两条一样按行高算（见上面那段）；
;;; 它的内容与绘制见 AI-STATUS-BAR.LISP。
(defparameter +ai-status-bar-height+ (round (* 1.8 *font-size*)))

;;; 聊天面板与右侧编辑区之间那条**竖分界线**的宽。编辑区收起来时 SET-EDITOR-VISIBLE /
;;; SYNC-PANE-WIDTHS 把它压成 0，面板照旧铺满整幅。
;;;
;;; **不是 1 像素**：这一条现在是拖动分隔条的抓取区，1 px 鼠标根本按不住。视觉上仍只是
;;; 中间一条 1 px 竖线（见 PANEL-SEPARATOR-PANE），左右留白让线看起来和以前一样细。
;;; 底栏那段分隔也用它，于是上下两条线在同一条竖线上。
;;; 面板分隔条宽度改读 (UI-PANEL-SEPARATOR-WIDTH)，见 APPEARANCE-UI.LISP。

;;; 拖动分界线时两栏各自的最小宽度（0.7 档：聊天 252、编辑 224）。再窄聊天面板里的
;;; composer 与底栏就摆不下了；编辑区再窄正文没法读。
(defparameter +chat-column-min-width+ (max 200 (design-px base:+chat-column-min+)))
(defparameter +editor-column-min-width+ (max 180 (design-px base:+editor-column-min+)))

;; 底栏 / 顶栏 / 聊天状态行 / 面板图标共用的字体：界面文字的比例字体，不是正文的
;; 等宽网格（见 ui-scale.lisp 的 *UI-TEXT-STYLE* 与 ui-font.lisp）。
;;
;; 信息条那一行与迷你缓冲也走同一个 :UI 族（用户 2026-12-15 要求界面统一鸿蒙字体）；
;; 代码块仍单独用 :chat-code（JetBrains Mono），不受这里影响。
(defparameter *info-pane-text-style*
  *ui-text-style*)

(defclass info-pane (eikonal.clim.esa.info-pane:info-pane)
  ((status-text-width-cache :initform (make-hash-table :test #'equal)
                            :reader info-pane-status-text-width-cache)
   (status-text-width-style :initform :unset
                            :accessor info-pane-status-text-width-style)
   (status-text-width-epoch :initform :unset
                            :accessor info-pane-status-text-width-epoch)
   (status-text-width-scale :initform :unset
                            :accessor info-pane-status-text-width-scale))
  (:default-initargs
   :height (ui-bottom-bar-height)
   :max-height (ui-bottom-bar-height)
   :min-height (ui-bottom-bar-height)
   :text-style (info-pane-text-style)
   ;; 底栏固定一行。CLIM 默认 :WRAP；编辑器打开后聊天半边变窄，长的模型/路径行
   ;; 会折成第二行，而窗格高度固定，折出来的那行被裁到视口下面，状态栏看起来是空的
   ;; （用户 2026-11-23）。不要折行：改为压缩/截断文本。
   :end-of-line-action :allow
   :end-of-page-action :allow
   :incremental-redisplay t))

;;; ---------------------------------------------------------------------------
;;; Info 条直接绘制
;;;
;;; Info 条只有一行，但每次光标移动都会更新行号/列号。走 CLIM 的
;;; REDISPLAY-FRAME-PANE :FORCE-P T 时，每次都要 WINDOW-CLEAR、重建
;;; updating-output、再由 SEOS-FINISH-OUTPUT 回放整条记录（含矢量图标的
;;; AA stroke）。400 行、300 步光标移动的离屏 profile 里，这条路径每次约
;;; 3 ms，占单步时间近一半；其中真正的 display-function 计算只占很小一部分。
;;;
;;; 这里把「像素」和「presentation 历史」拆开：
;;;   - 像素由 REPAINT-REGION / HANDLE-REPAINT 用 :record nil :draw t 直接画；
;;;   - 只有在需要 presentation 命中时（当前只有编辑底栏的「错误 N」）才
;;;     重录一份平的输出历史，供 FIND-INNERMOST-APPLICABLE-PRESENTATION 查。
;;; 历史不再回放，于是不会每键重新光栅化图标。

(defun %info-pane-display (frame pane)
  "调用 PANE 的 display function（与 INVOKE-DISPLAY-FUNCTION 同语义，
但不触发 FINISH-OUTPUT 的整段 replay）。"
  (eikonal.clim:call-pane-display-function frame pane))

(defun %info-pane-paint-directly (pane)
  "把 info 条直接画到介质上，不经输出记录回放。"
  (eikonal.clim:with-output-recording-options (pane :record nil :draw t)
    (%info-pane-display (eikonal.clim:pane-frame pane) pane)))

(defun %info-pane-highlighted-p (pane)
  "PANE 上是否有正在高亮的 presentation。

高亮由 CLIM 在 presentation 记录上做（HIGHLIGHT-OUTPUT-RECORD）；直接绘制不看
记录，所以高亮时应回退到旧的 replay 路径，别把 hover 效果吃掉。"
  (let* ((frame (eikonal.clim:pane-frame pane))
         (highl (and frame
                     (eikonal.clim:frame-highlighted-presentation frame))))
    (and highl (eq (cdr highl) pane))))

(defmethod eikonal.clim:handle-repaint ((pane info-pane) region)
  "Expose / 整块刷新：直接画，不走 STREAM-REPLAY。"
  (declare (ignore region))
  (if (%info-pane-highlighted-p pane)
      (call-next-method)
      (%info-pane-paint-directly pane)))

(defmethod eikonal.clim:repaint-region ((pane info-pane) region)
  "Damage 队列的局域重画：同上，直接画。"
  (declare (ignore region))
  (if (%info-pane-highlighted-p pane)
      (call-next-method)
      (%info-pane-paint-directly pane)))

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
        (eikonal.clim.esa.utils:name buffer))))

(defun buffer-mode-label (buffer fallback)
  "当前缓冲区的主模式名；没有主模式时退回视图名（FALLBACK）。"
  (let ((mode (with-noted-errors () (base:buffer-mode buffer))))
    (or (and mode
             (or (base:mode-description mode)
                 (base:mode-lighter mode)
                 (base:mode-name mode)))
        fallback)))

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

;;; ---------------------------------------------------------------------------
;;; 底部状态栏：分段绘制（图标 + 路径 + 行:列 + 模式）
;;; ---------------------------------------------------------------------------
;;;
;;; 以前是 format 出来的一整行字符串，靠空格把模式推到右沿 —— 字一样大、一样灰，
;;; 读起来像终端。现在按「段」画：左边是对象（图标 + 路径），右边是行:列与模式，
;;; 段之间用顶栏同款的 `·` 隔开，墨色按重要性分三档（正文 / 次要 / 更淡）。

(defparameter +status-bar-side-pad+ (design-px base:+chrome-side-pad+))
(defparameter +status-bar-gap+ (design-px base:+chrome-gap+))
(defparameter +status-bar-icon-size+ (max 16 (design-px base:+status-icon-size+))
  "界面 chrome 小图标的边长（像素）：底部 info 栏与顶栏共用这一个数。

来路：一直是 12（0.7 档被 MAX 兜到 10），而 UI 字号是 20（0.7 档 14）——图标比汉字
小一号还多。16 网格上 SIZE 12 时坐标落在 1.875 / 4.125 这种半像素上，描边压成 1px，
圆角矩形和内线糊成一团：用户 2026-12-05 报「info 栏的 emoji 有点小，放大一点」「编辑
面板 info 栏的 emoji 似乎显示错误」，就是这一处。

现在取顶栏 +AI-STATUS-ICON-SIZE+ 那个尺寸（那边 2026-10-25 已经按「图标身量约等于
正文」调过），两边同一个真源，免得再各写一个数（EIKONAL.EDITOR.BASE::+AI-STATUS-
ICON-SIZE+ 就是它）。底条 1.8 × 字号高，22 放得下。")
(eikonal.appearance:defsetting :status-bar-icon-size +status-bar-icon-size+
  :type integer :scope :draw :doc "底栏/顶栏 chrome 图标边长")
(eikonal.appearance:defsetting :status-bar-side-pad +status-bar-side-pad+
  :type integer :scope :draw :doc "状态栏左右留白")
(eikonal.appearance:defsetting :status-bar-gap +status-bar-gap+
  :type integer :scope :draw :doc "状态栏图标与文字间距")
(eikonal.appearance:defsetting :ai-status-icon-size +status-bar-icon-size+
  :type integer :scope :draw :doc "AI 顶栏权限图标边长")
(eikonal.appearance:defsetting :ai-status-icon-gap (design-px base:+space-1+)
  :type integer :scope :draw :doc "AI 顶栏图标与文字间距")
(eikonal.appearance:defsetting :ai-status-margin (design-px base:+space-4+)
  :type integer :scope :draw :doc "AI 顶栏左右留白")
(eikonal.appearance:defsetting :ai-status-separator "  ·  "
  :type string :scope :draw :doc "AI 顶栏项间分隔")
(eikonal.appearance:defsetting :ai-status-piece-gap (design-px base:+space-3+)
  :type integer :scope :draw :doc "AI 顶栏左右组间距")

(defun ui-status-bar-icon-size ()
  (eikonal.appearance:app-value-resolved :status-bar-icon-size nil :phase :draw))
(defun ui-status-bar-side-pad ()
  (eikonal.appearance:app-value-resolved :status-bar-side-pad nil :phase :draw))
(defun ui-status-bar-gap ()
  (eikonal.appearance:app-value-resolved :status-bar-gap nil :phase :draw))
(defun ui-ai-status-icon-size ()
  (eikonal.appearance:app-value-resolved :ai-status-icon-size nil :phase :draw))
(defun ui-ai-status-icon-gap ()
  (eikonal.appearance:app-value-resolved :ai-status-icon-gap nil :phase :draw))
(defun ui-ai-status-margin ()
  (eikonal.appearance:app-value-resolved :ai-status-margin nil :phase :draw))
(defun ui-ai-status-separator ()
  (eikonal.appearance:app-value-resolved :ai-status-separator nil :phase :draw))
(defun ui-ai-status-piece-gap ()
  (eikonal.appearance:app-value-resolved :ai-status-piece-gap nil :phase :draw))

(defparameter +status-bar-separator+ "  ·  ")
(defparameter +status-bar-dot-size+ (max 5 (design-px base:+status-dot-size+)))

(defun status-bar-ink (face fallback)
  "状态栏某一段的墨色：优先主题 face，取不到用 FALLBACK。"
  (or (with-noted-errors () (eikonal.theme:face-ink face :foreground nil))
      fallback))

(defun status-bar-text-width (pane text &optional (style nil))
  "TEXT 在这一段字号下有多宽；量不到按半角估算（同 AI-STATUS-TEXT-WIDTH）。"
  (let ((text-style (or style (eikonal.clim:pane-text-style pane))))
    (flet ((measure ()
             (or (with-noted-errors ()
                   (eikonal.clim:with-text-style (pane text-style)
                     (eikonal.clim:stream-string-width pane text)))
                 (* (length text) (round (* 0.5 *font-size*))))))
      ;; RD6.3: the editor info bar measures the same mode/path/labels every
      ;; frame.  Cache by text per pane and invalidate when style, font/theme
      ;; epoch, scale, or the pane's own text style changes.  The optional
      ;; STYLE argument is not used by current callers; measure it directly.
      (if (and (null style) (typep pane 'info-pane))
          (let ((cache (info-pane-status-text-width-cache pane)))
            (unless (and (equal text-style
                                (info-pane-status-text-width-style pane))
                         (eql *style-epoch*
                              (info-pane-status-text-width-epoch pane))
                         (eql *ui-scale*
                              (info-pane-status-text-width-scale pane)))
              (clrhash cache)
              (setf (info-pane-status-text-width-style pane) text-style
                    (info-pane-status-text-width-epoch pane) *style-epoch*
                    (info-pane-status-text-width-scale pane) *ui-scale*))
            (multiple-value-bind (width found)
                (gethash text cache)
              (if found
                  width
                  (let ((width (measure)))
                    (when (>= (hash-table-count cache) 512)
                      (clrhash cache))
                    (setf (gethash text cache) width)
                    width))))
          (measure)))))

(defun status-bar-visible-width (pane)
  "这一行实际看得见的宽度：窗格页宽与「窗口右缘 - 窗格左沿」取小。"
  (or (editor-info-visible-width pane)
      (with-noted-errors () (round (eikonal.clim:bounding-rectangle-width pane)))
      0))

(defun draw-status-bar-text (pane text x y ink &key (align-x :left))
  ;; 底栏这行用窗格自己的 text style（INFO-PANE 造的时候就是 INFO-PANE-TEXT-STYLE，
  ;; 跟着聊天族），不是界面族 *UI-TEXT-STYLE*。这里读窗格的槽而不是每次调函数：
  ;; 这一段在重画热路径上，每段文字都量一次宽度。
  (eikonal.clim:with-drawing-options (pane :ink ink
                                           :text-style (eikonal.clim:pane-text-style
                                                        pane))
    (eikonal.clim:draw-text* pane text x y :align-x align-x :align-y :center)))

(defun draw-status-bar-separator (pane x y)
  (draw-status-bar-text pane +status-bar-separator+ x y
                        (status-bar-ink :shadow eikonal.clim:+gray60+)))

(defun draw-status-bar-dot (pane cx cy diameter ink)
  (eikonal.clim:draw-circle* pane cx cy (/ diameter 2) :filled t :ink ink))

(defun status-icon-for (kind &key path tree-document-p)
  "KIND（模式名，已小写）与 PATH 该画哪个图标。

判据的顺序是有讲究的：

1. 目录先认（`dired` 页也是树文档，但它是文件夹）；
2. 树文档（`.eikon` / `.md` 页面、帮助页、只读文档）就是**文档**——它渲染的是一篇
   页面，不是在改源码。这条必须排在模式名判断**前面**：页面的主模式叫 `eikon`
   （见 EIKONAL.EIKON 的 EIKON-MODE），早先的模式表里有 `(search \"eikon\" kind)`，
   于是页面被画成 `</>`——用户 2026-12-05 报「编辑面板 info 的 emoji 我记得是一个
   写字板？但是现在显示的是 `</>`」；
3. 然后才是终端与代码：`lisp` / `python` / `code` / `clim` 这些是真在改源码的缓冲区。"
  (cond
    ((and path (base:directory-pathname-p path)) :folder)
    ((search "dired" kind) :folder)
    (tree-document-p :document)
    ((or (search "shell" kind) (search "vterm" kind)
         (search "eshell" kind) (search "terminal" kind))
     :terminal)
    ((or (search "lisp" kind) (search "python" kind)
         (search "code" kind) (search "clim" kind))
     :code)
    (t :document)))

(defun status-icon-kind (frame)
  "状态栏首图标：文档（写字板）、文件夹、终端还是代码。

树文档、临时缓冲区、普通文本都落到 `:document`；dired 是文件夹；shell/vterm 是终端；
lisp/python/code 这类**源码缓冲区**是 `:code`。判据见 `STATUS-ICON-FOR`。"
  (let* ((window (with-noted-errors () (editor-window frame)))
         (session (and window (eikonal.editor.surface:document-surface-session window)))
         (document (and session (base:session-document session)))
         ;; 树文档（dired 页、只读文档）没有 BUFFER：按它的路径认目录。
         (path (and document
                    (not (typep document 'base:buffer))
                    (with-noted-errors () (base:document-pathname document))))
         ;; dired 页是临时树文档、没有路径：用 session 的主模式名认文件夹。
         (session-mode (and session
                            (with-noted-errors () (base:session-mode session))))
         (session-mode-name
           (and session-mode
                (string-downcase
                 (or (with-noted-errors () (base:mode-name session-mode))
                     (with-noted-errors () (base:mode-description session-mode))
                     ""))))
         (buffer (and window (with-noted-errors () (window-buffer window))))
         (mode (and (typep buffer 'base:buffer)
                    (string-downcase
                     (or (with-noted-errors ()
                           (buffer-mode-label buffer "text"))
                         "text")))))
    (status-icon-for (or mode session-mode-name "")
                     :path path
                     :tree-document-p (and document
                                           (not (typep document 'base:buffer))))))

(defun chat-status-directory-label (session)
  "聊天那一半左边写什么：会话锚点目录（HOME 底下缩成 `~/...`）。"
  (let ((anchor (and session
                     (with-noted-errors ()
                       (eikonal.chat:chat-session-anchor session)))))
    (if anchor
        (display-directory-name anchor)
        "（没有锚点）")))

(defun chat-status-dot-ink (session)
  "对话状态点：跑着蓝、等审批琥珀、闲着灰。"
  (cond
    ((null session)
     (eikonal.clim:make-gray-color 0.72))
    ((eikonal.chat:chat-session-awaiting-user-p session)
     (eikonal.clim:make-rgb-color 0.85 0.55 0.12))
    ((eq (eikonal.chat:chat-session-state session) :running)
     (status-bar-ink :link eikonal.clim:+blue+))
    (t
     (eikonal.clim:make-gray-color 0.62))))

(defun chat-status-narrow-layout (pane text-x width pad gap model effort-text)
  "窄条那行 info 的排版：模型名靠左，思考强度靠右，两者分开。

WIDTH 是这一行看得见的宽度、TEXT-X 是左边文字起点、PAD 是右侧留白、GAP 是两段
之间至少留的像素。思考强度整段放不下时先丢它（模型名还能截短）；模型名也放不下
给 NIL。返回 (values MODEL-TEXT EFFORT-TEXT EFFORT-X)。"
  (let* ((room (- width text-x pad))
         (effort-width (and effort-text (plusp room)
                            (status-bar-text-width pane effort-text)))
         (effort-x (and effort-width
                        (let ((x (- width pad effort-width)))
                          (and (>= x text-x) x))))
         (left-room (if effort-x
                        (- effort-x text-x gap)
                        room))
         (model-text (and model (plusp left-room)
                          (%chat-call "CHAT-FIT-TEXT" pane model left-room))))
    (values model-text (and effort-x effort-text) effort-x)))

(defun draw-chat-status-bar (frame pane)
  "底部左侧那一半：状态点 + 目录，模型名右对齐。

编辑区展开时聊天那一半只有 560（0.7 档 392）宽：模型名靠左、思考强度靠右，两者
分开（用户 2026-12-16 要的排法）；目录让给右边编辑那一半 —— 老行为，只是现在靠
像素量、不靠空格凑。编辑区收起后恢复成目录在左、模型名与思考强度在右。"
  (let* ((session (or (frame-chat-session frame)
                      (with-noted-errors ()
                        (eikonal.chat:chat-session-for-anchor
                         (uiop:ensure-directory-pathname (uiop:getcwd))))))
         (width (status-bar-visible-width pane))
         (height (or (with-noted-errors ()
                       (round (eikonal.clim:bounding-rectangle-height pane)))
                     0))
         (y (floor height 2))
         (pad (ui-status-bar-side-pad))
         (icon (ui-status-bar-icon-size))
         (dot +status-bar-dot-size+)
         (text-x (+ pad icon (ui-status-bar-gap)))
         (model (and session (%chat-call "CHAT-HEADER-MODEL-NAME" session)))
         (parts (and session (multiple-value-list
                              (%chat-call "CHAT-HEADER-MODEL-PARTS" session))))
         (model-name (first parts))
         (effort-text (second parts))
         (ink-main (status-bar-ink :mode-line eikonal.clim:+gray20+))
         (ink-muted (status-bar-ink :shadow eikonal.clim:+gray40+)))
    ;; 聊天气泡当「这是对话的状态栏」的标记；状态点缩成右上角的小徽标，
    ;; 跑着/等审批/闲置仍靠颜色区分，但不再是一颗孤零零的圆点。
    (draw-ui-icon pane :chat pad (- y (floor icon 2)) icon :ink ink-muted)
    (draw-status-bar-dot
     pane (+ pad icon -2) (+ (- y (floor icon 2)) 2) dot
     (chat-status-dot-ink session))
    ;; 窄条看**实际宽度**，不看编辑区开没开：分界线现在能拖，聊天列可能比默认的
    ;; 392 宽得多（编辑区开着也可能够摆下目录）。低于约 660@1.0 只写模型名与思考强度。
    (if (< width (design-px base:+narrow-window-threshold+))
        ;; 窄条（编辑区展开时）：模型名靠左，思考强度靠右，两者分开。
        (multiple-value-bind (model-shown effort-shown effort-x)
            (chat-status-narrow-layout pane text-x width pad (ui-status-bar-gap)
                                       model-name effort-text)
          (when effort-x
            (draw-status-bar-text pane effort-shown effort-x y ink-muted))
          (when model-shown
            (draw-status-bar-text pane model-shown text-x y ink-main)))
        ;; 宽条：左边目录，模型名右对齐。
        (let* ((model-width (and model (status-bar-text-width pane model)))
               (model-x (and model-width
                             (let ((x (- width pad model-width)))
                               (and (>= x text-x) x))))
               (left-room (or (and model-x (- model-x text-x (ui-status-bar-gap)))
                              (- width text-x pad))))
          (when model-x
            (draw-status-bar-text pane model model-x y ink-main))
          (when (and left-room (plusp left-room))
            (let ((text (with-noted-errors ()
                          (eikonal.clim:with-text-style (pane *ui-text-style*)
                            (%chat-call "CHAT-FIT-DIRECTORY"
                             pane (chat-status-directory-label session)
                             left-room)))))
              (when text
                (draw-status-bar-text pane text text-x y ink-muted))))))))

(defun display-chat-info (frame pane)
  "底部 info 条**左半边**：状态点 + 目录，模型名靠右。

编辑区展开时这一半变窄，只留模型名；没有会话时用当前目录的默认会话撑住（不写占位句）。"
  (cond
    ((not (typep frame 'eikonal))
     (format pane " "))
    ((not (frame-chat-visible-p frame))
     (format pane ""))
    (t
     (draw-chat-status-bar frame pane))))

(defun editor-cursor-label (document position)
  "DOCUMENT 里 POSITION 的「行:列」（从 1 数）；拿不到给 NIL。

`DOCUMENT-POSITION-LINE-COLUMN` 对 text-buffer 与 tree document 都有实现，所以
`.eikon` / `.md` 树文档的底部也显示行号（以前只看 buffer point，树文档永远是 NIL）。"
  (when (and document position)
    (handler-case
        (multiple-value-bind (line column)
            (base:document-position-line-column document position)
          (format nil "~d:~d" (1+ line) (1+ column)))
      (error () nil))))

(defun document-surface-caret-line-number (pane)
  "PANE 光标所在**视觉行**（从 1 起）；没有 layout/caret 给 NIL。

树文档（`.eikon` / `.md`）的正文常常是一个/几个对象，按节点数逻辑行没有意义；
这里按排版后的视觉行给号，和用户在页面上看到的行一致。"
  (let ((layout (eikonal.editor.surface:document-surface-layout pane))
        (caret (eikonal.editor.surface:document-surface-caret pane)))
    (when (and layout caret)
      (multiple-value-bind (position side x y ascent descent)
          (eikonal.editor.surface::document-surface-resolve-caret
           pane :layout layout)
        (declare (ignore position side x ascent descent))
        (let* ((index (eikonal.typesetting:layout-page-line-index layout))
               (line (and y (eikonal.typesetting:line-index-line-number-at-y index y))))
          (and line (1+ line)))))))

(defun document-surface-caret-percent (pane line)
  "光标视觉行 LINE 占全文视觉总行数的百分比（1..100）；量不出来给 NIL。"
  (let* ((layout (eikonal.editor.surface:document-surface-layout pane))
         (index (and layout
                     (eikonal.typesetting:layout-page-line-index layout)))
         (total (and index (eikonal.typesetting:line-index-count index))))
    (when (and line total (plusp total))
      (max 1 (min 100 (round (* 100 line) total))))))

(defun editor-buffer-cursor-label (buffer)
  "缓冲区 point 的「行:列」；没有 session/view-state 时的回落。"
  (when buffer
    (handler-case
        (let ((point (edit:point buffer)))
          (when point
            (format nil "~d:~d"
                    (1+ (edit:cursor-line-number point))
                    (1+ (edit:cursor-column point)))))
      (error () nil))))

(defun dired-directory-of-document (document)
  "DOCUMENT 是 dired 临时页的树文档时给它的目录；否则 NIL。

底部 info 条用它显示目录（dired 页的树文档没有路径）。DIRED.LISP 比本文件晚加载
（它在临时页那一层），所以用符号查访问器，避免编译期把 GUI 拴到 dired 上。"
  (let ((of-document (and (fboundp 'dired-of-document)
                          (symbol-function 'dired-of-document)))
        (directory-of (and (fboundp 'dired-document-directory)
                           (symbol-function 'dired-document-directory))))
    (when (and document of-document directory-of)
      ; swallow-ok: 状态栏/dired 元数据与资源采样回落；文档动作不受影响
      (let ((dired (ignore-errors (funcall of-document document))))
        ; swallow-ok: 状态栏/dired 元数据与资源采样回落；文档动作不受影响
        (and dired (ignore-errors (funcall directory-of dired)))))))

(defun editor-status-segments (frame)
  "底部编辑半段：(values PATH MODE MINOR CURSOR MODIFIED)；没东西可画就全 NIL。"
  (when (typep frame 'eikonal)
    (let* ((window (editor-window frame))
           (session (and window (eikonal.editor.surface:document-surface-session window)))
           (document (and session (base:session-document session)))
           (buffer (and window (window-buffer window)))
           (caret (and session
                       (with-noted-errors ()
                         (base:view-state-caret (base:session-view-state session)))))
           (cursor
             (cond
               ((and document (typep document 'base:buffer))
                (or (editor-cursor-label document caret)
                    (editor-buffer-cursor-label buffer)))
               (window
                (let ((line (document-surface-caret-line-number window)))
                  (and line
                       (let ((percent (document-surface-caret-percent window line)))
                         (if percent
                             (format nil "L~d ~d%" line percent)
                             (format nil "L~d" line))))))
               (t nil))))
      (cond
        ((or (null window) (not (frame-editor-visible-p frame)))
         (values nil nil nil nil nil))
        ((and document (not (typep document 'base:buffer)))
         (let* ((path (with-noted-errors () (base:document-pathname document)))
                (dired-directory (and (null path)
                                      (dired-directory-of-document document)))
                (mode (and session (base:session-mode session))))
           (values (cond (path (display-directory-name path))
                         (dired-directory (display-directory-name dired-directory))
                         (t "<tree document>"))
                   (or (and mode
                            (or (base:mode-description mode)
                                (base:mode-lighter mode)
                                (base:mode-name mode)))
                       "fundamental")
                   nil cursor nil)))
        ((null buffer)
         (values nil nil nil nil nil))
        (t
         (values (buffer-info-label buffer)
                 (buffer-mode-label buffer "fundamental")
                 (with-noted-errors () (base:active-minor-mode-names buffer))
                 cursor
                 (with-noted-errors () (base:buffer-modified-p buffer))))))))

(defun info-bar-error-count ()
  "底栏「错误 N」只数用户可见错误（PRESENT-USER-ERROR）。

WITH-NOTED-ERRORS 吞掉的内部失败仍进错误收件箱与 debug-report，但不再占底栏：
用户 2026-12-28 要求「与用户无关就不再显示」。"
  (length (eikonal.base:user-error-inbox)))

(defun draw-editor-status-bar (frame pane)
  "底部右侧那一半：图标 + 路径在左，行:列、minor modes、模式在右。

buffer 显示 `行:列`；tree 文档（`.eikon` / `.md`）显示排版后的视觉行 `L42` ——
  树文档正文常是一个/几个对象，按节点数逻辑行没有意义；后面跟全文百分比（`L42 37%`）。

右边从右往左排（模式最靠右），左边再用剩下的宽度截路径：路径是识别「这是哪块缓冲区」
的第一信息，但模式与行:列不能被它挤掉。"
  ;; F4：每次状态栏重画顺手记一条进程资源样本（内部 30s 节流）；GUI-RESOURCES
  ;; 在 help 系统里加载，所以这里用 fboundp + funcall 避免跨系统编译警告。
  (when (fboundp 'record-resource-sample)
    ; swallow-ok: 状态栏/dired 元数据与资源采样回落；文档动作不受影响
    (ignore-errors (funcall 'record-resource-sample)))
  (multiple-value-bind (path mode minor cursor modified)
      (editor-status-segments frame)
    (if (null path)
        (format pane "")
        (let* ((width (status-bar-visible-width pane))
               (height (or (with-noted-errors ()
                             (round (eikonal.clim:bounding-rectangle-height pane)))
                           0))
               (y (floor height 2))
               (pad (ui-status-bar-side-pad))
               (right (- width pad))
               (ink-main (status-bar-ink :mode-line eikonal.clim:+gray20+))
               (ink-muted (status-bar-ink :shadow eikonal.clim:+gray40+))
               (ink-faint (status-bar-ink :mode-line-inactive eikonal.clim:+gray60+))
               (separator-width (status-bar-text-width pane +status-bar-separator+))
               (segments (ui-info-bar-segments)))
          ;; 右：模式（最右）
          (when (member :mode segments)
           (let* ((mode-width (status-bar-text-width pane mode))
                 (mode-x (- right mode-width)))
            (when (>= mode-x pad)
              (draw-status-bar-text pane mode mode-x y ink-main)
              (setf right mode-x))))
          ;; 右：行:列
          (when (and (member :cursor segments) cursor (plusp (length cursor)))
            (let* ((cursor-width (status-bar-text-width pane cursor))
                   (x (- right separator-width cursor-width)))
              (when (>= x pad)
                (draw-status-bar-separator pane (- right separator-width) y)
                (draw-status-bar-text pane cursor x y ink-muted)
                (setf right x))))
          ;; 右：minor modes
          (when (and (member :minor segments) minor (plusp (length minor)))
            (let* ((text (format nil "~{~a~^, ~}" minor))
                   (text-width (status-bar-text-width pane text))
                   (x (- right separator-width text-width)))
              (when (>= x pad)
                (draw-status-bar-separator pane (- right separator-width) y)
                (draw-status-bar-text pane text x y ink-faint)
                (setf right x))))
          ;; 右：用户可见错误数（T4）。内部 noted error 只进 error inbox /
          ;; debug-report，不在这里显示（2026-12-28：与用户无关就不再显示）。
          (let ((errors (info-bar-error-count)))
            (when (and (member :errors segments) (plusp errors))
              (let* ((text (format nil "错误 ~d" errors))
                     (text-width (status-bar-text-width pane text))
                     (x (- right separator-width text-width)))
                (when (>= x pad)
                  (draw-status-bar-separator pane (- right separator-width) y)
                  (let ((draw (lambda ()
                                (draw-status-bar-text
                                 pane text x y
                                 (status-bar-ink :error eikonal.clim:+red+)))))
                    (if (and (eikonal.clim:output-recording-stream-p pane)
                             (eikonal.clim:stream-recording-p pane))
                        (eikonal.clim:with-output-as-presentation
                            (pane text 'ai-status-errors :single-box t)
                          (funcall draw))
                        (funcall draw)))
                  (setf right x)))))
          ;; 左：图标 + 路径 + 已修改点
          (when (member :path segments)
          (let* ((icon (ui-status-bar-icon-size))
                 (text-x (+ pad icon (ui-status-bar-gap)))
                 (room (- right text-x (ui-status-bar-gap))))
            (draw-ui-icon pane (status-icon-kind frame) pad (- y (floor icon 2))
                          icon :ink ink-faint
                          :background (eikonal.clim:pane-background pane))
            (when (and room (plusp room))
              (let ((text (%chat-call "CHAT-FIT-TEXT" pane path room)))
                (when text
                  (draw-status-bar-text pane text text-x y ink-main)
                  (when modified
                    (let* ((dot (max 4 (design-px base:+space-1+)))
                           (dot-x (+ text-x
                                     (status-bar-text-width pane text)
                                     (ui-status-bar-gap))))
                      (when (< (+ dot-x dot) right)
                        (draw-status-bar-dot
                         pane (+ dot-x (/ dot 2)) y dot
                         (status-bar-ink :link eikonal.clim:+blue+))))))))))))))

(defun display-editor-info (frame pane)
  "底部 info 条**右半边**：图标 + 缓冲区路径，右侧是行:列、minor modes 与主模式。

- 临时缓冲区（*scratch*）写名字；明确打开文件/文件夹才写路径；
- tree 文档写 document 路径与 session 主模式；
- 不跟 PRESENT-WINDOW 走：字在聊天输入框里时，这块仍显示编辑窗格在看什么。"
  (draw-editor-status-bar frame pane))

(defun %info-pane-needs-history-p (frame pane)
  "这条 info 窗格当前是否需要保留输出历史给 presentation 命中。

当前底栏只有编辑侧的「用户错误 N」带 presentation；没有用户可见错误时直接重画即可。
内部 noted error 不再画进底栏，所以也不会留下 presentation。
聊天侧 info 没有 presentation。将来底栏加别的 presentation 时，这里要跟着扩。"
  (and (typep frame 'eikonal)
       (eq pane (frame-editor-info frame))
       (plusp (info-bar-error-count))))

(defun %info-pane-refresh-history (frame pane keep-history-p)
  "为 PANE 重建平输出历史；KEEP-HISTORY-P 为真时才重录。

录制本身只记录、不绘制；随后由 REPAINT-SHEET-REGION 直接画。录制顺带标出的
dirty region 整块丢掉：紧接着画的就是整个 pane，不需要再触发一次 replay。
`UPDATING-RECORD` 也必须清掉，否则下一次普通 REDISPLAY 会拿着旧根记录做
增量比较（历史已经换成平铺的新记录）。"
  (let* ((history (eikonal.clim:stream-output-history pane))
         (had-history (and history
                           (plusp (eikonal.clim:output-record-count history)))))
    (when had-history
      (eikonal.clim:clear-output-history pane))
    (setf (eikonal.clim:stream-updating-record pane) nil)
    (when (and keep-history-p history)
      ;; 直接录进 history 根，不包 updating-output：这里不需要增量比较，
      ;; 只是给 presentation 命中一份坐标对的记录。
      (eikonal.clim:with-output-to-record (pane history)
        (%info-pane-display frame pane)))
    (when (or had-history keep-history-p)
      (eikonal.clim:pop-output-dirty-region pane))))

(defun refresh-info-pane (frame pane)
  "PANE 是已经挂上帧的 info 窗格就立刻重画它；不在帧里就什么也不做。

底栏每个按键都换行号/列号；本来走 REDISPLAY-FRAME-PANE :FORCE-P T 的
重录 + 回放路径，实测每次约 3 ms。现在重录只用于 presentation 命中，
像素由 INFO-PANE 的 REPAINT-REGION / HANDLE-REPAINT 直接绘制。"
  (when (and pane (eikonal.clim:sheet-grafted-p pane))
    (handler-case
        (progn
          ;; 旧的 force-p 路径在重画前会清掉盘上的 presentation 高亮；保留。
          (eikonal.clim:unhighlight-highlighted-presentation pane)
          (%info-pane-refresh-history
           frame pane (%info-pane-needs-history-p frame pane))
          ;; 直接画整条 info：repaint-sheet-region 负责背景擦除、clip、
          ;; 介质缓冲；像素路径见 INFO-PANE 上的两个方法。
          (eikonal.clim:repaint-sheet-region
           pane (eikonal.clim:sheet-region pane))
          ;; 旧的 REDISPLAY-FRAME-PANE :AFTER 会在任何窗格重画后补画浮层；
          ;; 这里绕过了它，所以手动补一次。OVERLAY-LAYER 比 GUI.LISP 晚加载。
          (when (fboundp 'redisplay-frame-overlays)
            (redisplay-frame-overlays frame)))
      (error (condition)
        (eikonal.conditions:note-error-once
         (format nil "重画窗格 ~a" (type-of pane))
         condition)
        (when (eikonal.conditions:strict-mode-p)
          (error condition))
        nil))))

(defun refresh-editor-info-pane (&optional (frame eikonal.clim:*application-frame*))
  "只重画底部**编辑**那一半：路径、行号、模式、错误数。

上下移动命令在命令边界关掉了整帧重画（见 EIKONAL.ESCLADOS.FRAME:
COMMAND-INHIBITS-FRAME-REDISPLAY-P），命令自己只重画 surface，底部那行 `L<n>`
于是停在旧值；编辑区左右走的是另一条命令（不在抑制表里），所以按一下左右就又
刷新了（用户 2026-12-04 报）。这里走 REFRESH-INFO-PANE 的直接绘制快路：
不再 window-clear + 重录 + 回放整条 info。"
  (when (typep frame 'eikonal)
    (refresh-info-pane frame (frame-editor-info frame))))

(defun refresh-info-panes (&optional (frame eikonal.clim:*application-frame*))
  "重画底部两段 info；打开文件/切缓冲区后调用，别等下一次整帧刷新才更新。

打开 tree 文档只换 window 的 session，不会自动让 info 窗格过期；不显式刷一次的话
底部会保留上一个缓冲区的名字，或者空白（2026-11-16 GUI 审查 §1.3）。"
  (when (typep frame 'eikonal)
    (dolist (pane (list (frame-chat-info frame)
                        (frame-editor-info frame)))
      (refresh-info-pane frame pane))))

(defparameter *minibuffer-pane-text-style*
  (eikonal.clim:make-text-style :fix :roman *font-size*))

(defclass minibuffer-pane (eikonal.clim.esa.minibuffer:minibuffer-pane)
  ()
  (:default-initargs
   :text-style *minibuffer-pane-text-style*
   :end-of-line-action :allow
   :end-of-page-action :allow
   :height (ui-bottom-bar-height)
   :max-height (ui-bottom-bar-height)
   :min-height (ui-bottom-bar-height)))

;;; 标签条：frame 标签表的投影，不是页面本身（见 TABS.LISP / TAB-BAR.LISP）。
;;; 类放在这里是为了 GUI-LAYOUT 建窗格树时已经存在；显示函数和鼠标命中在
;;; TAB-BAR.LISP 里定义（那两个文件比 GUI-LAYOUT 晚装载，运行时才调）。
(defclass tab-bar-pane (eikonal.clim:application-pane)
  ((hover-tab :initform nil :accessor tab-bar-hover-tab)
   (hover-close-p :initform nil :accessor tab-bar-hover-close-p)
   (signature :initform :unset :accessor tab-bar-signature))
  (:default-initargs
   :height 0
   :min-height 0
   :max-height 0
   :min-width 0
   :text-style *info-pane-text-style*
   :end-of-line-action :allow
   :end-of-page-action :allow
   :display-function 'display-tab-bar
   :display-time t))

;;; T8d-3：MAKE-GUTTER-PANE / MAKE-EIKONAL-PANE / ATTACH-VIEW 与整个语法视图层已删除
;;; （渲染器在 T8d-2 删掉了）。主编区与聊天面板都是 document surface，按 session 显示。
;;; TB1：frame 的标签表来自 FRAME-TABS（见 TABS.LISP）；FRAME:BUFFERS 是它的 buffer
;;; 投影加临时辅助 buffer。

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
;;; 这里减掉底下两条（info + minibuffer）的基准高度；顶部标签条的高度在摆位时从
;;; 编辑区再减（见 WINDOWS-LAYOUT.LISP）。底下两条 2026-10-19 从 36 改成 47 ——
;;; 26pt 的字行高 39.648，写在 36 的窗格里会把最下面那行字裁掉。
(defun window-scroll-height ()
  (- *window-height* (* 2 (ui-bottom-bar-height)) +ai-status-bar-height+))

;;; 右侧编辑区从窗口顶一直伸到底下两条之前：AI 状态栏只属于左边的聊天列，不在编辑区
;;; 头顶，所以编辑区比聊天列里那块对话区多出状态栏那一条的高度。
(defun editor-scroll-height ()
  (- *window-height* (* 2 (ui-bottom-bar-height))))

;;; 左侧聊天面板（见 chat.lisp）：宽固定，高与文本区一样（滚动区 + 输入行两条），
;;; 于是面板与文本编辑并排时上下都对齐。文本区拿剩下的宽 —— **两边都要给具体值**：
;;; 只给一边的话，横向 rack 会把多出来的空间按 +FILL+ 分掉，实测面板拿到了 912 而不是
;;; 指定的 560（文本区被挤到 652）。
;;;
;;; 面板在左，于是文本区那块 rack 要**右移一个面板的宽**——那笔偏移在 WINDOWS.LISP 的
;;; PLACE-WINDOWS 里（这个文件上的布局引擎摆放不一致，文本区的位置是手工摆的，见那里）。
(defparameter *chat-panel-width* (design-px base:+chat-panel-base-width+))
;;; 输入框给三行高：它是块真文本窗格，写长了会自己滚（见 chat.lisp）。
;;; 每行按 UI-BOTTOM-BAR-HEIGHT（1.8×字号）而不是 *STATUS-PANE-HEIGHT*（1.4×字号）：
;;; 后者比实际行盒矮，三行装不下时，光标走到第三行会触发视口向上滚，字符看起来
;;; 向上跳（用户 2026-12-23）。
;;; 2026-10-17 起外面多包了一张 composer 卡片（上下各 8 像素 + 1 像素边框），
;;; 所以这个数要再加上卡片的 18 像素；否则 vrack 只分到 3 行高，卡片底边会被裁掉。
(defparameter *chat-input-height* (+ (* 3 (ui-bottom-bar-height))
                                      (design-px base:+space-4+)))
;;; 面板底下那行状态（这一回合跑了多久 / 上一个回合的 token 用量）只占一行，见 chat.lisp。
;;;
;;; **不能照抄 *STATUS-PANE-HEIGHT***：那只有 1.4×字号 = 36 像素，而 26pt 字体的
;;; 行盒是 ascent 30.16 + descent 7.49 ≈ 37.65 像素 —— 状态行底部会被窗格下沿
;;; 裁掉（用户 2026-11-01 报「C-c C-c 打断下面似乎被挡住」）。这里多给 4 像素；
;;; *CHAT-SCROLL-HEIGHT* 会同步少 4 像素，面板总高不变。
(defparameter *chat-status-height*
  (+ *status-pane-height* (design-px base:+space-1+)))
(defparameter *chat-scroll-height*
  ;; 再留出输入卡片那 18 像素：chat rack 实际高度 = 对话区 + status + 输入卡片，
  ;; 不减这一笔时 rack 会顶到窗口底，把 minibuffer 挤到可视区外（启动时看不到）。
  (- (window-scroll-height) *chat-input-height* *chat-status-height*
     (design-px base:+space-4+)))
(defparameter *editor-pane-width* (- *window-width* *chat-panel-width*))

(defun make-chat-slot (column)
  "把聊天列（AI 状态栏 + 聊天面板那一竖列）装进一个可 0 宽裁剪的槽。"
  (let ((slot (eikonal.clim:make-pane 'eikonal.clim:clipping-slot-pane)))
    (eikonal.clim:sheet-adopt-child slot column)
    (let ((frame eikonal.clim:*application-frame*))
      (setf (frame-chat-slot frame) slot
            (app-root-pane (frame-chat-app frame)) slot))
    slot))

(defun make-info-slot (pane which)
  "把一段 info 行（chat-info / editor-info）装进可 0 宽裁剪的槽。"
  (let ((slot (eikonal.clim:make-pane 'eikonal.clim:clipping-slot-pane)))
    (eikonal.clim:sheet-adopt-child slot pane)
    (ecase which
      (:chat (setf (frame-chat-info-slot eikonal.clim:*application-frame*) slot))
      (:editor (setf (frame-editor-info-slot eikonal.clim:*application-frame*) slot)))
    slot))
