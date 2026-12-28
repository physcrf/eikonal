;;; 后端协议、登记表与自带的假后端。
;;; 会话类型见 SESSION.LISP，回合驱动见 TURN.LISP。
(cl:in-package #:eikonal.chat)

(declaim (ftype (function () t) chat-summary-shutdown))

;;; ---------------------------------------------------------------------------
;;; 后端协议
;;; ---------------------------------------------------------------------------

(defclass chat-backend ()
  ()
  (:documentation "回答一次对话的东西。子类至少要实现 CHAT-BACKEND-NAME 与
CHAT-BACKEND-SEND；CHAT-BACKEND-OPEN / -CLOSE 有默认（什么都不做）。

**会话真源归后端。** 这一层只记「显示什么」：消息、时间、耗时、折叠方式。模型侧的会话
（上下文、日志、续聊的身份）由后端自己持久化 —— harness 后端把 SESSION 的
`BACKEND-SESSION` 交给 harness，standard 档由它自己的 JSONL 日志续上。所以 STORE.LISP
把整段对话写进状态目录的会话文件时，那是一份**显示缓存**，不是模型上下文的备份：两边不一致
时以 harness 的日志为准（见 TRY-RESUME-AGENT 续不上时的处理）。"))

(defgeneric chat-backend-name (backend)
  (:documentation "后端在登记表里的名字（字符串，不分大小写）。"))

(defgeneric chat-backend-model (backend)
  (:documentation "后端用的模型的可读名字（给界面显示，比如 \"DeepSeek-V41-Flash\"）。

不是登记表里的键，只是给人看的标签 —— 界面把它画在窗口最下面那条 info 行的右边（见 GUI 层
的 CHAT-DIRECTORY-AND-MODEL-LINE）。不知道是哪个模型就给 NIL，界面那边就只画目录。")
  (:method ((backend chat-backend))
    (declare (ignore backend))
    nil))

(defgeneric chat-backend-reasoning-effort (backend)
  (:documentation "后端用的模型思考强度（`off` / `low` / `high` / `max`），给界面显示。

和 CHAT-BACKEND-MODEL 一样只是给人看的标签，不是模型参数；不知道就给 NIL。dsh 后端默认
用 `high`（它的模型目录默认档），有配置覆盖再按覆盖值。")
  (:method ((backend chat-backend))
    (declare (ignore backend))
    nil))

(defgeneric chat-backend-status (backend session)
  (:documentation "后端对 SESSION 的实时状态，给窗口顶上那条 AI 状态栏用。

返回 plist，键都可以缺：`:IDENTITY'（身份文本，prompt 里给的人设）、`:MODE'
（`:STANDARD' / `:MINIMAL'）、`:PERMISSION'（权限模式：`:READ-ONLY' /
`:WORKSPACE-WRITE' / `:DANGER-FULL-ACCESS'；没有沙箱的后端不给）、`:MODEL'、
`:STATE'（`:IDLE' / `:THINKING' / `:ANSWERING' / `:WAITING'）、`:SUBAGENTS'（正在跑
的子代理数）、`:JOBS'（后台任务数）。eikonal 的 harness 后端还报 `:SELF-DEV'
（当前动作空间是不是自开发档）、`:ACTION-SPACE'（短标签）与 `:ACTION-SPACE-MODE'
（原始档名关键字，模式选择卡据此标当前项）。不知道的后端默认给 NIL。")
  (:method ((backend chat-backend) session)
    (declare (ignore backend session))
    nil))

(defgeneric chat-backend-open (backend session)
  (:documentation "开始为 SESSION 服务：建连接、建模型侧的会话等。默认什么都不做，返回
SESSION。"))

(defgeneric chat-backend-send (backend session prompt &key on-message)
  (:documentation "把 PROMPT 发出去，返回这一轮**后端新增**的消息列表（不含用户那条）。

ON-MESSAGE 给了就表示界面**想边跑边看**：后端每产出一条消息就立刻 `(funcall on-message
MESSAGE)`，并且**只返回没能当场交出去的那些**（通常就是 NIL）。没给就照老样子：跑完
一次性把这一轮的消息全返回。两种都支持是故意的 —— 假后端、脚本化审计只要返回值就够，
而真模型那边用户要看见「思考到哪儿了」（见 DSH 后端里的实时投影）。"))

(defgeneric chat-backend-close (backend session)
  (:documentation "结束 SESSION：释放后端为它留的东西。默认什么都不做。"))

(defmethod chat-backend-open ((backend chat-backend) session)
  (declare (ignore backend))
  session)

(defmethod chat-backend-close ((backend chat-backend) session)
  (declare (ignore backend session))
  nil)

(defgeneric chat-backend-interrupt (backend session)
  (:documentation "请求打断 SESSION 正在跑的那一个回合，返回「请求是否送出去了」。

这是**跨线程**的一条：真正在跑回合的是界面自己起的另一个线程（见 GUI 的
SEND-CHAT-MESSAGE），按下 C-c C-c 的是命令线程。后端只收到一个「有人要它停」的信号，
什么时候收尾、收尾后记下什么，仍由 CHAT-FINISH-TURN 那条路决定；所以返回 T 只表示
「后端接下了这一请求」，不表示回合已经结束。

没有在跑的回合、或这个后端根本不会打断，返回 NIL。默认什么都不做。")
  (:method ((backend chat-backend) session)
    (declare (ignore backend session))
    nil))

(defgeneric chat-backend-turn-open-p (backend session)
  (:documentation "SESSION 在**后端侧**是不是还有一个回合没有收尾（没有 `turn/end`）。

界面收回合（CHAT-FINISH-TURN）与后端收回合**不保证同一时刻**：后端可能先返回，它那一侧却还留着
一个没写 turn/end 的回合。看门狗拿这个判据决定「要不要继续盯着」—— 界面这侧收尾了、后端那边还
开着，就说明现场值得多留一会儿（见 WATCHDOG.LISP 里那一段）。

拿不到、或这个后端没有「回合」这个概念，返回 NIL。默认 NIL。")
  (:method ((backend chat-backend) session)
    (declare (ignore backend session))
    nil))

(defgeneric chat-backend-compact (backend session)
  (:documentation "手动压缩 SESSION 的模型侧上下文，即使还没到自动阈值。

返回 `(values TEXT ERROR-P)`：TEXT 是给人看的结果（调用方记成一条系统消息），
ERROR-P 为真表示没有压成。这是一个**模型请求**（生成摘要），调用方应放在后台
线程里跑，不要让界面线程等。默认方法告诉调用方这个后端不支持。")
  (:method ((backend chat-backend) session)
    (declare (ignore backend session))
    (values "这个后端不支持手动压缩上下文。" t)))

(defgeneric chat-backend-reclaim-idle (backend &optional idle)
  (:documentation "拆掉后端手里**空着**的资源，返回拆掉的个数。

dsh 那边是「没有 agent、空闲至少 IDLE 秒的工作目录树」（见 EIKONAL.CHAT.HARNESS 的
DSH-CHAT-BACKEND-RECLAIM-IDLE）；别的后端没有这种资源就返回 0。界面给一个手动入口
（M-x \"Reclaim idle agent trees\"），传 0 表示「现在就拆所有没有 agent 的」；自动回收的
时长由后端自己定（harness 读 EIKONAL_HARNESS_TREE_IDLE_SECONDS，默认 30 分钟）。")
  (:method ((backend chat-backend) &optional idle)
    (declare (ignore backend idle))
    0))

(defgeneric chat-backend-shutdown (backend)
  (:documentation
   "释放 BACKEND 为**整个进程**留下的东西（连接、装出来的临时树……），编辑器退出前
调一次。默认什么都不做；按会话的东西归 CHAT-BACKEND-CLOSE。")
  (:method ((backend chat-backend))
    (declare (ignore backend))
    nil))

(defun shutdown-chat ()
  "编辑器退出前收尾：**先把会话落盘**，再让每个会话的后端关掉（CHAT-BACKEND-CLOSE，默认
什么都不做），最后让每个已登记的后端整个收尾（CHAT-BACKEND-SHUTDOWN）。dsh 后端在这里
拆掉它装过的树、删掉临时文件（见 code/chat/harness/harness-status.lisp 的 CHAT-BACKEND-SHUTDOWN）。

落盘放在最前面是故意的：还在跑的回合**以 `:running` 落盘**，下次启动才认得出「上次被
打断了」、补上那条说明；放到后面的话，后端收尾一出错就可能漏掉这一写。

退出前先**请求打断**还在跑的回合，最多等两秒让它们收尾，再关后端、拆树。以前直接
close/shutdown：回合线程还在用那棵树，后端却在拆，最后几条消息与收尾记录都可能丢在
拆到一半的 ctx 上。等不到收尾的回合在最后统一标成 :interrupt、落盘后再关后端——退出和
重开走同一条可恢复路径，不把退出当成普通失败。"
  (chat-store-save)
  ;; 摘要线程不在会话/后端结构里，单独退出并 join；不然进程退出会留一条等队列的线程。
  ; swallow-ok: 退出收尾的尽力而为步骤；会话已先落盘，单个后端/线程收尾失败不影响主保存
  (ignore-errors (chat-summary-shutdown))
  ;; 1. 请求打断；2. 有限等待；3. 关会话；4. 拆后端。
  (dolist (session (all-chat-sessions))
    (when (eq (chat-session-state session) :running)
      ; swallow-ok: 退出收尾的尽力而为步骤；会话已先落盘，单个后端/线程收尾失败不影响主保存
      (ignore-errors (chat-backend-interrupt (chat-session-backend session) session))))
  (loop repeat 20
        while (some (lambda (session)
                      (eq (chat-session-state session) :running))
                    (all-chat-sessions))
        do (sleep 0.1))
  ;; 状态收尾后 join 回合线程（还在跑的最多再等 2s；超时就留给进程退出）。
  (dolist (session (all-chat-sessions))
    (let ((thread (chat-session-turn-thread session)))
      (when thread
        (loop repeat 20
              while (bt:thread-alive-p thread)
              do (sleep 0.1))
        (unless (bt:thread-alive-p thread)
          ; swallow-ok: 退出收尾的尽力而为步骤；会话已先落盘，单个后端/线程收尾失败不影响主保存
          (ignore-errors (bt:join-thread thread))))))
  ;; Any turn that did not finish within the bounded wait is cancelled, not
  ;; failed: persist the same yellow INTERRUPT note the next startup would add.
  (dolist (session (all-chat-sessions))
    (when (eq (chat-session-state session) :running)
      (chat-mark-turn-interrupted session :save nil)))
  (chat-store-save)
  (dolist (session (all-chat-sessions))
    ; swallow-ok: 退出收尾的尽力而为步骤；会话已先落盘，单个后端/线程收尾失败不影响主保存
    (ignore-errors (chat-backend-close (chat-session-backend session) session)))
  (loop for backend being the hash-values of *chat-backends*
        ; swallow-ok: 退出收尾的尽力而为步骤；会话已先落盘，单个后端/线程收尾失败不影响主保存
        do (ignore-errors (chat-backend-shutdown backend)))
  t)

;;; ---------------------------------------------------------------------------
;;; 后端登记表
;;; ---------------------------------------------------------------------------

(defvar *chat-backends* (make-hash-table :test #'equalp)
  "后端名字（字符串，不分大小写）→ 后端实例。")

(defun chat-backend-key (designator)
  "把后端的指称（后端对象、字符串或符号）化成登记表用的键。"
  (etypecase designator
    (chat-backend (chat-backend-name designator))
    (string designator)
    (symbol (string-downcase (symbol-name designator)))))

(defun register-chat-backend (backend)
  "把 BACKEND 登记进 *CHAT-BACKENDS*，返回它。"
  (setf (gethash (chat-backend-name backend) *chat-backends*) backend)
  backend)

(defun find-chat-backend (designator)
  "按名字找后端，没有就 NIL。"
  (gethash (chat-backend-key designator) *chat-backends*))

(defun all-chat-backends ()
  "所有已登记的后端，按名字排序。"
  (sort (loop for backend being the hash-values of *chat-backends*
              collect backend)
        #'string-lessp :key #'chat-backend-name))

(defvar *default-chat-backend-name* "harness"
  "没显式指定后端时先用哪个。它没登记（那个系统没加载）就退回 \"echo\"。")

(defun default-chat-backend ()
  "默认后端：先看 *DEFAULT-CHAT-BACKEND-NAME*，没有就退回 ECHO。"
  (or (find-chat-backend *default-chat-backend-name*)
      (find-chat-backend "echo")
      (first (all-chat-backends))))

;;; ---------------------------------------------------------------------------
;;; 目标 / 计划模式（可选能力）
;;; ---------------------------------------------------------------------------
;;;
;;; 目标（goal）与计划模式（plan mode）是 DSH 标准档里的协作状态，不是每个后端都有：
;;; 极简档、假后端就都没有。界面因此只问这两个泛函，不支持的后端拿缺省方法（NIL /
;;; 一句说明），不靠「后端是不是 harness」来判断能力。
;;;
;;; 读的一半不在这里：当前目标、计划模式、待办都是 CHAT-BACKEND-STATUS 的字段，跟身份 /
;;; 权限 / 子代理一样每拍重读。这里只有**会写会话日志**的两条命令。

(defgeneric chat-backend-goal-command (backend session command)
  (:documentation "执行一条目标命令，返回 (VALUES TEXT ERROR-P)。

COMMAND 是 `(:ACTION :SHOW|:CREATE|:EDIT|:PAUSE|:RESUME|:CLEAR [:OBJECTIVE text])`。
TEXT 是给对话区/迷你缓冲看的一句结果，ERROR-P 表示这次没成功。

缺省方法说「这个后端不支持目标」：命令入口据此把话原样显示出来，不静默吞掉。")
  (:method ((backend chat-backend) session command)
    (declare (ignore backend session command))
    (values "这个聊天后端不支持目标（goal）。" t)))

(defgeneric chat-backend-set-plan-mode (backend session active)
  (:documentation "把 SESSION 的计划模式设成 ACTIVE（真/假），返回 (VALUES TEXT ERROR-P)。

DSH 那边由 `/plan` 与 `/plan off` 驱动；eikonal 这边由 M-x `plan-mode` / `C-c a m`
调这个泛函：进入时模型下一次请求多一段 plan:policy，退出时撤掉。缺省方法说不支持
—— 没有 plan-mode 服务时界面不能假装切成功了。")
  (:method ((backend chat-backend) session active)
    (declare (ignore backend session active))
    (values "这个聊天后端不支持计划模式（plan mode）。" t)))

(defgeneric chat-backend-set-action-space (backend mode)
  (:documentation "切换 BACKEND 的动作空间模式（平台工具面 + 模式 prompt），返回
(VALUES TEXT ERROR-P)。

MODE 是后端认识的模式关键字。这是部署级设置：后端里活着的 agent 与之后新建的
agent 都会按新档裁工具面；不支持切换的后端返回一句说明和 T。界面顶部模式标签
的点击选择走这里，缺省方法保证没有 harness 时也不会假装切成功。")
  (:method ((backend chat-backend) mode)
    (declare (ignore backend mode))
    (values "这个聊天后端不支持切换模式（action space）。" t)))

;;; ---------------------------------------------------------------------------
;;; 自带的假后端
;;; ---------------------------------------------------------------------------

(defclass echo-chat-backend (chat-backend)
  ((%script :initarg :script :initform nil :accessor echo-chat-backend-script))
  (:documentation "不发任何请求的后端：有脚本就按脚本一条条答，没有就把提示echo 回去。

它让聊天框与无窗审计都能在没有模型、没有网络的情况下跑：SCRIPT 是一串字符串，每次
CHAT-BACKEND-SEND 取走一条；脚本空了就回到 echo 行为。脚本可重复填充（它是可访问的）。"))

(defmethod chat-backend-name ((backend echo-chat-backend))
  "echo")

(defmethod chat-backend-send ((backend echo-chat-backend) session prompt &key on-message)
  ;; 假后端不「边跑边出」：ON-MESSAGE 收了也不用（它本来就是脚本化的），消息走返回值，
  ;; 由 CHAT-FINISH-TURN 记上 —— 两条路都不会丢，见 CHAT-BACKEND-SEND 的约定。
  (declare (ignore session on-message))
  ;; POP 要作用在**槽本身**上（它是个 place），不能在局部变量上 POP —— 那样每次取到的
  ;; 都是同一个表头，脚本永远停在第一条（审计当场抓到过）。
  (let ((next (pop (echo-chat-backend-script backend))))
    (list (make-chat-message :assistant
                             (or next (format nil "echo: ~a" prompt))))))

(register-chat-backend (make-instance 'echo-chat-backend))
