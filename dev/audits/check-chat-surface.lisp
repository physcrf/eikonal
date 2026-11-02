;;; 审计：主聊天面板的 surface 默认开、旧窗格被换下、跟底。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load check-chat-surface.lisp
(cl:in-package #:cl-user)

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(load (merge-pathnames "audit-support.lisp" *load-truename*))
(setf (uiop:getenv "EIKONAL_STATE_DIR")
      "/tmp/eikonal-chat-surface-audit/state/")
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.chat" :silent t))

(defun wait-until (predicate &key (seconds 10))
  (loop repeat (round (* seconds 100))
        until (funcall predicate)
        do (sleep 0.01))
  (funcall predicate))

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
           ;; 增量刷新：先让 surface 与缓存对齐，再做一次无变化刷新；document 与
           ;; layout 都应原样复用（未变消息的节点来自 FLAT-NODE-LIST-CACHE）。
           (let ((eikonal.clim:*application-frame* frame))
             (eikonal.editor.base::chat-transcript-surface-refresh frame))
           (let* ((pane surface)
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
    (ignore-errors (eikonal.clim:frame-exit frame))
    (sleep 0.3)))

(unless (report-audit :label "检查") (uiop:quit 1))
(format t "@@@ CHAT-SURFACE-OK~%")
(finish-output)
