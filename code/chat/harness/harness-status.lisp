;;; 自 HARNESS.LISP 拆出：每条消息的耗时与 AI 状态栏数据。
;;; 文件头、档位与装树入口见 HARNESS-BACKEND.LISP。
(cl:in-package #:eikonal.chat.harness)

;;; ---------------------------------------------------------------------------
;;; 每条消息自己的耗时（面板那个折叠框上写的「（2.3 秒）」）
;;; ---------------------------------------------------------------------------
;;;
;;; 一个回合的耗时（会话上的 TURN-DURATION）只有**一个数**，画在面板最下面那行状态上；
;;; 用户还想要每条工具/每段思考**各自**花了多久。harness 的事件里本来就有 `:time`（Unix
;;; 毫秒），所以这里从这一回合新长出来的事件里算：
;;;
;;;   * 一次工具调用：配对的 `:tool/call' 到 `:tool/result'（按 call id 配），就是那次
;;;     工具跑的时间；调用与结果两条消息写的是同一个数。
;;;   * 一段思考：那一步从 `:step/start' 到带着它的助手消息落笔 —— 也就是模型这一步
;;;     生成花了多久。
;;;
;;; 算不出来的（工具没有结果、没有 step/start、事件被表面替换过）一律 NIL，界面不写时间。
;;; 结果与 TURN-TRANSCRIPT 的行**逐条对齐**：那个函数按同样的顺序走派生消息（工具结果
;;; 是一条 `:tool` 角色消息，不是内容块），这里照它的规矩再走一遍、按行取耗时。

(defun turn-tool-durations (session mark)
  "这一回合每次工具调用的耗时（call id → 秒）。

SESSION 是 harness 的 agent 会话，MARK 是回合开始前的事件条数：只读这一回合长出来的那些。
没有配对结果的调用不在表里。时间戳是毫秒，这里折成秒（浮点）。结果消息是 V4 的
`:tool` 角色消息，call id 就在消息自己的 `:tool-call-id` 上。"
  (let ((started (make-hash-table :test #'equal))
        (durations (make-hash-table :test #'equal)))
    (loop for event across (eikonal.harness.api.values:session-events session mark)
          for type = (eikonal.harness.api.values:event-type event)
          for time = (eikonal.harness.api.values:event-time event)
          do (case type
               (:tool/call
                (let ((id (getf (eikonal.harness.api.values:event-data event) :call-id)))
                  (when id (setf (gethash id started) time))))
               (:tool/result
                (let* ((message (getf (eikonal.harness.api.values:event-data event) :message))
                       (id (getf message :tool-call-id))
                       (from (and id (gethash id started))))
                  (when (and id from time)
                    (setf (gethash id durations) (/ (- time from) 1000.0)))))))
    durations))

(defun turn-reasoning-durations (session mark)
  "这一回合每段思考花了多少秒，按出现顺序（一个推理块记一个）。

算法：`step/start' 到带着它的 `:assistant/message' 落笔那一刻。没有 `:step/start' 可算的
给 NIL。事件里一个助手消息带几个推理块就记几个（通常一个）。"
  (let ((step-start nil)
        (durations '()))
    (loop for event across (eikonal.harness.api.values:session-events session mark)
          for type = (eikonal.harness.api.values:event-type event)
          for time = (eikonal.harness.api.values:event-time event)
          do (case type
               (:step/start (setf step-start time))
               (:assistant/message
                (let* ((message (getf (eikonal.harness.api.values:event-data event) :message))
                       (content (getf message :content))
                       (count (and content
                                   (count :reasoning content
                                          :key (lambda (block) (getf block :type))))))
                  (dotimes (index (or count 0))
                    (declare (ignore index))
                    (push (and step-start time
                               (/ (- time step-start) 1000.0))
                          durations))))))
    (nreverse durations)))

(defun turn-row-durations (session since mark)
  "这一回合每条记录行的耗时（秒，或 NIL），与 TURN-TRANSCRIPT 的行**逐条对齐**。

按 TURN-TRANSCRIPT 的规矩走一遍派生消息：工具调用/工具结果取那次调用的耗时，
推理取那一步的生成耗时，正文与认不出的块给 NIL（TURN-TRANSCRIPT 也不为它们出行）。
工具结果是 V4 的 `:tool` 角色消息，call id 写在消息自己的 `:tool-call-id` 上，
不再是包在用户消息里的 `tool-result` 块（见 TURN-TRANSCRIPT 的注释）。"
  (let ((tool-durations (turn-tool-durations session mark))
        (reasoning (turn-reasoning-durations session mark))
        (durations '()))
    (loop for message across (eikonal.harness.api.values:session-derive-messages session)
          for index from 0
          when (>= index since)
            do (if (eq (getf message :role) :tool)
                   (push (gethash (getf message :tool-call-id) tool-durations)
                         durations)
                   (loop for block across (getf message :content)
                         do (case (getf block :type)
                              (:reasoning
                               (push (pop reasoning) durations))
                              (:text
                               ;; 用户那条正文由调用方自己记，TURN-TRANSCRIPT 不为它出行。
                               (when (eq (getf message :role) :assistant)
                                 (push nil durations)))
                              (:tool-call
                               (push (gethash (eikonal.harness.api.values:content-block-id block)
                                              tool-durations)
                                     durations))
                              (t nil)))))
    (nreverse durations)))

(defun harness.chat.backend.stop (backend)
  "把 BACKEND 装过的每棵树都拆掉（树写下的临时文件随之删除），清空那几张表。

先让回收线程退出（它可能正拿着表锁在扫）：置位后最多等一拍 1 秒，再 join。
编辑器退出时由 CHAT:SHUTDOWN-CHAT 经 CHAT-BACKEND-SHUTDOWN 调到这里；不管也不会错，
只是留下那些临时文件与活着的服务。"
  (setf (harness.chat.backend.reaper-stop backend) t)
  (let ((reaper (harness.chat.backend.reaper backend)))
    (when (and reaper (bt:thread-alive-p reaper))
      ; swallow-ok: 状态栏/后端收尾的尽力而为路径；缺元数据或 join 失败不改变文档/回合结果
      (ignore-errors (bt:join-thread reaper))))
  ;; 先锁着把表里的东西**搬到局部**再清表，最后在锁外逐棵拆：拆树要花时间，不能拿着
  ;; 表锁等它；而 MAPHASH 期间别的线程若还在这张表上增删，SBCL 的行为不可靠。
  (let ((deployments '()))
    (bt:with-lock-held ((harness.chat.backend.deployment-lock backend))
      (bt:with-lock-held ((harness.chat.backend.lock backend))
        (maphash (lambda (workspace deployment)
                   (declare (ignore workspace))
                   (push deployment deployments))
                 (harness.chat.backend.deployments backend))
        (clrhash (harness.chat.backend.deployments backend))
        (clrhash (harness.chat.backend.agents backend))
        (clrhash (harness.chat.backend.agent-disposers backend))
        (clrhash (harness.chat.backend.interrupts backend))))
    (dolist (deployment deployments)
      (dispose-deployment deployment)))
  t)

(defmethod chat:chat-backend-shutdown ((backend harness.chat.backend))
  "按进程的收尾：拆掉 BACKEND 装过的树（见 DSH-CHAT-BACKEND-STOP）。"
  (harness.chat.backend.stop backend))

(chat:register-chat-backend (make-instance 'harness.chat.backend))

;;; ---------------------------------------------------------------------------
;;; AI 状态栏的数据
;;; ---------------------------------------------------------------------------
;;;
;;; 窗口顶上那条状态栏要显示身份、模式、模型、子代理、后台任务（见 GUI 的
;;; AI-STATUS-BAR.LISP）。身份来自 system prompt 里的 persona 前缀 —— 用户说的
;;; 「prompt 里面给 AI 的身份提示词」就是它；eikonal 的缺省值是
;;; +EIKONAL-PERSONA-PREFIX+（与 :EIKONAL-ENGINEER 同一份文本，第一行说明 Eikonal 开发）。

(defvar *status-identity-lock* (bt:make-lock "eikonal chat identity")
  "护 *STATUS-IDENTITY-CACHE*：frame 线程读/写，回合线程换身份时失效。")

(defvar *status-identity-cache* (make-hash-table :test #'eq :weakness :key)
  "会话 → 身份短标签。persona 在一个会话里不变；ASSEMBLE 要跑一遍 prompt provider，
只在该会话第一次有 agent 时算一次。")

(defun status-generic-persona-p (line)
  "LINE 是不是 harness 自带的通用人设（不是用户自定义的身份）。

harness 的旧标准档说「You are a coding agent powered by the {{model}} model.」，
极简档说「You are a helpful software engineer assistant.」；去掉前缀和模型那半句之后
只剩一个角色名，不是一个人的名字，顶上那条状态栏显示「助手」就好。eikonal 自己的
缺省人设（+EIKONAL-PERSONA-PREFIX+）不在这张表里，会照原样显示。"
  (member (string-downcase line)
          '("assistant" "ai agent" "coding agent" "coding assistant"
            "helpful software engineer assistant" "software engineer assistant")
          :test #'string=))

(defun status-identity-label (text)
  "把 persona 文本压成一行短标签：取第一行，去掉「你是 / 你是一名 / You are」这类前缀。

eikonal 的缺省人设「You are an Eikonal engineer developing the Eikonal editor itself.」
因此显示成「eikonal工程师」。
**通用人设折回「助手」**：harness 自带的 `coding agent` 一类原来的处理是只去前缀、
再截到 16 个字，状态栏就在回合开始、agent 建出来那一秒从「助手」跳成一句英文残句
「coding agent pow…」。模型名另有地方显示（窗口底下那条 info 行），身份这里只留人设；
通用人设没有可显示的名字，就用回退值。"
  ;; 登记过的身份直接给短标签，不必被 16 字截断。
  (let ((known (eikonal.chat:chat-persona-label-for-prefix text)))
    (when known (return-from status-identity-label known)))
  (let* ((lines (uiop:split-string text :separator '(#\Newline)))
         (line (or (find-if (lambda (line)
                              (plusp (length (string-trim '(#\Space #\Tab #\Return) line))))
                            lines)
                   text))
         (line (string-trim '(#\Space #\Tab #\Return) line)))
    (dolist (prefix '("你是一名" "你是一个" "你是" "You are an " "You are a " "You are "))
      (when (and (<= (length prefix) (length line))
                 (string-equal prefix (subseq line 0 (length prefix))))
        (setf line (subseq line (length prefix)))
        (return)))
    ;; 「powered by the … model」是模型路由，不是身份。只去掉确实以 `model` 结尾的那种
    ;; 尾巴，别把自定义人设里碰巧出现的「powered by …」一起吃掉。
    (let ((mark (search " powered by " line :test #'char-equal)))
      (when (and mark
                 (search " model" (string-downcase (subseq line mark))))
        (setf line (subseq line 0 mark))))
    (setf line (string-trim '(#\Space #\Tab #\, #\， #\。 #\.) line))
    (cond ((zerop (length line)) "助手")
          ((status-generic-persona-p line) "助手")
          ((> (length line) 16)
           (concatenate 'string (subseq line 0 16) "…"))
          (t line))))

(defun status-persona-text (ctx &optional agent)
  "从树的 system prompt 里取 persona 前缀那一段的第一行；没有就给 NIL。

必须带 AGENT（调用方 STATUS-IDENTITY 有）：身份 section 是**按 agent 作用域**注册的
（见 HARNESS-PERSONA），而 SYSTEM-PROMPT-ASSEMBLE 只合并 `:SCOPE' 那条链；不传 scope
时读到的是全局的部署 persona，状态栏会永远显示部署默认。"
  ; swallow-ok: 状态栏/后端收尾的尽力而为路径；缺元数据或 join 失败不改变文档/回合结果
  (let ((prompts (ignore-errors
                   (eikonal.harness.api.values:context-get
                    ctx eikonal.harness.api.values:+system-prompt-service-name+))))
    (when prompts
      ; swallow-ok: 状态栏/后端收尾的尽力而为路径；缺元数据或 join 失败不改变文档/回合结果
      (let* ((assembly (ignore-errors
                         (eikonal.harness.api.values:system-prompt-assemble
                          prompts ctx
                          (when agent (list :agent agent :scope agent)))))
             (sections (and assembly (getf assembly :sections)))
             (text nil))
        (when sections
          (loop for section across sections
                when (string= (getf section :name)
                              eikonal.harness.api.values:+persona-prefix-section+)
                  do (setf text (getf section :text))))
        (when (and text (plusp (length text)))
          (status-identity-label text))))))

(defun status-default-identity (session)
  "The identity to show before the first turn creates an agent.

An explicit session persona wins; otherwise the automatic default is Eikonal
engineer.  Without this the identity card said 助手 until the first message built
the agent and the persona section could be assembled (2026-12-11)."
  ; swallow-ok: 状态栏/后端收尾的尽力而为路径；缺元数据或 join 失败不改变文档/回合结果
  (let ((persona (and session (ignore-errors (eikonal.chat:chat-session-persona session)))))
    ; swallow-ok: 状态栏/后端收尾的尽力而为路径；缺元数据或 join 失败不改变文档/回合结果
    (or (and persona (ignore-errors (eikonal.chat:chat-persona-label persona)))
        ; swallow-ok: 状态栏/后端收尾的尽力而为路径；缺元数据或 join 失败不改变文档/回合结果
        (ignore-errors (eikonal.chat:chat-persona-label :eikonal-engineer))
        "eikonal工程师")))

(defun status-identity (backend session)
  "这一条会话的身份：persona 第一行 > 会话显式身份 > 默认 eikonal工程师 > preset > 助手。"
  (bt:with-lock-held (*status-identity-lock*)
  (or (gethash session *status-identity-cache*)
      (let* ((agent (backend-agent backend session))
             (harness-session
               (and agent (eikonal.harness.api.values:agent-session agent)))
             (ctx (and agent (eikonal.harness.api.values:agent-ctx agent)))
             (persona (and ctx (status-persona-text ctx agent)))
             (preset (and harness-session
                          (eikonal.harness.api.values:session-header-agent-preset
                           (eikonal.harness.api.values:session-header harness-session))))
             (identity (or persona
                           (status-default-identity session)
                           preset
                           "助手")))
        (when (and agent harness-session)
          (setf (gethash session *status-identity-cache*) identity))
        identity))))

(defun status-running-jobs (harness-session)
  "会话事件里还没收尾的后台任务数。"
  (let ((open (make-hash-table :test #'equal)))
    (loop for event across (eikonal.harness.api.values:session-events harness-session)
          for type = (eikonal.harness.api.values:event-type event)
          for data = (eikonal.harness.api.values:event-data event)
          do (case type
               (:job/registered
                (setf (gethash (getf data :job-id) open) t))
               (:job/settled
                (remhash (getf data :job-id) open))))
    (hash-table-count open)))

(defun status-subagent-count (agent harness-session)
  "这条会话下还在跑的子代理数（树里没有 subagent 服务 / 这个构建没装它就给 NIL）。

**动态查符号**：EIKONAL.CHAT.HARNESS 这个系统本身不依赖 subagent 包，直接写包名会在单独
加载这个系统时（审计就这么做）读不到包。"
  ; swallow-ok: 状态栏/后端收尾的尽力而为路径；缺元数据或 join 失败不改变文档/回合结果
  (let ((ctx (ignore-errors (eikonal.harness.api.values:agent-ctx agent)))
        (package (find-package "EIKONAL.HARNESS.SUBAGENT.SUBAGENT")))
    (when (and ctx package)
      (let ((function (find-symbol "LIST-CHILDREN" package)))
        (when (and function (fboundp function))
          ; swallow-ok: 状态栏/后端收尾的尽力而为路径；缺元数据或 join 失败不改变文档/回合结果
          (ignore-errors
            (length (funcall function
                             ctx
                             (eikonal.harness.api.values:session-id
                              harness-session)))))))))

(defun status-permission-mode (backend session &optional agent)
  "这条会话**此刻实际会用**的权限模式（`:READ-ONLY' / `:WORKSPACE-WRITE' /
`:DANGER-FULL-ACCESS'）；标准档之外给 NIL。

不能只看部署配置：`sandbox/mode' 是**按会话**记在 harness 日志里的覆盖，而且跨重启保留
（见隔壁 harness 的 SANDBOX-POLICY SESSION-MODE），所以一条按旧配置建的会话可能仍停在
旧档。这里问 SANDBOX-POLICY-RESOLVE —— 它按「显式覆盖 > 会话日志 > 部署缺省」解出真正
生效的那个，状态栏因此显示的是真的，不是配置里写着、会话却没在用的那个数。

没有 agent（会话还没开）时退回部署配置：RESOLVE-CONFIG 只解析配置对象、读环境变量，和
CHAT-BACKEND-MODEL 一样可以安全调用。权限值写错时只当没有这一项：状态栏不该因为配置里
一个错字整条不画。"
  ; swallow-ok: 状态栏/后端收尾的尽力而为路径；缺元数据或 join 失败不改变文档/回合结果
  (let* ((agent (or agent (ignore-errors (backend-agent backend session))))
         (ctx (and agent
                   ; swallow-ok: 状态栏/后端收尾的尽力而为路径；缺元数据或 join 失败不改变文档/回合结果
                   (ignore-errors
                     (eikonal.harness.api.values:agent-ctx agent))))
         (harness-session
           (and agent
                ; swallow-ok: 状态栏/后端收尾的尽力而为路径；缺元数据或 join 失败不改变文档/回合结果
                (ignore-errors
                  (eikonal.harness.api.values:agent-session agent))))
         (policy (and ctx
                      ; swallow-ok: 状态栏/后端收尾的尽力而为路径；缺元数据或 join 失败不改变文档/回合结果
                      (ignore-errors
                        (eikonal.harness.api.values:context-get
                         ctx
                         eikonal.harness.api.values:+sandbox-policy-service-name+))))
         (mode (if (and policy harness-session)
                   ; swallow-ok: 状态栏/后端收尾的尽力而为路径；缺元数据或 join 失败不改变文档/回合结果
                   (ignore-errors
                     (getf (eikonal.harness.api.values:sandbox-policy-resolve
                            policy (list :session harness-session))
                           :mode))
                   ; swallow-ok: 状态栏/后端收尾的尽力而为路径；缺元数据或 join 失败不改变文档/回合结果
                   (ignore-errors
                     (eikonal.harness.api:configuration-option
                      (harness.driver.config
                       (harness.chat.backend.profile backend)
                       (list :config-overrides
                             (harness.chat.backend.config-overrides backend)
                             :action-space
                             (harness.chat.backend.action-space backend)))
                      :permission-mode)))))
    (typecase mode
      (keyword mode)
      (string (intern (string-upcase (substitute #\- #\_ mode)) :keyword))
      (t nil))))

(defmethod chat:chat-backend-status ((backend harness.chat.backend) session)
  "给 AI 状态栏的那份数据；每一项单独兜住，某一项拿不到就不挡别的。"
  ; swallow-ok: 状态栏/后端收尾的尽力而为路径；缺元数据或 join 失败不改变文档/回合结果
  (let* ((agent (ignore-errors (backend-agent backend session)))
         (harness-session
           ; swallow-ok: 状态栏/后端收尾的尽力而为路径；缺元数据或 join 失败不改变文档/回合结果
           (and agent (ignore-errors
                        (eikonal.harness.api.values:agent-session agent)))))
    ; swallow-ok: 状态栏/后端收尾的尽力而为路径；缺元数据或 join 失败不改变文档/回合结果
    (list :identity (ignore-errors (status-identity backend session))
          :mode (if (eq (harness.chat.backend.profile backend) :minimal)
                    :minimal
                    :standard)
          ;; AM1：动作空间短标签（read / act / rread / rdev）。读**部署级**的模式
          ;; （后端造出来时从 EIKONAL_CHAT_MODE 解出的那个，与每份 deployment 的
          ;; :ACTION-SPACE 同值），不读会话事件 —— 事件是持久层给评测用的，状态栏要的是
          ;; 「这一棵树现在是什么」。不在这里 ENSURE-DEPLOYMENT：状态栏 0.25 秒读一次，
          ;; 不能顺手装树。
          ; swallow-ok: 状态栏/后端收尾的尽力而为路径；缺元数据或 join 失败不改变文档/回合结果
          :action-space (ignore-errors
                          (action-space-label
                           (harness.chat.backend.action-space backend)))
          ;; 原始档名（关键字）：顶栏模式选择卡据此标出当前项，也供非自开发档
          ;; 的文案判断（:standard 是带 Lisp 工具的日常工作档）。
          ; swallow-ok: 状态栏/后端收尾的尽力而为路径；缺元数据或 join 失败不改变文档/回合结果
          :action-space-mode (ignore-errors
                               (harness.chat.backend.action-space backend))
          ;; 2026-12-13：顶栏把 profile 的「标准模式」改写成「自开发模式」的条件。
          ;; 自开发 = 动作空间落在 runtime-dev / runtime-dev-lite（run.sh 默认档与
          ;; --lite 档）；其余档位仍是「标准模式 / 极简模式」。rdev 短标签本身不再画，
          ;; 只在非自开发档保留（见 GUI 的 AI-STATUS-BAR.LISP）。读部署级模式，不装树。
          ; swallow-ok: 状态栏/后端收尾的尽力而为路径；缺元数据或 join 失败不改变文档/回合结果
          :self-dev (ignore-errors
                      (and (member (harness.chat.backend.action-space backend)
                                   '(:runtime-dev :runtime-dev-lite)
                                   :test #'eq)
                           t))
          ;; LV1 的 live 写授权仍由后端报（grant 状态是后端事实），但顶栏自
          ;; 2026-12-13 起不再画 `live` 标签（用户要求）；保留字段给其它消费者。
          :live-write (and agent (live-write-granted-p agent))
          :permission (status-permission-mode backend session agent)
          ; swallow-ok: 状态栏/后端收尾的尽力而为路径；缺元数据或 join 失败不改变文档/回合结果
          :model (ignore-errors (chat:chat-backend-model backend))
          :state (if (eq (chat:chat-session-state session) :running) :running :idle)
          :subagents (and harness-session
                           (status-subagent-count agent harness-session))
          :jobs (and harness-session (status-running-jobs harness-session))
          ;; 目标 / 计划模式 / 待办：窗口顶上那条 AI 状态栏（GUI 的 AI-STATUS-BAR.LISP）
          ;; 读这三个字段。没有 agent（会话还没开）时一律 NIL —— 它们挂在模型会话的日志
          ;; 上，没开就没有可读的状态；不支持的后端同样没有。每一项单独兜住，坏一项不
          ;; 挡别的。
          :goal (and agent
                      (handler-case (goal-status-view agent)
                        (error () nil)))
          :plan (and agent
                      (handler-case (plan-status-view agent)
                        (error () nil)))
          :todos (and agent
                       (handler-case (todos-status-view agent)
                         (error () nil))))))
