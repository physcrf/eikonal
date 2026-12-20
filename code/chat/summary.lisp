;;; 折叠行上那句**总结语句**：由登记的提供方现生成、按消息缓存、后台串行跑。
;;;
;;; 折叠框那一行原来写的是「工具结果：12 行 / 3456 字」这种规模数字（见 FOLD.LISP 的
;;; CHAT-MESSAGE-FOLD-SUMMARY）。用户要的是**一句总结**：把这一条的内容压成一句话放在那
;;; 一行上。那句话不是本机规则能算出来的，得由外面（一个模型）现生成 —— 所以这一层只留
;;; 一条**提供方登记**的口子，谁登记谁来算。
;;;
;;; **默认没有提供方**（2026-10-13 起：原来登记的那个本地模型提供方，见
;;; code/chat/qwen/，按用户要求整套删掉了）。没提供方时 CHAT-MESSAGE-SUMMARY 直接给 NIL，
;;; 折叠行画的是本机预览（正文第一句，见 CHAT-SUMMARY-PREVIEW），功能照常可用。
;;;
;;; 为什么这一层是**语言中立**的：模型调用（HTTP、Ollama、提示词）不是聊天模型的语义，
;;; 不该写进这里。这一层只定义：**谁**负责生成（提供方登记表，见
;;; CHAT-REGISTER-SUMMARY-PROVIDER）、生成好的怎么**记**（按消息 EQ 缓存）、生成请求怎么
;;; **排队**（一条后台线程串行跑，不与界面线程抢 GPU）、以及生成好之后**通知谁**（界面
;;; 登记的回调，见 CHAT-REGISTER-SUMMARY-UPDATED-HOOK）。提供方由宿主（界面那一侧）
;;; 决定并登记；本仓库默认不装任何提供方（见文件头）。
;;;
;;; 三件事定下了这里的样子：
;;;
;;;   1. **绝不阻塞画面**：一次生成要几百毫秒（模型热着时约 0.5 秒，冷启动十秒级）。
;;;      CHAT-MESSAGE-SUMMARY 只查缓存，没有就把请求丢进队列、**立刻返回 NIL**；界面那侧
;;;      拿 NIL 时先画本机预览（CHAT-SUMMARY-PREVIEW，正文第一句），生成好之后回调
;;;      再重画一次换成模型那句。
;;;   2. **一条后台线程串行跑**：模型在 GPU 上，几十条请求并发打过去只会互相排队、还把
;;;      显存挤爆。队列先进先出，一条一条来；同样的消息已经在队列里就不再排第二次
;;;      （*CHAT-SUMMARY-PENDING*）。
;;;   3. **失败要能恢复，但不能死循环**：提供方返回 NIL（模型没起来、curl 不在、网络
;;;      出错）时不缓存空串，只记一个失败时刻；同一消息 +CHAT-SUMMARY-RETRY-SECONDS+
;;;      秒内不再重排 —— 每次重画都排一遍会把 GPU 打满。
;;;
;;; 缓存键是**消息对象本身**（EQ，与展开状态那两张表同一套口径）：会话里追加消息、面板
;;; 整段重画都不会让某条的总结跑到别条身上。它是**内存里的**，不进会话落盘（重启后重新
;;; 生成；真正会被画的只有「单独一条过程行」与「展开后的成员」，收尾后的总账不生成，
;;; 见 GUI 的 CHAT-FOLD-ITEM-SUMMARY）。
(cl:in-package #:eikonal.chat)

;;; ---------------------------------------------------------------------------
;;; 提供方与「生成好了」回调（界面登记）
;;; ---------------------------------------------------------------------------

(defvar *chat-summary-provider* nil
  "生成一句总结的函数，接收一条 CHAT-MESSAGE，返回一句字符串（认不出返回 NIL）。

默认 NIL = 没登记，CHAT-MESSAGE-SUMMARY 于是什么都不做（无窗审计、没装模型的机器照常
跑，折叠行画本机预览）。要接模型就由界面那一侧登记一个。")

(defvar *chat-summary-updated-hook* nil
  "某条消息的总结生成好之后调的函数，接收 (CONTEXT MESSAGE SUMMARY)。
CONTEXT 是请求时随消息一起排队的那个对象（界面传它自己的 frame，好知道该重画哪个窗口）。
默认 NIL = 不通知（无窗审计用）。")

(defun chat-register-summary-provider (provider)
  "登记生成总结的提供方（一个 (MESSAGE) -> 字符串或 NIL 的函数）；要撤掉传 NIL。

返回登记后的提供方。登记本身不启线程 —— 第一条请求到来时才启（见
CHAT-MESSAGE-SUMMARY）。"
  (setf *chat-summary-provider* provider))

(defun chat-summary-provider ()
  "当前登记的提供方；没登记就是 NIL。"
  *chat-summary-provider*)

(defun chat-register-summary-updated-hook (hook)
  "登记「某条总结生成好了」的回调（(CONTEXT MESSAGE SUMMARY) -> 任意值）；要撤掉传 NIL。"
  (setf *chat-summary-updated-hook* hook))

(defun chat-summary-updated-hook ()
  "当前登记的生成完成回调；没登记就是 NIL。"
  *chat-summary-updated-hook*)

;;; ---------------------------------------------------------------------------
;;; 本机预览：模型那句还没到时先显示什么
;;; ---------------------------------------------------------------------------
;;;
;;; 生成要等，等待期间那一行不能空着，也不能又退回「N 行 / M 字」——退回数字正是这次要
;;; 改掉的东西。取**正文第一句**（跳过开头空白与空行；句末标点算进这一句，换行也断句），
;;; 压掉行内连续空白，至少让人一眼看出这一段大概在讲什么。模型那句一到就换掉它。
;;;
;;; **不在这里按字数截断**（用户 2026-10-16 要求「折叠行的显示长度根据面板宽度来定，不用
;;; 提前省略号」）：这一层语言中立、不知道面板有多宽，提前砍一刀再补「…」会在面板还放得
;;; 下的时候就先省略了。这里给完整的第一句，放不下时由画那一行的那一层按**像素**截
;;; （见 GUI 的 CHAT-FOLD-FIT）。
;;;
;;; 用户 2026-10-15 要的就是「第一句」：先取正文第一句做本机预览，等本地摘要模型那一句
;;; 生成好再替换。eikonal 不再用 system prompt 要求模型「第一句先给总结」，所以这句只是
;;; 预览，不保证是概括。

(defparameter +chat-summary-sentence-enders+ '(#\u3002 #\uFF01 #\uFF1F #\! #\?)
  "句末标点：中文的 。！？ 与 ASCII 的 !?。

ASCII 的句点（.）不列在这里，另按一条规则处理（见 CHAT-SUMMARY-SENTENCE-END）：它后面要跟
空白或行尾才算句末，免得把 store.lisp、3.14 这类从中间切开。")

(defun chat-summary-blank-char-p (char)
  "这个字符算不算「空白」（预览里要折掉的）。"
  (member char '(#\Space #\Tab #\Newline #\Return #\Page)))

(defun chat-summary-sentence-end (text start)
  "TEXT 里从 START（第一个非空字符）起**第一句**到哪儿结束（返回 END，不含）。

句末标点算进这一句；换行也断句（第一句不跨行）。找不到句末标点就回到行尾或文末。"
  (loop for index from start below (length text)
        for char = (char text index)
        do (cond
             ((member char '(#\Newline #\Return))
              (return index))
             ((char= char #\.)
              (let ((next (and (< (1+ index) (length text)) (char text (1+ index)))))
                (when (or (null next)
                          (chat-summary-blank-char-p next)
                          (char= next #\.)
                          (member next +chat-summary-sentence-enders+))
                  (return (1+ index)))))
             ((member char +chat-summary-sentence-enders+)
              (return (1+ index))))
        finally (return (length text))))

(defun %chat-summary-preview-text (text)
  "TEXT 的本机预览（第一句、压缩行内空白）；不做缓存判断，见 CHAT-SUMMARY-PREVIEW。"
  (if (or (not (stringp text)) (zerop (length text)))
      ""
      (let* ((start (position-if-not #'chat-summary-blank-char-p text))
             (end (and start (chat-summary-sentence-end text start)))
             (sentence (if start (subseq text start (or end (length text))) ""))
             (out (make-string-output-stream))
             (pending-space nil)
             (wrote nil))
        ;; 行内连续空白折成一个空格（首尾不留）：中文里空格断不开，折了只为紧凑。
        (loop for char across sentence
              do (if (chat-summary-blank-char-p char)
                     (when wrote (setf pending-space t))
                     (progn
                       (when pending-space (write-char #\Space out))
                       (setf pending-space nil
                             wrote t)
                       (write-char char out))))
        (get-output-stream-string out))))

(defun chat-summary-preview (message)
  "这条消息的**本机预览**：正文第一句（跳过开头空白与空行、压缩行内空白）。空正文是空串。

**不按字数截断**（见上面「本机预览」一节的注释）：整句都给出来，放不下由画折叠行那一层按
像素截（见 GUI 的 CHAT-FOLD-FIT）。

模型那句总结还没生成好、或者这台机器压根没登记提供方时，折叠行先画它（见 GUI 的
CHAT-FOLD-ITEM-SUMMARY）。MSG 可以是 NIL（没有消息），给空串。

**结果缓存在消息对象上**（渲染缓存，不落盘）：长会话每次收尾整段重放，同一批消息的摘要
不必重算。正文只读，缓存不会失效。"
  (cond
    ((null message) "")
    ((chat-message-summary-cached-p message)
     (chat-message-summary-cache message))
    (t
     (let ((value (%chat-summary-preview-text (chat-message-text message))))
       (setf (chat-message-summary-cached-p message) t
             (chat-message-summary-cache message) value)
       value))))

;;; ---------------------------------------------------------------------------
;;; 缓存、队列与那条后台线程
;;; ---------------------------------------------------------------------------

(defvar *chat-summary-lock* (bt:make-lock "eikonal chat summary")
  "护缓存 / 待办 / 队列 / 失败时刻这几张表与那条队列的一把锁。")

(defvar *chat-summary-wakeup* (bt:make-condition-variable)
  "队列从空变非空时叫醒后台线程。")

(defvar *chat-summary-cache* (make-hash-table :test #'eq :weakness :key)
  "消息 → 已生成的那句总结（只在后台线程里写、界面线程读，都在锁里）。")

(defvar *chat-summary-pending* (make-hash-table :test #'eq :weakness :key)
  "消息 → 已经排在队列里 / 正在生成，别重复排。")

(defvar *chat-summary-failed-at* (make-hash-table :test #'eq :weakness :key)
  "消息 → 上一次生成失败的 universal time，用来做重试节流。")

(defparameter +chat-summary-retry-seconds+ 60
  "同一条消息生成失败后，多少秒内不再重排（见文件头第 3 条）。")

(defvar *chat-summary-queue* '()
  "待办队列，元素是 (MESSAGE . CONTEXT)，先进先出。")

(defvar *chat-summary-worker* nil
  "那条后台生成线程；第一条请求到来时起，之后一直活着等队列。")

(defvar *chat-summary-stop* nil
  "进程退出时置位，让后台生成线程退出等待循环（见 CHAT-SUMMARY-SHUTDOWN）。")

(defun chat-summary-failed-recently-p (message)
  "在锁里调：这条消息是不是刚刚失败过（还没到重试时间）。"
  (let ((at (gethash message *chat-summary-failed-at*)))
    (and at (<= (- (get-universal-time) at) +chat-summary-retry-seconds+))))

(defun chat-summary-worker-loop ()
  "后台线程的主循环：从队列取一条、调提供方、写回缓存 / 记失败，再取下一一条。

*CHAT-SUMMARY-STOP* 置位后退出等待循环；进程收尾不该被一条没有工作的线程拖住。"
  (loop until *chat-summary-stop*
        do (let ((job (bt:with-lock-held (*chat-summary-lock*)
                        (loop while (and (null *chat-summary-queue*)
                                         (not *chat-summary-stop*))
                              do (bt:condition-wait *chat-summary-wakeup*
                                                    *chat-summary-lock*))
                        (when *chat-summary-stop*
                          (return-from chat-summary-worker-loop nil))
                        (pop *chat-summary-queue*))))
             (destructuring-bind (message . context) job
               ; swallow-ok: 摘要 provider/hook/退出 join 都是可选路径；摘要缺失不影响消息
               (let ((summary (ignore-errors (funcall (chat-summary-provider) message))))
                 (if (and (stringp summary)
                          (plusp (length (string-trim '(#\Space #\Tab #\Newline #\Return) summary))))
                     (chat-summary-store message
                                         (string-trim '(#\Space #\Tab #\Newline #\Return) summary)
                                         context)
                     (chat-summary-note-failure message)))))))

(defun start-chat-summary-worker ()
  "确保那条后台线程活着（已经活着就什么都不做），返回它。"
  (bt:with-lock-held (*chat-summary-lock*)
    (setf *chat-summary-stop* nil)
    (unless (and *chat-summary-worker* (bt:thread-alive-p *chat-summary-worker*))
      (setf *chat-summary-worker*
            (bt:make-thread #'chat-summary-worker-loop
                            :name "eikonal chat summary"))))
  *chat-summary-worker*)

(defun chat-summary-shutdown ()
  "进程收尾：让后台摘要线程退出等待并 join 它；重复调用安全。"
  (bt:with-lock-held (*chat-summary-lock*)
    (setf *chat-summary-stop* t)
    (bt:condition-notify *chat-summary-wakeup*))
  (let ((worker *chat-summary-worker*))
    (when (and worker (bt:thread-alive-p worker))
      ; swallow-ok: 摘要 provider/hook/退出 join 都是可选路径；摘要缺失不影响消息
      (ignore-errors (bt:join-thread worker))))
  (setf *chat-summary-worker* nil)
  t)

(defun chat-summary-store (message summary context)
  "把生成好的 SUMMARY 记到 MESSAGE 上，并叫界面登记的回调去重画（回调在锁外调）。

界面回调出错不能影响这条消息的总结落库，所以回调包在 IGNORE-ERRORS 里。返回 SUMMARY。"
  (bt:with-lock-held (*chat-summary-lock*)
    (remhash message *chat-summary-pending*)
    (remhash message *chat-summary-failed-at*)
    (setf (gethash message *chat-summary-cache*) summary))
  (let ((hook (chat-summary-updated-hook)))
    (when hook
      ; swallow-ok: 摘要 provider/hook/退出 join 都是可选路径；摘要缺失不影响消息
      (ignore-errors (funcall hook context message summary))))
  summary)

(defun chat-summary-note-failure (message)
  "记下这条消息这次生成失败，清掉待办（见 +CHAT-SUMMARY-RETRY-SECONDS+）。"
  (bt:with-lock-held (*chat-summary-lock*)
    (remhash message *chat-summary-pending*)
    (setf (gethash message *chat-summary-failed-at*) (get-universal-time)))
  nil)

;;; ---------------------------------------------------------------------------
;;; 对外的两个读法
;;; ---------------------------------------------------------------------------

(defun chat-message-summary (message &key context)
  "这条消息的总结：已有就返回它；没有就排一次队并返回 NIL（生成好之后走回调通知）。

CONTEXT 是随这条请求一起排队的任意对象，生成好之后原样交给
CHAT-REGISTER-SUMMARY-UPDATED-HOOK（界面传 frame，好知道重画哪个窗口）。

没登记提供方、这条已经在排队 / 正在生成、或者刚刚失败过（见
+CHAT-SUMMARY-RETRY-SECONDS+）时都不排队，直接返回 NIL —— 界面那侧于是画本机预览
（CHAT-SUMMARY-PREVIEW）。"
  (when message
    (let (enqueued)
      (prog1 (bt:with-lock-held (*chat-summary-lock*)
               (or (gethash message *chat-summary-cache*)
                   (progn
                     (when (and (chat-summary-provider)
                                (not (gethash message *chat-summary-pending*))
                                (not (chat-summary-failed-recently-p message)))
                       (setf (gethash message *chat-summary-pending*) t)
                       (setf *chat-summary-queue*
                             (nconc *chat-summary-queue* (list (cons message context))))
                       (bt:condition-notify *chat-summary-wakeup*)
                       (setf enqueued t))
                     nil)))
        (when enqueued
          (start-chat-summary-worker))))))
