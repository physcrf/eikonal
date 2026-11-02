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
           (eikonal.editor.base::question-choice-move choice 1)
           (let ((text (funcall document-text)))
             (check "高亮跟着挪到第二行"
                    (and text (search "▸ 2. 饭" text))
                    text))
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
           (check "思考消息默认是折叠摘要"
                  (and before-text (search "已折叠" before-text))
                  before-text)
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
                 (check "翻完正文出现、折叠摘要消失"
                        (and text
                             (search "thinking out loud" text)
                             (not (search "已折叠" text)))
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
             (check "焦点进对话区：光标落在文档末尾（跟底时看得见）"
                    (and document
                         (eql (funcall index pane)
                              (eikonal.document:document-node-count document)))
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
    (ignore-errors (eikonal.clim:frame-exit frame))
    (sleep 0.3)))

(unless (report-audit :label "检查") (uiop:quit 1))
(format t "@@@ CHAT-SURFACE-OK~%")
(finish-output)
