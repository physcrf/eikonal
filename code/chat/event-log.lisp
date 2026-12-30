;;; 会话的追加事件日志（Cut 4 的第一片）。
;;;
;;; 目标形状：
;;;
;;;   事件日志（user / assistant / tool-call / approval / document-edit）
;;;           ↓ 投影
;;;   conversation document（message/block 节点）
;;;           ↓
;;;   chat pane
;;;
;;; 现在搬进来的：**消息**与**流式分片**。
;;;
;;;   :message          `CHAT-APPEND` 的产物；消息链是 `CHAT-LOG-PROJECT` 的结果。
;;;   :reasoning-delta  思考分片；投影缓存 `LIVE-REASONING` 增量累加。
;;;   :answer-delta     回答分片；投影缓存 `LIVE-ANSWER` 增量累加。
;;;   :reasoning-end / :answer-end  清空对应的实时缓存。
;;;
;;; 消息链与实时正文都是**投影**，不是第二份真相：整链被替换（落盘恢复、探针清空）
;;; 时由 `(SETF %CHAT-MESSAGE-LIST)` 的 :AFTER 方法从新链重建日志。
;;;
;;; 还没搬的：工具调用、审批、document-edit。它们仍走现有的消息/槽路径，等下一片。
(cl:in-package #:eikonal.chat)

(defstruct (chat-event (:constructor %make-chat-event (seq type payload)))
  "日志里的一条事件。

TYPE 是关键字（`:MESSAGE` 与四种流式分片 `:REASONING-DELTA` / `:ANSWER-DELTA` /
`:REASONING-END` / `:ANSWER-END`；`CHAT-LOG-PROJECT` 只投影 `:MESSAGE`。未知类型允许
存在，投影时忽略 —— 这是前向兼容的口子）。PAYLOAD 对 `:MESSAGE` 是 `CHAT-MESSAGE`。
SEQ 从 1 开始、连续、只增。"
  (seq 0 :type fixnum :read-only t)
  (type :message :type keyword :read-only t)
  (payload nil :read-only t))

(defun %make-chat-live-chunks ()
  "实时正文的块列表。存分片引用而不是拼好的整串：追加是 O(1)，读时再按需取快照/尾巴。"
  (make-array 16 :adjustable t :fill-pointer 0))

(defstruct (chat-event-log (:constructor %make-chat-event-log))
  "一条会话的追加日志：可调向量 + 下一个序号 + 实时正文的投影。

`LIVE-REASONING-CHUNKS` / `LIVE-ANSWER-CHUNKS` 是**投影缓存**，不是第二份真相：它们由
`:reasoning-delta` / `:answer-delta` 与 `:…-end` 事件增量维护，`CHAT-LOG-RESET-FROM-MESSAGES`
会一并清空。读实时正文因此不用重放整条日志。

**分片列表而不是拼好的字符串**：旧实现每来一片就 `concatenate` 一次整串，长思考累计
分配是 O(字符数²)（20k 字分 5k 片约 200MB、10k 片约 400MB），这些垃圾会触发进程级
GC，连编辑器的按键也一起停。现在追加只 push 一个分片引用，长度 O(1)；`CHAT-SESSION-
LIVE-*-SUFFIX` 只在显示需要的最后一段上分配。"
  (vector (make-array 16 :adjustable t :fill-pointer 0))
  (next-seq 1 :type fixnum)
  (live-reasoning-chunks (%make-chat-live-chunks))
  (live-reasoning-length 0 :type fixnum)
  (live-answer-chunks (%make-chat-live-chunks))
  (live-answer-length 0 :type fixnum))

(defun %chat-live-delta (delta empty-p)
  "DELTA 里真正该进实时投影的那一段；只有空白的分片不接（保留 2026-11-03 的修法）。

投影还是空的时候把开头的换行去掉；已有内容时不 trim（旧实现是对整串
`STRING-LEFT-TRIM`，而整串一旦非空就不会以换行开头）。"
  (when (and (stringp delta) (plusp (length delta))
             (find-if-not (lambda (character)
                            (member character '(#\Space #\Tab #\Newline #\Return)))
                          delta))
    (if empty-p
        (string-left-trim '(#\Newline #\Return) delta)
        delta)))

(defun %chat-live-snapshot (chunks length)
  "把实时投影的 CHUNKS 拼成一份新的完整快照；总长必须是 LENGTH。"
  (let ((result (make-string length)))
    (loop with position = 0
          for chunk across chunks
          do (replace result chunk :start1 position)
             (incf position (length chunk)))
    result))

(defun %chat-live-suffix (chunks total limit)
  "实时投影最后 LIMIT 个字符的新字符串；TOTAL 是投影总长。"
  (let* ((take (max 0 (min total limit)))
         (result (make-string take))
         (position take))
    (when (plusp take)
      (loop for index from (1- (fill-pointer chunks)) downto 0
            while (plusp position)
            for chunk = (aref chunks index)
            for chunk-length = (length chunk)
            do (let ((n (min position chunk-length)))
                 (decf position n)
                 (replace result chunk :start1 position
                          :start2 (- chunk-length n)))))
    result))

(defun make-chat-event-log ()
  (%make-chat-event-log))

(defun chat-log-append (log type payload)
  "追加一条事件，返回它。序号连续（1, 2, 3 …），不做去重。"
  (let ((event (%make-chat-event (chat-event-log-next-seq log) type payload)))
    (vector-push-extend event (chat-event-log-vector log))
    (incf (chat-event-log-next-seq log))
    (case type
      (:reasoning-delta
       (let ((chunk (%chat-live-delta
                     payload
                     (zerop (chat-event-log-live-reasoning-length log)))))
         (when chunk
           (vector-push-extend chunk (chat-event-log-live-reasoning-chunks log))
           (incf (chat-event-log-live-reasoning-length log) (length chunk)))))
      (:answer-delta
       (let ((chunk (%chat-live-delta
                     payload
                     (zerop (chat-event-log-live-answer-length log)))))
         (when chunk
           (vector-push-extend chunk (chat-event-log-live-answer-chunks log))
           (incf (chat-event-log-live-answer-length log) (length chunk)))))
      (:reasoning-end
       (setf (fill-pointer (chat-event-log-live-reasoning-chunks log)) 0
             (chat-event-log-live-reasoning-length log) 0))
      (:answer-end
       (setf (fill-pointer (chat-event-log-live-answer-chunks log)) 0
             (chat-event-log-live-answer-length log) 0)))
    event))

(defun chat-log-live-reasoning (log)
  "LOG 投影出来的实时思考正文**完整快照**；没有就是空串。

热路径别调它：每次读都按总长分配。界面看长度用 `CHAT-LOG-LIVE-REASONING-LENGTH`，
看末尾用 `CHAT-LOG-LIVE-REASONING-SUFFIX`。"
  (%chat-live-snapshot (chat-event-log-live-reasoning-chunks log)
                       (chat-event-log-live-reasoning-length log)))

(defun chat-log-live-answer (log)
  "LOG 投影出来的实时回答正文完整快照；没有就是空串。"
  (%chat-live-snapshot (chat-event-log-live-answer-chunks log)
                       (chat-event-log-live-answer-length log)))

(defun chat-log-live-reasoning-length (log)
  "LOG 投影出来的实时思考正文总长；O(1)。"
  (chat-event-log-live-reasoning-length log))

(defun chat-log-live-reasoning-suffix (log limit)
  "LOG 投影出来的实时思考正文最后 LIMIT 个字符（新字符串）。"
  (%chat-live-suffix (chat-event-log-live-reasoning-chunks log)
                     (chat-event-log-live-reasoning-length log)
                     limit))

(defun chat-log-live-answer-length (log)
  "LOG 投影出来的实时回答正文总长；O(1)。"
  (chat-event-log-live-answer-length log))

(defun chat-log-live-answer-suffix (log limit)
  "LOG 投影出来的实时回答正文最后 LIMIT 个字符（新字符串）。"
  (%chat-live-suffix (chat-event-log-live-answer-chunks log)
                     (chat-event-log-live-answer-length log)
                     limit))

(defun chat-log-events (log)
  "LOG 里的事件，从最早到最新（副本，调用方可以随便遍历）。"
  (coerce (chat-event-log-vector log) 'list))

(defun chat-log-length (log)
  "LOG 里现在有多少条事件。O(1)。"
  (fill-pointer (chat-event-log-vector log)))

(defun chat-log-project (log)
  "把日志投影成消息列表：只取 `:MESSAGE` 事件，顺序不变。

未知事件类型直接跳过，不报错 —— 旧进程读到新事件时仍然能投影出它认识的部分。"
  (let ((vector (chat-event-log-vector log))
        (messages '()))
    (loop for index downfrom (1- (fill-pointer vector)) to 0
          for event = (aref vector index)
          when (eq :message (chat-event-type event))
            do (push (chat-event-payload event) messages))
    messages))

(defun chat-log-reset-from-messages (log messages)
  "按 MESSAGES 重建 LOG（落盘恢复、整链替换时用）；序号从 1 重新开始。"
  (let ((vector (chat-event-log-vector log)))
    (setf (fill-pointer vector) 0)
    (setf (chat-event-log-next-seq log) 1)
    (setf (fill-pointer (chat-event-log-live-reasoning-chunks log)) 0)
    (setf (chat-event-log-live-reasoning-length log) 0)
    (setf (fill-pointer (chat-event-log-live-answer-chunks log)) 0)
    (setf (chat-event-log-live-answer-length log) 0)
    (dolist (message messages)
      (chat-log-append log :message message))
    log))
