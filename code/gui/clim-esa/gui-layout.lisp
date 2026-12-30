;;; 主窗格几何与启动 session。
;;;
;;; CLIPPING-SLOT-PANE 已收进 EIKONAL.CLIM（CG1.6，见 panes/composition.lisp），
;;; 本文件不再定义 pane 类，只留 frame 的启动/布局辅助。
(cl:in-package #:eikonal.editor.base)

;; PAGE-POSITION.LISP（files 系统，较晚加载）在启动 session 造好后恢复上次位置。
(declaim (ftype (function (t &key (:path t)) t) restore-session-page-position))

;;; ---------------------------------------------------------------------------
;;; 通用的外层“视口槽”
;;; ---------------------------------------------------------------------------
;;;
;;; `EIKONAL.CLIM:CLIPPING-SLOT-PANE`（CG1.6）：槽可以为 0 宽，child 保持自然
;;; 宽度并被 region 裁剪。类与 compose/allocate 已从本文件移到 CLIM——
;;; 它是通用 pane 机制，应用不再引用 `EIKONAL.CLIM.INTERNALS::` 的 mixin。
(defvar *startup-file-opened-p* nil
  "EIKONAL_OPEN_FILE 是否已经处理过（启动时新建缓冲区也算处理过）。")

(defun make-startup-main-session (frame)
  "FRAME 初始主 session：`eikonal FILE` 有文件就打开它，否则 scratch。

树文档（`.md` / `.eikon`）在布局阶段就把 reader 读出来的 document 装成 session，
不能等 redisplay 里 SHOW-BUFFER：那时窗格还没建好（用户 2026-11-25 报
`eikonal quapi.eikon` 只看到 scratch/fundamental）。"
  (declare (ignore frame))
  (let* ((startup (uiop:getenv "EIKONAL_OPEN_FILE"))
         (path (and startup (pathname startup))))
    (cond
      ((null path)
       (base:make-buffer-document-session
        (base:make-scratch-buffer :mode (default-scratch-mode))))
      ((not (probe-file path))
       (let ((buffer (base:make-scratch-buffer :mode (default-scratch-mode))))
         (setf (eikonal.clim.esa.utils:name buffer) (file-namestring path)
               (buffer-filepath buffer) path
               *startup-file-opened-p* t)
         (base:make-buffer-document-session buffer)))
      ((base:find-file-opener-for-pathname path)
       ;; 这种后缀由包的打开器负责（如 PDF 查看器）；它要等窗格建好才能显示，
       ;; 所以先给空白 session，首帧后由 OPEN-STARTUP-FILE 走 OPEN-PATH 打开。
       (base:make-buffer-document-session
        (base:make-scratch-buffer :mode (default-scratch-mode))))
      (t
       (handler-case
           (let ((format (base:document-format-for-path path)))
             (if (and format (base:tree-document-format-p path))
                 (let* ((document (base:tree-document-load path))
                        (mode (and format
                                   (base:find-mode
                                    (eikonal.file-io:document-format-mode-for-document
                                     format document))))
                        (session (base:make-document-session
                                  document
                                  :mode mode
                                  :backend :tree
                                  :read-only (or (base:tree-document-read-only-p document)
                                                 (not (file-writable-p path))))))
                   (restore-session-page-position session :path path)
                   (setf *startup-file-opened-p* t)
                   session)
                 (let* ((object (base:make-object path :kind :file))
                        (buffer (make-file-buffer object))
                        (session (base:make-buffer-document-session
                                  buffer :mode (base:buffer-mode buffer))))
                   (restore-session-page-position session :path path)
                   (setf *startup-file-opened-p* t)
                   session)))
         (error ()
           ;; 坏页面/空页面：退回普通文件缓冲区（内容仍可读），最后才是 scratch。
           (handler-case
               (let* ((object (base:make-object path :kind :file))
                      (buffer (make-file-buffer object))
                      (session (base:make-buffer-document-session
                                buffer :mode (base:buffer-mode buffer))))
                 (restore-session-page-position session :path path)
                 (setf *startup-file-opened-p* t)
                 session)
             (error ()
               (let ((buffer (base:make-scratch-buffer :mode (default-scratch-mode))))
                 (setf (eikonal.clim.esa.utils:name buffer) (file-namestring path)
                       (buffer-filepath buffer) path
                       *startup-file-opened-p* t)
                 (base:make-buffer-document-session buffer))))))))))

(eikonal.clim:define-application-frame eikonal (eikonal.clim.esa.frame:frame-mixin
                                        eikonal.clim:standard-application-frame)
  ((chat-app :reader frame-chat-app :initform nil
             :documentation "frame 唯一的 Chat app 单例；见 TOP-LEVEL-APPS.LISP。")
   (editor-app :reader frame-editor-app :initform nil
               :documentation "frame 唯一的 Editor app 单例；见 TOP-LEVEL-APPS.LISP。")
   (focus-manager :accessor frame-focus-manager :initform nil
                  :documentation
                  "FM2 全局焦点管理器：frame root + 每个 surface pane 的保存位置/
history。懒建；active pane 是唯一 active context。")
   ;; FM1.3：OS/frame 焦点。CLIM 目前只在 focus-gained 发事件，focus-lost 被忽略；
   ;; 这里先存状态，失焦暂停 IME/blink 等 FM1.3 后续接。
   (os-focus-state :accessor frame-os-focus-state :initform :active
                   :documentation "OS 焦点：:active / :inactive（F4.4 起不含可见性）。")
   (visibility :accessor frame-visibility :initform :visible
                     :documentation "可见性：:visible/:obscured/:minimized/:hidden；与焦点正交。")
   ;; 当前这一轮补全（见 COMPLETION.LISP）。会话活着时按键查 completion-table，
   ;; 候选框由 VIEW 画在光标下面；NIL 表示没有会话。
   (completion-session :accessor frame-completion-session :initform nil
                       :documentation "正在进行的补全会话，或 NIL（见 COMPLETION.LISP）。")
   ;; 会话变化后要重画的窗格。命令执行期间只记下来，等命令循环把视口挪到光标之后再
   ;; 强制重画一次 —— 否则候选框会按**挪动前**的坐标画一版，滚动/布局再把它挪走，
   ;; 屏幕上就留下两份。
   (completion-repaint-pane :accessor frame-completion-repaint-pane :initform nil
                            :documentation "补全会话变化后待重画的窗格，或 NIL。")
   (help-full-window-p :accessor frame-help-full-window-p :initform nil
                       :documentation "帮助页临时占满整窗：聊天列不拆树，只在几何上压成 0 宽。")
   ;; 上一次布局用的窗口 (宽 高)：窗口被窗口管理器缩放时按它判断尺寸是否真变了
   ;; （见 WINDOWS.LISP 的 ON-WINDOW-RESIZE）。:MOVED 那类事件很频繁，每次都全量重排会拖慢拖动。
   (window-size :accessor frame-window-size
                :initform (list *window-width* *window-height*)
                :documentation "上一次布局用的窗口 (宽 高)；用来挡住尺寸没变的配置事件。")
   (panel-separator :accessor frame-panel-separator :initform nil
                    :documentation
                    "聊天面板与编辑区之间的竖分界线（可拖动的 6 px 抓取槽，中间 1 px 线；
编辑区收起时宽 0。见 +PANEL-SEPARATOR-WIDTH+ / PANEL-SEPARATOR-PANE）。")
   (info-separator :accessor frame-info-separator :initform nil
                   :documentation "底部 info 条中间那条竖分界（宽度跟主分界线一致）。")
   (chat-layout-main :accessor frame-chat-layout-main :initform nil
                     :documentation "主行（聊天列 | 分界线 | 编辑区）的父 pane 句柄。")
   (chat-layout-info-row :accessor frame-chat-layout-info-row :initform nil
                         :documentation "底部 info 行（左段 | 分界 | 右段）的父 pane 句柄。")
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
                :documentation "PENDING-EDITOR-READ，或 NIL。")
   ;; 读取请求排队：FRAME-EDITOR-READ 是正在等 frame 线程处理/正在跑的那个，
   ;; 这里按 FIFO 放下一条。以前第二个请求直接报“编辑器正忙”，
   ;; 让可恢复的等待变成 agent 的失败。
   (editor-read-queue :accessor frame-editor-read-queue :initform '()
                      :documentation "等待的 PENDING-EDITOR-READ 队列（FIFO）。")
   ;; 读桥的观测环：请求、进入 frame 线程、thunk 结束、超时/取消，以及当时的
   ;; frame 命令。只在内存里保留有界条数，供 debug-report 和探针取证。
   (editor-bridge-trace :accessor frame-editor-bridge-trace :initform '()
                        :documentation "最新在前（有界）的编辑器读桥事件。")
   (current-command :accessor frame-current-command :initform nil
                    :documentation "frame 线程正在执行的命令符号，或 NIL。")
   (current-command-started :accessor frame-current-command-started :initform nil
                            :documentation "CURRENT-COMMAND 开始的 internal real time。"))
  ;; 应用名（窗口标题、窗口管理器里的名字）：默认取 frame 类名 EIKONAL → "Eikonal"，
  ;; 这里显式写成 Eikonal。标题不再带 git hash；要确认跑的是哪份源码，看
  ;; `M-x eikonal.editor.platform:image-status` 或进程命令行，不要靠窗口标题。
  (:pretty-name "Eikonal")
  ;; 聊天列顶上那条不再是菜单栏：用户 2026-10-22 要把它换成 AI 状态栏（身份 / 模式 /
  ;; 模型 / 子代理 / 后台任务 / 回合状态，见 AI-STATUS-BAR.LISP）。所以这里是 NIL，
  ;; 不要再给 BUFFER-MENU 之类填菜单。缓冲区切换仍有 C-x b、C-M-N / C-M-W、C-x C-f
  ;; 这些键，不依赖那条菜单。
  (:menu-bar nil)
  ;; TB1 恢复了编辑区顶部的标签条（默认始终显示，一张也显示）；它是 frame 标签表的
  ;; 投影，见 TABS.LISP / TAB-BAR.LISP。切页仍走 C-x b / C-TAB / C-x C-f 等命令。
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
    (let ((pane (eikonal.clim:make-pane 'eikonal.editor.surface:document-surface-pane
                                        :name 'stuff
                                        :display-function 'eikonal.editor.surface:document-surface-display
                                        :width eikonal.clim:+fill+
                                        :height eikonal.clim:+fill+)))
      ;; 有 `eikonal FILE` 时这一步就把文件读成 session（树文档直接装 document）；
      ;; 没有文件才是 scratch。
      (let ((session (make-startup-main-session eikonal.clim:*application-frame*)))
        (setf (eikonal.editor.base:document-surface-session pane) session
              (frame-main-surface-session eikonal.clim:*application-frame*) session)
        ;; `eikonal mnd.eikon` 这一路不经过 OPEN-PATH：打开后光标默认停到第一行生成
        ;; 编号「1」上。此刻窗格还没 graft/排版，只记待办，第一次 DISPLAY 兑现。
        (eikonal.editor.surface:document-surface-defer-starting-prefix pane))
      ;; 编辑面不显示行号（2026-12-01）：line-numbers-p 默认 NIL，gutter 宽度随之为 0。
      ;; 绘制/宽度代码仍在（DOCUMENT-SURFACE-GUTTER-WIDTH），要恢复就显式置 T。
      (setf (eikonal.clim.esa.frame:windows eikonal.clim:*application-frame*) (list pane))
      (let ((rack (eikonal.clim:make-pane 'eikonal.clim:manual-hrack-pane :width *editor-pane-width*))
            (group (eikonal.clim:make-pane 'hrack-pane)))
        ;; 不套 scroller：document surface 自己按滚动偏移画（聊天 surface 也是这么摆的），
        ;; 套一层 scroller 反而让 CLIM 用 viewport 的首选宽 400 去压 surface。
        (eikonal.clim:sheet-adopt-child group pane)
        (eikonal.clim:sheet-adopt-child rack group)
        (setf (frame-split-rack eikonal.clim:*application-frame*) rack)
        rack)))
   ;; 左侧常驻的聊天面板（逻辑见 chat.lisp）：对话区 + 输入框，竖着摞在 MAKE-CHAT-RACK
   ;; 造的那个 rack 里。
   (chat (%chat-call "MAKE-CHAT-RACK" eikonal.clim:*application-frame*))
   ;; 面板与编辑区之间的竖分界线。编辑区默认收着，所以开局宽度就是 0；C-x e / Escape
   ;; 打开编辑区时由 SYNC-PANE-WIDTHS 放到 +PANEL-SEPARATOR-WIDTH+。
   (separator
    (let* ((visible (frame-editor-visible-p eikonal.clim:*application-frame*))
           (width (if visible (ui-panel-separator-width) 0))
           (pane (eikonal.clim:make-pane
                  'panel-separator-pane
                  :role :page
                  :width width
                  :min-width width
                  :max-width width
                  ;; 必须给**具体**高度：+FILL+ 放进 VERTICALLY 的顶层会让整帧高度算成
                  ;; 1e18（实测 set-mirror-geometry 直接报 unsigned-byte 44 溢出）。
                  :height (editor-scroll-height)
                  :min-height (editor-scroll-height)
                  :max-height (editor-scroll-height)
                  :display-time nil)))
      (setf (frame-panel-separator eikonal.clim:*application-frame*) pane)
      pane))
   (tab-bar
    (let ((pane (eikonal.clim:make-pane 'tab-bar-pane)))
      (setf (frame-tab-bar eikonal.clim:*application-frame*) pane)
      pane))
   (editor-column
    ;; 编辑区那一列：标签条 + split rack（dired 临时页会把下半的摘要窗格也挂进来）。
    ;; 留着这一层是因为 windows-tree / dired 都按它拆接树；标签条只在需要时占高度，
    ;; 几何在 WINDOWS-LAYOUT.LISP 里按 TAB-BAR-HEIGHT-FOR-FRAME 算。
    ;;
    ;; **不能引用 WINDOW 这个名字**：:PANES 的各条之间没有词法绑定
    ;; （实测 UNBOUND-VARIABLE）。这里从 frame 槽里取（前面的条目已经设好）。
    (let ((column (eikonal.clim:make-pane 'vrack-pane))
          (tab-bar (frame-tab-bar eikonal.clim:*application-frame*))
          (rack (frame-split-rack eikonal.clim:*application-frame*)))
      (when tab-bar
        (eikonal.clim:sheet-adopt-child column tab-bar))
      (eikonal.clim:sheet-adopt-child column rack)
      (let ((frame eikonal.clim:*application-frame*))
        (setf (frame-editor-column frame) column
              (app-root-pane (frame-editor-app frame)) column))
      column))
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
           (width (if visible (ui-panel-separator-width) 0))
           (height (if visible (ui-bottom-bar-height) 0))
           (pane (eikonal.clim:make-pane
                  'panel-separator-pane
                  :role :bar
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
                         (ui-panel-separator-width))
                      0))
           (height (if visible (ui-bottom-bar-height) 0))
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
   ;; 迷你缓冲用界面族（字号仍按正文那档，见 MINIBUFFER-TEXT-STYLE）。
   (minibuffer (eikonal.clim:make-pane 'minibuffer-pane
                                       :width *window-width*
                                       :text-style (minibuffer-text-style))))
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
                editor-column)
              (eikonal.clim:horizontally ()
                (make-info-slot chat-info :chat)
                info-separator
                (make-info-slot editor-info :editor))
              minibuffer)))
  (:top-level (top-level)))

;;; ---------------------------------------------------------------------------
;;; CG1.2：非阻塞 notify（状态行/迷你缓冲）+ 回调
;;; ---------------------------------------------------------------------------
;;;
;;; CLIM 的 NOTIFY-USER 默认开一个模态 frame 并 RUN-FRAME-TOP-LEVEL。编辑器主
;;; frame 上带 `:async t` 时改成往迷你缓冲写一行、立即返回；`:callback` 收到
;;; 返回的 exit-box action。没有 `:async` 时仍走 CLIM 的同步对话框（call-next-method）。

(defmethod eikonal.clim:notify-user ((frame eikonal) message
                                     &rest args
                                     &key async callback
                                     &allow-other-keys)
  (if (not async)
      (let ((clean (loop for (key value) on args by #'cddr
                         unless (member key '(:async :callback))
                           append (list key value))))
        (apply #'call-next-method frame message clean))
      (let* ((exit-boxes (getf args :exit-boxes '((:exit "OK"))))
             (action (or (caar exit-boxes) :exit)))
        (display-message "~a" message)
        (when callback
          (funcall callback action))
        action)))

(defun notify (message &key exit-boxes callback)
  "Show MESSAGE without blocking the command; return the exit-box action.

This is the non-modal counterpart of `eikonal.clim:notify-user` on the editor
frame (CG1.2): the message goes to the minibuffer and CALLBACK, when supplied,
runs immediately with the action derived from EXIT-BOXES (default `:exit`).
"
  (eikonal.clim:notify-user eikonal.clim:*application-frame* message
                            :async t
                            :exit-boxes (or exit-boxes '((:exit "OK")))
                            :callback callback))

;;; ---------------------------------------------------------------------------
;;; CG1.2：单字段 inline 表单（accepting-values）
;;; ---------------------------------------------------------------------------
;;;
;;; `ASK` 是 accepting-values 在编辑器里的最小入口：一个字符串字段、CLIM 的
;;; inline 表单（不另开 frame），返回值是用户确认后的字符串。`:auto-submit` 是
;;; 探针/测试用的——表单一显示就排一个 submit 事件，便于离屏验证返回路径。

(defun %accept-field (pane type prompt default view)
  (let ((args (list :stream pane :prompt prompt
                    :default default :insert-default t)))
    (when view
      (setf args (append args (list :view view))))
    (apply #'eikonal.clim:accept type args)))

(defun ask-field-prompt (field style)
  "Prompt shown for FIELD; :COMPACT uses the field name instead of the long text."
  (if (eq style :compact)
      (format nil "~(~a~): " (getf field :name))
      (getf field :prompt)))

(defun ask-field-value (pane field &optional style)
  "Accept one ASK-FIELDS field on PANE; handles :BOOLEAN and :PATHNAME.

BOOLEAN uses a member-alist so the field renders as Yes/No and returns T/NIL;
PATHNAME accepts a string and parses it with UIOP.  Other types go straight to
ACCEPT with the field's presentation type and default.
"
  (let ((type (getf field :type 'string))
        (prompt (ask-field-prompt field style))
        (default (getf field :default))
        (view (getf field :view)))
    (cond
      ((eq type :boolean)
       (%accept-field pane
                      '(eikonal.clim:member-alist (("Yes" . t) ("No" . nil)))
                      prompt default view))
      ((eq type :pathname)
       (let ((string (%accept-field pane 'string prompt
                                    (if default (namestring default) "")
                                    view)))
         (uiop:parse-native-namestring string)))
      (t
       (%accept-field pane type prompt default view)))))

(defun %ask-fields-once (fields &key auto-submit timeout style cancel-predicate)
  "Run one inline ACCEPTING-VALUES form for FIELDS; see ASK-FIELDS.

CANCEL-PREDICATE, when supplied, is polled every 0.2s; a true value cancels the
form (used by the question panel's abort/timeout path).
"
  (let* ((frame eikonal.clim:*application-frame*)
         (pane (or (editor-window frame)
                   (eikonal.clim:frame-standard-input frame)))
         (results '())
         (cancelled nil)
         (invalid '())
         (done nil))
    (unwind-protect
    (eikonal.clim:accepting-values (pane)
      ;; ACCEPTING-VALUES may run the continuation more than once (initial
      ;; display, then after submit); replace the alist each time so the last
      ;; display's values are the ones returned.
      (let ((current '())
            (bad '()))
        (dolist (field fields)
          (let* ((name (getf field :name))
                 (value (ask-field-value pane field))
                 (validate (getf field :validate)))
            (when (and validate (not (funcall validate value)))
              (push name bad))
            (push (cons name value) current)))
        (setf results (nreverse current)
              invalid (nreverse bad)))
      (let ((sheet (eikonal.clim:frame-top-level-sheet frame)))
        (when auto-submit
          (eikonal.clim:queue-function-event sheet
                                             #'eikonal.clim:submit-accept-values))
        (when timeout
          (eikonal.clim:schedule-function-event
           sheet
           (lambda ()
             (setf cancelled t)
             (eikonal.clim:cancel-accept-values))
           timeout))
        (when cancel-predicate
          (labels ((check ()
                     (when (and (not done) cancel-predicate)
                       (if (funcall cancel-predicate)
                           (progn
                             (setf cancelled t)
                             (eikonal.clim:cancel-accept-values))
                           (eikonal.clim:schedule-function-event
                            sheet #'check 0.2)))))
            (eikonal.clim:schedule-function-event sheet #'check 0.2)))))
      (setf done t))
    (values results cancelled invalid)))

(defun ask-fields (fields &key auto-submit timeout enforce-validation
                             (max-attempts 3) style cancel-predicate)
  "Read several fields in one inline ACCEPTING-VALUES form.

FIELDS is a list of plists: (:name symbol :prompt string :type presentation-type
:default value :validate predicate).  Each field is accepted in order during the
form display, so the returned alist holds the current value of every field (the
defaults until the user edits).  AUTO-SUBMIT is the offscreen-probe seam.

With ENFORCE-VALIDATION, an invalid submission reopens the form with the
submitted values as the new defaults (at most MAX-ATTEMPTS times, then returns
the invalid fields).  Returns (values alist cancelled invalid-names).
"
  (loop with current-fields = fields
        with attempt = 0
        do (multiple-value-bind (results cancelled invalid)
               (%ask-fields-once current-fields
                                 :auto-submit auto-submit
                                 :timeout timeout
                                 :style style
                                 :cancel-predicate cancel-predicate)
             (if (and enforce-validation invalid (not cancelled)
                      (< attempt max-attempts))
                 (progn
                   (incf attempt)
                   (display-message "校验失败：~{~a~^, ~}；请修正。" invalid)
                   (setf current-fields
                         (loop for field in fields
                               for pair = (assoc (getf field :name) results)
                               collect (if pair
                                           (let ((copy (copy-list field)))
                                             (setf (getf copy :default) (cdr pair))
                                             copy)
                                           field))))
                 (return (values results cancelled invalid))))))

(defun choose-one (items &key (prompt "Choice: ") default auto-submit timeout
                              cancel-predicate)
  "Choose one of ITEMS in an inline form; returns (values item cancelled invalid).

The field is a MEMBER presentation type, so the choice is validated by CLIM.
DEFAULT (or the first item) is preselected.
"
  (let ((items (coerce items 'list)))
    (unless items
      (return-from choose-one (values nil nil nil)))
    (multiple-value-bind (result cancelled invalid)
        (ask-fields (list (list :name :choice
                                :prompt prompt
                                :type `(member ,@items)
                                :default (or default (first items))))
                    :auto-submit auto-submit
                    :timeout timeout
                    :cancel-predicate cancel-predicate)
      (values (unless cancelled (cdr (assoc :choice result)))
              cancelled (first invalid)))))

(defun choose-many (items &key (prompt "Select") default auto-submit timeout
                               cancel-predicate)
  "Choose any of ITEMS with one boolean field per item.

Returns (values selected cancelled invalid); DEFAULT is the list of initially
selected items (default: none).  One inline form, so auto-submit/tests work the
same way as ASK-FIELDS.
"
  (let* ((items (coerce items 'list))
         (fields
           (loop for item in items
                 for index from 0
                 collect (list :name index
                               :prompt (format nil "~a ~a? " prompt item)
                               :type :boolean
                               :default (and default
                                             (not (null (member item default
                                                                :test #'equal))))))))
    (multiple-value-bind (result cancelled invalid)
        (ask-fields fields :auto-submit auto-submit :timeout timeout
                            :cancel-predicate cancel-predicate)
      (values (unless cancelled
                (loop for item in items
                      for index from 0
                      when (cdr (assoc index result))
                        collect item))
              cancelled
              invalid))))

(defun ask (prompt &key (default "") (insert-default t) auto-submit timeout view)
  "Read one string in an inline CLIM accepting-values form.

PROMPT names the field; DEFAULT pre-fills it (INSERT-DEFAULT controls whether it
is selected text).  Returns the submitted string (DEFAULT when the form is
submitted without changes).  AUTO-SUBMIT queues a submit immediately; it exists
for the offscreen probe, normal callers leave it NIL.
"
  (let* ((frame eikonal.clim:*application-frame*)
         (pane (or (editor-window frame)
                   (eikonal.clim:frame-standard-input frame)))
         (value default)
         (cancelled nil))
    (eikonal.clim:accepting-values (pane)
      (setf value (%accept-field pane 'string prompt default view))
      (let ((sheet (eikonal.clim:frame-top-level-sheet frame)))
        (when auto-submit
          (eikonal.clim:queue-function-event sheet
                                             #'eikonal.clim:submit-accept-values))
        (when timeout
          (eikonal.clim:schedule-function-event
           sheet
           (lambda ()
             (setf cancelled t)
             (eikonal.clim:cancel-accept-values))
           timeout))))
    (values value cancelled)))

;;; ---------------------------------------------------------------------------
;;; CG1.2：后台线程的同步 ask（排到 frame 线程，不新开 frame）
;;; ---------------------------------------------------------------------------

(defstruct (ask-async-state (:constructor %make-ask-async-state))
  (mutex (sb-thread:make-mutex :name "eikonal ask-async") :read-only t)
  (queue (sb-thread:make-waitqueue :name "eikonal ask-async") :read-only t)
  (done nil)
  (value nil)
  (cancelled nil)
  (error nil)
  (thread nil))

(defun %finish-ask-async (state value cancelled error)
  (sb-thread:with-mutex ((ask-async-state-mutex state))
    (setf (ask-async-state-done state) t
          (ask-async-state-value state) value
          (ask-async-state-cancelled state) cancelled
          (ask-async-state-error state) error)
    (sb-thread:condition-notify (ask-async-state-queue state))))

(eikonal.editor.base:define-internal-command (com-ask-async :command-table global-table)
    ((prompt t) (default t) (auto-submit t) (state t))
  "Frame-thread half of ASK-ASYNC: run ASK and publish the result to STATE."
  (setf (ask-async-state-thread state) sb-thread:*current-thread*)
  (handler-case
      (multiple-value-bind (value cancelled)
          (ask prompt :default default :auto-submit auto-submit)
        (%finish-ask-async state value cancelled nil))
    (error (condition)
      (%finish-ask-async state nil nil condition))))

(defun ask-async (frame prompt &key (default "") auto-submit (timeout 10))
  "Run ASK on FRAME's thread and wait for the answer.

Unlike ASK, this may be called from a background thread: the form is queued
with EXECUTE-FRAME-COMMAND (no new frame).  Returns (values value cancelled
timed-out).  On timeout the form is left for the frame thread and NIL is
returned with TIMED-OUT true.
"
  (let ((state (%make-ask-async-state)))
    (eikonal.clim:execute-frame-command
     frame (list 'com-ask-async prompt default auto-submit state))
    (let ((deadline (+ (get-internal-real-time)
                       (round (* timeout internal-time-units-per-second)))))
      (sb-thread:with-mutex ((ask-async-state-mutex state))
        (loop until (ask-async-state-done state)
              for remaining = (/ (- deadline (get-internal-real-time))
                                 internal-time-units-per-second)
              do (unless (plusp remaining)
                   (return))
                 (sb-thread:condition-wait (ask-async-state-queue state)
                                           (ask-async-state-mutex state)
                                           :timeout remaining))
        (cond ((not (ask-async-state-done state))
               ;; The caller gave up: cancel the in-flight form on the frame
               ;; thread instead of leaving it open.
               (eikonal.clim:schedule-function-event
                (eikonal.clim:frame-top-level-sheet frame)
                #'eikonal.clim:cancel-accept-values
                0)
               (values nil nil t))
              ((ask-async-state-error state)
               (error (ask-async-state-error state)))
              (t
               (values (ask-async-state-value state)
                       (ask-async-state-cancelled state)
                       nil))))))
)

;;; ---------------------------------------------------------------------------
;;; CG1.2：非阻塞 ask-pane（AV pane 挂在迷你缓冲上方的 rack）
;;; ---------------------------------------------------------------------------
;;;
;;; `ASK-PANE` 立即返回一个状态对象；表单是 frame 上的**自绘** pane（FM3 F3.2），
;;; 不进入 accept-values 输入循环。字段模型在 ASK-FORM.LISP：
;;;   * 画：提示 + 值、当前字段焦点环、错误行、OK/Cancel；
;;;   * 键/点击：由 pane 的队列 + frame 线程上的 tick 事件驱动（F3.3）；
;;;   * 提交/取消/超时：`ASK-PANE-FINISH`（F3.4）。
;;;
;;; 为什么自绘：CLIM `accept-values-pane` 在非阻塞浮层 + 自管 port focus 下会只注册
;;; 一个 query、Tab 不切字段、取消在 `stream-accept` 崩溃（FM1 §8 活窗证据）。

(defclass ask-pane (eikonal.clim:sheet-overlay-mixin
                   eikonal.clim:application-pane)
  ((state :initarg :state :reader ask-pane-state))
  (:documentation "迷你缓冲上方那张非阻塞表单（自绘）。

必须带 SHEET-OVERLAY-MIXIN：父 rack 已经排满（聊天列 + 信息行 + 迷你缓冲），
不带这个标记类的孩子会被当成布局客户，挤到 min-height（常常 1px），
于是「表单开了、键盘焦点也在，屏幕上却什么都没有」（2026-12-10 实测）。"))

(defstruct (ask-pane-state (:constructor %make-ask-pane-state))
  frame pane fields form done result cancelled invalid callback enforce-validation
  focus style
  ;; 自定义显示函数 (STREAM STATE)；非空时整张表单由它画（兼容路径），
  ;; 不再画字段与 OK/Cancel —— 选项自己就是可点的 presentation。
  displayer
  )

;;; ---------------------------------------------------------------------------
;;; FM1.2：ASK-PANE 的 modal binding
;;; ---------------------------------------------------------------------------
;;;
;;; 表单内容仍由 CLIM accept-values-pane 编辑（字段/IME 不重写）；binding 只拥有
;;; port focus：打开是 modal push，关闭是 (to nil)，恢复打开前窗格。字段序列是
;;; LIST-NAVIGABLE，cursor 是 FORM-CURSOR，留给后续把 Tab/字段焦点接进来。

(defclass ask-pane-focus-frame (eikonal.focus:focus-frame)
  ((port :initarg :port :reader ask-pane-focus-frame-port)
   (restore-target :initarg :restore-target :initform nil
                   :accessor ask-pane-focus-frame-restore-target)))

(defmethod eikonal.focus::%frame-port-focus-apply ((frame ask-pane-focus-frame) target)
  (let* ((port (ask-pane-focus-frame-port frame))
         ; swallow-ok: 布局/光标刷新降级；正文内容不受影响
         (before (and port (ignore-errors
                             (eikonal.clim:port-keyboard-input-focus port))))
         (target (or target (ask-pane-focus-frame-restore-target frame))))
    (when (and port target)
      (eikonal.clim:activate-sheet-input-focus target))
    (lambda ()
      (when (and port before)
        ; swallow-ok: 布局/光标刷新降级；正文内容不受影响
        (ignore-errors
          (eikonal.clim:activate-sheet-input-focus before))))))

(defun %ask-pane-refresh-caret-pane (frame)
  "模态开关后重画底层 caret 所在窗格。

文档窗格只重画 caret 那一块：打开选择卡/ASK-PANE 时底层 caret 要隐藏，
但 force 整块红画聊天输入框或转录区会把打开手感拖慢（和 QUESTION-FOCUS 里
同一条教训，2026-12-14 用户报「选择框非常卡顿」）。没有精确 caret 矩形时
才回退到整窗格重画。"
  ; swallow-ok: 布局/光标刷新降级；正文内容不受影响
  (let ((pane (ignore-errors
                (focus-target-caret-pane
                 (eikonal.editor.surface:focus-target frame)))))
    (when (and pane (eikonal.clim:sheet-grafted-p pane))
      (let ((rect (and (typep pane 'eikonal.editor.surface:document-surface-pane)
                       ; swallow-ok: 布局/光标刷新降级；正文内容不受影响
                       (ignore-errors
                         (eikonal.editor.surface:document-surface-caret-rect pane)))))
        (if rect
            (eikonal.editor.surface:document-surface-repaint-rect pane rect)
            (eikonal.clim:redisplay-frame-pane frame pane :force-p t))))))

(defun ask-pane-focus-open (state fields pane &key (kind :ask-pane) restore-target)
  (let* ((rows (coerce (loop for field in fields
                             for index from 0
                             collect (eikonal.focus:make-list-row
                                      :label (or (getf field :name) "")
                                      :id (getf field :name)
                                      :source-index index))
                       'vector))
         (navigable (eikonal.focus:make-list-navigable :rows rows))
         (cursor (make-instance 'eikonal.focus:form-cursor
                                :location (eikonal.focus:make-location
                                           :navigable navigable
                                           :position 0 :revision 0)))
         (frame (ask-pane-state-frame state))
         (focus (make-instance 'ask-pane-focus-frame
                               :port (eikonal.clim:port frame)
                               :restore-target
                               (or restore-target
                                   ; swallow-ok: 布局/光标刷新降级；正文内容不受影响
                                   (ignore-errors
                                     (eikonal.clim:port-keyboard-input-focus
                                      (eikonal.clim:port frame)))))))
    (eikonal.focus:register-cursor focus cursor)
    (eikonal.focus:activate-binding focus cursor
                                    :kind kind
                                    :pane pane
                                    :event-target pane
                                    :reason :modal-push)
    (frame-focus-modal-enter frame focus :kind :modal :owner kind
                             :cursor cursor :event-target pane)
    (setf (ask-pane-state-focus state) focus)
    (%ask-pane-refresh-caret-pane frame)
    focus))

(defun ask-pane-focus-close (state)
  (let ((focus (ask-pane-state-focus state)))
    (when focus
      (eikonal.focus::deactivate-binding focus :reason :modal-pop)
      (frame-focus-modal-leave (ask-pane-state-frame state) focus)
      (setf (ask-pane-state-focus state) nil)
      (%ask-pane-refresh-caret-pane (ask-pane-state-frame state)))
    focus))

(defun ask-pane-result (state)
  "Submitted alist, or NIL before the form is done."
  (ask-pane-state-result state))

(defun ask-pane-cancelled (state)
  (ask-pane-state-cancelled state))

(defun ask-pane-done-p (state)
  (ask-pane-state-done state))

(defun ask-pane-refresh (state)
  "重画自绘表单（pane 的 display-function）。"
  (let ((frame (ask-pane-state-frame state))
        (pane (ask-pane-state-pane state)))
    (when (and frame pane)
      (with-noted-errors ()
        (eikonal.clim:redisplay-frame-pane frame pane :force-p t)))))

(defun ask-pane-raw-result (form)
  "不强制校验时的收集：解析成功用解析值，失败保留编辑字符串。"
  (loop for field across (ask-form-field-vector form)
        collect (multiple-value-bind (value valid)
                    (ask-field-parsed-value field)
                  (cons (ask-field-name field)
                        (if valid value (ask-field-current-value field))))))

(defun ask-pane-finish (state &key cancel)
  "提交/取消 ASK-PANE：校验、收集、关浮层、恢复焦点、回调（F3.4）。"
  (unless (ask-pane-state-done state)
    (let* ((pane (ask-pane-state-pane state))
           (frame (ask-pane-state-frame state))
           (form (ask-pane-state-form state))
           (result nil)
           (invalid nil))
      (unless cancel
        (multiple-value-bind (ok collected bad) (ask-form-submit form)
          (declare (ignore collected))
          (setf invalid bad)
          (cond
            ;; 强制校验：留在表单，显示错误并把焦点放到第一个错误字段。
            ((and (not ok) (ask-pane-state-enforce-validation state))
             (display-message "校验失败：~{~a~^, ~}；请修正。" invalid)
             (ask-pane-refresh state)
             (return-from ask-pane-finish nil))
            (ok
             (setf result (ask-form-result form)))
            (t
             (setf result (ask-pane-raw-result form))))))
      (setf (ask-pane-state-result state) result
            (ask-pane-state-cancelled state) (not (null cancel))
            (ask-pane-state-invalid state) invalid)
      (with-noted-errors () (close-overlay frame :ask-pane))
      (with-noted-errors () (ask-pane-focus-close state))
      (with-noted-errors ()
        (let ((parent (eikonal.clim:sheet-parent pane)))
          (when parent
            (eikonal.clim:sheet-disown-child parent pane))))
      ;; DONE 在回调返回后才置真：轮询到 DONE 的调用方也看得到回调副作用。
      (unwind-protect
           (when (ask-pane-state-callback state)
             (funcall (ask-pane-state-callback state)
                      result (not (null cancel)) invalid))
        (setf (ask-pane-state-done state) t)))))

;;; ---------------------------------------------------------------------------
;;; FM3 F3.2/F3.3：自绘表单的几何、绘制与输入
;;; ---------------------------------------------------------------------------

(defparameter +ask-pane-pad+ 10)
(defparameter +ask-pane-row-height+ 30)
(defparameter +ask-pane-value-x+ 130)
(defparameter +ask-pane-button-height+ 26)
(defparameter +ask-pane-shadow+ 3
  "卡片右下伪阴影的偏移；表单窗格预留这几像素，内容按扣掉阴影后的卡片算。")
(defparameter +ask-pane-radius+ 12)
(defun ask-pane-ink (name attribute fallback)
  (or (with-noted-errors () (eikonal.theme:face-ink name attribute nil))
      fallback))

(defun ask-pane-body-width (pane)
  (max 0 (- (round (eikonal.clim:bounding-rectangle-width pane))
            +ask-pane-shadow+)))

(defun ask-pane-body-height (pane)
  (max 0 (- (round (eikonal.clim:bounding-rectangle-height pane))
            +ask-pane-shadow+)))

(defun ask-pane-baseline (pane style top height)
  "在 TOP/HEIGHT 的盒子里垂直居中 STYLE 文本的基线。"
  (let ((ascent (or (with-noted-errors ()
                      (eikonal.clim:text-style-ascent style pane))
                    0))
        (descent (or (with-noted-errors ()
                       (eikonal.clim:text-style-descent style pane))
                     0)))
    (+ top (max 0 (/ (- height (+ ascent descent)) 2)) ascent)))

(defun ask-pane-fill-rounded (pane x1 y1 x2 y2 radius ink)
  (when (and (plusp (- x2 x1)) (plusp (- y2 y1)))
    (eikonal.clim.extensions:draw-rounded-rectangle*
     pane x1 y1 x2 y2
     :radius (max 0 (min radius (floor (min (- x2 x1) (- y2 y1)) 2)))
     :filled t :ink ink)))

(defun ask-pane-stroke-rounded (pane x1 y1 x2 y2 radius ink)
  (when (and (plusp (- x2 x1)) (plusp (- y2 y1)))
    (eikonal.clim.extensions:draw-rounded-rectangle*
     pane x1 y1 x2 y2
     :radius (max 0 (min radius (floor (min (- x2 x1) (- y2 y1)) 2)))
     :filled nil :line-thickness 1 :ink ink)))

(defun ask-pane-field-rows (pane)
  "字段行几何：list of (INDEX X Y WIDTH HEIGHT)，与绘制/点击共用。

WIDTH/HEIGHT 是整行可点区域（不是值框），点击行内任意位置都聚焦该字段；
值框由 ASK-PANE-DRAW 在这块里面按 padding 摆。"
  (let* ((state (ask-pane-state pane))
         (form (ask-pane-state-form state))
         (width (ask-pane-body-width pane)))
    (loop for index below (ask-form-field-count form)
          collect (list index
                        +ask-pane-pad+
                        (+ +ask-pane-pad+ (* index +ask-pane-row-height+))
                        (- width (* 2 +ask-pane-pad+))
                        +ask-pane-row-height+))))

(defun ask-pane-button-rects (pane)
  "(:ok x1 y1 x2 y2) / (:cancel ...)；右对齐、底部一行。"
  (let* ((width (ask-pane-body-width pane))
         (height (ask-pane-body-height pane))
         (y1 (- height +ask-pane-pad+ +ask-pane-button-height+))
         (cancel-width 74)
         (ok-width 56)
         (gap 8)
         (cancel-x (- width +ask-pane-pad+ cancel-width))
         (ok-x (- cancel-x gap ok-width)))
    (list (list :ok ok-x y1 (+ ok-x ok-width) (+ y1 +ask-pane-button-height+))
          (list :cancel cancel-x y1 (+ cancel-x cancel-width)
                (+ y1 +ask-pane-button-height+)))))

(defun ask-pane-fit-text (pane text max-width &key text-style)
  "按像素宽度截断 TEXT（CJK 也按真实宽度），放不下时末尾加 …。"
  (let* ((text (or text ""))
         (width (round max-width))
         (measure (lambda (value)
                    ; swallow-ok: 布局/光标刷新降级；正文内容不受影响
                    (or (ignore-errors
                          (if text-style
                              (eikonal.clim:stream-string-width
                               pane value :text-style text-style)
                              (eikonal.clim:stream-string-width pane value)))
                        0))))
    (if (or (zerop (length text))
            (<= (funcall measure text) width))
        text
        (loop with end = 0
              while (< end (length text))
              for candidate = (subseq text 0 (1+ end))
              for candidate-width = (funcall measure candidate)
              while (< candidate-width (- width 14))
              do (incf end)
              finally (return (concatenate 'string
                                           (subseq text 0 end)
                                           "…"))))))

(defun ask-pane-field-caret-x (pane row)
  "当前字段 caret 的 pane x；ROW 是 (INDEX X Y WIDTH HEIGHT)。"
  (let* ((state (ask-pane-state pane))
         (form (ask-pane-state-form state))
         (field (ask-form-current-field form))
         (text (or (ask-field-current-value field) ""))
         (caret (min (ask-field-caret field) (length text)))
         (prefix (subseq text 0 caret)))
    (+ (second row) +ask-pane-value-x+
       ; swallow-ok: 布局/光标刷新降级；正文内容不受影响
       (or (ignore-errors
             (eikonal.clim:stream-string-width
              pane prefix :text-style *ui-text-style*))
           0))))

(defun ask-pane-draw (pane state)
  "把 ASK-FORM 画成垂直表单：圆角卡片、提示/值输入框、错误行、OK/Cancel、IME 锚点。"
  (let* ((form (ask-pane-state-form state))
         (pane-width (round (eikonal.clim:bounding-rectangle-width pane)))
         (pane-height (round (eikonal.clim:bounding-rectangle-height pane)))
         (width (ask-pane-body-width pane))
         (height (ask-pane-body-height pane))
         (background (ask-pane-ink :default :background
                                   (eikonal.clim:make-rgb-color 1 1 1)))
         (card-bg (ask-pane-ink :choice-card :background background))
         (foreground (ask-pane-ink :default :foreground
                                   (eikonal.clim:make-rgb-color 0.12 0.14 0.16)))
         (muted-ink (ask-pane-ink :shadow :foreground
                                  (eikonal.clim:make-gray-color 0.45)))
         (border-ink (ask-pane-ink :border-subtle :foreground
                                   (eikonal.clim:make-gray-color 0.85)))
         (field-bg (ask-pane-ink :surface-1 :background
                                 (eikonal.clim:make-rgb-color 0.97 0.97 0.98)))
         (focus-bg (ask-pane-ink :surface-2 :background card-bg))
         (focus-ink (ask-pane-ink :accent :foreground
                                  (eikonal.clim:make-rgb-color 0.28 0.47 1)))
         (error-ink (ask-pane-ink :error :foreground
                                  (eikonal.clim:make-rgb-color 0.75 0.15 0.15)))
         (shadow-ink (ask-pane-ink :overlay-shadow :background
                                   (eikonal.clim:make-gray-color 0.90)))
         (text-style *ui-text-style*)
         (bold-style *ui-bold-text-style*))
    (eikonal.clim:draw-rectangle* pane 0 0 pane-width pane-height
                                  :filled t :ink background)
    ;; 浮层：右下伪阴影，再画圆角卡片本体和细边。
    (ask-pane-fill-rounded pane +ask-pane-shadow+ +ask-pane-shadow+
                           pane-width pane-height +ask-pane-radius+ shadow-ink)
    (ask-pane-fill-rounded pane 0 0 width height +ask-pane-radius+ card-bg)
    (ask-pane-stroke-rounded pane 0 0 width height +ask-pane-radius+ border-ink)
    (dolist (row (ask-pane-field-rows pane))
      (destructuring-bind (index x y row-width row-height) row
        (let* ((field (ask-form-field form index))
               (focused (= index (ask-form-index form)))
               (boolean (eq (ask-type-kind (ask-field-type field)) :boolean))
               (value-x (+ x +ask-pane-value-x+))
               (box-x1 (- value-x 6))
               (box-x2 (+ x row-width))
               (box-y1 (- y 4))
               (box-y2 (- (+ y row-height) 4))
               (baseline (ask-pane-baseline pane text-style box-y1
                                            (- box-y2 box-y1)))
               (text (ask-pane-fit-text
                      pane (or (ask-field-prompt-text field) "")
                      (max 0 (- box-x1 x 10))
                      :text-style text-style))
               (value (ask-pane-fit-text
                       pane (if boolean "" (or (ask-field-current-value field) ""))
                       (max 0 (- box-x2 value-x 6))
                       :text-style text-style)))
          (eikonal.clim:draw-text* pane text x baseline
                                   :text-style text-style :ink foreground)
          ;; 值输入区：未聚焦用浅表面 + 细边，聚焦换成强调色边。
          (ask-pane-fill-rounded pane box-x1 box-y1 box-x2 box-y2 6
                                 (if focused focus-bg field-bg))
          (ask-pane-stroke-rounded pane box-x1 box-y1 box-x2 box-y2 6
                                   (if focused focus-ink border-ink))
          (if boolean
              (let* ((box 16)
                     (bx (+ box-x1 10))
                     (by (+ box-y1 (round (- (- box-y2 box-y1) box) 2)))
                     (on (ask-field-current-value field)))
                (ask-pane-fill-rounded pane bx by (+ bx box) (+ by box) 4
                                       (if on focus-ink field-bg))
                (ask-pane-stroke-rounded pane bx by (+ bx box) (+ by box) 4
                                         (if on focus-ink (if focused focus-ink border-ink)))
                (when on
                  (eikonal.editor.base:draw-ui-icon
                   pane :check (+ bx 2) (+ by 2) (- box 4) :ink card-bg)))
              (progn
                (eikonal.clim:draw-text* pane value value-x
                                         baseline
                                         :text-style text-style :ink foreground)
                (when focused
                  ;; 只对文本字段画插入点；IME 锚点也只跟随当前字段。
                  (let* ((caret-x (ask-pane-field-caret-x pane row))
                         (caret-top (+ box-y1 5))
                         (caret-height (max 4 (- box-y2 box-y1 10))))
                    (eikonal.clim:draw-line* pane caret-x caret-top
                                             caret-x (+ caret-top caret-height)
                                             :ink focus-ink)
                    ; swallow-ok: 布局/光标刷新降级；正文内容不受影响
                    (ignore-errors
                      (note-frame-ime-anchor pane caret-x caret-top 2 caret-height))
                    ; swallow-ok: 布局/光标刷新降级；正文内容不受影响
                    (ignore-errors
                      (let ((port (eikonal.clim:port pane)))
                        (when port
                          (eikonal.clim:note-text-input-position
                           port pane caret-x caret-top 2 caret-height)))))))))))
    ;; 错误行：第一个错误字段的 message。
    (let ((invalid (ask-form-invalid form)))
      (when invalid
        (let* ((field (loop for f across (ask-form-field-vector form)
                            when (ask-field-error f) return f))
               (message (and field (format nil "~a: ~a"
                                           (ask-field-name field)
                                           (ask-field-error field)))))
          (when message
            (eikonal.clim:draw-text*
             pane (ask-pane-fit-text pane message
                                     (- width (* 2 +ask-pane-pad+))
                                     :text-style text-style)
             +ask-pane-pad+
             (- height +ask-pane-button-height+ (* 2 +ask-pane-pad+))
             :text-style text-style
             :ink error-ink)))))
    ;; 底部提示 + OK / Cancel
    (let* ((buttons (ask-pane-button-rects pane))
           (ok (first buttons))
           (hint "Enter 提交   Esc 取消")
           (hint-baseline (ask-pane-baseline pane text-style
                                            (third ok) +ask-pane-button-height+)))
      (eikonal.clim:draw-text*
       pane (ask-pane-fit-text
             pane hint (max 0 (- (second ok) +ask-pane-pad+ 12))
             :text-style text-style)
       +ask-pane-pad+ hint-baseline :text-style text-style :ink muted-ink)
      (dolist (rect buttons)
      (destructuring-bind (kind x1 y1 x2 y2) rect
        (let* ((primary (eq kind :ok))
               (label (if primary "OK" "Cancel"))
               (label-style (if primary bold-style text-style))
               (fill (if primary focus-ink field-bg))
               (edge (if primary focus-ink border-ink))
               (ink (if primary card-bg foreground))
               ; swallow-ok: 布局/光标刷新降级；正文内容不受影响
               (label-width (or (ignore-errors
                                  (eikonal.clim:stream-string-width
                                   pane label :text-style label-style))
                                0))
               (baseline (ask-pane-baseline pane label-style y1
                                            (- y2 y1))))
          (ask-pane-fill-rounded pane x1 y1 x2 y2 6 fill)
          (ask-pane-stroke-rounded pane x1 y1 x2 y2 6 edge)
          (eikonal.clim:draw-text* pane label
                                   (+ x1 (max 4 (round (- (- x2 x1) label-width) 2)))
                                   baseline
                                   :text-style label-style :ink ink)))))))

(defun ask-pane-display (frame pane)
  "ASK-PANE 的 display-function。自定义 displayer 仍可整张接管（兼容路径）。"
  (declare (ignore frame))
  (let ((state (ask-pane-state pane)))
    (if (ask-pane-state-displayer state)
        (funcall (ask-pane-state-displayer state) pane state)
        (ask-pane-draw pane state))))

;;; ---------------------------------------------------------------------------
;;; F3.3：输入（port 线程只排队，frame 线程改表单）
;;; ---------------------------------------------------------------------------

(defun ask-pane-key-press (state event)
  "把一次 key-press 翻译成 ASK-FORM 编辑动作。"
  (let* ((form (ask-pane-state-form state))
         ; swallow-ok: 布局/光标刷新降级；正文内容不受影响
         (name (ignore-errors (eikonal.clim:keyboard-event-key-name event)))
         ; swallow-ok: 布局/光标刷新降级；正文内容不受影响
         (character (ignore-errors (eikonal.clim:keyboard-event-character event)))
         ; swallow-ok: 布局/光标刷新降级；正文内容不受影响
         (modifiers (ignore-errors (eikonal.clim:event-modifier-state event)))
         (shift (and modifiers (logtest modifiers eikonal.clim:+shift-key+)))
         (meta (and modifiers (logtest modifiers eikonal.clim:+meta-key+)))
         (named (and name (string-upcase (symbol-name name)))))
    (cond
      ((member named '("RETURN" "ENTER" "KP-ENTER" "LINEFEED") :test #'string=)
       (ask-pane-finish state))
      ((member named '("ESCAPE" "ABORT") :test #'string=)
       (ask-pane-finish state :cancel t))
      ((member named '("ISO-LEFT-TAB" "BACKTAB") :test #'string=)
       (ask-form-previous-field form))
      ((string= named "TAB")
       ;; SDL 的 Tab 在合成事件里带 SHIFT 位（X11 的真 Shift-Tab 走
       ;; ISO_Left_Tab），这里以 key-name 为准：TAB 一律下一个。
       (ask-form-next-field form))
      ((and meta (string= named "N"))
       (ask-form-next-field form))
      ((and meta (string= named "P"))
       (ask-form-previous-field form))
      ((string= named "BACKSPACE")
       (ask-form-backspace form))
      ((string= named "DELETE")
       (ask-form-delete form))
      ((string= named "LEFT")
       (ask-form-move-caret form :left))
      ((string= named "RIGHT")
       (ask-form-move-caret form :right))
      ((and character
            (not (member character '(#\Tab #\Return #\Newline #\Backspace #\Rubout))))
       (ask-form-insert-character form character))
      (t nil))
    (unless (ask-pane-state-done state)
      (ask-pane-refresh state))))

(defun ask-pane-pointer-press (state event)
  "点击：字段行 → 字段焦点；OK/Cancel → 提交/取消。"
  (let* ((pane (ask-pane-state-pane state))
         ; swallow-ok: 布局/光标刷新降级；正文内容不受影响
         (x (ignore-errors (eikonal.clim:pointer-event-x event)))
         ; swallow-ok: 布局/光标刷新降级；正文内容不受影响
         (y (ignore-errors (eikonal.clim:pointer-event-y event))))
    (when (and x y)
      (let ((button (loop for rect in (ask-pane-button-rects pane)
                          when (destructuring-bind (kind x1 y1 x2 y2) rect
                                 (declare (ignore kind))
                                 (and (<= x1 x) (< x x2) (<= y1 y) (< y y2)))
                            return (first rect))))
        (cond
          ((eq button :ok) (ask-pane-finish state))
          ((eq button :cancel) (ask-pane-finish state :cancel t))
          (t
           (let ((row (loop for row in (ask-pane-field-rows pane)
                            when (destructuring-bind (index x1 y1 x2 y2) row
                                   (declare (ignore index))
                                   (and (<= x1 x) (< x x2) (<= y1 y) (< y y2)))
                              return row)))
             (when row
               (ask-form-goto-field (ask-pane-state-form state) (first row))
               (ask-pane-refresh state)))))))))

(defmethod eikonal.clim:dispatch-event ((pane ask-pane) event)
  "键事件在 port 线程到达；转成 frame 线程的 function event 再改表单。

ASK-PANE 的 port focus 是它自己，SDL 键盘事件会走到这里。直接在 port 线程改
GUI/表单会和重画竞态，所以只排队；`QUEUE-FUNCTION-EVENT` 由 frame 命令循环执行。
"
  (if (typep event '(or eikonal.clim:key-press-event
                       eikonal.clim:pointer-button-press-event))
      (let* ((state (ask-pane-state pane))
             (frame (ask-pane-state-frame state))
             (sheet (eikonal.clim:frame-top-level-sheet frame)))
        (eikonal.clim:queue-function-event
         sheet
         (lambda () (ask-pane-handle-event state event)))
        nil)
      (call-next-method)))

(defun ask-pane-handle-event (state event)
  (cond
    ((typep event 'eikonal.clim:key-press-event)
     (ask-pane-key-press state event))
    ((typep event 'eikonal.clim:pointer-button-press-event)
     (ask-pane-pointer-press state event))
    (t nil)))

(defun ask-pane (fields &key callback timeout enforce-validation style displayer rows
                       (focus-kind :ask-pane))
  "Open FIELDS in a non-blocking accept-values-pane; return its state.

The pane is adopted into the rack above the minibuffer (same host as the M-x
overlay), so the frame command loop keeps running.  FIELDS use the ASK-FIELDS
plist format; CALLBACK receives (result cancelled invalid) when OK/Cancel is
pressed.  Use ASK-PANE-RESULT / ASK-PANE-CANCELLED to poll, or ASK-PANE-SUBMIT
to drive it programmatically.
"
  (let* ((frame eikonal.clim:*application-frame*)
         (port (eikonal.clim:port frame))
         ; swallow-ok: 布局/光标刷新降级；正文内容不受影响
         (previous-focus (and port (ignore-errors
                                     (eikonal.clim:port-keyboard-input-focus port))))
         (parent (extended-command-overlay-parent frame)))
    (unless parent
      (error "ASK-PANE: no rack above the minibuffer"))
    (let* ((state (%make-ask-pane-state :frame frame
                                        :fields fields
                                        :form (make-ask-form fields)
                                        :callback callback
                                        :enforce-validation enforce-validation
                                        :style style
                                        :displayer displayer))
           (pane (eikonal.clim:make-pane 'ask-pane
                                         :state state
                                         :display-function 'ask-pane-display
                                         :width 420 :height 140)))
      (setf (ask-pane-state-pane state) pane)
      (eikonal.clim:sheet-adopt-child parent pane)
      ;; 位置照 SMEX 浮层那一套：横向居中、纵向压在 info 行 + 迷你缓冲之上。
      ;; 不这样做的话 (24,24) 会把它钉在窗口左上角（2026-12-10 实测），
      ;; 和「迷你缓冲上方」的注释对不上。
      (let* ((window-width (round (eikonal.clim:bounding-rectangle-width parent)))
             (window-height (round (eikonal.clim:bounding-rectangle-height parent)))
             (width (min 560 window-width))
             ;; 高度按字段数估：一行提示 + 每个字段一行 + 一行 OK/Cancel。
             ;; 以前固定 140，内容只有两行，多出来的空高把底边推进聊天输入卡片里
             ;; （2026-12-10 截图：OK/Cancel 压在「Enter 发送」那行上）。
             (height (min (- window-height 80)
                          (+ 56 (* 34 (max 1 (or rows (length fields)))))))
             ;; 底边让开底栏 + 聊天状态行 + 输入卡片（那两块属于聊天列，不是 frame
             ;; 的底栏，光让 info 行 + 迷你缓冲不够）。
             (gap (overlay-bottom-gap))
             (x (max 0 (round (- window-width width) 2)))
             (y (max 0 (- window-height height gap))))
        (eikonal.clim:resize-sheet pane width height)
        (eikonal.clim:move-sheet pane x y))
      (eikonal.clim:raise-sheet pane)
      ;; 先登记浮层（caret-shown-p 立即看到 modal），再装 binding；打开前 port
      ;; focus 在函数入口就捕获了，不会被 raise/redisplay 影响。
      (open-overlay frame :ask-pane :pane pane :modal t)
      (ask-pane-focus-open state fields pane :kind focus-kind
                           :restore-target previous-focus)
      (ask-pane-refresh state)
      (when timeout
        (eikonal.clim:schedule-function-event
         (eikonal.clim:frame-top-level-sheet frame)
         (lambda () (ask-pane-finish state :cancel t))
         timeout))
      state)))

(defun ask-pane-submit (state &key cancel)
  "Submit CANCEL or OK from any thread by scheduling it on the frame thread."
  (eikonal.clim:queue-function-event
   (eikonal.clim:frame-top-level-sheet (ask-pane-state-frame state))
   (lambda () (ask-pane-finish state :cancel cancel)))
  state)

(defun overlay-bottom-gap ()
  "浮层底边该让开多少：info 行 + 迷你缓冲 + 聊天状态行 + 输入卡片。

    那两块（状态行 + 输入卡片）属于聊天列，不是 frame 的底栏；只让底栏的话
    OK/Cancel 会压在「Enter 发送」那行上（2026-12-10 实测）。"
  (+ (* 2 (ui-bottom-bar-height))
     *chat-status-height*
     *chat-input-height*
     (design-px base:+space-2+)))

(defun ask-pane-close (state)
  "Close STATE's pane **without** running its callback.

Used when the answer comes from the pane's own displayer (clickable options)
rather than the OK/Cancel path: the caller has already recorded the answer, so
this only disowns the pane, closes the overlay and restores keyboard focus.
"
  (when (and state (not (ask-pane-state-done state)))
    (setf (ask-pane-state-done state) t)
    (with-noted-errors () (close-overlay (ask-pane-state-frame state) :ask-pane))
    (with-noted-errors () (ask-pane-focus-close state))
    (with-noted-errors ()
      (let* ((pane (ask-pane-state-pane state))
             (parent (and pane (eikonal.clim:sheet-parent pane))))
        (when parent
          (eikonal.clim:sheet-disown-child parent pane))))
    state))
