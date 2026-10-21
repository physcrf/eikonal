;;; 在常驻 REPL 里跑：聊天面板真的用隔壁 dsh 的 **standard 档**回答一个回合。
;;;
;;;   ./eikonal-repl-up.sh
;;;   echo '(start-eikonal)' | ./repl-send.sh _eikonal-repl.fifo _eikonal-repl.out
;;;   ./repl-eval.sh eikonal-tools.lisp
;;;   ./repl-eval.sh check-live-chat-harness.lisp
;;;
;;; **这一份真连模型**（其余 live 检查都不连网）：要 `~/.eikonal.d/config.lisp` 里的 DEEPSEEK_API_KEY
;;; 与能到 api.deepseek.com 的网络。它验的是「在 eikonal 里拉起 dsh 的标准模式」这一件事：
;;;
;;;   1. 加载 eikonal.chat.harness 后登记的后端就是 dsh，档 = STANDARD；
;;;   2. 面板那一条会话的后端是它；
;;;   3. 往面板输入框里打一句话、按回车（真实按键，走 COM-CHAT-SEND）之后，
;;;      回合在后台线程里跑完，面板拿到的是**真回答**而不是那条「没有产出」的兜底 error；
;;;   4. 回答在屏幕上真的多出了墨迹（拿镜像比一下）。
;;;
;;; 两个环境变量（都在启动 REPL 之前给）：
;;;
;;;   EIKONAL_CHAT_PROFILE=standard  选档（默认已改为 standard；这里显式写出来以免依赖默认）。
;;;   DSH_HOME=/…/local-projects/_harness-home
;;;                                  standard 树要往它的家目录（默认 ~/.dsh）写会话与存储。
;;;                                  开发沙盒只允许写工作区，所以沙盒里把它指进工作区；
;;;                                  普通 shell 里不必设，用默认的 ~/.dsh 就好。
;;;
;;; **凭据由 ~/.eikonal.d/config.lisp 带进来**：它是 Lisp 初始化文件（像 .emacs），真编辑器在被
;;; EIKONAL 调用时读，调试镜像由 MAKE-EIKONAL-FRAME 读（见 eikonal-init.lisp）—— 所以
;;; 不必再（也没法）用 shell source 它；少了它回合会以 MISSING_CREDENTIAL 结束（表现同样
;;; 是那条「没有产出任何内容」的兜底 error）。起 harness 时只要文件在：
;;;
;;;   DSH_HOME=… EIKONAL_CHAT_PROFILE=standard ./eikonal-repl-up.sh
;;;
;;; 需要凭据与网络，所以它**不在**「不开窗、不连网」的 dev/audits 那一套里。
(cl:in-package #:cl-user)
;; 脚本按设计跑在 CL-USER（包内昵称在这里不存在，符号一律写真名）

;; 这一趟会登记会话、跑回合，落盘别往用户真实的 ~/.eikonal.d/（坚果云同步目录）写。
;; 注意：编辑器启动那一下已经过去，想连启动时的登记也隔离，要在起 REPL 之前 export
;; EIKONAL_STATE_DIR；这一行至少把本脚本之后的所有落盘指到临时目录。
(setf (uiop:getenv "EIKONAL_STATE_DIR") "/tmp/eikonal-live-chat-dsh/")

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.chat.harness" :silent t))

(defparameter *live-checks* 0)
(defparameter *live-failures* 0)

(defun live-check (label ok &optional detail)
  (incf *live-checks*)
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok label detail)
  (unless ok (incf *live-failures*)))

(defun wait-until (thunk &key (timeout 180) (interval 1.0))
  "轮询 THUNK 直到它为真；返回真值或 NIL（超时）。模型那一趟要几秒到几十秒。"
  (loop repeat (round (/ timeout interval))
        for value = (ignore-errors (funcall thunk))
        when value do (return value)
        do (sleep interval)))

;;; ---------------------------------------------------------------------------
;;; 1. 后端与档
;;; ---------------------------------------------------------------------------

(let ((backend (eikonal.chat:find-chat-backend "harness")))
  (live-check "dsh 后端登记在案" (not (null backend)))
  (live-check "档 = STANDARD"
              (and backend
                   (eq (eikonal.chat.harness:harness.chat.backend.profile backend) :standard))
              (format nil "~a" (and backend
                                    (eikonal.chat.harness:harness.chat.backend.profile backend)))))

(start-eikonal)

;;; 真实按键（与 probe-chat-transcript-pane 同一套：送进窗格的事件由 frame 自己的线程处理）。
(defun push-key (char &optional (modifier-state 0))
  (eikonal.clim:distribute-event
   (eikonal.clim:find-port)
   (make-instance 'eikonal.clim:key-press-event
                  :sheet (find-text-pane) :x 0 :y 0
                  :modifier-state modifier-state
                  :key-name (intern (string-upcase (string char)) :keyword)
                  :key-character char)))

(defun type-string (string &optional (delay 0.05))
  (loop for char across string do (push-key char) (sleep delay)))

(defun pane-dark-pixels (image)
  "整个镜像里「深色」像素的个数（面板上多出一段字，这个数就该涨）。

行数用 CLIMI 的 PATTERN-HEIGHT —— 与 DARK-PIXELS 取自同一层（它用的就是
PATTERN-ARRAY/PATTERN-WIDTH，见 eikonal-tools.lisp）。"
  (loop for y from 0 below (climi::pattern-height image)
        sum (length (dark-pixels image y))))

;;; ---------------------------------------------------------------------------
;;; 2. 面板的会话
;;; ---------------------------------------------------------------------------

(defparameter *session* nil)

(on-frame-result (lambda ()
                   (setf *session* (eikonal.editor.base::frame-chat-session *frame*))
                   (eikonal.chat:chat-session-state *session*)))

(live-check "面板有会话" (not (null *session*)))
(live-check "会话的后端是 dsh"
            (eq (eikonal.chat:chat-session-backend *session*)
                (eikonal.chat:find-chat-backend "harness")))

(defparameter *question* "只回答一个数字：2+2 等于几？")
(defparameter *before-pixels*
  (pane-dark-pixels (mirror-image *frame*)))

;;; ---------------------------------------------------------------------------
;;; 3. 打一句话按回车，等真回答
;;; ---------------------------------------------------------------------------

(type-string *question*)
(sleep 1)
(push-key #\Return)

(defun session-state ()
  (on-frame-result (lambda () (eikonal.chat:chat-session-state *session*))))

;; **先等回合真的起来**：回车只是把一个事件排进队列，frame 线程稍后才处理它，
;; 于是「直接等回 :idle」的第一次轮询会撞上还没开始的 :idle 而立刻通过 —— 那是个假通过
;; （实测：面板只有用户那一条消息，助手的正文还要等几秒才落）。
(live-check "回合真的起了（状态离开 :idle）"
            (wait-until (lambda () (not (eq (session-state) :idle))) :timeout 60)
            (format nil "~s" (session-state)))

(live-check "回合在后台跑完（状态回到 :idle）"
            (wait-until (lambda () (eq (session-state) :idle)) :timeout 240)
            (format nil "~s" (session-state)))

(let* ((messages (eikonal.chat:chat-session-messages *session*))
       ;; **取最后一条带正文的助手消息**：一趟里助手可能先给一条 reasoning（正文为空）、
       ;; 再给正文那条，取第一条会拿到空的那条（实测）。dsh 驱动读答复用的是同一条规矩
       ;; （minimal-driver 的 SESSION-ANSWER：从后往前找第一条 assistant）。
       (assistant (find-if (lambda (message)
                             (and (eq (eikonal.chat:chat-message-role message) :assistant)
                                  (eq (eikonal.chat:chat-message-kind message) :text)))
                           (reverse messages))))
  (live-check "用户那句话记下了"
              (some (lambda (message)
                      (and (eq (eikonal.chat:chat-message-role message) :user)
                           (search "2+2" (eikonal.chat:chat-message-text message))))
                    messages))
  (live-check "拿到了助手那条带正文的消息" (not (null assistant)))
  (live-check "那条不是兜底的 :error（说明 standard 档真跑通了）"
              (and assistant
                   (not (eikonal.chat:chat-message-error-p assistant))
                   (plusp (length (eikonal.chat:chat-message-text assistant))))
              (format nil "kind=~a error=~a"
                      (and assistant (eikonal.chat:chat-message-kind assistant))
                      (and assistant (eikonal.chat:chat-message-error-p assistant))))
  (format t "~&@@@ 面板这一趟拿到 ~a 条消息：~%" (length messages))
  (dolist (message messages)
    (format t "~&@@@   ~a/~a error=~a ~s~%"
            (eikonal.chat:chat-message-role message)
            (eikonal.chat:chat-message-kind message)
            (eikonal.chat:chat-message-error-p message)
            (let ((text (eikonal.chat:chat-message-text message)))
              (subseq text 0 (min 120 (length text)))))))

;;; ---------------------------------------------------------------------------
;;; 4. 屏幕上真的多出了墨迹
;;; ---------------------------------------------------------------------------

(sleep 3)                              ; 等 frame 线程把面板重画完
(live-check "面板上多出了内容（镜像里的深色像素变多）"
            (> (pane-dark-pixels (mirror-image *frame*)) *before-pixels*)
            (format nil "~a -> ~a" *before-pixels*
                    (pane-dark-pixels (mirror-image *frame*))))

(format t "~&@@@ 通过 ~a，失败数 = ~a~%@@@ DONE~%"
        (- *live-checks* *live-failures*) *live-failures*)
(finish-output)
