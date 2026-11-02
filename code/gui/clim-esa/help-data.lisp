;;; help-data.lisp --- 帮助系统的数据层
;;;
;;; 从 HELP.LISP 抽出的纯数据函数：符号查找、命令来源、键位扫描、模式所在缓冲区。
;;; 它们只看命令表/符号/缓冲区，不写帮助缓冲区、不排版；HELP.LISP 的渲染与
;;; HELP-COMMANDS.LISP 的命令都消费这一层。抽出的目的见 eikonal.harness 的
;;; docs/platform-introspection-plan.md（E1a）：agent 工具与 C-h 必须同源。
;;;
;;; 加载顺序：EXTENDED-COMMAND → 本文件 → HELP → HELP-COMMANDS。
(cl:in-package #:eikonal.editor.base)

;;; ---------------------------------------------------------------------------
;;; 命令来源、符号查找
;;; ---------------------------------------------------------------------------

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

(defun help-packages ()
  "帮助系统搜索用的包：本编辑器自己的包（名字以 EIKONAL 开头）。

刻意不把 CL / CLIM 的几万个符号倒进补全表：C-h f 是编辑器的帮助，先把自己的命令
说清楚；要描述 CLIM 函数时仍然可以敲包限定名（`clim:draw-line*`）。"
  (remove-if-not (lambda (package)
                   (let ((name (package-name package)))
                     (and (>= (length name) 7)
                          (string= "EIKONAL" name :end2 7))))
                 (list-all-packages)))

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

;;; ---------------------------------------------------------------------------
;;; 命令表：遍历、键位与绑定
;;; ---------------------------------------------------------------------------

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
                      "DOCUMENT-WINDOW" "FUNDAMENTAL-TABLE"))
        (multiple-value-bind (symbol status)
            (find-symbol name "EIKONAL.EDITOR.BASE")
          (when (and symbol (member status '(:external :internal)))
            (add symbol))))
      (dolist (mode (base:all-registered-modes))
        (let ((designator (ignore-errors (base:mode-command-table mode))))
          (when designator (add designator)))))
    (nreverse tables)))

(defstruct (help-binding (:constructor make-help-binding (sequence item table)))
  "命令表里的一条按键绑定：手势序列、CLIM 菜单项、以及这条绑定所在的表。"
  (sequence '() :read-only t)
  (item nil :read-only t)
  (table nil :read-only t))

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

;;; ---------------------------------------------------------------------------
;;; 模式所在的缓冲区
;;; ---------------------------------------------------------------------------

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

;;; ---------------------------------------------------------------------------
;;; xref：引用扫描
;;;
;;; 只扫**当前 image 已加载系统**的源文件（ASDF 组件）：正好是这份代码自己认识的
;;; 文件，不含 _reference/、dist/ 与没装进来的包。定义跳转见 XREF.LISP；这里只出数据。
;;; ---------------------------------------------------------------------------

(defparameter *help-xref-limit* 400
  "一次引用查询最多报多少条（防大文件刷屏）。")

(defun help-xref-source-files ()
  "当前 image 里已加载系统的 Lisp 源文件（去重、排序）。"
  (let ((files '()))
    (labels ((walk (component)
               (when (typep component 'asdf:cl-source-file)
                 (let ((path (ignore-errors (asdf:component-pathname component))))
                   (when (and path (probe-file path))
                     (pushnew (truename path) files :test #'equal))))
               (when (typep component 'asdf:module)
                 (dolist (child (ignore-errors (asdf:component-children component)))
                   (walk child)))))
      (dolist (name (asdf:already-loaded-systems))
        (ignore-errors (walk (asdf:find-system name nil)))))
    (sort files #'string< :key #'namestring)))

;;; --- 工作区里的九个包（未加载时也能查到引用） --------------------------------

(defun help-xref-checkout-root ()
  "eikonal checkout 根：从 ASDF 的系统源目录往上三级（与 PLATFORM-EIKONAL-ROOT 同口径）。"
  (let ((dir (ignore-errors (asdf:system-source-directory "eikonal.editor"))))
    (when dir
      (uiop:pathname-parent-directory-pathname
       (uiop:pathname-parent-directory-pathname
        (uiop:pathname-parent-directory-pathname dir))))))

(defun help-xref-package-directories ()
  "同级 checkout 里九个包的目录（eikonal.pdf 等）；不存在的跳过。"
  (let ((root (help-xref-checkout-root)))
    (when root
      (let ((workspace (uiop:pathname-parent-directory-pathname root)))
        (loop for name in '("eikonal.pdf" "eikonal.eikon" "eikonal.smex"
                            "eikonal.markdown" "eikonal.link" "eikonal.ebib"
                            "eikonal.latex" "eikonal.math" "eikonal.image")
              for dir = (merge-pathnames (concatenate 'string name "/") workspace)
              when (uiop:directory-exists-p dir)
                collect dir)))))

(defun help-xref-package-files ()
  "九个包目录下的 .lisp/.asd（跳过 dist/ 与隐藏目录）；包没 checkout 时给空表。"
  (let ((files '()))
    (dolist (dir (help-xref-package-directories))
      (dolist (pattern '("**/*.lisp" "**/*.asd"))
        (dolist (path (ignore-errors (directory (merge-pathnames pattern dir))))
          (unless (or (uiop:directory-pathname-p path)
                      (search "/dist/" (namestring path))
                      (search "/.git/" (namestring path)))
            (pushnew (truename path) files :test #'equal)))))
    (sort files #'string< :key #'namestring)))

(defun help-xref-symbol-char-p (char)
  "符号名里会出现的字符（用来判 token 边界；不追求和 reader 完全一致）。"
  (or (alphanumericp char)
      (find char "-+*/<>=!?%&_^~.")))

(defun help-xref-line-positions (line name)
  "NAME 在 LINE 里作为独立符号 token 出现的列（0 起）。"
  (let ((lower (string-downcase line))
        (needle (string-downcase name))
        (name-length (length (string-downcase name)))
        (positions '())
        (start 0))
    (loop
      (let ((pos (search needle lower :start2 start)))
        (unless pos (return))
        (let ((before (and (plusp pos) (char lower (1- pos))))
              (after (and (< (+ pos name-length) (length lower))
                          (char lower (+ pos name-length)))))
          (unless (or (and before (help-xref-symbol-char-p before))
                      (and after (help-xref-symbol-char-p after)))
            (push pos positions)))
        (setf start (1+ pos))))
    (nreverse positions)))

(defun help-xref-references (symbol &key (limit *help-xref-limit*)
                                        (include-packages nil))
  "SYMBOL 的引用：((路径 行号 行文本) ...)，最多 LIMIT 条。

  INCLUDE-PACKAGES 为真时也扫同级 checkout 里的九个包（未加载的包也能查到）。"
  (let ((name (symbol-name symbol))
        (hits '())
        (count 0)
        (files (help-xref-source-files)))
    (when include-packages
      (setf files (sort (remove-duplicates (append files (help-xref-package-files))
                                           :test #'equal)
                        #'string< :key #'namestring)))
    (dolist (path files (nreverse hits))
      (when (< count limit)
        (ignore-errors
          (with-open-file (in path :external-format :utf-8)
            (loop for line = (read-line in nil nil)
                  for number from 1
                  while (and line (< count limit))
                  do (when (help-xref-line-positions line name)
                       (push (list path number line) hits)
                       (incf count)))))))))

;;; ---------------------------------------------------------------------------
;;; xref：回跳栈（M-,）
;;;
;;; 跳定义/引用之前把当前缓冲区与光标位置记下来（Emacs 的 xref marker stack）。
;;; 只存行/列，不存 point 对象：point 会随编辑移动，行/列更接近「我原来在哪」。
;;; ---------------------------------------------------------------------------

(defparameter *help-xref-position-stack* '()
  "跳转前的位置栈：((缓冲区 行 列) ...)，行/列 0 起；新的在前，最多 64 条。")

(defun help-xref-push-position (buffer point)
  "把 BUFFER 的 POINT 位置记进回跳栈；BUFFER/POINT 缺一个就什么都不做。"
  (when (and buffer point)
    (let ((line (ignore-errors (eikonal.cluffer:line-number point)))
          (column (ignore-errors (eikonal.cluffer:cursor-position point))))
      (when (and line column)
        (push (list buffer line column) *help-xref-position-stack*)
        (when (> (length *help-xref-position-stack*) 64)
          (setf *help-xref-position-stack*
                (subseq *help-xref-position-stack* 0 64))))))
  buffer)

(defun help-xref-pop-position ()
  "弹出回跳栈顶：返回 (VALUES 缓冲区 行 列)；空栈三项都是 NIL。"
  (let ((entry (pop *help-xref-position-stack*)))
    (values (first entry) (second entry) (third entry))))
