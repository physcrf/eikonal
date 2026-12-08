;;; frame 线程读一个答案、队列推进、超时与 ANSWER-USER-QUESTIONS。
;;; 卡片/选择框渲染见 QUESTIONS.LISP。
(cl:in-package #:eikonal.editor.chat)

(defun question-choice-needed-p (question)
  "这一问该不该摆选择框：**有选项才摆**。没有选项就是自由文本，直接回迷你缓冲读一行
（与从前一样），面板上就不出那个框。"
  (and (eikonal.editor.chat:option-labels question) t))

(defun read-free-text-question (pane index count question &key auto-submit)
  "一问没有选项（或人要走「自己写…」）时读一行：返回 (选中标签 自定义文本 取消了吗)。

读入走 CLIM `ASK`（inline accepting-values）；`:AUTO-SUBMIT` 是离屏探针缝。
"
  (declare (ignore pane))
  (multiple-value-bind (line cancelled-p)
      (eikonal.editor.base:ask
       (eikonal.editor.chat:question-prompt index count question)
       :auto-submit auto-submit)
    (if cancelled-p
        (values '() nil t)
        (multiple-value-bind (selected custom)
            (eikonal.editor.chat:parse-question-answer
             (or line "")
             (eikonal.editor.chat:option-labels question)
             :multi-select-p (getf question :multi-select))
          (values selected custom nil)))))

(defun question-interrupt-gesture-p (raw next)
  "RAW 与 NEXT 是不是一次 **C-c C-c**（选择框里打断回合那一手）。

选择框读键是迷你缓冲那一套裸手势：命令循环被 `READ-QUESTION-CHOICE` 占着，
`eikonal.editor.chat:com-chat-interrupt` 排不上队，所以这两下得在这里自己认。**纯函数**，审计直接验。"
  (and (gesture-control-key-p raw '(:c))
       (gesture-control-key-p next '(:c))))

(defun read-question-choice (frame pane pending index count question
                             &key before-read)
  "把 QUESTION 的选择框摆出来，读 ↑/↓/空格/回车/Esc，返回 (选中标签 自定义文本 取消了吗)。

只能**在 frame 线程**上调（读键那一段与 READ-MINIBUFFER-LINE 同一套：键是整个 frame
共享的那串事件，只有命令循环能读）。读一个键就改一下 CHOICE 的状态、再请面板重画一次，
于是高亮跟着走；挪高亮 / 打勾只重画框那一条记录（REFRESH-QUESTION-CHOICE），不整段重放
对话面板 —— 会话一长，整段重放就是方向键迟钝的全部来源。"
  ;; 进度（第 n/共 m 问）挂在 QUESTION 这个 plist 上，**不**给 QUESTION-CHOICE 加槽：
  ;; 加槽是对 STRUCTURE-OBJECT 的不兼容重定义，运行中的镜像装不进去（得重启），
  ;; 而 plist 多两个键既向后兼容又立刻生效（2026-12-07）。
  (let ((choice (%make-question-choice (list* :progress (1+ index)
                                             :total (max 1 count)
                                             question)
                                      (eikonal.editor.chat:option-labels question))))
    (setf (pending-question-choice pending) choice)
    ;; 多选：推荐项**预先打勾**（dsh web 的 e2e 用例「preselects every recommended
    ;; option and submits them unchanged」同款）；单选不用动 —— 高亮本来就在第 0 项，
    ;; 而单选只认第 0 项上的推荐标记（RECOMMENDED-OPTION-INDICES）。
    (when (getf question :multi-select)
      (setf (question-choice-chosen choice) (eikonal.editor.chat:recommended-option-indices question)))
    ;; CH1-E：提问框是模态浮层；关闭时焦点回到打开前的 KIND。
    (open-overlay frame :question :modal t)
    (flet ((show-hint ()
             ;; 迷你缓冲这一行只写**进度与当前高亮的那一项**：用法提示已经进选择框
             ;; （最后一行，紧贴选项下面，用户 2026-11-16）。面板上的底色要是被主题/
             ;; 字体吃掉，这一行仍能告诉他选中了什么。
             (eikonal.clim:window-clear pane)
             (format pane "[~d/~d] 当前：~a" index count
                     (eikonal.editor.chat:question-choice-current-label choice))
             (finish-output pane)))
    (unwind-protect
         (progn
           (show-hint)
           ;; 交互状态（choice/overlay）已经立起来，再画可能失败的卡片/整段；
           ;; 这样 question 卡片重画失败也不会回到「pending 有、choice 无」。
           (when before-read (funcall before-read))
           (eikonal.editor.chat:refresh-chat-transcript frame :follow t)
           (loop
             (let ((raw (eikonal.clim:read-gesture :stream pane :timeout 0.2)))
               (if (null raw)
                   ;; 回合已经不等这一问了（超时/打断/窗口关掉）：别再吃键。
                   (when (pending-question-aborted-p pending)
                     (return (values '() nil t)))
                   (let* ((gesture (gesture-char-or-key-name raw)))
                     (cond
                       ;; Esc 取消整份请求（模型会知道人没答）。
                       ((or (and (characterp gesture) (char= gesture #\Escape))
                            (eq gesture :escape))
                        (return (values '() nil t)))
                       ((member gesture '(:up :kp-up) :test #'eq)
                        (eikonal.editor.chat:question-choice-move choice -1)
                        (show-hint)
                        (eikonal.editor.chat:refresh-question-choice frame))
                       ((member gesture '(:down :kp-down) :test #'eq)
                        (eikonal.editor.chat:question-choice-move choice 1)
                        (show-hint)
                        (eikonal.editor.chat:refresh-question-choice frame))
                       ((and (eikonal.editor.chat:question-choice-multi-select-p choice)
                             (or (and (characterp gesture) (char= gesture #\Space))
                                 (eq gesture :space)))
                        (eikonal.editor.chat:question-choice-toggle choice)
                        (show-hint)
                        (eikonal.editor.chat:refresh-question-choice frame))
                       ;; 回车：单选就交高亮那一行；多选交打勾的那些；高亮在「自己写…」上
                       ;; 就回到迷你缓冲读一行（与从前一样）。三种手势形状都要认，见
                       ;; GESTURE-CHAR-OR-KEY-NAME 的注释。
                       ((or (eikonal.clim:activation-gesture-p raw)
                            (and (characterp gesture)
                                 (or (char= gesture #\Return) (char= gesture #\Newline)))
                            (member gesture '(:return :newline :enter :kp-enter :linefeed)
                                    :test #'eq))
                        (if (eikonal.editor.chat:question-choice-custom-selected-p choice)
                            (multiple-value-bind (selected custom cancelled-p)
                                (read-free-text-question pane index count question)
                              (return (values (or selected
                                                  (eikonal.editor.chat:question-choice-selected-labels choice))
                                              custom
                                              cancelled-p)))
                            (return (values (eikonal.editor.chat:question-choice-selected-labels choice)
                                            nil nil))))
                       ;; **C-c C-c 在这里自己认**：选择框读键是迷你缓冲那一套裸手势，
                       ;; 命令循环被这个循环占着，`eikonal.editor.chat:com-chat-interrupt` 根本轮不到执行 ——
                       ;; 用户 2026-11-16 报「选择列表出现时按 C-c C-c 响应很慢」。认到
                       ;; 就把打断请求发给后端，并且把这一问取消（回合都要收了，答它没意义）。
                       ((gesture-control-key-p raw '(:c))
                        (let ((next (eikonal.clim:read-gesture
                                     :stream pane :timeout 0.3)))
                          (when (question-interrupt-gesture-p raw next)
                            (let ((session (frame-chat-session frame)))
                              (when (and session
                                         (eikonal.chat:chat-interrupt-turn session))
                                (eikonal.editor.chat:refresh-chat-status frame)
                                (display-message
                                 "已请求打断这一回合，等它收尾")))
                            (return (values '() nil t)))))
                       ;; 老习惯的顺延：敲 1..n 直接把高亮挪到第 n 个（再多按一次回车）。
                       ((and (characterp gesture)
                             (digit-char-p gesture)
                             (<= 1 (digit-char-p gesture)
                                 (length (question-choice-labels choice))))
                        (setf (question-choice-index choice)
                              (1- (digit-char-p gesture)))
                        (show-hint)
                        (eikonal.editor.chat:refresh-question-choice frame))))))))
        ;; 这一问答完（或取消）：把框收掉，面板下一次重画就只剩消息了。
        (setf (pending-question-choice pending) nil)
        (with-noted-errors () (close-overlay frame :question))))))

(defun ask-one-question-in-panel (frame pane pending index count question
                                  &key before-read)
  "问 QUESTION：有选项就摆选择框（READ-QUESTION-CHOICE），没有就回迷你缓冲读一行。
返回 (选中标签 自定义文本 取消了吗)。"
  (if (question-choice-needed-p question)
      (read-question-choice frame pane pending index count question
                           :before-read before-read)
      (read-free-text-question pane index count question)))

(defun answer-request-in-panel (frame request &optional asking-session)
  "在 FRAME 上把 REQUEST 问完，返回回答 plist（用户取消时返回 NIL）。

ASKING-SESSION 是**提问的会话**：frame 当前显示的可能是另一条（回合跑着时切了标签），
问题卡片要写回提问那条，不能写进别人家（2026-11-16 全量审查）。

只能在 **frame 线程**上调（读键）。"
  (let ((pane (eikonal.clim:frame-standard-input frame))
        (session (or asking-session (frame-chat-session frame)))
        (pending (frame-user-question frame)))
    (unless (typep pane 'eikonal.clim:standard-extended-input-stream)
      ;; 没地方读键（没有迷你缓冲的窗口）：当作答不了。
      (return-from answer-request-in-panel nil))
    ;; 问题整段写进对话面板（标题、细节、选项都在那一条里）：选择框接在它后面。
    ;; 有选项时**先让 READ-QUESTION-CHOICE 立起 choice/overlay，再追加卡片**：
    ;; 卡片重画失败也不能让 pending 停在「有请求、没选择框」。
    (let* ((questions (getf request :questions))
           (first-question (and (plusp (length questions)) (aref questions 0)))
           (choice-first-p (and first-question
                                (question-choice-needed-p first-question)))
           (card-appended-p nil)
           (append-card
             (lambda ()
               (unless card-appended-p
                 (when session
                   (eikonal.chat:chat-append-message
                    session :assistant (eikonal.editor.chat:question-card-text request) :kind :question))
                 (setf card-appended-p t)))))
      (unless choice-first-p
        (funcall append-card)
        (when (and session (eq session (frame-chat-session frame)))
          (eikonal.editor.chat:refresh-chat-transcript frame :follow t)))
      (unwind-protect
           (let ((answers '()))
             (loop for question across questions
                   for index from 1
                   do (multiple-value-bind (selected custom cancelled-p)
                          (ask-one-question-in-panel
                           frame pane pending index (length questions) question
                           :before-read (unless card-appended-p append-card))
                        (when cancelled-p
                          (display-message "取消这一问（模型会知道你没答）")
                          (return-from answer-request-in-panel nil))
                        ;; `:CUSTOM` **只在真有自定义答案时才带上**：eikonal.harness 那边的输出 schema
                        ;; 说它是「可选的字符串」，而带成 NIL 就是 `"custom": null` —— 工具当场
                        ;; 拒收（实测：invalid output: value.answers[0].custom must be a string）。
                        (push (list* :id (getf question :id)
                                     :selected (coerce selected 'vector)
                                     (when (and custom (plusp (length custom)))
                                       (list :custom custom)))
                              answers)))
             (let ((ordered (nreverse answers)))
               ;; 用户 2026-11-16（对齐 dsh web）：**选一下就是用户说了一句**。把回答作为
               ;; 一条用户消息写进对话 —— 模型那边拿到的是工具结果，这里只是让记录读起来
               ;; 像一段对话；回复正文也不再重复列出提问（见 QUESTION-CARD-TEXT）。
               (when (and session ordered)
                 (eikonal.chat:chat-append-message
                  session :user (eikonal.editor.chat:question-answer-text request ordered)))
               (list :answers (coerce ordered 'vector))))
        ;; 问完了：迷你缓冲那一行擦掉，并请面板再画一次 —— CHOICE 已经在
        ;; READ-QUESTION-CHOICE 里清掉，这一次重画才把选择框从屏幕上收走（不然最后那一问
        ;; 的框要等到下一条消息来时才会消失）。
        (eikonal.clim:window-clear pane)
        (eikonal.editor.chat:refresh-chat-transcript frame)))))

;;; ---------------------------------------------------------------------------
;;; 命令：frame 线程上的那一半
;;; ---------------------------------------------------------------------------

(defun %advance-question-queue (frame answering)
  "Remove ANSWERING from the frame's question state and show the next one, if any.

ANSWERING may be the current question or one still waiting in the queue.  The
queue exists because one window can run several sessions' turns at once: without
it the second question overwrote the first, whose turn thread then waited for
the full hour before giving up."
  (let ((promote nil))
    (eikonal.clim.sys:with-lock-held ((frame-user-question-lock frame))
      (cond
        ((eq (frame-user-question frame) answering)
         (setf (frame-user-question frame) nil)
         (when (frame-user-question-queue frame)
           (setf (frame-user-question frame)
                 (pop (frame-user-question-queue frame))
                 promote t)))
        (t
         (setf (frame-user-question-queue frame)
               (remove answering (frame-user-question-queue frame) :test #'eq)))))
    (when promote
      (eikonal.clim:execute-frame-command frame '(com-answer-user-question)))))

(eikonal.editor.base:define-internal-command (com-answer-user-question :name "Answer the model's question"
                                               ;; **global-table**，不是 eikonal 表：这条命令
                                               ;; 由回合线程排队请 frame 线程执行，而命令循环
                                               ;; 按**焦点窗格**那张表筛（聊天输入框是
                                               ;; chat-input-table，编辑区又是别的表），挂在
                                               ;; eikonal 表上会被当成「这条命令现在够不着」
                                               ;; 丢掉（实测：命令一直没跑）。global-table
                                               ;; 是各表共同的根，哪儿都够得着。
                                               :command-table global-table) ()
  "把 FRAME 上挂着的那一问问完（frame 线程）。回合线程在 ANSWER-USER-QUESTIONS 里等。"
  (let* ((frame eikonal.clim:*application-frame*)
         (pending (and (typep frame 'eikonal) (frame-user-question frame))))
    (when pending
      ;; AQ1.1：面板/重画任何一步出错，也必须把这一问按取消交回后端，
      ;; 不能停在「pending 有、answer/cancelled 都没设」的状态。
      (unwind-protect
           (handler-case
               (setf (pending-question-answer pending)
                     (answer-request-in-panel
                      frame (pending-question-request pending)
                      (pending-question-session pending)))
             (error (condition)
               (display-message "提问界面出错，按取消交回：~a" condition)
               (setf (pending-question-answer pending) nil)))
        ;; 取消也算「答完了」：等着的那个线程看到 cancelled-p 就去拒绝那一问。
        (setf (pending-question-cancelled-p pending)
              (null (pending-question-answer pending)))
        (with-noted-errors () (%advance-question-queue frame pending))))))

;;; ---------------------------------------------------------------------------
;;; 回合线程上的那一半 + 装钩子
;;; ---------------------------------------------------------------------------

(defparameter +user-question-poll-interval+ 0.2
  "等答案时多久看一次：看答案、看窗口还在不在、看这一问被没被中止。")

(defparameter +user-question-timeout+ (* 60 60)
  "等人回答的缺省上限（秒）。到点就拒掉这一问 —— 用户可能只是走开了，但回合不能永远挂着。")

(defun user-question-timeout ()
  "这一次等人回答的上限（秒）：EIKONAL_ANSWER_TIMEOUT 可改，缺省/坏值都用 +USER-QUESTION-TIMEOUT+。

设成 0 是「立刻拒绝」——无人值守（比如自举循环里开着窗口看日志）时把等待压到 0，
回合就不会停在一张没人看的卡片上。审批（approval/request）走的是同一条等待，所以
这个变量同时管「模型提问」与「工具调用要人批准」两件事。"
  (let ((value (uiop:getenv "EIKONAL_ANSWER_TIMEOUT")))
    (if (or (null value) (zerop (length value)))
        +user-question-timeout+
        (multiple-value-bind (seconds end)
            (parse-integer value :junk-allowed t)
          (if (and seconds (= end (length value)) (>= seconds 0))
              seconds
              +user-question-timeout+)))))

(defun answer-user-questions (request &optional session abort-p)
  "把 REQUEST 交给 frame 线程去问，在这儿（回合线程）等答案；答不成给 NIL。

装给 `eikonal.chat:*user-question-answerer*`。返回 NIL 时后端按「没有答案」拒绝这一问
（模型拿到工具错误，自己接着走）。

ABORT-P 是后端给的一个谓词：为真表示**这一问已经被中止**（回合被取消之类），别再等了。
界面不认识「中止」是什么东西（那是后端的事），只管问一句。"
  (let ((frame (eikonal.editor.chat:resolve-question-frame session)))
    (unless (and frame (typep frame 'eikonal))
      (return-from answer-user-questions nil))
    (unless (eq (with-noted-errors () (eikonal.clim:frame-state frame)) :enabled)
      ;; 窗口已经不在了（关掉之后 frame 会 :DISOWNED）：答不了。
      (return-from answer-user-questions nil))
    (let ((pending (%make-pending-question request session))
          (deadline (+ (get-universal-time) (user-question-timeout)))
          (show nil))
      ;; One frame, one visible question: a second turn's question waits in the
      ;; queue instead of overwriting the first (see %ADVANCE-QUESTION-QUEUE).
      (eikonal.clim.sys:with-lock-held ((frame-user-question-lock frame))
        (if (frame-user-question frame)
            (setf (frame-user-question-queue frame)
                  (nconc (frame-user-question-queue frame) (list pending)))
            (progn
              (setf (frame-user-question frame) pending)
              (setf show t))))
      ;; 从这一刻到答完为止，这回合的**正经进度为零**（人在想，机器在等）。把记号立起来，
      ;; 停滞看门狗见它为真就把计时往后推，不把有界的等待误报成卡住（见 WATCHDOG.LISP）。
      (eikonal.chat:chat-session-note-awaiting-user session t)
      (unwind-protect
           (progn
             ;; 从回合线程调：会排队，由 frame 线程的命令循环接走（见文件头）。
             (when show
               (eikonal.clim:execute-frame-command frame '(com-answer-user-question)))
             (loop
               (cond ((pending-question-answer pending)
                      (return (pending-question-answer pending)))
                     ((pending-question-cancelled-p pending)
                      (return nil))
                     ;; 后端说这一问已经中止了：别再等，并让模态框收起。
                     ((and abort-p (with-noted-errors () (funcall abort-p)))
                      (setf (pending-question-aborted-p pending) t)
                      (return nil))
                     ((> (get-universal-time) deadline)
                      (setf (pending-question-aborted-p pending) t)
                      (return nil))
                     ((not (eq (with-noted-errors () (eikonal.clim:frame-state frame)) :enabled))
                      (setf (pending-question-aborted-p pending) t)
                      (return nil))
                     (t (sleep +user-question-poll-interval+)))))
        ;; 超时/中止/关窗：把自己从队列里摘掉；若问的正是当前这一问，顺手让下一问露面。
        (%advance-question-queue frame pending)
        (eikonal.chat:chat-session-note-awaiting-user session nil)))))

;;; 装钩子：**加载时就装**（而不是等某一扇窗口建出来）—— 没有窗口时
;;; ANSWER-USER-QUESTIONS 自己会给 NIL，后端因此立刻拒掉那一问，而不是干等。
(setf eikonal.chat:*user-question-answerer* #'answer-user-questions)
