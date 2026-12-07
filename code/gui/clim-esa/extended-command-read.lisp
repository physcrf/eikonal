;;; 浮层宿主、状态目录、回落选择器与命令参数读取。
;;; 命令名/按键/历史见 EXTENDED-COMMAND.LISP。
(cl:in-package #:eikonal.editor.base)

;;; ---------------------------------------------------------------------------
;;; 浮层宿主与状态目录（API v5）
;;; ---------------------------------------------------------------------------

(defun extended-command-overlay-parent (frame)
  "M-x 选择器的浮层可以挂到哪个 sheet：迷你缓冲所在的 VRACK。

顶层 sheet 只支持一个孩子，直接挂顶层会失败；迷你缓冲与它上面的 rack 才是
「视觉上把迷你缓冲加高」的那一层。
"
  (let ((minibuffer (with-noted-errors () (eikonal.clim:frame-standard-input frame))))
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
  ;; 提示记成**常驻**（`SHOW-MINIBUFFER-PROMPT`）：不记的话别的窗格一重画，
  ;; `DISPLAY-MINIBUFFER` 只按 `MESSAGE-STRING` 重画，提示就被抹掉
  ;; （用户 2026-11-03 报「M-x 点开就被刷走」）。
  (with-noted-errors () (show-minibuffer-prompt (format nil "~a~a" prompt text) :pane pane))
  (eikonal.clim:window-clear pane)
  (format pane "~a~a" prompt text)
  (let ((first (first candidates)))
    (cond
      ((null first)
       (format pane "   [没有匹配]"))
      (t
       (let ((key (with-noted-errors ()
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
                            (display-message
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
                     (display-message "没有这条命令：~a" typed)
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

(defparameter +presentation-only-argument-types+
  '("RICH-TEXT-RUN" "CHAT-MESSAGE-PRESENTATION" "HELP-LINK")
  "这些参数只能从界面上的对象（presentation）取得，M-x / agent 不能拿字符串造。

它们不是「退化成字符串」的类型：`read-command-arguments` 会直接报错取消，而不是把
字符串硬塞给期待对象的命令（Q3-G1）。")

(defun presentation-only-argument-type-p (ptype)
  (and (symbolp ptype)
       (member (symbol-name ptype) +presentation-only-argument-types+
               :test #'string-equal)))

(defun command-argument-completions (ptype)
  "PTYPE 能给的补全候选字符串；没有就给 NIL。

呈现类型里专门处理这几种：模式、`member`、`or`、`completion`。其余一律不补全
（自由文本由 `eikonal.editor.chat:read-minibuffer-line` 原样读）。"
  (cond
    ((eq ptype 'mode)
     (mapcar #'base:mode-name (base:all-modes)))
    ((eq ptype 'minor-mode)
     (mapcar #'base:mode-name (base:all-minor-modes)))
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

(defun parse-block-path-string (string)
  "把 1.0 / 1/0 这样的块路径读成 vector；非法时给出人话诊断。

路径段是非负整数（顶层从 0 开始）；空串、负数、非数字都报错，不做猜测。"
  (let ((trimmed (string-trim '(#\Space #\Tab #\Return #\Newline) string)))
    (when (zerop (length trimmed))
      (error "块路径不能是空串"))
    (let* ((segments (remove "" (uiop:split-string trimmed :separator '(#\. #\/))
                             :test #'string=))
           (numbers (mapcar (lambda (segment)
                              (unless (and (plusp (length segment))
                                           (if (char= (char segment 0) #\-)
                                               (and (> (length segment) 1)
                                                    (every #'digit-char-p
                                                           (subseq segment 1)))
                                               (every #'digit-char-p segment)))
                                (error "块路径 ~a 的段 ~a 不是整数" trimmed segment))
                              (parse-integer segment))
                            segments)))
      (dolist (number numbers)
        (when (minusp number)
          (error "块路径 ~a 不能有负数段" trimmed)))
      (coerce numbers 'vector))))

(defun parse-command-argument (ptype string default &key document frame)
  "把用户敲的 STRING 按呈现类型 PTYPE 变成一个参数值。

空输入且有 DEFAULT 就用 DEFAULT（Emacs 的默认值语义）。`member` 比名字、`mode`
走 `FIND-MODE`、`completion` 比候选表并在命中后按 `:value-key` 取值、`string` 原样、
`integer` 走 `PARSE-INTEGER`；节点 presentation 类型（`table-cell` / `heading` /
`code-block` / `link` ...）按路径解析回节点；其余退化成 `READ-COMMAND-ARGUMENT`，
读不出就把原串当字符串交出去（有些类型本来就是自由文本）。"
  (let ((trimmed (string-trim '(#\Space #\Tab #\Return #\Newline) string))
        (type-name (and (symbolp ptype) (string-upcase (symbol-name ptype)))))
    (flet ((member-value (members)
             (or (find trimmed members
                       :test (lambda (a b) (string-equal a (string b))))
                 ;; 关键字成员允许带前导 ":"：agent 常把 :vertical 传成 ":vertical"。
                 (find (string-left-trim ":" trimmed) members
                       :test (lambda (a b) (string-equal a (string b)))))))
      (cond
        ((and (zerop (length trimmed)) default) default)
        ((equal type-name "STRING") trimmed)
        ((equal type-name "INTEGER")
         (or (with-noted-errors () (parse-integer trimmed))
             (error "~a 不是一个整数" trimmed)))
        ((equal type-name "MODE")
         (or (base:find-mode trimmed)
             (error "~a 不是已知的模式名" trimmed)))
        ((equal type-name "MINOR-MODE")
         (or (find trimmed (base:all-minor-modes)
                   :key #'base:mode-name :test #'string-equal)
             (error "~a 不是已知的 minor mode 名" trimmed)))
        ((equal type-name "PATH")
         (let ((pathname (uiop:parse-native-namestring trimmed)))
           (when (zerop (length (namestring pathname)))
             (error "~a 不是一个路径" trimmed))
           pathname))
        ((equal type-name "COMMAND")
         (or (find (string-upcase trimmed)
                   (help-all-commands) :key #'symbol-name :test #'string-equal)
             (error "~a 不是已知的用户命令" trimmed)))
        ((equal type-name "BUFFER")
         (unless frame
           (error "buffer 参数需要一个 frame（当前上下文没有）"))
         (or (find trimmed (eikonal.esclados.frame:buffers frame)
                   :key #'eikonal.esclados.utils:name :test #'string-equal)
             (error "~a 不是已打开的缓冲区" trimmed)))
        ((equal type-name "BLOCK")
         (unless document
           (error "块参数需要一个 document（当前上下文没有）"))
         (let* ((path (parse-block-path-string trimmed))
                (node (or (doc:document-node-at-path document path)
                          (error "块路径 ~a 没有节点" trimmed))))
           (unless (eq (doc:node-kind node) :block)
             (error "~a 不是块节点（kind 是 ~a）" trimmed (doc:node-kind node)))
           node))
        ((equal type-name "KEYWORD")
         (let ((name (string-trim "(:)" trimmed)))
           (when (zerop (length name))
             (error "~a 不是一个关键字" trimmed))
           (intern (string-upcase name) :keyword)))
        ((and (consp ptype) (eq (car ptype) 'member))
         (or (member-value (cdr ptype))
             (error "~a 不是可用的取值（~{~a~^ / ~}）" trimmed (cdr ptype))))
        ((and (consp ptype) (eq (car ptype) 'or))
         ;; 失败的分支是正常尝试，不要走 WITH-NOTED-ERRORS 记一条假错误
         ;; （否则 `(or integer (member ...))` 每次都会在日志里留 "junk in string"）。
         (loop for sub in (cdr ptype)
               for value = (handler-case
                               (parse-command-argument sub trimmed nil)
                             (error () nil))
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
        ((presentation-argument-kind ptype)
         ;; 节点 presentation 类型（table-cell / heading / code-block / link ...）：
         ;; M-x 的 accept 路线能点选；agent/文本输入给路径字符串时在这里解析回
         ;; 同一种节点，保证三端同参（Q3-G2b/G5）。BLOCK 已在上面的专用分支处理。
         (unless document
           (error "~a 参数需要一个 document（当前上下文没有）" ptype))
         (let* ((kind (presentation-argument-kind ptype))
                (path (parse-block-path-string trimmed))
                (handle (presentation-handle-at-layout-path document path kind)))
           (unless handle
             (error "路径 ~a 不是 ~a" trimmed (presentation-kind-label kind)))
           (presentation-argument-value handle ptype)))
        ((presentation-only-argument-type-p ptype)
         (error "~a 类型的参数只能从界面上的对象取得，M-x 不能输入" ptype))
        ((equal type-name "T")
         (or (read-command-argument trimmed) trimmed))
        (t (error "不支持的参数类型 ~s（给命令声明 :string / :integer / :mode / ~
:minor-mode / :keyword / (member ...) / (or ...) / (completion ...)，或者把参数
改成 presentation-only）" ptype))))))

(defun command-required-args (command)
  "COMMAND 在 CLIM 命令解析表里的必填参数，没有给 NIL。

`DEFINE-COMMAND` 把 `(名字 呈现类型 &rest 选项)` 这份表挂在
`CLIMI:*COMMAND-PARSER-TABLE*` 上（键就是命令符号）；M-x 选完命令后照着它逐个问参数。
这个函数原来在别处，2026-10-25 合并时丢了 —— `check-extended-command` 会直接调它。"
  (let ((parser (with-noted-errors ()
                  (gethash command climi::*command-parser-table*))))
    (and parser (climi::required-args parser))))

(defun read-command-arguments (pane command)
  "逐个读 COMMAND 的必填参数（在 PANE 上提示）。

返回（参数表，取消了吗）：任何一步 Escape / 解析失败都当整条命令取消，参数表为 NIL。
没有必填参数时参数表是空表、第二个值是 NIL。

BLOCK / TABLE-CELL / DOCUMENT-NODE / TEXT-RUN / INLINE-OBJECT 这类节点参数走
`ACCEPT-PRESENTATION`：M-x 要用户点一个对象（或输入路径/名字），而不是把字符串
硬塞给期待节点的命令。接受路径不可用（没有编辑区窗格、headless frame）时仍回落到
原来的文本读法，所以审计/脚本行为不变。"
  (let* ((frame (with-noted-errors () (eikonal.clim:pane-frame pane)))
         (target-pane (and frame (eikonal.editor.surface:presentation-accept-target-pane frame)))
         (target-document (and target-pane
                               (let ((session (eikonal.editor.surface:document-surface-session target-pane)))
                                 (and session (base:session-document session)))))
         (args '()))
    (dolist (arg (command-required-args command) (values (nreverse args) nil))
      (destructuring-bind (name ptype &rest options) arg
        (let* ((type (eval ptype))
               (default-supplied-p (member :default options))
               (default (and default-supplied-p
                             (eval (getf options :default))))
               (prompt (format nil "~a~@[（默认 ~a）~]: "
                               (string-capitalize (string name))
                               (and default (princ-to-string default)))))
          (multiple-value-bind (accepted cancelled-p available-p)
              (if frame
                  (eikonal.editor.surface:read-presentation-argument
                   frame type
                   (format nil "~a~@[（默认 ~a）~]"
                           (string-capitalize (string name))
                           (and default (princ-to-string default))))
                  (values nil nil nil))
            (cond
              ((not available-p)
               ;; 旧文本读法：接受路径没接上时仍能跑（block 走路径解析）。
               (multiple-value-bind (line cancelled-p)
                   (eikonal.editor.chat:read-minibuffer-line
                    pane prompt
                    :default (and default (princ-to-string default))
                    :completions (command-argument-completions type))
                 (when cancelled-p
                   (return-from read-command-arguments (values nil t)))
                 (handler-case
                     (push (parse-command-argument
                            type line default
                            :document (or target-document
                                          (when (typep pane 'eikonal.editor.surface:document-surface-pane)
                                            (base:session-document
                                             (eikonal.editor.surface:document-surface-session pane))))
                            :frame frame)
                           args)
                   (error (condition)
                     (eikonal.clim:beep)
                     (display-message "~a" condition)
                     (return-from read-command-arguments (values nil t))))))
              (cancelled-p
               (return-from read-command-arguments (values nil t)))
              (t
               (push accepted args)))))))))
;;; ---------------------------------------------------------------------------
;;; 命令
;;; ---------------------------------------------------------------------------

(defun hide-extended-command-overlay (frame)
  "把 M-x 的候选浮层收掉（core smex 选择器的浮层）。

EXTENDED-COMMAND-READ 先于 `eikonal.smex` 加载（后者依赖本系统），所以这里按
名字查符号；smex 没加载时安静跳过，核心回落照常工作。"
  (let ((hide (find-symbol "SMEX-OVERLAY-HIDE" "EIKONAL.SMEX")))
    (when (and hide (fboundp hide))
      (funcall hide frame))))


(defvar *reading-extended-command* nil
  "M-x 正在读命令名。聊天区流式刷新看到它就**让路** —— 否则提示一闪就被整段重画刷掉
（用户 2026-11-03 报「按一下 M-x 立刻被刷走」）。")

(eikonal.editor.base:define-internal-command (com-execute-extended-command
                              :name "Execute extended command (M-x)"
                              :command-table global-table) ()
  "M-x：选一条命令，必填参数逐个读，然后执行。

先问当前选择器（core smex 默认接管）；没有选择器就走本文件的普通迷你缓冲回落。
两条路的命令执行、参数读取、取消行为一致。
"
  (let* ((frame eikonal.clim:*application-frame*)
         (table eikonal.esclados.frame:applicable-command-table)
         (pane (eikonal.clim:frame-standard-input frame))
         (provider (extended-command-provider))
         (finished-p nil))
    ;; 正常读完（包括取消）由后面的 DISPLAY-MESSAGE 覆盖常驻提示；如果这条命令被
    ;; 抛出去打断（以前跨线程排来的 COM-CHAT-REFRESH 就会），提示得在这里擦掉，
    ;; 否则「M-x」会永远钉在迷你缓冲上。
    (unwind-protect
         (multiple-value-bind (command name)
             (let ((*reading-extended-command* t))
               ;; CH1-E：M-x 作为模态浮层入栈；它不改焦点，关闭时回退到打开前的 KIND。
               (open-overlay frame :extended-command :modal t)
               ;; **无论如何都把 smex 的浮层收掉**：它是 rack 的额外孩子、贴在窗口
               ;; 底部；读取中途出错或被打断时它不会自己消失，就留在输入框后面
               ;; （用户 2026-11-03 报「命令候选框不消失」）。
               (unwind-protect
                    (if provider
                        (funcall provider frame table pane)
                        (read-extended-command-fallback table pane))
                 (with-noted-errors () (hide-extended-command-overlay frame))
                 (with-noted-errors () (close-overlay frame :extended-command))))
           (if (null command)
               (display-message "取消。")
               (let ((name (or name (command-name command))))
                 ;; 先记历史再读参数：命令被选中就算一次使用（参数取消也保留，和 Emacs 的
                 ;; M-x 历史一致），下次排序/回落能把它排到前面。
                 (record-extended-command-invocation name)
                 (multiple-value-bind (arguments arguments-cancelled-p)
                     (read-command-arguments pane command)
                   (if arguments-cancelled-p
                       (display-message "取消。")
                       (progn
                         (eikonal.clim:execute-frame-command
                          frame (cons command arguments))
                         (display-message "~a" name))))))
           (setf finished-p t))
      (unless finished-p
        (clear-minibuffer-prompt)))))

;;; M-x 绑在**本树的** global-table（`base/global-command-table.lisp`，它继承
;;; `eikonal.esclados.standard-key-bindings:global-table`）。子表自己的按键先查，所以这条盖掉 ESA 那条走 ACCEPT 的
;;; `COM-EXTENDED-COMMAND`。`SET-KEY` 对带 `:meta` 的手势还会顺带补上 `ESC x`
;;; （见它的注释），Emacs 里那也是 M-x。
(eikonal.editor.base:define-user-command (execute-extended-command :from com-execute-extended-command
                                            :name "Execute extended command (M-x)"
                                            :command-table global-table) ()
  "用户入口：M-x 命令选择器。")

(set-key 'execute-extended-command 'global-table '((#\x :meta)))
