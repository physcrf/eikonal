;;; M-x：按名字执行一条命令（Emacs 的 execute-extended-command）。
;;;
;;; **为什么不接着用 ESA 自带的那条**：`esclados/standard-key-bindings` 里的
;;; `COM-EXTENDED-COMMAND` 走 `eikonal.clim:accept`，而本树的迷你缓冲不是 interactor
;;; pane —— accept 在那条路上内部会报「The function COMMON-LISP:STREAM is undefined」
;;; （CLIM 的 ACCEPT 在迷你缓冲上不可用，见 CHAT.LISP 文件头那段），用户按 M-x 看到的
;;; 就是那个 "undefined"。本树读自由文本只有一条路：CHAT.LISP 的 `READ-MINIBUFFER-LINE`
;;; （`C-x b` 与「模型提问」都走它）。这里也走它，所以 M-x 与 `C-x b` 是**同一个读取者**
;;; —— 不会像 accept 那样另起一套输入编辑流。
;;;
;;; 命令名与参数**从 CLIM 的命令表里查**（`map-over-command-table-names` /
;;; `climi::*command-parser-table*` 的 `required-args`），不另立名册：菜单里能看见的
;;; 名字就是 M-x 能补全的名字，`com-set-mode` 这种 `:name` 显式写过的也照原样用。
;;;
;;; 必填参数逐个读（Emacs 的 M-x 也提示参数）。呈现类型里常见的几种（`mode`、
;;; `(member ...)`、`(or ...)`、`completion`、`string`、`integer`）按各自的读法读；
;;; 其余的退化成 `read-from-string`（只读一个完整对象，开 `*read-eval*` 为 NIL）。
;;; 关键字参数不提示：本树里带关键字参数的命令都给了 `:default`，由 `define-command`
;;; 自己补（见 McCLIM 的 `%DEFINE-COMMAND`）。
(cl:in-package #:eikonal.clim.base)

;;; ---------------------------------------------------------------------------
;;; 命令名：从命令表里取
;;; ---------------------------------------------------------------------------

(defun command-line-names-of-table (command-table)
  "COMMAND-TABLE（含继承）里全部命令的显示名，去重后按字典序排。

命令表用**显示名**当键（见 McCLIM 的 `ADD-COMMAND-TO-COMMAND-TABLE`：只有 `:name`
给了才会进 `command-line-names`）；菜单里看得见的名字与这里补全的名字因此是同一份。"
  (let ((names '())
        (seen (make-hash-table :test #'equal)))
    (eikonal.clim:map-over-command-table-names
     (lambda (name command)
       (declare (ignore command))
       (when (and (stringp name) (plusp (length name)))
         (unless (gethash name seen)
           (setf (gethash name seen) t)
           (push name names))))
     command-table)
    (sort names #'string-lessp)))

(defun find-command-by-name (name command-table)
  "按 NAME 找命令，返回命令符号；找不到给 NIL。

先按显示名精确找（补全给的正是显示名）；再退一步按**符号名**找 —— 照 Emacs 的
习惯敲 `save-buffer` 而不是菜单上的 `Save buffer` 也能找着。符号名比较时把 `-` 与
空格当同一个字符、大小写不敏感。"
  (or (eikonal.clim:find-command-from-command-line-name name command-table :errorp nil)
      (let ((needle (string-downcase (substitute #\Space #\- name))))
        (block found
          (eikonal.clim:map-over-command-table-names
           (lambda (line command)
             (declare (ignore line))
             (when (string= needle
                            (string-downcase
                             (climi::command-name-from-symbol command)))
               (return-from found command)))
           command-table)
          nil))))

(defun command-required-args (command-name)
  "COMMAND-NAME 的必填参数描述表 `(变量 类型 &rest 选项 ...)`；没有给 NIL。"
  (let ((parsers (gethash command-name climi::*command-parser-table*)))
    (and parsers (climi::required-args parsers))))

;;; ---------------------------------------------------------------------------
;;; 参数：提示、补全、解析
;;; ---------------------------------------------------------------------------

(defun command-argument-completions (ptype)
  "PTYPE 能给的补全候选字符串；没有就给 NIL。

呈现类型里专门处理这几种：模式、`member`、`or`、`completion`。其余一律不补全
（自由文本由 `read-minibuffer-line` 原样读）。"
  (cond
    ((eq ptype 'mode)
     (mapcar #'base:mode-name (base:all-modes)))
    ((and (consp ptype) (eq (car ptype) 'member))
     (mapcar (lambda (member) (string-downcase (string member))) (cdr ptype)))
    ((and (consp ptype) (eq (car ptype) 'or))
     (loop for sub in (cdr ptype)
           append (command-argument-completions sub)))
    ((and (consp ptype) (eq (car ptype) 'completion))
     (mapcar #'car (second ptype)))
    (t nil)))

(defun read-command-argument (string)
  "把 STRING 读成一个 Lisp 对象（只读一个、必须读完整串）；读不出给 NIL。

`*READ-EVAL*` 关掉：这是给命令补参数，不是求值器。"
  (let ((*read-eval* nil)
        (eof (list :eof)))
    (multiple-value-bind (value position)
        (read-from-string string nil eof)
      (when (and (not (eq value eof)) (= position (length string)))
        value))))

(defun parse-command-argument (ptype string default)
  "把用户敲的 STRING 按呈现类型 PTYPE 变成一个参数值。

空输入且有 DEFAULT 就用 DEFAULT（Emacs 的默认值语义）。`member` 比名字、`mode`
走 `FIND-MODE`、`completion` 比候选表并在命中后按 `:value-key` 取值、`string` 原样、
`integer` 走 `PARSE-INTEGER`；其余退化成 `READ-COMMAND-ARGUMENT`，读不出就把原串
当字符串交出去（有些类型本来就是自由文本）。"
  (let ((trimmed (string-trim '(#\Space #\Tab #\Return #\Newline) string)))
    (flet ((member-value (members)
             (find trimmed members
                   :test (lambda (a b) (string-equal a (string b))))))
      (cond
        ((and (zerop (length trimmed)) default) default)
        ((eq ptype 'string) trimmed)
        ((eq ptype 'integer)
         (or (ignore-errors (parse-integer trimmed))
             (error "~a 不是一个整数" trimmed)))
        ((eq ptype 'mode)
         (or (base:find-mode trimmed)
             (error "~a 不是已知的模式名" trimmed)))
        ((and (consp ptype) (eq (car ptype) 'member))
         (or (member-value (cdr ptype))
             (error "~a 不是可用的取值（~{~a~^ / ~}）" trimmed (cdr ptype))))
        ((and (consp ptype) (eq (car ptype) 'or))
         (loop for sub in (cdr ptype)
               for value = (ignore-errors
                             (parse-command-argument sub trimmed nil))
               when value
                 return value
               finally (error "~a 不是可用的取值" trimmed)))
        ((and (consp ptype) (eq (car ptype) 'completion))
         (let* ((entries (second ptype))
                (value-key (getf (cddr ptype) :value-key))
                (entry (find trimmed entries
                             :key #'car :test #'string-equal)))
           (cond (entry (if value-key (funcall value-key entry) (cadr entry)))
                 (t (or (read-command-argument trimmed) trimmed)))))
        (t (or (read-command-argument trimmed) trimmed))))))

(defun read-command-arguments (pane command)
  "逐个读 COMMAND 的必填参数（在 PANE 上提示）。

返回（参数表，取消了吗）：任何一步 Escape / 解析失败都当整条命令取消，参数表为 NIL。
没有必填参数时参数表是空表、第二个值是 NIL。"
  (let ((args '()))
    (dolist (arg (command-required-args command) (values (nreverse args) nil))
      (destructuring-bind (name ptype &rest options) arg
        (let* ((type (eval ptype))
               (default-supplied-p (member :default options))
               (default (and default-supplied-p
                             (eval (getf options :default))))
               (prompt (format nil "~a~@[（默认 ~a）~]: "
                               (string-capitalize (string name))
                               (and default (princ-to-string default)))))
          (multiple-value-bind (line cancelled-p)
              (read-minibuffer-line
               pane prompt
               :default (and default (princ-to-string default))
               :completions (command-argument-completions type))
            (when cancelled-p
              (return-from read-command-arguments (values nil t)))
            (handler-case
                (push (parse-command-argument type line default) args)
              (error (condition)
                (eikonal.clim:beep)
                (mini:display-message "~a" condition)
                (return-from read-command-arguments (values nil t))))))))))

;;; ---------------------------------------------------------------------------
;;; 命令
;;; ---------------------------------------------------------------------------

(eikonal.clim.base:define-command (com-execute-extended-command
                              :name "Execute extended command (M-x)"
                              :command-table global-table) ()
  "M-x：迷你缓冲上读一个命令名（TAB 补全），必填参数逐个读，然后执行。

空输入 / Escape = 取消；名字不认识就 beep 报名字。"
  (let* ((frame eikonal.clim:*application-frame*)
         (table frame:applicable-command-table)
         (pane (eikonal.clim:frame-standard-input frame)))
    (multiple-value-bind (line cancelled-p)
        (read-minibuffer-line pane "M-x "
                              :completions (command-line-names-of-table table))
      (let ((name (and line
                       (string-trim '(#\Space #\Tab) line))))
        (cond
          ((or cancelled-p (null name) (zerop (length name)))
           (mini:display-message "取消。"))
          (t
           (let ((command (find-command-by-name name table)))
             (cond
               ((null command)
                (eikonal.clim:beep)
                (mini:display-message "没有这条命令：~a" name))
               (t
                (multiple-value-bind (arguments arguments-cancelled-p)
                    (read-command-arguments pane command)
                  (if arguments-cancelled-p
                      (mini:display-message "取消。")
                      (progn
                        (eikonal.clim:execute-frame-command
                         frame (cons command arguments))
                        (mini:display-message "~a" name)))))))))))))

;;; M-x 绑在**本树的** global-table（`base/global-command-table.lisp`，它继承
;;; `key:global-table`）。子表自己的按键先查，所以这条盖掉 ESA 那条走 ACCEPT 的
;;; `COM-EXTENDED-COMMAND`。`SET-KEY` 对带 `:meta` 的手势还会顺带补上 `ESC x`
;;; （见它的注释），Emacs 里那也是 M-x。
(tbl:set-key 'com-execute-extended-command 'global-table '((#\x :meta)))
