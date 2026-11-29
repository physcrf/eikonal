;;; 鼠标/指针事件：按下、拖动、滚轮、右键。
;;; 命中与命令见 DOCUMENT-SURFACE-HIT-TEST.LISP / -COMMANDS.LISP。
(cl:in-package #:eikonal.editor.base)

;;; ---------------------------------------------------------------------------
;;; 指针
;;; ---------------------------------------------------------------------------

(defmethod eikonal.clim:handle-event
    ((pane document-surface-pane)
     (event eikonal.clim.extensions:pointer-scroll-event))
  ;; **LET* 不是 LET**：`delta` 的初值要用 `button`，用 LET 时 `button` 还没绑上 ——
  ;; 滚轮事件一进来就 `The variable BUTTON is unbound`，滚轮整个不工作（用户 2026-11-02 报）。
  (let* ((button (eikonal.clim:pointer-event-button event))
         (delta (cond
                  ;; 滚轮**上**滚 = 看更早的内容 = 滚动量变小；下滚相反。反了的话
                  ;; 手感就是「滚轮反着走」（见 SDL2 后端 SCROLL-BUTTON 的约定）。
                  ((= button eikonal.clim:+pointer-wheel-up+) -45)
                  ((= button eikonal.clim:+pointer-wheel-down+) 45)
                  (t 0))))
    (when (/= delta 0)
      (document-surface-scroll pane delta))
    t))

(defmethod eikonal.clim:handle-event
    ((pane document-surface-pane) (event eikonal.clim:pointer-enter-event))
  "鼠标进窗格：浮层滚动条出现（见 DOCUMENT-SURFACE-SCROLL 的自动隐藏）。"
  (unless (document-surface-pointer-inside-p pane)
    (setf (document-surface-pointer-inside-p pane) t)
    (with-noted-errors () (document-surface-refresh pane)))
  t)

(defmethod eikonal.clim:handle-event
    ((pane document-surface-pane) (event eikonal.clim:pointer-exit-event))
  "鼠标离开窗格：滚动条藏起来（正在拖动时 geometry 仍因 drag 非 NIL 而保留）。"
  (when (document-surface-pointer-inside-p pane)
    (setf (document-surface-pointer-inside-p pane) nil
          (document-surface-scrollbar-hover pane) nil)
    (with-noted-errors () (document-surface-refresh pane)))
  t)

(defparameter +document-surface-drag-threshold+ 2
  "鼠标拖动超过这么多像素才开始拉选区。

普通点击时手会抖 1px；没有阈值就会留下一个看不见的 mark，下一按方向键就意外扩选。
")

(defmethod eikonal.clim:handle-event
    ((pane document-surface-pane)
     (event eikonal.clim:pointer-button-press-event))
  (let* ((button (with-noted-errors () (eikonal.clim:pointer-event-button event)))
         (shift (logtest (eikonal.clim:event-modifier-state event)
                         eikonal.clim.internals::+shift-key+))
         (px (eikonal.clim:pointer-event-x event))
         (py (eikonal.clim:pointer-event-y event)))
    ;; 上一次在窗口外松开时收不到 RELEASE：新按下先把残留的拖动状态清掉，
    ;; 否则下一次移动会被当成拖滚动条（选区反而拉不出来）。
    (setf (document-surface-scrollbar-drag pane) nil)
    ;; 滚动条先接管：点在 thumb 上开始拖，点在轨道上让 thumb 跳过来并继续拖。
    ;; 只有内容有溢出时 PART 才非 NIL，所以正文右沿的普通点选不受影响。
    (let ((part (document-surface-scrollbar-part pane px py)))
      (when part
        (multiple-value-bind (track-x top width track-height thumb-top thumb-height)
            (document-surface-scrollbar-geometry pane)
          (declare (ignore track-x top width track-height))
          (setf (document-surface-scrollbar-drag pane)
                (if (eq part :thumb)
                    (round (- py thumb-top))
                    (round (/ thumb-height 2))))
          (when (eq part :track)
            (document-surface-scrollbar-scroll-to-y
             pane py :grab (round (/ thumb-height 2)))))
        (return-from eikonal.clim:handle-event t)))
    ;; A pending ACCEPT owns the next click.  Consume any button: a wrong-kind
    ;; click while waiting for an object must not move the caret or start a
    ;; selection, and a right-click must not open a translator menu.
    (when (presentation-accept-active-p pane)
      (presentation-accept-click pane
                                 (eikonal.clim:pointer-event-x event)
                                 (eikonal.clim:pointer-event-y event))
      (return-from eikonal.clim:handle-event t))
    (when (or (null button)
              (= button eikonal.clim:+pointer-left-button+))
      (document-surface-click pane
                              (eikonal.clim:pointer-event-x event)
                              (eikonal.clim:pointer-event-y event)
                              :shift shift)
      ;; 按下时记锚点；真正的 mark 等 motion 超过阈值才立，普通点击不留下选区。
      (setf (document-surface-drag-anchor pane)
            (or (document-surface-mark pane)
                (document-surface-caret pane))
            (document-surface-drag-origin-x pane)
            (eikonal.clim:pointer-event-x event)
            (document-surface-drag-origin-y pane)
            (eikonal.clim:pointer-event-y event)))
    t))

(defmethod eikonal.clim:handle-event
    ((pane document-surface-pane)
     (event eikonal.clim:pointer-motion-event))
  "按住左键拖动：从按下时的锚点拉出选区；拖滚动条时改滚动量。"
  (let ((x (eikonal.clim:pointer-event-x event))
        (y (eikonal.clim:pointer-event-y event)))
    (when (document-surface-scrollbar-drag pane)
      (document-surface-scrollbar-scroll-to-y
       pane y :grab (document-surface-scrollbar-drag pane))
      (return-from eikonal.clim:handle-event t))
    ;; 悬停态：只改外观，不动内容；拖选区时不做（否则每次移动都可能多刷一帧）。
    (unless (document-surface-drag-anchor pane)
      (document-surface-update-scrollbar-hover pane x y)))
  (when (document-surface-drag-anchor pane)
    (let ((x (eikonal.clim:pointer-event-x event))
          (y (eikonal.clim:pointer-event-y event))
          (origin-x (document-surface-drag-origin-x pane))
          (origin-y (document-surface-drag-origin-y pane)))
      (when (and origin-x origin-y
                 (or (>= (abs (- x origin-x))
                         +document-surface-drag-threshold+)
                     (>= (abs (- y origin-y))
                         +document-surface-drag-threshold+)))
        (unless (document-surface-mark pane)
          (setf (document-surface-mark pane)
                (document-surface-drag-anchor pane)))
        (document-surface-drag-to pane x y))))
  t)

(defmethod eikonal.clim:handle-event
    ((pane document-surface-pane)
     (event eikonal.clim:pointer-button-release-event))
  (when (document-surface-scrollbar-drag pane)
    (setf (document-surface-scrollbar-drag pane) nil)
    (document-surface-update-scrollbar-hover
     pane (eikonal.clim:pointer-event-x event) (eikonal.clim:pointer-event-y event))
    (return-from eikonal.clim:handle-event t))
  (setf (document-surface-drag-anchor pane) nil
        (document-surface-drag-origin-x pane) nil
        (document-surface-drag-origin-y pane) nil)
  t)
