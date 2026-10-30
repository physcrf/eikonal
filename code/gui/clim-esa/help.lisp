;;; 帮助系统（仿 Emacs 的 C-h）：帮助缓冲区、可点的帮助链接，以及
;;; describe-function / describe-variable / describe-key / describe-bindings /
;;; describe-mode / apropos / where-is / view-lossage 这些命令。
;;;
;;; 设计照 Emacs 的三层来：
;;;
;;;   1. 按键层：C-h 是一个前缀，`C-h f` / `C-h v` / `C-h k` …… 各开一条命令；
;;;   2. 展示层：帮助内容写进一块只读的 `*Help*` 缓冲区，命令名、变量名、模式名、
;;;      文件位置都是 CLIM presentation —— 鼠标点、RET 跟随都走同一条 FOLLOW 路；
;;;   3. 导航层：一个帮助缓冲区记着自己的主题与前进/后退栈，`l` / `r` 像 Emacs 的
;;;      help-mode 一样回退、前进；`TAB` / `S-TAB` 在链接之间走，`q` 关掉这块帮助。
;;;
;;; 本文件不新增第二套命令发现机制：命令名与文档直接问 CLIM 的命令表与 Common Lisp 的
;;; `DOCUMENTATION`，命令来源问 `EIKONAL.EDITOR.BASE` 的 COMMAND-SOURCE 注册表。于是
;;; 「M-x 里看得见的命令」与「C-h f 能补全、能描述的命令」是同一份东西。
;;;
;;; 已知边界（写在这里，免得以后误以为漏了）：
;;;   * 没有 Info 阅读器：`C-h i` 不绑，帮助总览里也不假装有；
;;;   * `C-h l` 只记命令循环收到的键。迷你缓冲里的正文由 READ-MINIBUFFER-LINE 自己
;;;     读，不经过 PROCESS-GESTURE，所以打过的一行字不会出现在 lossage 里；
;;;   * 帮助链接是缓冲区装饰（`BASE:DECORATIONS` 的 `:PRESENTATION`），不是 Emacs 的
;;;     text properties；编辑帮助缓冲区被只读模式挡在门外，所以链接的位置不会漂。
(cl:in-package #:eikonal.editor.base)

;;; ---------------------------------------------------------------------------
;;; 帮助自己的命令表与模式
;;; ---------------------------------------------------------------------------

(eikonal.clim:define-command-table help-table
  :inherit-from (fundamental-table))

(base:define-mode help-mode
    (:description "Help"
     :lighter "Help"
     :priority 10
     :command-table 'help-table)
  nil)

;;; ---------------------------------------------------------------------------
;;; 帮助链接：一个可点的目标，不是一个字符串
;;; ---------------------------------------------------------------------------

(defstruct (help-link (:constructor make-help-link (target)))
  "帮助缓冲区里一段可点文字的目标。

TARGET 是一个「主题」plist，例如 `(:function com-find-file)`、`(:mode ,mode)`、
`(:key ,command-table ,sequence)`、`(:source #p\"...\" 120)`。跟随时由
`HELP-FOLLOW` 按第一个键分派。"
  (target nil :read-only t))

(eikonal.clim:define-presentation-type help-link () :inherit-from t)

(defstruct (help-span (:constructor make-help-span
                                    (start-line start-column end-line end-column link)))
  "帮助缓冲区里一段链接的坐标与目标。区间是半开的 [START, END)。"
  (start-line 0 :read-only t)
  (start-column 0 :read-only t)
  (end-line 0 :read-only t)
  (end-column 0 :read-only t)
  (link nil :read-only t))

(defstruct (help-binding (:constructor make-help-binding (sequence item table)))
  "命令表里的一条按键绑定：手势序列、CLIM 菜单项、以及这条绑定所在的表。"
  (sequence '() :read-only t)
  (item nil :read-only t)
  (table nil :read-only t))

;;; ---------------------------------------------------------------------------
;;; 帮助内容的拼装：先攒 chunks，再一次性写进缓冲区
;;; ---------------------------------------------------------------------------
;;;
;;; 不边写边加装饰：链接的起止坐标要等到字符真正落进 Cluffer 之后才知道，而
;;; `ADD-DECORATION` 要的是 (行, 列)。先写文字、后补装饰，坐标只算一次。

(defstruct (help-output (:constructor make-help-output ()))
  (chunks '()))

(defun help-out-text (out string)
  "往 OUT 追加一段普通文字。"
  (when (and string (plusp (length string)))
    (push (list :text string) (help-output-chunks out)))
  out)

(defun help-out-line (out &optional (string ""))
  "往 OUT 追加一行（STRING 可以为空，只剩换行）。"
  (help-out-text out string)
  (help-out-text out (string #\Newline))
  out)

(defun help-out-format (out control &rest args)
  "按 FORMAT 往 OUT 追加文字（不自动换行）。"
  (help-out-text out (apply #'format nil control args)))

(defun help-out-link (out label target)
  "往 OUT 追加一段可点文字 LABEL，目标是 TARGET 这个主题 plist。"
  (push (list :link label target) (help-output-chunks out))
  out)

(defun help-out-title (out title)
  "写一个标题：文字进 :TITLE 块（rich-text 的 help-title face），下划线是普通文字。"
  (when (and title (plusp (length title)))
    (push (list :title title) (help-output-chunks out)))
  (help-out-text out (string #\Newline))
  (help-out-line out (make-string (length title) :initial-element #\=))
  (help-out-line out "")
  out)

(defun help-out-error (out string)
  "写一段错误色文字（用 rich-text 的 :error face，不另造颜色表）。"
  (when (and string (plusp (length string)))
    (push (list :error string) (help-output-chunks out)))
  out)

(defun help-out-field (out label value)
  "写一行 `  标签：值`。"
  (help-out-format out "  ~a：~a~%" label value)
  out)

(defun help-split-lines (text)
  "按换行切分 TEXT；保留空行（末尾没有换行时最后一段也保留）。"
  (loop with start = 0
        for newline = (position #\Newline text :start start)
        collect (subseq text start newline)
        while newline
        do (setf start (1+ newline))))

(defun help-string-indent (line)
  "LINE 的前导空格/制表符数；全空行给 NIL（不参与缩进计算）。"
  (when (plusp (length (string-trim '(#\Space #\Tab) line)))
    (or (position-if-not (lambda (char)
                           (member char '(#\Space #\Tab) :test #'char=))
                         line)
        (length line))))

(defun help-dedent (text)
  "把文档字符串按公共缩进左移，再去掉首尾空行。

CL 的文档字符串通常是「第一行顶格、后面几行缩进两格」。只把后续行按公共缩进左移，
第一行原样保留；这样既不会把排版弄坏，也不会在帮助缓冲区里留下一条深沟。"
  (let* ((lines (help-split-lines text))
         (first (first lines))
         (rest-lines (rest lines))
         (indent (or (loop for line in rest-lines
                           for this = (help-string-indent line)
                           when this minimize this)
                     0))
         (stripped
           (mapcar (lambda (line)
                     (let ((trimmed (string-right-trim '(#\Space #\Tab) line)))
                       (if (and (>= (length trimmed) indent)
                                (plusp (length (string-trim '(#\Space #\Tab)
                                                            trimmed))))
                           (subseq trimmed indent)
                           (string-trim '(#\Space #\Tab) trimmed))))
                   rest-lines))
         (all (append (when (and first
                                 (plusp (length (string-trim '(#\Space #\Tab)
                                                             first))))
                        (list (string-right-trim '(#\Space #\Tab) first)))
                      stripped)))
    (let ((trimmed (reverse all)))
      (loop while (and trimmed
                       (zerop (length (string-trim '(#\Space #\Tab)
                                                   (first trimmed)))))
            do (pop trimmed))
      (nreverse trimmed))))

(defun help-out-doc (out doc &optional (empty "（没有文档字符串）"))
  "把 DOC 写成缩进两格的段落。"
  (help-out-line out "文档：")
  (let ((lines (and doc (help-dedent doc))))
    (if lines
        (dolist (line lines)
          (help-out-format out "  ~a~%" line))
        (help-out-format out "  ~a~%" empty)))
  (help-out-line out "")
  out)

(defun help-symbol-string (symbol)
  "符号在帮助文本里的写法：小写、不带包名（Emacs 的 describe-* 也这样）。"
  (if (symbolp symbol)
      (string-downcase (symbol-name symbol))
      (format nil "~a" symbol)))

(defun help-prin1 (object &key (print-length 30) (print-level 8) (max-chars 4000))
  "把 OBJECT 打印成适合帮助缓冲区的一段字（有上限，坏对象也不让帮助炸掉）。"
  (let ((*print-length* print-length)
        (*print-level* print-level)
        (*print-circle* t)
        (*print-pretty* nil)
        (*print-readably* nil))
    (handler-case
        (let ((string (prin1-to-string object)))
          (if (> (length string) max-chars)
              (concatenate 'string (subseq string 0 max-chars) "…")
              string))
      (error () (format nil "#<~a>" (type-of object))))))

;;; ---------------------------------------------------------------------------
;;; 定义来源：哪个文件的哪一行
;;; ---------------------------------------------------------------------------

#+sbcl
(defun help-line-at-character-offset (path offset)
  "PATH 里字符偏移 OFFSET 的行号（从 1 开始）；算不出给 NIL。"
  (when (and path offset (probe-file path))
    (handler-case
        (with-open-file (in path :direction :input :external-format :utf-8)
          (let ((prefix (make-string (max 0 offset))))
            (let ((read (read-sequence prefix in)))
              (1+ (count #\Newline prefix :end read)))))
      (error () nil))))

#-sbcl
(defun help-line-at-character-offset (path offset)
  (declare (ignore path offset))
  nil)

(defun help-definition-source (thing)
  "THING（函数、类、包）的定义来源；SBCL 之外或拿不到时给 NIL。"
  #+sbcl
  (handler-case (sb-introspect:find-definition-source thing)
    (error () nil))
  #-sbcl
  (declare (ignore thing))
  #-sbcl
  nil)

(defun help-source-info (thing)
  "THING 的来源：返回 (VALUES 路径 字符偏移 行号)；没有就给 NIL。

只有真的拿到了路径才算「有来源」；`SB-INTROSPECT` 对没编译调试信息的函数会给出
路径 NIL 的结构，那种不拿来骗人。"
  #+sbcl
  (let ((source (help-definition-source thing)))
    (when source
      (let ((path (ignore-errors
                    (sb-introspect:definition-source-pathname source)))
            (offset (ignore-errors
                      (sb-introspect:definition-source-character-offset source))))
        (when path
          (values path offset (and offset (help-line-at-character-offset path offset)))))))
  #-sbcl
  (declare (ignore thing))
  #-sbcl
  nil)

(defun help-command-source-line (symbol)
  "在命令来源文件里找 SYMBOL 的定义行（从 1 开始）；找不到给 NIL。

**为什么不直接用 `SB-INTROSPECT` 的行号**：`DEFINE-COMMAND` 里的 `DEFUN` 是宏展开
生成的，SBCL 给函数对象记的来源会落到那个文件最后一个顶层形式附近（实测
`com-find-file` 指向 `com-refresh-read-only` 的末行）。命令来源注册表记的是**顶层
`DEFINE-COMMAND` 形式**的文件；这里在那个文件里按「含 DEFINE 与符号名」找行，反而准。"
  (let ((path (ignore-errors (command-source-string symbol))))
    (when path
      (handler-case
          (with-open-file (in path :direction :input :external-format :utf-8)
            (loop for line = (read-line in nil nil)
                  for number from 1
                  while line
                  for lower = (string-downcase line)
                  when (and (search (string-downcase (symbol-name symbol)) lower)
                            (or (search "define-" lower)
                                (search "defun" lower)))
                    return number))
        (error () nil)))))

(defun help-symbol-source-info (symbol &key (kind :any))
  "SYMBOL 的来源；按 KIND 选一个「东西」去问内省。

命令优先问 COMMAND-SOURCE 注册表（顶层 DEFINE-COMMAND 的所在文件，见
HELP-COMMAND-SOURCE-LINE）；其余函数走函数对象、类/模式走类对象。"
  (let ((command-source (and (member kind '(:function :anything :any) :test #'eq)
                             (ignore-errors (command-source-string symbol)))))
    (cond
      (command-source
       (values command-source nil (help-command-source-line symbol)))
      (t
       (let ((thing (case kind
                      (:function (and (fboundp symbol) (symbol-function symbol)))
                      (:class (find-class symbol nil))
                      (:mode (find-class symbol nil))
                      (otherwise
                       (cond ((fboundp symbol) (symbol-function symbol))
                             ((find-class symbol nil))
                             (t nil))))))
         (when thing (help-source-info thing)))))))

(defun help-out-source (out symbol &key (kind :any))
  "给 SYMBOL 写一行「定义于」；有来源就把它做成可点的链接。"
  (multiple-value-bind (path offset line)
      (help-symbol-source-info symbol :kind kind)
    (cond (path
           (help-out-text out "  定义于：")
           (help-out-link out (format nil "~a~@[:~a~]"
                                      (file-namestring path) line)
                          (list :source path offset line))
           (help-out-format out "（~a）~%" (namestring path)))
          ((and (eq kind :function) (command-source-string symbol))
           (help-out-field out "定义于" (command-source-string symbol)))
          (t
           (help-out-field out "定义于" "（SBCL 没有记录来源）"))))
  out)

#+sbcl
(defun help-function-signature (symbol)
  "SYMBOL 的 lambda list，写成可读的一行；拿不到给 NIL。"
  (when (fboundp symbol)
    (handler-case
        (let ((lambda-list (sb-introspect:function-lambda-list
                            (symbol-function symbol))))
          (format nil "~s" lambda-list))
      (error () nil))))

#-sbcl
(defun help-function-signature (symbol)
  (declare (ignore symbol))
  nil)

;;; ---------------------------------------------------------------------------
;;; 命令、变量、符号的候选与查找
;;; ---------------------------------------------------------------------------

(defun help-packages ()
  "帮助系统搜索用的包：本编辑器自己的包（名字以 EIKONAL 开头）。

刻意不把 CL / CLIM 的几万个符号倒进补全表：C-h f 是编辑器的帮助，先把自己的命令
说清楚；要描述 CLIM 函数时仍然可以敲包限定名（`clim:draw-line*`）。"
  (remove-if-not (lambda (package)
                   (let ((name (package-name package)))
                     (and (>= (length name) 7)
                          (string= "EIKONAL" name :end2 7))))
                 (list-all-packages)))

(defun help-command-tables ()
  "所有值得查命令的表（含各模式自带的那张）。

按名字找而不是按包内变量引用：本文件加载时，FUNDAMENTAL-TABLE 在另一个系统里，
COMPLETION-TABLE 甚至还没定义；运行时它们都在。"
  (let ((tables '()))
    (labels ((add (designator)
               (let ((table (ignore-errors
                              (eikonal.clim:find-command-table designator
                                                              :errorp nil))))
                 (when (and table (not (member table tables :test #'eq)))
                   (push table tables)))))
      (dolist (name '("GLOBAL-TABLE" "MOTION-TABLE" "HELP-TABLE"
                      "CHAT-INPUT-TABLE" "CHAT-TRANSCRIPT-TABLE"
                      "COMPLETION-TABLE" "PACKAGE-MENU-TABLE"
                      "DOCUMENT-WINDOW"))
        (multiple-value-bind (symbol status)
            (find-symbol name "EIKONAL.EDITOR.BASE")
          (when (and symbol (member status '(:external :internal)))
            (add symbol))))
      (multiple-value-bind (symbol status)
          (find-symbol "FUNDAMENTAL-TABLE" "EIKONAL.EDITOR.FUNDAMENTAL-VIEW")
        (when (and symbol (member status '(:external :internal)))
          (add symbol)))
      (dolist (mode (base:all-registered-modes))
        (let ((designator (ignore-errors (base:mode-command-table mode))))
          (when designator (add designator)))))
    (nreverse tables)))

(defun help-command-display-name (symbol)
  "命令 SYMBOL 在任意一张表里的显示名；不是命令或没有显示名时给 NIL。"
  (loop for table in (help-command-tables)
        for name = (ignore-errors
                     (eikonal.clim:command-line-name-for-command
                      symbol table :errorp nil))
        when (and name (stringp name) (plusp (length name)))
          return name))

(defun help-command-user-name (symbol)
  "用户看到的命令名：优先用命令表的 :NAME，否则去掉内部 COM- 前缀。

命令符号本身仍保留 COM-，只用于实现/来源；M-x、菜单、C-h b/k/f/w/a 都显示这一层。
"
  (or (help-command-display-name symbol)
      (command-name symbol)))

(defun help-command-symbol-p (symbol)
  "SYMBOL 是不是一条已登记/已入表的命令。"
  (and (symbolp symbol)
       (or (nth-value 1 (gethash symbol *command-sources*))
           (not (null (help-command-display-name symbol))))))

(defun help-all-commands ()
  "所有已知命令符号（注册表 + 各命令表的显示名）。"
  (let ((commands '()))
    (maphash (lambda (symbol source)
               (declare (ignore source))
               (when (command-visible-p symbol)
                 (pushnew symbol commands :test #'eq)))
             *command-sources*)
    (dolist (table (help-command-tables))
      (ignore-errors
       (eikonal.clim:map-over-command-table-names
        (lambda (name command)
          (declare (ignore name))
          (when (and (symbolp command)
                     (command-visible-p command))
            (pushnew command commands :test #'eq)))
        table)))
    (nreverse commands)))

(defun help-command-name-candidates ()
  "C-h f / C-h w / C-h a 的补全候选：显示名优先，符号名也收。"
  (let ((names '()))
    (dolist (table (help-command-tables))
      (ignore-errors
       (dolist (name (command-line-names-of-table table))
         (pushnew name names :test #'string-equal))))
    (dolist (command (help-all-commands))
      (pushnew (help-command-user-name command) names :test #'string-equal)
      ;; C-h f 也接受 M-x 风格的名字（find-file），所以补全里两种都列。
      (pushnew (command-name command) names :test #'string-equal))
    (sort names #'string-lessp)))

(defun help-function-name-candidates ()
  "C-h f 的补全候选：命令名 + 本编辑器包里非命令的函数符号。

命令不在这里按 COM- 符号名出现；它们的用户名字由 HELP-COMMAND-NAME-CANDIDATES
提供（显示名或去掉 COM- 的 M-x 名）。
"
  (let ((names (help-command-name-candidates)))
    (dolist (package (help-packages))
      (do-symbols (symbol package)
        (when (and (eq (symbol-package symbol) package)
                   (fboundp symbol)
                   (not (help-command-symbol-p symbol)))
          (pushnew (symbol-name symbol) names :test #'string-equal))))
    (sort names #'string-lessp)))

(defun help-variable-name-candidates ()
  "C-h v 的补全候选：本编辑器包里所有有值或带变量文档的符号。"
  (let ((names '()))
    (dolist (package (help-packages))
      (do-symbols (symbol package)
        (when (and (eq (symbol-package symbol) package)
                   (or (boundp symbol)
                       (documentation symbol 'variable)))
          (pushnew (symbol-name symbol) names :test #'string-equal))))
    (sort names #'string-lessp)))

(defun help-symbol-name-candidates ()
  "C-h o 的补全候选：本编辑器包里能说的符号（函数、变量、类、模式）。

命令用用户可见名字（显示名 / 去掉 COM-），不把 COM- 前缀倒进补全表。
"
  (let ((names (help-command-name-candidates)))
    (dolist (package (help-packages))
      (do-symbols (symbol package)
        (when (and (eq (symbol-package symbol) package)
                   (not (help-command-symbol-p symbol))
                   (or (fboundp symbol)
                       (boundp symbol)
                       (find-class symbol nil)
                       (base:find-mode symbol)))
          (pushnew (symbol-name symbol) names :test #'string-equal))))
    (sort names #'string-lessp)))

(defun help-parse-qualified-name (name)
  "把 `包:符号` / `包::符号` 读成符号；不是限定名或包不存在时给 NIL。"
  (let ((colon (position #\: name)))
    (when colon
      (let* ((double (and (< (1+ colon) (length name))
                          (char= (char name (1+ colon)) #\:)))
             (start (+ colon (if double 2 1)))
             (package-name (subseq name 0 colon))
             (symbol-name (subseq name start))
             (package (find-package (string-upcase package-name))))
        (when (and package (plusp (length symbol-name)))
          (multiple-value-bind (symbol status)
              (find-symbol (string-upcase symbol-name) package)
            (when status symbol)))))))

(defun help-symbol-satisfies-p (symbol kind)
  "SYMBOL 是否满足 KIND（:function / :variable / :mode / :any）。"
  (case kind
    (:function (fboundp symbol))
    (:variable (or (boundp symbol)
                   (documentation symbol 'variable)))
    (:mode (not (null (base:find-mode symbol))))
    (otherwise (or (fboundp symbol)
                   (boundp symbol)
                   (find-class symbol nil)
                   (base:find-mode symbol)))))

(defun help-find-symbol (name &key (kind :any) (frame eikonal.clim:*application-frame*))
  "按用户敲的 NAME 找一个符号；找不着给 NIL。

顺序照顾 Emacs 的手感：先认 M-x 里的**显示名**（\"Find file\"），再认包限定名，
最后在编辑器自己的包里按符号名找。"
  (let* ((name (string-trim '(#\Space #\Tab #\Return #\Newline) name))
         (table (or (and frame
                         (ignore-errors (frame:find-applicable-command-table frame)))
                    (ignore-errors (eikonal.clim:find-command-table
                                    'global-table :errorp nil)))))
    (when (plusp (length name))
      (or (let ((command (and table
                              (ignore-errors
                                (find-command-by-name name table)))))
            (and command
                 (help-symbol-satisfies-p command kind)
                 command))
          (help-parse-qualified-name name)
          (loop for package in (help-packages)
                do (multiple-value-bind (symbol status)
                       (find-symbol (string-upcase name) package)
                     (when (and status
                                (help-symbol-satisfies-p symbol kind))
                       (return-from help-find-symbol symbol))))
          (loop for package in (help-packages)
                do (do-symbols (symbol package)
                     (when (and (eq (symbol-package symbol) package)
                                (string-equal (symbol-name symbol) name)
                                (help-symbol-satisfies-p symbol kind))
                       (return-from help-find-symbol symbol))))))))

(defun help-symbol-at-point ()
  "当前光标所在的符号名（用于 C-h f/v 的默认值）；没有就给 NIL。"
  (let* ((buffer (current-buffer))
         (point (and buffer (ignore-errors (edit:point buffer)))))
    (when point
      (let* ((items (eikonal.cluffer:items (eikonal.cluffer:line point)))
             (column (eikonal.cluffer:cursor-position point))
             (symbol-char-p
               (lambda (char)
                 (and (characterp char)
                      (or (alphanumericp char)
                          (find char "-*/+_%<>=!?.:&~^" :test #'char=))))))
        (flet ((at (index)
                 (and (>= index 0) (< index (length items))
                      (funcall symbol-char-p (aref items index)))))
          (let ((start column) (end column))
            (loop while (at (1- start)) do (decf start))
            (loop while (at end) do (incf end))
            (when (< start end)
              (coerce (subseq items start end) 'string))))))))

(defun help-read-name (prompt candidates &key default allow-empty)
  "在迷你缓冲里读一个名字；空输入取 DEFAULT，Escape/空且无默认给 NIL。

ALLOW-EMPTY 为真时空串是合法输入（apropos 的空正则匹配所有东西）。"
  (let* ((frame eikonal.clim:*application-frame*)
         (pane (eikonal.clim:frame-standard-input frame))
         (default-string (and default (string default))))
    (multiple-value-bind (line cancelled-p)
        (read-minibuffer-line pane prompt
                              :default default-string
                              :completions candidates)
      (cond
        (cancelled-p
         (mini:display-message "取消。")
         nil)
        (t
         ;; 读完把提示擦掉；调用方接着会显示帮助页或自己的结果。
         (mini:display-message "")
         (let ((trimmed (string-trim '(#\Space #\Tab) (or line ""))))
           (cond ((plusp (length trimmed)) trimmed)
                 (default-string default-string)
                 (allow-empty "")
                 (t nil))))))))

;;; ---------------------------------------------------------------------------
;;; 命令表的按键扫描与手势格式
;;; ---------------------------------------------------------------------------

(defun help-gesture-parts (gesture)
  "把手势写成 (VALUES 键 修饰键表)。"
  (if (consp gesture)
      (values (first gesture)
              (remove-if-not #'keywordp (rest gesture)))
      (values gesture '())))

(defun help-char-key-name-equal (char name)
  "字符 CHAR 与键名 NAME 是不是同一个物理键（Return/Escape/Tab 这些别名）。"
  (and (characterp char)
       (symbolp name)
       (let ((name (string-upcase (symbol-name name))))
         (or (and (char= char #\Escape) (string= name "ESCAPE"))
             (and (char= char #\Return)
                  (member name '("RETURN" "NEWLINE" "ENTER" "KP-ENTER")
                          :test #'string=))
             (and (char= char #\Newline)
                  (member name '("RETURN" "NEWLINE" "ENTER" "KP-ENTER")
                          :test #'string=))
             (and (char= char #\Tab)
                  (member name '("TAB" "ISO-LEFT-TAB" "BACKTAB")
                          :test #'string=))
             (and (char= char #\Backspace)
                  (member name '("BACKSPACE" "RUBOUT") :test #'string=))
             (and (char= char #\Rubout)
                  (member name '("BACKSPACE" "RUBOUT") :test #'string=))
             (and (char= char #\Space)
                  (member name '("SPACE" "SPC") :test #'string=))))))

(defun help-key-equal (a b)
  "两个键（字符或键名）是不是同一个键。"
  (cond ((and (characterp a) (characterp b))
         (char-equal a b))
        ((and (symbolp a) (symbolp b))
         (string-equal (symbol-name a) (symbol-name b)))
        ((and (characterp a) (symbolp b))
         (help-char-key-name-equal a b))
        ((and (symbolp a) (characterp b))
         (help-char-key-name-equal b a))
        (t (equal a b))))

(defun help-modifiers-equal (a b character-key-p)
  "两组修饰键是否相同。字符键忽略 Shift —— 大小写已经由 CHAR-EQUAL 认过。"
  (let ((a (if character-key-p (remove :shift a) a))
        (b (if character-key-p (remove :shift b) b)))
    (and (= (length a) (length b))
         (every (lambda (modifier) (member modifier b :test #'eq)) a))))

(defun help-gesture-equal (a b)
  "两个手势（可能带修饰键）是否相同。"
  (multiple-value-bind (key-a modifiers-a) (help-gesture-parts a)
    (multiple-value-bind (key-b modifiers-b) (help-gesture-parts b)
      (and (help-key-equal key-a key-b)
           (help-modifiers-equal modifiers-a modifiers-b
                                 (or (characterp key-a)
                                     (characterp key-b)))))))

(defun help-sequence-equal (a b)
  "两串手势是否相同。"
  (and (= (length a) (length b))
       (every #'help-gesture-equal a b)))

(defun help-sequence-prefix-p (prefix sequence)
  "PREFIX 是不是 SEQUENCE 的前缀。"
  (and (<= (length prefix) (length sequence))
       (every #'help-gesture-equal prefix sequence)))

(defparameter +help-gesture-name-strings+
  '((:select . "<mouse-1>")
    (:describe-chat-message . "S-<mouse-1>")
    (:add-cursor . "C-S-<mouse-1>")
    (:increase-font-size . "C-<wheel-up>")
    (:decrease-font-size . "C-<wheel-down>"))
  "CLIM gesture name 到 Emacs 风格写法的映射（鼠标/滚轮）。")

(defparameter +help-key-name-strings+
  '((:return . "RET") (:newline . "RET") (:linefeed . "RET")
    (:escape . "ESC") (:tab . "TAB") (:backspace . "BS") (:delete . "DEL")
    (:rubout . "DEL") (:space . "SPC")
    (:left . "<left>") (:right . "<right>") (:up . "<up>") (:down . "<down>")
    (:home . "<home>") (:end . "<end>") (:prior . "<prior>") (:next . "<next>")
    (:page-up . "<prior>") (:page-down . "<next>")
    (:insert . "<insert>") (:menu . "<menu>") (:help . "<help>"))
  "键名到 Emacs 风格的写法；没列到的键名退化成 `<name>`。")

(defun help-character-string (char)
  "把字面字符写成 Emacs 风格的一小段（SPC / RET / TAB / 普通字符）。"
  (cond ((char= char #\Space) "SPC")
        ((char= char #\Tab) "TAB")
        ((or (char= char #\Return) (char= char #\Newline)) "RET")
        ((or (char= char #\Backspace) (char= char #\Rubout)) "DEL")
        ((char= char #\Escape) "ESC")
        ((graphic-char-p char) (string char))
        (t (or (char-name char) (string char)))))

(defun help-key-name-string (name)
  "把键名符号写成 Emacs 风格的一小段。"
  (let ((known (cdr (assoc name +help-key-name-strings+ :test #'eq))))
    (or known
        (cdr (assoc name +help-gesture-name-strings+ :test #'eq))
        (let ((symbol-name (string-upcase (symbol-name name))))
          (if (and (> (length symbol-name) 1)
                   (char= (char symbol-name 0) #\F)
                   (every #'digit-char-p (subseq symbol-name 1)))
              (format nil "<~a>" (string-downcase symbol-name))
              (format nil "<~a>" (string-downcase symbol-name)))))))

(defun help-modifier-prefix (modifiers)
  "修饰键表 → `C-` / `M-` / `S-` / `s-` / `H-` 拼起来的前缀。"
  (with-output-to-string (stream)
    (dolist (pair '((:control . "C-") (:meta . "M-") (:shift . "S-")
                    (:super . "s-") (:hyper . "H-")))
      (when (member (car pair) modifiers :test #'eq)
        (princ (cdr pair) stream)))))

(defun help-gesture-string (gesture)
  "一个手势的显示名：`(#\\x :control)` → `C-x`，`(:left)` → `<left>`。"
  (multiple-value-bind (key modifiers) (help-gesture-parts gesture)
    (concatenate 'string
                 (help-modifier-prefix modifiers)
                 (cond ((characterp key) (help-character-string key))
                       ((symbolp key) (help-key-name-string key))
                       (t (format nil "~a" key))))))

(defun help-sequence-string (sequence)
  "一串手势的显示名：`C-x C-f`。"
  (format nil "~{~a~^ ~}" (mapcar #'help-gesture-string sequence)))

(defun help-gesture-spec (gesture)
  "把真实的键盘事件规整成命令表里那种手势写法 `(键 :control ...)`。"
  (cond
    ((typep gesture 'eikonal.clim:keyboard-event)
     (let* ((char (eikonal.clim:keyboard-event-character gesture))
            (name (eikonal.clim:keyboard-event-key-name gesture))
            (modifiers (ignore-errors
                         (eikonal.clim:event-modifier-state gesture)))
            (key (cond ((and char (graphic-char-p char)) char)
                       (name name)
                       (t char))))
       (append (list key)
               (loop for modifier in '(:control :meta :shift :super :hyper)
                     when (and modifiers
                               (logtest modifiers
                                        (eikonal.clim:make-modifier-state
                                         modifier)))
                       collect modifier))))
    ((or (characterp gesture) (symbolp gesture))
     (list gesture))
    (t nil)))

(defun help-table-bindings (designator)
  "DESIGNATOR 这张表（含继承）里所有叶子按键绑定，按 CLIM 的查找顺序。

前缀子表自己也是 CLIM 的菜单项；这里递归进去，把 `C-x` 与 `C-f` 拼回 `C-x C-f`。
子表不再沿父表走：`ENSURE-SUBTABLE` 给子表的默认父表是 global-table，沿下去会把
全局键错拼成 `C-x C-…` 这种不存在的序列。"
  (let ((root (ignore-errors
                (eikonal.clim:find-command-table designator :errorp nil)))
        (bindings '())
        (seen '()))
    (when root
      (labels ((walk (table prefix inheritp)
                 (unless (member (cons table prefix) seen :test #'equal)
                   (push (cons table prefix) seen)
                   (when inheritp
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
                                    (ignore-errors
                                      (eikonal.clim:command-menu-item-value item))))
                              (when subtable
                                (walk subtable sequence nil)))
                            (push (make-help-binding sequence item root) bindings))))
                    table :inherited nil))))
        (walk root '() t)))
    ;; 同一个序列可能从自己的表和父表各来一条；保留先遍历到的那条（查找顺序靠前）。
    (let ((result '()) (sequences '()))
      (dolist (binding (nreverse bindings) (nreverse result))
        (unless (find (help-binding-sequence binding) sequences
                      :test #'help-sequence-equal)
          (push (help-binding-sequence binding) sequences)
          (push binding result))))))

(defun help-binding-command (binding)
  "这条绑定指向的命令符号；`:function` / `:action` / 前缀项给 NIL。"
  (let* ((item (help-binding-item binding))
         (value (and item (eikonal.clim:command-menu-item-value item))))
    (when (and item
               (eq (eikonal.clim:command-menu-item-type item) :command))
      (if (consp value) (first value) value))))

(defun help-find-binding (sequence bindings)
  "BINDINGS 里序列正好是 SEQUENCE 的那条；没有给 NIL。"
  (find-if (lambda (binding)
             (help-sequence-equal sequence (help-binding-sequence binding)))
           bindings))

(defun help-command-bindings (symbol)
  "命令 SYMBOL 在**所有已知命令表**里的按键（去重，按出现顺序）。"
  (let ((result '()) (sequences '()))
    (dolist (table (help-command-tables) (nreverse result))
      (dolist (binding (help-table-bindings table))
        (when (eq (help-binding-command binding) symbol)
          (unless (find (help-binding-sequence binding) sequences
                        :test #'help-sequence-equal)
            (push (help-binding-sequence binding) sequences)
            (push binding result)))))))

(defun help-out-command-keys (out symbol)
  "给命令 SYMBOL 写一行按键；每条键都可以点进 describe-key。"
  (let ((bindings (ignore-errors (help-command-bindings symbol))))
    (cond (bindings
           (help-out-text out "  按键：")
           (loop for binding in bindings
                 for firstp = t then nil
                 do (unless firstp (help-out-text out "、"))
                    (help-out-link out
                                   (help-sequence-string
                                    (help-binding-sequence binding))
                                   (list :key (help-binding-table binding)
                                         (help-binding-sequence binding))))
           (help-out-line out ""))
          ((help-command-symbol-p symbol)
           (help-out-field out "按键" "（没有绑定；可以用 M-x）"))
          (t nil)))
  out)

;;; ---------------------------------------------------------------------------
;;; 主题渲染
;;; ---------------------------------------------------------------------------

(defun help-out-function-summary (out symbol &key (heading "命令"))
  "把 SYMBOL 作为函数/命令写进 OUT。"
  (let ((commandp (help-command-symbol-p symbol))
        (user-name (and (help-command-symbol-p symbol)
                        (help-command-user-name symbol)))
        (doc (documentation symbol 'function))
        (signature (help-function-signature symbol)))
    (help-out-title out (format nil "帮助：~a"
                                (or user-name (help-symbol-string symbol))))
    (help-out-field out (if commandp heading "函数")
                    (or user-name (help-symbol-string symbol)))
    (help-out-field out "所属包" (or (and (symbol-package symbol)
                                          (package-name (symbol-package symbol)))
                                    "（没有包）"))
    (when signature
      (help-out-field out "签名" signature))
    (help-out-source out symbol :kind :function)
    (help-out-command-keys out symbol)
    (help-out-line out "")
    (help-out-doc out doc)
    symbol))

(defun help-out-variable-summary (out symbol)
  "把 SYMBOL 作为变量写进 OUT。"
  (help-out-title out (format nil "帮助：~a" (help-symbol-string symbol)))
  (help-out-field out "变量" (help-symbol-string symbol))
  (help-out-field out "所属包" (or (and (symbol-package symbol)
                                        (package-name (symbol-package symbol)))
                                  "（没有包）"))
  (when (constantp symbol)
    (help-out-field out "属性" "常量"))
  (if (boundp symbol)
      (help-out-format out "  当前值：~a~%" (help-prin1 (symbol-value symbol)))
      (help-out-field out "当前值" "（未绑定）"))
  (help-out-source out symbol :kind :anything)
  (help-out-line out "")
  (help-out-doc out (documentation symbol 'variable)
                "（没有变量文档字符串）")
  symbol)

(defun help-out-class-summary (out symbol)
  "把 SYMBOL 作为类写进 OUT；不是类给 NIL。"
  (let ((class (find-class symbol nil)))
    (when class
      (help-out-title out (format nil "帮助：类 ~a" (help-symbol-string symbol)))
      (help-out-field out "类" (string-downcase (symbol-name (class-name class))))
      (help-out-format out "  直接超类：~{~a~^、~}~%"
                       (mapcar #'class-name
                               (ignore-errors
                                 (sb-mop:class-direct-superclasses class))))
      (let ((slots (ignore-errors (sb-mop:class-direct-slots class))))
        (when slots
          (help-out-format out "  直接槽：~{~a~^、~}~%"
                           (mapcar (lambda (slot)
                                     (sb-mop:slot-definition-name slot))
                                   slots))))
      (help-out-source out symbol :kind :class)
      (help-out-line out "")
      (let ((doc (or (ignore-errors (documentation class t))
                     (ignore-errors (documentation symbol 'type)))))
        (help-out-doc out doc "（没有类文档）"))
      class)))

(defun help-out-mode-summary (out mode buffer)
  "把 MODE（在 BUFFER 上）写进 OUT。"
  (let ((name (base:mode-name mode))
        (description (base:mode-description mode))
        (source (base:mode-source mode))
        (minor-modes (and buffer (base:active-minor-modes buffer))))
    (help-out-title out (format nil "帮助：模式 ~a" name))
    (help-out-field out "模式" (if description
                                    (format nil "~a（~a）" name description)
                                    (format nil "~a" name)))
    (help-out-field out "种类" (if (typep mode 'base:minor-mode)
                                   "minor mode"
                                   "major mode"))
    (help-out-field out "类" (format nil "~a" (class-name (class-of mode))))
    (when (base:mode-parent mode)
      (help-out-text out "  父模式：")
      (help-out-link out (base:mode-name (base:mode-parent mode))
                     (list :mode (base:mode-parent mode) buffer))
      (help-out-line out ""))
    (help-out-field out "priority" (base:mode-priority mode))
    (when (base:mode-lighter mode)
      (help-out-field out "lighter" (base:mode-lighter mode)))
    (when (base:mode-state-class mode)
      (help-out-field out "state 类" (base:mode-state-class mode)))
    (when (base:mode-view-class mode)
      (help-out-field out "view 类" (base:mode-view-class mode)))
    (when (base:mode-analyzer-class mode)
      (help-out-field out "analyzer 类" (base:mode-analyzer-class mode)))
    (when (base:mode-comment-syntax mode)
      (help-out-field out "注释前缀" (prin1-to-string
                                      (base:mode-comment-syntax mode))))
    (when (base:mode-view-maker mode)
      (help-out-field out "view-maker"
                      "（还在用函数：已弃用，优先写 :VIEW-CLASS）"))
    (when (base:mode-hook mode)
      (help-out-field out "进入钩子" (base:mode-hook mode)))
    (when (base:mode-leave-hook mode)
      (help-out-field out "离开钩子" (base:mode-leave-hook mode)))
    (when (base:mode-command-table mode)
      (help-out-field out "命令表" (base:mode-command-table mode)))
    (if source
        (let ((path (eikonal.base:source-location-string source)))
          (if path
              (help-out-field out "定义于" path)
              (help-out-field out "定义于" "（SBCL 没有记录来源）")))
        (help-out-field out "定义于" "（没有登记来源）"))
    (let ((variables (remove-duplicates
                      (append (mapcar #'car (base:mode-variables mode))
                              (loop for one in minor-modes
                                    append (mapcar #'car (base:mode-variables one))))
                      :test #'eq)))
      (when (and buffer variables)
        (help-out-line out "")
        (help-out-line out "变量：")
        (dolist (variable variables)
          (multiple-value-bind (value presentp)
              (ignore-errors
                (let ((marker (list :missing)))
                  (let ((value (base:editor-variable buffer variable marker)))
                    (values value (not (eq value marker))))))
            (help-out-format out "  ~a = ~a~%" variable
                             (if presentp
                                 (help-prin1 value)
                                 "（取不到）"))))))
    (when minor-modes
      (help-out-line out "")
      (help-out-line out "开着的 minor mode：")
      (dolist (one minor-modes)
        (help-out-text out "  ")
        (help-out-link out (or (base:mode-description one)
                               (base:mode-name one))
                       (list :mode one buffer))
        (help-out-format out "（~a）~%" (base:mode-name one))))
    (help-out-line out "")
    (if buffer
        (progn
          (help-out-text out "  完整按键表：")
          (help-out-link out "C-h b"
                         (list :bindings (effective-command-table buffer)
                               (ignore-errors (utils:name buffer))))
          (help-out-line out ""))
        (help-out-line out "  没有关联缓冲区，无法列出按键表。"))
    (help-out-doc out (and (symbolp (base:mode-name mode))
                           (documentation (base:mode-name mode) 'function))
                  "（模式没有文档字符串；字段就是它的说明）")
    mode))

(defun help-mode-buffer (mode)
  "MODE 是在哪个缓冲区上被描述的：当前缓冲区优先，其次 FRAME 里任一带着它的缓冲区。

帮助缓冲区本身也可以当上下文（`C-h m` 描述 help-mode 时就要它），所以不再把它排除；
找不到就给 NIL，模式页仍会显示与缓冲区无关的字段。"
  (or (let ((buffer (ignore-errors (current-buffer))))
        (when (and buffer
                   (or (eq (base:buffer-mode buffer) mode)
                       (member mode (base:active-minor-modes buffer)
                               :test #'eq)))
          buffer))
      (find-if (lambda (buffer)
                 (or (eq (base:buffer-mode buffer) mode)
                     (member mode (base:active-minor-modes buffer)
                             :test #'eq)))
               (ignore-errors
                 (frame:buffers eikonal.clim:*application-frame*)))))

(defun help-out-mode-topic (out mode &optional buffer)
  "写一个模式主题；BUFFER 只是为了让「变量当前值」问对地方。"
  (help-out-mode-summary out mode (or buffer (help-mode-buffer mode)))
  mode)

(defun help-show-mode (buffer)
  "C-h m：描述 BUFFER 的主模式与它开着的 minor mode。"
  (let ((mode (and buffer (ignore-errors (base:buffer-mode buffer)))))
    (cond ((null buffer)
           (mini:display-message "没有当前缓冲区。"))
          ((null mode)
           (mini:display-message "这块缓冲区没有 major mode（fundamental 行为）。"))
          (t
           (help-show-topic (list :mode mode buffer))))))

(defun help-out-symbol-summary (out symbol)
  "C-h o：一个符号能说的全说。"
  (let ((anything nil))
    (when (fboundp symbol)
      (help-out-function-summary out symbol :heading "函数")
      (setf anything t))
    (when (or (boundp symbol) (documentation symbol 'variable))
      (help-out-variable-summary out symbol)
      (setf anything t))
    (when (find-class symbol nil)
      (help-out-class-summary out symbol)
      (setf anything t))
    (let ((mode (base:find-mode symbol)))
      (when mode
        (help-out-mode-topic out mode (help-mode-buffer mode))
        (setf anything t)))
    (unless anything
      (help-out-title out (format nil "帮助：~a" (help-symbol-string symbol)))
      (help-out-field out "符号" (help-symbol-string symbol))
      (help-out-field out "说明" "这个符号没有函数、变量、类或模式定义。"))
    symbol))

;;; ---------------------------------------------------------------------------
;;; 按键记录（C-h l）
;;; ---------------------------------------------------------------------------

(defparameter *help-lossage* '()
  "最近的命令循环手势（新的在前），最多 `*HELP-LOSSAGE-LIMIT*` 条。")

(defparameter *help-lossage-limit* 300)

;;; ---------------------------------------------------------------------------
;;; 帮助缓冲区：状态、渲染、导航
;;; ---------------------------------------------------------------------------

(defclass help-buffer (base:standard-buffer)
  ((%help-current-topic :initform nil :accessor help-current-topic)
   (%help-back-stack :initform '() :accessor help-back-stack)
   (%help-forward-stack :initform '() :accessor help-forward-stack)
   (%help-link-spans :initform '() :accessor help-link-spans)))

(defun make-help-buffer (frame)
  "造一块新的帮助缓冲区（只读、help-mode）。"
  (let ((line (make-instance 'eikonal.cluffer.standard-line::closed-line
                             :first-line-p t :last-line-p t))
        (buffer nil))
    (setf buffer (make-instance 'help-buffer :initial-line line))
    (setf (utils:name buffer) (unique-buffer-name frame "*Help*"))
    (set-buffer-mode buffer help-mode nil)
    (base:enable-minor-mode buffer base:read-only-mode)
    buffer))

(defun find-help-buffer (&optional (frame eikonal.clim:*application-frame*))
  "FRAME 里现有的帮助缓冲区；没有给 NIL。"
  (find-if (lambda (buffer) (typep buffer 'help-buffer))
           (frame:buffers frame)))

(defun ensure-help-buffer (&optional (frame eikonal.clim:*application-frame*))
  "找到或造一块帮助缓冲区，并保证它还是只读的。"
  (let ((buffer (or (find-help-buffer frame)
                    (make-help-buffer frame))))
    (unless (base:minor-mode-active-p buffer base:read-only-mode)
      (base:enable-minor-mode buffer base:read-only-mode))
    buffer))

(defvar *help-buffer-lock* (eikonal.clim.sys:make-lock "eikonal help buffer")
  "帮助缓冲区的写锁：渲染与审计/调试读正文时都拿它，免得读到改到一半的行。")

(defun help-buffer-text (&optional (buffer (find-help-buffer)))
  "帮助缓冲区正文的安全读法（拿帮助写锁）；没有缓冲区给 NIL。

**重试是给探针/审计的**：编辑器自己在命令循环线程里读写，不会撞上；审计在另一个线程
读，而 frame 线程的显示/分析器也会调 cluffer 的 `ITEMS` —— 一行正从 open-line 关成
closed-line 的那一瞬，另一个读者可能看到一个半关的行。写锁挡住我们自己，挡不住显示；
所以这里遇到这种瞬态错误就歇一下再读，而不是把探针炸掉。"
  (when buffer
    (loop repeat 40
          for text = (handler-case
                         (eikonal.clim.sys:with-lock-held (*help-buffer-lock*)
                           (base:buffer-text buffer))
                       (error () nil))
          when text
            return text
          do (sleep 0.05))))

(defun help-render-output (buffer output)
  "把 OUTPUT 的 chunks 写进 BUFFER（先清空），再给链接补上装饰。

这里把 `*ALLOW-READ-ONLY-EDIT*` 打开，因为帮助缓冲区自己就是只读的；同时关掉撤销记录
并清空旧历史 —— 帮助内容不是用户编辑，不该让 C-_ 撤出一堆用户没做过的改动作。返回 BUFFER。"
  (eikonal.clim.sys:with-lock-held (*help-buffer-lock*)
    (base:with-undo-suppressed
      (let ((cursor (edit:point buffer))
            (spans '()))
        (let ((base:*allow-read-only-edit* t))
          (erase-buffer-document buffer)
          (base:clear-decorations buffer)
          (dolist (chunk (reverse (help-output-chunks output)))
            (case (first chunk)
              (:text
               (insert-characters buffer cursor (second chunk)))
              (:title
               (let ((start-line (eikonal.cluffer:line-number cursor))
                     (start-column (eikonal.cluffer:cursor-position cursor))
                     (text (second chunk)))
                 (insert-characters buffer cursor text)
                 (base:add-decoration
                  buffer start-line start-column
                  (eikonal.cluffer:line-number cursor)
                  (eikonal.cluffer:cursor-position cursor)
                  (list :text-style
                        (eikonal.rich-text:content-face-text-style :help-title)
                        :ink
                        (eikonal.rich-text:content-face-ink
                         :help-title nil)))))
              (:error
               (let ((start-line (eikonal.cluffer:line-number cursor))
                     (start-column (eikonal.cluffer:cursor-position cursor))
                     (text (second chunk)))
                 (insert-characters buffer cursor text)
                 (base:add-decoration
                  buffer start-line start-column
                  (eikonal.cluffer:line-number cursor)
                  (eikonal.cluffer:cursor-position cursor)
                  (list :ink (eikonal.rich-text:content-face-ink
                              :error eikonal.clim:+red+)))))
              (:link
               (let ((start-line (eikonal.cluffer:line-number cursor))
                     (start-column (eikonal.cluffer:cursor-position cursor))
                     (label (second chunk))
                     (target (third chunk)))
                 (insert-characters buffer cursor label)
                 (push (make-help-span
                        start-line start-column
                        (eikonal.cluffer:line-number cursor)
                        (eikonal.cluffer:cursor-position cursor)
                        (make-help-link target))
                       spans))))))
        (setf (help-link-spans buffer)
              (sort spans (lambda (a b)
                            (or (< (help-span-start-line a)
                                   (help-span-start-line b))
                                (and (= (help-span-start-line a)
                                        (help-span-start-line b))
                                     (< (help-span-start-column a)
                                        (help-span-start-column b)))))))
        (dolist (span (help-link-spans buffer))
          (base:add-decoration buffer
                               (help-span-start-line span)
                               (help-span-start-column span)
                               (help-span-end-line span)
                               (help-span-end-column span)
                               (list :presentation (help-span-link span)
                                     :ink (eikonal.rich-text:content-face-ink
                                           :link eikonal.clim:+blue+))))
        (edit:move-cursor-to-line cursor 0 0)
        (base:clear-undo-history buffer)
        ;; 帮助缓冲区不是文件：造完就当作「没有改动」，标签和状态行不再标它。
        (base:note-buffer-saved buffer)
        buffer))))
(defvar *help-layout-states* (make-hash-table :test #'eq)
  "帮助缓冲区 → 打开前的窗口布局与焦点。

值是 (FRAME CHAT-VISIBLE EDITOR-VISIBLE CHAT-INPUT-ACTIVE TRANSCRIPT-ACTIVE)。
帮助页占满整个窗口；关掉它时按这个恢复原来的聊天/编辑分栏和焦点。")


(defvar *pending-help-quit* nil
  "q 关帮助时暂存 (FRAME . HELP-BUFFER)，交给 timer 先还原布局再关缓冲区。

如果 q 里直接 CLOSE-BUFFER，它会先把帮助页换成 *scratch* 显示在右侧编辑区，
用户就会先看到编辑面板、0.15 秒后才回到聊天面板。先还原布局（聊天列回来、
编辑区收起），再关已经看不见的帮助缓冲区，画面从帮助页直接回到原来的窗口。")

(defun help-enter-full-window (frame buffer)
  "让帮助 BUFFER 占满当前窗口，记住原布局供关闭时恢复。

**从「只聊天」打开时走快速路径**：不拆聊天列的窗格树，只把它的 sheet 几何压成 0 宽，
编辑区铺满。SET-CHAT-VISIBLE 的拆/接树 + SYNC-PANE-WIDTHS 要 500ms 左右；q 返回时
这些都可以省掉，聊天列的子窗格保持原宽，直接恢复几何再重画一页即可。"
  (let ((fast (and (frame-chat-visible-p frame)
                   (not (frame-editor-visible-p frame))
                   (not (frame-help-full-window-p frame)))))
    (unless (gethash buffer *help-layout-states*)
      (setf (gethash buffer *help-layout-states*)
            (list frame
                  (frame-chat-visible-p frame)
                  (frame-editor-visible-p frame)
                  (frame-chat-input-active frame)
                  (frame-chat-transcript-active frame)
                  fast)))
    (if fast
        (progn
          (place-help-full-window frame)
          ;; 焦点交给帮助页（编辑区），聊天输入框/面板都不要抢字。
          (setf (frame-chat-input-active frame) nil
                (frame-chat-transcript-active frame) nil))
        (progn
          ;; 藏聊天列会把编辑区放到全宽；编辑区本来藏着也一样显出来。
          (set-chat-visible frame nil)
          (set-editor-visible frame t)))
    ))

(defun help-restore-focus (state)
  "只还原聊天焦点标记，不重画。

布局那一步（SET-EDITOR-VISIBLE / SET-CHAT-VISIBLE）本来就会整块重画聊天列，焦点
标记只要在那之前设好，输入框光标就会跟着那一趟画出来。之前这里还调
CHAT-INPUT-FOCUS / CHAT-TRANSCRIPT-BUFFER-FOCUS 各来一次 REDISPLAY-FRAME-PANES，
q 返回要重画三四遍，所以卡。"
  (destructuring-bind (frame chat-visible editor-visible
                       &optional input-active transcript-active fast)
      state
    (declare (ignore chat-visible editor-visible fast))
    (when frame
      (setf (frame-chat-input-active frame) input-active
            (frame-chat-transcript-active frame) transcript-active))))

(defun help-apply-layout (state)
  "把 (FRAME CHAT-VISIBLE EDITOR-VISIBLE INPUT-ACTIVE TRANSCRIPT-ACTIVE FAST) 应用回去。"
  (destructuring-bind (frame chat-visible editor-visible
                       &optional input-active transcript-active fast)
      state
    (declare (ignore input-active transcript-active))
    (when frame
      (help-restore-focus state)
      (if fast
          ;; 快速路径：聊天列没拆树，只把 sheet 几何恢复；重画一页聊天即可。
          (progn
            (place-help-restore-chat frame)
            (ignore-errors (refresh-chat-buffer-pane frame))
            (ignore-errors (chat-input-refresh frame))
            (ignore-errors (refresh-chat-status frame)))
          (if (not editor-visible)
              (progn
                (unless (eq (frame-editor-visible-p frame) nil)
                  (ignore-errors (set-editor-visible frame nil :refresh-panes nil)))
                (unless (eq (frame-chat-visible-p frame) chat-visible)
                  (ignore-errors (set-chat-visible frame chat-visible :refresh-panes nil)))
                (ignore-errors (refresh-chat-buffer-pane frame))
                (ignore-errors (chat-input-refresh frame))
                (ignore-errors (refresh-chat-status frame)))
              (progn
                (unless (eq (frame-editor-visible-p frame) editor-visible)
                  (ignore-errors (set-editor-visible frame editor-visible)))
                (unless (eq (frame-chat-visible-p frame) chat-visible)
                  (ignore-errors (set-chat-visible frame chat-visible))))))
      (help-restore-focus state))))

(defclass help-layout-watch-event (eikonal.clim:timer-event) ())

(defun schedule-help-layout-watch (frame)
  "帮助页占满窗口期间挂一个 0.05 秒的观察 timer：帮助一不在编辑区，就还原布局。"
  (ignore-errors
   (eikonal.clim.extensions:schedule-event
    (eikonal.clim:frame-top-level-sheet frame)
    (make-instance 'help-layout-watch-event
                   :sheet (eikonal.clim:frame-top-level-sheet frame))
    0.05)))

(defun help-watch-layouts ()
  "检查帮助页是否还占着编辑区；关掉了就还原布局。q 请求会先还原再关缓冲区。"
  ;; q 的待办：先把布局还原到打开帮助前，再关帮助缓冲区；顺序反过来会先露出编辑器。
  (when *pending-help-quit*
    (let* ((frame (car *pending-help-quit*))
           (buffer (cdr *pending-help-quit*))
           (state (gethash buffer *help-layout-states*)))
      (when state
        (setf *pending-help-quit* nil)
        (remhash buffer *help-layout-states*)
        (let ((fast (nth 5 state)))
          (help-apply-layout state)
          ;; 快速路径已经把帮助页藏在 0 宽编辑区里；普通路径仍关缓冲区。
          (unless fast
            (ignore-errors (close-buffer buffer frame
                                         :refresh-replacement nil)))
          (help-restore-focus state))
        (return-from help-watch-layouts nil))))
  (let ((open-frame nil)
        (entries '()))
    (maphash (lambda (buffer state)
               (push (cons buffer state) entries))
             *help-layout-states*)
    (dolist (entry entries)
      (let* ((buffer (car entry))
             (state (cdr entry))
             (frame (first state)))
        (if (and frame
                 (eikonal.clim:frame-manager frame)
                 (find-help-buffer frame)
                 (let ((editor (editor-window frame)))
                   (and editor (eq (buffer-of-pane editor) buffer))))
            (setf open-frame frame)
            (progn
              (remhash buffer *help-layout-states*)
              (help-apply-layout state)))))
    (when open-frame
      (schedule-help-layout-watch open-frame))))

(defmethod eikonal.clim:handle-event ((sheet eikonal.clim:sheet)
                                      (event help-layout-watch-event))
  (declare (ignore sheet event))
  (help-watch-layouts))

(defvar *help-document-view-p* nil
  "When true, HELP-SHOW-TOPIC presents the help in a document window.

Default is NIL: help switches the current editor page to the read-only `*Help*`
buffer, so C-h never pops a second window.  The document-window path is kept for
tests and for the explicit `M-x show help as document` command; it is not bound
to a key inside the help page any more.")

(defvar *help-document-window* nil
  "最近打开的帮助 document 窗口；帮助内容变化时复用它。")

(defun help-show-document-window (buffer)
  "Open/reuse a **read-only document session** showing the help BUFFER."
  (let ((frame *help-document-window*))
    (if (and frame
             (member (eikonal.clim:frame-state frame) '(:enabled :shrunk)))
        (progn
          (ignore-errors (eikonal.clim:raise-frame frame))
          (ignore-errors (document-surface-refresh frame))
          frame)
        (setf *help-document-window*
              (open-read-only-document-session
               buffer :title "*Help Document*"
                      :command-table 'help-document-table)))))

(defun help-present-buffer (buffer)
  "Show BUFFER according to *HELP-DOCUMENT-VIEW-P*."
  (if *help-document-view-p*
      (help-show-document-window buffer)
      (show-buffer buffer)))

(defun help-show-topic (topic &key (record t)
                                  (frame eikonal.clim:*application-frame*))
  "把 TOPIC 渲染进帮助缓冲区并显示出来。

RECORD 为真时把上一个主题压进后退栈（并清空前进栈）；后退/前进自己传 NIL。"
  (let ((buffer (ensure-help-buffer frame)))
    (when record
      (let ((current (help-current-topic buffer)))
        (unless (equal current topic)
          (when current
            (push current (help-back-stack buffer)))
          (setf (help-forward-stack buffer) '()))))
    (setf (help-current-topic buffer) topic)
    (help-render-output buffer (help-render-topic topic))
    (if *help-document-view-p*
        ;; 显式的 document 视图仍开独立窗口；当前帧保持右侧编辑区。
        (progn
          (setf (frame-chat-input-active frame) nil
                (frame-chat-transcript-active frame) nil)
          (set-editor-visible frame t))
        ;; 默认：帮助页**替换整个窗口**（聊天列收起）。焦点先别清：HELP-ENTER-FULL-WINDOW
        ;; 要把它记进布局状态，q 之后才能回到原来那个输入框。
        (help-enter-full-window frame buffer))
    (help-present-buffer buffer)
    ;; 观察定时器**要等展示完成之后再挂**：enter-full 里挂的话，50ms 后它会和
    ;; SHOW-BUFFER 换 session 撞上，那一刻帮助缓冲区还没登记进 FRAME:BUFFERS，
    ;; 于是它判定「帮助已关」并把整幅布局还原掉（T8d 的 full 被重置就是这么来的）。
    (schedule-help-layout-watch frame)
    buffer))

(defmacro with-help-errors ((&key (label "帮助出错")) &body body)
  "命令里兜住错误：从命令逃出去的错误会把窗口冻住（同 OPEN-PATH 的注释）。"
  `(handler-case (progn ,@body)
     (error (condition)
       (eikonal.clim:beep)
       (mini:display-message "~a：~a" ,label condition)
       nil)))

;;; ---------------------------------------------------------------------------
;;; 各主题怎么渲染
;;; ---------------------------------------------------------------------------

(defun help-render-topic (topic)
  "按 TOPIC 造一个 HELP-OUTPUT。"
  (let ((out (make-help-output)))
    (help-out-line out "帮助 · q 退出 · l/r 后退/前进 · RET 跟随链接 · TAB/S-TAB 链接 · C-h ? 全部帮助")
    (help-out-line out "")
    (case (first topic)
      (:help
       (help-render-help-for-help out))
      (:function
       (let ((symbol (second topic)))
         (if (and symbol (fboundp symbol))
             (help-out-function-summary out symbol)
             (help-out-missing out "函数" symbol))))
      (:variable
       (let ((symbol (second topic)))
         (if (and symbol
                  (or (boundp symbol) (documentation symbol 'variable)))
             (help-out-variable-summary out symbol)
             (help-out-missing out "变量" symbol))))
      (:symbol
       (let ((symbol (second topic)))
         (if symbol
             (help-out-symbol-summary out symbol)
             (help-out-missing out "符号" symbol))))
      (:mode
       (let ((mode (second topic))
             (buffer (third topic)))
         (if mode
             (help-out-mode-topic out mode buffer)
             (help-out-missing out "模式" mode))))
      (:bindings
       (let ((table (second topic))
             (label (third topic)))
         (help-render-bindings out table label)))
      (:key
       (help-render-key out (second topic) (third topic)))
      (:apropos
       (help-render-apropos out (second topic) (third topic)))
      (:where-is
       (help-render-where-is out (second topic)))
      (:lossage
       (help-render-lossage out))
      (otherwise
       (help-out-title out "帮助")
       (help-out-field out "未知主题" (help-prin1 topic))))
    out))

(defun help-out-missing (out kind thing)
  "写一个「没有这个 KIND」的失败页。"
  (help-out-title out "帮助")
  (help-out-field out kind (format nil "~a" thing))
  (help-out-error out "没有找到。")
  (help-out-line out "补全表是按名字来的；包限定的名字也可以敲（例如 `clim:draw-line*`）。")
  out)

(defun help-render-help-for-help (out)
  "C-h ? / C-h C-h 的总览页。"
  (help-out-title out "帮助总览（仿 Emacs 的 C-h）")
  (help-out-line out "这些键在编辑区、聊天输入框和帮助缓冲区里都有效：")
  (help-out-line out "")
  (flet ((row (key label target description)
           (help-out-text out "  ")
           (help-out-text out key)
           (help-out-text out (make-string (max 1 (- 18 (length key)))
                                           :initial-element #\Space))
           (help-out-link out label target)
           (help-out-format out "  ~a~%" description)))
    (row "C-h C-h" "帮助总览" '(:help) "就是这一页")
    (row "C-h ?" "帮助总览" '(:help) "同上")
    (row "C-h f" "describe-function" '(:function describe-function) "描述一个函数或命令")
    (row "C-h v" "describe-variable" '(:function describe-variable) "描述一个变量")
    (row "C-h o" "describe-symbol" '(:function describe-symbol) "符号能说的全说")
    (row "C-h k" "describe-key" '(:function describe-key) "描述一个按键绑定")
    (row "C-h c" "describe-key-briefly" '(:function describe-key-briefly) "只在迷你缓冲报一条按键")
    (row "C-h w" "where-is" '(:function where-is) "一条命令绑在哪些键上")
    (row "C-h b" "describe-bindings" '(:function describe-bindings) "当前缓冲区的全部按键")
    (row "C-h m" "describe-mode" '(:function describe-mode) "当前缓冲区的模式")
    (row "C-h a" "apropos-command" '(:function apropos-command) "按正则/子串找命令")
    (row "C-h l" "view-lossage" '(:function view-lossage) "最近的按键"))
  (help-out-line out "")
  (help-out-line out "帮助缓冲区里：")
  (help-out-line out "")
  (flet ((row (key description)
           (help-out-text out "  ")
           (help-out-text out key)
           (help-out-text out (make-string (max 1 (- 18 (length key)))
                                           :initial-element #\Space))
           (help-out-line out description)))
    (row "RET" "跟随光标下的链接")
    (row "TAB / S-TAB" "下一个 / 上一个链接")
    (row "l / r" "后退 / 前进（Emacs help-mode 的 help-go-back/forward）")
    (row "s" "打开当前主题的源码")
    (row "q" "关掉这块帮助"))
  (help-out-line out "")
  (help-out-field out "M-x" "所有命令都能用 `M-x 名字` 执行；C-h f 也会列出命令的显示名")
  out)

(defun help-render-bindings (out table label)
  "C-h b：一张命令表里的全部按键。"
  (let ((bindings (help-table-bindings table)))
    (help-out-title out (format nil "按键绑定~@[：~a~]" label))
    (help-out-field out "命令表" (or (ignore-errors
                                      (eikonal.clim:command-table-name table))
                                    table))
    (help-out-field out "绑定数" (length bindings))
    (help-out-line out "")
    (help-out-line out "按键                         命令")
    (help-out-line out "---------------------------- ------------------------------")
    (let ((max-key-width 28))
      (dolist (binding bindings)
        (let* ((key (help-sequence-string (help-binding-sequence binding)))
               (command (help-binding-command binding)))
          (help-out-text out "  ")
          (help-out-text out key)
          (help-out-text out (make-string
                              (max 1 (- max-key-width (length key)))
                              :initial-element #\Space))
          (cond (command
                 (help-out-link out (help-command-user-name command)
                                (list :function command)))
                (t
                 (help-out-format out "（~a）"
                                  (ignore-errors
                                    (eikonal.clim:command-menu-item-type
                                     (help-binding-item binding))))))
          (help-out-line out))))
    (help-out-line out "")
    (help-out-line out "提示：在帮助缓冲区里按 s 打开当前主题的源码。")))

(defun help-find-binding-for (table sequence)
  "在 TABLE 里找 SEQUENCE 对应的那条绑定；没有给 NIL。"
  (help-find-binding sequence (help-table-bindings table)))

(defun help-render-key (out table sequence)
  "C-h k：一条按键序列绑定到什么。"
  (let ((binding (and table (help-find-binding-for table sequence))))
    (help-out-title out (format nil "按键：~a"
                                (help-sequence-string sequence)))
    (if binding
        (let ((command (help-binding-command binding)))
          (cond ((and command (fboundp command))
                 (let ((user-name (help-command-user-name command)))
                   (help-out-field out "命令" user-name)
                   (help-out-text out "  ")
                   (help-out-link out user-name
                                  (list :function command)))
                 (help-out-line out "  （查看完整文档）")
                 (help-out-line out "")
                 (help-out-doc out (documentation command 'function)))
                (t
                 (help-out-field out "绑定到"
                                 (format nil "~a（~a）"
                                         (ignore-errors
                                           (eikonal.clim:command-menu-item-value
                                            (help-binding-item binding)))
                                         (ignore-errors
                                           (eikonal.clim:command-menu-item-type
                                            (help-binding-item binding))))))))
        (help-out-field out "绑定" "没有命令。它可能不是一个前缀键，或者根本没人绑。"))
    (help-out-line out "")
    (help-out-line out "用 C-h b 看当前缓冲区的完整按键表。")
    out))

(defun help-render-lossage (out)
  "C-h l：最近的按键。"
  (help-out-title out "最近的按键")
  (if *help-lossage*
      (progn
        (help-out-field out "条数" (length *help-lossage*))
        (help-out-line out "")
        (loop for sequence in (reverse *help-lossage*)
              for count from 1
              do (help-out-format out "  ~3d  ~a~%" count
                                  (help-sequence-string sequence))))
      (help-out-line out "还没有记录到按键。"))
  (help-out-line out "")
  (help-out-line out "只记命令循环收到的键；迷你缓冲里输入的正文不在内。")
  out)

;;; ---------------------------------------------------------------------------
;;; Apropos
;;; ---------------------------------------------------------------------------

(defun help-pattern-match-p (pattern text)
  "按 Emacs 的习惯做大小写不敏感的正则匹配；正则写坏了就退回字面子串。"
  (cond ((or (null text) (zerop (length pattern))) t)
        (t (handler-case
               (not (null (cl-ppcre:scan
                           (cl-ppcre:create-scanner pattern
                                                    :case-insensitive-mode t)
                           text)))
             (error ()
               (not (null (search (string-downcase pattern)
                                  (string-downcase text)))))))))

(defun help-doc-first-line (symbol &optional (kind 'function))
  "SYMBOL 的文档第一行；没有给 NIL。"
  (let ((doc (ignore-errors (documentation symbol kind))))
    (when doc
      (let ((first (first (help-split-lines doc))))
        (and first (plusp (length (string-trim '(#\Space #\Tab) first)))
             first)))))

(defun help-apropos-match-p (pattern symbol &key (scope :commands))
  "SYMBOL 是否匹配 PATTERN；SCOPE 决定查名字/显示名/哪种文档。"
  (or (help-pattern-match-p pattern (symbol-name symbol))
      (let ((user-name (ignore-errors (help-command-user-name symbol))))
        (and user-name (help-pattern-match-p pattern user-name)))
      (case scope
        (:commands
         (help-pattern-match-p pattern
                               (or (documentation symbol 'function) "")))
        (:variables
         (help-pattern-match-p pattern
                               (or (documentation symbol 'variable) "")))
        (otherwise
         (or (help-pattern-match-p pattern
                                   (or (documentation symbol 'function) ""))
             (help-pattern-match-p pattern
                                   (or (documentation symbol 'variable) "")))))))

(defun help-apropos-candidates (&key (scope :commands))
  "APROPOS 的候选符号。"
  (case scope
    (:commands (help-all-commands))
    (:variables
     (loop for package in (help-packages)
           append (loop for symbol being the symbols of package
                        when (and (eq (symbol-package symbol) package)
                                  (boundp symbol))
                          collect symbol)))
    (otherwise
     (loop for package in (help-packages)
           append (loop for symbol being the symbols of package
                        when (and (eq (symbol-package symbol) package)
                                  (or (fboundp symbol)
                                      (boundp symbol)
                                      (find-class symbol nil)
                                      (base:find-mode symbol)))
                          collect symbol)))))

(defun help-symbol-kind-string (symbol)
  "符号在帮助语言里的类型名。"
  (cond ((help-command-symbol-p symbol) "command")
        ((fboundp symbol) "function")
        ((find-class symbol nil) "class")
        ((base:find-mode symbol) "mode")
        ((or (boundp symbol) (documentation symbol 'variable)) "variable")
        (t "symbol")))

(defun help-out-apropos-result (out symbol scope)
  "写一条 apropos 结果：可点的名字 + 类型 + 文档第一行。"
  (help-out-text out "  ")
  (help-out-link out (if (help-command-symbol-p symbol)
                         (help-command-user-name symbol)
                         (help-symbol-string symbol))
                 (if (help-command-symbol-p symbol)
                     (list :function symbol)
                     (list :symbol symbol)))
  (help-out-text out "  ")
  (help-out-text out (help-symbol-kind-string symbol))
  (help-out-text out "  ")
  (help-out-text out (or (help-doc-first-line
                          symbol
                          (cond ((eq scope :variables) 'variable)
                                ((fboundp symbol) 'function)
                                ((boundp symbol) 'variable)
                                (t 'function)))
                         ""))
  (help-out-line out)
  out)

(defun help-render-apropos (out pattern scope)
  "C-h a / M-x apropos 的结果页。"
  (let ((candidates (help-apropos-candidates :scope scope))
        (matches '()))
    (dolist (symbol candidates)
      (when (help-apropos-match-p pattern symbol :scope scope)
        (push symbol matches)))
    (setf matches (sort (remove-duplicates matches :test #'eq)
                        #'string-lessp :key #'symbol-name))
    (help-out-title out (format nil "Apropos：~a（~a）" pattern
                                (case scope
                                  (:commands "命令")
                                  (:variables "变量")
                                  (otherwise "所有符号"))))
    (if matches
        (progn
          (help-out-field out "匹配数" (length matches))
          (help-out-line out "")
          (dolist (symbol matches)
            (help-out-apropos-result out symbol scope)))
        (help-out-line out "没有匹配。"))
    (help-out-line out "")
    (help-out-line out "匹配的是符号名、命令显示名和文档；正则语法与 Emacs 的 apropos 一样。")
    out))
