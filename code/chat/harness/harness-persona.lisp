;;; HARNESS-PERSONA --- 把「这一条对话的身份」装进 agent 的 prompt。
;;;
;;; 部署级的 persona 是装树时写死的（`+EIKONAL-PERSONA-PREFIX+`，见 HARNESS-BACKEND）；
;;; 对话中途换身份不能重建整棵树。harness 的 system-prompt 允许**作用域遮蔽同名 section**
;;; （预设 persona 行就是这么给子代理换人设的），所以这里在 agent 自己的作用域里再注册一段
;;; `deployment:persona-prefix`，`:text` 是一个函数：装配时按当前 agent 从
;;; `*agent-personas*` 取前缀。同一个 section 名字、同一个 order，prompt 结构不变。
;;;
;;; 每个回合开始前（CHAT-BACKEND-SEND）按「显式选择 > 当前页面 > 部署默认」算一次并写进
;;; 表；状态栏的身份缓存也在换值时失效。用户输入的内容**不**直接变成 persona 文本 ——
;;; 它只经 CHAT-PERSONA-FOR-PATH 之类确定性规则落进闭集里的一个关键字。
(cl:in-package #:eikonal.chat.harness)

;;; HARNESS-STATUS 里定义；这里只用来失效。先声明成 special，编译顺序不挡它。
(declaim (special *status-identity-cache* *status-identity-lock*))

(defvar *agent-persona-lock* (bt:make-lock "eikonal agent persona")
  "护 *AGENT-PERSONAS*：装配（frame 线程）读、回合开始（回合线程）写。")

(defvar *agent-personas* (make-hash-table :test #'eq)
  "agent → 身份关键字（NIL = 用部署默认）。回合开始前由 APPLY-SESSION-PERSONA 写。")

(defvar *agent-persona-sections* (make-hash-table :test #'eq)
  "agent → 它作用域里那段 persona section 的 disposer（防重注册）。")

(defparameter +document-persona-prefix+
  "You are a careful writing and document assistant. Keep the author's terminology and
only change what the request asks for; the document is the source of truth. Output style:
concise; do not paste source code, full page forms, diffs or long command output unless
the user asks."
  "EM2 文档档的默认 persona；部署的 Lisp-master 前缀只属于开发档。所有身份都要求简洁。")

(defun deployment-persona-prefix (backend)
  "这棵树的部署默认 persona 前缀：调用方显式给过就用它，否则 eikonal 的缺省。"
  (or (getf (harness.chat.backend.config-overrides backend) :persona-prefix)
      +eikonal-persona-prefix+))

(defun agent-persona-prefix (agent fallback)
  "AGENT 当前身份的前缀；没选过就用 FALLBACK（部署默认）。

`:document` 档的部署默认是文档 persona，不是 Lisp master：身份是 mode 管的，persona
只提供语气；显式选过 persona 时仍以用户选择为准。"
  (bt:with-lock-held (*agent-persona-lock*)
    (let ((key (gethash agent *agent-personas*)))
      (or (and key (eikonal.chat:chat-persona-prefix-for-mode
                    key (agent-action-space-mode agent)))
          (if (eq (agent-action-space-mode agent) :document)
              +document-persona-prefix+
              fallback)))))

(defun ensure-agent-persona-section (agent fallback)
  "给 AGENT 的作用域挂上动态 persona section；返回 disposer（挂不上给 NIL）。

同一个 agent 只挂一次；文本函数每次装配时读 `*agent-personas*`，所以换身份不需要重新注册。
"
  (or (gethash agent *agent-persona-sections*)
      (let* ((ctx (eikonal.harness.api.values:agent-ctx agent))
             (prompts (and ctx
                           (eikonal.harness.api.values:context-get
                            ctx
                            eikonal.harness.api.values:+system-prompt-service-name+
                            :strict nil))))
        (when prompts
          ;; A subagent child arrives with its own persona section already
          ;; registered in its scope; the session-persona shadow must not fight
          ;; it with a duplicate deployment:persona-prefix.  Keep the child's
          ;; verifier persona and leave its disposer unset.
          (handler-case
              (setf (gethash agent *agent-persona-sections*)
                    (eikonal.harness.api.values:system-prompt-section
                     prompts ctx
                     (list :name eikonal.harness.api.values:+persona-prefix-section+
                           :order (eikonal.harness.api.values:system-prompt-get-section-order
                                   prompts :deployment-persona-prefix)
                           :text (lambda (assembly)
                                   (agent-persona-prefix (getf assembly :agent) fallback)))))
            (error (condition)
              (unless (search "already registered" (princ-to-string condition))
                (error condition)))))
        (gethash agent *agent-persona-sections*))))

(defun effective-persona-key (session)
  "这一回合实际用的身份：显式选择优先，其次当前页面推出的默认，最后 NIL（部署默认）。"
  (or (eikonal.chat:chat-session-persona session)
      (eikonal.chat:chat-session-page-persona session)))

(defun apply-session-persona (backend session agent)
  "把 SESSION 这一回合的身份写进 AGENT，返回选中的关键字（NIL = 部署默认）。

身份变了就把状态栏缓存清掉：下一拍 CHAT-BACKEND-STATUS 会重新装配 prompt 取第一行。
"
  (let ((key (effective-persona-key session))
        (changed nil))
    (ensure-agent-persona-section agent (deployment-persona-prefix backend))
    (bt:with-lock-held (*agent-persona-lock*)
      (let ((old (gethash agent *agent-personas* :none)))
        (setf (gethash agent *agent-personas*) key)
        (setf changed (not (eql old key)))))
    ;; 先放 agent 锁再拿状态锁：状态那边会反过来拿 agent 锁（装配时取前缀），
    ;; 交错持锁会死锁。
    (when (and changed (boundp '*status-identity-lock*))
      (bt:with-lock-held (*status-identity-lock*)
        (remhash session *status-identity-cache*)))
    key))

(defun install-persona-shadow (backend ctx)
  "在树根 CTX 上挂 `agent/created` 监听：每个 agent 建出来就装它的 persona section。

注册发生在 agent 创建时（而不是第一回合），状态栏装配 prompt 时不会和注册抢注册表；
换身份只改 `*AGENT-PERSONAS*`，不再改 section。
"
  (eikonal.harness.api:on-event
   ctx 'agent/created
   (lambda (payload)
     (let ((agent (getf payload :agent)))
       (when agent
         (ensure-agent-persona-section agent (deployment-persona-prefix backend)))))
   :prepend t))
