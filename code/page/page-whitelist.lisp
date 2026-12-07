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

(define-condition page-header-error (page-error)
  ()
  (:documentation "文件头缺失/版本不支持。"))

(define-condition page-header-missing (page-header-error)
  ()
  (:report (lambda (condition stream)
             (format stream "这不是一个 .eikon 页面：缺少 ~
                             ;;; eikonal-version: 1 与 ;;; eikonal-requires: 头部。~@
                             （~a）"
                     (or (page-form-error-form condition) "没有读到头部")))))

(define-condition page-version-unsupported (page-header-error)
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
             (format stream "页面没有在 ;;; eikonal-requires: 里声明 provider ~a~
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

(define-condition retired-page-operator (warning)
  ((operator :initarg :operator :initform nil
             :reader retired-page-operator-operator)
   (replacement :initarg :replacement :initform nil
                :reader retired-page-operator-replacement))
  (:report
   (lambda (condition stream)
     (format stream "页面用了已退役的构造器 ~a：它不再是页面操作符，请改用 ~a。~@
                     （迁移脚本：tools/migrate-page-dialect.py）"
             (retired-page-operator-operator condition)
             (retired-page-operator-replacement condition))))
  (:documentation
   "旧页面方言（`make-…`）读入时的一次性警告，见 archive/2026-12-archive-batch3.tar.gz 的 2026-12-A-page-dialect.md。

旧名字仍是 Lisp 构造器，所以页面不会被当作未定义函数；但这个调用已经不是页面
操作符，结果仍是占位。警告保证「旧页面不再**静默**变占位」。"))

(defparameter *retired-page-operators*
  '(("MAKE-BLOCK-PAGE" . "BLOCK-PAGE")
    ("MAKE-HYPERLINK" . "HYPERLINK")
    ("MAKE-MATH-FORMULA" . "MATH-FORMULA")
    ("MAKE-IMAGE" . "IMAGE")
    ("MAKE-DRAWING" . "DRAWING")
    ("MAKE-EMBEDDED-DOCUMENT" . "EMBEDDED-DOCUMENT")
    ("MAKE-CITATION" . "CITATION")
    ("MAKE-TEX-BLOCK" . "TEX-BLOCK")
    ("MAKE-LATEX-DOCUMENT" . "LATEX-DOCUMENT")
    ("MAKE-PDF-IMAGE" . "PDF-IMAGE"))
  "旧页面操作符 -> 现行短名；迁移窗口结束后整张表删除。")

(defvar *retired-page-operators-warned* (make-hash-table :test #'equal)
  "已经告警过的退役操作符名，避免一页几十条同样的警告。")

(defun retired-page-operator-short-name (operator)
  "OPERATOR 若是退役的页面操作符，返回现行短名（字符串）；否则 NIL。"
  (and (symbolp operator)
       (cdr (assoc (symbol-name operator) *retired-page-operators*
                   :test #'string=))))

(defun %warn-retired-page-operator (operator replacement)
  (let ((name (symbol-name operator)))
    (unless (gethash name *retired-page-operators-warned*)
      (setf (gethash name *retired-page-operators-warned*) t)
      (warn 'retired-page-operator :operator operator :replacement replacement))))

(define-condition too-many-placeholders (page-form-error)
  ((count :initarg :count :initform 0 :reader too-many-placeholders-count))
  (:report (lambda (condition stream)
             (format stream "一个页面形式里有 ~d 个缺包符号，超过读取重试上限；~
                            请检查 eikonal-requires 头部。"
                     (too-many-placeholders-count condition)))))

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
;;; 解释器
;;; ---------------------------------------------------------------------------

(defparameter *page-strict* nil
  "NIL（默认）时占位优先；T 时占位改成错误（见 EF1 §3.4）。")

(defvar *page-requires* '()
  "当前页面头部声明的 provider 名（小写字符串）；LOAD-DOCUMENT-FROM-STREAM 绑定。")

(defvar *page-current-provider* nil
  "最近一个缺 provider 的名字；`:load-provider` restart 默认加载它。")

(defun page-form-source (form)
  "FORM 的可读源码文本；占位对象的 SOURCE 与写盘保真都用它。

`*PACKAGE*` 绑在 CL-USER 上，所以符号带真实包名；`*PRINT-CIRCLE*` 保住共享结构。"
  (let ((*package* (find-package '#:cl-user))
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
   :provider (%page-provider-name provider)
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
       ;; 包已加载、函数存在，但没登记：白名单边界。旧方言（make-…）在这里补一次
       ;; 退役警告，避免旧页面静默变占位（A 线，归档在 batch3）。
       (let ((replacement (retired-page-operator-short-name operator)))
         (when replacement
           (%warn-retired-page-operator operator replacement))
         (values nil
                 (make-condition 'page-operator-not-allowed
                                 :form form :operator operator))))
      (t
       (values nil
               (make-condition 'undefined-function :name operator))))))

(defun eval-page-form (form)
  "解释一个页面形式，返回它的值或 PLACEHOLDER-OBJECT。

规则（EF1 §3.4）：
  1. 字面量原样返回；
  2. `QUOTE` 返回 datum，`LIST` 求值参数；
  3. 操作符未登记/未声明 -> **不**求值参数，整个调用变占位；
  4. 已登记 -> 求值参数；参数里的占位保留，容器构造器可以接收；
  5. 构造器报错 -> 这个调用变占位（带 condition）；
  6. 顶层占位由 LOAD-DOCUMENT-FROM-STREAM 包成一页只读 document。"
  (cond
    ((%literal-page-value-p form) form)
    ((symbolp form)
     (%page-placeholder
      form
      (make-condition 'unbound-variable :name form)
      :unbound-variable nil))
    ((vectorp form)
     (map 'vector #'eval-page-form form))
    ((consp form)
     (let ((operator (first form)))
       (cond
         ((eq operator 'quote)
          (second form))
         ((eq operator 'list)
          (mapcar #'eval-page-form (rest form)))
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
               (when (and provider (not (eq provider :core)))
                 (pushnew (%page-provider-name provider) providers
                          :test #'string-equal)))
             (walk-elements (elements)
               (dolist (element elements)
                 (cond
                   ((stringp element))
                   ((eq element :line))
                   ((block-page-element-p element)
                    (walk-elements (getf (rest element) :children)))
                   ((typep element 'eikonal.document:placeholder-object)
                    (add (eikonal.document:placeholder-provider element)))
                   (t
                    (dolist (provider
                             (page-form-providers
                              (document-value-form element)))
                      (add provider)))))))
      (walk-elements elements))
    (sort providers #'string-lessp)))
