;;; eikonal.display runtime --- DE2.1.
;;;
;;; The interpreter is deliberately small and closed: no CL eval/read, no CL
;;; functions called by name, no mutable state, no I/O.  A function can only
;;; call builtins in this file, registered system helpers, document-local helper
;;; lambdas, or its own lambda values.  Budgets bound every evaluation.

(cl:in-package #:eikonal.display)

;;; ---------------------------------------------------------------------------
;;; Conditions
;;; ---------------------------------------------------------------------------

(define-condition display-error (error)
  ((message :initarg :message :reader display-error-message))
  (:report (lambda (condition stream)
             (write-string (display-error-message condition) stream))))

(define-condition display-syntax-error (display-error) ())
(define-condition display-type-error (display-error) ())
(define-condition display-format-error (display-error) ())
(define-condition display-helper-error (display-error) ())
(define-condition display-slot-error (display-error) ())

(defstruct (display-snapshot (:constructor make-display-snapshot (plist))
                              (:copier nil))
  "Opaque read-only snapshot of a display-function context plist."
  (plist nil :type list :read-only t))

(define-condition display-unknown-function (display-error)
  ((name :initarg :name :reader display-unknown-function-name))
  (:report (lambda (condition stream)
             (format stream "纯函数语言没有这个函数：~a"
                     (display-unknown-function-name condition)))))

(define-condition display-budget-exceeded (display-error)
  ((limit :initarg :limit :reader display-budget-exceeded-limit))
  (:report (lambda (condition stream)
             (format stream "展示函数超出预算：~a" (display-budget-exceeded-limit condition)))))

(defun %error (condition-class message)
  (error condition-class :message message))

;;; ---------------------------------------------------------------------------
;;; Budgets and execution state
;;; ---------------------------------------------------------------------------

(defstruct display-budget
  (max-steps 20000)
  (max-depth 128)
  (max-string-length 200000)
  (max-nodes 20000)
  (steps 0)
  (depth 0)
  (nodes 0))

(defvar *display-execution* nil
  "Current fresh execution budget during DISPLAY-EVAL / DISPLAY-CALL.")

(defun %fresh-budget (budget)
  (check-type budget display-budget)
  (make-display-budget
   :max-steps (display-budget-max-steps budget)
   :max-depth (display-budget-max-depth budget)
   :max-string-length (display-budget-max-string-length budget)
   :max-nodes (display-budget-max-nodes budget)))

(defun %charge-steps (count)
  (let ((execution *display-execution*))
    (when execution
      (incf (display-budget-steps execution) count)
      (when (> (display-budget-steps execution)
               (display-budget-max-steps execution))
        (error 'display-budget-exceeded :limit "步数")))))

(defun %with-depth (thunk)
  (let ((execution *display-execution*))
    (if (null execution)
        (funcall thunk)
        (progn
          (incf (display-budget-depth execution))
          (when (> (display-budget-depth execution)
                   (display-budget-max-depth execution))
            (error 'display-budget-exceeded :limit "递归深度"))
          (unwind-protect (funcall thunk)
            (decf (display-budget-depth execution)))))))

(defun %check-result-string (value)
  (let ((execution *display-execution*))
    (when (and execution (stringp value)
               (> (length value)
                  (display-budget-max-string-length execution)))
      (error 'display-budget-exceeded :limit "字符串长度")))
  value)

;;; ---------------------------------------------------------------------------
;;; Small value helpers
;;; ---------------------------------------------------------------------------

(defun proper-list-p (value)
  "True for a proper, non-circular list.  NIL is a proper list."
  (and (or (null value) (consp value))
       (handler-case (integerp (list-length value))
         (type-error () nil))))

(defun display-pure-value-p (value)
  "True for the runtime's immutable data values (not function values).

Numbers, strings, characters, symbols/keywords and proper, acyclic lists of
these values.  Document values from DE2.2 will be added to this predicate in
that slice; pure functions in DE2.1 cannot see live documents or Lisp objects."
  (labels ((walk (item seen)
             (cond
               ((or (numberp item) (stringp item) (characterp item)
                    (symbolp item))
                t)
               ((consp item)
                (if (gethash item seen)
                    nil
                    (progn
                      (setf (gethash item seen) t)
                      (and (walk (car item) seen)
                           (let ((tail (cdr item)))
                             (cond
                               ((null tail) t)
                               ((consp tail) (walk tail seen))
                               (t nil)))))))
               (t nil))))
    (walk value (make-hash-table :test #'eq))))

(defun %expect-proper-list (value what)
  (unless (proper-list-p value)
    (%error 'display-type-error (format nil "~a 需要正规列表：~s" what value)))
  value)

(defun %expect-number (value what)
  (unless (numberp value)
    (%error 'display-type-error (format nil "~a 需要数字：~s" what value)))
  value)

(defun %expect-string (value what)
  (unless (stringp value)
    (%error 'display-type-error (format nil "~a 需要字符串：~s" what value)))
  value)

(defun %name-string (name)
  (cond
    ((symbolp name) (string-downcase (symbol-name name)))
    ((stringp name) (string-downcase name))
    (t nil)))

(defun %normalize-name (name)
  (or (%name-string name)
      (%error 'display-helper-error (format nil "helper 名字不合法：~s" name))))

;;; ---------------------------------------------------------------------------
;;; Restricted format
;;; ---------------------------------------------------------------------------
;;;
;;; Allowed directives: ~A ~D ~B ~O ~X ~F ~@R ~% ~~.
;;; Allowed parameters: at most one non-negative integer width on A/D/B/O/X/F.
;;; (No comma parameters, char parameters, V/# parameters, colon modifiers or
;;; destinations.)  The control string is validated on every call, including
;;; dynamic strings.  Arguments must be pure data values; function values and
;;; live objects are rejected before Common Lisp FORMAT sees them.

(defun %validate-display-format-control (control)
  (let ((length (length control))
        (i 0))
    (loop while (< i length)
          do (let ((char (char control i)))
               (if (char/= char #\~)
                   (incf i)
                   (progn
                     (incf i)
                     (when (>= i length)
                       (%error 'display-format-error "format 控制串以 ~ 结束"))
                     (let ((start i))
                       (loop while (and (< i length)
                                        (digit-char-p (char control i)))
                             do (incf i))
                       (let ((has-params (> i start))
                             (at-p nil))
                         (when (and (< i length)
                                    (char= (char control i) #\@))
                           (setf at-p t)
                           (incf i))
                         (when (and (< i length)
                                    (char= (char control i) #\:))
                           (%error 'display-format-error
                                   (format nil "format 控制串不允许冒号修饰：~a"
                                           control)))
                         (when (>= i length)
                           (%error 'display-format-error
                                   "format 控制串在修饰符后结束"))
                         (let ((directive (char-upcase (char control i))))
                           (case directive
                             ((#\A #\D #\B #\O #\X #\F)
                              (when at-p
                                (%error 'display-format-error
                                        (format nil
                                                "format 控制串不允许 @ 修饰：~a"
                                                control))))
                             (#\R
                              (unless at-p
                                (%error 'display-format-error
                                        (format nil
                                                "format 的罗马数字只支持 ~@r：~a"
                                                control)))
                              (when has-params
                                (%error 'display-format-error
                                        (format nil "~@r 不接受参数：~a"
                                                control))))
                             ((#\% #\~)
                              (when has-params
                                (%error 'display-format-error
                                        (format nil "~a 不接受参数：~a"
                                                directive control)))
                              (when at-p
                                (%error 'display-format-error
                                        (format nil "~a 不接受 @ 修饰：~a"
                                                directive control))))
                             (otherwise
                              (%error 'display-format-error
                                      (format nil
                                              "format 控制串含不允许的指令 ~a：~a"
                                              directive control))))
                           (incf i))))))))))

(defun display-format (control &rest arguments)
  "A pure display-format call: format CONTROL with pure ARGUMENTS.

Returns a string.  Invalid directives, dynamic control strings with forbidden
directives and non-data arguments signal DISPLAY-FORMAT-ERROR."
  (unless (stringp control)
    (%error 'display-type-error (format nil "format 控制串需要字符串：~s" control)))
  (%validate-display-format-control control)
  (dolist (argument arguments)
    (unless (display-pure-value-p argument)
      (%error 'display-format-error
              (format nil "format 参数不是纯数据值：~s" argument))))
  (let ((result
          (handler-case (apply #'format nil control arguments)
            (error (condition)
              (%error 'display-format-error
                      (format nil "format 失败：~a" condition))))))
    (%check-result-string result)))

;;; ---------------------------------------------------------------------------
;;; Runtime objects and environments
;;; ---------------------------------------------------------------------------

(defvar *display-builtins* (make-hash-table :test #'equal))
(defvar *display-helpers* (make-hash-table :test #'equal))
(defvar *display-slots* (make-hash-table :test #'equal))

(defparameter *display-special-forms*
  '("lambda" "let" "let*" "if" "cond" "case" "and" "or" "quote"
    "function" "progn"))

(defstruct display-builtin
  name
  function)

(defstruct display-lambda
  parameter-spec
  body
  environment
  name)

(defstruct display-helper
  name
  owner
  contract-version
  function)

(defstruct (display-environment
             (:constructor %make-display-environment))
  (variables nil)
  (parent nil)
  (helpers (make-hash-table :test #'equal))
  (context nil))

(defstruct display-parameter-spec
  required
  optional
  rest)

(defun %lambda-list-keyword (symbol)
  (and (symbolp symbol)
       (let ((name (string-downcase (symbol-name symbol))))
         (cond
           ((string= name "&optional") :optional)
           ((string= name "&rest") :rest)
           ((member name '("&key" "&allow-other-keys" "&aux") :test #'string=)
            :unsupported)
           ((and (plusp (length name)) (char= (char name 0) #\&))
            :unsupported)
           (t nil)))))

(defun %parse-lambda-list (parameters)
  (unless (proper-list-p parameters)
    (%error 'display-syntax-error
            (format nil "lambda 参数表必须是正规列表：~s" parameters)))
  (let ((required '())
        (optional '())
        (rest-variable nil)
        (mode :required)
        (saw-optional nil)
        (saw-rest nil))
    (dolist (item parameters)
      (let ((keyword (%lambda-list-keyword item)))
        (cond
          ((eq keyword :unsupported)
           (%error 'display-syntax-error
                   (format nil "lambda 参数表只支持必选、&optional、&rest：~s"
                           parameters)))
          ((eq keyword :optional)
           (when (or saw-optional saw-rest)
             (%error 'display-syntax-error
                     (format nil "lambda 的 &optional 位置不合法：~s" parameters)))
           (setf saw-optional t mode :optional))
          ((eq keyword :rest)
           (when saw-rest
             (%error 'display-syntax-error
                     (format nil "lambda 的 &rest 重复：~s" parameters)))
           (setf saw-rest t mode :rest))
          ((member mode '(:required :optional :rest) :test #'eq)
           (ecase mode
             (:required
              (unless (symbolp item)
                (%error 'display-syntax-error
                        (format nil "lambda 必选参数必须是符号：~s" item)))
              (push item required))
             (:optional
              (let* ((parts (cond ((symbolp item) (list item nil nil))
                                  ((proper-list-p item) item)
                                  (t
                                   (%error 'display-syntax-error
                                           (format nil "lambda 可选参数不合法：~s"
                                                   item)))))
                     (variable (first parts))
                     (init (second parts))
                     (supplied (third parts)))
                (unless (and (symbolp variable)
                             (<= (length parts) 3)
                             (or (null supplied) (symbolp supplied)))
                  (%error 'display-syntax-error
                          (format nil "lambda 可选参数不合法：~s" item)))
                (push (list variable (or init nil) supplied) optional)))
             (:rest
              (unless (symbolp item)
                (%error 'display-syntax-error
                        (format nil "lambda &rest 参数必须是符号：~s" item)))
              (setf rest-variable item mode :after-rest))))
          ((eq mode :after-rest)
           (%error 'display-syntax-error
                   (format nil "lambda &rest 之后不能有参数：~s" parameters))))))
    (when (and saw-rest (null rest-variable))
      (%error 'display-syntax-error "lambda 的 &rest 后缺少变量"))
    (make-display-parameter-spec
     :required (nreverse required)
     :optional (nreverse optional)
     :rest rest-variable)))

(defun %make-lambda (parameters body environment &optional name)
  (unless (proper-list-p body)
    (%error 'display-syntax-error
            (format nil "lambda 体必须是正规列表：~s" body)))
  (make-display-lambda
   :parameter-spec (%parse-lambda-list parameters)
   :body body
   :environment environment
   :name name))

(defun %child-environment (parent variables)
  (%make-display-environment
   :variables variables
   :parent parent
   :helpers (display-environment-helpers parent)
   :context (display-environment-context parent)))

(defun %lookup-variable (name environment)
  (block lookup
    (loop for current = environment then (display-environment-parent current)
          while current
          do (let ((binding (assoc name (display-environment-variables current)
                                   :test #'eq)))
               (when binding
                 (return-from lookup (values (cdr binding) t)))))
    (values nil nil)))

(defun %callable-p (value)
  (or (display-builtin-p value)
      (display-lambda-p value)
      (display-helper-p value)))

(defun %ensure-callable (value what)
  (unless (%callable-p value)
    (%error 'display-type-error
            (format nil "~a 需要一个纯函数值：~s" what value)))
  value)

(defun %normalize-helper-name (name)
  (or (%name-string name)
      (%error 'display-helper-error
              (format nil "helper 名字不合法：~s" name))))

(defun %reserved-helper-name-p (name)
  (let ((normalized (%normalize-helper-name name)))
    (or (member normalized *display-special-forms* :test #'string=)
        (member normalized '("t" "nil" "otherwise") :test #'string=)
        (nth-value 1 (gethash normalized *display-builtins*))
        (nth-value 1 (gethash normalized *display-helpers*)))))

(defun %named-callable (name environment)
  (let* ((normalized (%normalize-helper-name name))
         (builtin (gethash normalized *display-builtins*))
         (helper (gethash normalized *display-helpers*))
         (local (gethash normalized (display-environment-helpers environment))))
    (cond
      (builtin builtin)
      (helper helper)
      (local local)
      (t nil))))

(defun %resolve-callable-symbol (symbol environment)
  (multiple-value-bind (value bound) (%lookup-variable symbol environment)
    (cond
      (bound (%ensure-callable value (format nil "函数位置 ~s" symbol)))
      (t
       (let ((callable (%named-callable symbol environment)))
         (if callable
             callable
             (error 'display-unknown-function :name symbol)))))))

(defun %resolve-callable-form (head environment)
  (cond
    ((symbolp head)
     (%resolve-callable-symbol head environment))
    ((and (consp head)
          (symbolp (first head))
          (let ((name (%name-string (first head))))
            (and name (or (string= name "lambda") (string= name "function")))))
     (%eval-form head environment))
    (t
     (%error 'display-syntax-error
             (format nil "函数位置只能是符号、lambda 或 function：~s" head)))))

(defun %bind-lambda-parameters (spec arguments parent)
  (let* ((required (display-parameter-spec-required spec))
         (optional (display-parameter-spec-optional spec))
         (rest-variable (display-parameter-spec-rest spec))
         (arguments (coerce arguments 'list))
         (required-count (length required))
         (current parent))
    (when (< (length arguments) required-count)
      (%error 'display-error "lambda 调用缺少必选参数"))
    (let ((bindings (loop for variable in required
                          for value in arguments
                          collect (cons variable value))))
      (when bindings
        (setf current (%child-environment parent bindings))))
    (let ((remaining (nthcdr required-count arguments)))
      (dolist (item optional)
        (destructuring-bind (variable init supplied-variable) item
          (let* ((supplied (consp remaining))
                 (value (if supplied
                            (pop remaining)
                            (%eval-form init current)))
                 (bindings (list (cons variable value))))
            (when supplied-variable
              (push (cons supplied-variable (if supplied t nil)) bindings))
            (setf current (%child-environment current bindings)))))
      (if rest-variable
          (progn
            (when remaining
              (setf current
                    (%child-environment
                     current (list (cons rest-variable remaining))))))
          (when remaining
            (%error 'display-error "lambda 调用参数过多")))
      current)))

(defun %invoke-callable (callable arguments)
  (let ((callable (%ensure-callable callable "调用"))
        (arguments (%expect-proper-list arguments "调用参数")))
    (%charge-steps 1)
    (%with-depth
      (lambda ()
        (cond
          ((display-builtin-p callable)
           (handler-case (apply (display-builtin-function callable) arguments)
             (display-error (condition) (error condition))
             (error (condition)
               (%error 'display-error
                       (format nil "内建函数 ~a 失败：~a"
                               (display-builtin-name callable) condition)))))
          ((display-helper-p callable)
           (handler-case (apply (display-helper-function callable) arguments)
             (display-error (condition) (error condition))
             (error (condition)
               (%error 'display-error
                       (format nil "系统纯 helper ~a 失败：~a"
                               (display-helper-name callable) condition)))))
          ((display-lambda-p callable)
           (let ((call-environment
                   (%bind-lambda-parameters
                    (display-lambda-parameter-spec callable)
                    arguments
                    (display-lambda-environment callable))))
             (%eval-sequence (display-lambda-body callable) call-environment)))
          (t (%error 'display-type-error "不是可调用的纯函数值")))))))

(defun %eval-sequence (forms environment)
  (let ((result nil))
    (dolist (form forms result)
      (setf result (%eval-form form environment)))))

(defun %truthy-p (value)
  (not (null value)))

(defun %special-form-p (symbol)
  (and (symbolp symbol)
       (member (%name-string symbol) *display-special-forms* :test #'string=)))

(defun %eval-let (form environment sequential-p)
  (unless (proper-list-p (cdr form))
    (%error 'display-syntax-error (format nil "let 形式不合法：~s" form)))
  (let* ((bindings (second form))
         (body (cddr form)))
    (unless (proper-list-p bindings)
      (%error 'display-syntax-error
              (format nil "let 绑定必须是正规列表：~s" bindings)))
    (if sequential-p
        (let ((current environment))
          (dolist (binding bindings)
            (let* ((variable (if (symbolp binding)
                                 binding
                                 (and (proper-list-p binding)
                                      (first binding))))
                   (init-form (if (symbolp binding)
                                  nil
                                  (and (proper-list-p binding)
                                       (second binding)))))
              (when (and (consp binding)
                         (or (not (proper-list-p binding))
                             (> (length binding) 2)))
                (%error 'display-syntax-error
                        (format nil "let 绑定不合法：~s" binding)))
              (unless (symbolp variable)
                (%error 'display-syntax-error
                        (format nil "let 绑定变量不合法：~s" binding)))
              (setf current
                    (%child-environment
                     current
                     (list (cons variable
                                 (%eval-form init-form current)))))))
          (%eval-sequence body current))
        (let ((values
                (loop for binding in bindings
                      for variable = (if (symbolp binding)
                                         binding
                                         (and (proper-list-p binding)
                                              (first binding)))
                      for init-form = (if (symbolp binding)
                                          nil
                                          (and (proper-list-p binding)
                                               (second binding)))
                      do (when (and (consp binding)
                                    (or (not (proper-list-p binding))
                                        (> (length binding) 2)))
                           (%error 'display-syntax-error
                                   (format nil "let 绑定不合法：~s" binding)))
                         (unless (symbolp variable)
                           (%error 'display-syntax-error
                                   (format nil "let 绑定变量不合法：~s" binding)))
                      collect (cons variable
                                    (%eval-form init-form environment)))))
          (%eval-sequence body
                          (if values
                              (%child-environment environment values)
                              environment))))))

(defun %eval-cond (clauses environment)
  (dolist (clause clauses nil)
    (unless (and (proper-list-p clause) (plusp (length clause)))
      (%error 'display-syntax-error
              (format nil "cond 子句不合法：~s" clause)))
    (let ((test (first clause)))
      (cond
        ((or (and (symbolp test)
                  (let ((name (%name-string test)))
                    (or (string= name "otherwise") (string= name "t")))))
         (return (%eval-sequence (rest clause) environment)))
        (t
         (let ((value (%eval-form test environment)))
           (when (%truthy-p value)
             (return (if (rest clause)
                         (%eval-sequence (rest clause) environment)
                         value)))))))))

(defun %eval-case (form environment)
  (unless (proper-list-p (cdr form))
    (%error 'display-syntax-error (format nil "case 形式不合法：~s" form)))
  (let ((key (%eval-form (second form) environment))
        (clauses (cddr form)))
    (dolist (clause clauses nil)
      (unless (and (proper-list-p clause) (plusp (length clause)))
        (%error 'display-syntax-error
                (format nil "case 子句不合法：~s" clause)))
      (let* ((keys (first clause))
             (body (rest clause))
             (default (and (symbolp keys)
                           (let ((name (%name-string keys)))
                             (or (string= name "otherwise")
                                 (string= name "t"))))))
        (when (or default
                  (if (consp keys)
                      (some (lambda (key-designator)
                              (eql key-designator key))
                            keys)
                      (eql keys key)))
          (return (%eval-sequence body environment)))))))

(defun %eval-form (form environment)
  (%charge-steps 1)
  (cond
    ((or (numberp form) (stringp form) (characterp form)
         (keywordp form) (eq form t) (eq form nil))
     form)
    ((symbolp form)
     (multiple-value-bind (value bound) (%lookup-variable form environment)
       (if bound
           value
           (%error 'display-error
                   (format nil "未绑定的变量：~s" form)))))
    ((consp form)
     (let ((head (first form))
           (arguments (rest form)))
       (unless (proper-list-p arguments)
         (%error 'display-syntax-error
                 (format nil "调用参数表不合法：~s" form)))
       (cond
         ((and (symbolp head) (%special-form-p head))
          (let ((name (%name-string head)))
            (cond
              ((string= name "quote")
               (unless (= (length arguments) 1)
                 (%error 'display-syntax-error "quote 只接受一个参数"))
               (first arguments))
              ((string= name "lambda")
               (unless arguments
                 (%error 'display-syntax-error "lambda 缺少参数表"))
               (%make-lambda (first arguments) (rest arguments)
                             environment))
              ((string= name "function")
               (unless (= (length arguments) 1)
                 (%error 'display-syntax-error "function 只接受一个参数"))
               (let ((designator (first arguments)))
                 (cond
                   ((and (consp designator)
                         (symbolp (first designator))
                         (string= (%name-string (first designator)) "lambda"))
                    (%make-lambda (second designator) (cddr designator)
                                  environment))
                   ((symbolp designator)
                    (%resolve-callable-symbol designator environment))
                   (t
                    (%error 'display-syntax-error
                            (format nil "function 参数不合法：~s" designator))))))
              ((string= name "progn")
               (%eval-sequence arguments environment))
              ((string= name "if")
               (unless (or (= (length arguments) 2)
                           (= (length arguments) 3))
                 (%error 'display-syntax-error "if 需要两或三个参数"))
               (if (%truthy-p (%eval-form (first arguments) environment))
                   (%eval-form (second arguments) environment)
                   (and (third arguments)
                        (%eval-form (third arguments) environment))))
              ((string= name "and")
               (let ((result t))
                 (dolist (argument arguments result)
                   (setf result (%eval-form argument environment))
                   (unless (%truthy-p result)
                     (return nil)))))
              ((string= name "or")
               (loop for argument in arguments
                     for value = (%eval-form argument environment)
                     when (%truthy-p value)
                       do (return-from %eval-form value)
                     finally (return nil)))
              ((string= name "let")
               (%eval-let form environment nil))
              ((string= name "let*")
               (%eval-let form environment t))
              ((string= name "cond")
               (%eval-cond arguments environment))
              ((string= name "case")
               (%eval-case form environment))
              (t
               (%error 'display-syntax-error
                       (format nil "未实现的特殊形式：~s" head))))))
         (t
          (let ((callable (%resolve-callable-form head environment))
                (values (loop for argument in arguments
                              collect (%eval-form argument environment))))
            (%invoke-callable callable values))))))
    (t
     (%error 'display-syntax-error
             (format nil "不能求值的纯函数形式：~s" form)))))

;;; ---------------------------------------------------------------------------
;;; Builtins
;;; ---------------------------------------------------------------------------

(defun %defbuiltin (name function)
  (setf (gethash (%normalize-name name) *display-builtins*)
        (make-display-builtin :name name :function function)))

(defun %builtin-add (&rest numbers)
  (dolist (number numbers) (%expect-number number "+"))
  (apply #'+ numbers))

(defun %builtin-subtract (&rest numbers)
  (dolist (number numbers) (%expect-number number "-"))
  (apply #'- numbers))

(defun %builtin-multiply (&rest numbers)
  (dolist (number numbers) (%expect-number number "*"))
  (apply #'* numbers))

(defun %builtin-divide (&rest numbers)
  (dolist (number numbers) (%expect-number number "/"))
  (apply #'/ numbers))

(defun %builtin-floor (number &optional divisor)
  (%expect-number number "floor")
  (cond
    (divisor
     (%expect-number divisor "floor")
     (floor number divisor))
    (t (floor number))))

(defun %builtin-mod (number divisor)
  (%expect-number number "mod")
  (%expect-number divisor "mod")
  (mod number divisor))

(defun %check-numeric-chain (numbers operator)
  (dolist (number numbers) (%expect-number number (format nil "~a" operator))))

(defun %builtin-numeric-= (&rest numbers)
  (%check-numeric-chain numbers "=")
  (apply #'= numbers))

(defun %builtin-numeric-< (&rest numbers)
  (%check-numeric-chain numbers "<")
  (apply #'< numbers))

(defun %builtin-numeric-> (&rest numbers)
  (%check-numeric-chain numbers ">")
  (apply #'> numbers))

(defun %builtin-numeric-<= (&rest numbers)
  (%check-numeric-chain numbers "<=")
  (apply #'<= numbers))

(defun %builtin-numeric->= (&rest numbers)
  (%check-numeric-chain numbers ">=")
  (apply #'>= numbers))

(defun %builtin-null (value) (null value))
(defun %builtin-stringp (value) (stringp value))
(defun %builtin-numberp (value) (numberp value))
(defun %builtin-integerp (value) (integerp value))
(defun %builtin-listp (value) (proper-list-p value))
(defun %builtin-equal (first second) (equal first second))
(defun %builtin-eql (first second) (eql first second))
(defun %builtin-not (value) (not value))

(defun %builtin-concatenate (result-type &rest strings)
  (unless (and (symbolp result-type)
               (string-equal "STRING" (symbol-name result-type)))
    (%error 'display-type-error
            (format nil "concatenate 首参只支持 'string：~s" result-type)))
  (dolist (string strings) (%expect-string string "concatenate"))
  (%charge-steps (length strings))
  (apply #'concatenate 'string strings))

(defun %builtin-subseq (sequence start &optional end)
  (unless (or (stringp sequence) (proper-list-p sequence))
    (%error 'display-type-error
            (format nil "subseq 需要字符串或正规列表：~s" sequence)))
  (unless (and (integerp start) (not (minusp start)))
    (%error 'display-type-error (format nil "subseq 起点不合法：~s" start)))
  (unless (or (null end) (and (integerp end) (not (minusp end))))
    (%error 'display-type-error (format nil "subseq 终点不合法：~s" end)))
  (%charge-steps 1)
  (if end (subseq sequence start end) (subseq sequence start)))

(defun %builtin-string-length (string)
  (%expect-string string "string-length")
  (%charge-steps 1)
  (length string))

(defun %builtin-string-upcase (string)
  (%expect-string string "string-upcase")
  (%charge-steps 1)
  (string-upcase string))

(defun %builtin-string-downcase (string)
  (%expect-string string "string-downcase")
  (%charge-steps 1)
  (string-downcase string))

(defun %builtin-string-trim (bag string)
  (%expect-string string "string-trim")
  (unless (or (stringp bag) (proper-list-p bag))
    (%error 'display-type-error
            (format nil "string-trim 的 bag 需要字符串或字符列表：~s" bag)))
  (when (proper-list-p bag)
    (dolist (char bag)
      (unless (characterp char)
        (%error 'display-type-error
                (format nil "string-trim 的 bag 含非字符：~s" bag)))))
  (%charge-steps 1)
  (string-trim bag string))

(defun %builtin-list (&rest items) items)

(defun %builtin-cons (item list)
  (unless (proper-list-p list)
    (%error 'display-type-error
            (format nil "cons 的 cdr 需要正规列表：~s" list)))
  (cons item list))

(defun %builtin-first (list)
  (%expect-proper-list list "first")
  (first list))

(defun %builtin-rest (list)
  (%expect-proper-list list "rest")
  (rest list))

(defun %builtin-nth (index list)
  (unless (and (integerp index) (not (minusp index)))
    (%error 'display-type-error (format nil "nth 下标不合法：~s" index)))
  (%expect-proper-list list "nth")
  (%charge-steps 1)
  (nth index list))

(defun %builtin-length (value)
  (cond
    ((stringp value) (%charge-steps 1) (length value))
    ((proper-list-p value) (%charge-steps (length value)) (length value))
    (t (%error 'display-type-error
               (format nil "length 需要字符串或正规列表：~s" value)))))

(defun %builtin-append (&rest lists)
  (dolist (list lists) (%expect-proper-list list "append"))
  (%charge-steps (length lists))
  (apply #'append lists))

(defun %builtin-reverse (value)
  (%charge-steps 1)
  (cond
    ((stringp value) (reverse value))
    ((proper-list-p value) (reverse value))
    (t (%error 'display-type-error
               (format nil "reverse 需要字符串或正规列表：~s" value)))))

(defun %builtin-mapcar (function &rest lists)
  (%ensure-callable function "mapcar")
  (dolist (list lists) (%expect-proper-list list "mapcar"))
  (unless lists
    (%error 'display-error "mapcar 至少需要一个列表"))
  (%charge-steps (reduce #'+ lists :key #'length))
  (let ((results '()))
    (loop while (every #'consp lists)
          do (push (%invoke-callable function (mapcar #'car lists))
                   results)
             (setf lists (mapcar #'cdr lists)))
    (nreverse results)))

(defun %builtin-remove-if (predicate list)
  (%ensure-callable predicate "remove-if")
  (%expect-proper-list list "remove-if")
  (%charge-steps (length list))
  (loop for item in list
        unless (%truthy-p (%invoke-callable predicate (list item)))
          collect item))

(defun %builtin-find-if (predicate list)
  (%ensure-callable predicate "find-if")
  (%expect-proper-list list "find-if")
  (%charge-steps (length list))
  (loop for item in list
        when (%truthy-p (%invoke-callable predicate (list item)))
          return item
        finally (return nil)))

(defun %builtin-every (predicate list)
  (%ensure-callable predicate "every")
  (%expect-proper-list list "every")
  (%charge-steps (length list))
  (every (lambda (item)
           (%truthy-p (%invoke-callable predicate (list item))))
         list))

(defun %builtin-some (predicate list)
  (%ensure-callable predicate "some")
  (%expect-proper-list list "some")
  (%charge-steps (length list))
  (some (lambda (item)
          (%truthy-p (%invoke-callable predicate (list item))))
        list))

(defun %builtin-reduce (function list &optional (initial nil initial-p))
  (%ensure-callable function "reduce")
  (%expect-proper-list list "reduce")
  (%charge-steps (length list))
  (if (null list)
      (if initial-p initial
          (%error 'display-error "reduce 空列表需要初始值"))
      (let ((accumulator (if initial-p initial (first list)))
            (remaining (if initial-p list (rest list))))
        (dolist (item remaining accumulator)
          (setf accumulator
                (%invoke-callable function (list accumulator item)))))))

(defun %builtin-getf (plist indicator &optional (default nil))
  (if (display-snapshot-p plist)
      (getf (display-snapshot-plist plist) indicator default)
      (progn
        (%expect-proper-list plist "getf")
        (when (oddp (length plist))
          (%error 'display-error (format nil "getf 的 plist 长度必须为偶数：~s" plist)))
        (getf plist indicator default))))

(defun %builtin-funcall (function &rest arguments)
  (%ensure-callable function "funcall")
  (%invoke-callable function arguments))

(defun %builtin-apply (function &rest arguments)
  (%ensure-callable function "apply")
  (unless arguments
    (%error 'display-error "apply 缺少最后的参数列表"))
  (let ((last-list (car (last arguments))))
    (%expect-proper-list last-list "apply")
    (%invoke-callable function
                      (append (butlast arguments) last-list))))

(defun %builtin-format (control &rest arguments)
  (apply #'display-format control arguments))

(%defbuiltin "+" #'%builtin-add)
(%defbuiltin "-" #'%builtin-subtract)
(%defbuiltin "*" #'%builtin-multiply)
(%defbuiltin "/" #'%builtin-divide)
(%defbuiltin "floor" #'%builtin-floor)
(%defbuiltin "mod" #'%builtin-mod)
(%defbuiltin "=" #'%builtin-numeric-=)
(%defbuiltin "<" #'%builtin-numeric-<)
(%defbuiltin ">" #'%builtin-numeric->)
(%defbuiltin "<=" #'%builtin-numeric-<=)
(%defbuiltin ">=" #'%builtin-numeric->=)
(%defbuiltin "null" #'%builtin-null)
(%defbuiltin "stringp" #'%builtin-stringp)
(%defbuiltin "numberp" #'%builtin-numberp)
(%defbuiltin "integerp" #'%builtin-integerp)
(%defbuiltin "listp" #'%builtin-listp)
(%defbuiltin "equal" #'%builtin-equal)
(%defbuiltin "eql" #'%builtin-eql)
(%defbuiltin "not" #'%builtin-not)
(%defbuiltin "concatenate" #'%builtin-concatenate)
(%defbuiltin "subseq" #'%builtin-subseq)
(%defbuiltin "string-length" #'%builtin-string-length)
(%defbuiltin "string-upcase" #'%builtin-string-upcase)
(%defbuiltin "string-downcase" #'%builtin-string-downcase)
(%defbuiltin "string-trim" #'%builtin-string-trim)
(%defbuiltin "list" #'%builtin-list)
(%defbuiltin "cons" #'%builtin-cons)
(%defbuiltin "first" #'%builtin-first)
(%defbuiltin "rest" #'%builtin-rest)
(%defbuiltin "nth" #'%builtin-nth)
(%defbuiltin "length" #'%builtin-length)
(%defbuiltin "append" #'%builtin-append)
(%defbuiltin "reverse" #'%builtin-reverse)
(%defbuiltin "mapcar" #'%builtin-mapcar)
(%defbuiltin "remove-if" #'%builtin-remove-if)
(%defbuiltin "find-if" #'%builtin-find-if)
(%defbuiltin "every" #'%builtin-every)
(%defbuiltin "some" #'%builtin-some)
(%defbuiltin "reduce" #'%builtin-reduce)
(%defbuiltin "getf" #'%builtin-getf)
(%defbuiltin "funcall" #'%builtin-funcall)
(%defbuiltin "apply" #'%builtin-apply)
(%defbuiltin "format" #'%builtin-format)

;;; ---------------------------------------------------------------------------
;;; Public environment / execution API
;;; ---------------------------------------------------------------------------

(defun make-display-environment (&key helpers context)
  "Create a document-local function environment.

HELPERS is a list of (NAME LAMBDA-FORM) definitions.  Names are compared
case-insensitively by symbol/string name; they cannot shadow a builtin, special
form, T/NIL/OTHERWISE, or a registered system helper.  Definitions are local to
this environment and should be passed as opaque immutable values."
  (let ((environment
          (%make-display-environment
           :helpers (make-hash-table :test #'equal)
           :context context)))
    (unless (proper-list-p helpers)
      (%error 'display-helper-error
              (format nil "helpers 必须是 (name lambda-form) 的列表：~s" helpers)))
    (dolist (definition helpers)
      (unless (and (proper-list-p definition)
                   (= (length definition) 2))
        (%error 'display-helper-error
                (format nil "helper 定义必须是 (name lambda-form)：~s"
                        definition)))
      (let* ((name (first definition))
             (form (second definition))
             (normalized (%normalize-helper-name name)))
        (when (%reserved-helper-name-p name)
          (%error 'display-helper-error
                  (format nil "helper 不能覆盖内置/系统名字：~s" name)))
        (when (nth-value 1 (gethash normalized
                                   (display-environment-helpers environment)))
          (%error 'display-helper-error
                  (format nil "helper 重复：~a" name)))
        (unless (and (proper-list-p form)
                     (symbolp (first form))
                     (string= (%name-string (first form)) "lambda"))
          (%error 'display-helper-error
                  (format nil "helper 必须是 lambda：~s" definition)))
        (let ((function (%make-lambda (second form) (cddr form)
                                      environment name)))
          (setf (gethash normalized
                         (display-environment-helpers environment))
                function))))
    environment))

(defun %prepare-execution (budget)
  (if budget
      (progn
        (unless (display-budget-p budget)
          (%error 'display-type-error
                  (format nil "预算必须是 display-budget：~s" budget)))
        (%fresh-budget budget))
      (make-display-budget)))

(defun display-eval (form &key environment budget)
  "Evaluate FORM in the restricted pure display language."
  (let ((environment (or environment (make-display-environment)))
        (execution (%prepare-execution budget)))
    (let ((*display-execution* execution))
      (%check-result-string (%eval-form form environment)))))

(defun display-call-form (form arguments &key environment budget)
  "Evaluate FORM to a pure callable in ENVIRONMENT, then call it with ARGUMENTS.

FORM is a lambda form, a (function NAME) form, or a symbol naming a registered
helper/builtin.  It is evaluated in the same restricted language as
DISPLAY-EVAL; this is the entry point for stored page functions."
  (let* ((environment (or environment (make-display-environment)))
         (execution (%prepare-execution budget))
         (arguments (%expect-proper-list arguments "display-call-form 参数")))
    (let ((*display-execution* execution))
      (let ((callable
              (cond
                ((symbolp form)
                 (%resolve-callable-symbol form environment))
                ((and (consp form)
                      (symbolp (first form))
                      (let ((name (%name-string (first form))))
                        (and name
                             (or (string= name "lambda")
                                 (string= name "function")))))
                 (%eval-form form environment))
                (t
                 (%eval-form form environment)))))
        (unless (%callable-p callable)
          (%error 'display-type-error
                  (format nil "页面展示函数不是可调用纯函数：~s" form)))
        (%check-result-string (%invoke-callable callable arguments))))))

(defun display-call (function arguments &key environment budget)
  "Call the pure function FUNCTION with the already-evaluated ARGUMENTS list."
  (let* ((environment (or environment (make-display-environment)))
         (execution (%prepare-execution budget))
         (arguments (%expect-proper-list arguments "display-call 参数"))
         (callable
           (if (symbolp function)
               (%resolve-callable-symbol function environment)
               (%ensure-callable function "display-call"))))
    (let ((*display-execution* execution))
      (%check-result-string (%invoke-callable callable arguments)))))

;;; ---------------------------------------------------------------------------
;;; System pure helper registry
;;; ---------------------------------------------------------------------------

(defun register-display-helper (name function
                                &key (owner :eikonal.display)
                                  (contract-version 1))
  "Register a trusted pure helper FUNCTION under NAME.

System helpers are host-supplied Lisp functions called only through the pure
runtime.  They must not expose or call arbitrary Lisp functions to document
code.  NAME cannot collide with builtins, special forms, T/NIL/OTHERWISE or
another system helper."
  (let ((normalized (%normalize-helper-name name)))
    (when (%reserved-helper-name-p name)
      (%error 'display-helper-error
              (format nil "helper 注册名冲突：~s" name)))
    (unless (or (functionp function)
                (and (symbolp function) (fboundp function)))
      (%error 'display-helper-error
              (format nil "helper 必须是函数或函数名：~s" function)))
    (unless (and (integerp contract-version) (plusp contract-version))
      (%error 'display-helper-error
              (format nil "helper 契约版本必须是正整数：~s" contract-version)))
    (let ((helper (make-display-helper
                   :name name
                   :owner owner
                   :contract-version contract-version
                   :function (if (symbolp function)
                                 (symbol-function function)
                                 function))))
      (setf (gethash normalized *display-helpers*) helper)
      helper)))

(defun find-display-helper (name)
  (let ((normalized (%name-string name)))
    (and normalized (gethash normalized *display-helpers*))))

(defun unregister-display-helper (name)
  (let ((normalized (%name-string name)))
    (and normalized (remhash normalized *display-helpers*))))

;;; ---------------------------------------------------------------------------
;;; Slot descriptor registry
;;; ---------------------------------------------------------------------------

(defstruct display-slot-field
  name
  type
  revision)

(defstruct display-slot
  name
  owner
  contract-version
  context-schema
  output-type
  default
  input-revisions
  cache-dependencies)

(defun %valid-slot-field-p (field)
  (and (display-slot-field-p field)
       (symbolp (display-slot-field-name field))
       (symbolp (display-slot-field-type field))
       (symbolp (display-slot-field-revision field))))

(defun register-display-slot (name
                              &key (owner :eikonal.display)
                                (contract-version 1)
                                context-schema
                                output-type
                                default
                                input-revisions
                                cache-dependencies)
  "Register a display slot descriptor under symbol NAME.

CONTEXT-SCHEMA is a list of DISPLAY-SLOT-FIELD descriptors.  OUTPUT-TYPE is
one of :STRING, :INLINE, :BLOCKS, :BOOLEAN or :NUMBER.  INPUT-REVISIONS and
CACHE-DEPENDENCIES are lists describing the revision inputs of the slot.  The
descriptor's default implementation is stored but not evaluated here; the
style/consumer integration will call it through the pure runtime."
  (unless (symbolp name)
    (%error 'display-slot-error
            (format nil "槽名必须是符号：~s" name)))
  (let ((normalized (%normalize-name name)))
    (when (gethash normalized *display-slots*)
      (%error 'display-slot-error
              (format nil "槽已经登记（同名校不能覆盖）：~s" name)))
    (unless (member output-type
                    '(:string :inline :generated-inline :blocks :boolean :number))
      (%error 'display-slot-error
              (format nil "槽输出类型不支持：~s" output-type)))
    (unless (and (integerp contract-version) (plusp contract-version))
      (%error 'display-slot-error
              (format nil "槽契约版本必须是正整数：~s" contract-version)))
    (unless (or (null context-schema) (proper-list-p context-schema))
      (%error 'display-slot-error
              (format nil "槽上下文 schema 必须是列表：~s" context-schema)))
    (dolist (field context-schema)
      (unless (%valid-slot-field-p field)
        (%error 'display-slot-error
                (format nil "槽上下文 schema 字段不合法：~s" field))))
    (unless (or (null input-revisions) (proper-list-p input-revisions))
      (%error 'display-slot-error
              (format nil "槽 input-revisions 必须是列表：~s" input-revisions)))
    (unless (or (null cache-dependencies)
                (proper-list-p cache-dependencies))
      (%error 'display-slot-error
              (format nil "槽 cache-dependencies 必须是列表：~s"
                      cache-dependencies)))
    (let ((slot (make-display-slot
                 :name name
                 :owner owner
                 :contract-version contract-version
                 :context-schema context-schema
                 :output-type output-type
                 :default default
                 :input-revisions input-revisions
                 :cache-dependencies cache-dependencies)))
      (setf (gethash normalized *display-slots*) slot)
      slot)))

(defun find-display-slot (name)
  (let ((normalized (%name-string name)))
    (and normalized (gethash normalized *display-slots*))))

(defun unregister-display-slot (name)
  (let ((normalized (%name-string name)))
    (and normalized (remhash normalized *display-slots*))))

(defun list-display-slots ()
  (let ((slots '()))
    (maphash (lambda (name slot)
               (declare (ignore name))
               (push slot slots))
             *display-slots*)
    (sort slots #'string<
          :key (lambda (slot) (%normalize-name (display-slot-name slot))))))

;;; ---------------------------------------------------------------------------
;;; DE2.2: document values, pure constructors and output validation
;;; ---------------------------------------------------------------------------

(defun %charge-nodes (count)
  (let ((execution *display-execution*))
    (when execution
      (incf (display-budget-nodes execution) count)
      (when (> (display-budget-nodes execution)
               (display-budget-max-nodes execution))
        (error 'display-budget-exceeded :limit "节点数")))))

;;; Displayable block kinds and pure object constructors ----------------------

(defstruct display-block-kind
  name
  owner
  contract-version)

(defvar *display-block-kinds* (make-hash-table :test #'equal))

(defun register-display-block-kind (name
                                    &key (owner :eikonal.display)
                                      (contract-version 1))
  "Register a block kind constructible by the pure display constructor API."
  (unless (symbolp name)
    (%error 'display-helper-error
            (format nil "块 kind 必须是符号：~s" name)))
  (let ((normalized (%normalize-name name)))
    (when (gethash normalized *display-block-kinds*)
      (%error 'display-helper-error
              (format nil "块 kind 已经登记：~s" name)))
    (unless (and (integerp contract-version) (plusp contract-version))
      (%error 'display-helper-error
              (format nil "块 kind 契约版本必须是正整数：~s" contract-version)))
    (let ((descriptor (make-display-block-kind
                       :name name
                       :owner owner
                       :contract-version contract-version)))
      (setf (gethash normalized *display-block-kinds*) descriptor)
      descriptor)))

(defun find-display-block-kind (name)
  (let ((normalized (%name-string name)))
    (and normalized (gethash normalized *display-block-kinds*))))

(defun unregister-display-block-kind (name)
  (let ((normalized (%name-string name)))
    (and normalized (remhash normalized *display-block-kinds*))))

(defstruct display-object-constructor
  name
  owner
  contract-version
  function
  test)

(defvar *display-object-constructors* (make-hash-table :test #'equal))

(defun register-display-object-constructor (name function
                                            &key test
                                              (owner :eikonal.display)
                                              (contract-version 1))
  "Register a pure object constructor and its object-type predicate.

The constructor is also registered as a system pure helper under NAME so
document functions can call it.  MAKE-INLINE-OBJECT accepts only objects that
satisfy at least one registered constructor's TEST."
  (let ((normalized (%normalize-helper-name name)))
    (when (or (gethash normalized *display-object-constructors*)
              (find-display-helper name))
      (%error 'display-helper-error
              (format nil "对象构造器名冲突：~s" name)))
    (unless (or (functionp function)
                (and (symbolp function) (fboundp function)))
      (%error 'display-helper-error
              (format nil "对象构造器必须是函数：~s" function)))
    (unless (or (functionp test)
                (and (symbolp test) (fboundp test)))
      (%error 'display-helper-error
              (format nil "对象构造器必须提供 test 谓词：~s" test)))
    (unless (and (integerp contract-version) (plusp contract-version))
      (%error 'display-helper-error
              (format nil "对象构造器契约版本必须是正整数：~s" contract-version)))
    (register-display-helper name function
                             :owner owner :contract-version contract-version)
    (let ((constructor
            (make-display-object-constructor
             :name name
             :owner owner
             :contract-version contract-version
             :function (if (symbolp function)
                           (symbol-function function)
                           function)
             :test (if (symbolp test) (symbol-function test) test))))
      (setf (gethash normalized *display-object-constructors*) constructor)
      constructor)))

(defun find-display-object-constructor (name)
  (let ((normalized (%name-string name)))
    (and normalized (gethash normalized *display-object-constructors*))))

(defun unregister-display-object-constructor (name)
  (let ((normalized (%name-string name)))
    (when normalized
      (remhash normalized *display-object-constructors*)
      (unregister-display-helper name))))

(defun %pure-display-object-p (object)
  (and (not (or (numberp object) (stringp object) (characterp object)
                (symbolp object) (proper-list-p object)
                (%callable-p object)
                (typep object 'eikonal.document:node)
                (typep object 'eikonal.document:document)))
       (let ((found nil))
         (maphash
          (lambda (name constructor)
            (declare (ignore name))
            (unless found
              ; swallow-ok: display-object 构造器测试回落为“不是纯对象”；只影响只读显示判定
              (when (ignore-errors
                      (funcall (display-object-constructor-test constructor)
                               object))
                (setf found t))))
          *display-object-constructors*)
         found)))

;;; Attribute and node validation ---------------------------------------------

(defun %extract-display-attributes (arguments)
  (cond
    ((null arguments) nil)
    ((and (proper-list-p arguments)
          (= (length arguments) 2)
          (symbolp (first arguments))
          (string= (%name-string (first arguments)) "attributes"))
     (second arguments))
    (t
     (%error 'display-type-error
             (format nil "构造器只接受 :attributes 选项：~s" arguments)))))

(defun %canonical-text-attributes (attributes)
  (unless (or (null attributes) (proper-list-p attributes))
    (%error 'display-type-error
            (format nil "文字属性必须是正规 plist：~s" attributes)))
  (when (oddp (length attributes))
    (%error 'display-type-error
            (format nil "文字属性 plist 长度必须为偶数：~s" attributes)))
  (let ((seen '())
        (pairs '()))
    (loop for rest on attributes by #'cddr
          for key = (first rest)
          for value = (second rest)
          for name = (and (symbolp key) (%name-string key))
          do (unless name
               (%error 'display-type-error
                       (format nil "文字属性键不合法：~s" key)))
             (when (member name seen :test #'string=)
               (%error 'display-type-error
                       (format nil "文字属性键重复：~s" key)))
             (push name seen)
             (cond
               ((member name '("bold" "italic" "code" "strikethrough")
                        :test #'string=)
                (unless (member value '(t nil) :test #'eq)
                  (%error 'display-type-error
                          (format nil "文字属性 ~a 需要布尔值：~s" name value)))
                (push (list (intern (string-upcase name) :keyword) value)
                      pairs))
               ((string= name "script")
                (unless (and (symbolp value)
                             (member (%name-string value) '("super" "sub")
                                     :test #'string=))
                  (%error 'display-type-error
                          (format nil "script 只支持 :super/:sub：~s" value)))
                (push (list :script
                            (if (string= (%name-string value) "super")
                                :super :sub))
                      pairs))
               ((string= name "heading-level")
                (unless (and (integerp value) (plusp value))
                  (%error 'display-type-error
                          (format nil "heading-level 需要正整数：~s" value)))
                (push (list :heading-level value) pairs))
               (t
                (%error 'display-type-error
                        (format nil "不支持的文字属性：~s" key)))))
    (loop for pair in (nreverse pairs) append pair)))

(defun %canonical-block-attributes (attributes)
  (unless (or (null attributes) (proper-list-p attributes))
    (%error 'display-type-error
            (format nil "块属性必须是正规 plist：~s" attributes)))
  (when (oddp (length attributes))
    (%error 'display-type-error
            (format nil "块属性 plist 长度必须为偶数：~s" attributes)))
  (let ((seen '())
        (pairs '()))
    (loop for rest on attributes by #'cddr
          for key = (first rest)
          for value = (second rest)
          for name = (and (symbolp key) (%name-string key))
          do (unless name
               (%error 'display-type-error
                       (format nil "块属性键不合法：~s" key)))
             (when (member name seen :test #'string=)
               (%error 'display-type-error
                       (format nil "块属性键重复：~s" key)))
             (push name seen)
             (unless (member name '("heading-level" "level") :test #'string=)
               (%error 'display-type-error
                       (format nil "不支持的块属性：~s（目标/结构身份属性不允许）"
                               key)))
             (unless (and (integerp value) (plusp value))
               (%error 'display-type-error
                       (format nil "块属性 ~a 需要正整数：~s" name value)))
             (push (list (intern (string-upcase name) :keyword) value)
                   pairs))
    (loop for pair in (nreverse pairs) append pair)))

(defun %text-attributes-valid-p (attributes)
  (handler-case (progn (%canonical-text-attributes attributes) t)
    (display-error () nil)))

(defun %block-attributes-valid-p (attributes)
  (handler-case (progn (%canonical-block-attributes attributes) t)
    (display-error () nil)))

(defun %display-inline-node-p (node)
  (and (typep node 'eikonal.document:node)
       (or (and (typep node 'eikonal.document:text-run)
                (stringp (eikonal.document:node-text node))
                (%text-attributes-valid-p
                 (eikonal.document:node-attributes node)))
           (and (typep node 'eikonal.document:line-break)
                (%text-attributes-valid-p
                 (eikonal.document:node-attributes node)))
           (and (typep node 'eikonal.document:inline-object)
                (%pure-display-object-p
                 (eikonal.document:node-object node))
                (%text-attributes-valid-p
                 (eikonal.document:node-attributes node))))))

(defun %text-attributes-valid-with-links-p (attributes)
  "Like %TEXT-ATTRIBUTES-VALID-P, but permits one generated :link string."
  (handler-case
      (and (or (null attributes) (proper-list-p attributes))
           (evenp (length attributes))
           (let ((link (getf attributes :link :%%missing%%))
                 (rest (loop for (key value) on attributes by #'cddr
                             unless (eq key :link)
                               append (list key value))))
             (and (or (eq link :%%missing%%)
                      (null link)
                      (stringp link))
                  (progn (%canonical-text-attributes rest) t))))
    (display-error () nil)))

(defun %display-generated-inline-node-p (node)
  "Inline node allowed in :GENERATED-INLINE output (internal generated link)."
  (and (typep node 'eikonal.document:node)
       (or (and (typep node 'eikonal.document:text-run)
                (stringp (eikonal.document:node-text node))
                (%text-attributes-valid-with-links-p
                 (eikonal.document:node-attributes node)))
           (and (typep node 'eikonal.document:line-break)
                (%text-attributes-valid-with-links-p
                 (eikonal.document:node-attributes node)))
           (and (typep node 'eikonal.document:inline-object)
                (%pure-display-object-p
                 (eikonal.document:node-object node))
                (%text-attributes-valid-with-links-p
                 (eikonal.document:node-attributes node))))))

(defun %display-generated-inline-value-p (value)
  (or (stringp value)
      (%display-generated-inline-node-p value)
      (and (proper-list-p value)
           (every (lambda (item)
                    (or (stringp item)
                        (%display-generated-inline-node-p item)))
                  value))))

(defun %display-block-shape-valid-p (kind children)
  (case kind
    ((:paragraph :caption)
     (every #'%display-inline-node-p children))
    (:heading
     (every (lambda (child)
              (or (typep child 'eikonal.document:text-run)
                  (typep child 'eikonal.document:inline-object)))
            children))
    (:table-cell
     (every (lambda (child)
              (or (typep child 'eikonal.document:text-run)
                  (typep child 'eikonal.document:inline-object)))
            children))
    (:table-row
     (every (lambda (child)
              (and (typep child 'eikonal.document:block)
                   (eq (eikonal.document:node-block-kind child) :table-cell)))
            children))
    (:table
     (every (lambda (child)
              (and (typep child 'eikonal.document:block)
                   (member (eikonal.document:node-block-kind child)
                           '(:table-row :caption) :test #'eq)))
            children))
    (:list
     (every (lambda (child)
              (and (typep child 'eikonal.document:block)
                   (eq (eikonal.document:node-block-kind child) :list-item)))
            children))
    ((:list-item :quote :code)
     (every #'%display-node-p children))
    (otherwise
     (every #'%display-node-p children))))

(defun %display-block-node-p (node)
  (and (typep node 'eikonal.document:block)
       (let ((kind (eikonal.document:node-block-kind node)))
         (and (symbolp kind)
              (find-display-block-kind kind)
              (%block-attributes-valid-p
               (eikonal.document:node-attributes node))
              (let ((children (eikonal.document:node-children node)))
                (and (proper-list-p children)
                     (every #'%display-node-p children)
                     (%display-block-shape-valid-p kind children)))))))

(defun %display-node-p (node)
  (or (%display-inline-node-p node)
      (%display-block-node-p node)))

(defun %display-inline-value-p (value)
  (or (stringp value)
      (%display-inline-node-p value)
      (and (proper-list-p value)
           (every (lambda (item)
                    (or (stringp item)
                        (%display-inline-node-p item)))
                  value))))

(defun %display-blocks-value-p (value)
  (and (proper-list-p value)
       (every #'%display-block-node-p value)))

(defun display-output-valid-p (value output-type)
  "Whether VALUE satisfies the declared display slot output type.

:STRING accepts only strings.  :INLINE accepts a string, inline nodes, or a
proper list of strings/inline nodes.  :BLOCKS accepts a proper list of display
block nodes.  :BOOLEAN accepts T/NIL; :NUMBER accepts numbers.  Display nodes
must use registered block kinds and safe display attributes, and inline objects
must come from registered pure object constructors."
  (case output-type
    (:string (stringp value))
    (:inline (%display-inline-value-p value))
    (:generated-inline (%display-generated-inline-value-p value))
    (:blocks (%display-blocks-value-p value))
    (:boolean (or (eq value t) (eq value nil)))
    (:number (numberp value))
    (otherwise
     (%error 'display-slot-error
             (format nil "不支持的输出类型：~s" output-type)))))

;;; Pure node constructors -----------------------------------------------------

(defun %builtin-make-text-run (text &rest arguments)
  (%expect-string text "make-text-run")
  (let ((attributes (%canonical-text-attributes
                     (%extract-display-attributes arguments))))
    (%charge-nodes 1)
    (eikonal.document:make-text-run text :attributes attributes)))

(defun %builtin-make-line-break (&rest arguments)
  (let ((attributes (%canonical-text-attributes
                     (%extract-display-attributes arguments))))
    (%charge-nodes 1)
    (eikonal.document:make-line-break :attributes attributes)))

(defun %builtin-make-block (kind children &rest arguments)
  (unless (and (symbolp kind) (find-display-block-kind kind))
    (%error 'display-type-error
            (format nil "make-block 的 kind 未登记：~s" kind)))
  (%expect-proper-list children "make-block children")
  (dolist (child children)
    (unless (%display-node-p child)
      (%error 'display-type-error
              (format nil "make-block 收到非展示节点：~s" child))))
  (let ((attributes (%canonical-block-attributes
                     (%extract-display-attributes arguments))))
    (let ((block (eikonal.document:make-block
                  kind children :attributes attributes)))
      (unless (%display-block-node-p block)
        (%error 'display-type-error
                (format nil "make-block 形状不合法：~s" block)))
      (%charge-nodes 1)
      block)))

(defun %builtin-make-inline-object (object &rest arguments)
  (let ((attributes (%canonical-text-attributes
                     (%extract-display-attributes arguments))))
    (unless (%pure-display-object-p object)
      (%error 'display-type-error
              (format nil "make-inline-object 只接受已登记纯对象构造器的结果：~s"
                      object)))
    (%charge-nodes 1)
    (eikonal.document:make-inline-object object :attributes attributes)))

(defun %builtin-seq (&rest values)
  (let ((nodes '())
        (created 0))
    (labels ((emit (value)
               (cond
                 ((stringp value)
                  (push (eikonal.document:make-text-run value) nodes)
                  (incf created))
                 ((typep value 'eikonal.document:node)
                  (push value nodes))
                 ((proper-list-p value)
                  (dolist (item value) (emit item)))
                 (t
                  (%error 'display-type-error
                          (format nil "seq 只接受字符串、节点或它们的列表：~s"
                                  value))))))
      (dolist (value values) (emit value)))
    (%charge-nodes created)
    (nreverse nodes)))

;; Pre-register the core displayable block kinds.  Extension providers may
;; register more through REGISTER-DISPLAY-BLOCK-KIND.
(dolist (kind '(:paragraph :heading :caption :quote :code
                :list :list-item :table :table-row :table-cell))
  (unless (find-display-block-kind kind)
    (register-display-block-kind kind :owner :eikonal.display)))

(%defbuiltin "make-text-run" #'%builtin-make-text-run)
(%defbuiltin "make-line-break" #'%builtin-make-line-break)
(%defbuiltin "make-block" #'%builtin-make-block)
(%defbuiltin "make-inline-object" #'%builtin-make-inline-object)
(%defbuiltin "seq" #'%builtin-seq)
