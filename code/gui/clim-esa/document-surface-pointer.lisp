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
    ((pane document-surface-pane)
     (event eikonal.clim:pointer-button-press-event))
  (let ((shift (logtest (eikonal.clim:event-modifier-state event)
                        eikonal.clim.internals::+shift-key+)))
    (document-surface-click pane
                            (eikonal.clim:pointer-event-x event)
                            (eikonal.clim:pointer-event-y event)
                            :shift shift)))
