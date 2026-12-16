;;; 2026-11-02 LF1：本文件保留文件头、MODE/MINOR-MODE 类、状态泛函数与注册表；
;;; 缓冲区状态、组合顺序、钩子、变量、document 能力与 define-mode 分别在
;;; MODE-STATE / ACTIVE / HOOKS / VARIABLES / DOCUMENT / DEFINE.LISP。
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
(cl:in-package #:eikonal.mode)

(defclass mode ()
  ((%name :initarg :name :reader mode-name)
   ;; 给人看的那份名字（模式行、补全列表）；NIL 就用 NAME。
   (%description :initarg :description :initform nil :reader mode-description)
   ;; 给人看的一段说明（C-h / 平台自述用）；NIL 表示只有短描述。
   (%documentation :initarg :documentation :initform nil :reader mode-documentation)
   ;; 同类模式内的组合顺序：越大越靠前（见 ACTIVE-MODES）。默认 0。
   (%priority :initarg :priority :initform 0 :reader mode-priority)
   ;; 模式行短名；NIL 表示退回 DESCRIPTION / NAME。
   (%lighter :initarg :lighter :initform nil :reader mode-lighter)
   ;; 每缓冲区状态的类；NIL 表示这个模式没有状态（见 MAKE-MODE-STATE）。
   (%state-class :initarg :state-class :initform nil :reader mode-state-class)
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
   (%disable-hook :initarg :disable-hook :initform nil :reader minor-mode-disable-hook)
   ;; 运行时依赖：开启本模式前必须先开这些 minor mode；见 MODE-HOOKS。
   (%depends-on :initarg :depends-on :initform nil :reader minor-mode-dependencies))
  (:documentation
   "叠在 major mode 上的一层状态：只贡献命令表/钩子，不换视图。

MINOR-MODE 不另开一个 `mode` 概念：名字、父模式、变量、命令表都沿用 MODE 的槽；
只是多两个开/关钩子，且 ENABLE-MINOR-MODE 不会去动 BUFFER-MODE。"))

(defclass global-minor-mode (minor-mode)
  ()
  (:documentation
   "对所有缓冲区都生效的 minor mode；开/关只改 `*GLOBAL-MINOR-MODES*`，不写缓冲区。"))

(defun mode-dependencies (mode)
  "MODE 声明的运行时依赖（minor mode 对象列表）；major 模式目前没有。"
  (and (typep mode 'minor-mode)
       (minor-mode-dependencies mode)))

(defun %mode-dependency-list (mode)
  (remove-duplicates (mode-dependencies mode) :test #'eq))

(defun mode-dependency-cycle-p (mode)
  "MODE 的依赖链里是否回到自己（或任何已在栈上的模式）。"
  (labels ((walk (current stack)
             (dolist (dependency (%mode-dependency-list current) nil)
               (cond
                 ((member dependency stack :test #'eq)
                  (return-from walk t))
                 ((walk dependency (cons dependency stack))
                  (return-from walk t))))))
    (walk mode (list mode))))

(defun check-mode-dependencies (mode)
  "校验 MODE 的依赖：都必须是同作用域 minor mode，且不能成环。"
  (dolist (dependency (%mode-dependency-list mode))
    (unless (typep dependency 'minor-mode)
      (error "模式 ~a 依赖的 ~s 不是 minor mode" (mode-name mode) dependency))
    (unless (eq (typep mode 'global-minor-mode)
                (typep dependency 'global-minor-mode))
      (error "模式 ~a 的依赖 ~a 必须与它同为 global-minor 或同为局部 minor"
             (mode-name mode) (mode-name dependency))))
  (when (mode-dependency-cycle-p mode)
    (error "模式依赖成环：~a" (mode-name mode)))
  mode)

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
    (check-mode-dependencies mode)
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
