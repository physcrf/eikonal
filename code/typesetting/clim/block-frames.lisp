;;; 块的外框/底色（UD1 Stage 3.2）：代码卡、表格框、引用条。
;;;
;;; 这里只画**框**，正文仍由 `PAINT-BOX` 递归画子盒（`PAINT-BLOCK-FRAME` 的约定：
;;; 画在子盒下面）。颜色走 theme face，与聊天同一套名字：
;;;
;;;   :code     → `chat-code` 背景 + `chat-code-border` 边框
;;;   :table    → `chat-table-border` 外框、表头行 `chat-table-header`、左侧强调条
;;;   :quote    → 左侧强调条 `chat-table-accent`
;;;
;;; 聊天目前仍用自己的绘制（Stage 3.3 再迁过来）；这份先给编辑器/预览的块盒用，
;;; 所以「聊天视觉不变」不需要动 chat-presentation。
(cl:in-package #:eikonal.typesetting.clim)

;;; 块的 presentation 记录不在这一层：`PAINT-BOX` 的 block-box 方法按块的
;;; LEVEL/CELL 记录节点 handle（见 PRESENTATION.LISP），与框是否绘制无关。
;;; 这里只负责画框。

(defun block-frame-ink (face attribute fallback)
  "取 FACE 的 ATTRIBUTE 颜色；没有主题/face 时用 FALLBACK。"
  (or (with-noted-errors () (theme:face-ink face attribute nil)) fallback))

(defun %block-frame-fill-rounded (stream x1 y1 x2 y2 radius ink)
  (if (and (plusp radius) (>= (- x2 x1) (* 2 radius)) (>= (- y2 y1) (* 2 radius)))
      (eikonal.clim.extensions:draw-rounded-rectangle*
       stream x1 y1 x2 y2 :radius radius :filled t :ink ink)
      (eikonal.clim:draw-rectangle* stream x1 y1 x2 y2 :filled t :ink ink)))

(defun %block-frame-stroke-rounded (stream x1 y1 x2 y2 radius ink)
  (if (and (plusp radius) (>= (- x2 x1) (* 2 radius)) (>= (- y2 y1) (* 2 radius)))
      (eikonal.clim.extensions:draw-rounded-rectangle*
       stream x1 y1 x2 y2 :radius radius :filled nil
       :line-thickness 1 :ink ink)
      (eikonal.clim:draw-rectangle* stream x1 y1 x2 y2 :filled nil
                                    :line-thickness 1 :ink ink)))

(defun %table-row-header-p (box)
  "表头行：路径 `#(表 行)` 的行下标是 0。"
  (let ((path (eikonal.typesetting:block-box-path box)))
    (and (>= (length path) 2)
         (zerop (aref path (1- (length path)))))))

(defmethod eikonal.typesetting:paint-block-frame
    ((painter typeset-painter) (box eikonal.typesetting:block-box))
  (let* ((stream (typeset-painter-stream painter))
         (x (typeset-painter-x painter))
         (y (typeset-painter-y painter))
         (width (eikonal.typesetting:box-width box))
         (height (+ (eikonal.typesetting:box-height box)
                    (eikonal.typesetting:box-depth box)))
         (x1 x) (y1 y) (x2 (+ x width)) (y2 (+ y height))
         (kind (eikonal.typesetting:block-box-kind box))
         (radius 6))
    (when (and (plusp width) (plusp height))
      (case kind
        (:code
         (%block-frame-fill-rounded
          stream x1 y1 x2 y2 radius
          (block-frame-ink :chat-code :background
                           (eikonal.clim:make-gray-color 0.955)))
         ;; 语言标签：一条抬头带 + 语言名（只读窗口里看得出这卡是什么语言）。
         (let ((language (eikonal.typesetting:block-box-language box)))
           (when language
             (let ((header-height (min height 18)))
               (eikonal.clim:draw-rectangle*
                stream x1 y1 x2 (+ y1 header-height) :filled t
                :ink (block-frame-ink :chat-code-header :background
                                      (eikonal.clim:make-gray-color 0.92)))
               (render-text stream (string-downcase (string language))
                            (+ x1 8)
                            (+ y1 (- header-height 5))
                            :text-style (eikonal.clim:make-text-style
                                         :fix :roman 11)
                            :ink (block-frame-ink :shadow :foreground
                                                  (eikonal.clim:make-gray-color 0.45))))))
         (%block-frame-stroke-rounded
          stream x1 y1 x2 y2 radius
          (block-frame-ink :chat-code-border :foreground
                           (eikonal.clim:make-gray-color 0.88))))
        (:card
         (let* ((decorations (and (typep box 'eikonal.typesetting:card-box)
                                  (eikonal.typesetting:card-box-decorations box)))
                (fill (block-frame-ink :chat-code :background
                                       (eikonal.clim:make-gray-color 0.97)))
                (border (block-frame-ink :chat-code-border :foreground
                                         (eikonal.clim:make-gray-color 0.88)))
                (radius (or (getf decorations :radius) 8)))
           (%block-frame-fill-rounded stream x1 y1 x2 y2 radius fill)
           (when (typep box 'eikonal.typesetting:card-box)
             (let ((geometry (eikonal.typesetting:card-box-row-geometry box))
                   (band (block-frame-ink :selection :background
                                          (eikonal.clim:make-gray-color 0.90))))
               (dolist (row (getf decorations :row-bands))
                 (when (and (integerp row) (< row (length geometry)))
                   (let ((cell (aref geometry row)))
                     (eikonal.clim:draw-rectangle*
                      stream (+ x1 4) (+ y1 (car cell))
                      (- x2 4) (+ y1 (car cell) (cdr cell))
                      :filled t :ink band))))))
           (%block-frame-stroke-rounded stream x1 y1 x2 y2 radius border)))
        (:quote
         ;; 引用：左侧一条强调条，不画整框。
         (eikonal.clim:draw-rectangle*
          stream x1 y1 (+ x1 2) y2 :filled t
          :ink (block-frame-ink :chat-table-accent :foreground
                                (eikonal.clim:make-rgb-color 0.72 0.79 0.91))))
        (:rule
         ;; 水平线：块本身就是一条 1px 线（2026-11-16 审查 §2.7）。
         (let ((y (+ y1 (/ height 2))))
           (eikonal.clim:draw-line* stream x1 y x2 y
                                    :line-thickness 1
                                    :ink (block-frame-ink
                                          :chat-table-border :foreground
                                          (eikonal.clim:make-gray-color 0.78)))))
        (:table-cell
         ;; DO1.4：单元格右边/下边各一条细线，替掉字符网格；文字仍是 text-run。
         (let ((ink (block-frame-ink :chat-table-border :foreground
                                     (eikonal.clim:make-gray-color 0.82))))
           (eikonal.clim:draw-line* stream x2 y1 x2 y2
                                    :line-thickness 1 :ink ink)
           (eikonal.clim:draw-line* stream x1 y2 x2 y2
                                    :line-thickness 1 :ink ink)))
        (:table-row
         (when (%table-row-header-p box)
           (eikonal.clim:draw-rectangle*
            stream x1 y1 x2 y2 :filled t
            :ink (block-frame-ink :chat-table-header :background
                                  (eikonal.clim:make-gray-color 0.95)))))
        (:table
         ;; 左侧淡强调条 + 外框（外框最后画，别被表头底色盖住）。
         (when (> (- y2 y1) (* 2 radius))
           (eikonal.clim:draw-rectangle*
            stream (+ x1 1) (+ y1 radius) (+ x1 3) (- y2 radius)
            :filled t
            :ink (block-frame-ink :chat-table-accent :foreground
                                  (eikonal.clim:make-rgb-color 0.72 0.79 0.91))))
         (%block-frame-stroke-rounded
          stream x1 y1 x2 y2 radius
          (block-frame-ink :chat-table-border :foreground
                           (eikonal.clim:make-gray-color 0.78))))
        (t nil)))
    box))
