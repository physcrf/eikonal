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
(defparameter +chooser-max-depth+ 16
  "钻取层级硬上限；防止预留的懒加载接口接上后循环数据无限增长。")

(defstruct (chooser-level (:constructor %make-chooser-level))
  parent branch-item items session picker marks viewport-height location path depth)

(defstruct (chooser-pane-state (:constructor %make-chooser-pane-state))
  frame pane items session cursor picker done result cancelled callback marks
  focus eyebrow title multi-select filter-p click-confirms viewport-height
  card-rect timeout request-key anchor displayed-p
  levels current
  anchor-rect anchor-align anchor-gap parent-width parent-height gap
  card-width max-card-height overhead use-anchor-p anchor-top
  (pending-motion nil)
  (motion-queued-p nil)
  (motion-lock (eikonal.clim.sys:make-lock "chooser motion")))

(defclass chooser-pane (eikonal.clim:sheet-overlay-mixin
                        eikonal.clim:application-pane)
  ((state :initarg :state :reader chooser-pane-state))
  (:default-initargs
   ;; 选择卡是点选目标，不是正文：默认的 I-beam 会让用户以为点下去是在选字。
   :pointer-cursor :hand)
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

(defun chooser-pane-depth (state)
  "当前层深度；根层为 1。"
  (let ((level (chooser-pane-state-current state)))
    (if level (chooser-level-depth level) 1)))

(defun chooser-pane-path (state)
  "从根到当前层的分支条目列表；根层为 NIL。"
  (let ((level (chooser-pane-state-current state)))
    (and level (chooser-level-path level))))

(defun chooser-pane-filter-input (state)
  (let ((session (chooser-pane-state-session state)))
    (or (and session (prompt-session-input session)) "")))

(defun chooser-pane-input-empty-p (state)
  (zerop (length (chooser-pane-filter-input state))))

(defun chooser-items-hierarchy-p (items)
  "ITEMS 中是否至少有一个分支条目。"
  (loop for item in items
        thereis (chooser-item-branch-p item)))

;;; ---------------------------------------------------------------------------
;;; prompt-session 适配：session 持有输入/过滤结果/marks，picker 只做视觉游标
;;; ---------------------------------------------------------------------------

(defun chooser-pane-sync-session-marks (state)
  "把宿主按条目下标保存的 marks 映射成 session 的稳定 identity marks。"
  (let* ((session (chooser-pane-state-session state))
         (all (and session (prompt-session-all-suggestions session)))
         (keys (loop for index in (chooser-pane-state-marks state)
                     for suggestion = (and all (nth index all))
                     when suggestion
                       collect (suggestion-key suggestion))))
    (when session
      (prompt-session-set-marks session keys)))
  state)

(defun chooser-pane-note-session-selection (state)
  (let ((session (chooser-pane-state-session state))
        (item (chooser-pane-current-item state)))
    (when (and session item)
      (prompt-session-select-suggestion session item)))
  state)

(defun chooser-pane-sync-session-filter (state)
  "按 session 的过滤结果重建 picker 的行；query 由 session 持有，picker 不再自己筛。"
  (let* ((session (chooser-pane-state-session state))
         (picker (chooser-pane-state-picker state)))
    (when (and session picker)
      (let* ((suggestions (prompt-session-suggestions session))
             (rows (coerce
                    (loop for suggestion in suggestions
                          for source-index = (or (suggestion-source-index suggestion) 0)
                          collect (eikonal.focus:make-list-row
                                   :label (chooser-item-label suggestion)
                                   :kind (chooser-item-kind suggestion)
                                   :id source-index
                                   :source-index source-index
                                   :disabled-p (chooser-item-disabled-p suggestion)))
                    'vector))
             (navigable (eikonal.focus:make-list-navigable
                         :rows rows :wrap-p t)))
        (setf (eikonal.focus:picker-model-query picker) "")
        (eikonal.focus:picker-set-source picker navigable)
        (chooser-pane-note-session-selection state)))
    state))

;;; ---------------------------------------------------------------------------
;;; 绘制
;;; ---------------------------------------------------------------------------

(defun chooser-pane-click-confirm-hint (state)
  "点击即确认的选择卡改用对应提示；其他选择卡仍用 DRAW-CHOOSER-CARD 的默认提示。"
  (when (and (chooser-pane-state-click-confirms state)
             (not (chooser-pane-state-multi-select state)))
    "↑/↓ 选择   点击或 Enter 确认   Esc 取消"))

(defun chooser-pane-draw (state pane)
  (let* ((picker (chooser-pane-state-picker state))
         (items (chooser-pane-filtered-items state))
         (filtered-indices (chooser-pane-filtered-source-indices state))
         (position (chooser-pane-current-position state))
         (scroll (and picker (eikonal.focus:picker-model-scroll picker)))
         (marks (loop for source-index in filtered-indices
                      for display-position from 0
                      when (member source-index (chooser-pane-state-marks state))
                        collect display-position))
         (query (let ((session (chooser-pane-state-session state)))
                  (if session
                      (prompt-session-input session)
                      (and picker (eikonal.focus:picker-model-query picker)))))
         (rect (chooser-pane-state-card-rect state))
         (depth (chooser-pane-depth state))
         (breadcrumb (and (> depth 1)
                          (mapcar #'chooser-item-label
                                  (chooser-pane-path state))))
         (branch-p (let ((item (chooser-pane-current-item state)))
                     (and item (chooser-item-branch-p item)))))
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
       :hint (chooser-pane-click-confirm-hint state)
       :empty-message "没有匹配项"
       :breadcrumb breadcrumb
       :branch-p branch-p
       :can-return-p (> depth 1)))))

(defun chooser-pane-display (frame pane)
  (declare (ignore frame))
  ;; 打开路径靠这个标记判断焦点切换时的浮层补画是否已经把卡画出来，
  ;; 避免再整卡重画一次（见 CHOOSE-FROM-LIST 末尾）。
  (setf (chooser-pane-state-displayed-p (chooser-pane-state pane)) t)
  (chooser-pane-draw (chooser-pane-state pane) pane))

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
                                   ; swallow-ok: 选择器 UI 事件/绘制的降级路径；正文不受影响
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
      (with-noted-errors ()
        (close-overlay frame :chooser :redisplay nil))
      (with-noted-errors () (chooser-pane-focus-close state))
      (with-noted-errors ()
        (let ((parent (and pane (eikonal.clim:sheet-parent pane))))
          (when parent
            (eikonal.clim:sheet-disown-child parent pane))))
      (let ((session (chooser-pane-state-session state)))
        (when session
          (prompt-session-cancel-async session)
          (setf (prompt-session-refresh-callback session) nil)))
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
      (with-noted-errors ()
        (close-overlay frame :chooser :redisplay nil))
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
      (eikonal.focus:picker-ensure-cursor-visible picker)
      (chooser-pane-note-session-selection state))))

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
      (eikonal.focus:picker-ensure-cursor-visible picker)
      (chooser-pane-note-session-selection state))))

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
          (chooser-pane-sync-session-marks state)
          t)))))

(defun chooser-pane-relayout (state)
  "按当前层条目重算视口/卡片尺寸并移动当前 overlay pane。"
  (let* ((pane (chooser-pane-state-pane state))
         (items (chooser-pane-state-items state))
         (picker (chooser-pane-state-picker state))
         (breadcrumb-p (> (chooser-pane-depth state) 1))
         (overhead (+ (* 2 +chooser-card-padding+)
                      +chooser-card-header-height+
                      +chooser-card-footer-height+
                      (if breadcrumb-p +chooser-card-breadcrumb-height+ 0)))
         (count (length items))
         (total-items-height (chooser-items-height items))
         (max-card-height (or (chooser-pane-state-max-card-height state) 0))
         (max-content-height (max +chooser-card-row-height+
                                  (- max-card-height overhead)))
         (viewport-height (if (zerop count)
                              +chooser-card-row-height+
                              (min total-items-height max-content-height)))
         (card-width (or (chooser-pane-state-card-width state) 240))
         (card-height (+ overhead
                         (if (zerop count)
                             +chooser-card-row-height+
                             viewport-height)))
         (pane-width (+ card-width (* 2 +chooser-pane-edge+)))
         (pane-height (+ card-height (* 2 +chooser-pane-edge+)))
         (parent-width (or (chooser-pane-state-parent-width state) pane-width))
         (parent-height (or (chooser-pane-state-parent-height state) pane-height))
         (gap (or (chooser-pane-state-gap state) 0))
         (anchor-rect (chooser-pane-state-anchor-rect state))
         (use-anchor-p (chooser-pane-state-use-anchor-p state))
         (anchor-top (chooser-pane-state-anchor-top state))
         (anchor-align (or (chooser-pane-state-anchor-align state) :left))
         (card-rect (eikonal.clim:make-bounding-rectangle
                     +chooser-pane-edge+ +chooser-pane-edge+
                     (+ +chooser-pane-edge+ card-width)
                     (+ +chooser-pane-edge+ card-height))))
    (setf (chooser-pane-state-viewport-height state) viewport-height
          (chooser-pane-state-card-rect state) card-rect)
    (when picker
      (setf (eikonal.focus:picker-model-viewport-height picker) viewport-height
            (eikonal.focus:picker-model-width picker) card-width))
    (when pane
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
             (y (if use-anchor-p
                    anchor-top
                    (- parent-height pane-height gap)))
             (x (max 0 (min (round x) (max 0 (- parent-width pane-width)))))
             (y (max 0 (min (round y) (max 0 (- parent-height pane-height))))))
        (eikonal.clim:resize-sheet pane pane-width pane-height)
        (eikonal.clim:move-sheet pane x y)))
    state))

(defun chooser-pane-push-level (state branch-item)
  "把 BRANCH-ITEM 的子条目作为新一层压栈；父层状态留在原对象里。"
  (let* ((cursor (chooser-pane-state-cursor state))
         (parent (chooser-pane-state-current state))
         (parent-location (eikonal.focus:cursor-location cursor))
         (children (chooser-item-children branch-item))
         (source (make-prompt-source
                  :name (chooser-item-label branch-item)
                  :kind :list
                  :items children
                  :marks-p nil))
         (session (make-prompt-session :sources (list source)))
         (suggestions (prompt-session-suggestions session))
         (items (prompt-session-all-suggestions session))
         (rows (coerce
                (loop for suggestion in suggestions
                      for source-index = (or (suggestion-source-index suggestion) 0)
                      collect (eikonal.focus:make-list-row
                               :label (chooser-item-label suggestion)
                               :kind (chooser-item-kind suggestion)
                               :id source-index
                               :source-index source-index
                               :disabled-p (chooser-item-disabled-p suggestion)))
                'vector))
         (navigable (eikonal.focus:make-list-navigable :rows rows :wrap-p t))
         (picker (eikonal.focus:make-picker-model
                  :source navigable
                  :cursor cursor
                  :row-height (lambda (list-row)
                                (chooser-item-row-height
                                 (nth (or (eikonal.focus:list-row-source-index list-row) 0)
                                      items)))
                  :viewport-height (chooser-pane-state-viewport-height state)
                  :width (chooser-pane-state-card-width state)))
         (depth (1+ (or (chooser-level-depth parent) 1)))
         (level (%make-chooser-level
                 :parent parent
                 :branch-item branch-item
                 :items items
                 :session session
                 :picker picker
                 :marks nil
                 :viewport-height (chooser-pane-state-viewport-height state)
                 :path (append (chooser-level-path parent) (list branch-item))
                 :depth depth)))
    (when parent
      (setf (chooser-level-location parent) parent-location
            (chooser-level-marks parent) (chooser-pane-state-marks state)
            (chooser-level-viewport-height parent)
            (chooser-pane-state-viewport-height state)))
    (setf (eikonal.focus:cursor-location cursor)
          (eikonal.focus:make-location
           :navigable navigable
           :position (when (plusp (length rows)) 0)
           :revision 0))
    (setf (chooser-pane-state-levels state)
          (append (chooser-pane-state-levels state) (list level))
          (chooser-pane-state-current state) level
          (chooser-pane-state-items state) items
          (chooser-pane-state-session state) session
          (chooser-pane-state-picker state) picker
          (chooser-pane-state-marks state) nil)
    (when picker
      (eikonal.focus:picker-ensure-cursor-visible picker))
    (chooser-pane-note-session-selection state)
    (chooser-pane-relayout state)
    (chooser-pane-refresh state)
    t))

(defun chooser-pane-enter-branch (state)
  (let ((item (chooser-pane-current-item state)))
    (cond
      ((or (null item) (chooser-item-disabled-p item)
           (not (chooser-item-branch-p item)))
       nil)
      ((>= (chooser-pane-depth state) +chooser-max-depth+)
       (display-message "层级太深（上限 ~d 层）" +chooser-max-depth+)
       nil)
      (t (chooser-pane-push-level state item)))))

(defun chooser-pane-up-level (state)
  "返回上一层；根层无操作。父层只恢复，不重建。"
  (let* ((level (chooser-pane-state-current state))
         (parent (and level (chooser-level-parent level)))
         (cursor (chooser-pane-state-cursor state)))
    (when parent
      (setf (chooser-level-location level) (eikonal.focus:cursor-location cursor)
            (chooser-level-marks level) (chooser-pane-state-marks state)
            (chooser-level-viewport-height level)
            (chooser-pane-state-viewport-height state))
      (setf (chooser-pane-state-levels state)
            (butlast (chooser-pane-state-levels state))
            (chooser-pane-state-current state) parent
            (chooser-pane-state-items state) (chooser-level-items parent)
            (chooser-pane-state-session state) (chooser-level-session parent)
            (chooser-pane-state-picker state) (chooser-level-picker parent)
            (chooser-pane-state-marks state) (chooser-level-marks parent)
            (chooser-pane-state-viewport-height state)
            (chooser-level-viewport-height parent))
      (setf (eikonal.focus:cursor-location cursor)
            (chooser-level-location parent))
      (when (chooser-pane-state-picker state)
        (eikonal.focus:picker-ensure-cursor-visible
         (chooser-pane-state-picker state)))
      (chooser-pane-note-session-selection state)
      (chooser-pane-relayout state)
      (chooser-pane-refresh state)
      t)))

(defun chooser-pane-choose (state)
  (if (chooser-pane-state-multi-select state)
      (chooser-pane-finish state)
      (let ((item (chooser-pane-current-item state)))
        (when (and item (not (chooser-item-disabled-p item)))
          (if (chooser-item-branch-p item)
              (chooser-pane-enter-branch state)
              (chooser-pane-finish state))))))

(defun chooser-pane-type-ahead (state character)
  (let ((session (chooser-pane-state-session state)))
    (when (and session (characterp character) (graphic-char-p character))
      (prompt-session-set-input
       session
       (concatenate 'string (prompt-session-input session) (string character)))
      (chooser-pane-sync-session-filter state)
      t)))

(defun chooser-pane-type-ahead-backspace (state)
  (let* ((session (chooser-pane-state-session state))
         (input (and session (prompt-session-input session))))
    (when (and input (plusp (length input)))
      (prompt-session-set-input session (subseq input 0 (1- (length input))))
      (chooser-pane-sync-session-filter state)
      t)))

(defun chooser-pane-key-press (state event)
  ; swallow-ok: 选择器 UI 事件/绘制的降级路径；正文不受影响
  (let* ((name (ignore-errors (eikonal.clim:keyboard-event-key-name event)))
         ; swallow-ok: 选择器 UI 事件/绘制的降级路径；正文不受影响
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
           (member name '(:return :enter :newline :kp-enter) :test #'equal)
           (member named '("RIGHT" "KP-RIGHT") :test #'string=)
           (member name '(:right :kp-right) :test #'equal))
       (chooser-pane-choose state))
      ((or (member named '("LEFT" "KP-LEFT") :test #'string=)
           (member name '(:left :kp-left) :test #'equal))
       (when (chooser-pane-input-empty-p state)
         (chooser-pane-up-level state)))
      ((or (member named '("ESCAPE" "ABORT" "CANCEL") :test #'string=)
           (member name '(:escape :abort :cancel) :test #'equal))
       (chooser-pane-finish state :cancel t))
      ((or (member named '("TAB") :test #'string=)
           (eq name :tab))
       (let ((session (chooser-pane-state-session state)))
         (when session
           (let ((action (prompt-session-cycle-action session 1))
                 (actions (prompt-session-actions session)))
             (when action
               (display-message "Actions: ~{~a~^ / ~}（当前 ~a）"
                                (mapcar #'prompt-action-name actions)
                                (prompt-action-name action)))))))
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
               (let ((item (chooser-pane-current-item state)))
                 (when (and item (not (chooser-item-branch-p item)))
                   (chooser-pane-choose state)))))))
      ((or (member named '("BACKSPACE" "DELETE") :test #'string=)
           (member name '(:backspace :delete) :test #'equal))
       (cond
         ((and (chooser-pane-state-filter-p state)
               (not (chooser-pane-input-empty-p state)))
          (chooser-pane-type-ahead-backspace state))
         ((and (chooser-pane-input-empty-p state)
               (> (chooser-pane-depth state) 1))
          (chooser-pane-up-level state))
         (t nil)))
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
                          +chooser-card-header-height+
                          (if (> (chooser-pane-depth state) 1)
                              +chooser-card-breadcrumb-height+
                              0)))))
    (and local-y (>= local-y 0)
         (eikonal.focus:picker-row-at-y picker local-y))))

(defun chooser-pane-hover (state x y)
  "选择卡的当前项随指针移动：身份 / 模式及所有 CHOOSER-PANE 卡片都遵循这一点
（用户 2026-12-25）。

提问选择框不走这里：它悬停不改高亮，必须左键点击才换（见 QUESTIONS-ASK.LISP
的 %QUESTION-OVERLAY-HOVER）。"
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
       (cond
         ;; 点击即确认（用户 2026-12-25）：身份、模式这类从闭集里选一项的卡片
         ;; 点条目就落定，不必再按 Enter。QUESTION 选择框不走这里，仍是先选后确认。
         ((and (chooser-pane-state-click-confirms state)
               (not (chooser-pane-state-multi-select state)))
          (chooser-pane-choose state))
         (t
          (when (chooser-pane-state-multi-select state)
            (chooser-pane-toggle-mark state))
          ;; 默认：鼠标点击只移动当前项；确认走 Enter/右方向。否则点在分支行会
          ;; 直接钻进下一层，点在叶子上会直接提交，用户来不及看清选了什么。
          (chooser-pane-refresh state)))
       t))))

(defun chooser-pane-handle-event (state event)
  (cond
    ((typep event 'eikonal.clim:key-press-event)
     (chooser-pane-key-press state event))
    ((typep event 'eikonal.clim:pointer-button-press-event)
     ; swallow-ok: 选择器 UI 事件/绘制的降级路径；正文不受影响
     (let ((x (ignore-errors (eikonal.clim:pointer-event-x event)))
           ; swallow-ok: 选择器 UI 事件/绘制的降级路径；正文不受影响
           (y (ignore-errors (eikonal.clim:pointer-event-y event))))
       (when (and x y)
         (chooser-pane-click state x y))))
    ((typep event 'eikonal.clim:pointer-motion-event)
     ; swallow-ok: 选择器 UI 事件/绘制的降级路径；正文不受影响
     (let ((x (ignore-errors (eikonal.clim:pointer-event-x event)))
           ; swallow-ok: 选择器 UI 事件/绘制的降级路径；正文不受影响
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
     ; swallow-ok: 选择器 UI 事件/绘制的降级路径；正文不受影响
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

(defun chooser-pane-close-open (parent &key request-key)
  "关掉 PARENT 下已经打开的选择卡。

CHOOSER 每次打开都会新建一个 pane；如果上一张卡还在（例如连点两次身份标签，
或卡片开着时又触发 M-x），OPEN-OVERLAY 只会把逻辑浮层项替换掉，旧 pane 仍留在
页面上并挡住鼠标/键盘。先把现有卡取消并摘掉，保证同一层永远只有一张选择卡。

如果 REQUEST-KEY 和某张现有卡相同（同一条命令连点、或 M-x 重复触发），保留
那张卡并返回它 —— 取消再重开会让卡片闪一下。返回 NIL 表示旧卡已清理。
"
  (let (states)
    (labels ((walk (sheet)
               (when (typep sheet 'chooser-pane)
                 (push (chooser-pane-state sheet) states))
               ; swallow-ok: 选择器 UI 事件/绘制的降级路径；正文不受影响
               (dolist (child (ignore-errors
                                (eikonal.clim:sheet-children sheet)))
                 (walk child))))
      (walk parent))
    (let ((match (and request-key
                      (find-if (lambda (state)
                                 (and state
                                      (not (chooser-pane-state-done state))
                                      (equal (chooser-pane-state-request-key state)
                                             request-key)))
                               states))))
      (dolist (state (nreverse states))
        (when (and state (not (eq state match))
                   (not (chooser-pane-state-done state)))
          (chooser-pane-finish state :cancel t)))
      match)))

(defun choose-from-list (items
                         &key eyebrow title (default-index 0)
                           multi-select selected filter-p click-confirms callback
                           prompt-session timeout
                           (focus-kind :chooser)
                           anchor (anchor-gap 8) (anchor-align :left))
  "打开非阻塞的 chooser card，返回状态；CALLBACK 收到 (value cancelled)。

ITEMS 是 CHOOSER-CARD 的条目 plist 列表；:VALUE 是回给调用方的值。单选回调
一个值，多选回调按条目顺序排列的值列表。DEFAULT-INDEX 是默认高亮项（当前项
的视觉标记由条目的 :CURRENT-P 决定）；SELECTED 是多选初始勾选值。FILTER-P
打开输入筛选（键入字符缩小列表）。没有 overlay rack/frame 时返回 NIL，让
调用方回退到 minibuffer/菜单。

CLICK-CONFIRMS 为真时，点条目就等于确认（仅单选）；身份 / 模式这类直接切换的
选择卡用它。缺省 NIL 保持「点击只移动高亮、Enter 确认」，提问选择框不使用它。

ANCHOR 给了 sheet（或 PARENT 坐标里的 (:x :y :width :height) plist）时，
卡片出现在它的下方、按 ANCHOR-ALIGN 对齐（:left / :center / :right），
而不是默认的窗口底部居中。

内容、标题、默认项、多选/筛选模式与 CLICK-CONFIRMS 都相同的卡已经在打开时，直接返回那张卡，
不关闭重开；连点同一个入口不会闪烁（新调用方的 CALLBACK 不会替换旧回调）。
"
  (let* ((frame (or eikonal.clim:*application-frame* nil))
         (parent (and frame (typep frame 'eikonal)
                      (extended-command-overlay-parent frame))))
    (unless (and frame parent)
      (return-from choose-from-list nil))
    (let ((flat (coerce items 'list)))
      (when (chooser-items-hierarchy-p flat)
        (when multi-select
          (error "多层级选择框目前不支持 :multi-select"))
        (when prompt-session
          (error "多层级选择框目前不支持 :prompt-session"))))
    (let ((existing
            (chooser-pane-close-open
             parent
             :request-key (list (coerce items 'list) eyebrow title default-index
                                (not (null multi-select))
                                (not (null filter-p))
                                (not (null click-confirms))))))
      (when existing
        (return-from choose-from-list existing)))
    (let* ((source-items (coerce items 'list))
           (source (unless prompt-session
                     (make-prompt-source
                      :name (or title eyebrow "List")
                      :kind :list
                      :items source-items
                      :marks-p (not (null multi-select)))))
           (session (or prompt-session
                        (make-prompt-session :sources (list source))))
           (items (prompt-session-all-suggestions session))
           (suggestions (prompt-session-suggestions session))
           (request-key (list source-items eyebrow title default-index
                              (not (null multi-select))
                              (not (null filter-p))
                              (not (null click-confirms))))
           (count (length items))
           (port (eikonal.clim:port frame))
           ; swallow-ok: 选择器 UI 事件/绘制的降级路径；正文不受影响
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
                  (loop for item in suggestions
                        for source-index = (or (suggestion-source-index item) 0)
                        collect (eikonal.focus:make-list-row
                                 :label (chooser-item-label item)
                                 :kind (chooser-item-kind item)
                                 :id source-index
                                 :source-index source-index
                                 :disabled-p (chooser-item-disabled-p item)))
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
                                 (and prompt-session
                                      (member (suggestion-key item)
                                              (prompt-session-marks prompt-session)
                                              :test #'equal))
                                 (and selected
                                      (member (chooser-item-value item)
                                              selected :test #'equal)))
                          collect index))
           (root-level (%make-chooser-level
                        :parent nil
                        :branch-item nil
                        :items items
                        :session session
                        :picker picker
                        :marks marks
                        :viewport-height viewport-height
                        :location (eikonal.focus:cursor-location cursor)
                        :path nil
                        :depth 1))
           (state (%make-chooser-pane-state
                   :frame frame
                   :items items
                   :session session
                   :cursor cursor
                   :picker picker
                   :callback callback
                   :eyebrow eyebrow
                   :title title
                   :multi-select multi-select
                   :filter-p filter-p
                   :click-confirms click-confirms
                   :viewport-height viewport-height
                   :card-rect nil
                   :request-key request-key
                   :anchor (and (typep anchor 'eikonal.clim:sheet) anchor)
                   :timeout timeout
                   :levels (list root-level)
                   :current root-level
                   :anchor-rect anchor-rect
                   :anchor-align anchor-align
                   :anchor-gap anchor-gap
                   :parent-width parent-width
                   :parent-height parent-height
                   :gap gap
                   :card-width card-width
                   :max-card-height max-card-height
                   :overhead overhead
                   :use-anchor-p use-anchor-p
                   :anchor-top anchor-top))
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
      (chooser-pane-sync-session-marks state)
      (chooser-pane-note-session-selection state)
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
      ;; 先登记，不在这里重画：下面设置好背景/前景并装好焦点后再统一重画一次。
      ;; 打开时整卡重画很贵（软件渲染的圆角阴影/行文本），少一遍就少一次卡顿。
      (open-overlay frame :chooser :pane pane :modal t :redisplay nil)
      ;; 进 overlay 后（此时 sheet medium 已建好）再确认一次主题色，避免
      ;; 新建 pane 在 graft 时被默认白底盖回（GM2.2 暗色卡外白圈）。
      (with-noted-errors ()
        (setf (eikonal.clim:pane-background pane)
              (chooser-card-ink :default :background eikonal.clim:+white+)))
      (with-noted-errors ()
        (setf (eikonal.clim:pane-foreground pane)
              (chooser-card-ink :default :foreground eikonal.clim:+black+)))
      ;; 先清掉：接下来 CHOOSER-PANE-FOCUS-OPEN 会重画光标所在窗格，它的
      ;; REDISPLAY-FRAME-PANE :AFTER 钩子会顺带把浮层补画出来。若真画了，最后
      ;; 就不需要再整卡重画；没有光标窗格可画时才自己补一刀。
      (setf (chooser-pane-state-displayed-p state) nil)
      (chooser-pane-focus-open state :restore-target previous-focus)
      (unless (chooser-pane-state-displayed-p state)
        (chooser-pane-refresh state))
      (when timeout
        (eikonal.clim:schedule-function-event
         (eikonal.clim:frame-top-level-sheet frame)
         (lambda () (chooser-pane-finish state :cancel t))
         timeout))
      state)))

(defun choose-from-prompt (session
                           &key eyebrow title (default-index 0) filter-p callback timeout
                             (focus-kind :chooser)
                             anchor (anchor-gap 8) (anchor-align :left))
  "用 chooser card 运行一个 prompt-session。

CALLBACK 收到 `(values cancelled)`，values 永远是列表；source 有默认 action 时先跑
action，不走回调。TITLE/EYEBROW 等参数与 CHOOSE-FROM-LIST 相同。"
  (let* ((frame eikonal.clim:*application-frame*)
         (sheet (and frame (typep frame 'eikonal)
                     (eikonal.clim:frame-top-level-sheet frame)))
         (state nil))
    (when sheet
      (setf (prompt-session-dispatch session)
            (lambda (thunk)
              (eikonal.clim:queue-function-event sheet thunk))))
    (setf state
          (choose-from-list
           (prompt-session-all-suggestions session)
           :prompt-session session
           :eyebrow eyebrow
           :title title
           :default-index default-index
           :filter-p filter-p
           :timeout timeout
           :focus-kind focus-kind
           :anchor anchor
           :anchor-gap anchor-gap
           :anchor-align anchor-align
           :callback
           (lambda (value cancelled)
             (cond
               (cancelled
                (setf (prompt-session-done session) t)
                (when callback (funcall callback nil t)))
               (t
                (let* ((values (list value))
                       (action (or (prompt-session-selected-action session)
                                   (prompt-session-default-action session))))
                  (setf (prompt-session-done session) t)
                  (if action
                      (progn
                        (setf (prompt-session-selected-action session) action)
                        (prompt-session-run-action session action values))
                      (when callback (funcall callback values nil)))))))))
    (when state
      (setf (prompt-session-refresh-callback session)
            (lambda (session source)
              (declare (ignore session source))
              (when (and state (not (chooser-pane-state-done state)))
                (chooser-pane-sync-session-filter state)
                (chooser-pane-refresh state))))
      (chooser-pane-sync-session-filter state)
      (chooser-pane-refresh state))
    state))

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
