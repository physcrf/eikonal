;;; 自 HARNESS.LISP 拆出：回答问题 / 审批 answerer。
;;; 文件头、档位与装树入口见 HARNESS-BACKEND.LISP。
(cl:in-package #:eikonal.chat.harness)

;;; ---------------------------------------------------------------------------
;;; 人回答问题（harness 的 ask_user_question）
;;; ---------------------------------------------------------------------------
;;;
;;; standard 树挂了 `tool-ask-user`：模型可以**停下回合问人一句**（一个问题带几个选项，
;;; multi-select 也行，还能让人自己写一段），拿到答案再接着走。harness 那侧走它自己的
;;; answerer waterfall（事件 `user-questions/request`，按 agent 的 scope 派发），**没有
;;; answerer 时本该 fail closed**；而 eikonal 第一次真跑 standard 档时没人接，工具调用就
;;; 永远不返回 —— 回合卡死、面板一直等（实测：会话记录停在那条 tool/call 上）。
;;;
;;; 所以这里挂一个 answerer：把请求交给 `eikonal.chat:*user-question-answerer*`（界面那侧
;;; 的函数，见 GUI 的 QUESTIONS.LISP），把回答原样交回 waterfall；**没有界面函数时直接
;;; 交给 NEXT**（waterfall 会报它自己的 NO_PROVIDER，模型拿到一个工具错误自己接着走）
;;; —— 无论如何都不干等。
;;;
;;; 注册在**树**的上下文上、一棵树一份：waterfall 的准入规则里**没打标签的 listener 全局
;;; 准入**（core/scope 的 %CARRIER-ADMITS-P），所以 agent 按 scope 派发也听得到；每棵树
;;; 一份就够了，也不随会话增减。

(defun session-of-agent (backend agent)
  "AGENT 是 BACKEND 哪个会话的（反查 AGENTS 表）；不是它的就给 NIL。

问答请求里只有 agent，而界面要按会话找窗口（见 GUI 的 QUESTIONS.LISP），所以反查一下。
BACKEND 是 NIL 时直接给 NIL：审批桥的单元测试不建后端也能走这条路。"
  (when (and backend agent)
    (bt:with-lock-held ((harness.chat.backend.lock backend))
      (maphash (lambda (session candidate)
                 (when (eq candidate agent)
                   (return-from session-of-agent session)))
               (harness.chat.backend.agents backend))))
  nil)

(defun answer-user-question-request (backend request next)
  "一个问答请求进来时做什么：交给界面，或把请求交回 NEXT。

**声明式地认领**：返回自己的答案就是不调 NEXT；没有界面时把请求交回 NEXT，由 waterfall
报 NO_PROVIDER（别自己造那个条件，符号是人家的内部的）。界面自己的拒绝（用户取消之类）
原样过 —— 那已经是给模型看的形状；界面**别的**错误包成一个 user-question-error 的
EIKONAL_UI_ERROR，免得那个错误以别的形状逃出去（模型看不到、回合又断在这儿）。

单独一个函数是为了让审计能直接调它（注册进 cordis 的那个 listener 只是它的闭包）。"
  (let ((answerer chat:*user-question-answerer*))
    (if (null answerer)
        (funcall next request)
        (handler-case
            (funcall answerer request
                     (session-of-agent backend (getf request :agent))
                     ;; 中止谓词：harness 的信号是它自己的类型，界面不认识也不该认识
                     ;; （见 EIKONAL.CHAT 的钩子说明），所以在这儿包成一个谓词传过去。
                     (let ((signal (getf request :signal)))
                       (and signal
                            (lambda ()
                              (eikonal.harness.util.timeout:abort-signal-aborted-p
                               signal)))))
          (eikonal.harness.api.values:user-question-error (condition)
            (error condition))
          (error (condition)
            (error (make-condition
                    'eikonal.harness.api.values:user-question-error
                    :code "EIKONAL_UI_ERROR"
                    :message (format nil "eikonal 的界面没能问完这个问题：~a" condition)
                    :cause condition)))))))

(defun register-user-question-answerer (backend ctx)
  "在树的上下文 CTX 上挂 answerer，返回它的 disposer（挂不上就给 NIL）。

minimal 档没有 user-questions 服务，事件不会触发；订阅本身无副作用，所以不做包探测。"
  (eikonal.harness.api:on-event
   ctx 'eikonal.harness.api.values:user-questions/request
   (lambda (request next)
     (answer-user-question-request backend request next))))

;;; ---------------------------------------------------------------------------
;;; 人批准工具调用（harness 的 approval/request）
;;; ---------------------------------------------------------------------------
;;;
;;; standard 树的 approval 服务在工具被判 `:ask' 时派发 `approval/request'（见 harness 的
;;; native/user-approval）。eikonal 以前**没挂过** answerer，于是这类调用一律以
;;; :UNAVAILABLE 被拒：lisp-compile / lisp-eval / lisp-load-system /
;;; lisp-load-file 与 editor-call-command 的 revert-buffer 实际都用不了
;;; （文档却写着「逐次审批」）。
;;;
;;; 这里把它接到同一块问答面板上：允许一次 / 本会话内允许 / 拒绝。live 写工具
;;; 选会话项覆盖整族，其他工具选会话项只覆盖当前工具名。
;;; 没有界面函数时交回 NEXT（服务自己给
;;; :UNAVAILABLE，fail closed）；界面取消给 :CANCELLED —— 让模型分得清「人拒绝了」和
;;; 「没人可问」。等多久、什么时候中止都沿用 QUESTIONS.LISP 那一套。

(defun approval-question (request)
  "把一条 approval 请求写成界面能问的一份 user-questions 请求。

所有审批都多一个「本会话内允许」：live 写工具选它覆盖整个 live 写族，其他
工具选它只覆盖当前工具名（见 HARNESS-LIVE-GRANT）。guarded 下的 live 写不
提供该选项，保持逐次确认。

合并工具（`lisp-load' / `lisp-source' 等）按**原工具名**判：请求里只有执行名，
op 从 gate 记下的策略里读（见 HARNESS-LIVE-GRANT 的 %MERGED-LIVE-TOOL-POLICY），
所以 `lisp-load {op:\"compile\"}` 仍能拿到 grant 选项，面板也显示 op。"
  (let* ((tool (or (getf request :tool-name) "这个工具"))
         (policy (%merged-live-tool-policy (getf request :call-id)))
         (effective (or (getf policy :effective) tool))
         (op (getf policy :op))
         (shown (if (and op (plusp (length op)))
                    (format nil "~a {op:~s}" tool op)
                    tool))
         (reason (getf request :reason))
         (options (append
                   (list (list :label "允许一次"
                               :description "只放行这一次调用"))
                   (unless (and (live-write-tool-p effective)
                                (guarded-agent-trust-p))
                     (list (list :label +live-grant-label+
                                 :description
                                 (if (live-write-tool-p effective)
                                     "本会话的 eval/compile/load 不再询问；关会话、撤销或重启后失效"
                                     (format nil "本会话的 ~a 不再询问；关会话、撤销或重启后失效"
                                             (or effective "这个工具"))))))
                   (list (list :label "拒绝"
                               :description "拒绝这次调用，模型会收到拒绝原因")))))
    (list :questions
          (vector (append
                   (list :id "approval"
                         :header "审批"
                         :question (format nil "允许执行 ~a 吗？" shown))
                   (when reason (list :detail reason))
                   (list :options (coerce options 'vector))))
          :agent (getf request :agent)
          :signal (getf request :signal))))

(defun approval-answer-outcome (answer)
  "把界面的一份回答折成 approval 的封闭词表。

界面取消给 NIL（QUESTIONS.LISP 的约定），所以 NIL 是 :CANCELLED 而不是拒绝；
有回答但没选中「允许一次」就是 :REJECTED。"
  (cond
    ((null answer) :cancelled)
    ((some (lambda (row)
             (find "允许一次" (getf row :selected) :test #'string=))
           (coerce (getf answer :answers) 'list))
     :allowed-once)
    (t :rejected)))

(defun %answer-selected-p (answer label)
  "界面 ANSWER 里是否有选中 LABEL 的一行。"
  (and answer
       (some (lambda (row)
               (find label (getf row :selected) :test #'string=))
             (coerce (getf answer :answers) 'list))))

(defun answer-approval-request (backend request next)
  "一条 approval 请求进来时做什么：问界面，或交回 NEXT。

界面自己抛错时也交回 NEXT —— 那会变成 :UNAVAILABLE（fail closed），比把错误逃出去
打断整条工具调用链好。

选「本会话内允许」时先记 grant，再按 harness 的封闭词表返回 :allowed-once；harness
不知道 grant 的存在，下一次同会话的同名工具由 gate 直接放行（见 HARNESS-LIVE-GRANT）。
live 写工具记整族授权，其他工具记当前工具名的授权。已经记过授权的请求直接放行，
连面板都不弹（工具内部再发起的 escalation 也走这条兜底）。

合并工具必须按**原工具名**判：gate 在 :ask 之前把 `lisp-load {op:\"compile\"}`
记成 `lisp-compile`（%MERGED-LIVE-TOOL-POLICY），这里读回来才认得出免审与 grant。"
  (let* ((policy (%merged-live-tool-policy (getf request :call-id)))
         (effective (or (getf policy :effective) (getf request :tool-name)))
         (agent (getf request :agent))
         (answerer chat:*user-question-answerer*))
    (cond
      ;; Eval, lisp-load-system and lisp-load-file are deliberately exempt from
      ;; the prompt (user 2026-11-24 / 2026-11-26): grant the agent so the gate
      ;; lets the rest of this conversation through, and let the eval log record
      ;; :SESSION rather than a prompt that never happened.
      ((auto-allowed-live-eval-tool-p effective)
       (grant-live-write agent)
       :allowed-once)
      ;; The panel already offered the session grant (or auto-granted a live
      ;; write); a repeated question for the same conversation must not ask
      ;; again.  This also covers approvals a tool raises from inside its own
      ;; execution, which the pre-execute gate cannot see.
      ((and agent
            (or (and (live-write-tool-p effective)
                     (not (guarded-agent-trust-p))
                     (live-write-granted-p agent))
                (and (not (live-write-tool-p effective))
                     (session-tool-granted-p agent effective))))
       :allowed-once)
      ((null answerer)
       (funcall next request))
      (t
       (handler-case
           (let ((answer (funcall answerer
                                  (approval-question request)
                                  (session-of-agent backend (getf request :agent))
                                  (let ((signal (getf request :signal)))
                                    (and signal
                                         (lambda ()
                                           (eikonal.harness.util.timeout:abort-signal-aborted-p
                                            signal)))))))
             (cond
               ((and (live-write-tool-p effective)
                     (not (guarded-agent-trust-p))
                     (%answer-selected-p answer +live-grant-label+))
                (grant-live-write agent)
                :allowed-once)
               ((and (not (live-write-tool-p effective))
                     (%answer-selected-p answer +live-grant-label+))
                (grant-session-tool agent effective)
                :allowed-once)
               (t
                (approval-answer-outcome answer))))
         (error () (funcall next request)))))))

(defun call-with-approval-retry (thunk)
  "Call THUNK, retrying an approval once when the channel was transiently unavailable.

Only `:UNAVAILABLE' is retried: it means the request never reached a human (no
answerer, or the UI raised), while `:REJECTED' and `:CANCELLED' are a person's
answer and must stand.  The retry rides the harness's RETRY-APPROVAL restart, so
the second question is the one the user sees, not a new tool call.  A turn that
asks for several approvals retries each one at most once."
  (let ((retried nil))
    (handler-bind
        ((eikonal.harness.api.values:tool-approval-refused
           (lambda (condition)
             (when (and (not retried)
                        (eq (eikonal.harness.api.values:tool-approval-refused-outcome
                             condition)
                            :unavailable))
               (setf retried t)
               (eikonal.harness.api.values:retry-approval)))))
      (funcall thunk))))

(defun approval-retry-turn-wrapper ()
  "The turn wrapper the chat backend hands to the harness.

Captures the user-question answerer on the calling thread and rebinds it where
the turn actually runs (the agent thread), then installs the approval retry
handler there.  A dynamic binding around CHAT-BACKEND-SEND does not cross
threads; this is the channel for the answerer the recovery and approval paths
read."
  (let ((answerer eikonal.chat:*user-question-answerer*))
    (lambda (thunk)
      (let ((eikonal.chat:*user-question-answerer* answerer))
        (call-with-approval-retry thunk)))))

(defun register-approval-answerer (backend ctx)
  "在树的上下文 CTX 上挂 approval answerer，返回它的 disposer（挂不上就给 NIL）。"
  (eikonal.harness.api:on-event
   ctx 'eikonal.harness.api.values:approval/request
   (lambda (request next)
     (answer-approval-request backend request next))))
