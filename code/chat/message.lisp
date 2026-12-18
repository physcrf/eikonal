;;; 一条消息：结构、构造、打印与 describe。
;;; 会话与回合见 SESSION.LISP / TURN.LISP。
(cl:in-package #:eikonal.chat)

;;; ---------------------------------------------------------------------------
;;; 一条消息
;;; ---------------------------------------------------------------------------

(defstruct (chat-message (:constructor %make-chat-message))
  "对话里的一条：谁说的（ROLE）、说了什么（TEXT）、它属于哪一类（KIND），它是不是
一条错误（ERROR-P），它是不是一次**正式回答**（FINAL-P），以及这件事**花了多久**
（DURATION，秒）。

ROLE 是 `:user` / `:assistant` / `:system`；KIND 是 `:text` / `:reasoning` /
`:tool-call` / `:tool-result` / `:error` / `:interrupt`。工具调用与推理过程也各算一条，
这样聊天框一条不漏地按顺序显示，而不用知道后端挂了哪些工具。`:interrupt` 不是模型说的，
是「这一回合被人按 C-c C-c 打断了」那条界面说明（见 DSH 后端）。

FINAL-P 是「这是模型这一回合的**正式回答**」：助手那一步没有工具调用的 text。它只用来
标记正式回答，**折叠不按它分**：助手写的正文（正式回答与中间叙述）都不折，只有思考、
工具调用与结果折，报错/打断照旧整段显示（见 FOLD.LISP 的
CHAT-MESSAGE-DEFAULT-FOLD-P）。后端的最终回答默认带这个记号（见 MAKE-CHAT-MESSAGE
的默认），中间叙述由后端明确传 NIL 压掉。用户自己那条不是正式回答（它靠 role 保持
可见，不靠这个记号）。

DURATION 是**这件事自己的**耗时（工具从调用到结果、思考那一步的生成时间），没有就
是 NIL —— 后端不知道（假后端、旧会话）、或者这件事本身就与时间无关（正文）。它是可读
可写的：后端在回合收尾、耗时算得出来之后才补上（工具开始那一刻还不知道结果几时回来，
见 DSH 后端的 RUN-TURN-STREAMING / TURN-ROW-DURATIONS）。

TOOL-NAME 是工具行用的工具名（`bash` / `read` / `edit` …），面板照它挑图标与标题
（见 CHAT-MESSAGE-TOOL-NAME 与 CHAT-MESSAGE-DISPLAY-CATEGORY）；不是工具行就是 NIL。

TIMESTAMP 是这条消息的发送时间（GET-UNIVERSAL-TIME 的读数，可读、创建时定），面板拿它
给你的消息画一行 `HH:MM`（见 GUI 的 CHAT-DRAW-USER-MESSAGE）。它是**唯一**进落盘往返的
时间信息（见 STORE.LISP）；旧会话没有这一格，读回来是 NIL。"
  (role :assistant :read-only t :type keyword)
  (text "" :read-only t :type string)
  (kind :text :read-only t :type keyword)
  (error-p nil :read-only t :type boolean)
  (final-p nil :read-only t :type boolean)
  (duration nil :type (or null real))
  ;; 工具调用开始执行的**本机时间**（内部时间单位）。只在这次内存里的消息上有效，
  ;; 不落盘：实时思考框和过程行的计时靠它；落盘的耗时看 DURATION。
  (live-start nil :type (or null real))
  ;; 这条消息的**发送时间**（GET-UNIVERSAL-TIME 的读数）。面板拿它给你的每条消息在正文
  ;; **下面**画一行 `HH:MM`（见 GUI 的 CHAT-DRAW-USER-MESSAGE）；落盘会 round-trip（见
  ;; STORE.LISP），重启之后时间还在。旧会话、以及手工按位置造出来的消息是 NIL —— 那时
  ;; 面板不给它画时间行，不硬编一个时间。
  (timestamp nil :read-only t :type (or null integer))
  ;; 这一次工具调用/结果用的是**哪个工具**（`bash` / `read` / `edit` …；后端给的名字，
  ;; 界面据此挑图标与标题，见 CHAT-MESSAGE-DISPLAY-CATEGORY）。别的种类是 NIL。旧会话
  ;; 里没有这一格，界面从正文开头认回来 —— 取用一律走 CHAT-MESSAGE-TOOL-NAME。
  (%tool-name nil :type (or null string))
  ;; **跑着时合并出来的工具行**里，结果那一段的正文（调用正文之后的部分）。见
  ;; FOLD.LISP 的 CHAT-MERGE-TOOL-CALL-AND-RESULT：调用与结果并成一条之后，正文是
  ;; 「调用 + 换行 + 结果」，而折叠行的摘要不该拿调用参数（JSON）来说话 —— 结果那一段
  ;; 才说得清这一步干了什么（用户 2026-11-04 报「只有思考折叠行显示了内容，其他都是
  ;; 空内容」）。别的消息（含后端直接给的工具调用）是 NIL。
  (merged-result nil :type (or null string))
  ;; **渲染缓存**（不落盘、不参与 round-trip）：Markdown 解析结果与折叠行那句本机摘要，
  ;; 第一次画时算，之后同一对象反复重放直接复用。正文是只读的，缓存不会失效；长会话
  ;; 每次收尾都要整段重放，省下的就是每个对象重复解析的那部分（见 MARKDOWN.LISP /
  ;; SUMMARY.LISP 的同名取用函数）。
  (markdown-cache nil)
  (markdown-cached-p nil :type boolean)
  (summary-cache "" :type string)
  (summary-cached-p nil :type boolean))

(defun make-chat-message (role text &key (kind :text) error-p
                                       (final-p (and (eq role :assistant)
                                                     (eq kind :text)))
                                       duration tool-name live-start
                                       (timestamp (get-universal-time)))
  "造一条消息。ROLE 是 `:user` / `:assistant` / `:system`。

每个槽都校验：后端回一个 nil 正文或非关键字的 role，原来会一路带到绘制/拼接那里才以
别的面貌炸开（比如 STRING-TRIM 一个 nil），在这里报清楚得多。

FINAL-P 缺省是「这就是一次正式回答」：助手 + `:text` 才算（见 CHAT-MESSAGE 那段）。
后端要标**中间叙述**（模型在两步工具调用之间写的那句话）就显式传 `:final-p nil` ——
那种正文不该整段铺开，它属于「两个正式回答之间」的东西。用户与系统消息的默认都是 NIL。

DURATION 这件事花了多少秒（可缺，NIL = 不知道），见 CHAT-MESSAGE 那一段。

TIMESTAMP 是这条消息的发送时间（GET-UNIVERSAL-TIME 的读数；缺省「现在」）—— 面板拿它
给你的消息画一行 `HH:MM`。**从盘上读回来时必须显式传记录里的值**（见 STORE.LISP 的
CHAT-MESSAGE-FROM-PLIST），否则会按默认填成「这次启动的时刻」，旧消息的时间就成了假的。

TOOL-NAME 是工具调用/结果用的那个工具名（可缺，NIL = 不知道或不是工具行）—— 面板照它
挑图标与标题（见 CHAT-MESSAGE-DISPLAY-CATEGORY）。"
  (check-type role keyword)
  (check-type text string)
  (check-type kind keyword)
  (check-type error-p boolean)
  (check-type final-p boolean)
  (check-type duration (or null real))
  (check-type live-start (or null real))
  (check-type tool-name (or null string))
  (check-type timestamp (or null integer))
  (%make-chat-message :role role :text text :kind kind :error-p error-p
                      :final-p final-p :duration duration :%tool-name tool-name
                      :live-start live-start :timestamp timestamp))

(defun %chat-message-tool-name (message)
  "读 CHAT-MESSAGE 的工具名那格（结构槽 CHAT-MESSAGE-%TOOL-NAME 的包装）。

结构槽自己那个访问器叫 `CHAT-MESSAGE-%TOOL-NAME`，名字怪，所以 FOLD.LISP 里统一用这个
名字读；公开面是 CHAT-MESSAGE-TOOL-NAME —— 它在工具名为空时**从正文开头认回来**（旧会话
没有这一格），这里只回答「结构里存的是什么」。"
  (chat-message-%tool-name message))


(defmethod print-object ((message chat-message) stream)
  (print-unreadable-object (message stream :type t :identity t)
    (format stream "~(~a~)/~(~a~) ~d chars~@[ tool=~a~]"
            (chat-message-role message)
            (chat-message-kind message)
            (length (chat-message-text message))
            (chat-message-tool-name message))))

(defmethod describe-object ((message chat-message) stream)
  (format stream "~&~a~%  role: ~(~a~)~%  kind: ~(~a~)~%  tool: ~a~%"
          message
          (chat-message-role message)
          (chat-message-kind message)
          (or (chat-message-tool-name message) "(none)"))
  (format stream "  chars: ~d~%  error: ~a~%  final: ~a~%  duration: ~a~%  timestamp: ~a~%"
          (length (chat-message-text message))
          (chat-message-error-p message)
          (chat-message-final-p message)
          (chat-message-duration message)
          (chat-message-timestamp message)))
