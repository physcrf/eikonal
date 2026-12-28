;;; 定义 eikonal.chat 包：对话模型（消息、会话）与后端协议的导出符号。
(cl:in-package #:common-lisp-user)

(defpackage #:eikonal.chat
  (:use
   #:common-lisp)

  (:local-nicknames
   (#:base #:eikonal.base))

  (:export
   ;; 一条消息
   #:chat-message
   #:chat-message-role
   #:chat-message-text
   #:chat-message-kind
   #:chat-message-error-p
   ;; 这条是不是模型这一回合的**正式回答**（助手那步没有工具调用的 text）；界面据此只把
   ;; 正式回答整段铺开，两个正式回答之间的东西全并进一个折叠框（见 FOLD.LISP）。
   #:chat-message-final-p
   ;; 这一条自己的耗时（秒；工具从调用到结果、思考那一步的生成时间），见 CHAT.LISP
   #:chat-message-duration
   ;; 这一条的发送时间（GET-UNIVERSAL-TIME 的读数；旧会话是 NIL），面板拿它给你的消息画
   ;; 一行 `HH:MM`（见 GUI 的 CHAT-DRAW-USER-MESSAGE）。
   #:chat-message-timestamp
   #:make-chat-message
   ;; 消息的 document 投影（MESSAGE-NODE.LISP）：一条消息一个 block 节点，
   ;; 会话可以整体变成一个 simple-document 给文档窗口画。
   #:message-node
   #:message-node-message
   ;; C-, 引用折叠：定位行末的 toggle 小块与引用正文结束哨兵（显示用，不改变消息文本）。
   #:chat-reference-toggle
   #:chat-reference-toggle-id
   #:chat-reference-toggle-line-count
   #:chat-reference-toggle-p
   #:chat-reference-end-marker
   #:chat-reference-end-marker-id
   #:chat-reference-end-marker-p
   #:make-chat-reference-toggle
   #:make-chat-reference-end-marker
   #:chat-reference-fold-key
   #:chat-reference-location-line-p
   #:chat-reference-nodes
   #:*message-expanded-p*
   #:*meta-ink*
   #:*process-summary-fitter*
   #:make-message-node
   #:chat-session-document
   ;; 转录外观：主题设置 *CHAT-PRESENTATION*，界面读这些访问器（PRESENTATION.LISP）。
   #:*chat-presentation*
   #:chat-presentation-value
   #:chat-presentation-feature
   #:chat-presentation-role-header-p
   #:chat-presentation-inline-time-p
   #:chat-presentation-right-time-p
   #:chat-presentation-signature
   #:chat-presentation-gap
   #:chat-presentation-time-position
   ;; 过程行行首的图标对象（数据在 CHAT，画法在 GUI 的 chat-icons）。
   #:chat-icon-object
   #:chat-icon-category
   #:chat-icon-ink
   #:make-chat-icon
   #:chat-live-tool-timer
   #:chat-live-tool-timer-seconds
   #:chat-live-tool-timer-ink
   #:*chat-transcript-running*
   #:chat-message-live-timer-p
   #:chat-process-category
   #:chat-process-title
   #:chat-process-header-nodes
   ;; T8c-2：摊平投影与其位置查询（消息下标 / 消息内偏移）。
   #:chat-session-flat-nodes
   #:chat-flat-node-message
   #:chat-flat-message-at-position
   #:chat-flat-message-at-offset
   #:chat-session-markdown
   ;; 身份（persona）：闭集、名字/前缀/标签，以及按页面路径推默认。
   #:chat-persona-p
   #:chat-persona-name
   #:chat-persona-prefix
   #:chat-persona-prefix-for-mode
   #:chat-persona-label
   #:chat-persona-summary
   #:chat-persona-label-for-prefix
   #:chat-persona-names
   #:chat-persona-from-name
   #:chat-persona-for-path
   #:register-chat-persona
   #:unregister-chat-persona
   ;; 一次对话
   #:chat-session
   #:chat-session-id
   #:generate-chat-session-id
   #:make-chat-session
   #:chat-session-anchor
   ;; 会话登记表与锚点继承：一个目录一条**当前**会话，文件继承最靠根的祖先会话
   #:find-chat-session
   #:chat-session-for-anchor
   ;; 开新对话：给同一个锚点再登记一条当前会话，旧的留下（照常落盘）
   #:new-chat-session
   #:chat-anchor-for-path
   #:inherit-chat-anchor
   #:register-chat-session
   #:all-chat-sessions
   ;; 一个工作区（锚点目录）下的一整串对话：列出来、切回去（见 SESSION-REGISTRY.LISP）
   #:chat-workspace-sessions
   #:switch-chat-session
   ;; 对话管理（*Chats* 列表）：标题 / 创建 / 最后活动 / 文件夹，以及按文件夹过滤的清单
   #:chat-session-title
   ;; 这一条对话的身份：显式选择（NIL = auto）与发送那一刻按页面推出的默认。
   #:chat-session-persona
   #:chat-session-page-persona
   #:chat-session-created-at
   #:chat-session-last-active-at
   #:chat-session-folder
   #:chat-session-display-title
   #:chat-session-derived-title
   #:chat-session-last-active
   #:chat-session-touch
   #:chat-session-list
   #:chat-session-set-folder
   #:chat-session-hidden-p
   #:chat-session-backend
   ;; 后端给这条对话的持久身份（dsh 是 session id）；跨进程续聊靠它，见 CHAT-BACKEND-OPEN
   #:chat-session-backend-session
   #:chat-session-state
   #:chat-session-compacting-p
   ;; 有人按 C-c C-c 要打断**这一回合**（后端确认请求送出后立起来，下一个回合开始时清掉）
   #:chat-session-interrupt-requested-p
   #:chat-session-messages
   #:chat-session-message-count
   #:chat-session-last-context
   ;; 这一回合的计时与用量：面板底下那行状态画的就是它们（见 GUI 的 CHAT-STATUS-TEXT）。
   #:chat-seconds-since
   #:chat-session-turn-elapsed
   #:chat-session-turn-duration
   #:chat-session-turn-usage
   #:chat-session-turn-steps
   #:chat-session-turn-ended-at
   #:chat-session-turn-context
   #:chat-session-turn-thread
   #:chat-append
   #:chat-append-message
   #:chat-send
   #:chat-turn-busy
   ;; 一次回合的两半：界面拿它们把「记下用户那条」与「跑后端」分到不同线程上（见 GUI 层）。
   #:chat-begin-turn
   #:chat-finish-turn
   #:chat-abort-turn
   #:chat-stale-turn-sessions
   #:chat-repair-stale-turns
   #:chat-supervise-stop
   #:*stop-supervisor-grace-seconds*
   #:*stop-supervisor-dump-backtraces-p*
   ;; 请后端打断当前回合（C-c C-c；跨线程的一条，见 CHAT.LISP 的 CHAT-INTERRUPT-TURN）
   #:chat-interrupt-turn
   ;; 输入框历史（见 HISTORY.LISP）：历史条目、翻历史的游标与两个翻页接口。
   #:chat-history-entries
   #:chat-history-cursor
   #:chat-history-cursor-entries
   #:chat-history-cursor-index
   #:chat-history-cursor-draft
   #:make-chat-history-cursor
   #:chat-history-reset
   #:chat-history-previous
   #:chat-history-next
   ;; 长消息的默认略缩（见 FOLD.LISP）：判断一条消息折不折、以及那一行摘要写什么。
   #:chat-message-default-fold-p
   #:chat-message-fold-summary
   #:chat-message-fold-label
   #:chat-text-fold-summary
   #:chat-text-fold-size
   ;; 一块过程内容里每一行怎么露面（见 PRESENTATION.LISP）：dsh web 那套「图标 + 标题」
   ;; 按工具名分档，界面照 CHAT-PROCESS-CATEGORY / CHAT-PROCESS-TITLE 挑图标与标题，
   ;; 摘要走 CHAT-MESSAGE-FOLD-SUMMARY。
   #:chat-message-tool-name
   ;; 一串东西并成一个折叠块（见 FOLD.LISP）：切项、判定、合并后的摘要。
   #:chat-message-foldable-p
   #:chat-process-group-key
   #:chat-transcript-items
   #:chat-message-fold-key
   #:chat-process-group-summary
   #:chat-tool-arguments-preview
   ;; 过程串：折叠时一行总账（次数；用时归底部状态行），展开才逐条列；空消息不占行。
   #:*group-expanded-p*
   #:chat-group-summary-node
   #:chat-message-blank-p
   #:chat-empty-code-block-p
   #:chat-normalize-blocks
   ;; 折叠行上那句**总结语句**（见 SUMMARY.LISP）：本地模型现生成、按消息缓存、后台串行跑；
   ;; 语言中立的这一层只登记提供方 / 回调、排队与缓存，真正的模型调用由界面那侧登记。
   #:chat-message-summary
   #:chat-summary-preview
   #:chat-summary-provider
   #:chat-register-summary-provider
   #:chat-summary-updated-hook
   #:chat-register-summary-updated-hook
   ;; 模型**此刻正在生成**的思考（还没落成一条消息）：后端边收流式分片边追加，界面画一个
   ;; 固定高度的实时框（见 CHAT.LISP 与 GUI 的 CHAT-DRAW-LIVE-REASONING）。
   #:chat-session-live-reasoning
   #:chat-session-note-live-reasoning
   #:chat-session-clear-live-reasoning
   #:chat-session-live-reasoning-start
   #:chat-session-live-output-at
   #:chat-register-live-updated-hook
   ;; 模型此刻正在生成的回答正文（`:text-delta`；与思考对称，见 CHAT.LISP）。
   #:chat-session-live-answer
   #:chat-session-note-live-answer
   #:chat-session-clear-live-answer
   ;; 正在执行的工具名与参数预览（`:tool/call` 起、`:tool/result` 止）：实时思考框
   ;; 在工具执行期间显示它，而不是停在上一段思考上。
   #:chat-session-waiting-tool
   #:chat-session-waiting-tool-preview
   #:chat-session-note-tool-wait
   #:chat-session-clear-tool-wait
   ;; 这一回合收到过多少片实时数据（看门狗的活动进度；见 CHAT.LISP）
   #:chat-session-activity
   #:chat-session-note-activity
   ;; 模型正停在面板上等用户回答（问人工具；见 CHAT.LISP 与 QUESTIONS.LISP）：等人期间
   ;; 停滞看门狗把计时往后推，不把有界的等待误报成卡住。
   #:chat-session-awaiting-user-p
   #:chat-session-note-awaiting-user
   ;; 助手回答的 Markdown → 富文本块（见 MARKDOWN.LISP）：界面本地渲染，不请云端模型。
   #:chat-markdown-blocks
   ;; 带渲染缓存的那一个：同一消息反复重放不再重复解析（见 MARKDOWN.LISP）
   #:chat-message-markdown-blocks
   ;; 会话落盘（见 STORE.LISP）：状态目录、落盘文件、读回与写出。
   #:chat-state-directory
   ;; 临时目录与诊断日志（不是用户状态；日志、截图、探针产物尽量放 /tmp）
   #:chat-temp-directory
   #:chat-diagnostic-directory
   ;; 工作区（锚点目录）在 chats/ 下的那一层：目录名规则与目录本身（见 STORE.LISP）
   #:chat-workspace-key
   #:chat-workspace-directory
   ;; 一条会话的落盘文件：chats/<工作区>/<id>.sexp
   #:chat-session-pathname
   #:chat-store-save
   ;; 「这条会话变了」：标脏 + 节流落盘（改标题/文件夹之后要叫一声）
   #:chat-store-note-change
   #:chat-store-load
   #:*chat-store-error-hook*
   ;; 落盘时每条消息正文的上限（字符数；见 STORE.LISP）
   #:+chat-store-message-text-limit+
   ;; 回合停滞看门狗（见 WATCHDOG.LISP）：连着这么久没有新消息就 dump 一次线程栈。
   #:*chat-turn-stall-seconds*
   ;; 把「当前页面正文」拼到发给后端的文本前面（见 GUI 的 CURRENT-PAGE-CONTEXT）
   #:chat-attach-context
   ;; 后端协议
   #:chat-backend
   #:chat-backend-name
   ;; 后端用的模型的可读名字（界面写在窗口最下面那条 info 行上，见 GUI 的
   ;; CHAT-DIRECTORY-AND-MODEL-LINE）
   #:chat-backend-model
   #:chat-backend-status
   #:chat-backend-reasoning-effort
   #:chat-backend-open
   #:chat-backend-send
   #:chat-backend-close
   ;; 打断当前回合的请求（C-c C-c；跨线程的一条）
   #:chat-backend-interrupt
   #:chat-backend-turn-open-p
   #:chat-backend-compact
   ;; 目标 / 计划模式（可选能力；不支持的后端给缺省方法）
   #:chat-backend-goal-command
   #:chat-backend-set-plan-mode
   ;; 动作空间模式切换（顶部模式标签的鼠标选择；不支持的后端给缺省方法）
   #:chat-backend-set-action-space
   ;; 拆掉后端空着的资源（dsh：没有 agent 的空闲树；手动/定时回收共用）
   #:chat-backend-reclaim-idle
   ;; 退出前的整体收尾（按进程，不是按会话）：见 SHUTDOWN-CHAT
   #:chat-backend-shutdown
   #:shutdown-chat
   ;; editor bridge: what the model may read from open buffers
   #:editor-bridge
   #:make-editor-bridge
   #:*editor-bridge*
   #:editor-bridge-active-p
   #:editor-bridge-for-session
   #:*editor-bridge-selector*
   #:editor-buffers
   #:editor-buffer
   #:editor-current-buffer
   #:editor-current-page
   #:editor-query
   #:register-chat-backend
   #:find-chat-backend
   #:all-chat-backends
   #:default-chat-backend
   #:*default-chat-backend-name*
   ;; 模型向人提问时界面从哪儿拿答案（见 CHAT.LISP 末尾那一节）
   #:*user-question-answerer*
   ;; 自带的假后端
   #:echo-chat-backend
   #:echo-chat-backend-script
   ;; 自开发闭环的工单（BL1，BUG-TICKET.LISP）：一个症状一张票，跨回合活着。
   ;; 票是机器状态（症状/现场/探针/证据/commits/状态），ledger 是给人读的投影。
   #:bug-ticket
   #:bug-ticket-p
   #:bug-ticket-id
   #:bug-ticket-slug
   #:bug-ticket-slugify
   #:bug-ticket-title
   #:bug-ticket-symptom
   #:bug-ticket-kind
   #:bug-ticket-status
   #:bug-ticket-status-keyword
   #:bug-ticket-status-label
   #:bug-ticket-created-at
   #:bug-ticket-updated-at
   #:bug-ticket-scene
   #:bug-ticket-state
   #:bug-ticket-records
   #:bug-ticket-paint-trace
   #:bug-ticket-error-inbox
   #:bug-ticket-crash-log
   #:bug-ticket-probe
   #:bug-ticket-parent-rev
   #:bug-ticket-evidence-id
   #:bug-ticket-commits
   #:bug-ticket-notes
   #:make-bug-ticket
   #:bug-ticket-directory
   #:bug-ticket-pathname
   #:bug-ticket-load
   #:bug-ticket-list
   #:bug-ticket-save
   #:bug-ticket-capture
   #:bug-ticket-set-status
   #:bug-ticket-note
   #:bug-ticket-one-line
   #:bug-ticket-render-markdown
   #:bug-ticket-write-ledger
   #:bug-ticket-close))
