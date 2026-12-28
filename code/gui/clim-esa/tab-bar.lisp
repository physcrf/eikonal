;;; TB1 标签条：frame 标签表在编辑区顶部的一条投影。
;;;
;;; 这里只负责一条 GUI：宽度/截断、命中、悬停和鼠标动作。标签表、切页、关闭、页面
;;; 状态在 TABS.LISP；标签条不拥有页面，也不进键盘焦点顺序。
(cl:in-package #:eikonal.editor.base)

(defparameter *tab-bar-side-margin* (design-px 6))
(defparameter *tab-bar-gap* (design-px 2))
(defparameter *tab-bar-tab-pad* (design-px 7))
(defparameter *tab-bar-close-width* (design-px 18))
(defparameter *tab-bar-plus-width* (design-px 30))
(defparameter *tab-bar-max-label* (design-px 168))
(defparameter *tab-bar-min-label* (design-px 36))
(defparameter *tab-bar-overflow-width* (design-px 18))
(defparameter *tab-bar-hover-radius* (design-px 6))

(defvar *tab-bar-policy* :always
  "标签条显隐策略：:ALWAYS 默认（编辑区打开即显示，一张标签也显示）；
:AUTO 仅在 >=2 张标签时显示；:NEVER 始终隐藏。
编辑区隐藏、帮助整窗或临时整页仍会临时压过它。")

(defun tab-bar-visible-p (&optional (frame eikonal.clim:*application-frame*))
  "编辑区可见、没有临时整页/帮助整窗，且当前策略允许时显示标签条。"
  (and (typep frame 'eikonal)
       (frame-editor-visible-p frame)
       (not (frame-help-full-window-p frame))
       (not (tab-temporary-page-open-p frame))
       (case *tab-bar-policy*
         (:always t)
         (:never nil)
         (t (>= (length (frame-tabs frame)) 2)))))

(defun tab-bar-height-for-frame (&optional (frame eikonal.clim:*application-frame*))
  "当前应占的标签条高度（像素）；隐藏给 0。"
  (if (tab-bar-visible-p frame)
      (ui-bottom-bar-height)
      0))

;; APPLICATION-PANE 的 stream 组合会把「已经画出来的输出的高度」当成 min-height；
;; 标签条画过一次 32px 的标题后，即使策略/标签数让应当隐藏、或者 sync 把 user-height
;; 改成 0，下一次 CLIM 布局仍会被这个 min-height 顶回 32。标签条的高度归 frame 布局
;; 所有（策略 + 临时整页/帮助整窗），不该由它上一次画了什么决定。
(defmethod eikonal.clim:compose-space ((pane tab-bar-pane) &key width height)
  (declare (ignore width height))
  (let* ((frame (eikonal.clim:pane-frame pane))
         (bar-height (if (typep frame 'eikonal)
                         (tab-bar-height-for-frame frame)
                         0)))
    (eikonal.clim:make-space-requirement
     :width 0 :min-width 0 :max-width eikonal.clim:+fill+
     :height bar-height :min-height bar-height :max-height bar-height)))

(defun tab-bar-projection-signature (frame)
  "标签条画面依赖的最小状态：顺序、标题、修改标记、当前项、显隐。不读正文。"
  (list (tab-bar-visible-p frame)
        (let ((current (frame-current-tab frame)))
          (and current (tab-id current)))
        (loop for tab in (frame-tabs frame)
              collect (list (tab-id tab) (tab-title tab) (tab-modified-p tab)))))

(defun maybe-refresh-tab-bar (&optional (frame eikonal.clim:*application-frame*))
  "文档变了/保存后调用：投影没变就不重画，避免每次键入重画一条标签条。"
  (when (typep frame 'eikonal)
    (let ((pane (frame-tab-bar frame)))
      (when pane
        (let ((signature (tab-bar-projection-signature frame)))
          (unless (equal signature (tab-bar-signature pane))
            (setf (tab-bar-signature pane) signature)
            (refresh-tab-bar frame))))))
  frame)

(defun refresh-tab-bar (&optional (frame eikonal.clim:*application-frame*))
  "标签表变了：显隐跨越阈值才重排，否则只重画标签条自己。"
  (when (typep frame 'eikonal)
    (let ((pane (frame-tab-bar frame)))
      (when pane
        ;; 关闭/删除标签后，悬停记录别继续拽着已经不存在的 EDITOR-TAB。
        (let ((hover (tab-bar-hover-tab pane)))
          (when (and hover
                     (not (member hover (frame-tabs frame) :test #'eq)))
            (setf (tab-bar-hover-tab pane) nil
                  (tab-bar-hover-close-p pane) nil)))
        (let* ((want (tab-bar-height-for-frame frame))
               (have (with-noted-errors ()
                       (and (eikonal.clim:sheet-grafted-p pane)
                            (round (eikonal.clim:bounding-rectangle-height pane)))))
               (ready (member (with-noted-errors ()
                                (eikonal.clim:frame-state frame))
                              '(:enabled :shrunk))))
          (cond
            ((and ready have (not (eql (round want) (round have))))
             (funcall (symbol-function 'relayout-frame) frame
                      :refresh-panes nil :reflow-p t)
             (when (and (plusp want)
                        (eikonal.clim:sheet-grafted-p pane))
               (eikonal.clim:redisplay-frame-pane frame pane :force-p t)))
            ((and ready (eikonal.clim:sheet-grafted-p pane) (plusp want))
             (eikonal.clim:redisplay-frame-pane frame pane :force-p t)))))
      (when pane
        (setf (tab-bar-signature pane) (tab-bar-projection-signature frame))))
    frame))

(defun tab-bar-style (pane)
  (or (with-noted-errors () (eikonal.clim:medium-text-style pane))
      *info-pane-text-style*))

(defun tab-bar-text-width (pane text style)
  (or (with-noted-errors ()
        (ceiling (eikonal.clim:stream-string-width pane text :text-style style)))
      0))

(defun tab-bar-fit-text (pane text pixel-width style)
  "在 PIXEL-WIDTH 内放下 TEXT；放不下截断并加省略号。"
  (let ((pixel-width (floor pixel-width)))
    (cond
      ((null text) "")
      ((<= (tab-bar-text-width pane text style) pixel-width) text)
      ((< pixel-width (tab-bar-text-width pane "…" style)) "")
      (t
       (let* ((ellipsis "…")
              (ellipsis-width (tab-bar-text-width pane ellipsis style))
              (limit (- pixel-width ellipsis-width))
              (low 0)
              (high (length text)))
         ;; 最大前缀使「前缀 + …」不超过 pixel-width。
         (loop while (< low high)
               for mid = (ceiling (+ low high) 2)
               for candidate = (concatenate 'string (subseq text 0 mid) ellipsis)
               do (if (<= (tab-bar-text-width pane candidate style) pixel-width)
                      (setf low mid)
                      (setf high (1- mid))))
         (if (<= (tab-bar-text-width pane (subseq text 0 low) style) limit)
             (concatenate 'string (subseq text 0 low) ellipsis)
             ellipsis))))))

(defun tab-bar-label-for (tab)
  (let ((title (tab-title tab)))
    (if (tab-modified-p tab)
        (concatenate 'string "• " title)
        title)))

(defun tab-bar-inside-p (region x)
  (and region
       (<= (getf region :x1) x (getf region :x2))))

(defun tab-bar-make-item (tab label label-width x current hover)
  (let* ((x1 x)
         (x2 (+ x1 (* 2 *tab-bar-tab-pad*) label-width *tab-bar-close-width*))
         (close-x2 (- x2 *tab-bar-tab-pad*))
         (close-x1 (- close-x2 *tab-bar-close-width*)))
    (list :tab tab :x1 x1 :x2 x2
          :label label :label-x (+ x1 *tab-bar-tab-pad*)
          :label-width label-width
          :close-x1 close-x1 :close-x2 close-x2
          :close-visible (or (eq tab current) (eq tab hover)))))

(defun tab-bar-build-items (tabs labels widths margin gap current hover)
  "从 MARGIN 起依次摆标签，返回 (values items end-x)。"
  (let ((x margin)
        (items '()))
    (loop for tab in tabs
          for label in labels
          for width in widths
          do (push (tab-bar-make-item tab label width x current hover) items)
             (incf x (+ (* 2 *tab-bar-tab-pad*) width *tab-bar-close-width* gap)))
    (values (nreverse items) x)))

(defun tab-bar-layout (pane)
  "算出一条标签条的全部矩形，返回 (:tabs 项 :plus 区域 :left-overflow :right-overflow)。
每一项有 :tab :x1 :x2 :label-x :label-width :close-x1 :close-x2 :close-visible。
宽到放不下时只显示围绕当前标签的一段；左右冒号会打开标签清单。"
  (let* ((frame (eikonal.clim:pane-frame pane))
         (tabs (and (typep frame 'eikonal) (frame-tabs frame)))
         (width (max 0 (or (with-noted-errors ()
                             (round (eikonal.clim:bounding-rectangle-width pane)))
                           0)))
         (height (max 0 (or (with-noted-errors ()
                              (round (eikonal.clim:bounding-rectangle-height pane)))
                            0)))
         (style (tab-bar-style pane))
         (current (and (typep frame 'eikonal) (frame-current-tab frame)))
         (hover (tab-bar-hover-tab pane))
         (margin *tab-bar-side-margin*)
         (gap *tab-bar-gap*)
         (plus-width *tab-bar-plus-width*)
         (plus-x (max 0 (- width margin plus-width)))
         (available (max 0 (- plus-x margin gap)))
         (chrome (+ (* 2 *tab-bar-tab-pad*) *tab-bar-close-width*))
         (plus (list :x1 plus-x :x2 (+ plus-x plus-width)))
         (empty (list :tabs nil :plus plus :height height
                      :left-overflow nil :right-overflow nil)))
    (if (or (null tabs) (zerop width) (zerop height) (<= available 0))
        empty
        (let* ((n (length tabs))
               (labels (mapcar #'tab-bar-label-for tabs))
               (preferred-label-widths
                 (mapcar (lambda (label)
                           (min *tab-bar-max-label*
                                (max *tab-bar-min-label*
                                     (tab-bar-text-width pane label style))))
                         labels))
               (preferred-total
                 (+ (* n chrome) (reduce #'+ preferred-label-widths)))
               (min-total (+ (* n chrome) (* n *tab-bar-min-label*))))
          (cond
            ;; 全部按自然宽度放下。
            ((<= (+ preferred-total (* n gap)) available)
             (multiple-value-bind (items end-x)
                 (tab-bar-build-items tabs labels preferred-label-widths
                                      margin gap current hover)
               (declare (ignore end-x))
               (list :height height :plus plus
                     :left-overflow nil :right-overflow nil
                     :tabs items)))
            ;; 缩到可接受的标签宽，全部显示。
            ((<= (+ min-total (* n gap)) available)
             (let* ((per-label (max *tab-bar-min-label*
                                    (floor (- available (* n chrome) (* n gap)) n)))
                    (widths (mapcar (lambda (pref) (min pref per-label))
                                    preferred-label-widths)))
               (multiple-value-bind (items end-x)
                   (tab-bar-build-items tabs labels widths margin gap current hover)
                 (declare (ignore end-x))
                 (list :height height :plus plus
                       :left-overflow nil :right-overflow nil
                       :tabs items))))
            ;; 小窗：只显示围绕当前标签的一段，左右省略号开清单。
            (t
             (let* ((indicator-width (+ *tab-bar-overflow-width* gap))
                    (min-tab-width (+ chrome *tab-bar-min-label*))
                    (capacity (max 1 (floor (- available (* 2 indicator-width))
                                            (+ min-tab-width gap))))
                    (count (min n capacity))
                    (current-index (or (position current tabs :test #'eq) 0))
                    (start (max 0 (min (- n count)
                                       (- current-index (floor count 2)))))
                    (visible (subseq tabs start (+ start count)))
                    (visible-labels (subseq labels start (+ start count)))
                    (left-overflow (and (> start 0)
                                        (list :x1 margin
                                              :x2 (+ margin *tab-bar-overflow-width*))))
                    (right-overflow-p (< (+ start count) n))
                    (x (if left-overflow
                           (+ margin *tab-bar-overflow-width* gap)
                           margin))
                    (width (max 1 *tab-bar-min-label*)))
               (multiple-value-bind (items end-x)
                   (tab-bar-build-items visible visible-labels
                                        (make-list count :initial-element width)
                                        x gap current hover)
                 (let ((right-overflow
                         (and right-overflow-p
                              (list :x1 end-x
                                    :x2 (+ end-x *tab-bar-overflow-width*)))))
                   (list :height height :plus plus
                         :left-overflow left-overflow
                         :right-overflow right-overflow
                         :tabs items))))))))))

(defun tab-bar-hit (pane x)
  "X 坐标下的动作：:NEW / :LIST / (:CLOSE TAB) / (:SELECT TAB) / NIL。"
  (let* ((layout (tab-bar-layout pane))
         (plus (getf layout :plus)))
    (cond
      ((tab-bar-inside-p plus x) :new)
      ((tab-bar-inside-p (getf layout :left-overflow) x) :list)
      ((tab-bar-inside-p (getf layout :right-overflow) x) :list)
      (t
       (loop for item in (getf layout :tabs)
             when (tab-bar-inside-p
                   (list :x1 (getf item :x1) :x2 (getf item :x2)) x)
               do (return (if (and (getf item :close-visible)
                                   (<= (getf item :close-x1) x (getf item :close-x2)))
                              (list :close (getf item :tab))
                              (list :select (getf item :tab)))))))))

(defun tab-bar-snap-to-action (pane x)
  "鼠标悬停时用：返回所在标签（或 NIL）。"
  (let ((hit (tab-bar-hit pane x)))
    (cond
      ((and (consp hit) (member (first hit) '(:select :close)))
       (second hit))
      (t nil))))

(defun tab-bar-action-is-close-p (hit)
  (and (consp hit) (eq (first hit) :close)))

(defun tab-bar-hover-update (pane x)
  "更新悬停标签/关闭区；只在变化时重画标签条自己。"
  (let* ((hit (tab-bar-hit pane x))
         (tab (tab-bar-snap-to-action pane x))
         (close-p (tab-bar-action-is-close-p hit)))
    (when (or (not (eq tab (tab-bar-hover-tab pane)))
              (not (eq close-p (tab-bar-hover-close-p pane))))
      (setf (tab-bar-hover-tab pane) tab
            (tab-bar-hover-close-p pane) close-p)
      (when (eikonal.clim:sheet-grafted-p pane)
        (eikonal.clim:redisplay-frame-pane
         (eikonal.clim:pane-frame pane) pane :force-p t)))
    t))

(defun tab-bar-focus-editor (frame)
  (when (and (typep frame 'eikonal)
             (fboundp 'eikonal.editor.surface:focus-frame-on))
    (eikonal.editor.surface:focus-frame-on frame :editor)
    (funcall (symbol-function 'apply-focus-target-port-focus) frame))
  frame)

(defun tab-bar-click (pane event button)
  (let* ((frame (eikonal.clim:pane-frame pane))
         (x (eikonal.clim:pointer-event-x event))
         (hit (tab-bar-hit pane x)))
    (cond
      ((or (= button eikonal.clim:+pointer-left-button+)
           (= button eikonal.clim:+pointer-middle-button+))
       (let ((middle-p (= button eikonal.clim:+pointer-middle-button+)))
         (cond
           ((eq hit :list)
            (when (fboundp 'buffer-list-show)
              (funcall (symbol-function 'buffer-list-show) frame))
            t)
           ((eq hit :new)
            (unless middle-p
              (new-tab-in-frame frame)
              (tab-bar-focus-editor frame))
            t)
           ((consp hit)
            (let ((tab (second hit)))
              (if (or (eq (first hit) :close) middle-p)
                  (progn
                    (close-tab-entry tab frame :confirm t)
                    t)
                  (progn
                    (unless (eq tab (frame-current-tab frame))
                      (show-tab tab frame :ensure-editor-visible t))
                    (tab-bar-focus-editor frame)
                    t))))
           (t t))))
      (t nil))))

(defmethod eikonal.clim:handle-event ((pane tab-bar-pane)
                                      (event eikonal.clim:pointer-button-press-event))
  (let ((button (with-noted-errors () (eikonal.clim:pointer-event-button event))))
    (if (or (null button)
            (member button (list eikonal.clim:+pointer-left-button+
                                 eikonal.clim:+pointer-middle-button+)))
        (tab-bar-click pane event (or button eikonal.clim:+pointer-left-button+))
        nil)))

(defmethod eikonal.clim:handle-event ((pane tab-bar-pane)
                                      (event eikonal.clim:pointer-motion-event))
  (let ((x (eikonal.clim:pointer-event-x event)))
    (tab-bar-hover-update pane x)))

(defmethod eikonal.clim:handle-event ((pane tab-bar-pane)
                                      (event eikonal.clim:pointer-enter-event))
  (let ((x (eikonal.clim:pointer-event-x event)))
    (tab-bar-hover-update pane x)))

(defmethod eikonal.clim:handle-event ((pane tab-bar-pane)
                                      (event eikonal.clim:pointer-exit-event))
  (when (or (tab-bar-hover-tab pane) (tab-bar-hover-close-p pane))
    (setf (tab-bar-hover-tab pane) nil
          (tab-bar-hover-close-p pane) nil)
    (when (eikonal.clim:sheet-grafted-p pane)
      (eikonal.clim:redisplay-frame-pane
       (eikonal.clim:pane-frame pane) pane :force-p t)))
  t)

;;; ---------------------------------------------------------------------------
;;; 绘制
;;; ---------------------------------------------------------------------------

(defun tab-bar-ink (face fallback)
  (or (with-noted-errors () (eikonal.theme:face-ink face :foreground nil))
      fallback))

(defun tab-bar-background (face fallback)
  (or (with-noted-errors () (eikonal.theme:face-background-ink face nil))
      fallback))

(defun display-tab-bar (frame pane)
  (let* ((layout (tab-bar-layout pane))
         (width (or (with-noted-errors ()
                      (round (eikonal.clim:bounding-rectangle-width pane)))
                    0))
         (height (or (with-noted-errors ()
                       (round (eikonal.clim:bounding-rectangle-height pane)))
                     0))
         (style (tab-bar-style pane)))
    (when (and width height (plusp width) (plusp height)
               (plusp (tab-bar-height-for-frame frame)))
      (eikonal.clim:draw-rectangle*
       pane 0 0 width height :filled t
       :ink (tab-bar-background :mode-line eikonal.clim:+gray85+))
      (dolist (item (getf layout :tabs))
        (let* ((active (eq (getf item :tab) (frame-current-tab frame)))
               (hover (eq (getf item :tab) (tab-bar-hover-tab pane))))
          ;; 活动标签用主题的 surface-1 抬起来；悬停到别的标签只见底色，不抢当前。
          (when (or active hover)
            (eikonal.clim.extensions:draw-rounded-rectangle*
             pane (getf item :x1) 2 (getf item :x2) (- height 2)
             :radius *tab-bar-hover-radius*
             :filled t
             :ink (tab-bar-background (if active :choice-card :mode-line-inactive)
                                      eikonal.clim:+gray90+)))
          (let ((label (tab-bar-fit-text
                        pane (getf item :label) (getf item :label-width) style)))
            (when (plusp (length label))
              (eikonal.clim:draw-text*
               pane label (getf item :label-x) (floor height 2)
               :align-y :center
               :ink (tab-bar-ink (if active :mode-line :mode-line-inactive)
                                 eikonal.clim:+gray20+))))
          (when (getf item :close-visible)
            (eikonal.clim:draw-text*
             pane "×"
             (floor (+ (getf item :close-x1) (getf item :close-x2)) 2)
             (floor height 2)
             :align-y :center :align-x :center
             :ink (tab-bar-ink :mode-line-inactive eikonal.clim:+gray40+)))))
      (when (getf layout :left-overflow)
        (eikonal.clim:draw-text* pane "…"
                                  (floor (+ (getf (getf layout :left-overflow) :x1)
                                            (getf (getf layout :left-overflow) :x2))
                                                  2)
                                   (floor height 2)
                                   :align-x :center :align-y :center
                                   :ink (tab-bar-ink :mode-line-inactive eikonal.clim:+gray40+)))
      (when (getf layout :right-overflow)
        (eikonal.clim:draw-text* pane "…"
                                  (floor (+ (getf (getf layout :right-overflow) :x1)
                                            (getf (getf layout :right-overflow) :x2))
                                                  2)
                                   (floor height 2)
                                   :align-x :center :align-y :center
                                   :ink (tab-bar-ink :mode-line-inactive eikonal.clim:+gray40+)))
      (let ((plus (getf layout :plus)))
        (eikonal.clim:draw-text* pane "+" (floor (+ (getf plus :x1) (getf plus :x2)) 2)
                                   (floor height 2)
                                   :align-x :center :align-y :center
                                   :ink (tab-bar-ink :mode-line-inactive eikonal.clim:+gray40+))))))

(defun tab-bar-after-command (command frame)
  "每条命令后的投影检查：保存清除 dirty 标记、改名等不在文档监听者里的事件也收进来。"
  (declare (ignore command))
  (when (typep frame 'eikonal)
    (maybe-refresh-tab-bar frame)))

(base:add-hook 'base:after-command-hook #'tab-bar-after-command)

(define-user-command (cycle-tab-bar-visibility
                      :name "Cycle tab bar visibility"
                      :command-table global-table
                      :safety :read :approval :never
                      :agent-callable :no)
    ()
  "M-x：:always（默认）→ :auto（>=2 张）→ :never 循环标签条显隐策略。"
  (setf *tab-bar-policy*
        (case *tab-bar-policy*
          (:always :auto)
          (:auto :never)
          (t :always)))
  (refresh-tab-bar eikonal.clim:*application-frame*)
  (display-message "标签条：~a"
                   (case *tab-bar-policy*
                     (:auto "自动（≥2 张标签）")
                     (:always "始终显示")
                     (:never "始终隐藏"))))
