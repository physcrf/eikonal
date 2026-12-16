;;; 钩子（HOOK）：一组按名字登记的回调，外加一个可选的「缓冲区局部」那一层。
;;;
;;; Emacs 的钩子就是一个普通变量的值（函数列表），Lem 的钩子是 `(函数 . 权重)` 的列表。
;;; 这里把两者收进一个显式的钩子对象：按名字登记（`*HOOKS*`），全局一份，缓冲区可以
;;; 再挂一份；`ADD-HOOK`/`REMOVE-HOOK` 改它，`RUN-HOOK` 按深度从小到大跑。
;;;
;;; 为什么不像 Emacs 那样直接 (`DEFVAR FOO-HOOK`)：eikonal 的注册表要能被扩展系统查询
;;; （`ALL-HOOKS`、`FIND-HOOK`），而「这个符号上挂过什么」在 Emacs 里只能靠约定。钩子
;;; 对象让 `M-x describe` 和审计有东西可读。
;;;
;;; 局部那一层沿用 Emacs 的约定：BUFFER 上第一次 `ADD-HOOK` 会先放一个 `T`，表示「跑完
;;; 局部的也跑全局的」；只想要局部就把 `T` 去掉（`REMOVE-HOOK` 不动它，留给调用方）。
(cl:in-package #:eikonal.mode)

(defstruct (hook (:constructor %make-hook (name)))
  "一个命名钩子：NAME、说明、全局项、按缓冲区分开的局部项。

每个项是 `(函数 . 深度)`；深度是数字，越小越先跑（Emacs 的 `-100..100` 是同一套）。
局部表用 EQ 哈希，键是缓冲区对象；缓冲区被回收时表项跟着缓冲区一起不可达。"
  (name nil :read-only t :type symbol)
  (documentation nil)
  (signature nil)
  (entries '())
  (local (make-hash-table :test #'eq)))

(defvar *hooks* (make-hash-table :test #'eq)
  "钩子名（符号）→ HOOK。")

(defun hook-key (designator)
  "把钩子的指称（钩子对象、符号、字符串）化成 `*HOOKS*` 的键。

字符串按名字在所有已登记钩子里找（所以从别的包写 \"foo-hook\" 也找得到那个符号）；
找不到才按大写、当前包 intern。符号原样用，所以同一个符号在不同包里仍是不同的钩子。"
  (etypecase designator
    (hook (hook-name designator))
    (symbol designator)
    (string
     (or (loop for hook being the hash-values of *hooks*
               when (string-equal (symbol-name (hook-name hook)) designator)
                 return (hook-name hook))
         (intern (string-upcase designator))))))

(defun register-hook (name &key documentation signature)
  "登记（或取回）名为 NAME 的钩子；已有就保留已经挂上的函数。"
  (check-type name symbol)
  (let ((hook (gethash name *hooks*)))
    (unless hook
      (setf hook (%make-hook name)
            (gethash name *hooks*) hook))
    (when documentation
      (setf (hook-documentation hook) documentation))
    (when signature
      (setf (hook-signature hook) signature))
    hook))

(defun find-hook (designator &key (errorp nil))
  "按指称找钩子；没有就 NIL（ERRORP 为真则报错）。"
  (or (gethash (hook-key designator) *hooks*)
      (when errorp
        (error "没有这个钩子：~a" designator))))

(defun ensure-hook (designator)
  "取回钩子；符号/字符串没登记过就当场登记一个。"
  (or (find-hook designator)
      (register-hook (hook-key designator))))

(defun all-hooks ()
  "所有已登记的钩子，按名字排序。"
  (sort (loop for hook being the hash-values of *hooks* collect hook)
        #'string-lessp :key (lambda (hook) (symbol-name (hook-name hook)))))

(defmacro define-hook (name &key documentation signature)
  "登记钩子 NAME，并把 NAME 定义成一个值就是钩子对象的变量。

这样两种写法都成立：
  (define-hook my-hook)
  (define-hook my-hook :signature ((value integer)))
  (add-hook 'my-hook #'do-something)
  (run-hook my-hook)
`DEFVAR` 而不是 `DEFPARAMETER`：重载定义文件不会把已经挂上的回调清掉。"
  (let ((signature-form
          (cond
            ((null signature) nil)
            ((and (consp signature) (eq (car signature) 'quote))
             signature)
            (t `',signature))))
    `(defvar ,name (register-hook ',name
                                  :documentation ,documentation
                                  :signature ,signature-form))))

;;; ---------------------------------------------------------------------------
;;; 加 / 删
;;; ---------------------------------------------------------------------------

(defun %entry-function (entry)
  (if (consp entry) (car entry) entry))

(defun %entry-depth (entry)
  (if (consp entry)
      (let ((tail (cdr entry)))
        (cond
          ((numberp tail) tail)
          ((consp tail) (or (first tail) 0))
          (t 0)))
      0))

(defun %entry-once-p (entry)
  (and (consp entry)
       (consp (cdr entry))
       (not (null (second (cdr entry))))))

(defun %make-entry (function depth once)
  (list function depth (not (null once))))

(defun %insert-entry (entries function depth &optional once)
  "把 (FUNCTION DEPTH ONCE) 放进 ENTRIES；同一个函数只留一份。

已经挂过就原样返回 ENTRIES —— 不能返回 NIL，否则调用方的 SETF 会把整张表清掉。"
  (if (find function entries :key #'%entry-function :test #'eq)
      entries
      (cons (%make-entry function depth once) entries)))

(defun hook-local-entries (hook buffer)
  "HOOK 在 BUFFER 上的局部项；没有就是 NIL。"
  (gethash buffer (hook-local hook)))

(defun %hook-call-entries (hook &optional buffer)
  "真正要跑的 entries，元素是 `(entry . origin-buffer)`；origin 为 NIL 表示全局。"
  (let* ((hook (ensure-hook hook))
         (local (and buffer (hook-local-entries hook buffer)))
         (local-entries (remove t local :test #'eq))
         (include-global (or (null local)
                             (member t local :test #'eq)))
         (entries
           (append
            (mapcar (lambda (entry) (cons entry buffer)) local-entries)
            (when include-global
              (mapcar (lambda (entry) (cons entry nil))
                      (hook-entries hook))))))
    (stable-sort entries #'< :key (lambda (pair) (%entry-depth (car pair))))))

(defun hook-functions (hook &optional buffer)
  "HOOK 的全局函数列表（按深度排序）；给了 BUFFER 就返回它实际的运行列表。

BUFFER 的局部项非空时以局部为准；局部列表里有 `T` 才把全局的接在后面——和 Emacs
的局部钩子语义一致。返回值是函数本身，不是 `(函数 . 深度)`。"
  (mapcar (lambda (pair) (%entry-function (car pair)))
          (%hook-call-entries hook buffer)))

(defun %lambda-list-arity (lambda-list)
  "返回 (VALUES 最少参数数 最多参数数)；&REST/&BODY 时最多参数数是 NIL。"
  (let ((state :required)
        (min 0)
        (max 0)
        (rest-p nil))
    (dolist (parameter lambda-list (values min (if rest-p nil max)))
      (cond
        ((eq parameter '&optional) (setf state :optional))
        ((member parameter '(&rest &body) :test #'eq)
         (setf state :rest rest-p t))
        ((member parameter '(&key &allow-other-keys &aux) :test #'eq)
         (setf state :key))
        ((eq state :required)
         (incf min)
         (incf max))
        ((eq state :optional)
         (incf max))
        (t nil)))))

(defun %handler-lambda-list (function)
  "能拿到 handler 的 lambda-list 就返回它，否则 NIL（不校验）。"
  (let ((object (cond
                  ((functionp function) function)
                  ((and (symbolp function) (fboundp function))
                   (fdefinition function))
                  (t nil))))
    (when object
      (let ((expression
              (handler-case (function-lambda-expression object)
                (error () nil))))
        (and (consp expression)
             (eq (first expression) 'lambda)
             (second expression))))))

(defun %check-handler-arity (hook function)
  "钩子声明了签名时，校验 handler 至少能接收这些位置参数。拿不到 lambda-list 就放行。"
  (let ((signature (hook-signature hook)))
    (when signature
      (let ((lambda-list (%handler-lambda-list function)))
        (when lambda-list
          (multiple-value-bind (minimum maximum)
              (%lambda-list-arity lambda-list)
            (let ((required (length signature)))
              (unless (and (<= minimum required)
                           (or (null maximum)
                               (<= required maximum)))
                (error "钩子 ~a 的签名需要 ~d 个参数，handler ~s 的 lambda-list 是 ~s"
                       (hook-name hook) required function lambda-list)))))))))

(defun %hook-parameter-type (parameter)
  (if (and (consp parameter) (second parameter))
      (second parameter)
      t))

(defun %check-hook-arguments (hook arguments)
  "按 HOOK 的签名检查实参个数与可选类型。"
  (let ((signature (hook-signature hook)))
    (when signature
      (let ((parameters (coerce signature 'list)))
        (unless (= (length arguments) (length parameters))
          (error "钩子 ~a 的签名有 ~d 个参数，实际传了 ~d 个"
                 (hook-name hook) (length parameters) (length arguments)))
        (loop for argument in arguments
              for parameter in parameters
              for index from 0
              for type = (%hook-parameter-type parameter)
              unless (typep argument type)
                do (error "钩子 ~a 的第 ~d 个参数应该是 ~s，实际是 ~s"
                          (hook-name hook) index type argument))))))

(defun add-hook (hook function &key (depth 0) buffer once)
  "把 FUNCTION 挂到 HOOK 上，返回 HOOK。

DEPTH 越小越先跑（默认 0）。给了 BUFFER 就挂到该缓冲区的局部层：第一次局部挂载会先
放一个 `T`，表示「跑完局部的也跑全局的」；要只跑局部，调用方自己把它去掉。
同一个函数重复挂只保留第一次的深度。ONCE 为真时跑完一次就从对应层摘掉。
HOOK 声明了签名时，会校验 handler 的 lambda-list 能接收这些位置参数。"
  (check-type function (or function symbol))
  (let ((hook (ensure-hook hook)))
    (%check-handler-arity hook function)
    (if buffer
        (let ((local (gethash buffer (hook-local hook))))
          (unless local
            (setf local (list t)
                  (gethash buffer (hook-local hook)) local))
          (setf (gethash buffer (hook-local hook))
                (%insert-entry local function depth once)))
        (setf (hook-entries hook)
              (%insert-entry (hook-entries hook) function depth once)))
    hook))

(defun remove-hook (hook function &key buffer)
  "从 HOOK 上摘掉 FUNCTION，返回 HOOK。BUFFER 给了就只摘局部层。"
  (let ((hook (ensure-hook hook)))
    (if buffer
        (let ((local (gethash buffer (hook-local hook))))
          (when local
            (setf (gethash buffer (hook-local hook))
                  (remove function local :key #'%entry-function :test #'eq))))
        (setf (hook-entries hook)
              (remove function (hook-entries hook)
                      :key #'%entry-function :test #'eq)))
    hook))

(defun clear-hook (hook &key buffer)
  "清空 HOOK；BUFFER 给了就只清那个缓冲区的局部层。返回 HOOK。"
  (let ((hook (ensure-hook hook)))
    (if buffer
        (remhash buffer (hook-local hook))
        (setf (hook-entries hook) '()))
    hook))

;;; ---------------------------------------------------------------------------
;;; 跑
;;; ---------------------------------------------------------------------------

(defun %run-hook-entries (hook arguments buffer)
  (let ((hook (ensure-hook hook)))
    (%check-hook-arguments hook arguments)
    (dolist (pair (%hook-call-entries hook buffer))
      (let ((entry (car pair))
            (origin (cdr pair)))
        ;; once 先摘再跑：即使 handler 报错也只跑这一次。
        (when (%entry-once-p entry)
          (if origin
              (setf (gethash origin (hook-local hook))
                    (remove entry
                            (gethash origin (hook-local hook))
                            :test #'eq))
              (setf (hook-entries hook)
                    (remove entry (hook-entries hook) :test #'eq))))
        (apply (%entry-function entry) arguments))))
  nil)

(defun run-hook (hook &rest args)
  "按深度顺序跑 HOOK 的全局回调，返回 NIL。"
  (%run-hook-entries hook args nil))

(defun run-hook-for-buffer (hook buffer &rest args)
  "跑 HOOK 在 BUFFER 上的回调；局部层不存在就跑全局层。

局部层里有 `T` 时先跑局部、再跑全局；没有 `T` 就只跑局部（Emacs 的语义）。"
  (%run-hook-entries hook args buffer))

(defun hook-summary-string (designator)
  "钩子的 describe 文本：名字、签名、说明与 handler 列表。"
  (let ((hook (find-hook designator)))
    (if (null hook)
        (format nil "没有这个钩子：~a" designator)
        (with-output-to-string (out)
          (format out "~a" (hook-name hook))
          (when (hook-signature hook)
            (format out "~%签名：~s" (hook-signature hook)))
          (when (hook-documentation hook)
            (format out "~%说明：~a" (hook-documentation hook)))
          (format out "~%handlers：~{~%  ~s~}~%"
                  (hook-functions hook))))))

;;; ---------------------------------------------------------------------------
;;; 文件/缓冲区生命周期钩子
;;; ---------------------------------------------------------------------------
;;;
;;; 模式钩子只覆盖「进入/离开一个 mode」。扩展还需要在**读盘前/存盘前/存盘后/关缓冲区**
;;; 插手：把未保存的派生状态刷新、检查磁盘上的版本、记录最近文件……没有这些收口点，
;;; 扩展只能改 GUI 的 FILES.LISP / BUFFER-SWITCH.LISP —— 那等于改核心。
;;;
;;; 参数约定统一为 `(BUFFER PATH)`；关闭钩子 PATH 可能为 NIL（从没落过盘的缓冲区）。

(define-hook before-read-hook
  :documentation "读一个文件进缓冲区之前跑；参数 (BUFFER PATH)。可以报错来阻止读入。"
  :signature ((buffer t) (path (or null pathname))))

(define-hook after-read-hook
  :documentation "读一个文件进缓冲区之后跑；参数 (BUFFER PATH)。"
  :signature ((buffer t) (path (or null pathname))))

(define-hook before-save-hook
  :documentation "把缓冲区写盘之前跑；参数 (BUFFER PATH)。可以报错来阻止写盘。"
  :signature ((buffer t) (path (or null pathname))))

(define-hook after-save-hook
  :documentation "把缓冲区写盘之后跑；参数 (BUFFER PATH)。"
  :signature ((buffer t) (path (or null pathname))))

(define-hook buffer-closed-hook
  :documentation "一个缓冲区被关闭时跑；参数 (BUFFER PATH)。路径可能为 NIL。"
  :signature ((buffer t) (path (or null pathname))))

(define-hook after-command-hook
  :documentation
  "命令循环执行完一条命令后跑；参数是命令名（符号）与 frame。

给扩展一个「每条命令后」的观察点，例如刷新派生显示或记录最近使用的命令。"
  :signature ((command symbol) (frame t)))
