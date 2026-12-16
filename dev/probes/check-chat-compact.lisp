;;; check-chat-compact.lisp --- 手动压缩上下文的 M-x 命令与并发闸门。
;;;
;;;   sbcl --non-interactive --load dev/probes/check-chat-compact.lisp

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.editor.api" :silent t))

(defvar *checks* 0)
(defvar *failures* 0)
(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name (and (not ok) detail))
  (finish-output)
  ok)

;; 命令已经进入 M-x 的 global-table。
(let ((table (eikonal.clim:find-command-table
              'eikonal.editor.api:global-table)))
  (check "global-table 里找得到 chat-compact"
         (not (null (eikonal.editor.api:find-command-by-name
                     "chat-compact" table)))))

;; 压缩期间挡住新回合，结果回来后槽要能清掉。
(let ((session (eikonal.chat:make-chat-session
                :id "compact-probe" :anchor #p"/tmp/")))
  (setf (eikonal.chat:chat-session-compacting-p session) t)
  (check "压缩中 chat-begin-turn 拒绝开新回合"
         (null (eikonal.chat:chat-begin-turn session "hello")))
  (check "压缩中不会把用户消息写进会话"
         (zerop (eikonal.chat:chat-session-message-count session)))
  (setf (eikonal.chat:chat-session-compacting-p session) nil)
  (check "压缩结束后能正常开回合"
         (not (null (eikonal.chat:chat-begin-turn session "hello")))))

;; 没实现的后端给出明确的“不支持”结果，不是抛错。
(let ((backend (make-instance 'eikonal.chat:chat-backend))
      (session (eikonal.chat:make-chat-session :id "compact-probe-2")))
  (multiple-value-bind (text error-p)
      (eikonal.chat:chat-backend-compact backend session)
    (check "默认后端报告不支持手动压缩"
           (and (stringp text) (plusp (length text)) error-p)
           (format nil "text=~s error-p=~s" text error-p))))

(format t "~&@@@ 探针：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(if (zerop *failures*)
    (progn (format t "~&@@@ CHAT-COMPACT-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ CHAT-COMPACT-FAILED~%") (uiop:quit 1)))
