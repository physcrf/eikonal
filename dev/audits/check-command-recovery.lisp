;;; 命令边界的恢复协议：COMMAND-OUTCOME 收集 restart，agent 侧带 :recovery 重调。
;;;
;;;   sbcl --non-interactive --load check-command-recovery.lisp
;;;
;;; 不起窗口：直接跑 EXECUTE-COMMAND 的内核（RECORD-COMMAND-FAILURE +
;;; MAYBE-RECOVER-COMMAND），条件用真实的 FILE-SAVE-CONFLICT。
(cl:in-package #:cl-user)
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.chat" :silent t)
  (ql:quickload "eikonal.package" :silent t))
(load (merge-pathnames "audit-support.lisp" *load-truename*))

(defparameter *outcome*
  (eikonal.editor.base:make-command-outcome :command 'audit-save-buffer-file))

(defparameter *caught* nil)
(defparameter *recovered* nil)
(defparameter *recoveries* nil)
(defparameter *outcome-plist* nil)

(let ((eikonal.editor.base:*command-interactive-p* t)
      (eikonal.editor.base:*command-restart-chooser*
        (lambda (outcome)
          (declare (ignore outcome))
          :overwrite)))
  (restart-case
      (handler-bind ((error (lambda (condition)
                              (setf *caught* condition)
                              (eikonal.editor.base:record-command-failure
                               *outcome* condition)
                              (setf *recoveries*
                                    (eikonal.editor.base:command-outcome-recoveries
                                     *outcome*)
                                    *outcome-plist*
                                    (eikonal.editor.base:command-outcome-plist
                                     *outcome*))
                              (eikonal.editor.base::maybe-recover-command *outcome*))))
        (error 'eikonal.editor.base::file-save-conflict
               :path "/tmp/audit-command-recovery.txt"))
    (:overwrite ()
      :report "覆盖磁盘上的版本"
      (setf *recovered* :overwrite))
    (:save-as ()
      :report "另存到别的路径"
      (setf *recovered* :save-as))
    (:cancel ()
      :report "取消保存"
      (setf *recovered* :cancel))))

(check "失败点捕获的是真实 FILE-SAVE-CONFLICT"
       (typep *caught* 'eikonal.editor.base::file-save-conflict))
(check "restart 调用后结果回到 :OK"
       (eq (eikonal.editor.base:command-outcome-status *outcome*) :ok)
       (format nil "~s" (eikonal.editor.base:command-outcome-status *outcome*)))
(check "recoveries 枚举出三个关键字 restart"
       (equal '(:overwrite :save-as :cancel)
              (mapcar (lambda (entry) (getf entry :name))
                      *recoveries*))
       (format nil "~s" *recoveries*))
(check "恢复项带可读 label"
       (every (lambda (entry) (stringp (getf entry :label))) *recoveries*))
(check "agent 读到的线格式里有 :recoveries"
       (equal '(:overwrite :save-as :cancel)
              (mapcar (lambda (entry) (getf entry :name))
                      (getf *outcome-plist* :recoveries))))
(check "选中的 restart 真的执行了"
       (eq *recovered* :overwrite))
(check "恢复后结果回到 :OK"
       (eq (eikonal.editor.base:command-outcome-status *outcome*) :ok))

;;; 同一个条件、不同的 restart 名字也能选。
(let ((eikonal.editor.base:*command-interactive-p* t)
      (eikonal.editor.base:*command-restart-chooser*
        (lambda (outcome) (declare (ignore outcome)) :cancel))
      (outcome (eikonal.editor.base:make-command-outcome :command 'audit-save-again)))
  (setf *recovered* nil)
  (restart-case
      (handler-bind ((error (lambda (condition)
                              (eikonal.editor.base:record-command-failure outcome condition)
                              (eikonal.editor.base::maybe-recover-command outcome))))
        (error 'eikonal.editor.base::file-save-conflict
               :path "/tmp/audit-command-recovery-2.txt"))
    (:overwrite () (setf *recovered* :overwrite))
    (:save-as () (setf *recovered* :save-as))
    (:cancel () (setf *recovered* :cancel)))
  (check "cancel 恢复项可选" (eq *recovered* :cancel))
  (check "cancel 后结果也是 :OK"
         (eq (eikonal.editor.base:command-outcome-status outcome) :ok)))

;;; ---------------------------------------------------------------------------
;;; 其它边界的 restart 也在这里枚举一遍
;;; ---------------------------------------------------------------------------

;;; 聊天回合忙：CHAT-SEND 在 :RUNNING 会话上提供 :retry-turn / :abandon-turn。
(let* ((session (eikonal.chat:make-chat-session :id "audit-busy"))
       (names '()))
  (setf (eikonal.chat:chat-session-state session) :running)
  (handler-bind ((eikonal.chat:chat-turn-busy
                   (lambda (condition)
                     (declare (ignore condition))
                     (setf names
                           (loop for restart in (compute-restarts)
                                 for name = (restart-name restart)
                                 when (member name '(:retry-turn :abandon-turn))
                                   collect name))
                     (invoke-restart :abandon-turn))))
    (check "聊天回合忙时 CHAT-SEND 返回 NIL"
           (null (eikonal.chat:chat-send session "hello"))))
  (check "聊天回合边界提供 :retry-turn / :abandon-turn"
         (and (member :retry-turn names)
              (member :abandon-turn names))
         (format nil "~s" names)))

;;; Eval：失败的 EVAL-RESULT 里能看到边界 restart。
(let* ((result (eikonal.editor.base:eval-form '(error "audit-eval-failure")
                                               :caller :agent :thread :worker))
       (names (mapcar (lambda (entry) (getf entry :name))
                      (eikonal.editor.base:eval-result-restarts result))))
  (check "eval 失败结果带边界 restart"
         (and (member :eval-in-child names)
              (member :abort-eval names))
         (format nil "~s" names)))

;;; 文件保存冲突之外的边界：包安装的 :skip。
(let* ((descriptor (eikonal.package::%make-package-desc
                    :name "audit-bad-package"
                    :systems '("audit-no-such-system")))
       (names '()))
  (eikonal.package:register-runtime-package descriptor)
  (handler-bind ((error (lambda (condition)
                          (declare (ignore condition))
                          (setf names
                                (loop for restart in (compute-restarts)
                                      for name = (restart-name restart)
                                      when (eq name :skip) collect name))
                          (invoke-restart :skip))))
    (eikonal.package:load-package "audit-bad-package"))
  (check "包安装失败点提供 :skip" (member :skip names))
  (check "跳过坏包后状态是 :FAILED 且错误可见"
         (and (eq (eikonal.package:package-desc-status descriptor) :failed)
              (stringp (eikonal.package:package-desc-error descriptor)))))

;;; session-edit：只读边界提供 :allow-once / :abort-edit。
(let* ((buffer (eikonal.base:make-text-buffer-from-string "abc"))
       (session (eikonal.base:make-document-session buffer :backend :buffer
                                                           :read-only t))
       (names '()))
  (handler-bind ((eikonal.base:document-operation-not-allowed
                   (lambda (condition)
                     (declare (ignore condition))
                     (setf names
                           (loop for restart in (compute-restarts)
                                 for name = (restart-name restart)
                                 when (member name '(:allow-once :abort-edit))
                                   collect name))
                     (invoke-restart :abort-edit))))
    (check "只读 session-edit 被 :abort-edit 取消"
           (null (eikonal.base:session-edit
                  session :insert-text
                  :range (eikonal.document:make-document-range
                          (eikonal.document:make-document-position 0 0)
                          (eikonal.document:make-document-position 0 0))
                  :nodes (list (eikonal.document:make-text-run "x"))))))
  (check "session-edit 边界提供 :allow-once / :abort-edit"
         (and (member :allow-once names) (member :abort-edit names))
         (format nil "~s" names))
  (check "取消后正文没变" (string= "abc" (eikonal.base:buffer-text buffer))))

(format t "~&@@@ 通过 ~a，失败数 = ~a~%@@@ DONE~%" (- *checks* *failures*) *failures*)
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
