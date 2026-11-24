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

(defun register-hook (name &key documentation)
  "登记（或取回）名为 NAME 的钩子；已有就保留已经挂上的函数。"
  (check-type name symbol)
  (let ((hook (gethash name *hooks*)))
    (unless hook
      (setf hook (%make-hook name)
            (gethash name *hooks*) hook))
    (when documentation
      (setf (hook-documentation hook) documentation))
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

(defmacro define-hook (name &key documentation)
  "登记钩子 NAME，并把 NAME 定义成一个值就是钩子对象的变量。

这样两种写法都成立：
  (define-hook my-hook)
  (add-hook 'my-hook #'do-something)
  (run-hook my-hook)
`DEFVAR` 而不是 `DEFPARAMETER`：重载定义文件不会把已经挂上的回调清掉。"
  `(defvar ,name (register-hook ',name :documentation ,documentation)))

;;; ---------------------------------------------------------------------------
;;; 加 / 删
;;; ---------------------------------------------------------------------------

(defun %entry-function (entry)
  (and (consp entry) (car entry)))

(defun %entry-depth (entry)
  (if (consp entry) (cdr entry) 0))

(defun %insert-entry (entries function depth)
  "把 (FUNCTION . DEPTH) 放进 ENTRIES；同一个函数只留一份。

已经挂过就原样返回 ENTRIES —— 不能返回 NIL，否则调用方的 SETF 会把整张表清掉。"
  (if (find function entries :key #'%entry-function :test #'eq)
      entries
      (cons (cons function depth) entries)))

(defun hook-local-entries (hook buffer)
  "HOOK 在 BUFFER 上的局部项；没有就是 NIL。"
  (gethash buffer (hook-local hook)))

(defun hook-functions (hook &optional buffer)
  "HOOK 的全局函数列表（按深度排序）；给了 BUFFER 就返回它实际的运行列表。

BUFFER 的局部项非空时以局部为准；局部列表里有 `T` 才把全局的接在后面——和 Emacs
的局部钩子语义一致。返回值是函数本身，不是 `(函数 . 深度)`。"
  (let* ((hook (ensure-hook hook))
         (local (and buffer (hook-local-entries hook buffer)))
         (entries (if local
                      (if (member t local :test #'eq)
                          (append (remove t local :test #'eq) (hook-entries hook))
                          (remove t local :test #'eq))
                      (hook-entries hook))))
    (mapcar #'%entry-function
            (stable-sort (copy-list entries) #'< :key #'%entry-depth))))

(defun add-hook (hook function &key (depth 0) buffer)
  "把 FUNCTION 挂到 HOOK 上，返回 HOOK。

DEPTH 越小越先跑（默认 0）。给了 BUFFER 就挂到该缓冲区的局部层：第一次局部挂载会先
放一个 `T`，表示「跑完局部的也跑全局的」；要只跑局部，调用方自己把它去掉。
同一个函数重复挂只保留第一次的深度。"
  (check-type function (or function symbol))
  (let ((hook (ensure-hook hook)))
    (if buffer
        (let ((local (gethash buffer (hook-local hook))))
          (unless local
            (setf local (list t)
                  (gethash buffer (hook-local hook)) local))
          (setf (gethash buffer (hook-local hook))
                (%insert-entry local function depth)))
        (setf (hook-entries hook)
              (%insert-entry (hook-entries hook) function depth)))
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

(defun run-hook (hook &rest args)
  "按深度顺序跑 HOOK 的全局回调，返回 NIL。"
  (dolist (function (hook-functions hook))
    (apply function args))
  nil)

(defun run-hook-for-buffer (hook buffer &rest args)
  "跑 HOOK 在 BUFFER 上的回调；局部层不存在就跑全局层。

局部层里有 `T` 时先跑局部、再跑全局；没有 `T` 就只跑局部（Emacs 的语义）。"
  (dolist (function (hook-functions hook buffer))
    (apply function args))
  nil)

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
  :documentation "读一个文件进缓冲区之前跑；参数 (BUFFER PATH)。可以报错来阻止读入。")

(define-hook after-read-hook
  :documentation "读一个文件进缓冲区之后跑；参数 (BUFFER PATH)。")

(define-hook before-save-hook
  :documentation "把缓冲区写盘之前跑；参数 (BUFFER PATH)。可以报错来阻止写盘。")

(define-hook after-save-hook
  :documentation "把缓冲区写盘之后跑；参数 (BUFFER PATH)。")

(define-hook buffer-closed-hook
  :documentation "一个缓冲区被关闭时跑；参数 (BUFFER PATH)。路径可能为 NIL。")

(define-hook after-command-hook
  :documentation
  "命令循环执行完一条命令后跑；参数是命令名（符号）与 frame。

给扩展一个「每条命令后」的观察点，例如刷新派生显示或记录最近使用的命令。")
