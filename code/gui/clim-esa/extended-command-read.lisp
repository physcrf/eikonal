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

(defun extended-command-completion-names (command-table query)
  "Completion names for QUERY, sorted by the smex candidate engine when loaded.

SMEX is a separate system (it imports this package), so look it up at runtime;
without it, fall back to the command table's display names.
"
  (let ((candidates (find-symbol "SMEX-CANDIDATES" "EIKONAL.SMEX"))
        (name (find-symbol "SMEX-CANDIDATE-NAME" "EIKONAL.SMEX")))
    (if (and candidates (fboundp candidates) name (fboundp name))
        ;; Command names are lowercase; accept display-case typing ("Undo").
        (mapcar (lambda (candidate) (funcall name candidate))
                (funcall candidates command-table (string-downcase query)))
        (command-line-names-of-table command-table))))

(defun read-extended-command-fallback (command-table pane &key (prompt "M-x "))
  "Read one command through CLIM completion on PANE; cancel returns NIL.

Completion possibilities come from EXTENDED-COMMAND-COMPLETION-NAMES, i.e. the
smex candidate engine (fuzzy/prefix/substring, ranked by history and counts)
when the smex system is loaded.  READ-TOKEN/COMPLETE-INPUT handle editing; Esc
cancels, empty Return selects nothing, and the typed name is resolved with
FIND-COMMAND-BY-NAME.
"
  (let ((eikonal.clim:*abort-gestures*
          (cons #\Escape eikonal.clim:*abort-gestures*)))
    (handler-case
        (multiple-value-bind (object successp string)
            (eikonal.clim:complete-input
             pane
             (lambda (string mode)
               (eikonal.clim:complete-from-possibilities
                string
                (extended-command-completion-names command-table string)
                nil
                :action mode
                :name-key #'identity
                :value-key #'identity))
             :allow-any-input t)
          (when successp
            (let* ((typed (if (stringp object) object string))
                   (command (and typed (plusp (length typed))
                                 (find-command-by-name typed command-table))))
              (when command
                (values command (command-name command))))))
      (eikonal.clim:abort-gesture ()
        (values nil nil)))))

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
         (or (find trimmed (eikonal.clim.esa.frame:buffers frame)
                   :key #'eikonal.clim.esa.utils:name :test #'string-equal)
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
  (with-noted-errors ()
    (eikonal.clim:command-required-args command)))

(defun presentation-argument-target-pane (frame)
  "The surface an M-x argument should be accepted from, or NIL.

When the editor is the focused object, use its pane (multi-window keeps the
focused one); otherwise fall back to EDITOR-WINDOW.  We do not use the chat
input even when it has focus: BLOCK/TABLE-CELL commands are editor commands, and
the chat input is a different document."
  (let* ((target (with-noted-errors () (eikonal.editor.surface:focus-target frame)))
         (focused (and target (focus-target-pane target)))
         (pane (if (and focused
                        (eq :editor (eikonal.editor.surface:focus-target-kind target))
                        (typep focused 'eikonal.editor.surface:document-surface-pane))
                   focused
                   (with-noted-errors () (editor-window frame)))))
    (and (typep pane 'eikonal.editor.surface:document-surface-pane) pane)))

(defun read-presentation-argument (frame type prompt)
  "Read one presentation-typed command argument through CLIM ACCEPT.

Returns (values VALUE CANCELLED AVAILABLE).  AVAILABLE is NIL when there is no
editor surface or TYPE is not a node presentation type; the caller then falls
back to the old text reader.  The click is resolved by the CLIM input context
(translator/default translator), not by a private accept loop."
  (let* ((pane (presentation-argument-target-pane frame))
         (kind (presentation-argument-kind type)))
    (if (or (null pane) (null kind))
        (values nil nil nil)
        (let ((stream (eikonal.clim:frame-standard-input frame)))
          (handler-case
              (let ((object (eikonal.clim:accept type
                                                 :stream stream
                                                 :prompt (format nil "~a: " prompt))))
                (if (eikonal.presentation:presentation-handle-p object)
                    (values (presentation-argument-value object type) nil t)
                    (values nil t t)))
            (eikonal.clim:abort-gesture ()
              (values nil t t)))))))

(defun read-command-arguments (pane command)
  "逐个读 COMMAND 的必填参数（在 PANE 上提示）。

返回（参数表，取消了吗）：任何一步 Escape / 解析失败都当整条命令取消，参数表为 NIL。
没有必填参数时参数表是空表、第二个值是 NIL。

BLOCK / TABLE-CELL / DOCUMENT-NODE / TEXT-RUN / INLINE-OBJECT 这类节点参数走
CLIM `ACCEPT`：M-x 要用户点一个对象，presentation 点击由 input context 的
translator 接住（CG2.1；自研 accept 副本已删）。接受路径不可用（没有编辑区窗格、
headless frame）时仍回落到原来的文本读法，所以审计/脚本行为不变。"
  (let* ((frame (with-noted-errors () (eikonal.clim:pane-frame pane)))
         (target-pane (and frame (presentation-argument-target-pane frame)))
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
;;; NY1.3：M-x 的参数选择走 prompt-session
;;; ---------------------------------------------------------------------------

(defun command-argument-default (arg)
  "ARG 的 `:DEFAULT` 值（已求值）；没有就是 NIL。"
  (let ((options (cddr arg)))
    (and (member :default options)
         (eval (getf options :default)))))

(defun command-argument-suggestions (arg frame)
  "把 ARG 的补全候选变成 suggestion；没有候选返回 NIL。"
  (let* ((type (eval (second arg)))
         (default (command-argument-default arg))
         (strings (command-argument-completions type)))
    (loop for string in strings
          for suggestion =
            (handler-case
                (make-suggestion
                 :value (parse-command-argument type string default
                                                :frame frame)
                 :label string
                 :kind :command-argument)
              (error () nil))
          when suggestion
            collect suggestion)))

(defun command-argument-promptable-p (command)
  "COMMAND 的所有必填参数都有补全候选时返回 T。"
  (let ((args (command-required-args command)))
    (and args
         (every (lambda (arg)
                  (handler-case
                      (not (null (command-argument-completions
                                  (eval (second arg)))))
                    (error () nil)))
                args))))

(defun prompt-command-arguments (args collected command frame)
  "逐个用 chooser 取 ARGS；取完执行 COMMAND。成功打开第一张卡返回 T。"
  (if (null args)
      (progn
        (eikonal.clim:execute-frame-command frame
                                            (cons command collected))
        (display-message "~a" (command-name command))
        t)
      (destructuring-bind (name ptype &rest options) (first args)
        (declare (ignore options))
        (let* ((suggestions (command-argument-suggestions (first args) frame))
               (source (make-prompt-source
                        :name (format nil "~a" name)
                        :kind :command-argument
                        :items suggestions
                        :actions
                        (list
                         (list :name "Next"
                               :command
                               (lambda (values session)
                                 (declare (ignore session))
                                 (prompt-command-arguments
                                  (rest args)
                                  (append collected (list (first values)))
                                  command frame))))))
               (session (make-prompt-session :sources (list source))))
          (choose-from-prompt
           session
           :eyebrow "Argument"
           :title (format nil "~a" name)
           :filter-p t)))))

(defun start-command-argument-prompt (command frame)
  "命令的必填参数都能从候选里选、且有 overlay 宿主时，开参数 prompt。"
  (when (and frame
             (extended-command-overlay-parent frame)
             (command-argument-promptable-p command))
    (prompt-command-arguments (command-required-args command)
                              '() command frame)))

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
         (table eikonal.clim.esa.frame:applicable-command-table)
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
                 (unless (start-command-argument-prompt command frame)
                   (multiple-value-bind (arguments arguments-cancelled-p)
                       (read-command-arguments pane command)
                     (if arguments-cancelled-p
                         (display-message "取消。")
                         (progn
                           (eikonal.clim:execute-frame-command
                            frame (cons command arguments))
                           (display-message "~a" name)))))))
          (setf finished-p t))
      (unless finished-p
        (clear-minibuffer-prompt)))))

;;; M-x 绑在**本树的** global-table（`base/global-command-table.lisp`，它继承
;;; `eikonal.clim.esa.standard-key-bindings:global-table`）。子表自己的按键先查，所以这条盖掉 ESA 那条走 ACCEPT 的
;;; `COM-EXTENDED-COMMAND`。`SET-KEY` 对带 `:meta` 的手势还会顺带补上 `ESC x`
;;; （见它的注释），Emacs 里那也是 M-x。
(eikonal.editor.base:define-user-command (execute-extended-command :from com-execute-extended-command
                                            :name "Execute extended command (M-x)"
                                            :command-table global-table) ()
  "用户入口：M-x 命令选择器。")

(set-key 'execute-extended-command 'global-table '((#\x :meta)))
