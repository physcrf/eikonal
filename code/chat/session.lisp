;;; 一次对话：会话类、消息序列、实时思考/回答、活动计数、等人记号。
;;; 登记表与锚点在 SESSION-REGISTRY.LISP，后端协议在 BACKEND.LISP。
(cl:in-package #:eikonal.chat)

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
   ;; 追加事件日志（Cut 4）：消息链是它的投影，见 EVENT-LOG.LISP。
   (%event-log :initform (make-chat-event-log) :accessor chat-session-event-log)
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
   ;; 手动压缩上下文的后台任务正在跑。它不属于一个模型回合（没有用户消息、
   ;; 没有 turn/end），所以不能拿 :RUNNING 冒充；但这段时间不能开新回合：
   ;; harness 的 compaction 在 agent 的 maintenance 阶段跑，此时发送会被排队，
   ;; run-turn 却按同步回合返回，界面会以为这一轮已经结束。CHAT-BEGIN-TURN
   ;; 因此把它和 :RUNNING 一样挡住。
   (%compacting-p :initform nil :accessor chat-session-compacting-p)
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
   ;; 模型此刻正在生成的思考/回答不再各占一个槽：它们是事件日志里
   ;; `:reasoning-delta` / `:answer-delta` 的投影缓存（见 EVENT-LOG.LISP 与
   ;; CHAT-SESSION-LIVE-REASONING）。短暂状态，不进消息表、不落盘。
   ;; 这一回合的**活动计数**：每收到一片实时 reasoning/text 分片就加一。看门狗的进度
   ;; 不能只看「已经落成消息」的条数 —— 长回答/长思考在流式过程中没有新消息，会被
   ;; 300 秒的阈值误报；这个计数让每一片流式数据都算进展（见 WATCHDOG.LISP）。
   (%activity :initform 0 :accessor %chat-session-activity)
   ;; 模型是不是**正停在面板上等用户回答**（问人工具；见 QUESTIONS.LISP）。等人期间停滞
   ;; 看门狗不该 dump —— 那是有界的等待，不是卡在不可打断的调用上（见 WATCHDOG.LISP）。
   ;; 同样是**短暂状态**，不进消息表、不落盘。
   (%awaiting-user-p :initform nil :accessor %chat-session-awaiting-user-p)
   ;; 正在执行的工具名（`:tool/call` 起、`:tool/result` 止）。实时思考框在工具执行
   ;; 期间显示它和下面的参数预览（例如 bash 的命令）。
   ;; 同样是**短暂状态**，不进消息表、不落盘。
   (%waiting-tool :initform nil :accessor %chat-session-waiting-tool)
   ;; 当前工具的参数预览（command / path …；没有就是 NIL）。
   (%waiting-tool-preview :initform nil :accessor %chat-session-waiting-tool-preview)
   ;; 当前这段实时思考开始的内核时间；过程行上那块实时计时从这里起算。思考清掉就
   ;; 置 NIL，不落盘。
   (%live-reasoning-start :initform nil
                          :accessor %chat-session-live-reasoning-start)
   ;; 最近一次收到可见实时分片（思考/回答）的内核时间；实时框据此提示模型已经
   ;; 多少秒没有新输出。短暂状态，不落盘。
   (%live-output-at :initform nil
                    :accessor %chat-session-live-output-at)
   ;; ---- 对话管理用的元数据（2026-11-15：*Chats* 列表）----------------------
   ;; 标题：用户改过就用它；没改过是 NIL，显示时退回「第一条用户消息的第一行」
   ;; （见 CHAT-SESSION-DISPLAY-TITLE）。落盘。
   (%title :initform nil :accessor chat-session-title)
   ;; 造出来的时刻，以及**最后一次动过**的时刻（追加消息/开回合/收尾都刷新）。
   ;; 列表按 LAST-ACTIVE 从新到旧排；旧记录里没有也读得出来（见 STORE）。
   (%created-at :initform (get-universal-time) :accessor chat-session-created-at)
   (%last-active-at :initform nil :accessor chat-session-last-active-at)
   ;; 放在哪个「文件夹」：:INBOX（正常）/ :ARCHIVED（归档）/ :TRASH（软删除）。
   ;; **只改这个键，不动磁盘文件** —— 恢复就是再改回来，不用 rename、也不会读漏。
   (%folder :initform :inbox :accessor chat-session-folder)
   ;; 身份（persona，见 PERSONA.LISP）：用户显式选的闭集关键字；NIL = auto
   ;; （按当前页面推，推不出用部署默认）。**落盘**：同一条对话重开还用它。
   (%persona :initarg :persona :initform nil :accessor chat-session-persona)
   ;; 发送那一刻按当前页面推出的默认身份；auto 时才被采用。**短暂**，不落盘：
   ;; 页面是编辑器的现场，重启后由下一次发送重新算。
   (%page-persona :initform nil :accessor chat-session-page-persona))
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
          (%chat-message-count session) (length list))
    ;; 整链被替换（落盘恢复、探针清空）时，日志从这个新链重建：消息链始终是
    ;; CHAT-LOG-PROJECT 的结果，不是与日志并行的第二份真相。
    (chat-log-reset-from-messages (chat-session-event-log session) list))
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

(defun make-chat-session (&key anchor backend id title created-at last-active-at folder
                               persona)
  "造一次对话。BACKEND 不给就用 DEFAULT-CHAT-BACKEND。

TITLE / CREATED-AT / LAST-ACTIVE-AT / FOLDER 是对话管理用的元数据（见 *Chats* 列表，
CHAT-LIST.LISP）：落盘读回来时由 STORE 原样交进来；不给就是「没改过标题、现在创建、
正常文件夹」。

**它不登记会话**：要「按锚点取会话、没有才建」用 CHAT-SESSION-FOR-ANCHOR。留给
MAKE-CHAT-SESSION 这条不登记的路，是给审计和临时会话用的（两次同一个锚点各造一条，
各自独立）。"
  (let ((session (make-instance 'chat-session
                                :id (or id (generate-chat-session-id))
                                :anchor (and anchor (uiop:ensure-directory-pathname anchor))
                                :backend (or backend (default-chat-backend)))))
    (setf (chat-session-title session) title
          (chat-session-last-active-at session) last-active-at
          (chat-session-folder session) (or folder :inbox)
          (chat-session-persona session)
          (and (chat-persona-p persona) persona))
    (when created-at (setf (chat-session-created-at session) created-at))
    session))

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

(defparameter +chat-side-effect-tool-names+
  '("editor-act" "editor-call-command" "editor-edit" "editor-undo" "editor-redo"
    "editor-input" "editor-snapshot" "lisp-eval" "eval-batch" "lisp-load"
    "lisp-source" "lisp-compile" "lisp-source-replace-form" "lisp-source-write-file"
    "run-probe" "run-test" "repair-verify" "bug" "bash" "write" "edit"
    "apply-patch" "apply_patch" "subagent" "send-message" "interrupt-agent")
  "Tools whose result should be durable before the next throttled chat save.

A side-effecting call can have completed when the process dies.  Keep its result
on disk as soon as it arrives (read-only results still use the normal throttle).")

(defun chat-side-effect-tool-result-p (message)
  (and (eq (chat-message-kind message) :tool-result)
       (let ((name (chat-message-tool-name message)))
         (and (stringp name)
              (member (string-downcase name)
                      +chat-side-effect-tool-names+ :test #'string=)))))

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
            (incf (%chat-message-count session))
            ;; 追加事件（Cut 4）。第一条不走这里：SETF 的 :AFTER 方法会按新链重建
            ;; 日志，避免同一个事件被记两次。
            (chat-log-append (chat-session-event-log session) :message message))
          ;; 第一条：走 (SETF %CHAT-MESSAGE-LIST) 的 :AFTER 方法，由它把 TAIL / COUNT
          ;; 一起立起来。这里**不能再 INCF**，否则第一条会被数两次（审计抓到过 3 vs 2）。
          (setf (%chat-message-list session) cell))))
  (setf (chat-session-last-active-at session) (get-universal-time))
  (chat-store-note-change session)
  ;; A side-effecting tool may have already changed the world.  Do not wait for
  ;; the normal 0.5s throttle: if the editor exits now, the result must survive.
  (when (chat-side-effect-tool-result-p message)
    (handler-case (chat-store-save)
      (error (condition)
        (warn "立即落盘工具结果失败（消息仍在内存里）：~a" condition))))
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
;;; 模型此刻正在生成的思考/回答（实时那一份，Cut 4：日志投影）
;;; ---------------------------------------------------------------------------
;;;
;;; 后端从流式分片里拿 `:reasoning-delta` / `:text-delta`，每来一片就往事件日志
;;; （EVENT-LOG.LISP）追加一条 delta 事件；实时正文是
;;; `CHAT-LOG-LIVE-REASONING` / `CHAT-LOG-LIVE-ANSWER` 的投影缓存，由日志增量维护。
;;; 界面仍然只读 `CHAT-SESSION-LIVE-*`：非空就画实时框。
;;;
;;; 锁用会话的消息锁：delta 与消息追加是同一条日志上的顺序写，一把锁就够；读侧在
;;; UI 线程（约 60ms 一次），写侧在后端线程。**只有空白的分片不接**，否则流式开头
;;; 先来的一串换行会让实时框一直长空白（用户 2026-11-03 报）。

(defvar *chat-live-updated-hook* nil
  "实时思考/回答的投影变了以后叫一下：(SESSION KIND)，KIND 是 :reasoning / :answer /
:clear-reasoning / :clear-answer / :tool-wait / :clear-tool-wait。界面用它**在分片
到达时**就排重画，不再只靠那口
50ms 的钟；回调在写分片的线程上跑，只许做「排一条 frame 命令」这类线程安全的事。")

(defun chat-register-live-updated-hook (hook)
  "登记实时投影变化的回调（见 `*CHAT-LIVE-UPDATED-HOOK*`）；传 NIL 摘掉。"
  (setf *chat-live-updated-hook* hook))

(defun %chat-note-live-updated (session kind)
  (when *chat-live-updated-hook*
    ; swallow-ok: live-updated hook 是可选通知；失败不影响消息数据
    (ignore-errors (funcall *chat-live-updated-hook* session kind)))
  nil)

(defun %chat-visible-delta-p (delta)
  (and (stringp delta)
       (plusp (length delta))
       (find-if-not (lambda (character)
                      (member character '(#\Space #\Tab #\Newline #\Return)))
                    delta)))

(defun chat-session-live-reasoning (session)
  "SESSION 此刻正在生成的思考正文快照；没有就是空串（不是 NIL）。

这里返回的是一份新串快照，调用方可以长期持有；热点读路径（实时框/状态行）
用 `CHAT-SESSION-LIVE-REASONING-LENGTH` / `-SUFFIX`，不要每片都拿整串。"
  (if session
      (bt:with-lock-held ((chat-session-message-lock session))
        (chat-log-live-reasoning (chat-session-event-log session)))
      ""))

(defun chat-session-live-reasoning-length (session)
  "SESSION 实时思考正文的总长；O(1)。没有会话/没有内容就是 0。"
  (if session
      (bt:with-lock-held ((chat-session-message-lock session))
        (chat-log-live-reasoning-length (chat-session-event-log session)))
      0))

(defun chat-session-live-reasoning-suffix (session limit)
  "SESSION 实时思考正文最后 LIMIT 个字符（新字符串）；没有就是空串。"
  (if session
      (bt:with-lock-held ((chat-session-message-lock session))
        (chat-log-live-reasoning-suffix (chat-session-event-log session) limit))
      ""))

(defun chat-session-note-live-reasoning (session delta)
  "把流式分片 DELTA 记进日志，返回追加后的实时思考正文**长度**。

返回长度而不是整串：分片回调只看变化，拿整串会让每片都复制一次当前全文（O(n²)）。"
  (if (and session (%chat-visible-delta-p delta))
      (progn
        (bt:with-lock-held ((chat-session-message-lock session))
          (let ((before (chat-log-live-reasoning-length
                         (chat-session-event-log session))))
            (chat-log-append (chat-session-event-log session) :reasoning-delta delta)
            (setf (%chat-session-live-output-at session)
                  (get-internal-real-time))
            (when (and (zerop before)
                       (zerop (chat-log-live-answer-length
                               (chat-session-event-log session))))
              (setf (%chat-session-live-reasoning-start session)
                    (get-internal-real-time)))))
        (chat-session-note-activity session)
        (%chat-note-live-updated session :reasoning)
        (chat-session-live-reasoning-length session))
      (chat-session-live-reasoning-length session)))

(defun chat-session-live-reasoning-start (session)
  "SESSION 当前这段实时思考开始的内核时间；没在思考就是 NIL。"
  (if session
      (bt:with-lock-held ((chat-session-message-lock session))
        (%chat-session-live-reasoning-start session))
      nil))

(defun chat-session-live-output-at (session)
  "SESSION 最近一次收到可见实时分片（思考/回答）的内核时间；没有就是 NIL。"
  (if session
      (bt:with-lock-held ((chat-session-message-lock session))
        (%chat-session-live-output-at session))
      nil))

(defun chat-session-clear-live-reasoning (session)
  "清空实时思考（那一步结束/回合收尾）：追加一条 `:reasoning-end` 事件。"
  (if session
      (progn
        (bt:with-lock-held ((chat-session-message-lock session))
          (chat-log-append (chat-session-event-log session) :reasoning-end nil)
          (setf (%chat-session-live-reasoning-start session) nil))
        (%chat-note-live-updated session :clear-reasoning)
        "")
      ""))

(defun chat-session-live-answer (session)
  "SESSION 此刻正在生成的回答正文快照；没有就是空串（不是 NIL）。"
  (if session
      (bt:with-lock-held ((chat-session-message-lock session))
        (chat-log-live-answer (chat-session-event-log session)))
      ""))

(defun chat-session-live-answer-length (session)
  "SESSION 实时回答正文的总长；O(1)。没有会话/没有内容就是 0。"
  (if session
      (bt:with-lock-held ((chat-session-message-lock session))
        (chat-log-live-answer-length (chat-session-event-log session)))
      0))

(defun chat-session-live-answer-suffix (session limit)
  "SESSION 实时回答正文最后 LIMIT 个字符（新字符串）；没有就是空串。"
  (if session
      (bt:with-lock-held ((chat-session-message-lock session))
        (chat-log-live-answer-suffix (chat-session-event-log session) limit))
      ""))

(defun chat-session-note-live-answer (session delta)
  "把流式分片 DELTA 记进日志，返回追加后的实时回答正文**长度**。"
  (if (and session (%chat-visible-delta-p delta))
      (progn
        (bt:with-lock-held ((chat-session-message-lock session))
          (chat-log-append (chat-session-event-log session) :answer-delta delta)
          (setf (%chat-session-live-output-at session)
                (get-internal-real-time))
          ;; 回答正文一开始流，模型那一步的“思考”阶段就结束了；思考行的实时计时到此
          ;; 为止，哪怕实时思考正文还要等整步落盘才清空。计时对象随后由转录刷新撤掉。
          (setf (%chat-session-live-reasoning-start session) nil))
        (chat-session-note-activity session)
        (%chat-note-live-updated session :answer)
        (chat-session-live-answer-length session))
      (chat-session-live-answer-length session)))

(defun chat-session-clear-live-answer (session)
  "清空实时回答（那一步落成消息/回合收尾）：追加一条 `:answer-end` 事件。"
  (if session
      (progn
        (bt:with-lock-held ((chat-session-message-lock session))
          (chat-log-append (chat-session-event-log session) :answer-end nil))
        (%chat-note-live-updated session :clear-answer)
        "")
      ""))

(defun chat-session-waiting-tool (session)
  "SESSION 正在执行的工具名，没有就是 NIL。"
  (and session (%chat-session-waiting-tool session)))

(defun chat-session-waiting-tool-preview (session)
  "SESSION 当前等待工具的参数预览（bash 的 command、read 的 path、lisp-eval 的 form 等），
没有就是 NIL。"
  (and session (%chat-session-waiting-tool-preview session)))

(defun chat-session-note-tool-wait (session name &key preview)
  "记下 SESSION 正在执行的工具名 NAME 和参数预览 PREVIEW；NIL 等于清掉，返回新的工具名。"
  (when session
    (let ((name (and (stringp name) (plusp (length name)) name))
          (preview (and (stringp preview) (plusp (length preview)) preview)))
      (unless (and (equal name (%chat-session-waiting-tool session))
                   (equal preview (%chat-session-waiting-tool-preview session)))
        (setf (%chat-session-waiting-tool session) name
              (%chat-session-waiting-tool-preview session) preview)
        (%chat-note-live-updated session
                                 (if name :tool-wait :clear-tool-wait)))
      (%chat-session-waiting-tool session))))

(defun chat-session-clear-tool-wait (session)
  "清掉 SESSION 的「等待工具」记号，返回 NIL。"
  (chat-session-note-tool-wait session nil))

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
