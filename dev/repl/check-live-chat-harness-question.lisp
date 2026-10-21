;;; 在常驻 REPL 里跑：面板里**模型问人**这一圈真的通 —— 它问，你在面板的选择框里按 ↑/↓
;;; 选、回车确认，回合接着走完（见 GUI 的 QUESTIONS.LISP 与 CODE/CHAT/DSH 的问答一节）。
;;;
;;;   # 凭据由 ~/.eikonal.d/config.lisp 在 MAKE-EIKONAL-FRAME 里读入（像开窗时那样），无需 shell source
;;;   DSH_HOME=… EIKONAL_CHAT_PROFILE=standard ./eikonal-repl-up.sh
;;;   ./repl-eval.sh eikonal-tools.lisp                # 先装工具（本文件用其中的 FIND-TEXT-PANE）
;;;   ./repl-eval.sh check-live-chat-harness-question.lisp
;;;
;;; **这一份真连模型**（要凭据与网络），而且真的开窗：验的是
;;;
;;;   1. 后端登记的是 dsh、档是 STANDARD，`chat:*user-question-answerer*` 已经装上；
;;;   2. 让模型用 ask_user_question 问一个选择题，回合开始（面板记下你那条）；
;;;   3. 它在等的时候，frame 的 USER-QUESTION 槽里有那一问、槽里还挂着选择框状态、面板上
;;;      多出一条 :QUESTION 与那个框；
;;;   4. 用真实按键在**面板的选择框**里按 ↓ / ↑ 挪高亮，再回车（选中第一个：面），回合接着
;;;      跑完；
;;;   5. 模型最后的正文里提到你选的那个选项（说明答案真送到了它手里）。
;;;
;;; 沙盒里的 DSH_HOME 与凭据两件事见 CHECK-LIVE-CHAT-HARNESS.LISP 的头注释。
(cl:in-package #:cl-user)
;; 脚本按设计跑在 CL-USER（包内昵称在这里不存在，符号一律写真名）

;; 这一趟会登记会话、跑回合，落盘别往用户真实的 ~/.eikonal.d/（坚果云同步目录）写。
;; 想连编辑器启动时的登记一起隔离，要在起 REPL 之前 export EIKONAL_STATE_DIR。
(setf (uiop:getenv "EIKONAL_STATE_DIR") "/tmp/eikonal-live-chat-dsh/")

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.chat.harness" :silent t))

(defparameter *live-checks* 0)
(defparameter *live-failures* 0)

(defun live-check (label ok &optional detail)
  (incf *live-checks*)
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok label detail)
  (unless ok (incf *live-failures*)))

(defun push-key (char &optional (modifier-state 0))
  "往编辑窗格送一个真实按键事件（由 frame 自己的线程处理）。"
  (eikonal.clim:distribute-event
   (eikonal.clim:find-port)
   (make-instance 'eikonal.clim:key-press-event
                  :sheet (find-text-pane) :x 0 :y 0
                  :modifier-state modifier-state
                  :key-name (intern (string-upcase (string char)) :keyword)
                  :key-character char)))

(defun push-key-name (name)
  "送一个**只有键名、没有字符**的真实按键事件：方向键、小键盘回车这类。
（真键盘上方向键就长这样，见 CHAT.LISP 的 GESTURE-CHAR-OR-KEY-NAME。）"
  (eikonal.clim:distribute-event
   (eikonal.clim:find-port)
   (make-instance 'eikonal.clim:key-press-event
                  :sheet (find-text-pane) :x 0 :y 0
                  :modifier-state 0
                  :key-name name)))

(defun wait-until (thunk &key (timeout 240) (interval 0.5))
  (loop repeat (round (/ timeout interval))
        for value = (ignore-errors (funcall thunk))
        when value do (return value)
        do (sleep interval)))

(defun press-string (string &optional (delay 0.15))
  (loop for char across string do (push-key char) (sleep delay)))

;;; ---------------------------------------------------------------------------
;;; 1. 后端与钩子
;;; ---------------------------------------------------------------------------

(let ((backend (eikonal.chat:find-chat-backend "harness")))
  (live-check "dsh 后端登记在案，档 = STANDARD"
              (and backend
                   (eq (eikonal.chat.harness:harness.chat.backend.profile backend) :standard)))
  (live-check "界面已经把问题钩子装上（CHAT:*USER-QUESTION-ANSWERER*）"
              (not (null eikonal.chat:*user-question-answerer*))))

(start-eikonal)

(defun pending-question ()
  (on-frame-result (lambda () (eikonal.editor.base::frame-user-question *frame*))))

(defun session-state ()
  (on-frame-result
   (lambda ()
     (eikonal.chat:chat-session-state
      (eikonal.editor.base::frame-chat-session *frame*)))))

(defun session-messages ()
  (on-frame-result
   (lambda ()
     (eikonal.chat:chat-session-messages
      (eikonal.editor.base::frame-chat-session *frame*)))))

(defun question-messages ()
  (remove-if-not (lambda (message)
                   (eq (eikonal.chat:chat-message-kind message) :question))
                 (session-messages)))

;;; ---------------------------------------------------------------------------
;;; 2. 请它问一个问题
;;; ---------------------------------------------------------------------------

(defparameter *before-questions* (length (question-messages)))

(press-string "先只做一件事：用 ask_user_question 问我午饭吃什么，选项就两个：面、饭。我选完你再回一句话。")
(push-key #\Return)

(live-check "回合开出去了（面板记下了你那条）"
            ;; 判据用「面板里确实有这条用户消息」而不是「状态是 :RUNNING」：后者在模型
            ;; 已经问出问题时可能刚好错过（轮询间隔）。
            (wait-until (lambda ()
                          (some (lambda (message)
                                  (and (eq (eikonal.chat:chat-message-role message) :user)
                                       (search "ask_user_question"
                                               (eikonal.chat:chat-message-text message))))
                                (session-messages)))
                        :timeout 20)
            (format nil "状态 = ~s" (session-state)))

(live-check "模型问出来了（frame 的 USER-QUESTION 槽里有东西）"
            (wait-until (lambda () (pending-question)) :timeout 240)
            (let ((pending (pending-question)))
              (format nil "~s" (and pending
                                    (getf (eikonal.editor.base::pending-question-request pending)
                                          :questions)))))

(live-check "问题也写进了面板（一条 :QUESTION）"
            (wait-until (lambda () (> (length (question-messages)) *before-questions*))
                        :timeout 30)
            (let ((card (car (last (question-messages)))))
              (format nil "~s" (and card
                                    (subseq (eikonal.chat:chat-message-text card) 0
                                            (min 120 (length (eikonal.chat:chat-message-text card))))))))

(live-check "面板上那个选择框也摆出来了（pending 上挂着 CHOICE）"
            (wait-until (lambda ()
                          (let ((pending (pending-question)))
                            (and pending
                                 (eikonal.editor.base::pending-question-choice pending))))
                        :timeout 30)
            (let* ((pending (pending-question))
                   (choice (and pending
                                (eikonal.editor.base::pending-question-choice pending))))
              (format nil "~s" (and choice
                                    (eikonal.editor.base::question-choice-labels choice)))))

;;; ---------------------------------------------------------------------------
;;; 3. 在面板的选择框里选一个
;;; ---------------------------------------------------------------------------
;;;
;;; 默认高亮就是第一个选项（面）：按一次 ↓ 挪到第二个，再按 ↑ 挪回第一个，回车交答案 ——
;;; 这样两个方向键都真的走过一遍。**等框先出来**（pending 上有 CHOICE 是读键前最后一步）
;;; 再送键 —— 送早了会被别处接走（聊天输入框会把它们当成一条新消息）。

(sleep 1)
(push-key-name :down)
(sleep 0.2)
(push-key-name :up)
(sleep 0.2)
(push-key #\Return)

(defun tool-results ()
  (remove-if-not (lambda (message)
                   (eq (eikonal.chat:chat-message-kind message) :tool-result))
                 (session-messages)))

(defparameter *answer-text*
  (progn
    (wait-until (lambda () (eq (session-state) :idle)) :timeout 240)
    (let ((assistant (find-if (lambda (message)
                                (and (eq (eikonal.chat:chat-message-role message) :assistant)
                                     (eq (eikonal.chat:chat-message-kind message) :text)))
                              (reverse (session-messages)))))
      (and assistant (eikonal.chat:chat-message-text assistant)))))

;; 工具结果要在回合结束之后取：它在模型那一趟里最后才记进面板。
(defparameter *ask-result*
  (let ((rows (remove-if-not (lambda (message)
                               (search "answers" (eikonal.chat:chat-message-text message)))
                             (tool-results))))
    (and rows (eikonal.chat:chat-message-text (car (last rows))))))

(live-check "这一问有工具结果、而且没被 schema 拒掉"
            (and *ask-result* (not (search "invalid output" *ask-result*)))
            (format nil "~s" *ask-result*))
(live-check "工具结果里是「面」（我选的那个真送到了模型手里）"
            (and *ask-result* (search "面" *ask-result*))
            (format nil "~s" *ask-result*))
(live-check "回合跑完了（状态回 :idle）" (eq (session-state) :idle)
            (format nil "~s" (session-state)))
(live-check "模型回过一句话（提示里要求它选完再回一句）"
            (and *answer-text* (plusp (length *answer-text*)))
            (format nil "~s" *answer-text*))
(format t "~&@@@ 模型最后那句 = ~s~%" *answer-text*)

(format t "~&@@@ 通过 ~a，失败数 = ~a~%@@@ DONE~%"
        (- *live-checks* *live-failures*) *live-failures*)
(finish-output)
