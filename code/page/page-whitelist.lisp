;;; 页面白名单与解释器：`eval-page-form` 是 `.eikon` 唯一的求值入口。
;;;
;;; 页面不是任意 Lisp：操作符必须在 `*page-operators*` 里登记过，参数才求值；
;;; 没登记的东西一律不执行，变成 PLACEHOLDER-OBJECT（见 EF1 §3.3/§3.4）。
;;; 头部解析在 PAGE-HEADER.LISP，缺包空壳在 PLACEHOLDER.LISP。
(cl:in-package #:eikonal.page)

;;; ---------------------------------------------------------------------------
;;; 条件
;;; ---------------------------------------------------------------------------

(define-condition page-error (eikonal.conditions:eikonal.error)
  ((form :initarg :form :initform nil :reader page-form-error-form))
  (:documentation "页面读写错误的共同祖先；FORM 是出错的那个页面形式。"))

(define-condition page-form-error (page-error)
  ()
  (:documentation "一个页面形式不能被解释。"))

(define-condition page-version-unsupported (page-error)
  ((version :initarg :version :initform nil
            :reader page-version-unsupported-version))
  (:report (lambda (condition stream)
             (format stream "这个 .eikon 的格式版本是 ~a；本编辑器只认版本 ~d。"
                     (page-version-unsupported-version condition)
                     +page-format-version+))))

(define-condition page-provider-not-declared (page-form-error)
  ((provider :initarg :provider :initform nil
             :reader page-provider-not-declared-provider)
   (operator :initarg :operator :initform nil
             :reader page-provider-not-declared-operator))
  (:report (lambda (condition stream)
             (format stream "页面没有在 (preamble :requires (…)) 里声明 provider ~a~
                             （操作符 ~a）。"
                     (page-provider-not-declared-provider condition)
                     (page-provider-not-declared-operator condition)))))

(define-condition page-operator-not-allowed (page-form-error)
  ((operator :initarg :operator :initform nil
             :reader page-operator-not-allowed-operator))
  (:report (lambda (condition stream)
             (format stream "页面不允许调用 ~a：它不在登记过的页面操作符里，参数也没有求值。"
                     (page-operator-not-allowed-operator condition)))))

(define-condition page-operator-not-registered (page-form-error)
  ((operator :initarg :operator :initform nil
             :reader page-operator-not-registered-operator))
  (:report (lambda (condition stream)
             (format stream "写不了这个页面：操作符 ~a 没有用 DEFINE-PAGE-OPERATOR 登记，~
                            写出去就读不回来。"
                     (page-operator-not-registered-operator condition)))))

(define-condition too-many-placeholders (page-form-error)
  ((count :initarg :count :initform 0 :reader too-many-placeholders-count))
  (:report (lambda (condition stream)
             (format stream "一个页面形式里有 ~d 个缺包符号，超过读取重试上限；~
                            请检查 eikonal-requires 头部。"
                     (too-many-placeholders-count condition)))))

(define-condition page-command-error (page-form-error)
  ((name :initarg :name :initform nil :reader page-command-error-name)
   (detail :initarg :detail :initform nil :reader page-command-error-detail))
  (:report (lambda (condition stream)
             (format stream "页面命令 ~a 不能用：~a"
                     (page-command-error-name condition)
                     (page-command-error-detail condition)))))

;;; ---------------------------------------------------------------------------
;;; 操作符白名单
;;; ---------------------------------------------------------------------------
;;;
;;; 登记是数据：符号 -> 条目。条目里的 PROVIDER 用来写头部 `requires`，也是
;;; 读页面时判断「这个调用属于哪个库」的依据；`:CORE` 不进 requires。

(defstruct (page-operator-entry (:constructor %make-page-operator-entry))
  symbol provider function documentation)

(defvar *page-operators* (make-hash-table :test #'eq)
  "登记过的页面操作符：符号 -> PAGE-OPERATOR-ENTRY。")

(defun %page-provider-name (provider)
  "把 provider 设计符规范成写进头部的字符串；:CORE 原样返回。"
  (cond ((eq provider :core) :core)
        ((null provider) nil)
        ((packagep provider) (string-downcase (package-name provider)))
        ((symbolp provider) (string-downcase (symbol-name provider)))
        (t (string-downcase (string provider)))))

(defun define-page-operator (symbol &key provider documentation)
  "把 SYMBOL 登记成页面操作符；拒绝宏与未定义函数。

PROVIDER 缺省取符号所在的包（包名小写）；核心构造器传 `:core`，不写进 requires。
返回值是 SYMBOL。重复登记覆盖上一条（系统重载时用得上）。"
  (check-type symbol symbol)
  (unless (fboundp symbol)
    (error "~s 还没有函数定义，不能登记成页面操作符。" symbol))
  (when (macro-function symbol)
    (error "~s 是宏；页面操作符只能是普通函数。" symbol))
  (let ((provider (%page-provider-name
                   (or provider (symbol-package symbol) :core))))
    (setf (gethash symbol *page-operators*)
          (%make-page-operator-entry
           :symbol symbol
           :provider provider
           :function (symbol-function symbol)
           :documentation documentation))
    symbol))

(defmacro define-page-function ((name &key provider documentation)
                                lambda-list &body body)
  "Define NAME as a function and register it as a `.eikon` page operator.

The definition and the whitelist entry are one form, so a page constructor
cannot be defined and then forgotten in `*PAGE-OPERATORS*`: writing the page
back out would fail with PAGE-OPERATOR-NOT-REGISTERED.

PROVIDER defaults to the package NAME lives in (or `:core`).  DOCUMENTATION is
the operator description; the function docstring comes from BODY when it starts
with a string, and falls back to DOCUMENTATION otherwise — emitting both would
produce a DUPLICATE-DOC-STRING warning.  Existing `DEFINE-PAGE-OPERATOR` stays
for functions that are defined elsewhere (core constructors such as
`MAKE-TEXT-RUN`)."
  (unless (symbolp name)
    (error "~s: NAME must be a symbol, got ~s." 'define-page-function name))
  (let* ((body-doc (and body (stringp (first body)) (first body)))
         (function-doc (or body-doc documentation))
         (forms (if body-doc (rest body) body))
         (operator-doc (or documentation body-doc))
         (provider-form (or provider `(or (symbol-package ',name) :core))))
    `(progn
       (defun ,name ,lambda-list
         ,@(when function-doc (list function-doc))
         ,@forms)
       (eval-when (:load-toplevel :execute)
         (define-page-operator ',name
                               :provider ,provider-form
                               :documentation ,operator-doc)))))

(defun page-operator-p (symbol)
  "SYMBOL 是不是登记过的页面操作符？"
  (and (symbolp symbol)
       (not (null (gethash symbol *page-operators*)))))

(defun page-operator-entry (symbol)
  "SYMBOL 的 PAGE-OPERATOR-ENTRY，没有就 NIL。"
  (and (symbolp symbol) (gethash symbol *page-operators*)))

(defun page-operator-provider (symbol)
  "SYMBOL 登记的 provider（`:CORE` 或小写字符串），没有就 NIL。"
  (let ((entry (page-operator-entry symbol)))
    (and entry (page-operator-entry-provider entry))))

(defun page-provider-declared-p (provider requires)
  "PROVIDER 是否写进了头部 REQUIRES；核心 provider 永远算声明过。"
  (or (eq provider :core)
      (let ((name (%page-provider-name provider)))
        (and name
             (member name requires :test #'string-equal)))))

;;; ---------------------------------------------------------------------------
;;; 导言命令（:COMMANDS）
;;; ---------------------------------------------------------------------------
;;;
;;; 导言里的每个条目是一个模板：
;;;
;;;   (H_S (sub (accent :hat #\H) #\S))       ; 零参数
;;;   (hat (x) (accent :hat x))               ; 一个参数
;;;
;;; 零参数命令可以当符号用（正文写 H_S），也可以写成调用形式（正文写 (H_S)）；
;;; 带参数的命令写成调用形式 `(HAT #\H)`。模板的求值仍走白名单：命令只加了一层
;;; 具名展开，没有引入新的求值能力。命令名不能覆盖已登记的页面操作符或
;;; QUOTE / LIST 这类特殊形式，避免页面正文和导言的解释规则互相打架。

(defstruct (page-command (:constructor make-page-command (name parameters body)))
  name
  (parameters '())
  body)

(defvar *page-commands* (make-hash-table :test #'eq)
  "当前页面的导言命令表：名字符号 -> PAGE-COMMAND。")

(defvar *page-command-expansion-stack* '()
  "正在展开的命令名，用来拒绝直接/间接递归的导言命令。")

(defparameter +page-command-reserved-names+
  '(quote list)
  "页面解释器自己有特殊规则的名字；导言命令不能占用它们。")

(defun page-command-p (name)
  "NAME 是不是当前页面的导言命令？"
  (and (symbolp name)
       (not (null (gethash name *page-commands*)))))

(defun page-command (name)
  "取当前页面的 NAME 命令；没有就 NIL。"
  (and (symbolp name) (gethash name *page-commands*)))

(defun %page-command-name-p (name)
  (and (symbolp name)
       (not (keywordp name))
       (not (member name '(nil t) :test #'eq))
       (not (member name +page-command-reserved-names+ :test #'eq))
       (not (page-operator-p name))))

(defun page-command-table (commands)
  "把 PAGE-COMMAND 表装成一个新表；解析和加载共用这一个构造路径。"
  (let ((table (make-hash-table :test #'eq)))
    (dolist (command commands table)
      (setf (gethash (page-command-name command) table) command))))

(defun parse-page-commands (definitions)
  "把导言 `:COMMANDS` 的值解析成 PAGE-COMMAND 列表。

条目是 `(NAME BODY)` 或 `(NAME (PARAM…) BODY)`。名字和参数都必须是普通符号，
参数不能重名；坏条目发 PAGE-FORM-ERROR。"
  (unless (or (null definitions) (listp definitions))
    (error 'page-form-error :form definitions))
  (let ((commands '())
        (names (make-hash-table :test #'eq)))
    (dolist (definition definitions)
      (unless (and (consp definition)
                   (member (length definition) '(2 3))
                   (symbolp (first definition)))
        (error 'page-form-error :form definition))
      (let* ((name (first definition))
             (parameterized-p (= (length definition) 3))
             (parameters (if parameterized-p (second definition) '()))
             (body (if parameterized-p (third definition) (second definition))))
        (unless (%page-command-name-p name)
          (error 'page-command-error
                 :form definition
                 :name name
                 :detail "名字不能是关键字、NIL/T、QUOTE/LIST 或已登记的页面操作符"))
        (unless (and (listp parameters)
                     (every (lambda (parameter)
                              (and (symbolp parameter)
                                   (not (keywordp parameter))
                                   (not (member parameter '(nil t) :test #'eq))))
                            parameters)
                     (= (length parameters)
                        (length (remove-duplicates (copy-list parameters)
                                                   :test #'eq))))
          (error 'page-form-error :form definition))
        (when (nth-value 1 (gethash name names))
          (error 'page-command-error
                 :form definition
                 :name name
                 :detail "同名命令重复定义"))
        (setf (gethash name names) t)
        (push (make-page-command name (copy-list parameters) body)
              commands)))
    (nreverse commands)))

(defun %page-command-arity-error (command actual)
  (error 'page-command-error
         :name (page-command-name command)
         :detail (format nil "需要 ~d 个参数，实际给了 ~d 个"
                         (length (page-command-parameters command))
                         actual)))

(defun %substitute-page-command-parameters (form command values)
  (labels ((walk (value)
             (cond
               ((symbolp value)
                (let ((position (position value
                                          (page-command-parameters command)
                                          :test #'eq)))
                  (if position (nth position values) value)))
               ((consp value)
                (cons (walk (car value)) (walk (cdr value))))
               ;; 字符串也是 VECTOR（STRINGP），但它是字面量，不能逐字符走；
               ;; 否则模板里的 (uprt "S") 会被改成 (uprt #(#\S))。
               ((and (vectorp value) (not (stringp value)))
                (map 'vector #'walk value))
               (t value))))
    (walk form)))

(defun %eval-page-command (command values)
  "展开 COMMAND，用已求值的 VALUES 填参数，再按页面规则求值。

递归展开是错误而不是栈溢出；命令体仍只能调用登记过的页面操作符。"
  (let ((name (page-command-name command)))
    (when (member name *page-command-expansion-stack* :test #'eq)
      (error 'page-command-error
             :name name
             :detail "命令展开递归（自己直接或间接引用了自己）"))
    (let ((*page-command-expansion-stack* (cons name
                                                 *page-command-expansion-stack*)))
      (eval-page-form
       (%substitute-page-command-parameters (page-command-body command)
                                            command values)))))

;;; ---------------------------------------------------------------------------
;;; 解释器
;;; ---------------------------------------------------------------------------

(defparameter *page-strict* nil
  "NIL（默认）时占位优先；T 时占位改成错误（见 EF1 §3.4）。")

(defvar *page-requires* '()
  "当前页面头部声明的 provider 名（小写字符串）；LOAD-DOCUMENT-FROM-STREAM 绑定。")

(defvar *page-fields* nil
  "当前页面导言字段 plist；LOAD-DOCUMENT-FROM-STREAM 在读正文时绑定。")

(defvar *page-current-provider* nil
  "最近一个缺 provider 的名字；`:load-provider` restart 默认加载它。")

(defun page-form-source (form)
  "FORM 的可读源码文本；占位对象的 SOURCE 与写盘保真都用它。

`*PACKAGE*` 用**当前读取/求值包**：页面命名空间里，页面自己的短名（`foo`、
`math`）按用户写的样子打印；不在该包里的符号才带真实包名。
`*PRINT-CIRCLE*` 保住共享结构。"
  (let ((*package* (or *package* (find-package '#:cl-user)))
        ;; 同 EIKONAL.EIKON 的写端：readably 会把 base-string 印成 #A(...)。
        (*print-readably* nil)
        (*print-circle* t)
        (*print-case* :downcase))
    (prin1-to-string form)))

(defun %literal-page-value-p (value)
  "值位置允许的字面量：字符串、数、字符、关键字、T/NIL、路径名、向量。"
  (typecase value
    ((or number string character pathname) t)
    (symbol (or (eq value t) (eq value nil) (keywordp value)))
    (vector (every #'%literal-page-value-p value))
    (t nil)))

(defun %page-placeholder (form condition kind provider)
  "把 FORM 变成一个占位对象；严格模式直接把 CONDITION 抛出去。"
  (when *page-strict*
    (error condition))
  (eikonal.placeholder:make-placeholder
   :form form
   :source (page-form-source form)
   :condition condition
   :kind kind
   ;; :CORE 不是要写进 requires 的 provider；占位对象里也不记它。
   :provider (unless (eq provider :core)
               (%page-provider-name provider))
   :name (and (consp form) (first form))))

(defun %page-operator-provider (operator form)
  "OPERATOR 的 provider；未声明/未加载时按 EF1 §3.3 分类。"
  (let* ((package (and (symbolp operator) (symbol-package operator)))
         (missing-package-p (and package
                                 (eikonal.placeholder:placeholder-package-p package)))
         (package-name (and package (string-downcase (package-name package))))
         (entry (page-operator-entry operator)))
    (cond
      ((and entry (page-provider-declared-p (page-operator-entry-provider entry)
                                            *page-requires*))
       (values (page-operator-entry-provider entry) nil))
      (entry
       ;; 已登记、但头部没声明这个 provider：默认占位，严格模式报错。
       (values (page-operator-entry-provider entry)
               (make-condition 'page-provider-not-declared
                               :form form :operator operator
                               :provider (page-operator-entry-provider entry))))
      (missing-package-p
       (if (page-provider-declared-p package-name *page-requires*)
           ;; 头部声明了、包确实没加载：缺 provider。
           (values package-name
                   (make-condition 'page-provider-not-declared
                                   :form form :operator operator
                                   :provider package-name))
           ;; 没声明、包也不存在：不是 provider 问题，按不允许的操作符处理。
           ;; PROVIDER 留 NIL：它不是一个可写进 requires 的库。
           (values nil
                   (make-condition 'undefined-function :name operator))))
      ((and package (fboundp operator))
       ;; 包已加载、函数存在，但没登记：白名单边界。旧方言（make-…）不再有退役
       ;; 警告：它和其他未登记操作符一样变成占位。
       (values nil
               (make-condition 'page-operator-not-allowed
                               :form form :operator operator)))
      (t
       (values nil
               (make-condition 'undefined-function :name operator))))))

(defun eval-page-form (form)
  "解释一个页面形式，返回它的值或 PLACEHOLDER-OBJECT。

规则（EF1 §3.4）：
  1. 字面量原样返回；
  2. `QUOTE` 返回 datum，`LIST` 求值参数；
  3. CAR 不是「非关键字符号」的表按**数据**求值（`(:level 1)`、`("eikonal.image")`）：
     逐元素求值后原样成表 —— 否则 `:attributes (:level 1)` 会把 `:LEVEL` 当函数调用；
  4. 操作符未登记/未声明 -> **不**求值参数，整个调用变占位；
  5. 已登记 -> 求值参数；参数里的占位保留，容器构造器可以接收；
  6. 构造器报错 -> 这个调用变占位（带 condition）；
  7. 顶层占位由 LOAD-DOCUMENT-FROM-STREAM 包成一页只读 document。"
  (cond
    ((%literal-page-value-p form) form)
    ((symbolp form)
     (if (page-command-p form)
         ;; 零参数命令可以像 LaTeX 的 \\HS 一样直接写成符号。
         (handler-case
             (let ((command (page-command form)))
               (unless (null (page-command-parameters command))
                 (%page-command-arity-error command 0))
               (%eval-page-command command '()))
           (error (condition)
             (%page-placeholder form condition :runtime-error :core)))
         (%page-placeholder
          form
          (make-condition 'unbound-variable :name form)
          :unbound-variable nil)))
    ((vectorp form)
     (map 'vector #'eval-page-form form))
    ((consp form)
     (let ((operator (first form)))
       (cond
         ((eq operator 'quote)
          (second form))
         ((eq operator 'list)
          (mapcar #'eval-page-form (rest form)))
         ((page-command-p operator)
          ;; 调用形式：参数按页面规则求值后再填模板。
          (handler-case
              (let* ((command (page-command operator))
                     (arguments (mapcar #'eval-page-form (rest form))))
                (unless (= (length arguments)
                           (length (page-command-parameters command)))
                  (%page-command-arity-error command (length arguments)))
                (%eval-page-command command arguments))
            (error (condition)
              (%page-placeholder form condition :runtime-error :core))))
         ((or (not (symbolp operator)) (keywordp operator))
          ;; 数据表自求值（PF1.0）：`(:level 1)`、`("eikonal.image")` 是数据，
         ;; 不是「CAR 为 :LEVEL/字符串的调用」。非关键字符号仍然走操作符路径，
          ;; 拼错的操作符不会被静默当成数据。
          (mapcar #'eval-page-form form))
         ((eq operator 'data-ref)
          ;; `(data-ref NAME)` 同 definition：NAME 是名字，不求值（PF1.2）。
          (handler-case
              (progn
                (unless (and (= (length (rest form)) 1)
                             (symbolp (second form)))
                  (error 'page-form-error :form form))
                (funcall (fdefinition 'data-ref) (second form)))
            (error (condition)
              (%page-placeholder
               form condition
               (if (typep condition 'page-data-missing)
                   :definition-missing
                   :runtime-error)
               :core))))
         ((eq operator 'definition)
          ;; `(definition NAME)` 的 NAME 是**名字**，不是值位置：不能先求值成
          ;; unbound-variable 占位。参数原样交给页面操作符 definition（PF1.3）。
          (handler-case
              (progn
                (unless (and (= (length (rest form)) 1)
                             (symbolp (second form)))
                  (error 'page-form-error :form form))
                (funcall (fdefinition 'definition) (second form)))
            (error (condition)
              (%page-placeholder
               form condition
               (if (typep condition 'page-definition-missing)
                   :definition-missing
                   :runtime-error)
               :core))))
         (t
          (multiple-value-bind (provider condition)
              (%page-operator-provider operator form)
            (let ((entry (page-operator-entry operator)))
              (cond
                ((and entry (null condition))
                 (let ((arguments (mapcar #'eval-page-form (rest form))))
                   (handler-case
                       (apply (page-operator-entry-function entry) arguments)
                     (error (error)
                       (%page-placeholder form error :runtime-error provider)))))
                (condition
                 (restart-case
                     (progn
                       (setf *page-current-provider* provider)
                       (signal condition)
                       (%page-placeholder
                        form condition
                        (if (typep condition 'page-provider-not-declared)
                            :provider-missing
                            (if (typep condition 'undefined-function)
                                :unknown-operator
                                :operator-not-allowed))
                        provider))
                   (:load-provider (&optional (provider *page-current-provider*))
                     :report "加载这个 provider 后重试这一页"
                     ;; 没有 provider 时这个重启只会把同一个形式原样再求值一次；
                     ;; 自动恢复会反复选中它，最终耗尽控制栈（crash-4006378065）。
                     ;; 只有确实知道缺的是哪个 provider 时才提供这个恢复项。
                     :test (lambda (condition)
                             (declare (ignore condition))
                             (and provider
                                  (not (eq provider :core))))
                     (when provider
                       (let ((system (etypecase provider
                                       (keyword (symbol-name provider))
                                       (string provider))))
                         (asdf:load-system system)))
                     (eval-page-form form))
                   (:open-with-foreign ()
                     :report "用缺包占位打开这一页"
                     (%page-placeholder
                      form condition
                      (if (typep condition 'page-provider-not-declared)
                          :provider-missing
                          :unknown-operator)
                      provider))))
                (t
                 (%page-placeholder
                  form
                  (make-condition 'page-operator-not-allowed
                                  :form form :operator operator)
                  :operator-not-allowed provider)))))))))
    (t
     (%page-placeholder
      form
      (make-condition 'page-form-error :form form)
      :unsupported nil))))

(defun eval-page-elements (form)
  "把 FORM 解释成页面元素序列：FORM 必须求出一个 DOCUMENT，或直接是一个占位。

`LOAD-DOCUMENT-FROM-STREAM` 的最后一个形式走这里；顶层占位会在它外面包一页。"
  (let ((value (eval-page-form form)))
    (if (typep value 'document)
        (values (document-elements value) value)
        (values (list value) nil))))

;;; ---------------------------------------------------------------------------
;;; 写入端：provider 推导与未登记操作符检查
;;; ---------------------------------------------------------------------------

(defun page-form-providers (form)
  "FORM 里登记过的、非核心 provider（小写字符串表，保持出现顺序）。

遇到没登记的操作符直接报错：写入端不允许产生自己读不回来的页面。QUOTE 里的数据
不是调用，不收集。"
  (let ((providers '()))
    (labels ((walk (form)
               (cond
                 ((consp form)
                  (let ((operator (first form)))
                    (cond
                      ((eq operator 'quote) nil)
                      ((eq operator 'list)
                       (mapc #'walk (rest form)))
                      ((page-command-p operator)
                       ;; 导言命令的模板会在读入时展开；命令体里用到的 provider
                       ;; 由写端按命令定义逐个收集（见 %writer-requires），这里只
                       ;; 递归参数，不要求命令名是登记过的页面操作符。
                       (mapc #'walk (rest form)))
                      ((page-operator-p operator)
                       (let ((provider (page-operator-provider operator)))
                         (unless (eq provider :core)
                           (pushnew provider providers :test #'string-equal)))
                       (mapc #'walk (rest form)))
                      (t
                       (error 'page-operator-not-registered
                              :form form :operator operator)))))
                 ((vectorp form)
                  (map nil #'walk form)))))
      (walk form))
    (nreverse providers)))

(defun collect-page-providers (elements)
  "ELEMENTS（页面元素序列）需要的 provider：排序去重、不含 `:core`。

块元素递归；PLACEHOLDER-OBJECT 直接读它记录的 provider；普通对象走
`DOCUMENT-VALUE-FORM`，再收集构造形式里的操作符。"
  (let ((providers '()))
    (labels ((add (provider)
               (when (and provider
                          (not (eq provider :core))
                          (not (and (stringp provider)
                                    (string-equal provider "core"))))
                 (pushnew (%page-provider-name provider) providers
                          :test #'string-equal)))
             (walk-elements (elements)
               (dolist (element elements)
                 (cond
                   ((stringp element))
                   ((eq element :line))
                   ((block-page-element-p element)
                    (let ((writer (find-block-page-form-writer
                                   (getf (rest element) :kind))))
                      (if writer
                          (dolist (provider
                                   (page-form-providers
                                    (funcall writer element)))
                            (add provider))
                          (walk-elements (getf (rest element) :children)))))
                   ((typep element 'eikonal.document:text-run)
                    ;; PF2: the node is written through its core constructor
                    ;; (MAKE-TEXT-RUN), so only its attribute values can need a
                    ;; provider.
                    (let ((attributes
                            (eikonal.document:node-attributes element)))
                      (when attributes
                        (dolist (provider
                                 (page-form-providers
                                  (document-value-form attributes)))
                          (add provider)))))
                   ((typep element 'eikonal.document:line-break))
                   ((typep element 'eikonal.document:placeholder-object)
                    (add (eikonal.document:placeholder-provider element)))
                   (t
                    (dolist (provider
                             (page-form-providers
                              (document-value-form element)))
                      (add provider)))))))
      (walk-elements elements))
    (sort providers #'string-lessp)))
