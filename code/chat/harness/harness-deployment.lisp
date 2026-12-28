;;; 自 HARNESS.LISP 拆出：deployment 持有/释放与会话 open/close/interrupt。
;;; 文件头、档位与装树入口见 HARNESS-BACKEND.LISP。
(cl:in-package #:eikonal.chat.harness)

(define-condition harness-permission-reconcile-error
    (eikonal.conditions:eikonal-environment-error)
  ((cause :initarg :cause :reader harness-permission-reconcile-error-cause)
   (stage :initarg :stage :reader harness-permission-reconcile-error-stage))
  (:report
   (lambda (condition stream)
     (format stream "会话权限收敛失败（~a）：~a"
             (harness-permission-reconcile-error-stage condition)
             (princ-to-string
              (harness-permission-reconcile-error-cause condition))))))

(defun %permission-reconcile-call (stage thunk)
  "Call THUNK for permission reconciliation; signal fail-closed on failure."
  (handler-case (funcall thunk)
    (error (condition)
      (error 'harness-permission-reconcile-error
             :cause condition :stage stage))))

(defmacro with-deployment-output-suppressed (&body body)
  "Run BODY with stdout/stderr discarded.

Boot/quickload can print `; compiling file' lines.  In the window process
`*STANDARD-OUTPUT*` may be the CLIM pane, so those lines would be recorded as
UI content.  Compiler errors still signal; only progress noise is dropped."
  `(let ((*standard-output* (make-broadcast-stream))
         (*error-output* (make-broadcast-stream))
         (*trace-output* (make-broadcast-stream)))
     ,@body))

(defun normalize-extra-write-roots (config)
  "把 CONFIG 的 `:EXTRA-ROOTS' 折成 vector，再交给驱动装树。

**形状必须是 vector，不能是 list**：loader 的 `INTERPOLATE'（cordis-loader）把
「首元素是符号或字符串的 list」当成 plist（`COSMOKIT:IS-PLAIN-OBJECT`），单元素
list `(路径)' 于是被走成 `(路径 NIL)'；sandbox-policy 的 schema 要 array，收到
这个 list 就报 `invalid config: $.extra-roots expected array'，那个 plugin 的
fiber 起不来 —— 依赖它的 shell / bash / 审批全 pending，于是建 agent 或续会话
都报 `cannot get property ... SHELL ... inactive context'（用户 2026-11-26 报）。

驱动自己的配置接口收 list（`RESOLVE-CONFIG' 的 dos 循环也按 list 验），所以只在
交给树之前折一次；harness 那边把 tree.lisp 的 `:extra-roots' 直接写成 vector
之后，这一步就是幂等的。
"
  (let ((extra (getf config :extra-roots)))
    (when (and (consp extra) (every #'stringp extra))
      (setf (getf config :extra-roots) (coerce extra 'vector)))
    config))

(defun ensure-harness-deployment (backend session &key (hold t))
  "确保 BACKEND 有驱动 SESSION 工作目录的那棵树，返回它的 deployment plist。

HOLD 为真（默认）时这次取用算一个「正在打开」的引用：调用方用完必须
RELEASE-DSH-DEPLOYMENT，回收线程见到引用就不拆（见 RECLAIM-IDLE 的 :OPENING 判据）。
只有审计那种「拿到 ctx 只注册一个 adapter、不建 agent」的调用才传 NIL。

deployment 是 `(:ctx ... :config ... :path ... :profile ... [:answerer ...]
[:approval ...]
[:surface ...] [:action-space ...] [:tool-names ...]
[:action-space-guard ...])`：
根上下文、解好的配置、装树时写下的那个临时文件、装的是哪一档，以及**问题 answerer 的
disposer**（standard 档才有，见上一节）、**eikonal 界面上下文的 disposer**（同上）、
**动作空间模式**（`EIKONAL_CHAT_MODE`，AM1）、
**实际注册成功的平台工具名**（模式 deny 的基数）、**模式监听的 disposer**、
**身份/路由/验收/自托管 prompt 段的 disposer**（见 HARNESS-MODE-PROMPT）。
同一个工作目录只装一次 —— 反复打开同一个目录不会攒出多棵树。"
  (let* ((workspace (chat-workspace session))
         (profile (harness.chat.backend.profile backend))
         (deployments (harness.chat.backend.deployments backend)))
    ;; **查表 + 装树整段拿着 DEPLOYMENT 锁**：这不是热路径（一个工作目录一辈子装一次），
    ;; 但必须原子 —— 两个会话同时打开同一个目录时，否则会各装一棵树、后写的覆盖先写的，
    ;; 先装的那棵就永远泄漏了。回收线程也拿这把锁，于是它不会在「刚查到、还没建 agent」
    ;; 的窗口里把树拆走。装树要读配置、起服务，可能好几秒；这把锁**只挡别的 deployment
    ;; 操作**，不挡 AGENTS 表的读写（那是另一把锁）—— 否则状态栏每 0.25 秒的
    ;; CHAT-BACKEND-STATUS 会在首次发送时卡在装树上，窗口不重画、C-c C-c 也进不来。
    (with-deployment-output-suppressed
    (bt:with-lock-held ((harness.chat.backend.deployment-lock backend))
      (let ((existing (gethash workspace deployments)))
        (if existing
            (progn
              ;; 每次有人要用这棵树就记一笔：回收线程看的是「最后用过之后空了多久」，
              ;; 以及还有没有正在打开它的引用。
              (setf (getf existing :last-used) (get-universal-time))
              (when hold (incf (getf existing :opening 0)))
              existing)
            (let* ((config (harness.driver.config
                            profile
                            (list :workspace workspace
                                  :action-space (harness.chat.backend.action-space backend)
                                  :config-overrides (harness.chat.backend.config-overrides backend))))
                   (config (if (eq profile :standard)
                               (install-delegation-rows config)
                               config))
                   ;; 交给树之前把 :EXTRA-ROOTS 折成 vector（见上面的长注释）。
                   (config (normalize-extra-write-roots config)))
              (multiple-value-bind (ctx path)
                  (harness.driver.boot-tree profile config)
                ;; 装树之后的工具/监听/answerer 任一步出错，都要把那棵树拆掉；否则
                ;; 它没进 DEPLOYMENTS 表，回收线程永远看不到，进程里就漏一棵树。
                (let ((deployment nil))
                  (unwind-protect
                       (progn
                         (let* ((tool-names (%install-editor-tools ctx))
                                (action-space (harness.chat.backend.action-space backend))
                                ;; 监听挂在树根上，必须在任何 agent 创建之前装好：它按模式裁
                                ;; 每个 agent 的平台工具面（见 HARNESS-MODE.LISP）。
                                (action-space-guard
                                  (install-action-space-restriction
                                   ctx action-space tool-names))
                                ;; 身份（persona）的按 agent 影子：必须在任何 agent 创建
                                ;; 之前挂上（见 HARNESS-PERSONA）。
                                (persona-guard (install-persona-shadow backend ctx))
                                ;; 身份/路由/验收/自托管：必须在任何 agent 创建之前挂上
                                ;; （见 HARNESS-MODE-PROMPT）。
                                (mode-prompt-guard
                                  (install-mode-prompt-shadow ctx action-space)))
                           (setf deployment
                                 (list :ctx ctx :config config :path path :profile profile
                                       :action-space action-space
                                       :tool-names tool-names
                                       :action-space-guard action-space-guard
                                       :persona-guard persona-guard
                                       :mode-prompt-guard mode-prompt-guard
                                       :last-used (get-universal-time)
                                       :opening (if hold 1 0)
                                       :answerer (register-user-question-answerer backend ctx)
                                       :approval (register-approval-answerer backend ctx)
                                       :surface (register-eikonal-surface ctx))))
                         (setf (gethash workspace deployments) deployment)
                         deployment)
                    (unless deployment
                      (handler-case
                          (harness.driver.dispose-tree profile ctx path)
                        (error () nil)))))))))))))

(defun release-harness-deployment (backend deployment)
  "放掉 ENSURE-DSH-DEPLOYMENT 拿的那一个 :OPENING 引用；幂等，deployment 已拆也安全。"
  (when deployment
    (bt:with-lock-held ((harness.chat.backend.deployment-lock backend))
      (let ((opening (getf deployment :opening 0)))
        (when (plusp opening)
          (decf (getf deployment :opening))))))
  deployment)

(defun %reinstall-deployment-mode (deployment mode)
  "把已装好的 DEPLOYMENT 换成 MODE：改默认档，并重装两个树根监听。"
  (let ((ctx (getf deployment :ctx))
        (tool-names (getf deployment :tool-names)))
    (when (getf deployment :action-space-guard)
      ; swallow-ok: 重装时旧 guard 调用清理
      (ignore-errors (funcall (getf deployment :action-space-guard))))
    (when (getf deployment :mode-prompt-guard)
      ; swallow-ok: 重装时旧 guard 调用清理
      (ignore-errors (funcall (getf deployment :mode-prompt-guard))))
    (setf (getf deployment :action-space) mode)
    (setf (getf deployment :action-space-guard)
          (install-action-space-restriction ctx mode tool-names))
    (setf (getf deployment :mode-prompt-guard)
          (install-mode-prompt-shadow ctx mode))
    deployment))

(defun %retarget-agent-action-space (agent mode registered)
  "把 AGENT 的工具面与模式 prompt 都换成 MODE。"
  (restrict-agent-action-space agent mode registered)
  (replace-agent-mode-sections agent mode)
  agent)

(defmethod chat:chat-backend-set-action-space ((backend harness.chat.backend) mode)
  "切换 BACKEND 的动作空间，并把已经活着的 chat agent 一起换档。

动作空间是部署级设置（EIKONAL_CHAT_MODE）：顶部模式标签点选后这里改后端的
默认档、每棵已装树的 `agent/created` 监听，以及每条现有会话 agent 的
工具限制与模式 prompt。之后新建的树/agent 直接按新档走；已在跑的会话不必
关闭重开。

返回 (VALUES TEXT ERROR-P)；正常切换给 (NIL NIL)，不认识的档给说明和 T。"
  (let ((space (action-space-from-name mode)))
    (unless space
      (return-from chat:chat-backend-set-action-space
        (values (format nil "没有这个模式：~s" mode) t)))
    (let ((agents nil))
      (bt:with-lock-held ((harness.chat.backend.deployment-lock backend))
        (let* ((deployments
                 (loop for deployment being the hash-values of
                       (harness.chat.backend.deployments backend)
                       collect deployment))
               (registered
                 (or (getf *action-space-global* :registered)
                     (loop for deployment in deployments
                           for names = (getf deployment :tool-names)
                           when names return names))))
          (setf (slot-value backend '%action-space) space)
          (dolist (deployment deployments)
            (%reinstall-deployment-mode deployment space))
          (setf agents
                (bt:with-lock-held ((harness.chat.backend.lock backend))
                  (remove-duplicates
                   (loop for agent being the hash-values of
                         (harness.chat.backend.agents backend)
                         collect agent)
                   :test #'eq)))
          (dolist (agent agents)
            (let* ((record
                     (bt:with-lock-held (*agent-action-spaces-lock*)
                       (gethash agent *agent-action-spaces*)))
                   (names (or (getf record :registered) registered)))
              (when names
                (%retarget-agent-action-space agent space names))))))
      (dolist (agent agents)
        (let ((session (chat-session-of-agent agent)))
          (when session
            (record-action-space-selection agent space :status-bar))))
      (values nil nil))))

(defun harness.chat.backend.context (backend session)
  "BACKEND 为 SESSION 的工作目录装好的那棵树的根上下文（没有就先装）。

审计用它把脚本化的 adapter 注册进那棵树 —— 那是 harness 自己的测试接缝
（LLM-REGISTER-ADAPTER），没有它就得真的连模型。这里**不占 :OPENING 引用**：拿到的 ctx
是给审计注册 adapter 的，没有对应的 agent 生命周期可挂；生产路径不要用它取 ctx。"
  (getf (ensure-harness-deployment backend session :hold nil) :ctx))

(defun persisted-profile-p (profile)
  "这一档的树挂没挂会话持久化。

minimal 档**不挂** `session-persistence-jsonl`（见 harness 的 boot/minimal/src/tree.lisp：
`sessions` 是它明确跳过的行之一），所以那一档没有可续的会话日志；standard 档挂了。"
  (eq profile :standard))

(define-condition chat-session-owned (error)
  ((session-id :initarg :session-id :reader chat-session-owned-session-id))
  (:documentation
   "这条对话的模型会话还被一个活着的 writer 占着，无法在此进程续上。

常见现场是旧 Eikonal 进程还活着（窗口卡住、只关了窗口却没结束进程、或另开了一个
实例）。这时绝不能悄悄新建一条空会话并把 `BACKEND-SESSION` 改掉：用户看到的还是旧
对话，模型却从零开始，而且旧会话其实还能在旧进程退出后原样续上。")
  (:report
   (lambda (condition stream)
     (format stream
             "这条对话的模型会话（~a）仍被另一个 Eikonal 进程或尚未释放的 agent 占用，没有换成新会话。请先关掉旧的 Eikonal 窗口；只关窗口不够时在终端结束旧进程，再发送。旧进程退出后会从原会话继续。"
             (chat-session-owned-session-id condition)))))

(defun try-resume-agent (backend session ctx config id)
  "试着按 ID 续上 SESSION 的那条模型会话；读不回来就 NIL。

成功时交回 (VALUES AGENT ID DISPOSE)（DISPOSE 关掉这条会话的写句柄，见
CHAT-BACKEND-CLOSE）。只有 standard 档有持久化。失败的原因不止一种（日志不存在、格式
不认），一般按「新会话」处理，并在 standard 档落一条 `:error` 说明。

**同一 id 正被另一个活着的 writer 占着**是唯一的例外：只有旧进程还活着才会这样，这时
不能建新会话、也不能改写 SESSION 的 `BACKEND-SESSION`，因为旧进程退出后原会话还能
原样续上。把它报成 CHAT-SESSION-OWNED，让用户先结束旧进程再重试（见
CHAT-BACKEND-OPEN）。"
  (when (and id (persisted-profile-p (harness.chat.backend.profile backend)))
    (handler-case
        (eikonal.harness.boot.turn:resume-agent ctx config id)
      (eikonal.harness.native.session-persistence:session-already-owned-error (condition)
        (declare (ignore condition))
        (error 'chat-session-owned :session-id id))
      (error (condition)
        (chat:chat-append-message
         session :assistant
         (format nil "上一条模型会话读不回来（~a），这一轮从新会话开始。"
                 (princ-to-string condition))
         :kind :error :error-p t)
        nil))))

(defun reconcile-session-permission (ctx config agent)
  "让 AGENT 那条会话的权限跟部署配置一致，返回 T 表示补过一次切换。

Eikonal 没有按会话切权限的界面，配置（`DSH_PERMISSION_MODE' / `:CONFIG-OVERRIDES'）就是
唯一的真相。可会话日志里的 `sandbox/mode' 覆盖会跨重启保留，一条按旧配置建的会话因此
不会自动跟着新配置走（实测：旧会话里 seq 1 仍是 danger-full-access）。这里用权限预设
服务的规范写法补一条切换，下一次受控调用就按新档跑；本来就一致时什么都不写。

两条都走服务的公开面：CURRENT 解出这条会话现在的预设，SET 把沙箱与审批两个旋钮一起
写过去（只改 `sandbox/mode` 会把旧的审批策略留在 `:never`）。极简档没有这个服务，什么
都不做。"
  ;; Minimal profiles have no permission-presets service; that is a normal
  ;; "nothing to reconcile", not a failure.  Once the service exists, a query
  ;; or set failure must fail closed: continuing would leave the session on
  ;; its old (possibly broader) sandbox/approval preset.
  (let ((service
          (%permission-reconcile-call
           :service-lookup
           (lambda ()
             (eikonal.harness.api.values:context-get
              ctx
              eikonal.harness.api.values:+permission-presets-service-name+)))))
    (when service
      (let* ((harness-session
               (and agent
                    (%permission-reconcile-call
                     :session-lookup
                     (lambda ()
                       (eikonal.harness.api.values:agent-session agent)))))
             (configured (getf config :permission-mode))
             (name (typecase configured
                     (keyword (string-downcase (symbol-name configured)))
                     (string (string-downcase configured))
                     (t nil)))
             (current (and harness-session
                           (%permission-reconcile-call
                            :current-lookup
                            (lambda ()
                              (eikonal.harness.api.values:permission-preset-service-current
                               service harness-session))))))
        (when (and harness-session name (not (equal current name)))
          (%permission-reconcile-call
           :set
           (lambda ()
             (eikonal.harness.api.values:permission-preset-service-set
              service harness-session name))))
        t))))

(defmethod chat:chat-backend-open ((backend harness.chat.backend) session)
  "为 SESSION 建一个 harness 的 agent；有持久身份就读回同一条模型会话。

一次对话一个 agent。第一次开：新 id，记进 SESSION 的 `BACKEND-SESSION`（落盘）；
之后再开（同一进程里关过、或编辑器重启）：先按那个 id 续，续不上才新建并换 id。
standard 档的树才有持久化；minimal 档每次都是新会话（见 PERSISTED-PROFILE-P）。
两条路都记下 harness 交回的拆解函数（第三个值），关会话时用它真正把 agent 拆掉。"
  ;; 幂等：同一会话已经有活着的 agent 时不要再续一次；续聊路径在发送前也可能已经
  ;; 确认过没有 agent，但命令/目标/另一条线程可能同时走到这里。第二次续同一个 id
  ;; 会被持久化层按「已有 writer」拒绝（见 TRY-RESUME-AGENT）。
  (when (backend-agent backend session)
    (return-from chat:chat-backend-open session))
  (with-deployment-output-suppressed
  (let* ((deployment (ensure-harness-deployment backend session))
         (ctx (getf deployment :ctx))
         (config (getf deployment :config)))
    (unwind-protect
         (progn
           (multiple-value-bind (agent id dispose)
               (try-resume-agent backend session ctx config
                                 (chat:chat-session-backend-session session))
             (let ((resumed (not (null agent))))
               (unless agent
                 ;; CREATE-AGENT 只从 ctx 里取 agent-loop 服务，standard 树挂的正是同一个
                 ;; 服务 —— 两档共用（见文件头）。它回的第二个值就是
                 ;; 这条会话的持久身份，第三个值用来关掉它。
                 (multiple-value-setq (agent id dispose)
                   (eikonal.harness.api:open-session
                    ctx config (getf config :workspace)))
                 (setf (chat:chat-session-backend-session session) id))
               ;; RH1.3：编辑器 context provider 作为一条 scoped system-prompt 段。
               (install-editor-context-section agent)
               ;; AM1：`agent/created' 是在 agent 自己的 carrier 上发的，树根监听看不到
               ;; 它（见 HARNESS-MODE 的 RESTRICT-AGENT-ACTION-SPACE）；在创建/续聊
               ;; 返回后直接把模式的 deny 集落到这条 agent 的作用域上。
               (restrict-agent-action-space agent
                                            (getf deployment :action-space)
                                            (getf deployment :tool-names))
               ;; 旧会话可能带着按上一份配置种下的 `sandbox/mode' 覆盖（跨重启保留）；
               ;; 打开时按这次部署的配置把它对齐，顶栏显示的也就是真正生效的那一档。
               (reconcile-session-permission ctx config agent)
               ;; AM1：模式是一条 log-only 会话事件，读取端取最后一条。写在创建/续聊
               ;; 返回之后：监听跑在发布窗口里，日志不该压在发布链上（§3.5）。
               (record-action-space-selection
                agent (getf deployment :action-space)
                (if resumed :resume :open))
               (backend-set-agent backend session agent dispose)))
           session)
      ;; agent 已经记进 AGENTS 表（或者这次打开失败）：无论哪条路，「正在打开」这个短
      ;; 引用都要放掉，否则回收线程会永远以为这棵树有人在用。之后这棵树由 AGENTS 表
      ;; 本身证明「还在用」（见 WORKSPACE-HAS-AGENT-P）。
      (release-harness-deployment backend deployment)))))

(defmethod chat:chat-backend-close ((backend harness.chat.backend) session)
  "释放 SESSION 的那条 agent（开新对话后旧会话不再用它）；工作目录那棵树是共享的，不拆。

只是把 agent 从 AGENTS 表里摘掉，它的会话历史随对象一起被回收。这条会话若之后再被发送
（比如别的窗口还显示着它），RUN-TURN 见表里没有 agent 会重新 OPEN 一个（见它的那半段）。
拆解函数来自 harness（CREATE-AGENT/RESUME-AGENT 的第三个值）：它会关掉这条会话的写句柄，
所以之后再按同一个 id 续聊不会被「正被写」挡住。"
  (backend-dispose-agent backend session)
  session)

(defmethod chat:chat-backend-interrupt ((backend harness.chat.backend) session)
  "请 harness 取消 SESSION 正在跑的那个回合（C-c C-c 那条路），返回请求是否接下。

harness 把这件事叫 `AGENT-CANCEL`：清掉排队的输入，并中止当前活动的信号。它本来就是
**跨线程**的公开接口（上游是 `machine.cancel(...)` 从别处调），所以从命令线程调正是
它的用法；跑回合那个线程会在下一个检查点看到中止，回合以 `:aborted` 收尾（见
core/session 那张 cancel 原因表；这里用 `:user`，因为按的人就是用户）。

没有 agent（这条会话还没开过）或它已经空闲（回合早收尾了）就给 NIL —— 那两种情况下
没有东西可打断。接下了就把会话记进 INTERRUPTS：收尾时据此判断要不要落一条打断说明
（见 TURN-END-REASON 那一段）。"
  (let ((agent (backend-agent backend session)))
    (when (and agent (not (eikonal.harness.api.values:agent-when-idle agent)))
      (backend-note-interrupt backend session)
      (eikonal.harness.api.values:agent-cancel agent (list :kind :user))
      t)))
