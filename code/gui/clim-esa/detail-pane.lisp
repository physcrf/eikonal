;;; detail-pane.lisp --- 共享的「上列表、下详情」详情宿主与协议。
;;;
;;; 列表本体仍归各自的页面所有（dired 的 document surface、*Chats* 缓冲区等）；
;;; 这里只提供挂到编辑列底部的卡片宿主和一个很小的 DETAIL-SOURCE 数据协议。
;;; 宿主拥有窗格、卡片壳、内边距、高度策略与挂载/摘掉/刷新生命周期，source
;;; 只负责回答「当前选中项」并把内区内容画出来。
;;;
;;; 高度策略集中在这里：缺省复刻 dired 的 0.40 与上下限（见
;;; DEFAULT-DETAIL-HEIGHT）。选择模式只在稳定 key 变化时重画；:LIVE 源由自己
;;; 沿用节流/直画，宿主不新起定时线程。
(cl:in-package #:eikonal.editor.base)

(defparameter +detail-min-height+ (max 120 (round (* 180 *ui-scale*)))
  "详情宿主最矮多高（0.7 档 126）：至少放得下四行。")

(defparameter +detail-max-height+ (max 300 (round (* 460 *ui-scale*)))
  "详情宿主最高多高（0.7 档 210）：再高就把列表挤没了。")

(defun default-detail-height (column-height)
  "编辑区总高 COLUMN-HEIGHT 时详情宿主占多高（40%，夹在最小/最大之间）。

这是 dired 迁入通用宿主前一直用的比例与上下限；不要因为它看起来像 32% 的注释而
改比例。"
  (max +detail-min-height+
       (min +detail-max-height+
            (round (* (max 0 column-height) 0.40)))))

(defstruct detail-source
  ;; (frame) -> (values item key)；没选中给 NIL。KEY 必须稳定
  ;; （条目路径 / 会话 id / 消息对象）。
  selected
  ;; (pane item inner-x inner-y inner-width inner-height)；卡片壳与内边距由宿主画。
  render
  ;; :selection（选中变化时重画）或 :live（由源定时/直画，宿主只收脏标记）。
  (mode :selection)
  ;; 缺省复刻当前 dired 数值；可覆盖。
  (height-policy #'default-detail-height)
  (empty-text "（未选中）"))

(defun detail-policy-height (policy column-height)
  "按 POLICY（函数或函数名）给出详情高度；坏的策略回落到缺省策略。"
  (let ((function (cond
                    ((functionp policy) policy)
                    ((and policy (fboundp policy)) (symbol-function policy))
                    (t #'default-detail-height))))
    (funcall function column-height)))

(defun detail-pane-height-for (frame column-height)
  "FRAME 当前详情宿主在总高 COLUMN-HEIGHT 下应占的高度。

没有宿主或没有 source（或 source 没有挂上）时给 0，让布局把整块还给列表。"
  (let ((source (frame-detail-source frame)))
    (if (and source (frame-detail-pane frame))
        (detail-policy-height (detail-source-height-policy source) column-height)
        0)))

(defun detail-pane-card-metrics ()
  "详情卡片壳与内边距的共享数字：值 (卡片边距 圆角 内边距)。"
  (let ((pad (max 10 (design-px base:+dired-pad+))))
    (values (max 4 (floor pad 2))
            (max 6 (design-px base:+radius-bubble+))
            pad)))

(defclass detail-pane (eikonal.clim:application-pane)
  ((source :initform nil :accessor detail-pane-source
           :documentation "当前挂在这个宿主里的 DETAIL-SOURCE；没有给 NIL。")
   (last-key :initform nil :accessor detail-pane-last-key
             :documentation "上一次重画时的稳定选择 key；只用于选择模式跳过同选择重画。")
   (rendered-p :initform nil :accessor detail-pane-rendered-p
               :documentation "是否已经至少画过一次；key 为 NIL 时也要能画空态。"))
  (:default-initargs
   :display-function 'display-detail-pane
   :display-time t
   :incremental-redisplay nil
   :end-of-line-action :allow
   :end-of-page-action :allow)
  (:documentation
   "编辑列底部的通用详情宿主：一张圆角卡壳 + 内边距，内区交给 source 绘制。"))

(defun detail-pane-draw-empty (pane text x y width height)
  "在 Pane 的内区画一行空态文字；没有文字/宽度就给空。"
  (when (and text (plusp (length text)) (plusp width) (plusp height))
    (let ((ink (or (with-noted-errors ()
                     (eikonal.theme:face-ink :mode-line-inactive :foreground nil))
                   eikonal.clim:+gray60+))
          (fitted (%chat-call "CHAT-FIT-TEXT" pane text width)))
      (when fitted
        (eikonal.clim:with-drawing-options
            (pane :ink ink :text-style *ui-text-style*)
          (eikonal.clim:draw-text* pane fitted x y :align-y :center))))))

(defun display-detail-pane (frame pane)
  "详情宿主：画共享卡片壳，再把内区交给 source。"
  (let* ((width (or (with-noted-errors ()
                      (round (eikonal.clim:bounding-rectangle-width pane)))
                    800))
         (height (or (with-noted-errors ()
                       (round (eikonal.clim:bounding-rectangle-height pane)))
                     220)))
    (when (and (plusp width) (plusp height))
      (multiple-value-bind (card-margin card-radius pad)
          (detail-pane-card-metrics)
        ;; 卡片壳与 dired-info 迁移前完全同一组参数：圆角、边距、主题 token。
        (let ((card-fill
                (or (with-noted-errors ()
                      (eikonal.theme:face-background-ink :choice-card nil))
                    (eikonal.clim:make-gray-color 0.98)))
              (card-border
                (or (with-noted-errors ()
                      (eikonal.theme:face-ink :choice-card-border :foreground nil))
                    (eikonal.clim:make-gray-color 0.86))))
          (eikonal.clim.extensions:draw-rounded-rectangle*
           pane card-margin card-margin
           (- width card-margin) (- height card-margin)
           :radius card-radius :filled t :ink card-fill)
          (eikonal.clim.extensions:draw-rounded-rectangle*
           pane card-margin card-margin
           (- width card-margin) (- height card-margin)
           :radius card-radius :filled nil :line-thickness 1
           :ink card-border))
        (let* ((source (detail-pane-source pane))
               (inner-x pad)
               (inner-y pad)
               (inner-width (max 0 (- width (* 2 pad))))
               (inner-height (max 0 (- height (* 2 pad)))))
          (multiple-value-bind (item key)
              (if source
                  (with-noted-errors ()
                    (funcall (detail-source-selected source) frame))
                  (values nil nil))
            ;; 记录真正画出来的 key；挂载后的第一次重画不必把同一选择再画一遍。
            (setf (detail-pane-last-key pane) key
                  (detail-pane-rendered-p pane) t)
            (cond
              ((and source (detail-source-render source))
               (with-noted-errors ()
                 (funcall (detail-source-render source)
                          pane item inner-x inner-y inner-width inner-height)))
              (t
               (detail-pane-draw-empty
                pane (if source (detail-source-empty-text source) "（未挂详情源）")
                inner-x (+ inner-y (floor inner-height 2))
                inner-width inner-height))))))
      (finish-output pane))))

(defun detail-pane-relayout (frame)
  "详情宿主挂上/摘掉之后重排一次。顺序必须是 SYNC → LAYOUT → PLACE。"
  ;; 与迁移前的 dired-info-relayout 同一路径：先让布局跑完再摆，最后才刷内容。
  (relayout-frame frame :refresh-panes nil)
  (eikonal.clim:redisplay-frame-panes frame :force-p t))

(defun detail-pane-ensure (frame source &key container)
  "确保 FRAME 的编辑列底部有详情宿主；挂上/换源并返回窗格。

容器缺省是 FRAME 的编辑列。幂等：同一个 source 已挂上时不再新建窗格。"
  (when (and frame source)
    (let ((pane (frame-detail-pane frame))
          (column (or container (frame-editor-column frame))))
      (cond
        ((and pane (eq (detail-pane-source pane) source))
         pane)
        (pane
         ;; 换源：保留同一张窗格，清掉旧选择历史；高度策略由新 source 决定。
         (setf (frame-detail-source frame) source
               (detail-pane-source pane) source
               (detail-pane-last-key pane) nil
               (detail-pane-rendered-p pane) nil)
         (detail-pane-relayout frame)
         pane)
        ((and column source)
         (let ((new-pane
                 (eikonal.clim:make-pane
                  'detail-pane
                  :background (or (with-noted-errors ()
                                    (eikonal.theme:face-background-ink :surface-0 nil))
                                  (with-noted-errors ()
                                    (eikonal.theme:face-background-ink :mode-line nil))
                                  (eikonal.clim:medium-background column))
                  :width 0 :height 0
                  :min-width 0 :max-width 0
                  :min-height 0 :max-height 0)))
           (setf (detail-pane-source new-pane) source)
           (eikonal.clim:sheet-adopt-child column new-pane)
           (setf (frame-detail-pane frame) new-pane
                 (frame-detail-source frame) source)
           (detail-pane-relayout frame)
           new-pane))))))

(defun detail-pane-detach (frame)
  "摘掉 FRAME 的详情宿主并重排；没有就什么都不做。返回真表示摘掉了。"
  (let ((pane (frame-detail-pane frame)))
    (when pane
      (setf (frame-detail-pane frame) nil
            (frame-detail-source frame) nil)
      (let ((parent (eikonal.clim:sheet-parent pane)))
        (when parent
          (with-noted-errors () (eikonal.clim:sheet-disown-child parent pane))))
      (setf (detail-pane-source pane) nil)
      (detail-pane-relayout frame)
      t)))

(defun detail-pane-attached-p (frame)
  "FRAME 现在有没有挂着详情宿主。"
  (and frame (frame-detail-pane frame) t))

(defun detail-pane-refresh (frame &key force)
  "按 source 的当前选择刷新详情；选择模式只在稳定 key 变化时重画。

FORCE 为真时即使 key 相同也重画（列表内容/状态变化后由列表侧显式请求）。返回真
表示真的重画了。"
  (let ((pane (frame-detail-pane frame))
        (source (frame-detail-source frame)))
    (when (and pane source (eikonal.clim:sheet-grafted-p pane))
      (multiple-value-bind (item key)
          (with-noted-errors ()
            (funcall (detail-source-selected source) frame))
        (declare (ignore item))
        (when (or force
                  (not (detail-pane-rendered-p pane))
                  (not (equal key (detail-pane-last-key pane))))
          (setf (detail-pane-last-key pane) key
                (detail-pane-rendered-p pane) t)
          (eikonal.clim:redisplay-frame-pane frame pane :force-p t)
          t)))))
