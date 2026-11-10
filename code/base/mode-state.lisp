;;; 缓冲区上的模式状态与生命周期（mixin、MODE-ENTER/LEAVE、状态丢弃）。
;;; 类与注册表见 MODE.LISP。
(cl:in-package #:eikonal.base)


;;; ---------------------------------------------------------------------------
;;; 缓冲区上的模式状态
;;; ==================
;;;
;;; 状态放在**缓冲区**上，不放在视图上：一个缓冲区可以在多个窗格里各有一个视图
;;; （窗口分区就是这样），模式是缓冲区的东西，两边看到的必须是同一个。
;;;
;; TEXT-BUFFER（以及其它带模式的缓冲区）混入这个 mixin。对不混它的缓冲区类型，
;;; BUFFER-MODE 与 BUFFER-EDITOR-VARIABLES 的默认方法返回 NIL —— 也就是「没有
;;; 模式、没有自己的变量」，一切照旧走全局表。

(defclass mode-mixin ()
  ((%mode :initform nil :accessor buffer-mode)
   (%editor-variables :initform '() :accessor buffer-editor-variables)
   ;; 局部 minor mode，最近开的在前；见 ACTIVE-MINOR-MODES。
   (%minor-modes :initform '() :accessor buffer-minor-modes)
   ;; 界面层算出来的复合命令表缓存；模式一变就 INVALIDATE 掉。base 只存指针，
   ;; 不解释它是什么。
   (%command-table-cache :initform nil :accessor buffer-command-table-cache)
   ;; 缓存是按哪一代全局模式表算出来的；见 *COMMAND-TABLE-GENERATION*。
   (%command-table-generation :initform -1
                              :accessor buffer-command-table-generation)
   ;; 每缓冲区状态：(模式对象 . 状态) 的 alist；见 BUFFER-MODE-STATE。
   (%mode-states :initform '() :accessor buffer-mode-states)))

(defmethod buffer-mode ((buffer buffer))
  nil)

(defmethod buffer-editor-variables ((buffer buffer))
  nil)

(defmethod buffer-minor-modes ((buffer buffer))
  nil)

(defmethod buffer-command-table-cache ((buffer buffer))
  nil)

(defmethod buffer-command-table-generation ((buffer buffer))
  -1)

(defmethod buffer-mode-states ((buffer buffer))
  nil)

;;; ---------------------------------------------------------------------------
;;; 状态的生命周期
;;; =================

(defun buffer-mode-state (buffer mode &optional default)
  "BUFFER 上 MODE 的状态对象；没有就给 DEFAULT。"
  (let ((pair (assoc mode (buffer-mode-states buffer) :test #'eq)))
    (if pair (cdr pair) default)))

(defun (setf buffer-mode-state) (value buffer mode)
  "设置 (BUFFER, MODE) 的状态；VALUE 为 NIL 时删掉这一项。返回 VALUE。"
  (let ((pair (assoc mode (buffer-mode-states buffer) :test #'eq)))
    (cond (value
           (if pair
               (setf (cdr pair) value)
               (push (cons mode value) (buffer-mode-states buffer))))
          (pair
           (setf (buffer-mode-states buffer)
                 (delete mode (buffer-mode-states buffer)
                         :key #'car :test #'eq))))
    value))

(defvar *mode-error-reporter* nil
  "模式生命周期出错时调用的函数，签名 `(CONTROL &REST ARGS)`。

NIL 表示退回 `WARN`。界面层把它绑成迷你缓冲的消息显示；base 不依赖界面，所以默认只
警告 —— 但**不打断**模式切换：一个扩展的状态类坏了，编辑器不能因此切不动模式。")

(defun report-mode-error (control &rest arguments)
  "报告一条模式生命周期错误；见 `*MODE-ERROR-REPORTER*`。"
  (if *mode-error-reporter*
      (apply *mode-error-reporter* control arguments)
      (warn "~?" control arguments)))

(defun %call-mode-lifecycle (description thunk)
  "跑 THUNK；出错只报告，不往外抛。"
  (handler-case (funcall thunk)
    (error (condition)
      (report-mode-error "~a 出错：~a" description condition))))

(defun enter-mode (buffer mode)
  "在 BUFFER 上进入 MODE：造状态、调 `MODE-ENTER`，返回状态。

状态已经存在时直接返回它，**不重复调用** `MODE-ENTER`（重复开一个 minor 不该把它的
缓存扔掉）。造状态或进入出错只报告，模式切换继续。"
  (or (buffer-mode-state buffer mode)
      (let ((state nil))
        (%call-mode-lifecycle
         (format nil "~a 的状态创建" (mode-name mode))
         (lambda () (setf state (make-mode-state mode buffer))))
        (setf (buffer-mode-state buffer mode) state)
        (%call-mode-lifecycle
         (format nil "~a 的 MODE-ENTER" (mode-name mode))
         (lambda () (mode-enter mode buffer state)))
        state)))

(defun leave-mode (buffer mode)
  "离开 BUFFER 上的 MODE：调 `MODE-LEAVE`，返回状态。

状态**先留着**，调用方跑完模式的 `:LEAVE-HOOK` 再 `DROP-MODE-STATE` —— 钩子要能看见
进入时建的东西。"
  (let ((state (buffer-mode-state buffer mode)))
    (%call-mode-lifecycle
     (format nil "~a 的 MODE-LEAVE" (mode-name mode))
     (lambda () (mode-leave mode buffer state)))
    state))

(defun drop-mode-state (buffer mode)
  "丢掉 (BUFFER, MODE) 的状态，返回丢掉的那个。"
  (let ((state (buffer-mode-state buffer mode)))
    (setf (buffer-mode-state buffer mode) nil)
    state))

(defvar *command-table-generation* 0
  "全局模式表的代数：每次开关 **global minor mode** 就加一。

有效命令表缓存在每个缓冲区上（见 BUFFER-COMMAND-TABLE-CACHE），而 global minor 对
**所有**缓冲区生效。只失效调用方传进来的那个缓冲区是不够的：在 A 里打开 global minor，
B 的缓存还是旧表，B 里新键按不出来、关掉的键还在按。界面层把这一代记在缓冲区上，
对不上就重算 —— 不必维护一张「所有缓冲区」的表。")
