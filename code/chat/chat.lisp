;;; 聊天（CHAT）：一次对话的模型，以及与「谁来回答」无关的后端协议。
;;;
;;; 这一层是**语言中立、界面无关**的：它不认识 CLIM，也不认识 dsh。它只做三件事 ——
;;;
;;;   1. 记住一次对话（CHAT-SESSION 上的消息序列、它属于哪个项目与缓冲区、用的哪个
;;;      后端、现在是空闲还是在等回答）；
;;;   2. 规定后端要回答什么（CHAT-BACKEND 的四个泛函数：开、发、关、报名字）；
;;;   3. 把两者接起来（CHAT-SEND：追加用户那条、调后端、把回来的消息按顺序记下）。
;;;
;;; 后端按名字登记（*CHAT-BACKENDS*）。ECHO-CHAT-BACKEND 是本包自带的假后端，不发
;;; 任何请求 —— 无窗审计用它，dsh 后端还没加载时聊天框也不至于空转。真正的后端在
;;; 别的系统里（EIKONAL.CHAT.HARNESS 把 dsh 的 minimal driver 接进来），加载时自己登记，
;;; 所以这个包不依赖任何模型侧的东西。
;;;
;;; 一次对话是「会话」而不是「窗口」：同一个会话可以被多个窗口显示，窗口关掉也不该
;;; 丢掉对话内容。
(cl:in-package #:eikonal.chat)

;; 落盘（STORE.LISP）与停滞看门狗（WATCHDOG.LISP）在本文件**之后**加载，而 CHAT-APPEND /
;; CHAT-BEGIN-TURN / CHAT-FINISH-TURN / SHUTDOWN-CHAT 运行时要用它们 —— 先说一声，免得
;; 编译本文件时当成没这几个函数（照 GUI 层给 MAKE-CHAT-RACK 写 ftype 的做法）。
(declaim (ftype (function (&optional t) t) chat-store-note-change))
(declaim (ftype (function () t) chat-store-save))
;; *CHAT-STORE-HOLD-SAVES* 的 defvar 在 STORE.LISP（本文件之后加载）。**必须在这儿先说是
;; special**：不然 CHAT-BEGIN-TURN 里那个 LET 会被当词法绑定，而 STORE.LISP 里读的是全局
;; 值 —— 实测「一次回车只写一次盘」直接失效（写了两次）。同 CHAT-STORE-SAVE 那些 ftype
;; 的道理：跨文件、后加载的编译期声明要先立。
(declaim (special *chat-store-hold-saves*))
(declaim (ftype (function (t t t t &key (:turn-open-p t) (:waiting-p t)) t) chat-watchdog-start))
(declaim (ftype (function (t) t) chat-watchdog-stop))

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

FINAL-P 是「这是模型这一回合的**正式回答**」：助手那一步没有工具调用的 text。界面据此
只把**正式回答**整段铺开，两个正式回答之间的东西（思考、工具调用与结果、中间叙述、
报错、打断）全并进一个折叠框（见 FOLD.LISP）。后端的最终回答默认就带这个记号（见
MAKE-CHAT-MESSAGE 的默认）；中间叙述由后端明确传 NIL 压掉。用户自己那条不是正式回答
（它靠 role 保持可见，不靠这个记号）。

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
  ;; 这条消息的**发送时间**（GET-UNIVERSAL-TIME 的读数）。面板拿它给你的每条消息在正文
  ;; **下面**画一行 `HH:MM`（见 GUI 的 CHAT-DRAW-USER-MESSAGE）；落盘会 round-trip（见
  ;; STORE.LISP），重启之后时间还在。旧会话、以及手工按位置造出来的消息是 NIL —— 那时
  ;; 面板不给它画时间行，不硬编一个时间。
  (timestamp nil :read-only t :type (or null integer))
  ;; 这一次工具调用/结果用的是**哪个工具**（`bash` / `read` / `edit` …；后端给的名字，
  ;; 界面据此挑图标与标题，见 CHAT-MESSAGE-DISPLAY-CATEGORY）。别的种类是 NIL。旧会话
  ;; 里没有这一格，界面从正文开头认回来 —— 取用一律走 CHAT-MESSAGE-TOOL-NAME。
  (%tool-name nil :type (or null string))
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
                                       duration tool-name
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
  (check-type tool-name (or null string))
  (check-type timestamp (or null integer))
  (%make-chat-message :role role :text text :kind kind :error-p error-p
                      :final-p final-p :duration duration :%tool-name tool-name
                      :timestamp timestamp))

(defun %chat-message-tool-name (message)
  "读 CHAT-MESSAGE 的工具名那格（结构槽 CHAT-MESSAGE-%TOOL-NAME 的包装）。

结构槽自己那个访问器叫 `CHAT-MESSAGE-%TOOL-NAME`，名字怪，所以 FOLD.LISP 里统一用这个
名字读；公开面是 CHAT-MESSAGE-TOOL-NAME —— 它在工具名为空时**从正文开头认回来**（旧会话
没有这一格），这里只回答「结构里存的是什么」。"
  (chat-message-%tool-name message))

;;; ---------------------------------------------------------------------------
;;; 一次对话
;;; ---------------------------------------------------------------------------

(defclass chat-session ()
  ((%id :initarg :id :initform nil :accessor chat-session-id)
   (%anchor :initarg :anchor :initform nil :reader chat-session-anchor)
   (%backend :initarg :backend :initform nil :accessor chat-session-backend)
   ;; 后端给这条对话的**持久身份**：dsh 那边是它自己的 session id（见
   ;; EIKONAL.CHAT.HARNESS 的 CHAT-BACKEND-OPEN）。跨进程要续上同一条模型会话，所以它
   ;; **要落盘**（见 STORE.LISP 的 CHAT-SESSION-PLIST）；后端不认这个身份就留 NIL，
   ;; 别的后端照旧每次新开。聊天层不解释它，只负责搬运与保存。
   (%backend-session :initform nil :accessor chat-session-backend-session)
   ;; 消息按时间顺序存（末尾追加）；CHAT-SESSION-MESSAGES 直接交出这份。
   ;; **尾指针 + 条数**：只存表头的话，每次 CHAT-APPEND 都要 NCONC 走一遍整条链
   ;; （O(n)），长会话里每条消息都付一次；条数也省掉界面反复 LENGTH。两者都由
   ;; (SETF %CHAT-MESSAGE-LIST) 的 :AFTER 方法和 CHAT-APPEND 维护，读的地方不必自己算。
   (%messages :initform '() :accessor %chat-message-list)
   (%message-tail :initform nil :accessor %chat-message-tail)
   (%message-count :initform 0 :accessor %chat-message-count)
   ;; 消息链的写锁。回合线程（后端 publish）、看门狗线程（停滞说明）、frame 线程
   ;; （模型提问的卡片）都会 CHAT-APPEND；没有锁时并发 append 会丢消息或把 tail 指到
   ;; 一条已经不在链上的 cons。读侧仍然交副本（见 CHAT-SESSION-MESSAGES），但复制也要
   ;; 在锁里做，否则可能复制到「cdr 已接上、count 还没加」的中间态。
   (%message-lock :initform (bt:make-lock "eikonal chat session messages")
                  :reader chat-session-message-lock)
   (%state :initform :idle :accessor chat-session-state)
   ;; 回合代际：每开一个回合加一。看门狗在别的线程上跑，收尾时若后端还有回合没关，
   ;; 它会继续盯；下一回合开始后旧看门狗的 progress 闭包已经过时，代际对不上就不该
   ;; 再往会话里写「这一回合卡住」。见 WATCHDOG.LISP 的 TURN-SERIAL。
   (%turn-serial :initform 0 :accessor chat-session-turn-serial)
   ;; 跑这一回合的线程（界面层起，见 SEND-CHAT-MESSAGE）；退出时 SHUTDOWN-CHAT 等它收尾
   ;; 后再 join。NIL 表示当前没有回合线程。
   (%turn-thread :initform nil :accessor chat-session-turn-thread)
   ;; 最近一次随回合附给后端的「当前页面正文」原文（没附过就是 NIL）；见
   ;; CHAT-ATTACH-CONTEXT。留着它只为不把同一段正文重复堆进会话历史。
   (%last-context :initform nil :accessor chat-session-last-context)
   ;; 这一回合的计时与用量（面板底下那行状态画的就是它，见 CHAT-SESSION-TURN-ELAPSED）：
   ;; 开回合记起始时钟，收尾记总秒数；用量由**后端**在回合里报上来（dsh 那边从回合事件
   ;; 折算，见 EIKONAL.CHAT.HARNESS::NOTE-TURN-USAGE），后端不报就是 NIL。用量是个 plist，
   ;; 键用 dsh token-meter 那套：`:UNCACHED-INPUT-TOKENS'／`:OUTPUT-TOKENS'／
   ;; `:TOTAL-TOKENS'，可能还有 `:CACHE-READ-TOKENS'／`:CACHE-WRITE-TOKENS'／
   ;; `:REASONING-TOKENS'；界面只认前三个。
   (%turn-started-at :initform nil :accessor chat-session-turn-started-at)
   (%turn-duration :initform nil :accessor chat-session-turn-duration)
   (%turn-usage :initform nil :accessor chat-session-turn-usage)
   ;; 回合统计（dsh web 收尾那排数字 / 后面的状态行）：步数（模型请求次数）、结束时间
   ;; （UNIVERSAL-TIME）与上下文占用（plist `:USED` / `:WINDOW`）。后端不报就 NIL。
   (%turn-steps :initform nil :accessor chat-session-turn-steps)
   (%turn-ended-at :initform nil :accessor chat-session-turn-ended-at)
   (%turn-context :initform nil :accessor chat-session-turn-context)
   ;; 有人按 C-c C-c 要打断**这一回合**（见 CHAT-INTERRUPT-TURN）。它只在后端确认
   ;; 「请求送出去了」之后才立起来，下一个回合开始时清掉：界面据此把底下那行状态画成
   ;; 「打断中……」（见 GUI 的 CHAT-STATUS-TEXT）。**不是「真的被打断了」** —— 那件事
   ;; 只有回合收尾时的记录与那条打断说明说得准（见 DSH 后端的 TURN-END-REASON）。
   (%interrupt-requested-p :initform nil :accessor chat-session-interrupt-requested-p)
   ;; 模型**此刻正在生成**的思考正文（还没落成一条消息）。后端边收流式分片边追加（见
   ;; CHAT-SESSION-NOTE-LIVE-REASONING）；界面在面板末尾画一个固定高度的实时框（见 GUI
   ;; 的 CHAT-DRAW-LIVE-REASONING），那一步一结束就清空、换成正式那条「思考」消息。
   ;; 它是**短暂状态**，不进消息表、不落盘。
   (%live-reasoning :initform "" :accessor %chat-session-live-reasoning)
   ;; 模型**此刻正在生成**的回答正文（还没落成一条消息）。与上面那条同一个机制，
   ;; 只是分片类型是 `:text-delta`（见 DSH 后端的 NOTE-LIVE-REASONING-FRAME）；那一步
   ;; 落成正式消息、或整个回合收尾时清空。同样是**短暂状态**，不进消息表、不落盘。
   (%live-answer :initform "" :accessor %chat-session-live-answer)
   ;; 这一回合的**活动计数**：每收到一片实时 reasoning/text 分片就加一。看门狗的进度
   ;; 不能只看「已经落成消息」的条数 —— 长回答/长思考在流式过程中没有新消息，会被
   ;; 300 秒的阈值误报；这个计数让每一片流式数据都算进展（见 WATCHDOG.LISP）。
   (%activity :initform 0 :accessor %chat-session-activity)
   ;; 模型是不是**正停在面板上等用户回答**（问人工具；见 QUESTIONS.LISP）。等人期间停滞
   ;; 看门狗不该 dump —— 那是有界的等待，不是卡在不可打断的调用上（见 WATCHDOG.LISP）。
   ;; 同样是**短暂状态**，不进消息表、不落盘。
   (%awaiting-user-p :initform nil :accessor %chat-session-awaiting-user-p))
  (:documentation "一次对话：消息、它管着哪个目录（锚点）、后端，以及它现在的状态。

ANCHOR 是一个目录 pathname —— 后端拿它当 cwd。同一个锚点共享同一条**当前**会话（见
CHAT-SESSION-FOR-ANCHOR）：挂在同一个目录下的标签页因此共享同一条对话，这正是「打开子目录
里的文件时继承上级 AI」那条规则要的效果。开新对话（NEW-CHAT-SESSION）会给同一个锚点再登记
一条新的当前会话，旧的那条留在表里（照常落盘）。"))

(defmethod (setf %chat-message-list) :after (messages (session chat-session))
  "换了整条消息链之后把尾指针与条数一起对齐（STORE 恢复、探针清空都走这条）。"
  (declare (ignore messages))
  (let ((list (%chat-message-list session)))
    (setf (%chat-message-tail session) (last list)
          (%chat-message-count session) (length list)))
  (%chat-message-list session))

(defmethod print-object ((session chat-session) stream)
  (print-unreadable-object (session stream :type t)
    (format stream "~a ~d message~:p"
            (chat-session-state session) (%chat-message-count session))))

(defvar *chat-session-id-counter* 0
  "Monotonic within one process; makes two sessions created in the same clock tick
sort in creation order (the loader's oldest-first registration depends on it).")

(defun generate-chat-session-id ()
  "A short, process-unique session id used as the per-session file name."
  ;; Zero-padded decimal so the file names sort in creation order: the loader
  ;; registers oldest first, which is what makes the newest session of an anchor
  ;; the current one after a restart.
  (format nil "~10,'0d-~10,'0d-~8,'0d-~6,'0d"
          (get-universal-time)
          (get-internal-real-time)
          (incf *chat-session-id-counter*)
          (random 1000000)))

(defun make-chat-session (&key anchor backend id)
  "造一次对话。BACKEND 不给就用 DEFAULT-CHAT-BACKEND。

**它不登记会话**：要「按锚点取会话、没有才建」用 CHAT-SESSION-FOR-ANCHOR。留给
MAKE-CHAT-SESSION 这条不登记的路，是给审计和临时会话用的（两次同一个锚点各造一条，
各自独立）。"
  (make-instance 'chat-session
                 :id (or id (generate-chat-session-id))
                 :anchor (and anchor (uiop:ensure-directory-pathname anchor))
                 :backend (or backend (default-chat-backend))))

(defun chat-session-anchor-key (anchor)
  "锚点目录在会话登记表里的键：目录 pathname 的 namestring，NIL 就是 NIL。"
  (and anchor (namestring (uiop:ensure-directory-pathname anchor))))

(defun chat-session-key (session)
  "SESSION 在登记表里的键，取它的锚点。"
  (chat-session-anchor-key (chat-session-anchor session)))

(defun chat-session-messages (session)
  "SESSION 的消息，从最早到最新。

**给一份副本**：界面在重画时遍历它，而后端 worker / 看门狗线程可能正在 CHAT-APPEND
同一条链；复制在会话的写锁里做，所以拿到的是某一刻的完整快照 —— 不会复制到「cdr 接上
了、count 还没加」的中间态。"
  (bt:with-lock-held ((chat-session-message-lock session))
    (copy-list (%chat-message-list session))))

(defun chat-session-message-count (session)
  "SESSION 现在有多少条消息。O(1)，不必为了 LENGTH 再复制/遍历整条链。"
  (bt:with-lock-held ((chat-session-message-lock session))
    (%chat-message-count session)))

(defun chat-append (session message)
  "把已经造好的 MESSAGE 追到 SESSION 末尾，返回它。

用尾指针接链，**不遍历整条消息表**：长会话里每条新消息都是 O(1)，不是 O(n)。
写锁护住 TAIL / COUNT / 链头三者的更新；读侧 CHAT-SESSION-MESSAGES 也在同一把锁里
复制，所以多线程 append 不会丢消息、不会把 tail 指到链外。

顺手告诉落盘那边「会话变了」（见 STORE.LISP 的 CHAT-STORE-NOTE-CHANGE）：那里有节流，
一条消息不会立刻全量重写一次；真正的兜底写发生在回合收尾与退出前。**落盘在锁外叫**：
CHAT-STORE-SAVE 会反过来问 CHAT-SESSION-MESSAGES，锁不可重入，持锁保存会自锁。"
  (bt:with-lock-held ((chat-session-message-lock session))
    (let ((cell (list message)))
      (if (%chat-message-tail session)
          (progn
            (setf (cdr (%chat-message-tail session)) cell)
            (setf (%chat-message-tail session) cell)
            (incf (%chat-message-count session)))
          ;; 第一条：走 (SETF %CHAT-MESSAGE-LIST) 的 :AFTER 方法，由它把 TAIL / COUNT
          ;; 一起立起来。这里**不能再 INCF**，否则第一条会被数两次（审计抓到过 3 vs 2）。
          (setf (%chat-message-list session) cell))))
  (chat-store-note-change session)
  message)

(defun chat-append-message (session role text &key (kind :text) error-p
                                               (final-p nil final-p-supplied-p)
                                               duration tool-name
                                               (timestamp (get-universal-time)))
  "照参数造一条消息并追加，返回它。

FINAL-P 不传就按 MAKE-CHAT-MESSAGE 的默认（助手 `:text` 算正式回答）；传了（哪怕是 NIL）
就按传的来 —— 中间叙述要显式 `:final-p nil`。"
  (chat-append session
               (if final-p-supplied-p
                   (make-chat-message role text :kind kind :error-p error-p
                                           :final-p final-p :duration duration
                                           :tool-name tool-name :timestamp timestamp)
                   (make-chat-message role text :kind kind :error-p error-p
                                           :duration duration :tool-name tool-name
                                           :timestamp timestamp))))

;;; ---------------------------------------------------------------------------
;;; 模型此刻正在生成的思考（实时那一份，见 CHAT-SESSION 的 %LIVE-REASONING）
;;; ---------------------------------------------------------------------------
;;;
;;; 后端从模型的流式分片里拿 `:reasoning-delta`，每来一片就往这里追加一句。界面不去
;;; 猜「现在有没有在想」——它只读这个槽：非空就画那个实时框，空就什么都没有。真正那条
;;; 「思考」消息要等这一步跑完才有（模型侧先把整步的 message 定下来），所以实时框与
;;; 正式那条在时间上前后接续、不重叠。
;;;
;;; **一把锁只护「读改写」**：写是累加（读旧串、拼新串、写回），读是界面那一侧。两边都
;;; 走 CHAT-SESSION-LIVE-REASONING，就不会读到「拼到一半」的串。串本身每片都是新建的
;;; （不原地改），所以就算某次读没赶上锁，最坏也只是读到上一片，不会看到半个字符。

(defvar *chat-live-reasoning-lock* (bt:make-lock "eikonal chat live reasoning")
  "护实时思考那一段读改写的一把锁（见上面那段注释）。")

(defun chat-session-live-reasoning (session)
  "SESSION 此刻正在生成的思考正文；没有就是空串（不是 NIL）。

界面据此决定画不画那个实时框。返回的是**当时**那一份串：下一次追加会造一条新串。"
  (if session
      (bt:with-lock-held (*chat-live-reasoning-lock*)
        (%chat-session-live-reasoning session))
      ""))

(defun chat-session-note-live-reasoning (session delta)
  "把流式分片 DELTA 接到 SESSION 的实时思考后面，返回追加后的正文。

DELTA 是空串 / 非串就什么都不做。累加在锁里做，界面那边读到的永远是完整的一片。"
  (if (and session (stringp delta) (plusp (length delta)))
      (progn
        (bt:with-lock-held (*chat-live-reasoning-lock*)
          (setf (%chat-session-live-reasoning session)
                (concatenate 'string (%chat-session-live-reasoning session) delta)))
        (chat-session-note-activity session)
        (chat-session-live-reasoning session))
      (chat-session-live-reasoning session)))

(defun chat-session-clear-live-reasoning (session)
  "把 SESSION 的实时思考清空（那一步结束了、或者整个回合收尾了）。返回空串。"
  (if session
      (bt:with-lock-held (*chat-live-reasoning-lock*)
        (setf (%chat-session-live-reasoning session) ""))
      ""))

;;; ---------------------------------------------------------------------------
;;; 模型此刻正在生成的回答（实时那一份，见 CHAT-SESSION 的 %LIVE-ANSWER）
;;; ---------------------------------------------------------------------------
;;;
;;; 与上面那条对称：`agent/assistant-stream` 的 `:text-delta` 分片接到这里。界面在
;;; 实时行那一块把最后几行画出来；那一步落成正式消息、或回合收尾时清空，正式那条
;;; 回答随后由记录翻成消息。
;;;
;;; 锁与上面那条分开：思考与回答是两个槽，各写各的，读的时候也各读各的。

(defvar *chat-live-answer-lock* (bt:make-lock "eikonal chat live answer")
  "护实时回答那一段读改写的一把锁（见上面那段注释）。")

(defun chat-session-live-answer (session)
  "SESSION 此刻正在生成的回答正文；没有就是空串（不是 NIL）。"
  (if session
      (bt:with-lock-held (*chat-live-answer-lock*)
        (%chat-session-live-answer session))
      ""))

(defun chat-session-note-live-answer (session delta)
  "把流式分片 DELTA 接到 SESSION 的实时回答后面，返回追加后的正文。

DELTA 是空串 / 非串就什么都不做。累加在锁里做，界面那边读到的永远是完整的一片。"
  (if (and session (stringp delta) (plusp (length delta)))
      (progn
        (bt:with-lock-held (*chat-live-answer-lock*)
          (setf (%chat-session-live-answer session)
                (concatenate 'string (%chat-session-live-answer session) delta)))
        (chat-session-note-activity session)
        (chat-session-live-answer session))
      (chat-session-live-answer session)))

(defun chat-session-clear-live-answer (session)
  "把 SESSION 的实时回答清空（那一步落成消息、或者整个回合收尾了）。返回空串。"
  (if session
      (bt:with-lock-held (*chat-live-answer-lock*)
        (setf (%chat-session-live-answer session) ""))
      ""))


;;; ---------------------------------------------------------------------------
;;; 回合活动计数（给停滞看门狗用）
;;; ---------------------------------------------------------------------------
;;;
;;; 看门狗原先的进度是「后端交出来的消息条数」。模型连续流式思考/回答时，分片只进
;;; `%LIVE-REASONING' / `%LIVE-ANSWER'，没有落成消息，于是明明一直在动也会被判成停滞。
;;; 这里把每一片实时数据也记成活动；看门狗的进度函数读 `CHAT-SESSION-ACTIVITY' 与消息
;;; 条数之和。计数器只增不减，跨线程用锁保护。

(defvar *chat-activity-lock* (bt:make-lock "eikonal chat activity")
  "护 SESSION 的活动计数（见 CHAT-SESSION-NOTE-ACTIVITY）。")

(defun chat-session-activity (session)
  "SESSION 到目前为止收到过多少片实时数据；没有会话就是 0。"
  (if session
      (bt:with-lock-held (*chat-activity-lock*)
        (%chat-session-activity session))
      0))

(defun chat-session-note-activity (session)
  "给 SESSION 的活动计数加一，返回新值。

流式分片的写入方（NOTE-LIVE-REASONING / NOTE-LIVE-ANSWER）每写一片就调一次；将来
工具若要报心跳，也可以走这里。"
  (if session
      (bt:with-lock-held (*chat-activity-lock*)
        (incf (%chat-session-activity session)))
      0))

;;; ---------------------------------------------------------------------------
;;; 模型正停在面板上等用户回答（问人工具；见 QUESTIONS.LISP 的 ANSWER-USER-QUESTIONS）
;;; ---------------------------------------------------------------------------
;;;
;;; 界面读键问人时，回合线程在轮询等答案（可能好几分钟），这段时间**没有任何新消息** ——
;;; 停滞看门狗只按消息进度判，会把它误报成「可能卡住」。所以由问人那一层把记号立起来，
;;; 看门狗见它为真就把停滞计时往后推。**等人不是卡住**：那一问自己有过期时间，是有界的。

(defun chat-session-awaiting-user-p (session)
  "模型是不是正停在面板上等用户回答。没会话就是 NIL。"
  (and session (not (null (%chat-session-awaiting-user-p session)))))

(defun chat-session-note-awaiting-user (session awaiting-p)
  "把 SESSION 的「正等用户回答」记号立起来或放下去，返回立/放之后的取值。没会话时 NIL。"
  (when session
    (setf (%chat-session-awaiting-user-p session) (and awaiting-p t)))
  (chat-session-awaiting-user-p session))


;;; ---------------------------------------------------------------------------
;;; 会话登记表与锚点继承
;;; ---------------------------------------------------------------------------

(defvar *chat-sessions* '()
  "已在用的会话，最近登记/取用的在前。

**同一个锚点目录可以有多条**：开新对话（NEW-CHAT-SESSION）会为同一个目录再登记一条新的、
并把它顶到最前，旧的那条**留在表里**（照常落盘，不删 —— 登录时也不用去重）。所以这个表
不是「一个锚点一条」，而是「一个锚点一组，最近的那条是当前会话」（见 FIND-CHAT-SESSION）。")

(defvar *chat-sessions-lock* (bt:make-lock "eikonal chat sessions")
  "保护 *CHAT-SESSIONS* 列表；frame 线程登记、回合线程/后台遍历同时发生。")

(defun all-chat-sessions ()
  "所有已登记的会话，按登记顺序（最早的在前）。"
  (bt:with-lock-held (*chat-sessions-lock*)
    (reverse *chat-sessions*)))

(defun %register-chat-session (session)
  (setf *chat-sessions*
        (cons session (remove session *chat-sessions* :test #'eq)))
  session)

(defun register-chat-session (session)
  "把 SESSION 登记进 *CHAT-SESSIONS* 的**最前**（于是成为它锚点的当前会话），返回它。

只去重**同一个对象**（同一个 SESSION 反复登记不会在表里出现两次）；**同一个锚点上的另一条
会话一个字不动** —— 开新对话后旧会话要留着，见 *CHAT-SESSIONS*。"
  (bt:with-lock-held (*chat-sessions-lock*)
    (%register-chat-session session)))

(defun %find-chat-session (anchor)
  (find (chat-session-anchor-key anchor) *chat-sessions*
        :key #'chat-session-key :test #'equal))

(defun find-chat-session (anchor)
  "锚点在 ANCHOR 目录的**当前**会话（该锚点最近登记的那条），没有就 NIL。

ANCHOR 为 NIL 时找那条没有锚点的当前会话。同一个目录开过新对话时，这里给的是新的那条；
旧的仍能在 ALL-CHAT-SESSIONS 里看到。"
  (bt:with-lock-held (*chat-sessions-lock*)
    (%find-chat-session anchor)))

(defun chat-session-for-anchor (anchor &key backend)
  "锚点在 ANCHOR 目录的**当前**会话，没有就建一条（并登记）。同一个目录反复问拿到同一条；
开过新对话之后，给的是新的那条（见 NEW-CHAT-SESSION）。"
  (bt:with-lock-held (*chat-sessions-lock*)
    (or (%find-chat-session anchor)
        (%register-chat-session
         (make-chat-session :anchor anchor :backend backend)))))

(defun new-chat-session (anchor &key backend)
  "为 ANCHOR 目录开一条**新对话**：登记一条新会话、把它顶成这个锚点的当前会话，返回它。

旧会话**不删**，仍留在登记表里（照常落盘，见 *CHAT-SESSIONS*），只是不再是当前会话；它的
后端在这里释放（CHAT-BACKEND-CLOSE，dsh 据此丢掉那条 agent；工作目录那棵树是共享的，
不拆）。BACKEND 不给就沿用旧会话的后端 —— 换一条新对话不该顺带换后端；一条旧会话都没有时
才落到默认后端。

**上一回合还在跑时不换**：返回 NIL（新会话与旧会话的落盘、计时、后端状态会互相打架，用户
也看不到旧回合的答案）。新会话是干净的：没有消息、没有上一回合的计时与用量，模型侧的上下文
由后端在第一次发送时按需重建（见 DSH 的 RUN-TURN：agent 不在就 CHAT-BACKEND-OPEN）。"
  (let ((current (find-chat-session anchor)))
    (when (and current (eq (chat-session-state current) :running))
      (return-from new-chat-session nil))
    (let ((session (register-chat-session
                    (make-chat-session
                     :anchor anchor
                     :backend (or backend
                                  (and current (chat-session-backend current)))))))
      ;; 登记顺序就是「谁是当前会话」，落盘的自然后果要跟上：新的在前、旧的在后，
      ;; 下次读回来当前会话还是这条新的（见 STORE.LISP 的 CHAT-STORE-NOTE-CHANGE）。
      (chat-store-note-change session)
      (when current
        (ignore-errors (chat-backend-close (chat-session-backend current) current)))
      session)))

(defun inherit-chat-anchor (directory)
  "文件对象该挂哪个锚点：DIRECTORY 以及它的各级祖先里**最靠根**那个已有会话的目录；
一个都没有就返回 DIRECTORY 自己。"
  (let ((found nil))
    (dolist (dir (base:directory-ancestors directory)
                 (or found (uiop:ensure-directory-pathname directory)))
      (when (find-chat-session dir) (setf found dir)))))

(defun chat-anchor-for-path (path kind)
  "PATH（KIND 是 :DIRECTORY 或 :FILE）这个对象该接哪条会话的锚点目录。

目录对象管它自己，所以锚点就是它。文件对象管它所在的目录，但**先看有没有上级已经开了
会话** —— 有就继承最靠根的那一条（「打开某目录的 AI 之后，再打开它下面（或子目录下面）
的文件，聊天框继承最上级那个 AI」），没有就挂在它自己的目录下。"
  (ecase kind
    (:directory (uiop:ensure-directory-pathname path))
    (:file (inherit-chat-anchor (uiop:pathname-directory-pathname path)))))

(defun chat-session-for-path (path kind &key backend)
  "PATH（KIND 是 :DIRECTORY 或 :FILE）这个对象该用的会话：按 CHAT-ANCHOR-FOR-PATH 定出
锚点，再取（没有就建）那条锚点的会话。"
  (chat-session-for-anchor (chat-anchor-for-path path kind) :backend backend))

;;; ---------------------------------------------------------------------------
;;; 后端协议
;;; ---------------------------------------------------------------------------

(defclass chat-backend ()
  ()
  (:documentation "回答一次对话的东西。子类至少要实现 CHAT-BACKEND-NAME 与
CHAT-BACKEND-SEND；CHAT-BACKEND-OPEN / -CLOSE 有默认（什么都不做）。

**会话真源归后端。** 这一层只记「显示什么」：消息、时间、耗时、折叠方式。模型侧的会话
（上下文、日志、续聊的身份）由后端自己持久化 —— harness 后端把 SESSION 的
`BACKEND-SESSION` 交给 harness，standard 档由它自己的 JSONL 日志续上。所以 STORE.LISP
把整段对话写进 `chats.lisp` 时，那是一份**显示缓存**，不是模型上下文的备份：两边不一致
时以 harness 的日志为准（见 TRY-RESUME-AGENT 续不上时的处理）。"))

(defgeneric chat-backend-name (backend)
  (:documentation "后端在登记表里的名字（字符串，不分大小写）。"))

(defgeneric chat-backend-model (backend)
  (:documentation "后端用的模型的可读名字（给界面显示，比如 \"DeepSeek-V41-Flash\"）。

不是登记表里的键，只是给人看的标签 —— 界面把它画在窗口最下面那条 info 行的右边（见 GUI 层
的 CHAT-DIRECTORY-AND-MODEL-LINE）。不知道是哪个模型就给 NIL，界面那边就只画目录。")
  (:method ((backend chat-backend))
    (declare (ignore backend))
    nil))

(defgeneric chat-backend-reasoning-effort (backend)
  (:documentation "后端用的模型思考强度（`off` / `low` / `high` / `max`），给界面显示。

和 CHAT-BACKEND-MODEL 一样只是给人看的标签，不是模型参数；不知道就给 NIL。dsh 后端默认
用 `high`（它的模型目录默认档），有配置覆盖再按覆盖值。")
  (:method ((backend chat-backend))
    (declare (ignore backend))
    nil))

(defgeneric chat-backend-status (backend session)
  (:documentation "后端对 SESSION 的实时状态，给窗口顶上那条 AI 状态栏用。

返回 plist，键都可以缺：`:IDENTITY'（身份文本，prompt 里给的人设）、`:MODE'
（`:STANDARD' / `:MINIMAL'）、`:PERMISSION'（权限模式：`:READ-ONLY' /
`:WORKSPACE-WRITE' / `:DANGER-FULL-ACCESS'；没有沙箱的后端不给）、`:MODEL'、
`:STATE'（`:IDLE' / `:THINKING' / `:ANSWERING' / `:WAITING'）、`:SUBAGENTS'（正在跑
的子代理数）、`:JOBS'（后台任务数）。不知道的后端默认给 NIL。")
  (:method ((backend chat-backend) session)
    (declare (ignore backend session))
    nil))

(defgeneric chat-backend-open (backend session)
  (:documentation "开始为 SESSION 服务：建连接、建模型侧的会话等。默认什么都不做，返回
SESSION。"))

(defgeneric chat-backend-send (backend session prompt &key on-message)
  (:documentation "把 PROMPT 发出去，返回这一轮**后端新增**的消息列表（不含用户那条）。

ON-MESSAGE 给了就表示界面**想边跑边看**：后端每产出一条消息就立刻 `(funcall on-message
MESSAGE)`，并且**只返回没能当场交出去的那些**（通常就是 NIL）。没给就照老样子：跑完
一次性把这一轮的消息全返回。两种都支持是故意的 —— 假后端、脚本化审计只要返回值就够，
而真模型那边用户要看见「思考到哪儿了」（见 DSH 后端里的实时投影）。"))

(defgeneric chat-backend-close (backend session)
  (:documentation "结束 SESSION：释放后端为它留的东西。默认什么都不做。"))

(defmethod chat-backend-open ((backend chat-backend) session)
  (declare (ignore backend))
  session)

(defmethod chat-backend-close ((backend chat-backend) session)
  (declare (ignore backend session))
  nil)

(defgeneric chat-backend-interrupt (backend session)
  (:documentation "请求打断 SESSION 正在跑的那一个回合，返回「请求是否送出去了」。

这是**跨线程**的一条：真正在跑回合的是界面自己起的另一个线程（见 GUI 的
SEND-CHAT-MESSAGE），按下 C-c C-c 的是命令线程。后端只收到一个「有人要它停」的信号，
什么时候收尾、收尾后记下什么，仍由 CHAT-FINISH-TURN 那条路决定；所以返回 T 只表示
「后端接下了这一请求」，不表示回合已经结束。

没有在跑的回合、或这个后端根本不会打断，返回 NIL。默认什么都不做。")
  (:method ((backend chat-backend) session)
    (declare (ignore backend session))
    nil))

(defgeneric chat-backend-turn-open-p (backend session)
  (:documentation "SESSION 在**后端侧**是不是还有一个回合没有收尾（没有 `turn/end`）。

界面收回合（CHAT-FINISH-TURN）与后端收回合**不保证同一时刻**：后端可能先返回，它那一侧却还留着
一个没写 turn/end 的回合。看门狗拿这个判据决定「要不要继续盯着」—— 界面这侧收尾了、后端那边还
开着，就说明现场值得多留一会儿（见 WATCHDOG.LISP 里那一段）。

拿不到、或这个后端没有「回合」这个概念，返回 NIL。默认 NIL。")
  (:method ((backend chat-backend) session)
    (declare (ignore backend session))
    nil))

(defgeneric chat-backend-reclaim-idle (backend &optional idle)
  (:documentation "拆掉后端手里**空着**的资源，返回拆掉的个数。

dsh 那边是「没有 agent、空闲至少 IDLE 秒的工作目录树」（见 EIKONAL.CHAT.HARNESS 的
DSH-CHAT-BACKEND-RECLAIM-IDLE）；别的后端没有这种资源就返回 0。界面给一个手动入口
（M-x \"Reclaim idle agent trees\"），传 0 表示「现在就拆所有没有 agent 的」；自动回收的
时长由后端自己定（harness 读 EIKONAL_HARNESS_TREE_IDLE_SECONDS，默认 30 分钟）。")
  (:method ((backend chat-backend) &optional idle)
    (declare (ignore backend idle))
    0))

(defgeneric chat-backend-shutdown (backend)
  (:documentation
   "释放 BACKEND 为**整个进程**留下的东西（连接、装出来的临时树……），编辑器退出前
调一次。默认什么都不做；按会话的东西归 CHAT-BACKEND-CLOSE。")
  (:method ((backend chat-backend))
    (declare (ignore backend))
    nil))

(defun shutdown-chat ()
  "编辑器退出前收尾：**先把会话落盘**，再让每个会话的后端关掉（CHAT-BACKEND-CLOSE，默认
什么都不做），最后让每个已登记的后端整个收尾（CHAT-BACKEND-SHUTDOWN）。dsh 后端在这里
拆掉它装过的树、删掉临时文件（见 code/chat/harness/harness-status.lisp 的 CHAT-BACKEND-SHUTDOWN）。

落盘放在最前面是故意的：还在跑的回合**以 `:running` 落盘**，下次启动才认得出「上次被
打断了」、补上那条说明；放到后面的话，后端收尾一出错就可能漏掉这一写。

这一次同时写旧版单文件镜像：日常按会话增量，退出时给降级/导出留一份完整的 chats.lisp。

退出前先**请求打断**还在跑的回合，最多等两秒让它们收尾，再关后端、拆树。以前直接
close/shutdown：回合线程还在用那棵树，后端却在拆，最后几条消息与收尾记录都可能丢在
拆到一半的 ctx 上。"
  (let ((*chat-store-write-legacy-p* t))
    (chat-store-save))
  ;; 1. 请求打断；2. 有限等待；3. 关会话；4. 拆后端。
  (dolist (session (all-chat-sessions))
    (when (eq (chat-session-state session) :running)
      (ignore-errors (chat-backend-interrupt (chat-session-backend session) session))))
  (loop repeat 20
        while (some (lambda (session)
                      (eq (chat-session-state session) :running))
                    (all-chat-sessions))
        do (sleep 0.1))
  ;; 状态收尾后 join 回合线程（还在跑的最多再等 2s；超时就留给进程退出）。
  (dolist (session (all-chat-sessions))
    (let ((thread (chat-session-turn-thread session)))
      (when thread
        (loop repeat 20
              while (bt:thread-alive-p thread)
              do (sleep 0.1))
        (unless (bt:thread-alive-p thread)
          (ignore-errors (bt:join-thread thread))))))
  (dolist (session (all-chat-sessions))
    (ignore-errors (chat-backend-close (chat-session-backend session) session)))
  (loop for backend being the hash-values of *chat-backends*
        do (ignore-errors (chat-backend-shutdown backend)))
  t)

;;; ---------------------------------------------------------------------------
;;; 编辑器桥（谁在编辑什么）
;;; ---------------------------------------------------------------------------
;;;
;;; 聊天层不认识缓冲区，也不该认识 CLIM。但模型需要看见**还没落盘**的缓冲区：
;;; dsh 的文件工具读的是磁盘，改了没保存的正文它一个字都看不到。这里放一个极小的
;;; 桥：界面层在启动时填三个函数，后端（eikonal.chat.harness）把它注册成只读工具。
;;;
;;; 只有**读**。写缓冲区要走编辑器自己的 undo/装饰/重画，不在这里承诺；模型要改，
;;; 仍然用文件工具改盘，再由编辑器在保存前提示外部改动（见 FILES.LISP）。

(defstruct (editor-bridge
             (:constructor make-editor-bridge
                 (&key list-buffers read-buffer current-buffer replace-text query)))
  "界面层填的函数；见 EDITOR-BUFFERS / EDITOR-BUFFER / EDITOR-REPLACE-TEXT.

REPLACE-TEXT 是唯一会改缓冲区的一个：参数 (DESIGNATOR OLD NEW)，在文本缓冲区里把
第一处 OLD 换成 NEW，返回新正文。它必须在 frame 线程上做（undo、装饰、重画），
界面层自己负责把调用送过去并等完成；聊天层只转交。
"
  (list-buffers nil)
  (read-buffer nil)
  (current-buffer nil)
  (replace-text nil)
  (query nil))

(defvar *editor-bridge* nil
  "当前的编辑器桥（最后一个窗口填的）；没有窗口就是 NIL。")

(defvar *editor-bridge-selector* nil
  "一个 (SESSION) → BRIDGE 的函数；界面层用它把回合映射回它所在的 frame。

多窗口时 `*EDITOR-BRIDGE*' 只能是「最后那个」，而工具属于某条会话；选择器让
EDITOR-BUFFERS / EDITOR-READ 等按会话找到正确的窗口。NIL 或返回 NIL 时退回
`*EDITOR-BRIDGE*'。")

(defun editor-bridge-active-p ()
  "有没有界面提供编辑器桥。"
  (not (null *editor-bridge*)))

(defun editor-bridge-for-session (session)
  "SESSION 该用哪个编辑器桥：选择器优先，没有就退回当前桥。"
  (or (and *editor-bridge-selector* session
           (funcall *editor-bridge-selector* session))
      *editor-bridge*))

(defun editor-buffers (&optional session)
  "所有打开的缓冲区，每项是 `(:NAME … :PATH … :MODIFIED … :FORMAT … :CURRENT …)`。

没有界面时给 NIL；给了 SESSION 就按它选窗口（多 frame）。
"
  (let ((bridge (editor-bridge-for-session session)))
    (and bridge (editor-bridge-list-buffers bridge)
         (funcall (editor-bridge-list-buffers bridge)))))

(defun editor-buffer (designator &optional session)
  "按名字或路径取一个打开的缓冲区，返回 `(:NAME … :PATH … :TEXT … :MODIFIED …)`。

DESIGNATOR 先按缓冲区名精确匹配，再按文件路径（namestring 相等）匹配；找不到给 NIL。
TEXT 是给模型看的正文：纯文本是原文，带对象的缓冲区是 DOCUMENT-FORM（见 GUI 的
BUFFER-AI-TEXT）。
"
  (let ((bridge (editor-bridge-for-session session)))
    (and bridge (editor-bridge-read-buffer bridge)
         (funcall (editor-bridge-read-buffer bridge) designator))))

(defun editor-current-buffer (&optional session)
  "当前编辑区那块缓冲区；没有给 NIL。"
  (let ((bridge (editor-bridge-for-session session)))
    (and bridge (editor-bridge-current-buffer bridge)
         (funcall (editor-bridge-current-buffer bridge)))))

(defun editor-query (op args &optional session)
  "向当前窗口发一次平台查询；OP 是关键字，ARGS 是 plist。

桥只持有一个 QUERY 函数（不是每种查询一个槽），新增查询不改桥的形状；界面层负责
把 OP 分派到平台模块（见 GUI 的 PLATFORM-QUERY）。没有界面时报错，不静默给 NIL。
"
  (let ((bridge (editor-bridge-for-session session)))
    (unless (and bridge (editor-bridge-query bridge))
      (error "当前窗口没有提供平台查询。"))
    (funcall (editor-bridge-query bridge) op args)))

(defun editor-replace-text (designator old new &optional session)
  "把 DESIGNATOR 那块文本缓冲区里的第一处 OLD 换成 NEW，返回新正文。

没有界面、没有这个能力、或者缓冲区里有对象（公式/富文本/图片）时报错 —— 只改纯文本；
对象缓冲区的编辑要保住 item 身份，不能按字符串整块替换。
"
  (let ((bridge (editor-bridge-for-session session)))
    (unless (and bridge (editor-bridge-replace-text bridge))
      (error "当前窗口没有提供写缓冲区的能力。"))
    (funcall (editor-bridge-replace-text bridge) designator old new)))

;;; ---------------------------------------------------------------------------
;;; 后端登记表
;;; ---------------------------------------------------------------------------

(defvar *chat-backends* (make-hash-table :test #'equalp)
  "后端名字（字符串，不分大小写）→ 后端实例。")

(defun chat-backend-key (designator)
  "把后端的指称（后端对象、字符串或符号）化成登记表用的键。"
  (etypecase designator
    (chat-backend (chat-backend-name designator))
    (string designator)
    (symbol (string-downcase (symbol-name designator)))))

(defun register-chat-backend (backend)
  "把 BACKEND 登记进 *CHAT-BACKENDS*，返回它。"
  (setf (gethash (chat-backend-name backend) *chat-backends*) backend)
  backend)

(defun find-chat-backend (designator)
  "按名字找后端，没有就 NIL。"
  (gethash (chat-backend-key designator) *chat-backends*))

(defun all-chat-backends ()
  "所有已登记的后端，按名字排序。"
  (sort (loop for backend being the hash-values of *chat-backends*
              collect backend)
        #'string-lessp :key #'chat-backend-name))

(defvar *default-chat-backend-name* "harness"
  "没显式指定后端时先用哪个。它没登记（那个系统没加载）就退回 \"echo\"。")

(defun default-chat-backend ()
  "默认后端：先看 *DEFAULT-CHAT-BACKEND-NAME*，没有就退回 ECHO。"
  (or (find-chat-backend *default-chat-backend-name*)
      (find-chat-backend "echo")
      (first (all-chat-backends))))

;;; ---------------------------------------------------------------------------
;;; 一次回合
;;; ---------------------------------------------------------------------------

(defun chat-seconds-since (started-at)
  "从 STARTED-AT（GET-INTERNAL-REAL-TIME 的读数）到现在的秒数，浮点。"
  (/ (float (- (get-internal-real-time) started-at) 1.0d0)
     internal-time-units-per-second))

(defun chat-session-turn-elapsed (session)
  "这一回合用了多少秒：**正在跑**就是「到现在」，**跑完**就是那一回合的总秒数。

一次都没跑过给 NIL（面板那行状态据此什么都不画）。"
  (if (eq (chat-session-state session) :running)
      (let ((started (chat-session-turn-started-at session)))
        (and started (chat-seconds-since started)))
      (chat-session-turn-duration session)))

(defvar *chat-turn-state-lock* (bt:make-lock "eikonal chat turn state")
  "护 CHAT-BEGIN-TURN 的「检查 :RUNNING → 置 :RUNNING」。

会话可以被多个窗口显示（各自一条命令线程），两条发送同时到的时候，先检查后置位的
写法两边都会通过，同一个 agent 上就跑起两个回合。锁只包这一段，不包网络与落盘。")

(defun chat-begin-turn (session prompt)
  "开一个回合：把 PROMPT 记成用户那条、状态转 :RUNNING，返回后端要处理的 PROMPT。

空白输入不算一个回合，返回 NIL。**会话正在跑一个回合时也返回 NIL**（界面据此提示、
把输入框里的字留住）：一个会话同时跑两个回合，两个 worker 会操作同一个后端 agent 与
同一份消息表，答案会重复、丢失或乱序，而 :IDLE 还会被先回来的那个提前置回。
**与 CHAT-FINISH-TURN 分开**是为了让界面能把用户那条立刻画出来、把真正阻塞的调用
（后端、网络）丢到别的线程去（见 GUI 层的 SEND-CHAT-MESSAGE）。

开回合时把时钟立起来，并清掉上一个回合的秒数与用量：面板底下那行状态于是从「这一回合
跑了多久」重新开始，不会把上一个回合的数字当成这一次的。"
  (let ((prompt (string-trim '(#\Space #\Tab #\Newline #\Return) prompt)))
    (when (plusp (length prompt))
      (bt:with-lock-held (*chat-turn-state-lock*)
        (when (eq (chat-session-state session) :running)
          (return-from chat-begin-turn nil))
        ;; 这次追加会触发一次节流保存；紧接着还要为 :RUNNING 状态存一次。挡掉前者，整趟只写
        ;; 一次盘（见 *CHAT-STORE-HOLD-SAVES*；一次回车别把整份会话写两遍）。
        (let ((*chat-store-hold-saves* t))
          (chat-append-message session :user prompt)
          (setf (chat-session-state session) :running
                (chat-session-turn-serial session) (1+ (chat-session-turn-serial session))
                (chat-session-turn-started-at session) (get-internal-real-time)
                (chat-session-turn-duration session) nil
                (chat-session-turn-usage session) nil
                (chat-session-turn-steps session) nil
                (chat-session-turn-ended-at session) nil
                (chat-session-turn-context session) nil
                ;; 新回合从头开始：上一个回合若被打断过，那个记号不能跟过来；上一条实时思考
                ;; 残留（上回合异常收尾）也不该跟过来。
                (chat-session-interrupt-requested-p session) nil)
          (chat-session-clear-live-reasoning session)
          (chat-session-clear-live-answer session)
          ;; 上一回合若异常收尾时还挂着「正等用户回答」，新回合不能带着它（见那个槽的注释）。
          (chat-session-note-awaiting-user session nil)))
      ;; 状态已经转成 :RUNNING，立刻落一次盘：编辑器若在回合中途被杀，盘上留下的就是
      ;; 「还有一个回合在跑」，下次启动据此补那条「被打断」的说明。
      ;;
      ;; **落盘失败不能把会话留在 :RUNNING**：那时回合线程还没起，GUI 的 handler-case
      ;; 只包住 MAKE-PROCESS，不会走 CHAT-ABORT-TURN；之后每次发送都会被「上一回合还在跑」
      ;; 拒掉，只能重启。这里降级为警告：聊天照常开始，只是这次没写成盘。
      (handler-case (chat-store-save)
        (error (condition)
          (warn "会话状态没能落盘（聊天继续）：~a" condition)))
      prompt)))

(defun chat-attach-context (session prompt context &optional label)
  "拼出这一回合**真正发给后端**的文本：CONTEXT（当前页面的正文）摆在 PROMPT 之前。

CONTEXT 为 NIL、全是空白、或与**上一次附过的**一模一样时，原样返回 PROMPT —— 同一段
正文不重复堆进会话历史，用户也没改它。附上之后把它记在会话上（CHAT-SESSION-LAST-
CONTEXT）。LABEL 是这段正文的名字，只用来写开头那句话。

**是否该附、附谁的，不在这里判断**：调用方（GUI 的 CURRENT-PAGE-CONTEXT）按「只有当前
页面、且只有还没落盘的缓冲区」算好 CONTEXT 再传进来，这里只管拼。"
  (cond ((null context) prompt)
        ((zerop (length (string-trim '(#\Space #\Tab #\Newline #\Return) context))) prompt)
        ((equal context (chat-session-last-context session)) prompt)
        (t
         (setf (chat-session-last-context session) context)
         (format nil "~a~2%~a~2%~a"
                 (if label
                     (format nil "（这是我当前打开的 ~a 的全部内容）" label)
                     "（这是我当前打开的内容）")
                 context
                 prompt))))

(defun chat-finish-turn (session prompt &key context label on-message)
  "把 BEGIN-TURN 开下的那个回合跑完：交给后端，把答复追加上去，返回那些答复。

CONTEXT 与 LABEL 交给 CHAT-ATTACH-CONTEXT 拼进发给后端的文本；**不改变**用户那条消息
（记下的仍是 PROMPT 原文，聊天面板上显示的也是它）。

ON-MESSAGE 直接转给后端（见 CHAT-BACKEND-SEND）：它能边跑边交出来的那些消息，**这里先记进
SESSION 再交给 ON-MESSAGE** —— 于是界面那侧的回调只负责「重画」，不用自己记，也不会漏；
后端返回的则是**没能当场交出去的那些**（它自己不会再交一遍），两边合起来每条恰好一次。

返回的只有**后端给的**消息（不含用户那条）。后端报错就把它变成一条 `:error` 的助手
消息记下来并返回它 —— 一次失败的回合不该让整个聊天停摆，用户还能接着问。拼正文这一步
也在这个 `handler-case` 里面：它在 `unwind-protect` 之外时，一旦拼正文出错，状态复位
就不会执行，会话会永远卡在 :RUNNING（面板最下面那行一直写着「思考中……」）。

**附过的正文要等后端答了才算数**：`CHAT-ATTACH-CONTEXT` 会在拼的时候记下「最近附过的
那一份」，这一回合若失败（没凭据、网络断），记号要退回去 —— 否则下一次再问同一段没变过
的未保存正文时它就不再附上，模型只能照盘上那份旧内容答。

回合期间另有一条**可选的**停滞看门狗（见 WATCHDOG.LISP）：它拿「后端交出来的消息条数 +
这一回合收到的实时分片数」当进度（见 CHAT-SESSION-ACTIVITY），连着
`*CHAT-TURN-STALL-SECONDS*` 秒不动就写一条说明、并 dump 跑这一回合的线程栈。默认值是
NIL，也就是**不起**（照 dsh web：卡住的请求交给传输层的 stream idle 超时，卡住的工具
交给工具自己的 timeoutMs）；只有调试 CLIM 死锁时才把它设成正数。"
  (let* ((previous-context (chat-session-last-context session))
         ;; 这一回合后端产出了多少条消息：看门狗的进度就是它。
         (progress 0)
         ;; 记 + 转：见上面 ON-MESSAGE 那段。回调抛错不该把回合带崩（界面重画失败而已），
         ;; 所以它只包在 ignore-errors 里 —— 消息已经记下了。
         (publish (and on-message
                       (lambda (message)
                         (chat-append session message)
                         (ignore-errors (funcall on-message message)))))
         ;; 交给**后端**的那个回调：先记进度、再走 PUBLISH。看门狗自己写的那条说明**不走
         ;; 这一层** —— 它不算进度新消息，否则同一次停滞会被它自己清掉标记、反复 dump。
         (deliver (and publish
                       (lambda (message)
                         (incf progress)
                         (funcall publish message))))
         (watchdog (chat-watchdog-start
                    session (lambda ()
                              (+ progress (chat-session-activity session)))
                    publish
                    *chat-turn-stall-seconds*
                    ;; 界面这侧收尾了、后端那边却还留着没写 turn/end 的回合时，让看门狗继续
                    ;; 盯着：那种时刻最需要栈（见 CHAT-BACKEND-TURN-OPEN-P 与 WATCHDOG.LISP）。
                    :turn-open-p
                    (lambda ()
                      (chat-backend-turn-open-p (chat-session-backend session)
                                                session))
                    ;; 模型正停在面板上等用户回答（问人工具）时把停滞计时往后推：等人是有界
                    ;; 的等待，不是卡住（见 CHAT-SESSION-AWAITING-USER-P 与 WATCHDOG.LISP）。
                    :waiting-p
                    (lambda ()
                      (chat-session-awaiting-user-p session)))))
    (unwind-protect
         (handler-case
             (let* ((outgoing (chat-attach-context session prompt context label))
                    (replies
                      (let ((result (chat-backend-send (chat-session-backend session)
                                                       session outgoing
                                                       :on-message deliver)))
                        (cond ((null result) '())
                              ((listp result) result)
                              (t (list result))))))
               (dolist (message replies)
                 (chat-append session message))
               replies)
           (error (condition)
             (setf (chat-session-last-context session) previous-context)
             (let ((message (make-chat-message :assistant (princ-to-string condition)
                                               :kind :error :error-p t)))
               (chat-append session message)
               (list message))))
      ;; 收尾：先让看门狗退出（它可能正拿着 SESSION 在写说明，得等它把手放下），再把这一
      ;; 回合的秒数记下来（面板底下那行状态跑完就显示它），状态回 :IDLE。用量不在这儿算
      ;; —— 它由后端在 CHAT-BACKEND-SEND 里报（见会话槽的注释）。最后落一次盘：期间
      ;; CHAT-STORE-NOTE-CHANGE 可能一直只在标脏，这一次把它落定。
      (chat-watchdog-stop watchdog)
      (let ((started (chat-session-turn-started-at session)))
        (when started
          (setf (chat-session-turn-duration session) (chat-seconds-since started)
                ;; 后端（dsh）已经从 turn/end 事件算过结束时间就别覆盖；通用后端才用现在。
                (chat-session-turn-ended-at session)
                (or (chat-session-turn-ended-at session) (get-universal-time)))))
      (setf (chat-session-state session) :idle)
      ;; 回合收尾时实时框一并收掉（正常情况下后端在最后一步落成消息时就清了；这里兜底，
      ;; 免得被打断 / 出错时那个框一直挂在面板最下面）。
      (chat-session-clear-live-reasoning session)
      (chat-session-clear-live-answer session)
      ;; 「正等用户回答」的记号同理：正常由问人那一层在答完时放下（见 QUESTIONS.LISP），
      ;; 这里兜底，免得异常收尾把记号留给下一个回合、让看门狗一直不报停滞。
      (chat-session-note-awaiting-user session nil)
      (chat-store-save))))

(defun chat-abort-turn (session condition)
  "把 SESSION 从「回合跑着」复位到空闲，并落一条出错说明。

用在**回合线程根本没起来**的时候（图形层 MAKE-PROCESS 抛错）：CHAT-BEGIN-TURN 已经把
用户那条记下、状态置成 :RUNNING 并落了盘，如果不复位，之后每次发送都会被
「上一回合还在跑」拒掉，重启后又只剩一条「上次被打断」。复位与写说明在一次调用里，
调用方不必知道会话槽。"
  (when (eq (chat-session-state session) :running)
    (chat-append-message session :assistant
                         (format nil "这一回合没能开始：~a" condition)
                         :kind :error :error-p t)
    (let ((started (chat-session-turn-started-at session)))
      (when started
        (setf (chat-session-turn-duration session) (chat-seconds-since started)
              (chat-session-turn-ended-at session) (get-universal-time))))
    (setf (chat-session-state session) :idle)
    (chat-session-clear-live-reasoning session)
    (chat-session-clear-live-answer session)
    (chat-session-note-awaiting-user session nil)
    (chat-store-save))
  session)

(defun chat-send (session prompt &key context label on-message)
  "同步跑一个回合（BEGIN + FINISH 一口气跑完），返回后端给的答复。

界面要用异步的版本，见 GUI 层的 SEND-CHAT-MESSAGE；这个是它的同步内核，也是审计直接
调的那一个。CONTEXT / LABEL / ON-MESSAGE 见 CHAT-FINISH-TURN。"
  (let ((prompt (chat-begin-turn session prompt)))
    (if prompt
        (chat-finish-turn session prompt :context context :label label
                                          :on-message on-message)
        '())))

(defun chat-interrupt-turn (session)
  "请后端打断 SESSION 当前那个回合，返回「请求是否送出去了」。

只有会话正跑着一个回合（状态 :RUNNING）才打扰后端；否则返回 NIL。后端接了（返回真）
就把会话上那个「已请求打断」的记号立起来，界面那行状态随之写成「打断中……」（见 GUI 的
CHAT-STATUS-TEXT）；记号到下一个回合开始时清掉（见 CHAT-BEGIN-TURN）。

**它是异步的**：请求送出去时回合可能还在跑（多半正卡在模型请求里），回合真正收尾由
CHAT-FINISH-TURN 那条路走；后端收尾时决定要不要落一条打断说明（见 DSH 后端）。"
  (when (and session (eq (chat-session-state session) :running))
    (let ((requested (chat-backend-interrupt (chat-session-backend session) session)))
      (when requested
        (setf (chat-session-interrupt-requested-p session) t))
      requested)))

;;; ---------------------------------------------------------------------------
;;; 模型向人提问（界面从哪儿拿答案）
;;; ---------------------------------------------------------------------------
;;;
;;; 有的后端能让模型**停下回合问人一句**（dsh 的 `ask_user_question`：一个问题带几个
;;; 选项，multi-select 也可以，还能让用户自己写一段）。那一问的界面属于界面层，中立层
;;; 只放**一个钩子**：一个函数，吃一份「问题请求」和一个会话，交出「回答」。
;;;
;;;   * 钩子是 NIL = **没有界面**。后端必须**立刻**把这一问拒掉（模型拿到一个工具错误、
;;;     自己接着走），绝不能在那儿干等 —— dsh 的 answerer waterfall 本来就是 fail
;;;     closed，而 eikonal 第一次真跑 standard 档时正是没人接，工具调用永不返回，回合
;;;     卡死、面板一直等（实测）。
;;;   * 界面那侧的函数在命令线程上等人按键，所以它可能跑很久；调用它的是**回合那个**
;;;     线程（见 GUI 的 QUESTIONS.LISP：它把问题交给 frame 线程去问）。
;;;
;;; 请求与回答的形状跟 dsh 的 user-questions 约定一致（照抄它的文档字符串，省得两边漂）：
;;;
;;;   请求  (:questions #(QUESTION …) [:agent AGENT] [:signal SIGNAL])
;;;   问题  (:id "…" :question "…" [:detail "…"] [:header "…"]
;;;          [:options #((:label "…" [:description "…"]))] [:multi-select T] [:intent …])
;;;   回答  (:answers #((:id "…" :selected #("label" …) [:custom "…"])))
;;; ---------------------------------------------------------------------------

(defvar *user-question-answerer* nil
  "模型向人提问时界面从哪儿拿答案：一个 (REQUEST SESSION &KEY ABORT-P) → 回答 plist 的函数。

NIL 表示这个宿主没有界面，后端要**立刻拒绝**那一问（见本节开头）。SESSION 可能为 NIL
（后端认不出这一问属于哪条会话时）：界面自己决定回落到哪扇窗口。ABORT-P 是后端给的一个
谓词（可能为 NIL）：为真表示这一问已经被中止（回合被取消之类），界面不必再等了 —— 界面
不认识「中止」是什么东西，只管问一句，这样界面不必知道后端的任何类型。")

;;; ---------------------------------------------------------------------------
;;; 自带的假后端
;;; ---------------------------------------------------------------------------

(defclass echo-chat-backend (chat-backend)
  ((%script :initarg :script :initform nil :accessor echo-chat-backend-script))
  (:documentation "不发任何请求的后端：有脚本就按脚本一条条答，没有就把提示echo 回去。

它让聊天框与无窗审计都能在没有模型、没有网络的情况下跑：SCRIPT 是一串字符串，每次
CHAT-BACKEND-SEND 取走一条；脚本空了就回到 echo 行为。脚本可重复填充（它是可访问的）。"))

(defmethod chat-backend-name ((backend echo-chat-backend))
  "echo")

(defmethod chat-backend-send ((backend echo-chat-backend) session prompt &key on-message)
  ;; 假后端不「边跑边出」：ON-MESSAGE 收了也不用（它本来就是脚本化的），消息走返回值，
  ;; 由 CHAT-FINISH-TURN 记上 —— 两条路都不会丢，见 CHAT-BACKEND-SEND 的约定。
  (declare (ignore session on-message))
  ;; POP 要作用在**槽本身**上（它是个 place），不能在局部变量上 POP —— 那样每次取到的
  ;; 都是同一个表头，脚本永远停在第一条（审计当场抓到过）。
  (let ((next (pop (echo-chat-backend-script backend))))
    (list (make-chat-message :assistant
                             (or next (format nil "echo: ~a" prompt))))))

(register-chat-backend (make-instance 'echo-chat-backend))

;;; ---------------------------------------------------------------------------
;;; REPL 里的可读对象
;;; ---------------------------------------------------------------------------
;;; 聊天层不依赖界面，调试时最常拿到的是会话与消息本身。会话已有一个短打印器
;;; （状态 + 条数），这里补 describe，并给消息补短视图与 describe。

(defmethod describe-object ((session chat-session) stream)
  (let ((backend (chat-session-backend session)))
    (format stream "~&~a~%  anchor: ~a~%  state: ~(~a~)~%  messages: ~d~%"
            session
            (or (chat-session-anchor session) "(scratch)")
            (chat-session-state session)
            (chat-session-message-count session))
    (format stream "  backend: ~a~@[ session=~a~]~%"
            (if backend (class-name (class-of backend)) "(none)")
            (chat-session-backend-session session))
    (format stream "  turn: steps=~a duration=~a usage=~s~%"
            (chat-session-turn-steps session)
            (chat-session-turn-duration session)
            (chat-session-turn-usage session))))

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
