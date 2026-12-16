;;; DEFINE-MODE / DEFINE-MINOR-MODE / DEFINE-GLOBAL-MINOR-MODE。
;;; 注册表见 MODE.LISP，document 能力见 MODE-DOCUMENT.LISP。
(cl:in-package #:eikonal.mode)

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
  :documentation "DEFINE-MODE / DEFINE-MINOR-MODE 的 :KEYS 要在命令表上落地时跑；参数是模式对象。"
  :signature ((mode t)))

(defun install-mode-keys (mode)
  "让 MODE 的 `:KEYS` 声明落到命令表上；返回 MODE。"
  (run-hook 'install-mode-keys-hook mode)
  mode)


(defun %ensure-mode-instance (class name &rest initargs)
  "Make the mode instance for NAME, reusing the registered one when its class agrees.

Hot reload is the reason: a buffer stores the **mode object**, so a fresh object from
re-evaluating DEFINE-MODE would leave every existing buffer pointing at the old
table.  Reinitializing the registered object in place keeps the identity
and lets the new definition take effect.  A class change (major → minor or the
reverse) cannot be reinitialized, so a fresh object is made and the registry
replaces the old one."
  (let ((old (find-mode name)))
    (if (and old (eq (class-of old) (find-class class)))
        (apply #'reinitialize-instance old initargs)
        (apply #'make-instance class initargs))))

(defun %expand-mode-definition
    (name class &key description documentation parent variables command-table
                 (priority 0) lighter state-class
                 comment-syntax keys
                 hook hook-when extra-hooks extra-initargs
                 dependencies body)
  "DEFINE-MODE / DEFINE-MINOR-MODE 共用的展开。

CLASS          'MODE、'MINOR-MODE 或 'GLOBAL-MINOR-MODE。
HOOK           这个模式的钩子名（宏参数原样，两种写法都收）。
HOOK-WHEN      写进钩子文档的「什么时候跑」。
EXTRA-HOOKS    ((钩子名 文档) ...)：这个模式另外要登记的钩子。
EXTRA-INITARGS 额外 initarg 的 plist（已是求值形式），接在 :HOOK 后面。
BODY           登记之后跑的式子。
STATE-CLASS    每缓冲区状态的类指称（已处理引号）。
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
                                (%mode-class-designator state-class))))
    (when (and keys (null command-table))
      (error "~S 给了 :KEYS 但没有 :COMMAND-TABLE。" name))
    `(progn
       ;; 一个模式一个类：类管行为（DEFMETHOD 特化），实例管身份（注册表、缓冲区里的
       ;; 指针）。超类优先用父模式 —— 于是 :PARENT 同时管类继承与变量继承。
       ;; DEFCLASS 的 :DOCUMENTATION 不接受 NIL；没给就不写这一项。
       (defclass ,name (,superclass) ()
         ,@(when documentation `((:documentation ,documentation))))
       (define-hook ,hook-name
         :documentation ,(format nil "~a 的钩子（~a，参数是缓冲区）。" name hook-when)
         :signature '((buffer t)))
       ,@(loop for (extra-hook documentation signature) in extra-hooks
               collect `(define-hook ,extra-hook
                          :documentation ,documentation
                          ,@(when signature
                              `(:signature ',signature))))
       (defparameter ,name
         (%ensure-mode-instance
          ',name ,(string-downcase (symbol-name name))
          :name ,(string-downcase (symbol-name name))
          :description ,description
          :documentation ,documentation
          :priority (or ,priority 0)
          :lighter ,lighter
          :state-class ,state-class-form
          :comment-syntax ,comment-syntax
          :key-bindings ',keys
          :parent ,parent
          ,@(when (member class '(minor-mode global-minor-mode))
              `(:depends-on
                ,(if dependencies
                     `(list ,@(loop for dependency in dependencies
                                    collect `(ensure-mode-object ',dependency)))
                     nil)))
          :variables (list ,@(loop for (variable value) in variables
                                   collect `(cons ',variable ,value)))
          :command-table ,command-table
          :hook ',hook-name
          ,@extra-initargs
          :source (definition-source)))
       (register-mode ,name)
       (install-mode-keys ,name)
       ,@body)))

(defmacro define-mode (name (&key description documentation parent variables
                                 command-table hook leave-hook
                                 (priority 0) lighter state-class
                                 comment-syntax keys)
                            &body body)
  "把 NAME 定义成一个 **major** 模式并登记它。

DESCRIPTION   给人看的那份名字；不给就用 NAME 的小写形式。
DOCUMENTATION 一段说明（C-h / 平台自述用）；不给就 NIL。
PARENT        变量从哪个模式继承（一个模式对象）。写成字面变量名时，父模式的类同时是
              本模式生成的类的超类 —— 类继承与变量继承合一。
VARIABLES     ((变量 值) ...) —— 这个模式给它的缓冲区设的默认值。
COMMAND-TABLE 这个模式的缓冲区在哪张命令表里查按键。给**表的指称**（表名符号，
              如 'MY-MODE-TABLE），或者表对象本身。表要先用
              EIKONAL.CLIM:DEFINE-COMMAND-TABLE 定义好（通常 :INHERIT-FROM
              EIKONAL.CLIM.VIEW.FUNDAMENTAL:FUNDAMENTAL-TABLE，这样基本的编辑键
              仍然有效），这里只收下它。
HOOK          进入模式时跑的钩子名；不给就用 `<NAME>-HOOK`（自动登记）。
LEAVE-HOOK    离开这个模式之前跑的钩子名；不给就不跑。参数是缓冲区与旧模式。
PRIORITY      同类模式内的组合顺序；越大越靠前。默认 0。
LIGHTER       模式行短名；不给就用 DESCRIPTION / NAME。
STATE-CLASS   每缓冲区状态的类（`MODE-STATE` 的子类）；不给表示这个模式没有状态。
              写成符号或 '符号都行：`(:state-class 'my-mode-state)`。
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
     :documentation documentation
     :parent parent
     :variables variables
     :command-table command-table
     :priority priority
     :lighter lighter
     :state-class state-class
     :comment-syntax comment-syntax
     :keys keys
     :hook hook
     :hook-when "进入/切换时跑"
     :extra-hooks (when leave-name
                    (list (list leave-name
                                (format nil "~a 的离开钩子。" name)
                                '((buffer t) (old-mode t)))))
     :extra-initargs `(:leave-hook ',leave-name)
     :body body)))

(defmacro define-minor-mode (name (&key description documentation parent variables
                                      command-table hook
                                      enable-hook disable-hook global
                                      depends-on
                                      (priority 0) lighter state-class keys)
                                 &body body)
  "把 NAME 定义成一个 **minor** 模式并登记它。

参数与 DEFINE-MODE 相同，但没有 VIEW-MAKER / VIEW-CLASS；多了两个钩子：
ENABLE-HOOK 在打开时跑，DISABLE-HOOK 在关掉时跑，HOOK 在两种切换后都跑。
GLOBAL 为真时定义的是 GLOBAL-MINOR-MODE，对所有缓冲区生效。
PRIORITY / LIGHTER / STATE-CLASS / KEYS 同 DEFINE-MODE；同类 minor 之间按 PRIORITY
再按定义序排。DEPENDS-ON 是模式名列表：开启本模式前先开依赖；依赖必须同作用域，
global-minor 只能依赖 global-minor。"
  (let ((enable-name (%unquote enable-hook))
        (disable-name (%unquote disable-hook)))
    (%expand-mode-definition
     name (if global 'global-minor-mode 'minor-mode)
     :description description
     :documentation documentation
     :documentation documentation
     :parent parent
     :variables variables
     :command-table command-table
     :priority priority
     :lighter lighter
     :state-class state-class
     :keys keys
     :dependencies depends-on
     :hook hook
     :hook-when "开/关后跑"
     :extra-hooks (append
                    (when enable-name
                      (list (list enable-name
                                  (format nil "~a 打开时的钩子。" name)
                                  '((buffer t)))))
                    (when disable-name
                      (list (list disable-name
                                  (format nil "~a 关掉时的钩子。" name)
                                  '((buffer t))))))
     :extra-initargs `(:enable-hook ',enable-name :disable-hook ',disable-name)
     :body body)))

(defmacro define-global-minor-mode (name (&rest options) &body body)
  "DEFINE-MINOR-MODE 的 :GLOBAL T 简写。"
  `(define-minor-mode ,name (,@options :global t) ,@body))
