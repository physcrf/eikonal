;;; 聊天转录的**外观数据**：由主题设置，界面读取；本文件不依赖 CLIM。
;;;
;;; 为什么要这一层：T8c-3③ 把自绘窗格（气泡/代码卡/表格/图标）删掉之后，surface
;;; 只剩「角色行 + 正文」的裸文本。这些外观不该硬编码回 core，也不该强迫所有用户：
;;; 主题用 CUSTOM-THEME-SET-VARIABLES 设置 *CHAT-PRESENTATION*，core 的绘制层按数据
;;; 画；不设 = 纯文本（与当前行为一致）。
;;;
;;; 值的形状（全部可选，缺省见 +CHAT-PRESENTATION-DEFAULTS+）：
;;;
;;;   :role-header  :all / :process-only / nil
;;;                 消息前的角色行。纯文本默认 :all（保留 User/Assistant 行）；
;;;                 dsh 主题用 :process-only（正文不要角色行，过程行仍要图标/标题）。
;;;   :time         (:position :inline / :right)
;;;                 时间放角色行后面，还是画在消息右侧。
;;;   :user-bubble  (:enabled T :radius 20 :padding-x 14 :padding-y 5
;;;                  :max-width 0.82 :align :right :face chat-user)
;;;   :code-card    (:enabled T :radius 8 :padding 8 :margin-x 8 :header T
;;;                  :face chat-code :header-face chat-code-header
;;;                  :border-face chat-code-border)
;;;   :table        (:frame T :header T :padding 6 :margin-x 8 :radius 6
;;;                  :after 12 :header-face chat-table-header
;;;                  :accent-face chat-table-accent
;;;                  :border-face chat-table-border)
;;;   :process      (:icon T :row-gap 4 :title-summary T)
;;;   :gaps         (:message 16 :process 4)
;;;
;;; 这些都是**数据**；怎么画见 CHAT-PRESENTATION-PAINT（GUI）。主题只提供值，所以
;;; 换一套主题就换一套外观，core 不需要认 dsh。
(cl:in-package #:eikonal.chat)

(defvar *chat-presentation* nil
  "聊天转录的外观 plist，由主题设置；NIL = 纯文本。

主题里用 `(custom-theme-set-variables 'my-theme '(*chat-presentation* '(...)))`；
SET 的是 SYMBOL-VALUE，所以界面直接读这个变量即可。取值形状见本文件头。")

(defparameter +chat-presentation-defaults+
  '(:role-header :all
    :time (:position :inline)
    :user-bubble nil
    :code-card nil
    :table nil
    :process nil
    :gaps nil)
  "没有主题设置时的回落值；刻意保持为「现在的纯文本外观」。")

(defun chat-presentation-value (key &optional default)
  "当前外观里 KEY 的值；主题没设就用默认值。"
  (let ((presentation *chat-presentation*))
    (if (and (listp presentation) (member key presentation))
        (getf presentation key)
        (getf +chat-presentation-defaults+ key default))))

(defun chat-presentation-feature (key &optional (default :enabled))
  "嵌套 plist 里的开关：KEY 是外层键，DEFAULT 是优先看的内部键。

没写 `:ENABLED` 时也认 `:ICON` / `:TITLE-SUMMARY` / `:FRAME` / `:HEADER` 这些
更具体的开关，免得主题必须同时写两遍。"
  (let ((value (chat-presentation-value key)))
    (if (listp value)
        (or (getf value default)
            (getf value :icon)
            (getf value :title-summary)
            (getf value :frame)
            (getf value :header))
        value)))

(defun chat-presentation-time-position ()
  "时间的位置：:INLINE 或 :RIGHT。"
  (let ((value (chat-presentation-value :time '(:position :inline))))
    (if (listp value) (getf value :position :inline) value)))

(defun chat-presentation-inline-time-p ()
  (eq (chat-presentation-time-position) :inline))

(defun chat-presentation-right-time-p ()
  (eq (chat-presentation-time-position) :right))

(defun chat-presentation-role-header-p (role kind)
  "这条消息要不要投影出角色行。

:ALL 全要；:PROCESS-ONLY 只给过程行（助手正文/用户消息不要）；
NIL 全都不要。未知角色按「要」处理。"
  (let ((mode (chat-presentation-value :role-header :all)))
    (cond
      ((eq mode :all) t)
      ((null mode) nil)
      ((eq mode :process-only)
       (not (and (member role '(:user :assistant) :test #'eq)
                 (eq kind :text))))
      (t (not (null mode))))))

(defun chat-presentation-signature ()
  "影响消息投影的 presentation 位：变了下游的消息/节点缓存就要重建。"
  (list (chat-presentation-value :role-header :all)
        (chat-presentation-time-position)
        (chat-presentation-value :process)))

(defun chat-presentation-gap (kind &optional (default 0))
  "消息之间的间距：KIND 是 :MESSAGE 或 :PROCESS。"
  (let ((gaps (chat-presentation-value :gaps)))
    (if (listp gaps)
        (getf gaps kind default)
        default)))

;;; ---------------------------------------------------------------------------
;;; 过程行的图标对象
;;; ---------------------------------------------------------------------------
;;;
;;; 图标本身是数据（一个类别符号），画法在 GUI 的 chat-icons.lisp；这样 CHAT 仍然不
;;; 依赖 CLIM，而排版器把图标当一个普通行内对象量尺寸/画。

(defclass chat-icon-object ()
  ((category :initarg :category :initform :sparkle :reader chat-icon-category)
   ;; 折叠行的图标跟标题一起转灰（NIL = 用正文色）；画法在 GUI 那一侧。
   (ink :initarg :ink :initform nil :reader chat-icon-ink))
  (:documentation "过程行行首的图标对象；CATEGORY 见 CHAT-DRAW-CATEGORY-ICON。"))

(defun make-chat-icon (category &key ink)
  (make-instance 'chat-icon-object :category category :ink ink))

(defclass chat-live-tool-timer ()
  ((start :initarg :start :reader chat-live-tool-timer-start)
   ;; 过程行整行是次要信息的灰时，计时也跟它同色；NIL 让 GUI 用正文墨。
   (ink :initarg :ink :initform nil :reader chat-live-tool-timer-ink))
  (:documentation
   "正在运行的过程行上的实时计时（工具调用或临时思考行）。START 是
GET-INTERNAL-REAL-TIME 的读数；动画由
文档表面的行内对象时钟驱动，不重建整张转录。"))

(defun make-chat-live-tool-timer (start &key ink)
  (make-instance 'chat-live-tool-timer :start start :ink ink))

(defun chat-live-tool-timer-seconds (timer)
  "TIMER 已经跑了多少秒。"
  (max 0
       (/ (- (get-internal-real-time) (chat-live-tool-timer-start timer))
          (float internal-time-units-per-second))))

(defvar *chat-transcript-running* nil
  "投影转录时绑成真：会话正在跑回合。过程行据此决定要不要给正在跑的过程行
（工具调用或临时思考占位）挂计时。")

(defun chat-message-live-timer-p (message)
  "MESSAGE 是不是一条**正在跑的过程行**（折叠行上该挂实时计时）。

跑着的回合里，带 `LIVE-START` 的过程消息才计时：还没合并结果的工具调用，以及投影
临时造出来的实时思考占位行。合并了结果、思考落成消息或回合收尾后，这条消息就换成
不带 `LIVE-START` 的正式版本，计时对象跟着这次的投影消失。"
  (and *chat-transcript-running*
       (not (null (chat-message-live-start message)))
       (let ((kind (chat-message-kind message)))
         (or (not (eq kind :tool-call))
             (and (null (chat-message-merged-result message))
                  (null (chat-message-duration message)))))))

(defun chat-process-category (message)
  "过程消息该用哪一档图标。"
  (let ((kind (chat-message-kind message))
        (tool (string-downcase (or (chat-message-tool-name message) ""))))
    (case kind
      (:reasoning :think)
      (:question :question)
      (:interrupt :question)
      (:error :question)
      ((:tool-call :tool-result)
       (cond ((or (search "bash" tool) (search "shell" tool)
                  (search "exec" tool) (search "terminal" tool))
              :terminal)
             ((or (search "read" tool) (search "write" tool)
                  (search "edit" tool) (search "patch" tool))
              :edit)
             ((or (search "search" tool) (search "grep" tool)
                  (search "glob" tool) (search "find" tool))
              :search)
             ((or (search "web" tool) (search "fetch" tool)
                  (search "http" tool))
              :globe)
             ((or (search "task" tool) (search "agent" tool)
                  (search "subagent" tool))
              :checklist)
             ;; `lisp-*` 那一族是本机自己的 Lisp 工具（lisp-eval / lisp-inspect /
             ;; lisp-load / lisp-source / lisp-build …），单独一档：太极（黑白）。
             ((and (>= (length tool) 4) (string= "lisp" tool :end2 4))
              :taiji)
             ((or (search "code" tool) (search "lisp" tool))
              :code)
             (t :sparkle)))
      (otherwise :sparkle))))

(defun chat-process-title (message)
  "过程行的标题：思考 / 工具名 / 结果 / 报错……"
  (let ((kind (chat-message-kind message))
        (tool (chat-message-tool-name message)))
    (case kind
      (:reasoning "思考")
      (:tool-call (or tool "工具调用"))
      (:tool-result (if tool (format nil "~a 结果" tool) "工具结果"))
      (:error "报错")
      (:interrupt "已打断")
      (:question "提问")
      (:system "系统")
      (otherwise (string-capitalize (string kind))))))

(defvar *process-summary-fitter* nil
  "把摘要压进可用宽度的函数 (MESSAGE TEXT) -> 字符串；NIL 就用 48 字的默认截断。

这一层不知道面板有多宽、也不该知道（`eikonal.chat` 不依赖 CLIM）。图形层把面板绑进来，
按**像素**算出这一行还剩几个字，截在边界上（见 CHAT-FIT-PROCESS-SUMMARY）。")

(defun chat-last-nonempty-line (text)
  "TEXT 里最后一条非空行（去掉行尾空白）；没有给 NIL。"
  (let ((last nil))
    (with-input-from-string (in (or text ""))
      (loop for line = (read-line in nil nil)
            while line
            for trimmed = (string-right-trim '(#\Space #\Tab #\Return) line)
            unless (zerop (length (string-trim '(#\Space #\Tab #\Return) line)))
              do (setf last trimmed)))
    last))

(defparameter +chat-tool-preview-keys+
  '("command" "path" "file_path" "file"
    ;; Lisp 工具族（lisp-eval / lisp-load / lisp-source / lisp-inspect / lisp-build）：
    ;; 表单一节（form / forms）、ASDF 系统（system）、查询目标（name）、无参 op。
    "form" "forms" "pattern" "query" "url" "system" "name" "description" "op")
  "工具调用参数里适合当摘要的键，按优先级。")

(defun chat-json-string-value (text key)
  "从 TEXT 里取 `\"KEY\": \"...\"` 的字符串值；没有给 NIL。

只认字符串值，不引 JSON 依赖：工具参数是模型写的 JSON，界面只需要 `command` / `path`
这几个键的一小段预览，不值得为它把整个解析器拉进 CHAT 核心。"
  (let* ((marker (format nil "\"~a\"" key))
         (at (search marker text)))
    (when at
      (let ((colon (position #\: text :start (+ at (length marker)))))
        (when colon
          (let ((quote (position #\" text :start (1+ colon))))
            (when quote
              (with-output-to-string (out)
                (loop for index from (1+ quote) below (length text)
                      for character = (char text index)
                      do (cond
                           ((char= character #\\)
                            (incf index)
                            (when (< index (length text))
                              (let ((escaped (char text index)))
                                (case escaped
                                  ((#\n #\r #\t) (write-char #\Space out))
                                  (t (write-char escaped out))))))
                           ((char= character #\") (return))
                           (t (write-char character out))))))))))))

(defun chat-tool-argument-preview (message)
  "单条工具调用（结果还没回来）那一行的摘要：从参数里挑 `command` / `path` 等。

以前这里对 `:tool-call` 一律不给摘要（怕把 JSON 摊开），结果工具正在跑的那几秒里
折叠行只剩一个工具名，看上去是空的，等结果回来才「填满」（用户 2026-11-04 报
「bash 后面是空的，隔一会之后之前填充满」）。"
  (chat-tool-arguments-preview (chat-message-text message)))

(defun chat-tool-arguments-preview (arguments)
  "从工具调用参数 JSON 里抽一行摘要（`command` / `path` / `form` / `system` …）；没有可用键给 NIL。

 实时思考框在工具执行期间也用它来显示 bash 的命令、lisp-eval 的 form 等。"
  (let ((text arguments))
    (when (and text (plusp (length text)))
      (loop for key in +chat-tool-preview-keys+
            for value = (chat-json-string-value text key)
            for trimmed = (and value
                               (string-trim '(#\Space #\Tab #\Return #\Newline)
                                            value))
            when (and trimmed (plusp (length trimmed)))
              return (substitute #\Space #\Newline trimmed)))))

(defun chat-first-nonempty-line (text)
  "TEXT 里第一条非空行（去掉两端空白）；没有给 NIL。"
  (with-input-from-string (in (or text ""))
    (loop for line = (read-line in nil nil)
          while line
          for trimmed = (string-trim '(#\Space #\Tab #\Return) line)
          when (plusp (length trimmed)) return trimmed)))

(defun chat-process-summary (message &key live)
  "过程行标题后面那句短摘要；工具调用的 JSON 参数不适合，只给非 tool-call —— 但**合并
出来的工具行**（调用 + 结果，见 CHAT-MERGE-TOOL-CALL-AND-RESULT）例外：拿结果那一段
的第一行当摘要。

LIVE 为真（实时思考那一行）时取**最后一条非空行**：模型每来一段，摘要就跟着走到最新
一句；取第一行的话，第一行写完以后这一行就再也不动了。

非 LIVE 时摘要就是正文**第一行**：折叠起来的那条消息靠它告诉人「这一条讲的是什么」，
所以不写「（已折叠）」，也不提前砍成固定长度 —— 由图形层按面板宽度截断并补省略号。"
  (let* ((text (string-trim '(#\Space #\Tab #\Return #\Newline)
                            (or (chat-message-text message) "")))
         (line (cond (live (chat-last-nonempty-line text))
                     ((eq (chat-message-kind message) :tool-call)
                      ;; 合并行拿结果那一段；还没合并的单条调用从参数里挑 command/path
                      ;; 预览 —— 只留一个工具名的话，工具正在跑的那几秒整行是空的，
                      ;; 等结果回来才「填满」（用户 2026-11-04 报）。
                      (let ((result (chat-message-merged-result message)))
                        (cond
                          (result (or (chat-first-nonempty-line result) "（无输出）"))
                          (t (chat-tool-argument-preview message)))))
                     (t (subseq text 0 (min (length text)
                                            (or (position #\Newline text)
                                                (length text))))))))
    (when (and line (plusp (length line)))
      (cond (*process-summary-fitter*
             (funcall *process-summary-fitter* message line))
            ((> (length line) 48)
             (concatenate 'string (subseq line 0 48) "…"))
            (t line)))))

(defun chat-process-header-nodes (message &key (summary t) (collapsed nil) live)
  "过程行的显示节点：图标 + 标题（+ 耗时）+ 摘要（正文第一行，淡色）。

SUMMARY 为真才带摘要：折叠起来时才需要它替正文说话；展开后正文就在下面，再重复一遍
反而啰嗦（见 MESSAGE-NODE-CHILDREN）。COLLAPSED 为真时整行（图标 + 标题 + 摘要）用
`*META-INK*`：折叠行是次要信息，和回答同色会抢读。

摘要单独一段、用 `*META-INK*`：它和标题不是一回事 —— 标题是「这是什么」（思考 / 工具名），
摘要是「里面写了什么」，同色同粗会把两件事混成一句（用户 2026-11-02 要求照 dsh web：
思考后面接正文第一行，边界处省略）。"
  (let* ((title (chat-process-title message))
         (summary (and summary (chat-process-summary message :live live)))
         (timer (and (chat-message-live-timer-p message)
                     (make-chat-live-tool-timer
                      (chat-message-live-start message)
                      :ink (or *meta-ink* (chat-fold-ink))))))
    (append
     (list (eikonal.document:make-inline-object
            (make-chat-icon (chat-process-category message)
                            ;; 过程行的折叠框图标一直是次要信息的灰：折叠/展开都不加黑。
                            ;; （用户 2026-12-15：「思考的折叠框前面不用加黑加粗」。）
                            :ink (or *meta-ink* (chat-fold-ink))))
           (eikonal.document:make-text-run
            ;; 已完成的过程行不带静态耗时（用户 2026-11-02 要求）：完成后的每步耗时
            ;; 只在过程串那一行报总数（见 CHAT-GROUP-SUMMARY-NODE）；正在跑的行另有
            ;; 行内实时计时对象，见 CHAT-MESSAGE-LIVE-TIMER-P。
            (format nil " ~a" title)
            ;; 标题不加粗（用户 2026-12-15：折叠框前面不用加黑加粗）；折叠起来整行是
            ;; 次要信息的灰，展开后标题仍是过程标题，墨色一起走灰。
            :attributes (list :ink (or *meta-ink* (chat-fold-ink)))))
     (when summary
       (list (eikonal.document:make-text-run
              (format nil " · ~a" summary)
              :attributes (when *meta-ink* (list :ink *meta-ink*)))))
     (when timer
       (list (eikonal.document:make-text-run " ")
             (eikonal.document:make-inline-object timer))))))
