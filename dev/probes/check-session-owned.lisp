;;; check-session-owned.lisp --- 活着的 writer 占着会话时不丢会话身份。
;;;
;;;   sbcl --non-interactive --disable-debugger --load dev/probes/check-session-owned.lisp
;;;
;;; 2026-12-14 的现场：旧 Eikonal 进程还活着（窗口卡住／只关了窗口没结束进程），新进程
;;; 用同一个 `BACKEND-SESSION' 续聊时，持久化层报 “already owned by an active write
;;; handle”。旧代码把它当普通读失败，静默新建一条空会话并改写 `BACKEND-SESSION'，于是
;;; 旧进程一退出，原本还能续上的原会话永远丢了。
;;;
;;; 这里用两个 backend（各装一棵树）模拟“两个活着的使用者”：第二个续同一个 session
;;; 必须被拒绝且 **不改写** 会话 id；第一个关闭后，第二个再用同一个 id 能续上。
(cl:in-package #:cl-user)

(defparameter *root*
  (merge-pathnames "../../" (uiop:pathname-directory-pathname *load-truename*)))
(defparameter *state*
  (merge-pathnames "eikonal-session-owned-probe/" (uiop:temporary-directory)))
(defparameter *workspace* (merge-pathnames "workspace/" *state*))
(when (uiop:directory-exists-p *state*)
  (uiop:delete-directory-tree *state* :validate t))
(ensure-directories-exist *workspace*)

(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0"
      (uiop:getenv "EIKONAL_RUN") "0"
      (uiop:getenv "EIKONAL_STATE_DIR") (namestring *state*)
      (uiop:getenv "DSH_HOME") (namestring (merge-pathnames "dsh/" *state*)))

(load (merge-pathnames "dev/bootstrap.lisp" *root*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor.api" :silent t)
  (ql:quickload "eikonal.chat.harness" :silent t))

(defvar *checks* 0)
(defvar *failures* 0)
(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail)
  ok)

(defun make-backend ()
  (make-instance 'eikonal.chat.harness:harness.chat.backend
                 :action-space :runtime-dev
                 :config-overrides (list :provider "scenario" :model "scenario")))

(defun make-session (backend &optional backend-session)
  (let ((session (eikonal.chat:make-chat-session
                  :anchor (namestring *workspace*) :backend backend)))
    (when backend-session
      (setf (eikonal.chat:chat-session-backend-session session) backend-session))
    session))

(defun backend-agent-of (backend session)
  (gethash session (eikonal.chat.harness:harness.chat.backend.agents backend)))

(let ((first-backend nil) (second-backend nil)
      (first-session nil) (second-session nil) (session-id nil))
  (unwind-protect
       (progn
         (setf first-backend (make-backend)
               first-session (make-session first-backend))
         (eikonal.chat:chat-backend-open first-backend first-session)
         (setf session-id (eikonal.chat:chat-session-backend-session first-session))
         (check "第一次 open 得到会话 id" (and (stringp session-id)
                                              (plusp (length session-id)))
                session-id)
         ;; 同一 backend 再 open 同一会话应当是幂等的，不能制造第二个 writer。
         (let ((agent (backend-agent-of first-backend first-session)))
           (check "第二次 open 复用已有 agent"
                  (and agent
                       (progn (eikonal.chat:chat-backend-open first-backend first-session)
                              (eq agent (backend-agent-of first-backend first-session))))))
         ;; 第二个 backend 模拟另一个仍活着的 Eikonal 进程。
         (setf second-backend (make-backend)
               second-session (make-session second-backend session-id))
         (let ((condition
                 (handler-case
                     (progn (eikonal.chat:chat-backend-open second-backend second-session)
                            nil)
                   (error (condition) condition))))
           (check "活着的 writer 占着时拒绝续会话"
                  (typep condition 'eikonal.chat.harness::chat-session-owned)
                  (and condition (princ-to-string condition)))
           (check "被拒时没有改写 BACKEND-SESSION"
                  (equal (eikonal.chat:chat-session-backend-session second-session)
                         session-id))
           (check "被拒时没有建出新 agent"
                  (null (backend-agent-of second-backend second-session))))
         ;; 第一个使用者退出（关掉它的 agent、释放写句柄）后，第二个按原 id 续上。
         (eikonal.chat:chat-backend-close first-backend first-session)
         (eikonal.chat:chat-backend-open second-backend second-session)
         (check "旧 writer 释放后能续上同一个会话"
                (and (backend-agent-of second-backend second-session)
                     (equal (eikonal.chat:chat-session-backend-session second-session)
                            session-id)))
         (format t "~&@@@ 检查数 ~d，失败数 ~d~%" *checks* *failures*))
    (when first-session
      (ignore-errors (eikonal.chat:chat-backend-close first-backend first-session)))
    (when second-session
      (ignore-errors (eikonal.chat:chat-backend-close second-backend second-session)))
    (when first-backend
      (ignore-errors (eikonal.chat:chat-backend-shutdown first-backend)))
    (when second-backend
      (ignore-errors (eikonal.chat:chat-backend-shutdown second-backend)))))

(format t "~&@@@ EXIT:~d~%" (if (zerop *failures*) 0 1))
(uiop:quit (if (zerop *failures*) 0 1))
