;;; 审计：局部重绘必须自己擦底 —— 光标移动不能在屏幕上留下残影。
;;;
;;; 用户 2026-11-02 报「光标在对话区移动时，滑过的地方光标不消失，字也像有重影」。
;;; 原因是 DOCUMENT-SURFACE-MOVE-CARET 在 0C45BBE 里从「整块重画」换成了「只重画新旧
;;; 两块光标矩形」（5~16ms -> ~1ms）：REPAINT-PANE-RECTS 只裁剪、只跑显示函数，擦底那一步
;;; 属于 HANDLE-REPAINT，而它**故意绕开**了那条路。于是上一帧的光标块原样留在屏幕上，
;;; 正文又画在自己的残影上。
;;;
;;; 这里不复现整个窗口：把「第一帧（光标在 A）→ 局部重绘到 B」这段照原样摆在离屏光栅上，
;;; 数旧格子里还剩几个「光标蓝」像素，并确认新格子里确实画上了光标。
;;;
;;;   sbcl --non-interactive --load check-caret-repaint.lisp
(cl:in-package #:cl-user)
;; 脚本按设计跑在 CL-USER（包内昵称在这里不存在，符号一律写真名）

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(load (merge-pathnames "audit-support.lisp" *load-truename*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.clim.raster-image" :silent t))

;;; ---------------------------------------------------------------------------
;;; 画一帧：版面 + 方块光标（照 DOCUMENT-SURFACE-DRAW-CARET 的核心）
;;; ---------------------------------------------------------------------------

(defparameter *inset* eikonal.editor.base::+document-surface-inset+
  "窗格左边留白：画光标和算光标矩形都要加它（曾经只有画的那边加，见 CARET-RECT）。")
(defparameter *width* 420)
(defparameter *height* 160)

(defun audit-document ()
  (eikonal.document:make-text-document
   (format nil "hello world~%第二行文字，重影要看得见。")))

(defun audit-caret-pixels (stream layout index offset draw-y)
  "像 DOCUMENT-SURFACE-CARET-PIXELS 那样给出窗格坐标（版面 X **加上左边留白**）。"
  (declare (ignore stream))
  (multiple-value-bind (x y ascent descent)
      (eikonal.typesetting:layout-caret
       layout (eikonal.document:make-document-position index offset))
    (values (and x (+ x *inset*))
            (and y (+ y draw-y))
            ascent
            descent)))

(defun audit-caret-draw (stream layout index offset draw-y)
  (multiple-value-bind (x top ascent descent)
      (audit-caret-pixels stream layout index offset draw-y)
    (when (and x top)
      (let* ((height (+ ascent descent))
             (width (or (ignore-errors
                          (eikonal.clim:stream-character-width stream #\Space))
                        8)))
        (multiple-value-bind (top-inset bottom-inset)
            (eikonal.editor.base::document-surface-caret-block-insets ascent descent)
          (eikonal.clim:draw-rectangle* stream x (+ top top-inset)
                                        (+ x width) (- (+ top height) bottom-inset)
                                        :filled t
                                        :ink (eikonal.editor.base::document-surface-caret-ink)))))))

(defun audit-caret-rect (stream layout index offset draw-y)
  "DOCUMENT-SURFACE-CARET-RECT 的取法：光标格四周各留 2 像素。"
  (multiple-value-bind (x top ascent descent)
      (audit-caret-pixels stream layout index offset draw-y)
    (when (and x top)
      (let ((width (or (ignore-errors
                         (eikonal.clim:stream-character-width stream #\Space))
                       8)))
        (eikonal.clim:make-bounding-rectangle (- x 2) (- top 2)
                                             (+ x width 2)
                                             (+ top ascent descent 2))))))

;;; ---------------------------------------------------------------------------
;;; 像素
;;; ---------------------------------------------------------------------------

(defun audit-caret-blue-p (pixel)
  "光标蓝（主题缺省 0.28/0.47/1.00）附近，留余量给抗锯齿。"
  (let ((r (ldb (byte 8 16) pixel))
        (g (ldb (byte 8 8) pixel))
        (b (ldb (byte 8 0) pixel)))
    (and (< 40 r 110) (< 90 g 160) (> b 200))))

(defun audit-count-blue (pattern x1 y1 x2 y2)
  (let ((array (climi::pattern-array pattern))
        (width (climi::pattern-width pattern))
        (height (climi::pattern-height pattern))
        (count 0))
    (loop for y from (max 0 (floor y1)) below (min height (ceiling y2))
          do (loop for x from (max 0 (floor x1)) below (min width (ceiling x2))
                   do (when (audit-caret-blue-p (aref array y x))
                        (incf count))))
    count))

(defun audit-cell-blue (pattern rect)
  (multiple-value-bind (x1 y1 x2 y2)
      (eikonal.clim:bounding-rectangle* rect)
    (audit-count-blue pattern x1 y1 x2 y2)))

;;; ---------------------------------------------------------------------------
;;; 一帧 → 局部重绘到下一格
;;; ---------------------------------------------------------------------------

(defun audit-paint (stream layout draw-y position)
  "整帧内容：版面 + 光标在 POSITION。"
  (eikonal.editor.base:paint-typeset-layout
   layout stream :x *inset* :y draw-y)
  (audit-caret-draw stream layout 0 position draw-y))

(defun audit-layout (stream)
  (eikonal.typesetting:typeset-document
   (audit-document)
   (eikonal.editor.base:make-clim-metrics stream)
   :width (- *width* (* 2 *inset*))))

(defun audit-incremental-run (positions)
  "从 POSITIONS 的第一个位置开始，一路用 REPAINT-PANE-RECTS 走到最后一个；回答图案。"
  (eikonal.clim.extensions:with-output-to-drawing-stream
      (stream :raster :pattern :width *width* :height *height*)
    (let* ((layout (audit-layout stream))
           (draw-y 0))
      (audit-paint stream layout draw-y (first positions))
      (loop for (from to) on positions
            while to
            do (labels ((redisplay (frame pane)
                          (declare (ignore frame))
                          (audit-paint pane layout draw-y to)))
                 (eikonal.editor.base::repaint-pane-rects
                  stream #'redisplay
                  (audit-caret-rect stream layout 0 from draw-y)
                  (audit-caret-rect stream layout 0 to draw-y)))))))

(defun audit-fresh-run (position)
  "整块重画一遍、光标在 POSITION 的图案 —— 局部重绘应该和它一样。"
  (eikonal.clim.extensions:with-output-to-drawing-stream
      (stream :raster :pattern :width *width* :height *height*)
    (audit-paint stream (audit-layout stream) 0 position)))

(defun audit-run ()
  "回答 (values 旧格子蓝色 新格子蓝色 局部重绘图案)。"
  (let ((old-rect nil) (new-rect nil) (draw-y 0)
        (pattern nil))
    (setf pattern
          (eikonal.clim.extensions:with-output-to-drawing-stream
              (stream :raster :pattern :width *width* :height *height*)
            (let ((layout (audit-layout stream)))
              (setf old-rect (audit-caret-rect stream layout 0 0 draw-y)
                    new-rect (audit-caret-rect stream layout 0 8 draw-y))
              (audit-paint stream layout draw-y 0)
              (labels ((redisplay (frame pane)
                         (declare (ignore frame))
                         (audit-paint pane layout draw-y 8)))
                (eikonal.editor.base::repaint-pane-rects
                 stream #'redisplay old-rect new-rect)))))
    (values (audit-cell-blue pattern old-rect)
            (audit-cell-blue pattern new-rect)
            pattern)))

(defun audit-darker-detail (a b)
  "回答 (values 更暗像素数 最大差值 抽样位置)。"
  (let ((arr-a (climi::pattern-array a))
        (arr-b (climi::pattern-array b))
        (width (climi::pattern-width a))
        (height (climi::pattern-height b))
        (count 0) (worst 0) (spots '()))
    (dotimes (y height)
      (dotimes (x width)
        (let* ((pa (aref arr-a y x))
               (pb (aref arr-b y x))
               (sa (+ (ldb (byte 8 16) pa) (ldb (byte 8 8) pa) (ldb (byte 8 0) pa)))
               (sb (+ (ldb (byte 8 16) pb) (ldb (byte 8 8) pb) (ldb (byte 8 0) pb))))
          (when (< sa sb)
            (incf count)
            (setf worst (max worst (- sb sa)))
            (when (< (length spots) 5)
              (push (list x y (- sb sa)) spots))))))
    (values count worst (nreverse spots))))

(defun audit-darker-pixels (a b)
  "A 比 B 更暗的像素数。重影就是「同一个字被画第二遍」——只会更暗，不会更亮。"
  (let ((arr-a (climi::pattern-array a))
        (arr-b (climi::pattern-array b))
        (width (climi::pattern-width a))
        (height (climi::pattern-height b))
        (count 0))
    (dotimes (y height)
      (dotimes (x width)
        (let ((pa (aref arr-a y x))
              (pb (aref arr-b y x)))
          (when (< (+ (ldb (byte 8 16) pa) (ldb (byte 8 8) pa) (ldb (byte 8 0) pa))
                   (+ (ldb (byte 8 16) pb) (ldb (byte 8 8) pb) (ldb (byte 8 0) pb)))
            (incf count)))))
    count))

(let ((old 0) (new 0))
  (multiple-value-setq (old new) (audit-run))
  (check "局部重绘之后，旧光标格子里没有残留光标像素"
         (zerop old)
         (format nil "旧格子蓝色像素 = ~d" old))
  (check "局部重绘之后，新光标格子里画上了光标"
         (plusp new)
         (format nil "新格子蓝色像素 = ~d" new))
  ;; 连移几次，再和「整块重画」逐像素比：局部重绘曾经根本没裁剪（裁剪区设在另一个介质上），
  ;; 于是每次都把整个窗格的正文重画一遍，越动越粗。
  (let* ((positions '(0 3 7 12))
         (incremental (audit-incremental-run positions))
         (fresh (audit-fresh-run (car (last positions)))))
    (multiple-value-bind (count worst spots) (audit-darker-detail incremental fresh)
      (check "连移几次之后，局部重绘不比整块重画更暗（正文没有重影）"
             (zerop count)
             (format nil "更暗的像素 = ~d，最大差 ~d，抽样 ~s" count worst spots))))
  (unless (report-audit :label "检查")
    (uiop:quit 1)))
