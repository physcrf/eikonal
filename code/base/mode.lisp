;;; 模式（MODE）：一个缓冲区可以处于的一种命名状态。模式决定三件事 ——
;;;
;;;   1. 按键在哪张命令表里查（MODE-COMMAND-TABLE）；
;;;   2. 编辑器变量取什么默认值（MODE-VARIABLES）；
;;;   3. 用哪个视图显示（MODE-VIEW-MAKER）。
;;;
;;; 一个缓冲区同时只有一个模式。这是 Emacs 意义上的 major mode；minor mode
;;; 还没有做 —— 它要的是「多张按键表叠起来查」，而那套优先级规则正是我们不打算
;;; 从 Lem 搬过来的东西（见 local-progress.md 的会话 10）。
;;;
;;; 模式是核心**故意**留出来的扩展点：核心不加载任何语言，一门语言就是以模式的
;;; 形式进来的 —— 写一个 ASDF 系统，里面 DEFINE-MODE 一个模式，把它写进
;;; EIKONAL.EXTENSIONS 的 :DEPENDS-ON（见 documentation/local-progress.md §4）。
;;;
;;; 命令表是界面管理器的对象（CLIM 的 command table）。这个文件只把它原样存下、
;;; 原样交出去，从不看里面 —— 所以 EIKONAL.BASE 仍然与界面管理器无关。
(cl:in-package #:eikonal.base)

(defclass mode ()
  ((%name :initarg :name :reader mode-name)
   ;; 给人看的那份名字（模式行、补全列表）；NIL 就用 NAME。
   (%description :initarg :description :initform nil :reader mode-description)
   ;; 变量从哪个模式继承；见 MODE-VARIABLE。
   (%parent :initarg :parent :initform nil :reader mode-parent)
   ;; (变量 . 值) 的表；变量本身是符号。
   (%variables :initarg :variables :initform '() :reader mode-variables)
   ;; 这个模式的缓冲区在哪张命令表里查按键。存的是**表的指称**（表名符号/字符串，
   ;; 或者表对象本身）—— 解成表是界面管理器那一步的事（CLIM 的 FIND-COMMAND-TABLE
   ;; 两种都收），这个文件只看不管，所以 EIKONAL.BASE 仍然与界面管理器无关。
   (%command-table :initarg :command-table :initform nil :reader mode-command-table)
   ;; 一个参数的函数：缓冲区 → 显示它的视图；NIL 表示用编辑器默认的视图。
   (%view-maker :initarg :view-maker :initform nil :reader mode-view-maker)))

(defmethod print-object ((mode mode) stream)
  (print-unreadable-object (mode stream :type t)
    (format stream "~a" (mode-name mode))))

;;; 注册表
;;; ======
;;;
;;; 模式按名字登记（字符串，不分大小写），这样 `M-x set-mode` 的补全和按文件类型
;;; 找模式都能把它找回来。符号也行 —— (FIND-MODE 'LISP-MODE) 与
;;; (FIND-MODE "lisp-mode") 是同一个模式。

(defvar *modes* (make-hash-table :test #'equalp)
  "模式名（字符串，不分大小写）→ 模式。")

(defun mode-name-of (designator)
  "把模式的指称（模式对象、字符串或符号）化成注册表用的键。"
  (etypecase designator
    (mode (mode-name designator))
    (string designator)
    (symbol (string-downcase (symbol-name designator)))))

(defun register-mode (mode)
  "把 MODE 登记进 *MODES*，返回它。DEFINE-MODE 会调这个。"
  (setf (gethash (mode-name mode) *modes*) mode)
  mode)

(defun find-mode (designator)
  "按名字找模式，没有就 NIL。"
  (gethash (mode-name-of designator) *modes*))

(defun all-modes ()
  "所有已登记的模式，按名字排序。"
  (sort (loop for mode being the hash-values of *modes* collect mode)
        #'string-lessp :key #'mode-name))

;;; 编辑器变量
;;; ==========
;;;
;;; 一个变量按四级找值：缓冲区自己的 → 缓冲区的模式（再沿模式祖先往上）→ 全局表
;;; → 调用方给的默认值。
;;;
;;; 「缓冲区自己的」这一级是给用户的：模式给的是默认值，用户改了之后那个值只影响
;;; 这一个缓冲区，切换模式也不会把它冲掉。

(defvar *global-editor-variables* (make-hash-table)
  "变量名（符号）→ 值；所有缓冲区的兜底。")

(defun mode-variable (mode name)
  "MODE 给编辑器变量 NAME 的值，以及它到底给没给（第二个值）。

沿 MODE-PARENT 往上找，所以继承自别的模式的模式看到的是父模式的变量当默认值。"
  (loop for current = mode then (mode-parent current)
        while current
        for pair = (assoc name (mode-variables current))
        when pair
          do (return (values (cdr pair) t))
        finally (return (values nil nil))))

(defun editor-variable (buffer name &optional default)
  "缓冲区 BUFFER 的编辑器变量 NAME 的值（见文件头的四级查找）。"
  (let ((pair (assoc name (buffer-editor-variables buffer))))
    (when pair
      (return-from editor-variable (cdr pair))))
  (let ((mode (buffer-mode buffer)))
    (when mode
      (multiple-value-bind (value found) (mode-variable mode name)
        (when found
          (return-from editor-variable value)))))
  (multiple-value-bind (value found) (gethash name *global-editor-variables*)
    (if found value default)))

(defun (setf editor-variable) (value buffer name)
  "把 NAME 的值设成只对 BUFFER 有效。缓冲区自己的值压过模式的默认值。"
  (let ((pair (assoc name (buffer-editor-variables buffer))))
    (if pair
        (setf (cdr pair) value)
        (push (cons name value) (buffer-editor-variables buffer))))
  value)

(defun global-editor-variable (name &optional default)
  "NAME 的全局值，没有就 DEFAULT。"
  (multiple-value-bind (value found) (gethash name *global-editor-variables*)
    (if found value default)))

(defun (setf global-editor-variable) (value name)
  (setf (gethash name *global-editor-variables*) value))

;;; 缓冲区上的模式状态
;;; ==================
;;;
;;; 状态放在**缓冲区**上，不放在视图上：一个缓冲区可以在多个窗格里各有一个视图
;;; （窗口分区就是这样），模式是缓冲区的东西，两边看到的必须是同一个。
;;;
;;; 这个 mixin 由 STANDARD-BUFFER 混进来。对别的缓冲区类型，BUFFER-MODE 与
;;; BUFFER-EDITOR-VARIABLES 的默认方法返回 NIL —— 也就是「没有模式、没有自己的
;;; 变量」，一切照旧走全局表。

(defclass mode-mixin ()
  ((%mode :initform nil :accessor buffer-mode)
   (%editor-variables :initform '() :accessor buffer-editor-variables)))

(defmethod buffer-mode ((buffer buffer))
  nil)

(defmethod buffer-editor-variables ((buffer buffer))
  nil)

;;; 定义模式
;;; ========

(defmacro define-mode (name (&key description parent variables
                                 command-table view-maker)
                            &body body)
  "把 NAME 定义成一个模式并登记它。

DESCRIPTION   给人看的那份名字；不给就用 NAME 的小写形式。
PARENT        变量从哪个模式继承（一个模式对象）。
VARIABLES     ((变量 值) ...) —— 这个模式给它的缓冲区设的默认值。
COMMAND-TABLE 这个模式的缓冲区在哪张命令表里查按键。给**表的指称**（表名符号，
              如 'MY-MODE-TABLE），或者表对象本身。表要先用
              EIKONAL.CLIM:DEFINE-COMMAND-TABLE 定义好（通常 :INHERIT-FROM
              EIKONAL.CLIM.VIEW.FUNDAMENTAL:FUNDAMENTAL-TABLE，这样基本的编辑键
              仍然有效），这里只收下它。
VIEW-MAKER    一个参数的函数（缓冲区 → 视图）；不给就用编辑器默认的纯文本视图。
BODY          登记之后跑的式子 —— 通常是给这个模式的命令表绑按键。这时 NAME 已经
              是模式对象（一个变量），而 COMMAND-TABLE 要写成符号：
              (SET-KEY 'CMD 'MY-MODE-TABLE ...)。"
  `(progn
     (defparameter ,name
       (make-instance 'mode
                      :name ,(string-downcase (symbol-name name))
                      :description ,description
                      :parent ,parent
                      :variables (list ,@(loop for (variable value) in variables
                                               collect `(cons ',variable ,value)))
                      :command-table ,command-table
                      :view-maker ,view-maker))
     (register-mode ,name)
     ,@body))
