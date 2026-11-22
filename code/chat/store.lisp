;;; 会话落盘：把内存里的对话写成状态目录下的 chats.lisp，下次开编辑器接回来。
;;;
;;; 为什么要落盘：会话按锚点常驻的是**进程**（见 CHAT.LISP 的登记表），编辑器一退就全
;;; 没了 —— 用户第二天打开同一个目录，昨天的对话不该像没发生过。落盘的形状是 **Lisp 可
;;; 读数据**（不是自定义文本格式）：读回就是 `read`，不用维护一套解析器，消息里的换行、
;;; 引号、中文也由 `prin1` 原样保住，round-trip 一字不差。
;;;
;;; 三条必须守住的约定：
;;;
;;;   1. **原子替换**：先写同目录的临时文件，再 rename 覆盖。写一半崩掉不会留下半截
;;;      chats.lisp —— 它是下次启动的唯一起点，半截等于全丢。一把 bt 锁把并发写串起来：
;;;      流式回合里轮询线程会频繁触发保存。
;;;   2. **没有已登记会话就什么都不做**：绝不用一个空文件把用户已有的 chats.lisp 覆盖掉
;;;      （只开了一次空编辑器、或者一次审计跑完没建会话，都会走到这里）。
;;;   3. **落盘失败不冒泡**：聊天不能因为写不了盘就跑不动；出错只 warning。
;;;
;;; 状态目录：环境变量 `EIKONAL_STATE_DIR` 非空就用它，否则 `~/.eikonal.d/`。审计与探针
;;; 靠这个变量把状态指到临时目录，绝不碰用户真实的配置目录。注意那条路径在本机是个
;;; **坚果云同步目录**（`~/.eikonal.d` → `~/Nutstore/.eikonal.d`）：会话文件会被同步到
;;; 云端，而它们会被频繁整体重写 —— 这也是「原子替换」在这里尤其要紧的原因（同步客户端
;;; 不该看到半截文件）。
;;;
;;; **磁盘分层（2026-11-12 起）：一个工作区一层。** 工作区就是会话的锚点目录（后端拿它
;;; 当 cwd；见 SESSION.LISP 的 CHAT-SESSION-ANCHOR）。同一个目录下可以有很多条对话
;;; （NEW-CHAT-SESSION 每开一条新的就多一条），它们属于同一个工作区：
;;;
;;;   <状态目录>/chats/<工作区>/<会话 id>.lisp    一条对话一个文件（版本 2）
;;;   <状态目录>/chats/<工作区>/workspace.sexp    这个工作区的挂载记录（锚点 + 当前会话）
;;;   <状态目录>/chats.lisp                       旧版单文件镜像（只在退出时写，兼容/导出）
;;;
;;; `<工作区>` 是「可读 slug + 路径哈希」，例如 `local-projects-7c3a91e2`：人能一眼看出是
;;; 哪个目录，哈希保证不同路径（哪怕目录名相同）落进不同目录。规则见
;;; CHAT-WORKSPACE-KEY。没有锚点的会话（审计、临时会话）落在 `chats/scratch/`。
;;;
;;; 旧的两代扁平布局仍然能读，读到就顺手搬进工作区目录：
;;;
;;;   chats/<会话 id>.lisp        版本 2 的扁平文件（分层之前那一版）；
;;;   chats.lisp                  版本 1 的单文件（更早那一版），整份读进内存后由下一次
;;;                               保存按工作区写开。
;;;
;;; 写出去的是 `:state` 原样（跑着的回合就以 `:running` 落盘）—— 恢复时据此判「上次被打
;;; 断了」。什么时候存见 `CHAT-STORE-NOTE-CHANGE` 与 CHAT.LISP 里的几处调用。
;;;
;;; **这份文件是显示缓存，不是模型上下文的备份。** 模型侧的会话由后端自己持久化：harness
;;; 后端把它自己的 session id 记在 CHAT-SESSION 的 `BACKEND-SESSION` 上（本文件只负责
;;; round-trip 这一格），standard 档的上下文由 harness 的 JSONL 日志续上。两边不一致时
;;; 以 harness 为准：显示缓存可能留着一段模型已经读不回来的旧对话（见
;;; EIKONAL.CHAT.HARNESS 的 TRY-RESUME-AGENT，它会当场落一条说明）。这不是重复真源，
;;; 是「显示」与「上下文」各存一份；删掉这份缓存只会让重启后的面板变空，不会让模型多记
;;; 一点上下文。
(cl:in-package #:eikonal.chat)

;;; 状态目录、工作区目录名与会话文件路径在 WORKSPACE.LISP（本文件之后是数据的读写）。
;;; 下面只留一句提醒：`chats/` 不是平铺的，`chats/<工作区>/<id>.lisp` 才是会话文件。

;;; ---------------------------------------------------------------------------
;;; 会话 ↔ Lisp 可读数据
;;; ---------------------------------------------------------------------------

(defun chat-session-created-default (messages)
  "旧记录里没有 :CREATED-AT 时，拿第一条消息的时间当创建时间；一条都没有就是现在。"
  (or (loop for message in messages
            for stamp = (chat-message-timestamp message)
            when stamp return stamp)
      (get-universal-time)))

(defun chat-message-plist (message)
  "把一条消息化成要写出去的形式。

`:DURATION` 与 `:TIMESTAMP` 只在**有**的时候才写（旧格式读回来是 NIL，少一个键更干净）：
前者是这一条自己的耗时，重启之后面板上那个折叠框还要写「（2.3 秒）」；后者是发送时间，
重启之后你的那条消息还要在右边写 `HH:MM`（见 GUI 的 CHAT-DRAW-USER-MESSAGE）。

`:FINAL-P` **每次都写**：中间叙述（助手 `:text` 但不是正式回答）靠它跟正式回答分开，
不写的话读回来会按默认当成正式回答、整段铺在面板上。"
  (list* :role (chat-message-role message)
         :text (chat-message-text message)
         :kind (chat-message-kind message)
         :error-p (chat-message-error-p message)
         :final-p (chat-message-final-p message)
         (append (when (chat-message-duration message)
                   (list :duration (chat-message-duration message)))
                 (when (chat-message-timestamp message)
                   (list :timestamp (chat-message-timestamp message))))))

(defun chat-message-from-plist (plist)
  "把读回来的形式化回一条消息。字段缺了按消息自己的默认（`:TEXT` / 不是错误 / 没有耗时）。

`:FINAL-P` 缺了（旧文件）按**角色 + 种类**回退（助手 `:text` 算正式回答，见
MAKE-CHAT-MESSAGE 的默认）—— 旧会话里没有「中间叙述」这个记号，那时的助手正文本来就都
当正式回答铺开，回退过去与当时看到的一致。

`:TIMESTAMP` 缺了（旧文件）就是 NIL：面板不给你那条画时间，**不能**让 MAKE-CHAT-MESSAGE
的默认把「这次启动的时刻」填进去 —— 那会把昨天的问题标成今天问的。"
  (let ((role (getf plist :role))
        (kind (getf plist :kind :text)))
    (make-chat-message role
                       (getf plist :text)
                       :kind kind
                       :error-p (getf plist :error-p nil)
                       :final-p (getf plist :final-p
                                           (and (eq role :assistant) (eq kind :text)))
                       :duration (getf plist :duration)
                       :timestamp (getf plist :timestamp))))

(defun chat-session-plist (session)
  "把一条会话化成要写出去的形式：锚点、后端名、后端身份、状态、上一回合的秒数与用量、
对话管理元数据（标题/创建/最后活动/文件夹）、全部消息。"
  (list* :id (chat-session-id session)
        :anchor (let ((anchor (chat-session-anchor session)))
                  (and anchor (namestring anchor)))
        :backend (ignore-errors (chat-backend-name (chat-session-backend session)))
        ;; 后端的持久身份（dsh 是 session id）：不写出去，重启后就没法续上同一条模型会话
        :backend-session (chat-session-backend-session session)
        :state (chat-session-state session)
        :turn-duration (chat-session-turn-duration session)
        :turn-usage (chat-session-turn-usage session)
        :turn-steps (chat-session-turn-steps session)
        :turn-ended-at (chat-session-turn-ended-at session)
        :turn-context (chat-session-turn-context session)
        ;; 对话管理元数据：`*Chats*` 列表要用。`:TITLE` 只在改过的时候写（没改过时
        ;; 标题是「第一条用户消息」推出来的，抄一份只会多一个会过期的第二真相）；
        ;; `:FOLDER` 同理只在不是正常文件夹时写，旧文件因此不会被无谓地改写。
        :created-at (chat-session-created-at session)
        :last-active-at (chat-session-last-active-at session)
        ;; 这两格必须真的写出去：只写进内存的话，重启后所有会话都会回到
        ;; :INBOX，改名/归档/废纸篓全部失效（2026-11-15 的回归）。
        (append (when (chat-session-title session)
                  (list :title (chat-session-title session)))
                (unless (eq (chat-session-folder session) :inbox)
                  (list :folder (chat-session-folder session)))
                ;; 显式选的身份要跨重启保留；auto（NIL）不写，部署/页面默认重新算。
                (when (chat-session-persona session)
                  (list :persona (chat-session-persona session)))
                (list :messages
                      (mapcar #'chat-message-plist (chat-session-messages session))))))

(defun chat-session-from-plist (plist)
  "把读回来的一条会话化回会话对象（**不登记**，登记由 CHAT-STORE-LOAD 做）。

后端按记录里的名字找回；那个后端这一趟没加载（比如上次用 dsh、这次没接）就退回默认
后端，聊天框不至于指着一个空的。`:state` 是 `:running` 的按「上次被打断」处理：状态回
`:idle`，并补一条说明消息 —— 否则面板会永远停在「思考中」。

**不恢复 `%last-context`**：新进程里模型侧的上下文是空的，下一次该重新把当前页面附上；
把这个记号带过来会让 CHAT-ATTACH-CONTEXT 以为「这段正文已经附过了」，反而不再传。"
  (let* ((anchor (getf plist :anchor))
         (id (getf plist :id))
         (name (getf plist :backend)))
    ;; 旧版单文件里的记录可能没有 :ID；让 MAKE-CHAT-SESSION 生成一个。只有
    ;; **显式写了**不安全 id 才拒绝（防路径穿越）。
    (when (and id (not (chat-session-id-safe-p id)))
      (error "会话 id 不合法，拒绝读取：~s" id))
    (let ((session (make-chat-session
                    :id id
                    :anchor (and anchor (uiop:ensure-directory-pathname anchor))
                    :backend (or (and name (find-chat-backend name))
                                 (default-chat-backend))
                    :title (getf plist :title)
                    :folder (or (getf plist :folder) :inbox)
                    :persona (getf plist :persona)
                    :created-at (getf plist :created-at)
                    :last-active-at (getf plist :last-active-at))))
    (setf (%chat-message-list session)
          (mapcar #'chat-message-from-plist (getf plist :messages))
          (chat-session-backend-session session) (getf plist :backend-session)
          (chat-session-turn-duration session) (getf plist :turn-duration)
          (chat-session-turn-usage session) (getf plist :turn-usage)
          (chat-session-turn-steps session) (getf plist :turn-steps)
          (chat-session-turn-ended-at session) (getf plist :turn-ended-at)
          (chat-session-turn-context session) (getf plist :turn-context))
    (if (eq (getf plist :state) :running)
        (progn
          (setf (chat-session-state session) :idle)
          (chat-append-message session :assistant
                               "上一次回合在编辑器退出时被打断，没有跑完。"
                               :kind :error :error-p t))
        (setf (chat-session-state session) :idle))
    ;; 旧记录没有 :CREATED-AT / :LAST-ACTIVE-AT：拿消息时间兜底，别让十几条老对话
    ;; 全显示成「今天刚建」。一条消息都没有就保持 MAKE-CHAT-SESSION 给的值。
    (let ((messages (chat-session-messages session)))
      (when (and (null (getf plist :created-at)) messages)
        (setf (chat-session-created-at session)
              (chat-session-created-default messages)))
      (when (and (null (getf plist :last-active-at)) messages)
        (setf (chat-session-last-active-at session)
              (or (loop for message in (reverse messages)
                        for stamp = (chat-message-timestamp message)
                        when stamp return stamp)
                  (chat-session-created-at session)))))
      session)))

;;; ---------------------------------------------------------------------------
;;; 写出去（原子替换 + 一把锁 + 节流）
;;; ---------------------------------------------------------------------------

(defvar *chat-store-lock* (bt:make-lock "eikonal chat store")
  "保护落盘的那把锁：流式回合里轮询线程会频繁触发保存，别让两次写撞在一起。")

(defvar *chat-store-error-hook* nil
  "落盘失败时的回调，收一个已经格式化好的字符串；GUI 把它接到迷你缓冲。")

(defvar *chat-store-last-save* nil
  "上一次真写成的时间（GET-INTERNAL-REAL-TIME 的读数），还没存过是 NIL。")

(defparameter +chat-store-throttle-seconds+ 0.5
  "两次全量重写之间至少隔这么多秒。一条消息一次全量重写太浪费，期间只标脏。")

(defvar *chat-store-dirty-p* nil
  "从上一次真写之后又有过改动。收尾、退出前会强制再写一次，脏标记不会永远丢着。")

(defvar *chat-store-dirty-sessions* (make-hash-table :test #'eq)
  "改了、但还没写进各自文件的会话。按会话分文件之后，保存只碰这一张表。")

(defvar *chat-store-dirty-lock* (bt:make-lock "eikonal chat store dirty")
  "护脏标记与脏会话表：CHAT-APPEND 可能从后端/看门狗/frame 多个线程调进来，
  两个 SETF 不能裸奔。保存也拿它取快照，否则写盘期间标脏会被 SAVE 的 REMHASH 清掉。")

(defvar *chat-store-write-legacy-p* t
  "为真时 SAVE 额外把整份会话镜像到 chats.lisp（旧版读取器仍能用）。

生产路径在启动时把它设成 NIL，只在退出时绑 T 写一次镜像；审计默认 T，继续验旧格式。
这样日常保存是每会话增量，降级/导出仍有单文件。")

(defvar *chat-store-loaded-p* nil
  "这个进程里已经真读过一次会话文件（CHAT-STORE-LOAD 的幂等靠它）。")

(defvar *chat-store-loading-p* nil
  "正在读会话文件。读的过程中重建会话会触发 CHAT-APPEND，从而触发保存 —— 必须挡住：
否则第一条恢复完就落盘，把文件里还没读到的会话覆盖掉。")

(defvar *chat-store-hold-saves* nil
  "为真时 CHAT-STORE-NOTE-CHANGE **只标脏、不落盘**。给「马上要自己强制存一次」的调用方
用（见 CHAT-BEGIN-TURN）：那里先追加用户消息（会触发一次节流保存），紧接着又要为 :RUNNING
状态存一次 —— 不挡的话一次回车把整份会话写两遍（实测 4.6MB 的会话一次 57ms，白等一拍）。")

;;; ---------------------------------------------------------------------------
;;; 落盘时每条消息正文的上限
;;; ---------------------------------------------------------------------------
;;;
;;; 会话里最大的东西是工具结果与工具调用：实测那条 288 条消息的会话正文共 480728 字符，
;;; 其中工具结果一家占 346676（最长一条 19440 字符）。文件会随对话**无界增长**，所以落盘
;;; 时给每条正文设个上限。注意两件事：
;;;
;;;   1. **内存里的会话一个字都不截**：这里只在写出去那一刻按副本截，`CHAT-MESSAGE-TEXT`
;;;      拿到的仍是原文 —— 面板上展开那条消息看得到全文，接着问也不会少字。
;;;   2. 上限按**字符**算（不是字节）：会话里多半是中文，按字节算会让同一段中文比同一段
;;;      英文早三倍被截。截在字符边界上，UTF-8 写出时不会把多字节字符切坏。标记里说的
;;;      「字」与这里算的是同一件事。

(defparameter +chat-store-message-text-limit+ (* 16 1024)
  "一条消息正文落盘时的上限（**字符数**，16384）。超出就在后面接一个明确的截断标记。

为什么是 16K：工具结果动辄几万字，落一份完整的进 chats.lisp 只会让文件无界长；16K 足够
保留「这条工具干了什么」的来龙去脉，真要全文还有会话本身（内存里没截）。")

(defun chat-store-truncate-text (text)
  "把一条正文截到 +CHAT-STORE-MESSAGE-TEXT-LIMIT+ 并接上明确标记；没超限就原样返回。

标记里写的是**原文字符数**（与上限同一口径）。截点在字符边界上，不会切出半个 UTF-8
字符（CL 的字符串按字符索引，UTF-8 只在写文件时才编码）。"
  (if (<= (length text) +chat-store-message-text-limit+)
      text
      (concatenate 'string
                   (subseq text 0 +chat-store-message-text-limit+)
                   (format nil "…（已截断，原文 ~d 字）" (length text)))))

(defun chat-store-truncate-message-plist (plist)
  "把一条消息 plist 的 `:TEXT` 截到上限（其余字段原样）。没超限时连副本都不造。

**返回的是副本**：改它不会碰到内存里那条消息的任何东西。"
  (let ((text (getf plist :text)))
    (if (and (stringp text) (> (length text) +chat-store-message-text-limit+))
        (let ((copy (copy-list plist)))
          (setf (getf copy :text) (chat-store-truncate-text text))
          copy)
        plist)))

(defun chat-store-truncate-session-plist (plist)
  "把一条会话 plist 里每条消息都过一遍 CHAT-STORE-TRUNCATE-MESSAGE-PLIST。"
  (let ((copy (copy-list plist)))
    (setf (getf copy :messages)
          (mapcar #'chat-store-truncate-message-plist (getf plist :messages)))
    copy))

(defun chat-store-write-value (value path)
  "Write VALUE to PATH atomically: same-directory temp file, then a rename.

Printing is bound so host settings cannot truncate the data (see the comment
inside), and a failure deletes the temp file and answers NIL rather than
signalling: chat must keep working when the disk is full or read-only.
"
  (let ((temporary (merge-pathnames
                    (format nil ".chats-~d-~d.tmp" (get-universal-time)
                            (random 1000000))
                    (uiop:pathname-directory-pathname path))))
    (handler-case
        (progn
          ;; 建目录也在 handler-case 里面：权限/磁盘问题以前会从这里抛出去，
          ;; 调用方（CHAT-BEGIN-TURN）已经把会话置成 :RUNNING，于是一次落盘失败
          ;; 就把聊天永久卡在「还在跑」。
          (%chat-store-ensure-private-directories path)
          (with-open-file (out temporary :direction :output :if-exists :supersede
                                          :if-does-not-exist :create
                                          :external-format :utf-8)
            ;; 先收窄临时文件权限，再写正文：会话里有完整对话与工具输出，不能像
            ;; 普通临时文件一样在写入期间对同组/其他用户可读。
            (handler-case (sb-posix:chmod (namestring temporary) #o600) (error () nil))
            (let ((*print-pretty* t)
                  (*print-right-margin* 100)
                  (*print-circle* nil)
                  ;; **截断类设置绝不能写进落盘文件**：宿主的 config.lisp / 某个 REPL 里
                  ;; 若设过 *PRINT-LENGTH* 或 *PRINT-LEVEL*，PRIN1 会把会话或消息那两个
                  ;; 列表截成 `...` —— 读回来是个合法符号，getf 拆不动、又被容错吞掉，表现
                  ;; 就是**静默丢消息**，而且文件看着还挺正常。
                  (*print-length* nil)
                  (*print-level* nil))
              (prin1 value out)
              (terpri out)))
          (uiop:rename-file-overwriting-target temporary path)
          ;; rename 保留临时文件的 0600；这里再兜一次，避免旧临时文件/奇怪文件系统
          ;; 把权限带回来。状态目录里是私人对话，不该依赖 umask。
          (handler-case (sb-posix:chmod (namestring path) #o600) (error () nil))
          t)
      (error (condition)
        ;; 失败时别把临时文件留在状态目录里（会被坚果云同步上去）。
        (ignore-errors (delete-file temporary))
        (let ((message (format nil "会话落盘失败（聊天照常）：~a" condition)))
          (warn "~a" message)
          (when *chat-store-error-hook*
            (ignore-errors (funcall *chat-store-error-hook* message))))
        nil))))

(defun chat-store-write (sessions path)
  "把 SESSIONS 原子地写到 PATH（旧版单文件格式）。"
  (chat-store-write-value
   (list :version 1
         :sessions (mapcar #'chat-store-truncate-session-plist sessions))
   path))

(defun chat-store-write-session (session)
  "把一条 SESSION 原子地写进它工作区里自己的 `<id>.lisp`（格式版本 2）。"
  (chat-store-write-value
   (list :version 2
         :session (chat-store-truncate-session-plist (chat-session-plist session)))
   (chat-session-pathname session)))

(defun chat-store-write-workspace-record (anchor)
  "把工作区 ANCHOR 的挂载记录写进 `chats/<工作区>/workspace.sexp`。

记录只写两件事：这个目录挂的是哪个锚点，以及当前显示的是哪条会话（`:CURRENT` 存会话
id）。**对话清单不抄进记录** —— `chats/<工作区>/*.lisp` 自己就是清单，抄一份只会多出一份
会过期的第二真相。恢复时按记录里的 id 把当前会话重新登记到该锚点那组的最前面，于是
「上次在看哪条」跨进程留得住（以前只能靠创建时间推「最新那条」）。
"
  (chat-store-write-value
   (list :version 1
         :anchor (and anchor (namestring anchor))
         :current (let ((current (find-chat-session anchor)))
                    (and current (chat-session-id current))))
   (chat-workspace-record-pathname anchor)))

(defun chat-store-save-workspace-record (anchor)
  "只写一个工作区的挂载记录（锚点 + 当前会话），**不碰会话正文**。

切换当前对话时用它：为了记住「在看哪条」就把几 MB 的会话重写一遍，白等。
"
  (bt:with-lock-held (*chat-store-lock*)
    (chat-store-write-workspace-record anchor)))

(defun chat-store-save ()
  "Write the sessions that changed since the last save, and answer whether anything was.

**No registered sessions means no write**: an empty save must never replace a user's
existing data.  Per-session files are the primary store: only sessions in
`*CHAT-STORE-DIRTY-SESSIONS*' (or whose file is missing) are rewritten, so a long
chat does not rewrite every other chat on every message.

A workspace's `workspace.sexp' is (re)written whenever one of its sessions was
written, or when the record is still missing — so the record's `:current' follows
whatever the registry calls current for that anchor.

When `*CHAT-STORE-WRITE-LEGACY-P*' is true the whole set is also mirrored to
`chats.lisp' in the old version-1 format.  The production start-up sets it to NIL
and binds it to T only for the one save at shutdown: downgrades and exporters keep a
single-file snapshot without paying for it on every turn.
"
  (when (and (not *chat-store-loading-p*) (all-chat-sessions))
    (bt:with-lock-held (*chat-store-lock*)
      (let ((sessions (all-chat-sessions))
            (dirty (%chat-store-take-dirty-sessions))
            (wrote-session nil)
            (wrote-legacy nil)
            (touched-anchors '()))
        (dolist (session sessions)
          (when (or (member session dirty :test #'eq)
                    (not (probe-file (chat-session-pathname session))))
            (if (chat-store-write-session session)
                (progn
                  (setf wrote-session t)
                  (pushnew (chat-session-anchor session) touched-anchors
                           :test #'equal))
                ;; 写失败：把会话放回脏表，下一次（或退出前）还会重试。
                (bt:with-lock-held (*chat-store-dirty-lock*)
                  (%chat-store-mark-dirty-locked session)))))
        ;; 取脏快照之后才登记的新会话不在 SESSIONS 里：它们不能在这一轮被写掉，
        ;; 但脏标记也不能丢，放回脏表等下一轮（否则新会话的第一条消息可能落不了盘）。
        (dolist (session dirty)
          (unless (member session sessions :test #'eq)
            (bt:with-lock-held (*chat-store-dirty-lock*)
              (%chat-store-mark-dirty-locked session))))
        ;; 每个工作区的挂载记录：写过的补一次，从没写过的也补一份。锚点用 EQUAL 去重，
        ;; 没有锚点的那一组（NIL）也在里面 —— 它落在 chats/scratch/。
        (let ((all-anchors '()))
          (dolist (session sessions)
            (pushnew (chat-session-anchor session) all-anchors :test #'equal))
          (dolist (anchor all-anchors)
            (when (or (member anchor touched-anchors :test #'equal)
                      (not (probe-file (chat-workspace-record-pathname anchor))))
              (chat-store-write-workspace-record anchor))))
        (when *chat-store-write-legacy-p*
          (setf wrote-legacy
                (chat-store-write (mapcar #'chat-session-plist sessions)
                                  (chat-store-pathname))))
        ;; 取快照之后新标脏的会话必须留着；不要无条件把 DIRTY-P 清成 NIL。
        (bt:with-lock-held (*chat-store-dirty-lock*)
          (setf *chat-store-dirty-p*
                (plusp (hash-table-count *chat-store-dirty-sessions*))))
        (when (or wrote-session wrote-legacy)
          (setf *chat-store-last-save* (get-internal-real-time)))
        (or wrote-session wrote-legacy)))))

(defun chat-store-note-change (&optional session)
  "会话变了一下（追加了消息等）：标脏，必要时立刻保存。

SESSION 给了就只把这一条标脏（按会话分文件后，保存只重写它）；旧调用不传时只标全局脏。


距上次写不足 `+CHAT-STORE-THROTTLE-SECONDS+` 就只标脏 —— 回合里每产出一条消息都全量
重写一次太浪费（长对话尤其明显）。脏标记由 CHAT-BEGIN-TURN / CHAT-FINISH-TURN /
SHUTDOWN-CHAT 那几处兜底写掉。

`*CHAT-STORE-HOLD-SAVES*` 为真时**连节流那次也不写**：调用方马上会自己存（见那个变量的
注释）。脏标记照旧标上，不会丢。"
  (unless *chat-store-loading-p*
    (bt:with-lock-held (*chat-store-dirty-lock*)
      (setf *chat-store-dirty-p* t)
      (when session
        (setf (gethash session *chat-store-dirty-sessions*) t)))
    (when (and (not *chat-store-hold-saves*)
               (or (null *chat-store-last-save*)
                   (>= (chat-seconds-since *chat-store-last-save*)
                       +chat-store-throttle-seconds+)))
      (chat-store-save))))

;;; ---------------------------------------------------------------------------
;;; 读回来（一个进程只真读一次）
;;; ---------------------------------------------------------------------------

;;; 读、列目录与「当前会话 id」的目录扫描在 WORKSPACE.LISP（CHAT-STORE-READ-FORM /
;;; CHAT-STORE-LIST-SESSION-FILES / CHAT-STORE-WORKSPACE-CURRENT-ID）。

(defun chat-store-record-from-form (data path)
  "从读回来的 DATA 里取版本 2 的会话记录；不是版本 2 就 warning 并返回 NIL。"
  (let ((record (and (listp data)
                     (eql (getf data :version) 2)
                     (getf data :session))))
    (unless record
      (warn "~a 不是版本 2 的会话文件，跳过。" path))
    record))

(defun chat-store-register-record (record index source &key dirty)
  "Turn one session RECORD into a registered session, or NIL when it is bad.

INDEX/SOURCE are only for the warning.  DIRTY says the file is not where a save
would put it (old single-file layout, or a misfiled session): the next save must
write it into its workspace directory.  A version-2 file already sitting in its
own workspace directory is left alone, so start-up does not rewrite every chat.
"
  (handler-case
      (let ((session (chat-session-from-plist record)))
        ;; 扁平文件先读、随后工作区目录又扫一遍时，刚 rename 进去的那个文件会
        ;; 被第二条路径再读一次；同一 (id, 锚点) 已经登记过就跳过，别在清单里
        ;; 出现两条明明是同一条的会话。
        (if (find-if (lambda (existing)
                       (and (string= (chat-session-id existing)
                                     (chat-session-id session))
                            (equal (chat-session-key existing)
                                   (chat-session-key session))))
                     (all-chat-sessions))
            (progn
              (warn "~a 里第 ~d 条会话重复（id ~a），跳过。"
                    source index (chat-session-id session))
              nil)
            (progn
              (register-chat-session session)
              (when dirty
                (setf (gethash session *chat-store-dirty-sessions*) t))
              session)))
    (error (condition)
      (warn "~a 里第 ~d 条会话读不动，跳过（锚点 ~s）：~a"
            source index (getf record :anchor) condition)
      nil)))

(defun chat-store-load-session-files (files &key dirty)
  "读 FILES 里的版本 2 会话文件，返回（恢复条数 会话表）。会话表按文件顺序。"
  (let ((count 0)
        (sessions '()))
    (dolist (path files (values count (nreverse sessions)))
      (let* ((record (chat-store-record-from-form
                      (chat-store-read-form path) path))
             (session (and record
                           (chat-store-register-record record 0 path :dirty dirty))))
        (when session
          (incf count)
          (push session sessions))))))

(defun chat-store-relocate-session-file (session source)
  "把 SOURCE 里的会话文件挪进 SESSION 自己的工作区目录（旧的扁平布局迁移）。

同一块盘上 rename 是原子的、内容一个字节都不用重写；rename 不成就从内存再写一份再删
旧文件。两步都失败就把旧文件留着 —— 下次读到重复的一条，总比丢掉对话好。
"
  (let ((target (chat-session-pathname session)))
    (handler-case
        (progn
          (ensure-directories-exist target)
          (uiop:rename-file-overwriting-target source target)
          t)
      (error (condition)
        (warn "会话文件 ~a 挪不到 ~a：~a" source target condition)
        (when (chat-store-write-session session)
          ;; 删旧文件失败要出声：留着它下次会被当成第二条同 id 的会话读回来。
          (handler-case (delete-file source)
            (error (condition)
              (warn "旧会话文件 ~a 删不掉（新位置已经写了一份）：~a"
                    source condition)))
          t)))))

(defun chat-store-load-workspace-directories (workspaces)
  "读每个工作区目录里的会话文件，返回恢复条数。

读完一个工作区再按它的挂载记录把 `:CURRENT` 那条重新登记一次 —— 登记表最前就是「当前
会话」，于是「上次在看哪条」跨进程留得住；记录里没有（或那条已经不在了）就保持「最新的
那条是当前」（文件按创建顺序登记，最后登记的自然最新）。
"
  (let ((count 0))
    (dolist (workspace workspaces count)
      (multiple-value-bind (restored sessions)
          (chat-store-load-session-files (chat-store-list-session-files workspace))
        (incf count restored)
        (let ((current-id (chat-store-workspace-current-id workspace)))
          (when current-id
            (let ((current (find current-id sessions
                                 :key #'chat-session-id :test #'string=)))
              (when current
                (register-chat-session current)))))))))

(defun chat-store-load-flat-session-files (files)
  "读分层之前那一版 `chats/<id>.lisp`，读一条就把它挪进对应工作区目录。"
  (let ((count 0))
    (dolist (path files count)
      (let* ((record (chat-store-record-from-form
                      (chat-store-read-form path) path))
             (session (and record (chat-store-register-record record 0 path))))
        (when session
          (incf count)
          (chat-store-relocate-session-file session path))))))

(defun chat-store-load-legacy-file ()
  "读版本 1 的单文件 `chats.lisp`；恢复出来的会话标脏，下次保存按工作区写开。"
  (let ((data (chat-store-read-form (chat-store-pathname))))
    (unless (and (listp data) (eql (getf data :version) 1))
      (warn "会话文件版本不认识（~s），整份忽略：~a"
            (and (listp data) (getf data :version)) (chat-store-pathname))
      (return-from chat-store-load-legacy-file nil))
    (let ((count 0))
      (loop for record in (getf data :sessions)
            for index from 0
            do (when (chat-store-register-record
                      record index (chat-store-pathname) :dirty t)
                 (incf count)))
      count)))

(defun chat-store-load (&key force)
  "Restore sessions from disk, answering how many were registered.

**Idempotent**: one real read per process (`*CHAT-STORE-LOADED-P*`); FORCE rereads.
Preference order:

  1. `chats/<workspace>/*.lisp` — one version-2 file per session, one directory per
     workspace (the current layout); each workspace's `workspace.sexp` names the
     session to restore as current;
  2. `chats/<id>.lisp` — the flat per-session layout used before workspaces existed:
     each file is read and then moved into its own workspace directory;
  3. `chats.lisp` version 1 (the oldest single file) — restored sessions are marked
     dirty, so the next save writes them as per-workspace files.

Missing/unreadable/unknown versions are treated as \"no sessions\": start-up should
not fail because one file is bad.
"
  (when (or force (not *chat-store-loaded-p*))
    (setf *chat-store-loaded-p* t)
    (let* ((*chat-store-loading-p* t)
           (directory (chat-store-directory))
           (workspaces (chat-store-list-workspace-directories directory))
           (flat-files (chat-store-list-session-files directory)))
      (cond
        ((or workspaces flat-files)
         ;; 扁平文件先读：它们比分层之后写下的老，先登记才让「最新那条是当前」排得对。
         (let ((count (+ (if flat-files
                             (chat-store-load-flat-session-files flat-files)
                             0)
                         (if workspaces
                             (chat-store-load-workspace-directories workspaces)
                             0))))
           ;; 新布局存在但一条都没恢复（空/坏文件）时，别把旧单文件里的有效会话
           ;; 一起丢掉；只有真的恢复出会话才不降级。
           (if (plusp count)
               count
               (if (probe-file (chat-store-pathname))
                   (chat-store-load-legacy-file)
                   0))))
        ((probe-file (chat-store-pathname))
         (chat-store-load-legacy-file))
        (t nil)))))
