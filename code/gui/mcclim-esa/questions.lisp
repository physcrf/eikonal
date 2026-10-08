;;; 模型向人提问：把问题画在面板上，用迷你缓冲把人选的答案读回来（见 CHAT.LISP 末尾
;;; 的钩子一节与 CODE/CHAT/DSH 的问答一节）。
;;;
;;; 两件不同的事，分在两个线程上：
;;;
;;;   * **回合线程**（后端跑一个回合的那个）在 ANSWER-USER-QUESTIONS 里等着。它不能自己
;;;     读键 —— 键是**整个 frame 共享**的那串事件，读它的是命令循环（同 CHAT.LISP 里
;;;     READ-MINIBUFFER-LINE 那段注释）。
;;;   * **frame 线程**跑 COM-ANSWER-USER-QUESTION：把问题写进对话面板、用迷你缓冲一问
;;;     一问地读，读完把答案放进 PENDING-QUESTION，再叫醒等着的那个线程。
;;;
;;; 交接靠 frame 的 USER-QUESTION 槽 + 轮询：从别的线程调 EXECUTE-FRAME-COMMAND 会**排队**
;;; （GUI.LISP 的 primary method 只在「就是本线程」时才同步跑），所以把它当成「请 frame
;;; 线程去问」的入口正合适。等待是轮询而不是条件变量 —— 一次问答唯一的超时来源是用户在
;;; 那儿想很久，轮询睡得着，条件变量还得处理跨线程通知与窗口消失两种唤醒。
;;;
;;; **界面在哪儿写问题**：写进对话面板那条会话（CHAT-APPEND-MESSAGE，种类 :QUESTION），
;;; 于是问题、细节、选项整段都看得见（迷你缓冲只有一行，装不下三个选项）；人选的答案
;;; 用迷你缓冲读（`read-minibuffer-line`，本树里读自由文本的唯一一条路）。
(cl:in-package #:eikonal.clim.base)

;;; ---------------------------------------------------------------------------
;;; 会话 → 窗口
;;; ---------------------------------------------------------------------------
;;;
;;; 问答请求里只有 agent；后端反查出会话（DSH 的 SESSION-OF-AGENT），界面再按会话找窗口。
;;; 会话到窗口那张表（`*CHAT-SESSION-FRAMES*`）在 SEND-CHAT-MESSAGE 里登记（见 CHAT.LISP），
;;; 一个会话只可能有一个窗口正在跑它的回合；认不出会话时回落到**最近用过的那扇**窗口。

(defun resolve-question-frame (session)
  "这一问该问哪扇窗口：按 SESSION 找，找不到就最近那扇；都没有给 NIL。"
  (or (and session (gethash session *chat-session-frames*))
      *last-chat-frame*))

;;; ---------------------------------------------------------------------------
;;; 一个问题、一次问答
;;; ---------------------------------------------------------------------------

(defstruct (pending-question (:constructor %make-pending-question (request)))
  "正在问人的那一问：请求、答案、取消标志。"
  (request nil :read-only t)
  (answer nil)
  (cancelled-p nil))

(defun option-labels (question)
  "QUESTION 的选项标签，一个字符串列表。"
  (loop for option across (or (getf question :options) #())
        collect (getf option :label)))

(defun parse-question-answer (line option-labels &key (multi-select-p nil))
  "把人在迷你缓冲里敲的一行解析成 (值 自定义文本)：值是要选中的标签列表。

  * 全是数字（空白或逗号分开）且在范围内 → 选那些标签（单选只取第一个）；
  * 空行 → 什么都不选（NIL）；
  * 别的 → 当作**自己写的答案**（值 NIL、自定义文本是那一行）。

**纯函数**，审计直接验。范围外的数字算「自己写的答案」—— 人敲 `9` 而只有三个选项时，
把它当成一段正文比当成错误更不容易让人白敲一遍。"
  (let ((line (string-trim '(#\Space #\Tab #\Return #\Newline) line)))
    (if (zerop (length line))
        (values '() nil)
        (let* ((tokens (remove "" (uiop:split-string line :separator '(#\Space #\Tab #\,))
                               :test #'string=))
               (indices (mapcar (lambda (token)
                                  (ignore-errors (parse-integer token)))
                                tokens)))
          (if (and indices
                   (every #'integerp indices)
                   (every (lambda (index) (<= 1 index (length option-labels))) indices))
              (values (if multi-select-p
                          (remove-duplicates (mapcar (lambda (index)
                                                       (nth (1- index) option-labels))
                                                     indices)
                                             :test #'string=)
                          (list (nth (1- (first indices)) option-labels)))
                      nil)
              (values '() line))))))

(defun question-card-text (request)
  "把整份请求写成给人看的几段话（面板上那一条 :QUESTION 消息的正文）。"
  (with-output-to-string (stream)
    (loop for question across (getf request :questions)
          for index from 1
          do (format stream "~d) ~@[【~a】~]~a~@[~%~a~]~%"
                     index
                     (getf question :header)
                     (getf question :question)
                     (getf question :detail))
             (loop for label in (option-labels question)
                   for option-index from 1
                   do (format stream "     ~d. ~a~%" option-index label))
             (when (getf question :multi-select)
               (format stream "     （可多选：写 1 3 或 1,3）~%"))
             (unless (getf question :options)
               (format stream "     （直接写你的答案）~%"))
             (when (< index (length (getf request :questions)))
               (terpri stream)))))

(defun question-prompt (index count question)
  "迷你缓冲那一行提示：第几个、问题、选项编号（挤在一行里）。"
  (format nil "[~d/~d] ~a  ~@[~{ ~{~a.~a~}~}~] "
          index count (getf question :question)
          (when (plusp (length (option-labels question)))
            (loop for label in (option-labels question)
                  for option-index from 1
                  collect (list option-index
                                (if (> (length label) 18)
                                    (concatenate 'string (subseq label 0 18) "…")
                                    label))))))

(defun ask-one-question (pane index count question)
  "在迷你缓冲里问 QUESTION，返回 (选中标签 自定义文本 取消了吗)。"
  (let ((labels (option-labels question)))
    (when (getf question :detail)
      ;; 细节（比如一份计划）迷你缓冲放不下，已经在面板那一条 :QUESTION 里写全了。
      (mini:display-message "细节见对话面板"))
    (multiple-value-bind (line cancelled-p)
        (read-minibuffer-line pane (question-prompt index count question)
                              :default (when (and (= count 1) (= (length labels) 1))
                                         "1"))
      (if cancelled-p
          (values '() nil t)
          (multiple-value-bind (selected custom)
              (parse-question-answer line labels
                                     :multi-select-p (getf question :multi-select))
            (values selected custom nil))))))

(defun answer-request-via-minibuffer (frame request)
  "在 FRAME 上把 REQUEST 问完，返回回答 plist（用户取消时返回 NIL）。

只能在 **frame 线程**上调（读键）。"
  (let ((pane (eikonal.clim:frame-standard-input frame))
        (session (frame-chat-session frame)))
    (unless (typep pane 'eikonal.clim:standard-extended-input-stream)
      ;; 没地方读键（没有迷你缓冲的窗口）：当作答不了。
      (return-from answer-request-via-minibuffer nil))
    ;; 问题整段写进对话面板：一行迷你缓冲装不下三个选项，面板上看得全。
    (when session
      (chat:chat-append-message session :assistant (question-card-text request)
                                :kind :question)
      (refresh-chat-transcript frame))
    (let ((answers '()))
      (loop for question across (getf request :questions)
            for index from 1
            do (multiple-value-bind (selected custom cancelled-p)
                   (ask-one-question pane index (length (getf request :questions)) question)
                 (when cancelled-p
                   (mini:display-message "取消这一问（模型会知道你没答）")
                   (return-from answer-request-via-minibuffer nil))
                 ;; `:CUSTOM` **只在真有自定义答案时才带上**：dsh 那边的输出 schema
                 ;; 说它是「可选的字符串」，而带成 NIL 就是 `"custom": null` —— 工具当场
                 ;; 拒收（实测：invalid output: value.answers[0].custom must be a string）。
                 (push (list* :id (getf question :id)
                              :selected (coerce selected 'vector)
                              (when (and custom (plusp (length custom)))
                                (list :custom custom)))
                       answers)))
      (list :answers (coerce (nreverse answers) 'vector)))))

;;; ---------------------------------------------------------------------------
;;; 命令：frame 线程上的那一半
;;; ---------------------------------------------------------------------------

(eikonal.clim:define-command (com-answer-user-question :name "Answer the model's question"
                                               ;; **global-table**，不是 climacs 表：这条命令
                                               ;; 由回合线程排队请 frame 线程执行，而命令循环
                                               ;; 按**焦点窗格**那张表筛（聊天输入框是
                                               ;; chat-input-table，编辑区又是别的表），挂在
                                               ;; climacs 表上会被当成「这条命令现在够不着」
                                               ;; 丢掉（实测：命令一直没跑）。global-table
                                               ;; 是各表共同的根，哪儿都够得着。
                                               :command-table global-table) ()
  "把 FRAME 上挂着的那一问问完（frame 线程）。回合线程在 ANSWER-USER-QUESTIONS 里等。"
  (let* ((frame eikonal.clim:*application-frame*)
         (pending (and (typep frame 'climacs) (frame-user-question frame))))
    (when pending
      (setf (pending-question-answer pending)
            (answer-request-via-minibuffer frame (pending-question-request pending)))
      ;; 取消也算「答完了」：等着的那个线程看到 cancelled-p 就去拒绝那一问。
      (setf (pending-question-cancelled-p pending) (null (pending-question-answer pending))))))

;;; ---------------------------------------------------------------------------
;;; 回合线程上的那一半 + 装钩子
;;; ---------------------------------------------------------------------------

(defparameter +user-question-poll-interval+ 0.2
  "等答案时多久看一次：看答案、看窗口还在不在、看这一问被没被中止。")

(defparameter +user-question-timeout+ (* 60 60)
  "等人回答的上限（秒）。到点就拒掉这一问 —— 用户可能只是走开了，但回合不能永远挂着。")

(defun answer-user-questions (request &optional session &key abort-p)
  "把 REQUEST 交给 frame 线程去问，在这儿（回合线程）等答案；答不成给 NIL。

装给 `eikonal.chat:*user-question-answerer*`。返回 NIL 时后端按「没有答案」拒绝这一问
（模型拿到工具错误，自己接着走）。

ABORT-P 是后端给的一个谓词：为真表示**这一问已经被中止**（回合被取消之类），别再等了。
界面不认识「中止」是什么东西（那是后端的事），只管问一句。"
  (let ((frame (resolve-question-frame session)))
    (unless (and frame (typep frame 'climacs))
      (return-from answer-user-questions nil))
    (unless (eq (ignore-errors (eikonal.clim:frame-state frame)) :enabled)
      ;; 窗口已经不在了（关掉之后 frame 会 :DISOWNED）：答不了。
      (return-from answer-user-questions nil))
    (let ((pending (%make-pending-question request))
          (deadline (+ (get-universal-time) +user-question-timeout+)))
      (setf (frame-user-question frame) pending)
      (unwind-protect
           (progn
             ;; 从回合线程调：会排队，由 frame 线程的命令循环接走（见文件头）。
             (ignore-errors
              (eikonal.clim:execute-frame-command frame '(com-answer-user-question)))
             (loop
               (cond ((pending-question-answer pending)
                      (return (pending-question-answer pending)))
                     ((pending-question-cancelled-p pending)
                      (return nil))
                     ;; 后端说这一问已经中止了：别再等。
                     ((and abort-p (ignore-errors (funcall abort-p)))
                      (return nil))
                     ((> (get-universal-time) deadline)
                      (return nil))
                     ((not (eq (ignore-errors (eikonal.clim:frame-state frame)) :enabled))
                      (return nil))
                     (t (sleep +user-question-poll-interval+)))))
        (setf (frame-user-question frame) nil)))))

;;; 装钩子：**加载时就装**（而不是等某一扇窗口建出来）—— 没有窗口时
;;; ANSWER-USER-QUESTIONS 自己会给 NIL，后端因此立刻拒掉那一问，而不是干等。
(setf chat:*user-question-answerer* #'answer-user-questions)
