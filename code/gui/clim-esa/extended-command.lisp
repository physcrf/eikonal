;;; 2026-11-02 LF1：本文件保留命令名/按键显示、M-x provider 与历史；
;;; 浮层宿主、回落选择器与参数读取见 EXTENDED-COMMAND-READ.LISP。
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
    (:home . "<home>") (:end . "<end>")
    ;; :PRIOR / :NEXT 是 CLIM II 的写法，:PAGE-UP / :PAGE-DOWN 是 SDL2 后端的写法。
    (:prior . "<page-up>") (:next . "<page-down>")
    (:page-up . "<page-up>") (:page-down . "<page-down>")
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
            ;; 多个修饰键之间要有 `-`：C-m 是 `C-m`，Ctrl+Shift+m 是 `C-S-m`
            ;; （以前拼成 `CS-m`，多修饰的手势在 M-x / 补全里读不出来）。
            (format nil "~{~a~^-~}-~a" prefix key-string)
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
  (let ((root (with-noted-errors ()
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
                               (with-noted-errors ()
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

