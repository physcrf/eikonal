;;; M-x：按名字执行一条命令（Emacs 的 execute-extended-command）。
;;;
;;; **为什么不接着用 ESA 自带的那条**：`esclados/standard-key-bindings` 里的
;;; `COM-EXTENDED-COMMAND` 走 `eikonal.clim:accept`，而本树的迷你缓冲不是 interactor
;;; pane —— accept 在那条路上内部会报「The function COMMON-LISP:STREAM is undefined」
;;; （CLIM 的 ACCEPT 在迷你缓冲上不可用，见 CHAT.LISP 文件头那段），用户按 M-x 看到的
;;; 就是那个 "undefined"。本树读自由文本只有一条路：CHAT.LISP 的 `READ-MINIBUFFER-LINE`
;;; （`C-x b` 与「模型提问」都走它）。
;;;
;;; 选择器现在分两层：核心保留一条可用的迷你缓冲回落（本文件的
;;; READ-EXTENDED-COMMAND-FALLBACK）；smex 包在加载时用
;;; REGISTER-EXTENDED-COMMAND-PROVIDER 接管，卸载时摘掉。两条路都只负责「选哪条
;;; 命令」，命令的必填参数仍由本文件逐个读。
;;;
;;; 命令名与参数**从 CLIM 的命令表里查**（`map-over-command-table-names` /
;;; `climi::*command-parser-table*` 的 `required-args`），不另立名册：菜单里能看见的
;;; 名字就是 M-x 能补全的名字，`com-set-mode` 这种 `:name` 显式写过的也照原样用。
;;;
;;; 必填参数逐个读（Emacs 的 M-x 也提示参数）。呈现类型里常见的几种（`mode`、
;;; `(member ...)`、`(or ...)`、`completion`、`string`、`integer`）按各自的读法读；
;;; 其余的退化成 `read-from-string`（只读一个完整对象，开 `*read-eval*` 为 NIL）。
;;; 关键字参数不提示：本树里带关键字参数的命令都给了 `:default`，由 `define-command`
;;; 自己补（见 CLIM 的 `%DEFINE-COMMAND`）。
(cl:in-package #:eikonal.editor.base)

;;; ---------------------------------------------------------------------------
;;; 命令名与按键：M-x、帮助共用的通用工具
;;; ---------------------------------------------------------------------------

(defun command-line-entries-of-table (command-table)
  "COMMAND-TABLE（含继承）里全部 `(显示名 . 命令)`，去重后按显示名排序。

命令表用**显示名**当键（见 CLIM 的 `ADD-COMMAND-TO-COMMAND-TABLE`：只有 `:name`
给了才会进 `command-line-names`）；菜单、M-x、C-h 用的是同一份。"
  (let ((entries '())
        (seen (make-hash-table :test #'equal)))
    (eikonal.clim:map-over-command-table-names
     (lambda (name command)
       (when (and (stringp name)
                  (plusp (length name))
                  (command-visible-p command))
         (unless (gethash name seen)
           (setf (gethash name seen) t)
           (push (cons name command) entries))))
     command-table)
    (sort entries #'string-lessp :key #'car)))

(defun command-line-names-of-table (command-table)
  "COMMAND-TABLE（含继承）里全部命令的显示名，去重后按字典序排。"
  (mapcar #'car (command-line-entries-of-table command-table)))

(defun command-name (command)
  "COMMAND 在 M-x 里的名字：**Emacs 风格的函数名**（`save-buffer` 这种）。

CLIM 的命令符号按惯例带 `com-` 前缀（`COM-SAVE-BUFFER`），菜单 / C-h 用的是
`:name` 那串可读标题（`\"Save buffer\"`）。Emacs 的 M-x 列的是函数符号；这里把同一个
习惯搬过来：去掉 `com-`、转小写、保留连字符。没带 `com-` 的命令就整段符号名转小写。"
  (let* ((name (symbol-name command))
         (size (length name)))
    (string-downcase
     (if (and (>= size 4) (string-equal "COM-" name :end2 4))
         (subseq name 4)
         name))))

(defun smex-command-name (command)
  "COMMAND 的 Emacs 风格名字；COMMAND-NAME 的旧名，留给已有调用方。"
  (command-name command))

(defun find-command-by-name (name command-table)
  "按 NAME 找命令，返回命令符号；找不到给 NIL。

先按显示名精确找（`Save buffer` 这种菜单名）；再按 **Emacs 函数名**找 ——
`save-buffer`、`execute-extended-command` 这种直接能找着。"
  (or (let ((command (eikonal.clim:find-command-from-command-line-name
                      name command-table :errorp nil)))
        (and command (command-visible-p command) command))
      ;; 空格也当连字符：`save buffer` / `Save Buffer` 一样能找着。
      (let ((needle (substitute #\- #\Space (string-downcase name))))
        (block found
          (eikonal.clim:map-over-command-table-names
           (lambda (line command)
             (declare (ignore line))
             (when (and (command-visible-p command)
                        (string= needle (command-name command)))
               (return-from found command)))
           command-table)
          nil))))

;;; ---------------------------------------------------------------------------
;;; 按键显示（M-x 候选右边那列 `C-x C-s`）
;;; ---------------------------------------------------------------------------

(defparameter +command-gesture-names+
  '((:return . "RET") (:newline . "RET") (:linefeed . "RET")
    (:escape . "ESC") (:tab . "TAB") (:backspace . "BS") (:delete . "DEL")
    (:rubout . "DEL") (:space . "SPC")
    (:left . "<left>") (:right . "<right>") (:up . "<up>") (:down . "<down>")
    (:home . "<home>") (:end . "<end>") (:prior . "<prior>") (:next . "<next>")
    (:page-up . "<prior>") (:page-down . "<next>")
    (:insert . "<insert>") (:menu . "<menu>") (:help . "<help>"))
  "单独一个键名在 M-x 里的写法。")

(defparameter +command-modifier-names+
  '((:control . "C") (:meta . "M") (:shift . "S") (:super . "s") (:hyper . "H"))
  "修饰键在 M-x 里的缩写。")

(defun command-keystroke-string (key)
  "把一个按键（字符或键名）写成 M-x 里显示的短名。"
  (cond
    ((characterp key)
     (case key
       (#\Space "SPC") (#\Return "RET") (#\Newline "RET")
       (#\Tab "TAB") (#\Escape "ESC") (#\Backspace "BS")
       (t (string key))))
    ((symbolp key)
     (or (cdr (assoc key +command-gesture-names+ :test #'eq))
         (format nil "<~(~a~)>" key)))
    (t (princ-to-string key))))

(defun command-gesture-string (gesture)
  "把一个手势写成 `C-x` / `C-S-<left>` 这样的短名。"
  (if (consp gesture)
      (let* ((key (first gesture))
             (modifiers (rest gesture))
             (prefix (loop for modifier in modifiers
                           for name = (cdr (assoc modifier +command-modifier-names+
                                                  :test #'eq))
                           when name collect name))
             (key-string (command-keystroke-string key)))
        (if prefix
            (format nil "~{~a~}-~a" prefix key-string)
            key-string))
      (command-keystroke-string gesture)))

(defun command-sequence-string (sequence)
  "把一串手势写成 `C-x C-s`。"
  (format nil "~{~a~^ ~}" (mapcar #'command-gesture-string sequence)))

(defun command-item-command (item)
  "菜单项里指向的命令符号；`:MENU` / `:FUNCTION` / `:ACTION` 给 NIL。"
  (when (and item
             (eq (eikonal.clim:command-menu-item-type item) :command))
    (let ((value (eikonal.clim:command-menu-item-value item)))
      (if (consp value) (first value) value))))

(defun command-key-sequences (command command-table)
  "COMMAND 在 COMMAND-TABLE（含继承与前缀子表）里的按键序列。"
  (let ((root (ignore-errors
                (eikonal.clim:find-command-table command-table :errorp nil)))
        (result '())
        (seen '()))
    (when root
      (labels ((walk (table prefix inherited-p)
                 (unless (member (cons table prefix) seen :test #'equal)
                   (push (cons table prefix) seen)
                   (when inherited-p
                     (dolist (parent (eikonal.clim:command-table-inherit-from table))
                       (let ((parent-table
                               (ignore-errors
                                 (eikonal.clim:find-command-table parent
                                                                 :errorp nil))))
                         (when parent-table
                           (walk parent-table prefix t)))))
                   (eikonal.clim:map-over-command-table-keystrokes
                    (lambda (menu-name keystroke item)
                      (declare (ignore menu-name))
                      (let ((sequence (append prefix (list keystroke))))
                        (if (eq (eikonal.clim:command-menu-item-type item) :menu)
                            (let ((subtable
                                    (eikonal.clim:command-menu-item-value item)))
                              (when subtable
                                (walk subtable sequence nil)))
                            (when (eq (command-item-command item) command)
                              (push sequence result)))))
                    table :inherited nil))))
        (walk root '() t)))
    (nreverse result)))

(defun command-key-string-for-command (command command-table)
  "COMMAND 的第一个按键，写成 `C-x C-s`；没有绑定给 NIL。"
  (let ((sequence (first (command-key-sequences command command-table))))
    (and sequence (command-sequence-string sequence))))

(defun command-key-string (command command-table &optional (index 0))
  "COMMAND 在 COMMAND-TABLE 里第 INDEX 个按键序列，写成 `C-x C-s`；没有给 NIL。"
  (let ((sequence (nth index (command-key-sequences command command-table))))
    (and sequence (command-sequence-string sequence))))

;;; ---------------------------------------------------------------------------
;;; M-x 选择器 provider 与共享历史
;;; ---------------------------------------------------------------------------

(defvar *extended-command-provider* nil
  "当前 M-x 选择器；NIL 表示走核心的迷你缓冲回落。

provider 接收 (FRAME COMMAND-TABLE PANE)，返回（命令符号，显示名）两个值；
取消时返回 NIL。它只选命令，参数仍由本文件读。这是**注册表**，不是选择状态：
候选、选中、键入串属于每个 frame/窗口，不能放这里。
")

(defun extended-command-provider ()
  "当前 M-x 选择器，没有时给 NIL。"
  *extended-command-provider*)

(defun register-extended-command-provider (provider)
  "登记 M-x 选择器 PROVIDER，返回旧的那个。

包加载时登记、卸载时摘除；核心不认识包名，只认这个函数。
"
  (prog1 *extended-command-provider*
    (setf *extended-command-provider* provider)))

(defun unregister-extended-command-provider (&optional (provider *extended-command-provider*))
  "摘除 M-x 选择器；只摘与 PROVIDER 相同的那个，返回摘掉的 provider。"
  (if (or (null provider) (eq provider *extended-command-provider*))
      (prog1 *extended-command-provider*
        (setf *extended-command-provider* nil))
      *extended-command-provider*))

(defparameter +extended-command-history-limit+ 50
  "核心回落记住多少条最近使用的命令；smex 有自己的历史文件。")

(defvar *extended-command-history* '()
  "最近用过的命令名（Emacs 函数名），最新的在前；两条 M-x 路径共享。

它只是**跨会话的最近使用列表**，不承载任何窗口的选择状态。
")

(defun extended-command-history ()
  "最近使用的命令名列表（副本）。"
  (copy-list *extended-command-history*))

(defun record-extended-command-invocation (name)
  "记一次 NAME 的使用，推进共享历史；NAME 为空时什么都不做。"
  (when (and name (plusp (length name)))
    (setf *extended-command-history*
          (cons name (remove name *extended-command-history* :test #'string=)))
    (when (> (length *extended-command-history*)
             +extended-command-history-limit+)
      (setf *extended-command-history*
            (subseq *extended-command-history* 0
                    +extended-command-history-limit+)))
    name))

(defun extended-command-history-position (command)
  "COMMAND 在共享历史里的位置；没有给 NIL。"
  (position (command-name command) *extended-command-history* :test #'string=))

;;; ---------------------------------------------------------------------------
;;; 浮层宿主与状态目录（API v5）
;;; ---------------------------------------------------------------------------

(defun extended-command-overlay-parent (frame)
  "M-x 选择器的浮层可以挂到哪个 sheet：迷你缓冲所在的 VRACK。

顶层 sheet 只支持一个孩子，直接挂顶层会失败；迷你缓冲与它上面的 rack 才是
「视觉上把迷你缓冲加高」的那一层。
"
  (let ((minibuffer (ignore-errors (eikonal.clim:frame-standard-input frame))))
    (and minibuffer (eikonal.clim:sheet-parent minibuffer))))

(defun editor-state-directory ()
  "编辑器的状态目录：环境变量 `EIKONAL_STATE_DIR` 非空就用它，否则 `~/.eikonal.d/`。

返回值一定带尾斜杠。包用它放自己的状态文件，不要拿聊天内部的
`CHAT-STATE-DIRECTORY` 当自己的路径 —— 那会把包的落盘和聊天的目录绑在一起。
"
  (let ((env (uiop:getenv "EIKONAL_STATE_DIR")))
    (if (and env (plusp (length env)))
        (uiop:ensure-directory-pathname env)
        (merge-pathnames (make-pathname :directory '(:relative ".eikonal.d"))
                         (user-homedir-pathname)))))

;;; ---------------------------------------------------------------------------
;;; 核心回落：普通的迷你缓冲选择器
;;; ---------------------------------------------------------------------------

(defun %extended-command-prefix-match-p (prefix string)
  "STRING 是否以 PREFIX 开头；大小写不敏感（M-x 名字按 Emacs 习惯小写）。"
  (and (stringp string)
       (<= (length prefix) (length string))
       (string-equal prefix string :end2 (length prefix))))

(defun extended-command-fallback-candidates (command-table query)
  "COMMAND-TABLE 里匹配 QUERY 的命令，返回 `(显示名 . 命令)` 列表。

QUERY 同时按显示名和 Emacs 函数名做前缀匹配；结果按共享历史排序，再按函数名排序。
这是回落用的简单候选，没有 fuzzy、次数排序和浮层。
"
  (let ((query (or query ""))
        (entries '())
        (seen (make-hash-table :test #'eq)))
    (dolist (entry (command-line-entries-of-table command-table))
      (let ((command (cdr entry)))
        (unless (gethash command seen)
          (setf (gethash command seen) t)
          (when (or (zerop (length query))
                    (%extended-command-prefix-match-p query (car entry))
                    (%extended-command-prefix-match-p query (command-name command)))
            (push entry entries)))))
    (stable-sort (nreverse entries)
                 (lambda (a b)
                   (let ((ia (extended-command-history-position (cdr a)))
                         (ib (extended-command-history-position (cdr b))))
                     (cond ((and ia ib (/= ia ib)) (< ia ib))
                           (ia t)
                           (ib nil)
                           (t (string-lessp (command-name (cdr a))
                                            (command-name (cdr b))))))))))

(defun extended-command-fallback-completion-strings (candidates)
  "回落 TAB 的候选字符串：只收 Emacs 函数名。

显示名带空格（`Save buffer`），和函数名（`save-buffer`）一起做前缀补全时会在
空格/连字符处分叉，TAB 补不动。M-x 的补全本来就用函数名；显示名只用于 RET 查找。"
  (let ((strings '()))
    (dolist (entry candidates)
      (pushnew (command-name (cdr entry)) strings :test #'string-equal))
    (sort strings #'string-lessp)))

(defun extended-command-complete (input completions)
  "把 INPUT 按 COMPLETIONS 做大小写不敏感的前缀补全。

返回（补好的字符串，补动了吗）。只剩一个候选就整个补上，否则补到最长公共前缀
（用下半形式比较，`Save buffer` 与 `save-buffer` 也能一起补）。
"
  (let* ((lower (string-downcase input))
         (matches (remove-if-not
                   (lambda (candidate)
                     (%extended-command-prefix-match-p lower
                                                       (string-downcase candidate)))
                   completions)))
    (cond ((null matches) (values input nil))
          ((null (cdr matches))
           (values (first matches) (not (string= input (first matches)))))
          (t (let ((prefix (base:completion-common-prefix
                            (mapcar #'string-downcase matches))))
               (values prefix (not (string= prefix lower))))))))

(defun extended-command-fallback-redraw (pane prompt text candidates command-table)
  "画回落的一行提示与第一条候选；绝不把迷你缓冲留空。"
  (eikonal.clim:window-clear pane)
  (format pane "~a~a" prompt text)
  (let ((first (first candidates)))
    (cond
      ((null first)
       (format pane "   [没有匹配]"))
      (t
       (let ((key (ignore-errors
                    (command-key-string-for-command (cdr first) command-table))))
         (format pane "   → ~a~@[  ~a~]  (~d 条)"
                 (command-name (cdr first)) key (length candidates))))))
  (finish-output pane))

(defun extended-command-history-command (command-table)
  "共享历史里第一条仍然存在的命令；没有给 NIL。"
  (loop for name in *extended-command-history*
        for command = (find-command-by-name name command-table)
        when command return command))

(defun read-extended-command-fallback (command-table pane &key (prompt "M-x "))
  "在 PANE 上用普通迷你缓冲读一条命令；返回（命令符号，显示名），取消给 NIL。

可打印字符收窄查询，TAB 按显示名/函数名前缀补全，RET 执行，Escape / C-g 取消。
这是没有 smex 时的回落：命令执行、参数读取、取消行为都与装了 smex 时一致，只是
没有 fuzzy、最近使用/次数排序和加高浮层。
"
  (let ((chars (make-array 0 :adjustable t :fill-pointer 0)))
    (labels ((text () (coerce chars 'string))
             (replace-text (string)
               (setf (fill-pointer chars) 0)
               (loop for char across string do (vector-push-extend char chars)))
             (candidates ()
               (extended-command-fallback-candidates command-table (text)))
             (redraw ()
               (extended-command-fallback-redraw
                pane prompt (text) (candidates) command-table))
             (accept (command)
               (return-from read-extended-command-fallback
                 (values command (command-name command))))
             (complete ()
               (let* ((entries (candidates))
                      (strings (extended-command-fallback-completion-strings entries)))
                 (multiple-value-bind (completed changed-p)
                     (extended-command-complete (text) strings)
                   (cond (changed-p (replace-text completed))
                         (t (eikonal.clim:beep)
                            (mini:display-message
                             "补全候选：~{~a~^  ~}~:[~;  …~]"
                             (subseq strings 0 (min 8 (length strings)))
                             (> (length strings) 8))))
                   (redraw)))))
      (redraw)
      (loop
        (let* ((raw (eikonal.clim:read-gesture :stream pane))
               (gesture (gesture-char-or-key-name raw)))
          (cond
            ((or (and (characterp gesture) (char= gesture #\Escape))
                 (eq gesture :escape)
                 (gesture-control-key-p raw '(:g)))
             (return (values nil nil)))
            ((or (eikonal.clim:activation-gesture-p raw)
                 (and (characterp gesture)
                      (or (char= gesture #\Return) (char= gesture #\Newline)))
                 (member gesture '(:return :newline :enter :kp-enter :linefeed)
                         :test #'eq))
             (let* ((typed (text))
                    (exact (and (plusp (length typed))
                                (find-command-by-name typed command-table)))
                    (matches (extended-command-fallback-candidates
                              command-table typed))
                    (choice (cond (exact exact)
                                  ((= 1 (length matches)) (cdr (first matches)))
                                  ((zerop (length typed))
                                   (extended-command-history-command command-table))
                                  (t nil))))
               (if choice
                   (accept choice)
                   (progn
                     (eikonal.clim:beep)
                     (mini:display-message "没有这条命令：~a" typed)
                     (redraw)))))
            ((or (and (characterp gesture)
                      (or (char= gesture #\Backspace)
                          (char= gesture #\Rubout)))
                 (member gesture '(:backspace :delete) :test #'eq))
             (when (plusp (fill-pointer chars))
               (decf (fill-pointer chars))
               (redraw)))
            ((or (and (characterp gesture) (char= gesture #\Tab))
                 (eq gesture :tab) (eq gesture :backtab)
                 (eq gesture :iso-left-tab))
             (complete))
            ((and (characterp gesture) (graphic-char-p gesture))
             (vector-push-extend gesture chars)
             (redraw))
            (t
             (eikonal.clim:beep))))))))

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

(defun command-required-args (command)
  "COMMAND 在 CLIM 命令解析表里的必填参数，没有给 NIL。

`DEFINE-COMMAND` 把 `(名字 呈现类型 &rest 选项)` 这份表挂在
`CLIMI:*COMMAND-PARSER-TABLE*` 上（键就是命令符号）；M-x 选完命令后照着它逐个问参数。
这个函数原来在别处，2026-10-25 合并时丢了 —— `check-extended-command` 会直接调它。"
  (let ((parser (ignore-errors
                  (gethash command climi::*command-parser-table*))))
    (and parser (climi::required-args parser))))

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

(eikonal.editor.base:define-internal-command (com-execute-extended-command
                              :name "Execute extended command (M-x)"
                              :command-table global-table) ()
  "M-x：选一条命令，必填参数逐个读，然后执行。

先问当前选择器（smex 加载后由它接管）；没有选择器就走本文件的普通迷你缓冲回落。
两条路的命令执行、参数读取、取消行为一致。
"
  (let* ((frame eikonal.clim:*application-frame*)
         (table frame:applicable-command-table)
         (pane (eikonal.clim:frame-standard-input frame))
         (provider (extended-command-provider)))
    (multiple-value-bind (command name)
        (if provider
            (funcall provider frame table pane)
            (read-extended-command-fallback table pane))
      (if (null command)
          (mini:display-message "取消。")
          (let ((name (or name (command-name command))))
            ;; 先记历史再读参数：命令被选中就算一次使用（参数取消也保留，和 Emacs 的
            ;; M-x 历史一致），下次排序/回落能把它排到前面。
            (record-extended-command-invocation name)
            (multiple-value-bind (arguments arguments-cancelled-p)
                (read-command-arguments pane command)
              (if arguments-cancelled-p
                  (mini:display-message "取消。")
                  (progn
                    (eikonal.clim:execute-frame-command
                     frame (cons command arguments))
                    (mini:display-message "~a" name)))))))))

;;; M-x 绑在**本树的** global-table（`base/global-command-table.lisp`，它继承
;;; `key:global-table`）。子表自己的按键先查，所以这条盖掉 ESA 那条走 ACCEPT 的
;;; `COM-EXTENDED-COMMAND`。`SET-KEY` 对带 `:meta` 的手势还会顺带补上 `ESC x`
;;; （见它的注释），Emacs 里那也是 M-x。
(eikonal.editor.base:define-user-command (execute-extended-command
                                            :name "Execute extended command (M-x)"
                                            :command-table eikonal.editor.base::global-table) ()
  "用户入口：M-x 命令选择器。"
  (com-execute-extended-command))

(tbl:set-key 'execute-extended-command 'global-table '((#\x :meta)))
