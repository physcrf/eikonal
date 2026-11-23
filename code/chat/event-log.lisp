;;; 会话的追加事件日志（Cut 4 的第一片）。
;;;
;;; 目标形状（见 documentation/archive/2026-11-refoundation-roadmap.md §3.6）：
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

(defstruct (chat-event-log (:constructor %make-chat-event-log))
  "一条会话的追加日志：可调向量 + 下一个序号 + 实时正文的投影。

`LIVE-REASONING` / `LIVE-ANSWER` 是**投影缓存**，不是第二份真相：它们由
`:reasoning-delta` / `:answer-delta` 与 `:…-end` 事件增量维护，`CHAT-LOG-RESET-FROM-MESSAGES`
会一并清空。读实时正文因此不用重放整条日志。"
  (vector (make-array 16 :adjustable t :fill-pointer 0))
  (next-seq 1 :type fixnum)
  (live-reasoning "" :type string)
  (live-answer "" :type string))

(defun %chat-live-concat (current delta)
  "把 DELTA 接到 CURRENT 后面；只有空白的分片不接（保留 2026-11-03 的修法）。"
  (if (and (stringp delta) (plusp (length delta))
           (find-if-not (lambda (character)
                          (member character '(#\Space #\Tab #\Newline #\Return)))
                        delta))
      (string-left-trim '(#\Newline #\Return)
                        (concatenate 'string current delta))
      current))

(defun make-chat-event-log ()
  (%make-chat-event-log))

(defun chat-log-append (log type payload)
  "追加一条事件，返回它。序号连续（1, 2, 3 …），不做去重。"
  (let ((event (%make-chat-event (chat-event-log-next-seq log) type payload)))
    (vector-push-extend event (chat-event-log-vector log))
    (incf (chat-event-log-next-seq log))
    (case type
      (:reasoning-delta
       (setf (chat-event-log-live-reasoning log)
             (%chat-live-concat (chat-event-log-live-reasoning log) payload)))
      (:answer-delta
       (setf (chat-event-log-live-answer log)
             (%chat-live-concat (chat-event-log-live-answer log) payload)))
      (:reasoning-end (setf (chat-event-log-live-reasoning log) ""))
      (:answer-end (setf (chat-event-log-live-answer log) "")))
    event))

(defun chat-log-live-reasoning (log)
  "LOG 投影出来的实时思考正文；没有就是空串。"
  (chat-event-log-live-reasoning log))

(defun chat-log-live-answer (log)
  "LOG 投影出来的实时回答正文；没有就是空串。"
  (chat-event-log-live-answer log))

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
    (setf (chat-event-log-live-reasoning log) "")
    (setf (chat-event-log-live-answer log) "")
    (dolist (message messages)
      (chat-log-append log :message message))
    log))
