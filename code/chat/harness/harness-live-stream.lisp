;;; 自 HARNESS.LISP 拆出：chat-backend-send 与流式 reasoning/text 实时槽。
;;; 文件头、档位与装树入口见 HARNESS-BACKEND.LISP。
(cl:in-package #:eikonal.chat.harness)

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
    ;; 身份（persona）在每回合开始前落定：显式选择 > 当前页面 > 部署默认。换值时它会
    ;; 失效状态栏缓存；agent 的 prompt 里那段 section 读的是同一张表。
    (apply-session-persona backend session agent)
    ;; EM4 S2: in :repair/:runtime-dev a prompt that names a probe or a Lisp file
    ;; gets a bounded, factual case brief (last probe run, file outline, last
    ;; commit) prepended to the user turn.  It is not a system-prompt section:
    ;; the model sees it before its first tool call.
    (setf prompt (maybe-prepend-case-brief prompt backend session))
    (let* ((before (eikonal.harness.api.values:agent-session agent))
           ;; 稳定游标：事件条数（同时用作 turn-transcript 的 :SINCE-SEQ 与用量折算的
           ;; MARK）。以前这里用派生消息条数，compaction 在回合中途替换 surface 后下标
           ;; 会漂移，面板就会漏行/错行（见 TURN-TRANSCRIPT）。
           (mark (length (eikonal.harness.api.values:session-events before)))
           (since mark)
           ;; 耗时那一支仍按派生消息下标走；它自己的对齐失败会整批当「不知道」。
           (since-index
             (length (eikonal.harness.api.values:session-derive-messages before)))
           (budgets (repair-turn-budgets
                     (harness.chat.backend.action-space backend)))
           (continue-limit (budget-continue-limit)))
      (multiple-value-bind (after streamed streamed-messages)
          (handler-case
              (if on-message
                  (run-turn-streaming agent session prompt since on-message
                                      :max-steps (getf budgets :max-steps)
                                      :max-tokens (getf budgets :max-tokens)
                                      :max-wall-ms (getf budgets :max-wall-ms)
                                      :budget-continue-limit continue-limit
                                      :budget-continue-prompt +budget-continue-prompt+)
                  (values (eikonal.harness.api:run-turn
                    agent prompt
                    :max-steps (getf budgets :max-steps)
                    :max-tokens (getf budgets :max-tokens)
                    :max-wall-ms (getf budgets :max-wall-ms)
                    :budget-continue-limit continue-limit
                    :budget-continue-prompt +budget-continue-prompt+
                    ;; 回合可能在 agent 线程上跑；审批重试的 handler-bind 必须跟着
                    ;; 回合走，不能留在本线程外面的 binding 里。
                    :turn-wrapper (approval-retry-turn-wrapper)
                    :recovery-policy
                    (make-chat-recovery-policy
                     session :auto-continue-limit continue-limit))
                    nil nil))
            (error (condition)
              ;; 回合线程里抛错时也要收口两件事：已经产生的事件里的用量（下一次启动/
              ;; 面板要显示），和「请求过打断」那张表里的记号（不收的话下一回合会被
              ;; 误报成「被打断了」）。然后原样抛给 CHAT-FINISH-TURN 落错误说明。
              ; swallow-ok: 实时流刷新/回调的降级；回合结果已记录，失败最多少一次实时更新
              (ignore-errors (note-turn-usage session before mark backend))
              ; swallow-ok: 实时流刷新/回调的降级；回合结果已记录，失败最多少一次实时更新
              (ignore-errors (backend-take-interrupt backend session))
              (error condition)))
        (note-turn-usage session before mark backend)
        (let* ((rows (eikonal.harness.api:turn-transcript after since :since-seq t))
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
               (interrupted (or (member (getf reason :kind) '(:aborted :interrupted))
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
              ;; A budget stop after the continuation limit is a reportable stop,
              ;; not a silent normal answer.  The durable session and source
              ;; checkpoints stay in place, so the next user message resumes.
              ((eq (getf reason :kind) :budget)
               (append messages
                       (list (chat:make-chat-message
                              :assistant (budget-stop-note reason)
                              :kind :error :error-p t))))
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
;;; 预算用完不当作最终回答：自动续一回合（2026-12-14）
;;; ---------------------------------------------------------------------------
;;;
;;; `:repair` 档给 run-turn 传了 `:max-steps`（默认见 HARNESS-MODE 的
;;; +REPAIR-MAX-STEPS-DEFAULT+）。到顶时 harness 以 `:budget` 收尾，回合就此结束 ——
;;; 面板上看起来和「模型说完」一模一样，问题没解决就停在半路。用户 2026-12-14 明确
;;; 要 DSH 那种「不停」：续跑循环现在在 harness 的 `RUN-TURN` 里（`:budget-continue-limit`
;;; 与 `:budget-continue-prompt`），这一层只读部署环境变量、把策略交给 harness。
;;;
;;; 为什么不直接改预算：预算本身是护栏（2026-12-11 的失控运行），删掉它
;;; 会让最坏一次重新跑飞；续跑保留护栏，只是不再把「到顶」当结束。续跑的那一回合在
;;; harness 会话里是一条 user 回合（模型看得到），面板不画它（TRANSCRIPT 不产 user 行），
;;; 所以不会每次续跑都多一个假气泡。
;;;
;;; `EIKONAL_BUDGET_CONTINUE=0` 关掉；`=N` 改上限（默认 2，即最多 3 段、约 450 步）。

(defparameter +budget-continue-limit-default+ 2
  "一次发送最多自动续跑几回合；0 = 不续跑（到 :budget 就收尾，回到旧行为）。")

(defparameter +budget-continue-prompt+
  "继续（自动续跑）：上一步把步数预算用完了。不要复述进度，直接接着未完成的那一步做；做完照常走证据门与收口。"
  "自动续跑时喂给模型的 user 回合；只在 harness 会话里，不进面板。")

(defun budget-continue-limit ()
  "读 `EIKONAL_BUDGET_CONTINUE`：没设用默认，0 关掉，别的正整数是上限；写坏报错。"
  (let ((text (uiop:getenv "EIKONAL_BUDGET_CONTINUE")))
    (cond
      ((or (null text) (zerop (length text))) +budget-continue-limit-default+)
      (t (multiple-value-bind (parsed end)
             (parse-integer text :junk-allowed t)
           (unless (and parsed (= end (length text)) (>= parsed 0))
             (error "EIKONAL_BUDGET_CONTINUE=~s 不是非负整数。" text))
           parsed)))))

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
     (chat:chat-session-clear-live-answer session)
     (chat:chat-session-clear-tool-wait session))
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
  ; swallow-ok: 实时流刷新/回调的降级；回合结果已记录，失败最多少一次实时更新
  (ignore-errors
    (eikonal.harness.api:on-event
     (eikonal.harness.api.values:agent-ctx agent)
     :agent/assistant-stream
     (lambda (payload)
       (note-live-reasoning-frame session (getf payload :frame))))))

(defparameter +turn-event-flush-interval+ 0.1
  "事件驱动那条路两次真正读会话之间至少隔多少秒。

`session/event` 在一个回合里可能来几十条（step/start、assistant/message、tool/call、
tool/result……），每条都重算一遍行投影是浪费；事件只当「有变化」的信号，真正把新行交给
面板按这个间隔合并一次。收尾那一次无条件补，所以不会漏最后几条。")

(defun make-tool-wait-tracker (session)
  "Return an event callback that mirrors tool calls into SESSION's wait slot.

The model's reasoning for a step is finished by the time the harness appends
`:tool/call'; the live pane must stop showing it and say which tool is running
instead.  Pending calls are keyed by call id so a parallel batch reports the
newest still-running tool and clears only when the last one returns."
  (let ((lock (bt:make-lock "eikonal harness tool wait"))
        (pending (make-hash-table :test #'equal))
        (order '()))
    (lambda (event)
      (let ((type (eikonal.harness.api.values:event-type event))
            (data (eikonal.harness.api.values:event-data event)))
        (case type
          (:tool/call
           (let* ((id (getf data :call-id))
                  (name (getf data :name))
                  (arguments (getf data :arguments))
                  (preview (and (stringp arguments)
                                (chat:chat-tool-arguments-preview arguments))))
             (when (and (stringp name) (plusp (length name)))
               (bt:with-lock-held (lock)
                 (when id
                   (setf (gethash id pending) (list :name name :preview preview))
                   (pushnew id order :test #'equal)))
               (chat:chat-session-clear-live-reasoning session)
               (chat:chat-session-clear-live-answer session)
               (chat:chat-session-note-tool-wait session name :preview preview))))
          (:tool/result
           (let* ((message (getf data :message))
                  (id (getf message :tool-call-id))
                  (next nil))
             (bt:with-lock-held (lock)
               (when id
                 (remhash id pending)
                 (setf order (delete id order :test #'equal)))
               (setf next (loop for pending-id in order
                                for pending-entry = (gethash pending-id pending)
                                when pending-entry
                                  return pending-entry)))
             (if next
                 (chat:chat-session-note-tool-wait
                  session (getf next :name) :preview (getf next :preview))
                 (chat:chat-session-clear-tool-wait session)))))
        nil))))

(defun watch-turn-events (agent session flush &key on-event force-event-p)
  "订阅 AGENT 那本会话的 `session/event`，每来一条就叫一次 FLUSH；返回 disposer 或 NIL。

挂法与思考分片监听（WATCH-LIVE-REASONING）相同：在 agent 自己的 scope 上注册，别的
agent 的事件听不到。**按 SESSION 再滤一道**：同一个 scope 里可能有子 agent / 别的会话。
挂不上（没有 agent-loop、scope 已不在）返回 NIL，调用方回落到轮询。

FORCE-EVENT-P 给了就先把 EVENT 交给它；返回真时这次 FLUSH 不走 0.1 秒合并间隔。
工具调用行必须在工具开始跑之前就交给面板，否则长工具跑的那段时间里面板上只会有
上一段思考——这就是把 :tool/call 强制刷出来的地方。"
  ; swallow-ok: 实时流刷新/回调的降级；回合结果已记录，失败最多少一次实时更新
  (ignore-errors
    (let ((target (eikonal.harness.api.values:agent-session agent)))
      (eikonal.harness.api:on-event
       (eikonal.harness.api.values:agent-ctx agent)
       :session/event
       (lambda (subject event)
         (when (eq subject target)
           (when on-event
             (funcall on-event event))
           (funcall flush (and force-event-p
                               (funcall force-event-p event)))))))))

(defun run-turn-streaming (agent session prompt since on-message
                            &key max-steps max-tokens max-wall-ms
                                 budget-continue-limit budget-continue-prompt)
  "跑回合，同时把新行实时交给 ON-MESSAGE；返回（会话，交出去的行数，那些消息）三个值。

**主路是 `session/event` 订阅**（见 WATCH-TURN-EVENTS）：harness 每追加一条已提交事件就
叫一次，事件只当信号用，按 +TURN-EVENT-FLUSH-INTERVAL+ 合并，收尾无条件补一次 —— 所以
既有实时性，也不会每条事件都重算行投影。

**回合在 agent 线程上跑**（HN1.5.2）：本函数用 `START-TURN` 把回合提交到 agent 自己的
线程，随后在回合线程（本函数调用者）上等 `TURN-JOB-WAIT`。行投影因此在两处发生：
回合进行中的 `session/event` 回调在 agent 线程上投影（读写会话派生缓存的仍是推进回合的
那个线程）；回合结束后由本线程收尾补拍。后台 job 的生产线程也会 append，它们的回调
在别的线程上只能当信号丢掉。挂不上订阅时（没有 agent-loop 的树、scope 已不在）就没有
实时行，只有收尾那次补拍。

`APPROVAL-RETRY-TURN-WRAPPER` 通过 `START-TURN` 的 `:TURN-WRAPPER` 跟着回合走：
它把用户提问回答器从本线程带到 agent 线程，并在那里装审批重试的 handler-bind；
回合已经不在本线程执行，这些动态绑定不能留在外面。

**收尾那一次仍要和订阅回调串起来**：回合线程走到 `funcall flush t` 时，agent 线程上
可能还有一次 FLUSH 没跑完，两边都读到旧的 EMITTED 就会把最后一批行交两遍（2026-10-23
那次面板上重复的「Need head of error.」+ 工具调用就是这么来的）。所以 FLUSH 自己拿一把
可重入锁，`emitted` 的读—发—写整段在锁里。

顺带在 agent 的 scope 上挂一个思考分片监听（见 WATCH-LIVE-REASONING）：面板因此在模型
思考的那几十秒里也看得到内容，而不是等整步落盘。工具执行期间另由
`MAKE-TOOL-WAIT-TRACKER` 把工具名写进会话的等待槽（见
CHAT-SESSION-NOTE-TOOL-WAIT）：实时思考框改显示工具名和参数预览（命令、路径、
lisp-eval 的 form 等）。"
  ;; A new turn means the previous "finished, safe to restart" claim no longer
  ;; holds.  The cleanup below restores ready when this turn ends, so the
  ;; supervisor never stops the worker while a user message is being answered.
  (when (eikonal.selfmod:selfmod-pending-restart-p)
    (eikonal.conditions:with-noted-errors
      ("live-stream: clear restart-ready")
      (eikonal.selfmod:selfmod-clear-restart-ready)))
  ;; LET*：FLUSH 的初值要看见前面绑的 EMITTED / MESSAGES / LAST-FLUSH，并在调用时
  ;; SETF 它们；用 LET 的话闭包建在绑定之外，运行时报「EMITTED is unbound」。
  (let* ((emitted 0)
         (messages '())
         ;; 工具名要跨拍保留：调用在这一拍、结果在下一拍是常态（见 EMIT-TURN-ROWS）。
         (last-tool-name nil)
         (result nil)
         (last-flush 0)
         (flush-error-reported nil)
         ;; 谁有资格做行投影：回合线程（收尾补拍）与 agent 线程（回合进行中的
         ;; 事件回调）。事件来自哪里就在哪里投影，会话派生缓存的读写因此仍与
         ;; 回合推进同线程；其它线程（后台 job 的 producer）来的事件只当信号丢掉。
         (owner (bt:current-thread))
         (job-thread nil)
         (flush-lock (bt:make-recursive-lock "eikonal harness turn flush"))
         (live-watch (watch-live-reasoning agent session))
         (tool-wait-tracker (make-tool-wait-tracker session))
         (flush (lambda (&optional force)
                  (let ((thread (bt:current-thread)))
                    ;; 只在回合线程 / agent 线程上做投影（见本函数文档字符串）。
                    (unless (and (not force)
                                 (not (eq thread owner))
                                 (not (eq thread job-thread)))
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
                              ; swallow-ok: 实时流刷新/回调的降级；回合结果已记录，失败最多少一次实时更新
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
                       agent session (lambda (&optional force)
                                       (funcall flush force))
                       :on-event tool-wait-tracker
                       :force-event-p
                       (lambda (event)
                         (eq (eikonal.harness.api.values:event-type event)
                             :tool/call)))))
           (unwind-protect
                (let ((job (eikonal.harness.api:start-turn
                            agent prompt
                            :max-steps max-steps
                            :max-tokens max-tokens
                            :max-wall-ms max-wall-ms
                            :budget-continue-limit budget-continue-limit
                            :budget-continue-prompt budget-continue-prompt
                            ;; 审批重试的 handler-bind 得装在真正跑回合的线程上：
                            ;; 回合在 agent 线程上跑，外面这层 binding 看不见。
                            :turn-wrapper (approval-retry-turn-wrapper)
                            :recovery-policy
                            (make-chat-recovery-policy
                             session :auto-continue-limit budget-continue-limit))))
                  ;; 记住 agent 线程：回合进行中的事件回调就在它上面做行投影。
                  (setf job-thread (eikonal.harness.api:turn-job-thread job))
                  (multiple-value-bind (session-after reason metrics)
                      (eikonal.harness.api:turn-job-wait job)
                    (declare (ignore reason metrics))
                    (setf result session-after)))
             ; swallow-ok: 实时流刷新/回调的降级；回合结果已记录，失败最多少一次实时更新
             (when watch (ignore-errors (funcall watch)))
             ;; 收尾：把最后一拍之后再长出来的补交给面板。
             (funcall flush t)))
      ; swallow-ok: 实时流刷新/回调的降级；回合结果已记录，失败最多少一次实时更新
      (when live-watch (ignore-errors (funcall live-watch)))
      ;; 回合收尾兜底：最后那段思考/回答若没等到落盘（出错 / 被打断），实时框也要收掉。
      (chat:chat-session-clear-live-reasoning session)
      (chat:chat-session-clear-live-answer session)
      (chat:chat-session-clear-tool-wait session)
      ;; A structural change during this turn left a pending-restart request and
      ;; this turn is now over: write the ready marker so the supervisor stops
      ;; the worker here instead of mid-turn.  Put this in the unwind cleanup:
      ;; a run-turn error must not leave the supervisor waiting forever.
      (when (eikonal.selfmod:selfmod-pending-restart-p)
        ;; A failed ready-marker is a restart-control failure; keep the pending
        ;; state and report it through the noted-error inbox rather than
        ;; pretending the supervisor was signalled.
        (handler-case
            (eikonal.selfmod:selfmod-mark-restart-ready
             :session-id (format nil "chat:~a" (chat:chat-session-id session)))
          (error (condition)
            (eikonal.conditions:note-error-once
             "live-stream: mark restart-ready" condition)))))
    (values result emitted messages)))


(defun %asdf-progress-prefix-p (prefix line)
  "LINE starts with PREFIX (after optional indentation)."
  (let ((n (length prefix)))
    (and (<= n (length line))
         (string= prefix line :end2 n))))

(defun %asdf-progress-line-p (line)
  "Is LINE one of ASDF/COMPILE-FILE's progress lines?

Anchored to the start of the (trimmed) line: a sentence or source comment that
merely mentions `; compiling file` must survive in the transcript.  A
`; wrote ... .fasl` line counts even when it is the only progress line, which
the old outer guard missed (2026-11-21).
"
  (let ((line (string-left-trim '(#\Space #\Tab) line)))
    (or (%asdf-progress-prefix-p "; compiling file" line)
        (%asdf-progress-prefix-p "; compilation finished" line)
        (and (%asdf-progress-prefix-p "; wrote " line)
             (search ".fasl" line)))))

(defun %strip-asdf-progress (text)
  "Drop ASDF/COMPILE-FILE progress lines from a tool result shown in chat.

The model still gets the raw result through the tool; this is the transcript
rendering boundary.  Compiler warnings/errors do not match these prefixes and
stay visible."
  (if (not (and (stringp text)
                (some #'%asdf-progress-line-p
                      (uiop:split-string text :separator '(#\Newline)))))
      text
      (with-output-to-string (out)
        (dolist (line (uiop:split-string text :separator '(#\Newline)))
          (unless (%asdf-progress-line-p line)
            (write-line line out))))))

(defun %display-compile-text (text)
  "Strip ASDF progress from any transcript text; keep warnings/errors and prose.

Applied to tool results and ordinary assistant text: a model that pasted a
build log into its answer should not fill the chat with `; compiling file`."
  (let ((stripped (%strip-asdf-progress text)))
    (if (and (stringp text)
             (plusp (length text))
             (zerop (length (string-trim '(#\Space #\Tab #\Newline) stripped))))
        "(ASDF compile output omitted)"
        stripped)))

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
     (chat:make-chat-message :assistant (%display-compile-text (getf row :text))
                             :final-p (and (getf row :final) t)))
    (:tool-call
     (chat:make-chat-message :assistant
                             (format nil "~a ~a"
                                     (getf row :name)
                                     (or (getf row :arguments) ""))
                             :kind :tool-call
                             ;; 工具名带给面板：它照名字挑图标与标题
                             ;; （见 CHAT-MESSAGE-DISPLAY-CATEGORY）。
                             :tool-name (or tool-name (getf row :name))
                             ;; 过程行的实时计时从这条消息出现在面板上开始。
                             :live-start (get-internal-real-time)))
    (:tool-result
     (chat:make-chat-message :assistant (%display-compile-text (getf row :text))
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
