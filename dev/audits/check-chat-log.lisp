;;; 审计：会话的追加事件日志与投影（Cut 4 第一片）。
;;;
;;; 回答：
;;;   1. 空会话的日志是 0 条；
;;;   2. CHAT-APPEND 追加一条 `:MESSAGE` 事件，序号从 1 连续增长；
;;;   3. 消息链 = `CHAT-LOG-PROJECT` 的结果（同序、同对象）——不是第二份真相；
;;;   4. 未知事件类型可以直接追加，投影跳过它（前向兼容）；
;;;   5. 落盘 plist 往返后，日志从恢复出来的消息链重建，序号仍从 1 连续。
;;;
;;;   sbcl --non-interactive --load check-chat-log.lisp
(cl:in-package #:cl-user)

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(load (merge-pathnames "audit-support.lisp" *load-truename*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.chat" :silent t))

(defun make-audit-session ()
  (eikonal.chat:make-chat-session :id "audit-chat-log"))

(defun session-log (session)
  (eikonal.chat::chat-session-event-log session))

(defun texts (messages)
  (mapcar #'eikonal.chat:chat-message-text messages))

(let* ((session (make-audit-session))
       (empty (session-log session)))
  (check "空会话的日志是 0 条"
         (zerop (eikonal.chat::chat-log-length empty)))
  (eikonal.chat:chat-append-message session :user "第一问")
  (eikonal.chat:chat-append-message session :assistant "第一答")
  (eikonal.chat:chat-append-message session :user "第二问")
  (let* ((events (eikonal.chat::chat-log-events (session-log session)))
         (seqs (mapcar #'eikonal.chat::chat-event-seq events))
         (types (mapcar #'eikonal.chat::chat-event-type events))
         (messages (eikonal.chat:chat-session-messages session))
         (projected (eikonal.chat::chat-log-project (session-log session))))
    (check "追加 3 条消息后日志有 3 条事件"
           (= 3 (length events)))
    (check "事件序号从 1 连续增长"
           (equal seqs '(1 2 3)))
    (check "消息事件的类型都是 :MESSAGE"
           (every (lambda (type) (eq type :message)) types))
    (check "消息链条数 = 日志事件数（第一条没有被记两次）"
           (= (length messages) (length events)))
    (check "消息链 = 日志投影（同序、同对象）"
           (and (= (length messages) (length projected))
                (every #'eq messages projected)))
    (check "投影文本与写入顺序一致"
           (equal (texts projected) '("第一问" "第一答" "第二问")))

    ;; 前向兼容：不认识的类型可以进日志，投影直接跳过。
    (eikonal.chat::chat-log-append (session-log session) :tool-call
                                   '(:name "read_file" :status :ok))
    (check "未知事件类型不破坏投影"
           (equal (texts (eikonal.chat::chat-log-project (session-log session)))
                  (texts messages)))
    (check "未知事件仍占一个序号"
           (= 4 (eikonal.chat::chat-log-length (session-log session))))
    (check "未知事件之后的下一个序号是 5"
           (= 5 (eikonal.chat::chat-event-seq
                 (eikonal.chat::chat-log-append (session-log session) :approval :ok))))))

;;; 流式分片：delta 进日志，实时正文是投影缓存（Cut 4 第二片）。
(let ((session (make-audit-session)))
  (eikonal.chat:chat-session-note-live-reasoning session "先想")
  (eikonal.chat:chat-session-note-live-reasoning session "一下")
  (check "思考分片累加成实时正文"
         (string= "先想一下" (eikonal.chat:chat-session-live-reasoning session)))
  (check "思考分片各记一条事件"
         (= 2 (eikonal.chat::chat-log-length (session-log session))))
  (eikonal.chat:chat-session-clear-live-reasoning session)
  (check "清空后实时思考为空"
         (string= "" (eikonal.chat:chat-session-live-reasoning session)))
  (check "清空事件也进日志"
         (= 3 (eikonal.chat::chat-log-length (session-log session))))
  (eikonal.chat:chat-session-note-live-answer session "答")
  (eikonal.chat:chat-session-note-live-answer session "案")
  (check "回答分片累加成实时正文"
         (string= "答案" (eikonal.chat:chat-session-live-answer session)))
  (eikonal.chat:chat-session-note-live-answer session (coerce (list #\Space #\Newline #\Tab) 'string))
  (check "只有空白的分片不接"
         (string= "答案" (eikonal.chat:chat-session-live-answer session)))
  (check "空白分片不产生事件"
         (= 5 (eikonal.chat::chat-log-length (session-log session))))
  (check "消息链不受 delta 事件影响"
         (null (eikonal.chat:chat-session-messages session))))

;;; 落盘往返：`CHAT-SESSION-PLIST` → `CHAT-SESSION-FROM-PLIST`。
(let* ((original (make-audit-session))
       (_ (progn (eikonal.chat:chat-append-message original :user "问题")
                 (eikonal.chat:chat-append-message original :assistant "回答")
                 (eikonal.chat:chat-append-message original :system "系统提示")))
       (plist (eikonal.chat::chat-session-plist original))
       (restored (eikonal.chat::chat-session-from-plist plist)))
  (declare (ignore _))
  (let ((messages (eikonal.chat:chat-session-messages restored))
        (events (eikonal.chat::chat-log-events (session-log restored))))
    (check "往返后消息条数不变"
           (= 3 (length messages)))
    (check "往返后日志按恢复的消息链重建（序号 1..3）"
           (equal (mapcar #'eikonal.chat::chat-event-seq events) '(1 2 3)))
    (check "往返后投影文本不变"
           (equal (texts (eikonal.chat::chat-log-project (session-log restored)))
                  '("问题" "回答" "系统提示")))))

;;; 并发：8 个线程各追加 50 条。写锁必须同时守住消息链与事件日志。
(let ((session (make-audit-session))
      (threads '())
      (old-hold eikonal.chat::*chat-store-hold-saves*))
  (setf eikonal.chat::*chat-store-hold-saves* t)
  (unwind-protect
       (progn
         (dotimes (i 8)
           (let ((id i))
             (push (bt:make-thread
                    (lambda ()
                      (dotimes (j 50)
                        (eikonal.chat:chat-append-message
                         session :user (format nil "~d-~d" id j))))
                    :name (format nil "audit-append-~d" id))
                   threads)))
         (mapc #'bt:join-thread threads))
    (setf eikonal.chat::*chat-store-hold-saves* old-hold))
  (let* ((messages (eikonal.chat:chat-session-messages session))
         (events (eikonal.chat::chat-log-events (session-log session)))
         (seqs (mapcar #'eikonal.chat::chat-event-seq events))
         (projected (eikonal.chat::chat-log-project (session-log session))))
    (check "8 线程 × 50 条：消息一条不丢"
           (= 400 (length messages))
           (format nil "~d" (length messages)))
    (check "8 线程 × 50 条：日志 400 条、序号 1..400 连续"
           (equal seqs (loop for i from 1 to 400 collect i))
           (format nil "~d 条" (length seqs)))
    (check "并发后投影与消息链一致"
           (equal (texts projected) (texts messages)))))

(unless (report-audit :label "聊天事件日志检查")
  (sb-ext:exit :code 1))
(format t "~&@@@ CHAT-LOG-OK~%")
(finish-output)
