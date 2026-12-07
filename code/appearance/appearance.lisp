;;; TM1.2 地基：设置是协议（app-value 方法组合），不是哈希表。
;;;
;;; 作用域优先级由 DEFINE-METHOD-COMBINATION APPEARANCE 决定：
;;;   :local（with-appearance 动态覆盖） > 无限定符（set-setting/用户方法）
;;;   > :theme（主题贡献） > :default（defsetting 的代码缺省）。
;;; 组合按这个顺序返回第一个非 NIL 值；加新作用域 = 加一个方法组，不动解析代码。
(cl:in-package #:eikonal.appearance)

;;; ---------------------------------------------------------------------------
;;; 条件
;;; ---------------------------------------------------------------------------

(define-condition appearance-value-invalid (eikonal-user-error)
  ((setting :initarg :setting :reader appearance-value-invalid-setting)
   (value :initarg :value :reader appearance-value-invalid-value)
   (expected :initarg :expected :initform t
             :reader appearance-value-invalid-expected))
  (:report (lambda (condition stream)
             (format stream "外观设置 ~s 的值 ~s 不满足类型 ~s。"
                     (appearance-value-invalid-setting condition)
                     (appearance-value-invalid-value condition)
                     (appearance-value-invalid-expected condition))))
  (:documentation "设置值与 :TYPE 不符；apply-appearance 会聚合，不中断其它设置。"))

;;; ---------------------------------------------------------------------------
;;; 注册表
;;; ---------------------------------------------------------------------------

(defstruct (setting (:constructor %make-setting))
  (name nil :read-only t)
  (default nil :read-only t)
  (type t :read-only t)
  (scope :layout :read-only t)
  (doc nil :read-only t))

(defvar *settings* (make-hash-table :test #'eq)
  "关键字 -> SETTING。DEFSETTING 注册；可用 FIND-SETTING 查询。")

(defvar *setting-values* (make-hash-table :test #'eq)
  "set-setting 写入的 :user 层数据；值可以是数据/函数/(:eval form)。")

(defvar *theme-appearance-values* '()
  "已启用主题合并后的设置 plist；:theme 层方法读它。")

(defvar *appearance-overrides* '()
  "with-appearance 的动态覆盖 plist；:local 层方法读它。")

(defvar *appearance-read-environment* (find-package "CL-USER")
  "(:eval form) 的读环境；主题可绑定更窄的包。")

(defvar *appearance-apply-hook* nil
  "APPLY-APPEARANCE 结束后的回调（编辑器用它重装字体/字号）；无 GUI 时为 NIL。")

(defvar *appearance-problems* '()
  "最近一次 APPLY-APPEARANCE 收集到的问题条件（不中断第一个错误）。")

(defvar *appearance-snapshot* '()
  "最近一次 APPLY-APPEARANCE 的 (NAME . VALUE) 快照，按名字排序。")

(defvar *appearance-stamp-counter* 0)

(defun find-setting (name)
  "按关键字查设置；没有给 NIL。"
  (gethash name *settings*))

(defun setting-value (name)
  "set-setting 写入的原始 spec；没有给 NIL。"
  (gethash name *setting-values*))

(defun (setf setting-value) (value name)
  (setf (gethash name *setting-values*) value))

(defun set-theme-appearance (plist)
  "设置 :theme 层的合并值（plist），并立即重算快照；返回 PLIST。"
  (setf *theme-appearance-values* (copy-list plist))
  (apply-appearance)
  plist)

(defun theme-appearance-values ()
  *theme-appearance-values*)

(defun set-setting (name spec)
  "写入 :user 层的数据/函数/(:eval …)；返回 SPEC。

  真正取值仍走 APP-VALUE 方法组合，所以 set-setting 与用户
  (defmethod app-value …) 处在同一层。"
  (unless (find-setting name)
    (error "未知外观设置：~s" name))
  (setf (setting-value name) spec)
  spec)

;;; ---------------------------------------------------------------------------
;;; defsetting
;;; ---------------------------------------------------------------------------

(defmacro defsetting (name default &key (type t) (scope :layout) doc)
  "注册一个外观设置，并定义它的 :default 方法。

  (defsetting :line-height 1.4 :type (real 0.8 3.0) :scope :layout
    :doc \"正文行距\")

NAME 是关键字；DEFAULT 是代码缺省值；TYPE 用于校验；SCOPE 说明是否影响排版
（:layout）还是只在绘制时用（:draw）。"
  (unless (keywordp name)
    (error "defsetting 的名字必须是关键字：~s" name))
  `(progn
     (setf (gethash ,name *settings*)
           (%make-setting :name ,name :default ,default :type ',type
                          :scope ,scope :doc ,doc))
     ;; 缺省值在注册时求值一次，存进 SETTING；默认方法读注册表，避免
     ;; DEFSETTING 的初始化形式引用会变的全局（如 *FONT-SIZE*）。
     (defmethod app-value :default ((setting (eql ,name)) context &key phase)
       (declare (ignore context phase))
       (setting-default (find-setting ,name)))
     ',name))

;;; ---------------------------------------------------------------------------
;;; app-value 方法组合
;;; ---------------------------------------------------------------------------

(define-method-combination appearance ()
  ((local (:local) :order :most-specific-first)
   (user () :order :most-specific-first)
   (theme (:theme) :order :most-specific-first)
   (default (:default) :order :most-specific-first))
  "按 :local → 无限定符 → :theme → :default 顺序取第一个非 NIL 返回值。"
  `(or ,@(loop for group in (list local user theme default)
               append (loop for method in group
                            collect `(call-method ,method ())))))

(defgeneric app-value (setting context &key phase)
  (:documentation
   "外观设置的有效 spec；SETTING 是关键字，CONTEXT 是读取上下文（pane/frame）。
PHASE 是 :layout / :draw / :apply。由 APPEARANCE 方法组合合并各作用域。")
  (:method-combination appearance))

;; 数据层：set-setting 写进来的值。放在“无限定符”组；更具体的用户方法先返回，
;; 返回 NIL 时才落到这里。
(defmethod app-value ((setting symbol) context &key phase)
  (declare (ignore context phase))
  (setting-value setting))

;; 主题层：已启用主题合并后的值；更具体的 :theme 方法先返回。
(defmethod app-value :theme ((setting symbol) context &key phase)
  (declare (ignore context phase))
  (getf *theme-appearance-values* setting))

;; 动态覆盖层。
(defmethod app-value :local ((setting symbol) context &key phase)
  (declare (ignore context phase))
  (getf *appearance-overrides* setting))

;;; ---------------------------------------------------------------------------
;;; 解析协议
;;; ---------------------------------------------------------------------------

(defun resolve-app-spec (spec context &key phase)
  "把 SPEC 解析成值：函数以 CONTEXT/PHASE 调用；(:eval FORM) 在读环境里求值；
  其余原样返回。"
  (typecase spec
    (function (funcall spec context :phase phase))
    (cons
     (if (and (eq (first spec) :eval) (consp (rest spec)) (null (cddr spec)))
         (let ((*package* (or *appearance-read-environment* *package*)))
           (eval (second spec)))
         (error 'appearance-value-invalid
                :setting nil :value spec :expected 'app-spec)))
    (t spec)))

(defun app-value-resolved (setting context &key phase)
  "APP-VALUE + RESOLVE-APP-SPEC；值先过 SETTING-TYPE 校验。"
  (let* ((spec (app-value setting context :phase phase))
         (value (resolve-app-spec spec context :phase phase))
         (meta (find-setting setting)))
    (when (and meta (not (typep value (setting-type meta))))
      (error 'appearance-value-invalid
             :setting setting :value value :expected (setting-type meta)))
    value))

;;; ---------------------------------------------------------------------------
;;; 快照
;;; ---------------------------------------------------------------------------

(defun %sorted-settings ()
  (sort (loop for name being the hash-keys of *settings* collect name)
        #'string< :key #'symbol-name))

(defun apply-appearance (&key context)
  "按当前方法组合重算所有 :layout 设置，写快照与摘要；坏值收进问题表。

幂等：同一组合 + 同一动态覆盖 -> 同一快照/摘要。"
  (let ((problems '())
        (snapshot '()))
    (dolist (name (%sorted-settings))
      (let ((meta (find-setting name)))
        (when (eq (setting-scope meta) :layout)
          (handler-case
              (push (cons name (app-value-resolved name context :phase :layout))
                    snapshot)
            (appearance-value-invalid (condition)
              (push condition problems)
              (push (cons name (setting-default meta)) snapshot))
            (error (condition)
              (push condition problems)
              (push (cons name (setting-default meta)) snapshot))))))
    (setf *appearance-problems* (nreverse problems)
          *appearance-snapshot* (nreverse snapshot))
    (when *appearance-apply-hook*
      (funcall *appearance-apply-hook*))
    *appearance-snapshot*))

(defun appearance-snapshot ()
  "最近一次 APPLY-APPEARANCE 的快照；还没算过就现算一次。"
  (unless *appearance-snapshot*
    (apply-appearance))
  *appearance-snapshot*)

(defun appearance-stamp ()
  "快照的内容摘要：同样快照 -> 同样整数；含函数对象时可能按身份变，仍可缓存。"
  (let ((snapshot (appearance-snapshot)))
    (if (null snapshot)
        (incf *appearance-stamp-counter*)
        (logand most-positive-fixnum (sxhash snapshot)))))

;;; ---------------------------------------------------------------------------
;;; 动态临时外观
;;; ---------------------------------------------------------------------------

(defmacro with-appearance (overrides &body body)
  "在 OVERRIDES（plist）下运行 BODY；退出时恢复原覆盖并重算快照。"
  `(let* ((old *appearance-overrides*)
          (*appearance-overrides* (append ,overrides old)))
     (apply-appearance)
     (unwind-protect
          (progn ,@body)
       ;; 先恢复覆盖再重算；否则 CLEANUP 里看到的还是本次 OVERRIDES。
       (setf *appearance-overrides* old)
       (apply-appearance))))

;;; ---------------------------------------------------------------------------
;;; 自省
;;; ---------------------------------------------------------------------------

(defun describe-appearance (&optional (stream nil))
  "打印每个设置的有效值、作用域、类型与来源说明；无 STREAM 时返回字符串。"
  (let ((snapshot (appearance-snapshot))
        (out (or stream (make-string-output-stream))))
    (format out "appearance stamp=~d~%" (appearance-stamp))
    (dolist (pair snapshot)
      (let* ((name (car pair))
             (meta (find-setting name))
             (source (cond ((getf *appearance-overrides* name) ":local")
                           ((setting-value name) ":user")
                           (t ":default"))))
        (format out "  ~s = ~s  scope=~s type=~s source=~a~@[  ; ~a~]~%"
                name (cdr pair)
                (setting-scope meta) (setting-type meta) source
                (setting-doc meta))))
    (if stream
        (values)
        (get-output-stream-string out))))
