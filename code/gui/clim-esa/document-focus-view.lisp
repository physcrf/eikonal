;;; document-focus-view.lisp --- UC1.6：document/cursor 的 GUI 投影适配器。
;;;
;;; 合同（batch11 包内 UC1 任务页 §D6）：
;;;   - `eikonal.editor.surface:document-focus-view` 是**唯一**几何/命中实现者；
;;;   - 每个 pane 一个实例（懒建、缓存），不把几何副本存回 pane；
;;;   - 实现 focus 的 `view-*` 协议，几何仍来自 document-surface 现有的
;;;     stop-geometry / caret-cell / hit-test；
;;;   - `document-surface-pane` 上的 CLIM `projection-*` 方法只转发到这里，
;;;     不新增第二套 cache。
;;;
;;; 本文件只做转换：位置是 document 的值，几何是窗格坐标的矩形；它不写 cursor，
;;; 不拥有内容，也不参与绘制（绘制仍由 document-surface-paint 拥有）。
(cl:in-package #:eikonal.editor.surface)

(defclass document-focus-view (eikonal.focus:view)
  ((pane :initarg :pane :reader document-focus-view-pane))
  (:documentation
   "一个 document-surface-pane 的 focus 投影宿主（只做几何/命中转换）。"))

(defun document-surface-focus-view (pane)
  "PANE 的 `document-focus-view`（懒建；每个 pane 一个）。"
  (or (document-surface-pane-focus-view pane)
      (setf (document-surface-pane-focus-view pane)
            (make-instance 'document-focus-view :pane pane))))

(defun %document-focus-view-location-document (location)
  (let ((navigable (and location (eikonal.focus:location-navigable location))))
    (and navigable (eikonal.focus:navigable-document navigable))))

(defun %document-focus-view-caret-width (pane layout index offset position
                                         ascent descent)
  (multiple-value-bind (cell-width character style)
      (document-surface-caret-cell layout index offset nil position nil)
    (declare (ignore character style))
    (if (and cell-width (plusp cell-width))
        cell-width
        (document-surface-blank-caret-width pane ascent descent))))

(defun %document-focus-view-rect->geometry (rect &optional (role :caret))
  (when rect
    (multiple-value-bind (x1 y1 x2 y2)
        (eikonal.clim:bounding-rectangle* rect)
      (eikonal.focus:make-geometry-rect
       :rect (eikonal.focus:make-rect x1 y1 (- x2 x1) (- y2 y1))
       :space :content
       :role role))))

;;; ---------------------------------------------------------------------------
;;; view 协议
;;; ---------------------------------------------------------------------------

(defmethod eikonal.focus:view-location-geometry ((view document-focus-view)
                                                 location)
  "LOCATION 在窗格坐标里的光标矩形（含滚动）；算不出来给 NIL。"
  (let* ((pane (document-focus-view-pane view))
         (layout (document-surface-layout pane))
         (position (and location (eikonal.focus:location-position location)))
         (document (%document-focus-view-location-document location))
         (state (and pane (document-surface-session pane)
                     (base:session-view-state
                      (document-surface-session pane)))))
    (when (and pane layout position document)
      (let* ((index (doc:document-position-index position))
             (offset (doc:document-position-offset position))
             (scroll (or (and state (base:view-state-scroll state)) 0))
             (draw-y (document-surface-content-origin-y scroll pane)))
        ;; 查询的位置就是 PANE 当前光标时，几何必须与绘制/擦除用的
        ;; `DOCUMENT-SURFACE-RESOLVE-CARET` 完全一致：行内对象右缘停靠位
        ;; （affinity `:AFTER`）的 x 与 2px 窄条宽度只在那里解析。少了这一条，
        ;; 擦除矩形落到对象左缘，真实画在右缘的细光标刷不出来（用户
        ;; 2026-12-15：「行间公式最右边没有位置可以停留，直接到下一行」）。
        (let* ((caret (eikonal.editor.surface:document-surface-caret pane))
               (current-p (and caret
                               (eql index (doc:document-position-index caret))
                               (eql offset (doc:document-position-offset caret)))))
          (multiple-value-bind (x y ascent descent width)
              (if current-p
                  (multiple-value-bind (ignored side rx ry ra rd rw)
                      (document-surface-resolve-caret pane :layout layout)
                    (declare (ignore ignored side))
                    (values rx ry ra rd rw))
                  (multiple-value-bind (px py pa pd)
                      (document-surface-caret-pixels
                       pane layout index offset nil position)
                    (values px py pa pd
                            (and px (%document-focus-view-caret-width
                                     pane layout index offset position pa pd)))))
            (when (and x y width)
              (let ((height (+ (or ascent 0) (or descent 0))))
                (eikonal.focus:make-geometry-rect
                 :rect (eikonal.focus:make-rect x (+ y draw-y) width height)
                 :space :content
                 :role :caret)))))))))

(defmethod eikonal.focus:view-cursor-geometry ((view document-focus-view)
                                               cursor)
  "CURSOR 的几何：光标矩形 + 活动选区的矩形（按 selection 角色）。"
  (let* ((pane (document-focus-view-pane view))
         (location (eikonal.focus:cursor-location cursor))
         (session (and pane (document-surface-session pane)))
         (state (and session (base:session-view-state session)))
         (caret (and location
                     (eikonal.focus:view-location-geometry view location)))
         (selection (and state (base:view-state-selection state))))
    (append (when caret (list caret))
            (when (and selection pane)
              (mapcar (lambda (rect)
                        (%document-focus-view-rect->geometry rect :selection))
                      (%document-surface-selection-change-rects
                       pane
                       (doc:document-range-start selection)
                       (doc:document-range-end selection)))))))

(defun %document-focus-view-hit-rect-p (rect x y)
  (and rect
       (<= (eikonal.focus:rect-x rect) x
           (+ (eikonal.focus:rect-x rect) (eikonal.focus:rect-width rect)))
       (<= (eikonal.focus:rect-y rect) y
           (+ (eikonal.focus:rect-y rect) (eikonal.focus:rect-height rect)))))

(defun %document-focus-view-cursor-at (document gap)
  (make-instance 'eikonal.focus:text-cursor
                 :location (eikonal.focus:make-location
                            :navigable document
                            :position gap
                            :revision (doc:document-revision document))))

(defun %document-focus-view-lines-at-y (layout y draw-y)
  "内容行里垂直范围包含窗格 Y 的行；含嵌套表格 cell 行。"
  (let ((content-y (- y draw-y))
        (lines '()))
    (loop for line across (eikonal.typesetting:layout-content-lines layout)
          for top = (eikonal.typesetting:content-line-y line)
          for bottom = (+ top
                          (eikonal.typesetting:content-line-ascent line)
                          (eikonal.typesetting:content-line-descent line))
          when (<= top content-y bottom)
            do (push line lines))
    (nreverse lines)))

(defun %document-focus-view-nearest-cursor (view document x y)
  "按几何找包含 (X, Y) 的缝隙。

LAYOUT-GAP-AT-PIXEL 对嵌套表格 cell 的 y 归属不可靠（同一像素可能落到相邻
cell 的行）；几何是唯一真相，所以命中回退到「canonical gap 的矩形」。
只在 layout 命中不落在自己的矩形里时才走这里。**只扫 Y 所在的内容行**（含
嵌套 cell 行），不再从文档头逐字符扫到尾：聊天转录这类 19k 节点的文档上，
后者会让一次点空白变成几十秒的整篇几何扫描（2026-12-15 卡顿）。
"
  (let* ((pane (document-focus-view-pane view))
         (session (and pane (document-surface-session pane)))
         (layout (and session (document-surface-layout pane))))
    (when (and pane layout)
      (let* ((state (base:session-view-state session))
             (scroll (or (and state (base:view-state-scroll state)) 0))
             (draw-y (document-surface-content-origin-y scroll pane))
             (best nil)
             (best-distance nil))
        (dolist (line (%document-focus-view-lines-at-y layout y draw-y))
          (let* ((line-box (eikonal.typesetting:content-line-line line))
                 (position (eikonal.buffer:document-position-gap
                            document
                            (eikonal.typesetting:line-box-start-position line-box)))
                 (end (eikonal.buffer:document-position-gap
                       document
                       (eikonal.typesetting:line-box-end-position line-box))))
            (when (and position end)
              (loop while position
                    do (let* ((location (eikonal.focus:make-location
                                         :navigable document :position position
                                         :revision (doc:document-revision document)))
                              ; swallow-ok: 文档 focus-view 几何/命中探测回落；正文数据不受影响
                              (geometry (ignore-errors
                                          (eikonal.focus:view-location-geometry
                                           view location)))
                              (rect (and geometry
                                         (eikonal.focus:geometry-rect-rect geometry))))
                         (when (and rect (%document-focus-view-hit-rect-p rect x y))
                           (let ((distance
                                   (+ (abs (- x (+ (eikonal.focus:rect-x rect)
                                                   (/ (eikonal.focus:rect-width rect) 2))))
                                      (abs (- y (+ (eikonal.focus:rect-y rect)
                                                   (/ (eikonal.focus:rect-height rect) 2)))))))
                             (when (or (null best-distance) (< distance best-distance))
                               (setf best position best-distance distance))))
                         (when (doc:position= position end)
                           (return))
                         (setf position
                               (eikonal.buffer:document-position-character-next
                                document position))
                         ;; 行尾可能是块边界（如图片后接题注块），
                         ;; CHARACTER-NEXT 到不了该位置，会一路扫到文档尾；
                         ;; 一旦越过 END 就不再是本行的字符位置，立即停。
                         (when (and position (doc:position< end position))
                           (return)))))))
        (and best (%document-focus-view-cursor-at document best))))))

(defmethod eikonal.focus:view-cursor-at-point ((view document-focus-view)
                                               x y space)
  "窗格坐标 (X, Y) → text-cursor；:content/:pane 是同一套窗格像素。

几何用窗格 y（含滚动），命中入口要 content y，所以这里减掉内容原点；
layout 命中先试；嵌套表格 cell 的 y 不可靠时回退到按几何扫描。
"
  (let* ((pane (document-focus-view-pane view))
         (session (document-surface-session pane))
         (document (and session (base:session-document session)))
         (state (and session (base:session-view-state session)))
         (scroll (or (and state (base:view-state-scroll state)) 0))
         (draw-y (document-surface-content-origin-y scroll pane)))
    (when (and document (member space '(:content :pane) :test #'eq))
      (let* ((hit (document-surface-cursor-at-pixel pane x (- y draw-y)))
             (hit-geometry
               (and hit
                    ; swallow-ok: 文档 focus-view 几何/命中探测回落；正文数据不受影响
                    (ignore-errors
                      (eikonal.focus:view-cursor-geometry view hit))))
             (hit-rect (and hit-geometry
                            (eikonal.focus:geometry-rect-rect
                             (first hit-geometry)))))
        (if (and hit hit-rect (%document-focus-view-hit-rect-p hit-rect x y))
            hit
            (or (%document-focus-view-nearest-cursor view document x y)
                hit))))))

(defmethod eikonal.focus:view-rect->cursor ((view document-focus-view)
                                            geometry-rect)
  "GEOMETRY-RECT 的中心 → cursor；与 view-location-geometry 互逆。"
  (let ((rect (eikonal.focus:geometry-rect-rect geometry-rect)))
    (when rect
      (eikonal.focus:view-cursor-at-point
       view
       (+ (eikonal.focus:rect-x rect) (/ (eikonal.focus:rect-width rect) 2))
       (+ (eikonal.focus:rect-y rect) (/ (eikonal.focus:rect-height rect) 2))
       :content))))

(defmethod eikonal.focus:view-ensure-visible ((view document-focus-view)
                                              cursor)
  "返回 (values DX DY) 滚动量：把 CURSOR 的矩形带进视口；不改 scroll。"
  (let* ((pane (document-focus-view-pane view))
         (geometry (eikonal.focus:view-cursor-geometry view cursor))
         (rect (and geometry (eikonal.focus:geometry-rect-rect (first geometry))))
         ; swallow-ok: 文档 focus-view 几何/命中探测回落；正文数据不受影响
         (pane-height (or (ignore-errors
                            (round (eikonal.clim:bounding-rectangle-height pane)))
                          0))
         (padding (document-surface-body-padding pane)))
    (when (and rect (plusp pane-height))
      (let ((top (eikonal.focus:rect-y rect))
            (bottom (+ (eikonal.focus:rect-y rect)
                       (eikonal.focus:rect-height rect))))
        (cond
          ((< top padding) (values 0 (- padding top)))
          ((> bottom (- pane-height padding))
           (values 0 (- (- pane-height padding) bottom)))
          (t (values 0 0)))))))

(defmethod eikonal.focus:view-scroll ((view document-focus-view)
                                      cursor delta space)
  "把 DELTA 作为滚动量返回；真正应用由 view-scroll/scroll 层决定。"
  (declare (ignore cursor space))
  (values 0 delta))

(defmethod eikonal.focus:view-preferred-cell ((view document-focus-view)
                                               cursor hint)
  "goal 是 cursor 的状态；投影只读。"
  (declare (ignore hint))
  (and (typep cursor 'eikonal.focus:text-cursor)
       (eikonal.focus:cursor-goal cursor)))

;;; ---------------------------------------------------------------------------
;;; CLIM projection-pane 转发（CG6.2 泛型；本文件是唯一几何实现者）
;;; ---------------------------------------------------------------------------

(defun %document-surface-focus-view-state (pane)
  (let ((session (document-surface-session pane)))
    (and session (base:session-view-state session))))

(defun %document-focus-view-rect->region (rect)
  (and rect
       (eikonal.clim:make-bounding-rectangle
        (eikonal.focus:rect-x rect)
        (eikonal.focus:rect-y rect)
        (+ (eikonal.focus:rect-x rect) (eikonal.focus:rect-width rect))
        (+ (eikonal.focus:rect-y rect) (eikonal.focus:rect-height rect)))))

(defun %document-focus-view-geometry->pane-region (geometry &key (margin 0))
  "focus geometry-rect → pane 坐标的 CLIM region；MARGIN 给擦除余量。"
  (let ((rect (and geometry (eikonal.focus:geometry-rect-rect geometry))))
    (when rect
      (let ((x (eikonal.focus:rect-x rect))
            (y (eikonal.focus:rect-y rect))
            (width (eikonal.focus:rect-width rect))
            (height (eikonal.focus:rect-height rect)))
        (eikonal.clim:make-bounding-rectangle
         (- x margin) (- y margin)
         (+ x width margin) (+ y height margin))))))

(defmethod eikonal.clim:projection-revision ((pane document-surface-pane))
  "revision = layout 身份 + document revision；layout 失效时新对象换 revision。
滚动不改 layout，因此由 eikonal 的 damage 路径处理，不触发整块投影重画。"
  (let* ((layout (document-surface-layout pane))
         (session (document-surface-session pane))
         (document (and session (base:session-document session))))
    (list layout (and document (doc:document-revision document)))))

(defmethod eikonal.clim:projection-layout ((pane document-surface-pane)
                                           width height)
  (declare (ignore width height))
  (document-surface-layout pane))

(defmethod eikonal.clim:projection-content-region ((pane document-surface-pane))
  "整块窗格；内容高度由 layout 决定。"
  (declare (ignore pane))
  nil)

(defmethod eikonal.clim:projection-caret-region ((pane document-surface-pane))
  "IME/装饰锚点：唯一来源是 `DOCUMENT-SURFACE-CARET-RECT`。"
  (document-surface-caret-rect pane))

(defmethod eikonal.clim:projection-draw ((pane document-surface-pane) region)
  "The single content-drawing implementation for this pane.

Damage calls it through REPAINT-REGION and the projection expose path calls it
through the mixin's HANDLE-REPAINT; both get the same clip band and display.
The retained-content replay path is still eikonal's expose optimization, but it
does not duplicate the draw code."
  (let ((region (unless (eql region eikonal.clim:+everywhere+) region)))
    (multiple-value-bind (x1 y1 x2 y2)
        (if region
            (eikonal.clim:bounding-rectangle* region)
            (values nil nil nil nil))
      (declare (ignore x1 x2))
      (let ((*document-surface-clip-band*
              (and y1 y2 (cons y1 y2))))
        ;; **这里自己把介质裁到 REGION**：投影 mixin 的 `HANDLE-REPAINT :AROUND`
        ;; 在版面失效时直接调 `PROJECTION-DRAW`，不像 damage 队列那样先设 medium
        ;; 裁剪区。聊天的背景绘制器按整块气泡填色，不裁就会盖掉暴露区之外的用户
        ;; 气泡文字（2026-12-14 用户报「输入内容之后蓝色气泡的字符显示时断时续」；
        ;; 活窗记录里正是 `clip=+everywhere+`、`band=(0 . 1)` 那一次）。damage 队列
        ;; 与 HANDLE-REPAINT 的主方法已经设过裁剪切，这里的交集是幂等的。
        (if region
            (eikonal.clim:with-drawing-clip (pane region)
              (document-surface-display (eikonal.clim:pane-frame pane) pane))
            (document-surface-display (eikonal.clim:pane-frame pane) pane))))))

(defmethod eikonal.clim:projection-hit-test ((pane document-surface-pane) x y)
  "窗格坐标 → interaction-target（value 是 cursor）；与 view-location-geometry 互逆。

CLIM 只认 target；父级 presentation/translator 仍优先于这个文本 target。
"
  (let* ((view (document-surface-focus-view pane))
         (cursor (eikonal.focus:view-cursor-at-point view x y :content)))
    (when cursor
      (let* ((location (eikonal.focus:cursor-location cursor))
             (geometry (and location
                            (eikonal.focus:view-location-geometry view location)))
             (region (%document-focus-view-rect->region
                      (and geometry (eikonal.focus:geometry-rect-rect geometry))))
             (document (eikonal.focus:navigable-document
                        (eikonal.focus:location-navigable location))))
        (eikonal.clim:make-interaction-target
         :type :cursor
         :value cursor
         :region region
         :capabilities '(:caret :text)
         :revision (and document (doc:document-revision document)))))))

(defmethod eikonal.clim:dispatch-target-gesture
    ((pane document-surface-pane) target gesture)
  "Text/cell target: the existing click handler is the gesture implementation.

Presentation-carrying targets never reach this method (DISPATCH-INTERACTION-
TARGET returns :PRESENTATION first), so links/blocks keep their translator."
  (if (and (consp gesture) (eq (first gesture) :left-press))
      (progn
        (document-surface-click
         pane (getf (rest gesture) :x) (getf (rest gesture) :y)
         :shift (getf (rest gesture) :shift))
        :handled)
      :passthrough))

(defmethod eikonal.clim:projection-position-region ((pane document-surface-pane)
                                                    position)
  (let* ((session (document-surface-session pane))
         (document (and session (base:session-document session)))
         (location (and document position
                        (eikonal.focus:make-location
                         :navigable document :position position
                         :revision (doc:document-revision document))))
         (geometry (and location
                        (eikonal.focus:view-location-geometry
                         (document-surface-focus-view pane) location))))
    (%document-focus-view-rect->region
     (and geometry (eikonal.focus:geometry-rect-rect geometry)))))

(defmethod eikonal.clim:projection-ensure-visible ((pane document-surface-pane)
                                                   position)
  (let* ((session (document-surface-session pane))
         (document (and session (base:session-document session)))
         (location (and document position
                        (eikonal.focus:make-location
                         :navigable document :position position
                         :revision (doc:document-revision document))))
         (cursor (and location
                      (make-instance 'eikonal.focus:text-cursor
                                     :location location))))
    (and cursor
         (eikonal.focus:view-ensure-visible
          (document-surface-focus-view pane) cursor))))

;;; ---------------------------------------------------------------------------
;;; navigable-hit-test：document/table 的 GUI 方法（CG6.4 只做 target 分派）
;;; ---------------------------------------------------------------------------

(defun %document-surface-focus-hit-test (navigable x y space)
  (let ((pane (document-surface-current-pane)))
    (let ((document (eikonal.focus:navigable-document navigable)))
      (when (and pane document
                 (eq document (document-surface-document pane)))
        (eikonal.focus:view-cursor-at-point
         (document-surface-focus-view pane) x y space)))))

(defmethod eikonal.focus:navigable-hit-test ((document doc:document) x y space)
  (%document-surface-focus-hit-test document x y space))

(defmethod eikonal.focus:navigable-hit-test
    ((navigable eikonal.base::table-navigable) x y space)
  "表格 scope 的命中交给同一个投影视图；位置仍是根 document 的值。"
  (%document-surface-focus-hit-test navigable x y space))
