;;; 滚动上限、定位与跟随光标。
;;; 光标见 DOCUMENT-SURFACE-CARET.LISP。
(cl:in-package #:eikonal.editor.surface)

(declaim (ftype (function (t) t) document-surface-body-padding))

;;; ---------------------------------------------------------------------------
;;; 滚动
;;; ---------------------------------------------------------------------------

(defgeneric document-surface-view-scrolled (pane)
  (:documentation
   "视图被**用户**滚过之后的通知（滚轮、翻页、滚到顶/底）。默认不做事。

聊天对话区用它停跟底：跟底时下一片流式会把视图拽回底部，读者刚翻上去的一页就没了
（`eikonal.editor.surface:document-surface-caret-moved` 只管光标；翻页以前不经过它，所以「翻上去又被拉回底部」
一直修不掉，用户 2026-11-16 报）。")
  (:method ((pane t))
    (declare (ignore pane))
    nil))

(defun document-surface-note-user-activity (pane)
  "记下用户刚在这个 surface 上操作过（滚轮/翻页/拖选/点击）。

聊天流式刷新和转录区整段重画都看 `FRAME-CHAT-CARET-ACTIVITY-AT` 让路；以前只有
移光标/打字会更新它，鼠标滚轮或拖选期间整段重画会插到滚轮事件前面（用户
2026-12-17 报「思考时鼠标滚轮不跟手」）。"
  (let ((frame (with-noted-errors ()
                 (eikonal.clim:pane-frame pane))))
    (when (typep frame 'eikonal)
      (setf (frame-chat-caret-activity-at frame) (get-internal-real-time)))))

(defmethod document-surface-view-scrolled :after ((pane document-surface-pane))
  "用户滚轮/翻页/拖滚动条之后，给聊天刷新留出让路窗口。"
  (document-surface-note-user-activity pane))

(defun document-surface-view-height (pane)
  "窗格的可视高度（像素）；量不出来给 0。

用 `WITH-NOTED-ERRORS` 而不是 `IGNORE-ERRORS`：这个文件在吞错棘轮上有上限
（只减不增），多一处就得给 allowlist 加数 —— 项目规矩是不加。"
  (or (with-noted-errors ()
        (round (eikonal.clim:bounding-rectangle-height pane)))
      0))

(defun document-surface-line-step (layout)
  "一行按多高算；版面还没有行时给 40。翻页留边、页高都用它。"
  (let* ((lines (and layout (eikonal.typesetting:layout-lines layout)))
         (height (and lines
                      (plusp (length lines))
                      (eikonal.typesetting:box-height (aref lines 0)))))
    (or (and height (plusp height) height)
        40)))

(defun document-surface-scroll-limit (pane)
  (let* ((layout (document-surface-layout pane))
         (content-height (and layout
                              (document-surface-content-height-for layout pane)))
         (pane-height (or (with-noted-errors ()
                            (round (eikonal.clim:bounding-rectangle-height
                                    pane)))
                          0)))
    ;; **取整**：内容高度是浮点，「跟随到底」写回的滚动量就成了 11366.65 这种半像素值，
    ;; 每行字画在非整数像素上，滚起来成片残影（2026-12-14 实测）。滚动量只有整数像素
    ;; 这一种合法形态，所以在唯一的限位上取整。
    (round (max 0 (- (or content-height 0) pane-height)))))

(defun document-surface-scroll-pending-p (pane)
  "队列里是否还有不止当前这一个滚轮/滚动事件。

滚轮连发时每个事件都 `REDISPLAY-FRAME-PANE :FORCE-P T`，会把事件队列拖长；
还有后续滚动事件时先只改 scroll，最后一个事件再落帧。鼠标移动不算。
"
  (let* ((frame (with-noted-errors ()
                    (eikonal.clim:pane-frame pane)))
         (queue (and frame
                     (with-noted-errors ()
                       (eikonal.clim:sheet-event-queue
                        (eikonal.clim:frame-top-level-sheet frame)))))
         (events (and queue
                      (with-noted-errors ()
                        (eikonal.clim:queue-head queue)))))
    (> (count-if (lambda (event)
                   (typep event 'eikonal.clim.extensions:pointer-scroll-event))
                 events)
       1)))

(defun document-surface-scroll-to (pane position)
  "把内容滚到绝对像素 POSITION，并重画；返回值是夹紧后的滚动量。"
  (let* ((session (document-surface-session pane))
         (state (and session (base:session-view-state session))))
    (when state
      ;; 取整：滚动条拖动是按比例算出来的，浮点滚动量会让文字落在半像素上（发虚）。
      (let* ((old-scroll (base:view-state-scroll state))
             ;; **像素搬运的起点是屏上那一帧，不是模型里的滚动量**：滚轮连发时
             ;; `DOCUMENT-SURFACE-SCROLL-PENDING-P' 会让前面的几步只改模型、不落帧
             ;; 并置 `SCROLL-PAINT-SKIPPED-P'；最后一步的 OLD-SCROLL 因此指向一个
             ;; 从没画过的位置 —— BLIT 的「记录滚动量 == old-scroll」检查必然失配，
             ;; 每串滚轮最后一步都退回整块刷新（用户 2026-12-17 报滚动时经常先空白
             ;; 再出内容）。只有这个窗口才改用 retained content 的记录滚动量当起点；
             ;; 别的路径（直接 display 跟底等）仍用模型值，免得把陈旧记录当屏幕真相。
             (painted-scroll (if (and (document-surface-scroll-paint-skipped-p pane)
                                      (document-surface-content-record-p pane))
                                 (document-surface-content-effective-scroll pane)
                                 old-scroll))
             (new (max 0 (min (round (document-surface-scroll-limit pane))
                              (round position))))
             (blitted nil))
        (setf (base:view-state-scroll state) new)
        (if (document-surface-scroll-pending-p pane)
            (setf (document-surface-scroll-paint-skipped-p pane) t)
            (progn
              ;; 鼠标滚轮是单步 45px；原来每步都整块重录页面再 replay，main_v2.eikon
              ;; 实测 ~100ms/步。页仍在同一 retained window 时走像素搬运快路（只重画
              ;; 露出的窄条），跨页/大跳/有浮层时 `BLIT-SCROLL` 自己返回 NIL，仍退
              ;; 回整块刷新。传 NIL 是告诉它「没有旧/新光标矩形要一起重画」：滚轮只
              ;; 改滚动量，光标在同一文档位置，像素已随正文搬走。
              (setf blitted
                    (and (eikonal.clim:sheet-grafted-p pane)
                         (fboundp 'document-surface-blit-scroll)
                         (document-surface-blit-scroll
                          pane nil nil painted-scroll new)))
              (unless blitted
                (document-surface-refresh pane))
              (setf (document-surface-scroll-paint-skipped-p pane) nil)))
        (document-surface-view-scrolled pane)
        ;; blit 快路已经在同一页内把 thumb 的 value 更新了（`UPDATE-SCROLLBAR-
        ;; VALUE'）；再整套 SYNC 会 move/resize/raise-sheet，指针在窗格里时这是
        ;; 每步十几到三十毫秒的白开销。整块刷新/待处理翻滚才需要重新定位几何。
        (unless blitted
          (when (fboundp 'document-surface-sync-scrollbar-gadget)
            (document-surface-sync-scrollbar-gadget pane)))
        ;; 重画会按当时的窗格高度再夹一次；返回真正生效的值，而不是夹之前的猜测。
        (base:view-state-scroll state)))))

(defun document-surface-scroll (pane delta)
  (let* ((session (document-surface-session pane))
         (state (and session (base:session-view-state session))))
    (when state
      (document-surface-scroll-to
       pane (+ (base:view-state-scroll state) delta)))))

(defun document-surface-caret-in-viewport-p (pane)
  "光标现在是不是就落在可视区里。"
  (let* ((layout (document-surface-layout pane))
         (caret (eikonal.editor.surface:document-surface-caret pane))
         (session (document-surface-session pane))
         (state (and session (base:session-view-state session)))
         (pane-height (with-noted-errors ()
                        (round (eikonal.clim:bounding-rectangle-height pane)))))
    (when (and layout caret state pane-height (plusp pane-height))
      (multiple-value-bind (position side x y ascent descent)
          (document-surface-resolve-caret pane :layout layout)
        (declare (ignore position side x descent))
        (when y
          (let ((top (+ y (document-surface-content-origin-y 0 pane)
                        (- (base:view-state-scroll state)))))
            (and (>= top 0)
                 (<= (+ top ascent) pane-height))))))))

(defun document-surface-ensure-caret-visible (pane)
  "光标跑出可视区时滚动到它；返回新的滚动量。"
  (let* ((session (document-surface-session pane))
         (state (and session (base:session-view-state session)))
         (layout (document-surface-layout pane)))
    (when (and state layout)
      (let* ((pane-height (or (with-noted-errors ()
                                (round (eikonal.clim:bounding-rectangle-height
                                        pane)))
                              0))
             (scroll (base:view-state-scroll state))
             (draw-y (document-surface-content-origin-y scroll pane)))
        (multiple-value-bind (position side x y ascent descent)
            (document-surface-resolve-caret pane :layout layout)
          (declare (ignore position side x))
          (when (and y (plusp pane-height))
            (let* ((padding (document-surface-body-padding pane))
                   (whole-lines (document-surface-whole-lines-p pane))
                   (top (+ y draw-y))
                   ;; WHOLE-LINES 会把底边超过裁剪区的行整行跳过；光标行要留下，就得把
                   ;; descent 也算进可见高度，否则最后一行只露 ascent、被当成半行裁掉。
                   (bottom (+ y draw-y (or ascent 0)
                              (if whole-lines (or descent 0) 0))))
              ;; **取整**：这里算的是像素差（Y / DRAW-Y 都是浮点），不取整滚动量就会落到
              ;; 5640.0957 这种半像素值上，每行字画在非整数像素上，滚起来就是成片残影
              ;; （用户 2026-12-14「鼠标滚动的话，残影严重」，活镜像实测滚动量
              ;; 5640.0957；2026-12-13 同一症状在 SCROLL-TO 里已经取整过，这两条是漏的）。
              (cond ((< top padding)
                     (setf (base:view-state-scroll state)
                           (max 0 (round (- scroll
                                            (- padding top))))))
                    ((> bottom (- pane-height padding))
                     (setf (base:view-state-scroll state)
                           (round (min (document-surface-scroll-limit pane)
                                       (+ scroll
                                          (- bottom
                                             (- pane-height
                                                padding)))))))))
        (base:view-state-scroll state)))))))

;;; ---------------------------------------------------------------------------
;;; 浮层滚动条
;;; ---------------------------------------------------------------------------
;;;
;;; 不用 CLIM 的 scroll-bar gadget：那个是带箭头的方角槽，和现在的圆角/细线是两套
;;; 视觉。这里在窗格右沿画一条 4 px 的圆角 thumb（悬停/拖动时变粗、露出轨道），只在
;;; 内容比视口高时出现；拖动/点击由 DOCUMENT-SURFACE-POINTER 接管，命中区只在最右边
;;; 一条，不抢正文的点选。

(defparameter +document-surface-scrollbar-width+ (max 3 (round (* 4 *ui-scale*))))
(defparameter +document-surface-scrollbar-margin+ (max 2 (round (* 3 *ui-scale*))))
(defparameter +document-surface-scrollbar-min-thumb+ (max 18 (round (* 28 *ui-scale*))))

(defun document-surface-scrollbar-geometry (pane)
  "滚动条的几何：(values TRACK-X TRACK-TOP TRACK-WIDTH TRACK-HEIGHT
THUMB-TOP THUMB-HEIGHT)。

内容不比视口高时给 NIL。THUMB 按当前滚动量线性映射，最少有
+SCROLLBAR-MIN-THUMB+ 那么高（长文档里也给得住鼠标）。"
  ;; 自动隐藏：鼠标不在窗格里、也没在拖它时，整条滚动条不存在（geometry 给 NIL，
  ;; 画和命中都走这一条）。滚轮在窗格里滚时鼠标本来就在窗格里，照样看得见。
  (unless (document-surface-pointer-inside-p pane)
    (return-from document-surface-scrollbar-geometry nil))
  (let* ((pane-width (with-noted-errors ()
                       (round (eikonal.clim:bounding-rectangle-width pane))))
         (pane-height (document-surface-view-height pane))
         (content (or (document-surface-content-height pane) 0))
         (limit (max 0 (- content pane-height))))
    (when (and (plusp limit)
               (plusp (or pane-width 0))
               (> pane-width (* 8 +document-surface-scrollbar-margin+))
               (> pane-height (* 2 +document-surface-scrollbar-margin+)))
      (let* ((session (document-surface-session pane))
             (state (and session (base:session-view-state session)))
             (scroll (if state (base:view-state-scroll state) 0))
             (width +document-surface-scrollbar-width+)
             (x (- pane-width +document-surface-scrollbar-margin+ width))
             (top +document-surface-scrollbar-margin+)
             (track-height (- pane-height
                              (* 2 +document-surface-scrollbar-margin+)))
             (thumb-height (min track-height
                                (max +document-surface-scrollbar-min-thumb+
                                     (round (* track-height
                                               (/ pane-height
                                                  (float (max content 1))))))))
             (travel (- track-height thumb-height))
             (thumb-top (+ top
                           (if (zerop limit)
                               0
                               (round (* travel (/ scroll (float limit))))))))
        (values x top width track-height thumb-top thumb-height)))))

(defvar *document-surface-scrollbar-sync* nil)

(defclass document-surface-thin-scrollbar (eikonal.clim:thin-scroll-bar-pane)
  ()
  (:documentation
   "文档窗格的滚动条。

普通 immediate-repainting gadget 的 value 变化会把 6px 条带投影到顶层 sheet 整体重放，
指针在窗格内时每步约 16–24ms；这个子类把它收敛为只同步重画滚动条自己的 sheet。
"))

(defmethod eikonal.clim:dispatch-repaint :around
    ((gadget document-surface-thin-scrollbar) region)
  (declare (ignore region))
  ;; 只画滚动条自己的区域：顶层重放会把它下方的正文记录重新画一遍，这正是 CM4.2
  ;; 里指针在窗格内时每步多出来的十几毫秒。未 graft 时退回原协议。
  (if (and (eikonal.clim:sheet-viewable-p gadget)
           (eikonal.clim:sheet-medium gadget))
      (eikonal.clim:repaint-sheet-region gadget
                                         (eikonal.clim:sheet-region gadget))
      (call-next-method)))

(defun document-surface-update-scrollbar-value (pane)
  "只更新已经定位好的滚动条 thumb 的 value。

blit-scroll 快路在同一张 retained 页内滚动，gadget 的几何、轨道和 max value 都
不变，只有 value 变。每一步都调完整 SYNC 会做 move/resize/raise-sheet（指针在
窗格内的探针里约 30ms）；只在槽位变化时设 value，并让 gadget 只重画自己的
区域，把键盘滚动一步压到个位数毫秒。"
  (let ((gadget (document-surface-scrollbar-gadget pane)))
    (when (and gadget (eikonal.clim:sheet-enabled-p gadget))
      (let* ((session (document-surface-session pane))
             (state (and session (base:session-view-state session)))
             (limit (max 0 (document-surface-scroll-limit pane)))
             (scroll (if state (base:view-state-scroll state) 0))
             (value (max 0 (min scroll limit))))
        (let ((*document-surface-scrollbar-sync* t))
          (unless (= limit (eikonal.clim:gadget-max-value gadget))
            (setf (eikonal.clim:gadget-max-value gadget) limit))
          (unless (= value (eikonal.clim:gadget-value gadget))
            (setf (eikonal.clim:gadget-value gadget) value)))))))

(defun document-surface-scrollbar-gadget-moved (gadget value)
  (let ((pane (eikonal.clim:gadget-client gadget)))
    (when (and pane (not *document-surface-scrollbar-sync*))
      (document-surface-scroll-to pane (round value)))))

(defun document-surface-ensure-scrollbar-gadget (pane)
  (or (document-surface-scrollbar-gadget pane)
      (let ((gadget (make-instance 'document-surface-thin-scrollbar
                                   :orientation :vertical
                                   :client pane
                                   :min-value 0 :max-value 1
                                   :thumb-size 1 :value 0
                                   :drag-callback #'document-surface-scrollbar-gadget-moved
                                   :value-changed-callback #'document-surface-scrollbar-gadget-moved)))
        (eikonal.clim:sheet-adopt-child pane gadget)
        (setf (document-surface-scrollbar-gadget pane) gadget)
        gadget)))

(defun document-surface-sync-scrollbar-gadget (pane)
  "Position/update the thin scroll-bar child from the current overflow."
  (let ((gadget (document-surface-ensure-scrollbar-gadget pane)))
    (multiple-value-bind (x top width track-height thumb-top thumb-height)
        (document-surface-scrollbar-geometry pane)
      (declare (ignore thumb-top))
      (cond
        ((null x) (setf (eikonal.clim:sheet-enabled-p gadget) nil))
        (t
         (setf (eikonal.clim:sheet-enabled-p gadget) t)
         (let* ((pane-width (round (eikonal.clim:bounding-rectangle-width pane)))
                (gadget-width 6)
                (gadget-x (- pane-width +document-surface-scrollbar-margin+ gadget-width)))
           (eikonal.clim:move-sheet gadget gadget-x top)
           (eikonal.clim:resize-sheet gadget gadget-width track-height)
           (let ((*document-surface-scrollbar-sync* t))
             (setf (eikonal.clim:gadget-min-value gadget) 0
                   (eikonal.clim:gadget-max-value gadget)
                   (max 0 (document-surface-scroll-limit pane))
                   (eikonal.clim:gadget-value gadget)
                   (base:view-state-scroll
                    (base:session-view-state (document-surface-session pane)))))
           (eikonal.clim:raise-sheet gadget)))))))
