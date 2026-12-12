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
  "鼠标离开窗格：滚动条藏起来，hover 对象收到 LEAVE。"
  (document-surface-leave-inline-hover pane)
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

(defun document-surface-note-press (pane event)
  "把一次左键按下变成光标/选区/对象动作，并记下拖动锚点。

窗格的 HANDLE-EVENT 和 presentation translator 都走这里：translator 命中时
STREAM-INPUT-WAIT 不再把同一次点击交给 HANDLE-EVENT，所以锚点必须在这里记，
否则从块里开始拖动会没有选区。"
  (let* ((button (with-noted-errors () (eikonal.clim:pointer-event-button event)))
         (shift (logtest (eikonal.clim:event-modifier-state event)
                         eikonal.clim:+shift-key+)))
    (when (or (null button)
              (= button eikonal.clim:+pointer-left-button+))
      (let* ((x (eikonal.clim:pointer-event-x event))
             (y (eikonal.clim:pointer-event-y event))
             (target (eikonal.clim:interaction-target-at pane x y))
             (result (and target
                          (eikonal.clim:dispatch-interaction-target
                           pane target
                           (list :left-press :x x :y y :shift shift)))))
        ;; CG6.4：文本/表格命中走 interaction-target；presentation 命中的
        ;; :PRESENTATION（或没有 target）回落到原来的点击路径。
        (unless (eq result :handled)
          (document-surface-click pane x y :shift shift)))
      ;; 按下时记锚点；真正的 mark 等 motion 超过阈值才立，普通点击不留下选区。
      ;; 行内对象捕获了指针（sketch 演示）就不记锚点：拖动归对象，不拉选区。
      (unless (document-surface-object-capture-p pane)
        (setf (document-surface-drag-anchor pane)
              (or (document-surface-mark pane)
                  (eikonal.editor.surface:document-surface-caret pane))
              (document-surface-drag-origin-x pane)
              (eikonal.clim:pointer-event-x event)
              (document-surface-drag-origin-y pane)
              (eikonal.clim:pointer-event-y event))))
    t))

(defmethod eikonal.clim:handle-event
    ((pane document-surface-pane)
     (event eikonal.clim:pointer-button-press-event))
  (document-surface-note-press pane event))

(defmethod eikonal.clim:handle-event
    ((pane document-surface-pane)
     (event eikonal.clim:pointer-motion-event))
  "按住左键拖动：行内对象捕获优先；否则从按下时的锚点拉出选区。"
  (let ((x (eikonal.clim:pointer-event-x event))
        (y (eikonal.clim:pointer-event-y event)))
    ;; 捕获中的拖动一直送到对象（可以拖出对象盒）；hover 只在没捕获时发。
    (unless (document-surface-inline-mouse-move pane x y)
      (document-surface-inline-hover pane x y)))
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
  (if (document-surface-object-capture-p pane)
      (document-surface-finish-inline-mouse pane
                                            (eikonal.clim:pointer-event-x event)
                                            (eikonal.clim:pointer-event-y event))
      (progn
        (setf (document-surface-drag-anchor pane) nil
              (document-surface-drag-origin-x pane) nil
              (document-surface-drag-origin-y pane) nil)
        t)))
