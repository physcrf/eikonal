;;; 自 HARNESS.LISP 拆出：回合中轮询已落盘 transcript 并把行交给面板。
;;; 文件头、档位与装树入口见 HARNESS-BACKEND.LISP。
(cl:in-package #:eikonal.chat.harness)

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
   (eikonal.harness.api.values:agent-session agent) since-seq :since-seq t))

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
  (let ((type (eikonal.harness.api.values:event-type event))
        (data (eikonal.harness.api.values:event-data event)))
    (cond
      ((and (eq type :assistant/message) (member :usage data))
       (getf data :usage))
      ((or (eq type :assistant/message) (eq type :assistant/attempt))
       (let ((chunk (eikonal.harness.api.values:last-assistant-stream-chunk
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

(defun note-turn-usage (session harness.session mark &optional backend)
  "把这一回合的 token 用量记到聊天 SESSION 上（算不出来就记 NIL）。

harness 的 token-meter 拿**这一回合自己的事件**（`turn/start' 到 `turn/end'）折算精确用量；
MARK 是回合开始前的事件条数，于是 `(subseq 事件 MARK)' 大体就是这一回合那些。**但要从
其中的 `turn/start' 起算**：那一段的开头还夹着回合之外的事件（实测有
`agent/inbox/spliced'），token-meter 见到「回合开始之前就有事件」会直接判不成立、整笔账
不给。

预算续跑（`:budget-continue-limit'）会在一次发送里产生多段回合。token-meter 只接受单回合
的事件序列，所以按每段 `turn/start' 切开分别折算再相加：状态栏显示的是整次发送（含续跑）
的步数与用量，不是最后一段的零头。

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
    (let* ((events (eikonal.harness.api.values:session-events harness.session mark))
           ;; Split the post-MARK events at every turn/start.  A budget
           ;; continuation appends a fresh turn; summing the segments is what
           ;; makes the status line report the whole send, not its last segment.
           (segments
             (let ((starts '()))
               (loop for index from 0 below (length events)
                     when (eq (eikonal.harness.api.values:event-type
                               (aref events index))
                              :turn/start)
                       do (push index starts))
               (loop for tail on (nreverse starts)
                     for start = (car tail)
                     for next = (cadr tail)
                     collect (subseq events start
                                     (or next (length events))))))
           (turn-events (car (last segments)))
           (usage
             (when segments
               (let ((total (list :uncached-input-tokens 0 :output-tokens 0
                                  :cache-read-tokens 0 :cache-write-tokens 0
                                  :total-tokens 0))
                     (complete t))
                 (dolist (segment segments)
                   (let ((part (eikonal.harness.api.values:derive-turn-token-usage
                                segment)))
                     (if part
                         (dolist (key '(:uncached-input-tokens :output-tokens
                                        :cache-read-tokens :cache-write-tokens
                                        :total-tokens))
                           (incf (getf total key) (or (getf part key) 0)))
                         (setf complete nil))))
                 (and complete total))))
           (steps (loop for segment in segments
                        sum (count :step/start segment
                                   :key #'eikonal.harness.api.values:event-type)))
           (end (and segments
                     (find :turn/end events :from-end t
                           :key #'eikonal.harness.api.values:event-type)))
           (end-time (and end (eikonal.harness.api.values:event-time end)))
           ;; 窗口要在**整个会话**里找，不能只在本回合的事件里找：harness 只在上下文
           ;; **变了**的时候才发 `:request/context'，一次会话通常只有开头那一条（实测
           ;; 2026-10-19 的 session v4 日志：`(seq 11)' 那条落在第一回合的 turn/start
           ;; 之后，第二回合的 turn/start 到 turn/end 之间一条都没有）。只在本回合里找
           ;; 的话，「上下文」只在每个会话的第一回合显示一次，之后那项就没了 ——
           ;; 用户 2026-10-19 报的「现在没有显示上下文了」就是这个。
           (context-event
             (find :request/context (eikonal.harness.api.values:session-events harness.session)
                   :from-end t :key #'eikonal.harness.api.values:event-type))
           (window (and context-event
                        (getf (eikonal.harness.api.values:event-data context-event) :context-window)))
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
            (and prompt-tokens window
                 (list :used prompt-tokens :window window
                       :compact-threshold-percent
                       (and backend
                            (harness.compact-threshold-percent backend)))))))
  session)

(defun turn-end-reason (session mark)
  "SESSION 从事件 MARK 起最后一次 :turn/end 的 :reason（一个 plist），没有就给 NIL。

`:kind` 是 `:completed` / `:aborted` / `:error` / `:max-tokens` …；`:error` 时 harness 还在这份
原因里折了出错事实（`(:error (:message … :code …))`，见它 core/agent-loop 的 `%TURN`），
面板要拿它说清是哪一种失败 —— 见 TURN-ERROR-TEXT。这一回合**没有** turn/end（比如打断落在
turn/start 之前）才给 NIL。"
  (let ((events (eikonal.harness.api.values:session-events session mark))
        (reason nil))
    (loop for event across events
          when (eq (eikonal.harness.api.values:event-type event) :turn/end)
            do (setf reason (getf (eikonal.harness.api.values:event-data event) :reason)))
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
   (let* ((events (eikonal.harness.api.values:session-events session))
          (names '())
          (results 0))
     (loop for index from mark below (length events)
           for event = (aref events index)
           do (case (eikonal.harness.api.values:event-type event)
                (:tool/call
                 (push (getf (eikonal.harness.api.values:event-data event) :name) names))
                (:tool/result (incf results))))
     (nth results (nreverse names)))))

(defun turn-taken-over-by (session mark)
  "从事件 MARK 起，本该是这一回合的 `:turn/start` 之后**又出现**的 `:turn/start` 的回合号。

一个回合没有 turn/end、却有人又写了 turn/start：说明 harness 在被丢下的那个回合上**另开了
一个回合**接着跑（后台任务完成后的自动通知走 AGENT-FOLLOWUP 就是这样，见 2026-10-23 那次：
turn 18 的第 36 步还挂着，turn 19 已经开了）。返回接手那个回合的号；没有就给 NIL —— 调用方
据此把「没正常收尾」说得更准（见 TAKEN-OVER-TURN-NOTE）。"
  (let ((starts '()))
    (loop for event across (eikonal.harness.api.values:session-events session mark)
          when (eq (eikonal.harness.api.values:event-type event) :turn/start)
            do (push (getf (eikonal.harness.api.values:event-data event) :turn) starts))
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

(defun budget-stop-note (reason)
  "预算到顶、自动续段也用完时那条 `:error' 的正文（REASON 是 harness 记的收尾原因）。"
  (let ((which (getf reason :budget))
        (limit (getf reason :limit)))
    (format nil "预算用完了（~@[~(~a~)~]~@[ 上限 ~a~]），这一回合先停在这里。已经写入的源码、会话历史和检查点都保留着；再发一句「继续」就能从当前状态接着做。"
            (or which :budget) limit)))

(defmethod chat:chat-backend-turn-open-p ((backend harness.chat.backend) session)
  "harness 侧是不是还有回合没写 turn/end（最后一个 `turn/start` 落在最后一个 `turn/end` 之后）。

界面收回合与 harness 收回合**不保证同一时刻**：harness 可能先返回、它那边却还留着一个没写 turn/end
的回合。看门狗据此决定要不要继续盯着（见 CHAT-BACKEND-TURN-OPEN-P 与 WATCHDOG.LISP）。"
  (let ((agent (backend-agent backend session)))
    (when agent
      (let ((events (eikonal.harness.api.values:session-events
                     (eikonal.harness.api.values:agent-session agent)))
            (last-start -1)
            (last-end -1))
        (loop for index from 0 below (length events)
              for event = (aref events index)
              do (case (eikonal.harness.api.values:event-type event)
                   (:turn/start (setf last-start index))
                   (:turn/end (setf last-end index))))
        (> last-start last-end)))))
