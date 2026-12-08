;;; 翻页（PageUp/PageDown）与 Home/End：视图和光标一起走。
;;; 光标像素见 DOCUMENT-SURFACE-HIT-TEST.LISP，滚动量见 DOCUMENT-SURFACE-SCROLL.LISP。
(cl:in-package #:eikonal.editor.surface)

;;; ---------------------------------------------------------------------------
;;; 翻页：视图与光标一起走
;;; ---------------------------------------------------------------------------

(defun %document-surface-page-clamp (value low high)
  (max low (min high value)))

(defun document-surface-goto-position (pane position &key (direction :down))
  "把光标放到 POSITION、滚到看得见它，再重画一次；返回 POSITION。

Home / End 用它：**视图和光标一起走**。只滚视图（旧行为）会把光标留在原处，下一次
方向键的 `ENSURE-CARET-VISIBLE` 又把视图拽回光标 —— 翻到顶再按一下「回到底部」就是这么
来的（用户 2026-11-16 报，翻页同一处病）。"
  (let ((session (document-surface-session pane)))
    (when session
      (eikonal.editor.surface:document-surface-set-caret pane position)
      (setf (document-surface-caret-affinity pane) nil)
      (document-surface-ensure-caret-visible pane)
      (document-surface-view-scrolled pane)
      (document-surface-refresh pane)
      (eikonal.editor.surface:document-surface-caret-moved pane direction)
      position)))

(defun %document-surface-page-target (pane layout document caret scroll new-scroll height)
  "翻页后光标该落的文档位置：保持它在**屏幕**上的那一行，夹回视口，再换算成位置。

返回 NIL 表示算不出来（没有版面、块文档里 x/y 落不到任何盒），调用方就只滚视图。"
  (let ((index (doc:document-position-index caret))
        (offset (doc:document-position-offset caret)))
    (multiple-value-bind (x y)
        (document-surface-caret-pixels
         pane layout index offset
         (eq (document-surface-caret-affinity pane) :next))
      (when (and x y)
        (let* ((screen-y (%document-surface-page-clamp
                          (- y scroll)
                          0
                          (max 0 (1- height))))
               (target-y (max 0 (+ screen-y new-scroll))))
          (document-surface-position-at-pixel-position
           document layout x target-y pane))))))

(defun document-surface-page (pane direction)
  "PageUp / PageDown：视图**和光标**一起翻一页；返回新的滚动量。

只滚视图（旧行为）会留下一个不动的光标：下一次方向键的 `ENSURE-CARET-VISIBLE` 立刻
把视图整个拽回光标那儿 —— 用户看到的就是「翻到顶了，再按一下上又回到底部」，反向同理
（2026-11-16 报）。这里先记下光标在**屏幕**上的 y，翻页后把光标放到同一个屏幕位置对应的
文档位置：翻页于是和编辑区一样「一整页地挪光标」，翻到顶时光标也在顶上。

光标本来就在视口外（先翻页、再看光标）时先把它夹回视口边缘；翻不动了（已在顶端 / 底端）
就把光标直接送到文档头 / 尾（Emacs 的 beginning/end-of-buffer）。

返回值与 `DOCUMENT-SURFACE-SCROLL` 一致：夹紧后的滚动量。"
  (let* ((session (document-surface-session pane))
         (state (and session (base:session-view-state session))))
    (when state
      (let* ((layout (document-surface-layout pane))
             (document (base:session-document session))
             (caret (eikonal.editor.surface:document-surface-caret pane))
             (scroll (base:view-state-scroll state))
             (step (document-surface-line-step layout))
             (height (document-surface-view-height pane))
             ;; 一页 = 可视高度减上下各一行：页边界不要正好切在光标行上。
             (page (if (plusp height)
                       (max step (- height (* 2 step)))
                       480))
             (limit (document-surface-scroll-limit pane))
             (new-scroll (max 0 (min limit
                                     (+ scroll (if (eq direction :up)
                                                   (- page)
                                                   page))))))
        (setf (base:view-state-scroll state) new-scroll)
        (cond
          ((or (null caret) (null layout) (null document))
           ;; 没有版面/光标：退化成只滚视图。
           nil)
          ;; 已经在那一端、翻不动：光标送到端点（Emacs 的 beginning/end-of-buffer）。
          ((= new-scroll scroll)
           (eikonal.editor.surface:document-surface-set-caret
            pane (if (eq direction :up)
                     (doc:make-document-position 0 0)
                     (doc:document-end-position document)))
           (setf (document-surface-caret-affinity pane) nil))
          (t
           (let ((target (%document-surface-page-target
                          pane layout document caret scroll new-scroll height)))
             (when target
               (eikonal.editor.surface:document-surface-set-caret pane target)
               (setf (document-surface-caret-affinity pane) nil)))))
        (document-surface-ensure-caret-visible pane)
        (document-surface-view-scrolled pane)
        (document-surface-refresh pane)
        (eikonal.editor.surface:document-surface-caret-moved pane direction)
        (base:view-state-scroll state)))))
