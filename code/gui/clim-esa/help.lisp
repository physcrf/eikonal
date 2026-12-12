;;; 2026-11-02 LF1：本文件保留文件头、命令表/模式、链接结构与名字查找；
;;; 内容拼装/来源、按键格式、主题渲染、帮助缓冲区与 document 视图分别在
;;; HELP-RENDER / HELP-KEYS / HELP-TOPICS / HELP-DOCUMENT.LISP。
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
  ;; 帮助页显示在主编辑区的 document surface 上（T8d）：光标在 session 的 view state
  ;; 里，不在 buffer 的 point 上。继承 DOCUMENT-SURFACE-TABLE，方向键/翻页才是移动
  ;; **屏幕上那根光标**的 COM-DOCUMENT-SURFACE-*；继承 fundamental-table 时方向键走
  ;; buffer 的 point，屏幕上的光标不动（用户 2026-11-05 报「光标应该也可以
  ;; 移动」）。帮助是只读的，插入/删除键本来也用不上。
  :inherit-from (document-surface-table))

(base:define-mode help-mode
    (:description "Help"
     :documentation "帮助缓冲模式：显示命令、键位与文档的文字说明。"
     :lighter "Help"
     :priority 10
     :command-table 'help-table
     :variables ((:font-profile :prose)))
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

;;; ---------------------------------------------------------------------------
;;; 命令、变量、符号的候选与查找
;;; ---------------------------------------------------------------------------

(defun help-command-display-name (symbol)
  "命令 SYMBOL 在任意一张表里的显示名；不是命令或没有显示名时给 NIL。"
  (loop for table in (help-command-tables)
        for name = (base:with-optional-value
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
      (base:with-optional-value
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
      (base:with-optional-value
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

(defun help-symbol-at-point ()
  "当前光标所在的符号名（用于 C-h f/v 的默认值）；没有就给 NIL。"
  (let* ((buffer (current-buffer))
         (cursor (and buffer (current-buffer-cursor buffer))))
    (when (and buffer cursor)
      (let ((mode (base:with-optional-value (base:buffer-mode buffer))))
        (let ((symbol (base:with-optional-value
                        (base:mode-symbol-at-point
                         mode buffer
                         (base:buffer-character-offset buffer cursor)))))
          (when symbol
            (return-from help-symbol-at-point symbol)))))
    (when cursor
      (let* ((items (edit:buffer-line-items (edit:cursor-buffer cursor)
                                            (edit:cursor-line-number cursor)))
             (column (edit:cursor-column cursor))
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
        (eikonal.editor.chat:read-minibuffer-line pane prompt
                              :default default-string
                              :completions candidates)
      (cond
        (cancelled-p
         (display-message "取消。")
         nil)
        (t
         ;; 读完把提示擦掉；调用方接着会显示帮助页或自己的结果。
         (display-message "")
         (let ((trimmed (string-trim '(#\Space #\Tab) (or line ""))))
           (cond ((plusp (length trimmed)) trimmed)
                 (default-string default-string)
                 (allow-empty "")
                 (t nil))))))))

