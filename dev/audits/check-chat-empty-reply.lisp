;;; 审计：模型最后一步**没有正文**时，面板必须落一条说明，不能静悄悄地停在半路。
;;;
;;; 用户报的现象（2026-10-13）：面板上的实时思考框滚完，底下就没有下文了 —— 回合状态回
;;; :IDLE，面板上最后一条是工具结果，既没有正式回答、也没有任何说明。翻那次会话的记录
;;; （~/.eikonal.d/chats.lisp）：79 步、121 次工具调用、**12 条助手 `:text` 全部
;;; `FINAL-P = NIL`** —— 整场没有一条正式回答，最后一个回合收尾时只多出两条工具结果。
;;;
;;; 成因（dsh 那边是**按设计**，漏的是面板这一侧的兜底）：
;;;
;;;   * dsh 的收尾规则是「这一步没有工具调用 = 这一趟结束」（见 core/agent-loop 的
;;;     `%STEP`：`(when (null tool-calls) (return-from %step (list :kind :completed)))`），
;;;     上游 TS 那份也一样（`if (toolCalls.length === 0) return { kind: 'completed' }`）。
;;;   * 而 TURN-TRANSCRIPT（见 DSH 的 deployment.lisp）**按内容块产行**：模型最后一步若
;;;     交了一条空回复（一个内容块都没有），这一行都不产出；只有思考、没有正文与工具调用
;;;     的，也只产出一条思考行。
;;;   * 于是回合以 `:completed` 正常收尾，而 DSH 后端里那两条兜底都不成立：
;;;     `(null outcome)` 不成立（收尾了），「没有任何产出」也不成立（有工具调用/结果）。
;;;
;;; 这一份把那三种「收尾那一步」都真跑一遍（脚本化 adapter，不连网、不开窗）：
;;;   A 空回复（一个内容块都没有）—— 用户那次的样子：工具跑完之后面板只多出工具结果
;;;   B 只有思考，没有正文也没有工具调用
;;;   C 正常正文 —— 对照组：不能因此多出一条说明
;;;   D 整段空回复（这一回合连工具调用都没有，ROWS 全空）—— 另一种静悄悄收尾
;;;
;;;   sbcl --non-interactive --load check-chat-empty-reply.lisp
(cl:in-package #:cl-user)
;; 脚本按设计跑在 CL-USER（包内昵称在这里不存在，符号一律写真名）
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.chat.harness" :silent t))

(defparameter *checks* 0)
(defparameter *failures* 0)

(defun check (name ok &optional detail)
  (incf *checks*)
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail)
  (unless ok (incf *failures*)))

;;; ---------------------------------------------------------------------------
;;; 脚本化 adapter（与 check-chat-harness.lisp 同形）
;;; ---------------------------------------------------------------------------

(defun tool-call-response (call-id name args)
  "一条要调用工具 NAME（参数 ARGS）的脚本回复。"
  (let ((arguments (eikonal.harness.util.json:json-stringify args)))
    (coerce (list (list :type :block-start :index 0 :block-type :tool-call)
                  (list :type :tool-call-delta :index 0
                        :id call-id :name name :arguments-delta arguments)
                  (list :type :block-end :index 0
                        :block (list :type :tool-call :id call-id :name name
                                     :arguments arguments))
                  (list :type :usage :usage (list :input-tokens 10 :output-tokens 5))
                  (list :type :finish :reason (list :kind :tool-calls)))
            'vector)))

(defun empty-response ()
  "一条**没有任何内容块**的脚本回复：只有用量与收尾。模型偶尔真会这么回（上游 dsh 也把
它当「这一步没有工具调用」→ 这一趟结束）。"
  (coerce (list (list :type :usage :usage (list :input-tokens 10 :output-tokens 0))
                (list :type :finish :reason (list :kind :stop)))
          'vector))

(defun reasoning-only-response (text)
  "只有思考块、没有正文也没有工具调用的脚本回复。"
  (coerce (list (list :type :block-start :index 0 :block-type :reasoning)
                (list :type :reasoning-delta :index 0 :text text)
                (list :type :block-end :index 0
                      :block (list :type :reasoning :text text))
                (list :type :usage :usage (list :input-tokens 10 :output-tokens 3))
                (list :type :finish :reason (list :kind :stop)))
          'vector))

(defun text-response (text)
  "一条只含正文的脚本回复（对照组用）。"
  (coerce (list (list :type :block-start :index 0 :block-type :text)
                (list :type :text-delta :index 0 :text text)
                (list :type :block-end :index 0 :block (list :type :text :text text))
                (list :type :usage :usage (list :input-tokens 10 :output-tokens 3))
                (list :type :finish :reason (list :kind :stop)))
          'vector))

(defclass scripted-adapter (eikonal.harness.llm.llm:llm-adapter)
  ((script :initarg :script :accessor scripted-adapter-script)))

(defmethod eikonal.harness.llm.llm:adapter-stream ((adapter scripted-adapter) options &key on-chunk)
  (declare (ignore options on-chunk))
  (or (pop (scripted-adapter-script adapter))
      (error "脚本化 adapter 的剧本用完了")))

;;; ---------------------------------------------------------------------------
;;; 跑一档
;;; ---------------------------------------------------------------------------

(defun turn-end-kind (session)
  "这一回合 dsh 记录的收尾原因（最后一个 `turn/end' 的 `:kind'）。"
  (let* ((backend (eikonal.chat:chat-session-backend session))
         (agent (eikonal.chat.harness::backend-agent backend session))
         (harness.session (and agent (eikonal.harness.core.agent:agent-session agent)))
         (kind nil))
    (when harness.session
      (let ((events (eikonal.harness.core.session:session-events harness.session)))
        (loop for index from 0 below (length events)
              for event = (aref events index)
              when (eq (eikonal.harness.core.session:event-type event) :turn/end)
                do (setf kind (getf (getf (eikonal.harness.core.session:event-data event) :reason)
                                    :kind)))))
    kind))

(defun harness.session.event-types (session)
  "这个聊天会话对应的 dsh 会话里出现过的全部事件类型（按顺序）。

拆树之前读：`CHAT-BACKEND-STOP' 会把 agent 表清掉，之后就找不到那条 dsh 会话了。"
  (let* ((backend (eikonal.chat:chat-session-backend session))
         (agent (eikonal.chat.harness::backend-agent backend session))
         (harness.session (and agent (eikonal.harness.core.agent:agent-session agent))))
    (when harness.session
      (loop for event across (eikonal.harness.core.session:session-events harness.session)
            collect (eikonal.harness.core.session:event-type event)))))

(defun note-p (message)
  "这条消息是不是「最后一步没有正文」那条说明。"
  (and (eq (eikonal.chat:chat-message-kind message) :error)
       (eikonal.chat:chat-message-error-p message)
       (search "没有正文" (eikonal.chat:chat-message-text message))))

(defun run-case (name script)
  "跑一个回合，返回（值 状态 消息表 最后的收尾原因 实时交出去的条数 事件类型表）。"
  (let* ((workspace (merge-pathnames (format nil "empty-reply-~a/" name)
                                     #p"/tmp/eikonal-chat-audit/"))
         (backend (make-instance 'eikonal.chat.harness:harness.chat.backend
                                 :profile :minimal
                                 :config-overrides (list :provider "scripted"
                                                         :model "scripted")))
         (session (eikonal.chat:make-chat-session :anchor workspace :backend backend)))
    (ensure-directories-exist workspace)
    (eikonal.chat:chat-backend-open backend session)
    (let ((ctx (eikonal.chat.harness:harness.chat.backend.context backend session))
          (seen '())
          (replies '()))
      (eikonal.harness.llm.llm:llm-register-adapter
       ctx (list "scripted") (make-instance 'scripted-adapter :script script))
      (setf replies (eikonal.chat:chat-send session "跑一下"
                                            :on-message (lambda (message)
                                                          (push message seen))))
      ;; `MULTIPLE-VALUE-PROG1'（不是 PROG1：那个只留第一个值）。
      (multiple-value-prog1
          (values replies
                  (eikonal.chat:chat-session-state session)
                  (eikonal.chat:chat-session-messages session)
                  (turn-end-kind session)
                  (length seen)
                  (harness.session.event-types session))
        (eikonal.chat.harness:harness.chat.backend.stop backend)))))

;;; `bash` 要在 pty 上起 shell；这个宿主开不了就换一个不存在的工具名 —— 那会是一条报错的
;;; 工具结果，可它照样落盘，本轮要看的「工具结果之后那一步」不受影响。
(defparameter *tool* (if (handler-case
                             (let ((fd (sb-posix:open "/dev/ptmx" sb-posix:o-rdwr)))
                               (sb-posix:close fd) t)
                           (error () nil))
                         "bash"
                         "no-such-tool"))

;;; ---------------------------------------------------------------------------
;;; A. 空回复：面板要落一条说明
;;; ---------------------------------------------------------------------------

(multiple-value-bind (replies state messages outcome streamed)
    (run-case "A-empty"
              (list (tool-call-response "c1" *tool* (list "command" "echo hi"))
                    (empty-response)))
  (let ((last (first (last messages)))
        (note (find-if #'note-p messages)))
    (check "A 空回复：回合照 dsh 的规矩以 :completed 收尾"
           (eq outcome :completed) (format nil "~s" outcome))
    (check "A 空回复：状态回 :idle（面板不再显示「思考中」）"
           (eq state :idle) (format nil "~s" state))
    (check "A 空回复：面板上有一条说明（而不只是工具结果）"
           (not (null note))
           (format nil "~s" (mapcar #'eikonal.chat:chat-message-kind messages)))
    (check "A 空回复：说明就是最后一条（接在工具结果后面）"
           (eq last note))
    (check "A 空回复：说明是 :error、进折叠块会把框画成红色、摘要里点得出「出错」"
           (and note
                (eq (eikonal.chat:chat-message-kind note) :error)
                (eikonal.chat:chat-message-error-p note)))
    (check "A 空回复：说明里点得出 dsh 记的收尾原因"
           (and note (search "completed" (eikonal.chat:chat-message-text note))))
    (check "A 空回复：这条说明是收尾时补交的（返回值里），不是实时那一路重复交了一遍"
           (and (= (length replies) 1) (eq (first replies) note))
           (format nil "返回值 ~a 条、实时 ~a 条" (length replies) streamed))))

;;; ---------------------------------------------------------------------------
;;; B. 只有思考、没有正文：同样要落说明
;;; ---------------------------------------------------------------------------

(multiple-value-bind (replies state messages outcome streamed)
    (run-case "B-reasoning-only"
              (list (tool-call-response "c1" *tool* (list "command" "echo hi"))
                    (reasoning-only-response "工具跑完了，我想想怎么说。")))
  (declare (ignore replies streamed))
  (let ((note (find-if #'note-p messages)))
    (check "B 只有思考：回合同样以 :completed 收尾"
           (eq outcome :completed) (format nil "~s" outcome))
    (check "B 只有思考：状态回 :idle"
           (eq state :idle) (format nil "~s" state))
    (check "B 只有思考：那段思考确实留在面板上（折进过程里）"
           (find :reasoning messages :key #'eikonal.chat:chat-message-kind))
    (check "B 只有思考：也有一条「没有正文」的说明"
           (not (null note)))
    (check "B 只有思考：没有正式回答（FINAL-P 全为 NIL）"
           (notany #'eikonal.chat:chat-message-final-p messages))))

;;; ---------------------------------------------------------------------------
;;; C. 对照组：正常正文一个回合，不能因此多出一条说明
;;; ---------------------------------------------------------------------------

(multiple-value-bind (replies state messages outcome streamed)
    (run-case "C-text"
              (list (tool-call-response "c1" *tool* (list "command" "echo hi"))
                    (text-response "工具跑完了。")))
  (declare (ignore replies state streamed))
  (let ((answer (first (last messages))))
    (check "C 正常正文：收尾原因照旧是 :completed"
           (eq outcome :completed) (format nil "~s" outcome))
    (check "C 正常正文：最后一条是正式回答（不是说明）"
           (and (eq (eikonal.chat:chat-message-kind answer) :text)
                (eikonal.chat:chat-message-final-p answer))
           (format nil "~s" (eikonal.chat:chat-message-kind answer)))
    (check "C 正常正文：整场没有「没有正文」那条说明"
           (notany #'note-p messages))
    (check "C 正常正文：正文在会话里恰好一条，且是正式回答"
           (let ((answers (remove-if-not #'eikonal.chat:chat-message-final-p messages)))
             (and (= (length answers) 1)
                  (string= "工具跑完了。"
                           (eikonal.chat:chat-message-text (first answers)))))
           (format nil "~s" (mapcar #'eikonal.chat:chat-message-kind messages)))))

;;; ---------------------------------------------------------------------------
;;; D. 整段空回复（这一回合连工具都没调用）：连 ROWS 都是空的
;;; ---------------------------------------------------------------------------
;;;
;;; 这是另一种「静悄悄收尾」：实时那条路（面板一直给着 ON-MESSAGE）下，收尾时
;;; `messages' 空、`rows' 也空 —— 以前那个分支条件是 `(or ON-MESSAGE ROWS)'，于是
;;; 照样落不到「没有任何产出」那条去，面板上只有用户那一句（老注释里写的
;;; 「standard 树漏了 HTTP transport」正是这个）。现在按 ROWS 判：真的什么都没产出，
;;; 实时那条路也得报一声。

(defun no-output-note-p (message)
  "这条是不是「一个回合没有任何可渲染的产出」那条说明。"
  (and (eq (eikonal.chat:chat-message-kind message) :error)
       (eikonal.chat:chat-message-error-p message)
       (search "没有产出任何内容" (eikonal.chat:chat-message-text message))))

(let* ((workspace #p"/tmp/eikonal-chat-audit/empty-reply-D/")
       (backend (make-instance 'eikonal.chat.harness:harness.chat.backend
                               :profile :minimal
                               :config-overrides (list :provider "scripted"
                                                       :model "scripted")))
       (session (eikonal.chat:make-chat-session :anchor workspace :backend backend)))
  (ensure-directories-exist workspace)
  (eikonal.chat:chat-backend-open backend session)
  (let ((ctx (eikonal.chat.harness:harness.chat.backend.context backend session))
        (seen '()))
    (eikonal.harness.llm.llm:llm-register-adapter
     ctx (list "scripted")
     (make-instance 'scripted-adapter
                    :script (list (text-response "先答一句。")
                                  (empty-response))))
    (eikonal.chat:chat-send session "第一问")
    (eikonal.chat:chat-send session "第二问"
                            :on-message (lambda (message) (push message seen)))
    (let ((messages (eikonal.chat:chat-session-messages session)))
      (check "D 两回合：第一回合的正式回答还在（空回复那回合不影响它）"
             (find-if (lambda (message)
                        (and (eikonal.chat:chat-message-final-p message)
                             (string= "先答一句。" (eikonal.chat:chat-message-text message))))
                      messages))
      (check "D 两回合：第二回合（连工具都没调用的空回复）落了「没有产出任何内容」"
             (not (null (find-if #'no-output-note-p messages)))
             (format nil "~s" (mapcar #'eikonal.chat:chat-message-kind messages)))
      (check "D 两回合：第二回合的实时那一路也没重复交东西（交出去的只属于第一回合）"
             (notany #'no-output-note-p seen))
      (check "D 两回合：正式回答一条、说明一条（恰好各一）"
             (and (= 1 (count-if #'eikonal.chat:chat-message-final-p messages))
                  (= 1 (count-if #'no-output-note-p messages))))))
  (eikonal.chat.harness:harness.chat.backend.stop backend))

;;; ---------------------------------------------------------------------------
;;; E. 请求级失败（`:error` 收尾）：说明里必须带 dsh 记的出错代码
;;; ---------------------------------------------------------------------------
;;;
;;; 用户报的现象（2026-10-13 上午）：「eikonal 再次报错卡住」。面板上只有「收尾原因：error」
;;; 加一句「多半是模型返回空回复」—— 可 dsh 其实把真实原因折在 `turn/end` 的 `:reason` 里
;;; （`(:error (:message … :code …))`），原来的 `TURN-OUTCOME` 只取了 `:kind`，那一格被丢掉。
;;; 这里用一个**不可重试**的失败码（`MALFORMED_RESPONSE` 不在 dsh 的默认可重试表里）：
;;; 断言查的是说明写得对不对，与「dsh 要不要自动重试那一下」无关。

(defun error-finish-response (code message)
  "一条以失败收尾的脚本回复（形状照 dsh 自己的适配器：`:finish` 的 `:reason` 带着 `:failure`）。"
  (coerce (list (list :type :usage :usage (list :input-tokens 10 :output-tokens 0))
                (list :type :finish
                      :reason (list :kind :error
                                    :failure (list :message message :code code))))
          'vector))

(defun error-code-note-p (message code)
  "这条说明是不是带着出错码 CODE 的那条 `:error` 消息。"
  (and (eq (eikonal.chat:chat-message-kind message) :error)
       (eikonal.chat:chat-message-error-p message)
       (search code (eikonal.chat:chat-message-text message))))

(multiple-value-bind (replies state messages outcome streamed)
    (run-case "E-error-after-tool"
              (list (tool-call-response "c1" *tool* (list "command" "echo hi"))
                    (error-finish-response "MALFORMED_RESPONSE"
                                           "malformed SSE payload: {oops")))
  (declare (ignore state))
  (let ((note (find-if (lambda (message)
                         (error-code-note-p message "MALFORMED_RESPONSE"))
                       messages)))
    (check "E 请求失败：回合以 :error 收尾"
           (eq outcome :error) (format nil "~s" outcome))
    (check "E 请求失败：说明里点得出 dsh 记的出错代码"
           (not (null note))
           (format nil "~s" (mapcar #'eikonal.chat:chat-message-text messages)))
    (check "E 请求失败：说明里也点得出出错消息"
           (and note (search "malformed SSE payload" (eikonal.chat:chat-message-text note))))
    (check "E 请求失败：这条说明是收尾时补交的（返回值里），实时那一路没重复交"
           (and (= (length replies) 1) (eq (first replies) note))
           (format nil "返回值 ~a 条、实时 ~a 条" (length replies) streamed))))

;;; ---------------------------------------------------------------------------
;;; F. 请求级失败 + 一行产出都没有：那条「没有产出任何内容」也要带出错代码
;;; ---------------------------------------------------------------------------
;;;
;;; 这正是「继续」那一下：回合还没跑出任何东西，请求就失败了。以前面板只说「多半是请求
;;; 失败」，现在要把 dsh 记的原因写出来。

(multiple-value-bind (replies state messages outcome streamed)
    (run-case "F-error-no-output"
              (list (error-finish-response "MALFORMED_RESPONSE" "stream ended before any content")))
  (declare (ignore state streamed))
  (let ((note (find-if #'no-output-note-p messages)))
    (check "F 失败且无产出：回合以 :error 收尾"
           (eq outcome :error) (format nil "~s" outcome))
    (check "F 失败且无产出：落了「没有产出任何内容」那条兜底"
           (not (null note))
           (format nil "~s" (mapcar #'eikonal.chat:chat-message-kind messages)))
    (check "F 失败且无产出：兜底里点得出出错代码与消息"
           (and note
                (search "MALFORMED_RESPONSE" (eikonal.chat:chat-message-text note))
                (search "stream ended before any content"
                        (eikonal.chat:chat-message-text note)))
           (format nil "~s" (and note (eikonal.chat:chat-message-text note))))
    (check "F 失败且无产出：兜底是收尾时补交的（返回值里）"
           (and (= (length replies) 1) (eq (first replies) note))
           (format nil "返回值 ~a 条" (length replies)))))

;;; ---------------------------------------------------------------------------
;;; G. 退化收尾（`EMPTY_RESPONSE`）**被 dsh 自动重试**：面板最后拿到的是正常回答
;;; ---------------------------------------------------------------------------
;;;
;;; 这一节是「报错卡住」那件事的正面证明：`EMPTY_RESPONSE` 在 dsh 的默认可重试表里排第一，
;;; 但那个执行重试的 `llm-retry` 插件原来没移植 —— 于是第一次退化收尾就把整个回合打死。
;;; 插件落地之后，同一个形状应当被重试（`llm/retry` → 等一段 → `llm/retry-started`），
;;; 第二次答复照常进面板、回合以 `:completed` 收尾、面板上不该出现任何出错说明。

(multiple-value-bind (replies state messages outcome streamed event-types)
    (run-case "G-retry-empty"
              (list (error-finish-response eikonal.harness.llm.llm:+empty-response-code+
                                           "model returned a completed response with no content")
                    (text-response "重试之后答出来的。")))
  (declare (ignore state))
  (let ((answer (first (last messages))))
    (check "G 退化收尾被重试：回合照常以 :completed 收尾"
           (eq outcome :completed) (format nil "~s" outcome))
    (check "G 退化收尾被重试：面板最后是那条正式回答（不是出错说明）"
           (and (eq (eikonal.chat:chat-message-kind answer) :text)
                (eikonal.chat:chat-message-final-p answer)
                (string= "重试之后答出来的。" (eikonal.chat:chat-message-text answer)))
           (format nil "~s" (mapcar #'eikonal.chat:chat-message-text messages)))
    (check "G 退化收尾被重试：整场没有任何出错说明"
           (notany (lambda (message) (eq (eikonal.chat:chat-message-kind message) :error))
                   messages))
    (check "G 退化收尾被重试：dsh 把这次重试记成了两条持久记录"
           (and (member :llm/retry event-types)
                (member :llm/retry-started event-types))
           (format nil "~s" event-types))
    ;; 重试之后那一步的行是**回合还在跑的时候**由实时那条路交出去的（这与 A 的说明相反：
    ;; 说明是收尾时补交的）。所以收尾返回值里不该再多出什么，实时那一路必须非空。
    (check "G 退化收尾被重试：正式回答走的是实时那条路（收尾没有重复补交）"
           (and (zerop (length replies)) (plusp streamed))
           (format nil "返回值 ~a 条、实时 ~a 条" (length replies) streamed))))

(format t "~&@@@ 通过 ~a，失败数 = ~a~%@@@ DONE~%" (- *checks* *failures*) *failures*)
(finish-output)
;; 有失败就非零退出：CHECK-ALL 只看退出码。
(uiop:quit (if (zerop *failures*) 0 1))
