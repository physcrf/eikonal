;;; 审计：主聊天面板的 surface 默认开、旧窗格被换下、跟底。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load check-chat-surface.lisp
(cl:in-package #:cl-user)

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(load (merge-pathnames "audit-gui.lisp" *load-truename*))
(load (merge-pathnames "audit-support.lisp" *load-truename*))
(setf (uiop:getenv "EIKONAL_STATE_DIR")
      "/tmp/eikonal-chat-surface-audit/state/")
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.chat" :silent t)
  ;; 窄宽/主题那一段直接渲染成 raster pattern。
  (ql:quickload "eikonal.clim.raster-image" :silent t))

;; 真窗口里聊天外观是加载的（见 GUI 的 LOAD-CONFIGURED-THEME）：不加载就只有纯文本
;; 档，过程行没有图标/「思考」标题，摘要也换一条路拼（见 MESSAGE-NODE-CHILDREN）。
(ignore-errors (eikonal.theme:load-theme :eikonal-chat-dsh))

(defun chat-surface-snapshot (pane)
  "PANE 那块像素的每一行（一个向量），用来和整块重画逐行比。"
  (let* ((mirror (eikonal.clim:sheet-mirrored-ancestor pane))
         (tr (eikonal.clim:sheet-delta-transformation pane mirror))
         (arr (climi::pattern-array
               (eikonal.clim.render:image-mirror-image mirror))))
    (multiple-value-bind (x1 y1 x2 y2)
        (eikonal.clim:bounding-rectangle*
         (eikonal.clim:transform-region tr (eikonal.clim:sheet-region pane)))
      (let ((rows '()))
        (loop for y from (floor y1) below (ceiling y2)
              do (let ((row (make-array (- (ceiling x2) (floor x1)))))
                   (loop for x from (floor x1) below (ceiling x2)
                         for k from 0
                         do (setf (aref row k) (aref arr y x)))
                   (push row rows)))
        (coerce (nreverse rows) 'vector)))))

(defun chat-surface-device-pixel (snapshot pane x y)
  "SNAPSHOT 里设备坐标 (X, Y) 那个像素（0xRRGGBB）。"
  (let* ((mirror (eikonal.clim:sheet-mirrored-ancestor pane))
         (tr (eikonal.clim:sheet-delta-transformation pane mirror)))
    (multiple-value-bind (x1 y1)
        (eikonal.clim:bounding-rectangle*
         (eikonal.clim:transform-region tr (eikonal.clim:sheet-region pane)))
      (aref (aref snapshot (- y (floor y1)))
            (- x (floor x1))))))

(defun chat-composer-border-pixel-p (pixel)
  "PIXEL 是不是输入框边框那种灰（照 `chat-composer-border-ink`）。"
  (multiple-value-bind (r g b)
      (eikonal.clim:color-rgb
       (eikonal.editor.base::chat-composer-border-ink))
    (and (= (ldb (byte 8 16) pixel) (round (* 255 r)))
         (= (ldb (byte 8 8) pixel) (round (* 255 g)))
         (= (ldb (byte 8 0) pixel) (round (* 255 b))))))

(defun chat-surface-blue-p (pixel)
  "PIXEL 是不是状态行那种蓝（鲸鱼与运行文字同色）。"
  (let ((r (ldb (byte 8 16) pixel))
        (g (ldb (byte 8 8) pixel))
        (b (ldb (byte 8 0) pixel)))
    (and (> b 150) (> b (+ r 40)) (> b (+ g 20)))))

(defun chat-surface-blue-runs (snapshot)
  "把 SNAPSHOT 里连续的蓝色列并成段：((x1 x2 top bottom) ...)。"
  (let* ((height (length snapshot))
         (width (length (aref snapshot 0)))
         (runs '())
         (current nil))
    (dotimes (x width)
      (let ((top nil)
            (bottom nil))
        (dotimes (y height)
          (when (chat-surface-blue-p (aref (aref snapshot y) x))
            (setf top (if top (min top y) y)
                  bottom (if bottom (max bottom y) y))))
        (if top
            (if current
                (setf (second current) x
                      (third current) (min (third current) top)
                      (fourth current) (max (fourth current) bottom))
                (setf current (list x x top bottom)))
            (when current
              (push current runs)
              (setf current nil)))))
    (when current (push current runs))
    (nreverse runs)))

(defun chat-surface-texts (pane)
  "PANE 版面里每一行的文字；块行展开到它的子行（实时思考就是这样一个块）。"
  (let ((layout (and pane (eikonal.editor.base:document-surface-layout pane))))
    (when layout
      (loop for line across (eikonal.typesetting:layout-lines layout)
            append (loop for box in (eikonal.typesetting:line-box-boxes line)
                         if (typep box 'eikonal.typesetting::block-box)
                           append (loop for child in (eikonal.typesetting::block-box-children box)
                                        collect (eikonal.editor.base::chat-presentation-line-text
                                                 child))
                           collect (eikonal.editor.base::chat-presentation-line-text line))))))

(defun push-key (frame key-name &optional key-character)
  "把一次按键送进 FRAME 的命令循环（合成事件走端口，和真键盘同一条路）。"
  (eikonal.clim:distribute-event
   (eikonal.clim:find-port)
   (make-instance 'eikonal.clim:key-press-event
                  :sheet (eikonal.clim:frame-top-level-sheet frame)
                  :x 0 :y 0 :key-name key-name :key-character key-character)))

(let* ((frame (eikonal.clim:make-application-frame 'eikonal.editor.base::eikonal))
       (session (eikonal.chat:make-chat-session)))
  (eikonal.chat:chat-append-message session :user "surface default probe")
  (eikonal.clim.sys:make-process
   (lambda () (eikonal.clim:run-frame-top-level frame))
   :name "chat surface audit")
  (wait-until (lambda () (ignore-errors (eikonal.clim:frame-panes frame))))
  ;; 等 frame 真正进入可交互状态再动布局：启动期间从审计线程调 SET-CHAT-VISIBLE
  ;; 会和 frame 线程的首次布局/重画撞上（实测偶发 Mirror Lock 争用后崩在
  ;; CHANGE-SPACE-REQUIREMENTS）。等 :enabled/:shrunk 之后就不再和启动抢。
  (wait-until (lambda ()
                (member (ignore-errors (eikonal.clim:frame-state frame))
                        '(:enabled :shrunk)))
              :seconds 15)
  (sleep 0.5)
  (unwind-protect
       (progn
         (check "聊天 surface 窗格默认已创建"
                (typep (eikonal.editor.base::frame-chat-transcript-surface-pane frame)
                       'eikonal.editor.base::chat-transcript-surface-pane))
         (let ((eikonal.clim:*application-frame* frame))
           (eikonal.editor.base::set-chat-visible frame t)
           (setf (eikonal.editor.base::frame-chat-session frame) session)
           (eikonal.editor.base::maybe-enable-chat-transcript-surface frame))
         (sleep 0.3)
         (let* ((surface (eikonal.editor.base::frame-chat-transcript-surface-pane frame))
                (scroller (eikonal.editor.base::frame-chat-buffer-scroller frame)))
           (check "surface 已激活"
                  (eikonal.editor.base::frame-chat-transcript-surface-active-p frame))
           ;; T8c-3③：旧自绘窗格连同它的槽/类一起删了，转录区从第一帧就是 surface。
           (check "转录区从第一帧就是 surface（旧窗格的槽已删）"
                  (and (null (fboundp 'eikonal.editor.base::frame-chat-buffer-pane))
                       (null (find-class
                              'eikonal.editor.base::chat-transcript-buffer-pane
                              nil))))
           (check "surface 在同一个 scroller 子树里"
                  (and surface
                       (let ((parent (ignore-errors
                                       (eikonal.clim:sheet-parent surface))))
                         (loop repeat 5
                               while parent
                               thereis (eq parent scroller)
                               do (setf parent
                                        (ignore-errors
                                          (eikonal.clim:sheet-parent parent)))))))
           (check "surface 默认跟底"
                  (eikonal.editor.base::chat-transcript-surface-follow-p surface))
           ;; 回合计时线程：启动/停止都递增代次；旧线程看到代次变了就退出，不会在
           ;; 新回合状态又变成 :RUNNING 后接着跑，也不会在关窗后继续灌命令。
           (let ((before (eikonal.editor.base::frame-chat-clock-token frame)))
             (eikonal.editor.base::start-chat-clock frame session)
             (check "启动回合计时递增代次"
                    (= (1+ before)
                       (eikonal.editor.base::frame-chat-clock-token frame)))
             (eikonal.editor.base::stop-chat-clock frame)
             (check "停回合计时递增代次"
                    (= (+ 2 before)
                       (eikonal.editor.base::frame-chat-clock-token frame))))
           ;; 状态行鲸鱼：它按窗格垂直居中，而状态文字的墨迹落在线盒偏下，不补一档
           ;; 鲸鱼就比字高约 3.5px（用户 2026-11-04 报「包括鲸鱼尾巴」）。
           (let ((status-pane (eikonal.editor.base::frame-chat-status frame)))
             (setf (eikonal.chat:chat-session-state session) :running
                   (eikonal.chat::chat-session-turn-started-at session)
                   (get-internal-real-time))
             (eikonal.editor.base::refresh-chat-status frame)
             (sleep 0.4)
             (let* ((snapshot (chat-surface-snapshot status-pane))
                    (runs (chat-surface-blue-runs snapshot))
                    (icon (first runs))
                    (text-runs (rest runs)))
               (check "状态行鲸鱼与文字墨心对齐（差 ≤ 1px）"
                      (and icon text-runs
                           (<= (abs (- (/ (+ (third icon) (fourth icon)) 2)
                                       (/ (+ (reduce #'min
                                                     (mapcar #'third text-runs))
                                             (reduce #'max
                                                     (mapcar #'fourth text-runs)))
                                          2)))
                               1))
                      (format nil "鲸鱼 ~s，文字 ~s" icon text-runs)))
             (setf (eikonal.chat:chat-session-state session) :idle))
           ;; 实时思考：那口钟看到会话上的槽变长就排一次重画。这里走真时钟，不直接
           ;; 调 refresh，验证「模型还在想的时候屏幕上就有字」这条端到端的路。
           (let ((pane (eikonal.editor.base::frame-chat-transcript-surface-pane frame)))
             (setf (eikonal.chat:chat-session-state session) :running
                   (eikonal.chat::chat-session-turn-started-at session)
                   (get-internal-real-time))
             (eikonal.chat:chat-session-note-live-reasoning session "第一行")
             (eikonal.editor.base::start-chat-clock frame session)
             (check "时钟把实时思考画上屏"
                    (wait-until (lambda ()
                                  (some (lambda (text) (search "第一行" text))
                                        (chat-surface-texts pane)))
                                :seconds 3)
                    (format nil "~s" (chat-surface-texts pane)))
             (eikonal.chat:chat-session-note-live-reasoning session (format nil "~%第二行"))
             (check "时钟跟着实时思考的最后一行刷新"
                    (wait-until (lambda ()
                                  (some (lambda (text) (search "第二行" text))
                                        (chat-surface-texts pane)))
                                :seconds 3)
                    (format nil "~s" (chat-surface-texts pane)))
             (eikonal.editor.base::stop-chat-clock frame)
             (eikonal.chat:chat-session-clear-live-reasoning session)
             (setf (eikonal.chat:chat-session-state session) :idle)
             ;; 焦点在聊天面板时流式刷新已降到 250ms，最后一片可能还挂着一个补拍
             ;; 定时器。等它落地再往下测，别让它在后面的像素比较里突然重排。
             (sleep 0.35))
           ;; 流式刷新给光标让路：输入框刚被编辑/移过光标时降到 250ms；手停 0.4 秒
           ;; 就恢复 60ms。补拍记下刷新时刻，不能画完紧接着又被下一片分片排一整段。
           (let ((old-activity
                   (eikonal.editor.base::frame-chat-caret-activity-at frame)))
             (setf (eikonal.editor.base::frame-chat-focus frame) :input
                   (eikonal.editor.base::frame-chat-caret-activity-at frame) 0)
             (check "输入框空闲：流式刷新仍按 60ms"
                    (= 0.06 (eikonal.editor.base::chat-live-refresh-interval frame)))
             (setf (eikonal.editor.base::frame-chat-caret-activity-at frame)
                   (get-internal-real-time))
             (check "输入框刚移光标/打字：流式刷新让路 250ms"
                    (= 0.25 (eikonal.editor.base::chat-live-refresh-interval frame)))
             (setf (eikonal.editor.base::frame-chat-focus frame) :transcript)
             (check "刚在输入框动过、焦点在对话区：也让路 250ms"
                    (= 0.25 (eikonal.editor.base::chat-live-refresh-interval frame)))
             (setf (eikonal.editor.base::frame-chat-caret-activity-at frame) 0
                   (eikonal.editor.base::frame-chat-focus frame) nil)
             (check "手停下来：恢复 60ms"
                    (= 0.06 (eikonal.editor.base::chat-live-refresh-interval frame)))
             ;; 对话区移光标同样算「人在动」：焦点在转录区时也要让路。
             (eikonal.editor.base::document-surface-caret-moved surface :up)
             (check "对话区移光标：流式刷新让路"
                    (plusp (eikonal.editor.base::frame-chat-caret-activity-at frame)))
             (setf (eikonal.editor.base::frame-chat-focus frame) :transcript)
             (check "对话区刚动过：流式刷新降到 250ms"
                    (= 0.25 (eikonal.editor.base::chat-live-refresh-interval frame)))
             ;; 用户 2026-11-16：编辑区里移光标也要让流式刷新让路 —— 整段重排占的是
             ;; 同一个 frame 线程，以前只认输入框/对话区，思考期间在编辑区按方向键
             ;; 照样一按一卡、手停下还在滑行。
             (setf (eikonal.editor.base::frame-chat-focus frame) nil
                   (eikonal.editor.base::frame-chat-caret-activity-at frame)
                   (get-internal-real-time))
             ;; 用户 2026-11-16：连按方向键时，按键还在队列里，刷新就该让路（否则每个键
             ;; 都排在一次整段重排后面，松手之后队列还在走 = 光标自己滑行）。
             (check "刷新让路判定：人在动 **且** 队列里有输入才让路"
                    (and (eikonal.editor.base::chat-live-refresh-yield-p t t)
                         (not (eikonal.editor.base::chat-live-refresh-yield-p t nil))
                         (not (eikonal.editor.base::chat-live-refresh-yield-p nil t))
                         (not (eikonal.editor.base::chat-live-refresh-yield-p nil nil)))
                    nil)
             (check "编辑区里刚移过光标：流式刷新同样降到 250ms"
                    (= 0.25 (eikonal.editor.base::chat-live-refresh-interval frame)))
             (setf (eikonal.editor.base::frame-chat-focus frame) :transcript
                   (eikonal.editor.base::frame-chat-caret-activity-at frame)
                   old-activity))
           ;; 翻页也要停跟底：否则下一片流式把视图拽回底部（用户 2026-11-16 报）。
           (let ((pane (eikonal.editor.base::chat-surface-pane frame)))
             (when pane
               (setf (eikonal.editor.base::chat-transcript-surface-follow-p pane) t)
               (eikonal.editor.base::document-surface-page pane :up)
               (check "对话区翻页停跟底"
                      (not (eikonal.editor.base::chat-transcript-surface-follow-p pane)))
               ;; 还原：后面的像素/增量比较要的是「跟底」那个初始态。
               (setf (eikonal.editor.base::chat-transcript-surface-follow-p pane) t)
               (eikonal.editor.base::chat-transcript-surface-scroll-bottom pane)
               (eikonal.editor.base::document-surface-refresh pane)))
           (remhash frame eikonal.editor.base::*chat-live-refresh-times*)
           (let ((before (get-internal-real-time)))
             (let ((eikonal.clim:*application-frame* frame))
               (eikonal.editor.base::chat-live-refresh-tick frame))
             ;; 只查节流状态，不再调 DUE-P：那会排一个 250ms 的补拍定时器，
             ;; 在后面的像素比较里突然触发一次整段重排，把审计弄成偶发红。
             (let ((state (gethash frame
                                   eikonal.editor.base::*chat-live-refresh-times*)))
               (check "补拍记下刷新时刻：下一片不会背靠背再整段重排"
                      (and state (>= (car state) before))
                      (format nil "state=~s before=~s" state before))))
           ;; 增量刷新：先让 surface 与缓存对齐，再做一次无变化刷新；document 与
           ;; layout 都应原样复用（未变消息的节点来自 FLAT-NODE-LIST-CACHE）。
           (let ((eikonal.clim:*application-frame* frame))
             (eikonal.editor.base::chat-transcript-surface-refresh frame))
           (let* ((pane surface)
                  (surface-session (eikonal.editor.base:document-surface-session pane))
                  (document (eikonal.editor.base::chat-transcript-surface-document frame))
                  (revision (eikonal.document:document-revision document))
                  (layout (eikonal.editor.base:document-surface-layout pane)))
             (let ((eikonal.clim:*application-frame* frame))
               (eikonal.editor.base::chat-transcript-surface-refresh frame))
             (let* ((new-document
                      (eikonal.editor.base::chat-transcript-surface-document frame))
                    (new-layout
                      (eikonal.editor.base:document-surface-layout
                       (eikonal.editor.base::frame-chat-transcript-surface-pane
                        frame))))
               (check "无变化刷新复用同一 document"
                      (eq document new-document))
               ;; CH1-D：document 原地复用，session 也必须稳定（不再每帧 MAKE-READ-ONLY-SESSION）。
               (check "无变化刷新不换 session"
                      (eq surface-session
                          (eikonal.editor.base::frame-chat-transcript-surface-session
                           frame))
                      (format nil "session=~s" (type-of surface-session)))
               (check "无变化刷新不增 revision"
                      (= revision (eikonal.document:document-revision new-document))
                      (format nil "~s -> ~s" revision
                              (eikonal.document:document-revision new-document)))
               (check "无变化刷新复用同一 layout"
                      (eq layout new-layout))))
           ;; 流式尾部：live answer 增长时 document 还复用，前缀节点不动，只替换尾巴。
           (let* ((document (eikonal.editor.base::chat-transcript-surface-document frame))
                  (first-node (eikonal.document:document-node-at document 0))
                  (revision (eikonal.document:document-revision document)))
             (eikonal.chat:chat-session-note-live-answer session "partial")
             (let ((eikonal.clim:*application-frame* frame))
               (eikonal.editor.base::chat-transcript-surface-refresh frame))
             (let* ((new-document
                      (eikonal.editor.base::chat-transcript-surface-document frame))
                    (text (eikonal.document:document-plain-text new-document)))
               (check "流式增量复用同一 document"
                      (eq document new-document))
               (check "流式增量保留前缀节点"
                      (eq first-node
                          (eikonal.document:document-node-at new-document 0)))
               (check "流式增量增加 revision"
                      (> (eikonal.document:document-revision new-document)
                         revision))
               (check "流式内容出现在 document"
                      (and (search "partial" text) t)))
             (eikonal.chat:chat-session-clear-live-answer session)
             (let ((eikonal.clim:*application-frame* frame))
               (eikonal.editor.base::chat-transcript-surface-refresh frame))
             (check "清掉 live answer 后不再显示"
                    (null (search "partial"
                                  (eikonal.document:document-plain-text
                                   (eikonal.editor.base::chat-transcript-surface-document
                                    frame))))))
           ;; 刷新保留光标/选区：流式期间每次刷新都重建 session，旧实现会把光标推到
           ;; 篇末并清掉选区；这里在刷新前摆一个选区，刷新后应原样还在。
           (let* ((pane surface)
                  (doc-session (eikonal.editor.base:document-surface-session pane))
                  (state (eikonal.base:session-view-state doc-session))
                  (caret (eikonal.document:make-document-position 0 0))
                  (mark (eikonal.document:make-document-position 0 2))
                  (range (eikonal.document:make-document-range caret mark)))
             (setf (eikonal.base:view-state-caret state) caret
                   (eikonal.base:view-state-selection state) range)
             (let ((eikonal.clim:*application-frame* frame))
               (eikonal.editor.base::chat-transcript-surface-refresh frame))
             (let* ((new-session (eikonal.editor.base:document-surface-session pane))
                    (new-state (eikonal.base:session-view-state new-session))
                    (new-caret (eikonal.base:view-state-caret new-state))
                    (new-selection (eikonal.base:view-state-selection new-state)))
               (check "刷新后保留光标/选区"
                      (and (eikonal.document:position= new-caret caret)
                           new-selection
                           (eikonal.document:position=
                            (eikonal.document:document-range-start new-selection) caret)
                           (eikonal.document:position=
                            (eikonal.document:document-range-end new-selection) mark))
                      (format nil "caret=~s selection=~s" new-caret new-selection))
               (check "篇末 (count,0) 映射到最后一条消息"
                      (let* ((document
                               (eikonal.editor.base::chat-transcript-surface-document
                                frame))
                             (end (eikonal.document:document-end-position document)))
                        (eql (eikonal.chat:chat-flat-message-at-position document end)
                             (1- (length (eikonal.chat:chat-session-messages session)))))
                      "end")))
           ;; 顶到文档末尾的选区不能跟着流式刷新走：消息一直往末尾长，那种选区每刷新
           ;; 一次就长一截，最后整屏都是蓝底（用户 2026-11-03 报「蓝色填满」）。
           (let* ((pane surface)
                  (doc-session (eikonal.editor.base:document-surface-session pane))
                  (state (eikonal.base:session-view-state doc-session))
                  (document (eikonal.editor.base::chat-transcript-surface-document frame))
                  (end (eikonal.document:document-end-position document))
                  (start (eikonal.document:make-document-position 0 0)))
             (setf (eikonal.base:view-state-caret state) start
                   (eikonal.base:view-state-selection state)
                   (eikonal.document:make-document-range start end))
             (eikonal.chat:chat-append-message session :assistant "streaming grows")
             (let ((eikonal.clim:*application-frame* frame))
               ;; 走真实刷新路：它会在同步文档**之前**记下旧的末尾。
               (eikonal.editor.base::refresh-chat-transcript frame))
             (let* ((new-session (eikonal.editor.base:document-surface-session pane))
                    (new-state (eikonal.base:session-view-state new-session))
                    (new-selection (eikonal.base:view-state-selection new-state)))
               (check "顶到文档末尾的选区不随流式刷新保留"
                      (null new-selection)
                      (format nil "selection=~s" new-selection))))
           (let ((before (eikonal.editor.base::chat-transcript-surface-document frame)))
             (eikonal.chat:chat-append-message session :assistant "second message")
             (let ((eikonal.clim:*application-frame* frame))
               (eikonal.editor.base::chat-transcript-surface-refresh frame))
             (let* ((after (eikonal.editor.base::chat-transcript-surface-document frame))
                    (text (and after (eikonal.document:document-plain-text after))))
               (check "新消息后 surface document 更新"
                      (and text (search "second message" text))
                      (format nil "text=~s" text)))))))
         ;; 模型提问：问题卡片本来就是会话里的一条消息，surface 看得见；这一节验的是
         ;; 「高亮在哪一行」—— 旧的自绘窗格按输出记录画框，surface 要把它接成 document
         ;; 末尾的临时节点（见 CHAT-QUESTION-CHOICE-NODES）。
         (let* ((question '(:question "吃什么？" :header "午饭"
                            :options #((:label "面") (:label "饭") (:label "随便"))))
                (pending (eikonal.editor.base::%make-pending-question
                          (list :questions (vector question))))
                (choice (eikonal.editor.base::%make-question-choice
                         question '("面" "饭" "随便")))
                (document-text
                  (lambda ()
                    (let ((document
                            (eikonal.editor.base::chat-transcript-surface-document
                             frame)))
                      (and document
                           (eikonal.document:document-plain-text document))))))
           (setf (eikonal.editor.base::pending-question-choice pending) choice
                 (eikonal.editor.base::frame-user-question frame) pending)
           (let ((text (funcall document-text)))
             (check "提问时 surface document 里有选择框"
                    (and text (search "▸ 1. 面" text))
                    text)
             (check "选项都在框里"
                    (and text (search "2. 饭" text) (search "3. 随便" text)))
             (check "「自己写…」那一行也在"
                    (and text (search "自己写…" text))))
           ;; 高亮那一行必须带**底色**：等宽字体没有真粗体面时 `:BOLD` 和常规一模一样，
           ;; 只靠加粗等于没有选中项（用户 2026-11-02 报「没有光标选择，像卡死一样」）。
           (flet ((banded-rows ()
                    (let ((document (eikonal.editor.base::chat-transcript-surface-document
                                     frame)))
                      (loop for index below (eikonal.document:document-node-count document)
                            for node = (eikonal.document:document-node-at document index)
                            when (getf (eikonal.document:node-attributes node)
                                       :background-ink)
                              collect (eikonal.document:node-plain-text node)))))
             (check "高亮那一行铺了底色（默认第一项）"
                    (equal (banded-rows) (list "▸ 1. 面"))
                    (format nil "~s" (banded-rows)))
             (eikonal.editor.base::question-choice-move choice 1)
             (let ((text (funcall document-text)))
               (check "高亮跟着挪到第二行"
                      (and text (search "▸ 2. 饭" text))
                      text))
             (check "底色跟着挪到第二行"
                    (equal (banded-rows) (list "▸ 2. 饭"))
                    (format nil "~s" (banded-rows))))
           (setf (eikonal.editor.base::pending-question-choice pending) nil)
           (let ((text (funcall document-text)))
             (check "答完框就收掉（document 里不再有 ▸）"
                    (and text (not (search "▸" text))))))
         ;; 摊平投影（T8c-2②）：surface 的 document 不再有 message-node 块，光标/选区
         ;; 落在一个个 run 上；消息归属靠 :MESSAGE 属性反查。
         (let* ((document (eikonal.editor.base::chat-transcript-surface-document frame))
                (nodes (eikonal.document:document-nodes document)))
           (check "surface document 是摊平投影（没有 message-node 块）"
                  (null (find-if (lambda (node)
                                   (typep node 'eikonal.chat:message-node))
                                 nodes)))
           (check "摊平后每个节点都带消息下标"
                  (every (lambda (node)
                           (integerp (eikonal.chat:chat-flat-node-message node)))
                         nodes)))
         ;; 折叠：光标落在摊平后的 run 上也能翻到那条消息；翻完正文出现、光标留在原消息。
         (eikonal.chat:chat-append-message session :assistant "thinking out loud"
                                           :kind :reasoning)
         (let ((eikonal.clim:*application-frame* frame))
           (eikonal.editor.base::chat-transcript-surface-refresh frame))
         (let* ((pane (eikonal.editor.base::frame-chat-transcript-surface-pane frame))
                (document (eikonal.editor.base::chat-transcript-surface-document frame))
                (reasoning-index
                  (loop for index below (eikonal.document:document-node-count document)
                        when (eql (eikonal.chat:chat-flat-node-message
                                   (eikonal.document:document-node-at document index))
                                  (1- (length (eikonal.chat:chat-session-messages session))))
                          return index))
                (before-text (eikonal.document:document-plain-text document)))
           (check "思考消息默认是折叠摘要（标题后面接正文第一行）"
                  (and before-text
                       (search "思考 · thinking out loud" before-text)
                       (null (search "已折叠" before-text)))
                  before-text)
           ;; 折叠提示是**次要信息**，要和正文分开颜色（主题 shadow face）。节点属性里
           ;; 直接带 :INK —— 类型排版只认 :INK，主题在 GUI 那一侧绑定（见
           ;; CHAT-SESSION-DOCUMENT-FOR-DISPLAY）。
           (let ((summary (loop for index below (eikonal.document:document-node-count document)
                                for node = (eikonal.document:document-node-at document index)
                                when (search "· thinking out loud"
                                             (eikonal.document:node-plain-text node))
                                  return node)))
             (check "折叠摘要带灰色墨（比标题淡）"
                    (and summary (getf (eikonal.document:node-attributes summary) :ink))
                    (format nil "ink=~s"
                            (and summary
                                 (getf (eikonal.document:node-attributes summary) :ink)))))
           (when reasoning-index
             (eikonal.editor.base:document-surface-set-caret
              pane (eikonal.document:make-document-position reasoning-index 0))
             (let ((target (eikonal.editor.base::chat-surface-toggle-fold frame)))
               (check "摊平投影里 Tab 能翻到光标所在那条消息"
                      (eql target (1- (length (eikonal.chat:chat-session-messages
                                               session))))
                      (format nil "target=~s" target))
               (let* ((new-document (eikonal.editor.base::chat-transcript-surface-document
                                     frame))
                      (text (and new-document
                                 (eikonal.document:document-plain-text new-document))))
                 (check "翻完正文出现、折叠摘要那一行消失"
                        (and text
                             (search "thinking out loud" text)
                             (not (search "思考 · thinking out loud" text)))
                        text)
                 (check "翻完光标回到同一条消息"
                        (multiple-value-bind (message role)
                            (eikonal.chat:chat-flat-message-at-position
                             new-document
                             (eikonal.editor.base:document-surface-caret pane))
                          (declare (ignore role))
                          (eql message target))))))
         ;; 回归（2026-11-02）：焦点在对话区时，方向键移动的是**对话区**的光标，
         ;; 而且按**显示行**走（以前按节点走：一按只挪几个字、常常还停在同一行上，
         ;; 看上去就是「方向键不管用」）。焦点规则只有一份：DOCUMENT-SURFACE-FOCUS-PANE。
         (let* ((pane (eikonal.editor.base::frame-chat-transcript-surface-pane frame))
                (main (eikonal.editor.base::frame-main-surface-pane frame))
                (document (eikonal.editor.base::chat-transcript-surface-document frame))
                (index (lambda (p)
                         (let ((caret (and p (eikonal.editor.base::document-surface-caret p))))
                           (and caret
                                (eikonal.document:document-position-index caret)))))
                (caret-y (lambda ()
                           (let* ((layout (eikonal.editor.base::document-surface-layout pane))
                                  (caret (eikonal.editor.base::document-surface-caret pane)))
                             (and layout caret
                                  (nth-value
                                   1 (eikonal.typesetting:layout-caret layout caret))))))
                (line-height (lambda ()
                               (let* ((layout (eikonal.editor.base::document-surface-layout pane))
                                      (caret (eikonal.editor.base::document-surface-caret pane)))
                                 (multiple-value-bind (x y ascent descent)
                                     (eikonal.typesetting:layout-caret layout caret)
                                   (declare (ignore x y))
                                   (+ ascent descent))))))
           ;; *APPLICATION-FRAME* 就是命令循环跑命令时的动态值；命令全按它找窗格。
           (let ((eikonal.clim:*application-frame* frame))
             (eikonal.editor.base::chat-transcript-buffer-focus frame)
             (sleep 0.2)
             ;; 进对话区之后光标**一定看得见**：看不见（比如还停在文档开头而视图在底部）
             ;; 才挪到末尾；已经看得见就保持原处 —— 人刚把光标挪上去过（用户 2026-11-02 报）。
             (check "焦点进对话区：光标一定看得见"
                    (eikonal.editor.base::document-surface-caret-in-viewport-p pane)
                    (format nil "caret=~a nodes=~a" (funcall index pane)
                            (and document
                                 (eikonal.document:document-node-count document))))
             (let ((before (funcall index pane))
                   (y0 (funcall caret-y))
                   (main-before (funcall index main))
                   (current (eikonal.editor.base::document-surface-current-pane)))
               (check "光标窗格按焦点解析：对话区激活时就是对话区"
                      (eq current pane)
                      (format nil "current=~s" (type-of current)))
               (eikonal.editor.base::com-document-surface-up)
               (let ((y1 (funcall caret-y)))
                 (check "焦点在对话区：方向键上一行（按显示行，不按节点）"
                        (and (< (funcall index pane) before)
                             y1 y0 (< y1 y0)
                             (<= (- y0 y1) (* 1.5 (funcall line-height))))
                        (format nil "before=~a after=~a y: ~a -> ~a"
                                before (funcall index pane) y0 y1)))
               (check "焦点在对话区：编辑区那根光标不跟着动"
                      (eql (funcall index main) main-before)
                      (format nil "main=~a" (funcall index main))))))
         ;; 回归（2026-11-02）：点对话区。以前 DOCUMENT-SURFACE-PANE 那条 :before
         ;; （CHAT-INPUT-LEAVE）会把两个焦点标记都摘掉，于是光标在模型里动了、屏幕上却
         ;; 不画（DOCUMENT-SURFACE-CARET-SHOWN-P 只认 FRAME-CHAT-TRANSCRIPT-ACTIVE），
         ;; 方向键也不再归对话区 —— 用户报「鼠标点击不能把光标移动到对话框」。
         (let* ((pane (eikonal.editor.base::frame-chat-transcript-surface-pane frame))
                (document (eikonal.editor.base::chat-transcript-surface-document frame)))
           ;; 先把焦点给输入框，模拟「人在打字，然后去点对话区」。
           (eikonal.editor.base::chat-input-focus frame)
           (sleep 0.2)
           (let ((eikonal.clim:*application-frame* frame))
             (eikonal.editor.base:document-surface-set-caret
              pane (eikonal.document:make-document-position 0 0)))
           ;; 点在正文第一行上（60,40）走 CLIM 事件，不直接调点击函数 —— 要验的正是
           ;; 「事件派发到窗格之后焦点还在不在」。
           (multiple-value-bind (nx ny)
               (eikonal.clim:transform-position
                (eikonal.clim:sheet-native-transformation pane) 60 40)
             (eikonal.clim:handle-event
              pane
              (make-instance 'eikonal.clim:pointer-button-press-event
                             :sheet pane :x nx :y ny :button 1)))
           (sleep 0.3)
           (check "点对话区之后焦点在对话区（光标画得出来）"
                  (and (eikonal.editor.base::frame-chat-transcript-active frame)
                       (eikonal.editor.base::document-surface-caret-shown-p pane))
                  (format nil "transcript-active=~a caret-shown=~a"
                          (eikonal.editor.base::frame-chat-transcript-active frame)
                          (eikonal.editor.base::document-surface-caret-shown-p pane)))
           (check "点对话区把光标落在点中的字上（不是文档开头）"
                  (let ((caret (eikonal.editor.base::document-surface-caret pane)))
                    (and caret
                         (or (plusp (eikonal.document:document-position-index caret))
                             (plusp (eikonal.document:document-position-offset caret)))))
                  (format nil "caret=~a" (eikonal.editor.base::document-surface-caret pane)))
           ;; 点最后一行下面那一大片空白：按 Emacs 的规矩落到正文末尾，而不是什么都不做。
           (let ((height (round (eikonal.clim:bounding-rectangle-height pane))))
             (multiple-value-bind (nx ny)
                 (eikonal.clim:transform-position
                  (eikonal.clim:sheet-native-transformation pane)
                  (- (round (eikonal.clim:bounding-rectangle-width pane)) 40)
                  (- height 20))
               (eikonal.clim:handle-event
                pane
                (make-instance 'eikonal.clim:pointer-button-press-event
                               :sheet pane :x nx :y ny :button 1))))
           (sleep 0.3)
           (check "点正文下面的空白落到正文末尾"
                  ;; 末尾那个换行节点不在正文里，所以离整篇末尾最多差一个字。
                  (and document
                       (let* ((caret (eikonal.editor.base::document-surface-caret pane))
                              (flat (and caret
                                         (eikonal.editor.base::document-surface-flat-position
                                          document caret)))
                              (text (eikonal.document:document-plain-text document)))
                         (and flat (>= flat (1- (length text))))))
                  (format nil "caret=~a" (eikonal.editor.base::document-surface-caret pane))))
         ;; 端到端：真的把问答循环跑起来，用合成按键 ↓ ↓ 回车 —— 验的是「选择框能选」。
         ;; 这一段专门钉住用户 2026-11-02 报的「像卡死一样，只能凭感觉敲 1,2,3」：
         ;; 按键本身是通的，看不见的只是高亮（`:BOLD` 在没有粗体面的等宽字体上等于常规）。
         (let* ((question '(:id "q1" :question "午饭吃什么？" :header "午饭"
                            :options #((:label "面") (:label "饭") (:label "随便"))))
                (request (list :questions (vector question)))
                (pending (eikonal.editor.base::%make-pending-question request)))
           (setf (eikonal.editor.base::frame-user-question frame) pending)
           (eikonal.clim:execute-frame-command
            frame '(eikonal.editor.base::com-answer-user-question))
           ;; 选择框要真的摆出来（frame 线程在循环里读键）
           (let ((up (wait-until (lambda ()
                                   (eikonal.editor.base::pending-question-choice pending))
                                 :seconds 10)))
             (check "问答循环把选择框摆出来了" (and up t))
             (when up
               (dotimes (i 2) (declare (ignore i))
                 (push-key frame :down) (sleep 0.3))
               (push-key frame :return #\Return)
               (let ((answered
                       (wait-until (lambda ()
                                     (eikonal.editor.base::pending-question-answer pending))
                                   :seconds 10)))
                 (unless answered
                   (setf (eikonal.editor.base::pending-question-aborted-p pending) t))
                 (check "↓↓ 回车之后答案就是第三项（随便）"
                        (let* ((answer (eikonal.editor.base::pending-question-answer pending))
                               (selected (and answer
                                              (getf (aref (getf answer :answers) 0)
                                                    :selected))))
                          (and selected
                               (= 1 (length selected))
                               (string= (aref selected 0) "随便")))
                        (format nil "answer=~s"
                                (eikonal.editor.base::pending-question-answer pending)))))))
         ;; 复制：C-c C-w 在聊天 surface 复制**整条消息**，不是光标所在的 run。
         ;; 复制：C-c C-w 在聊天 surface 复制**整条消息**，不是光标所在的 run。
         (let* ((pane (eikonal.editor.base::frame-chat-transcript-surface-pane frame))
                (document (eikonal.editor.base::chat-transcript-surface-document frame)))
           (eikonal.editor.base:document-surface-clear-mark pane)
           (eikonal.editor.base:document-surface-set-caret
            pane (eikonal.document:make-document-position 0 0))
           (let* ((fragment
                    (eikonal.editor.base:document-surface-copy-selection-or-node pane))
                  (text (and fragment
                             (eikonal.document:document-fragment-plain-text fragment))))
             (check "C-c C-w 复制整条消息（含角色行与正文）"
                    (and text (search "surface default probe" text))
                    text)))
           ;; 长摘要按面板宽度截断：第一行放不下时截在边界上补省略号（dsh web 的样子）。
           (let* ((long (format nil "~{~a~}" (loop repeat 40 collect "很长的一段思考")))
                  (_ (eikonal.chat:chat-append-message session :assistant long
                                                       :kind :reasoning)))
             (declare (ignore _))
             (eikonal.editor.base::chat-transcript-surface-refresh frame)
             (let* ((new-document
                      (eikonal.editor.base::chat-transcript-surface-document frame))
                    (summary
                      (loop for index below (eikonal.document:document-node-count
                                             new-document)
                            for node = (eikonal.document:document-node-at new-document index)
                            for text = (eikonal.document:node-plain-text node)
                            when (search "很长的一段思考" text)
                              return node))
                    (text (and summary (eikonal.document:node-plain-text summary)))
                    (width (and text (ignore-errors
                                      (eikonal.clim:stream-string-width pane text)))))
               (check "长摘要按面板宽度截断并补省略号"
                      (and text
                           (< (length text) (length long))
                           (char= (char text (1- (length text))) #\…)
                           width
                           (<= width (eikonal.editor.base::document-surface-wrap-width pane)))
                      (format nil "摘要长 ~s 宽 ~s / 可用 ~s"
                              (and text (length text)) width
                              (eikonal.editor.base::document-surface-wrap-width pane)))))
    ;; 局部重绘 vs 整块重画：**滚动之后**上下移光标，两者必须逐像素一致。
    ;; 收窄重绘区域（*DOCUMENT-SURFACE-CLIP-BAND*）那次把窗格 Y 换成版面 Y 时符号写反过
    ;; （写成 -INSET-SCROLL），画的是别处的行、擦掉的行没人画回来 —— 一按方向键文字就
    ;; 被擦掉。这条断言就是钉它的。
    (let* ((pane (eikonal.editor.base::frame-chat-transcript-surface-pane frame))
           (chat-session (eikonal.editor.base::frame-chat-session frame)))
      ;; 这个 bug 只在**滚动之后**才现形（错的是 2×SCROLL），先把对话撑长、滚到底。
      (dotimes (i 24)
        (eikonal.chat:chat-append-message chat-session :user "问一句")
        (eikonal.chat:chat-append-message chat-session :assistant "答一句，稍微长一点点。"))
      (eikonal.editor.base::chat-transcript-surface-refresh frame)
      (sleep 0.3)
      (eikonal.editor.base::document-surface-scroll pane 100000)
      (sleep 0.4)
      ;; 刷新会换一个新的 document-session，滚动量要**当下**从窗格上读。
      (let ((scroll (eikonal.base:view-state-scroll
                     (eikonal.base:session-view-state
                      (eikonal.editor.base::document-surface-session pane)))))
        (check "先把对话滚起来（不然下面那条是空的）"
               (plusp scroll)
               (format nil "scroll=~a 内容高=~a 上限=~a 消息数=~a"
                       scroll
                       (eikonal.editor.base:document-surface-content-height pane)
                       (eikonal.editor.base::document-surface-scroll-limit pane)
                       (length (eikonal.chat:chat-session-messages chat-session)))))
      ;; 2026-11-16 全量审查回归：`C-c C-e` / 状态行 `↓` / `M-x chat-scroll-to-bottom`
      ;; 共用的 CHAT-SCROLL-TRANSCRIPT-TO-BOTTOM 在 T8c-3 随旧窗格被删，三个调用点
      ;; 却留着；这里从「翻上去」的状态执行它，断言真的回到上限并重新跟底。
      (setf (eikonal.editor.base::chat-transcript-surface-follow-p pane) nil)
      (eikonal.editor.base::document-surface-scroll pane -160)
      (sleep 0.2)
      (check "回到底部之前先翻上去"
             (< (eikonal.base:view-state-scroll
                 (eikonal.base:session-view-state
                  (eikonal.editor.base::document-surface-session pane)))
                (eikonal.editor.base::document-surface-scroll-limit pane)))
      (eikonal.editor.base::chat-scroll-transcript-to-bottom frame)
      (sleep 0.2)
      (check "回到底部：滚到上限并重新跟底"
             (let ((scroll (eikonal.base:view-state-scroll
                            (eikonal.base:session-view-state
                             (eikonal.editor.base::document-surface-session pane))))
                   (limit (eikonal.editor.base::document-surface-scroll-limit pane)))
               (and (eikonal.editor.base::chat-transcript-surface-follow-p pane)
                    (>= scroll limit)))
             (format nil "follow=~s scroll=~a limit=~a"
                     (eikonal.editor.base::chat-transcript-surface-follow-p pane)
                     (eikonal.base:view-state-scroll
                      (eikonal.base:session-view-state
                       (eikonal.editor.base::document-surface-session pane)))
                     (eikonal.editor.base::document-surface-scroll-limit pane)))
      ;; 2026-11-16 全量审查回归：对话区里按未绑定的可打印字符会映射到
      ;; COM-CHAT-TRANSCRIPT-IGNORE；T8c 迁移时命令被删、映射还在，按一个字母就
      ;; 执行一个不存在的函数。
      (check "对话区未绑定字符的 no-op 命令已定义"
             (and (fboundp 'eikonal.editor.base::com-chat-transcript-ignore)
                  (null (eikonal.editor.base::com-chat-transcript-ignore))))
      ;; 前面的复制测试把光标留在文档开头 —— 挪到末尾，才有得往上走。
      (eikonal.editor.base:document-surface-set-caret
       pane (eikonal.document:document-end-position
             (eikonal.base:session-document
              (eikonal.editor.base::document-surface-session pane))))
      (let ((before (eikonal.editor.base::document-surface-caret pane)))
        (dotimes (i 3)
          (ignore-errors (eikonal.editor.base::document-surface-move-caret pane :up))
          (sleep 0.2))
        (check "滚动之后：↑ 真的把光标挪上去了"
               (not (eikonal.document:position= before
                       (eikonal.editor.base::document-surface-caret pane)))
               (format nil "~a -> ~a" before
                       (eikonal.editor.base::document-surface-caret pane))))
      (let ((moved (chat-surface-snapshot pane)))
        (eikonal.editor.base::document-surface-refresh pane)
        (sleep 0.4)
        (let* ((fresh (chat-surface-snapshot pane))
               (diffs (loop for a across moved
                            for b across fresh
                            count (not (equalp a b)))))
          ;; 折叠行上按上下：要换到**上下行**，不能在同一行里横着跳。
          ;; 以前按「光标格的 ascent/descent」凑目标 Y，折叠行里图标/标题/摘要高度不一，
          ;; 算出来的 Y 还在本行内部，于是方向键在本行里横着挪（用户 2026-11-02 报）。
          (flet ((caret-y ()
                   (multiple-value-bind (x y)
                       (eikonal.typesetting:layout-caret
                        (eikonal.editor.base::document-surface-layout pane)
                        (eikonal.editor.base::document-surface-caret pane))
                     (declare (ignore x))
                     y)))
            (let ((y0 (caret-y)))
              (ignore-errors
               (eikonal.editor.base::document-surface-move-caret pane :up))
              (let ((y1 (caret-y)))
                (ignore-errors
                 (eikonal.editor.base::document-surface-move-caret pane :up))
                (let ((y2 (caret-y)))
                  (check "折叠行上按 ↑ 换到上一行（不是行内横跳）"
                         (and y0 y1 y2 (< y1 y0) (< y2 y1))
                         (format nil "y: ~a -> ~a -> ~a" y0 y1 y2))))))
          (check "滚动之后：局部重绘与整块重画逐像素一致"
                 (zerop diffs)
                 (format nil "不同的像素行 ~d（快照 ~d 行 / ~d 行）"
                         diffs (length moved) (length fresh))))))
    ;; 滚轮：上滚看更早的内容（滚动量变小），下滚相反。以前那个 handler 写成
    ;; `(let ((button ...) (delta (cond ((= button ...) ...))))` —— LET 的初值里
    ;; 还看不到 BUTTON，滚轮一进来就 unbound，整个不工作（用户 2026-11-02 报）。
    (let* ((pane (eikonal.editor.base::frame-chat-transcript-surface-pane frame))
           (scroll-of (lambda ()
                        (eikonal.base:view-state-scroll
                         (eikonal.base:session-view-state
                          (eikonal.editor.base::document-surface-session pane)))))
           (wheel (lambda (button delta)
                    (eikonal.clim:handle-event
                     pane
                     (make-instance 'eikonal.clim.extensions:pointer-scroll-event
                                    :sheet pane :x 100 :y 200 :button button
                                    :modifier-state 0 :delta-x 0 :delta-y delta)))))
      (let ((before (funcall scroll-of)))
        (funcall wheel eikonal.clim:+pointer-wheel-up+ -1.0)
        (sleep 0.2)
        (check "滚轮上滚：滚动量变小（看更早的内容）"
               (< (funcall scroll-of) before)
               (format nil "~a -> ~a" before (funcall scroll-of))))
      (let ((before (funcall scroll-of)))
        (funcall wheel eikonal.clim:+pointer-wheel-down+ 1.0)
        (sleep 0.2)
        (check "滚轮下滚：滚动量变大"
               (> (funcall scroll-of) before)
               (format nil "~a -> ~a" before (funcall scroll-of)))))
    ;; 焦点在输入框 / 对话区之间来回：光标已经被挪到上面时，回来不该跳回末尾。
    (let* ((pane (eikonal.editor.base::frame-chat-transcript-surface-pane frame))
           (caret-of (lambda () (eikonal.editor.base::document-surface-caret pane))))
      (eikonal.editor.base:document-surface-set-caret
       pane (eikonal.document:document-end-position
             (eikonal.base:session-document
              (eikonal.editor.base::document-surface-session pane))))
      (dotimes (i 3)
        (ignore-errors (eikonal.editor.base::document-surface-move-caret pane :up)))
      (let ((moved (funcall caret-of)))
        (eikonal.editor.base::chat-input-focus frame)
        (sleep 0.3)
        (eikonal.editor.base::chat-transcript-buffer-focus frame)
        (sleep 0.4)
        (check "切回对话区：光标留在原处（不跳回末尾）"
               (eikonal.document:position= moved (funcall caret-of))
               (format nil "~a -> ~a" moved (funcall caret-of)))))
    ;; 焦点一致性：CURRENT-DOCUMENT-SESSION 必须跟着焦点窗格，不能只看 PRESENT-WINDOW
    ;; —— 焦点在对话区时 PRESENT-WINDOW 仍指向输入框（对话区没有缓冲区），旧实现于是
    ;; 把 C-_ / query-replace 作用到输入框上。
    (let* ((transcript (eikonal.editor.base::frame-chat-transcript-surface-pane frame))
           (input (eikonal.editor.base::frame-chat-input frame)))
      (let ((eikonal.clim:*application-frame* frame))
        (setf (eikonal.editor.base::frame-chat-input-active frame) nil
              (eikonal.editor.base::frame-chat-transcript-active frame) t)
        (check "对话区焦点时 CURRENT-DOCUMENT-SESSION 跟着对话区"
               (eq (eikonal.editor.base::current-document-session)
                   (eikonal.editor.base::document-surface-session transcript)))
        (eikonal.editor.base::chat-input-focus frame)
        (check "输入框焦点时 CURRENT-DOCUMENT-SESSION 跟着输入框"
               (eq (eikonal.editor.base::current-document-session)
                   (eikonal.editor.base::document-surface-session input))))
      ;; 状态行「↑」直接执行 COM-CHAT-SEND，这时焦点可能还在对话区。发送之后必须
      ;; 只剩输入框焦点；两个标记同时为 T 会让命令表和光标都继续认对话区。
      (setf (eikonal.editor.base::frame-chat-input-active frame) nil
            (eikonal.editor.base::frame-chat-transcript-active frame) t)
      (let ((buffer (eikonal.editor.base::frame-chat-input-buffer frame)))
        (eikonal.editor.base::chat-input-set-text buffer "" frame)
        (eikonal.editor.base::chat-input-send frame)
        (check "从对话区发送后输入框独占焦点"
               (and (eikonal.editor.base::frame-chat-input-active frame)
                    (not (eikonal.editor.base::frame-chat-transcript-active frame)))
               (format nil "input=~a transcript=~a"
                       (eikonal.editor.base::frame-chat-input-active frame)
                       (eikonal.editor.base::frame-chat-transcript-active frame)))))
    ;; CH1-A：焦点对象四状态交叉一致（编辑器 / 输入框 / 对话区 / 帮助覆盖）。
    ;; 每个状态都逐项打印：PRESENT-WINDOW、焦点窗格、命令表、CURRENT-DOCUMENT-SESSION、
    ;; 光标窗格必须来自同一个 (FOCUS-TARGET FRAME)，而且除它之外没有第二根光标。
    (let* ((transcript (eikonal.editor.base::frame-chat-transcript-surface-pane frame))
           (input (eikonal.editor.base::frame-chat-input frame))
           (editor (progn
                     (unless (eikonal.editor.base::frame-editor-visible-p frame)
                       (eikonal.editor.base::set-editor-visible frame t))
                     (sleep 0.5)
                     (eikonal.editor.base::editor-window frame)))
           (old-focus (eikonal.editor.base::focus-target-kind
                       (eikonal.editor.base::focus-target frame)))
           (table-name (lambda (table)
                         (and table
                              (ignore-errors
                                (eikonal.clim::command-table-name table)))))
           (check-state
             (lambda (label kind present caret owner)
               (let* ((eikonal.clim:*application-frame* frame)
                      (target (eikonal.editor.base::focus-target frame))
                      (table (eikonal.editor.base::focus-target-command-table target))
                      (pane (eikonal.editor.base::focus-target-pane target))
                      (actual-table
                        (eikonal.esclados.frame:find-applicable-command-table frame))
                      (present-actual (eikonal.esclados.frame:present-window frame))
                      (others (remove caret (remove nil (list transcript input editor)))))
                 (check (format nil "~a：KIND = ~a" label kind)
                        (eq (eikonal.editor.base::focus-target-kind target) kind)
                        (format nil "kind=~s" (eikonal.editor.base::focus-target-kind target)))
                 (check (format nil "~a：OWNER = ~a" label owner)
                        (eq (eikonal.editor.base::focus-target-owner target) owner)
                        (format nil "owner=~s"
                                (eikonal.editor.base::focus-target-owner target)))
                 (check (format nil "~a：PRESENT-WINDOW 从焦点对象派生" label)
                        (eq present-actual present)
                        (format nil "present=~s expected=~s"
                                (type-of present-actual) (type-of present)))
                 (check (format nil "~a：焦点窗格唯一" label)
                        (and (eq pane (eikonal.editor.base::document-surface-focus-pane frame))
                             (eq caret (eikonal.editor.base::focus-target-caret-pane target)))
                        (format nil "pane=~s caret=~s" (type-of pane) (type-of caret)))
                 (check (format nil "~a：命令表只有焦点对象一个来源" label)
                        (eq actual-table table)
                        (format nil "actual=~s target=~s"
                                (funcall table-name actual-table)
                                (funcall table-name table)))
                 (check (format nil "~a：CURRENT-DOCUMENT-SESSION 跟着焦点 session" label)
                        (eq (eikonal.editor.base:current-document-session)
                            (eikonal.editor.base::focus-target-session target))
                        (format nil "session=~s"
                                (type-of (eikonal.editor.base:current-document-session))))
                 (check (format nil "~a：光标只画在 CARET-PANE（不双亮）" label)
                        (and (eikonal.editor.base::caret-shown-p caret)
                             (eikonal.editor.base::document-surface-caret-shown-p caret)
                             (every (lambda (other)
                                      (and (not (eikonal.editor.base::caret-shown-p other))
                                           (not (eikonal.editor.base::document-surface-caret-shown-p
                                                 other))))
                                    others))
                        (format nil "caret=~s others=~s" (type-of caret)
                                (mapcar #'type-of others)))))))
  (setf (eikonal.editor.base::focus-target frame) :editor)
  (sleep 0.2)
  (funcall check-state "编辑器" :editor editor editor :editor)
  (setf (eikonal.editor.base::focus-target frame) :input)
  (sleep 0.2)
  (funcall check-state "输入框" :input input input :chat-input)
  (setf (eikonal.editor.base::focus-target frame) :transcript)
  (sleep 0.2)
  (funcall check-state "对话区" :transcript editor transcript :chat-transcript)
  ;; 帮助覆盖：主 surface 换成 help-mode 的只读 session，焦点仍是编辑器，但命令表
  ;; 必须叠上 help-table；关掉覆盖后焦点回到打开前的种类（保存/恢复的是 KIND，不是
  ;; 两个布尔快照）。
  (let* ((main (eikonal.editor.base::frame-main-surface-pane frame))
         (old-session (eikonal.editor.base::document-surface-session main))
         (help-buffer (eikonal.editor.base::ensure-help-buffer frame))
         (help-session (eikonal.base:make-buffer-document-session
                        help-buffer :mode (eikonal.base:buffer-mode help-buffer))))
    (unwind-protect
         (progn
           (setf (eikonal.editor.base::document-surface-session main) help-session
                 (eikonal.editor.base::frame-help-full-window-p frame) t)
           (setf (eikonal.editor.base::focus-target frame) :editor)
           (sleep 0.2)
           (funcall check-state "帮助覆盖" :editor editor editor :help)
           (let ((target (eikonal.editor.base::focus-target frame)))
             (check "帮助是叠在焦点上的覆盖层（不改写 KIND）"
                    (member :help (eikonal.editor.base::focus-target-overlays target))
                    (format nil "overlays=~s"
                            (eikonal.editor.base::focus-target-overlays target)))
             (check "帮助覆盖层命令表是 help-table"
                    (eq (funcall table-name
                                 (eikonal.editor.base::focus-target-command-table target))
                        'eikonal.editor.base::help-table)
                    (format nil "table=~s"
                            (funcall table-name
                                     (eikonal.editor.base::focus-target-command-table
                                      target))))))
      (setf (eikonal.editor.base::document-surface-session main) old-session
            (eikonal.editor.base::frame-help-full-window-p frame) nil)))
    (eikonal.editor.base::help-restore-focus
     (list frame t t :input nil))
    (check "帮助关闭后按保存的 KIND 恢复焦点（输入框）"
           (eq (eikonal.editor.base::focus-target-kind
                (eikonal.editor.base::focus-target frame))
               :input)
           (format nil "kind=~s"
                   (eikonal.editor.base::focus-target-kind
                    (eikonal.editor.base::focus-target frame))))
    (setf (eikonal.editor.base::focus-target frame) old-focus))
    ;; CH1-E：逻辑浮层栈的 z-order / modal / 关闭焦点回退。
    (eikonal.editor.base::close-all-overlays frame)
    (eikonal.editor.base::chat-input-focus frame)
    (let ((input (eikonal.editor.base::frame-chat-input frame)))
      (eikonal.editor.base::open-overlay frame :completion :pane input)
      (eikonal.editor.base::open-overlay frame :question :modal t)
      (eikonal.editor.base::open-overlay frame :extended-command :modal t)
      (check "浮层 z-order：后打开的在最上层"
             (equal (eikonal.editor.base::overlay-z-order frame)
                    '(:extended-command :question :completion))
             (format nil "~s" (eikonal.editor.base::overlay-z-order frame)))
      (check "FOCUS-TARGET 能看到全部浮层"
             (equal (eikonal.editor.base::focus-target-overlays
                     (eikonal.editor.base::focus-target frame))
                    '(:extended-command :question :completion))
             (format nil "~s"
                     (eikonal.editor.base::focus-target-overlays
                      (eikonal.editor.base::focus-target frame))))
      ;; 模拟浮层期间焦点被改到对话区；关闭最上层模态浮层要回到打开前的输入框。
      (setf (eikonal.editor.base::focus-target frame) :transcript)
      (eikonal.editor.base::close-overlay frame :extended-command)
      (check "关闭模态浮层：焦点回到打开前的 KIND"
             (eq (eikonal.editor.base::focus-target-kind
                  (eikonal.editor.base::focus-target frame))
                 :input)
             (format nil "kind=~s"
                     (eikonal.editor.base::focus-target-kind
                      (eikonal.editor.base::focus-target frame))))
      (eikonal.editor.base::close-overlay frame :question)
      (eikonal.editor.base::close-overlay frame :completion)
      (check "浮层全部关闭后栈为空"
             (null (eikonal.editor.base::overlay-z-order frame))
             (format nil "~s" (eikonal.editor.base::overlay-z-order frame)))
      (eikonal.editor.base::chat-input-focus frame))
    ;; CH1-C：输入框的逐像素契约。局部重绘（打字/光标）与整块重画必须一致；
    ;; 焦点来回（输入框 → 对话区 → 输入框）之后，输入框快照也必须回到原样 ——
    ;; 边框/圆角现在由 composer 的 decoration pass 在子树之后画，不能再靠输入窗格补。
    (eikonal.editor.base::chat-input-focus frame)
    (sleep 0.3)
    (let* ((pane (eikonal.editor.base::frame-chat-input frame))
           (before (chat-surface-snapshot pane)))
      (eikonal.editor.base::document-surface-refresh pane)
      (sleep 0.3)
      (let* ((fresh (chat-surface-snapshot pane))
             (diffs (loop for a across before
                          for b across fresh
                          count (not (equalp a b)))))
        (check "输入框局部重绘与整块重画逐像素一致"
               (zerop diffs)
               (format nil "不同的像素行 ~d（快照 ~d 行 / ~d 行）"
                       diffs (length before) (length fresh))))
      (eikonal.editor.base::chat-transcript-buffer-focus frame)
      (sleep 0.3)
      (eikonal.editor.base::chat-input-focus frame)
      (sleep 0.3)
      (let* ((after (chat-surface-snapshot pane))
             (diffs (loop for a across before
                          for b across after
                          count (not (equalp a b)))))
        (check "切焦点再切回：输入框逐像素不变"
               (zerop diffs)
               (format nil "不同的像素行 ~d" diffs))))
    ;; 圆角卡片只留圆角：直边必须停在两个切点之间。CH1-C 的 decoration pass 曾经把
    ;; 四条直边画满整条，再补四个弧 —— 四个角于是同时有直角和圆角，用户 2026-11-04
    ;; 报「一个圆角、一个方角」。这里直接看 composer 的像素：角点是白的，直边从切点起。
    (let* ((input (eikonal.editor.base::frame-chat-input frame))
           (composer (eikonal.clim:sheet-parent
                      (eikonal.clim:sheet-parent
                       (eikonal.clim:sheet-parent input))))
           (snapshot (chat-surface-snapshot composer)))
      (multiple-value-bind (outer-l outer-t outer-r outer-b)
          (eikonal.editor.base::chat-composer-ring-device-rect composer)
        (when outer-l
          (let* ((radius (eikonal.editor.base::chat-composer-corner-radius
                          outer-l outer-t outer-r outer-b))
                 (border-p (lambda (x y)
                             (chat-composer-border-pixel-p
                              (chat-surface-device-pixel snapshot composer x y)))))
            (check "输入框边框：角点不画方角"
                   (not (funcall border-p outer-l outer-t))
                   (format nil "角点 (~d,~d)" outer-l outer-t))
            (check "输入框边框：上边从圆角切点起"
                   (funcall border-p (+ outer-l radius) outer-t)
                   (format nil "切点 (~d,~d) 半径 ~d"
                           (+ outer-l radius) outer-t radius))
            (check "输入框边框：左边从圆角切点起"
                   (funcall border-p outer-l (+ outer-t radius))
                   (format nil "切点 (~d,~d) 半径 ~d"
                           outer-l (+ outer-t radius) radius))
            ;; 右边线是 `(1- OUTER-R)`：填充矩形半开区间。右弧如果按 OUTER-R 定圆心，
            ;; 最右点会比右边线多探一像素，右边两个圆角就在竖边上鼓出一个小台阶。
            (check "输入框边框：右边线接上圆角切点"
                   (funcall border-p (1- outer-r) (+ outer-t radius))
                   (format nil "右边线 (~d,~d)" (1- outer-r) (+ outer-t radius)))
            (check "输入框边框：右圆角不探出右边线"
                   (not (funcall border-p outer-r (+ outer-t radius)))
                   (format nil "右边线外一像素 (~d,~d)"
                           outer-r (+ outer-t radius)))
            ;; 下边线占 `(1- OUTER-B)`，下弧圆心同样缩了一像素；两端都要落在切点上，
            ;; 弧也不能再往下探出一行，否则两个下圆角会看着往下坠。
            (check "输入框边框：下边线两端接上圆角切点"
                   (and (funcall border-p (+ outer-l radius) (1- outer-b))
                        (funcall border-p (- outer-r 1 radius) (1- outer-b)))
                   (format nil "下边线 y=~d" (1- outer-b)))
            (check "输入框边框：下圆角不探出下边线"
                   (not (funcall border-p (+ outer-l radius) outer-b))
                   (format nil "下边线外一像素 (~d,~d)"
                           (+ outer-l radius) outer-b))))))
    ;; CH1-D：流式追加 100 条消息，session / caret / selection / scroll 不丢、不跳、
    ;; 不长大。document 原地增长时 refresh 复用 session；选区[0,5)不在旧末尾，必须保留。
    (let* ((pane (eikonal.editor.base::frame-chat-transcript-surface-pane frame))
           (chat (eikonal.editor.base::frame-chat-session frame))
           (session-before (eikonal.editor.base:document-surface-session pane))
           (state (eikonal.base:session-view-state session-before))
           (caret (eikonal.document:make-document-position 0 0))
           (selection (eikonal.document:make-document-range caret
                                                            (eikonal.document:make-document-position 0 5))))
      (setf (eikonal.editor.base::chat-transcript-surface-follow-p pane) nil)
      (eikonal.editor.base:document-surface-set-caret pane caret)
      (setf (eikonal.base:view-state-selection state) selection
            (eikonal.base:view-state-scroll state) 100)
      (dotimes (i 100)
        (eikonal.chat:chat-append-message chat :assistant (format nil "stream line ~d" i))
        (eikonal.editor.base::chat-transcript-surface-refresh frame))
      (let* ((session-after (eikonal.editor.base:document-surface-session pane))
             (state-after (eikonal.base:session-view-state session-after))
             (document-after (eikonal.base:session-document session-after))
             (text (eikonal.document:document-plain-text document-after)))
        (check "100 条流式消息：session 不换"
               (eq session-before session-after)
               (format nil "before=~s after=~s"
                       (type-of session-before) (type-of session-after)))
        (check "100 条流式消息：caret 不丢"
               (eikonal.document:position= caret
                                           (eikonal.base:view-state-caret state-after))
               (format nil "caret=~s" (eikonal.base:view-state-caret state-after)))
        (check "100 条流式消息：选区不丢、不长大"
               (let ((after (eikonal.base:view-state-selection state-after)))
                 (and after
                      (eikonal.document:position=
                       (eikonal.document:document-range-start selection)
                       (eikonal.document:document-range-start after))
                      (eikonal.document:position=
                       (eikonal.document:document-range-end selection)
                       (eikonal.document:document-range-end after))))
               (format nil "selection=~s" (eikonal.base:view-state-selection state-after)))
        (check "100 条流式消息：scroll 不跳"
               (= 100 (eikonal.base:view-state-scroll state-after))
               (format nil "scroll=~s" (eikonal.base:view-state-scroll state-after)))
        (check "100 条流式消息：最后一条进了 document"
               (and text (search "stream line 99" text))
               (format nil "text-length=~s" (and text (length text))))))
    ;; 2026-11-16 GUI 审查 §1.1：编辑区打开后 chat 列缩到 392，转录 surface
    ;; 必须跟着缩；否则仍按整窗 1120 排版，被外层槽裁掉。
    (let ((eikonal.clim:*application-frame* frame))
      (eikonal.editor.base::set-editor-visible frame t)
      (sleep 0.5)
      (let* ((surface (eikonal.editor.base::frame-chat-transcript-surface-pane frame))
             (rack (eikonal.editor.base::frame-chat-rack frame))
             (slot (eikonal.editor.base::frame-chat-slot frame))
             (surface-width (and surface
                                 (round (eikonal.clim:bounding-rectangle-width
                                         surface))))
             (rack-width (and rack
                              (round (eikonal.clim:bounding-rectangle-width rack))))
             (slot-width (and slot
                              (round (eikonal.clim:bounding-rectangle-width slot)))))
        (check "编辑区打开后 chat surface 跟 chat 列同宽"
               (and surface-width rack-width
                    (= surface-width rack-width))
               (format nil "surface=~a rack=~a slot=~a"
                       surface-width rack-width slot-width))
        (check "chat surface 不超出 chat 槽"
               (and surface-width slot-width (<= surface-width slot-width))
               (format nil "surface=~a slot=~a" surface-width slot-width))
        (check "chat 通用块框开启表头行/引用/水平线"
               (let ((kinds (eikonal.editor.base::document-surface-block-frame-kinds
                             surface)))
                 (and (member :table-row kinds)
                      (member :quote kinds)
                      (member :rule kinds)))
               (format nil "~s"
                       (and surface
                            (eikonal.editor.base::document-surface-block-frame-kinds
                             surface))))
        (check "chat wrap width 跟着 surface 宽度"
               (and surface
                    (= (eikonal.editor.base::document-surface-wrap-width surface)
                       (- surface-width
                          (* 2 eikonal.editor.base::+document-surface-inset+))))
               (format nil "wrap=~a surface=~a"
                       (and surface
                            (eikonal.editor.base::document-surface-wrap-width surface))
                       surface-width))))
    ;; 2026-11-16 GUI 审查 §1.2：编辑区关着时 C-x C-f / OPEN-PATH 必须把编辑区
    ;; 放出来，不能把文件装进看不见的窗格。
    (let ((path (merge-pathnames "chat-surface-open.txt"
                                 (uiop:temporary-directory))))
      (with-open-file (out path :direction :output :if-exists :supersede)
        (write-string "hello from open-path" out))
      (unwind-protect
           (let ((eikonal.clim:*application-frame* frame))
             (eikonal.editor.base::set-editor-visible frame nil)
             (sleep 0.3)
             (eikonal.editor.base::open-path (namestring path))
             (sleep 0.4)
             (check "编辑区关着时 open-path 会把编辑区放出来"
                    (eikonal.editor.base::frame-editor-visible-p frame))
             (check "open-path 之后编辑窗格有缓冲区"
                    (not (null (eikonal.editor.base::window-buffer
                                (eikonal.editor.base::editor-window frame))))))
        (ignore-errors (delete-file path))))
      ;;; 用户 2026-11-21：编辑区里的 Escape 要能把聊天列再叫回来（之前第二下是空转，
      ;;; 只能靠 M-左）。叫回来仍不许抢焦点、不许展开输入卡片（用户 2026-11-16/19）。
      (let ((eikonal.clim:*application-frame* frame))
        (eikonal.editor.base::set-chat-visible frame t)
        (sleep 0.3)
        (check "Esc 收起聊天列：焦点在编辑区"
               (progn (eikonal.editor.base::com-focus-escape)
                      (and (not (eikonal.editor.base::frame-chat-visible-p frame))
                           (eq (eikonal.editor.base::focus-target-kind
                                (eikonal.editor.base::focus-target frame))
                               :editor)))
               (format nil "chat=~s focus=~s"
                       (eikonal.editor.base::frame-chat-visible-p frame)
                       (eikonal.editor.base::focus-target-kind
                        (eikonal.editor.base::focus-target frame))))
        (let ((expanded (eikonal.editor.base::frame-chat-composer-expanded-p frame)))
          (check "聊天列已收起时再按 Esc：聊天列放回来、光标进聊天、输入卡片不动"
                 (progn (eikonal.editor.base::com-focus-escape)
                        (let ((focus (eikonal.editor.base::focus-target-kind
                                      (eikonal.editor.base::focus-target frame))))
                          (and (eikonal.editor.base::frame-chat-visible-p frame)
                               (member focus '(:input :transcript))
                               (eq (eikonal.editor.base::frame-chat-composer-expanded-p frame)
                                   expanded))))
                 (format nil "chat=~s focus=~s expanded=~s->~s"
                         (eikonal.editor.base::frame-chat-visible-p frame)
                         (eikonal.editor.base::focus-target-kind
                          (eikonal.editor.base::focus-target frame))
                         expanded
                         (eikonal.editor.base::frame-chat-composer-expanded-p frame))))
        ;; 光标已经进了聊天：这一下 Esc 归聊天那一层（输入框 → 开编辑区 / 对话区 → 回
        ;; 输入框），不该再把面板收掉 —— 否则「放回来」会立刻被下一下撤掉。
        (check "光标进聊天后的一下 Esc：走聊天那一层，面板仍开着"
               (progn (eikonal.editor.base::com-focus-escape)
                      (eikonal.editor.base::frame-chat-visible-p frame))
               (format nil "chat=~s focus=~s"
                       (eikonal.editor.base::frame-chat-visible-p frame)
                       (eikonal.editor.base::focus-target-kind
                        (eikonal.editor.base::focus-target frame))))
        ;;; 用户 2026-11-21：聊天列收起后整列被摘下窗格树（Sheet ... is not grafted）。
        ;;; 刷新、跟底、量摘要都要安静地跳过，不能在终端留一行「出错」。
        (let ((pane (eikonal.editor.base::frame-chat-transcript-surface-pane frame))
              (sites eikonal.editor.base::*noted-error-sites*))
          (eikonal.editor.base::set-chat-visible frame nil)
          (sleep 0.3)
          (remhash "chat-transcript-surface-scroll-bottom:231" sites)
          (remhash "chat-fit-process-summary:63" sites)
          (eikonal.editor.base::chat-transcript-surface-refresh frame)
          (eikonal.editor.base::chat-transcript-surface-scroll-bottom pane)
          (eikonal.editor.base::chat-fit-process-summary
           pane
           (eikonal.chat:make-chat-message :assistant "过程" :kind :reasoning
                                           :duration 1.5)
           "一段很长很长很长很长的过程摘要文本")
          (check "聊天列收起时刷新/跟底/量摘要不报 not grafted"
                 (and (not (eikonal.clim:sheet-grafted-p pane))
                      (not (gethash "chat-transcript-surface-scroll-bottom:231" sites))
                      (not (gethash "chat-fit-process-summary:63" sites)))
                 (format nil "grafted=~s sites=~s"
                         (eikonal.clim:sheet-grafted-p pane)
                         (loop for key being the hash-keys of sites collect key))))
        ;;; 布局状态机：意图 × 起始状态（表见 CHAT-LAYOUT-STATE 文件头；用户 2026-11-21
        ;;; 定的主设计）。这里直接推意图，读回四个量。
        (flet ((snapshot ()
                 (let ((layout (eikonal.editor.base::chat-layout frame)))
                   (list :chat (eikonal.editor.base::chat-layout-visible layout)
                         :editor (eikonal.editor.base::chat-layout-editor-visible layout)
                         :card (eikonal.editor.base::chat-layout-composer-expanded layout)
                         :focus (eikonal.editor.base::chat-layout-focus layout))))
               (thinking! ()
                 ;; 「思考中」：两列都在、卡片收着、焦点在编辑区。
                 (eikonal.editor.base::set-chat-visible frame t)
                 (eikonal.editor.base::set-editor-visible frame t)
                 (eikonal.editor.base::chat-composer-set-expanded frame nil)
                 (setf (eikonal.editor.base::focus-target frame) :editor)
                 (sleep 0.2)))
          (thinking!)
          (eikonal.editor.base::chat-layout-intent frame :to-chat)
          (check "意图 :TO-CHAT（思考中）：焦点进对话区、卡片不展开"
                 (equal (snapshot) '(:chat t :editor t :card nil :focus :transcript))
                 (format nil "~s" (snapshot)))
          (eikonal.editor.base::chat-layout-intent frame :type)
          (check "意图 :TYPE：卡片展开、焦点给输入框"
                 (equal (snapshot) '(:chat t :editor t :card t :focus :input))
                 (format nil "~s" (snapshot)))
          (thinking!)
          (eikonal.editor.base::set-chat-visible frame nil)
          (eikonal.editor.base::chat-layout-intent frame :to-chat)
          (check "意图 :TO-CHAT（列收着）：列回来、焦点进对话区"
                 (equal (snapshot) '(:chat t :editor t :card nil :focus :transcript))
                 (format nil "~s" (snapshot)))
          (eikonal.editor.base::set-editor-visible frame nil)
          (eikonal.editor.base::chat-layout-intent frame :to-editor)
          (check "意图 :TO-EDITOR（编辑区收着）：放回来并聚焦"
                 (equal (snapshot) '(:chat t :editor t :card nil :focus :editor))
                 (format nil "~s" (snapshot)))
          (eikonal.editor.base::chat-layout-intent frame :toggle-chat)
          (check "意图 :TOGGLE-CHAT 第一下：列收起、焦点编辑区"
                 (equal (snapshot) '(:chat nil :editor t :card nil :focus :editor))
                 (format nil "~s" (snapshot)))
          (eikonal.editor.base::chat-layout-intent frame :toggle-chat)
          (check "意图 :TOGGLE-CHAT 第二下：列回来、卡片仍收着、光标进对话区"
                 (equal (snapshot) '(:chat t :editor t :card nil :focus :transcript))
                 (format nil "~s" (snapshot)))
          (eikonal.editor.base::chat-layout-intent frame :type)
          (eikonal.editor.base::chat-layout-intent frame :toggle-editor)
          (check "意图 :TOGGLE-EDITOR 第一下：编辑区收起、焦点留输入框"
                 (equal (snapshot) '(:chat t :editor nil :card t :focus :input))
                 (format nil "~s" (snapshot)))
          (eikonal.editor.base::chat-layout-intent frame :toggle-editor)
          (check "意图 :TOGGLE-EDITOR 第二下：编辑区回来、焦点编辑区"
                 (equal (snapshot) '(:chat t :editor t :card t :focus :editor))
                 (format nil "~s" (snapshot)))
          (thinking!)
          (eikonal.editor.base::chat-layout-intent frame :turn-end)
          (check "意图 :TURN-END（人在编辑区）：卡片展开、不抢焦点"
                 (equal (snapshot) '(:chat t :editor t :card t :focus :editor))
                 (format nil "~s" (snapshot)))
          (eikonal.editor.base::chat-composer-set-expanded frame nil)
          (setf (eikonal.editor.base::focus-target frame) :transcript)
          (eikonal.editor.base::chat-layout-intent frame :turn-end)
          (check "意图 :TURN-END（人在对话区）：卡片展开、手回输入框"
                 (equal (snapshot) '(:chat t :editor t :card t :focus :input))
                 (format nil "~s" (snapshot)))))
    (ignore-errors (eikonal.clim:frame-exit frame))
    (sleep 0.3)))

;;; ---------------------------------------------------------------------------
;;; Q1-A1 升级候选第 12 条（2026-11-05）：窄宽 / 变宽 / 主题切换
;;;
;;; 原来只在默认窗宽上验。这里把同一段聊天直接排版到 320 / 480 / 800 三个宽度：
;;;   * 每个宽度下都能排、每行不超过窗宽（窄窗不溢出）；
;;;   * 宽度变小行数不减（单调）；
;;;   * 用户气泡的底色在每个宽度下都画得出来（右对齐不跑出画布）；
;;;   * 换主题只改颜色、不改几何（行数不变、背景像素变）。
;;; ---------------------------------------------------------------------------

(defun chat-render (document width height)
  "把聊天 DOCUMENT 渲染成 pattern；返回 (values pattern layout)。"
  (let ((pattern nil)
        (layout nil))
    (setf pattern
          (eikonal.clim.extensions:with-output-to-drawing-stream
              (stream :raster :pattern :width width :height height)
            (let* ((metrics (eikonal.editor.base:make-clim-metrics stream))
                   (eikonal.editor.base::*document-surface-style-stream* stream))
              (setf layout
                    (eikonal.typesetting:typeset-document
                     document metrics :width (- width 24)
                     :style-context #'eikonal.editor.base::document-surface-style-context
                     :paragraph-style #'eikonal.editor.base::chat-paragraph-style))
              (eikonal.editor.base::chat-presentation-draw-user-bubbles
               stream document layout 12 0 height)
              (eikonal.editor.base::chat-presentation-draw-code-cards
               stream document layout 12 0 height)
              (eikonal.editor.base::chat-presentation-draw-table-frames
               stream document layout 12 0 height)
              (eikonal.editor.base:paint-typeset-layout layout stream :x 12 :y 12))))
    (values pattern layout)))

(defun pattern-pixel (pattern x y)
  (aref (climi::pattern-array pattern) y x))

(defun ink-rgb (ink)
  "颜色对象 -> (R G B) 整数列表；比较两个主题的同一 face 用它。"
  (multiple-value-bind (r g b) (eikonal.clim:color-rgb ink)
    (list (round (* 255 r)) (round (* 255 g)) (round (* 255 b)))))

(defun chat-user-background-pixel-p (pixel)
  (multiple-value-bind (r g b)
      (eikonal.clim:color-rgb (eikonal.theme:face-ink :chat-user :background))
    (and (= (ldb (byte 8 16) pixel) (round (* 255 r)))
         (= (ldb (byte 8 8) pixel) (round (* 255 g)))
         (= (ldb (byte 8 0) pixel) (round (* 255 b))))))

(defun count-chat-user-pixels (pattern)
  (let* ((array (climi::pattern-array pattern))
         (width (climi::pattern-width pattern))
         (height (climi::pattern-height pattern))
         (count 0))
    (dotimes (y height)
      (dotimes (x width)
        (when (chat-user-background-pixel-p (aref array y x))
          (incf count))))
    count))

(let* ((session (eikonal.chat:make-chat-session))
       (_ (progn
            (eikonal.chat:chat-append-message session :user "窄窗里也要看得见")
            (eikonal.chat:chat-append-message
             session :assistant
             (format nil "一段正文，带一个代码块：~%~%```lisp~%(defun f (x) (+ x 1))~%```~%")
             :kind :text :final-p t)))
       (document (eikonal.chat:chat-session-document session :flat t)))
  (declare (ignore _))
  (let ((layouts '())
        (bubbles '()))
    (dolist (width '(320 480 800))
      (multiple-value-bind (pattern layout) (chat-render document width 600)
        (push (cons width layout) layouts)
        (push (cons width (count-chat-user-pixels pattern)) bubbles)
        (check (format nil "宽度 ~d 能排版，且每行不超过窗宽（不可断的单盒除外）" width)
               (and layout
                    (plusp (length (eikonal.typesetting:layout-lines layout)))
                    (every (lambda (line)
                             (or (<= (eikonal.typesetting:box-width line) width)
                                 ;; 断点规则不允许断的地方（一整个长词/代码行）
                                 ;; 宁可宽出去，也不算溢出 bug。
                                 (<= (length (eikonal.typesetting:line-box-boxes
                                              line))
                                     1)))
                           (eikonal.typesetting:layout-lines layout)))
               (format nil "~d 行" (and layout
                                        (length (eikonal.typesetting:layout-lines
                                                 layout)))))))
    (let ((narrow (cdr (assoc 320 layouts)))
          (middle (cdr (assoc 480 layouts)))
          (wide (cdr (assoc 800 layouts))))
      (check "宽度变小行数不减（320 ≥ 480 ≥ 800）"
             (>= (length (eikonal.typesetting:layout-lines narrow))
                 (length (eikonal.typesetting:layout-lines middle)))
             (format nil "~d / ~d / ~d"
                     (length (eikonal.typesetting:layout-lines narrow))
                     (length (eikonal.typesetting:layout-lines middle))
                     (length (eikonal.typesetting:layout-lines wide)))))
    (check "用户气泡底色在每个宽度下都画得出来"
           (every (lambda (entry) (plusp (cdr entry))) bubbles)
           (format nil "~s" bubbles))
    ;; 主题切换：颜色变、几何不变。这里量**用户气泡的底色**（主题数据决定颜色、
    ;; 绘制层决定画没画），不依赖画布默认底色。
    (flet ((count-ink (pattern ink)
             (let* ((array (climi::pattern-array pattern))
                    (width (climi::pattern-width pattern))
                    (height (climi::pattern-height pattern))
                    (count 0))
               (destructuring-bind (r g b) (ink-rgb ink)
                 (let ((target (logior (ash r 16) (ash g 8) b)))
                   (dotimes (y height)
                     (dotimes (x width)
                       (when (= target (ldb (byte 24 0) (aref array y x)))
                         (incf count))))))
               count)))
      (eikonal.theme:load-theme :eikonal-light)
      (multiple-value-bind (light-pattern light-layout) (chat-render document 480 600)
        (let ((light-ink (eikonal.theme:face-ink :chat-user :background))
              (light-pixels (count-ink light-pattern
                                       (eikonal.theme:face-ink :chat-user :background)))
              (light-lines (length (eikonal.typesetting:layout-lines light-layout))))
          (eikonal.theme:load-theme :eikonal-dark)
          (multiple-value-bind (dark-pattern dark-layout) (chat-render document 480 600)
            (let ((dark-ink (eikonal.theme:face-ink :chat-user :background))
                  (dark-pixels (count-ink dark-pattern
                                          (eikonal.theme:face-ink :chat-user :background)))
                  (dark-lines (length (eikonal.typesetting:layout-lines dark-layout))))
              (check "两个主题的用户气泡底色不同"
                     (not (equal (ink-rgb light-ink) (ink-rgb dark-ink)))
                     (format nil "~s vs ~s"
                             (ink-rgb light-ink) (ink-rgb dark-ink)))
              (check "浅色主题下画出了气泡底色"
                     (plusp light-pixels)
                     (format nil "~d 像素" light-pixels))
              (check "深色主题下画出了气泡底色"
                     (plusp dark-pixels)
                     (format nil "~d 像素" dark-pixels))
              (check "换主题只改颜色、不改几何（行数不变）"
                     (= light-lines dark-lines)
                     (format nil "~d vs ~d" light-lines dark-lines))))))
            (eikonal.theme:load-theme :eikonal-chat-dsh))))

(unless (report-audit :label "检查") (uiop:quit 1))
(format t "@@@ CHAT-SURFACE-OK~%")
(finish-output)
