;;; check-chat-turn-durability.lisp --- CF1.8 回合被打断的结果状态与即落盘。
;;;
;;;   sbcl --non-interactive --disable-debugger \
;;;     --load dev/probes/check-chat-turn-durability.lisp
;;;
;;; 覆盖 2026-12-24–28 快照里的“编辑器退出打断回合 / 工具结果未落盘”：
;;;   1. 编辑器退出后恢复 :running 会话，补的是可恢复的 :interrupt 说明
;;;      （不是红色 :error）；状态回 :idle，重复清理不重复追加；
;;;   2. 有副作用工具的结果在到达时不等 0.5s 聊天节流立即落盘；
;;;   3. stale-turn 修复走同一条 :interrupt 路径。
(cl:in-package #:cl-user)

(defparameter *state*
  (merge-pathnames "eikonal-chat-turn-durability/state/" #p"/tmp/"))
(when (uiop:directory-exists-p *state*)
  (uiop:delete-directory-tree *state* :validate t))
(ensure-directories-exist *state*)
(setf (uiop:getenv "EIKONAL_STATE_DIR") (namestring *state*)
      (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.chat" :silent t))

(defvar *checks* 0)
(defvar *failures* 0)
(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail)
  (finish-output)
  ok)

;;; 1. 恢复 :running 会话 -> 可恢复的 interrupt，不是普通 error。
(let ((eikonal.chat::*chat-store-loading-p* t))
  (let* ((session (eikonal.chat::chat-session-from-plist
                   (list :id "cf1-interrupted-load"
                         :anchor (namestring *state*)
                         :backend "echo"
                         :state :running
                         :messages nil)))
         (messages (eikonal.chat:chat-session-messages session)))
    (check "恢复 running 会话后状态回 idle"
           (eq :idle (eikonal.chat:chat-session-state session))
           (format nil "~s" (eikonal.chat:chat-session-state session)))
    (check "恢复时补可恢复的 :interrupt，而不是红色 error"
           (and (= 1 (length messages))
                (eq :interrupt (eikonal.chat:chat-message-kind (first messages)))
                (not (eikonal.chat:chat-message-error-p (first messages)))
                (search "核验外部状态" (eikonal.chat:chat-message-text (first messages))))
           (format nil "~s" (mapcar (lambda (message)
                                     (list (eikonal.chat:chat-message-kind message)
                                           (eikonal.chat:chat-message-error-p message)
                                           (eikonal.chat:chat-message-text message)))
                                   messages)))
    (eikonal.chat::chat-mark-turn-interrupted session)
    (check "重复清理已 idle 会话不重复追加"
           (= 1 (length (eikonal.chat:chat-session-messages session)))
           (format nil "~d" (length (eikonal.chat:chat-session-messages session))))))

;;; 2. 有副作用工具的结果不等节流，立即落盘。
(let* ((workspace (merge-pathnames "workspace/" *state*))
       (anchor (uiop:ensure-directory-pathname workspace))
       (session (eikonal.chat:make-chat-session :id "cf1-durable-session"
                                        :anchor anchor))
       (path (eikonal.chat:chat-session-pathname session))
       (eikonal.chat::*chat-store-last-save* nil))
  (ensure-directories-exist anchor)
  (eikonal.chat:register-chat-session session)
  ;; If the throttle sees "just saved", the tool-call row alone will not write.
  (setf eikonal.chat::*chat-store-last-save* (get-internal-real-time))
  (check "起始时对话文件还没写出" (null (probe-file path)))
  (eikonal.chat:chat-append-message session :assistant "editor-act {}"
                            :kind :tool-call :tool-name "editor-act")
  (check "只到工具调用时仍被 0.5s 节流挡住"
         (null (probe-file path)))
  (eikonal.chat:chat-append-message session :assistant
                            "cf1-durable-side-effect-result"
                            :kind :tool-result :tool-name "editor-act")
  (let ((text (and (probe-file path)
                   (uiop:read-file-string path))))
    (check "有副作用工具结果到达即写盘"
           (and text (search "cf1-durable-side-effect-result" text))
           (format nil "path=~a exists=~a" path (probe-file path)))))

;;; 3. stale-turn 修复同样补 interrupt，不补红色失败。
(let* ((workspace (merge-pathnames "workspace-2/" *state*))
       (session (eikonal.chat:make-chat-session :id "cf1-stale-session"
                                        :anchor (uiop:ensure-directory-pathname workspace))))
  (ensure-directories-exist workspace)
  (eikonal.chat:register-chat-session session)
  (setf (eikonal.chat:chat-session-state session) :running
        (eikonal.chat:chat-session-turn-thread session) nil)
  (eikonal.chat:chat-repair-stale-turns :reason "回合线程不在了")
  (let ((messages (eikonal.chat:chat-session-messages session)))
    (check "stale-turn 修复回 idle 且补 :interrupt"
           (and (eq :idle (eikonal.chat:chat-session-state session))
                (some (lambda (message)
                        (and (eq :interrupt (eikonal.chat:chat-message-kind message))
                             (not (eikonal.chat:chat-message-error-p message))
                             (search "回合线程不在了" (eikonal.chat:chat-message-text message))))
                      messages))
           (format nil "~s" (mapcar #'eikonal.chat:chat-message-kind messages)))))

;;; 4. 编辑器退出（shutdown-chat）也走同一条 interrupt 恢复路径。
(let* ((workspace (merge-pathnames "workspace-3/" *state*))
       (session (eikonal.chat:make-chat-session
                 :id "cf1-shutdown-session"
                 :anchor (uiop:ensure-directory-pathname workspace))))
  (ensure-directories-exist workspace)
  (eikonal.chat:register-chat-session session)
  (setf (eikonal.chat:chat-session-state session) :running
        (eikonal.chat:chat-session-turn-thread session) nil)
  (eikonal.chat:shutdown-chat)
  (check "编辑器退出把未收尾回合标成 interrupt"
         (and (eq :idle (eikonal.chat:chat-session-state session))
              (some (lambda (message)
                      (and (eq :interrupt (eikonal.chat:chat-message-kind message))
                           (not (eikonal.chat:chat-message-error-p message))))
                    (eikonal.chat:chat-session-messages session))
              (let ((path (eikonal.chat:chat-session-pathname session)))
                (and (probe-file path)
                     (search "interrupt"
                             (string-downcase
                              (uiop:read-file-string path))))))
         (format nil "state=~s messages=~s"
                 (eikonal.chat:chat-session-state session)
                 (mapcar #'eikonal.chat:chat-message-kind
                         (eikonal.chat:chat-session-messages session)))))

(format t "~&@@@ CHAT-TURN-DURABILITY：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(format t "~&@@@ CHAT-TURN-DURABILITY-~:[FAILED~;OK~]~%" (zerop *failures*))
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
