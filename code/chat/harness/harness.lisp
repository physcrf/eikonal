;;; HARNESS.LISP 拆分中的剩余部分；文件头与装树入口见 HARNESS-BACKEND.LISP。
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
