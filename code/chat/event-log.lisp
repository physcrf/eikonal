;;; 会话的追加事件日志（Cut 4 的第一片）。
;;;
;;; 目标形状（见 documentation/refoundation-roadmap.md §3.6）：
;;;
;;;   事件日志（user / assistant / tool-call / approval / document-edit）
;;;           ↓ 投影
;;;   conversation document（message/block 节点）
;;;           ↓
;;;   chat pane
;;;
;;; 这一片只把**消息**这一种事件搬进日志：`CHAT-APPEND` 先追加一条 `:message`
;;; 事件，再让消息链作为它的投影继续存在。消息链仍是界面读的那份，但它是
;;; `CHAT-LOG-PROJECT` 的结果，不是第二份真相 —— 整链被替换（落盘恢复、探针清空）
;;; 时由 `(SETF %CHAT-MESSAGE-LIST)` 的 :AFTER 方法从新链重建日志。
;;;
;;; 还没搬的：流式 reasoning/text 分片、工具调用、审批、document-edit。它们仍走
;;; 现有的槽/消息路径，等下一片；到时 `CHAT-LOG-PROJECT` 负责把相邻分片合并成
;;; 一条助手消息。
(cl:in-package #:eikonal.chat)

(defstruct (chat-event (:constructor %make-chat-event (seq type payload)))
  "日志里的一条事件。

TYPE 是关键字（当前只有 `:MESSAGE`；未知类型允许存在，投影时忽略 —— 这是前向兼容
的口子）。PAYLOAD 对 `:MESSAGE` 是 `CHAT-MESSAGE`。SEQ 从 1 开始、连续、只增。"
  (seq 0 :type fixnum :read-only t)
  (type :message :type keyword :read-only t)
  (payload nil :read-only t))

(defstruct (chat-event-log (:constructor %make-chat-event-log))
  "一条会话的追加日志：可调向量 + 下一个序号。只在会话的写锁里改。"
  (vector (make-array 16 :adjustable t :fill-pointer 0))
  (next-seq 1 :type fixnum))

(defun make-chat-event-log ()
  (%make-chat-event-log))

(defun chat-log-append (log type payload)
  "追加一条事件，返回它。序号连续（1, 2, 3 …），不做去重。"
  (let ((event (%make-chat-event (chat-event-log-next-seq log) type payload)))
    (vector-push-extend event (chat-event-log-vector log))
    (incf (chat-event-log-next-seq log))
    event))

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
    (dolist (message messages)
      (chat-log-append log :message message))
    log))
