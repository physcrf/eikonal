;;; 命令结果协议（Cut 2）：一条执行路径 + 结构化结果。
;;;
;;; 键盘、M-x / 脚本、agent 都从 `EXECUTE-FRAME-COMMAND` 的命令边界过；边界在
;;; GUI-COMMANDS.LISP 的 `:AROUND` 方法里往 `*COMMAND-OUTCOME*` 填结果。成功给值，
;;; 取消给 `:CANCELLED`，失败给 condition + 失败点上可用的 restart —— 不抛字符串，
;;; 也不丢恢复项。
;;;
;;; 形状与 harness 的工具结果对齐（refoundation-roadmap.md §5.2）：
;;;
;;;   (:status :ok | :failed | :cancelled
;;;    :command NAME :args ARGS :value VALUE
;;;    :code "…" :message "…"
;;;    :recoveries ((:name :retry :label "…") …)
;;;    :undo-group T/NIL)
(cl:in-package #:eikonal.editor.base)

(defclass command-outcome ()
  ((status :initarg :status :initform :ok :accessor command-outcome-status)
   (command :initarg :command :initform nil :accessor command-outcome-command)
   (args :initarg :args :initform nil :accessor command-outcome-args)
   (value :initarg :value :initform nil :accessor command-outcome-value)
   (condition :initarg :condition :initform nil :accessor command-outcome-condition)
   (code :initarg :code :initform nil :accessor command-outcome-code)
   (message :initarg :message :initform nil :accessor command-outcome-message)
   (recoveries :initarg :recoveries :initform nil :accessor command-outcome-recoveries)
   (undo-group :initarg :undo-group :initform nil :accessor command-outcome-undo-group))
  (:documentation "一条命令的结果：成功值、条件、错误码与可恢复项。"))

(define-condition command-failed (eikonal.base:eikonal.error)
  ((outcome :initarg :outcome :reader command-failed-outcome))
  (:report (lambda (condition stream)
             (let ((outcome (command-failed-outcome condition)))
               (format stream "~a: ~a"
                       (or (command-outcome-code outcome) "COMMAND_FAILED")
                       (or (command-outcome-message outcome) condition))))))

(defvar *command-outcome* nil
  "当前命令的结果对象：`EXECUTE-COMMAND` 绑定，命令边界（:AROUND）往里填。

动态绑定而不是 frame 槽：agent 的调用套在 `COM-EDITOR-CALL-COMMAND` 里，
嵌套命令各有各的结果，frame 槽会被外层覆盖。")

(defvar *command-outcome-command* nil
  "`*COMMAND-OUTCOME*` 对应的命令名。

命令体里再跑一条**别的**命令时，外面那次绑定的结果对象不能被当成它的：边界只在
命令名对得上时才认这笔绑定，否则给嵌套命令单开一个结果对象。")

(defparameter +command-handoff-command-names+
  '(com-editor-call-command com-editor-bridge-read)
  "帧交接命令：它们的结果对象就是「被交接的那条命令」，不要再覆盖 frame 的最近结果。

它们本身也是命令（要借命令循环在 frame 线程上跑），但用户/agent 关心的是里面那条。")

(defun make-command-outcome (&key (status :ok) command args undo-group value)
  (make-instance 'command-outcome
                 :status status :command command :args args
                 :undo-group undo-group :value value))

(defun command-outcome-ok-p (outcome)
  (and outcome (eq (command-outcome-status outcome) :ok)))

(defun command-outcome-failed-p (outcome)
  (and outcome (eq (command-outcome-status outcome) :failed)))

(defun command-outcome-cancelled-p (outcome)
  (and outcome (eq (command-outcome-status outcome) :cancelled)))

(defun command-outcome-plist (outcome)
  "OUTCOME 的线格式；字段与 refoundation §5.2 的工具结果同形。"
  (and outcome
       (list :status (command-outcome-status outcome)
             :command (let ((command (command-outcome-command outcome)))
                        (and command (string-downcase (string command))))
             :args (command-outcome-args outcome)
             :value (command-outcome-value outcome)
             :code (command-outcome-code outcome)
             :message (command-outcome-message outcome)
             :recoveries (command-outcome-recoveries outcome)
             :undo-group (command-outcome-undo-group outcome))))

(defun command-condition-code (condition)
  "条件 → 稳定错误码（agent 与门禁只认码，不解析人类可读的 message）。"
  (cond
    ((ignore-errors (typep condition 'eikonal.clim:abort-gesture)) "CANCELLED")
    ((typep condition 'eikonal.base:document-operation-not-allowed)
     "OPERATION_NOT_ALLOWED")
    ((typep condition 'eikonal.base:document-operation-unsupported)
     "OPERATION_UNSUPPORTED")
    (t "COMMAND_FAILED")))

(defun %command-recoveries (condition)
  "失败点上人 / agent 可以选的 restart。

只收**关键字命名**的：那是本项目 restart 的约定（refoundation §3.4 的 5 条），
CLIM 自己的 ABORT / CONTINUE 之类不是业务恢复项。"
  (loop for restart in (compute-restarts condition)
        for name = (ignore-errors (restart-name restart))
        when (keywordp name)
          collect (list :name name :label (princ-to-string restart))))

(defun record-command-failure (outcome condition)
  "把 CONDITION 填进 OUTCOME；可在 handler-bind 里调用（restart 还活着）。"
  (setf (command-outcome-status outcome)
        (if (ignore-errors (typep condition 'eikonal.clim:abort-gesture))
            :cancelled
            :failed)
        (command-outcome-condition outcome) condition
        (command-outcome-code outcome) (command-condition-code condition)
        (command-outcome-message outcome) (princ-to-string condition)
        (command-outcome-recoveries outcome) (%command-recoveries condition))
  outcome)

(defun execute-command (frame command &key args)
  "跑 COMMAND（符号）与 ARGS，返回 COMMAND-OUTCOME。

和键盘 / M-x 走**同一个** `EXECUTE-FRAME-COMMAND` 边界（撤销分组、document 事务、
after-command-hook 都在那里），区别只是这里带一个结果对象回来：命令体失败不往外
抛，由调用方按 `:status` 决定（agent 拿 `:code` / `:recoveries`，人看迷你缓冲）。"
  (let ((outcome (make-command-outcome :command command :args args)))
    (let ((*command-outcome* outcome)
          (*command-outcome-command* command))
      (handler-case
          (setf (command-outcome-value outcome)
                (eikonal.clim:execute-frame-command frame (cons command args)))
        (eikonal.clim:abort-gesture (condition)
          (record-command-failure outcome condition))
        (error (condition)
          (record-command-failure outcome condition))))
    outcome))
