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
;;; EIKONAL.EXTENSIONS 的清单（见 documentation/local-progress.md §4）。
;;;
;;; 命令表是界面管理器的对象（CLIM 的 command table）。这个文件只把它原样存下、
;;; 原样交出去，从不看里面 —— 所以 EIKONAL.BASE 仍然与界面管理器无关。
(cl:in-package #:eikonal.base)

(defclass mode ()
  ((%name :initarg :name :reader mode-name)
   ;; 给人看的那份名字（模式行、补全列表）；NIL 就用 NAME。
   (%description :initarg :description :initform nil :reader mode-description)
   ;; 变量从哪个模式继承；见 MODE-VARIABLE。
   (%parent :initarg :parent :initform nil :reader mode-parent)
   ;; (变量 . 值) 的表；变量本身是符号。
   (%variables :initarg :variables :initform '() :reader mode-variables)
   ;; 这个模式的缓冲区在哪张命令表里查按键。存的是**表的指称**（表名符号/字符串，
   ;; 或者表对象本身）—— 解成表是界面管理器那一步的事（CLIM 的 FIND-COMMAND-TABLE
   ;; 两种都收），这个文件只看不管，所以 EIKONAL.BASE 仍然与界面管理器无关。
   (%command-table :initarg :command-table :initform nil :reader mode-command-table)
   ;; 一个参数的函数：缓冲区 → 显示它的视图；NIL 表示用编辑器默认的视图。
   (%view-maker :initarg :view-maker :initform nil :reader mode-view-maker)
   ;; 进入这个模式（或切换 minor 的开/关）时跑的钩子名。DEFINE-MODE /
   ;; DEFINE-MINOR-MODE 默认给 `<名字>-HOOK`，也可以显式传 :HOOK。
   (%hook :initarg :hook :initform nil :reader mode-hook)
   ;; 定义来源（SB-C:SOURCE-LOCATION 或 NIL）；见 SOURCE.LISP。
   (%source :initarg :source :initform nil :reader mode-source)))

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

(defun register-mode (mode)
  "把 MODE 登记进 *MODES*，返回它。DEFINE-MODE / DEFINE-MINOR-MODE 会调这个。

同名但来自另一个文件的模式会发一条 warning：Lem 的
`CHECK-ALREADY-DEFINED-COMMAND` 做的是同一件事。重载同一个文件（来源相同）不报。"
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
    (setf (gethash key *modes*) mode)
    mode))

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
   (%command-table-cache :initform nil :accessor buffer-command-table-cache)))

(defmethod buffer-mode ((buffer buffer))
  nil)

(defmethod buffer-editor-variables ((buffer buffer))
  nil)

(defmethod buffer-minor-modes ((buffer buffer))
  nil)

(defmethod buffer-command-table-cache ((buffer buffer))
  nil)

(defvar *global-minor-modes* '()
  "对所有缓冲区生效的 minor mode，最近开的在前。")

(defun global-minor-mode-p (mode)
  "MODE 是不是 GLOBAL-MINOR-MODE。"
  (typep (ensure-mode-object mode) 'global-minor-mode))

(defun minor-mode-active-p (buffer mode)
  "MODE 在 BUFFER 上是不是开着（局部或 global）。"
  (let ((mode (ensure-mode-object mode)))
    (or (member mode (buffer-minor-modes buffer) :test #'eq)
        (member mode *global-minor-modes* :test #'eq))))

(defun active-minor-modes (buffer)
  "BUFFER 上开着的 minor mode：局部在前，global 在后。"
  (append (buffer-minor-modes buffer) *global-minor-modes*))

(defun all-active-modes (buffer)
  "BUFFER 的局部 minor、major、global minor，按命令表优先级排列。"
  (let ((major (buffer-mode buffer)))
    (append (buffer-minor-modes buffer)
            (when major (list major))
            *global-minor-modes*)))

(defun active-mode-command-tables (buffer)
  "BUFFER 的有效命令表指称，按优先级排列；没有表的模式跳过。"
  (loop for mode in (all-active-modes buffer)
        for table = (mode-command-table mode)
        when table
          collect table))

(defun active-minor-mode-names (buffer)
  "BUFFER 上开着的 minor mode 的可读名字，顺序同 ACTIVE-MINOR-MODES。

优先用 DESCRIPTION（模式行那类短名），没有就用注册名；给 MODE LINE / 审计用。"
  (mapcar (lambda (mode)
            (or (mode-description mode) (mode-name mode)))
          (active-minor-modes buffer)))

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

(defun enable-minor-mode (buffer mode)
  "在 BUFFER 上打开 MINOR MODE，返回它。

GLOBAL-MINOR-MODE 只改 `*GLOBAL-MINOR-MODES*`；普通的写 BUFFER 的局部列表。
两者都会让命令表缓存失效，并跑 :ENABLE-HOOK、再跑模式自己的 :HOOK。"
  (let ((mode (ensure-mode-object mode)))
    (check-type mode minor-mode)
    (cond ((typep mode 'global-minor-mode)
           (pushnew mode *global-minor-modes* :test #'eq))
          ((null (member mode (buffer-minor-modes buffer) :test #'eq))
           (push mode (buffer-minor-modes buffer))))
    (invalidate-buffer-command-table buffer)
    (run-minor-mode-hook mode (minor-mode-enable-hook mode) buffer)
    (run-mode-hook buffer mode)
    mode))

(defun disable-minor-mode (buffer mode)
  "在 BUFFER 上关掉 MINOR MODE，返回它。"
  (let ((mode (ensure-mode-object mode)))
    (check-type mode minor-mode)
    (cond ((typep mode 'global-minor-mode)
           (setf *global-minor-modes*
                 (delete mode *global-minor-modes* :test #'eq)))
          (t
           (setf (buffer-minor-modes buffer)
                 (delete mode (buffer-minor-modes buffer) :test #'eq))))
    (invalidate-buffer-command-table buffer)
    (run-minor-mode-hook mode (minor-mode-disable-hook mode) buffer)
    (run-mode-hook buffer mode)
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

;;; 定义模式
;;; ========

(defun %mode-hook-name (mode-name)
  "模式默认的钩子名：`<MODE-NAME>-HOOK`，放在定义它的包里。"
  (intern (format nil "~A-HOOK" (symbol-name mode-name))
          (or (symbol-package mode-name) *package*)))

(defmacro define-mode (name (&key description parent variables
                                 command-table view-maker hook)
                            &body body)
  "把 NAME 定义成一个 **major** 模式并登记它。

DESCRIPTION   给人看的那份名字；不给就用 NAME 的小写形式。
PARENT        变量从哪个模式继承（一个模式对象）。
VARIABLES     ((变量 值) ...) —— 这个模式给它的缓冲区设的默认值。
COMMAND-TABLE 这个模式的缓冲区在哪张命令表里查按键。给**表的指称**（表名符号，
              如 'MY-MODE-TABLE），或者表对象本身。表要先用
              EIKONAL.CLIM:DEFINE-COMMAND-TABLE 定义好（通常 :INHERIT-FROM
              EIKONAL.CLIM.VIEW.FUNDAMENTAL:FUNDAMENTAL-TABLE，这样基本的编辑键
              仍然有效），这里只收下它。
VIEW-MAKER    一个参数的函数（缓冲区 → 视图）；不给就用编辑器默认的纯文本视图。
HOOK          进入模式时跑的钩子名；不给就用 `<NAME>-HOOK`（自动登记）。
BODY          登记之后跑的式子 —— 通常是给这个模式的命令表绑按键。这时 NAME 已经
              是模式对象（一个变量），而 COMMAND-TABLE 要写成符号：
              (SET-KEY 'CMD 'MY-MODE-TABLE ...)。"
  (let ((hook-name (or hook (%mode-hook-name name))))
    `(progn
       (define-hook ,hook-name
         :documentation ,(format nil "~a 的钩子（进入/切换时跑，参数是缓冲区）。" name))
       (defparameter ,name
         (make-instance 'mode
                        :name ,(string-downcase (symbol-name name))
                        :description ,description
                        :parent ,parent
                        :variables (list ,@(loop for (variable value) in variables
                                                 collect `(cons ',variable ,value)))
                        :command-table ,command-table
                        :view-maker ,view-maker
                        :hook ',hook-name
                        :source (definition-source)))
       (register-mode ,name)
       ,@body)))

(defmacro define-minor-mode (name (&key description parent variables
                                      command-table hook
                                      enable-hook disable-hook global)
                                 &body body)
  "把 NAME 定义成一个 **minor** 模式并登记它。

参数与 DEFINE-MODE 相同，但没有 VIEW-MAKER；多了两个钩子：
ENABLE-HOOK 在打开时跑，DISABLE-HOOK 在关掉时跑，HOOK 在两种切换后都跑。
GLOBAL 为真时定义的是 GLOBAL-MINOR-MODE，对所有缓冲区生效。"
  (let ((hook-name (or hook (%mode-hook-name name)))
        (class (if global 'global-minor-mode 'minor-mode)))
    `(progn
       (define-hook ,hook-name
         :documentation ,(format nil "~a 的钩子（开/关后跑，参数是缓冲区）。" name))
       ,@(when enable-hook
           `((define-hook ,enable-hook
               :documentation ,(format nil "~a 打开时的钩子。" name))))
       ,@(when disable-hook
           `((define-hook ,disable-hook
               :documentation ,(format nil "~a 关掉时的钩子。" name))))
       (defparameter ,name
         (make-instance ',class
                        :name ,(string-downcase (symbol-name name))
                        :description ,description
                        :parent ,parent
                        :variables (list ,@(loop for (variable value) in variables
                                                 collect `(cons ',variable ,value)))
                        :command-table ,command-table
                        :hook ',hook-name
                        :enable-hook ',enable-hook
                        :disable-hook ',disable-hook
                        :source (definition-source)))
       (register-mode ,name)
       ,@body)))

(defmacro define-global-minor-mode (name (&rest options) &body body)
  "DEFINE-MINOR-MODE 的 :GLOBAL T 简写。"
  `(define-minor-mode ,name (,@options :global t) ,@body))
