;;; 审计 16：回合的思考过程能不能**边跑边交出来**（CHAT-BACKEND-SEND 的 :ON-MESSAGE）。
;;;
;;; 面板以前要等整个回合跑完才看得到东西（RUN-TURN 是同步的）。这一圈验的是那条新路：
;;;
;;;   1. 中立层：后端给了 ON-MESSAGE 就把消息当场交出去、**只返回没交出去的那些**，
;;;      CHAT-FINISH-TURN 两边都不重复记（交出去的 + 返回的 = 面板上恰好每条一次）；
;;;   2. 老路没坏：没给 ON-MESSAGE 时照旧一次性返回；后端忽略 ON-MESSAGE（假后端那样）
;;;      也照旧由返回值记上，不会丢；
;;;   3. DSH 那侧的行投影：`EMIT-TURN-ROWS` 只交第 N 条之后的、并把计数推上去。
;;;
;;;   sbcl --non-interactive --load check-chat-stream.lisp
(cl:in-package #:cl-user)
;; 脚本按设计跑在 CL-USER（包内昵称在这里不存在，符号一律写真名）

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.chat" :silent t)
  (ql:quickload "eikonal.chat.harness" :silent t))

(defparameter *checks* 0)
(defparameter *failures* 0)

(defun check (label ok &optional detail)
  (incf *checks*)
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok label detail)
  (unless ok (incf *failures*)))

;;; ---------------------------------------------------------------------------
;;; 1. 一个会边跑边交的后端
;;; ---------------------------------------------------------------------------

(defclass streaming-backend (eikonal.chat:chat-backend)
  ((streamed :initarg :streamed :initform '() :accessor streaming-backend-streamed)
   (tail :initarg :tail :initform '() :accessor streaming-backend-tail)
   (ignore-callback-p :initarg :ignore-callback-p :initform nil
                      :accessor streaming-backend-ignore-callback-p)))

(defmethod eikonal.chat:chat-backend-name ((backend streaming-backend))
  "streaming-test")

(defmethod eikonal.chat:chat-backend-send ((backend streaming-backend) session prompt
                                           &key on-message)
  (declare (ignore session prompt))
  (let ((messages (mapcar (lambda (text)
                            (eikonal.chat:make-chat-message :assistant text :kind :reasoning))
                          (streaming-backend-streamed backend))))
    (cond
      ;; 忽略 ON-MESSAGE 的后端（假后端就长这样）：全走返回值。
      ((or (null on-message) (streaming-backend-ignore-callback-p backend))
       (append messages (streaming-backend-tail backend)))
      (t
       (dolist (message messages) (funcall on-message message))
       ;; 交出去的不能再返回，只剩「收尾多出来的」那几条。
       (streaming-backend-tail backend)))))

(defun run-one-turn (backend &key on-message)
  "跑一整趟（CHAT-SEND 会开回合、记下用户那条，再把后端交出来的都收尾）。"
  (let ((session (eikonal.chat:make-chat-session :backend backend)))
    (let ((replies (eikonal.chat:chat-send session "问题" :on-message on-message)))
      (values replies (eikonal.chat:chat-session-messages session)
              (eikonal.chat:chat-session-state session)))))

;;; ---------------------------------------------------------------------------
;;; 2. 中立层：边跑边交 / 不重复 / 老路没坏
;;; ---------------------------------------------------------------------------

(let ((backend (make-instance 'streaming-backend
                              :streamed '("想一" "想二" "想三")
                              :tail (list (eikonal.chat:make-chat-message :assistant "收尾"))))
      (seen '()))
  (multiple-value-bind (replies messages state)
      (run-one-turn backend :on-message (lambda (message) (push message seen)))
    (check "边跑边交：三条都当场交出来了"
           (= (length seen) 3) (format nil "~a 条" (length seen)))
    (check "边跑边交：返回的只有收尾多出来的那一条"
           (and (= (length replies) 1)
                (string= (eikonal.chat:chat-message-text (first replies)) "收尾"))
           (format nil "~s" (mapcar #'eikonal.chat:chat-message-text replies)))
    (check "边跑边交：面板上恰好四条（用户那条 + 三条 + 收尾），一条都没重复"
           (and (= (length messages) 5)
                (equal (mapcar #'eikonal.chat:chat-message-text messages)
                       '("问题" "想一" "想二" "想三" "收尾")))
           (format nil "~s" (mapcar #'eikonal.chat:chat-message-text messages)))
    (check "边跑边交：回合结束状态回 :IDLE" (eq state :idle))))

(let ((backend (make-instance 'streaming-backend :streamed '("甲" "乙")))
      (seen '()))
  (multiple-value-bind (replies messages state)
      (run-one-turn backend :on-message (lambda (message) (push message seen)))
    (declare (ignore state))
    (check "没有收尾时：返回是空的、面板上两条思考一条不少"
           (and (null replies)
                (equal (mapcar #'eikonal.chat:chat-message-text messages) '("问题" "甲" "乙")))
           (format nil "replies=~s messages=~s" replies
                   (mapcar #'eikonal.chat:chat-message-text messages)))))

(let ((backend (make-instance 'streaming-backend :streamed '("甲" "乙"))))
  (multiple-value-bind (replies messages state)
      (run-one-turn backend)
    (declare (ignore state))
    (check "不给 ON-MESSAGE：照旧一次性返回，老路没坏"
           (and (= (length replies) 2)
                (equal (mapcar #'eikonal.chat:chat-message-text messages) '("问题" "甲" "乙")))
           (format nil "~s" (mapcar #'eikonal.chat:chat-message-text messages)))))

(let ((backend (make-instance 'streaming-backend
                              :streamed '("甲" "乙") :ignore-callback-p t))
      (seen '()))
  (multiple-value-bind (replies messages state)
      (run-one-turn backend :on-message (lambda (message) (push message seen)))
    (declare (ignore state))
    (check "后端忽略 ON-MESSAGE：消息从返回值记上，不会丢"
           (and (null seen)
                (equal (mapcar #'eikonal.chat:chat-message-text messages) '("问题" "甲" "乙")))
           (format nil "seen=~a messages=~s" (length seen)
                   (mapcar #'eikonal.chat:chat-message-text messages)))))

;;; ---------------------------------------------------------------------------
;;; 3. DSH 那侧：行投影只交新的那些
;;; ---------------------------------------------------------------------------

(let* ((rows (list (list :kind :reasoning :text "想一")
                   (list :kind :tool-call :name "bash" :arguments "ls")
                   (list :kind :tool-result :text "文件" :is-error nil)))
       (session (eikonal.chat:make-chat-session))
       (seen '())
       (last-tool-name nil)
       (emitted nil))
  (multiple-value-bind (count messages tool-name)
      (eikonal.chat.harness::emit-turn-rows
       rows 0 session (lambda (message) (push message seen)) nil)
    (declare (ignore messages))
    (setf emitted count last-tool-name tool-name))
  (check "行投影：第一次全交出来" (= emitted 3) (format nil "emitted=~a" emitted))
  (check "行投影：工具名跨拍保留（结果行在下一拍也有名字）"
         (string= "bash" last-tool-name)
         (format nil "~s" last-tool-name))
  (check "行投影：结果行借到上一条工具调用的名字"
         (string= "bash"
                  (eikonal.chat:chat-message-tool-name
                   (find :tool-result seen :key #'eikonal.chat:chat-message-kind)))
         (format nil "~s"
                 (mapcar #'eikonal.chat:chat-message-tool-name (reverse seen))))
  (check "行投影：交出来的翻成了聊天消息（思考 / 工具调用 / 工具结果）"
         (equal (mapcar #'eikonal.chat:chat-message-kind (reverse seen))
                '(:reasoning :tool-call :tool-result))
         (format nil "~s" (mapcar #'eikonal.chat:chat-message-kind (reverse seen))))
  (check "行投影：没有实时思考可清时也不炸（会话的槽本来是空的）"
         (string= "" (eikonal.chat:chat-session-live-reasoning session)))
  (let ((seen2 '()))
    (eikonal.chat:chat-session-note-live-reasoning session "这一步还在生成")
    (let ((emitted2 (multiple-value-bind (count messages tool-name)
                        (eikonal.chat.harness::emit-turn-rows
                         ;; `:FINAL T` 就是 TURN-TRANSCRIPT 给「没有工具调用的那步」打的记号。
                         (append rows (list (list :kind :text :final t :text "答案")))
                         emitted session
                         (lambda (message) (push message seen2))
                         last-tool-name)
                      (declare (ignore messages))
                      (setf last-tool-name tool-name)
                      count)))
      (check "行投影：第二次只交新长出来的那一条"
             (and (= emitted2 4)
                  (= (length seen2) 1)
                  (string= (eikonal.chat:chat-message-text (first seen2)) "答案"))
             (format nil "emitted=~a 新交 ~a 条" emitted2 (length seen2)))
      (check "行投影：正式回答那条带上 FINAL-P（dsh 的 :final t 翻过来）"
             (eikonal.chat:chat-message-final-p (first seen2)))
      (check "行投影：中间叙述（:final NIL）翻成非正式回答"
             (not (eikonal.chat:chat-message-final-p
                   (eikonal.chat.harness::transcript-row-message
                    (list :kind :text :final nil :text "我先看看"))))))
    (check "行投影：有行交出去就把实时思考槽清掉（那一步已经落成正式消息）"
           (string= "" (eikonal.chat:chat-session-live-reasoning session))
           (format nil "~s" (eikonal.chat:chat-session-live-reasoning session)))))

(format t "~&@@@ 通过 ~a，失败数 = ~a~%@@@ DONE~%"
        (- *checks* *failures*) *failures*)
(finish-output)
;; 有失败就非零退出：CHECK-ALL 只看退出码。
(uiop:quit (if (zerop *failures*) 0 1))
