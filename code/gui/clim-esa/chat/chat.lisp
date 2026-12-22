;;; 2026-11-02 LF1：本文件保留聊天状态/输入/对话 surface 的窗格类；
;;; 对话 surface 的跟随/刷新见 CHAT-TRANSCRIPT-FOLLOW.LISP，
;;; composer 与 rack 见 CHAT-COMPOSER.LISP，绘制辅助见 CHAT-DRAW.LISP。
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
(cl:in-package #:eikonal.editor.chat)

;;; 状态行与排队刷新在 CHAT-STATUS.LISP / CHAT-COMMANDS.LISP 里，本文件先声明签名，
;;; 免得编译时把它们当未定义函数（运行时它们都已加载）。
(declaim (ftype (function (t) t) eikonal.editor.chat:refresh-chat-status)
         (ftype (function (t t) t) eikonal.editor.chat:start-chat-clock)
         (ftype (function (t) t) eikonal.editor.chat:stop-chat-clock)
         (ftype (function (t &key (:full t)) t) eikonal.editor.chat:queue-chat-refresh))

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
;;; 这个 SDL3 软件端口画一个汉字约 0.37MS）之后，每按一个键都要把整段对话重放一遍：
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

(defparameter +chat-transcript-right-ink-slack+ (round (* 8 *ui-scale*))
  "右边额外让出的「墨外溢」余量（像素）：CLIM 逐输出记录换行时，一行里多段 run 的最后一段
最多探出页区右沿这么多（2026-10-16 实测 8）。见 +CHAT-TRANSCRIPT-SIDE-MARGIN+ 上的长注释。")

;;; 面板**底下那一行状态**：回合跑着的时候是「深度求索中，用时 12.3 秒」（每 0.25 秒走一格；
;;; 照 dsh web 的运行文案），跑完显示上一个回合的 token 用量与总时间（见
;;; DISPLAY-CHAT-STATUS）。它是**输出框（上面那块对话区）的最下面一行**：紧贴对话区
;;; scroller 的下缘，下面直接接输入框（2026-10-18 去掉了中间那条灰线）。
;;;
;;; 与对话区一样 :DISPLAY-TIME T：只在显式刷新时重画（回合线程每 0.25 秒排一条，见
;;; START-CHAT-CLOCK），所以底下这行写字不会带着整段对话一起重放。
;;;
;;; 跑着时头像那只鲸鱼**逐帧动**（直接复用 eikonal.image 的 APNG，见 CHAT-STATUS.LISP 的
;;; ANIMATE-CHAT-STATUS-WHALE）：它单独是一条输出记录，动画那一拍只删它、画它、重放它那块
;;; 小矩形，不带着这行字重画。WHALE-RECORD 记的就是这一帧挂在历史上的那条记录。
(defclass chat-status-pane (pane-mixin eikonal.clim:application-pane)
  ((send-region :initform nil :accessor chat-status-send-region)
   (button-region :initform nil :accessor chat-status-button-region)
   (whale-record :initform nil :accessor chat-status-whale-record)
   ;; 鼠标是不是正停在那两个可点箭头（`↑` 发送 / `↓` 回到底部）上：只用来画一圈
   ;; 悬停描边，不是状态本身。见 CHAT-STATUS-RENDER 的 HANDLE-EVENT 与悬停环。
   (hover-p :initform nil :accessor chat-status-hover-p)
   ;; 按住可点箭头时的「按下」态：悬停环加粗一圈，松开就回去。
   (pressed-p :initform nil :accessor chat-status-pressed-p))
  (:default-initargs
   :background eikonal.clim:+white+
   :text-style *info-pane-text-style*
   :height *chat-status-height*
   :max-height *chat-status-height*
   :min-height *chat-status-height*
   :display-function 'eikonal.editor.chat:display-chat-status
   :display-time t
   ;; One line, always.  The running status (whale + "深度求索中，用时 …") must not
   ;; wrap when the chat column is narrow; a second line is below the fixed-height
   ;; pane and looks like the status vanished (user 2026-11-23).
   :end-of-line-action :allow
   :end-of-page-action :allow
   :incremental-redisplay nil))

;;; 输入框：一块**真文本窗格**，与编辑窗格同一类（所以光标、插入、退格、移动、
;;; 多行、C-k 这些全都走现成那套命令，一个字都不用另写），只是名字不同
;;; （'STUFF 留给编辑窗格，FIND-PANE-NAMED 会按名字找它）。它在面板底下占三行。
;;;
;;; 它不是迷你缓冲：没有「先起一个提示、再等一行」那回事 —— 点它就进去写，
;;; 按回车就发出去（见下面「输入框」一节）。
(defclass chat-input-pane (eikonal.editor.surface:document-surface-pane)
  ((whole-lines-p :initform t))
  (:documentation
   "聊天输入框：三行高的 document surface。

和对话区一样只画整行（WHOLE-LINES-P）：输入卡片的视口高度不是行高的整数倍，
滚动时下沿会露出下一行的顶上一像素，看起来就是「输入框下面/统计行上面一条残线」
（用户 2026-11-11 报）。C-上/C-下 让光标走时由 DOCUMENT-SURFACE-ENSURE-CARET-VISIBLE
把整行（含 descent）滚进来，光标行不会被整行裁掉。"))

(defun chat-input-placeholder (frame)
  "输入框空着时画的那句提示；M-X GOAL 只换提示词，不换焦点。"
  (if (and (typep frame 'eikonal)
           (eq (frame-chat-input-intent frame) :goal))
      "输入目标，回车确认，Esc 取消"
      "发消息…"))

(defun chat-input-text (buffer)
  "The text a chat send uses: the *rendered* projection, not content text.

CM3 T5 made a formula's content projection empty; its LaTeX lives in
`DOCUMENT-OBJECT-DISPLAY-TEXT' ($...$ inline, \\[...\\] display).  Sending from
`DOCUMENT-PLAIN-TEXT' would drop a formula-only message, and the empty-input
placeholder would still be drawn over the formula."
  (and buffer (doc:document-rendered-text buffer)))

(defun chat-input-display (frame pane)
  "聊天输入框的显示函数：document surface 的绘制 + 空缓冲区时的占位。

占位是装饰：不进 document、不参与命中，打一个字就消失（判据是 document 纯文本为空）。
普通输入显示「发消息…」；M-X GOAL 把输入框借去写目标时只换提示词，焦点仍在输入框
（见 CHAT-GOAL-BEGIN-EDIT）。
**基线必须和光标格的文字同一套**：原来写死 `INSET + 12`，而 26pt 字体的 ascent 是
30.16 —— 占位比光标里的字高了 18 像素，看着像跑进上面状态行里（用户 2026-11-01 报
「发消息几个字偏高、和光标错开」）。这里直接问 DOCUMENT-SURFACE-CARET-PIXELS，
空文档/第一行两种情形都跟光标用同一份 ascent。"
  (eikonal.editor.surface:document-surface-display frame pane)
  (let* ((session (eikonal.editor.surface:document-surface-session pane))
         (document (and session (base:session-document session)))
         (text (chat-input-text document))
         (placeholder (chat-input-placeholder frame)))
    (when (and text (zerop (length text)))
      (multiple-value-bind (caret-x caret-y ascent descent)
          (eikonal.editor.surface:document-surface-caret-pixels pane
                                         (eikonal.editor.surface:document-surface-layout pane)
                                         0 0)
        (declare (ignore caret-x))
        (eikonal.clim:with-drawing-options
            (pane :ink (or (with-noted-errors () (eikonal.theme:face-ink :shadow :foreground nil))
                           eikonal.clim:+gray+))
          ;; 空文档时光标是**方块**、就停在文档开头那一格；占位从这一格右边起画，
          ;; 否则方块会把「发」字压掉一半（2026-11-01 实测）。偏移量必须**问光标块
          ;; 自己的宽度**（DOCUMENT-SURFACE-BLANK-CARET-WIDTH），不能再写死一个空格宽：
          ;; 空处的光标块现在是一个字符格宽（约行高一半），写死空格会压在占位上。
          (eikonal.clim:draw-text* pane placeholder
                                   (+ (eikonal.editor.surface:document-surface-content-origin-x)
                                      (eikonal.editor.surface:document-surface-blank-caret-width
                                       pane ascent descent))
                                   (+ (eikonal.editor.surface:document-surface-content-origin-x)
                                      (or caret-y 0)
                                      ascent)))))))

(defun make-chat-input-pane ()
  (let ((pane (eikonal.clim:make-pane 'chat-input-pane
                                      :name 'chat-input
                                      :display-function 'chat-input-display
                                      ;; 聊天框单独一套字体（见 SET-CHAT-FONT-FAMILY）；
                                      ;; 文档正文仍用 *DEFAULT-TEXT-STYLE*。
                                      :text-style *chat-text-style*
                                      :width eikonal.clim:+fill+
                                      :height eikonal.clim:+fill+
                                      :display-time nil)))
    (setf (eikonal.clim:stream-recording-p pane) nil)
    (setf (eikonal.clim:stream-end-of-line-action pane) :allow)
    pane))

;;; ---------------------------------------------------------------------------
;;; DeepSeek configuration gate
;;; ---------------------------------------------------------------------------
;;;
;;; 没有模型凭据时，输入框不是「能用但发出去会失败」—— 根本不该显示。这里按
;;; harness 的凭据优先级看一眼：进程环境、`~/.dsh/.credentials.json`、项目
;;; `.env`、`~/.dsh/.env`。`~/.eikonal.d/config.lisp` 在造 frame 前已经读过，
;;; 它设的 `DEEPSEEK_API_KEY` 就是第一项；只读文件，不把值写进日志或界面。

(defun %chat-blank-string-p (value)
  (or (null value)
      (zerop (length (string-trim '(#\Space #\Tab #\Newline #\Return) value)))))

(defun %chat-json-has-nonblank-string-p (text key)
  "TEXT 里有没有 KEY 对应非空字符串值（足够用来判断凭据文件，不解析整棵树）。"
  (let* ((needle (format nil "\"~a\"" key))
         (length (length text))
         (start 0))
    (loop for found = (search needle text :start2 start)
          while found
          do (let ((position (+ found (length needle))))
               ;; JSON 允许键与冒号之间、冒号与值之间留空白。
               (loop while (and (< position length)
                                (member (char text position)
                                        '(#\Space #\Tab #\Newline #\Return)))
                     do (incf position))
               (when (and (< position length)
                          (char= (char text position) #\:))
                 (incf position)
                 (loop while (and (< position length)
                                  (member (char text position)
                                          '(#\Space #\Tab #\Newline #\Return)))
                       do (incf position))
                 (when (and (< position length)
                            (char= (char text position) #\"))
                   (let* ((value-start (1+ position))
                          (end (position #\" text :start value-start)))
                     (when (and end
                                (not (%chat-blank-string-p
                                      (subseq text value-start end))))
                       (return-from %chat-json-has-nonblank-string-p t)))))
               (setf start (1+ found)))
             (finally (return nil)))))

(defun %chat-dotenv-has-nonblank-value-p (pathname key)
  "PATHNAME 这个 .env 文件里有没有 KEY=<非空值>。"
  (when (probe-file pathname)
    (handler-case
        (with-open-file (in pathname :external-format :utf-8)
          (loop for line = (read-line in nil nil)
                while line
                do (let* ((trimmed (string-left-trim '(#\Space #\Tab) line))
                          (trimmed (if (and (>= (length trimmed) 7)
                                            (string-equal "export " (subseq trimmed 0 7)))
                                       (subseq trimmed 7)
                                       trimmed))
                          (equals (position #\= trimmed)))
                     (when (and equals
                                (string= (string-trim '(#\Space #\Tab)
                                                      (subseq trimmed 0 equals))
                                         key))
                       (let* ((value (string-trim '(#\Space #\Tab #\Return)
                                                  (subseq trimmed (1+ equals)))))
                         (when (and (>= (length value) 2)
                                    (member (char value 0) '(#\" #\'))
                                    (char= (char value 0)
                                           (char value (1- (length value)))))
                           (setf value (subseq value 1 (1- (length value)))))
                         (when (not (%chat-blank-string-p value))
                           (return-from %chat-dotenv-has-nonblank-value-p t)))))))
      (error () nil))))

(defun %chat-dsh-home-directory ()
  "harness 的家目录：$DSH_HOME，否则 ~/.dsh/。"
  (let ((home (uiop:getenv "DSH_HOME")))
    (if (not (%chat-blank-string-p home))
        (uiop:ensure-directory-pathname home)
        (merge-pathnames (make-pathname :directory '(:relative ".dsh"))
                         (user-homedir-pathname)))))

(defun %chat-project-directories ()
  (remove-duplicates
   (remove-if #'%chat-blank-string-p
              (list (namestring (uiop:getcwd))
                    (uiop:getenv "EIKONAL_DIRECTORY")))
   :test #'string=))

(defun chat-deepseek-configured-p ()
  "当前进程/凭据文件里有没有可用的 DEEPSEEK_API_KEY。

只判断是否存在非空值；不读环境里的值到界面或日志。`~/.eikonal.d/config.lisp`
在造 frame 前已经加载过，所以它设置的 env 会在这里被看到。"
  (or (not (%chat-blank-string-p (uiop:getenv "DEEPSEEK_API_KEY")))
      (let* ((home (%chat-dsh-home-directory))
             (credentials (merge-pathnames ".credentials.json" home)))
        (and (probe-file credentials)
             (handler-case
                 (%chat-json-has-nonblank-string-p
                  (uiop:read-file-string credentials) "DEEPSEEK_API_KEY")
               (error () nil))))
      (let ((home (%chat-dsh-home-directory)))
        (or (%chat-dotenv-has-nonblank-value-p
             (merge-pathnames ".env" home) "DEEPSEEK_API_KEY")
            (some (lambda (directory)
                    (%chat-dotenv-has-nonblank-value-p
                     (merge-pathnames ".env"
                                      (uiop:ensure-directory-pathname directory))
                     "DEEPSEEK_API_KEY"))
                  (%chat-project-directories))))))

(defun chat-input-usable-p (frame)
  "聊天输入框现在能不能收字（no DeepSeek 时输入窗格是停用的；关闭后为 NIL）。"
  (let ((input (and (typep frame 'eikonal) (frame-chat-input frame))))
    (and input (eikonal.clim:sheet-enabled-p input))))
