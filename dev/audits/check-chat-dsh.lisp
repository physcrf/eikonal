;;; dsh 后端的审计（同进程接 dsh 的 minimal driver，不开窗、不连网）。
;;;
;;;   sbcl --non-interactive --load check-chat-dsh.lisp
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
  (ql:quickload "eikonal.chat.dsh" :silent t))

(defparameter *checks* 0)
(defparameter *failures* 0)

(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail))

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

(defclass scripted-adapter (dsh.llm.llm:llm-adapter)
  ((script :initarg :script :accessor scripted-adapter-script)))

(defmethod dsh.llm.llm:adapter-stream ((adapter scripted-adapter) options)
  (declare (ignore options))
  (or (pop (scripted-adapter-script adapter))
      (error "脚本化 adapter 的剧本用完了")))

;;; ---------------------------------------------------------------------------
;;; 工作目录与后端
;;; ---------------------------------------------------------------------------

(defparameter *workspace* #p"/tmp/eikonal-chat-audit/dsh-project/")
(ensure-directories-exist *workspace*)

(defparameter *backend*
  ;; 显式 pin 成 minimal：这一节验的就是最小树（见文件头），也免得默认改成 standard 之后
  ;; standard 树往真的 ~/.dsh 写会话/存储（standard 那一节自己把 HOME 指到临时目录）。
  (make-instance 'eikonal.chat.dsh:dsh-chat-backend
                 :profile :minimal
                 :config-overrides (list :provider "scripted" :model "scripted")))

(defparameter *session*
  (eikonal.chat:make-chat-session :anchor *workspace* :backend *backend*))

(eikonal.chat:chat-backend-open *backend* *session*)

(let ((ctx (eikonal.chat.dsh:dsh-chat-backend-context *backend* *session*)))
  (check "为工作目录装好了一棵树，拿到了根上下文" (not (null ctx)))
  (check "默认后端换成了 dsh"
         (string= (eikonal.chat:chat-backend-name (eikonal.chat:default-chat-backend)) "dsh"))
  (check "一个工作目录只装一棵树（deployment 表只有一项）"
         (= (hash-table-count (eikonal.chat.dsh:dsh-chat-backend-deployments *backend*)) 1)
         (format nil "~a 项"
                 (hash-table-count (eikonal.chat.dsh:dsh-chat-backend-deployments *backend*))))
  (check "一次对话一个 agent"
         (= (hash-table-count (eikonal.chat.dsh:dsh-chat-backend-agents *backend*)) 1))
  ;; 同一个工作目录的第二次对话复用同一棵树、另起一个 agent。
  (let ((second (eikonal.chat:make-chat-session :anchor *workspace* :backend *backend*)))
    (eikonal.chat:chat-backend-open *backend* second)
    (check "第二个会话复用同一棵树（还是一棵）"
           (= (hash-table-count (eikonal.chat.dsh:dsh-chat-backend-deployments *backend*)) 1))
    (check "第二个会话有自己的 agent"
           (= (hash-table-count (eikonal.chat.dsh:dsh-chat-backend-agents *backend*)) 2))
    (check "同一个项目的两个会话拿到的是同一个上下文"
           (eq ctx (eikonal.chat.dsh:dsh-chat-backend-context *backend* second)))
    ;; 关掉一条会话会释放它那条 agent（开新对话用），共享的那棵树不拆。
    (eikonal.chat:chat-backend-close *backend* second)
    (check "CHAT-BACKEND-CLOSE 丢掉这个会话的 agent"
           (= (hash-table-count (eikonal.chat.dsh:dsh-chat-backend-agents *backend*)) 1))
    (check "关会话不拆共享的那棵树（还是一棵）"
           (= (hash-table-count (eikonal.chat.dsh:dsh-chat-backend-deployments *backend*)) 1)))
  ;; 把脚本化 adapter 注册进那棵树 —— dsh 自己的测试接缝。
  (dsh.llm.llm:llm-register-adapter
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

;;; 回合的 token 用量：dsh 的 token-meter 从这一回合自己的事件折算（见 DSH.LISP 的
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

(eikonal.chat.dsh:dsh-chat-backend-stop *backend*)

(check "拆过之后 deployment 表空了（临时文件随之删掉）"
       (zerop (hash-table-count (eikonal.chat.dsh:dsh-chat-backend-deployments *backend*))))

;;; ---------------------------------------------------------------------------
;;; standard 档：同一套回合机制驱动 standard 树（dsh 的「标准模式」）
;;; ---------------------------------------------------------------------------
;;;
;;; 这里不重跑 minimal 那一套，只验「换一档装树，一个回合照样跑得通」。standard 树比
;;; minimal 树大得多（standard 档的 host 面 + agent 面），装树那一步也就多花一点时间。

(defparameter *standard-workspace* #p"/tmp/eikonal-chat-audit/dsh-standard-project/")
(ensure-directories-exist *standard-workspace*)

(defparameter *standard-backend*
  (make-instance 'eikonal.chat.dsh:dsh-chat-backend
                 :profile :standard
                 ;; standard 树里有会写 HOME 的行（会话持久化等）；审计把 HOME 指到临时
                 ;; 目录，不去动真的 ~/.dsh。
                 :config-overrides (list :provider "scripted" :model "scripted"
                                         :home (namestring (uiop:temporary-directory)))))

(check "显式 :PROFILE :STANDARD 记在后端上"
       (eq :standard (eikonal.chat.dsh:dsh-chat-backend-profile *standard-backend*)))

(defparameter *standard-session*
  (eikonal.chat:make-chat-session :anchor *standard-workspace* :backend *standard-backend*))

(eikonal.chat:chat-backend-open *standard-backend* *standard-session*)

(let ((deployment (gethash (namestring *standard-workspace*)
                           (eikonal.chat.dsh:dsh-chat-backend-deployments *standard-backend*))))
  (check "standard 档装出了自己的树（根上下文在，profile 记着）"
         (and deployment
              (not (null (getf deployment :ctx)))
              (eq :standard (getf deployment :profile)))
         (format nil "deployment profile=~s" (and deployment (getf deployment :profile))))
  (let ((ctx (getf deployment :ctx)))
    ;; prompt 里那两段 eikonal 补的说明：`第一句先给总结` 与 `改文件前先 read`。跑模型
    ;; 之前先看装好的 prompt section —— **不调 RENDER-PROMPT**：那一步要给 persona 的
    ;; `{{model}}` 插值（变量由真回合提供），这里只看 section 挂没挂上。
    (let* ((registry (cordis:context-get
                      ctx dsh.core.system-prompt:+system-prompt-service-name+))
           (sections (and registry
                          (getf (dsh.core.system-prompt:system-prompt-assemble registry ctx)
                                :sections))))
      (flet ((section-text (name)
               (loop for section across (or sections #())
                     when (string= (getf section :name) name)
                       return (let ((text (getf section :text)))
                                (if (functionp text) (funcall text nil) text)))))
        (check "system prompt 里挂上了「第一句先给总结」那段（standard 档才有）"
               (and sections
                    (search eikonal.chat.dsh::+reply-summary-first-guidance+
                            (section-text "eikonal:reply-summary-first"))))
        (check "system prompt 里也还挂着「改文件前先 read」那段"
               (and sections
                    (search eikonal.chat.dsh::+tool-usage-guidance+
                            (section-text "eikonal:tool-usage-guidance"))))))
    (dsh.llm.llm:llm-register-adapter
     ctx (list "scripted")
     (make-instance 'scripted-adapter
                    :script (list (text-response "标准档答一"))))
    (eikonal.chat:chat-send *standard-session* "标准档你好")
    (check "standard 档一个回合也回得来"
           (let ((messages (eikonal.chat:chat-session-messages *standard-session*)))
             (and (= (length messages) 2)
                  (eq (eikonal.chat:chat-message-role (second messages)) :assistant)
                  (string= "标准档答一" (eikonal.chat:chat-message-text (second messages)))))
           (format nil "~s"
                   (mapcar #'eikonal.chat:chat-message-text
                           (eikonal.chat:chat-session-messages *standard-session*))))
    ;; 新那条「回合没正常收尾」的错误分支不能在健康回合上误报：正常收尾的回合里，每个工具
    ;; 调用都有结果（或者压根没有工具调用），`UNCLOSED-TURN-STALLED-TOOL` 必须给 NIL。
    (check "正常收尾的回合不报「挂着没答的工具调用」（新分支不误报）"
           (null (eikonal.chat.dsh::unclosed-turn-stalled-tool
                  (dsh.core.agent:agent-session
                   (eikonal.chat.dsh::backend-agent *standard-backend* *standard-session*))
                  0)))))

(eikonal.chat.dsh:dsh-chat-backend-stop *standard-backend*)
(check "standard 档拆过之后 deployment 表空了"
       (zerop (hash-table-count
               (eikonal.chat.dsh:dsh-chat-backend-deployments *standard-backend*))))

;;; ---------------------------------------------------------------------------
;;; 每条消息自己的耗时（折叠框上写的「（2.3 秒）」）
;;; ---------------------------------------------------------------------------
;;;
;;; 工具那两条要等结果回来才算得出耗时（见 DSH.LISP 的 TURN-ROW-DURATIONS），所以这里必须
;;; 真跑一次工具。最小树只有 bash，而它要一个 pty；没有 pty 的宿主就跳过这一节（与 dsh
;;; 自己的测试夹具同一规矩，见它的 PTY-AVAILABLE-P）。

(defun pty-available-p ()
  "这个宿主能不能开一个 pty 主设备（bash 工具要在它上面起 shell）。"
  (handler-case
      (let ((fd (sb-posix:open "/dev/ptmx" sb-posix:o-rdwr)))
        (sb-posix:close fd)
        t)
    (error () nil)))

(defun tool-call-response (call-id name args)
  "一条要调用工具 NAME（参数 ARGS）的脚本回复（与 dsh 自己的测试夹具同形）。"
  (let ((arguments (dsh.util.json:json-stringify args)))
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

(if (not (pty-available-p))
    (format t "~&@@@ 跳过「每条消息自己的耗时」（这个宿主开不了 /dev/ptmx）~%")
    (let* ((workspace #p"/tmp/eikonal-chat-audit/dsh-timing/")
           (backend (make-instance 'eikonal.chat.dsh:dsh-chat-backend
                                   :profile :minimal
                                   :config-overrides (list :provider "scripted"
                                                           :model "scripted")))
           (session (eikonal.chat:make-chat-session :anchor workspace :backend backend)))
      (ensure-directories-exist workspace)
      (eikonal.chat:chat-backend-open backend session)
      (let ((ctx (eikonal.chat.dsh:dsh-chat-backend-context backend session)))
        (dsh.llm.llm:llm-register-adapter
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
      (eikonal.chat.dsh:dsh-chat-backend-stop backend)))

;;; ---------------------------------------------------------------------------
;;; C-c C-c：请求打断一个正在跑的回合
;;; ---------------------------------------------------------------------------
;;;
;;; 这里复刻 dsh 自己的 `acting-call` 夹具：模型这一趟自己按 C-c C-c，然后交一条**不会
;;; 被消费**的回复（abort 已经立起来，驱动在消费它之前就抛了）。于是整条路走通：
;;; `CHAT-INTERRUPT-TURN' → dsh 的 `AGENT-CANCEL' → 回合以 `:aborted' 收尾 → 面板落一条
;;; 打断说明（而不是那条「没有产出任何内容」的通用错误）。

(defclass interrupting-adapter (dsh.llm.llm:llm-adapter)
  ((backend :initarg :backend :accessor interrupting-adapter-backend)
   (%session :initarg :session :accessor interrupting-adapter-session)
   (result :initform nil :accessor interrupting-adapter-result)))

(defmethod dsh.llm.llm:adapter-stream ((adapter interrupting-adapter) options)
  (declare (ignore options))
  (setf (interrupting-adapter-result adapter)
        (eikonal.chat:chat-interrupt-turn (interrupting-adapter-session adapter)))
  (text-response "这一条不该被消费"))

(let* ((workspace #p"/tmp/eikonal-chat-audit/dsh-interrupt/")
       (backend (make-instance 'eikonal.chat.dsh:dsh-chat-backend
                               :profile :minimal
                               :config-overrides (list :provider "scripted"
                                                       :model "scripted")))
       (session (eikonal.chat:make-chat-session :anchor workspace :backend backend)))
  (ensure-directories-exist workspace)
  (eikonal.chat:chat-backend-open backend session)
  (let* ((ctx (eikonal.chat.dsh:dsh-chat-backend-context backend session))
         (adapter (make-instance 'interrupting-adapter :backend backend :session session)))
    (dsh.llm.llm:llm-register-adapter ctx (list "scripted") adapter)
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
                   (eikonal.chat.dsh::dsh-chat-backend-interrupts backend)))))
  (eikonal.chat.dsh:dsh-chat-backend-stop backend))

(format t "~&@@@ 通过 ~a，失败数 = ~a~%@@@ DONE~%" (- *checks* *failures*) *failures*)
(finish-output)
