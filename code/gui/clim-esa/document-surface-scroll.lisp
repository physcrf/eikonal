;;; 滚动上限、定位与跟随光标。
;;; 光标见 DOCUMENT-SURFACE-CARET.LISP。
(cl:in-package #:eikonal.editor.surface)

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
                              (document-surface-content-height-for layout)))
         (pane-height (or (with-noted-errors ()
                            (round (eikonal.clim:bounding-rectangle-height
                                    pane)))
                          0)))
    (max 0 (- (or content-height 0) pane-height))))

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
      (let ((new (max 0 (min (round (document-surface-scroll-limit pane))
                             (round position)))))
        (setf (base:view-state-scroll state) new)
        (unless (document-surface-scroll-pending-p pane)
          (document-surface-refresh pane))
        (document-surface-view-scrolled pane)
        (when (fboundp 'document-surface-sync-scrollbar-gadget)
          (document-surface-sync-scrollbar-gadget pane))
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
      (multiple-value-bind (x y ascent)
          (document-surface-caret-pixels
           pane layout
           (doc:document-position-index caret)
           (doc:document-position-offset caret)
           (eq (document-surface-caret-affinity pane) :next))
        (declare (ignore x))
        (when y
          (let ((top (+ y (document-surface-content-origin-y 0)
                        (- (base:view-state-scroll state)))))
            (and (>= top 0)
                 (<= (+ top ascent) pane-height))))))))

(defun document-surface-ensure-caret-visible (pane)
  "光标跑出可视区时滚动到它；返回新的滚动量。"
  (let* ((session (document-surface-session pane))
         (state (and session (base:session-view-state session)))
         (layout (document-surface-layout pane)))
    (when (and state layout)
      (let* ((caret (eikonal.editor.surface:document-surface-caret pane))
             (index (doc:document-position-index caret))
             (offset (doc:document-position-offset caret))
             (pane-height (or (with-noted-errors ()
                                (round (eikonal.clim:bounding-rectangle-height
                                        pane)))
                              0))
             (scroll (base:view-state-scroll state))
             (draw-y (document-surface-content-origin-y scroll)))
        (multiple-value-bind (x y ascent descent)
            (document-surface-caret-pixels pane layout index offset
                                          (eq (document-surface-caret-affinity pane)
                                              :next))
          (declare (ignore x))
          (when (and y (plusp pane-height))
            (let* ((whole-lines (document-surface-whole-lines-p pane))
                   (top (+ y draw-y))
                   ;; WHOLE-LINES 会把底边超过裁剪区的行整行跳过；光标行要留下，就得把
                   ;; descent 也算进可见高度，否则最后一行只露 ascent、被当成半行裁掉。
                   (bottom (+ y draw-y (or ascent 0)
                              (if whole-lines (or descent 0) 0))))
              (cond ((< top (ui-body-padding))
                     (setf (base:view-state-scroll state)
                           (max 0 (- scroll
                                     (- (ui-body-padding) top)))))
                    ((> bottom (- pane-height (ui-body-padding)))
                     (setf (base:view-state-scroll state)
                           (min (document-surface-scroll-limit pane)
                                (+ scroll
                                   (- bottom
                                      (- pane-height
                                         (ui-body-padding)))))))))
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
(defparameter +document-surface-scrollbar-hover-width+ (max 4 (round (* 7 *ui-scale*))))
(defparameter +document-surface-scrollbar-margin+ (max 2 (round (* 3 *ui-scale*))))
(defparameter +document-surface-scrollbar-min-thumb+ (max 18 (round (* 28 *ui-scale*))))

(defun document-surface-scrollbar-ink (pane opacity)
  "滚动条墨色：前景色按 OPACITY 压到窗格底色上（深色主题下自动反过来）。"
  (let ((foreground (or (with-noted-errors ()
                          (eikonal.clim:pane-foreground pane))
                        eikonal.clim:+black+))
        (background (or (with-noted-errors ()
                          (eikonal.clim:pane-background pane))
                        eikonal.clim:+white+)))
    (eikonal.clim:compose-over
     (eikonal.clim:compose-in foreground
                               (eikonal.clim:make-opacity opacity))
     background)))

(defun document-surface-scrollbar-geometry (pane)
  "滚动条的几何：(values TRACK-X TRACK-TOP TRACK-WIDTH TRACK-HEIGHT
THUMB-TOP THUMB-HEIGHT)。

内容不比视口高时给 NIL。THUMB 按当前滚动量线性映射，最少有
+SCROLLBAR-MIN-THUMB+ 那么高（长文档里也给得住鼠标）。"
  ;; 自动隐藏：鼠标不在窗格里、也没在拖它时，整条滚动条不存在（geometry 给 NIL，
  ;; 画和命中都走这一条）。滚轮在窗格里滚时鼠标本来就在窗格里，照样看得见。
  (unless (or (document-surface-pointer-inside-p pane)
              (document-surface-scrollbar-hover pane)
              (document-surface-scrollbar-drag pane))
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
             (wide (or (document-surface-scrollbar-hover pane)
                       (document-surface-scrollbar-drag pane)))
             (width (if wide
                        +document-surface-scrollbar-hover-width+
                        +document-surface-scrollbar-width+))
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

(defun document-surface-scrollbar-gadget-moved (gadget value)
  (let ((pane (eikonal.clim:gadget-client gadget)))
    (when (and pane (not *document-surface-scrollbar-sync*))
      (document-surface-scroll-to pane (round value)))))

(defun document-surface-ensure-scrollbar-gadget (pane)
  (or (document-surface-scrollbar-gadget pane)
      (let ((gadget (make-instance 'eikonal.clim:thin-scroll-bar-pane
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

(defun document-surface-scrollbar-hit-x (pane)
  "滚动条命中区的左沿：比可见的 thumb 宽（悬停区），但只占最右十几个像素。"
  (let ((pane-width (with-noted-errors ()
                      (round (eikonal.clim:bounding-rectangle-width pane)))))
    (and (plusp (or pane-width 0))
         (- pane-width
            +document-surface-scrollbar-margin+
            +document-surface-scrollbar-hover-width+))))

(defun document-surface-scrollbar-part (pane x y)
  "指针落在滚动条哪一段：:THUMB / :TRACK / NIL。"
  (multiple-value-bind (track-x top width track-height thumb-top thumb-height)
      (document-surface-scrollbar-geometry pane)
    (declare (ignore width))
    (let ((hit-x (document-surface-scrollbar-hit-x pane)))
      (when (and track-x hit-x
                 (>= x hit-x)
                 (<= top y (+ top track-height)))
        (if (<= thumb-top y (+ thumb-top thumb-height))
            :thumb
            :track)))))

(defun document-surface-scrollbar-scroll-to-y (pane y &key (grab 0))
  "把滚动条拖到 Y：GRAB 是按下点相对 thumb 顶的偏移（像素）。"
  (multiple-value-bind (track-x top width track-height thumb-top thumb-height)
      (document-surface-scrollbar-geometry pane)
    (declare (ignore width thumb-top))
    (when track-x
      (let* ((limit (document-surface-scroll-limit pane))
             (travel (- track-height thumb-height))
             (thumb-top (max top
                             (min (+ top travel)
                                  (- y grab top))))
             (ratio (if (zerop travel)
                        0
                        (/ (- thumb-top top) (float travel)))))
        (document-surface-scroll-to pane (round (* ratio limit)))))))

(defun document-surface-update-scrollbar-hover (pane x y)
  "指针移动时更新滚动条悬停态；变了才重画一次。"
  (let* ((part (document-surface-scrollbar-part pane x y))
         (old (document-surface-scrollbar-hover pane)))
    (unless (eq part old)
      (setf (document-surface-scrollbar-hover pane) part)
      (document-surface-refresh pane))))

(defun paint-document-surface-scrollbar (pane)
  "在内容之上画浮层滚动条：拖动/悬停时露出轨道，平时只有一根 thumb。"
  (multiple-value-bind (x top width track-height thumb-top thumb-height)
      (document-surface-scrollbar-geometry pane)
    (when x
      (when (or (document-surface-scrollbar-hover pane)
                (document-surface-scrollbar-drag pane))
        (eikonal.clim.extensions:draw-rounded-rectangle*
         pane x top (+ x width) (+ top track-height)
         :filled t :radius (/ width 2)
         :ink (document-surface-scrollbar-ink pane 0.06)))
      (let ((hot (or (eq (document-surface-scrollbar-hover pane) :thumb)
                     (document-surface-scrollbar-drag pane))))
        (eikonal.clim.extensions:draw-rounded-rectangle*
         pane x thumb-top (+ x width) (+ thumb-top thumb-height)
         :filled t :radius (/ width 2)
         :ink (document-surface-scrollbar-ink pane (if hot 0.45 0.24)))))))
