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
;;; **坚果云同步目录**（`~/.eikonal.d` → `~/Nutstore/.eikonal.d`）：chats.lisp 会被同步到
;;; 云端，而它是频繁整体重写的 —— 这也是「原子替换」在这里尤其要紧的原因（同步客户端
;;; 不该看到半截文件）。
;;;
;;; 写出去的是 `:state` 原样（跑着的回合就以 `:running` 落盘）—— 恢复时据此判「上次被打
;;; 断了」。什么时候存见 `CHAT-STORE-NOTE-CHANGE` 与 CHAT.LISP 里的几处调用。
(cl:in-package #:eikonal.chat)

;;; ---------------------------------------------------------------------------
;;; 状态目录与文件名
;;; ---------------------------------------------------------------------------

(defparameter +chat-store-file-name+ "chats.lisp"
  "状态目录里那个文件的文件名。")

(defparameter +chat-store-directory-name+ ".eikonal.d"
  "没有 EIKONAL_STATE_DIR 时用的目录名（挂在用户主目录下）。

它与 GUI 的 +INIT-FILE-DIRECTORY+ 是同一个名字，但那一份在别的系统里，聊天这一层不
依赖 GUI，所以这里再写一次。")

(defun chat-state-directory ()
  "会话状态放在哪个目录：环境变量 `EIKONAL_STATE_DIR` 非空就用它，否则 `~/.eikonal.d/`。

返回值一定是带尾斜杠的目录 pathname —— 调用方直接 `merge-pathnames` 拼文件名就行。"
  (let ((env (uiop:getenv "EIKONAL_STATE_DIR")))
    (if (and env (plusp (length env)))
        (uiop:ensure-directory-pathname env)
        (merge-pathnames (make-pathname :directory (list :relative +chat-store-directory-name+))
                         (user-homedir-pathname)))))

(defun chat-store-pathname ()
  "会话落盘文件：状态目录下的 chats.lisp。"
  (merge-pathnames +chat-store-file-name+ (chat-state-directory)))

;;; ---------------------------------------------------------------------------
;;; 会话 ↔ Lisp 可读数据
;;; ---------------------------------------------------------------------------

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
  "把一条会话化成要写出去的形式：锚点、后端名、后端身份、状态、上一回合的秒数与用量、全部消息。"
  (list :anchor (let ((anchor (chat-session-anchor session)))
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
        :messages (mapcar #'chat-message-plist (chat-session-messages session))))

(defun chat-session-from-plist (plist)
  "把读回来的一条会话化回会话对象（**不登记**，登记由 CHAT-STORE-LOAD 做）。

后端按记录里的名字找回；那个后端这一趟没加载（比如上次用 dsh、这次没接）就退回默认
后端，聊天框不至于指着一个空的。`:state` 是 `:running` 的按「上次被打断」处理：状态回
`:idle`，并补一条说明消息 —— 否则面板会永远停在「思考中」。

**不恢复 `%last-context`**：新进程里模型侧的上下文是空的，下一次该重新把当前页面附上；
把这个记号带过来会让 CHAT-ATTACH-CONTEXT 以为「这段正文已经附过了」，反而不再传。"
  (let* ((anchor (getf plist :anchor))
         (name (getf plist :backend))
         (session (make-chat-session
                   :anchor (and anchor (uiop:ensure-directory-pathname anchor))
                   :backend (or (and name (find-chat-backend name))
                                (default-chat-backend)))))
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
    session))

;;; ---------------------------------------------------------------------------
;;; 写出去（原子替换 + 一把锁 + 节流）
;;; ---------------------------------------------------------------------------

(defvar *chat-store-lock* (bt:make-lock "eikonal chat store")
  "保护落盘的那把锁：流式回合里轮询线程会频繁触发保存，别让两次写撞在一起。")

(defvar *chat-store-last-save* nil
  "上一次真写成的时间（GET-INTERNAL-REAL-TIME 的读数），还没存过是 NIL。")

(defparameter +chat-store-throttle-seconds+ 0.5
  "两次全量重写之间至少隔这么多秒。一条消息一次全量重写太浪费，期间只标脏。")

(defvar *chat-store-dirty-p* nil
  "从上一次真写之后又有过改动。收尾、退出前会强制再写一次，脏标记不会永远丢着。")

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

(defun chat-store-write (sessions path)
  "把 SESSIONS 原子地写到 PATH：先写同目录的临时文件，再一次 rename 覆盖。"
  (let ((temporary (merge-pathnames
                    (format nil ".chats-~d-~d.tmp" (get-universal-time)
                            (random 1000000))
                    (uiop:pathname-directory-pathname path))))
    (ensure-directories-exist path)
    (handler-case
        (progn
          (with-open-file (out temporary :direction :output :if-exists :supersede
                                          :if-does-not-exist :create
                                          :external-format :utf-8)
            (let ((*print-pretty* t)
                  (*print-right-margin* 100)
                  (*print-circle* nil)
                  ;; **截断类设置绝不能写进落盘文件**：宿主的 config.lisp / 某个 REPL 里
                  ;; 若设过 *PRINT-LENGTH* 或 *PRINT-LEVEL*，PRIN1 会把会话或消息那两个
                  ;; 列表截成 `...` —— 读回来是个合法符号，getf 拆不动、又被容错吞掉，表现
                  ;; 就是**静默丢消息**，而且文件看着还挺正常。
                  (*print-length* nil)
                  (*print-level* nil))
              (prin1 (list :version 1
                           :sessions (mapcar #'chat-store-truncate-session-plist sessions))
                     out)
              (terpri out)))
          (uiop:rename-file-overwriting-target temporary path)
          t)
      (error (condition)
        ;; 失败时别把临时文件留在状态目录里（会被坚果云同步上去）。
        (ignore-errors (delete-file temporary))
        (warn "会话落盘失败（聊天照常）：~a" condition)
        nil))))

(defun chat-store-save ()
  "把 `(ALL-CHAT-SESSIONS)` 全写出去，返回写没写。

**没有任何已登记会话时什么都不做**：这是故意的，一次空保存会把用户已有的 chats.lisp
覆盖成一个空文件。出错不冒泡（见 CHAT-STORE-WRITE），落盘失败不该影响聊天。"
  (when (and (not *chat-store-loading-p*) (all-chat-sessions))
    (bt:with-lock-held (*chat-store-lock*)
      (let ((written (chat-store-write (mapcar #'chat-session-plist (all-chat-sessions))
                                       (chat-store-pathname))))
        (when written
          (setf *chat-store-last-save* (get-internal-real-time)
                *chat-store-dirty-p* nil))
        written))))

(defun chat-store-note-change ()
  "会话变了一下（追加了消息等）：标脏，必要时立刻全量重写。

距上次写不足 `+CHAT-STORE-THROTTLE-SECONDS+` 就只标脏 —— 回合里每产出一条消息都全量
重写一次太浪费（长对话尤其明显）。脏标记由 CHAT-BEGIN-TURN / CHAT-FINISH-TURN /
SHUTDOWN-CHAT 那几处兜底写掉。

`*CHAT-STORE-HOLD-SAVES*` 为真时**连节流那次也不写**：调用方马上会自己存（见那个变量的
注释）。脏标记照旧标上，不会丢。"
  (unless *chat-store-loading-p*
    (setf *chat-store-dirty-p* t)
    (when (and (not *chat-store-hold-saves*)
               (or (null *chat-store-last-save*)
                   (>= (chat-seconds-since *chat-store-last-save*)
                       +chat-store-throttle-seconds+)))
      (chat-store-save))))

;;; ---------------------------------------------------------------------------
;;; 读回来（一个进程只真读一次）
;;; ---------------------------------------------------------------------------

(defun chat-store-load (&key force)
  "把会话文件读回来，按记录重建会话并登记，返回恢复的会话条数。

**幂等**：一个进程只真读一次（`*chat-store-loaded-p*`）；第二次调用什么都不做，返回
NIL —— 否则会把用户在这期间接着聊的那几条换成盘上的旧版本。FORCE 给 T 时重读一遍。

文件不存在、读不动、版本不认识，都当作「没有」：启动时不该因为一个坏文件弹错误，用户
还能从空白状态接着用。"
  (when (or force (not *chat-store-loaded-p*))
    (setf *chat-store-loaded-p* t)
    (let ((path (chat-store-pathname)))
      (when (probe-file path)
        (handler-case
            (let ((*chat-store-loading-p* t)
                  (*read-eval* nil))
              (with-open-file (in path :direction :input :external-format :utf-8)
                (let* ((data (read in nil nil))
                       (sessions (and (listp data) (getf data :sessions))))
                  (unless (eql (getf data :version) 1)
                    (warn "会话文件版本不认识（~s），整份忽略：~a" (getf data :version) path)
                    (return-from chat-store-load nil))
                  (let ((count 0))
                    (loop for record in sessions
                          for index from 0
                          do (handler-case
                                 (let ((session (chat-session-from-plist record)))
                                   ;; 同一个锚点可以有多条（开过新对话）：**全部**登记，
                                   ;; 不去重也不覆盖。REGISTER-CHAT-SESSION 把后登记的顶到
                                   ;; 最前，而文件按「最早的在前」写（见 ALL-CHAT-SESSIONS），
                                   ;; 所以最后恢复出来的那条正是这个锚点的当前会话。
                                   (register-chat-session session)
                                   (incf count))
                               (error (condition)
                                 ;; 单条坏掉不该连累别的会话：跳过它，后面的照常恢复 —— 但
                                 ;; **必须出声**。以前这里是 IGNORE-ERRORS，坏记录被静默跳过
                                 ;; （文件里明明有、恢复出来却没有），从外面完全看不出来。
                                 ;; 警告里带序号与锚点，好让人回去看是哪一条坏了。
                                 (warn "会话文件里第 ~d 条读不动，跳过这一条（锚点 ~s）：~a"
                                       index (getf record :anchor) condition))))
                    count))))
          (error (condition)
            (warn "读会话文件失败（当没有就是了）：~a" condition)
            nil))))))
