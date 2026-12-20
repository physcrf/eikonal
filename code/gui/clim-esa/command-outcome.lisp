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
   (backtrace :initarg :backtrace :initform nil :accessor command-outcome-backtrace)
   (eikonal.editor.platform:debug-report :initarg :debug-report :initform nil :accessor command-outcome-debug-report)
   (undo-group :initarg :undo-group :initform nil :accessor command-outcome-undo-group))
  (:documentation "一条命令的结果：成功值、条件、错误码与可恢复项。"))

(define-condition command-failed (base:eikonal.error)
  ((outcome :initarg :outcome :reader command-failed-outcome))
  (:report (lambda (condition stream)
             (let ((outcome (command-failed-outcome condition)))
               (format stream "~a: ~a~@[（恢复项：~{~a~^, ~}；用 recovery 参数重调）~]"
                       (or (command-outcome-code outcome) "COMMAND_FAILED")
                       (or (command-outcome-message outcome) condition)
                       (loop for entry in (command-outcome-recoveries outcome)
                             collect (string-downcase
                                      (symbol-name (getf entry :name)))))))))

(defvar *command-outcome* nil
  "当前命令的结果对象：`EXECUTE-COMMAND` 绑定，命令边界（:AROUND）往里填。

动态绑定而不是 frame 槽：agent 的命令交接借 `COM-EDITOR-BRIDGE-READ` 在 frame
线程上跑，嵌套命令各有各的结果，frame 槽会被外层覆盖。")

(defvar *command-outcome-command* nil
  "`*COMMAND-OUTCOME*` 对应的命令名。

命令体里再跑一条**别的**命令时，外面那次绑定的结果对象不能被当成它的：边界只在
命令名对得上时才认这笔绑定，否则给嵌套命令单开一个结果对象。")

(defparameter +command-handoff-command-names+
  '(eikonal.editor.platform:com-editor-bridge-read)
  "帧交接命令：它的结果对象就是「被交接的那条命令」，不要再覆盖 frame 的最近结果。

它本身也是命令（要借命令循环在 frame 线程上跑），但用户/agent 关心的是里面那条。")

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
  "OUTCOME 的线格式；字段与 refoundation §5.2 的工具结果同形。

仅 strict 失败时多一个 `:DEBUG-REPORT`；普通路径的字段与大小不变。"
  (and outcome
       (let ((plist
               (list :status (command-outcome-status outcome)
                     :command (let ((command (command-outcome-command outcome)))
                                (and command (string-downcase (string command))))
                     :args (command-outcome-args outcome)
                     :value (command-outcome-value outcome)
                     :code (command-outcome-code outcome)
                     :message (command-outcome-message outcome)
                     ;; ER2.5: an agent routes on the condition's type and the
                     ;; restart names, not on the human-readable message.
                     :condition-type
                     (let ((condition (command-outcome-condition outcome)))
                       (and condition
                            (string-downcase
                             (symbol-name (class-name (class-of condition))))))
                     :restarts
                     (loop for entry in (command-outcome-recoveries outcome)
                           collect (getf entry :name))
                     :recoveries (command-outcome-recoveries outcome)
                     :undo-group (command-outcome-undo-group outcome))))
         (if (command-outcome-debug-report outcome)
             (append plist (list :debug-report
                                 (command-outcome-debug-report outcome)))
             plist))))

(defun command-condition-code (condition)
  "条件 → 稳定错误码（agent 与门禁只认码，不解析人类可读的 message）。"
  (cond
    ((with-noted-errors () (typep condition 'eikonal.clim:abort-gesture)) "CANCELLED")
    ((typep condition 'base:document-operation-not-allowed)
     "OPERATION_NOT_ALLOWED")
    ((typep condition 'base:document-operation-unsupported)
     "OPERATION_UNSUPPORTED")
    (t "COMMAND_FAILED")))

(defun %command-recoveries (condition)
  "失败点上人 / agent 可以选的 restart。

只收**关键字命名**的：那是本项目 restart 的约定（refoundation §3.4 的 5 条），
CLIM 自己的 ABORT / CONTINUE 之类不是业务恢复项。同名 restart 只留最内层一个。"
  (let ((seen (make-hash-table :test #'eq))
        (items '()))
    (dolist (restart (compute-restarts condition))
      (let ((name (with-noted-errors () (restart-name restart))))
        (when (and (keywordp name) (not (gethash name seen)))
          (setf (gethash name seen) t)
          (push (list :name name :label (princ-to-string restart)) items))))
    (nreverse items)))

(defvar *command-interactive-p* t
  "当前命令有没有人坐在键盘前。`EXECUTE-COMMAND`（agent/脚本）绑成 NIL：
失败时只回结果对象，不弹恢复选项。")

(defvar *command-restart-chooser* nil
  "失败点上由谁选 restart。NIL = 不选（结果保持 :failed）；:prompt = 迷你缓冲问一句；
函数 = 接收 OUTCOME，回答 restart 名字（关键字）或 NIL。")

(defvar *command-restart-prompt-p* nil
  "T 时键盘/M-x 命令失败会在迷你缓冲问 restart（LD1.5 人侧 live restart）。

默认 NIL：失败只显示一行消息，不打断输入；用 M-x eikonal.editor.platform:lisp-command-restart-toggle
打开。agent 的 execute-command :recovery 仍然自己选，不弹提示。")

(defun prompt-command-restart (outcome)
  "迷你缓冲里列出 :recoveries，读一行名字；回车取消。"
  (let* ((frame eikonal.clim:*application-frame*)
         (recoveries (command-outcome-recoveries outcome))
         (names (loop for entry in recoveries
                      collect (string-downcase
                               (symbol-name (getf entry :name)))))
         (prompt (format nil "命令失败：~a~%恢复：~{~a~^ / ~}（直接回车取消） "
                         (or (command-outcome-message outcome) "未知错误")
                         names)))
    (when (and frame (typep frame 'eikonal))
      (let ((answer (with-noted-errors ()
                     (%chat-call "READ-MINIBUFFER-LINE"
                      (eikonal.clim:frame-standard-input frame) prompt))))
        (when (and answer (plusp (length answer)))
          (let ((wanted (string-downcase (string-trim '(#\Space #\Tab) answer))))
            (loop for entry in recoveries
                  for name = (getf entry :name)
                  when (string= wanted (string-downcase (symbol-name name)))
                    do (return name))))))))

(defun maybe-recover-command (outcome)
  "失败点上尝试让 chooser 选一个 restart 并调用它。

只在人机交互（`*COMMAND-INTERACTIVE-P*`）且确实有恢复项时问；调用 restart 会让
命令从失败点继续跑，所以结果对象先按成功重置 —— 若再次失败，边界会重新记一次。
"
  (when (and (eq (command-outcome-status outcome) :failed)
             (command-outcome-recoveries outcome)
             *command-interactive-p*
             *command-restart-chooser*)
    (let* ((condition (command-outcome-condition outcome))
           (choice (if (eq *command-restart-chooser* :prompt)
                       (prompt-command-restart outcome)
                       (funcall *command-restart-chooser* outcome))))
      (when choice
        (let ((restart (find-restart choice condition)))
          (when restart
            (setf (command-outcome-status outcome) :ok
                  (command-outcome-code outcome) nil
                  (command-outcome-message outcome) nil
                  (command-outcome-recoveries outcome) nil)
            (invoke-restart restart)
            choice))))))

(defun record-command-failure (outcome condition)
  "把 CONDITION 填进 OUTCOME；可在 handler-bind 里调用（restart 还活着）。"
  (setf (command-outcome-status outcome)
        (if (with-noted-errors () (typep condition 'eikonal.clim:abort-gesture))
            :cancelled
            :failed)
        (command-outcome-condition outcome) condition
        (command-outcome-code outcome) (command-condition-code condition)
        (command-outcome-message outcome) (princ-to-string condition)
        (command-outcome-recoveries outcome) (%command-recoveries condition))
  ;; LD1.1：失败现场的结构化栈。只在失败时取（handler 里栈还活着），正常路径
  ;; 不付这个成本；EVAL-BACKTRACE 加载后才有这个函数。
  (when (fboundp 'eikonal.editor.platform:%eval-backtrace-frames)
    (setf (command-outcome-backtrace outcome)
          (with-noted-errors ()
            (funcall 'eikonal.editor.platform:%eval-backtrace-frames :limit 20))))
  ;; LD1.4：strict 失败时把现场合并进结果对象（默认关）。
  (when (and (boundp 'eikonal.document:*eikonal-strict*)
             eikonal.document:*eikonal-strict*
             (fboundp 'eikonal.editor.platform:debug-report))
    (setf (command-outcome-debug-report outcome)
          (with-noted-errors ()
            (funcall 'eikonal.editor.platform:debug-report
                     :condition condition
                     :frame (and (boundp 'eikonal.clim:*application-frame*)
                                 (symbol-value 'eikonal.clim:*application-frame*))))))
  ;; Opt-in post-mortem for field reports: the minibuffer only has room for one
  ;; line, and the command/args are what identify an arity failure.
  (let ((path (uiop:getenv "EIKONAL_ERROR_LOG")))
    (when (and path (plusp (length path)))
      ;; swallow-ok: optional EIKONAL_ERROR_LOG post-mortem; failure must not mask the command result
      (ignore-errors
        (with-open-file (out path :direction :output :if-exists :append
                                  :if-does-not-exist :create
                                  :external-format :utf-8)
          (format out "~&COMMAND: ~s~%ARGS: ~s~%CONDITION: ~a~%"
                  (command-outcome-command outcome)
                  (command-outcome-args outcome)
                  condition)
          (sb-debug:print-backtrace :stream out :count 40)))))
  outcome)

(defun execute-command (frame command &key args recovery)
  "跑 COMMAND（符号）与 ARGS，返回 COMMAND-OUTCOME。

RECOVERY 是失败时要调用的 restart 名字（关键字/字符串）：agent 先拿到
`:recoveries`，再带同一个名字重调一次，失败点上就会调这个 restart 继续执行。

LD1.5 起命令边界提供四个具名 restart：`:RETRY`（重跑整条命令；补丁后重试）、
`:CONTINUE`（带一个值继续）、`:SKIP`（跳过，结果 :CANCELLED）、`:ABORT`
（取消，结果 :CANCELLED）；`:USE-VALUE` 与 `:CONTINUE` 一样带一个值继续，入口
按常见的 Lisp restart 名字提供。`:RETRY` 会开一条**新的**命令事务，不会二次提交
刚才已经提交的事务；只读或失败在编辑之前的命令最安全。

和键盘 / M-x 走**同一个** `EXECUTE-FRAME-COMMAND` 边界（撤销分组、document 事务、
after-command-hook 都在那里），区别只是这里带一个结果对象回来：命令体失败不往外
抛，由调用方按 `:status` 决定（agent 拿 `:code` / `:recoveries`，人看迷你缓冲）。"
  (check-editor-thread 'execute-command)
  (let ((outcome (make-command-outcome :command command :args args)))
    (let ((*command-outcome* outcome)
          (*command-outcome-command* command)
          ;; agent / 脚本没有人在键盘前：失败只回结果对象，不弹恢复选项；带了
          ;; RECOVERY 就等价于「替我选这个 restart」。
          (*command-interactive-p* (not (null recovery)))
          (*command-restart-chooser*
            (when recovery
              (let ((choice (if (keywordp recovery)
                                recovery
                                (intern (string-upcase recovery) :keyword))))
                (lambda (outcome)
                  (declare (ignore outcome))
                  choice)))))
      (restart-case
          (handler-case
              (setf (command-outcome-value outcome)
                    (eikonal.clim:execute-frame-command frame (cons command args)))
            (eikonal.clim:abort-gesture (condition)
              (unless (eq (command-outcome-status outcome) :failed)
                (record-command-failure outcome condition)))
            (error (condition)
              ;; 命令边界（HANDLER-BIND）已经记过就别再记：它是在 restart 还活着时记的，
              ;; 这里栈已经展开，再记会把 :recoveries 抹成 NIL。
              (unless (eq (command-outcome-status outcome) :failed)
                (record-command-failure outcome condition))))
        (:retry ()
          :report "重新执行这条命令（补丁后）"
          (return-from execute-command
            (execute-command frame command :args args)))
        (:continue (&optional (value nil))
          :report "带一个值继续"
          (setf (command-outcome-status outcome) :ok
                (command-outcome-value outcome) value
                (command-outcome-code outcome) nil
                (command-outcome-message outcome) nil
                (command-outcome-recoveries outcome) nil)
          value)
        (:use-value (&optional (value nil))
          :report "用一个值继续"
          (setf (command-outcome-status outcome) :ok
                (command-outcome-value outcome) value
                (command-outcome-code outcome) nil
                (command-outcome-message outcome) nil
                (command-outcome-recoveries outcome) nil)
          value)
        (:skip ()
          :report "跳过这条命令"
          (setf (command-outcome-status outcome) :cancelled
                (command-outcome-code outcome) "COMMAND_SKIPPED"
                (command-outcome-message outcome) "命令已跳过")
          nil)
        (:abort ()
          :report "取消命令"
          (setf (command-outcome-status outcome) :cancelled
                (command-outcome-code outcome) "COMMAND_ABORTED"
                (command-outcome-message outcome) "命令已取消")
          nil)))
    outcome))
