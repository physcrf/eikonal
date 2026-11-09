;;; 命令契约审计（LM1-A）：元数据唯一源、fail-closed、同一条执行路径、撤销组。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load check-command-contract.lisp
;;;
;;; 分两段：
;;;   1. 数据段（无 frame）：登记表覆盖 14 条可调用命令；`platform-command-policy`
;;;      只读元数据，`platform.lisp` 里不再有第二张业务表；未声明命令 fail-closed；
;;;      非法声明在登记时就被拒绝。
;;;   2. 帧段（离屏 frame）：现场定义一个声明 `:agent-callable :yes` 的命令，不改
;;;      `platform.lisp` 就能被 `platform-call-command` 调用；未声明的仍被拒；
;;;      M-x 与 platform 调用都进入 `EXECUTE-FRAME-COMMAND`；撤销组与命令实际
;;;      产生的 document 改动一致。
(cl:in-package #:cl-user)
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.api" :silent t))

(load (merge-pathnames "audit-support.lisp" *load-truename*))

;;; ---------------------------------------------------------------------------
;;; 1. 数据段
;;; ---------------------------------------------------------------------------

(defparameter *contract-commands*
  '(("undo" :safety :write :approval :never :undo-group nil :callable :yes)
    ("redo" :safety :write :approval :never :undo-group nil :callable :yes)
    ("comment-line" :safety :write :approval :never :undo-group t :callable :yes)
    ("uncomment-line" :safety :write :approval :never :undo-group t :callable :yes)
    ("toggle-read-only" :safety :write :approval :never :undo-group nil :callable :yes)
    ("set-mode" :safety :write :approval :never :undo-group nil :callable :yes)
    ("split-window" :safety :write :approval :never :undo-group nil :callable :yes)
    ("delete-window" :safety :write :approval :never :undo-group nil :callable :yes)
    ("delete-other-windows" :safety :write :approval :never :undo-group nil :callable :yes)
    ("toggle-main-document-surface" :safety :write :approval :never
                                     :undo-group nil :callable :yes)
    ("save-buffer" :safety :write :approval :never :undo-group nil :callable :conditional)
    ("revert-buffer" :safety :destructive :approval :ask :undo-group t :callable :conditional)
    ("chat-interrupt" :safety :write :approval :never :undo-group nil :callable :yes)
    ("new-chat" :safety :write :approval :never :undo-group nil :callable :yes))
  "契约 §5 的 14 条命令；期望值写在这里，登记表是唯一实现来源。")

(check "`PLATFORM.LISP` 不再保留 `*PLATFORM-COMMAND-POLICY*` 业务表"
       (null (ignore-errors
               (symbol-value 'eikonal.editor.base::*platform-command-policy*))))

(dolist (entry *contract-commands*)
  (destructuring-bind (name &key safety approval undo-group callable) entry
    (let* ((symbol (eikonal.editor.base::help-find-symbol name :kind :function))
           (row (eikonal.api:platform-command name))
           (metadata (and symbol (eikonal.editor.base:command-metadata symbol)))
           (policy (and symbol (eikonal.api:platform-command-policy symbol))))
      (check (format nil "~a：命令定义处声明了元数据" name)
             (and symbol (eikonal.editor.base:command-declared-p symbol)))
      (check (format nil "~a：元数据 :safety = ~a" name safety)
             (eq safety (getf metadata :safety))
             (format nil "~s" (getf metadata :safety)))
      (check (format nil "~a：元数据 :approval = ~a" name approval)
             (eq approval (getf metadata :approval))
             (format nil "~s" (getf metadata :approval)))
      (check (format nil "~a：元数据 :undo-group = ~s" name undo-group)
             (eq (and undo-group t) (getf metadata :undo-group)))
      (check (format nil "~a：元数据 :agent-callable = ~a" name callable)
             (eq callable (getf metadata :agent-callable)))
      (check (format nil "~a：platform 策略读的是同一份元数据" name)
             (equal (getf policy :callable) callable)
             (format nil "~s" policy))
      (check (format nil "~a：platform-command 行带 :declared t" name)
             (and row (eq t (getf row :declared))))
      (check (format nil "~a：platform-command 行带策略字段" name)
             (and row
                  (eq safety (getf row :safety))
                  (eq approval (getf row :approval))
                  (eq (and undo-group t) (getf row :undo-group))
                  (eq callable (getf row :agent-callable))))
      (when (eq callable :conditional)
        (check (format nil "~a：:conditional 带前置条件说明与谓词" name)
               (and (getf policy :condition)
                    (fboundp (or (getf policy :condition-predicate)
                                 'eikonal.editor.base::platform-buffer-has-file-p))))))))

(let ((find-file (eikonal.api:platform-command "find-file")))
  (check "未声明命令 fail-closed：:agent-callable :no"
         (eq :no (getf find-file :agent-callable)))
  (check "未声明命令 fail-closed：:approval :ask"
         (eq :ask (getf find-file :approval)))
  (check "未声明命令 fail-closed：:safety :write"
         (eq :write (getf find-file :safety)))
  (check "未声明命令标 :declared nil"
         (null (getf find-file :declared))))

(check "没登记过的符号拿 fail-closed 缺省"
       (equal (eikonal.api:platform-command-policy 'cl-user::no-such-command)
              '(:callable :no :safety :write :approval :ask :undo-group nil
                :condition nil :condition-predicate nil :declared nil)))

;;; 非法声明在登记期就报错（不是等 agent 调用）。
(flet ((refuses-p (thunk)
         (handler-case (progn (funcall thunk) nil) (error () t))))
  (check "拒绝未知 :safety"
         (refuses-p (lambda ()
                      (eikonal.editor.base:register-command-metadata
                       'cl-user::audit-bad-safety :safety :banana))))
  (check "拒绝未知 :approval"
         (refuses-p (lambda ()
                      (eikonal.editor.base:register-command-metadata
                       'cl-user::audit-bad-approval :approval :sometimes))))
  (check "拒绝未知 :agent-callable"
         (refuses-p (lambda ()
                      (eikonal.editor.base:register-command-metadata
                       'cl-user::audit-bad-callable :agent-callable :maybe))))
  (check "拒绝没有条件的 :conditional"
         (refuses-p (lambda ()
                      (eikonal.editor.base:register-command-metadata
                       'cl-user::audit-bad-conditional :agent-callable :conditional)))))

;;; 所有声明过元数据的命令都必须真的是用户命令（内部命令的声明没有调用意义）。
(check "声明过元数据的命令都是用户命令"
       (every (lambda (pair)
                (eikonal.editor.base::user-command-p (car pair)))
              (eikonal.editor.base:all-command-metadata)))

;;; ---------------------------------------------------------------------------
;;; 2. 帧段
;;; ---------------------------------------------------------------------------

(defvar *audit-probe-ran* nil)
(defvar *audit-probe-thread* nil
  "探针命令实际执行的线程；W4 用它证明命令落在 frame 线程上。")
(defvar *executed-commands* '()
  "当前审计里经过 `EXECUTE-FRAME-COMMAND` 的命令符号（最近的在前）。")

(defmethod eikonal.clim:execute-frame-command :around
    ((frame eikonal.editor.base:eikonal) command)
  (push (if (consp command) (car command) command) *executed-commands*)
  (call-next-method))

(defvar *frame* nil)

(eikonal.clim.sys:make-process
 (lambda ()
   (setf *frame* (eikonal.clim:make-application-frame 'eikonal.editor.base::eikonal))
   (eikonal.clim:run-frame-top-level *frame*))
 :name "command-contract-audit")

(defun wait-until (predicate &key (seconds 30))
  (loop repeat (round (* seconds 100))
        until (funcall predicate)
        do (sleep 0.01))
  (funcall predicate))

(wait-until (lambda () (and *frame*
                            (eq (ignore-errors (eikonal.clim:frame-state *frame*))
                                :enabled)
                            (eikonal.clim.internals::frame-process *frame*))))

(check "离屏 frame 起来了"
       (and *frame* (eq (eikonal.clim:frame-state *frame*) :enabled)))

;;; W4：读交接必须真的换线程。审计线程调 EDITOR-CALL-ON-FRAME，thunk 里的
;;; CURRENT-PROCESS 必须是 frame 的 process；否则「reads 留在 frame 线程」只是注释。
(let* ((frame-thread (eikonal.clim.internals::frame-process *frame*))
       (caller-thread (eikonal.clim.sys:current-process))
       (ran-on nil)
       (value (eikonal.editor.base::editor-call-on-frame
               *frame*
               (lambda ()
                 (setf ran-on (eikonal.clim.sys:current-process))
                 :handoff-ok))))
  (check "frame 有独立线程（交接才可观测）"
         (and frame-thread (not (eq frame-thread caller-thread)))
         (format nil "frame=~s caller=~s" frame-thread caller-thread))
  (check "editor-call-on-frame：thunk 在 frame 线程上执行"
         (eq ran-on frame-thread)
         (format nil "ran-on=~s frame=~s" ran-on frame-thread))
  (check "editor-call-on-frame：调用线程没有执行 thunk"
         (not (eq ran-on caller-thread)))
  (check "editor-call-on-frame：返回值原样取回"
         (eq :handoff-ok value)))

(defun call (name args)
  (eikonal.api:platform-call-command name args :frame *frame*))

(defun refuses-p (thunk &optional (needle nil))
  (handler-case
      (progn (funcall thunk) nil)
    (error (condition)
      (or (null needle)
          (search needle (princ-to-string condition))))))

;;; 不改 `platform.lisp`，只声明元数据：可被调用。
(eikonal.editor.base:define-user-command
    (audit-command-contract-probe
     :name "Audit command contract probe"
     :command-table eikonal.editor.base::global-table
     :safety :write :approval :never :undo-group nil :agent-callable :yes) ()
  "审计用：声明 :agent-callable :yes 后无需改 platform.lisp 即可被调用。"
  (setf *audit-probe-ran* t
        *audit-probe-thread* (eikonal.clim.sys:current-process)))

(eikonal.editor.base:define-user-command
    (audit-command-contract-undeclared
     :name "Audit command contract undeclared"
     :command-table eikonal.editor.base::global-table) ()
  "审计用：没有声明元数据，必须 fail-closed。"
  (setf *audit-probe-ran* t))

(eikonal.editor.base:define-user-command
    (audit-command-contract-conditional
     :name "Audit command contract conditional"
     :command-table eikonal.editor.base::global-table
     :agent-callable :conditional :condition "审计条件永远不满足"
     :condition-predicate (lambda (frame) (declare (ignore frame)) nil)) ()
  "审计用：条件谓词返回 NIL，调用必须在执行前被拒。"
  (setf *audit-probe-ran* t))

(eikonal.editor.base:define-user-command
    (audit-command-contract-conditional-true
     :name "Audit command contract conditional true"
     :command-table eikonal.editor.base::global-table
     :agent-callable :conditional :condition "审计条件永远满足"
     :condition-predicate (lambda (frame) (declare (ignore frame)) t)) ()
  "审计用：条件谓词返回 T，可以调用。"
  (setf *audit-probe-ran* t))

;;; 条件谓词是函数时，`REGISTER-COMMAND-METADATA` 必须接受（上面已经用 LAMBDA 声明过）。
(check "条件谓词可以是函数对象"
       (functionp (getf (eikonal.editor.base:command-metadata
                         'cl-user::audit-command-contract-conditional-true)
                        :condition-predicate)))

(setf *audit-probe-ran* nil
      *executed-commands* '())
(let ((row (call "audit-command-contract-probe" '())))
  (check "新命令只靠声明就能被 platform-call-command 调用"
         (and *audit-probe-ran*
              (string= "audit-command-contract-probe" (getf row :command))))
  (check "platform 调用经过 execute-frame-command"
         (member 'cl-user::audit-command-contract-probe *executed-commands*))
  (check "platform 命令在 frame 线程上执行"
         (eq *audit-probe-thread*
             (eikonal.clim.internals::frame-process *frame*))
         (format nil "ran-on=~s frame=~s" *audit-probe-thread*
                 (eikonal.clim.internals::frame-process *frame*)))
  (check "platform 调用经过帧交接（com-editor-bridge-read）"
         (member 'eikonal.editor.base::com-editor-bridge-read *executed-commands*)))

(setf *audit-probe-ran* nil)
(check "没有声明的命令仍被拒绝（COMMAND_NOT_AGENT_CALLABLE）"
       (refuses-p (lambda () (call "audit-command-contract-undeclared" '()))
                  "COMMAND_NOT_AGENT_CALLABLE"))
(check "被拒的命令没有真的执行" (null *audit-probe-ran*))

(setf *audit-probe-ran* nil)
(check "条件不满足时在执行前被拒"
       (refuses-p (lambda () (call "audit-command-contract-conditional" '()))
                  "审计条件永远不满足"))
(check "条件不满足的命令没有真的执行" (null *audit-probe-ran*))

(setf *audit-probe-ran* nil)
(check "条件满足时可以调用"
       (progn (call "audit-command-contract-conditional-true" '())
              *audit-probe-ran*))

;;; M-x 侧的同一个入口：命令体里调 `EXECUTE-FRAME-COMMAND`（M-x 的
;;; EXTENDED-COMMAND-READ 做的正是这一句），计数里必须出现同一条通用函数。
(eikonal.editor.base:define-internal-command
    (com-audit-command-contract-mx-path
     :name "Audit M-x dispatch path"
     :command-table eikonal.editor.base::global-table) ()
  "审计用：模拟 M-x 选完命令后的那一句 dispatch。"
  (eikonal.clim:execute-frame-command
   eikonal.clim:*application-frame* '(cl-user::audit-command-contract-probe)))

(setf *audit-probe-ran* nil
      *executed-commands* '())
(eikonal.editor.base::editor-call-command-in-frame
 *frame* 'cl-user::com-audit-command-contract-mx-path '())
(check "M-x 路径与 platform 路径都进入 execute-frame-command"
       (and *audit-probe-ran*
            (member 'cl-user::audit-command-contract-probe *executed-commands*)
            (member 'cl-user::com-audit-command-contract-mx-path
                    *executed-commands*)))

;;; 撤销组：声明 `:undo-group t` 的命令必须真的留下 document 撤销条目；声明 nil
;;; 的命令不能顺手改正文（否则 agent 会被告知「可撤销」，实际却没有条目）。
;;;
;;; 这一条在 document 层量：命令的正文编辑与 `EXECUTE-FRAME-COMMAND` 用的是同一个
;;; `WITH-DOCUMENT-TRANSACTION` 边界（见 GUI-COMMANDS.LISP 的 :around），但这里不
;;; 依赖 frame 的焦点/事务交接，数字是确定的。
(defun make-audit-buffer ()
  (let ((buffer (eikonal.base:make-text-buffer-from-string "abc")))
    (eikonal.document:document-clear-undo-history buffer)
    (eikonal.base:note-buffer-saved buffer)
    buffer))

(defun buffer-undo-count (buffer)
  (if (typep buffer 'eikonal.document:document)
      (length (eikonal.document::%simple-undo-stack buffer))
      (length (eikonal.base::buffer-document-undo-stack buffer))))

(let* ((buffer (make-audit-buffer))
       (revision0 (eikonal.document:document-revision buffer))
       (undo0 (buffer-undo-count buffer)))
  (eikonal.document:with-document-transaction (buffer)
    (eikonal.editor.base::com-comment-line :buffer buffer))
  (check "comment-line 声明 :undo-group t 且真的留下撤销条目"
         (= (1+ undo0) (buffer-undo-count buffer))
         (format nil "撤销条目 ~a → ~a" undo0 (buffer-undo-count buffer)))
  (check "comment-line 真的改了 document revision"
         (> (eikonal.document:document-revision buffer) revision0)))

;;; `TOGGLE-READ-ONLY` 没有 buffer 参数（它只改当前缓冲区），所以在 frame 线程上量：
;;; 只读开关本身不碰正文，前后撤销条目与 revision 都必须不动。
(defvar *toggle-probe-result* nil)

(eikonal.editor.base:define-user-command
    (audit-command-contract-toggle-probe
     :name "Audit command toggle probe"
     :command-table eikonal.editor.base::global-table
     :safety :write :approval :never :undo-group nil :agent-callable :yes) ()
  "审计用：量 toggle-read-only 对当前缓冲区的 revision/撤销条目影响。"
  (let* ((buffer (eikonal.editor.base::current-buffer))
         (revision0 (and buffer (eikonal.document:document-revision buffer)))
         (undo0 (and buffer (buffer-undo-count buffer))))
    (eikonal.editor.base::com-toggle-read-only)
    (let ((revision1 (and buffer (eikonal.document:document-revision buffer)))
          (undo1 (and buffer (buffer-undo-count buffer))))
      (eikonal.editor.base::com-toggle-read-only)
      (setf *toggle-probe-result*
            (list :buffer (and buffer (ignore-errors
                                        (eikonal.esclados.utils:name buffer)))
                  :revision-delta (and buffer (- revision1 revision0))
                  :undo-delta (and buffer (- undo1 undo0)))))))

(setf *toggle-probe-result* nil)
(call "audit-command-contract-toggle-probe" '())
(let ((row *toggle-probe-result*))
  (check "toggle-read-only 探针在 frame 线程跑完了"
         (and row (getf row :buffer))
         (format nil "~s" row))
  (check "toggle-read-only 声明 :undo-group nil 且不产生撤销条目"
         (and row (zerop (getf row :undo-delta)))
         (format nil "~s" row))
  (check "toggle-read-only 不改 document revision"
         (and row (zerop (getf row :revision-delta)))))

;;; 撤销组的返回值来自声明，不是调用方猜的。
(check "platform-call-command 返回声明的撤销组"
       (eq t (getf (call "comment-line" '()) :undo-group)))

(unless (report-audit :label "命令契约检查")
  (uiop:quit 1))
(format t "~&@@@ COMMAND-CONTRACT-OK~%")
(finish-output)
(uiop:quit 0)
