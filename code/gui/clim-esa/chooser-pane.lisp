;;; CHOOSER-PANE.LISP --- GM2.2: 非阻塞列表选择浮层的宿主。
;;;
;;; 视觉/几何只在 CHOOSER-CARD.LISP；这里跟 ASK-PANE 同一类 host：把一块自绘
;;; sheet 挂到迷你缓冲上方的 rack，用 eikonal.focus 的 list cursor / picker 管
;;; 选中与滚动，键和点击都排队到 frame 线程再改状态。选择完回调调用方，不新开
;;; frame、不冻结命令循环。
;;;
;;; 这是「从闭集里选一个/多个」的入口，身份选择器和 GM2.3 的主题/包/restart
;;; 都走 CHOOSE-FROM-LIST；旧的 CHOOSE-ONE/CHOOSE-MANY 仍留给表单/离屏探针。

(cl:in-package #:eikonal.editor.base)

(defparameter +chooser-pane-edge+ 4
  "卡片本体到 overlay pane 边缘的留白（右边/下边要放 3px 伪阴影）。")
(defparameter +chooser-pane-default-width+ 560)
(defparameter +chooser-pane-top-margin+ 80
  "卡片顶部至少留出的窗口高度（和 ask-pane 的 80 一致）。")

(defstruct (chooser-pane-state (:constructor %make-chooser-pane-state))
  frame pane items cursor picker done result cancelled callback marks
  focus eyebrow title multi-select filter-p viewport-height
  card-rect timeout
  (pending-motion nil)
  (motion-queued-p nil)
  (motion-lock (eikonal.clim.sys:make-lock "chooser motion")))

(defclass chooser-pane (eikonal.clim:sheet-overlay-mixin
                        eikonal.clim:application-pane)
  ((state :initarg :state :reader chooser-pane-state))
  (:documentation "迷你缓冲上方的非阻塞选择卡；尺寸就是卡片本体 + 阴影留白。"))

;;; ---------------------------------------------------------------------------
;;; 状态读口：picker 的过滤结果映射回调用方的条目 plist
;;; ---------------------------------------------------------------------------

(defun chooser-pane-picker-rows (state)
  (let ((picker (chooser-pane-state-picker state)))
    (and picker (eikonal.focus:picker-rows picker))))

(defun chooser-pane-source-index (state row)
  (or (eikonal.focus:list-row-source-index row) 0))

(defun chooser-pane-row-item (state row)
  (nth (chooser-pane-source-index state row)
       (chooser-pane-state-items state)))

(defun chooser-pane-filtered-items (state)
  "picker 当前过滤结果（按显示顺序）对应的条目 plist 列表。"
  (loop for row across (or (chooser-pane-picker-rows state) #())
        collect (chooser-pane-row-item state row)))

(defun chooser-pane-filtered-source-indices (state)
  (loop for row across (or (chooser-pane-picker-rows state) #())
        collect (chooser-pane-source-index state row)))

(defun chooser-pane-current-position (state)
  (let* ((cursor (chooser-pane-state-cursor state))
         (location (and cursor (eikonal.focus:cursor-location cursor))))
    (and location (eikonal.focus:location-position location))))

(defun chooser-pane-current-row (state)
  (let ((position (chooser-pane-current-position state)))
    (and position (aref (chooser-pane-picker-rows state) position))))

(defun chooser-pane-current-item (state)
  (let ((row (chooser-pane-current-row state)))
    (and row (chooser-pane-row-item state row))))

(defun chooser-pane-current-source-index (state)
  (let ((row (chooser-pane-current-row state)))
    (and row (chooser-pane-source-index state row))))

;;; ---------------------------------------------------------------------------
;;; 绘制
;;; ---------------------------------------------------------------------------

(defun chooser-pane-display (frame pane)
  (declare (ignore frame))
  (let* ((state (chooser-pane-state pane))
         (picker (chooser-pane-state-picker state))
         (items (chooser-pane-filtered-items state))
         (filtered-indices (chooser-pane-filtered-source-indices state))
         (position (chooser-pane-current-position state))
         (scroll (and picker (eikonal.focus:picker-model-scroll picker)))
         (marks (loop for source-index in filtered-indices
                      for display-position from 0
                      when (member source-index (chooser-pane-state-marks state))
                        collect display-position))
         (query (and picker (eikonal.focus:picker-model-query picker)))
         (rect (chooser-pane-state-card-rect state)))
    ;; 浮层 pane 比卡片本体大 4px（放阴影）；这圈必须跟着主题背景，
    ;; 否则暗色主题下卡外就是一圈白（GM2.2 暗色图）。
    (eikonal.clim:draw-rectangle*
     pane 0 0
     (eikonal.clim:bounding-rectangle-width pane)
     (eikonal.clim:bounding-rectangle-height pane)
     :filled t
     :ink (chooser-card-ink :default :background
                            eikonal.clim:+white+))
    (when rect
      (draw-chooser-card
       pane rect items
       :selection position
       :marks marks
       :scroll (or scroll 0)
       :viewport-height (chooser-pane-state-viewport-height state)
       :eyebrow (chooser-pane-state-eyebrow state)
       :title (chooser-pane-state-title state)
       :multi-select (chooser-pane-state-multi-select state)
       :filter (and query (plusp (length query)) query)
       :empty-message "没有匹配项"))))

(defun chooser-pane-refresh (state)
  "只重画浮层这一块；不动转录区/编辑器正文。"
  (let ((frame (chooser-pane-state-frame state))
        (pane (chooser-pane-state-pane state)))
    (when (and frame pane (eikonal.clim:sheet-grafted-p pane))
      (eikonal.clim:redisplay-frame-pane frame pane :force-p t))))

;;; ---------------------------------------------------------------------------
;;; 焦点/binding：沿用 ASK-PANE 的 modal 宿主（唯一 port-focus 写点是 binding hook）
;;; ---------------------------------------------------------------------------

(defun chooser-pane-focus-open (state &key restore-target)
  (let* ((frame (chooser-pane-state-frame state))
         (pane (chooser-pane-state-pane state))
         (cursor (chooser-pane-state-cursor state))
         (focus (make-instance 'ask-pane-focus-frame
                               :port (eikonal.clim:port frame)
                               :restore-target
                               (or restore-target
                                   (ignore-errors
                                     (eikonal.clim:port-keyboard-input-focus
                                      (eikonal.clim:port frame)))))))
    (eikonal.focus:register-cursor focus cursor)
    (eikonal.focus:activate-binding focus cursor
                                    :kind :chooser
                                    :pane pane
                                    :event-target pane
                                    :reason :modal-push)
    (frame-focus-modal-enter frame focus :kind :modal :owner :chooser
                             :cursor cursor :event-target pane)
    (setf (chooser-pane-state-focus state) focus)
    (%ask-pane-refresh-caret-pane frame)
    focus))

(defun chooser-pane-focus-close (state)
  (let ((focus (chooser-pane-state-focus state))
        (frame (chooser-pane-state-frame state)))
    (when focus
      (eikonal.focus::deactivate-binding focus :reason :modal-pop)
      (frame-focus-modal-leave frame focus)
      (setf (chooser-pane-state-focus state) nil)
      (%ask-pane-refresh-caret-pane frame))
    focus))

;;; ---------------------------------------------------------------------------
;;; 选择/关闭
;;; ---------------------------------------------------------------------------

(defun chooser-pane-multi-result (state)
  "按调用方条目顺序返回勾选值；过滤不影响结果顺序。"
  (loop for item in (chooser-pane-state-items state)
        for index from 0
        when (member index (chooser-pane-state-marks state))
          collect (chooser-item-value item)))

(defun chooser-pane-finish (state &key cancel result)
  "关闭选择卡并回调；DONE 在回调返回后才置真（与 ASK-PANE 一致）。"
  (unless (chooser-pane-state-done state)
    (let* ((frame (chooser-pane-state-frame state))
           (pane (chooser-pane-state-pane state))
           (callback (chooser-pane-state-callback state)))
      (unless cancel
        (if (chooser-pane-state-multi-select state)
            (setf result (chooser-pane-multi-result state))
            (let ((item (chooser-pane-current-item state)))
              (unless (and item (not (chooser-item-disabled-p item)))
                (return-from chooser-pane-finish nil))
              (setf result (chooser-item-value item)))))
      (setf (chooser-pane-state-result state) result
            (chooser-pane-state-cancelled state) (not (null cancel)))
      (with-noted-errors () (close-overlay frame :chooser))
      (with-noted-errors () (chooser-pane-focus-close state))
      (with-noted-errors ()
        (let ((parent (and pane (eikonal.clim:sheet-parent pane))))
          (when parent
            (eikonal.clim:sheet-disown-child parent pane))))
      (unwind-protect
           (when callback
             (funcall callback result (not (null cancel))))
        (setf (chooser-pane-state-done state) t))))
  state)

(defun chooser-pane-submit (state &key cancel)
  "从任意线程排队提交/取消。"
  (eikonal.clim:queue-function-event
   (eikonal.clim:frame-top-level-sheet (chooser-pane-state-frame state))
   (lambda () (chooser-pane-finish state :cancel cancel)))
  state)

(defun chooser-pane-result (state)
  (chooser-pane-state-result state))

(defun chooser-pane-cancelled-p (state)
  (chooser-pane-state-cancelled state))

(defun chooser-pane-done-p (state)
  (chooser-pane-state-done state))

(defun chooser-pane-close (state)
  "只关闭（不回调），给探针/取消路径用。"
  (when (and state (not (chooser-pane-state-done state)))
    (setf (chooser-pane-state-done state) t)
    (let ((frame (chooser-pane-state-frame state))
          (pane (chooser-pane-state-pane state)))
      (with-noted-errors () (close-overlay frame :chooser))
      (with-noted-errors () (chooser-pane-focus-close state))
      (with-noted-errors ()
        (let ((parent (and pane (eikonal.clim:sheet-parent pane))))
          (when parent (eikonal.clim:sheet-disown-child parent pane)))))
    state))

;;; ---------------------------------------------------------------------------
;;; 键盘/鼠标
;;; ---------------------------------------------------------------------------

(defun chooser-pane-jump (state position)
  (let* ((cursor (chooser-pane-state-cursor state))
         (picker (chooser-pane-state-picker state))
         (rows (chooser-pane-picker-rows state))
         (count (if rows (length rows) 0)))
    (when (and cursor (<= 0 position) (< position count))
      (eikonal.focus:cursor-jump
       cursor
       (eikonal.focus:make-location
        :navigable (eikonal.focus:picker-model-navigable picker)
        :position position
        :revision 0))
      (eikonal.focus:picker-ensure-cursor-visible picker))))

(defun chooser-pane-move (state delta)
  (let* ((cursor (chooser-pane-state-cursor state))
         (picker (chooser-pane-state-picker state))
         (rows (chooser-pane-picker-rows state)))
    (when (and cursor picker rows (plusp (length rows)))
      (eikonal.focus:cursor-move
       cursor
       (eikonal.focus:make-move-operation
        :unit :item
        :direction (if (minusp delta) :prev :next)
        :count (abs delta)))
      (eikonal.focus:picker-ensure-cursor-visible picker))))

(defun chooser-pane-toggle-mark (state &optional source-index)
  (let ((index (or source-index (chooser-pane-current-source-index state))))
    (when index
      (let ((item (nth index (chooser-pane-state-items state))))
        (unless (chooser-item-disabled-p item)
          (if (member index (chooser-pane-state-marks state))
              (setf (chooser-pane-state-marks state)
                    (remove index (chooser-pane-state-marks state)))
              (push index (chooser-pane-state-marks state)))
          (setf (chooser-pane-state-marks state)
                (sort (chooser-pane-state-marks state) #'<))
          t)))))

(defun chooser-pane-choose (state)
  (if (chooser-pane-state-multi-select state)
      (chooser-pane-finish state)
      (let ((item (chooser-pane-current-item state)))
        (when (and item (not (chooser-item-disabled-p item)))
          (chooser-pane-finish state)))))

(defun chooser-pane-type-ahead (state character)
  (let ((picker (chooser-pane-state-picker state)))
    (when (and picker (characterp character) (graphic-char-p character))
      (eikonal.focus:picker-type-ahead picker character)
      t)))

(defun chooser-pane-type-ahead-backspace (state)
  (let ((picker (chooser-pane-state-picker state)))
    (when picker
      (eikonal.focus:picker-type-ahead-backspace picker)
      t)))

(defun chooser-pane-key-press (state event)
  (let* ((name (ignore-errors (eikonal.clim:keyboard-event-key-name event)))
         (character (ignore-errors (eikonal.clim:keyboard-event-character event)))
         (named (and name (string-upcase (symbol-name name)))))
    (cond
      ((or (member named '("UP" "KP-UP") :test #'string=)
           (member name '(:up :kp-up) :test #'equal))
       (chooser-pane-move state -1))
      ((or (member named '("DOWN" "KP-DOWN") :test #'string=)
           (member name '(:down :kp-down) :test #'equal))
       (chooser-pane-move state 1))
      ((or (member named '("HOME" "KP-HOME") :test #'string=)
           (member name '(:home :kp-home) :test #'equal))
       (chooser-pane-jump state 0))
      ((or (member named '("END" "KP-END") :test #'string=)
           (member name '(:end :kp-end) :test #'equal))
       (let ((rows (chooser-pane-picker-rows state)))
         (when rows
           (chooser-pane-jump state (max 0 (1- (length rows)))))))
      ((or (member named '("RETURN" "ENTER" "NEWLINE" "KP-ENTER" "LINEFEED")
                   :test #'string=)
           (member name '(:return :enter :newline :kp-enter) :test #'equal))
       (chooser-pane-choose state))
      ((or (member named '("ESCAPE" "ABORT" "CANCEL") :test #'string=)
           (member name '(:escape :abort :cancel) :test #'equal))
       (chooser-pane-finish state :cancel t))
      ((or (equal name :space) (and (characterp character)
                                    (char= character #\Space)))
       (when (chooser-pane-state-multi-select state)
         (chooser-pane-toggle-mark state)))
      ((and (not (chooser-pane-state-filter-p state))
            (characterp character) (digit-char-p character))
       (let* ((index (1- (digit-char-p character)))
              (rows (chooser-pane-picker-rows state)))
         (when (and rows (< index (length rows)) (>= index 0))
           (chooser-pane-jump state index)
           (if (chooser-pane-state-multi-select state)
               (chooser-pane-toggle-mark state)
               (chooser-pane-choose state)))))
      ((and (chooser-pane-state-filter-p state)
            (or (member named '("BACKSPACE" "DELETE") :test #'string=)
                (member name '(:backspace :delete) :test #'equal)))
       (chooser-pane-type-ahead-backspace state))
      ((and (chooser-pane-state-filter-p state)
            (characterp character)
            (graphic-char-p character))
       (chooser-pane-type-ahead state character))
      (t nil))
    (unless (chooser-pane-state-done state)
      (chooser-pane-refresh state))))

(defun chooser-pane-row-at-pane-y (state y)
  (let* ((rect (chooser-pane-state-card-rect state))
         (picker (chooser-pane-state-picker state))
         (local-y (and rect picker
                       (- y
                          (eikonal.clim:bounding-rectangle-min-y rect)
                          +chooser-card-padding+
                          +chooser-card-header-height+))))
    (and local-y (>= local-y 0)
         (eikonal.focus:picker-row-at-y picker local-y))))

(defun chooser-pane-hover (state x y)
  (declare (ignore x))
  (let ((row (chooser-pane-row-at-pane-y state y))
        (old (chooser-pane-current-position state)))
    (when (and row (not (eql row old)))
      (chooser-pane-jump state row)
      (chooser-pane-refresh state)
      t)))

(defun chooser-pane-click (state x y)
  (declare (ignore x))
  (let ((row (chooser-pane-row-at-pane-y state y)))
    (cond
      ((null row) nil)
      (t
       (chooser-pane-jump state row)
       (if (chooser-pane-state-multi-select state)
           (progn (chooser-pane-toggle-mark state)
                  (chooser-pane-refresh state))
           (chooser-pane-choose state))
       t))))

(defun chooser-pane-handle-event (state event)
  (cond
    ((typep event 'eikonal.clim:key-press-event)
     (chooser-pane-key-press state event))
    ((typep event 'eikonal.clim:pointer-button-press-event)
     (let ((x (ignore-errors (eikonal.clim:pointer-event-x event)))
           (y (ignore-errors (eikonal.clim:pointer-event-y event))))
       (when (and x y)
         (chooser-pane-click state x y))))
    ((typep event 'eikonal.clim:pointer-motion-event)
     (let ((x (ignore-errors (eikonal.clim:pointer-event-x event)))
           (y (ignore-errors (eikonal.clim:pointer-event-y event))))
       (when (and x y)
         (chooser-pane-hover state x y))))
    (t nil)))

(defmethod eikonal.clim:dispatch-event ((pane chooser-pane) event)
  "端口线程只把键/指针事件排队到 frame 线程；状态只在 frame 线程改。"
  (let* ((state (chooser-pane-state pane))
         (frame (chooser-pane-state-frame state))
         (sheet (eikonal.clim:frame-top-level-sheet frame)))
    (cond
      ((typep event 'eikonal.clim:pointer-motion-event)
       ;; 鼠标移动频率比 frame 处理快；只排一个待处理事件，新的移动覆盖旧的。
       ;; 否则快速划过若干行会排出一长串回调，高亮追着指针跑。
       (let ((queue-p nil))
         (eikonal.clim.sys:with-lock-held ((chooser-pane-state-motion-lock state))
           (setf (chooser-pane-state-pending-motion state) event)
           (unless (chooser-pane-state-motion-queued-p state)
             (setf (chooser-pane-state-motion-queued-p state) t
                   queue-p t)))
         (when queue-p
           (eikonal.clim:queue-function-event
            sheet
            (lambda ()
              (let ((latest nil))
                (eikonal.clim.sys:with-lock-held ((chooser-pane-state-motion-lock state))
                  (setf latest (chooser-pane-state-pending-motion state)
                        (chooser-pane-state-pending-motion state) nil
                        (chooser-pane-state-motion-queued-p state) nil))
                (when latest
                  (chooser-pane-handle-event state latest))))))
         nil))
      ((typep event '(or eikonal.clim:key-press-event
                         eikonal.clim:pointer-button-press-event))
       (eikonal.clim:queue-function-event
        sheet
        (lambda () (chooser-pane-handle-event state event)))
       nil)
      (t (call-next-method)))))

;;; ---------------------------------------------------------------------------
;;; 打开
;;; ---------------------------------------------------------------------------

(defun chooser-pane-card-rect (state)
  (let* ((pane (chooser-pane-state-pane state))
         (width (eikonal.clim:bounding-rectangle-width pane))
         (height (eikonal.clim:bounding-rectangle-height pane)))
    (eikonal.clim:make-bounding-rectangle
     +chooser-pane-edge+ +chooser-pane-edge+
     (- width +chooser-pane-edge+)
     (- height +chooser-pane-edge+))))

(defun chooser-anchor-rect (anchor parent)
  "ANCHOR 在 PARENT 坐标里的 (:X :Y :WIDTH :HEIGHT)；ANCHOR 也可已是这样的 plist。"
  (cond
    ((null anchor) nil)
    ((typep anchor 'eikonal.clim:sheet)
     (let ((transform (ignore-errors
                        (eikonal.clim:sheet-delta-transformation anchor parent))))
       (when transform
         (multiple-value-bind (x1 y1 x2 y2)
             (eikonal.clim:bounding-rectangle*
              (eikonal.clim:transform-region transform
                                             (eikonal.clim:sheet-region anchor)))
           (list :x x1 :y y1 :width (- x2 x1) :height (- y2 y1))))))
    ((listp anchor) anchor)
    (t nil)))

(defun choose-from-list (items
                         &key eyebrow title (default-index 0)
                           multi-select selected filter-p callback timeout
                           (focus-kind :chooser)
                           anchor (anchor-gap 8) (anchor-align :left))
  "打开非阻塞的 chooser card，返回状态；CALLBACK 收到 (value cancelled)。

ITEMS 是 CHOOSER-CARD 的条目 plist 列表；:VALUE 是回给调用方的值。单选回调
一个值，多选回调按条目顺序排列的值列表。DEFAULT-INDEX 是默认高亮项（当前项
的视觉标记由条目的 :CURRENT-P 决定）；SELECTED 是多选初始勾选值。FILTER-P
打开输入筛选（键入字符缩小列表）。没有 overlay rack/frame 时返回 NIL，让
调用方回退到 minibuffer/菜单。

ANCHOR 给了 sheet（或 PARENT 坐标里的 (:x :y :width :height) plist）时，
卡片出现在它的下方、按 ANCHOR-ALIGN 对齐（:left / :center / :right），
而不是默认的窗口底部居中。
"
  (let* ((frame (or eikonal.clim:*application-frame* nil))
         (parent (and frame (typep frame 'eikonal)
                      (extended-command-overlay-parent frame))))
    (unless (and frame parent)
      (return-from choose-from-list nil))
    (let* ((items (coerce items 'list))
           (count (length items))
           (port (eikonal.clim:port frame))
           (previous-focus (and port (ignore-errors
                                       (eikonal.clim:port-keyboard-input-focus port))))
           (parent-width (round (eikonal.clim:bounding-rectangle-width parent)))
           (parent-height (round (eikonal.clim:bounding-rectangle-height parent)))
           (gap (overlay-bottom-gap))
           (card-width (max 240 (min +chooser-pane-default-width+
                                      (- parent-width 32))))
           (overhead (+ (* 2 +chooser-card-padding+)
                        +chooser-card-header-height+
                        +chooser-card-footer-height+))
           (anchor-rect (chooser-anchor-rect anchor parent))
           (anchor-top (and anchor-rect
                            (+ (getf anchor-rect :y)
                               (getf anchor-rect :height)
                               anchor-gap)))
           (anchor-available (and anchor-top
                                  (- parent-height anchor-top gap
                                     (* 2 +chooser-pane-edge+))))
           (use-anchor-p (and anchor-rect anchor-top
                              (>= anchor-available
                                  (+ overhead +chooser-card-row-height+))))
           (max-card-height
             (max (+ overhead +chooser-card-row-height+)
                  (if use-anchor-p
                      anchor-available
                      (- parent-height gap +chooser-pane-top-margin+
                         (* 2 +chooser-pane-edge+)))))
           (total-items-height (chooser-items-height items))
           (max-content-height (max +chooser-card-row-height+
                                    (- max-card-height overhead)))
           (viewport-height (if (zerop count)
                                +chooser-card-row-height+
                                (min total-items-height max-content-height)))
           (card-height (+ overhead
                           (if (zerop count)
                               +chooser-card-row-height+
                               viewport-height)))
           (pane-width (+ card-width (* 2 +chooser-pane-edge+)))
           (pane-height (+ card-height (* 2 +chooser-pane-edge+)))
           (rows (coerce
                  (loop for item in items
                        for index from 0
                        collect (eikonal.focus:make-list-row
                                 :label (chooser-item-label item)
                                 :kind (chooser-item-kind item)
                                 :id index
                                 :source-index index))
                  'vector))
           (navigable (eikonal.focus:make-list-navigable :rows rows :wrap-p t))
           (position (when (plusp count)
                       (max 0 (min (or default-index 0) (1- count)))))
           (cursor (make-instance 'eikonal.focus:list-cursor
                                  :location (eikonal.focus:make-location
                                             :navigable navigable
                                             :position position
                                             :revision 0)))
           (row-height (lambda (list-row)
                         (chooser-item-row-height
                          (nth (or (eikonal.focus:list-row-source-index list-row) 0)
                               items))))
           (picker (eikonal.focus:make-picker-model
                    :source navigable
                    :cursor cursor
                    :row-height row-height
                    :viewport-height viewport-height
                    :width card-width))
           (marks (loop for item in items
                        for index from 0
                        when (or (chooser-item-chosen-p item)
                                 (and selected
                                      (member (chooser-item-value item)
                                              selected :test #'equal)))
                          collect index))
           (state (%make-chooser-pane-state
                   :frame frame
                   :items items
                   :cursor cursor
                   :picker picker
                   :callback callback
                   :eyebrow eyebrow
                   :title title
                   :multi-select multi-select
                   :filter-p filter-p
                   :viewport-height viewport-height
                   :card-rect nil
                   :timeout timeout))
           (pane (eikonal.clim:make-pane 'chooser-pane
                                         :state state
                                         :display-function 'chooser-pane-display
                                         :width pane-width :height pane-height)))
      (setf (chooser-pane-state-pane state) pane
            (chooser-pane-state-marks state) marks
            (chooser-pane-state-card-rect state)
            (eikonal.clim:make-bounding-rectangle
             +chooser-pane-edge+ +chooser-pane-edge+
             (+ +chooser-pane-edge+ card-width)
             (+ +chooser-pane-edge+ card-height)))
      (with-noted-errors ()
        (setf (eikonal.clim:pane-background pane)
              (chooser-card-ink :default :background eikonal.clim:+white+)))
      (with-noted-errors ()
        (setf (eikonal.clim:pane-foreground pane)
              (chooser-card-ink :default :foreground eikonal.clim:+black+)))
      (eikonal.clim:sheet-adopt-child parent pane)
      (let* ((x (cond
                  ((and use-anchor-p anchor-rect)
                   (ecase anchor-align
                     (:left (getf anchor-rect :x))
                     (:center (- (+ (getf anchor-rect :x)
                                    (/ (getf anchor-rect :width) 2))
                                 (/ pane-width 2)))
                     (:right (- (+ (getf anchor-rect :x)
                                   (getf anchor-rect :width))
                                pane-width))))
                  (t (- parent-width pane-width))))
             (y (if use-anchor-p anchor-top
                    (- parent-height pane-height gap)))
             (x (max 0 (min (round x) (max 0 (- parent-width pane-width)))))
             (y (max 0 (min (round y) (max 0 (- parent-height pane-height))))))
        (eikonal.clim:resize-sheet pane pane-width pane-height)
        (eikonal.clim:move-sheet pane x y))
      (eikonal.clim:raise-sheet pane)
      (open-overlay frame :chooser :pane pane :modal t)
      ;; 进 overlay 后（此时 sheet medium 已建好）再确认一次主题色，避免
      ;; 新建 pane 在 graft 时被默认白底盖回（GM2.2 暗色卡外白圈）。
      (with-noted-errors ()
        (setf (eikonal.clim:pane-background pane)
              (chooser-card-ink :default :background eikonal.clim:+white+)))
      (with-noted-errors ()
        (setf (eikonal.clim:pane-foreground pane)
              (chooser-card-ink :default :foreground eikonal.clim:+black+)))
      (chooser-pane-focus-open state :restore-target previous-focus)
      (chooser-pane-refresh state)
      (when timeout
        (eikonal.clim:schedule-function-event
         (eikonal.clim:frame-top-level-sheet frame)
         (lambda () (chooser-pane-finish state :cancel t))
         timeout))
      state)))

;;; ---------------------------------------------------------------------------
;;; 同步适配：给只能在调用线程里同步等待结果的入口（debugger restart 选择）
;;; ---------------------------------------------------------------------------

(defun choose-from-list-sync (frame items &key eyebrow title (default-index 0)
                                             multi-select selected filter-p)
  "在 FRAME 线程打开选择卡并在当前（非 frame）线程等结果。

返回 (values value cancelled available-p)。AVAILABLE-P 为 NIL 表示没有 overlay
宿主/没有 frame，调用方应回退到旧的 choose-one/minibuffer 路径。frame 线程自己
不能调用这个函数（会等自己）。
"
  (when (or (not (typep frame 'eikonal))
            (null (and (fboundp 'eikonal.clim:frame-process)
                       (eikonal.clim:frame-process frame)))
            (eq (eikonal.clim:frame-process frame)
                (eikonal.clim.sys:current-process)))
    (return-from choose-from-list-sync (values nil nil nil)))
  (let* ((mutex (sb-thread:make-mutex :name "eikonal choose sync"))
         (queue (sb-thread:make-waitqueue :name "eikonal choose sync"))
         (done nil)
         (value nil)
         (cancelled nil)
         (available nil)
         (failure nil))
    (labels ((complete (result was-cancelled)
               (sb-thread:with-mutex (mutex)
                 (setf value result
                       cancelled was-cancelled
                       done t)
                 (sb-thread:condition-notify queue))))
      (handler-case
          (eikonal.editor.platform:editor-call-on-frame
           frame
           (lambda ()
             (let ((eikonal.clim:*application-frame* frame)
                   (state nil))
               (handler-case
                   (setf state
                         (choose-from-list
                          items
                          :eyebrow eyebrow
                          :title title
                          :default-index default-index
                          :multi-select multi-select
                          :selected selected
                          :filter-p filter-p
                          :callback #'complete))
                 (error (condition)
                   (sb-thread:with-mutex (mutex)
                     (setf failure condition done t)
                     (sb-thread:condition-notify queue))))
               (setf available (not (null state)))
               (unless state
                 (sb-thread:with-mutex (mutex)
                   (setf done t)
                   (sb-thread:condition-notify queue)))
               nil))
           :seconds 60)
        (error (condition)
          (sb-thread:with-mutex (mutex)
            (setf failure condition done t)
            (sb-thread:condition-notify queue))))
      (sb-thread:with-mutex (mutex)
        (loop until done
              do (sb-thread:condition-wait queue mutex)))
      (cond
        (failure (error failure))
        ((not available) (values nil nil nil))
        (t (values value cancelled t))))))
