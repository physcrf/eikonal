;;; 审计 21：可选的回合停滞看门狗（code/chat/watchdog.lisp）—— 连着几秒没有新消息就写
;;; 说明、dump 跑这一回合那个线程的栈，同一段停滞只 dump 一次，回合结束线程就退出。
;;;
;;; **默认关（`*CHAT-TURN-STALL-SECONDS*` 是 NIL）**，照 dsh web：卡住的请求交给传输层的
;;; `streamIdleTimeoutMs`，卡住的工具交给工具自己的 `timeoutMs`。这一层留给调试 CLIM 的
;;; 锁/重画死锁 —— 那种卡住不在传输层眼里。这里把阈值绑到 1 秒、假后端睡 6 秒，验的是
;;; 这条路本身：它必须真的会响、栈真的打得下来、而且不能把正在跑的回合带崩。
;;;
;;; **真窗口里会不会误报**不在这儿验；默认关掉就是因为长工具上它会误报。
;;;
;;; **全程把 EIKONAL_STATE_DIR 指到临时目录**：dump 文件就写在状态目录里，不能往用户真实
;;; 的 `~/.eikonal.d/` 丢垃圾。
;;;
;;;   sbcl --non-interactive --load check-chat-stall.lisp
(cl:in-package #:cl-user)
;; 脚本按设计跑在 CL-USER（包内昵称在这里不存在，符号一律写真名）

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))

;; 状态指到临时目录（dump 文件落在这儿）。
(setf (uiop:getenv "EIKONAL_STATE_DIR") "/tmp/eikonal-chat-stall-audit/")

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.chat" :silent t))

(load (merge-pathnames "audit-support.lisp" *load-truename*))
;;; 默认是关的（照 dsh web）：只有显式设成正数才起这条看门狗。
(check "默认不启动回合看门狗（照 dsh web）"
       (null eikonal.chat:*chat-turn-stall-seconds*))

;; 阈值必须**全局**设小：回合在线程里跑，动态绑定的 let 不会跟着线程走（实测），
;; 而 `CHAT-FINISH-TURN` 是在那条线程上读这个变量的。审计是独立进程，改全局没有副作用。
(setf eikonal.chat:*chat-turn-stall-seconds* 1)

(defun reset-sessions ()
  (setf eikonal.chat::*chat-sessions* '()
        eikonal.chat::*chat-store-loaded-p* nil))

(defun clear-state-dir ()
  (ignore-errors (uiop:delete-directory-tree
                  (uiop:ensure-directory-pathname
                   (eikonal.chat:chat-state-directory)) :validate t))
  (ensure-directories-exist (eikonal.chat:chat-state-directory)))

(defun dump-files ()
  "状态目录里的 dump 文件，按名字排序。"
  (sort (directory (merge-pathnames "turn-stall-*.log"
                                    (eikonal.chat:chat-state-directory)))
        #'string< :key #'namestring))

(defun file-string (path)
  (with-open-file (in path :external-format :utf-8)
    (let ((text (make-string (file-length in))))
      (subseq text 0 (read-sequence text in)))))

(defun last-message (session)
  (car (last (eikonal.chat:chat-session-messages session))))

;;; ---------------------------------------------------------------------------
;;; 1. 什么都不做、只睡 6 秒的假后端：看门狗该响
;;; ---------------------------------------------------------------------------

(defclass sleeping-backend (eikonal.chat:chat-backend) ())

(defmethod eikonal.chat:chat-backend-name ((backend sleeping-backend))
  "stall-test")

(defmethod eikonal.chat:chat-backend-send ((backend sleeping-backend) session prompt
                                           &key on-message)
  (declare (ignore backend session prompt on-message))
  (sleep 6)
  (list (eikonal.chat:make-chat-message :assistant "慢答")))

(reset-sessions)
(clear-state-dir)
(let* ((seen '())
       (session (eikonal.chat:make-chat-session
                 :anchor #p"/tmp/eikonal-chat-stall-audit/stall/"
                 :backend (make-instance 'sleeping-backend)))
       (thread (bt:make-thread
                (lambda ()
                  (eikonal.chat:chat-send session "问"
                                          :on-message (lambda (message) (push message seen)))))))
  (bt:join-thread thread)
  (let ((stall (first seen)))
    (check "面板那侧（ON-MESSAGE）拿到一条说明消息" (not (null stall)))
    (check "说明消息是 :error / error-p（不是普通回答）"
           (and stall
                (eq (eikonal.chat:chat-message-kind stall) :error)
                (eikonal.chat:chat-message-error-p stall)))
    (check "说明文本写的是「没有新进展」（措辞是可能卡住，不是断言卡住）"
           (and stall (search "没有任何新进展" (eikonal.chat:chat-message-text stall)))
           (and stall (eikonal.chat:chat-message-text stall)))
    (check "说明文本里写了 dump 文件的路径"
           (and stall (search "turn-stall" (eikonal.chat:chat-message-text stall))))
    (check "会话里也有了这条说明，回合收尾状态回 :idle"
           (and (eq (eikonal.chat:chat-session-state session) :idle)
                (find "没有任何新进展" (eikonal.chat:chat-session-messages session)
                      :key #'eikonal.chat:chat-message-text :test #'search)))
    (check "后端那条答复照常收尾进来（看门狗没把回合带崩）"
           (let ((last (last-message session)))
             (and (eq (eikonal.chat:chat-message-kind last) :text)
                  (string= (eikonal.chat:chat-message-text last) "慢答")))))
  (let ((dumps (dump-files)))
    (check "状态目录里出现了一个 dump 文件" (= (length dumps) 1)
           (format nil "~a 个" (length dumps)))
    (check "同一段停滞只 dump 一次（睡 6 秒，阈值 1 秒，仍然只有一个文件）"
           (= (length dumps) 1)
           (format nil "~s" (mapcar #'namestring dumps)))
    (when dumps
      (let ((text (file-string (first dumps))))
        (check "dump 文件里能认出击中时的栈（含 SLEEP 之类的帧）"
               (not (null (search "SLEEP" (string-upcase text))))
               (subseq text 0 (min 200 (length text))))
        (check "dump 文件开头写了会话锚点"
               (search "stall/" text))))))

;;; ---------------------------------------------------------------------------
;;; 2. 有进度就不 dump：每 0.4 秒交一条消息的假后端
;;; ---------------------------------------------------------------------------

(defclass chatty-backend (eikonal.chat:chat-backend)
  ((count :initarg :count :initform 6 :accessor chatty-backend-count)))

(defmethod eikonal.chat:chat-backend-name ((backend chatty-backend))
  "chatty-test")

(defmethod eikonal.chat:chat-backend-send ((backend chatty-backend) session prompt
                                           &key on-message)
  (declare (ignore session prompt))
  (dotimes (index (chatty-backend-count backend))
    (sleep 0.4)
    (when on-message
      (funcall on-message
               (eikonal.chat:make-chat-message :assistant (format nil "第 ~d 步" index)
                                               :kind :reasoning))))
  '())

(reset-sessions)
(clear-state-dir)
(let* ((seen '())
       (session (eikonal.chat:make-chat-session
                 :anchor #p"/tmp/eikonal-chat-stall-audit/chatty/"
                 :backend (make-instance 'chatty-backend)))
       (thread (bt:make-thread
                (lambda ()
                  (eikonal.chat:chat-send session "问"
                                          :on-message (lambda (message) (push message seen)))))))
  (bt:join-thread thread)
  (check "一直有新消息就不报停滞（进度涨了，计时重置）"
         (null (dump-files))
         (format nil "~s" (mapcar #'namestring (dump-files))))
  (check "边跑边交的六条一条不少地到了面板那侧" (= (length seen) 6)
         (format nil "~a 条" (length seen)))
  (check "这种回合照常收尾回 :idle"
         (eq (eikonal.chat:chat-session-state session) :idle)))

;;; ---------------------------------------------------------------------------
;;; 2b. 只有流式分片、没有落成消息：分片本身也算进展，不该报停滞
;;; ---------------------------------------------------------------------------

(defclass streaming-backend (eikonal.chat:chat-backend) ())

(defmethod eikonal.chat:chat-backend-name ((backend streaming-backend))
  "streaming-test")

(defmethod eikonal.chat:chat-backend-send ((backend streaming-backend) session prompt
                                           &key on-message)
  (declare (ignore backend prompt on-message))
  ;; 6 秒里只写实时槽，一条正式消息都不交 —— 旧看门狗会误判，新看门狗应看到活动。
  (dotimes (index 15)
    (sleep 0.4)
    (eikonal.chat:chat-session-note-live-reasoning session "."))
  (list (eikonal.chat:make-chat-message :assistant "流完了")))

(reset-sessions)
(clear-state-dir)
(let* ((session (eikonal.chat:make-chat-session
                 :anchor #p"/tmp/eikonal-chat-stall-audit/streaming/"
                 :backend (make-instance 'streaming-backend)))
       (thread (bt:make-thread (lambda () (eikonal.chat:chat-send session "问")))))
  (bt:join-thread thread)
  (check "只有流式分片也算进展：不报 300 秒停滞（阈值 1 秒）"
         (null (dump-files))
         (format nil "~s" (mapcar #'namestring (dump-files))))
  (check "流式分片把活动计数推上去了"
         (plusp (eikonal.chat:chat-session-activity session)))
  (check "流式回合照常收尾回 :idle"
         (eq (eikonal.chat:chat-session-state session) :idle)))

;;; ---------------------------------------------------------------------------
;;; 3. 同步路径（没有 ON-MESSAGE）：说明只记进会话，照样 dump
;;; ---------------------------------------------------------------------------

(reset-sessions)
(clear-state-dir)
(let* ((session (eikonal.chat:make-chat-session
                 :anchor #p"/tmp/eikonal-chat-stall-audit/sync/"
                 :backend (make-instance 'sleeping-backend)))
       (thread (bt:make-thread (lambda () (eikonal.chat:chat-send session "问")))))
  (bt:join-thread thread)
  (let ((stall (find "没有任何新进展" (eikonal.chat:chat-session-messages session)
                     :key #'eikonal.chat:chat-message-text :test #'search)))
    (check "没有 ON-MESSAGE 时，说明只追加到会话里" (not (null stall)))
    (check "没有 ON-MESSAGE 时也照样 dump 了线程栈" (= (length (dump-files)) 1)
           (format nil "~a 个" (length (dump-files))))))

;;; ---------------------------------------------------------------------------
;;; 4. 界面收尾了、后端那边还开着：看门狗不退，照旧 dump 一次再自己退
;;;
;;; 反过来的情形（界面收尾、后端也真的关了）由第 1~3 节覆盖：那三节跑完不留线程，
;;; 末尾那条「所有看门狗线程都退出了」就是它们的收尾断言。
;;; ---------------------------------------------------------------------------

(defclass orphan-backend (eikonal.chat:chat-backend) ())

(defmethod eikonal.chat:chat-backend-name ((backend orphan-backend))
  "orphan-test")

;; 后端立刻返回（界面这侧收尾了），却一直回答「我那边还开着」。
(defmethod eikonal.chat:chat-backend-send ((backend orphan-backend) session prompt
                                           &key on-message)
  (declare (ignore backend session prompt on-message))
  (list (eikonal.chat:make-chat-message :assistant "答")))

(defmethod eikonal.chat:chat-backend-turn-open-p ((backend orphan-backend) session)
  (declare (ignore backend session))
  t)

(defun orphan-watchdogs ()
  (remove-if-not (lambda (thread) (search "看门狗" (or (bt:thread-name thread) "")))
                 (bt:all-threads)))

(defun orphan-wait-for (predicate seconds)
  (let ((deadline (+ (get-internal-real-time)
                     (* seconds internal-time-units-per-second))))
    (loop until (or (funcall predicate) (>= (get-internal-real-time) deadline))
          do (sleep 0.1))
    (funcall predicate)))

(reset-sessions)
(clear-state-dir)
(let ((session (eikonal.chat:make-chat-session
                :anchor #p"/tmp/eikonal-chat-stall-audit/orphan/"
                :backend (make-instance 'orphan-backend))))
  (bt:join-thread (bt:make-thread (lambda () (eikonal.chat:chat-send session "问"))))
  (check "界面这侧收尾了（回合状态回 :idle）"
         (eq (eikonal.chat:chat-session-state session) :idle))
  ;; 后端那句「还开着」是真的，所以看门狗没被界面收尾停掉 —— 它照旧在阈值后留一份 dump。
  (check "后端还开着时看门狗没被停掉：照旧留下了一份 dump"
         (orphan-wait-for (lambda () (= 1 (length (dump-files)))) 6)
         (format nil "~a 个" (length (dump-files))))
  (check "报过一次之后它自己退了（不留孤儿线程）"
         (orphan-wait-for (lambda () (null (orphan-watchdogs))) 6)))

;;; ---------------------------------------------------------------------------
;;; 5. 正停在面板上等用户回答：有界的等待，不算停滞
;;;
;;; 直接驱动看门狗（不经回合）：拿一个可变的「在等人」标志当 `:waiting-p`，验三件事 ——
;;; 等人期间计时被推后、答完的那一瞬间不报、等人结束之后真的不动了照旧报。
;;; ---------------------------------------------------------------------------

(reset-sessions)
(clear-state-dir)
(let* ((session (eikonal.chat:make-chat-session
                 :anchor #p"/tmp/eikonal-chat-stall-audit/awaiting/"
                 :backend (make-instance 'sleeping-backend)))
       (waiting t)
       (watchdog (eikonal.chat::chat-watchdog-start
                  session (lambda () 0) nil 2
                  :waiting-p (lambda () waiting))))
  ;; 阈值 2 秒，等人连着等 5 秒：计时一直被推后，不该有 dump。
  (sleep 5)
  (check "等人期间停滞计时往后推：超过阈值也不写说明 / 不 dump"
         (null (dump-files))
         (format nil "~s" (mapcar #'namestring (dump-files))))
  (check "等人期间会话里没有那条停滞说明"
         (null (find "没有任何新进展" (eikonal.chat:chat-session-messages session)
                     :key #'eikonal.chat:chat-message-text :test #'search)))
  ;; 人答完了：等待结束，计时从这一刻重新起算 —— 刚结束的一瞬间不该马上报。
  (setf waiting nil)
  (sleep 0.4)
  (check "刚答完的一瞬间不报（计时是从等待结束重新起算的）"
         (null (dump-files))
         (format nil "~s" (mapcar #'namestring (dump-files))))
  ;; 之后真的又不动了：该报。说明等人结束之后的停滞照常被抓住。
  (check "等人结束、之后真的不动了：照旧报一次"
         (orphan-wait-for (lambda () (plusp (length (dump-files)))) 6)
         (format nil "~s" (mapcar #'namestring (dump-files))))
  (eikonal.chat::chat-watchdog-stop watchdog))

(check "所有看门狗线程都退出了"
       (null (remove-if-not (lambda (thread)
                              (search "看门狗" (or (bt:thread-name thread) "")))
                            (bt:all-threads))))

(format t "~&@@@ 通过 ~a，失败数 = ~a~%@@@ DONE~%" (- *checks* *failures*) *failures*)
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
