;;; 命令来源（COMMAND-SOURCE）：一个 CLIM 命令是在哪个文件定义的。
;;;
;;; CLIM 的 `DEFINE-COMMAND` 只把命令塞进命令表，不记来源；M-x / describe 只能报一个
;;; 名字。这里在它外面包一层：照常展开 CLIM 的宏，再把命令符号与 `SOURCE-LOCATION`
;;; 记进 `*COMMAND-SOURCES*`。内部命令都走这个包装（见各命令表文件里的
;;; `EIKONAL.EDITOR.BASE:DEFINE-COMMAND`）；第三方直接用 CLIM 宏定义的命令没有来源，
;;; `COMMAND-SOURCE` 返回 NIL，不假装知道。
;;;
;;; 这是 Lem 的 `COMMAND-SOURCE-LOCATION` 在 eikonal 里的对应物；有了它，
;;; 同名命令跨文件覆盖时也能像 `REGISTER-MODE` 那样报出来。
(cl:in-package #:eikonal.editor.base)

(defvar *command-sources* (make-hash-table :test #'eq)
  "命令符号 → `SB-C:SOURCE-LOCATION`（或 NIL）。")

(defun register-command-source (name source)
  "登记命令 NAME 的定义来源，返回 NAME。

同名命令来自另一个文件会 warning；重载同一个文件不报。"
  (check-type name symbol)
  (let ((old (gethash name *command-sources*)))
    (when (and old
               source
               (base:source-location-p old)
               (base:source-location-p source)
               (not (equal (base:source-location-string old)
                           (base:source-location-string source))))
      (warn "命令 ~a 已经在 ~a 定义过，现在又被 ~a 覆盖。"
            name
            (base:source-location-string old)
            (base:source-location-string source)))
    (setf (gethash name *command-sources*) source)
    name))

(defun command-source (name)
  "命令符号 NAME 的定义来源；没记过就给 NIL。"
  (and (symbolp name) (gethash name *command-sources*)))

(defun command-source-string (name)
  "命令 NAME 的来源文件名；没有就给 NIL。"
  (base:source-location-string (command-source name)))

(defun all-command-sources ()
  "所有记过来源的命令，按名字排序；每项是 `(命令 . 来源)`。"
  (sort (loop for name being the hash-keys of *command-sources*
                using (hash-value source)
              collect (cons name source))
        #'string-lessp :key (lambda (pair) (symbol-name (car pair)))))

;;; ---------------------------------------------------------------------------
;;; 命令可见性：用户命令 / 内部命令 / 历史 legacy 兼容值
;;;
;;; `COM-` 是 CLIM 命令的历史命名，不是访问控制。这里另记一份显式可见性：
;;;   :user     用户命令（无 COM- 前缀，M-x / C-h / 用户键绑定可见）
;;;   :internal 内部命令（默认不进用户入口）
;;;   :legacy   历史迁移值，保留给兼容；新命令不再默认落在这里
;;;
;;; `DEFINE-COMMAND` 现在默认登记为 :internal；只有显式 `DEFINE-USER-COMMAND`
;;; 才会出现在用户入口。这样“忘了迁”的命令不会漏进 M-x。
;;; ---------------------------------------------------------------------------

(defparameter +command-visibility-values+ '(:legacy :user :internal))

(defvar *command-visibility* (make-hash-table :test #'eq)
  "命令符号 → :USER / :INTERNAL；没登记的命令默认 :INTERNAL。")

(defun com-command-name-p (name)
  "NAME 是否带 CLIM 的 COM- 前缀（大小写不敏感）。"
  (and (symbolp name)
       (let ((string (symbol-name name)))
         (and (>= (length string) 4)
              (string-equal "COM-" string :end2 4)))))

(defun command-visibility (name)
  "命令 NAME 的可见性：:USER / :INTERNAL / :LEGACY（历史值）。"
  (gethash name *command-visibility* :internal))

(defun (setf command-visibility) (value name)
  (unless (member value +command-visibility-values+ :test #'eq)
    (error "未知的命令可见性 ~s（应为 ~s）" value +command-visibility-values+))
  (setf (gethash name *command-visibility*) value))

(defun user-command-p (name)
  "NAME 是不是显式登记的用户命令。"
  (eq (command-visibility name) :user))

(defun internal-command-p (name)
  "NAME 是不是显式登记的内部命令。"
  (eq (command-visibility name) :internal))

(defun legacy-command-p (name)
  "NAME 是否显式登记为历史 :LEGACY；新命令默认 internal，不再是 legacy。"
  (eq (gethash name *command-visibility*) :legacy))

(defun command-visible-p (name)
  "命令 NAME 是否应出现在用户入口（M-x / 帮助 / 用户键绑定）。

:INTERNAL 不出现；:USER（以及显式保留的 :LEGACY）可见。
"
  (not (internal-command-p name)))

(defun register-user-command (name)
  "把 NAME 登记为用户命令；用户命令不能带 COM- 前缀。"
  (check-type name symbol)
  (when (com-command-name-p name)
    (error "用户命令 ~s 不能带 COM- 前缀；COM- 只留给内部命令。" name))
  (setf (command-visibility name) :user)
  name)

(defun register-internal-command (name)
  "把 NAME 登记为内部命令。"
  (check-type name symbol)
  (setf (command-visibility name) :internal)
  name)

;;; ---------------------------------------------------------------------------
;;; 命令元数据：安全级 / 审批 / 撤销组 / agent 可调用
;;;
;;; 平台（`platform.lisp`）以前有一张 14 条的 `*PLATFORM-COMMAND-POLICY*` 白名单：
;;; 命令定义本身不知道自己的安全级，加一条可调用命令要改核心文件。现在元数据按
;;; **命令符号**登记在这里，`DEFINE-USER-COMMAND` 的 `:safety` / `:approval` /
;;; `:undo-group` / `:agent-callable` / `:condition` 选项就是它的语法糖。
;;;
;;; 缺省 fail-closed：**没有登记的命令不读取任何默认放行**——平台侧按
;;; `:agent-callable :no`、`:approval :ask`、`:safety :write` 处理，并标
;;; `:declared nil`。`REGISTER-COMMAND-METADATA` 也供直接用 CLIM `DEFINE-COMMAND`
;;; 定义命令的包使用（见 documentation/command-layer.md §7）。
;;; ---------------------------------------------------------------------------

(defparameter +command-metadata-keys+
  '(:safety :approval :undo-group :agent-callable :condition :condition-predicate)
  "命令元数据的键；`DEFINE-USER-COMMAND` 从 name-and-options 里摘掉这些再交给 CLIM。")

(defparameter +command-safety-values+ '(:read :write :destructive))
(defparameter +command-approval-values+ '(:never :ask))
(defparameter +command-callable-values+ '(:yes :no :conditional))

(defvar *command-metadata* (make-hash-table :test #'eq)
  "命令符号 → 元数据 plist（总是含全部键）。没有条目 = 没声明。")

(defun command-metadata-key-p (key)
  "KEY 是不是命令元数据键（而不是 CLIM 的 name-and-options）。"
  (member key +command-metadata-keys+ :test #'eq))

(defun command-metadata (name)
  "命令 NAME 的元数据 plist；没声明给 NIL。

  返回的 plist 含 `:safety` `:approval` `:undo-group` `:agent-callable`
  `:condition` `:condition-predicate`，值已校验。"
  (and (symbolp name) (gethash name *command-metadata*)))

(defun command-declared-p (name)
  "命令 NAME 有没有在命令层显式声明过元数据。"
  (not (null (command-metadata name))))

(defun register-command-metadata (name &key (safety :write) (approval :ask) undo-group
                                         (agent-callable :no) condition
                                         condition-predicate)
  "登记命令 NAME 的安全级/审批/撤销组/agent 可调用性，返回 NAME。

  这是平台策略的**唯一来源**：`PLATFORM-COMMAND-POLICY` 只读这里。缺省值就是
  fail-closed 的那一组（:write / :ask / :no）；`:agent-callable :conditional` 必须
  同时给出 `:CONDITION`（给人看的前置条件说明），`:CONDITION-PREDICATE` 可选，
  缺省是「缓冲区必须已有文件」。

  非法值在**加载期**就报错，而不是等到 agent 调用时才暴露。"
  (check-type name symbol)
  (unless (member safety +command-safety-values+ :test #'eq)
    (error "命令 ~s 的 :safety 只能是 ~s，给了 ~s"
           name +command-safety-values+ safety))
  (unless (member approval +command-approval-values+ :test #'eq)
    (error "命令 ~s 的 :approval 只能是 ~s，给了 ~s"
           name +command-approval-values+ approval))
  (unless (member agent-callable +command-callable-values+ :test #'eq)
    (error "命令 ~s 的 :agent-callable 只能是 ~s，给了 ~s"
           name +command-callable-values+ agent-callable))
  (when (and (eq agent-callable :conditional) (not condition))
    (error "命令 ~s 声明 :agent-callable :conditional，但没有 :condition 说明" name))
  (when (and condition-predicate (not (or (symbolp condition-predicate)
                                          (functionp condition-predicate))))
    (error "命令 ~s 的 :condition-predicate 必须是符号或函数，给了 ~s"
           name condition-predicate))
  (setf (gethash name *command-metadata*)
        (list :safety safety
              :approval approval
              :undo-group (and undo-group t)
              :agent-callable agent-callable
              :condition condition
              :condition-predicate condition-predicate))
  name)

(defun unregister-command-metadata (name)
  "忘掉命令 NAME 的元数据；返回它之前是否登记过。

  只给测试/重载用：正常命令不应在运行期撤回自己的声明。"
  (check-type name symbol)
  (let ((present (nth-value 1 (gethash name *command-metadata*))))
    (remhash name *command-metadata*)
    present))

(defun all-command-metadata ()
  "所有声明过元数据的命令，按名字排序；每项 `(命令 . 元数据 plist)`。"
  (sort (loop for name being the hash-keys of *command-metadata*
                using (hash-value metadata)
              collect (cons name metadata))
        #'string-lessp :key (lambda (pair) (symbol-name (car pair)))))

(defun split-command-declaration (name-and-options)
  "拆开 `DEFINE-*-COMMAND` 的 NAME-AND-OPTIONS。

  返回 `(values 命令名 CLIM-选项 元数据 plist 委托目标)`：元数据键与 `:from`
  被摘掉，其余原样留给 `EIKONAL.CLIM:DEFINE-COMMAND`。"
  (if (symbolp name-and-options)
      (values name-and-options name-and-options nil nil)
      (let ((name (first name-and-options))
            (clim-options '())
            (metadata '())
            (delegate nil))
        (loop for (key value) on (rest name-and-options) by #'cddr
              do (cond
                   ((command-metadata-key-p key)
                    (setf metadata (append metadata (list key value))))
                   ((eq key :from)
                    (setf delegate value))
                   (t
                    (setf clim-options (append clim-options (list key value))))))
        (values name
                (if clim-options (cons name clim-options) name)
                metadata
                delegate))))

(defun %command-metadata-form (name metadata)
  "元数据 plist → 展开期调用的 `REGISTER-COMMAND-METADATA` 形式（没有就 NIL）。"
  (when metadata
    `((register-command-metadata ',name ,@metadata))))

(defun %expand-command-definition (name clim-options params docstring-or-empty
                                    body metadata &key register)
  "共用展开：DEFINE-USER-COMMAND / DEFINE-INTERNAL-COMMAND / DEFINE-COMMAND。

REGISTER 是 :USER / :INTERNAL / NIL；只有前两者往可见性表里登记。第三个位置
DOCSTRING-OR-EMPTY 是命令体的第一个 form：普通命令写 ()，:from 转发写 docstring。"
  `(progn
     (eikonal.clim:define-command ,clim-options ,params ,docstring-or-empty ,@body)
     (register-command-source ',name (base:definition-source))
     ,@(case register
         (:user `((register-user-command ',name)))
         (:internal `((register-internal-command ',name)))
         (t nil))
     ,@(%command-metadata-form name metadata)))

;;; 第三个位置不是 CLIM 的 arg-descriptors：eikonal.clim:define-command 是
;;; (name args &body body)，这里收的是命令体第一个 form——普通命令传 ()，
;;; :from 转发时传 docstring。叫 DOCSTRING-OR-EMPTY 免得再误导（LR2.6）。

(defmacro define-user-command (name-and-options params docstring-or-empty &body body)
  "定义一个用户命令：无 COM- 前缀、M-x / 帮助 / 用户键绑定可见。

NAME-AND-OPTIONS 与 CLIM 的 DEFINE-COMMAND 相同，但命令符号不能带 COM-。
另外可以写命令元数据：`:safety` / `:approval` / `:undo-group` /
`:agent-callable` / `:condition`（见 `REGISTER-COMMAND-METADATA`），它们不进 CLIM
的命令定义，只进命令元数据表：

  (define-user-command (comment-line :name \"Comment line\" :command-table global-table
                                    :safety :write :approval :never :undo-group t
                                    :agent-callable :yes)
      () ...)

实现逻辑应放在普通函数里；用户命令只负责交互参数和当前上下文。

纯转发的用户命令可以写 `:from 内部命令`，省略 body，宏展开成对内部命令的调用：

  (define-user-command (describe-function :name \"Describe function\"
                       :command-table global-table
                       :from com-describe-function) ()
    \"用户入口：描述一个函数或命令（C-h f）。\")

`:from` 只支持无参数命令；第三个位置仍是 docstring（没有就写 NIL）。

省略 `:command-table` 时命令**只登记名字与函数**（M-x 看不见），不会进全局表：
要在 M-x 出现必须显式挂表，稳定面的挂法是
`(define-user-command (foo :name \"Foo\" :command-table eikonal.editor.api:global-table) ...)`。
（以前这里靠默认值决定归属，包作者无从确认；现在语义写死，`check-command-layer`
有断言。Q1-B7 卡点 4。）
"
  (multiple-value-bind (name clim-options metadata delegate)
      (split-command-declaration name-and-options)
    (when (com-command-name-p name)
      (error "用户命令 ~s 不能带 COM- 前缀；COM- 只留给内部命令。" name))
    (when delegate
      (unless (symbolp delegate)
        (error "用户命令 ~s 的 :from 必须是符号，给了 ~s" name delegate))
      (when (eq delegate name)
        (error "用户命令 ~s 的 :from 不能指向自己" name))
      (unless (null params)
        (error "用户命令 ~s 用了 :from，但带参数 ~s；:from 只支持无参数转发。"
               name params))
      (when body
        (error "用户命令 ~s 用了 :from，就不能再写 body：~s" name body))
      (unless (or (null docstring-or-empty) (stringp docstring-or-empty))
        (error "用户命令 ~s 用了 :from，第三个位置只能是 docstring，给了 ~s"
               name docstring-or-empty)))
    (%expand-command-definition
     name clim-options params docstring-or-empty
     (if delegate `(,@body (,delegate)) body)
     metadata :register :user)))

(defmacro define-internal-command (name-and-options params docstring-or-empty &body body)
  "定义一个内部 CLIM 命令：不进用户入口，只由用户命令/内部代码调用。

名字建议带 COM- 前缀；这里不强制，但命令层审计会提示。元数据选项同样可写
（内部命令永远不可被 agent 调用，元数据只用于帮助/审计）。
"
  (multiple-value-bind (name clim-options metadata delegate)
      (split-command-declaration name-and-options)
    (when delegate
      (error "~s 不支持 :from；只有 DEFINE-USER-COMMAND 可以转发。" name))
    (%expand-command-definition name clim-options params docstring-or-empty
                                body metadata :register :internal)))

(defmacro define-command (name-and-options params docstring-or-empty &body body)
  "CLIM `DEFINE-COMMAND` 的包装：定义内部命令，并记下来源。

NAME-AND-OPTIONS 与 CLIM 的写法相同（符号，或 `(符号 :NAME ... :COMMAND-TABLE ...)`）。
这个宏默认产生 :INTERNAL 命令；用户入口应使用 `DEFINE-USER-COMMAND`。元数据选项
同样可写（见 `DEFINE-USER-COMMAND`）。"
  (multiple-value-bind (name clim-options metadata delegate)
      (split-command-declaration name-and-options)
    (when delegate
      (error "~s 不支持 :from；只有 DEFINE-USER-COMMAND 可以转发。" name))
    (%expand-command-definition name clim-options params docstring-or-empty
                                body metadata)))
