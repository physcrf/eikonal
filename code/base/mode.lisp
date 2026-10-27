;;; 模式（MODE）：一个缓冲区可以处于的一种命名状态。模式决定三件事 ——
;;;
;;;   1. 按键在哪张命令表里查（MODE-COMMAND-TABLE）；
;;;   2. 编辑器变量取什么默认值（MODE-VARIABLES）；
;;;   3. 用哪个视图显示（MODE-VIEW-MAKER）。
;;;
;;; 一个缓冲区同时只有一个 **major mode**，外加任意多个 **minor mode**。这是 Emacs /
;;; Lem 的那套分工：major 决定视图与基础命令表，minor 只叠命令表、钩子和每缓冲区状态。
;;; 命令表的叠法在界面层（见 GUI 的 EFFECTIVE-COMMAND-TABLE）：局部 minor 优先于
;;; major，major 优先于 global minor；base 这一层只把「有哪些表」按顺序交出去。
;;;
;;; 模式是核心**故意**留出来的扩展点：核心不加载任何语言，一门语言就是以模式的
;;; 形式进来的 —— 写一个 ASDF 系统，里面 DEFINE-MODE 一个模式，再写进
;;; EIKONAL.PACKAGE.RUNTIME 的清单（见 documentation/extending.md）。
;;;
;;; 命令表是界面管理器的对象（CLIM 的 command table）。这个文件只把它原样存下、
;;; 原样交出去，从不看里面 —— 所以 EIKONAL.BASE 仍然与界面管理器无关。
(cl:in-package #:eikonal.base)

(defclass mode ()
  ((%name :initarg :name :reader mode-name)
   ;; 给人看的那份名字（模式行、补全列表）；NIL 就用 NAME。
   (%description :initarg :description :initform nil :reader mode-description)
   ;; 同类模式内的组合顺序：越大越靠前（见 ACTIVE-MODES）。默认 0。
   (%priority :initarg :priority :initform 0 :reader mode-priority)
   ;; 模式行短名；NIL 表示退回 DESCRIPTION / NAME。
   (%lighter :initarg :lighter :initform nil :reader mode-lighter)
   ;; 每缓冲区状态的类；NIL 表示这个模式没有状态（见 MAKE-MODE-STATE）。
   (%state-class :initarg :state-class :initform nil :reader mode-state-class)
   ;; 显示这个模式的缓冲区用哪个视图类；NIL 表示用编辑器默认视图。类对象由界面层
   ;; 解析（base 不认识视图类），这个文件只存。
   (%view-class :initarg :view-class :initform nil :reader mode-view-class)
   ;; 这个模式的缓冲区用哪个分析器类；NIL 表示基础分析器。由 EIKONAL.SYNTAX.FUNDAMENTAL
   ;; 的 MAKE-MODE-ANALYZER 解析（base 不认识分析器类），这个文件只存。
   (%analyzer-class :initarg :analyzer-class :initform nil :reader mode-analyzer-class)
   ;; 行注释前缀（字符串），如 ";; " 或 "# "；NIL 表示用默认 ";; "。
   (%comment-syntax :initarg :comment-syntax :initform nil :reader mode-comment-syntax)
   ;; 变量从哪个模式继承；见 MODE-VARIABLE。
   (%parent :initarg :parent :initform nil :reader mode-parent)
   ;; (变量 . 值) 的表；变量本身是符号。
   (%variables :initarg :variables :initform '() :reader mode-variables)
   ;; 这个模式的缓冲区在哪张命令表里查按键。存的是**表的指称**（表名符号/字符串，
   ;; 或者表对象本身）—— 解成表是界面管理器那一步的事（CLIM 的 FIND-COMMAND-TABLE
   ;; 两种都收），这个文件只看不管，所以 EIKONAL.BASE 仍然与界面管理器无关。
   (%command-table :initarg :command-table :initform nil :reader mode-command-table)
   ;; `DEFINE-MODE` 的 `:KEYS` 声明（`(命令 手势表)` 的列表），还没落表；落表由
   ;; 界面层的安装器做，见 INSTALL-MODE-KEYS。
   (%key-bindings :initarg :key-bindings :initform '() :reader mode-key-bindings)
   ;; 一个参数的函数：缓冲区 → 显示它的视图；NIL 表示用编辑器默认的视图。
   (%view-maker :initarg :view-maker :initform nil :reader mode-view-maker)
   ;; 进入这个模式（或切换 minor 的开/关）时跑的钩子名。DEFINE-MODE /
   ;; DEFINE-MINOR-MODE 默认给 `<名字>-HOOK`，也可以显式传 :HOOK。
   (%hook :initarg :hook :initform nil :reader mode-hook)
   ;; 离开一个 major mode 之前跑的钩子；见 SET-BUFFER-MODE。扩展在进入时装的装饰、
   ;; 观察者、minor mode 应该在这里撤掉，否则切走之后没有第二个收口点。
   (%leave-hook :initarg :leave-hook :initform nil :reader mode-leave-hook)
   ;; 定义来源（SB-C:SOURCE-LOCATION 或 NIL）；见 SOURCE.LISP。
   (%source :initarg :source :initform nil :reader mode-source)
   ;; 定义顺序：REGISTER-MODE 首次登记时发号；PRIORITY 相同时按它排，于是顺序只由
   ;; 定义决定，不随谁先开启漂移。
   (%definition-order :initform nil :accessor mode-definition-order)))

(defmethod print-object ((mode mode) stream)
  (print-unreadable-object (mode stream :type t)
    (format stream "~a" (mode-name mode))))

;;; ---------------------------------------------------------------------------
;;; minor mode
;;; ---------------------------------------------------------------------------

(defclass minor-mode (mode)
  ((%enable-hook :initarg :enable-hook :initform nil :reader minor-mode-enable-hook)
   (%disable-hook :initarg :disable-hook :initform nil :reader minor-mode-disable-hook))
  (:documentation
   "叠在 major mode 上的一层状态：只贡献命令表/钩子，不换视图。

MINOR-MODE 不另开一个 `mode` 概念：名字、父模式、变量、命令表都沿用 MODE 的槽；
只是多两个开/关钩子，且 ENABLE-MINOR-MODE 不会去动 BUFFER-MODE。"))

(defclass global-minor-mode (minor-mode)
  ()
  (:documentation
   "对所有缓冲区都生效的 minor mode；开/关只改 `*GLOBAL-MINOR-MODES*`，不写缓冲区。"))

;;; ---------------------------------------------------------------------------
;;; 每缓冲区状态
;;; ==========
;;;
;;; 模式可以声明 `:STATE-CLASS`；带状态的模式在**进入时**造一个 state 对象、离开时丢弃。
;;; 配置（用户可改的缩进宽度之类）仍然走 EDITOR-VARIABLE；解析缓存、overlay 这类运行时
;;; 数据放这里 —— 它有类型、有创建/销毁时机，热重载时随类定义一起升级。
;;;
;;; 默认实现什么都不做：不给 `:STATE-CLASS` 的模式拿到的状态是 NIL，`MODE-ENTER` /
;;; `MODE-LEAVE` 仍然会被调用（参数 NIL），扩展可以只靠方法做事。

(defclass mode-state ()
  ((%mode   :initarg :mode   :initform nil :reader state-mode)
   (%buffer :initarg :buffer :initform nil :reader state-buffer))
  (:documentation "一个模式在某个缓冲区上的运行时状态；见 `MAKE-MODE-STATE`。"))

(defgeneric make-mode-state (mode buffer)
  (:documentation "给 MODE 在 BUFFER 上造状态；没有 `:STATE-CLASS` 时返回 NIL。"))

(defgeneric mode-enter (mode buffer state)
  (:documentation "模式进入 BUFFER 之后调用；STATE 可能是 NIL。

这里做每缓冲区的初始化（建解析缓存、挂观察者），`DEFINE-MODE` 的 body 是加载时跑的，
不是每缓冲区 —— 这是两者最大的区别。"))

(defgeneric mode-leave (mode buffer state)
  (:documentation "模式离开 BUFFER 之前调用；STATE 可能是 NIL。

这里撤掉 `MODE-ENTER` 装的东西。跑完它之后调用方才跑模式的 `:LEAVE-HOOK`，最后丢状态。"))

(defmethod make-mode-state ((mode mode) buffer)
  (let ((class (mode-state-class mode)))
    (when class
      (make-instance class :mode mode :buffer buffer))))

(defmethod mode-enter ((mode mode) buffer state)
  (declare (ignore mode buffer state))
  nil)

(defmethod mode-leave ((mode mode) buffer state)
  (declare (ignore mode buffer state))
  nil)

;;; 注册表
;;; ======
;;;
;;; 模式按名字登记（字符串，不分大小写），这样 `M-x set-mode` 的补全和按文件类型
;;; 找模式都能把它找回来。符号也行 —— (FIND-MODE 'LISP-MODE) 与
;;; (FIND-MODE "lisp-mode") 是同一个模式。

(defvar *modes* (make-hash-table :test #'equalp)
  "模式名（字符串，不分大小写）→ 模式。")

(defun mode-name-of (designator)
  "把模式的指称（模式对象、字符串或符号）化成注册表用的键。"
  (etypecase designator
    (mode (mode-name designator))
    (string designator)
    (symbol (string-downcase (symbol-name designator)))))

(defvar *mode-definition-counter* 0
  "模式定义序的发号器；REGISTER-MODE 首次登记一个模式时加一。")

(defun register-mode (mode)
  "把 MODE 登记进 *MODES*，返回它。DEFINE-MODE / DEFINE-MINOR-MODE 会调这个。

同名但来自另一个文件的模式会发一条 warning：Lem 的
`CHECK-ALREADY-DEFINED-COMMAND` 做的是同一件事。重载同一个文件（来源相同）不报。

首次登记时给 MODE 发一个定义序（`MODE-DEFINITION-ORDER`）；热重载沿用旧号，于是
同 PRIORITY 的两个模式无论谁先被打开，顺序都不变。"
  (let* ((key (mode-name mode))
         (old (gethash key *modes*)))
    (when (and old
               (not (eq old mode))
               (source-location-p (mode-source old))
               (source-location-p (mode-source mode))
               (not (equal (source-location-string (mode-source old))
                           (source-location-string (mode-source mode)))))
      (warn "模式 ~a 已经在 ~a 定义过，现在又被 ~a 覆盖。"
            key
            (source-location-string (mode-source old))
            (source-location-string (mode-source mode))))
    (unless (mode-definition-order mode)
      (setf (mode-definition-order mode) (incf *mode-definition-counter*)))
    (setf (gethash key *modes*) mode)
    mode))

(defun unregister-mode (designator)
  "把 MODE（对象、名字或符号）从注册表里摘掉，返回摘没摘到。

只影响**之后**的 FIND-MODE 与按文件类型自动选择；已经打开着的缓冲区仍然持有那个模式
对象（Lisp 没有 unload，ASDF 里的代码也还在）。禁用扩展时用它让新缓冲区不再选中它。
"
  (remhash (mode-name-of designator) *modes*))

(defun find-mode (designator)
  "按名字找模式，没有就 NIL。"
  (gethash (mode-name-of designator) *modes*))

(defun all-registered-modes ()
  "所有已登记的模式（major + minor），按名字排序。"
  (sort (loop for mode being the hash-values of *modes* collect mode)
        #'string-lessp :key #'mode-name))

(defun all-modes ()
  "所有已登记的 **major** 模式，按名字排序。

`M-x Set mode` 只该列出 major：minor 的开关是它自己的命令。"
  (remove-if (lambda (mode) (typep mode 'minor-mode))
             (all-registered-modes)))

(defun all-minor-modes ()
  "所有已登记的 minor 模式，按名字排序。"
  (remove-if-not (lambda (mode) (typep mode 'minor-mode))
                 (all-registered-modes)))

(defun ensure-mode-object (designator)
  "把模式指称化成模式对象；找不到就报错。"
  (etypecase designator
    (mode designator)
    (symbol (or (find-mode designator)
                (error "没有这个模式：~a" designator)))
    (string (or (find-mode designator)
                (error "没有这个模式：~a" designator)))))

;;; ---------------------------------------------------------------------------
;;; 缓冲区上的模式状态
;;; ==================
;;;
;;; 状态放在**缓冲区**上，不放在视图上：一个缓冲区可以在多个窗格里各有一个视图
;;; （窗口分区就是这样），模式是缓冲区的东西，两边看到的必须是同一个。
;;;
;;; 这个 mixin 由 STANDARD-BUFFER 混进来。对别的缓冲区类型，BUFFER-MODE 与
;;; BUFFER-EDITOR-VARIABLES 的默认方法返回 NIL —— 也就是「没有模式、没有自己的
;;; 变量」，一切照旧走全局表。

(defclass mode-mixin ()
  ((%mode :initform nil :accessor buffer-mode)
   (%editor-variables :initform '() :accessor buffer-editor-variables)
   ;; 局部 minor mode，最近开的在前；见 ACTIVE-MINOR-MODES。
   (%minor-modes :initform '() :accessor buffer-minor-modes)
   ;; 界面层算出来的复合命令表缓存；模式一变就 INVALIDATE 掉。base 只存指针，
   ;; 不解释它是什么。
   (%command-table-cache :initform nil :accessor buffer-command-table-cache)
   ;; 缓存是按哪一代全局模式表算出来的；见 *COMMAND-TABLE-GENERATION*。
   (%command-table-generation :initform -1
                              :accessor buffer-command-table-generation)
   ;; 每缓冲区状态：(模式对象 . 状态) 的 alist；见 BUFFER-MODE-STATE。
   (%mode-states :initform '() :accessor buffer-mode-states)))

(defmethod buffer-mode ((buffer buffer))
  nil)

(defmethod buffer-editor-variables ((buffer buffer))
  nil)

(defmethod buffer-minor-modes ((buffer buffer))
  nil)

(defmethod buffer-command-table-cache ((buffer buffer))
  nil)

(defmethod buffer-command-table-generation ((buffer buffer))
  -1)

(defmethod buffer-mode-states ((buffer buffer))
  nil)

;;; ---------------------------------------------------------------------------
;;; 状态的生命周期
;;; =================

(defun buffer-mode-state (buffer mode &optional default)
  "BUFFER 上 MODE 的状态对象；没有就给 DEFAULT。"
  (let ((pair (assoc mode (buffer-mode-states buffer) :test #'eq)))
    (if pair (cdr pair) default)))

(defun (setf buffer-mode-state) (value buffer mode)
  "设置 (BUFFER, MODE) 的状态；VALUE 为 NIL 时删掉这一项。返回 VALUE。"
  (let ((pair (assoc mode (buffer-mode-states buffer) :test #'eq)))
    (cond (value
           (if pair
               (setf (cdr pair) value)
               (push (cons mode value) (buffer-mode-states buffer))))
          (pair
           (setf (buffer-mode-states buffer)
                 (delete mode (buffer-mode-states buffer)
                         :key #'car :test #'eq))))
    value))

(defvar *mode-error-reporter* nil
  "模式生命周期出错时调用的函数，签名 `(CONTROL &REST ARGS)`。

NIL 表示退回 `WARN`。界面层把它绑成迷你缓冲的消息显示；base 不依赖界面，所以默认只
警告 —— 但**不打断**模式切换：一个扩展的状态类坏了，编辑器不能因此切不动模式。")

(defun report-mode-error (control &rest arguments)
  "报告一条模式生命周期错误；见 `*MODE-ERROR-REPORTER*`。"
  (if *mode-error-reporter*
      (apply *mode-error-reporter* control arguments)
      (warn "~?" control arguments)))

(defun %call-mode-lifecycle (description thunk)
  "跑 THUNK；出错只报告，不往外抛。"
  (handler-case (funcall thunk)
    (error (condition)
      (report-mode-error "~a 出错：~a" description condition))))

(defun enter-mode (buffer mode)
  "在 BUFFER 上进入 MODE：造状态、调 `MODE-ENTER`，返回状态。

状态已经存在时直接返回它，**不重复调用** `MODE-ENTER`（重复开一个 minor 不该把它的
缓存扔掉）。造状态或进入出错只报告，模式切换继续。"
  (or (buffer-mode-state buffer mode)
      (let ((state nil))
        (%call-mode-lifecycle
         (format nil "~a 的状态创建" (mode-name mode))
         (lambda () (setf state (make-mode-state mode buffer))))
        (setf (buffer-mode-state buffer mode) state)
        (%call-mode-lifecycle
         (format nil "~a 的 MODE-ENTER" (mode-name mode))
         (lambda () (mode-enter mode buffer state)))
        state)))

(defun leave-mode (buffer mode)
  "离开 BUFFER 上的 MODE：调 `MODE-LEAVE`，返回状态。

状态**先留着**，调用方跑完模式的 `:LEAVE-HOOK` 再 `DROP-MODE-STATE` —— 钩子要能看见
进入时建的东西。"
  (let ((state (buffer-mode-state buffer mode)))
    (%call-mode-lifecycle
     (format nil "~a 的 MODE-LEAVE" (mode-name mode))
     (lambda () (mode-leave mode buffer state)))
    state))

(defun drop-mode-state (buffer mode)
  "丢掉 (BUFFER, MODE) 的状态，返回丢掉的那个。"
  (let ((state (buffer-mode-state buffer mode)))
    (setf (buffer-mode-state buffer mode) nil)
    state))

(defvar *command-table-generation* 0
  "全局模式表的代数：每次开关 **global minor mode** 就加一。

有效命令表缓存在每个缓冲区上（见 BUFFER-COMMAND-TABLE-CACHE），而 global minor 对
**所有**缓冲区生效。只失效调用方传进来的那个缓冲区是不够的：在 A 里打开 global minor，
B 的缓存还是旧表，B 里新键按不出来、关掉的键还在按。界面层把这一代记在缓冲区上，
对不上就重算 —— 不必维护一张「所有缓冲区」的表。")

(defun note-global-mode-change ()
  "告诉界面层：全局模式表变了，所有缓冲区的缓存都作废。返回新的代数。"
  (incf *command-table-generation*))

(defvar *global-minor-modes* '()
  "对所有缓冲区生效的 minor mode；顺序由 ORDER-MODES 决定，不靠表里的先后。")

(defun global-minor-mode-p (mode)
  "MODE 是不是 GLOBAL-MINOR-MODE。"
  (typep (ensure-mode-object mode) 'global-minor-mode))

(defun minor-mode-active-p (buffer mode)
  "MODE 在 BUFFER 上是不是开着（局部或 global）。"
  (let ((mode (ensure-mode-object mode)))
    (or (member mode (buffer-minor-modes buffer) :test #'eq)
        (member mode *global-minor-modes* :test #'eq))))

(defun mode-before-p (a b)
  "模式 A 是否该排在 B 前面：PRIORITY 大的在前，同分按定义序，再同则按名字。

定义序由 REGISTER-MODE 发，不随开启顺序变 —— 于是两个 minor 抢同一个键时，谁赢只
取决于定义，和用户先开了谁无关。"
  (let ((pa (mode-priority a))
        (pb (mode-priority b)))
    (cond ((/= pa pb) (> pa pb))
          ((and (mode-definition-order a) (mode-definition-order b))
           (< (mode-definition-order a) (mode-definition-order b)))
          (t (string-lessp (mode-name a) (mode-name b))))))

(defun order-modes (modes)
  "按组合顺序排 MODES；返回新表，不改调用方那张。"
  (stable-sort (copy-list modes) #'mode-before-p))

(defun active-minor-modes (buffer)
  "BUFFER 上开着的 minor mode：局部在前、global 在后；各自按 PRIORITY / 定义序排。"
  (append (order-modes (buffer-minor-modes buffer))
          (order-modes *global-minor-modes*)))

(defun all-active-modes (buffer)
  "BUFFER 的局部 minor、major、global minor，按命令表优先级排列。"
  (let ((major (buffer-mode buffer)))
    (append (order-modes (buffer-minor-modes buffer))
            (when major (list major))
            (order-modes *global-minor-modes*))))

(defun active-mode-command-tables (buffer)
  "BUFFER 的有效命令表指称，按优先级排列；没有表的模式跳过。"
  (loop for mode in (all-active-modes buffer)
        for table = (mode-command-table mode)
        when table
          collect table))

(defun active-minor-mode-names (buffer)
  "BUFFER 上开着的 minor mode 的可读名字，顺序同 ACTIVE-MINOR-MODES。

优先用 LIGHTER（模式行短名），其次 DESCRIPTION，最后注册名；给 MODE LINE / 审计用。"
  (mapcar (lambda (mode)
            (or (mode-lighter mode) (mode-description mode) (mode-name mode)))
          (active-minor-modes buffer)))

(defun buffer-comment-syntax (buffer)
  "BUFFER 的行注释前缀；模式没声明 `:COMMENT-SYNTAX` 时用 \";; \"。

注释命令（GUI 的 com-comment-line / com-uncomment-line）读它，于是同一个键在 Lisp 和
shell 里插不同的前缀。"
  (let ((mode (buffer-mode buffer)))
    (or (and mode (mode-comment-syntax mode)) ";; ")))

(defun mode-summary (buffer)
  "BUFFER 的模式摘要（plist）；给 DESCRIBE-MODE、审计和程序用。

没有模式时 :MODE 是 NIL，其余字段也是 NIL —— 也就是「fundamental 行为」。"
  (let ((major (buffer-mode buffer)))
    (list :mode (and major (mode-name major))
          :description (and major (mode-description major))
          :class (and major (class-name (class-of major)))
          :parent (and major (mode-parent major) (mode-name (mode-parent major)))
          :priority (and major (mode-priority major))
          :lighter (and major (mode-lighter major))
          :state-class (and major (mode-state-class major))
          :view-class (and major (mode-view-class major))
          :analyzer-class (and major (mode-analyzer-class major))
          :comment-syntax (and major (mode-comment-syntax major))
          :source (and major (mode-source major))
          :command-tables (active-mode-command-tables buffer)
          :minor-modes (mapcar #'mode-name (active-minor-modes buffer)))))

(defun mode-summary-string (buffer)
  "把 `MODE-SUMMARY` 渲染成一行；给 DESCRIBE-MODE 和审计用。

模式行的空间只有一行，所以这里也只给一行：要看细节用 `MODE-SUMMARY` 的 plist。"
  (let ((summary (mode-summary buffer)))
    (if (null (getf summary :mode))
        "无模式（fundamental 行为）"
        (with-output-to-string (stream)
          (format stream "~a~@[ (~a)~] · 类 ~a"
                  (getf summary :mode) (getf summary :description)
                  (getf summary :class))
          (format stream "~@[ · 父 ~a~]" (getf summary :parent))
          (format stream " · priority ~a" (getf summary :priority))
          (format stream "~@[ · ~a~]" (getf summary :lighter))
          (format stream "~@[ · state ~a~]" (getf summary :state-class))
          (format stream "~@[ · view ~a~]" (getf summary :view-class))
          (format stream "~@[ · analyzer ~a~]"
                  (getf summary :analyzer-class))
          (format stream "~@[ · comment ~s~]"
                  (getf summary :comment-syntax))
          (format stream "~@[ · 表 ~{~a~^, ~}~]" (getf summary :command-tables))
          (format stream "~@[ · minor ~{~a~^, ~}~]"
                  (getf summary :minor-modes))))))

(defun invalidate-buffer-command-table (buffer)
  "丢掉 BUFFER 的复合命令表缓存；下次按键重新算。"
  (setf (buffer-command-table-cache buffer) nil)
  buffer)

(defun run-minor-mode-hook (mode hook buffer)
  "跑 MODE 的一个开/关钩子；HOOK 是符号或 NIL。"
  (when hook
    (run-hook-for-buffer hook buffer buffer)))

(defun run-mode-hook (buffer mode)
  "跑 BUFFER 进入 MODE 的钩子；MODE 的 :HOOK 为 NIL 就什么都不做。"
  (when (and mode (mode-hook mode))
    (run-hook-for-buffer (mode-hook mode) buffer buffer)))

(defun run-mode-leave-hook (buffer mode)
  "跑 BUFFER 离开 MODE 之前的钩子；MODE 的 :LEAVE-HOOK 为 NIL 就什么都不做。

参数是缓冲区和**旧模式**，与进入钩子区分开：扩展在进入时装的装饰/观察者/minor mode
应该在这里按旧模式撤掉。"
  (when (and mode (mode-leave-hook mode))
    (run-hook-for-buffer (mode-leave-hook mode) buffer buffer mode)))

(defun enable-minor-mode (buffer mode)
  "在 BUFFER 上打开 MINOR MODE，返回它。

GLOBAL-MINOR-MODE 只改 `*GLOBAL-MINOR-MODES*`；普通的写 BUFFER 的局部列表。两者都会
建状态（没有 `:STATE-CLASS` 时是 NIL）、让命令表缓存失效，并跑 :ENABLE-HOOK、再跑模式
自己的 :HOOK。"
  (let ((mode (ensure-mode-object mode))
        (global nil))
    (check-type mode minor-mode)
    (cond ((typep mode 'global-minor-mode)
           (pushnew mode *global-minor-modes* :test #'eq)
           (setf global t))
          ((null (member mode (buffer-minor-modes buffer) :test #'eq))
           (push mode (buffer-minor-modes buffer))))
    ;; 状态在钩子之前建好：钩子要看得见 MODE-ENTER 装的东西。
    (enter-mode buffer mode)
    (invalidate-buffer-command-table buffer)
    (when global (note-global-mode-change))
    (run-minor-mode-hook mode (minor-mode-enable-hook mode) buffer)
    (run-mode-hook buffer mode)
    mode))

(defun disable-minor-mode (buffer mode)
  "在 BUFFER 上关掉 MINOR MODE，返回它。

顺序是 `MODE-LEAVE` → :DISABLE-HOOK → :HOOK → 丢状态：钩子要看得见状态。"
  (let ((mode (ensure-mode-object mode))
        (global nil))
    (check-type mode minor-mode)
    (cond ((typep mode 'global-minor-mode)
           (setf *global-minor-modes*
                 (delete mode *global-minor-modes* :test #'eq))
           (setf global t))
          (t
           (setf (buffer-minor-modes buffer)
                 (delete mode (buffer-minor-modes buffer) :test #'eq))))
    (leave-mode buffer mode)
    (invalidate-buffer-command-table buffer)
    (when global (note-global-mode-change))
    (run-minor-mode-hook mode (minor-mode-disable-hook mode) buffer)
    (run-mode-hook buffer mode)
    (drop-mode-state buffer mode)
    mode))

(defun toggle-minor-mode (buffer mode)
  "按当前状态打开/关掉 MINOR MODE，返回它。"
  (if (minor-mode-active-p buffer mode)
      (disable-minor-mode buffer mode)
      (enable-minor-mode buffer mode)))

;;; 编辑器变量
;;; ==========
;;;
;;; 一个变量按五级找值：缓冲区自己的 → major mode（再沿模式祖先往上）→ 局部 minor
;;; mode（最近开的优先）→ global minor mode → 全局表 → 调用方给的默认值。
;;;
;;; 「缓冲区自己的」这一级是给用户的：模式给的是默认值，用户改了之后那个值只影响
;;; 这一个缓冲区，切换模式也不会把它冲掉。

(defvar *global-editor-variables* (make-hash-table)
  "变量名（符号）→ 值；所有缓冲区的兜底。")

(defun mode-variable (mode name)
  "MODE 给编辑器变量 NAME 的值，以及它到底给没给（第二个值）。

沿 MODE-PARENT 往上找，所以继承自别的模式的模式看到的是父模式的变量当默认值。"
  (loop for current = mode then (mode-parent current)
        while current
        for pair = (assoc name (mode-variables current))
        when pair
          do (return (values (cdr pair) t))
        finally (return (values nil nil))))

(defun %mode-variable-in-list (modes name)
  (dolist (mode modes)
    (multiple-value-bind (value found) (mode-variable mode name)
      (when found
        (return-from %mode-variable-in-list (values value t)))))
  (values nil nil))

(defun editor-variable (buffer name &optional default)
  "缓冲区 BUFFER 的编辑器变量 NAME 的值（见文件头的查找顺序）。"
  (let ((pair (assoc name (buffer-editor-variables buffer))))
    (when pair
      (return-from editor-variable (cdr pair))))
  (let ((mode (buffer-mode buffer)))
    (when mode
      (multiple-value-bind (value found) (mode-variable mode name)
        (when found
          (return-from editor-variable value)))))
  (multiple-value-bind (value found)
      (%mode-variable-in-list (active-minor-modes buffer) name)
    (when found
      (return-from editor-variable value)))
  (multiple-value-bind (value found) (gethash name *global-editor-variables*)
    (if found value default)))

(defun (setf editor-variable) (value buffer name)
  "把 NAME 的值设成只对 BUFFER 有效。缓冲区自己的值压过模式的默认值。"
  (let ((pair (assoc name (buffer-editor-variables buffer))))
    (if pair
        (setf (cdr pair) value)
        (push (cons name value) (buffer-editor-variables buffer))))
  value)

(defun global-editor-variable (name &optional default)
  "NAME 的全局值，没有就 DEFAULT。"
  (multiple-value-bind (value found) (gethash name *global-editor-variables*)
    (if found value default)))

(defun (setf global-editor-variable) (value name)
  (setf (gethash name *global-editor-variables*) value))

;;; 缩进
;;; ====
;;;
;;; 扩展点是 MODE-INDENT-LINE 泛型：模式是类，直接 DEFMETHOD。默认实现把当前行对齐到
;;; **上一个非空行**的缩进 —— 对没有专门缩进规则的语言是无害的基线，也是 TAB 命令在
;;; fundamental 行为下的意义。

(defgeneric mode-indent-line (mode buffer cursor)
  (:documentation "把 CURSOR 所在的行缩进到 MODE 认为的位置，返回缩进后的列数。

默认对齐上一个非空行；语言模式应当特化它。MODE 为 NIL（没有模式）时也走默认对齐。"))

(defun %line-indentation (cursor)
  "CURSOR 所在行行首的空白数；CURSOR 被移到第一个非空白字符。"
  (eikonal.cluffer:beginning-of-line cursor)
  (let ((column 0))
    (loop while (and (not (eikonal.cluffer:end-of-line-p cursor))
                     (member (eikonal.cluffer:item-after-cursor cursor)
                             '(#\Space #\Tab)))
          do (incf column)
             (eikonal.cluffer:forward-item cursor))
    column))

(defun %previous-line-indentation (cursor)
  "CURSOR 上方最近一个非空行的缩进；到缓冲区开头就给 0。"
  (edit:with-cloned-cursor (probe cursor)
    (handler-case
        (loop
          (edit:move probe edit:line :backward)
          (let ((indentation (%line-indentation probe)))
            (unless (eikonal.cluffer:end-of-line-p probe)
              (return indentation))))
      (eikonal.cluffer:beginning-of-buffer () 0))))

(defun %set-line-indentation (cursor target)
  "把 CURSOR 所在行的行首空白换成 TARGET 个空格；返回 TARGET。"
  (eikonal.cluffer:beginning-of-line cursor)
  (loop while (and (not (eikonal.cluffer:end-of-line-p cursor))
                   (member (eikonal.cluffer:item-after-cursor cursor)
                           '(#\Space #\Tab)))
        do (edit:delete-item-forward cursor))
  (unless (zerop target)
    (edit:insert-items cursor (make-string target :initial-element #\Space)))
  target)

(defmethod mode-indent-line ((mode mode) buffer cursor)
  (declare (ignore buffer))
  (%set-line-indentation cursor (%previous-line-indentation cursor)))

(defmethod mode-indent-line ((mode null) buffer cursor)
  (declare (ignore buffer))
  (%set-line-indentation cursor (%previous-line-indentation cursor)))

;;; ---------------------------------------------------------------------------
;;; document 能力与 codec
;;; ======================
;;;
;;; 一个 mode 同时是它的文档的**能力边界**：允许哪些节点、允许哪些操作、怎么
;;; 解析/序列化、用哪个 surface。命令层不认具体 mode 类，只问能力关键字
;;; （见 documentation/roadmap.md §3）。
;;;
;;; 能力是**允许集合**，不是 UI 提示：SESSION-EDIT 在执行前用
;;; MODE-ALLOWS-OPERATION-P 检查，不满足就报 DOCUMENT-OPERATION-NOT-ALLOWED，
;;; 不产生半截事务。不能靠「命令表里没绑键」充当能力边界。

(defparameter +document-capability-keywords+
  '(:text.edit
    :text.markup
    :inline.link
    :inline.image
    :inline.object
    :object.edit
    :block.heading
    :block.list
    :block.quote
    :block.code
    :block.table
    :block.edit
    :document.read-only
    :selection
    :copy)
  "document 能力的全部关键字；见 `+DOCUMENT-OPERATION-CAPABILITIES+`。

能力用关键字表示，surface 与命令只问关键字，不认具体 mode 类，于是 text / markdown
/ eik 三档可以只在能力集合上不同。")

(defparameter +default-document-capabilities+
  '(:text.edit :selection :copy)
  "没有声明 document 能力的模式拿到的默认集合：纯文本编辑、选区、复制。

这就是 fundamental 行为：txt 不是另一种架构，只是这个最小集合。")

(defparameter +document-operation-capabilities+
  '((:insert-text . :text.edit)
    (:delete-text . :text.edit)
    (:replace-text . :text.edit)
    (:wrap-inline . :text.markup)
    (:unwrap-inline . :text.markup)
    (:insert-link . :inline.link)
    (:insert-image . :inline.image)
    (:insert-object . :inline.object)
    (:insert-block . :block.edit)
    (:edit-object . :object.edit)
    (:set-heading . :block.heading)
    (:insert-list . :block.list)
    (:wrap-quote . :block.quote)
    (:insert-code-block . :block.code)
    (:insert-table . :block.table)
    (:edit-block . :block.edit)
    (:select . :selection)
    (:copy . :copy))
  "document 操作 → 它需要的能力关键字。

没列出的操作一律拒绝：能力是白名单，新操作必须同时在这里登记，不能默默放行。")

(defun document-operation-capability (operation)
  "OPERATION 需要的能力关键字；未知操作给 NIL。"
  (cdr (assoc operation +document-operation-capabilities+ :test #'eq)))

(defun document-node-capability (node)
  "插入或保留 NODE 需要的能力关键字；未知节点类型给 NIL。

文本与换行归 `:TEXT.EDIT`；行内对象按对象种类细分（链接、图片、其他对象）；块按块
种类细分。细分的目的是让 mode 能声明「允许 markdown 的链接和图片，但不允许任意
对象」这种边界。"
  (case (doc:node-kind node)
    ((:text :line-break) :text.edit)
    (:inline-object
     (case (doc:document-object-kind node)
       (:link :inline.link)
       (:image :inline.image)
       (t :inline.object)))
    (:block
     (case (doc:node-block-kind node)
       (:heading :block.heading)
       ((:list :ordered-list :unordered-list :task-list) :block.list)
       (:quote :block.quote)
       (:code :block.code)
       (:table :block.table)
       (t :block.edit)))
    (t nil)))

(defgeneric mode-document-capabilities (mode)
  (:documentation
   "MODE 允许的 document 能力关键字列表。默认 `+DEFAULT-DOCUMENT-CAPABILITIES+`。

特化它来声明一个模式的编辑能力；返回的是**允许集合**，不是偏好。"))

(defgeneric mode-document-editable-p (mode)
  (:documentation
   "MODE 的 document 是否可以编辑。只读面板把它特化成 NIL。

它与能力集合分开：只读模式也可以有 `:SELECTION` / `:COPY`，但 SESSION-EDIT 不会
因为能力表里还留着 `:TEXT.EDIT` 就放行。"))

(defgeneric mode-document-surface-class (mode)
  (:documentation
   "显示 MODE 的 document 用哪个 surface 类；NIL 表示交给界面层选默认。

base 不认识界面管理器的 surface 类，所以这里只存/转发类指称，默认沿用
`MODE-VIEW-CLASS`，与旧的视图声明保持兼容。"))

(defgeneric mode-parse-document (mode source &key path)
  (:documentation
   "按 MODE 把 SOURCE 解析成 document；PATH 给需要看后缀/目录的 codec。

默认是纯文本：文本 run + line-break。markdown / eik 特化它。"))

(defgeneric mode-serialize-document (mode document &key path)
  (:documentation
   "按 MODE 把 DOCUMENT 序列化成源文本；默认返回纯文本投影。"))

(defgeneric mode-allows-operation-p (mode operation &key node)
  (:documentation
   "MODE 是否允许 document OPERATION；NODE 给了就同时检查节点种类。

默认按 `+DOCUMENT-OPERATION-CAPABILITIES+` 查能力集合。未知操作给 NIL —— 白名单
语义，扩展必须先登记操作。"))

(defmethod mode-document-capabilities ((mode mode))
  +default-document-capabilities+)

(defmethod mode-document-capabilities ((mode null))
  +default-document-capabilities+)

(defmethod mode-document-editable-p ((mode mode))
  (declare (ignore mode))
  t)

(defmethod mode-document-editable-p ((mode null))
  (declare (ignore mode))
  t)

(defmethod mode-document-surface-class ((mode mode))
  (mode-view-class mode))

(defmethod mode-document-surface-class ((mode null))
  (declare (ignore mode))
  nil)

(defmethod mode-parse-document ((mode mode) source &key path)
  (declare (ignore mode path))
  (doc:make-text-document source))

(defmethod mode-parse-document ((mode null) source &key path)
  (declare (ignore mode path))
  (doc:make-text-document source))

(defmethod mode-serialize-document ((mode mode) document &key path)
  (declare (ignore mode path))
  (doc:document-plain-text document))

(defmethod mode-serialize-document ((mode null) document &key path)
  (declare (ignore mode path))
  (doc:document-plain-text document))

(defun %mode-allows-document-operation-p (capabilities operation node)
  "CAPABILITIES 是否同时允许 OPERATION 与 NODE（NODE 为 NIL 时只看操作）。"
  (let ((operation-capability (document-operation-capability operation)))
    (and operation-capability
         (member operation-capability capabilities :test #'eq)
         (or (null node)
             (let ((node-capability (document-node-capability node)))
               (and node-capability
                    (member node-capability capabilities :test #'eq))))
         t)))

(defmethod mode-allows-operation-p ((mode mode) operation &key node)
  (%mode-allows-document-operation-p
   (mode-document-capabilities mode) operation node))

(defmethod mode-allows-operation-p ((mode null) operation &key node)
  (%mode-allows-document-operation-p
   +default-document-capabilities+ operation node))

;;; 定义模式
;;; ========

(defun %unquote (form)
  "FORM 如果是 `(QUOTE X)` 就给 X，否则原样；宏参数里的钩子名两种写法都收。"
  (if (and (consp form) (eq (car form) 'quote) (consp (cdr form)))
      (second form)
      form))

(defun %mode-class-designator (form)
  "把 `:STATE-CLASS` 之类的参数化成「求值得到一个类指称」的形式。

写成符号（或 `'符号`）时加引号；写成表达式（例如 `(find-class ...)`）时原样求值。"
  (let ((form (%unquote form)))
    (if (symbolp form) `',form form)))

(defun %mode-hook-name (mode-name)
  "模式默认的钩子名：`<MODE-NAME>-HOOK`，放在定义它的包里。"
  (intern (format nil "~A-HOOK" (symbol-name mode-name))
          (or (symbol-package mode-name) *package*)))

;;; :KEYS 的落表
;;;
;;; `DEFINE-MODE` 的 `:KEYS` 只是数据（命令 + 手势表），写进 CLIM 命令表是界面层的
;;; 事 —— base 不依赖 CLIM。所以这里发一个钩子：EIKONAL.EDITOR.BASE 在加载时把安装器
;;; 挂上来；没有界面时钩子为空，声明仍然留在模式对象上（`MODE-KEY-BINDINGS`），不会丢。

(define-hook install-mode-keys-hook
  :documentation "DEFINE-MODE / DEFINE-MINOR-MODE 的 :KEYS 要在命令表上落地时跑；参数是模式对象。")

(defun install-mode-keys (mode)
  "让 MODE 的 `:KEYS` 声明落到命令表上；返回 MODE。"
  (run-hook 'install-mode-keys-hook mode)
  mode)


(defun %ensure-mode-instance (class name &rest initargs)
  "Make the mode instance for NAME, reusing the registered one when its class agrees.

Hot reload is the reason: a buffer stores the **mode object**, so a fresh object from
re-evaluating DEFINE-MODE would leave every existing buffer pointing at the old
table/view-maker.  Reinitializing the registered object in place keeps the identity
and lets the new definition take effect.  A class change (major → minor or the
reverse) cannot be reinitialized, so a fresh object is made and the registry
replaces the old one."
  (let ((old (find-mode name)))
    (if (and old (eq (class-of old) (find-class class)))
        (apply #'reinitialize-instance old initargs)
        (apply #'make-instance class initargs))))

(defun %expand-mode-definition
    (name class &key description parent variables command-table
                 (priority 0) lighter state-class view-class analyzer-class
                 comment-syntax keys
                 hook hook-when extra-hooks extra-initargs body)
  "DEFINE-MODE / DEFINE-MINOR-MODE 共用的展开。

CLASS          'MODE、'MINOR-MODE 或 'GLOBAL-MINOR-MODE。
HOOK           这个模式的钩子名（宏参数原样，两种写法都收）。
HOOK-WHEN      写进钩子文档的「什么时候跑」。
EXTRA-HOOKS    ((钩子名 文档) ...)：这个模式另外要登记的钩子。
EXTRA-INITARGS 额外 initarg 的 plist（已是求值形式），接在 :HOOK 后面。
BODY           登记之后跑的式子。
STATE-CLASS    每缓冲区状态的类指称（已处理引号）。
VIEW-CLASS     显示这个模式用哪个视图类（已处理引号）。
ANALYZER-CLASS 这个模式的缓冲区用哪个分析器类（已处理引号）。
COMMENT-SYNTAX 行注释前缀（字符串）。
KEYS           `(命令 手势表)` 的列表；这里只存，落表交给 INSTALL-MODE-KEYS。
PRIORITY       同类模式内的组合顺序（见 MODE-BEFORE-P）。
LIGHTER        模式行短名。

两个宏的差别只有这几项；注册协议（钩子、DEFPARAMETER、就地 reinitialize、
REGISTER-MODE、:SOURCE）收在这里，改一处两个宏一起生效。"
  (let* ((hook-name (or (%unquote hook) (%mode-hook-name name)))
         (parent-name (%unquote parent))
         (superclass (if (and parent-name (symbolp parent-name))
                         parent-name
                         class))
         (state-class-form (and state-class
                                (%mode-class-designator state-class)))
         (view-class-form (and view-class
                               (%mode-class-designator view-class)))
         (analyzer-class-form (and analyzer-class
                                   (%mode-class-designator analyzer-class))))
    (when (and keys (null command-table))
      (error "~S 给了 :KEYS 但没有 :COMMAND-TABLE。" name))
    `(progn
       ;; 一个模式一个类：类管行为（DEFMETHOD 特化），实例管身份（注册表、缓冲区里的
       ;; 指针）。超类优先用父模式 —— 于是 :PARENT 同时管类继承与变量继承。
       (defclass ,name (,superclass) ())
       (define-hook ,hook-name
         :documentation ,(format nil "~a 的钩子（~a，参数是缓冲区）。" name hook-when))
       ,@(loop for (extra-hook documentation) in extra-hooks
               collect `(define-hook ,extra-hook :documentation ,documentation))
       (defparameter ,name
         (%ensure-mode-instance
          ',name ,(string-downcase (symbol-name name))
          :name ,(string-downcase (symbol-name name))
          :description ,description
          :priority (or ,priority 0)
          :lighter ,lighter
          :state-class ,state-class-form
          :view-class ,view-class-form
          :analyzer-class ,analyzer-class-form
          :comment-syntax ,comment-syntax
          :key-bindings ',keys
          :parent ,parent
          :variables (list ,@(loop for (variable value) in variables
                                   collect `(cons ',variable ,value)))
          :command-table ,command-table
          :hook ',hook-name
          ,@extra-initargs
          :source (definition-source)))
       (register-mode ,name)
       (install-mode-keys ,name)
       ,@body)))

(defmacro define-mode (name (&key description parent variables
                                 command-table view-maker hook leave-hook
                                 (priority 0) lighter state-class view-class
                                 analyzer-class comment-syntax keys)
                            &body body)
  "把 NAME 定义成一个 **major** 模式并登记它。

DESCRIPTION   给人看的那份名字；不给就用 NAME 的小写形式。
PARENT        变量从哪个模式继承（一个模式对象）。写成字面变量名时，父模式的类同时是
              本模式生成的类的超类 —— 类继承与变量继承合一。
VARIABLES     ((变量 值) ...) —— 这个模式给它的缓冲区设的默认值。
COMMAND-TABLE 这个模式的缓冲区在哪张命令表里查按键。给**表的指称**（表名符号，
              如 'MY-MODE-TABLE），或者表对象本身。表要先用
              EIKONAL.CLIM:DEFINE-COMMAND-TABLE 定义好（通常 :INHERIT-FROM
              EIKONAL.CLIM.VIEW.FUNDAMENTAL:FUNDAMENTAL-TABLE，这样基本的编辑键
              仍然有效），这里只收下它。
VIEW-MAKER    一个参数的函数（缓冲区 → 视图）；不给就用编辑器默认的纯文本视图。
HOOK          进入模式时跑的钩子名；不给就用 `<NAME>-HOOK`（自动登记）。
LEAVE-HOOK    离开这个模式之前跑的钩子名；不给就不跑。参数是缓冲区与旧模式。
PRIORITY      同类模式内的组合顺序；越大越靠前。默认 0。
LIGHTER       模式行短名；不给就用 DESCRIPTION / NAME。
STATE-CLASS   每缓冲区状态的类（`MODE-STATE` 的子类）；不给表示这个模式没有状态。
              写成符号或 '符号都行：`(:state-class 'my-mode-state)`。
VIEW-CLASS    显示这个模式用哪个视图类；不给就用编辑器默认的纯文本视图。它是
              `:VIEW-MAKER` 的声明式替代，两者都给时 `:VIEW-MAKER` 优先（逃生口）。
ANALYZER-CLASS 这个模式的缓冲区用哪个分析器类；不给就用基础分析器。视图初始化时
              经 `EIKONAL.SYNTAX.FUNDAMENTAL:MAKE-MODE-ANALYZER` 解析。
COMMENT-SYNTAX 行注释前缀（字符串，如 \";; \" 或 \"# \"）；不给就用 \";; \"。
KEYS          `((命令 手势表)...)`：声明式绑键，写进 `:COMMAND-TABLE` 那张表。
              手势表与 `TBL:SET-KEY` 的第三参数同形，例如 `((#\Return :control))`。
BODY          登记之后跑的式子 —— 通常是给这个模式的命令表绑按键。这时 NAME 已经
              是模式对象（一个变量），而 COMMAND-TABLE 要写成符号：
              (SET-KEY 'CMD 'MY-MODE-TABLE ...)。

每个模式还会生成一个**同名类**（NAME），可以直接 `DEFMETHOD` 特化——类管行为，模式
对象管身份（注册表与缓冲区里存的都是那个对象）。

重载同一个定义时**就地** reinitialize 已登记的模式对象：缓冲区存的是对象本身，造一个
新对象会让已经打开它的缓冲区继续用旧表/旧视图工厂。"
  (let ((leave-name (%unquote leave-hook)))
    (%expand-mode-definition
     name 'mode
     :description description
     :parent parent
     :variables variables
     :command-table command-table
     :priority priority
     :lighter lighter
     :state-class state-class
     :view-class view-class
     :analyzer-class analyzer-class
     :comment-syntax comment-syntax
     :keys keys
     :hook hook
     :hook-when "进入/切换时跑"
     :extra-hooks (when leave-name
                    (list (list leave-name
                                (format nil "~a 的离开钩子。" name))))
     :extra-initargs `(:view-maker ,view-maker :leave-hook ',leave-name)
     :body body)))

(defmacro define-minor-mode (name (&key description parent variables
                                      command-table hook
                                      enable-hook disable-hook global
                                      (priority 0) lighter state-class keys)
                                 &body body)
  "把 NAME 定义成一个 **minor** 模式并登记它。

参数与 DEFINE-MODE 相同，但没有 VIEW-MAKER / VIEW-CLASS；多了两个钩子：
ENABLE-HOOK 在打开时跑，DISABLE-HOOK 在关掉时跑，HOOK 在两种切换后都跑。
GLOBAL 为真时定义的是 GLOBAL-MINOR-MODE，对所有缓冲区生效。
PRIORITY / LIGHTER / STATE-CLASS / KEYS 同 DEFINE-MODE；同类 minor 之间按 PRIORITY
再按定义序排。"
  (let ((enable-name (%unquote enable-hook))
        (disable-name (%unquote disable-hook)))
    (%expand-mode-definition
     name (if global 'global-minor-mode 'minor-mode)
     :description description
     :parent parent
     :variables variables
     :command-table command-table
     :priority priority
     :lighter lighter
     :state-class state-class
     :keys keys
     :hook hook
     :hook-when "开/关后跑"
     :extra-hooks (append
                   (when enable-name
                     (list (list enable-name
                                 (format nil "~a 打开时的钩子。" name))))
                   (when disable-name
                     (list (list disable-name
                                 (format nil "~a 关掉时的钩子。" name)))))
     :extra-initargs `(:enable-hook ',enable-name :disable-hook ',disable-name)
     :body body)))

(defmacro define-global-minor-mode (name (&rest options) &body body)
  "DEFINE-MINOR-MODE 的 :GLOBAL T 简写。"
  `(define-minor-mode ,name (,@options :global t) ,@body))
