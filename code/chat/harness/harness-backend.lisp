;;; 2026-11-02 LF1：本文件是拆分后的入口；其余 section 见同目录 HARNESS-*.LISP，
;;; 拆分顺序与边界见同目录 HARNESS-*.LISP 的文件头。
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
;;;              顺序 `workflow` 工具由 harness 提供原生实现，eikonal 只负责挂载；
;;;              不是 dsh 的脚本运行时。
;;;   :MINIMAL   minimal 档的树：持久 shell 一个工具的最小组合。没有 goal/计划/待办，
;;;              回合结束不会有任何自动续跑 —— 只做「问一句答一句」时用它更轻。
;;;
;;; 两档共用同一套回合机制，是因为 standard 树挂的服务是 minimal 树的超集：`CREATE-AGENT`
;;; 只是在 ctx 里取 `agent-loop` 服务（standard 树挂的正是它）。差别只在挂哪棵树。
;;;
;;; **同进程直连。** 本仓已不保留进程外宿主（socket 驱动），这里直接走
;;; `eikonal.harness.boot.minimal` 的 RESOLVE-CONFIG/BOOT-TREE 与
;;; `eikonal.harness.boot.turn` 的 CREATE-AGENT/RUN-TURN/TURN-TRANSCRIPT —— 都是导出的
;;; 公开面，不是内部符号。standard 档的 RESOLVE-CONFIG/BOOT-TREE 同样导出。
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

(defparameter +eikonal-persona-prefix+ (chat:chat-persona-prefix :eikonal-engineer)
  "eikonal 给每条会话的默认人设（system prompt 的 persona 前缀）。

和 `:EIKONAL-ENGINEER` 用同一份文本（第一行说明是 Eikonal 工程师开发），避免
「默认一句、选中另一套」的漂移。标准档走 `:PERSONA-PREFIX'，极简档走
`:SYSTEM-PROMPT'，两档因此显示同一身份。调用方在 CONFIG-OVERRIDES 里显式给了人设就听
调用方的；这里的值只是缺省。")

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
   ;; 动作空间模式（AM1，EIKONAL_CHAT_MODE）：部署级，一个工作目录一棵树用同一个档。
   ;; 不给就按环境变量定，代码默认 :editor-act（run.sh 自 2026-11-21 起默认传
   ;; runtime-dev）；装树时挂着它裁每个 agent 的平台工具面（见 HARNESS-MODE.LISP）。
   ;; 和 PROFILE 一样只在后端造出来时读一次。
   (%action-space :initarg :action-space :initform (action-space-from-environment)
                  :reader harness.chat.backend.action-space)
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
        (action-space-guard (getf deployment :action-space-guard))
        (persona-guard (getf deployment :persona-guard))
        (mode-prompt-guard (getf deployment :mode-prompt-guard)))
    ; swallow-ok: 清理解绑 answerer/approval/surface/guard 回调；失败不影响部署已结束
    (when answerer (ignore-errors (funcall answerer)))
    ; swallow-ok: 清理解绑 answerer/approval/surface/guard 回调；失败不影响部署已结束
    (when approval (ignore-errors (funcall approval)))
    ; swallow-ok: 清理解绑 answerer/approval/surface/guard 回调；失败不影响部署已结束
    (when surface (ignore-errors (funcall surface)))
    ; swallow-ok: 清理解绑 answerer/approval/surface/guard 回调；失败不影响部署已结束
    (when action-space-guard (ignore-errors (funcall action-space-guard)))
    (when persona-guard
      (handler-case (funcall persona-guard) (error () nil)))
    (when mode-prompt-guard
      (handler-case (funcall mode-prompt-guard) (error () nil))))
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
             ; swallow-ok: 回收空闲树失败下次再试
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

(defvar *agent-chat-sessions* (make-hash-table :test #'eq :weakness :key)
  "agent → the eikonal chat session that owns it.

The harness agent knows only its harness SESSION (the model log), never the
chat session that displays it.  The chat layer needs the owner for two things:
the editor bridge's per-session window lookup (multi-frame) and the eval-session
key (HARNESS-EDITOR-TOOLS).  BACKEND-SET-AGENT fills the mapping in when an agent
opens, BACKEND-DISPOSE-AGENT clears it; weak keys keep an agent collected
without an explicit close from pinning its chat session.")

(defvar *agent-chat-sessions-lock*
  (bt:make-lock "eikonal agent chat sessions")
  "Guards *AGENT-CHAT-SESSIONS*; tool threads read, open/close threads write.")

(defun chat-session-of-agent (agent)
  "The chat session AGENT answers for, or NIL (direct caller or unregistered agent)."
  (when agent
    (bt:with-lock-held (*agent-chat-sessions-lock*)
      (gethash agent *agent-chat-sessions*))))

(defun (setf chat-session-of-agent) (session agent)
  "Record SESSION as AGENT's owner; SESSION NIL forgets the mapping."
  (when agent
    (bt:with-lock-held (*agent-chat-sessions-lock*)
      (if session
          (setf (gethash agent *agent-chat-sessions*) session)
          (remhash agent *agent-chat-sessions*))))
  session)

(defun backend-agent (backend session)
  "BACKEND 为 SESSION 开的那条 agent，没有就 NIL。"
  (bt:with-lock-held ((harness.chat.backend.lock backend))
    (gethash session (harness.chat.backend.agents backend))))

(defun (setf backend-agent) (agent backend session)
  "把 SESSION 的 agent 记成 AGENT（CHAT-BACKEND-OPEN 用）。"
  (bt:with-lock-held ((harness.chat.backend.lock backend))
    (setf (gethash session (harness.chat.backend.agents backend)) agent)))

(defun backend-set-agent (backend session agent &optional dispose)
  "把 SESSION 的 agent 与它的拆解函数一起记下（OPEN 用；DISPOSE 可以没有）。

同时记住反向映射：agent → chat session（工具侧要靠它找窗口与 eval session，
见 CHAT-SESSION-OF-AGENT）。"
  (bt:with-lock-held ((harness.chat.backend.lock backend))
    (setf (gethash session (harness.chat.backend.agents backend)) agent)
    (if dispose
        (setf (gethash session (harness.chat.backend.agent-disposers backend)) dispose)
        (remhash session (harness.chat.backend.agent-disposers backend))))
  (setf (chat-session-of-agent agent) session)
  agent)

(defun backend-dispose-agent (backend session)
  "拆掉 SESSION 的 agent（如果记过拆解函数），再把它从三张表里摘掉。

只摘对象不拆 agent 会留下会话的写句柄：同一个 id 再续聊会被持久化层拒绝（见
CHAT-BACKEND-CLOSE）。拆解失败只吞掉 —— 关一条会话不该把界面弄崩。

会话级 live 写授权绑定在 agent 对象上，所以摘对象时一并撤销：这条对话已经结束，
它的 grant 不能留给下一条（LV1）。"
  (let ((agent nil)
        (dispose nil))
    (setf dispose
          (bt:with-lock-held ((harness.chat.backend.lock backend))
            (setf agent (gethash session (harness.chat.backend.agents backend)))
            (prog1 (gethash session (harness.chat.backend.agent-disposers backend))
              (remhash session (harness.chat.backend.agent-disposers backend))
              (remhash session (harness.chat.backend.agents backend))
              (remhash session (harness.chat.backend.interrupts backend)))))
    (when agent
      (setf (chat-session-of-agent agent) nil)
      (revoke-live-write agent))
    ; swallow-ok: disposer 可选；失败不改变 agent 已被移除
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

(defparameter +standing-write-roots+
  (list "~/.quicklisp/local-projects"
        ;; 默认 SBCL/ASDF fasl 缓存；尊重 XDG_CACHE_HOME。
        (namestring (merge-pathnames "common-lisp/"
                                     (uiop:xdg-cache-home))))
  "无论页面开在哪个目录都算工作区的目录（工作区规则）。

页面开在论文目录、笔记目录还是别的什么地方，`~/.quicklisp/local-projects' 都
**始终**是工作区：那里放着 eikonal 本体，agent 要改自己正在用的编辑器（写源码、
编译、跑审计），不该每改一个文件就过一次审批，也不该在别的目录打开时突然写不了。
`~/.cache/common-lisp' 是 SBCL/ASDF 的默认 fasl 缓存：从任何工作区编译 eikonal 的
依赖（eikonal.math、eikonal.ebib……）都会往这里写，不给它同样会一次次要提权。
目录在启动时展开，路径不存在就跳过（解析不到的策略根本来也批不了任何写）。

环境变量 `EIKONAL_EXTRA_WRITE_ROOTS`（冒号分隔）给了就以它为准，替换这份默认值 ——
换一台机器、换一个 checkout 位置不用改代码。")

(defun %strip-directory-separator (name)
  "NAME 去掉结尾的分隔符（根目录 `/` 自己除外）。"
  (if (and (> (length name) 1)
           (char= #\/ (char name (1- (length name)))))
      (subseq name 0 (1- (length name)))
      name))

(defun %expand-home-directory (root)
  "ROOT 里的开头 `~/' 展开成主目录；别的拼写原样返回。"
  (if (and (> (length root) 1) (char= #\~ (char root 0)) (char= #\/ (char root 1)))
      (namestring (merge-pathnames (subseq root 2) (user-homedir-pathname)))
      root))

(defun standing-write-roots ()
  "工作区规则展开后的绝对目录表（已规范化、去掉不存在的）。

见 +STANDING-WRITE-ROOTS+。返回的是 `uiop:native-namestring' 的拼写、无结尾分隔符，
和沙箱策略里 `:EXTRA-ROOTS' 的取值形状一致。"
  (let* ((stated (uiop:getenv "EIKONAL_EXTRA_WRITE_ROOTS"))
         (roots (if (and stated (plusp (length stated)))
                    (uiop:split-string stated :separator '(#\:))
                    +standing-write-roots+)))
    (loop for root in roots
          ; swallow-ok: 写根 truename 解析回落 lexical path；边界仍按路径检查
          for truename = (ignore-errors
                           (probe-file (%expand-home-directory root)))
          when truename
            collect (%strip-directory-separator
                     (uiop:native-namestring truename)))))

(defun %path-inside-p (path root)
  "PATH 是不是 ROOT 里面的子路径（ROOT 本身不算）。按目录边界比较，不做字符串前缀。"
  (and (stringp path)
       (stringp root)
       (> (length path) (length root))
       (uiop:string-prefix-p root path)
       (char= #\/ (char path (length root)))))

(defun %workspace-extra-write-roots (options)
  "OPTIONS 这次部署要用的额外可写根，或 NIL。

调用方显式给了 `:EXTRA-ROOTS'（配置覆盖里或 options 里）就不加默认值；否则用
工作区规则。只有常驻根本身就是工作区、或常驻根在工作区里面时才算重复（工作区
已经有写权限）；工作区只是常驻根的子目录时**仍然要给常驻根** —— 例如页面开在
`local-projects/eikonal`，Quicklisp 仍要写父目录的 `system-index.txt`。
"
  (let* ((overrides (getf options :config-overrides))
         (stated (or (getf overrides :extra-roots) (getf options :extra-roots)))
         (workspace (getf options :workspace)))
    (if stated
        stated
        (let ((workspace (and workspace
                              ; swallow-ok: 额外写根探测是可选的目录元数据
                              (ignore-errors
                                (%strip-directory-separator
                                 (uiop:native-namestring
                                  (probe-file (pathname workspace))))))))
          (remove-if (lambda (root)
                       (and workspace
                            (or (string= root workspace)
                                (%path-inside-p root workspace))))
                     (standing-write-roots))))))

(defparameter +harness.self-development-action-spaces+
  '(:runtime-dev :runtime-dev-lite :repair)
  "继续使用 0.2 自动压缩阈值的动作空间（自开发/修复档）。

standard/document/editor-act 等日常档沿用 compaction-basic 的上游默认 0.8。")

(defun harness.driver.config (profile options)
  "按 PROFILE 解出驱动配置。两边的 RESOLVE-CONFIG 都收 :WORKSPACE 与 :CONFIG-OVERRIDES。

eikonal 的默认人设（+EIKONAL-PERSONA-PREFIX+）在这里并进 CONFIG-OVERRIDES：
标准档用 `:PERSONA-PREFIX'，极简档用 `:SYSTEM-PROMPT'。调用方显式给了其中任何一个
就保留调用方的值，不覆盖。

工作区规则（+STANDING-WRITE-ROOTS+）也在这里并进 `:EXTRA-ROOTS'：标准档把它交给
sandbox-policy，`workspace-write' 于是除页面所在目录外还允许写这些常驻目录。"
  (let* ((options (copy-list options))
         (overrides (copy-list (getf options :config-overrides))))
    (unless (getf overrides :persona-prefix)
      (setf (getf overrides :persona-prefix) +eikonal-persona-prefix+))
    (unless (getf overrides :system-prompt)
      (setf (getf overrides :system-prompt) +eikonal-persona-prefix+))
    ;; 自开发回合的上下文预算（2026-12-05，实测驱动）：默认压缩阈值 0.8 × 1M 在
    ;; 一个 257 步的自开发回合里从不触发，上下文滚到约 250k tokens、每步整段重发。
    ;; 自开发/修复档把阈值降到 0.2（约 200k）、只保留 50k 逐字尾部；pruner 从
    ;; 8k/4k/1k 收到 4k/2k/512，单条工具结果不再整段进历史。驱动行读这两个键
    ;; （见 eikonal.harness 的 preset-rows），没给就仍用上游默认。
    (when (and (member (getf options :action-space)
                       +harness.self-development-action-spaces+ :test #'eq)
               (null (getf overrides :compaction-policy)))
      (setf (getf overrides :compaction-policy)
            (list :threshold-ratio 0.2 :retain-tokens 50000)))
    (unless (getf overrides :tool-result-pruner-policy)
      (setf (getf overrides :tool-result-pruner-policy)
            (list :threshold-chars 4096 :head-chars 2048 :tail-chars 512)))
    (setf (getf options :config-overrides) overrides)
    (let ((extra (and (eq profile :standard)
                      (%workspace-extra-write-roots options))))
      (when extra
        (setf (getf options :extra-roots) extra)))
    (ecase profile
      (:minimal (eikonal.harness.boot.minimal:resolve-config options))
      (:standard (eikonal.harness.boot.standard-driver:resolve-config options)))))

(defun harness.compact-threshold-percent (backend)
  "自动压缩的压力阈值，整数百分比；后端能解出配置就给，解不出给 NIL。

  它报告**实际生效的**驱动配置（含调用方 CONFIG-OVERRIDES 与动作空间）：
  自开发/修复档是 0.2，其他档沿用 compaction-basic 的上游缺省 0.8。
  状态行的黄/红是独立的显示阈值，不再由这个压缩阈值决定。"
  ; swallow-ok: 压缩阈值配置探测回落默认值
  (let* ((config (ignore-errors
                   (harness.driver.config
                    (harness.chat.backend.profile backend)
                    (list :config-overrides
                          (harness.chat.backend.config-overrides backend)
                          :action-space
                          (harness.chat.backend.action-space backend)))))
         (policy (getf config :compaction-policy))
         (ratio (or (getf policy :threshold-ratio) 0.8)))
    (and (numberp ratio) (plusp ratio)
         (min 100 (round (* 100.0 ratio))))))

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
