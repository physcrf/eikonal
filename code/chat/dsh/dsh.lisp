;;; dsh 后端：把隔壁的 dsh（cl-deepseek-harness）接成聊天框的回答方。
;;;
;;; dsh 是同一台机器上、同一个 Quicklisp 工作区里的另一个项目（local-projects/dsh），
;;; 它把 DeepSeek harness 的核心移植成了 58 个 ASDF 系统。这里用的是它的
;;; `dsh.boot.minimal-driver`：那个系统装一棵最小的插件树、创建一个 agent、跑一个回合、
;;; 再把回合的记录读出来 —— 正好是一次对话需要的一整套。
;;;
;;; **同进程直连，不走它的 socket。** minimal driver 的公开入口 START 会额外绑一个 TCP
;;; 监听（那是给进程外的宿主用的）；这里不需要监听，于是走它内部那两步
;;; （%RESOLVE-CONFIG + BOOT-TREE），与它自己的交互式入口 TERMINAL.LISP 是同一扇门。
;;; 它那几个入口里只有 START/STOP/MAIN/REPL 是导出的，其余（BOOT-TREE、CREATE-AGENT、
;;; RUN-TURN、TURN-TRANSCRIPT）是内部符号 —— 这里**故意**用内部符号：它们正是「一次
;;; 回合」本身，而导出面是围绕 socket 设计的。dsh 那边若改了导出面，这里要跟着改。
;;;
;;; 一个工作目录一棵树，一次对话一个 agent：树按工作目录共享（装树要读配置、写临时
;;; 文件、起若干服务，不该每个聊天框各装一棵）；agent 不共享，每个锚点目录因此各有各
;;; 的上下文，互不串话。挂在同一个目录下的标签页共享同一条会话，于是也共享同一个 agent
;;; 与同一段会话历史（那是「文件继承上级 AI」想要的效果）。
;;;
;;; 回合是**同步**的：这个移植里没有事件循环（见 dsh 的 log.md §4.4），RUN-TURN 返回时
;;; 回合已经跑完，所以这里读完记录就能返回。代价是聊天框在等回答时不动，这一点记在
;;; documentation/local-progress.md 的缺口里。
;;;
;;; 模型侧要真跑起来需要凭据：默认按 dsh 的约定读环境变量 `DEEPSEEK_API_KEY`（端点可用
;;; `DEEPSEEK_BASE_URL` 覆盖）。没有凭据时回合会失败，而失败会被 CHAT-SEND 收成一条
;;; `:error` 消息，聊天框本身照常。
(cl:in-package #:eikonal.chat.dsh)

(defparameter +backend-name+ "dsh"
  "这个后端在聊天登记表里的名字。")

(defclass dsh-chat-backend (chat:chat-backend)
  ((%config-overrides :initarg :config-overrides :initform nil
                      :reader dsh-chat-backend-config-overrides)
   (%deployments :initform (make-hash-table :test #'equal)
                 :reader dsh-chat-backend-deployments)
   (%agents :initform (make-hash-table :test #'eq)
            :reader dsh-chat-backend-agents))
  (:documentation "用 dsh 的 minimal driver 回答对话的后端。

CONFIG-OVERRIDES 是并进 dsh 那份驱动配置的 plist（`:PROVIDER`、`:MODEL`、`:PROTOCOL`、
`:BASE-URL` 等）—— 默认全走 dsh 自己的默认值，审计用它把 provider 换成脚本化的。
DEPLOYMENTS 按工作目录存装好的树，AGENTS 按会话存 agent。"))

(defmethod chat:chat-backend-name ((backend dsh-chat-backend))
  +backend-name+)

(defun chat-workspace (session)
  "SESSION 的工作目录字符串：它挂在哪个目录（锚点）；没有锚点就用本进程的工作目录。"
  (let ((anchor (chat:chat-session-anchor session)))
    (if anchor
        (namestring anchor)
        (namestring (uiop:getcwd)))))

(defun ensure-dsh-deployment (backend session)
  "确保 BACKEND 有驱动 SESSION 工作目录的那棵树，返回它的 deployment plist。

deployment 是 `(:ctx ... :config ... :path ...)`：根上下文、解好的配置、装树时写下的那个
临时文件。同一个工作目录只装一次 —— 反复打开同一个目录不会攒出多棵树。"
  (let* ((workspace (chat-workspace session))
         (deployments (dsh-chat-backend-deployments backend)))
    (or (gethash workspace deployments)
        (let* ((config (dsh.boot.minimal-driver::%resolve-config
                        (list :workspace workspace
                              :config-overrides (dsh-chat-backend-config-overrides backend)))))
          (multiple-value-bind (ctx path)
              (dsh.boot.minimal-driver::boot-tree config)
            (let ((deployment (list :ctx ctx :config config :path path)))
              (setf (gethash workspace deployments) deployment)
              deployment))))))

(defun dsh-chat-backend-context (backend session)
  "BACKEND 为 SESSION 的工作目录装好的那棵树的根上下文（没有就先装）。

审计用它把脚本化的 adapter 注册进那棵树 —— 那是 dsh 自己的测试接缝
（LLM-REGISTER-ADAPTER），没有它就得真的连模型。"
  (getf (ensure-dsh-deployment backend session) :ctx))

(defmethod chat:chat-backend-open ((backend dsh-chat-backend) session)
  "为 SESSION 建一个 dsh 的 agent（一次对话一个，各自一份会话历史）。"
  (let* ((deployment (ensure-dsh-deployment backend session))
         (ctx (getf deployment :ctx))
         (config (getf deployment :config)))
    (setf (gethash session (dsh-chat-backend-agents backend))
          (dsh.boot.minimal-driver::create-agent ctx config (getf config :workspace)))
    session))

(defmethod chat:chat-backend-send ((backend dsh-chat-backend) session prompt)
  "把 PROMPT 当成一次 follow-up 跑一个回合，把它这一轮的记录翻成聊天消息。

`since` 是回合开始前那份会话历史的消息条数：只把这一轮新长的那些读出来，所以多轮对话
不会把前面几轮的答复重复记一遍。PROMPT 用户那条由 CHAT-SEND 自己记，dsh 的记录里
本来也把它排除了（见 TURN-TRANSCRIPT 的注释）。"
  (let ((agent (gethash session (dsh-chat-backend-agents backend))))
    (unless agent
      (chat:chat-backend-open backend session)
      (setf agent (gethash session (dsh-chat-backend-agents backend))))
    (let* ((before (dsh.core.agent:agent-session agent))
           (since (length (dsh.core.session:session-derive-messages before)))
           (after (dsh.boot.minimal-driver::run-turn agent prompt)))
      (mapcar #'transcript-row-message
              (dsh.boot.minimal-driver::turn-transcript after since)))))

(defun transcript-row-message (row)
  "把 dsh 回合记录里的一行翻成一条聊天消息。

四种行与 TURN-TRANSCRIPT 的约定一一对应；多出别的种类就直接报错（宁可看见，也不要把
不认识的东西悄悄当成正文）。"
  (ecase (getf row :kind)
    (:reasoning
     (chat:make-chat-message :assistant (getf row :text) :kind :reasoning))
    (:text
     (chat:make-chat-message :assistant (getf row :text)))
    (:tool-call
     (chat:make-chat-message :assistant
                             (format nil "~a ~a"
                                     (getf row :name)
                                     (or (getf row :arguments) ""))
                             :kind :tool-call))
    (:tool-result
     (chat:make-chat-message :assistant (getf row :text)
                             :kind :tool-result
                             :error-p (and (getf row :is-error) t)))))

(defun dsh-chat-backend-stop (backend)
  "把 BACKEND 装过的每棵树都拆掉（树写下的临时文件随之删除），清空两张表。

编辑器退出时该调它；不管也不会错，只是留下那些临时文件。"
  (maphash (lambda (workspace deployment)
             (declare (ignore workspace))
             (dsh.boot.minimal-driver::dispose-tree (getf deployment :ctx) (getf deployment :path)))
           (dsh-chat-backend-deployments backend))
  (clrhash (dsh-chat-backend-deployments backend))
  (clrhash (dsh-chat-backend-agents backend))
  t)

(chat:register-chat-backend (make-instance 'dsh-chat-backend))
