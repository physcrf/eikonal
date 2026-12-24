;;; 块的外框/底色（UD1 Stage 3.2）：代码卡、表格框、引用条。
;;;
;;; 这里只画**框**，正文仍由 `PAINT-BOX` 递归画子盒（`PAINT-BLOCK-FRAME` 的约定：
;;; 画在子盒下面）。颜色走 theme face，与聊天同一套名字：
;;;
;;;   :code     → `chat-code` 背景 + `chat-code-border` 边框
;;;   :table    → `chat-table-border` 外框、表头行 `chat-table-header`、交替行
;;;               `surface-1` 底纹、行间 `border-subtle` 分隔线（没有左侧强调条）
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

(defun %block-frame-intersects-band-p (y1 y2)
  (or (null *paint-clip-band*)
      (and (< y1 (cdr *paint-clip-band*))
           (> y2 (car *paint-clip-band*)))))

(defun %block-frame-line-in-band-p (y)
  (or (null *paint-clip-band*)
      (and (>= y (- (car *paint-clip-band*) 2))
           (<= y (+ (cdr *paint-clip-band*) 2)))))

(defun %block-frame-clip-y-range (y1 y2)
  (if *paint-clip-band*
      (let ((top (max y1 (- (car *paint-clip-band*) 2)))
            (bottom (min y2 (+ (cdr *paint-clip-band*) 2))))
        (when (< top bottom)
          (values top bottom)))
      (values y1 y2)))

(defun %block-frame-fill-rounded (stream x1 y1 x2 y2 radius ink)
  (if (and (plusp radius) (>= (- x2 x1) (* 2 radius)) (>= (- y2 y1) (* 2 radius)))
      (let ((band *paint-clip-band*))
        (if band
            ;; *paint-clip-band* 存在时，圆角矩形的大面积中段只画可见部分；
            ;; 四角和上下窄条只在带确实碰到时才画，形状与原调用逐像素一致。
            (let* ((ix1 (+ x1 radius))
                   (iy1 (+ y1 radius))
                   (ix2 (- x2 radius))
                   (iy2 (- y2 radius)))
              (when (%block-frame-intersects-band-p y1 iy1)
                (eikonal.clim:draw-ellipse* stream ix1 iy1 radius 0 0 radius
                                            :start-angle (/ pi 2) :end-angle pi
                                            :filled t :ink ink)
                (eikonal.clim:draw-ellipse* stream ix2 iy1 radius 0 0 radius
                                            :start-angle 0 :end-angle (/ pi 2)
                                            :filled t :ink ink))
              (when (%block-frame-intersects-band-p iy2 y2)
                (eikonal.clim:draw-ellipse* stream ix1 iy2 radius 0 0 radius
                                            :start-angle pi :end-angle (* 3/2 pi)
                                            :filled t :ink ink)
                (eikonal.clim:draw-ellipse* stream ix2 iy2 radius 0 0 radius
                                            :start-angle (* 3/2 pi) :end-angle (* 2 pi)
                                            :filled t :ink ink))
              (let* ((top (max iy1 (car band)))
                     (bottom (min iy2 (cdr band))))
                (when (< top bottom)
                  (eikonal.clim:draw-rectangle* stream x1 top x2 bottom
                                                :filled t :ink ink)))
              (when (%block-frame-intersects-band-p y1 iy1)
                (eikonal.clim:draw-rectangle* stream ix1 y1 ix2 iy1
                                              :filled t :ink ink))
              (when (%block-frame-intersects-band-p iy2 y2)
                (eikonal.clim:draw-rectangle* stream ix1 iy2 ix2 y2
                                              :filled t :ink ink)))
            (eikonal.clim.extensions:draw-rounded-rectangle*
             stream x1 y1 x2 y2 :radius radius :filled t :ink ink)))
      (eikonal.clim:draw-rectangle* stream x1 y1 x2 y2 :filled t :ink ink)))

(defun %block-frame-stroke-rounded (stream x1 y1 x2 y2 radius ink)
  (if (and (plusp radius) (>= (- x2 x1) (* 2 radius)) (>= (- y2 y1) (* 2 radius)))
      (let ((band *paint-clip-band*))
        (if band
            (let* ((ix1 (+ x1 radius))
                   (iy1 (+ y1 radius))
                   (ix2 (- x2 radius))
                   (iy2 (- y2 radius)))
              (when (%block-frame-intersects-band-p y1 iy1)
                (eikonal.clim:draw-ellipse* stream ix1 iy1 (- radius) 0 0 (- radius)
                                            :start-angle (/ pi 2) :end-angle pi
                                            :filled nil :ink ink)
                (eikonal.clim:draw-ellipse* stream ix2 iy1 (- radius) 0 0 (- radius)
                                            :start-angle 0 :end-angle (/ pi 2)
                                            :filled nil :ink ink))
              (when (%block-frame-intersects-band-p iy2 y2)
                (eikonal.clim:draw-ellipse* stream ix1 iy2 (- radius) 0 0 (- radius)
                                            :start-angle pi :end-angle (* 3/2 pi)
                                            :filled nil :ink ink)
                (eikonal.clim:draw-ellipse* stream ix2 iy2 (- radius) 0 0 (- radius)
                                            :start-angle (* 3/2 pi)
                                            :filled nil :ink ink))
              (when (%block-frame-line-in-band-p y1)
                (eikonal.clim:draw-line* stream ix1 y1 ix2 y1 :ink ink))
              (when (%block-frame-line-in-band-p y2)
                (eikonal.clim:draw-line* stream ix1 y2 ix2 y2 :ink ink))
              (multiple-value-bind (top bottom)
                  (%block-frame-clip-y-range iy1 iy2)
                (when top
                  (eikonal.clim:draw-line* stream x1 top x1 bottom :ink ink)
                  (eikonal.clim:draw-line* stream x2 top x2 bottom :ink ink))))
            (eikonal.clim.extensions:draw-rounded-rectangle*
             stream x1 y1 x2 y2 :radius radius :filled nil
             :line-thickness 1 :ink ink)))
      (eikonal.clim:draw-rectangle* stream x1 y1 x2 y2 :filled nil
                                    :line-thickness 1 :ink ink)))

;;; ---------------------------------------------------------------------------
;;; 选择框装饰（GM1.2）：pill / 序号徽标 / 推荐 chip
;;; ---------------------------------------------------------------------------
;;;
;;; 不按“行号”记装饰：长标签折行后行号会漂。选择框每行把 `:CHOICE-*` 属性挂在
;;; text-run 上，属性经 STYLE-CONTEXT 进 TEXT-BOX-CONTEXT；这里按行扫文字盒、按
;;; choice-index 归并，pill 的上下界由同组所有行算。

(defun %choice-line-text (line)
  "LINE 里带 :CHOICE-INDEX 的文字盒；没有给 NIL。"
  (and (typep line 'eikonal.typesetting:line-box)
       (find-if (lambda (text)
                  (and (typep text 'eikonal.typesetting:text-box)
                       (getf (eikonal.typesetting:text-box-context text)
                             :choice-index)))
                (eikonal.typesetting:line-box-boxes line))))

(defun %choice-groups (box)
  "按 choice-index 归并卡片里的选择框行；返回 (values 哈希 顺序表)。"
  (let ((groups (make-hash-table :test #'eql))
        (order '()))
    (dolist (line (eikonal.typesetting:vbox-children box))
      (let ((text (%choice-line-text line)))
        (when text
          (let* ((context (eikonal.typesetting:text-box-context text))
                 (index (getf context :choice-index))
                 (top (eikonal.typesetting:line-box-y line))
                 (bottom (+ top
                            (eikonal.typesetting:box-height line)
                            (eikonal.typesetting:box-depth line))))
            (unless (gethash index groups)
              (push index order))
            (let ((group (gethash index groups)))
              (setf (gethash index groups)
                    (list :top (min (or (getf group :top) top) top)
                          :bottom (max (or (getf group :bottom) bottom) bottom)
                          :highlighted (or (getf group :highlighted)
                                           (getf context :choice-highlighted))
                          :option (or (and (eq (getf context :choice-kind) :option)
                                           text)
                                      (getf group :option))
                          :mark (or (and (member (getf context :choice-kind)
                                                 '(:option :custom))
                                         text)
                                    (getf group :mark))
                          :line (or (and (member (getf context :choice-kind)
                                                '(:option :custom))
                                         line)
                                    (getf group :line)))))))))
    (values groups (nreverse order))))

(defun %choice-style-size (text)
  (or (clim:text-style-size (eikonal.typesetting:text-box-style text)) 14))

(defun %choice-baseline (stream string style top height)
  "在 TOP/HEIGHT 里垂直居中 STRING 的基线。"
  (multiple-value-bind (width ascent descent)
      (text-render-metrics string stream style)
    (declare (ignore width))
    (+ top (max 0 (/ (- height (+ ascent descent)) 2)) ascent)))

(defun %choice-badge (stream text x top height)
  "画序号徽标；多选画复选框，`:CHOICE-CHOSEN` 时打勾。"
  (let* ((context (eikonal.typesetting:text-box-context text))
         (size (%choice-style-size text))
         (seat (max 12 (round (* size 1.43))))
         (bx (+ x 2))
         (by (+ top (/ (- height seat) 2)))
         (multi (getf context :choice-multi))
         (chosen (getf context :choice-chosen))
         (glyph (if (eq (getf context :choice-kind) :custom)
                    "✎"
                    (format nil "~d" (or (getf context :choice-number) 1)))))
    (if multi
        (let* ((box (max 10 (round (* size 0.98))))
               (inner-x (+ bx (/ (- seat box) 2)))
               (inner-y (+ by (/ (- seat box) 2))))
          (if chosen
              (progn
                (clime:draw-rounded-rectangle*
                 stream inner-x inner-y (+ inner-x box) (+ inner-y box)
                 :radius 3 :filled t
                 :ink (block-frame-ink :choice-selected-border :foreground
                                       (eikonal.clim:make-gray-color 0.45)))
                (let ((mark-style (clim:make-text-style
                                   :ui :bold (max 8 (round (* size 0.7))))))
                  (render-text stream "✓"
                               (+ inner-x
                                  (/ (- box (text-string-width stream "✓" mark-style)) 2))
                               (%choice-baseline stream "✓" mark-style inner-y box)
                               :text-style mark-style
                               :ink (block-frame-ink :choice-card :background
                                                     eikonal.clim:+white+))))
              (clime:draw-rounded-rectangle*
               stream inner-x inner-y (+ inner-x box) (+ inner-y box)
               :radius 3 :filled nil :line-thickness 1
               :ink (block-frame-ink :choice-badge-fg :foreground
                                     (eikonal.clim:make-gray-color 0.45)))))
        (progn
          (clime:draw-rounded-rectangle*
           stream bx by (+ bx seat) (+ by seat)
           :radius 4 :filled t
           :ink (block-frame-ink :choice-badge :background
                                 (eikonal.clim:make-gray-color 0.95)))
          (let* ((custom (eq (getf context :choice-kind) :custom))
                 (font (max 8 (round (* size (if custom 1.15 0.86)))))
                 (num-style (clim:make-text-style (if custom :fix :ui)
                                                  :bold font))
                 (width (text-string-width stream glyph num-style)))
            (render-text stream glyph
                         (+ bx (/ (- seat width) 2))
                         (%choice-baseline stream glyph num-style by seat)
                         :text-style num-style
                         :ink (block-frame-ink :choice-badge-fg :foreground
                                               (eikonal.clim:make-gray-color 0.35))))))))

(defun %draw-choice-pills (stream box x1 y1 x2 radius)
  (multiple-value-bind (groups order) (%choice-groups box)
    (loop for index in order
          for group = (gethash index groups)
          when (getf group :highlighted)
            do (let ((top (+ y1 (getf group :top) -2))
                     (bottom (+ y1 (getf group :bottom) 2)))
                 (when (and (> (- x2 x1) 24) (> bottom top))
                   (clime:draw-rounded-rectangle*
                    stream (+ x1 4) top (- x2 4) bottom
                    :radius radius :filled t
                    :ink (block-frame-ink :choice-selected :background
                                          (eikonal.clim:make-gray-color 0.94)))
                   (clime:draw-rounded-rectangle*
                    stream (+ x1 4) top (- x2 4) bottom
                    :radius radius :filled nil :line-thickness 1
                    :ink (block-frame-ink :choice-selected-border :foreground
                                          (eikonal.clim:make-gray-color 0.7))))))))

(defun %choice-line-texts (line)
  "LINE 上带 :CHOICE-INDEX 的文字盒（CJK 逐字成盒，量宽度要拼回去）。"
  (remove-if-not (lambda (box)
                   (and (typep box 'eikonal.typesetting:text-box)
                        (getf (eikonal.typesetting:text-box-context box)
                              :choice-index)))
                 (eikonal.typesetting:line-box-boxes line)))

(defun %choice-chip (stream line line-x x1 x2 top)
  "在选项标签右侧画「推荐」chip；放不下退到行尾。

坐标：文字盒的 X 是**行内**坐标，绝对位置 = 卡片左缘 X1 + 行 X + 文字盒 X；
标签起点还要再加左侧空白（4 个空格）的宽度。chip 从标签终点 +8 起画。
"
  (let* ((texts (%choice-line-texts line))
         (first (first texts)))
    (when first
      (let* ((string (with-output-to-string (out)
                       (dolist (text texts)
                         (write-string (eikonal.typesetting:text-box-string text)
                                       out))))
             (style (eikonal.typesetting:text-box-style first))
             (leading (or (position-if-not (lambda (character)
                                             (char= character #\Space))
                                           string)
                          0))
             (indent-width (text-string-width
                            stream (subseq string 0 leading) style))
             (label (subseq string leading))
             (label-width (text-string-width stream label style))
             (size (%choice-style-size first))
             (font (max 8 (round (* size 0.79))))
             (chip-style (clim:make-text-style :ui :bold font))
             (width (+ (text-string-width stream "推荐" chip-style) 8))
             (chip-height (max 14 (round (* size 1.3))))
             (label-x (+ x1 line-x (eikonal.typesetting:box-x first) indent-width))
             (left (+ label-x label-width))
             (x (+ left 8))
             (limit (- x2 12 8)))
        (when (> (+ x width) limit)
          (setf x (- limit width)))
        (when (>= x left)
          (clime:draw-rounded-rectangle*
           stream x top (+ x width) (+ top chip-height)
           :radius 4 :filled t
           :ink (block-frame-ink :choice-chip :background
                                 (eikonal.clim:make-gray-color 0.93)))
          (render-text stream "推荐"
                       (+ x 4)
                       (%choice-baseline stream "推荐" chip-style top chip-height)
                       :text-style chip-style
                       :ink (block-frame-ink :choice-chip-fg :foreground
                                             eikonal.clim:+blue+)))))))

(defun %draw-choice-marks (stream box x1 x2 y1)
  (multiple-value-bind (groups order) (%choice-groups box)
    (loop for index in order
          for group = (gethash index groups)
          for mark = (getf group :mark)
          for line = (getf group :line)
          when (and mark line)
            do (let* ((top (+ y1 (eikonal.typesetting:line-box-y line)))
                      (height (+ (eikonal.typesetting:box-height line)
                                 (eikonal.typesetting:box-depth line))))
                 (%choice-badge stream mark
                                (+ x1 (eikonal.typesetting:box-x mark))
                                top height)
                 (when (getf (eikonal.typesetting:text-box-context mark)
                             :choice-recommended)
                   (%choice-chip stream line (eikonal.typesetting:box-x line) x1 x2 top))))))

(defvar *code-cell-status-function* nil
  "Optional GUI hook for :CODE-CELL frame status.

Called as (FUNCTION :CODE-CELL PATH) and returns a plist (:LABEL string :FACE
keyword).  The editor binds it while repainting a document surface; exports and
other callers get a neutral \"就绪\" chip.")

(defun %block-frame-pill (stream x1 y1 x2 y2 fill border)
  (let ((radius (/ (- y2 y1) 2)))
    (when fill
      (%block-frame-fill-rounded stream x1 y1 x2 y2 radius fill))
    (when border
      (%block-frame-stroke-rounded stream x1 y1 x2 y2 radius border))))

(defun %block-frame-centered-text (stream text x1 x2 y1 y2 style ink)
  (let ((width (text-string-width stream text style)))
    (render-text stream text
                 (+ x1 (/ (- (- x2 x1) width) 2))
                 (%choice-baseline stream text style y1 (- y2 y1))
                 :text-style style
                 :ink ink)))

(defun %draw-code-cell-language (stream language x1 y1)
  (let* ((label (string-upcase (if language (string language) "code")))
         (style (eikonal.clim:make-text-style :ui :bold 11))
         (pad 9)
         (dot 6)
         (gap 6)
         (height 22)
         (text-width (text-string-width stream label style))
         (pill-x1 (+ x1 eikonal.typesetting:+code-cell-padding+))
         (pill-y1 (+ y1 (/ (- eikonal.typesetting:+code-cell-header-height+
                              height)
                           2)))
         (pill-x2 (+ pill-x1 pad dot gap text-width pad))
         (pill-y2 (+ pill-y1 height))
         (fill (block-frame-ink :surface-2 :background
                                (eikonal.clim:make-gray-color 1.0)))
         (border (block-frame-ink :border-subtle :foreground
                                  (eikonal.clim:make-gray-color 0.88)))
         (ink (block-frame-ink :chat-code :foreground
                               (eikonal.clim:make-gray-color 0.15)))
         (accent (block-frame-ink :accent :foreground
                                  (eikonal.clim:make-rgb-color 0.15 0.39 0.92))))
    (%block-frame-pill stream pill-x1 pill-y1 pill-x2 pill-y2 fill border)
    (eikonal.clim:draw-ellipse* stream
                                (+ pill-x1 pad (/ dot 2))
                                (+ pill-y1 (/ height 2))
                                (/ dot 2) 0 0 (/ dot 2)
                                :filled t :ink accent)
    (render-text stream label
                 (+ pill-x1 pad dot gap)
                 (%choice-baseline stream label style pill-y1 height)
                 :text-style style
                 :ink ink)
    pill-x2))

(defun %draw-code-cell-status (stream status right y1)
  (let ((label (getf status :label)))
    (when (and label (plusp (length label)))
      (let* ((style (eikonal.clim:make-text-style :ui :roman 10))
             (pad 8)
             (dot 6)
             (gap 5)
             (height 20)
             (text-width (text-string-width stream label style))
             (pill-x2 (- right 6))
             (pill-x1 (- pill-x2 (+ pad dot gap text-width pad)))
             (pill-y1 (+ y1 (/ (- eikonal.typesetting:+code-cell-header-height+
                                  height)
                               2)))
             (pill-y2 (+ pill-y1 height))
             (face (or (getf status :face) :shadow))
             (ink (block-frame-ink face :foreground
                                   (eikonal.clim:make-gray-color 0.4)))
             (fill (block-frame-ink :surface-2 :background
                                    (eikonal.clim:make-gray-color 1.0)))
             (border (block-frame-ink :border-subtle :foreground
                                      (eikonal.clim:make-gray-color 0.9))))
        (%block-frame-pill stream pill-x1 pill-y1 pill-x2 pill-y2 fill border)
        (eikonal.clim:draw-ellipse* stream
                                    (+ pill-x1 pad (/ dot 2))
                                    (+ pill-y1 (/ height 2))
                                    (/ dot 2) 0 0 (/ dot 2)
                                    :filled t :ink ink)
        (render-text stream label
                     (+ pill-x1 pad dot gap)
                     (%choice-baseline stream label style pill-y1 height)
                     :text-style style
                     :ink ink)
        pill-x1))))

(defun %draw-code-cell-run-button (stream x y width)
  (multiple-value-bind (x1 y1 x2 y2)
      (eikonal.typesetting:code-cell-run-button-rect x y width)
    (let* ((style (eikonal.clim:make-text-style :ui :bold 11))
           (fill (block-frame-ink :accent :foreground
                                  (eikonal.clim:make-rgb-color 0.15 0.39 0.92)))
           (ink (block-frame-ink :surface-0 :background
                                 (eikonal.clim:make-gray-color 1.0))))
      (%block-frame-fill-rounded stream x1 y1 x2 y2 (/ (- y2 y1) 2) fill)
      (%block-frame-centered-text stream "运行" x1 x2 y1 y2 style ink))))

(defun %draw-code-cell-header (stream box x1 y1 x2 width)
  (let* ((status (or (and *code-cell-status-function*
                          (funcall *code-cell-status-function*
                                   :code-cell
                                   (eikonal.typesetting:block-box-path box)))
                     (list :label "就绪" :face :shadow))))
    (%draw-code-cell-language stream
                              (eikonal.typesetting:block-box-language box)
                              x1 y1)
    (multiple-value-bind (run-x1 run-y1)
        (eikonal.typesetting:code-cell-run-button-rect x1 y1 width)
      (declare (ignore run-y1))
      (%draw-code-cell-status stream status run-x1 y1))
    (%draw-code-cell-run-button stream x1 y1 width)
    (let ((line-y (+ y1 eikonal.typesetting:+code-cell-header-height+)))
      (when (%block-frame-line-in-band-p line-y)
        (eikonal.clim:draw-line* stream
                                 (+ x1 eikonal.typesetting:+code-cell-padding+)
                                 line-y
                                 (- x2 eikonal.typesetting:+code-cell-padding+)
                                 line-y
                                 :line-thickness 1
                                 :ink (block-frame-ink
                                       :chat-code-border :foreground
                                       (eikonal.clim:make-gray-color 0.88)))))))

(defun %code-output-label (stream)
  (case stream
    (:stderr (values "错误" :error))
    (:trace (values "跟踪" :shadow))
    (:result (values "结果" :accent))
    (:error (values "错误" :error))
    (t (values "输出" :shadow))))

(defun %draw-code-output-label (stream box x1 x2 y1)
  (let* ((kind (eikonal.typesetting:block-box-stream box)))
    (multiple-value-bind (label face) (%code-output-label kind)
      (let ((line-y y1))
        (when (%block-frame-line-in-band-p line-y)
          (eikonal.clim:draw-line* stream (+ x1 2) line-y (- x2 2) line-y
                                   :line-thickness 1
                                   :ink (block-frame-ink
                                         :chat-code-border :foreground
                                         (eikonal.clim:make-gray-color 0.88)))))
      (when (%block-frame-intersects-band-p
             y1 (+ y1 eikonal.typesetting:+code-output-label-height+))
        (let ((style (eikonal.clim:make-text-style :ui :bold 10)))
          (render-text stream label
                       (+ x1 4)
                       (%choice-baseline
                        stream label style
                        (+ y1 1)
                        (- eikonal.typesetting:+code-output-label-height+ 2))
                       :text-style style
                       :ink (block-frame-ink face :foreground
                                             (eikonal.clim:make-gray-color 0.4))))))))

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
         ;; A :CODE block nested as a code-cell source has its frame supplied by
         ;; the :CODE-CELL parent; only standalone code blocks paint this card.
         (when (eikonal.typesetting:block-box-background box)
           (%block-frame-fill-rounded
            stream x1 y1 x2 y2 radius
            (block-frame-ink :chat-code :background
                             (eikonal.clim:make-gray-color 0.955)))
           ;; 语言标签：一条抬头带 + 语言名（只读窗口里看得出这卡是什么语言）。
           (let ((language (eikonal.typesetting:block-box-language box)))
             (when (and language
                        (%block-frame-intersects-band-p
                         y1 (min y2 (+ y1 18))))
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
                             (eikonal.clim:make-gray-color 0.88)))))
        (:code-cell
         (let ((cell-radius 10))
           ;; Soft pseudo-shadow first; then the card and header controls.
           (%block-frame-fill-rounded
            stream x1 (+ y1 2) x2 (+ y2 3) cell-radius
            (block-frame-ink :overlay-shadow :background
                             (eikonal.clim:make-gray-color 0.9)))
           (%block-frame-fill-rounded
            stream x1 y1 x2 y2 cell-radius
            (block-frame-ink :chat-code :background
                             (eikonal.clim:make-gray-color 0.955)))
           (when (%block-frame-intersects-band-p
                  y1 (+ y1 eikonal.typesetting:+code-cell-header-height+))
             (%draw-code-cell-header stream box x1 y1 x2 width))
           (%block-frame-stroke-rounded
            stream x1 y1 x2 y2 cell-radius
            (block-frame-ink :chat-code-border :foreground
                             (eikonal.clim:make-gray-color 0.88)))))
        (:code-output
         (%draw-code-output-label stream box x1 x2 y1))
        (:card
         (let* ((decorations (and (typep box 'eikonal.typesetting:card-box)
                                  (eikonal.typesetting:card-box-decorations box)))
                (choice-p (and decorations (getf decorations :choice-p)))
                (fill-face (or (getf decorations :fill-face)
                               (if choice-p :choice-card :chat-code)))
                (border-face (or (getf decorations :border-face)
                                 (if choice-p :choice-card-border
                                     :chat-code-border)))
                (fill (block-frame-ink fill-face
                                       :background
                                       (eikonal.clim:make-gray-color
                                        (if choice-p 0.99 0.97))))
                (border (block-frame-ink border-face
                                         :foreground
                                         (eikonal.clim:make-gray-color 0.88)))
                (radius (or (getf decorations :radius) 8)))
           (when choice-p
             ;; 浮层感：右下 3px 的预混合伪阴影（CLIM ink 没有 alpha）。
             (%block-frame-fill-rounded
              stream (+ x1 3) (+ y1 2) (+ x2 3) (+ y2 3) radius
              (block-frame-ink :overlay-shadow :background
                               (eikonal.clim:make-gray-color 0.9))))
           (%block-frame-fill-rounded stream x1 y1 x2 y2 radius fill)
           (when choice-p
             ;; pill 先画，徽标/chip 压在上面；文字由子盒随后画。
             (%draw-choice-pills stream box x1 y1 x2
                                 (or (getf decorations :pill-radius) 6))
             (%draw-choice-marks stream box x1 x2 y1))
           (when (and (not choice-p)
                      (typep box 'eikonal.typesetting:card-box))
             (let* ((geometry (eikonal.typesetting:card-box-row-geometry box))
                    (rows (getf decorations :row-bands))
                    (band (and rows
                               (block-frame-ink :selection :background
                                                (eikonal.clim:make-gray-color 0.90)))))
               (dolist (row rows)
                 (when (and (integerp row) (< row (length geometry)))
                   (let ((cell (aref geometry row)))
                     (multiple-value-bind (top bottom)
                         (%block-frame-clip-y-range
                          (+ y1 (car cell))
                          (+ y1 (car cell) (cdr cell)))
                       (when top
                        (eikonal.clim:draw-rectangle*
                         stream (+ x1 4) top (- x2 4) bottom
                          :filled t :ink band))))))))
           (%block-frame-stroke-rounded stream x1 y1 x2 y2 radius border)))
        (:quote
         ;; 引用：左侧一条强调条，不画整框。
         (multiple-value-bind (top bottom) (%block-frame-clip-y-range y1 y2)
           (when top
             (eikonal.clim:draw-rectangle*
              stream x1 top (+ x1 2) bottom :filled t
              :ink (block-frame-ink :chat-table-accent :foreground
                                    (eikonal.clim:make-rgb-color 0.72 0.79 0.91))))))
        (:rule
         ;; 水平线：块本身就是一条 1px 线（2026-11-16 审查 §2.7）。
         (let ((y (+ y1 (/ height 2))))
           (when (%block-frame-line-in-band-p y)
             (eikonal.clim:draw-line* stream x1 y x2 y
                                      :line-thickness 1
                                      :ink (block-frame-ink
                                            :chat-table-border :foreground
                                            (eikonal.clim:make-gray-color 0.78))))))
        ;; 表格：所有表内装饰都在表格块这一层按行画（底色 → 分隔线 → 强调条 →
        ;; 外框），单元格/行不再各自画网格。现代卡片式只保留行间细分隔线，不用
        ;; 竖线把文字切成格子；表头圆角底色 + 交替行淡底纹，读长表更轻松。
        ;; 注意外框必须最后画：行底色不能盖掉边框。
        (:table
         (let* ((rows (remove-if-not
                       (lambda (child)
                         (and (typep child 'eikonal.typesetting:block-box)
                              (eq (eikonal.typesetting:block-box-kind child)
                                  :table-row)))
                       (eikonal.typesetting:vbox-children box)))
                (first-row (first rows))
                ;; 题注是表块的一行（生成文本，不在单元格里），但外框/强调条只应
                ;; 围住表格本身：行盒的 Y 已经含题注高度，取第一行网格盒的 Y/宽。
                ;; 网格在表块内居中时，行盒自带 X 偏移，外框也要跟着它走。
                (table-y1 (if first-row
                              (+ y1 (eikonal.typesetting:block-box-y first-row))
                              y1))
                (table-x1 (if first-row
                              (+ x (eikonal.typesetting:box-x first-row))
                              x1))
                (table-x2 (if first-row
                              (+ table-x1
                                 (eikonal.typesetting:box-width first-row))
                              x2))
                (header-ink (block-frame-ink :chat-table-header :background
                                             (eikonal.clim:make-gray-color 0.95)))
                (stripe-ink (block-frame-ink :surface-1 :background
                                             (eikonal.clim:make-gray-color 0.97)))
                (rule-ink (block-frame-ink :border-subtle :foreground
                                           (eikonal.clim:make-gray-color 0.88)))
                (header-rule-ink (block-frame-ink :chat-table-border :foreground
                                                  (eikonal.clim:make-gray-color 0.78))))
           (loop for row in rows
                 for index from 0
                 for header-p = (eikonal.typesetting::block-box-table-header-p row)
                 for row-y1 = (+ y1 (eikonal.typesetting:block-box-y row))
                 for row-y2 = (+ row-y1 (eikonal.typesetting:box-height row))
                 for row-x1 = (+ x (eikonal.typesetting:box-x row))
                 for row-x2 = (+ row-x1 (eikonal.typesetting:box-width row))
                 do (cond
                      (header-p
                       (when (%block-frame-intersects-band-p row-y1 row-y2)
                         ;; 表头带跟随外框的上圆角；下缘保持平直。
                         (%block-frame-fill-rounded
                          stream row-x1 row-y1 row-x2 row-y2 radius header-ink)
                         (when (and (plusp radius)
                                    (> (- row-y2 row-y1) radius)
                                    (%block-frame-intersects-band-p
                                     (+ row-y1 radius) row-y2))
                           (eikonal.clim:draw-rectangle*
                            stream row-x1 (+ row-y1 radius) row-x2 row-y2
                            :filled t :ink header-ink))))
                      ((oddp index)
                       (when (%block-frame-intersects-band-p row-y1 row-y2)
                         (eikonal.clim:draw-rectangle*
                          stream row-x1 row-y1 row-x2 row-y2
                          :filled t :ink stripe-ink))))
                 ;; 行间细分隔线；最后一行底下由外框收边。
                 (when (and (< (1+ index) (length rows))
                            (%block-frame-line-in-band-p row-y2))
                   (let ((next-row (nth (1+ index) rows)))
                     (eikonal.clim:draw-line*
                      stream row-x1 row-y2 row-x2 row-y2
                      :line-thickness 1
                      :ink (if (and header-p
                                    next-row
                                    (not (eikonal.typesetting::block-box-table-header-p
                                          next-row)))
                               header-rule-ink rule-ink)))))
           ;; 外框（最后画，别被表头底色盖住）。表格不再画左侧强调条：左边那条
           ;; 额外的竖线看着像多出来的一条边（用户 2026-12-17）。
           (%block-frame-stroke-rounded
            stream table-x1 table-y1 table-x2 y2 radius
            (block-frame-ink :chat-table-border :foreground
                             (eikonal.clim:make-gray-color 0.78)))))
        (t nil)))
    box))
