;;; 鼠标/指针事件：按下、拖动、滚轮、右键。
;;; 命中与命令见 DOCUMENT-SURFACE-HIT-TEST.LISP / -COMMANDS.LISP。
(cl:in-package #:eikonal.editor.base)

;;; ---------------------------------------------------------------------------
;;; 指针
;;; ---------------------------------------------------------------------------

(defmethod eikonal.clim:handle-event
    ((pane document-surface-pane)
     (event eikonal.clim.extensions:pointer-scroll-event))
  (let ((button (eikonal.clim:pointer-event-button event))
        (delta (cond
                 ((= button eikonal.clim:+pointer-wheel-up+) 45)
                 ((= button eikonal.clim:+pointer-wheel-down+) -45)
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
