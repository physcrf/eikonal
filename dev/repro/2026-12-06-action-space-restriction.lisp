;;; 2026-12-06：`editor-act` 的动作空间没有真的裁掉 image 工具。
;;;
;;; 现象：`EIKONAL_CHAT_MODE=editor-act` 的 chat agent 仍列出 44 个工具，包含
;;; `lisp-eval` / `lisp-load` / `lisp-source` / `run-test`；实测一次会话里
;;; `lisp-eval` 成功执行 14 次。deny 集合本身算对了 18 个，`tool-runtime-restrict`
;;; 手动调用也有效（44→26），只是树根上的 `agent/created` 监听看不到 chat agent
;;; 的 carrier，所以从未落到它身上。
;;;
;;; 期望：`editor-act` 的 agent 可见工具里没有 `lisp-eval` / `lisp-load` /
;;; `lisp-source` / `run-test`。
;;;
;;; 修复：`CHAT-BACKEND-OPEN` 在 CREATE-AGENT / RESUME-AGENT 返回后直接调用
;;; `RESTRICT-AGENT-ACTION-SPACE`（见 HARNESS-MODE 与 HARNESS-DEPLOYMENT）。
;;;
;;;   make repro FILE=2026-12-06-action-space-restriction
(cl:in-package #:cl-user)

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.chat.harness" :silent t))

(defun %visible-tool-names (agent)
  (let* ((ctx (eikonal.harness.native.agent:agent-ctx agent))
         (registry (eikonal.harness.native.host:context-get
                    ctx eikonal.harness.native.tools:+tool-runtime-service-name+
                    :strict nil))
         (set (eikonal.harness.native.tools:tool-runtime-resolve
               registry (list :agent agent :model-selection nil :signal nil))))
    (mapcar #'car
            (eikonal.harness.native.tools::resolved-tool-set-definitions set))))

(let* ((backend (make-instance 'eikonal.chat.harness:harness.chat.backend
                               :action-space :editor-act))
       (session (eikonal.chat:make-chat-session
                 :anchor (uiop:ensure-directory-pathname
                          "/home/crf/.quicklisp/local-projects/eikonal/")
                 :backend backend)))
  (unwind-protect
       (progn
         (eikonal.chat:chat-backend-open backend session)
         (let* ((agent (eikonal.chat.harness::backend-agent backend session))
                (deployment
                  (gethash (eikonal.chat.harness::chat-workspace session)
                           (eikonal.chat.harness::harness.chat.backend.deployments backend)))
                (registered (getf deployment :tool-names))
                (deny (eikonal.chat.harness::action-space-deny :editor-act registered))
                (visible (%visible-tool-names agent)))
           (eikonal.repro:check "deny 集合里有 lisp-eval"
                                (member "lisp-eval" deny :test #'string=)
                                (format nil "deny=~s" deny))
           (eikonal.repro:check "editor-act 的可见工具里没有 lisp-eval"
                                (null (member "lisp-eval" visible :test #'string=))
                                (format nil "visible=~s" visible))
           (eikonal.repro:check "editor-act 的可见工具里没有 lisp-load"
                                (null (member "lisp-load" visible :test #'string=)))
           (eikonal.repro:check "editor-act 的可见工具里没有 lisp-source"
                                (null (member "lisp-source" visible :test #'string=)))
           (eikonal.repro:check "editor-act 的可见工具里没有 run-test"
                                (null (member "run-test" visible :test #'string=)))
           (let ((surface (eikonal.chat.harness::%tool-surface-text (list :agent agent))))
             (eikonal.repro:check "tool-surface 报 :EDITOR-ACT"
                                  (search ":MODE :EDITOR-ACT" surface))
             (eikonal.repro:check "tool-surface 的 deny 里列出 lisp-eval"
                                  (search "lisp-eval" surface)))))
    (ignore-errors (eikonal.chat:chat-backend-close backend session))
    (ignore-errors (eikonal.chat:chat-backend-shutdown backend))))
