;;; 鼠标/指针事件：按下、拖动、滚轮、右键。
;;; 命中与命令见 DOCUMENT-SURFACE-HIT-TEST.LISP / -COMMANDS.LISP。
(cl:in-package #:eikonal.editor.surface)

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
    (when (fboundp 'document-surface-sync-scrollbar-gadget)
      (document-surface-sync-scrollbar-gadget pane))
    (document-surface-refresh pane))
  t)

(defmethod eikonal.clim:handle-event
    ((pane document-surface-pane) (event eikonal.clim:pointer-exit-event))
  "鼠标离开窗格：滚动条藏起来。"
  (when (document-surface-pointer-inside-p pane)
    (setf (document-surface-pointer-inside-p pane) nil)
    (when (fboundp 'document-surface-sync-scrollbar-gadget)
      (document-surface-sync-scrollbar-gadget pane))
    (document-surface-refresh pane))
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
                         eikonal.clim:+shift-key+))
         (px (eikonal.clim:pointer-event-x event))
         (py (eikonal.clim:pointer-event-y event)))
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
                (eikonal.editor.surface:document-surface-caret pane))
            (document-surface-drag-origin-x pane)
            (eikonal.clim:pointer-event-x event)
            (document-surface-drag-origin-y pane)
            (eikonal.clim:pointer-event-y event)))
    t))

(defmethod eikonal.clim:handle-event
    ((pane document-surface-pane)
     (event eikonal.clim:pointer-motion-event))
  "按住左键拖动：从按下时的锚点拉出选区。"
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
  (setf (document-surface-drag-anchor pane) nil
        (document-surface-drag-origin-x pane) nil
        (document-surface-drag-origin-y pane) nil)
  t)
