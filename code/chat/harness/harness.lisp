;;; harness 后端把隔壁的 harness（eikonal.harness）接成聊天框的回答方。
;;;
;;; harness 是同一台机器上、同一个 Quicklisp 工作区里的另一个项目（local-projects/eikonal.harness），
;;; 它把 DeepSeek harness 的核心移植成了一套 eikonal.harness.* 系统。**回合那一套**（建 agent、
;;; 跑一个回合、把记录读出来）在 `eikonal.harness.boot.turn` 里，这里直接用它；**装哪棵树**
;;; 分两档（`:PROFILE`，也可用环境变量 `EIKONAL_CHAT_PROFILE` 选）：
;;;
;;;   :STANDARD  默认。standard 档的树（`eikonal.harness.boot.standard-driver`）：host 面 + agent 面 ——
;;;              文件编辑、shell、检索、skills、计划、目标……，也就是 harness 的「标准模式」。
;;;              挂 goal-round-driver，模型建了 armed goal 之后回合结束会自动续跑。
;;;              eikonal 另外用驱动的 EXTRA-ROWS 接缝补挂 subagent 一族（`subagent` /
;;;              `subagent-fork` / `send-message` / `interrupt-agent` / `list-agents` 等工具），
;;;              见 INSTALL-DELEGATION-ROWS。workflow 那边 port 没有上游的 JS engine；
;;;              eikonal 补的是**原生顺序 workflow**（`workflow` 工具，见 RUN-WORKFLOW），
;;;              不是 dsh 的脚本运行时。
;;;   :MINIMAL   minimal 档的树：持久 shell 一个工具的最小组合。没有 goal/计划/待办，
;;;              回合结束不会有任何自动续跑 —— 只做「问一句答一句」时用它更轻。
;;;
;;; 两档共用同一套回合机制，是因为 standard 树挂的服务是 minimal 树的超集：`CREATE-AGENT`
;;; 只是在 ctx 里取 `agent-loop` 服务（standard 树挂的正是它）。差别只在挂哪棵树。
;;;
;;; **同进程直连，不走它的 socket。** 进程宿主（`eikonal.harness.boot.minimal-driver`）
;;; 的 START 会绑一个 TCP 监听，那是给进程外的宿主用的；这里不需要，于是走
;;; `eikonal.harness.boot.minimal` 的 RESOLVE-CONFIG/BOOT-TREE 与
;;; `eikonal.harness.boot.turn` 的 CREATE-AGENT/RUN-TURN/TURN-TRANSCRIPT —— 都是导出的
;;; 公开面，不是内部符号。standard 档的 RESOLVE-CONFIG/BOOT-TREE 同样导出（它本来就没
;;; 有 socket）。
;;;
;;; 一个工作目录一棵树，一次对话一个 agent：树按工作目录共享（装树要读配置、写临时
;;; 文件、起若干服务，不该每个聊天框各装一棵）；agent 不共享，每个锚点目录因此各有各
;;; 的上下文，互不串话。挂在同一个目录下的标签页共享同一条会话，于是也共享同一个 agent
;;; 与同一段会话历史（那是「文件继承上级 AI」想要的效果）。
;;;
;;; 回合**在后台线程**上跑：RUN-TURN 仍是同步的（这个移植没有事件循环，见 harness 的
;;; log.md §4.4），但 CHAT-FINISH-TURN 把整段交给另一个线程；那个线程旁边再起一个
;;; 0.3 秒的轮询，把这一轮新落盘的记录逐条交给面板。模型**正在生成**的思考与回答另走
;;; `agent/assistant-stream` 的 `:reasoning-delta` / `:text-delta`，折进会话的实时槽
;;; （见 NOTE-LIVE-REASONING-FRAME）。所以等回答时编辑器不冻，面板也能边跑边画。
;;;
;;; 会话的**持久身份**记在聊天会话的 `BACKEND-SESSION` 上（见 CHAT-BACKEND-OPEN）：第一次
;;; open 拿到 harness 的 session id，之后（同一进程里关过、或编辑器重启）先按它续，续不上才
;;; 新建。关会话时用 harness 交回的拆解函数把 agent 真正拆掉（写句柄随之关闭），所以再次
;;; 续聊不会被「正被写」挡住。没有 agent 的树按空闲时长回收（见
;;; DSH-CHAT-BACKEND-RECLAIM-IDLE），再打开时重新装树并续上同一条会话。
;;;
;;; 模型侧要真跑起来需要凭据：默认按 harness 的约定读环境变量 `DEEPSEEK_API_KEY`（端点可用
;;; `DEEPSEEK_BASE_URL` 覆盖）。没有凭据时回合会失败，而失败会被 CHAT-SEND 收成一条
;;; `:error` 消息，聊天框本身照常。**子进程默认看不到它**：harness 的 subprocess 在拼子进程
;;; 环境时会把名字里带 KEY / PASSWORD / SECRET / TOKEN 的变量筛掉（见
;;; subprocess/subprocess/src/index.lisp 的 SCRUBBED-PARENT-ENV），所以 shell 工具 `env`
;;; 读不到；同一用户的进程仍可从 /proc 读到，那是本机的信任边界，不是这个后端能关掉的。
;;; 真要把密钥移出进程环境，用 harness 的 credentials seam（standard 树已经挂了
;;; credentials-local），别在 Eikonal 的初始化文件里 `setf (uiop:getenv ...)`。
(cl:in-package #:eikonal.chat.harness)

(defparameter +backend-name+ "harness"
  "这个后端在聊天登记表里的名字（两档共用同一个名字，登记表因此只有一个 harness 后端）。")

(defparameter +eikonal-persona-prefix+ "You are a Lisp master."
  "eikonal 给每条会话的默认人设（system prompt 的 persona 前缀）。

标准档走 `:PERSONA-PREFIX'，极简档走 `:SYSTEM-PROMPT'，两档因此显示同一身份。
调用方在 CONFIG-OVERRIDES 里显式给了人设就听调用方的；这里的值只是缺省。")

(defparameter +chat-profiles+ '(:minimal :standard)
  "可选的 harness 档：:STANDARD（默认）与 :MINIMAL。")

(defun chat-profile-from-environment ()
  "环境变量 EIKONAL_CHAT_PROFILE 指定的档；没设（或空）就是 :STANDARD。

它只在后端**造出来的时候**读一次（系统加载时登记的那个默认后端因此取的是加载时的值）；
要在同一个进程里换档，显式 (make-instance 'harness.chat.backend :profile :minimal)。
默认取 standard 是因为它才挂 goal/计划/待办与自动续跑；只要「问一句答一句」的轻量用法
用 EIKONAL_CHAT_PROFILE=minimal 换成最小树。"
  (let ((value (uiop:getenv "EIKONAL_CHAT_PROFILE")))
    (cond ((or (null value) (zerop (length value))) :standard)
          ((string-equal value "minimal") :minimal)
          ((string-equal value "standard") :standard)
          (t (error "EIKONAL_CHAT_PROFILE=~s 不是 ~s 里的一档。"
                    value +chat-profiles+)))))

(defclass harness.chat.backend (chat:chat-backend)
  ((%config-overrides :initarg :config-overrides :initform nil
                      :reader harness.chat.backend.config-overrides)
   ;; 装哪棵树（见文件头）。不给就按环境变量定，默认 :STANDARD。
   (%profile :initarg :profile :initform (chat-profile-from-environment)
             :reader harness.chat.backend.profile)
   (%deployments :initform (make-hash-table :test #'equal)
                 :reader harness.chat.backend.deployments)
   (%agents :initform (make-hash-table :test #'eq)
            :reader harness.chat.backend.agents)
   ;; SESSION → 拆掉它那条 agent 的函数（harness CREATE-AGENT/RESUME-AGENT 的第三个值）。
   ;; CHAT-BACKEND-CLOSE 拿它把 agent 真正拆掉：只从表里摘掉对象不会关掉会话的写句柄，
   ;; 之后按同一个 id 续聊就会被「正被写」挡住。树被回收时这条也兜底。
   (%agent-disposers :initform (make-hash-table :test #'eq)
                     :reader harness.chat.backend.agent-disposers)
   ;; 请求打断过、那个回合还没收尾的会话（见 CHAT-BACKEND-INTERRUPT）。收尾时拿它与
   ;; harness 回合记录里的结果一起判，决定要不要落一条打断说明（见 TURN-END-REASON）。
   (%interrupts :initform (make-hash-table :test #'eq)
                :reader harness.chat.backend.interrupts)
   ;; 保护 AGENTS / INTERRUPTS / AGENT-DISPOSERS 三张表：按下 C-c C-c 的是命令线程，
   ;; 开 agent、跑回合的是回合线程，几张表都是两边都会碰的（见 BACKEND-AGENT 一族）。
   ;; 这把锁只护哈希表那一下，**绝不跨装树**。
   (%lock :initform (bt:make-lock "eikonal chat harness backend")
          :reader harness.chat.backend.lock)
   ;; 保护 DEPLOYMENTS 表与装树/拆树（见 ENSURE-HARNESS-DEPLOYMENT）。装树要读配置、
   ;; 起服务、注册工具，可能好几秒；它**不能**和上面那把锁共用 —— CHAT-BACKEND-STATUS
   ;; 每 0.25 秒从 frame 线程读 AGENTS 表，共用的话首次发送时整个窗口会卡在装树上，
   ;; C-c C-c 也进不去。两把锁的获取顺序固定为「deployment 锁 → 表锁」。
   (%deployment-lock :initform (bt:make-lock "eikonal chat harness deployments")
                     :reader harness.chat.backend.deployment-lock)
   ;; 模型的可读名字：第一次问 CHAT-BACKEND-MODEL 时从解好的配置里解出来记住（配置在同一个
   ;; 后端上不会变，见 DSH-BACKEND-MODEL-NAME）。
   (%model-name :initform nil :accessor harness.chat.backend.model-name)
   ;; 空闲树的回收线程（见 TREE-IDLE-SECONDS 与 DSH-CHAT-BACKEND-RECLAIM-IDLE）。
   ;; 一目录一棵树是刻意的，但树会常驻：目录关掉、会话换掉之后没人再碰它，服务与线程
   ;; 就一直在同一个 image 里。这个线程按规定空闲时长把它们拆掉；显式 stop 时置位并 join。
   (%reaper :initform nil :accessor harness.chat.backend.reaper)
   (%reaper-stop :initform nil :accessor harness.chat.backend.reaper-stop))
  (:documentation "用 harness 回答对话的后端。

PROFILE 是 :STANDARD（默认，harness 的标准模式）或 :MINIMAL（见文件头）；没给就按环境变量
EIKONAL_CHAT_PROFILE 定。CONFIG-OVERRIDES 是并进 harness 那份驱动配置的 plist（`:PROVIDER`、
`:MODEL`、`:PROTOCOL`、`:BASE-URL`，standard 档还可给 `:HOME`、`:PERMISSION-MODE` 等）——
默认全走 harness 自己的默认值，审计用它把 provider 换成脚本化的。
DEPLOYMENTS 按工作目录存装好的树，AGENTS 按会话存 agent。INTERRUPTS 记「请求打断过、
还没收尾」的会话（C-c C-c，见 CHAT-BACKEND-INTERRUPT）。"))

(defmethod chat:chat-backend-name ((backend harness.chat.backend))
  +backend-name+)

;;; ---------------------------------------------------------------------------
;;; 空闲树的回收
;;; ---------------------------------------------------------------------------
;;;
;;; 一目录一棵树是刻意的（装树要读配置、写临时文件、起服务），但它**常驻**：目录对象
;;; 关掉、换开新对话之后，那棵树没人再碰，服务与线程却一直在同一个 image 里。这里按
;;; 「最后用过之后空了多久」把它们拆掉；再打开同一个目录会重新装树，模型会话靠
;;; BACKEND-SESSION 续上（见 CHAT-BACKEND-OPEN），所以拆树不丢对话。
;;;
;;; 默认 30 分钟；EIKONAL_HARNESS_TREE_IDLE_SECONDS 可以改，0 关掉自动回收（显式调用
;;; HARNESS.CHAT.BACKEND.RECLAIM-IDLE 仍然有效）。回收线程一拍 60 秒：拆树不紧急，别拿它
;;; 去抢回合线程的锁。

(defparameter +tree-reaper-interval+ 60
  "回收线程多久看一次（秒）。")

(defparameter +tree-idle-default+ 1800
  "树空闲多久之后可以拆（秒）：30 分钟。")

(defun tree-idle-seconds ()
  "EIKONAL_HARNESS_TREE_IDLE_SECONDS 定的空闲时长（秒）；没设/空/写坏都是默认 30 分钟。

0 是「不自动回收」，不是「立刻回收」——立刻回收会在每次换会话时把树拆了重装。"
  (let ((value (uiop:getenv "EIKONAL_HARNESS_TREE_IDLE_SECONDS")))
    (if (or (null value) (zerop (length value)))
        +tree-idle-default+
        (multiple-value-bind (seconds end)
            (parse-integer value :junk-allowed t)
          (if (and seconds (= end (length value)) (>= seconds 0))
              seconds
              +tree-idle-default+)))))

(defun dispose-deployment (deployment)
  "拆掉一份 deployment：先摘 listener/section，再拆树（顺序反过来会在拆过的上下文上摘）。"
  (let ((answerer (getf deployment :answerer))
        (approval (getf deployment :approval))
        (surface (getf deployment :surface))
        (workflow-tool (getf deployment :workflow-tool)))
    (when answerer (ignore-errors (funcall answerer)))
    (when approval (ignore-errors (funcall approval)))
    (when surface (ignore-errors (funcall surface)))
    (when workflow-tool (ignore-errors (funcall workflow-tool))))
  (harness.driver.dispose-tree (getf deployment :profile :minimal)
                           (getf deployment :ctx)
                           (getf deployment :path))
  t)

(defun workspace-has-agent-p (backend workspace)
  "BACKEND 还有没有活着的 agent 挂在这个工作目录上（调用方持有 BACKEND 的表锁）。"
  (loop for session being the hash-keys of (harness.chat.backend.agents backend)
        thereis (equal (chat-workspace session) workspace)))

(defun harness.chat.backend.reclaim-idle (backend &optional (idle (tree-idle-seconds)))
  "拆掉「空闲至少 IDLE 秒、且没有 agent」的树，返回拆掉的棵数。

IDLE 是显式给的（审计用 0 立刻拆；回收线程用配置值）。有 agent 的树一律不拆 ——
agent 在跑或在等下一句都算「还在用」，只有 CHAT-BACKEND-CLOSE 摘掉之后才可能被回收。
先摘表再拆树：拆树要花时间，别拿着表锁等它。"
  (let ((dead '()))
    ;; deployment 锁挡住装树/拆树，表锁护 AGENTS 的读；顺序固定为 deployment → 表锁。
    (bt:with-lock-held ((harness.chat.backend.deployment-lock backend))
      (bt:with-lock-held ((harness.chat.backend.lock backend))
        (maphash (lambda (workspace deployment)
                   (when (and (not (workspace-has-agent-p backend workspace))
                              ;; 「正在打开」也算在用：CHAT-BACKEND-OPEN 查到树之后还要建
                              ;; agent，中间那一小段表里还没有 agent，不能在这时拆。
                              (not (plusp (getf deployment :opening 0)))
                              (<= (+ (or (getf deployment :last-used) 0) idle)
                                  (get-universal-time)))
                     (push (cons workspace deployment) dead)))
                 (harness.chat.backend.deployments backend))
        (dolist (pair dead)
          (remhash (car pair) (harness.chat.backend.deployments backend)))))
    (dolist (pair dead)
      (dispose-deployment (cdr pair)))
    (length dead)))

(defmethod chat:chat-backend-reclaim-idle ((backend harness.chat.backend)
                                           &optional (idle 0))
  "见 CHAT 的同一个 generic：界面手动入口传 0（拆掉所有没有 agent 的树）。"
  (harness.chat.backend.reclaim-idle backend idle))

(defun reap-trees (backend idle)
  "回收线程的主体：每 +TREE-REAPER-INTERVAL+ 秒试一次，STOP 置位后一秒内退出。

分一秒一拍地睡是为了 JOIN 时不用等满一分钟 —— 编辑器退出不该被这个线程拖住。"
  (loop until (harness.chat.backend.reaper-stop backend)
        do (loop repeat +tree-reaper-interval+
                 until (harness.chat.backend.reaper-stop backend)
                 do (sleep 1))
           (unless (harness.chat.backend.reaper-stop backend)
             (ignore-errors (harness.chat.backend.reclaim-idle backend idle)))))

(defmethod initialize-instance :after ((backend harness.chat.backend) &key)
  (let ((idle (tree-idle-seconds)))
    (when (plusp idle)
      (setf (harness.chat.backend.reaper backend)
            (bt:make-thread (lambda () (reap-trees backend idle))
                            :name "eikonal harness tree reaper")))))

(defun chat-workspace (session)
  "SESSION 的工作目录字符串：它挂在哪个目录（锚点）；没有锚点就用本进程的工作目录。"
  (let ((anchor (chat:chat-session-anchor session)))
    (if anchor
        (namestring anchor)
        (namestring (uiop:getcwd)))))

;;; ---------------------------------------------------------------------------
;;; AGENTS / INTERRUPTS 两张表（跨线程）
;;; ---------------------------------------------------------------------------
;;;
;;; 按下 C-c C-c 的是**命令线程**（它要看这条会话有没有在跑的 agent、把「请求打断过」
;;; 记下来），开 agent、跑回合、收尾的是**回合线程**。所以这两张表上的每一次读写都从
;;; BACKEND-AGENT 一族过，锁在 DSH-CHAT-BACKEND-LOCK 上；锁的范围只有哈希表那一下，
;;; 不包整棵回合（否则一个回合会把别人的请求也挡住）。

(defun backend-agent (backend session)
  "BACKEND 为 SESSION 开的那条 agent，没有就 NIL。"
  (bt:with-lock-held ((harness.chat.backend.lock backend))
    (gethash session (harness.chat.backend.agents backend))))

(defun (setf backend-agent) (agent backend session)
  "把 SESSION 的 agent 记成 AGENT（CHAT-BACKEND-OPEN 用）。"
  (bt:with-lock-held ((harness.chat.backend.lock backend))
    (setf (gethash session (harness.chat.backend.agents backend)) agent)))

(defun backend-set-agent (backend session agent &optional dispose)
  "把 SESSION 的 agent 与它的拆解函数一起记下（OPEN 用；DISPOSE 可以没有）。"
  (bt:with-lock-held ((harness.chat.backend.lock backend))
    (setf (gethash session (harness.chat.backend.agents backend)) agent)
    (if dispose
        (setf (gethash session (harness.chat.backend.agent-disposers backend)) dispose)
        (remhash session (harness.chat.backend.agent-disposers backend)))
    agent))

(defun backend-dispose-agent (backend session)
  "拆掉 SESSION 的 agent（如果记过拆解函数），再把它从三张表里摘掉。

只摘对象不拆 agent 会留下会话的写句柄：同一个 id 再续聊会被持久化层拒绝（见
CHAT-BACKEND-CLOSE）。拆解失败只吞掉 —— 关一条会话不该把界面弄崩。"
  (let ((dispose
          (bt:with-lock-held ((harness.chat.backend.lock backend))
            (prog1 (gethash session (harness.chat.backend.agent-disposers backend))
              (remhash session (harness.chat.backend.agent-disposers backend))
              (remhash session (harness.chat.backend.agents backend))
              (remhash session (harness.chat.backend.interrupts backend))))))
    (when dispose (ignore-errors (funcall dispose))))
  t)

(defun backend-note-interrupt (backend session)
  "记下「SESSION 的回合被打断请求过」（CHAT-BACKEND-INTERRUPT 用）。"
  (bt:with-lock-held ((harness.chat.backend.lock backend))
    (setf (gethash session (harness.chat.backend.interrupts backend)) t)))

(defun backend-take-interrupt (backend session)
  "取走并清掉「SESSION 的回合被打断请求过」这个记号（收尾时用），返回取到的值。"
  (bt:with-lock-held ((harness.chat.backend.lock backend))
    (prog1 (gethash session (harness.chat.backend.interrupts backend))
      (remhash session (harness.chat.backend.interrupts backend)))))

;;; 装树/拆树按 PROFILE 分派；「一次回合」那几个符号（CREATE-AGENT、RUN-TURN、
;;; TURN-TRANSCRIPT）不在这里分派 —— 它们始终是 minimal driver 的（见文件头）。

(defun harness.driver.config (profile options)
  "按 PROFILE 解出驱动配置。两边的 RESOLVE-CONFIG 都收 :WORKSPACE 与 :CONFIG-OVERRIDES。

eikonal 的默认人设（+EIKONAL-PERSONA-PREFIX+）在这里并进 CONFIG-OVERRIDES：
标准档用 `:PERSONA-PREFIX'，极简档用 `:SYSTEM-PROMPT'。调用方显式给了其中任何一个
就保留调用方的值，不覆盖。"
  (let* ((options (copy-list options))
         (overrides (copy-list (getf options :config-overrides))))
    (unless (getf overrides :persona-prefix)
      (setf (getf overrides :persona-prefix) +eikonal-persona-prefix+))
    (unless (getf overrides :system-prompt)
      (setf (getf overrides :system-prompt) +eikonal-persona-prefix+))
    (setf (getf options :config-overrides) overrides)
    (ecase profile
      (:minimal (eikonal.harness.boot.minimal:resolve-config options))
      (:standard (eikonal.harness.boot.standard-driver:resolve-config options)))))

(defun harness.driver.boot-tree (profile config)
  "按 PROFILE 挂起 CONFIG 那棵树，返回 (VALUES CTX TREE-PATH)。

配置里的 `:EXTRA-ROWS` / `:PATCHES` 原样交给驱动：宿主（编辑器、插件包）因此能在不
改 eikonal.harness 驱动源码的前提下往树里追加一个插件行。CONFIG-OVERRIDES 里给这两格
即可（见 HARNESS.CHAT.BACKEND 的文档字符串）。"
  (let ((rows (getf config :extra-rows))
        (patches (getf config :patches)))
    (ecase profile
      (:minimal (eikonal.harness.boot.minimal:boot-tree
                 config :extra-rows rows :patches patches))
      (:standard (eikonal.harness.boot.standard-driver:boot-tree
                  config :extra-rows rows :patches patches)))))

(defun harness.driver.dispose-tree (profile ctx path)
  "按 PROFILE 拆掉 CTX 与临时文件 PATH（幂等）。"
  (ecase profile
    (:minimal (eikonal.harness.boot.minimal:dispose-tree ctx path))
    (:standard (eikonal.harness.boot.standard-driver:dispose-tree ctx path))))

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
;;; （`eikonal.harness.workflow.workflow-ptc' 的 plan 引擎 + `tool-workflow' 的工具），
;;; 这里把它作为 `workflow-plan' 挂上：与 eikonal 原生的顺序 `workflow' 并存，名字区分
;;; 意图——线性串联用 `workflow'，批量扇出用 `workflow-plan'。
;;;
;;; 这里只返回**数据**；装树仍走驱动的 EXTRA-ROWS，所以 eikonal 不需要往
;;; eikonal.harness 的 standard-driver 里塞 eikonal 私货。

(defparameter +delegation-rows+
  (list
   (list :id "eikonal-subagent-runtime"
         :name "subagent-runtime")
   (list :id "eikonal-subagent-spawn"
         :name "subagent-spawn-in-process"
         :config (list :provider-name "spawn"))
   (list :id "eikonal-subagent-fork"
         :name "subagent-fork-in-process"
         :config (list :provider-name "fork"))
   (list :id "eikonal-tool-subagent-control"
         :name "tool-subagent-control"
         ;; 工具名按 Lisp 风格：kebab-case，与 eikonal 自己注册的工具一致。
         :config (list :send-message-tool-name "send-message"
                       :interrupt-agent-tool-name "interrupt-agent"))
   (list :id "eikonal-tool-subagent-list-agents"
         :name "tool-subagent-list-agents"
         :config (list :tool-name "list-agents"))
   (list :id "eikonal-tool-subagent"
         :name "tool-subagent"
         :config (list :provider "spawn"
                       :tool-name "subagent"
                       :background-mode "continuable"))
   (list :id "eikonal-tool-subagent-fork"
         :name "tool-subagent"
         :config (list :provider "fork"
                       :tool-name "subagent-fork"
                       :background-mode "one-shot")))
  "eikonal 标准档额外挂的 delegation 行。

id 带 `eikonal-' 前缀，避免和宿主自己通过 `:EXTRA-ROWS' 塞进来的行撞 id；装之前
按 id 去重（见 INSTALL-DELEGATION-ROWS）。")

(defparameter +workflow-rows+
  (list
   (list :id "eikonal-workflow-engine"
         :name "workflow-ptc")
   (list :id "eikonal-tool-workflow-plan"
         :name "tool-workflow"
         ;; Lisp 风格的 kebab-case 名字，也是给模型的区分点：`workflow' 是 eikonal 原生的
         ;; 线性串联，`workflow-plan' 是上游语义的扇出编排。
         :config (list :tool-name "workflow-plan")))
  "eikonal 标准档额外挂的 workflow 行：plan 引擎与它的模型面工具。

引擎先挂、工具后挂：`tool-workflow' 注入 `workflow-engine'，Cordis 会在服务出现后再激活
这一行，所以顺序只是可读性。id 同样带 `eikonal-' 前缀。")

(defparameter +tree-patches+
  (list
   ;; `tool-working-directory' 是驱动树里的行，名字不是 eikonal 的行能改的；按 id 打一个
   ;; 只换配置的补丁（patch 的 config 是整块替换，这里本来就没有配置）。
   (list :id "tool-working-directory"
         :config (list :tool-name "working-directory")))
  "eikonal 对驱动树里既有行的改名补丁。只换工具名，不动挂载关系。")

(defun install-delegation-rows (config)
  "把 +DELEGATION-ROWS+ 与 +WORKFLOW-ROWS+ 并进 CONFIG，并打上 +TREE-PATCHES+。

行按 id 去重：宿主（或测试）自己给了就听它的。只改 plist，不装树。"
  (let* ((existing (getf config :extra-rows))
         (ids (mapcar (lambda (row) (getf row :id)) existing))
         (missing (remove-if (lambda (row)
                               (member (getf row :id) ids :test #'equal))
                             (append +delegation-rows+ +workflow-rows+))))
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

;;; ---------------------------------------------------------------------------
;;; 原生 workflow：把一串 subagent 步骤按顺序跑完
;;; ---------------------------------------------------------------------------
;;; 原生 workflow：一串 subagent 步骤按顺序跑
;;; ---------------------------------------------------------------------------
;;;
;;; dsh 的 workflow 是「一段脚本 + 一个脚本运行时」，port 里没有那套 engine/tool（见上一节）。
;;; 但 eikonal 可以按自己的方式补上**同一种能力**：模型给一串 step，每个 step 是一次 fresh
;;; subagent 调用，前一步的文本可以自动交给下一步。它是顺序 workflow，不是 JS script 运行时，
;;; 也不假装支持 dsh 的 parallel()/pipeline 语义；名字仍叫 `workflow'，描述里把边界说清楚。
;;;
;;; 步骤由 `subagent-runtime-start'（spawn provider）执行；前台等待用 tool-subagent 的
;;; SETTLE-FOREGROUND-RUN —— 那是它给自己的工具用的同一个收尾函数（导出面只有 start，没有
;;; 等待/释放这一半）。

(defparameter +workflow-max-steps+ 8
  "一次 workflow 最多几步。够做一段小流程，又不至于让模型在一个工具调用里跑几十步。")

(defun %workflow-step-value (step)
  "读一个 step 对象里的 prompt/label/use_previous，返回 plist。"
  (let ((prompt (eikonal.harness.util.json:json-object-field step "prompt"))
        (label (eikonal.harness.util.json:json-object-field step "label")))
    (multiple-value-bind (use-previous present)
        (eikonal.harness.util.json:json-object-field step "use_previous")
      (unless (and (stringp prompt) (plusp (length prompt)))
        (error "workflow: each step needs a non-empty \"prompt\" string"))
      (list :prompt prompt
            :label (and (stringp label) (plusp (length label)) label)
            ;; 成员缺席时默认为真；显式 JSON false 必须保持 false，所以这里读
            ;; 「有没有这个键」而不是键的值。
            :use-previous (if present (and use-previous t) t)))))

(defun %workflow-output-text (value)
  "从 SUBAGENT 前台收尾交回的 `(\"output\" blocks)' 里取文本块。"
  (let ((blocks (loop for (key value) on value by #'cddr
                      when (equal key "output") return value)))
    (if (null blocks)
        ""
        (with-output-to-string (out)
          (loop for block across (coerce blocks 'vector)
                for type = (getf block :type)
                when (or (eq type :text)
                         (and (stringp type) (string= "text" type)))
                  do (write-string (or (getf block :text) "") out))))))

(defun run-workflow (arguments exec)
  "执行一个顺序 workflow；返回给模型的文本。"
  (let* ((raw (eikonal.harness.util.json:json-object-field arguments "steps"))
         (steps (and raw (coerce raw 'list)))
         (name (eikonal.harness.util.json:json-object-field arguments "name"))
         (parent (getf exec :agent))
         (runtime (and parent
                       (let ((agent-ctx
                               (ignore-errors
                                 (eikonal.harness.core.agent:agent-ctx parent))))
                         (and agent-ctx
                              ;; 工具在 Agent 的 scoped context 里跑，它自己的查找
                              ;; 只解析声明过的 inject 列表；subagent runtime 是
                              ;; Host 服务，所以从根上下文读（与 tool-subagent 的
                              ;; %CONTEXT-GET-OPTIONAL 同一个约定）。
                              (cordis:context-get
                               (cordis:context-root agent-ctx)
                               eikonal.harness.subagent.subagent:+subagents-service-name+
                               :strict nil))))))
    (unless parent
      (error "workflow: no calling agent"))
    (unless runtime
      (error "workflow: the subagent runtime is not available"))
    (unless (and steps (<= 1 (length steps) +workflow-max-steps+))
      (error "workflow: \"steps\" must contain between 1 and ~d steps"
             +workflow-max-steps+))
    (let ((previous "")
          (results '()))
      (loop for raw-step in steps
            for index from 1
            do (let* ((step (%workflow-step-value raw-step))
                      (prompt (getf step :prompt))
                      (use-previous (getf step :use-previous))
                      (label (or (getf step :label)
                                 (format nil "workflow step ~d" index)))
                      (full-prompt
                        (if (and use-previous (plusp (length previous)))
                            (format nil "~a~%~%Previous step result:~%~a"
                                    prompt previous)
                            prompt))
                      (run (eikonal.harness.subagent.subagent:subagent-runtime-start
                            runtime "spawn"
                            (list :label label
                                  :prompt (vector (list :type :text
                                                        :text full-prompt))
                                  :parent parent
                                  :signal (getf exec :signal))))
                      (value (eikonal.harness.subagent.tool-subagent::settle-foreground-run
                              run))
                      (text (%workflow-output-text value)))
                 (push (list :label label :text text) results)
                 (setf previous text)))
      (with-output-to-string (out)
        (format out "Workflow~@[ \"~a\"~] completed (~d step~:p).~%"
                (and (stringp name) (plusp (length name)) name)
                (length steps))
        (loop for result in (nreverse results)
              for index from 1
              do (format out "~%Step ~d (~a):~%~a~%"
                         index (getf result :label) (getf result :text)))))))

(defun %install-workflow-tool (ctx)
  "在 CTX 上注册 `workflow' 工具，返回它的 disposer；缺 tool runtime/subagent 就给 NIL。"
  (let ((tools (cordis:context-get
                ctx eikonal.harness.core.tools:+tool-runtime-service-name+
                :strict nil))
        (subagents (cordis:context-get
                    ctx eikonal.harness.subagent.subagent:+subagents-service-name+
                    :strict nil)))
    (when (and tools subagents)
      (eikonal.harness.core.tools:tool-runtime-register
       tools ctx
       (eikonal.harness.core.tools:define-tool
        (list :name "workflow"
              :description
              (concatenate
               'string
               "Run a short sequential workflow: each step delegates to a fresh subagent, "
               "and the previous step's text is passed to the next step unless the step sets "
               "use_previous to false. Use this for a linear chain whose steps build on each "
               "other; for work that fans out across many independent pieces (parallel steps, "
               "pipelined items, per-agent structured output), use workflow-plan instead.")
              :parameters
              (list "steps"
                    (list "type" "array" "required" t
                          "description" "Ordered workflow steps (1-8; checked at execution)."
                          "items"
                          (list "type" "object"
                                "additionalProperties" nil
                                "properties"
                                (list "prompt"
                                      (list "type" "string" "required" t
                                            "description" "The step's standalone task prompt.")
                                      "label"
                                      (list "type" "string"
                                            "description" "Optional short label for the step.")
                                      "use_previous"
                                      (list "type" "boolean"
                                            "description"
                                            "Append the previous step's text to this prompt. Defaults to true."))))
                    "name"
                    (list "type" "string"
                          "description" "Optional workflow name."))
              :output (list :schema
                            (list "type" "object"
                                  "additionalProperties" nil
                                  "properties"
                                  (list "text" (list "type" "string" "required" t)))
                            :render (lambda (arguments value)
                                      (declare (ignore arguments))
                                      (vector (list :type :text
                                                    :text (or (getf value "text") "")))))
              :execute (lambda (arguments exec)
                         (list "text" (run-workflow arguments exec)))))))))

;;; ---------------------------------------------------------------------------
;;; eikonal 的界面上下文（对应 dsh web 的 `app:web-surface'，但说编辑器）
;;; ---------------------------------------------------------------------------
;;;
;;; dsh web 在 system prompt 里挂一段 `app:web-surface'，告诉模型它在一个网页 GUI 里、
;;; 规范 URL 是什么、`this page' 指什么。eikonal 没有 web，也不该假装有；这里挂的是
;;; 同一位置的 `app:eikonal-surface'：说清楚它在 Eikonal 编辑器里、当前缓冲区/未保存
;;; 状态、以及 editor_* 工具能看见盘上看不到的东西。文本是**动态**的：每次装 prompt
;;; 时按该回合的 agent → session → 编辑器桥取当前缓冲区。

(defparameter +eikonal-surface-intro+
  "You are interacting with the user through the Eikonal editor, a CLIM desktop
text editor. When the user says \"this page\", \"this buffer\", or \"this file\"
without naming another target, they mean the editor's current buffer. There is no
browser, DOM, route, or screenshot context: you cannot see the screen unless the
user pasted it or you read it through a tool. Do not claim to have looked at
anything you have not actually read.

Eikonal is in its development stage: the user is actively developing the editor
itself in this checkout, so rough edges, missing features, and regressions are
expected. Treat the behavior the user reports as work in progress, not as a
finished product's contract."
  "eikonal 界面上下文的第一段（英文，与 persona 同一语言）。

第二段写「开发阶段」：这段文本**每一回合都随 system prompt 装配**（不是只挂在某个
模式上），所以模型每次都看得到，不会把开发中的毛边当成成品的行为约定。")

(defun eikonal-surface-text (context)
  "拼出这一回合的 eikonal 界面上下文。

CONTEXT 是 system prompt 的装配 plist（`:AGENT' / `:SCOPE' / …）。没有 agent 或没有
编辑器桥（headless 审计、只加载后端不开窗）时只给静态那段，不编造缓冲区。"
  (let* ((agent (getf context :agent))
         (session (and agent
                       (ignore-errors
                         (eikonal.harness.core.agent:agent-session agent))))
         ;; 只取 EDITOR-BUFFERS 的描述（名字/路径/改没改/是不是当前），不取整段正文：
         ;; 当前缓冲区可能很大，PROMPT 装配在后台线程上跑，没必要为了一个名字把正文
         ;; 再算一遍（EDITOR-CURRENT-BUFFER 会做 BUFFER-AI-TEXT）。
         (buffers (ignore-errors (chat:editor-buffers session)))
         (current (find-if (lambda (buffer) (getf buffer :current)) buffers)))
    (with-output-to-string (out)
      (write-string +eikonal-surface-intro+ out)
      (write-char #\Newline out)
      (cond
        (current
         (format out "The current buffer is ~a~@[ (~a)~]~:[~;, and it has unsaved edits~]. ~
There ~a ~d buffer~:p open in the editor.~
~%The user's current page text is attached to their message when it differs from disk; ~
use editor-buffers/editor-read for other open buffers (including unsaved edits), and ~
editor-write to replace exact text through the editor's undo. The fs tools read and ~
write disk, so they do not see unsaved edits.~%"
                 (or (getf current :name) "(unnamed)")
                 (getf current :path)
                 (getf current :modified)
                 (if (= (length buffers) 1) "is" "are")
                 (length buffers)))
        (buffers
         (format out "There ~a ~d buffer~:p open in the editor, but none is current. ~
Use editor-buffers to list them and editor-read to read one, including unsaved edits. ~
The fs tools read and write disk, so they do not see unsaved edits.~%"
                 (if (= (length buffers) 1) "is" "are")
                 (length buffers)))
        (t
         (format out
                 (concatenate
                  'string
                  "No editor bridge is attached in this session, so no live buffer or "
                  "unsaved edit is visible; only the filesystem tools are available.~%")))))))

(defun register-eikonal-surface (ctx)
  "在树 CTX 上挂 `app:eikonal-surface'，返回它的 disposer；没有 system-prompt 服务就给 NIL。

位置用 harness 给 surface 留的那一格（`:WEB-SURFACE'，10000 之后、persona suffix 之前），
名字仍是 eikonal 自己的。"
  (let ((prompts (cordis:context-get
                  ctx eikonal.harness.core.system-prompt:+system-prompt-service-name+)))
    (unless prompts
      (return-from register-eikonal-surface nil))
    (eikonal.harness.core.system-prompt:system-prompt-section
     prompts ctx
     (list :name "app:eikonal-surface"
           :order (or (eikonal.harness.core.system-prompt:system-prompt-get-section-order
                       prompts :web-surface)
                      10100)
           :text #'eikonal-surface-text))))

;;; ---------------------------------------------------------------------------
;;; 模型的可读名字（界面画在对话面板顶上）
;;; ---------------------------------------------------------------------------
;;;
;;; 驱动配置里的 `:MODEL` 是**目录里的 id**（默认 deepseek-flash），而给人看的是目录里
;;; 那个 `:NAME`（DeepSeek-V41-Flash）。目录就是 llm-deepseek 那份 `+DEFAULT-MODELS+`。

(defun harness.model.display-name (id)
  "模型目录里 ID 对应的可读名字（`:NAME`）；目录里没有这个 id 就原样给 ID。

部署可以换掉那份目录，所以查不到不算错 —— 名字退化成 id，界面照样显示得出来。
脚本化那条路（审计把 `:MODEL` 覆盖成 \"scripted\"）走的就是这一支。"
  (let ((entry (find id eikonal.harness.llm.llm-deepseek:+default-models+
                     :key #'eikonal.harness.llm.llm-deepseek:catalog-model-id
                     :test #'string=)))
    (or (and entry (eikonal.harness.llm.llm-deepseek:catalog-model-name entry)) id)))

(defmethod chat:chat-backend-reasoning-effort ((backend harness.chat.backend))
  "这个后端用的思考强度。

eikonal 建 agent 时只传 provider/model（见 CREATE-AGENT），没显式传 effort，所以 harness 模型
目录的默认档是 `high`；配置覆盖里若写了 `:REASONING-EFFORT` 就按它。"
  (or (getf (harness.chat.backend.config-overrides backend) :reasoning-effort)
      "high"))

(defmethod chat:chat-backend-model ((backend harness.chat.backend))
  "这个后端用的模型的可读名字。

模型来自**解好的驱动配置**（见 DSH-DRIVER-CONFIG）：解一遍配置不装树 —— RESOLVE-CONFIG
只是拼一个 plist、读几个环境变量，不起任何服务，所以在画面板的时候问它也是安全的。第一次
问过之后记住：配置在同一个后端上不会变。"
  (or (harness.chat.backend.model-name backend)
      (setf (harness.chat.backend.model-name backend)
            (harness.model.display-name
             (getf (harness.driver.config
                    (harness.chat.backend.profile backend)
                    (list :config-overrides (harness.chat.backend.config-overrides backend)))
                   :model)))))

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

(defparameter +user-questions-package+ "EIKONAL.HARNESS.INTERACTION.USER-QUESTIONS"
  "harness 那个模块的包名。事件名与失败类都在里面，而它是**内部**符号（没导出），所以按名字查。")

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
                     :abort-p (let ((signal (getf request :signal)))
                                (and signal
                                     (lambda ()
                                       (eikonal.harness.util.timeout:abort-signal-aborted-p
                                        signal)))))
          (eikonal.harness.interaction.user-questions:user-question-error (condition)
            (error condition))
          (error (condition)
            (error (make-condition
                    'eikonal.harness.interaction.user-questions:user-question-error
                    :code "EIKONAL_UI_ERROR"
                    :message (format nil "eikonal 的界面没能问完这个问题：~a" condition)
                    :cause condition)))))))

(defun register-user-question-answerer (backend ctx)
  "在树的上下文 CTX 上挂 answerer，返回它的 disposer（挂不上就给 NIL）。

挂不上只可能是这棵树里没有 user-questions 那一套（minimal 档就没有）—— 那不是错误，
那种档本来也没人问。"
  (let ((event (find-symbol "USER-QUESTIONS/REQUEST" +user-questions-package+)))
    (unless event
      (return-from register-user-question-answerer nil))
    (cordis:context-on
     ctx event
     (lambda (request next)
       (answer-user-question-request backend request next)))))

;;; ---------------------------------------------------------------------------
;;; 人批准工具调用（harness 的 approval/request）
;;; ---------------------------------------------------------------------------
;;;
;;; standard 树的 approval 服务在工具被判 `:ask' 时派发 `approval/request'（见 harness 的
;;; interaction/user-approval）。eikonal 以前**没挂过** answerer，于是这类调用一律以
;;; :UNAVAILABLE 被拒：lisp-compile / lisp-eval / lisp-load-system 与
;;; editor-call-command 的 revert-buffer 实际都用不了（文档却写着「逐次审批」）。
;;;
;;; 这里把它接到同一块问答面板上：允许一次 / 拒绝。没有界面函数时交回 NEXT（服务自己给
;;; :UNAVAILABLE，fail closed）；界面取消给 :CANCELLED —— 让模型分得清「人拒绝了」和
;;; 「没人可问」。等多久、什么时候中止都沿用 QUESTIONS.LISP 那一套。

(defparameter +approval-package+ "EIKONAL.HARNESS.INTERACTION.USER-APPROVAL"
  "harness 那个模块的包名。事件名是**内部**符号（没导出），所以按名字查。")

(defun approval-question (request)
  "把一条 approval 请求写成界面能问的一份 user-questions 请求。"
  (let ((tool (or (getf request :tool-name) "这个工具"))
        (reason (getf request :reason)))
    (list :questions
          (vector (append
                   (list :id "approval"
                         :header "审批"
                         :question (format nil "允许执行 ~a 吗？" tool))
                   (when reason (list :detail reason))
                   (list :options
                         (vector (list :label "允许一次"
                                       :description "只放行这一次调用")
                                 (list :label "拒绝"
                                       :description "拒绝这次调用，模型会收到拒绝原因")))))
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

(defun answer-approval-request (backend request next)
  "一条 approval 请求进来时做什么：问界面，或交回 NEXT。

界面自己抛错时也交回 NEXT —— 那会变成 :UNAVAILABLE（fail closed），比把错误逃出去
打断整条工具调用链好。"
  (let ((answerer chat:*user-question-answerer*))
    (if (null answerer)
        (funcall next request)
        (handler-case
            (approval-answer-outcome
             (funcall answerer
                      (approval-question request)
                      (session-of-agent backend (getf request :agent))
                      :abort-p (let ((signal (getf request :signal)))
                                 (and signal
                                      (lambda ()
                                        (eikonal.harness.util.timeout:abort-signal-aborted-p
                                         signal))))))
          (error () (funcall next request))))))

(defun register-approval-answerer (backend ctx)
  "在树的上下文 CTX 上挂 approval answerer，返回它的 disposer（挂不上就给 NIL）。"
  (let ((event (find-symbol "APPROVAL/REQUEST" +approval-package+)))
    (unless event
      (return-from register-approval-answerer nil))
    (cordis:context-on
     ctx event
     (lambda (request next)
       (answer-approval-request backend request next)))))

;;; ---------------------------------------------------------------------------
;;; 编辑器桥 → 模型可读的三个工具
;;; ---------------------------------------------------------------------------
;;;
;;; dsh 的 fs 工具读磁盘；模型因此看不见「改了还没保存」的缓冲区。聊天层提供一个
;;; editor bridge（见 EIKONAL.CHAT 的 EDITOR-BRIDGE），这里把它注册成三个工具：
;;;
;;;   editor-buffers   列出打开的缓冲区（名字、路径、改没改、是不是当前）
;;;   editor-read      按名字或路径读一块缓冲区，返回正文 / 文档形式
;;;   editor-write     在文本缓冲区里把第一处 OLD 换成 NEW，走编辑器的 undo 组
;;;
;;; 写也走编辑器自己的命令线程与 undo（见 EIKONAL.CHAT 的 EDITOR-REPLACE-TEXT），对象
;;; 缓冲区拒绝按字符串整块替换；盘上的文件仍用 fs 工具，编辑器在保存前会提示外部改动。

(defun %editor-tool-output ()
  "The one-string output contract shared by the editor tools."
  (list "type" "object" "additionalProperties" nil
        "properties" (list "text" (list "type" "string" "required" t))))

(defun %editor-tool-render (args value)
  (declare (ignore args))
  (vector (list :type :text :text (or (getf value "text") ""))))

(defun %editor-session (exec)
  "The chat session the tool call belongs to, or NIL for a direct caller."
  (let ((agent (getf exec :agent)))
    (and agent (eikonal.harness.core.agent:agent-session agent))))

(defun %editor-buffers-text (&optional filter session)
  "One line per open buffer; FILTER, when non-empty, keeps name/path substrings."
  (if (not (chat:editor-bridge-active-p))
      "当前窗口没有提供编辑器桥。"
      (let ((buffers (chat:editor-buffers session)))
        (setf buffers
              (if (and filter (plusp (length filter)))
                  (remove-if-not
                   (lambda (buffer)
                     (search filter
                             (format nil "~a ~a"
                                     (getf buffer :name)
                                     (or (getf buffer :path) ""))
                             :test #'char-equal))
                   buffers)
                  buffers))
        (if (null buffers)
            "没有匹配的缓冲区。"
            (with-output-to-string (out)
              (dolist (buffer buffers)
                (format out "~a~@[  (~a)~]~:[~;  [未保存]~]~:[~;  [当前]~]~%"
                        (getf buffer :name)
                        (getf buffer :path)
                        (getf buffer :modified)
                        (getf buffer :current))))))))

(defun %editor-read-text (designator &optional session)
  (if (not (chat:editor-bridge-active-p))
      (error "当前窗口没有提供编辑器桥，读不到未保存的缓冲区。")
      (let ((buffer (chat:editor-buffer designator session)))
        (unless buffer
          (error "没有打开的缓冲区叫 ~s（可用 editor-buffers 列出）。" designator))
        (getf buffer :text))))

(defun %editor-arg (args key)
  "Read KEY from the tool's JSON arguments, answering \"\" when it is absent."
  (multiple-value-bind (value present)
      (eikonal.harness.util.json:json-object-field args key)
    (if present value "")))

(defun %editor-tool (name description parameters execute)
  "One editor tool definition over the shared one-string output contract."
  (eikonal.harness.core.tools:define-tool
   (list :name name
         :description description
         :parameters parameters
         :output (list :schema (%editor-tool-output)
                       :render #'%editor-tool-render)
         :execute execute)))

;;; ---------------------------------------------------------------------------
;;; 平台查询 → 文本
;;; ---------------------------------------------------------------------------
;;;
;;; 桥梁只提供一个 QUERY 函数（见 CHAT:EDITOR-QUERY）；这里把 op 映射成工具，
;;; 每个工具自己把 plist 渲染成一行/一段文本。查询本身不写缓冲区。

(defun %platform-arg-value (args key)
  "JSON 参数 KEY 的值与是否出现。"
  (multiple-value-bind (value present)
      (eikonal.harness.util.json:json-object-field args key)
    (values (if present value nil) present)))

(defun %platform-query (op args exec)
  (chat:editor-query op args (%editor-session exec)))

(defun %platform-command-line (row)
  (format nil "~a~@[  ~a~]~@[  [~{~a~^, ~}]~]~@[  (~a~@[:~a~])~]"
          (or (getf row :name) "?")
          (getf row :display)
          (getf row :keys)
          (let ((source (getf row :source)))
            (and source (ignore-errors (file-namestring source))))
          (getf row :line)))

(defun %platform-command-text (row)
  (if (null row)
      "没有这条用户命令。"
      (with-output-to-string (out)
        (format out "~a~@[ — ~a~]~%"
                (getf row :name) (getf row :display))
        (format out "  按键：~{~a~^, ~}~%" (or (getf row :keys) '("（无绑定）")))
        (format out "  来源：~a~@[:~a~]~%"
                (or (getf row :source) "（未知）") (getf row :line))
        (format out "  可见性：~a~%" (getf row :visibility))
        (when (getf row :doc)
          (format out "  文档：~a~%" (getf row :doc))))))

(defun %platform-modes-text (rows)
  (if (null rows)
      "没有已注册的模式。"
      (with-output-to-string (out)
        (dolist (row rows)
          (format out "~a~@[ — ~a~]~%"
                  (getf row :name)
                  (let ((doc (getf row :doc)))
                    (and doc (subseq doc 0 (min (length doc) 100)))))))))

(defun %platform-buffer-text (row)
  (if (null row)
      "没有当前缓冲区。"
      (format nil "~a~@[  (~a)~]~:[~;  [未保存]~]~%  模式：~a~@[ + ~{~a~^, ~}~]~@[~%  格式：~a~]"
              (or (getf row :name) "?")
              (getf row :path)
              (getf row :modified)
              (or (getf row :major-mode) "（无）")
              (getf row :minor-modes)
              (getf row :format))))

(defun %platform-selection-text (row)
  (if (null row)
      "没有可用的编辑上下文。"
      (format nil "缓冲区：~a~%光标：(~a, ~a)~@[~%选区：~s~]~@[~%mark：~a~]"
              (or (getf row :buffer) "?")
              (or (first (getf row :point)) "?")
              (or (second (getf row :point)) "?")
              (getf row :selection)
              (getf row :mark))))

(defun %platform-node-text (row)
  (if (null row)
      "光标不在任何节点上（或没有 surface 会话）。"
      (format nil "节点 #~a  offset ~a~%  kind：~a~%  type：~a~@[~%  文本：~a~]~@[~%  公式路径：~s~]"
              (getf row :index) (getf row :offset)
              (getf row :kind) (getf row :type)
              (getf row :text) (getf row :formula-path))))

(defun %platform-document-text (row)
  (if (null row)
      "没有可摘要的文档。"
      (with-output-to-string (out)
        (format out "节点 ~a，对象 ~a~@[，已截断~]~%"
                (getf row :nodes) (getf row :objects) (getf row :truncated))
        (format out "按 kind：~{~a~^, ~}~%"
                (mapcar (lambda (pair) (format nil "~a=~a" (car pair) (cdr pair)))
                        (getf row :kinds)))
        (format out "未保存：~a~%" (getf row :modified))
        (when (getf row :full)
          (dolist (node (getf row :node-list))
            (format out "  #~a ~a~@[ (~a)~]~@[ — ~a~]~%"
                    (getf node :index) (getf node :kind) (getf node :type)
                    (getf node :text)))))))

(defun %editor-command-gate (exec next)
  "tools/pre-execute listener: ask before destructive editor/runtime actions.

editor-call-command 按命令元数据决定；lisp-eval / lisp-load-system 一律问；
其余交给下一个 listener。

**按会话找窗口**：多窗口时 *EDITOR-BRIDGE* 只是「最后一个」，不问会话会读到别的窗口的
命令策略。**元数据读不到时问、不放行**：唯一带 :ask 的命令（revert-buffer）会丢未保存
改动，瞬时的查询失败不该被当成「不需要确认」。
"
  (let ((tool (or (getf exec :name) "")))
    (cond
      ((string= tool "editor-call-command")
       (let* ((arguments (getf exec :arguments))
              (name (ignore-errors
                      (nth-value 0 (eikonal.harness.util.json:json-object-field
                                    arguments "name"))))
              (row (and name
                        (ignore-errors
                          (chat:editor-query :command (list :name name)
                                             (%editor-session exec))))))
         (cond
           ((and row (eq (getf row :approval) :ask))
            (list :kind :ask
                  :reason (format nil "命令 ~a 会丢弃未保存改动，执行吗？" name)))
           (row (funcall next))
           (t
            (list :kind :ask
                  :reason (format nil "读不到命令 ~a 的执行策略，确认执行吗？" name))))))
      ((member tool '("lisp-compile" "lisp-eval" "lisp-load-system" "lisp-load-file")
               :test #'string=)
       (list :kind :ask
             :reason (format nil "~a 会在宿主 image 里执行代码，继续吗？" tool)))
      (t (funcall next)))))

(defun %runtime-describe-text (row)
  (if (null row)
      "没有找到这个符号。"
      (with-output-to-string (out)
        (format out "~a  [~a]  包：~a~%" (getf row :name) (getf row :kind)
                (getf row :package))
        (when (getf row :arglist) (format out "  arglist：~a~%" (getf row :arglist)))
        (when (getf row :value) (format out "  值：~a~%" (getf row :value)))
        (when (getf row :source)
          (format out "  定义：~a~@[:~a~]~%" (getf (getf row :source) :path)
                  (getf (getf row :source) :line)))
        (when (getf row :documentation)
          (format out "  文档：~a~%" (getf row :documentation))))))

(defun %runtime-callers-text (row)
  (if (null row)
      "没有调用方信息（不是函数，或没有调试信息）。"
      (with-output-to-string (out)
        (format out "~a：~a 个调用方~@[（只列前 50）~]~%"
                (getf row :name) (getf row :count) (getf row :truncated))
        (dolist (caller (getf row :callers))
          (format out "  ~a~@[  ~a~@[:~a~]~]~%"
                  (or (getf caller :name) "?")
                  (getf caller :path) (getf caller :line))))))

(defun %runtime-macroexpand-text (row)
  (if (null row)
      "读不出这个形式，或运行时不可用。"
      (format nil "~a~%→ ~a~%" (getf row :form) (getf row :expanded))))

(defun %runtime-class-text (row)
  (if (null row)
      "没有这个类。"
      (format nil "~a~%  父类：~{~a~^, ~}~%  槽：~{~a~^, ~}~@[~%  文档：~a~]"
              (getf row :name) (or (getf row :superclasses) '("无"))
              (or (getf row :slots) '("无")) (getf row :documentation))))

(defun %runtime-system-text (row)
  (if (null row)
      "运行时信息不可用。"
      (format nil "~a ~a~%  包：~a~%  已加载系统：~{~a~^, ~}"
              (getf row :implementation) (getf row :version)
              (getf row :packages) (getf row :systems))))

(defun register-editor-tools (ctx)
  "Register the editor tools on CTX, answering the definitions.

No bridge (a headless run, or a backend booted before the window exists) registers
nothing: the model then simply has no editor tools, which is honest.  A bridge
added later is not picked up until the tree is torn down and booted again; the
editor installs it before any chat turn starts in practice.
"
  (when (chat:editor-bridge-active-p)
    (let ((registry (cordis:context-get
                     ctx eikonal.harness.core.tools:+tool-runtime-service-name+
                     :strict nil)))
      (when registry
        (list
         (%editor-tool
          "editor-buffers"
          "List the editor's open buffers (name, path, unsaved state, current)."
          (list "filter"
                (list "type" "string"
                      "description" "Optional name/path substring filter."))
          (lambda (args exec)
            (list "text" (%editor-buffers-text
                          (%editor-arg args "filter")
                          (%editor-session exec)))))
         (%editor-tool
          "editor-read"
          (format nil "Read an open editor buffer by name or file path, ~
including unsaved edits. Object-bearing buffers are returned as their .eik ~
document form.")
          (list "buffer"
                (list "type" "string" "required" t
                      "description" "Buffer name or file path."))
          (lambda (args exec)
            (list "text" (%editor-read-text
                          (%editor-arg args "buffer")
                          (%editor-session exec)))))
         (%editor-tool
          "editor-write"
          (format nil "Replace the first occurrence of OLD with NEW in an open ~
buffer. Unsaved edits are kept; the change goes through the editor's undo group. ~
In a buffer with objects (formulas, rich text, images), OLD must lie entirely in ~
character items on one line; objects are never rewritten.")
          (list "buffer"
                (list "type" "string" "required" t
                      "description" "Buffer name or file path.")
                "old" (list "type" "string" "required" t
                            "description" "Exact text to replace.")
                "new" (list "type" "string" "required" t
                            "description" "Replacement text."))
          (lambda (args exec)
            (list "text"
                  (chat:editor-replace-text
                   (%editor-arg args "buffer")
                   (%editor-arg args "old")
                   (%editor-arg args "new")
                   (%editor-session exec)))))
         (%editor-tool
          "editor-commands"
          "List the editor's user commands (name, display name, keys, source)."
          (list "filter"
                (list "type" "string"
                      "description" "Optional name/display substring filter."))
          (lambda (args exec)
            (let ((rows (%platform-query :commands
                                         (list :filter (%editor-arg args "filter"))
                                         exec)))
              (list "text"
                    (if rows
                        (with-output-to-string (out)
                          (dolist (row rows)
                            (format out "~a~%" (%platform-command-line row))))
                        "没有匹配的用户命令。")))))
         (%editor-tool
          "editor-command"
          "Describe one user command: display name, keys, source, documentation."
          (list "name"
                (list "type" "string" "required" t
                      "description" "Command name as used by M-x."))
          (lambda (args exec)
            (list "text"
                  (%platform-command-text
                   (%platform-query :command
                                    (list :name (%editor-arg args "name"))
                                    exec)))))
         (%editor-tool
          "editor-where-is"
          "Reverse key lookup: a key sequence (e.g. C-x C-f) to its command."
          (list "sequence"
                (list "type" "string" "required" t
                      "description" "Key sequence, space separated."))
          (lambda (args exec)
            (let ((row (%platform-query :where-is
                                        (list :sequence (%editor-arg args "sequence"))
                                        exec)))
              (list "text"
                    (if row
                        (format nil "~a → ~a~@[  (~a)~]"
                                (getf row :sequence) (getf row :command)
                                (getf row :display))
                        "没有绑定到这个按键序列的命令。")))))
         (%editor-tool
          "editor-modes"
          "List every registered major/minor mode with its documentation."
          eikonal.harness.util.json:+empty-object+
          (lambda (args exec)
            (declare (ignore args))
            (list "text" (%platform-modes-text (%platform-query :modes '() exec)))))
         (%editor-tool
          "editor-mode"
          "Show the current buffer's major and minor modes."
          eikonal.harness.util.json:+empty-object+
          (lambda (args exec)
            (declare (ignore args))
            (list "text" (%platform-buffer-text (%platform-query :buffer '() exec)))))
         (%editor-tool
          "editor-selection"
          "Show the cursor, selection range and mark as (index . offset) pairs."
          eikonal.harness.util.json:+empty-object+
          (lambda (args exec)
            (declare (ignore args))
            (list "text" (%platform-selection-text (%platform-query :selection '() exec)))))
         (%editor-tool
          "editor-node-at-point"
          "Show the document node under the cursor (kind, type, text, formula path)."
          eikonal.harness.util.json:+empty-object+
          (lambda (args exec)
            (declare (ignore args))
            (list "text" (%platform-node-text (%platform-query :node-at-point '() exec)))))
         (%editor-tool
          "editor-page"
          (format nil "Render one page of a PDF to a PNG and return its path. ~
Call read_image on that path to see the page (read_image does the image ~
capability check and downscaling).")
          (list "pdf"
                (list "type" "string" "required" t
                      "description" "Path to the PDF file.")
                "page"
                (list "type" "integer"
                      "description" "Page number, 1-based (default 1).")
                "dpi"
                (list "type" "integer"
                      "description" "Render resolution (default 96)."))
          (lambda (args exec)
            (multiple-value-bind (page present) (%platform-arg-value args "page")
              (multiple-value-bind (dpi dpi-present) (%platform-arg-value args "dpi")
                (declare (ignore present dpi-present))
                (let ((row (%platform-query
                            :page
                            (list :pdf (%editor-arg args "pdf")
                                  :page page
                                  :dpi dpi)
                            exec)))
                  (list "text"
                        (format nil "已渲染第 ~a 页（~a DPI）：~a~%用 read_image 打开这个路径。"
                                (getf row :page) (getf row :dpi) (getf row :path))))))))
         (%editor-tool
          "editor-undo"
          "Undo one step in the current editor buffer (same as the undo command)."
          eikonal.harness.util.json:+empty-object+
          (lambda (args exec)
            (declare (ignore args))
            (let ((row (%platform-query :call-command
                                        (list :name "undo" :args '()) exec)))
              (list "text" (format nil "已撤销：~a" (getf row :command))))))
         (%editor-tool
          "editor-redo"
          "Redo one step in the current editor buffer (same as the redo command)."
          eikonal.harness.util.json:+empty-object+
          (lambda (args exec)
            (declare (ignore args))
            (let ((row (%platform-query :call-command
                                        (list :name "redo" :args '()) exec)))
              (list "text" (format nil "已重做：~a" (getf row :command))))))
         (%editor-tool
          "lisp-describe"
          "Describe a host symbol: kind, package, value, documentation, arglist, source."
          (list "name"
                (list "type" "string" "required" t
                      "description" "Symbol name, possibly package-qualified."))
          (lambda (args exec)
            (list "text"
                  (%runtime-describe-text
                   (%platform-query :lisp-describe
                                    (list :name (%editor-arg args "name"))
                                    exec)))))
         (%editor-tool
          "lisp-arglist"
          "Show the lambda list of a host function or macro."
          (list "name"
                (list "type" "string" "required" t
                      "description" "Function or macro name."))
          (lambda (args exec)
            (let ((row (%platform-query :lisp-arglist
                                        (list :name (%editor-arg args "name"))
                                        exec)))
              (list "text" (if row (getf row :arglist) "拿不到 arglist。")))))
         (%editor-tool
          "lisp-callers"
          "List callers of a host function (best effort, from SBCL xref)."
          (list "name"
                (list "type" "string" "required" t
                      "description" "Function name."))
          (lambda (args exec)
            (list "text"
                  (%runtime-callers-text
                   (%platform-query :lisp-callers
                                    (list :name (%editor-arg args "name"))
                                    exec)))))
         (%editor-tool
          "lisp-macroexpand"
          "Macroexpand a form given as a string (default: full expansion)."
          (list "form"
                (list "type" "string" "required" t
                      "description" "Lisp form to expand, e.g. (when x 1).")
                "all"
                (list "type" "boolean"
                      "description" "Full expansion (default true); false = macroexpand-1."))
          (lambda (args exec)
            (multiple-value-bind (all present) (%platform-arg-value args "all")
              (list "text"
                    (%runtime-macroexpand-text
                     (%platform-query :lisp-macroexpand
                                      (list :form (%editor-arg args "form")
                                            :all (if present (not (null all)) t))
                                      exec))))))
         (%editor-tool
          "lisp-class"
          "Show a class: superclasses, slots and documentation."
          (list "name"
                (list "type" "string" "required" t
                      "description" "Class name."))
          (lambda (args exec)
            (list "text"
                  (%runtime-class-text
                   (%platform-query :lisp-class
                                    (list :name (%editor-arg args "name"))
                                    exec)))))
         (%editor-tool
          "lisp-system"
          "Show the host Lisp implementation, features, loaded systems and package count."
          eikonal.harness.util.json:+empty-object+
          (lambda (args exec)
            (declare (ignore args))
            (list "text"
                  (%runtime-system-text
                   (%platform-query :lisp-system '() exec)))))
         (%editor-tool
          "lisp-build"
          (format nil "Compile an eikonal system in a one-shot SBCL subprocess (cold ~
build); never compiles in this image. Load it afterwards with lisp-load-system ~
if the build succeeded. Only eikonal* systems are allowed.")
          (list "system"
                (list "type" "string"
                      "description" "ASDF system name (default eikonal.editor).")
                "force"
                (list "type" "boolean"
                      "description" "Force recompilation (default false)."))
          (lambda (args exec)
            (multiple-value-bind (force present) (%platform-arg-value args "force")
              (let* ((system (%editor-arg args "system"))
                     (system (if (plusp (length system)) system "eikonal.editor"))
                     (row (%platform-query :lisp-build
                                           (list :system system
                                                 :force (and present (not (null force))))
                                           exec)))
                (list "text"
                      (format nil "~a：~:[失败~;成功~]（exit ~a）~%~a"
                              (getf row :system) (getf row :ok) (getf row :exit)
                              (getf row :output)))))))
         (%editor-tool
          "lisp-compile"
          "Compile one definition (DEFUN/DEFMETHOD/DEFMACRO/DEFGENERIC) in this image. ~
Only enabled when the deployment sets EIKONAL_AGENT_RUNTIME_WRITE."
          (list "form"
                (list "type" "string" "required" t
                      "description" "Definition form, e.g. (defun f (x) (* x 2))."))
          (lambda (args exec)
            (let ((row (%platform-query :lisp-compile
                                        (list :form (%editor-arg args "form"))
                                        exec)))
              (list "text" (format nil "~a~%→ ~a" (getf row :form) (getf row :value))))))
         (%editor-tool
          "lisp-eval"
          "Evaluate one form in this image (approval required; deployment gate ~
EIKONAL_AGENT_RUNTIME_WRITE)."
          (list "form"
                (list "type" "string" "required" t
                      "description" "Form to evaluate."))
          (lambda (args exec)
            (let ((row (%platform-query :lisp-eval
                                        (list :form (%editor-arg args "form"))
                                        exec)))
              (list "text" (format nil "~a~%→ ~a" (getf row :form) (getf row :value))))))
         (%editor-tool
          "lisp-load-system"
          "Load an ASDF system into this image (approval required; deployment gate)."
          (list "system"
                (list "type" "string" "required" t
                      "description" "ASDF system name."))
          (lambda (args exec)
            (let ((row (%platform-query :lisp-load-system
                                        (list :system (%editor-arg args "system"))
                                        exec)))
              (list "text" (format nil "已加载 ~a~@[ (~a)~]"
                                   (getf row :system) (getf row :version))))))
         (%editor-tool
          "lisp-load-file"
          (format nil "Load one eikonal source file into this image (approval required; ~
deployment gate). Only .lisp files inside the eikonal checkout, and only when every ~
top-level form is a definition (defun/defmethod/defmacro/defgeneric/defparameter/~
defvar/defconstant/in-package/declaim). Files that touch classes, command tables or ~
eval-when are refused: those need a restart.")
          (list "file"
                (list "type" "string" "required" t
                      "description" "Path to the .lisp file."))
          (lambda (args exec)
            (let ((row (%platform-query :lisp-load-file
                                        (list :file (%editor-arg args "file"))
                                        exec)))
              (list "text"
                    (format nil "已装载 ~a：~a 条顶层形式~@[，定义 ~{~a~^, ~}~]，现在第 ~a 代"
                            (getf row :file) (getf row :forms)
                            (getf row :definitions) (getf row :generation))))))
         (%editor-tool
          "lisp-generation"
          "Show which image generation this process is on. 0 means the image matches the ~
source tree; every lisp-compile / lisp-load-file / lisp-load-system bumps it. Code loaded ~
into this image never survives a restart."
          eikonal.harness.util.json:+empty-object+
          (lambda (args exec)
            (declare (ignore args))
            (let ((row (%platform-query :lisp-generation '() exec)))
              (list "text"
                    (format nil "第 ~a 代~:[（装过东西；重启回到源码那一代）~;（冷启动，和源码一致）~]~@[~%~{  ~a ~a~}~]"
                            (getf row :generation)
                            (getf row :cold-p)
                            (loop for load in (getf row :loads)
                                  append (list (getf load :kind) (getf load :name))))))))
         (%editor-tool
          "editor-call-command"
          (format nil "Run one whitelisted editor command by name (same path as M-x). ~
Pass the single required argument as a string when the command needs one. ~
Only the 15 commands listed in the platform contract are callable; others are ~
refused.")
          (list "name"
                (list "type" "string" "required" t
                      "description" "User command name as used by M-x.")
                "argument"
                (list "type" "string"
                      "description" "Optional single required argument."))
          (lambda (args exec)
            (let ((argument (%editor-arg args "argument")))
              (let ((row (%platform-query
                          :call-command
                          (list :name (%editor-arg args "name")
                                :args (if (plusp (length argument))
                                          (list argument)
                                          '()))
                          exec)))
                (list "text"
                      (format nil "已执行 ~a。~@[~%这个命令进入撤销组：可 editor-undo。~]"
                              (getf row :command)
                              (getf row :undo-group)))))))
         (%editor-tool
          "editor-document"
          "Summarize the current document: node kind counts, objects, dirty state. ~
FULL also lists nodes (up to LIMIT)."
          (list "full"
                (list "type" "boolean"
                      "description" "Also list each node (default false).")
                "limit"
                (list "type" "integer"
                      "description" "Maximum nodes to list when full (default 200)."))
          (lambda (args exec)
            (multiple-value-bind (full present) (%platform-arg-value args "full")
              (multiple-value-bind (limit limit-p) (%platform-arg-value args "limit")
                (declare (ignore limit-p))
                (list "text"
                      (%platform-document-text
                       (%platform-query :document
                                        (list :full (and present (not (null full)))
                                              :limit limit)
                                        exec))))))))))))

(defun %install-editor-tools (ctx)
  "Register the editor tools, containing a failure so it cannot take the tree down."
  (handler-case
      (progn
        (dolist (definition (register-editor-tools ctx))
          (eikonal.harness.core.tools:tool-runtime-register
           (cordis:context-get ctx eikonal.harness.core.tools:+tool-runtime-service-name+)
           ctx definition))
        (when (chat:editor-bridge-active-p)
          (cordis:context-on ctx 'tools/pre-execute #'%editor-command-gate :prepend t)))
    (error (condition)
      (warn "编辑器工具没注册上（聊天照常）：~a" condition)))
  t)

(defun ensure-harness-deployment (backend session &key (hold t))
  "确保 BACKEND 有驱动 SESSION 工作目录的那棵树，返回它的 deployment plist。

HOLD 为真（默认）时这次取用算一个「正在打开」的引用：调用方用完必须
RELEASE-DSH-DEPLOYMENT，回收线程见到引用就不拆（见 RECLAIM-IDLE 的 :OPENING 判据）。
只有审计那种「拿到 ctx 只注册一个 adapter、不建 agent」的调用才传 NIL。

deployment 是 `(:ctx ... :config ... :path ... :profile ... [:answerer ...]
[:approval ...]
[:surface ...] [:workflow-tool ...] [:editor-tools ...])`：
根上下文、解好的配置、装树时写下的那个临时文件、装的是哪一档，以及**问题 answerer 的
disposer**（standard 档才有，见上一节）、**eikonal 界面上下文的 disposer**（同上）、
**workflow 工具的 disposer** 与编辑器桥工具的 disposer。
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
                                  :config-overrides (harness.chat.backend.config-overrides backend))))
                   (config (if (eq profile :standard)
                               (install-delegation-rows config)
                               config)))
              (multiple-value-bind (ctx path) (harness.driver.boot-tree profile config)
                (let ((deployment
                        (list :ctx ctx :config config :path path :profile profile
                              :last-used (get-universal-time)
                              :opening (if hold 1 0)
                              :answerer (register-user-question-answerer backend ctx)
                              :approval (register-approval-answerer backend ctx)
                              :surface (register-eikonal-surface ctx)
                              :workflow-tool (%install-workflow-tool ctx)
                              :editor-tools (%install-editor-tools ctx))))
                  (setf (gethash workspace deployments) deployment)
                  deployment))))))))

(defun release-harness-deployment (backend deployment)
  "放掉 ENSURE-DSH-DEPLOYMENT 拿的那一个 :OPENING 引用；幂等，deployment 已拆也安全。"
  (when deployment
    (bt:with-lock-held ((harness.chat.backend.deployment-lock backend))
      (let ((opening (getf deployment :opening 0)))
        (when (plusp opening)
          (decf (getf deployment :opening))))))
  deployment)

(defun harness.chat.backend.context (backend session)
  "BACKEND 为 SESSION 的工作目录装好的那棵树的根上下文（没有就先装）。

审计用它把脚本化的 adapter 注册进那棵树 —— 那是 harness 自己的测试接缝
（LLM-REGISTER-ADAPTER），没有它就得真的连模型。这里**不占 :OPENING 引用**：拿到的 ctx
是给审计注册 adapter 的，没有对应的 agent 生命周期可挂；生产路径不要用它取 ctx。"
  (getf (ensure-harness-deployment backend session :hold nil) :ctx))

(defun persisted-profile-p (profile)
  "这一档的树挂没挂会话持久化。

minimal 档**不挂** `session-persistence-jsonl`（见 harness 的 minimal-driver/src/tree.lisp：
`sessions` 是它明确跳过的行之一），所以那一档没有可续的会话日志；standard 档挂了。"
  (eq profile :standard))

(defun try-resume-agent (backend session ctx config id)
  "试着按 ID 续上 SESSION 的那条模型会话；读不回来就 NIL。

成功时交回 (VALUES AGENT ID DISPOSE)（DISPOSE 关掉这条会话的写句柄，见
CHAT-BACKEND-CLOSE）。只有 standard 档有持久化。失败的原因不止一种（日志不存在、格式
不认、同一 id 正被另一个 writer 占着），一律按「新会话」处理，并在 standard 档落一条
`:error` 说明：否则面板里明明还是旧对话，模型却从零开始，用户看不出来。"
  (when (and id (persisted-profile-p (harness.chat.backend.profile backend)))
    (handler-case
        (eikonal.harness.boot.turn:resume-agent ctx config id)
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
  (let* ((service
           (ignore-errors
             (cordis:context-get
              ctx
              eikonal.harness.interaction.permission-presets:+permission-presets-service-name+)))
         (harness-session
           (and agent (ignore-errors
                        (eikonal.harness.core.agent:agent-session agent))))
         (configured (getf config :permission-mode))
         (name (typecase configured
                 (keyword (string-downcase (symbol-name configured)))
                 (string (string-downcase configured))
                 (t nil)))
         (current (and service harness-session
                       (ignore-errors
                         (eikonal.harness.interaction.permission-presets:permission-preset-service-current
                          service harness-session)))))
    (when (and service harness-session name (not (equal current name)))
      (ignore-errors
        (eikonal.harness.interaction.permission-presets:permission-preset-service-set
         service harness-session name)))))

(defmethod chat:chat-backend-open ((backend harness.chat.backend) session)
  "为 SESSION 建一个 harness 的 agent；有持久身份就读回同一条模型会话。

一次对话一个 agent。第一次开：新 id，记进 SESSION 的 `BACKEND-SESSION`（落盘）；
之后再开（同一进程里关过、或编辑器重启）：先按那个 id 续，续不上才新建并换 id。
standard 档的树才有持久化；minimal 档每次都是新会话（见 PERSISTED-PROFILE-P）。
两条路都记下 harness 交回的拆解函数（第三个值），关会话时用它真正把 agent 拆掉。"
  (let* ((deployment (ensure-harness-deployment backend session))
         (ctx (getf deployment :ctx))
         (config (getf deployment :config)))
    (unwind-protect
         (progn
           (multiple-value-bind (agent id dispose)
               (try-resume-agent backend session ctx config
                                 (chat:chat-session-backend-session session))
             (unless agent
               ;; CREATE-AGENT 只从 ctx 里取 agent-loop 服务，standard 树挂的正是同一个
               ;; 服务 —— 两档共用（见文件头）。它回的第二个值就是
               ;; 这条会话的持久身份，第三个值用来关掉它。
               (multiple-value-setq (agent id dispose)
                 (eikonal.harness.boot.turn:create-agent
                  ctx config (getf config :workspace)))
               (setf (chat:chat-session-backend-session session) id))
             ;; 旧会话可能带着按上一份配置种下的 `sandbox/mode' 覆盖（跨重启保留）；
             ;; 打开时按这次部署的配置把它对齐，顶栏显示的也就是真正生效的那一档。
             (reconcile-session-permission ctx config agent)
             (backend-set-agent backend session agent dispose))
           session)
      ;; agent 已经记进 AGENTS 表（或者这次打开失败）：无论哪条路，「正在打开」这个短
      ;; 引用都要放掉，否则回收线程会永远以为这棵树有人在用。之后这棵树由 AGENTS 表
      ;; 本身证明「还在用」（见 WORKSPACE-HAS-AGENT-P）。
      (release-harness-deployment backend deployment))))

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
    (when (and agent (not (eikonal.harness.core.agent:agent-when-idle agent)))
      (backend-note-interrupt backend session)
      (eikonal.harness.core.agent:agent-cancel agent (list :kind :user))
      t)))

;;; ---------------------------------------------------------------------------
;;; 实时把思考过程交出来（ON-MESSAGE）
;;; ---------------------------------------------------------------------------
;;;
;;; 面板原来要等整个回合跑完才看得到东西 —— RUN-TURN 是同步的，返回时回合已经结束。
;;; 可**事件本来就是边跑边记的**：harness 把 step/assistant/tool 实时追加进会话，只是没人去
;;; 读（实测：卡住的那一趟里三条 tool/call 的时间戳是 14:40:27/29/32，面板却一片空白）。
;;;
;;; 所以这里在跑回合的同时另起一个线程，每隔 +TURN-POLL-INTERVAL+ 把「这一轮新长出来的
;;; 行」读出来交给 ON-MESSAGE；面板因此能边跑边画思考、工具调用与工具结果。回合结束时
;;; 再收一次尾，把轮询没来得及交出去的那些**当返回值**交回（见 CHAT-BACKEND-SEND 的约定：
;;; 交出去的不能再返回，否则会记两遍）。

(defparameter +turn-poll-interval+ 0.3
  "实时投影的间隔（秒）。0.3 够跟上模型与工具，也不会让读会话这件事变成负担。")

(defun turn-rows-now (agent since-seq)
  "此刻 AGENT 那本会话里、事件序号 SINCE-SEQ 之后的行（回合没跑完也读得到）。

SINCE-SEQ 是**事件序号**，不是派生消息下标：compaction 在回合中途改写 surface 时，
消息下标会整体漂移，事件序号不会（见 TURN-TRANSCRIPT 的 :SINCE-SEQ）。"
  (eikonal.harness.boot.turn:turn-transcript
   (eikonal.harness.core.agent:agent-session agent) since-seq :since-seq t))

(defun emit-turn-rows (rows emitted session on-message last-tool-name)
  "把 ROWS 里第 EMITTED 条之后的交给 ON-MESSAGE。

LAST-TOOL-NAME 是**上一拍**最后一条工具调用的名字：工具调用与结果通常不在同一拍里
（调用先出，工具跑几秒才出结果），如果每拍都从 NIL 开始，结果行就借不到名字，面板只能
显示通用的「工具结果」/图标。返回 (VALUES 新的 EMITTED 交给它的那些消息 新的工具名)。

消息按发出的顺序，而且**创建它们的正是这里** —— 调用方拿这份就能在回合收尾、耗时算
得出来之后按同一顺序补上每条的 CHAT-MESSAGE-DURATION（见 TURN-ROW-DURATIONS）。

有行被交出去就说明**某一步已经落盘**（思考连同正文/工具调用一起）：模型正在生成的那段
思考已经有了正式那条消息，实时框清掉（见 WATCH-LIVE-REASONING）。"
  (let ((messages '()))
    (loop for row in (nthcdr emitted rows)
          ;; 工具结果那行要借**上一条工具调用**的名字（面板照它挑图标/标题）；harness 的
          ;; tool/result 行自己不带名字（见 deployment.lisp 的 TURN-TRANSCRIPT）。
          for tool-name = (case (getf row :kind)
                            (:tool-call (setf last-tool-name (getf row :name)))
                            (:tool-result last-tool-name)
                            (t nil))
          for message = (transcript-row-message row :tool-name tool-name)
          do (push message messages)
             (funcall on-message message))
    (when (> (length rows) emitted)
      (chat:chat-session-clear-live-reasoning session)
      (chat:chat-session-clear-live-answer session))
    (values (length rows) (nreverse messages) last-tool-name)))

(defun event-usage-sample (event)
  "一条事件里报的用量样本；没有就 NIL。

口径与 harness token-meter 的 `%USAGE-OF' 一致：`assistant/message' 自己带 `:usage' 就用它，
否则（message 或 attempt）取 `:stream' 里最后一个 `:usage' 分片。"
  (let ((type (eikonal.harness.core.session:event-type event))
        (data (eikonal.harness.core.session:event-data event)))
    (cond
      ((and (eq type :assistant/message) (member :usage data))
       (getf data :usage))
      ((or (eq type :assistant/message) (eq type :assistant/attempt))
       (let ((chunk (eikonal.harness.llm.llm:last-assistant-stream-chunk
                     (getf data :stream) :usage)))
         (when chunk (getf chunk :usage))))
      (t nil))))

(defun usage-prompt-tokens (sample)
  "一条用量样本的 prompt 侧 token（输入 + 缓存读 + 缓存写），都没有就给 NIL。"
  (let ((input (getf sample :input-tokens))
        (output (getf sample :output-tokens))
        (total (getf sample :total-tokens)))
    (if (and total output (>= total output))
        (- total output)
        (and input
             (+ input
                (or (getf sample :cache-read-tokens) 0)
                (or (getf sample :cache-write-tokens) 0))))))

(defun turn-last-prompt-tokens (turn-events)
  "这一回合**最后一次请求**的 prompt 侧 token（面板「上下文」那个百分比的分子）。

**不能用 DERIVE-TURN-TOKEN-USAGE 的合计**：它把这一回合每个 attempt 的 prompt 都加起来
（多步回合每一步都把整段对话重发一遍），拿它去比模型窗口会超过 100%。harness web 的
`contextPressure' 用的是**最新一次请求**的样本（`pressureTokens'，再按 surface 增量
投影），这里取的就是那条样本；surface 增量不补（那要多记一层投影，回合收尾时它很小）。"
  (let ((sample nil))
    ;; 事件是**向量**（SESSION-EVENTS 给的就是），别用 DOLIST。
    (map nil (lambda (event)
               (let ((usage (event-usage-sample event)))
                 (when usage (setf sample usage))))
         turn-events)
    (and sample (usage-prompt-tokens sample))))

(defun note-turn-usage (session harness.session mark)
  "把这一回合的 token 用量记到聊天 SESSION 上（算不出来就记 NIL）。

harness 的 token-meter 拿**这一回合自己的事件**（`turn/start' 到 `turn/end'）折算精确用量；
MARK 是回合开始前的事件条数，于是 `(subseq 事件 MARK)' 大体就是这一回合那些。**但要从
其中的 `turn/start' 起算**：那一段的开头还夹着回合之外的事件（实测有
`agent/inbox/spliced'），token-meter 见到「回合开始之前就有事件」会直接判不成立、整笔账
不给。

模型没报用量、事件不完整、或者这棵树根本没被告知用量时 `DERIVE-TURN-TOKEN-USAGE' 一律
给 NIL —— 面板那行状态于是只写时间，不假装知道。

「上下文」那一项另算分子：**最后一次请求**的 prompt 侧 token（见
TURN-LAST-PROMPT-TOKENS），不是上面那个整回合的合计 —— 合计把多步回合每一步重发的整段
对话都加了一遍，拿去比模型窗口会超过 100%。窗口取**整个会话**最后一条
`:request/context' 的 `:context-window'（不是只在本回合里找，见下面的注释）；两样都在
才记 `(:USED … :WINDOW …)'。"
  (ignore-errors
    ;; SESSION-EVENTS 的第二个参数就是 FROM：直接要 MARK 之后那一截，不要先复制整份
    ;; 事件向量再 SUBSEQ（长会话里每回合都要算一次，省下的是 O(全部事件)）。
    (let* ((events (eikonal.harness.core.session:session-events harness.session mark))
           (start (position :turn/start events
                            :key #'eikonal.harness.core.session:event-type))
           (turn-events (and start (subseq events start)))
           (usage (and turn-events
                       (eikonal.harness.llm.token-meter:derive-turn-token-usage turn-events)))
           (steps (and turn-events
                       (count :step/start turn-events
                              :key #'eikonal.harness.core.session:event-type)))
           (end (and turn-events
                     (find :turn/end turn-events :from-end t
                           :key #'eikonal.harness.core.session:event-type)))
           (end-time (and end (eikonal.harness.core.session:event-time end)))
           ;; 窗口要在**整个会话**里找，不能只在本回合的事件里找：harness 只在上下文
           ;; **变了**的时候才发 `:request/context'，一次会话通常只有开头那一条（实测
           ;; 2026-10-19 的 session v4 日志：`(seq 11)' 那条落在第一回合的 turn/start
           ;; 之后，第二回合的 turn/start 到 turn/end 之间一条都没有）。只在本回合里找
           ;; 的话，「上下文」只在每个会话的第一回合显示一次，之后那项就没了 ——
           ;; 用户 2026-10-19 报的「现在没有显示上下文了」就是这个。
           (context-event
             (find :request/context (eikonal.harness.core.session:session-events harness.session)
                   :from-end t :key #'eikonal.harness.core.session:event-type))
           (window (and context-event
                        (getf (eikonal.harness.core.session:event-data context-event) :context-window)))
           ;; 「上下文」的分子取**最后一次请求**，不是整回合的合计（见
           ;; TURN-LAST-PROMPT-TOKENS）：合计是多步回合每一步重发量的总和，会比模型窗口还大。
           (prompt-tokens (and usage turn-events (turn-last-prompt-tokens turn-events))))
      (setf (chat:chat-session-turn-usage session) usage
            (chat:chat-session-turn-steps session) steps
            (chat:chat-session-turn-ended-at session)
            (if end-time
                (+ 2208988800 (floor end-time 1000))
                (get-universal-time))
            (chat:chat-session-turn-context session)
            (and prompt-tokens window (list :used prompt-tokens :window window)))))
  session)

(defun turn-end-reason (session mark)
  "SESSION 从事件 MARK 起最后一次 :turn/end 的 :reason（一个 plist），没有就给 NIL。

`:kind` 是 `:completed` / `:aborted` / `:error` / `:max-tokens` …；`:error` 时 harness 还在这份
原因里折了出错事实（`(:error (:message … :code …))`，见它 core/agent-loop 的 `%TURN`），
面板要拿它说清是哪一种失败 —— 见 TURN-ERROR-TEXT。这一回合**没有** turn/end（比如打断落在
turn/start 之前）才给 NIL。"
  (let ((events (eikonal.harness.core.session:session-events session mark))
        (reason nil))
    (loop for event across events
          when (eq (eikonal.harness.core.session:event-type event) :turn/end)
            do (setf reason (getf (eikonal.harness.core.session:event-data event) :reason)))
    reason))

(defun turn-error-facts (reason)
  "REASON（TURN-END-REASON 的返回值）里 harness 记的出错事实，别的收尾给 NIL。

失败在 harness 那一侧被折成 `(:kind :error :error (:message … :code …))`：`:error` 那格就是要的
东西。正常收尾、打断、`max-tokens` 都没有它。"
  (and (eq (getf reason :kind) :error)
       (let ((failure (getf reason :error)))
         (and (consp failure) failure))))

(defun turn-error-text (reason)
  "把 harness 记的出错事实拼成一句「出错代码 X：message」，没有就给 NIL。

面板以前只印得出收尾原因的 `:kind`（永远是「error」），真实的那一格（`EMPTY_RESPONSE` /
`TRANSPORT` / `RATE_LIMIT` / `CONTEXT_WINDOW_EXCEEDED` …）就丢在这里 —— 用户看到的只剩
「报错」两个字，分不出是模型交了空回复、还是请求压根没发出去（见 CHAT 的 §8 2026-10-13）。"
  (let ((failure (turn-error-facts reason)))
    (when failure
      (format nil "出错代码 ~a~@[：~a~]"
              (or (getf failure :code) "?")
              (getf failure :message)))))

(defun unclosed-turn-stalled-tool (session mark)
  "从事件 MARK 起，按模型顺序**第一个没有对应 `:tool/result' 的 `:tool/call' 的 :name**。

一个回合没有 turn/end 时，说明里要点出还挂着哪个工具 —— 那正是「停了」的地方。harness 的调度器
保证结果按模型顺序**从头连续**落盘（见其 tool-calls 的 head-of-line 规则），所以第
（已答数 + 1）个调用就是第一个没答的。读不出来就 NIL。"
  (ignore-errors
   (let* ((events (eikonal.harness.core.session:session-events session))
          (names '())
          (results 0))
     (loop for index from mark below (length events)
           for event = (aref events index)
           do (case (eikonal.harness.core.session:event-type event)
                (:tool/call
                 (push (getf (eikonal.harness.core.session:event-data event) :name) names))
                (:tool/result (incf results))))
     (nth results (nreverse names)))))

(defun turn-taken-over-by (session mark)
  "从事件 MARK 起，本该是这一回合的 `:turn/start` 之后**又出现**的 `:turn/start` 的回合号。

一个回合没有 turn/end、却有人又写了 turn/start：说明 harness 在被丢下的那个回合上**另开了
一个回合**接着跑（后台任务完成后的自动通知走 AGENT-FOLLOWUP 就是这样，见 2026-10-23 那次：
turn 18 的第 36 步还挂着，turn 19 已经开了）。返回接手那个回合的号；没有就给 NIL —— 调用方
据此把「没正常收尾」说得更准（见 TAKEN-OVER-TURN-NOTE）。"
  (let ((starts '()))
    (loop for event across (eikonal.harness.core.session:session-events session mark)
          when (eq (eikonal.harness.core.session:event-type event) :turn/start)
            do (push (getf (eikonal.harness.core.session:event-data event) :turn) starts))
    (second (nreverse starts))))

(defun taken-over-turn-note (turn)
  "回合没写 turn/end、却被后开的一个回合接手时那条 `:error' 的正文（TURN 是接手那个回合的号）。

与 UNCLOSED-TURN-NOTE 的区别在成因：那边是「压根没人收尾」，这边是「harness 又开了一个回合」。
面板只能拿到旧回合停下来的那半段，后面那些步在 harness 会话里继续跑、却不进这个聊天框 ——
照实说出来，用户才知道该去等、还是该重发。"
  (concatenate
   'string
   (format nil "这一回合在 harness 侧没有正常收尾：它还没写 turn/end，harness 就开了后面的回合 ~a "
           turn)
   "接着跑（最常见的是后台任务完成后的自动通知，开在了还挂着的回合上）。"
   "面板只收到这一回合停下的那半段；后面那些步在 harness 会话里继续，但不会进这个聊天框。"))

(defun unclosed-turn-note (tool)
  "回合没有在 harness 侧收尾时，那条 `:error' 的正文（TOOL 是还挂着的工具名，可为 NIL）。"
  (concatenate
   'string
   "这一回合在 harness 侧没有正常收尾（没有 turn/end，也不是被打断）"
   (if tool (format nil "，还挂着工具 `~a` 的调用没有结果" tool) "")
   "。常见成因：harness 里还有一个更早的回合没结束、这条消息被排进了它的待办；"
   "也可能回合循环中途退出。"))

(defun turn-final-answer-p (rows)
  "这一回合的行里有没有**正式回答**：助手那一步没有工具调用、而且**有正文**的 `:text` 行。

harness 的收尾规则是「这一步没有工具调用 = 这一趟结束」（见 core/agent-loop 的 `%STEP`），所以
正常收尾的回合，最后一步都带着一条 `:text` 行，TURN-TRANSCRIPT 给它标 `:FINAL`。模型那一步
若交了一条**空回复**（一个内容块都没有），那一行压根不产出 —— 回合仍以 `:completed` 收尾，
面板上却什么都没多出来（用户报的「思考完成之后没有动作」；见 EMPTY-ANSWER-NOTE）。

全是空白的正文（只有换行/空格）同样不算：`CHAT-TEXT-FOLD-SIZE` 也把它当 0 行 0 字，面板上
与没有正文一样看不见。"
  (loop for row in rows
        for text = (getf row :text)
        thereis (and (eq (getf row :kind) :text)
                     (getf row :final)
                     (stringp text)
                     (plusp (length (string-trim '(#\Space #\Tab #\Newline #\Return)
                                                 text))))))

(defun empty-answer-note (reason)
  "回合收尾了、却**没有正式回答**时那条 `:error' 的正文（REASON 是 harness 记的收尾原因）。

这是 UNCLOSED-TURN-NOTE 的另一半：那边管「harness 侧压根没收尾」，这边管「收尾了，但模型最后
一步什么都没说」。harness 认为这一趟正常结束（`:completed`），可面板上除了工具调用与结果什么都
没有 —— 静悄悄地停在半路，看着就像「思考完就没动静了」。

REASON 的 `:kind` 是 `:error` 时，harness 其实已经记下了原因（`EMPTY_RESPONSE` 这类退化收尾、
`TRANSPORT` 这类请求失败……），这里把它一并印出来：不然那句「多半是模型返回空回复」只是猜的，
用户没法照着往下查。"
  (concatenate
   'string
   (format nil "这一回合收尾了（harness 记的收尾原因：~(~a~)~@[；~a~]），"
           (getf reason :kind) (turn-error-text reason))
   (if (turn-error-facts reason)
       (concatenate
        'string
        "但模型这一步没有正文 —— 上面那些过程内容就是这一回合的全部产出。这次不是模型说完的，"
        "是请求那一层先失败了（出错代码见上）；重发一句通常就过，连着失败就得看 harness 那边。")
       (concatenate
        'string
        "但模型最后一步没有正文 —— 既没有回答、也没有工具调用，上面那些过程内容就是这一回合的"
        "全部产出。多半是模型那侧返回了空回复（这一步若有过思考，也在过程里）；再问一句通常就好。"))))

(defun no-output-note (reason)
  "一个回合**没有任何可渲染的产出**时那条 `:error' 的正文（REASON 是 harness 记的收尾原因）。

实践中这就是失败：harness 把出错原因记在「回合」上，而不是记成一条消息（传输失败、退化收尾都是
最常见的例子），于是面板上只剩用户那一句、看着像消息根本没发出去。REASON 里有出错事实就照实
写出来（见 TURN-ERROR-TEXT），没有才退回原来那句泛泛的话。"
  (let ((error (turn-error-text reason)))
    (if error
        (format nil "这一回合没有产出任何内容（~a）。" error)
        "这一回合没有产出任何内容（多半是请求失败；harness 的会话记录里有这一回合的出错原因）")))

(defmethod chat:chat-backend-turn-open-p ((backend harness.chat.backend) session)
  "harness 侧是不是还有回合没写 turn/end（最后一个 `turn/start` 落在最后一个 `turn/end` 之后）。

界面收回合与 harness 收回合**不保证同一时刻**：harness 可能先返回、它那边却还留着一个没写 turn/end
的回合。看门狗据此决定要不要继续盯着（见 CHAT-BACKEND-TURN-OPEN-P 与 WATCHDOG.LISP）。"
  (let ((agent (backend-agent backend session)))
    (when agent
      (let ((events (eikonal.harness.core.session:session-events
                     (eikonal.harness.core.agent:agent-session agent)))
            (last-start -1)
            (last-end -1))
        (loop for index from 0 below (length events)
              for event = (aref events index)
              do (case (eikonal.harness.core.session:event-type event)
                   (:turn/start (setf last-start index))
                   (:turn/end (setf last-end index))))
        (> last-start last-end)))))

(defmethod chat:chat-backend-send ((backend harness.chat.backend) session prompt &key on-message)
  "把 PROMPT 当成一次 follow-up 跑一个回合，把它这一轮的记录翻成聊天消息。

`since` 是回合开始前那份会话历史的消息条数：只把这一轮新长的那些读出来，所以多轮对话
不会把前面几轮的答复重复记一遍。PROMPT 用户那条由 CHAT-SEND 自己记，harness 的记录里
本来也把它排除了（见 TURN-TRANSCRIPT 的注释）。

给了 ON-MESSAGE 就走上一节那条实时的路：边跑边交，返回值只剩收尾时多出来的那些。

回合跑完顺手把 token 用量记到 SESSION 上（见 NOTE-TURN-USAGE）：面板底下那行状态在回合
结束时显示它。每一条消息的**自己的耗时**也在收尾时补上（见 TURN-ROW-DURATIONS）——
工具开始那一刻还不知道结果几时回来，只有回合跑完才算得出来；实时交出去的那些消息对象由
RUN-TURN-STREAMING 交回，这里按同一顺序补。

被打断的回合额外落一条 `:kind :interrupt` 的说明（C-c C-c，见 CHAT-BACKEND-INTERRUPT）：
面板上要看得出「这不是模型说完的」。"
  (let ((agent (backend-agent backend session)))
    (unless agent
      (chat:chat-backend-open backend session)
      (setf agent (backend-agent backend session)))
    (let* ((before (eikonal.harness.core.agent:agent-session agent))
           ;; 稳定游标：事件条数（同时用作 turn-transcript 的 :SINCE-SEQ 与用量折算的
           ;; MARK）。以前这里用派生消息条数，compaction 在回合中途替换 surface 后下标
           ;; 会漂移，面板就会漏行/错行（见 TURN-TRANSCRIPT）。
           (mark (length (eikonal.harness.core.session:session-events before)))
           (since mark)
           ;; 耗时那一支仍按派生消息下标走；它自己的对齐失败会整批当「不知道」。
           (since-index
             (length (eikonal.harness.core.session:session-derive-messages before))))
      (multiple-value-bind (after streamed streamed-messages)
          (handler-case
              (if on-message
                  (run-turn-streaming agent session prompt since on-message)
                  (values (eikonal.harness.boot.turn:run-turn agent prompt) nil nil))
            (error (condition)
              ;; 回合线程里抛错时也要收口两件事：已经产生的事件里的用量（下一次启动/
              ;; 面板要显示），和「请求过打断」那张表里的记号（不收的话下一回合会被
              ;; 误报成「被打断了」）。然后原样抛给 CHAT-FINISH-TURN 落错误说明。
              (ignore-errors (note-turn-usage session before mark))
              (ignore-errors (backend-take-interrupt backend session))
              (error condition)))
        (note-turn-usage session before mark)
        (let* ((rows (eikonal.harness.boot.turn:turn-transcript after since :since-seq t))
               ;; 每行的耗时，与 ROWS 逐条对齐；对不齐（表面有过替换之类）就整批当
               ;; 不知道 —— 宁可少写一个时间，也不能把某一行的耗时安到别的行头上。
               (durations (let ((computed (turn-row-durations after since-index mark)))
                            (if (= (length computed) (length rows))
                                computed
                                (make-list (length rows)))))
               ;; 这一回合是不是被打断的：harness 的记录最准（`:aborted'）；打断落在 turn/start
               ;; 之前时记录里没有 turn/end，退一步看 INTERRUPTS 那张表（见
               ;; CHAT-BACKEND-INTERRUPT）。两条都不成立才当普通失败。这张表的记号在这里
               ;; **取走即清**：下一回合重新记。
               (reason (turn-end-reason after mark))
               (pending (backend-take-interrupt backend session))
               (interrupted (or (eq (getf reason :kind) :aborted)
                                (and (null reason) pending))))
          ;; 实时那条路：交出去的消息已经在面板上了，按同一顺序把耗时补到消息对象上，
          ;; 界面下次重画（回合结束一定会刷一次）就带上。
          (loop for message in streamed-messages
                for remaining = durations then (rest remaining)
                do (setf (chat:chat-message-duration message) (first remaining)))
          (let ((messages
                  (cond
                    ;; 实时那条路：交出去的已经在面板上了，只补收尾多出来的。
                    ;; 从 START 开始取，但工具名要从头扫（结果行的名字在它前面）。
                    (on-message
                     (transcript-row-messages rows durations
                                              :start (or streamed 0)))
                    (rows (transcript-row-messages rows durations))
                    (t nil))))
            (cond
              (interrupted
               (append messages
                       (list (chat:make-chat-message
                              :assistant "这一回合被打断了。"
                              :kind :interrupt))))
              ;; harness 侧这一回合**没有正常收尾**：没有 turn/end，也不是被打断（打断那条
              ;; 已在上一个分支里处理 —— `interrupted` 就是「:aborted 或 无 turn/end 且有
              ;; 打断记号」）。以前这里落到下面当**正常回合**，于是面板静悄悄地停在半路
              ;; （用户报的「然后就停止了」）。现在明确落一条 :error，点出还挂着哪个工具。
              ;;
              ;; 两种成因分开说：若这一回合之后又出现了别的 turn/start，那是被后开的回合
              ;; 接手了（后台任务完成的自动通知最常这么干，见 2026-10-23 的 turn 18/19）；
              ;; 否则才是单纯没人收尾。
              ((null reason)
               (let ((takeover (turn-taken-over-by after mark)))
                 (append messages
                         (list (chat:make-chat-message
                                :assistant
                                (if takeover
                                    (taken-over-turn-note takeover)
                                    (unclosed-turn-note
                                     (unclosed-turn-stalled-tool after mark)))
                                :kind :error :error-p t)))))
              ;; 回合**收尾了却没有正式回答**：模型最后一步交了一条空回复（一个内容块都
              ;; 没有），或者只有思考、没有正文也没有工具调用。harness 那边这算正常收尾
              ;; （`:completed`），可 TURN-TRANSCRIPT 对那样的消息一行都不产出 —— 面板上
              ;; 除了工具调用与结果什么都没多出来，静悄悄地停在半路（用户报的「思考完成
              ;; 之后没有动作」）。落一条 :error 说明：它进折叠块会把框画成红色，摘要里
              ;; 也点得出「出错」（见 FOLD.LISP）。
              ;;
              ;; 收尾原因是 `:error` 时走的是同一格（harness 的 `%TURN` 把请求级的失败也记成
              ;; 一次没有正文的收尾），说明里因此带上它记的出错代码 —— 见 EMPTY-ANSWER-NOTE。
              ((and rows (not (turn-final-answer-p rows)))
               (append messages
                       (list (chat:make-chat-message
                              :assistant (empty-answer-note reason)
                              :kind :error :error-p t))))
              ;; 有产出（ROWS 非空）就是正常收尾：实时那条路收尾时 `messages' 常常是空的
              ;; （早就一条条交出去了），不能因此落到下面那条「没有产出」去；反过来，连
              ;; ROWS 都空才是真的什么都没产出 —— 那时实时那条路也得报一声，不能静悄悄
              ;; 收尾（见下面那条的注释）。
              ((or rows messages) messages)
              (t
               ;; 一个回合**没有任何可渲染的产出**，实践中就是失败：harness 把出错原因记在
               ;; 「回合」上，而不是记成一条消息（传输失败、退化收尾都是最常见的例子），
               ;; 于是面板上只剩用户那一句、看着像消息根本没发出去 —— standard 树漏了
               ;; HTTP transport 那次就是这么表现的。这里把它落成一条 :error 消息，带上
               ;; harness 记的出错代码（见 NO-OUTPUT-NOTE）。
               (list (chat:make-chat-message
                      :assistant (no-output-note reason)
                      :kind :error :error-p t))))))))))

;;; ---------------------------------------------------------------------------
;;; 模型此刻正在生成的那段思考：直接听流式分片，不等整步落盘
;;; ---------------------------------------------------------------------------
;;;
;;; TURN-TRANSCRIPT 只读「已经落盘的派生消息」，而助手那一步的消息要等**整步跑完**
;;; （reasoning + text + tool calls 都定了）才追加进会话 —— 所以轮询那条路在模型思考的
;;; 那几十秒里读不到任何思考，面板只能干等。harness 的 agent-loop 其实每来一片就 emit 一次
;;; `agent/assistant-stream`（见 core/agent-loop/src/assistant-stream.lisp），这里挂在
;;; **agent 自己的 scope** 上把 `:reasoning-delta` 接起来，写到会话的实时思考槽（见
;;; CHAT 的 CHAT-SESSION-NOTE-LIVE-REASONING）。界面画一个固定高度的实时框，那一步一落盘
;;; 就把槽清掉、换成正式那条「思考」消息（见 EMIT-TURN-ROWS）。

(defun note-live-reasoning-frame (session frame)
  "把一帧流式 frame 折进 SESSION 的实时槽。

    `:start`     新一次尝试：思考与回答都清空（重试时不该把上一次的残片接上）；
    `:chunk`     `:reasoning-delta` 接进实时思考，`:text-delta` 接进实时回答，别的分片不关心；
    别的（`:end` 等）什么都不做 —— 清空由「整步落成消息」那一处做，见 EMIT-TURN-ROWS。

回答那条是后加的：harness 的 frame 里一直有 `:text-delta`，此前只接了思考。单独一个函数
是为了让审计直接喂合成帧（不开窗、不连模型）。"
  (case (getf frame :type)
    (:start
     (chat:chat-session-clear-live-reasoning session)
     (chat:chat-session-clear-live-answer session))
    (:chunk
     (let ((chunk (getf frame :chunk)))
       (case (getf chunk :type)
         (:reasoning-delta
          (chat:chat-session-note-live-reasoning session (getf chunk :text)))
         (:text-delta
          (chat:chat-session-note-live-answer session (getf chunk :text))))))
    (t nil))
  nil)

(defun watch-live-reasoning (agent session)
  "在 AGENT 自己的 scope 上挂一个流式分片监听，把思考折进 SESSION；返回 disposer。

挂在 agent 的 scope 上，所以别的 agent 的事件听不到（见 harness 的 AGENT-CARRIER）。挂不上
（没有 agent-loop 这一套、或 scope 已经不在）就不挂，返回 NIL —— 实时框没有就算了，不能
因此把回合弄挂。"
  (ignore-errors
    (cordis:context-on
     (eikonal.harness.core.agent:agent-ctx agent)
     :agent/assistant-stream
     (lambda (payload)
       (note-live-reasoning-frame session (getf payload :frame))))))

(defparameter +turn-event-flush-interval+ 0.1
  "事件驱动那条路两次真正读会话之间至少隔多少秒。

`session/event` 在一个回合里可能来几十条（step/start、assistant/message、tool/call、
tool/result……），每条都重算一遍行投影是浪费；事件只当「有变化」的信号，真正把新行交给
面板按这个间隔合并一次。收尾那一次无条件补，所以不会漏最后几条。")

(defun watch-turn-events (agent session flush)
  "订阅 AGENT 那本会话的 `session/event`，每来一条就叫一次 FLUSH；返回 disposer 或 NIL。

挂法与思考分片监听（WATCH-LIVE-REASONING）相同：在 agent 自己的 scope 上注册，别的
agent 的事件听不到。**按 SESSION 再滤一道**：同一个 scope 里可能有子 agent / 别的会话。
挂不上（没有 agent-loop、scope 已不在）返回 NIL，调用方回落到轮询。"
  (ignore-errors
    (let ((target (eikonal.harness.core.agent:agent-session agent)))
      (cordis:context-on
       (eikonal.harness.core.agent:agent-ctx agent)
       :session/event
       (lambda (subject event)
         (declare (ignore event))
         (when (eq subject target)
           (funcall flush)))))))

(defun run-turn-streaming (agent session prompt since on-message)
  "跑回合，同时把新行实时交给 ON-MESSAGE；返回（会话，交出去的行数，那些消息）三个值。

**主路是 `session/event` 订阅**（见 WATCH-TURN-EVENTS）：harness 每追加一条已提交事件就
叫一次，不再起 0.3 秒的轮询线程。事件只当信号用，按 +TURN-EVENT-FLUSH-INTERVAL+ 合并，
收尾无条件补一次 —— 所以既有实时性，也不会每条事件都重算行投影。

挂不上订阅时（没有 agent-loop 的树、scope 已不在）回落到原来的 0.3 秒轮询，行为不变。
两条路都只碰 EMITTED / MESSAGES 这两个词法量。

**订阅回调不一定在回合线程上**：harness 的 `session/event` 观察者是在**追加事件的那个
线程**上同步跑的，后台 job 的生产线程也会 append。`TURN-ROWS-NOW` 会改 harness 的派生
消息缓存，不是线程安全的读，所以 FLUSH 只允许回合线程（以及回落时的轮询线程）真正投影；
别的线程来的事件只当信号丢掉，回合线程下一次自己的事件/收尾会一并带出来（实时性略降，
但不会在别人的线程上动派生缓存）。

**收尾那一次仍要和订阅回调串起来**：回合线程走到 `funcall flush t` 时，回落轮询线程上
可能还有一次 FLUSH 没跑完，两边都读到旧的 EMITTED 就会把最后一批行交两遍（2026-10-23
那次面板上重复的「Need head of error.」+ 工具调用就是这么来的）。所以 FLUSH 自己拿一把
可重入锁，`emitted` 的读—发—写整段在锁里。

顺带在 agent 的 scope 上挂一个思考分片监听（见 WATCH-LIVE-REASONING）：面板因此在模型
思考的那几十秒里也看得到内容，而不是等整步落盘。"
  ;; LET*：FLUSH 的初值要看见前面绑的 EMITTED / MESSAGES / LAST-FLUSH，并在调用时
  ;; SETF 它们；用 LET 的话闭包建在绑定之外，运行时报「EMITTED is unbound」。
  (let* ((emitted 0)
         (messages '())
         ;; 工具名要跨拍保留：调用在这一拍、结果在下一拍是常态（见 EMIT-TURN-ROWS）。
         (last-tool-name nil)
         (done nil)
         (result nil)
         (last-flush 0)
         (flush-error-reported nil)
         ;; 谁有资格做行投影：回合线程，以及回落时自己起的轮询线程。
         (owner (bt:current-thread))
         (poller-thread nil)
         (flush-lock (bt:make-recursive-lock "eikonal harness turn flush"))
         (live-watch (watch-live-reasoning agent session))
         (flush (lambda (&optional force)
                  (let ((thread (bt:current-thread)))
                    ;; 只在回合线程/回落轮询线程上做投影（见本函数文档字符串）。
                    (unless (and (not force)
                                 (not (eq thread owner))
                                 (not (eq thread poller-thread)))
                      (bt:with-recursive-lock-held (flush-lock)
                        (let ((now (get-internal-real-time)))
                          (when (or force
                                    (>= (- now last-flush)
                                        (* +turn-event-flush-interval+
                                           internal-time-units-per-second)))
                            (setf last-flush now)
                            ;; 流式刷新失败不能静默：至少每回合报一次，否则实时行会停更到
                            ;; 回合结束而界面毫无提示。
                            (handler-bind ((error
                                             (lambda (condition)
                                               (unless flush-error-reported
                                                 (setf flush-error-reported t)
                                                 (warn "聊天流式刷新失败（本回合只报一次）：~a"
                                                       condition)))))
                              (ignore-errors
                                (let* ((rows (turn-rows-now agent since))
                                       ;; 投影因 compaction 变短时，EMITTED 会大于
                                       ;; 行数：夹到当前长度，后续新行仍会交出去
                                       ;; （不夹的话 (NTHCDR EMITTED ROWS) 永远 NIL，
                                       ;; 替换之后新长出来的消息会整批丢掉）。已经被
                                       ;; 替换掉的旧行不重交 —— 它们在会话里已经有一份。
                                       (from (min emitted (length rows))))
                                  (multiple-value-bind (count emitted-now tool-name)
                                      (emit-turn-rows rows from session on-message
                                                      last-tool-name)
                                    (setf emitted count
                                          last-tool-name tool-name)
                                    ;; 每条只交一次；这里条数很少，用 APPEND 保持顺序即可。
                                    (setf messages (append messages emitted-now))))))))))))))
    (unwind-protect
         (let ((watch (watch-turn-events
                       agent session (lambda () (funcall flush))))
               (poller nil))
           (unless watch
             (setf poller
                   (bt:make-thread
                    (lambda ()
                      (loop until done
                            do (funcall flush)
                               (sleep +turn-poll-interval+))
                      (funcall flush t))
                    :name "harness turn stream fallback")
                   ;; FLUSH 的线程白名单：回落路径由这个线程做投影。
                   poller-thread poller))
           (unwind-protect
                (setf result (eikonal.harness.boot.turn:run-turn agent prompt))
             (when watch (ignore-errors (funcall watch)))
             (setf done t)
             (when poller (bt:join-thread poller))
             ;; 收尾：把最后一拍之后再长出来的补交给面板。
             (funcall flush t)))
      (when live-watch (ignore-errors (funcall live-watch)))
      ;; 回合收尾兜底：最后那段思考/回答若没等到落盘（出错 / 被打断），实时框也要收掉。
      (chat:chat-session-clear-live-reasoning session)
      (chat:chat-session-clear-live-answer session))
    (values result emitted messages)))


(defun transcript-row-message (row &key tool-name)
  "把 harness 回合记录里的一行翻成一条聊天消息。

四种行与 TURN-TRANSCRIPT 的约定一一对应；多出别的种类就直接报错（宁可看见，也不要把
不认识的东西悄悄当成正文）。`:text` 行的 `:FINAL` 决定这条是不是**正式回答**：助手那一步
没有工具调用的才是（见 CHAT-MESSAGE 的 FINAL-P 与 FOLD.LISP），中间叙述明确标 NIL。

TOOL-NAME 是这一行要挂在哪个工具上（工具结果那行由调用方从**上一条工具调用**借来，见
EMIT-TURN-ROWS）：面板照它挑图标与标题（见 CHAT-MESSAGE-DISPLAY-CATEGORY）。"
  (ecase (getf row :kind)
    (:reasoning
     (chat:make-chat-message :assistant (getf row :text) :kind :reasoning))
    (:text
     (chat:make-chat-message :assistant (getf row :text)
                             :final-p (and (getf row :final) t)))
    (:tool-call
     (chat:make-chat-message :assistant
                             (format nil "~a ~a"
                                     (getf row :name)
                                     (or (getf row :arguments) ""))
                             :kind :tool-call
                             ;; 工具名带给面板：它照名字挑图标与标题
                             ;; （见 CHAT-MESSAGE-DISPLAY-CATEGORY）。
                             :tool-name (or tool-name (getf row :name))))
    (:tool-result
     (chat:make-chat-message :assistant (getf row :text)
                             :kind :tool-result
                             :error-p (and (getf row :is-error) t)
                             ;; 结果这行自己不带名字（见 TURN-TRANSCRIPT），由调用方从上一条
                             ;; 工具调用借来。
                             :tool-name tool-name))))

(defun transcript-row-messages (rows durations &key (start 0))
  "把 ROWS（TURN-TRANSCRIPT 的行）翻成聊天消息，逐条配上 DURATIONS 里同位置的耗时。

START 之前的行为只用来**认工具名**（结果行要借上一条调用的名字），不产出消息。
DURATIONS 短了（或压根没给）就按 NIL 算 —— **宁可少写一个时间，也不能少一条消息**。"
  (let ((last-tool-name nil))
    (loop for row in rows
          for index from 0
          for tool-name = (case (getf row :kind)
                            (:tool-call (setf last-tool-name (getf row :name)))
                            (:tool-result last-tool-name)
                            (t nil))
          when (>= index start)
            collect (let ((message (transcript-row-message row :tool-name tool-name)))
                      (setf (chat:chat-message-duration message)
                            (nth (- index start) durations))
                      message))))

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
    (loop for event across (eikonal.harness.core.session:session-events session mark)
          for type = (eikonal.harness.core.session:event-type event)
          for time = (eikonal.harness.core.session:event-time event)
          do (case type
               (:tool/call
                (let ((id (getf (eikonal.harness.core.session:event-data event) :call-id)))
                  (when id (setf (gethash id started) time))))
               (:tool/result
                (let* ((message (getf (eikonal.harness.core.session:event-data event) :message))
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
    (loop for event across (eikonal.harness.core.session:session-events session mark)
          for type = (eikonal.harness.core.session:event-type event)
          for time = (eikonal.harness.core.session:event-time event)
          do (case type
               (:step/start (setf step-start time))
               (:assistant/message
                (let* ((message (getf (eikonal.harness.core.session:event-data event) :message))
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
    (loop for message across (eikonal.harness.core.session:session-derive-messages session)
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
                               (push (gethash (eikonal.harness.llm.llm:content-block-id block)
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
;;; +EIKONAL-PERSONA-PREFIX+（英文原文「You are a Lisp master.」）。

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

eikonal 的缺省人设「You are a Lisp master.」因此显示成「Lisp master」。
**通用人设折回「助手」**：harness 自带的 `coding agent` 一类原来的处理是只去前缀、
再截到 16 个字，状态栏就在回合开始、agent 建出来那一秒从「助手」跳成一句英文残句
「coding agent pow…」。模型名另有地方显示（窗口底下那条 info 行），身份这里只留人设；
通用人设没有可显示的名字，就用回退值。"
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

(defun status-persona-text (ctx)
  "从树的 system prompt 里取 persona 前缀那一段的第一行；没有就给 NIL。"
  (let ((prompts (ignore-errors
                   (cordis:context-get
                    ctx eikonal.harness.core.system-prompt:+system-prompt-service-name+))))
    (when prompts
      (let* ((assembly (ignore-errors
                         (eikonal.harness.core.system-prompt:system-prompt-assemble
                          prompts ctx)))
             (sections (and assembly (getf assembly :sections)))
             (text nil))
        (when sections
          (loop for section across sections
                when (string= (getf section :name)
                              eikonal.harness.core.system-prompt:+persona-prefix-section+)
                  do (setf text (getf section :text))))
        (when (and text (plusp (length text)))
          (status-identity-label text))))))

(defun status-identity (backend session)
  "这一条会话的身份：persona 第一行 > 会话头里的 agent preset > 助手。"
  (or (gethash session *status-identity-cache*)
      (let* ((agent (backend-agent backend session))
             (harness-session
               (and agent (eikonal.harness.core.agent:agent-session agent)))
             (ctx (and agent (eikonal.harness.core.agent:agent-ctx agent)))
             (persona (and ctx (status-persona-text ctx)))
             (preset (and harness-session
                          (eikonal.harness.core.session:session-header-agent-preset
                           (eikonal.harness.core.session:session-header harness-session))))
             (identity (or persona preset "助手")))
        (when (and agent harness-session)
          (setf (gethash session *status-identity-cache*) identity))
        identity)))

(defun status-running-jobs (harness-session)
  "会话事件里还没收尾的后台任务数。"
  (let ((open (make-hash-table :test #'equal)))
    (loop for event across (eikonal.harness.core.session:session-events harness-session)
          for type = (eikonal.harness.core.session:event-type event)
          for data = (eikonal.harness.core.session:event-data event)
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
  (let ((ctx (ignore-errors (eikonal.harness.core.agent:agent-ctx agent)))
        (package (find-package "EIKONAL.HARNESS.SUBAGENT.SUBAGENT")))
    (when (and ctx package)
      (let ((function (find-symbol "LIST-CHILDREN" package)))
        (when (and function (fboundp function))
          (ignore-errors
            (length (funcall function
                             ctx
                             (eikonal.harness.core.session:session-id
                              harness-session)))))))))

(defun status-permission-mode (backend session &optional agent)
  "这条会话**此刻实际会用**的权限模式（`:READ-ONLY' / `:WORKSPACE-WRITE' /
`:DANGER-FULL-ACCESS'）；标准档之外给 NIL。

不能只看部署配置：`sandbox/mode' 是**按会话**记在 harness 日志里的覆盖，而且跨重启保留
（见隔壁 harness 的 SANDBOX-POLICY SESSION-MODE），所以一条按旧配置建的会话可能仍停在
旧档。这里问 SANDBOX-POLICY-RESOLVE —— 它按「显式覆盖 > 会话日志 > 部署缺省」解出真正
生效的那个，状态栏因此显示的是真的，不是配置里写着、会话却没在用的那个数。

没有 agent（会话还没开）时退回部署配置：RESOLVE-CONFIG 只是拼 plist、读环境变量，和
CHAT-BACKEND-MODEL 一样可以安全调用。权限值写错时只当没有这一项：状态栏不该因为配置里
一个错字整条不画。"
  (let* ((agent (or agent (ignore-errors (backend-agent backend session))))
         (ctx (and agent
                   (ignore-errors
                     (eikonal.harness.core.agent:agent-ctx agent))))
         (harness-session
           (and agent
                (ignore-errors
                  (eikonal.harness.core.agent:agent-session agent))))
         (policy (and ctx
                      (ignore-errors
                        (cordis:context-get
                         ctx
                         eikonal.harness.sandbox.sandbox-policy:+sandbox-policy-service-name+))))
         (mode (if (and policy harness-session)
                   (ignore-errors
                     (getf (eikonal.harness.sandbox.sandbox-policy:sandbox-policy-resolve
                            policy (list :session harness-session))
                           :mode))
                   (ignore-errors
                     (getf (harness.driver.config
                            (harness.chat.backend.profile backend)
                            (list :config-overrides
                                  (harness.chat.backend.config-overrides backend)))
                           :permission-mode)))))
    (typecase mode
      (keyword mode)
      (string (intern (string-upcase (substitute #\- #\_ mode)) :keyword))
      (t nil))))

(defmethod chat:chat-backend-status ((backend harness.chat.backend) session)
  "给 AI 状态栏的那份数据；每一项单独兜住，某一项拿不到就不挡别的。"
  (let* ((agent (ignore-errors (backend-agent backend session)))
         (harness-session
           (and agent (ignore-errors
                        (eikonal.harness.core.agent:agent-session agent)))))
    (list :identity (ignore-errors (status-identity backend session))
          :mode (if (eq (harness.chat.backend.profile backend) :minimal)
                    :minimal
                    :standard)
          :permission (status-permission-mode backend session agent)
          :model (ignore-errors (chat:chat-backend-model backend))
          :state (if (eq (chat:chat-session-state session) :running) :running :idle)
          :subagents (and harness-session
                           (status-subagent-count agent harness-session))
          :jobs (and harness-session (status-running-jobs harness-session)))))
