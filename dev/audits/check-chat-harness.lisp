;;; dsh 后端的审计（同进程接 dsh 的 minimal driver，不开窗、不连网）。
;;;
;;;   sbcl --non-interactive --load check-chat-harness.lisp
;;;
;;; 它证明的是**接线**：一个工作目录只装一棵树、一次对话一个 agent、一次回合的记录被
;;; 翻成聊天消息、多轮不会把前面的答复重复记一遍。模型那一侧用 dsh 自己的脚本化接缝
;;; （LLM-REGISTER-ADAPTER）顶替，所以不碰网络、不要凭据。真跑模型需要 DEEPSEEK_API_KEY。
;;;
;;; 这一份要拉进 dsh 的整棵依赖（50 来个系统），所以它与 check-chat.lisp 分开。
(cl:in-package #:cl-user)
;; 脚本按设计跑在 CL-USER（包内昵称在这里不存在，符号一律写真名）
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.chat.harness" :silent t))

(load (merge-pathnames "audit-support.lisp" *load-truename*))

;;; ---------------------------------------------------------------------------
;;; 状态栏的身份短标签
;;; ---------------------------------------------------------------------------
;;;
;;; harness 自带的通用 persona 是「You are a coding agent powered by the {{model}}
;;; model.」。它被截成 16 个字之后是「coding agent pow…」，回合一开始、agent 建出来
;;; 那一秒状态栏就从「助手」跳成这句英文残句（用户 2026-10-23 报的就是它）。eikonal
;;; 现在把默认人设换成「You are a Lisp master.」，所以这一条还要照原样显示。

(check "eikonal 的默认人设显示为 Lisp master"
       (string= "Lisp master"
                (eikonal.chat.harness::status-identity-label
                 "You are a Lisp master.")))
(check "通用 persona 折回「助手」（不再是 coding agent pow…）"
       (string= "助手"
                (eikonal.chat.harness::status-identity-label
                 "You are a coding agent powered by the deepseek-v4-flash model.")))
(check "带工作目录后缀的 coding assistant 也折回「助手」"
       (string= "助手"
                (eikonal.chat.harness::status-identity-label
                 (concatenate
                  'string
                  "You are a coding assistant powered by the deepseek-v4-pro model. "
                  "Your working directory is {{cwd}}."))))
(check "自定义人设照旧显示人设本身"
       (string= "资深系统工程师，回答很短"
                (eikonal.chat.harness::status-identity-label
                 "你是一名资深系统工程师，回答很短。")))
(check "自定义人设里碰巧出现的 powered by 不被当成模型尾巴"
       (string= "engineer powered…"
                (eikonal.chat.harness::status-identity-label
                 "You are an engineer powered by curiosity.")))

;;; ---------------------------------------------------------------------------
;;; dsh 那一侧：一个照剧本回答的 adapter
;;; ---------------------------------------------------------------------------
;;;
;;; 剧本的一项是一条流式回复的完整分片序列（与 dsh 自己的测试夹具同形）。adapter 每被
;;; 调用一次就取走一条，取空了就报错。

(defun text-response (text &optional usage)
  "一条只含正文的脚本回复：块开始、逐字增量、块结束、用量、收尾。

USAGE 是这条回复报的用量样本，默认只有输入与输出两项 —— dsh 的 token-meter 对**不完整**
的样本一律不给账（见它的 TURN-USAGE：少了精确的 TOTAL、又没同时给出缓存读写，整个不算），
所以验「用量记到会话上」那条断言用一条完整的样本（见下面第一轮的调用）。"
  (let ((chunks (list (list :type :block-start :index 0 :block-type :text))))
    (loop for character across text
          do (setf chunks
                   (append chunks
                           (list (list :type :text-delta :index 0 :text (string character))))))
    (coerce (append chunks
                    (list (list :type :block-end :index 0
                                :block (list :type :text :text text))
                          (list :type :usage
                                :usage (or usage
                                           (list :input-tokens 10
                                                 :output-tokens (length text))))
                          (list :type :finish :reason (list :kind :stop))))
            'vector)))

(defclass scripted-adapter (eikonal.harness.llm.llm:llm-adapter)
  ((script :initarg :script :accessor scripted-adapter-script)))

(defmethod eikonal.harness.llm.llm:adapter-stream ((adapter scripted-adapter) options &key on-chunk)
  (declare (ignore options on-chunk))
  (or (pop (scripted-adapter-script adapter))
      (error "脚本化 adapter 的剧本用完了")))

;;; ---------------------------------------------------------------------------
;;; 工作目录与后端
;;; ---------------------------------------------------------------------------

(defparameter *workspace* #p"/tmp/eikonal-chat-audit/harness-project/")
(ensure-directories-exist *workspace*)

(defparameter *backend*
  ;; 显式 pin 成 minimal：这一节验的就是最小树（见文件头），也免得默认改成 standard 之后
  ;; standard 树往真的 ~/.dsh 写会话/存储（standard 那一节自己把 HOME 指到临时目录）。
  (make-instance 'eikonal.chat.harness:harness.chat.backend
                 :profile :minimal
                 :config-overrides (list :provider "scripted" :model "scripted")))

(defparameter *session*
  (eikonal.chat:make-chat-session :anchor *workspace* :backend *backend*))

(eikonal.chat:chat-backend-open *backend* *session*)

(let ((ctx (eikonal.chat.harness:harness.chat.backend.context *backend* *session*)))
  (check "为工作目录装好了一棵树，拿到了根上下文" (not (null ctx)))
  (check "默认后端换成了 dsh"
         (string= (eikonal.chat:chat-backend-name (eikonal.chat:default-chat-backend)) "harness"))
  (check "一个工作目录只装一棵树（deployment 表只有一项）"
         (= (hash-table-count (eikonal.chat.harness:harness.chat.backend.deployments *backend*)) 1)
         (format nil "~a 项"
                 (hash-table-count (eikonal.chat.harness:harness.chat.backend.deployments *backend*))))
  (check "一次对话一个 agent"
         (= (hash-table-count (eikonal.chat.harness:harness.chat.backend.agents *backend*)) 1))
  ;; 同一个工作目录的第二次对话复用同一棵树、另起一个 agent。
  (let ((second (eikonal.chat:make-chat-session :anchor *workspace* :backend *backend*)))
    (eikonal.chat:chat-backend-open *backend* second)
    (check "第二个会话复用同一棵树（还是一棵）"
           (= (hash-table-count (eikonal.chat.harness:harness.chat.backend.deployments *backend*)) 1))
    (check "第二个会话有自己的 agent"
           (= (hash-table-count (eikonal.chat.harness:harness.chat.backend.agents *backend*)) 2))
    (check "同一个项目的两个会话拿到的是同一个上下文"
           (eq ctx (eikonal.chat.harness:harness.chat.backend.context *backend* second)))
    ;; 关掉一条会话会释放它那条 agent（开新对话用），共享的那棵树不拆。
    (eikonal.chat:chat-backend-close *backend* second)
    (check "CHAT-BACKEND-CLOSE 丢掉这个会话的 agent"
           (= (hash-table-count (eikonal.chat.harness:harness.chat.backend.agents *backend*)) 1))
    (check "关会话不拆共享的那棵树（还是一棵）"
           (= (hash-table-count (eikonal.chat.harness:harness.chat.backend.deployments *backend*)) 1)))
  ;; 把脚本化 adapter 注册进那棵树 —— dsh 自己的测试接缝。
  (eikonal.harness.llm.llm:llm-register-adapter
   ctx (list "scripted")
   (make-instance 'scripted-adapter
                  :script (list (text-response "第一答"
                                               ;; 完整样本：精确的 total，缓存读写也都在
                                               ;; ——缺一项 token-meter 就不给账。
                                               (list :input-tokens 10 :output-tokens 3
                                                     :cache-read-tokens 0
                                                     :cache-write-tokens 0
                                                     :total-tokens 13))
                                (text-response "第二答")
                                (text-response "第三答")))))

;;; ---------------------------------------------------------------------------
;;; 一个回合
;;; ---------------------------------------------------------------------------

(eikonal.chat:chat-send *session* "你好")

(check "一个回合记下用户那条 + 模型那条"
       (let ((messages (eikonal.chat:chat-session-messages *session*)))
         (and (= (length messages) 2)
              (eq (eikonal.chat:chat-message-role (first messages)) :user)
              (string= (eikonal.chat:chat-message-text (second messages)) "第一答")))
       (format nil "~a 条: ~a"
               (length (eikonal.chat:chat-session-messages *session*))
               (mapcar #'eikonal.chat:chat-message-text
                       (eikonal.chat:chat-session-messages *session*))))

(check "模型那条是助手身份、正文类、不是错误"
       (let ((answer (second (eikonal.chat:chat-session-messages *session*))))
         (and (eq (eikonal.chat:chat-message-role answer) :assistant)
              (eq (eikonal.chat:chat-message-kind answer) :text)
              (null (eikonal.chat:chat-message-error-p answer)))))

;;; 回合的 token 用量：dsh 的 token-meter 从这一回合自己的事件折算（见 HARNESS.LISP 的
;;; NOTE-TURN-USAGE），面板底下那行状态在回合结束时显示它。剧本那条回复报了
;;; `:input-tokens 10' 与 `:output-tokens (length "第一答")' = 3。
(check "回合的 token 用量记到了会话上（面板底下那行状态画的就是它）"
       (let ((usage (eikonal.chat:chat-session-turn-usage *session*)))
         (and usage
              (= 10 (getf usage :uncached-input-tokens))
              (= 3 (getf usage :output-tokens))
              (= 13 (getf usage :total-tokens))))
       (format nil "~s" (eikonal.chat:chat-session-turn-usage *session*)))

(check "回合的耗时也记下来了"
       (let ((elapsed (eikonal.chat:chat-session-turn-elapsed *session*)))
         (and elapsed (>= elapsed 0))))

;;; 第二轮：`since` 从上一轮之后算起，所以旧的答复不会被重复记一遍。
(eikonal.chat:chat-send *session* "再问一句")

(check "第二轮之后是四条（不是把第一答又记了一遍）"
       (let ((messages (eikonal.chat:chat-session-messages *session*)))
         (and (= (length messages) 4)
              (string= (eikonal.chat:chat-message-text (third messages)) "再问一句")
              (string= (eikonal.chat:chat-message-text (fourth messages)) "第二答")))
       (format nil "~a 条: ~a"
               (length (eikonal.chat:chat-session-messages *session*))
               (mapcar #'eikonal.chat:chat-message-text
                       (eikonal.chat:chat-session-messages *session*))))

;;; 第三轮用掉脚本最后一条；第四轮脚本空了，adapter 报错 —— 这种「回合没有任何可渲染
;;; 产出」的失败原来在面板上完全看不见（只剩用户那一句，像消息没发出去），现在落成
;;; 一条 :error 消息。
(eikonal.chat:chat-send *session* "第三问")
(check "第三轮用掉脚本最后一条，排在第六个"
       (string= "第三答"
                (eikonal.chat:chat-message-text
                 (nth 5 (eikonal.chat:chat-session-messages *session*))))
       (format nil "~s"
               (mapcar #'eikonal.chat:chat-message-text
                       (eikonal.chat:chat-session-messages *session*))))
(let ((replies (eikonal.chat:chat-send *session* "第四问")))
  (check "脚本用完后失败的一回合落成一条 :error 消息（不再静默无响应）"
         (and (= (length replies) 1)
              (eq (eikonal.chat:chat-message-kind (first replies)) :error)
              (eikonal.chat:chat-message-error-p (first replies)))
         (format nil "~s"
                 (mapcar (lambda (message)
                           (list (eikonal.chat:chat-message-kind message)
                                 (eikonal.chat:chat-message-text message)))
                         replies))))

;;; ---------------------------------------------------------------------------
;;; 拆树
;;; ---------------------------------------------------------------------------

(eikonal.chat.harness:harness.chat.backend.stop *backend*)

(check "拆过之后 deployment 表空了（临时文件随之删掉）"
       (zerop (hash-table-count (eikonal.chat.harness:harness.chat.backend.deployments *backend*))))

(defun tool-call-response (call-id name args)
  "一条要调用工具 NAME（参数 ARGS）的脚本回复（与 dsh 自己的测试夹具同形）。"
  (let ((arguments (eikonal.harness.util.json:json-stringify args)))
    (coerce (list (list :type :block-start :index 0 :block-type :tool-call)
                  (list :type :tool-call-delta :index 0
                        :id call-id :name name :arguments-delta (subseq arguments 0 5))
                  (list :type :tool-call-delta :index 0 :id call-id
                        :arguments-delta (subseq arguments 5))
                  (list :type :block-end :index 0
                        :block (list :type :tool-call :id call-id :name name
                                     :arguments arguments))
                  (list :type :usage :usage (list :input-tokens 10 :output-tokens 5))
                  (list :type :finish :reason (list :kind :tool-calls)))
            'vector)))

;;; ---------------------------------------------------------------------------
;;; standard 档：同一套回合机制驱动 standard 树（dsh 的「标准模式」）
;;; ---------------------------------------------------------------------------
;;;
;;; 这里不重跑 minimal 那一套，只验「换一档装树，一个回合照样跑得通」。standard 树比
;;; minimal 树大得多（standard 档的 host 面 + agent 面），装树那一步也就多花一点时间。

(defparameter *standard-workspace* #p"/tmp/eikonal-chat-audit/harness-standard-project/")
(ensure-directories-exist *standard-workspace*)

(defparameter *standard-backend*
  (make-instance 'eikonal.chat.harness:harness.chat.backend
                 :profile :standard
                 ;; standard 树里有会写 HOME 的行（会话持久化等）；审计把 HOME 指到临时
                 ;; 目录，不去动真的 ~/.dsh。
                 :config-overrides (list :provider "scripted" :model "scripted"
                                         :home (namestring (uiop:temporary-directory)))))

(check "显式 :PROFILE :STANDARD 记在后端上"
       (eq :standard (eikonal.chat.harness:harness.chat.backend.profile *standard-backend*)))

(defparameter *standard-session*
  (eikonal.chat:make-chat-session :anchor *standard-workspace* :backend *standard-backend*))

(eikonal.chat:chat-backend-open *standard-backend* *standard-session*)

(let ((deployment (gethash (namestring *standard-workspace*)
                           (eikonal.chat.harness:harness.chat.backend.deployments *standard-backend*))))
  (check "standard 档装出了自己的树（根上下文在，profile 记着）"
         (and deployment
              (not (null (getf deployment :ctx)))
              (eq :standard (getf deployment :profile)))
         (format nil "deployment profile=~s" (and deployment (getf deployment :profile))))
  (check "CHAT-BACKEND-OPEN 之后「正在打开」的引用已经放掉"
         (and deployment (zerop (getf deployment :opening 0)))
         (format nil ":OPENING = ~s" (and deployment (getf deployment :opening))))
  (let ((ctx (getf deployment :ctx)))
    (check "standard 树（含 eikonal 补挂的行）没有 inactive"
           (null (eikonal.harness.boot.standard-driver:audit-tree ctx))
           (format nil "inactive=~s"
                   (mapcar (lambda (failure)
                             (eikonal.harness.boot.standard-driver::%inactive-text failure))
                           (eikonal.harness.boot.standard-driver:audit-tree ctx))))
    ;; eikonal 不再往 system prompt 里塞自己的两段说明（「第一句先给总结」与
    ;; 「改文件前先 read」）。这里确认装好的 prompt section 里没有它们 —— **不调
    ;; RENDER-PROMPT**：那一步要给 persona 的 `{{model}}` 插值（变量由真回合提供），
    ;; 这里只看 section 表。
    (let* ((registry (cordis:context-get
                      ctx eikonal.harness.core.system-prompt:+system-prompt-service-name+))
           (sections (and registry
                          (getf (eikonal.harness.core.system-prompt:system-prompt-assemble registry ctx)
                                :sections))))
      (flet ((section-text (name)
               (loop for section across (or sections #())
                     when (string= (getf section :name) name)
                       return (let ((text (getf section :text)))
                                (if (functionp text) (funcall text nil) text)))))
        (check "system prompt 不再挂 eikonal 私有的两段"
               (and sections
                    (null (section-text "eikonal:reply-summary-first"))
                    (null (section-text "eikonal:tool-usage-guidance"))))
        (check "system prompt 的 persona 是 Lisp master"
               (string= "You are a Lisp master."
                        (section-text "deployment:persona-prefix")))
        (check "system prompt 挂上了 eikonal 自己的界面上下文（不是 web-surface）"
               (let ((text (section-text "app:eikonal-surface")))
                 (and (stringp text)
                      (search "Eikonal editor" text)
                      (null (section-text "app:web-surface")))))
        (check "system prompt 每一回合都说明 eikonal 在开发阶段"
               (let ((text (section-text "app:eikonal-surface")))
                 (and (stringp text)
                      (search "development stage" text)
                      (search "work in progress" text))))))
    ;; delegation：标准档通过 EXTRA-ROWS 补挂 subagent 一族，模型应能在根工具表里看到它们。
    (let* ((tools (cordis:context-get
                   ctx eikonal.harness.core.tools:+tool-runtime-service-name+))
           (names (and tools
                       (map 'list (lambda (schema) (getf schema :name))
                            (eikonal.harness.core.tools:tool-runtime-schemas tools)))))
      (let* ((runtime (cordis:context-get ctx eikonal.harness.subagent.subagent:+subagents-service-name+))
             (providers (and runtime
                             (eikonal.harness.subagent.subagent::subagent-runtime-provider-order
                              runtime))))
        (check "standard 档的 subagent provider（spawn / fork）已注册"
               (and (member "spawn" providers :test #'equal)
                    (member "fork" providers :test #'equal))
               (format nil "providers=~s" providers)))
      (check "standard 档的委派工具已挂上（subagent / fork / control / list / workflow）"
             (every (lambda (name) (member name names :test #'string=))
                    '("subagent" "subagent-fork" "send-message" "interrupt-agent"
                      "list-agents" "workflow"))
             (format nil "tools=~s" names)))
    ;; 界面上下文是动态的：给一个假编辑器桥，确认它把当前缓冲区与未保存状态说清楚。
    (let ((eikonal.chat:*editor-bridge*
            (eikonal.chat:make-editor-bridge
             :list-buffers (lambda ()
                             (list (list :name "a.lisp" :path "/tmp/a.lisp"
                                         :modified t :current t)
                                   (list :name "b.lisp" :path "/tmp/b.lisp"
                                         :modified nil :current nil)))
             :current-buffer (lambda ()
                               (list :name "a.lisp" :path "/tmp/a.lisp"
                                     :modified t :current t)))))
      (let ((text (eikonal.chat.harness::eikonal-surface-text nil)))
        (check "eikonal 界面上下文说出当前缓冲区、未保存、编辑器工具"
               (and (search "a.lisp" text)
                    (search "unsaved" text)
                    (search "editor-edit" text)
                    (search "2 buffers" text)
                    (null (search "http" text))))
        (check "delegation 行按 id 去重（重复安装不叠加）"
               (let ((config (list :extra-rows nil)))
                 (eikonal.chat.harness::install-delegation-rows config)
                 (eikonal.chat.harness::install-delegation-rows config)
                 (= (+ (length eikonal.chat.harness::+delegation-rows+)
                       (length eikonal.chat.harness::+workflow-rows+))
                    (length (getf config :extra-rows)))))))
    (eikonal.harness.llm.llm:llm-register-adapter
     ctx (list "scripted")
     (make-instance 'scripted-adapter
                    :script (list (text-response "标准档答一")
                                  ;; 第一回合收尾时 session-title-llm 也会走同一个 adapter。
                                  (text-response "会话标题")
                                  (tool-call-response
                                   "w1" "workflow"
                                   (list "name" "demo"
                                         "steps"
                                         (vector (list "prompt" "Say one" "label" "one")
                                                 (list "prompt" "Say two" "label" "two"))))
                                  (text-response "step one output")
                                  (text-response "step two output")
                                  (text-response "workflow done"))))
    (eikonal.chat:chat-send *standard-session* "标准档你好")
    (check "standard 档一个回合也回得来"
           (let ((messages (eikonal.chat:chat-session-messages *standard-session*)))
             (and (= (length messages) 2)
                  (eq (eikonal.chat:chat-message-role (second messages)) :assistant)
                  (string= "标准档答一" (eikonal.chat:chat-message-text (second messages)))))
           (format nil "~s"
                   (mapcar #'eikonal.chat:chat-message-text
                           (eikonal.chat:chat-session-messages *standard-session*))))
    ;; 真正跑一次 workflow：父回合先要工具，两个 step 各起一个 fresh subagent，最后父回合
    ;; 收尾。脚本读取顺序是父 tool-call -> 子 1 -> 子 2 -> 父最终回答。
    (eikonal.chat:chat-send *standard-session* "跑一个小 workflow")
    (let* ((messages (eikonal.chat:chat-session-messages *standard-session*))
           (call (find "workflow" messages
                       :key (lambda (message)
                              (and (eq (eikonal.chat:chat-message-kind message)
                                       :tool-call)
                                   (eikonal.chat:chat-message-tool-name message)))
                       :test #'string=))
           (result (and call
                        (find :tool-result messages
                              :key #'eikonal.chat:chat-message-kind
                              :test #'eq)))
           (text (and result (eikonal.chat:chat-message-text result))))
      (check "workflow 的 use_previous 能显式关掉（不是把 JSON false 当缺省）"
             (let ((off (eikonal.chat.harness::%workflow-step-value
                         (list "prompt" "x" "use_previous" nil)))
                   (on (eikonal.chat.harness::%workflow-step-value
                        (list "prompt" "x"))))
               (and (null (getf off :use-previous))
                    (getf on :use-previous))))
      (check "workflow 工具真的跑起来了（结果里有两步与两个子代理的文本）"
             (and call result text
                  (search "Step 1 (one)" text)
                  (search "step one output" text)
                  (search "Step 2 (two)" text)
                  (search "step two output" text))
             (format nil "text=~s" text))
      (check "workflow 跑完后父回合继续收尾"
             (string= "workflow done"
                      (eikonal.chat:chat-message-text (first (last messages))))))
    ;; 新那条「回合没正常收尾」的错误分支不能在健康回合上误报：正常收尾的回合里，每个工具
    ;; 调用都有结果（或者压根没有工具调用），`UNCLOSED-TURN-STALLED-TOOL` 必须给 NIL。
    (let* ((agent (eikonal.chat.harness::backend-agent
                   *standard-backend* *standard-session*))
           (agent-ctx (and agent (eikonal.harness.core.agent:agent-ctx agent)))
           (tools (and agent-ctx
                       (cordis:context-get
                        agent-ctx eikonal.harness.core.tools:+tool-runtime-service-name+)))
           (names (and tools
                       (map 'list (lambda (schema) (getf schema :name))
                            (eikonal.harness.core.tools:tool-runtime-schemas
                             tools agent)))))
      (check "该 agent 自己的工具表里也看得到委派工具与 workflow"
             (and (member "subagent" names :test #'string=)
                  (member "subagent-fork" names :test #'string=)
                  (member "list-agents" names :test #'string=)
                  (member "workflow" names :test #'string=))
             (format nil "agent tools=~s" names)))
    (check "正常收尾的回合不报「挂着没答的工具调用」（新分支不误报）"
           (null (eikonal.chat.harness::unclosed-turn-stalled-tool
                  (eikonal.harness.core.agent:agent-session
                   (eikonal.chat.harness::backend-agent *standard-backend* *standard-session*))
                  0)))))

;;; ---------------------------------------------------------------------------
;;; 身份（persona）：显式 > 当前页面 > 部署默认，走 agent 作用域的 section 影子
;;; ---------------------------------------------------------------------------

(let* ((backend *standard-backend*)
       (session *standard-session*)
       (agent (eikonal.chat.harness::backend-agent backend session))
       (ctx (and agent (eikonal.harness.core.agent:agent-ctx agent))))
  (when (and agent ctx)
    (setf (eikonal.chat:chat-session-persona session) :writing)
    (eikonal.chat.harness::apply-session-persona backend session agent)
    (check "显式身份写进 agent 的 persona section"
           (string= "writing"
                    (eikonal.chat.harness::status-persona-text ctx agent))
           (eikonal.chat.harness::status-persona-text ctx agent))
    (setf (eikonal.chat:chat-session-persona session) nil
          (eikonal.chat:chat-session-page-persona session) :math)
    (eikonal.chat.harness::apply-session-persona backend session agent)
    (check "没有显式选择时按当前页面推身份"
           (string= "math"
                    (eikonal.chat.harness::status-persona-text ctx agent))
           (eikonal.chat.harness::status-persona-text ctx agent))
    (setf (eikonal.chat:chat-session-page-persona session) nil)
    (eikonal.chat.harness::apply-session-persona backend session agent)
    (check "都推不出时回部署默认（Lisp master）"
           (string= "Lisp master"
                    (eikonal.chat.harness::status-persona-text ctx agent))
           (eikonal.chat.harness::status-persona-text ctx agent))))

(eikonal.chat.harness:harness.chat.backend.stop *standard-backend*)
(check "standard 档拆过之后 deployment 表空了"
       (zerop (hash-table-count
               (eikonal.chat.harness:harness.chat.backend.deployments *standard-backend*))))

;;; ---------------------------------------------------------------------------
;;; 每条消息自己的耗时（折叠框上写的「（2.3 秒）」）
;;; ---------------------------------------------------------------------------
;;;
;;; 工具那两条要等结果回来才算得出耗时（见 HARNESS.LISP 的 TURN-ROW-DURATIONS），所以这里必须
;;; 真跑一次工具。最小树只有 bash，而它要一个 pty；没有 pty 的宿主就跳过这一节（与 dsh
;;; 自己的测试夹具同一规矩，见它的 PTY-AVAILABLE-P）。

(defun pty-available-p ()
  "这个宿主能不能开一个 pty 主设备（bash 工具要在它上面起 shell）。"
  (handler-case
      (let ((fd (sb-posix:open "/dev/ptmx" sb-posix:o-rdwr)))
        (sb-posix:close fd)
        t)
    (error () nil)))

(if (not (pty-available-p))
    (format t "~&@@@ 跳过「每条消息自己的耗时」（这个宿主开不了 /dev/ptmx）~%")
    (let* ((workspace #p"/tmp/eikonal-chat-audit/harness-timing/")
           (backend (make-instance 'eikonal.chat.harness:harness.chat.backend
                                   :profile :minimal
                                   :config-overrides (list :provider "scripted"
                                                           :model "scripted")))
           (session (eikonal.chat:make-chat-session :anchor workspace :backend backend)))
      (ensure-directories-exist workspace)
      (eikonal.chat:chat-backend-open backend session)
      (let ((ctx (eikonal.chat.harness:harness.chat.backend.context backend session)))
        (eikonal.harness.llm.llm:llm-register-adapter
         ctx (list "scripted")
         (make-instance 'scripted-adapter
                        :script (list (tool-call-response "t1" "bash"
                                                          (list "command" "echo timing-ok"))
                                      (text-response "工具跑完了"))))
        (eikonal.chat:chat-send session "跑一下")
        (let* ((messages (eikonal.chat:chat-session-messages session))
               (tool-call (find :tool-call messages
                                :key #'eikonal.chat:chat-message-kind))
               (tool-result (find :tool-result messages
                                  :key #'eikonal.chat:chat-message-kind))
               (answer (first (last messages)))
               (call-duration (and tool-call
                                   (eikonal.chat:chat-message-duration tool-call))))
          (check "工具调用那条算出了自己的耗时（一个非负的秒数）"
                 (and call-duration (realp call-duration) (>= call-duration 0))
                 (format nil "~s" call-duration))
          (check "工具结果那条写的是同一个耗时"
                 (eql call-duration
                      (eikonal.chat:chat-message-duration tool-result)))
          (check "正文那条没有耗时（它跟时间无关）"
                 (null (eikonal.chat:chat-message-duration answer)))))
      (eikonal.chat.harness:harness.chat.backend.stop backend)))

;;; ---------------------------------------------------------------------------
;;; C-c C-c：请求打断一个正在跑的回合
;;; ---------------------------------------------------------------------------
;;;
;;; 这里复刻 dsh 自己的 `acting-call` 夹具：模型这一趟自己按 C-c C-c，然后交一条**不会
;;; 被消费**的回复（abort 已经立起来，驱动在消费它之前就抛了）。于是整条路走通：
;;; `CHAT-INTERRUPT-TURN' → dsh 的 `AGENT-CANCEL' → 回合以 `:aborted' 收尾 → 面板落一条
;;; 打断说明（而不是那条「没有产出任何内容」的通用错误）。

(defclass interrupting-adapter (eikonal.harness.llm.llm:llm-adapter)
  ((backend :initarg :backend :accessor interrupting-adapter-backend)
   (%session :initarg :session :accessor interrupting-adapter-session)
   (result :initform nil :accessor interrupting-adapter-result)))

(defmethod eikonal.harness.llm.llm:adapter-stream ((adapter interrupting-adapter) options &key on-chunk)
  (declare (ignore options on-chunk))
  (setf (interrupting-adapter-result adapter)
        (eikonal.chat:chat-interrupt-turn (interrupting-adapter-session adapter)))
  (text-response "这一条不该被消费"))

(let* ((workspace #p"/tmp/eikonal-chat-audit/harness-interrupt/")
       (backend (make-instance 'eikonal.chat.harness:harness.chat.backend
                               :profile :minimal
                               :config-overrides (list :provider "scripted"
                                                       :model "scripted")))
       (session (eikonal.chat:make-chat-session :anchor workspace :backend backend)))
  (ensure-directories-exist workspace)
  (eikonal.chat:chat-backend-open backend session)
  (let* ((ctx (eikonal.chat.harness:harness.chat.backend.context backend session))
         (adapter (make-instance 'interrupting-adapter :backend backend :session session)))
    (eikonal.harness.llm.llm:llm-register-adapter ctx (list "scripted") adapter)
    (check "空闲时请求打断给 NIL（后端知道没有回合可打断）"
           (null (eikonal.chat:chat-backend-interrupt backend session)))
    (eikonal.chat:chat-send session "打断我")
    (check "回合里按 C-c C-c：请求被接下" (interrupting-adapter-result adapter))
    (check "打断的回合以 :idle 收尾"
           (eq (eikonal.chat:chat-session-state session) :idle))
    (check "会话上的「已请求打断」记号立起来了"
           (eikonal.chat:chat-session-interrupt-requested-p session))
    (let ((messages (eikonal.chat:chat-session-messages session)))
      (check "被打断的回合落了用户那条 + 一条打断说明（不是「没有产出」那种错误）"
             (and (= (length messages) 2)
                  (eq (eikonal.chat:chat-message-kind (second messages)) :interrupt)
                  (string= "这一回合被打断了。"
                           (eikonal.chat:chat-message-text (second messages))))
             (format nil "~s"
                     (mapcar (lambda (message)
                               (list (eikonal.chat:chat-message-kind message)
                                     (eikonal.chat:chat-message-text message)))
                             messages))))
    (check "回合收尾后那张「请求打断过」的表清空了"
           (zerop (hash-table-count
                   (eikonal.chat.harness::harness.chat.backend.interrupts backend)))))
  (eikonal.chat.harness:harness.chat.backend.stop backend))

;;; ---------------------------------------------------------------------------
;;; 「上下文」的接线：模型报了 contextWindow，回合收尾记下 (:USED … :WINDOW …)
;;; ---------------------------------------------------------------------------
;;;
;;; 分子是**最后一次请求**的 prompt 侧 token（见 HARNESS.LISP 的 TURN-LAST-PROMPT-TOKENS）；
;;; 这里用一个会报 `:context-window' 的 adapter 把整条接线跑一遍。
;;;
;;; 还要跑**第二回合**：dsh 只在上下文变了时才发 `:request/context'，一次会话通常只有
;;; 开头那一条，第二回合的 turn/start…turn/end 之间一条都没有。窗口要是只在本回合的事件
;;; 里找，「上下文」就会只在每个会话的第一回合显示一次（用户 2026-10-19 报的
;;; 「现在没有显示上下文了」）。下面顺带断言 dsh 真的只发了一条，证明第二次能记下来靠
;;; 的是会话级的回退。

(defclass context-scripted-adapter (scripted-adapter) ())

(defmethod eikonal.harness.llm.llm:adapter-resolve-model ((adapter context-scripted-adapter)
                                              provider model &optional signal)
  (declare (ignore adapter signal))
  (list :provider provider :id model :name model
        :context (list :context-window 128000)))

(let* ((workspace #p"/tmp/eikonal-chat-audit/harness-context/")
       (backend (make-instance 'eikonal.chat.harness:harness.chat.backend
                               :profile :minimal
                               :config-overrides (list :provider "scripted-context"
                                                       :model "scripted")))
       (session (eikonal.chat:make-chat-session :anchor workspace :backend backend)))
  (ensure-directories-exist workspace)
  (eikonal.chat:chat-backend-open backend session)
  (let ((ctx (eikonal.chat.harness:harness.chat.backend.context backend session)))
    (eikonal.harness.llm.llm:llm-register-adapter
     ctx (list "scripted-context")
     (make-instance 'context-scripted-adapter
                    :script (list (text-response
                                   "答"
                                   ;; 完整样本：输入 100 + 缓存读 400 + 缓存写 50 = prompt 550。
                                   (list :input-tokens 100 :output-tokens 5
                                         :cache-read-tokens 400
                                         :cache-write-tokens 50
                                         :total-tokens 555))
                                  (text-response
                                   "再答"
                                   ;; 第二回合的样本：输入 200 + 缓存读 300 = prompt 500。
                                   (list :input-tokens 200 :output-tokens 5
                                         :cache-read-tokens 300
                                         :total-tokens 505)))))
    (eikonal.chat:chat-send session "你好")
    (check "模型报了窗口：上下文记成「最后一次请求的 prompt 侧 token / 窗口」"
           (equal (list :used 550 :window 128000)
                  (eikonal.chat:chat-session-turn-context session))
           (format nil "~s" (eikonal.chat:chat-session-turn-context session)))
    (eikonal.chat:chat-send session "再来")
    (let* ((agent (eikonal.chat.harness::backend-agent backend session))
           (harness.session (eikonal.harness.core.agent:agent-session agent))
           (context-events (count :request/context
                                  (eikonal.harness.core.session:session-events harness.session)
                                  :key #'eikonal.harness.core.session:event-type)))
      (check "第二回合 dsh 没有再发 request/context（窗口只能从会话里回退）"
             (= 1 context-events)
             (format nil "~d 条" context-events))
      (check "第二回合照样记下上下文（窗口回退到会话开头那条）"
             (equal (list :used 500 :window 128000)
                    (eikonal.chat:chat-session-turn-context session))
             (format nil "~s" (eikonal.chat:chat-session-turn-context session)))))
  (eikonal.chat.harness:harness.chat.backend.stop backend))

;;; ---------------------------------------------------------------------------
;;; 「上下文」的分子：最后一次请求，不是整回合合计
;;; ---------------------------------------------------------------------------
;;;
;;; 面板那行的「上下文」= 最后一次请求的 prompt 侧 token / 模型窗口。多步回合里每一步
;;; 都把整段对话重发一遍，token-meter 的回合合计（DERIVE-TURN-TOKEN-USAGE）是这些重发量
;;; 的总和 —— 拿它当分子会超过 100%（用户 2026-10-19 报的就是这个，见 §8）。

(let* ((step-1 (list :type :assistant/message
                     :data (list :turn 7 :step 1
                                 :usage (list :input-tokens 40000
                                              :output-tokens 500
                                              :cache-read-tokens 0
                                              :cache-write-tokens 0
                                              :total-tokens 40500))))
       (step-2 (list :type :assistant/message
                     :data (list :turn 7 :step 2
                                 :usage (list :input-tokens 60000
                                              :output-tokens 800
                                              :cache-read-tokens 0
                                              :cache-write-tokens 0
                                              :total-tokens 60800)))))
  (check "上下文分子取最后一次请求的 prompt（60k），不是两步合计（100k）"
         (eql 60000 (eikonal.chat.harness::turn-last-prompt-tokens
                     (list step-1 step-2)))
         (format nil "~s" (eikonal.chat.harness::turn-last-prompt-tokens
                           (list step-1 step-2))))
  (check "样本没有 TOTAL 时：输入 + 缓存读 + 缓存写"
         (eql 5300 (eikonal.chat.harness::turn-last-prompt-tokens
                    (list (list :type :assistant/message
                                :data (list :turn 7 :step 1
                                            :usage (list :input-tokens 5000
                                                         :output-tokens 100
                                                         :cache-read-tokens 200
                                                         :cache-write-tokens 100))))))
         (format nil "~s" (eikonal.chat.harness::turn-last-prompt-tokens
                           (list (list :type :assistant/message
                                       :data (list :turn 7 :step 1
                                                   :usage (list :input-tokens 5000
                                                                :output-tokens 100
                                                                :cache-read-tokens 200
                                                                :cache-write-tokens 100)))))))
  (check "没有带用量的事件：给 NIL（那行就不写上下文）"
         (null (eikonal.chat.harness::turn-last-prompt-tokens
                (list (list :type :turn/start :data (list :turn 7))
                      (list :type :step/start :data (list :turn 7 :step 1))))))
  (check "TOTAL 比输出还小（坏样本）：退回输入那一项，不写出负数"
         (eql 5000 (eikonal.chat.harness::turn-last-prompt-tokens
                    (list (list :type :assistant/message
                                :data (list :turn 7 :step 1
                                            :usage (list :input-tokens 5000
                                                         :output-tokens 9000
                                                         :total-tokens 100))))))))

;;; ---------------------------------------------------------------------------
;;; 没有 turn/end、却被后开的回合接手：说明要说得准
;;; ---------------------------------------------------------------------------
;;;
;;; 2026-10-23 15:14:52 那次：turn 18 第 36 步的模型请求还挂着，后台任务完成的自动通知
;;; 就开了 turn 19；turn 18 永远没有 turn/end，面板只落了句「没有正常收尾」，把「被谁接
;;; 走了」漏掉了。这里钉住判定与那两句说明。

(let ((session (eikonal.harness.core.session:session-create "audit-takeover")))
  (eikonal.harness.core.session:session-append session :turn/start (list :turn 18))
  (eikonal.harness.core.session:session-append session :step/start (list :turn 18 :step 36))
  (eikonal.harness.core.session:session-append session :turn/start (list :turn 19))
  (check "没有 turn/end、后面又开了 turn/start：认得出接手的是哪一回合"
         (eql 19 (eikonal.chat.harness::turn-taken-over-by session 0))
         (format nil "~s" (eikonal.chat.harness::turn-taken-over-by session 0)))
  (let ((note (eikonal.chat.harness::taken-over-turn-note 19)))
    (check "说明里写清接手的回合号，并说明后半段不会进聊天框"
           (and (search "回合 19" note)
                (search "不会进这个聊天框" note))
           note)))

(let ((session (eikonal.harness.core.session:session-create "audit-no-takeover")))
  (eikonal.harness.core.session:session-append session :turn/start (list :turn 7))
  (check "只有本回合的 turn/start：不算被接手"
         (null (eikonal.chat.harness::turn-taken-over-by session 0)))
  (check "这种情形仍旧用原来那句「没有正常收尾」"
         (search "没有正常收尾"
                 (eikonal.chat.harness::unclosed-turn-note "bash"))
         (eikonal.chat.harness::unclosed-turn-note "bash")))

;;; ---------------------------------------------------------------------------
;;; 事件驱动：ON-MESSAGE 那条路不再靠 0.3 秒轮询
;;; ---------------------------------------------------------------------------
;;;
;;; 最小树 + 脚本化 adapter 跑一个**带 ON-MESSAGE** 的回合：`session/event` 订阅在
;;; 事件到达时就把行交出去，收尾再补最后一拍。这里不验「多快」，只验那条路真的能交、
;;; 且交出去的消息不会收尾时重复记一遍（总数 = 用户那条 + 一条回答）。

(let* ((workspace #p"/tmp/eikonal-chat-audit/harness-stream/")
       (backend (make-instance 'eikonal.chat.harness:harness.chat.backend
                               :profile :minimal
                               :config-overrides (list :provider "scripted"
                                                       :model "scripted")))
       (session (eikonal.chat:make-chat-session :anchor workspace :backend backend))
       (seen '()))
  (ensure-directories-exist workspace)
  (eikonal.chat:chat-backend-open backend session)
  (let ((ctx (eikonal.chat.harness:harness.chat.backend.context backend session)))
    (eikonal.harness.llm.llm:llm-register-adapter
     ctx (list "scripted")
     (make-instance 'scripted-adapter
                    :script (list (text-response "事件流答")))))
  (let ((prompt (eikonal.chat:chat-begin-turn session "事件流")))
    (eikonal.chat:chat-finish-turn
     session prompt
     :on-message (lambda (message) (push message seen))))
  (check "ON-MESSAGE：事件驱动那条路交出了回答"
         (some (lambda (message)
                 (and (eq (eikonal.chat:chat-message-role message) :assistant)
                      (string= "事件流答" (eikonal.chat:chat-message-text message))))
               seen)
         (format nil "~s" (mapcar #'eikonal.chat:chat-message-text seen)))
  (check "ON-MESSAGE：交出去的消息没有在收尾时重复记一遍"
         (let ((messages (eikonal.chat:chat-session-messages session)))
           (and (= (length messages) 2)
                (eq (eikonal.chat:chat-message-role (second messages)) :assistant)
                (string= "事件流答" (eikonal.chat:chat-message-text (second messages)))))
         (format nil "~s"
                 (mapcar #'eikonal.chat:chat-message-text
                         (eikonal.chat:chat-session-messages session))))
  (eikonal.chat.harness:harness.chat.backend.stop backend))

;;; ---------------------------------------------------------------------------
;;; 锁的边界：装树锁不能和 AGENTS 表锁共用
;;; ---------------------------------------------------------------------------
;;;
;;; 装树（读配置、起服务、注册工具）可能好几秒。以前整段拿着 BACKEND 的锁，而
;;; CHAT-BACKEND-STATUS 每 0.25 秒从 frame 线程读 AGENTS 表用同一把锁：首次发送时
;;; 窗口会卡在装树上、C-c C-c 也进不来。这里在「装树锁」被持有期间读 AGENTS，
;;; 必须立刻返回。

(let ((backend (make-instance 'eikonal.chat.harness:harness.chat.backend
                              :profile :minimal)))
  (check "装树锁与 AGENTS 表锁是两把"
         (not (eq (eikonal.chat.harness::harness.chat.backend.lock backend)
                  (eikonal.chat.harness::harness.chat.backend.deployment-lock
                   backend))))
  (bt:with-lock-held ((eikonal.chat.harness::harness.chat.backend.deployment-lock
                       backend))
    (check "装树锁被持有期间读 AGENTS 不阻塞"
           (null (eikonal.chat.harness::backend-agent backend nil)))))

;;; ---------------------------------------------------------------------------
;;; 回合跑着时目标 / 计划命令必须拒绝（2026-11-16 全量审查回归）
;;; ---------------------------------------------------------------------------
;;;
;;; %COMMAND-AGENT 原先把「取现成 agent」放在 `or` 第一支：回合跑着时 agent 一定
;;; 非 NIL，`:running` 的拒绝根本走不到；就算走到，`or` 也会把第二值丢掉。这里直接
;;; 塞一个假 agent 并把会话置成 :RUNNING，断言命令泛函给的是「等它答完」而不是去写
;;; 会话日志。

(let* ((backend (make-instance 'eikonal.chat.harness:harness.chat.backend
                               :profile :minimal))
       (session (eikonal.chat:make-chat-session)))
  (setf (eikonal.chat:chat-session-state session) :running)
  (setf (eikonal.chat.harness::backend-agent backend session) :fake-agent)
  (multiple-value-bind (agent state)
      (eikonal.chat.harness::%command-agent backend session)
    (check "回合跑着时 %COMMAND-AGENT 返回 NIL + :RUNNING"
           (and (null agent) (eq state :running))
           (format nil "agent=~s state=~s" agent state)))
  (multiple-value-bind (text error-p)
      (eikonal.chat:chat-backend-goal-command backend session (list :action :show))
    (check "回合跑着时目标命令被拒绝（而不是改目标）"
           (and error-p (search "回合还在跑" text))
           text))
  (multiple-value-bind (text error-p)
      (eikonal.chat:chat-backend-set-plan-mode backend session t)
    (check "回合跑着时计划模式命令被拒绝"
           (and error-p (search "回合还在跑" text))
           text)))

(let ((stripped
        (eikonal.chat.harness::%strip-asdf-progress
         (format nil "; compiling file ~s~%; wrote /tmp/x.fasl~%; compilation finished~%WARNING: real warning~%"
                 "/tmp/x.lisp"))))
  (check "工具结果不把 ASDF 编译进度显示到聊天"
         (and (not (search "compiling" stripped))
              (not (search "wrote" stripped))
              (search "WARNING: real warning" stripped))
         stripped))

;; 2026-11-21：过滤按行首锚定，且 `; wrote ... .fasl` 单独出现也要被认出来。
(let ((stripped
        (eikonal.chat.harness::%strip-asdf-progress
         "build log says ; compiling file foo.lisp is how ASDF reports it")))
  (check "正文中间提到 compiling file 不被删"
         (search "build log says" stripped)
         stripped))
(let ((stripped (eikonal.chat.harness::%strip-asdf-progress
                 "  ; compiling file /tmp/z.lisp
keep me
")))
  (check "缩进的进度行按行首过滤"
         (and (not (search "compiling file" stripped))
              (search "keep me" stripped))
         stripped))
(let ((stripped (eikonal.chat.harness::%strip-asdf-progress
                 "; wrote /tmp/y.fasl")))
  (check "只有 ; wrote 行也被过滤"
         (not (search "wrote" stripped))
         stripped))

;; 2026-11-21：工具结果的值是**字符串键**的 plist（`("text" …)`），渲染必须用
;; JSON-OBJECT-FIELD（EQUAL）。旧代码用 GETF（EQL）：`"text"` 字面量在
;; harness-tool-registration.lisp 与 harness-editor-tools.lisp 里是两个不同的字符串
;; 对象，跨编译单元不相 eql —— 于是凡走 %EDITOR-TOOL 的工具（status 记 38 个平台
;; 工具：editor-* / lisp-* / run-audit / run-test / lisp-build / workflow …）都给模型
;; 交空结果。用户 2026-11-21 的会话里 agent 两次报「编辑器工具全部返回空」，就是它。
(let ((block (aref (eikonal.chat.harness::%editor-tool-render
                    nil (list "text" "hello"))
                   0)))
  (check "工具结果渲染读字符串键（GETF 会丢成空串）"
         (string= "hello" (getf block :text))
         (format nil "~s" block)))

(format t "~&@@@ 通过 ~a，失败数 = ~a~%@@@ DONE~%" (- *checks* *failures*) *failures*)
(finish-output)
;; 有失败就非零退出：CHECK-ALL 只看退出码。
(uiop:quit (if (zerop *failures*) 0 1))
