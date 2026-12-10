;;; 提问的界面：非阻塞 ASK-PANE、队列推进、超时与 ANSWER-USER-QUESTIONS。
;;; 卡片文案见 QUESTIONS.LISP。
;;;
;;; 2026-12-10：生产路径不再用同步 ACCEPTING-VALUES（CHOOSE-ONE/CHOOSE-MANY）——
;;; 它把表单画进 DOCUMENT-SURFACE-PANE，屏幕上不显示、键也到不了，frame 线程还会
;;; 停在模态读键里把整个编辑器冻住。READ-QUESTION-CHOICE / ASK-ONE-QUESTION-IN-PANEL
;;; 只剩离屏探针在用（见 dev/probes/check-question-choice.lisp），不要在界面路径上调。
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
                             &key before-read auto-submit)
  "Ask QUESTION with CLIM CHOOSE-ONE / CHOOSE-MANY; return (selected custom cancelled).

Single-select uses choose-one (plus a \"Write my own…\" entry that falls back to
READ-FREE-TEXT-QUESTION); multi-select uses choose-many with the recommended
options preselected.  PENDING supplies the abort/timeout predicate, polled by
the form through :CANCEL-PREDICATE.  AUTO-SUBMIT is the offscreen-test seam.
"
  (declare (ignore pane))
  (when before-read (funcall before-read))
  (eikonal.editor.chat:refresh-chat-transcript frame :follow t)
  (open-overlay frame :question :modal t)
  (unwind-protect
       (let* ((labels (eikonal.editor.chat:option-labels question))
              (prompt (eikonal.editor.chat:question-prompt index count question))
              (cancel (and pending
                           (lambda ()
                             (pending-question-aborted-p pending)))))
         (if (getf question :multi-select)
             (multiple-value-bind (selected cancelled)
                 (eikonal.editor.base:choose-many labels
                              :prompt prompt
                              :default (loop for label in labels
                                             for i from 0
                                             when (member i (eikonal.editor.chat:recommended-option-indices question))
                                               collect label)
                              :auto-submit auto-submit
                              :cancel-predicate cancel)
               (if cancelled
                   (values '() nil t)
                   (values selected nil nil)))
             (let ((choices (append labels (list "Write my own…"))))
               (multiple-value-bind (choice cancelled)
                   (eikonal.editor.base:choose-one choices
                               :prompt prompt
                               :default (first labels)
                               :auto-submit auto-submit
                               :cancel-predicate cancel)
                 (cond (cancelled (values '() nil t))
                       ((equal choice "Write my own…")
                        (read-free-text-question index count question
                                                 :auto-submit auto-submit))
                       (t (values (list choice) nil nil)))))))
    (with-noted-errors () (close-overlay frame :question))))

;;; ---------------------------------------------------------------------------
;;; 2026-12-10：非阻塞问答题（ASK-PANE）
;;; ---------------------------------------------------------------------------
;;;
;;; 以前这一问用同步 ACCEPTING-VALUES（CHOOSE-ONE / CHOOSE-MANY）：表单画在
;;; (EDITOR-WINDOW FRAME) —— 一块 DOCUMENT-SURFACE-PANE —— 上，而键盘焦点在迷你缓冲。
;;; 结果是屏幕上什么都不出现、键也到不了表单，frame 线程停在模态读键里，整个编辑器
;;; 跟着冻住（2026-12-10 实测：审批一问挂了五分钟，重开窗口才解开）。
;;;
;;; 现在走 ASK-PANE：挂在迷你缓冲上方 rack 里的 ACCEPT-VALUES-PANE，打开立刻返回、
;;; 把键盘焦点拿到表单上，命令循环继续跑；OK/Cancel 在 frame 线程回填。答案仍然写进
;;; PENDING-QUESTION，回合线程在 ANSWER-USER-QUESTIONS 里轮询 —— 两边接口没变。

(defparameter +question-custom-label+ "自己写…"
  "单选里的「自己写…」：选中后换一张自由文本的 ASK-PANE，不另起一问。")

(defun %question-count (pending)
  (length (getf (pending-question-request pending) :questions)))

(defun %current-question (pending)
  (let* ((questions (getf (pending-question-request pending) :questions))
         (index (pending-question-index pending)))
    (and (< index (length questions))
         (aref questions index))))

(defun %append-question-card (frame pending)
  "把这一份请求的卡片写进**提问那条**会话（只写一次；用户可能已经切了标签）。"
  (unless (pending-question-card-appended-p pending)
    (setf (pending-question-card-appended-p pending) t)
    (let ((session (pending-question-session pending)))
      (when session
        (eikonal.chat:chat-append-message
         session :assistant
         (eikonal.editor.chat:question-card-text (pending-question-request pending))
         :kind :question)
        (when (eq session (frame-chat-session frame))
          (eikonal.editor.chat:refresh-chat-transcript frame :follow t))))))

(defun %finish-question-request (frame pending &key cancelled)
  "这一份请求问完（或取消）了：定状态、叫醒回合线程、收掉浮层。
取消也算「答完了」：等着的线程看到 CANCELLED-P 就去拒绝那一问。"
  (setf (pending-question-pane-state pending) nil)
  (let ((session (pending-question-session pending))
        (answers (nreverse (pending-question-answers pending))))
    (cond
      (cancelled
       (display-message "取消这一问（模型会知道你没答）")
       (setf (pending-question-answer pending) nil
             (pending-question-cancelled-p pending) t))
      (t
       ;; `:CUSTOM` **只在真有自定义答案时才带上**：eikonal.harness 的输出 schema 说它是
       ;; 可选字符串，带成 NIL 就是 `"custom": null`，工具当场拒收（实测）。
       ;; 用户 2026-11-16（对齐 dsh web）：**选一下就是用户说了一句**。
       (setf (pending-question-answer pending)
             (list :answers (coerce answers 'vector))
             (pending-question-cancelled-p pending) nil)
       (when session
         (eikonal.chat:chat-append-message
          session :user
          (eikonal.editor.chat:question-answer-text
           (pending-question-request pending) answers))))))
  (with-noted-errors () (%advance-question-queue frame pending))
  (when (eq (pending-question-session pending) (frame-chat-session frame))
    (with-noted-errors () (eikonal.editor.chat:refresh-chat-transcript frame :follow t))))

(defun %record-question-answer (frame pending question selected custom)
  (push (list* :id (getf question :id)
               :selected (coerce selected 'vector)
               (when (and custom (plusp (length custom)))
                 (list :custom custom)))
        (pending-question-answers pending))
  (incf (pending-question-index pending))
  (%ask-next-question frame pending))

(defun %question-fields (question index count)
  "这一问的 ASK-PANE 字段：没有选项就是一个字符串；多选是每个选项一个布尔；
单选是一个 MEMBER（选项 +「自己写…」）。"
  (let ((labels (eikonal.editor.chat:option-labels question)))
    (cond
      ((null labels)
       (list (list :name :value
                   :prompt (eikonal.editor.chat:question-prompt index count question)
                   :type 'string :default "")))
      ((getf question :multi-select)
       (loop for label in labels
             for i from 0
             collect (list :name (intern (format nil "OPTION-~d" i) :keyword)
                           :prompt (format nil "~a？ " label)
                           :type :boolean
                           :default (and (member i (eikonal.editor.chat:recommended-option-indices
                                                     question))
                                         t))))
      (t
       (list (list :name :choice
                   :prompt (eikonal.editor.chat:question-prompt index count question)
                   :type `(member ,@(append labels (list +question-custom-label+)))
                   :default (first labels)))))))

(defun %ask-next-question (frame pending)
  (let ((question (%current-question pending)))
    (if (null question)
        (%finish-question-request frame pending)
        (%open-question-pane frame pending question
                             (1+ (pending-question-index pending))
                             (%question-count pending)))))

;;; ---------------------------------------------------------------------------
;;; ---------------------------------------------------------------------------
;;; 大选择框（SMEX 那种）
;;; ---------------------------------------------------------------------------
;;;
;;; 2026-12-10 用户口径：提问要「类似 smex 的那种大选择框」——整块卡片、一行一个
;;; 选项、当前行高亮、↑/↓ 挪、Enter 确认、Esc 取消（再带 1..9 直选）。
;;; 不走 ASK-PANE 的字段表单（那只有一个下拉/输入框），也不依赖点击：
;;; 浮层自己处理 KEY-PRESS-EVENT，所以它在哪儿都吃得着键。

(defconstant +question-overlay-row-height+ 34)
(defconstant +question-overlay-padding+ 14)
(defconstant +question-overlay-width-margin+ 48)

(defclass question-overlay-pane (eikonal.clim:sheet-overlay-mixin
                                 eikonal.clim:application-pane)
  ((state :initarg :state :reader question-overlay-state))
  (:default-initargs
   ;; 不透明底色 + 每次重画都整块重放（背景是 NIL 时会留下上一帧的像素）。
   ;; **不要 DISPLAY-TIME T**：那等于「每一轮事件都重画这个 pane」——鼠标在卡片上
   ;; 每动一下，frame 的 redisplay 周期就把它清掉重画一次，看起来就是一串闪烁
   ;; （2026-12-10 实测；SMEX 浮层能那么设，是因为 M-x 期间命令循环堵在 READ-GESTURE，
   ;; 根本没有 redisplay 周期在跑）。卡片只在打开、↑/↓、父窗格重画时重画。
   :background eikonal.clim:+white+
   :display-time nil
   :incremental-redisplay nil))

(defstruct (question-overlay-state (:constructor %make-question-overlay-state))
  frame pending question rows (index 0) pane previous-focus)

(defmethod eikonal.clim:handle-event ((pane question-overlay-pane)
                                      (event eikonal.clim:pointer-motion-event))
  "鼠标掠过卡片时什么都不做。

默认的 stream-pane 处理器会把 motion 变成输入手势、叫醒命令循环，进而触发一轮
redisplay —— 卡片因此被清掉重画（闪）。这里吞掉，卡片只认键盘。"
  (declare (ignore pane event))
  nil)

(defmethod eikonal.clim:handle-event ((pane question-overlay-pane)
                                      (event eikonal.clim:pointer-button-press-event))
  "卡片不做鼠标选择（↑/↓ + Enter 才选），按下也吞掉，免得唤醒命令循环重画。"
  (declare (ignore pane event))
  nil)

(defun question-overlay-title (state)
  (let ((question (question-overlay-state-question state)))
    (format nil "~@[【~a】~]~a" (getf question :header) (getf question :question))))

(defun question-overlay-row-label (row)
  (getf row :label))

(defun %question-overlay-display (frame pane)
  (declare (ignore frame))
  ;; 先清（屏幕 + 输出记录）：这个 pane 关着增量重画，INVOKE-DISPLAY-FUNCTION 不会
  ;; 替我们清，重复 redisplay 会一层层叠加旧记录。
  (eikonal.clim:window-clear pane)
  (let* ((state (question-overlay-state pane))
         (width (round (eikonal.clim:bounding-rectangle-width pane)))
         (height (round (eikonal.clim:bounding-rectangle-height pane)))
         (rows (question-overlay-state-rows state))
         (selected (question-overlay-state-index state)))
    (eikonal.clim:draw-rectangle* pane 0 0 width height
                                  :filled t :ink eikonal.clim:+white+)
    (eikonal.clim:draw-rectangle* pane 0 0 width height
                                  :filled nil :ink eikonal.clim:+light-grey+)
    (eikonal.clim:draw-text* pane (question-overlay-title state)
                             20 (+ +question-overlay-padding+ 16))
    (let ((y (+ +question-overlay-padding+ 30)))
      (loop for row in rows
            for index from 0
            do (when (= index selected)
                 (eikonal.clim:draw-rectangle* pane 10 y (- width 10) (+ y 28)
                                               :filled t
                                               :ink eikonal.clim:+light-steel-blue+))
               (eikonal.clim:draw-text* pane
                                        (format nil "~:[  ~;▸ ~]~d. ~a"
                                                (= index selected)
                                                (1+ index)
                                                (question-overlay-row-label row))
                                        22 (+ y 20))
               (incf y +question-overlay-row-height+)))
    (eikonal.clim:draw-text* pane "↑/↓ 选择 · Enter 确认 · Esc 取消"
                             20 (- height 10))))

(defmethod eikonal.clim:handle-repaint ((pane question-overlay-pane) region)
  "面板被要求重画（父窗格重画带过来的）时自己再画一遍。

CLIM 里流式 pane 没有默认的「重放输出记录」重画方法；DISPLAY-TIME 关掉之后没人会
替我们调用 display function，于是聊天区一重画，卡片就空着 —— 所以这里显式重画。
REGION 由 HANDLE-REPAINT 的 :AROUND 方法设成 medium 的裁剪区，只补受损的那块。"
  (declare (ignore region))
  (%question-overlay-display nil pane))

(defun %question-overlay-restore-focus (state)
  (let ((port (eikonal.clim:port (question-overlay-state-frame state))))
    (when (and port (question-overlay-state-previous-focus state))
      (setf (eikonal.clim:port-keyboard-input-focus port)
            (question-overlay-state-previous-focus state)))))

(defun %question-overlay-close (state)
  (let ((pane (question-overlay-state-pane state)))
    (when (and pane (eikonal.clim:sheet-parent pane))
      (eikonal.clim:sheet-disown-child (eikonal.clim:sheet-parent pane) pane))
    (with-noted-errors () (%question-overlay-restore-focus state))
    (setf (question-overlay-state-pane state) nil)
    state))

(defun %question-overlay-cancel (state)
  (let ((frame (question-overlay-state-frame state))
        (pending (question-overlay-state-pending state)))
    (%question-overlay-close state)
    (setf (pending-question-pane-state pending) nil)
    (%finish-question-request frame pending :cancelled t)))

(defun %question-overlay-choose (state)
  (let* ((row (nth (question-overlay-state-index state)
                   (question-overlay-state-rows state)))
         (kind (getf row :kind))
         (frame (question-overlay-state-frame state))
         (pending (question-overlay-state-pending state))
         (question (question-overlay-state-question state)))
    (ecase kind
      (:cancel (%question-overlay-cancel state))
      (:custom
       (%question-overlay-close state)
       (setf (pending-question-pane-state pending) nil)
       (%open-custom-question-pane frame pending question))
      (:option
       (%question-overlay-close state)
       (setf (pending-question-pane-state pending) nil)
       (%record-question-answer frame pending question
                                (list (question-overlay-row-label row)) nil)))))

(defun %question-overlay-move (state delta)
  (let* ((rows (question-overlay-state-rows state))
         (count (length rows))
         (index (mod (+ (question-overlay-state-index state) delta) count)))
    (setf (question-overlay-state-index state) index)
    (eikonal.clim:redisplay-frame-pane (question-overlay-state-frame state)
                                       (question-overlay-state-pane state)
                                       :force-p t)))

(defmethod eikonal.clim:handle-event ((pane question-overlay-pane)
                                      (event eikonal.clim:key-press-event))
  (let* ((state (question-overlay-state pane))
         (name (eikonal.clim:keyboard-event-key-name event)))
    (cond
      ((member name '(:up :kp-up) :test #'equal) (%question-overlay-move state -1))
      ((member name '(:down :kp-down) :test #'equal) (%question-overlay-move state 1))
      ((member name '(:return :enter :newline :kp-enter) :test #'equal)
       (%question-overlay-choose state))
      ((member name '(:escape :abort :cancel) :test #'equal)
       (%question-overlay-cancel state))
      ((and (characterp name) (digit-char-p name))
       (let ((n (digit-char-p name)))
         (when (<= 1 n (length (question-overlay-state-rows state)))
           (setf (question-overlay-state-index state) (1- n))
           (%question-overlay-choose state))))
      (t nil))))

(defun %open-question-overlay (frame pending question labels)
  "单选的提问：一块 SMEX 那样的大选择框（非阻塞，键由浮层自己读）。

父窗格用**卡片底下那块聊天转录 surface**，不是整帧的 vrack：REPAINT-SHEET 先画
父再画孩子，所以聊天区自己的重画（鼠标掠过、流式刷新）会把卡片一起重画；挂在 vrack
上时它是聊天 pane 的兄弟，聊天一重画就把卡片盖掉，下一次重画才补回来 —— 那就是
「鼠标掠过闪一下」（2026-12-10 实测）。"
  (let* ((parent (or (eikonal.editor.chat:chat-surface-pane frame)
                     (eikonal.editor.base:extended-command-overlay-parent frame)))
         (rows (append (loop for label in labels
                             collect (list :label label :kind :option))
                       (list (list :label +question-custom-label+ :kind :custom)
                             (list :label "取消" :kind :cancel))))
         (state (%make-question-overlay-state :frame frame
                                              :pending pending
                                              :question question
                                              :rows rows))
         (pane (eikonal.clim:make-pane 'question-overlay-pane
                                       :state state
                                       :display-function '%question-overlay-display
                                       :width 600 :height 200)))
    (setf (question-overlay-state-pane state) pane)
    (eikonal.clim:sheet-adopt-child parent pane)
    (let* ((window-width (round (eikonal.clim:bounding-rectangle-width parent)))
           (window-height (round (eikonal.clim:bounding-rectangle-height parent)))
           (width (max 240 (min (- window-width 24) 640)))
           (height (+ (* 2 +question-overlay-padding+)
                      50
                      (* +question-overlay-row-height+ (length rows))))
           (x (max 8 (round (- window-width width) 2)))
           ;; 贴着父窗格底边：父是聊天转录区时，这就是输入卡片正上方那段。
           (y (max 0 (- window-height height 8))))
      (eikonal.clim:resize-sheet pane width height)
      (eikonal.clim:move-sheet pane x y))
    (eikonal.clim:raise-sheet pane)
    (let ((port (eikonal.clim:port frame)))
      (setf (question-overlay-state-previous-focus state)
            (eikonal.clim:port-keyboard-input-focus port))
      (setf (eikonal.clim:port-keyboard-input-focus port) pane))
    (eikonal.clim:redisplay-frame-pane frame pane :force-p t)
    (setf (pending-question-pane-state pending) state)
    (%watch-question-abort frame pending state
                           (lambda () (%question-overlay-cancel state)))
    state))

(defun %open-question-pane (frame pending question index count)
  (let ((labels (eikonal.editor.chat:option-labels question)))
    (if (and labels (not (getf question :multi-select)))
        (%open-question-overlay frame pending question labels)
        (let ((state (eikonal.editor.base:ask-pane
                      (%question-fields question index count)
                      :callback
                      (lambda (result cancelled invalid)
                        (declare (ignore invalid))
                        (%question-pane-answered frame pending question result cancelled)))))
          (setf (pending-question-pane-state pending) state)
          (%watch-question-abort frame pending state
                                     (lambda ()
                                       (eikonal.editor.base:ask-pane-submit state :cancel t)))
          state))))

(defun %question-pane-answered (frame pending question result cancelled)
  (cond
    (cancelled (%finish-question-request frame pending :cancelled t))
    (t
     (let ((labels (eikonal.editor.chat:option-labels question)))
       (cond
         ((null labels)
          (%record-question-answer frame pending question '()
                                   (cdr (assoc :value result))))
         ((getf question :multi-select)
          (%record-question-answer
           frame pending question
           (loop for label in labels
                 for i from 0
                 when (cdr (assoc (intern (format nil "OPTION-~d" i) :keyword) result))
                   collect label)
           nil))
         (t
          (let ((choice (cdr (assoc :choice result))))
            (cond
              ((equal choice +question-custom-label+)
               (%open-custom-question-pane frame pending question))
              (t
               (%record-question-answer frame pending question
                                        (and choice (list choice)) nil))))))))))

(defun %open-custom-question-pane (frame pending question)
  (let ((state (eikonal.editor.base:ask-pane
                (list (list :name :value
                            :prompt (format nil "~a " (getf question :question))
                            :type 'string :default ""))
                :callback
                (lambda (result cancelled invalid)
                  (declare (ignore invalid))
                  (if cancelled
                      (%finish-question-request frame pending :cancelled t)
                      (%record-question-answer frame pending question '()
                                               (cdr (assoc :value result))))))))
    (setf (pending-question-pane-state pending) state)
    (%watch-question-abort frame pending state
                                 (lambda ()
                                   (eikonal.editor.base:ask-pane-submit state :cancel t)))
    state))

(defun %watch-question-abort (frame pending handle close)
  "回合那边（超时/打断/关窗）把 ABORTED-P 置真时，用 CLOSE 把这张框收掉。
不盯的话，回合线程一小时后才走人，界面还停在框上吃键。"
  (let ((sheet (eikonal.clim:frame-top-level-sheet frame)))
    (labels ((check ()
               (cond
                 ((not (eq (pending-question-pane-state pending) handle)) nil)
                 ((pending-question-aborted-p pending)
                  (setf (pending-question-pane-state pending) nil)
                  (funcall close))
                 (t
                  (eikonal.clim:schedule-function-event sheet #'check 0.2)))))
      (eikonal.clim:schedule-function-event sheet #'check 0.2)
      handle)))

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
  "开始问 FRAME 上挂着的那一问（frame 线程）。回合线程在 ANSWER-USER-QUESTIONS 里等。

表单是**非阻塞**的 ASK-PANE（迷你缓冲上方的 rack）：命令立刻返回，命令循环继续跑；
人点 OK/Cancel 之后回调写 PENDING-QUESTION，回合线程那一侧的轮询接口不变。"
  (let* ((frame eikonal.clim:*application-frame*)
         (pending (and (typep frame 'eikonal) (frame-user-question frame))))
    (when pending
      (unless (pending-question-session pending)
        (setf (pending-question-session pending) (frame-chat-session frame)))
      ;; AQ1.1：界面起不来的话也必须把这一问按「没有回答」交回后端，不能停在
      ;; 「pending 有、answer/cancelled 都没设」的状态。
      (handler-case
          (progn
            (%append-question-card frame pending)
            (%ask-next-question frame pending))
        ;; **别人**打断 frame 线程（eval 请求超时、全局 Stop）不是这一问的错：
        ;; 以前这两类条件被 (ERROR ...) 一起吞掉，于是「frame 线程被 eval 超时打断」
        ;; 被伪装成「用户取消了审批」（2026-12-10 实测）。原样抛回去。
        (eikonal.editor.platform:eval-timeout (condition) (error condition))
        (eikonal.editor.platform:eval-cancelled (condition) (error condition))
        (error (condition)
          (display-message "提问界面出错，按未回答交回：~a" condition)
          (%finish-question-request frame pending :cancelled t))))))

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
