;;; 滚动上限、定位与跟随光标。
;;; 光标见 DOCUMENT-SURFACE-CARET.LISP。
(cl:in-package #:eikonal.editor.base)

;;; ---------------------------------------------------------------------------
;;; 滚动
;;; ---------------------------------------------------------------------------

(defun document-surface-scroll-limit (pane)
  (let* ((layout (document-surface-layout pane))
         (content-height (and layout
                              (document-surface-content-height-for layout)))
         (pane-height (or (ignore-errors
                            (round (eikonal.clim:bounding-rectangle-height
                                    pane)))
                          0)))
    (max 0 (- (or content-height 0) pane-height))))

(defun document-surface-scroll-to (pane position)
  "把内容滚到绝对像素 POSITION，并重画；返回值是夹紧后的滚动量。"
  (let* ((session (document-surface-session pane))
         (state (and session (base:session-view-state session))))
    (when state
      (let ((new (max 0 (min (document-surface-scroll-limit pane) position))))
        (setf (base:view-state-scroll state) new)
        (document-surface-refresh pane)
        ;; 重画会按当时的窗格高度再夹一次；返回真正生效的值，而不是夹之前的猜测。
        (base:view-state-scroll state)))))

(defun document-surface-scroll (pane delta)
  (let* ((session (document-surface-session pane))
         (state (and session (base:session-view-state session))))
    (when state
      (document-surface-scroll-to
       pane (+ (base:view-state-scroll state) delta)))))

(defun document-surface-caret-in-viewport-p (pane)
  "光标现在是不是就落在可视区里。"
  (let* ((layout (document-surface-layout pane))
         (caret (document-surface-caret pane))
         (session (document-surface-session pane))
         (state (and session (base:session-view-state session)))
         (pane-height (ignore-errors
                        (round (eikonal.clim:bounding-rectangle-height pane)))))
    (when (and layout caret state pane-height (plusp pane-height))
      (multiple-value-bind (x y ascent)
          (document-surface-caret-pixels
           pane layout
           (eikonal.document:document-position-index caret)
           (eikonal.document:document-position-offset caret)
           (eq (document-surface-caret-affinity pane) :next))
        (declare (ignore x))
        (when y
          (let ((top (+ y +document-surface-inset+
                        (- (base:view-state-scroll state)))))
            (and (>= top 0)
                 (<= (+ top ascent) pane-height))))))))

(defun document-surface-ensure-caret-visible (pane)
  "光标跑出可视区时滚动到它；返回新的滚动量。"
  (let* ((session (document-surface-session pane))
         (state (and session (base:session-view-state session)))
         (layout (document-surface-layout pane)))
    (when (and state layout)
      (let* ((caret (document-surface-caret pane))
             (index (eikonal.document:document-position-index caret))
             (offset (eikonal.document:document-position-offset caret))
             (pane-height (or (ignore-errors
                                (round (eikonal.clim:bounding-rectangle-height
                                        pane)))
                              0))
             (scroll (base:view-state-scroll state))
             (draw-y (- +document-surface-inset+ scroll)))
        (multiple-value-bind (x y ascent descent)
            (document-surface-caret-pixels pane layout index offset
                                          (eq (document-surface-caret-affinity pane)
                                              :next))
          (declare (ignore x))
          (when (and y (plusp pane-height))
            (let* ((whole-lines (document-surface-whole-lines-p pane))
                   (top (+ y draw-y))
                   ;; WHOLE-LINES 会把底边超过裁剪区的行整行跳过；光标行要留下，就得把
                   ;; descent 也算进可见高度，否则最后一行只露 ascent、被当成半行裁掉。
                   (bottom (+ y draw-y (or ascent 0)
                              (if whole-lines (or descent 0) 0))))
              (cond ((< top +document-surface-inset+)
                     (setf (base:view-state-scroll state)
                           (max 0 (- scroll
                                     (- +document-surface-inset+ top)))))
                    ((> bottom (- pane-height +document-surface-inset+))
                     (setf (base:view-state-scroll state)
                           (min (document-surface-scroll-limit pane)
                                (+ scroll
                                   (- bottom
                                      (- pane-height
                                         +document-surface-inset+))))))))))
        (base:view-state-scroll state)))))

