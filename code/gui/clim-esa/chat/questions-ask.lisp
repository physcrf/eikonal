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
  (eikonal.editor.chat:refresh-chat-transcript frame :force-follow t)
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
     ;; 这条路径上没有 list cursor：CHOOSE-ONE / CHOOSE-MANY 读的是迷你缓冲，
     ;; `:question' 浮层在这儿只是个模态标记。以前这里对着一个**不存在的**
     ;; CURSOR 做 commit —— 每次退出都撞 unbound-variable，连带下面那句
     ;; CLOSE-OVERLAY 都跑不到，浮层就留在 frame 上吃键
     ;; （CHECK-QUESTION-CHOICE 直接报 `The variable
     ;; EIKONAL.EDITOR.CHAT::CURSOR is unbound'）。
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
          (eikonal.editor.chat:refresh-chat-transcript frame :force-follow t))))))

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
    (with-noted-errors () (eikonal.editor.chat:refresh-chat-transcript frame :force-follow t))))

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
;;; 大选择框（SMEX 那种），画在聊天 surface 自己的绘制过程里
;;; ---------------------------------------------------------------------------
;;;
;;; 2026-12-10 用户口径：提问要「类似 smex 的那种大选择框」——整块卡片、一行一个
;;; 选项、当前行高亮、↑/↓ 挪、Enter 确认、Esc 取消（再带 1..9 直选）。
;;;
;;; **为什么不是一块独立的浮层 pane**：转录区是 DOCUMENT-SURFACE-PANE，:DISPLAY-TIME T，
;;; 每个事件（包括鼠标掠过）都会重画一遍；独立 pane 是它的孩子/兄弟，被盖掉之后要等
;;; 下一次 damage 重画才补回来 —— 用户看到的就是闪。现在卡片走 surface 的
;;; OVERLAY-PAINTER：和正文、光标同一次绘制，盖不掉、也不用补。

(defconstant +question-overlay-row-height+ 34)
(defconstant +question-overlay-padding+ 14)
(defconstant +question-overlay-margin+ 16)
(defconstant +question-overlay-header-height+ 34
  "标题区高度：header（小字）+ question（粗体）同行，垂直居中。")
(defconstant +question-overlay-footer-height+ 28
  "底部键盘提示区高度。")
(defconstant +question-overlay-radius+ 12
  "选择框卡片的圆角半径。")
(defconstant +question-overlay-shadow+ 3
  "浮层伪阴影向右下偏移的像素数；也用于扩大重画矩形。")
(defconstant +question-overlay-badge-size+ 20
  "序号徽标/复选框的方形边长。")
(defconstant +question-overlay-description-row-height+ 48
  "带说明的选项行高（标签一行 + 说明一行）。")
(defconstant +question-overlay-description-top+ 4)
(defconstant +question-overlay-description-label-height+ 24)
(defconstant +question-overlay-description-height+ 18)

(defun %question-overlay-ink (face attribute fallback)
  "取主题 FACE 的 ATTRIBUTE 颜色；主题/face 不可用时用 FALLBACK。"
  (or (with-noted-errors () (eikonal.theme:face-ink face attribute nil))
      fallback))

(defun %question-overlay-style (scale &optional (face :roman))
  "选择框里的界面文字：比例无衬线、字号按 *UI-FONT-SIZE* 缩放。"
  (eikonal.clim:make-text-style
   :ui face (max 8 (round (* scale eikonal.editor.base:*ui-font-size*)))))

(defun %question-overlay-string-width (pane string style)
  (or (with-noted-errors ()
        (eikonal.clim:stream-string-width pane string :text-style style))
      0))

(defun %question-overlay-baseline (pane style top height)
  "在 TOP/HEIGHT 的盒子里垂直居中 STYLE 文本的基线。"
  (let ((ascent (or (with-noted-errors ()
                      (eikonal.clim:text-style-ascent style pane))
                    0))
        (descent (or (with-noted-errors ()
                       (eikonal.clim:text-style-descent style pane))
                     0)))
    (+ top (max 0 (/ (- height (+ ascent descent)) 2)) ascent)))

(defun %question-overlay-fit-text (pane text style max-width)
  "按像素宽度截断 TEXT（CJK 也按真实宽度），放不下时末尾加 …。"
  (let ((text (or text ""))
        (max-width (max 0 max-width)))
    (if (or (zerop (length text))
            (<= (%question-overlay-string-width pane text style) max-width))
        text
        (let ((ellipsis "…")
              (ellipsis-width (%question-overlay-string-width pane "…" style)))
          (loop with limit = (max 0 (- max-width ellipsis-width))
                with end = 0
                while (< end (length text))
                for candidate = (subseq text 0 (1+ end))
                while (<= (%question-overlay-string-width pane candidate style) limit)
                do (incf end)
                finally (return
                         (if (zerop end)
                             ""
                             (concatenate 'string
                                          (subseq text 0 end) ellipsis))))))))

(defun %question-overlay-fill-rounded (pane x1 y1 x2 y2 radius ink)
  (when (and (plusp (- x2 x1)) (plusp (- y2 y1)))
    (eikonal.clim.extensions:draw-rounded-rectangle*
     pane x1 y1 x2 y2
     :radius (max 0 (min radius (floor (min (- x2 x1) (- y2 y1)) 2)))
     :filled t :ink ink)))

(defun %question-overlay-stroke-rounded (pane x1 y1 x2 y2 radius ink)
  (when (and (plusp (- x2 x1)) (plusp (- y2 y1)))
    (eikonal.clim.extensions:draw-rounded-rectangle*
     pane x1 y1 x2 y2
     :radius (max 0 (min radius (floor (min (- x2 x1) (- y2 y1)) 2)))
     :filled nil :line-thickness 1 :ink ink)))

(defstruct (question-overlay-state (:constructor %make-question-overlay-state))
  frame pending question rows cursor picker pane multi-select-p)

(defun question-overlay-title (state)
  (let ((question (question-overlay-state-question state)))
    (format nil "~@[【~a】~]~a" (getf question :header) (getf question :question))))

(defun question-overlay-row-label (row)
  (getf row :label))

(defun question-overlay-row-display-label (row)
  "画在选项行上的标签：推荐后缀已拆掉，答回去仍用 ROW 的 :LABEL。"
  (or (getf row :display-label) (getf row :label)))

(defun %question-overlay-height (state)
  (+ (* 2 +question-overlay-padding+)
     +question-overlay-header-height+
     (eikonal.focus:picker-total-height (question-overlay-state-picker state))
     +question-overlay-footer-height+))

(defun %question-overlay-card-y (state pane-height)
  (max 0 (- (round pane-height) (%question-overlay-height state) 8)))

(defun %question-overlay-card-width (pane)
  (- (round (eikonal.clim:bounding-rectangle-width pane))
     (* 2 +question-overlay-margin+)))

(defun %question-overlay-row-rect (pane state index)
  "一行在 PANE 坐标里的矩形（与 %QUESTION-OVERLAY-DRAW-CARD 同一份几何）。"
  (let* ((picker (question-overlay-state-picker state))
         (width (%question-overlay-card-width pane))
         (x +question-overlay-margin+)
         (y (%question-overlay-card-y
             state (eikonal.clim:bounding-rectangle-height pane)))
         (top (+ y +question-overlay-padding+
                 +question-overlay-header-height+
                 (eikonal.focus:picker-row-offset picker index))))
    (eikonal.clim:make-bounding-rectangle x top (+ x width)
                                          (+ top (eikonal.focus:picker-index-row-height
                                                  picker index)))))

(defun %question-overlay-repaint-row (state index)
  "只重画一行（FM1.2：移动/勾选不整块重画转录区）。"
  (let ((pane (question-overlay-state-pane state)))
    (when (and pane index (eikonal.clim:sheet-grafted-p pane))
      (eikonal.editor.surface:document-surface-repaint-rect
       pane (%question-overlay-row-rect pane state index)))))

(defun %question-overlay-current-index (state)
  (let ((cursor (question-overlay-state-cursor state)))
    (and cursor
         (eikonal.focus:location-position
          (eikonal.focus:cursor-location cursor)))))

(defun %question-overlay-draw-card (pane state pane-height)
  "把卡片画在 PANE 视口底部（坐标是窗格坐标，不随滚动）。"
  (let* ((width (%question-overlay-card-width pane))
         (rows (question-overlay-state-rows state))
         (picker (question-overlay-state-picker state))
         (cursor (question-overlay-state-cursor state))
         (height (%question-overlay-height state))
         (x +question-overlay-margin+)
         (y (%question-overlay-card-y state pane-height))
         (right (+ x width))
         (bottom (+ y height))
         (selected (and cursor
                        (eikonal.focus:location-position (eikonal.focus:cursor-location cursor))))
         (marks (and cursor (eikonal.focus:cursor-marks cursor)))
         (multi (question-overlay-state-multi-select-p state))
         (question (question-overlay-state-question state))
         (card-bg (%question-overlay-ink :choice-card :background
                                         eikonal.clim:+white+))
         (card-border (%question-overlay-ink :choice-card-border :foreground
                                             (eikonal.clim:make-gray-color 0.88)))
         (selected-bg (%question-overlay-ink :choice-selected :background
                                             (eikonal.clim:make-gray-color 0.94)))
         (selected-border (%question-overlay-ink :choice-selected-border :foreground
                                                 (eikonal.clim:make-gray-color 0.70)))
         (badge-bg (%question-overlay-ink :choice-badge :background
                                          (eikonal.clim:make-gray-color 0.95)))
         (badge-fg (%question-overlay-ink :choice-badge-fg :foreground
                                          (eikonal.clim:make-gray-color 0.35)))
         (chip-bg (%question-overlay-ink :choice-chip :background
                                         (eikonal.clim:make-gray-color 0.93)))
         (chip-fg (%question-overlay-ink :choice-chip-fg :foreground
                                         eikonal.clim:+blue+))
         (accent (%question-overlay-ink :accent :foreground eikonal.clim:+blue+))
         (title-ink (%question-overlay-ink :default :foreground
                                           eikonal.clim:+black+))
         (muted-ink (%question-overlay-ink :shadow :foreground
                                           (eikonal.clim:make-gray-color 0.45)))
         (title-style (%question-overlay-style 1.15 :bold))
         (label-style (%question-overlay-style 1.0))
         (description-style (%question-overlay-style 0.80))
         (small-style (%question-overlay-style 0.80 :bold)))
    ;; 浮层：右下 3px 的预混合伪阴影，再画卡片本体和 1px 圆角细边。
    (when (> width (+ +question-overlay-radius+ 8))
      (%question-overlay-fill-rounded
       pane (+ x 2) (+ y 3) (+ right 3) (+ bottom 3)
       +question-overlay-radius+
       (%question-overlay-ink :overlay-shadow :background
                              (eikonal.clim:make-gray-color 0.90))))
    (%question-overlay-fill-rounded pane x y right bottom
                                    +question-overlay-radius+ card-bg)
    (%question-overlay-stroke-rounded pane x y right bottom
                                      +question-overlay-radius+ card-border)
    ;; 标题区：header（小字、次要墨色）和 question（粗体）同行。
    (let* ((header (getf question :header))
           (title (or (getf question :question) ""))
           (header-x (+ x +question-overlay-padding+))
           (header-top (+ y +question-overlay-padding+))
           (baseline (%question-overlay-baseline
                      pane title-style header-top
                      +question-overlay-header-height+)))
      (when (and header (plusp (length header)))
        (let ((header-text (format nil "~a" header)))
          (eikonal.clim:draw-text* pane header-text header-x baseline
                                   :text-style small-style :ink muted-ink)
          (setf header-x (+ header-x
                            (%question-overlay-string-width
                             pane header-text small-style)
                            8))))
      (let ((title (%question-overlay-fit-text
                    pane title title-style
                    (- right +question-overlay-padding+ header-x))))
        (eikonal.clim:draw-text* pane title header-x baseline
                                 :text-style title-style :ink title-ink)))
    ;; 选项行：圆角选中 pill、序号徽标/复选框、标签与「推荐」chip。
    (let ((row-start (+ y +question-overlay-padding+
                        +question-overlay-header-height+)))
      (loop for row in rows
            for index from 0
            for row-height = (eikonal.focus:picker-index-row-height picker index)
            for row-top = (+ row-start
                             (eikonal.focus:picker-row-offset picker index))
            for row-bottom = (+ row-top row-height)
            for description = (getf row :description)
            for has-description = (and description (plusp (length description)))
            for label-top = (+ row-top
                               (if has-description
                                   +question-overlay-description-top+
                                   0))
            for label-height = (if has-description
                                   +question-overlay-description-label-height+
                                   row-height)
            for baseline = (%question-overlay-baseline
                            pane label-style label-top label-height)
            for kind = (getf row :kind)
            for marked = (and multi (member index marks))
            for recommended = (and (eq kind :option) (getf row :recommended))
            do
            (when (= index selected)
              (%question-overlay-fill-rounded
               pane (+ x 6) (+ row-top 2) (- right 6) (- row-bottom 2)
               8 selected-bg)
              (%question-overlay-stroke-rounded
               pane (+ x 6) (+ row-top 2) (- right 6) (- row-bottom 2)
               8 selected-border))
            (let* ((content-x (+ x +question-overlay-padding+))
                   (badge-x content-x)
                   (badge-y (+ label-top
                               (/ (- label-height +question-overlay-badge-size+) 2)))
                   (label-x (+ content-x +question-overlay-badge-size+ 10)))
              (if (and multi (eq kind :option))
                  (let* ((box 16)
                         (bx (+ badge-x (/ (- +question-overlay-badge-size+ box) 2)))
                         (by (+ label-top (/ (- label-height box) 2))))
                    (%question-overlay-fill-rounded
                     pane bx by (+ bx box) (+ by box) 4
                     (if marked accent card-bg))
                    (%question-overlay-stroke-rounded
                     pane bx by (+ bx box) (+ by box) 4
                     (if marked accent badge-fg))
                    (when marked
                      (eikonal.editor.base:draw-ui-icon
                       pane :check (+ bx 2) (+ by 2) (- box 4) :ink card-bg)))
                  (let* ((glyph (format nil "~d" (1+ index)))
                         (badge-style (%question-overlay-style 0.78 :bold))
                         (glyph-width (%question-overlay-string-width
                                       pane glyph badge-style))
                         (glyph-baseline (%question-overlay-baseline
                                          pane badge-style badge-y
                                          +question-overlay-badge-size+)))
                    (%question-overlay-fill-rounded
                     pane badge-x badge-y
                     (+ badge-x +question-overlay-badge-size+)
                     (+ badge-y +question-overlay-badge-size+) 4 badge-bg)
                    (eikonal.clim:draw-text*
                     pane glyph
                     (+ badge-x
                        (max 0 (round (- +question-overlay-badge-size+
                                         glyph-width)
                                      2)))
                     glyph-baseline :text-style badge-style :ink badge-fg)))
              (let* ((row-right (- right +question-overlay-padding+))
                     (chip-text (and recommended "推荐"))
                     (chip-style (%question-overlay-style 0.75 :bold))
                     (chip-width (and chip-text
                                      (+ (%question-overlay-string-width
                                          pane chip-text chip-style)
                                         8)))
                     (chip-space (if chip-text (+ chip-width 8) 0))
                     (label (%question-overlay-fit-text
                             pane (question-overlay-row-display-label row)
                             label-style
                             (- row-right label-x chip-space))))
                (eikonal.clim:draw-text* pane label label-x baseline
                                         :text-style label-style :ink title-ink)
                (when has-description
                  (eikonal.clim:draw-text*
                   pane (%question-overlay-fit-text
                         pane description description-style
                         (max 0 (- row-right label-x)))
                   label-x
                   (%question-overlay-baseline
                    pane description-style
                    (+ row-top +question-overlay-description-top+
                       +question-overlay-description-label-height+)
                    +question-overlay-description-height+)
                   :text-style description-style :ink muted-ink))
                (when chip-text
                  (let* ((chip-x (+ label-x
                                    (%question-overlay-string-width
                                     pane label label-style)
                                    8))
                         (chip-height 16)
                         (chip-y (+ label-top
                                    (round (- label-height chip-height) 2))))
                    (when (<= (+ chip-x chip-width) row-right)
                      (%question-overlay-fill-rounded
                       pane chip-x chip-y (+ chip-x chip-width)
                       (+ chip-y chip-height) 4 chip-bg)
                      (eikonal.clim:draw-text*
                       pane chip-text (+ chip-x 4)
                       (%question-overlay-baseline
                        pane chip-style chip-y chip-height)
                       :text-style chip-style :ink chip-fg))))))))
    ;; 底部提示：多选多一条「空格 勾选」。
    (let* ((hint (if multi
                     "↑/↓ 选择   空格 勾选   Enter 确认   Esc 取消"
                     "↑/↓ 选择   Enter 确认   Esc 取消"))
           (hint-style (%question-overlay-style 0.78))
           (hint-x (+ x +question-overlay-padding+))
           (hint-top (- bottom +question-overlay-padding+
                        +question-overlay-footer-height+))
           (baseline (%question-overlay-baseline
                      pane hint-style hint-top
                      +question-overlay-footer-height+)))
      (eikonal.clim:draw-text*
       pane (%question-overlay-fit-text
             pane hint hint-style
             (- right +question-overlay-padding+ hint-x))
       hint-x baseline :text-style hint-style :ink muted-ink))))

(defun %question-overlay-card-rect (pane state)
  "卡片在 PANE 坐标里占的那块，夹到可视区内；看不见就 NIL。

与 `%QUESTION-OVERLAY-DRAW-CARD` 同一份几何：窗格底部一张整宽卡片。"
  (let* ((pane-width (round (eikonal.clim:bounding-rectangle-width pane)))
         (pane-height (round (eikonal.clim:bounding-rectangle-height pane)))
         (x +question-overlay-margin+)
         (width (%question-overlay-card-width pane))
         (y (%question-overlay-card-y state pane-height))
         (height (%question-overlay-height state))
         ;; 重画矩形要连右下 3px 的伪阴影一起盖住，否则关框/换选会留下阴影残条。
         (left (max 0 (- x +question-overlay-shadow+)))
         (top (max 0 (- y +question-overlay-shadow+)))
         (right (min pane-width (+ x width +question-overlay-shadow+)))
         (bottom (min pane-height (+ y height +question-overlay-shadow+))))
    (when (and (< left right) (< top bottom))
      (eikonal.clim:make-bounding-rectangle left top right bottom))))

(defun %question-overlay-repaint (state)
  "只重画卡片那一块（用户 2026-12-13 报「弹出选择框卡顿」）。

原来这里是 `REDISPLAY-FRAME-PANE :FORCE-P T` —— 整段转录区重画，真窗口量到
**128 ms**（1700+ records，间隔 4 倍限流后仍 504 ms 一次）。弹框那一瞬要占满 frame
线程，人已经开始按方向键了，键全排在后面。卡片是 surface 的 OVERLAY-PAINTER，和正文
同一次绘制，所以重画卡片矩形就够（同 `%QUESTION-OVERLAY-REPAINT-ROW` 的口径）。"
  (let ((pane (question-overlay-state-pane state)))
    (when (and pane (eikonal.clim:sheet-grafted-p pane))
      (let ((rect (%question-overlay-card-rect pane state)))
        (when rect
          (eikonal.editor.surface:document-surface-repaint-rect pane rect))))))

(defun %question-overlay-close (state)
  ;; LET*：RECT 的初始值要读前面刚绑的 PANE（也是 CARD-RECT 的唯一输入）。
  ;; 原来写成 LET，PANE 在 RECT 的初始化式里还是**自由变量**，每次确认/取消
  ;; 都在这里撞 UNBOUND-VARIABLE（`The variable ...PANE is unbound`），
  ;; CLOSE-OVERLAY 跑不到：卡片留在屏上、以后每个键都继续报错，用户看到的就是
  ;; 「选择框卡住、按 Enter 没反应」。2026-12-14 实测 / 探针 check-question-focus。
  (let* ((pane (question-overlay-state-pane state))
         (frame (question-overlay-state-frame state))
         (cursor (question-overlay-state-cursor state))
         ;; 卡片那块矩形要在摘掉 painter 之前算：摘了之后它就只是屏幕上的脏像素。
         (rect (and pane
                    (eikonal.clim:sheet-grafted-p pane)
                    (%question-overlay-card-rect pane state))))
    (when pane
      (with-noted-errors ()
        (setf (eikonal.editor.surface:document-surface-overlay-painter pane) nil)))
    ;; FM1.2：关闭走 binding 的 (to nil) transition；port focus 由事务恢复，
    ;; 不再用 state 里的 previous-focus 快照。
    ;; 先摘 overlay 再关 binding：question-focus-close 会重画底层 caret 窗格，
    ;; 那时 caret-shown-p 必须已经看不到 modal。
    (when (and cursor
               (eikonal.focus:cursor-transaction-active-p cursor))
      (with-noted-errors () (eikonal.focus:cursor-commit cursor)))
    (with-noted-errors () (close-overlay frame :question))
    (with-noted-errors () (question-focus-close frame))
    ;; painter 摘掉之后卡片那块的像素还是卡片；只重画那一块（整段重画见
    ;; `%QUESTION-OVERLAY-REPAINT` 的注释），补出底下的正文。
    (when (and pane rect (eikonal.clim:sheet-grafted-p pane))
      (with-noted-errors ()
        (eikonal.editor.surface:document-surface-repaint-rect pane rect)))
    (setf (question-overlay-state-pane state) nil)
    state))

(defun %question-overlay-cancel (state)
  (let ((frame (question-overlay-state-frame state))
        (pending (question-overlay-state-pending state))
        (cursor (question-overlay-state-cursor state)))
    (when (and cursor
               (eikonal.focus:cursor-transaction-active-p cursor))
      (eikonal.focus:cursor-rollback cursor))
    (%question-overlay-close state)
    (setf (pending-question-pane-state pending) nil)
    (%finish-question-request frame pending :cancelled t)))

(defun question-overlay-current-row (state)
  "cursor 当前行的 plist；空列表给 NIL。"
  (let* ((cursor (question-overlay-state-cursor state))
         (location (and cursor (eikonal.focus:cursor-location cursor)))
         (index (and location (eikonal.focus:location-position location))))
    (and index (nth index (question-overlay-state-rows state)))))

(defun %question-overlay-toggle-mark (state)
  "多选：把 cursor 当前行的勾选状态翻一下（只有 :option 行可勾）。"
  (let* ((cursor (question-overlay-state-cursor state))
         (location (and cursor (eikonal.focus:cursor-location cursor)))
         (index (and location (eikonal.focus:location-position location)))
         (row (and index (nth index (question-overlay-state-rows state)))))
    (when (and cursor index (eq :option (getf row :kind)))
      (eikonal.focus:cursor-select
       cursor
       (eikonal.focus:make-select-operation :kind :mark :position index))
      (%question-overlay-repaint-row state index)
      t)))

(defun %question-overlay-confirm (state)
  "多选确认：把勾选的行按顺序变成答案；没勾就是空答案（与 ask-pane 允许空一致）。"
  (let* ((cursor (question-overlay-state-cursor state))
         (marks (and cursor (eikonal.focus:cursor-marks cursor)))
         (rows (question-overlay-state-rows state))
         (selected (loop for row in rows
                         for index from 0
                         when (and (eq :option (getf row :kind))
                                   (member index marks))
                           collect (question-overlay-row-label row)))
         (frame (question-overlay-state-frame state))
         (pending (question-overlay-state-pending state))
         (question (question-overlay-state-question state)))
    (%question-overlay-close state)
    (setf (pending-question-pane-state pending) nil)
    (%record-question-answer frame pending question selected nil)))

(defun %question-overlay-choose (state)
  (let* ((row (question-overlay-current-row state))
         (kind (and row (getf row :kind)))
         (frame (question-overlay-state-frame state))
         (pending (question-overlay-state-pending state))
         (question (question-overlay-state-question state))
         (multi (question-overlay-state-multi-select-p state)))
    (cond
      ((null row) nil)
      ((eq kind :cancel) (%question-overlay-cancel state))
      ((and multi (eq kind :confirm)) (%question-overlay-confirm state))
      ((and multi (eq kind :option)) (%question-overlay-toggle-mark state))
      ((eq kind :custom)
       (%question-overlay-close state)
       (setf (pending-question-pane-state pending) nil)
       (%open-custom-question-pane frame pending question))
      ((eq kind :option)
       (%question-overlay-close state)
       (setf (pending-question-pane-state pending) nil)
       (%record-question-answer frame pending question
                                (list (question-overlay-row-label row)) nil)))))

(defun %question-overlay-move (state delta)
  "↑/↓ 是 cursor 操作；wrap 由 LIST-NAVIGABLE 的 WRAP-P 负责。"
  (let* ((cursor (question-overlay-state-cursor state))
         (location (and cursor (eikonal.focus:cursor-location cursor)))
         (navigable (and location (eikonal.focus:location-navigable location)))
         (count (and navigable
                     (length (eikonal.focus:list-navigable-rows navigable)))))
    (when (and cursor navigable (plusp (or count 0)))
      (let ((old (%question-overlay-current-index state))
            (picker (question-overlay-state-picker state))
            (scroll-before (eikonal.focus:picker-model-scroll
                            (question-overlay-state-picker state))))
        (eikonal.focus:cursor-move
         cursor
         (eikonal.focus:make-move-operation
          :unit :item
          :direction (if (minusp delta) :prev :next)
          :count (abs delta)))
        (eikonal.focus:picker-ensure-cursor-visible picker)
        (let ((new (%question-overlay-current-index state)))
          (if (/= scroll-before
                  (eikonal.focus:picker-model-scroll picker))
              ;; 视口动了：整块（滚动后每行 y 都变）。
              (%question-overlay-repaint state)
              (progn
                (unless (eql old new)
                  (%question-overlay-repaint-row state old)
                  (%question-overlay-repaint-row state new)))))))))

(defun %question-overlay-key (state event)
  "吃一个按键；不是选择键就什么都不做（返回 NIL）。"
  (let ((name (eikonal.clim:keyboard-event-key-name event)))
    (cond
      ((member name '(:up :kp-up) :test #'equal) (%question-overlay-move state -1) t)
      ((member name '(:down :kp-down) :test #'equal) (%question-overlay-move state 1) t)
      ((member name '(:return :enter :newline :kp-enter) :test #'equal)
       (if (question-overlay-state-multi-select-p state)
           (%question-overlay-confirm state)
           (%question-overlay-choose state))
       t)
      ((member name '(:escape :abort :cancel) :test #'equal)
       (%question-overlay-cancel state) t)
      ((or (equal name :space)
           (and (characterp name) (char= name #\Space)))
       (when (question-overlay-state-multi-select-p state)
         (%question-overlay-toggle-mark state))
       t)
      ((and (characterp name) (digit-char-p name))
       (let ((n (digit-char-p name)))
         (if (question-overlay-state-multi-select-p state)
             (progn
               (let ((old (%question-overlay-current-index state)))
                 (eikonal.focus:cursor-jump
                  (question-overlay-state-cursor state)
                  (eikonal.focus:make-location
                   :navigable (eikonal.focus:location-navigable
                               (eikonal.focus:cursor-location
                                (question-overlay-state-cursor state)))
                   :position (1- n)
                   :revision 0))
                 (%question-overlay-repaint-row state old))
               (%question-overlay-toggle-mark state)
               t)
             (let ((action (eikonal.focus:list-cursor-activate-at
                            (question-overlay-state-cursor state) (1- n))))
               (when action
                 (%question-overlay-choose state)
                 t)))))
      (t nil))))

(defun %question-overlay-click (state x y)
  "点卡片：命中行就选/勾，点卡片外吞掉（模态不把点击漏给正文）。

返回 T 表示消费；卡片几何与 %QUESTION-OVERLAY-DRAW-CARD 同一份。
"
  (let* ((pane (question-overlay-state-pane state))
         (width (%question-overlay-card-width pane))
         (card-x +question-overlay-margin+)
         (card-y (%question-overlay-card-y
                  state (eikonal.clim:bounding-rectangle-height pane)))
         (height (%question-overlay-height state)))
    (if (not (and (<= card-x x (+ card-x width))
                  (<= card-y y (+ card-y height))))
        t
        (let* ((picker (question-overlay-state-picker state))
               (local-y (- y card-y
                           +question-overlay-padding+
                           +question-overlay-header-height+))
               (index (and (>= local-y 0)
                           (eikonal.focus:picker-row-at-y picker local-y)))
               (cursor (question-overlay-state-cursor state))
               (old (%question-overlay-current-index state)))
          (when index
            (eikonal.focus:cursor-jump
             cursor
             (eikonal.focus:make-location
              :navigable (eikonal.focus:picker-model-navigable picker)
              :position index
              :revision 0))
            (%question-overlay-repaint-row state old)
            (if (question-overlay-state-multi-select-p state)
                (let ((row (nth index (question-overlay-state-rows state))))
                  (if (eq :option (getf row :kind))
                      (%question-overlay-toggle-mark state)
                      (%question-overlay-choose state)))
                (%question-overlay-choose state)))
          t))))

(defun %question-overlay-hover (state x y)
  "指针移到卡片上时，把高亮行跟到指针所在的行；只重画旧/新两行。"
  (let* ((pane (question-overlay-state-pane state))
         (width (and pane (%question-overlay-card-width pane)))
         (card-x +question-overlay-margin+)
         (card-y (and pane
                      (%question-overlay-card-y
                       state (eikonal.clim:bounding-rectangle-height pane))))
         (height (%question-overlay-height state)))
    (when (and pane
               (<= card-x x (+ card-x width))
               (<= card-y y (+ card-y height)))
      (let* ((picker (question-overlay-state-picker state))
             (local-y (- y card-y
                         +question-overlay-padding+
                         +question-overlay-header-height+))
             (index (and (>= local-y 0)
                         (eikonal.focus:picker-row-at-y picker local-y)))
             (cursor (question-overlay-state-cursor state))
             (old (%question-overlay-current-index state)))
        (when (and index (not (eql index old)))
          (eikonal.focus:cursor-jump
           cursor
           (eikonal.focus:make-location
            :navigable (eikonal.focus:picker-model-navigable picker)
            :position index
            :revision 0))
          (%question-overlay-repaint-row state old)
          (%question-overlay-repaint-row state index)
          t)))))

(defmethod eikonal.clim:handle-event ((pane chat-transcript-surface-pane)
                                      (event eikonal.clim:pointer-motion-event))
  "问答开着时，指针移动也把高亮行跟到指针所在行（卡片仍是模态）。"
  (let* ((frame (ignore-errors (eikonal.clim:pane-frame pane)))
         (pending (and (typep frame 'eikonal) (frame-user-question frame)))
         (state (and pending (pending-question-pane-state pending))))
    (if (and state (typep state 'question-overlay-state))
        (progn
          (%question-overlay-hover state
                                   (eikonal.clim:pointer-event-x event)
                                   (eikonal.clim:pointer-event-y event))
          t)
        (if (next-method-p) (call-next-method) nil))))

(defmethod eikonal.clim:handle-event ((pane chat-transcript-surface-pane)
                                      (event eikonal.clim:pointer-button-press-event))
  "问答开着时，点卡片选行；点卡片外也不让点击漏到正文（模态 :ignore）。"
  (let* ((frame (ignore-errors (eikonal.clim:pane-frame pane)))
         (pending (and (typep frame 'eikonal) (frame-user-question frame)))
         (state (and pending (pending-question-pane-state pending))))
    (if (and state (typep state 'question-overlay-state))
        (progn
          (%question-overlay-click state
                                   (eikonal.clim:pointer-event-x event)
                                   (eikonal.clim:pointer-event-y event))
          t)
        (if (next-method-p) (call-next-method) nil))))

(defmethod eikonal.clim:handle-event ((pane eikonal.editor.surface:document-surface-pane)
                                      (event eikonal.clim:key-press-event))
  "问答开着时，任何文档窗格的键先交给选择框（模态不靠 port focus）。

原来只接 CHAT-TRANSCRIPT-SURFACE-PANE：用户点过输入框之后键盘焦点就落在输入框上，
Enter 进了空输入框，卡片对它是聋的（用户 2026-12-11 报「按 Enter 一点反应都没有」）。
窗格的公共父类是 DOCUMENT-SURFACE-PANE，所以输入框、编辑窗格也一样转发；问答没开
（FRAME-USER-QUESTION 为 NIL）或者键不归选择框时，一个键都不碰，照旧 CALL-NEXT-METHOD。"
  (let* ((frame (ignore-errors (eikonal.clim:pane-frame pane)))
         (pending (and (typep frame 'eikonal) (frame-user-question frame)))
         (state (and pending (pending-question-pane-state pending))))
    (if (and state (typep state 'question-overlay-state)
             (%question-overlay-key state event))
        t
        (if (next-method-p) (call-next-method) nil))))

(defun %open-question-overlay (frame pending question labels)
  "单选的提问：一块 SMEX 那样的大选择框（非阻塞，键由转录区转发）。

FM1.2：行/选择状态是 EIKONAL.FOCUS 的 list cursor + picker；键盘归属是
:question modal binding（event-target = 转录像格），不再直接 setf port focus。"
  (let* ((pane (eikonal.editor.chat:chat-surface-pane frame))
         (multi (getf question :multi-select))
         (recommended (recommended-option-indices question))
         (descriptions (option-descriptions question))
         (rows (if multi
                   (append (loop for label in labels
                                 for option-index from 0
                                 collect (multiple-value-bind
                                             (display-label recommended-p)
                                             (parse-recommended-label label)
                                           (declare (ignore recommended-p))
                                           (list :label label
                                                 :display-label display-label
                                                 :description
                                                 (nth option-index descriptions)
                                                 :kind :option
                                                 :recommended
                                                 (not (null (member option-index
                                                                    recommended))))))
                           (list (list :label "确认" :kind :confirm)
                                 (list :label "取消" :kind :cancel)))
                   (append (loop for label in labels
                                 for option-index from 0
                                 collect (multiple-value-bind
                                             (display-label recommended-p)
                                             (parse-recommended-label label)
                                           (declare (ignore recommended-p))
                                           (list :label label
                                                 :display-label display-label
                                                 :description
                                                 (nth option-index descriptions)
                                                 :kind :option
                                                 :recommended
                                                 (not (null (member option-index
                                                                    recommended))))))
                           (list (list :label +question-custom-label+ :kind :custom)
                                 (list :label "取消" :kind :cancel)))))
         (list-rows (coerce (loop for row in rows
                                  for index from 0
                                  collect (eikonal.focus:make-list-row
                                           :label (getf row :label)
                                           :kind (getf row :kind)
                                           :source-index index))
                            'vector))
         (navigable (eikonal.focus:make-list-navigable :rows list-rows
                                                       :wrap-p t))
         (row-height
           (lambda (list-row)
             (let* ((index (or (eikonal.focus:list-row-source-index list-row) 0))
                    (row (nth index rows))
                    (description (getf row :description)))
               (if (and description (plusp (length description)))
                   +question-overlay-description-row-height+
                   +question-overlay-row-height+))))
         (viewport-height
           (loop for row in rows
                 sum (if (and (getf row :description)
                              (plusp (length (getf row :description))))
                         +question-overlay-description-row-height+
                         +question-overlay-row-height+)))
         (cursor (make-instance 'eikonal.focus:list-cursor
                                :location (eikonal.focus:make-location
                                           :navigable navigable
                                           :position 0
                                           :revision 0)))
         (picker (eikonal.focus:make-picker-model
                  :source navigable
                  :cursor cursor
                  :row-height row-height
                  :viewport-height viewport-height
                  :width 400))
         (state (%make-question-overlay-state :frame frame
                                              :pending pending
                                              :question question
                                              :rows rows
                                              :cursor cursor
                                              :picker picker
                                              :pane pane
                                              :multi-select-p multi)))
    ;; 多选预选推荐项（与 ask-pane 的 :default 一致）。
    (when multi
      (dolist (index (recommended-option-indices question))
        (push index (eikonal.focus:cursor-marks cursor))))
    (unless pane
      (return-from %open-question-overlay nil))
    (setf (eikonal.editor.surface:document-surface-overlay-painter pane)
          (lambda (surface layout draw-y scroll pane-height)
            (declare (ignore layout draw-y scroll))
            (%question-overlay-draw-card surface state pane-height)))
    ;; 浮层栈与 binding 栈一起开：C17/覆盖层生命周期要能看到 :question。
    ;;
    ;; **不给 :PANE**：这张卡片不是一块独立的 sheet，而是转录 surface 的
    ;; OVERLAY-PAINTER（和正文同一次绘制）。传 PANE 会让 OVERLAY-LAYER 把
    ;; 转录区当成独立浮层，在 OPEN-OVERLAY/CLOSE-OVERLAY 以及每次别的窗格重画后
    ;; 都 `REDISPLAY-FRAME-PANE :FORCE-P T` 整段转录区 —— 实测一次 128ms
    ;; （1670 records），弹框/关框都卡；卡片本身只需 `%QUESTION-OVERLAY-REPAINT`
    ;; 重画卡片矩形。浮层栈仍记 :question（C17 生命周期、模态焦点恢复都不受影响）。
    (open-overlay frame :question :modal t)
    ;; 唯一写点：binding 的 event-target；打开是 modal push，关闭是 (to nil)。
    (question-focus-open frame cursor :pane pane)
    (setf (pending-question-pane-state pending) state)
    (%watch-question-abort frame pending state
                           (lambda () (%question-overlay-cancel state)))
    (%question-overlay-repaint state)
    state))

(defun %open-question-pane (frame pending question index count)
  (let ((labels (eikonal.editor.chat:option-labels question)))
    (if labels
        (%open-question-overlay frame pending question labels)
        (let ((state (eikonal.editor.base:ask-pane
                      (%question-fields question index count)
                      :focus-kind :question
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
                :focus-kind :question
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
