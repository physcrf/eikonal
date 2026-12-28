;;; 自 HARNESS.LISP 拆出：委派行：subagent 一族与 workflow-plan。
;;; 文件头、档位与装树入口见 HARNESS-BACKEND.LISP。
(cl:in-package #:eikonal.chat.harness)

;;; ---------------------------------------------------------------------------
;;; 委派：给 eikonal 的标准档补上 subagent 一族
;;; ---------------------------------------------------------------------------
;;;
;;; harness 的 standard driver 是照着 dsh 标准档**削减**过的：它把 delegation /
;;; workflow 整组标成 cut（见 eikonal.harness 的 boot/standard-driver/src/tree.lisp
;;; 与 log.md §4.6）。port 里 subagent 那一族其实已经齐了，只是标准档不组合它们；
;;; eikonal 在外面用驱动的 `:EXTRA-ROWS' 接缝把这一族补回来，不改上游驱动的口径。
;;;
;;; 行分三层：先 `subagent-runtime' 服务，再两个 in-process provider（spawn / fork），
;;; 最后是模型面向的工具（`subagent'、`subagent-fork'、`send-message'、
;;; `interrupt-agent'、`list-agents'）。workflow 另有一份**可挂的**上游实现
;;; （`eikonal.harness.native.workflow-ptc' 的 plan 引擎 + `tool-workflow' 的工具），
;;; 这里把它作为 `workflow-plan' 挂上：与 harness 的原生顺序 `workflow' 并存，名字区分
;;; 意图——线性串联用 `workflow'，批量扇出用 `workflow-plan'。
;;;
;;; 这里只返回**数据**；装树仍走驱动的 EXTRA-ROWS，所以 eikonal 不需要往
;;; eikonal.harness 的 standard-driver 里塞 eikonal 私货。

(defparameter +delegation-runtime-injections+
  (list eikonal.harness.native.agent:+agents-service-name+
        eikonal.harness.native.agent-loop:+agent-loop-service-name+
        eikonal.harness.native.session:+sessions-service-name+
        eikonal.harness.native.tools:+tool-runtime-service-name+
        eikonal.harness.native.system-prompt:+system-prompt-service-name+
        eikonal.harness.native.agent-preset-registry:+agent-presets-service-name+
        eikonal.harness.native.permission-presets:+permission-presets-service-name+
        eikonal.harness.native.sandbox-policy:+sandbox-policy-service-name+
        eikonal.harness.native.user-approval:+approval-service-name+
        eikonal.harness.native.attachment:+attachments-service-name+
        eikonal.harness.native.working-directory:+working-directory-service-name+
        eikonal.harness.native.session-persistence:+session-persistence-service-name+
        eikonal.harness.native.session-projection-cache:+session-projection-cache-service-name+
        eikonal.harness.native.session-projection:+session-projections-service-name+
        eikonal.harness.native.jobs:+jobs-service-name+
        'eikonal.harness.native.settings:settings
        'eikonal.harness.native.llm:llm)
  "Host services the subagent runtime reads when it constructs its bundle.

The runtime row is appended after the standard tree rows, but a row without
:inject can activate before those services are mounted; the runtime then keeps
NIL agents/tools/jobs and every subagent call fails later with \"continuable
subagents require the agents service\" or the raw %FACTORY dispatch error.
The standard tree mounts all of these except session-query (the SQLite seam is
not ported), so session-query stays out of the injection list.")

(defparameter +delegation-tool-requirements+
  (list (list "subagent"
              eikonal.harness.native.agent:+agents-service-name+
              eikonal.harness.native.agent-loop:+agent-loop-service-name+
              eikonal.harness.native.subagent:+subagents-service-name+)
        (list "subagent-fork"
              eikonal.harness.native.agent:+agents-service-name+
              eikonal.harness.native.agent-loop:+agent-loop-service-name+
              eikonal.harness.native.subagent:+subagents-service-name+)
        (list "send-message"
              eikonal.harness.native.agent:+agents-service-name+
              eikonal.harness.native.agent-loop:+agent-loop-service-name+
              eikonal.harness.native.subagent:+subagents-service-name+)
        (list "interrupt-agent"
              eikonal.harness.native.agent:+agents-service-name+
              eikonal.harness.native.agent-loop:+agent-loop-service-name+
              eikonal.harness.native.subagent:+subagents-service-name+)
        (list "list-agents"
              eikonal.harness.native.agent:+agents-service-name+
              eikonal.harness.native.agent-loop:+agent-loop-service-name+
              eikonal.harness.native.subagent:+subagents-service-name+)
        (list "workflow"
              eikonal.harness.native.agent:+agents-service-name+
              eikonal.harness.native.agent-loop:+agent-loop-service-name+
              eikonal.harness.native.subagent:+subagents-service-name+)
        (list "workflow-plan"
              eikonal.harness.native.agent:+agents-service-name+
              eikonal.harness.native.agent-loop:+agent-loop-service-name+
              eikonal.harness.native.subagent:+subagents-service-name+)
        (list "editor-verify-run"
              eikonal.harness.native.agent:+agents-service-name+
              eikonal.harness.native.agent-loop:+agent-loop-service-name+
              eikonal.harness.native.subagent:+subagents-service-name+))
  "Delegation tools and the services they need before dispatch.

A tool named in a row is refused by %DELEGATION-CAPABILITY-GATE when any of its
services is absent, instead of reaching an internal FUNCTION/teardown error.")

(defun %delegation-capability-problem (tool-name lookup)
  "Return an actionable refusal for TOOL-NAME, or NIL when its services exist.

LOOKUP is a unary function from a service name to the service (or NIL).  The gate
passes the live agent context lookup; probes can pass a fake one."
  (let* ((name (string-downcase (or tool-name "")))
         (entry (assoc name +delegation-tool-requirements+ :test #'string=))
         (required (cdr entry))
         (missing (remove-if (lambda (service) (funcall lookup service))
                             required)))
    (when missing
      (format nil
              "SUBAGENT_UNAVAILABLE: ~a needs the agents/agent-loop/subagents services; missing ~{~a~^, ~}. Use read/grep/glob or editor/lisp-inspect directly, or start the standard profile with those services and retry after restart. Do not retry this delegation blindly."
              name
              (mapcar (lambda (service)
                        (string-downcase (symbol-name service)))
                      missing)))))

(defun %delegation-capability-gate (exec next)
  "tools/pre-execute listener: refuse delegation tools with missing services.

The refusal happens before the tool body, so it is a predictable capability
boundary instead of the native runtime's raw continuation/factory error."
  (handler-case
      (let* ((tool (eikonal.harness.api.values:execution-name exec))
             (agent (eikonal.harness.api.values:execution-agent exec))
             (ctx (and agent
                       (eikonal.harness.api.values:agent-ctx agent)))
             (problem (%delegation-capability-problem
                       tool
                       (lambda (service)
                         (and ctx
                              (eikonal.harness.api.values:context-get
                               ctx service :strict nil))))))
        (if problem
            (list :kind :deny :reason problem)
            (funcall next)))
    (error (condition)
      ;; An unreadable execution context cannot prove the required services
      ;; exist; deny the delegation instead of allowing it.
      (list :kind :deny
            :reason (format nil "DELEGATION_GATE_ERROR: ~a"
                            (princ-to-string condition))))))

(defparameter +delegation-rows+
  (list
   (list :id "eikonal-subagent-runtime"
         ;; 原生服务经 native-context-plugin 挂载：services 列出要构造的类，
         ;; provide 把服务自身的 :SUBAGENT-RUNTIME 键映射成消费方读取的
         ;; `subagents`（+SUBAGENTS-SERVICE-NAME+）。
         :name "native-context-plugin"
         :config (list :services (vector :subagent-runtime)
                       :provide (list (cons :subagent-runtime
                                            eikonal.harness.api.values:+subagents-service-name+)))
         :inject +delegation-runtime-injections+)
   (list :id "eikonal-subagent-spawn"
         ;; 该行已挂原生服务：config 整块替换，必须连同适配器 services/provide 一起写。
         :name "native-context-plugin"
         :config (list :services (vector :subagent-spawn-in-process-service)
                       :provide nil
                       :config (list :provider-name "spawn"))
         :inject (list eikonal.harness.api.values:+subagents-service-name+))
   (list :id "eikonal-subagent-fork"
         ;; 该行已挂原生服务：patch/extra-row 的 config 是整块替换，必须连同适配器
         ;; 的 services/provide 一起写。
         :name "native-context-plugin"
         :config (list :services (vector :subagent-fork-in-process-service)
                       :provide nil
                       :config (list :provider-name "fork"))
         :inject (list eikonal.harness.api.values:+subagents-service-name+))
   (list :id "eikonal-tool-subagent"
         :name "native-context-plugin"
         :config (list :services (vector :tool-subagent-service)
                       :provide nil
                       :config (list :provider "spawn"
                                     :tool-name "subagent"
                                     :background-mode "continuable"))
         :inject (list eikonal.harness.api.values:+tool-runtime-service-name+
                       eikonal.harness.api.values:+subagents-service-name+
                       eikonal.harness.api.values:+system-prompt-service-name+))
   (list :id "eikonal-tool-subagent-fork"
         :name "native-context-plugin"
         :config (list :services (vector :tool-subagent-service)
                       :provide nil
                       :config (list :provider "fork"
                                     :tool-name "subagent-fork"
                                     :background-mode "one-shot"))
         :inject (list eikonal.harness.api.values:+tool-runtime-service-name+
                       eikonal.harness.api.values:+subagents-service-name+
                       eikonal.harness.api.values:+system-prompt-service-name+))
   (list :id "eikonal-tool-workflow-sequential"
         ;; 顺序 workflow 的实现/工具定义在 harness（tool-workflow-sequential）；
         ;; eikonal 只决定标准档挂不挂这一行。
         :name "native-context-plugin"
         :config (list :services (vector :tool-workflow-sequential-service)
                       :provide nil
                       :config (list :tool-name "workflow"
                                     :provider "spawn"))
         :inject (list eikonal.harness.api.values:+tool-runtime-service-name+
                       eikonal.harness.api.values:+subagents-service-name+)))
  "eikonal 标准档额外挂的 delegation 行（运行内核 + subagent/subagent-fork + 顺序 workflow）。

id 带 `eikonal-' 前缀，避免和宿主自己通过 `:EXTRA-ROWS' 塞进来的行撞 id；装之前
按 id 去重（见 INSTALL-DELEGATION-ROWS）。")

(defparameter +delegation-control-rows+
  (list
   (list :id "eikonal-tool-subagent-control"
         ;; 原生服务：工具名仍是 Lisp 风格 kebab-case，与 eikonal 自己注册的工具一致。
         :name "native-context-plugin"
         :config (list :services (vector :tool-subagent-control-service)
                       :provide nil
                       :config (list :send-message-tool-name "send-message"
                                     :interrupt-agent-tool-name "interrupt-agent"))
         :inject (list eikonal.harness.api.values:+tool-runtime-service-name+
                       eikonal.harness.api.values:+subagents-service-name+))
   (list :id "eikonal-tool-subagent-list-agents"
         :name "native-context-plugin"
         :config (list :services (vector :tool-subagent-list-agents-service)
                       :provide nil
                       :config (list :tool-name "list-agents"))
         :inject (list eikonal.harness.api.values:+tool-runtime-service-name+
                       eikonal.harness.api.values:+subagents-service-name+
                       eikonal.harness.api.values:+agents-service-name+)))
  "只有 `--full` 才挂的委派管理工具：给后台 subagent 发消息、打断、列 agent。

`--lite`（runtime-dev-lite）不挂：257 步的真实自开发会话里这些工具一次都没被调用，
却每个请求都占一份 schema。后台 subagent 的续聊与打断因此只在 runtime-dev 下可用。")

(defparameter +workflow-rows+
  (list
   (list :id "eikonal-workflow-engine"
         ;; The engine is a native service, so it names the adapter bundle and the
         ;; keyword its hosted rule constructs, as every other native row does.
         :name "native-context-plugin"
         :config (list :services (vector :workflow-ptc)
                       :provide (list (cons :workflow-ptc
                                            eikonal.harness.api.values:+workflow-engine-service-name+))))
   (list :id "eikonal-tool-workflow-plan"
         :name "native-context-plugin"
         ;; Lisp 风格的 kebab-case 名字，也是给模型的区分点：`workflow' 是 eikonal 原生的
         ;; 线性串联，`workflow-plan' 是上游语义的扇出编排。
         ;; 该行已挂原生服务：config 整块替换，需连同 services/provide 一起写。
         :config (list :services (vector :tool-workflow-service)
                       :provide nil
                       :config (list :tool-name "workflow-plan"))
         :inject (list eikonal.harness.api.values:+tool-runtime-service-name+
                       eikonal.harness.api.values:+workflow-engine-service-name+
                       eikonal.harness.api.values:+system-prompt-service-name+)))
  "eikonal 标准档额外挂的 workflow 行：plan 引擎与它的模型面工具。

引擎先挂、工具后挂：`tool-workflow' 注入 `workflow-engine'，Cordis 会在服务出现后再激活
这一行，所以顺序只是可读性。id 同样带 `eikonal-' 前缀。")

(defparameter +tree-patches+
  (list
   ;; `tool-working-directory' 是驱动树里的行，名字不是 eikonal 的行能改的；按 id 打一个
   ;; 只换配置的补丁（patch 的 config 是整块替换，这里本来就没有配置）。
   (list :id "tool-working-directory"
         ;; 该行现已挂原生服务：patch 的 config 是整块替换，必须连同适配器的
         ;; services/provide 一起写，只留 :tool-name 会把挂载信息一起换掉。
         :config (list :services (vector :working-directory-tool)
                       :provide nil
                       :config (list :tool-name "working-directory"))))
  "eikonal 对驱动树里既有行的改名补丁。只换工具名，不动挂载关系。")

(defun full-chat-p ()
  "部署是否要 `--full` 的完整工具面。

`EIKONAL_CHAT_FULL` 由 run.sh 设：默认 `1`（runtime-dev），`--lite` 设 `0`。显式设成
1/true/yes 也认，方便手写环境变量；别的值一律按 lite。"
  (let ((value (uiop:getenv "EIKONAL_CHAT_FULL")))
    (and value (member value '("1" "true" "yes") :test #'string-equal))))

(defun install-delegation-rows (config)
  "把委派行并进 CONFIG，并按 `--full` 决定要不要管理工具与 workflow-plan。

行按 id 去重：宿主（或测试）自己给了就听它的。只改 plist，不装树。"
  (let* ((existing (getf config :extra-rows))
         (ids (mapcar (lambda (row) (getf row :id)) existing))
         (rows (append +delegation-rows+
                       (when (full-chat-p)
                         (append +delegation-control-rows+ +workflow-rows+))))
         (missing (remove-if (lambda (row)
                               (member (getf row :id) ids :test #'equal))
                             rows)))
    (when missing
      (setf (getf config :extra-rows) (append existing missing)))
    (let* ((patches (getf config :patches))
           (patch-ids (mapcar (lambda (patch) (getf patch :id)) patches))
           (missing-patches (remove-if (lambda (patch)
                                         (member (getf patch :id) patch-ids :test #'equal))
                                       +tree-patches+)))
      (when missing-patches
        (setf (getf config :patches) (append patches missing-patches))))
    config))
