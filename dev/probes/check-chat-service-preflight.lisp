;;; check-chat-service-preflight.lisp --- CF1.9 子代理/服务能力预检。
;;;
;;;   sbcl --non-interactive --disable-debugger \
;;;     --load dev/probes/check-chat-service-preflight.lisp
;;;
;;; 2026-12-24–28 快照里的 6 条：continuable subagents require the agents service、
;;; %FACTORY 无适用方法、child mode needs :system and :suite。根因之一是
;;; eikonal-subagent-runtime 行没有注入它读取的 host services，runtime 在
;;; agents/agent-loop 还没挂时先激活，服务包留下 NIL；同时 run-test 的 child 条件
;;; 没有在 schema/错误里给出下一步。这里验证：标准树现在能建立完整 agents factory
;;; 与 subagent continuation manager；缺服务时预检给可执行的 SUBAGENT_UNAVAILABLE；
;;; run-test child 缺参报错带 mode image 替代。
(cl:in-package #:cl-user)

(defparameter *state*
  (merge-pathnames "eikonal-chat-service-preflight/state/" #p"/tmp/"))
(when (uiop:directory-exists-p *state*)
  (uiop:delete-directory-tree *state* :validate t))
(ensure-directories-exist *state*)
(setf (uiop:getenv "EIKONAL_STATE_DIR") (namestring *state*)
      (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.chat.harness" :silent t))

(defvar *checks* 0)
(defvar *failures* 0)
(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail)
  (finish-output)
  ok)

;;; --- 1. 能力预检本身：缺服务给替代，有服务放行。
(check "注入表覆盖 agents/agent-loop"
       (and (member eikonal.harness.native.agent:+agents-service-name+
                    eikonal.chat.harness::+delegation-runtime-injections+)
            (member eikonal.harness.native.agent-loop:+agent-loop-service-name+
                    eikonal.chat.harness::+delegation-runtime-injections+)))

(let ((text (eikonal.chat.harness::%delegation-capability-problem
             "subagent" (constantly nil))))
  (check "缺 agents 服务时预检给出 SUBAGENT_UNAVAILABLE 与下一步"
         (and text
              (search "SUBAGENT_UNAVAILABLE" text)
              (search "agents" text)
              (search "read/grep/glob" text)
              (search "Do not retry" text))
         text))
(check "服务齐全时不阻止合法调用"
       (null (eikonal.chat.harness::%delegation-capability-problem
              "subagent" (lambda (service)
                           (declare (ignore service))
                           t))))

(let ((denial
        (eikonal.chat.harness::%delegation-capability-gate
         (eikonal.harness.native.tools::%make-execution :name "subagent")
         (lambda () (check "缺服务时不应进入工具 dispatch" nil "dispatched")))))
  (check "pre-execute 门在 dispatch 前拒绝缺服务的 subagent"
         (and (eq (getf denial :kind) :deny)
              (search "SUBAGENT_UNAVAILABLE" (getf denial :reason)))
         (format nil "~s" denial)))

;;; --- 2. 标准树：runtime 的 inject 让 agents factory / continuation manager 就绪。
(let* ((config (eikonal.chat.harness::harness.driver.config
                :standard
                (list :workspace (namestring (uiop:getcwd))
                      :action-space :runtime-dev)))
       (config (eikonal.chat.harness::install-delegation-rows config))
       (config (eikonal.chat.harness::normalize-extra-write-roots config)))
  (multiple-value-bind (ctx path)
      (eikonal.chat.harness::harness.driver.boot-tree :standard config)
    (unwind-protect
         (let* ((agents (eikonal.harness.native.host:host-service
                         ctx eikonal.harness.native.agent:+agents-service-name+))
                (agent-loop (eikonal.harness.native.host:host-service
                             ctx eikonal.harness.native.agent-loop:+agent-loop-service-name+))
                (subagents (eikonal.harness.native.host:host-service
                            ctx eikonal.harness.native.subagent:+subagents-service-name+))
                (factory (and agents
                              (eikonal.harness.native.agent::%factory agents))))
           (check "标准树提供 agents/agent-loop/subagents"
                  (and agents agent-loop subagents))
           (check "%FACTORY 已注册（不再无适用方法）"
                  (not (null factory)))
           (check "subagent runtime 有 continuation manager"
                  (not (null
                        (eikonal.harness.native.subagent::subagent-runtime-continuations
                         subagents))))
           (check "服务齐备时真实 context 的预检放行"
                  (null
                   (eikonal.chat.harness::%delegation-capability-problem
                    "subagent"
                    (lambda (service)
                      (eikonal.harness.api.values:context-get
                       ctx service :strict nil))))))
      (ignore-errors
        (eikonal.chat.harness::harness.driver.dispose-tree :standard ctx path)))))

;;; --- 3. run-test child 缺参：schema 文案提示 + 错误里给 image 替代。
(defun tool-definition (wanted)
  (block found
    (dolist (group (list #'eikonal.chat.harness::%editor-tool-group-1
                         #'eikonal.chat.harness::%editor-tool-group-2
                         #'eikonal.chat.harness::%editor-tool-group-3
                         #'eikonal.chat.harness::%editor-tool-group-4))
      (dolist (definition (funcall group))
        (when (string= wanted
                       (nth-value
                        0 (eikonal.harness.util.json:json-object-field
                           definition "name")))
          (return-from found definition))))
    nil))

(let* ((definition (tool-definition "run-test"))
       (execute (nth-value
                 0 (eikonal.harness.util.json:json-object-field
                    definition "execute")))
       (description (nth-value
                     0 (eikonal.harness.util.json:json-object-field
                        definition "description"))))
  (check "run-test description 写清 child 需要 system+suite 与 image 替代"
         (and (search "REQUIRES both :system" description)
              (search "mode:\"image\"" description))
         description)
  (handler-case
      (progn
        (funcall execute (list "mode" "child") nil)
        (check "run-test child 缺参报可执行错误" nil "no error"))
    (error (condition)
      (let ((text (princ-to-string condition)))
        (check "run-test child 缺参报可执行错误"
               (and (search "TEST_TARGET_REQUIRED" text)
                    (search "mode:\"image\"" text)
                    (search "dev/checks/run.lisp" text))
               text)))))

(format t "~&@@@ CHAT-SERVICE-PREFLIGHT：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(format t "~&@@@ CHAT-SERVICE-PREFLIGHT-~:[FAILED~;OK~]~%" (zerop *failures*))
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
