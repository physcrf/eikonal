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
(declaim (ftype (function (t) t) chat-header-model-name))
(declaim (ftype (function (t) t) editor-window window-buffer frame-breadcrumb))
;; 窗口位置（WINDOW-POSITION.LISP）比这个文件后加载（ASDF 顺序：gui → … →
;; window-position），而 EIKONAL 要读/写它 —— 先说一声，免得编译时当成没这个函数。
(declaim (ftype (function () t) read-window-position read-chat-column-width))
(declaim (ftype (function (t) t) restore-window-position-at-startup))
(declaim (ftype (function () t) flush-window-position))

(defparameter *window-width* (round (* +window-base-width+ *ui-scale*)))

;;; 1300 是文本区 + info + minibuffer 的总高。窗口顶部那条浏览器式标签栏已经去掉，
;;; 所以窗口高度就是这份内容的高度：开窗比带标签栏时矮一条，文本区像素高度不变。
;;; 缓冲区名现在由底部 info 窗格那条 mode line 承担（Emacs 惯例，见 DISPLAY-INFO）。
(defparameter *window-height* (round (* +window-base-height+ *ui-scale*)))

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
;;;
;;; **不是 1 像素**：这一条现在是拖动分隔条的抓取区，1 px 鼠标根本按不住。视觉上仍只是
;;; 中间一条 1 px 竖线（见 PANEL-SEPARATOR-PANE），左右留白让线看起来和以前一样细。
;;; 底栏那段分隔也用它，于是上下两条线在同一条竖线上。
(defparameter +panel-separator-width+ (max 6 (round (* 8 *ui-scale*))))

;;; 拖动分界线时两栏各自的最小宽度（0.7 档：聊天 252、编辑 224）。再窄聊天面板里的
;;; composer 与底栏就摆不下了；编辑区再窄正文没法读。
(defparameter +chat-column-min-width+ (max 200 (round (* 360 *ui-scale*))))
(defparameter +editor-column-min-width+ (max 180 (round (* 320 *ui-scale*))))

;; 底栏 / 顶栏 / 聊天状态行 / 面板图标共用的字体：界面文字的比例字体，不是正文的
;; 等宽网格（见 ui-scale.lisp 的 *UI-TEXT-STYLE* 与 ui-font.lisp）。
(defparameter *info-pane-text-style*
  *ui-text-style*)

(defclass info-pane (eikonal.esclados.info-pane:info-pane)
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
        (eikonal.esclados.utils:name buffer))))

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

(defparameter +status-bar-side-pad+ (round (* 10 *ui-scale*)))
(defparameter +status-bar-gap+ (round (* 8 *ui-scale*)))
(defparameter +status-bar-icon-size+ (max 16 (round (* 22 *ui-scale*)))
  "界面 chrome 小图标的边长（像素）：底部 info 栏、面包屑、顶栏共用这一个数。

来路：一直是 12（0.7 档被 MAX 兜到 10），而 UI 字号是 20（0.7 档 14）——图标比汉字
小一号还多。16 网格上 SIZE 12 时坐标落在 1.875 / 4.125 这种半像素上，描边压成 1px，
圆角矩形和内线糊成一团：用户 2026-12-05 报「info 栏的 emoji 有点小，放大一点」「编辑
面板 info 栏的 emoji 似乎显示错误」，就是这一处。

现在取顶栏 +AI-STATUS-ICON-SIZE+ 那个尺寸（那边 2026-10-25 已经按「图标身量约等于
正文」调过），两边同一个真源，免得再各写一个数（EIKONAL.EDITOR.BASE::+AI-STATUS-
ICON-SIZE+ 就是它）。底条 1.8 × 字号高、面包屑 34 × scale，22 都放得下。")
(defparameter +status-bar-separator+ "  ·  ")
(defparameter +status-bar-dot-size+ (max 5 (round (* 7 *ui-scale*))))

(defun status-bar-ink (face fallback)
  "状态栏某一段的墨色：优先主题 face，取不到用 FALLBACK。"
  (or (with-noted-errors () (eikonal.theme:face-ink face :foreground nil))
      fallback))

(defun status-bar-text-width (pane text &optional (style *ui-text-style*))
  "TEXT 在这一段字号下有多宽；量不到按半角估算（同 AI-STATUS-TEXT-WIDTH）。"
  (or (with-noted-errors ()
        (eikonal.clim:with-text-style (pane style)
          (eikonal.clim:stream-string-width pane text)))
      (* (length text) (round (* 0.5 *font-size*)))))

(defun status-bar-visible-width (pane)
  "这一行实际看得见的宽度：窗格页宽与「窗口右缘 - 窗格左沿」取小。"
  (or (editor-info-visible-width pane)
      (with-noted-errors () (round (eikonal.clim:bounding-rectangle-width pane)))
      0))

(defun draw-status-bar-text (pane text x y ink &key (align-x :left))
  (eikonal.clim:with-drawing-options (pane :ink ink :text-style *ui-text-style*)
    (eikonal.clim:draw-text* pane text x y :align-x align-x :align-y :center)))

(defun draw-status-bar-separator (pane x y)
  (draw-status-bar-text pane +status-bar-separator+ x y
                        (status-bar-ink :shadow eikonal.clim:+gray60+)))

(defun draw-status-bar-dot (pane cx cy diameter ink)
  (eikonal.clim:draw-circle* pane cx cy (/ diameter 2) :filled t :ink ink))

(defun draw-status-bar-document-icon (pane x y size ink)
  "文件线稿（兼容旧调用点）：转发到共用的 DRAW-UI-ICON `:document`。

图标都在 16×16 网格上画（见 UI-ICONS.LISP），线宽随 SIZE 缩放，不随字体的粗细走。"
  (draw-ui-icon pane :document x y size :ink ink))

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
  "状态栏/面包屑的首图标：文档（写字板）、文件夹、终端还是代码。

树文档、临时缓冲区、普通文本都落到 `:document`；dired 是文件夹；shell/vterm 是终端；
lisp/python/code 这类**源码缓冲区**是 `:code`。判据见 `STATUS-ICON-FOR`。"
  (let* ((window (with-noted-errors () (editor-window frame)))
         (session (and window (document-surface-session window)))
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

(defun draw-chat-status-bar (frame pane)
  "底部左侧那一半：状态点 + 目录，模型名右对齐。

编辑区展开时聊天那一半只有 560（0.7 档 392）宽，只画模型名 + 思考强度；目录让给
右边编辑那一半 —— 老行为，只是现在靠像素量、不靠空格凑。"
  (let* ((session (or (frame-chat-session frame)
                      (with-noted-errors ()
                        (eikonal.chat:chat-session-for-anchor
                         (uiop:ensure-directory-pathname (uiop:getcwd))))))
         (width (status-bar-visible-width pane))
         (height (or (with-noted-errors ()
                       (round (eikonal.clim:bounding-rectangle-height pane)))
                     0))
         (y (floor height 2))
         (pad +status-bar-side-pad+)
         (icon +status-bar-icon-size+)
         (dot +status-bar-dot-size+)
         (text-x (+ pad icon +status-bar-gap+))
         (model (and session (chat-header-model-name session)))
         (ink-main (status-bar-ink :mode-line eikonal.clim:+gray20+))
         (ink-muted (status-bar-ink :shadow eikonal.clim:+gray40+)))
    ;; 聊天气泡当「这是对话的状态栏」的标记；状态点缩成右上角的小徽标，
    ;; 跑着/等审批/闲置仍靠颜色区分，但不再是一颗孤零零的圆点。
    (draw-ui-icon pane :chat pad (- y (floor icon 2)) icon :ink ink-muted)
    (draw-status-bar-dot
     pane (+ pad icon -2) (+ (- y (floor icon 2)) 2) dot
     (chat-status-dot-ink session))
    ;; 窄条看**实际宽度**，不看编辑区开没开：分界线现在能拖，聊天列可能比默认的
    ;; 392 宽得多（编辑区开着也可能够摆下目录）。低于约 660@1.0 只写模型名。
    (if (< width (round (* 660 *ui-scale*)))
        ;; 窄条：状态点 + 模型名（放不下就截）。
        (let ((room (- width text-x pad)))
          (when (and model (plusp room))
            (let ((text (chat-fit-text pane model room)))
              (when text
                (draw-status-bar-text pane text text-x y ink-main)))))
        ;; 宽条：左边目录，模型名右对齐。
        (let* ((model-width (and model (status-bar-text-width pane model)))
               (model-x (and model-width
                             (let ((x (- width pad model-width)))
                               (and (>= x text-x) x))))
               (left-room (or (and model-x (- model-x text-x +status-bar-gap+))
                              (- width text-x pad))))
          (when model-x
            (draw-status-bar-text pane model model-x y ink-main))
          (when (and left-room (plusp left-room))
            (let ((text (with-noted-errors ()
                          (eikonal.clim:with-text-style (pane *ui-text-style*)
                            (chat-fit-directory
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
  (let ((layout (document-surface-layout pane))
        (caret (document-surface-caret pane)))
    (when (and layout caret)
      (multiple-value-bind (x y)
          (document-surface-caret-pixels
           pane layout
           (doc:document-position-index caret)
           (doc:document-position-offset caret)
           nil caret)
        (declare (ignore x))
        (let* ((index (eikonal.typesetting:layout-line-index layout))
               (line (eikonal.typesetting:line-index-line-number-at-y index y)))
          (and line (1+ line)))))))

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

(defun editor-status-segments (frame)
  "底部编辑半段：(values PATH MODE MINOR CURSOR MODIFIED)；没东西可画就全 NIL。"
  (when (typep frame 'eikonal)
    (let* ((window (editor-window frame))
           (session (and window (document-surface-session window)))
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
                  (and line (format nil "L~d" line))))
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

(defun draw-editor-status-bar (frame pane)
  "底部右侧那一半：图标 + 路径在左，行:列、minor modes、模式在右。

buffer 显示 `行:列`；tree 文档（`.eikon` / `.md`）显示排版后的视觉行 `L42` ——
树文档正文常是一个/几个对象，按节点数逻辑行没有意义。

右边从右往左排（模式最靠右），左边再用剩下的宽度截路径：路径是识别「这是哪块缓冲区」
的第一信息，但模式与行:列不能被它挤掉。"
  ;; F4：每次状态栏重画顺手记一条进程资源样本（内部 30s 节流）；GUI-RESOURCES
  ;; 在 help 系统里加载，所以这里用 fboundp + funcall 避免跨系统编译警告。
  (when (fboundp 'record-resource-sample)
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
               (pad +status-bar-side-pad+)
               (right (- width pad))
               (ink-main (status-bar-ink :mode-line eikonal.clim:+gray20+))
               (ink-muted (status-bar-ink :shadow eikonal.clim:+gray40+))
               (ink-faint (status-bar-ink :mode-line-inactive eikonal.clim:+gray60+))
               (separator-width (status-bar-text-width pane +status-bar-separator+)))
          ;; 右：模式（最右）
          (let* ((mode-width (status-bar-text-width pane mode))
                 (mode-x (- right mode-width)))
            (when (>= mode-x pad)
              (draw-status-bar-text pane mode mode-x y ink-main)
              (setf right mode-x)))
          ;; 右：行:列
          (when (and cursor (plusp (length cursor)))
            (let* ((cursor-width (status-bar-text-width pane cursor))
                   (x (- right separator-width cursor-width)))
              (when (>= x pad)
                (draw-status-bar-separator pane (- right separator-width) y)
                (draw-status-bar-text pane cursor x y ink-muted)
                (setf right x))))
          ;; 右：minor modes
          (when (and minor (plusp (length minor)))
            (let* ((text (format nil "~{~a~^, ~}" minor))
                   (text-width (status-bar-text-width pane text))
                   (x (- right separator-width text-width)))
              (when (>= x pad)
                (draw-status-bar-separator pane (- right separator-width) y)
                (draw-status-bar-text pane text x y ink-faint)
                (setf right x))))
          ;; 右：被 WITH-NOTED-ERRORS 吞掉的错误数（B9）。点开看现场走
          ;; M-x show-error-inbox；这里只保证「不静默」。
          (let ((errors (eikonal.conditions:error-inbox-count)))
            (when (plusp errors)
              (let* ((text (format nil "错误 ~d" errors))
                     (text-width (status-bar-text-width pane text))
                     (x (- right separator-width text-width)))
                (when (>= x pad)
                  (draw-status-bar-separator pane (- right separator-width) y)
                  (draw-status-bar-text pane text x y
                                        (status-bar-ink :error eikonal.clim:+red+))
                  (setf right x)))))
          ;; 左：图标 + 路径 + 已修改点
          (let* ((icon +status-bar-icon-size+)
                 (text-x (+ pad icon +status-bar-gap+))
                 (room (- right text-x +status-bar-gap+)))
            (draw-ui-icon pane (status-icon-kind frame) pad (- y (floor icon 2))
                          icon :ink ink-faint)
            (when (and room (plusp room))
              (let ((text (chat-fit-text pane path room)))
                (when text
                  (draw-status-bar-text pane text text-x y ink-main)
                  (when modified
                    (let* ((dot (max 4 (round (* 5 *ui-scale*))))
                           (dot-x (+ text-x
                                     (status-bar-text-width pane text)
                                     +status-bar-gap+)))
                      (when (< (+ dot-x dot) right)
                        (draw-status-bar-dot
                         pane (+ dot-x (/ dot 2)) y dot
                         (status-bar-ink :link eikonal.clim:+blue+)))))))))))))

(defun display-editor-info (frame pane)
  "底部 info 条**右半边**：图标 + 缓冲区路径，右侧是行:列、minor modes 与主模式。

- 临时缓冲区（*scratch*）写名字；明确打开文件/文件夹才写路径；
- tree 文档写 document 路径与 session 主模式；
- 不跟 PRESENT-WINDOW 走：字在聊天输入框里时，这块仍显示编辑窗格在看什么。"
  (draw-editor-status-bar frame pane))

(defun refresh-info-pane (frame pane)
  "PANE 是已经挂上帧的 info 窗格就立刻重画它；不在帧里就什么也不做。"
  (when (and pane (eikonal.clim:sheet-grafted-p pane))
    (eikonal.clim:redisplay-frame-pane frame pane :force-p t)))

(defun refresh-editor-info-pane (&optional (frame eikonal.clim:*application-frame*))
  "只重画底部**编辑**那一半：路径、行号、模式、错误数。

上下移动命令在命令边界关掉了整帧重画（见 EIKONAL.ESCLADOS.FRAME:
COMMAND-INHIBITS-FRAME-REDISPLAY-P），命令自己只重画 surface，底部那行 `L<n>`
于是停在旧值；编辑区左右走的是另一条命令（不在抑制表里），所以按一下左右就又
刷新了（用户 2026-12-04 报）。这里只清一个几十像素高的窗格，按键成本可以忽略
（`dev/probes/check-status-line.lisp` 记 p95）。"
  (when (typep frame 'eikonal)
    (refresh-info-pane frame (frame-editor-info frame))))

(defun refresh-info-panes (&optional (frame eikonal.clim:*application-frame*))
  "重画底部两段 info；打开文件/切缓冲区后调用，别等下一次整帧刷新才更新。

打开 tree 文档只换 window 的 session，不会自动让 info 窗格过期；不显式刷一次的话
底部会保留上一个缓冲区的名字，或者空白（2026-11-16 GUI 审查 §1.3）。"
  (when (typep frame 'eikonal)
    (dolist (pane (list (frame-chat-info frame)
                        (frame-editor-info frame)
                        (frame-breadcrumb frame)))
      (refresh-info-pane frame pane))))

;;; ---------------------------------------------------------------------------
;;; 面包屑：编辑区顶部一条路径分段
;;; ---------------------------------------------------------------------------

(defparameter +breadcrumb-height+ (max 18 (round (* 34 *ui-scale*)))
  "面包屑条的高度（0.7 档 24 px：14 px 的字上下各留 5 px）。")

(defparameter +breadcrumb-separator+ "  ›  "
  "分段之间的分隔符。")

(defclass breadcrumb-pane (eikonal.clim:application-pane)
  ()
  (:default-initargs
   :background eikonal.clim:+white+
   :height +breadcrumb-height+
   :max-height +breadcrumb-height+
   :min-height +breadcrumb-height+
   :display-function 'display-breadcrumb
   :display-time t
   :end-of-line-action :allow
   :end-of-page-action :allow)
  (:documentation
   "编辑区顶部那条路径面包屑；宽度由 PLACE-WINDOWS 跟着编辑区摆，编辑区收起时宽 0。"))

(defun breadcrumb-path-parts (path)
  "把路径拆成面包屑分段：HOME 缩成 `~`，段太多时中间换成 `…`（保留最后 5 段）。"
  (let* ((full (namestring (uiop:ensure-pathname path)))
         (home (namestring (user-homedir-pathname)))
         (display (if (and home
                           (plusp (length home))
                           (<= (length home) (length full))
                           (string= home full :end2 (length home)))
                      (concatenate 'string "~" (subseq full (1- (length home))))
                      full))
         (parts (remove "" (uiop:split-string display :separator '(#\/))
                        :test #'string=)))
    (cond
      ((null parts) (list display))
      ((> (length parts) 6) (append (list "…") (last parts 5)))
      (t parts))))

(defun dired-directory-of-document (document)
  "DOCUMENT 是 dired 临时页的树文档时给它的目录；否则 NIL。

DIRED.LISP 比本文件晚加载（它在临时页那一层），所以用符号查访问器，避免编译期
把 GUI 拴到 dired 上。"
  (let ((of-document (and (fboundp 'dired-of-document)
                          (symbol-function 'dired-of-document)))
        (directory-of (and (fboundp 'dired-document-directory)
                           (symbol-function 'dired-document-directory))))
    (when (and document of-document directory-of)
      (let ((dired (ignore-errors (funcall of-document document))))
        (and dired (ignore-errors (funcall directory-of dired)))))))

(defun breadcrumb-parts (frame)
  "编辑区当前对象的面包屑分段；没有可显示的对象给 NIL。"
  (when (typep frame 'eikonal)
    (let* ((window (editor-window frame))
           (session (and window (document-surface-session window)))
           (document (and session (base:session-document session))))
      (cond
        ((null window) nil)
        ((and document (not (typep document 'base:buffer)))
         (let ((path (with-noted-errors () (base:document-pathname document))))
           (cond
             (path (breadcrumb-path-parts path))
             ;; dired 页的树文档没有路径，但有目录：面包屑写目录而不是 <tree document>。
             ((dired-directory-of-document document)
              (breadcrumb-path-parts (dired-directory-of-document document)))
             (t (list "<tree document>")))))
        (t
         (let* ((buffer (window-buffer window))
                (path (and buffer (with-noted-errors () (buffer-filepath buffer)))))
           (cond
             (path (breadcrumb-path-parts path))
             (buffer (list (eikonal.esclados.utils:name buffer)))
             (t (list "<no buffer>")))))))))

(defun display-breadcrumb (frame pane)
  "画面包屑：图标 + 分段；最后一段（文件名）用正文墨色，其余灰色。

放不下时先保留「第一段 + … + 最后两段」；再放不下就只画最后一段并截断。"
  (let* ((parts (breadcrumb-parts frame))
         (width (status-bar-visible-width pane))
         (height (or (with-noted-errors ()
                       (round (eikonal.clim:bounding-rectangle-height pane)))
                     +breadcrumb-height+))
         (y (floor height 2))
         (pad +status-bar-side-pad+)
         (icon +status-bar-icon-size+)
         (ink-main (status-bar-ink :mode-line eikonal.clim:+gray20+))
         (ink-muted (status-bar-ink :shadow eikonal.clim:+gray40+))
         (ink-faint (status-bar-ink :mode-line-inactive eikonal.clim:+gray60+))
         (sep-width (status-bar-text-width pane +breadcrumb-separator+)))
    (if (or (null parts) (not (plusp width)))
        (format pane "")
        (let* ((budget (- width pad pad icon +status-bar-gap+))
               (widths (mapcar (lambda (part) (status-bar-text-width pane part)) parts))
               (total (loop for w in widths sum w into sum
                            finally (return (+ sum (* sep-width (max 0 (1- (length parts)))))))))
          ;; 太长：先「第一段 › … › 最后两段」，还长就只剩最后一段。
          (when (> total budget)
            (setf parts (if (> (length parts) 3)
                            (append (list (first parts) "…")
                                    (last parts 2))
                            parts)
                  widths (mapcar (lambda (part) (status-bar-text-width pane part)) parts)
                  total (loop for w in widths sum w into sum
                              finally (return (+ sum (* sep-width
                                                         (max 0 (1- (length parts)))))))))
          (draw-ui-icon pane (status-icon-kind frame) pad (- y (floor icon 2))
                        icon :ink ink-faint)
          (let ((x (+ pad icon +status-bar-gap+))
                (room (max 0 (- width pad))))
            (loop for part in parts
                  for first = t then nil
                  for last = (eq part (car (last parts)))
                  do (unless first
                       (draw-status-bar-text
                        pane +breadcrumb-separator+ x y ink-faint)
                       (incf x sep-width))
                     (let* ((max-width (max 0 (- room (- x pad))))
                            (text (if (and last
                                           (> (status-bar-text-width pane part)
                                              max-width))
                                      (chat-fit-text pane part max-width)
                                      part)))
                       (when text
                         (draw-status-bar-text
                          pane text x y (if last ink-main ink-muted))
                         (incf x (status-bar-text-width pane text))))))))))

(defparameter *minibuffer-pane-text-style*
  (eikonal.clim:make-text-style :fix :roman *font-size*))

(defclass minibuffer-pane (eikonal.esclados.minibuffer:minibuffer-pane)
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

