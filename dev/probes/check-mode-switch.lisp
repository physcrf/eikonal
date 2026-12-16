;;; check-mode-switch.lisp --- 顶栏模式切换（:standard / :runtime-dev）的运行时契约。
;;;
;;;   sbcl --non-interactive --disable-debugger --load dev/probes/check-mode-switch.lisp
;;;
;;; Boots a scripted standard harness deployment, creates one chat agent, then
;;; switches the backend's action space through the same public generic the
;;; status bar uses.  Asserts that the live agent's tool surface and mode prompt
;;; follow the new mode in both directions, including lifting the :document
;;; harness deny.
(cl:in-package #:cl-user)

(defparameter *root*
  (merge-pathnames "../../" (uiop:pathname-directory-pathname *load-truename*)))
(defparameter *state*
  (merge-pathnames "eikonal-mode-switch-probe/" (uiop:temporary-directory)))
(defparameter *workspace* (merge-pathnames "workspace/" *state*))

(when (uiop:directory-exists-p *state*)
  (uiop:delete-directory-tree *state* :validate t))
(ensure-directories-exist *workspace*)

(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0"
      (uiop:getenv "EIKONAL_AGENT_RUNTIME_WRITE") "1"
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

(defclass capture-adapter (eikonal.harness.native.llm:llm-adapter)
  ((last-options :initform nil :accessor capture-adapter-last-options)))

(defmethod eikonal.harness.native.llm:adapter-stream
    ((adapter capture-adapter) options &key on-chunk)
  (declare (ignore on-chunk))
  (setf (capture-adapter-last-options adapter) options)
  (vector (list :type :block-start :index 0 :block-type :text)
          (list :type :text-delta :index 0 :text "OK")
          (list :type :block-end :index 0 :block (list :type :text :text "OK"))
          (list :type :usage :usage (list :input-tokens 1 :output-tokens 1))
          (list :type :finish :reason (list :kind :stop))))

(defun message-text (message)
  (let ((content (eikonal.harness.native.llm:message-content message)))
    (with-output-to-string (out)
      (loop for block across content
            do (let ((text (getf block :text)))
                 (when (stringp text) (write-string text out)))))))

(defun system-text (options)
  (let ((messages (getf options :messages)))
    (or (loop for message across messages
              when (eq (eikonal.harness.native.llm:message-role message) :system)
                return (message-text message))
        "")))

(defun agent-of-session (backend session)
  (gethash session
           (eikonal.chat.harness:harness.chat.backend.agents backend)))

(defun allowed-p (agent name)
  (eikonal.chat.harness::action-space-tool-allowed-p agent name))

(defun visible-p (agent name)
  (member name
          (eikonal.chat.harness::agent-visible-tool-names agent)
          :test #'equal))

(defun send-and-prompt (backend session adapter)
  (eikonal.chat:chat-backend-send backend session "say OK")
  (system-text (capture-adapter-last-options adapter)))

(let* ((backend (make-instance 'eikonal.chat.harness:harness.chat.backend
                               :action-space :runtime-dev
                               :config-overrides (list :provider "scenario"
                                                       :model "scenario")))
       (session (eikonal.chat:make-chat-session
                 :anchor (namestring *workspace*) :backend backend)))
  (unwind-protect
       (progn
         (eikonal.chat:chat-backend-open backend session)
         (let* ((deployment
                  (eikonal.chat.harness::ensure-harness-deployment
                   backend session :hold nil))
                (ctx (getf deployment :ctx))
                (adapter (make-instance 'capture-adapter))
                (agent (agent-of-session backend session)))
           (eikonal.harness.native.llm:llm-register-adapter
            ctx (list "scenario") adapter)
           (check "初始是 runtime-dev"
                  (and (eq :runtime-dev
                           (getf (eikonal.chat:chat-backend-status backend session)
                                 :action-space-mode))
                       (allowed-p agent "run-test")
                       (visible-p agent "run-test")))
           (check "标准模式切换返回成功"
                  (multiple-value-bind (text error-p)
                      (eikonal.chat:chat-backend-set-action-space backend :standard)
                    (and (null error-p) (null text))))
           (check "标准模式状态：档名/self-dev/标签"
                  (let ((status (eikonal.chat:chat-backend-status backend session)))
                    (and (eq :standard (getf status :action-space-mode))
                         (null (getf status :self-dev))
                         (equal "std" (getf status :action-space)))))
           (check "标准模式保留 Lisp 工具、去掉自开发验收"
                  (and (allowed-p agent "lisp-eval")
                       (allowed-p agent "lisp-inspect")
                       (allowed-p agent "editor-act")
                       (not (allowed-p agent "run-test"))
                       (not (allowed-p agent "repair-verify"))
                       (not (visible-p agent "run-test"))
                       (visible-p agent "lisp-eval")))
           (let ((prompt (send-and-prompt backend session adapter)))
             (check "标准模式 prompt 换成日常路由"
                    (and (search "Work on the user's everyday task" prompt)
                         (search "This is not the self-development bug workflow"
                                 prompt)
                         (null (search "Before you say a bug is fixed" prompt)))))
           ;; :document removes harness shell/file write tools; switching back
           ;; must lift that filter, not just add the next deny set.
           (eikonal.chat:chat-backend-set-action-space backend :document)
           (check "document 档藏掉 bash"
                  (not (visible-p agent "bash")))
           (eikonal.chat:chat-backend-set-action-space backend :standard)
           (check "切回标准档恢复 bash"
                  (visible-p agent "bash"))
           (check "切回 runtime-dev 恢复自开发验收"
                  (progn
                    (eikonal.chat:chat-backend-set-action-space
                     backend :runtime-dev)
                    (and (allowed-p agent "run-test")
                         (visible-p agent "run-test"))))
           (let ((prompt (send-and-prompt backend session adapter)))
             (check "runtime-dev prompt 恢复开发路由"
                    (and (search "Before you say a bug is fixed" prompt)
                         (null (search "Work on the user's everyday task"
                                       prompt)))))))
    (ignore-errors (eikonal.chat:chat-backend-shutdown backend))
    (ignore-errors (eikonal.chat:chat-backend-close backend session))))

(when (uiop:directory-exists-p *state*)
  (ignore-errors (uiop:delete-directory-tree *state* :validate t)))

(format t "~&@@@ 模式切换：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(finish-output)
(sb-ext:quit :unix-status (if (zerop *failures*) 0 1))
