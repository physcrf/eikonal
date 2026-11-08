;;; 审计：命令结果协议（Cut 2）—— 一条执行路径，成功给值、失败给条件与恢复项。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load check-command-outcome.lisp
;;;
;;; 锁住四件事：
;;;   1. `EXECUTE-COMMAND` 与键盘走同一个 `EXECUTE-FRAME-COMMAND` 边界，结果对象
;;;      带回 :ok / :failed、错误码、message 与 restarts；
;;;   2. 命令体失败不再把字符串抛给 agent，而是 `COMMAND-FAILED` 带着 outcome；
;;;   3. 失败点上由关键字命名的 restart 会出现在 :recoveries 里；
;;;   4. 普通（非帧交接）命令的结果落在 frame 上，键盘/脚本自省可读。
;;;
;;; 所有调用都走 frame 线程：直接调 `EXECUTE-COMMAND` / `EXECUTE-FRAME-COMMAND`
;;; 会落在审计线程上，把命令循环搅乱（实测随后 platform 调用会挂住）。
(cl:in-package #:cl-user)
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.api" :silent t))

(load (merge-pathnames "audit-support.lisp" *load-truename*))

(defparameter *frame* nil)
(defparameter *probe-ran* nil)
(defparameter *inner-outcome* nil)

(eikonal.clim.sys:make-process
 (lambda ()
   (setf *frame* (eikonal.clim:make-application-frame 'eikonal.editor.base::eikonal))
   (eikonal.clim:run-frame-top-level *frame*))
 :name "command-outcome-audit")

(defun wait-until (predicate &key (seconds 30))
  (loop repeat (round (* seconds 100))
        until (funcall predicate)
        do (sleep 0.01))
  (funcall predicate))

(wait-until (lambda () (and *frame*
                            (eq (ignore-errors (eikonal.clim:frame-state *frame*))
                                :enabled)
                            (eikonal.clim.internals::frame-process *frame*))))

(defun call (name args)
  (eikonal.api:platform-call-command name args :frame *frame*))

(defun run-on-frame (command)
  "把 COMMAND 交给 frame 线程执行（与 agent 同一个交接），返回它的 outcome。"
  (eikonal.editor.base::editor-call-command-in-frame *frame* command '()))

(defun refuses-p (thunk code)
  (handler-case (progn (funcall thunk) nil)
    (eikonal.editor.base::command-failed (condition)
      (search code (princ-to-string condition)))
    (error (condition)
      (search code (princ-to-string condition)))))

;;; ---------------------------------------------------------------------------
;;; 审计用命令
;;; ---------------------------------------------------------------------------

(eikonal.editor.base:define-user-command
    (audit-command-outcome-ok
     :name "Audit command outcome ok"
     :command-table eikonal.editor.base::global-table
     :safety :read :approval :never :agent-callable :yes) ()
  "审计用：成功返回一个值。"
  (setf *probe-ran* t)
  :ok-value)

(eikonal.editor.base:define-user-command
    (audit-command-outcome-fail
     :name "Audit command outcome fail"
     :command-table eikonal.editor.base::global-table
     :safety :read :approval :never :agent-callable :yes) ()
  "审计用：命令体报一个普通错误。"
  (error "audit boom"))

(eikonal.editor.base:define-user-command
    (audit-command-outcome-restartable
     :name "Audit command outcome restartable"
     :command-table eikonal.editor.base::global-table
     :safety :read :approval :never :agent-callable :yes) ()
  "审计用：失败点上提供 :RETRY restart。"
  (restart-case (error 'eikonal.base:eikonal.error)
    (:retry () :retried)))

(eikonal.editor.base:define-user-command
    (audit-command-outcome-undeclared
     :name "Audit command outcome undeclared"
     :command-table eikonal.editor.base::global-table
     :safety :read :approval :never) ()
  "审计用：没有声明 :agent-callable，必须 fail-closed。"
  (setf *probe-ran* t))

;; 下面三条在 frame 线上跑 `EXECUTE-COMMAND`，把内部结果放进 *INNER-OUTCOME*。
(eikonal.editor.base:define-internal-command
    (audit-command-outcome-run
     :name "Audit command outcome run"
     :command-table eikonal.editor.base::global-table) ()
  (setf *inner-outcome*
        (eikonal.editor.base:execute-command *frame* 'audit-command-outcome-ok))
  :wrapped)

(eikonal.editor.base:define-internal-command
    (audit-command-outcome-run-fail
     :name "Audit command outcome run fail"
     :command-table eikonal.editor.base::global-table) ()
  (setf *inner-outcome*
        (eikonal.editor.base:execute-command *frame* 'audit-command-outcome-fail))
  :wrapped)

(eikonal.editor.base:define-internal-command
    (audit-command-outcome-run-restartable
     :name "Audit command outcome run restartable"
     :command-table eikonal.editor.base::global-table) ()
  (setf *inner-outcome*
        (eikonal.editor.base:execute-command
         *frame* 'audit-command-outcome-restartable))
  :wrapped)

;;; ---------------------------------------------------------------------------
;;; 1. EXECUTE-COMMAND：成功、失败、恢复项（都在 frame 线程上跑）
;;; ---------------------------------------------------------------------------

(setf *probe-ran* nil *inner-outcome* nil)
(let ((outer (run-on-frame 'audit-command-outcome-run)))
  (check "帧交接本身也走命令边界：:ok"
         (eq :ok (eikonal.editor.base:command-outcome-status outer)))
  (let ((outcome *inner-outcome*))
    (check "execute-command 成功：:ok 且带值"
           (and (eq :ok (eikonal.editor.base:command-outcome-status outcome))
                (eq :ok-value (eikonal.editor.base:command-outcome-value outcome)))
           (format nil "~s" (eikonal.editor.base:command-outcome-plist outcome)))
    (check "execute-command 成功：命令真的跑了"
           (not (null *probe-ran*)))))

(setf *inner-outcome* nil)
(run-on-frame 'audit-command-outcome-run-fail)
(let ((outcome *inner-outcome*))
  (check "execute-command 失败：:failed + COMMAND_FAILED"
         (and (eq :failed (eikonal.editor.base:command-outcome-status outcome))
              (string= "COMMAND_FAILED"
                       (eikonal.editor.base:command-outcome-code outcome)))
         (format nil "~s" (eikonal.editor.base:command-outcome-plist outcome)))
  (check "execute-command 失败：message 是条件文本"
         (search "audit boom"
                 (or (eikonal.editor.base:command-outcome-message outcome) "")))
  (check "execute-command 失败：condition 留在结果里"
         (not (null (eikonal.editor.base:command-outcome-condition outcome)))))

(setf *inner-outcome* nil)
(run-on-frame 'audit-command-outcome-run-restartable)
(let ((outcome *inner-outcome*))
  (check "execute-command 失败：restart 进 :recoveries"
         (let* ((recoveries (eikonal.editor.base:command-outcome-recoveries outcome))
                (retry (find :retry recoveries
                             :key (lambda (entry) (getf entry :name)))))
           (and retry (getf retry :label)))
         (format nil "~s" (eikonal.editor.base:command-outcome-recoveries outcome))))

;;; ---------------------------------------------------------------------------
;;; 2. 键盘 / 脚本路径：普通命令的结果落在 frame 上
;;; ---------------------------------------------------------------------------

;; 这条命令在 frame 线程上再发一条**普通**命令（不经 EXECUTE-COMMAND）：它的结果对象
;; 没有外部绑定，边界应该把它记到 frame 上。
(eikonal.editor.base:define-internal-command
    (audit-command-outcome-keyboard
     :name "Audit command outcome keyboard"
     :command-table eikonal.editor.base::global-table) ()
  (eikonal.clim:execute-frame-command *frame* '(audit-command-outcome-ok))
  :wrapped)

(run-on-frame 'audit-command-outcome-keyboard)
(let ((outcome (eikonal.editor.base::frame-last-command-outcome *frame*)))
  (check "键盘路径：frame 上记着最近一条普通命令的结果"
         (and outcome
              (eq :ok (eikonal.editor.base:command-outcome-status outcome))
              (eq :ok-value (eikonal.editor.base:command-outcome-value outcome)))
         (format nil "~s" (eikonal.editor.base:command-outcome-plist outcome))))

;;; ---------------------------------------------------------------------------
;;; 3. agent 路径：platform-call-command 是同一个边界
;;; ---------------------------------------------------------------------------

(setf *probe-ran* nil)
(let ((row (call "audit-command-outcome-ok" '())))
  (check "platform 成功：返回 outcome 形状的 plist"
         (and (eq :ok (getf row :status))
              (eq :ok-value (getf row :value))
              (string= "audit-command-outcome-ok" (getf row :command)))
         (format nil "~s" row))
  (check "platform 成功：命令真的跑了" (not (null *probe-ran*))))

(check "platform 失败：COMMAND-FAILED 带 outcome 与错误码"
       (handler-case
           (progn (call "audit-command-outcome-fail" '()) nil)
         (eikonal.editor.base::command-failed (condition)
           (let ((outcome (eikonal.editor.base::command-failed-outcome condition)))
             (and (eq :failed (eikonal.editor.base:command-outcome-status outcome))
                  (string= "COMMAND_FAILED"
                           (eikonal.editor.base:command-outcome-code outcome)))))))

(check "platform 失败：agent 能从条件文本里读到错误码"
       (handler-case
           (progn (call "audit-command-outcome-restartable" '()) nil)
         (error (condition)
           (search "COMMAND_FAILED" (princ-to-string condition)))))

(check "没声明 :agent-callable 的命令仍被拒绝（COMMAND_NOT_AGENT_CALLABLE）"
       (refuses-p (lambda () (call "audit-command-outcome-undeclared" '()))
                  "COMMAND_NOT_AGENT_CALLABLE"))

(unless (report-audit :label "命令结果协议")
  (uiop:quit 1))
(format t "~&@@@ COMMAND-OUTCOME-OK~%")
(finish-output)
(uiop:quit 0)
