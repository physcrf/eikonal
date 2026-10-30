;;; 审计：光标画成 Emacs 那种**实心方块**（box cursor），不是细竖条。
;;;
;;; 用 RasterImage 后端（真 TTF 字体，不开窗）把 fundamental 视图挂到一个 CLIM stream
;;; 上、让 point 落在某一行，再真的 `draw-line` 一次，量蓝块：
;;;
;;;   1. 方块宽 = 光标下那个字符格子的宽（等宽 26 号下是一个字宽，不是旧竖条的 3px）；
;;;   2. 方块高 = 行高减去上下各收进的一小档（上 10%、下 5%），上沿比行顶低一点；
;;;   3. 方块左沿 = 行的 inset + 光标前那些字的宽度；
;;;   4. 行尾（光标下没有字）也画一个空格宽的方块；
;;;   5. 压在字符上时**反白**：块里既有蓝，也有近白的字迹（白字画在蓝块上）；
;;;   6. 方块是**淡一档的蓝**（2026-10-19 用户要「颜色稍微淡一点」），不是 0,0,255。
;;;
;;;   sbcl --non-interactive --load check-cursor.lisp
(cl:in-package #:cl-user)
;; 脚本按设计跑在 CL-USER（包内昵称在这里不存在，符号一律写真名）

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.clim.raster-image" :silent t))

(defparameter *failures* 0)

(defun check (label ok &optional detail)
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok label detail)
  (unless ok (incf *failures*)))

(defun make-buffer (text)
  (let* ((buffer (eikonal.base:make-empty-standard-buffer))
         (cursor (eikonal.text.editing:point buffer)))
    (with-input-from-string (stream text)
      (eikonal.base:fill-buffer-from-stream cursor stream))
    buffer))

(defparameter *font-size* 26)

(defun make-view (stream buffer)
  (let* ((syntax-view (make-instance 'eikonal.editor.base:line-cache-view
                                     :buffer buffer))
         (clim-view (eikonal.editor.base:make-eikonal.clim.view syntax-view))
         (record (eikonal.editor.base:output-history clim-view)))
    (reinitialize-instance record :stream stream)
    (setf (eikonal.clim:stream-default-view stream) clim-view)
    ;; The whole line is one text style: a monospace 26, so one character is one
    ;; cell and the expected block size is the font's character width.
    (setf (eikonal.editor.fundamental-view:text-style-function clim-view)
          (lambda (line-number contents)
            (declare (ignore line-number contents))
            (eikonal.clim:make-text-style :fix :roman *font-size*)))
    (eikonal.base:update-view-from-analyzer syntax-view record)
    clim-view))

(defun draw-with-cursor (text column)
  "Render TEXT on one line with point at COLUMN and return the RGBA pattern."
  (eikonal.clim.raster-image:with-output-to-rgba-pattern (stream :width 400 :height 120)
    (let* ((buffer (make-buffer text))
           (cursor (eikonal.text.editing:point buffer)))
      (setf (eikonal.cluffer:cursor-position cursor) column)
      (let* ((view (make-view stream buffer))
             (record (eikonal.editor.base:output-history view))
             (contents (eikonal.editor.fundamental-view::contents-of-line record 0)))
        (eikonal.editor.fundamental-view::draw-line stream record contents 0)))))

(defun blue-pixels (pattern)
  "The blue block's pixels as (VALUES COUNT X1 Y1 X2 Y2), or NIL when there is
no blue at all.  Bounds are inclusive."
  (let* ((array (climi::pattern-array pattern))
         (w (array-dimension array 1))
         (h (array-dimension array 0))
         (count 0) (x1 nil) (y1 nil) (x2 nil) (y2 nil))
    (dotimes (y h)
      (dotimes (x w)
        (let ((pixel (row-major-aref array (+ (* y w) x))))
          (when (and (> (ldb (byte 8 0) pixel) 200)
                     (> (- (ldb (byte 8 0) pixel)
                           (ldb (byte 8 16) pixel))
                        100)
                     (> (- (ldb (byte 8 0) pixel)
                           (ldb (byte 8 8) pixel))
                        60))
            (incf count)
            (setf x1 (if x1 (min x1 x) x)
                  y1 (if y1 (min y1 y) y)
                  x2 (if x2 (max x2 x) x)
                  y2 (if y2 (max y2 y) y))))))
    (when (plusp count)
      (values count x1 y1 x2 y2))))

(defun pixel-rgb (pattern x y)
  "The (values R G B) of PATTERN at X, Y (0-255 each)."
  (let* ((array (climi::pattern-array pattern))
         (w (array-dimension array 1))
         (pixel (row-major-aref array (+ (* y w) x))))
    (values (ldb (byte 8 16) pixel)
            (ldb (byte 8 8) pixel)
            (ldb (byte 8 0) pixel))))

(defun white-pixels-in (pattern x1 y1 x2 y2)
  "Near-white pixels inside the block: the reverse-video copy of the glyph."
  (let* ((array (climi::pattern-array pattern))
         (w (array-dimension array 1))
         (count 0))
    (loop for y from (max 0 y1) to (min (1- (array-dimension array 0)) y2)
          do (loop for x from (max 0 x1) to (min (1- w) x2)
                   do (let ((pixel (row-major-aref array (+ (* y w) x))))
                        (when (and (> (ldb (byte 8 16) pixel) 240)
                                   (> (ldb (byte 8 8) pixel) 240)
                                   (> (ldb (byte 8 0) pixel) 240))
                          (incf count)))))
    count))

;;; The layout facts the block should follow, measured the same way DRAW-LINE
;;; does: the cell of the first character (a monospace 26) and the row height.
(defun layout-facts (text)
  (let ((facts nil))
    (eikonal.clim.raster-image:with-output-to-rgba-pattern (stream :width 400 :height 120)
      (let* ((buffer (make-buffer text))
             (view (make-view stream buffer))
             (record (eikonal.editor.base:output-history view))
             (layout (eikonal.editor.fundamental-view::line-layout-for
                      record stream 0
                      (eikonal.editor.fundamental-view::contents-of-line record 0)))
             (row (first (eikonal.editor.fundamental-view::line-layout-rows layout)))
             (segment (eikonal.editor.fundamental-view::segment-of-item
                       (eikonal.editor.fundamental-view::row-segments row) 0)))
        (setf facts
              (list :cell (eikonal.editor.fundamental-view::item-width-in-segment segment 0)
                    :height (+ (eikonal.editor.fundamental-view::row-ascent row)
                               (eikonal.editor.fundamental-view::row-descent row))
                    :inset (eikonal.editor.fundamental-view::line-inset stream)))))
    facts))

(let ((facts (layout-facts "abc")))
  (format t "~&@@@ 单字符格 = ~a，行高 = ~a，inset = ~a~%"
          (getf facts :cell) (getf facts :height) (getf facts :inset))
  (check "等宽 26 下一个字符格够宽（旧竖条只有 3px）"
         (> (getf facts :cell) 8)
         (format nil "~a" (getf facts :cell))))

;;; -------- 1–3. 方块压在 'b' 上：宽/高/左沿对得上布局，且反白 --------

(let* ((pattern (draw-with-cursor "abc" 1))
       (block (multiple-value-list (blue-pixels pattern))))
  (destructuring-bind (count x1 y1 x2 y2) block
    (let* ((facts (layout-facts "abc"))
           (line-height (getf facts :height))
           (top-inset (round (* line-height 0.10)))
           (bottom-inset (round (* line-height 0.05))))
      (check "光标是一个实心方块（蓝像素足够多）"
             (> count 60)
             (format nil "~d 个蓝像素" count))
      (check "方块左沿 = inset + 光标前那一格"
             (eql x1 (+ (getf facts :inset) (getf facts :cell)))
             (format nil "左沿 ~a，期望 ~a"
                     x1 (+ (getf facts :inset) (getf facts :cell))))
      (check "方块上沿比行顶低一小档"
             (eql y1 top-inset)
             (format nil "上沿 ~a，期望 ~a" y1 top-inset))
      (check "方块高 = 行高减去上下收进的两小档"
             (<= (abs (- (1+ (- y2 y1))
                         (- (ceiling line-height) top-inset bottom-inset)))
                 1)
             (format nil "高 ~a，期望 ~a"
                     (1+ (- y2 y1))
                     (- (ceiling line-height) top-inset bottom-inset)))
      (multiple-value-bind (r g b) (pixel-rgb pattern (1+ x1) (1+ y1))
        (check "方块是淡一档的蓝（不是 +BLUE+ 的 0,0,255）"
               (and (> b 200) (> r 30) (> g 70)
                    (> b r) (> b g))
               (format nil "~d,~d,~d" r g b)))
      (check "压在 'b' 上时反白：块里有近白的字迹"
             (plusp (white-pixels-in pattern x1 y1 x2 y2))
             (format nil "~d 个白像素"
                     (white-pixels-in pattern x1 y1 x2 y2))))))

;;; -------- 4. 行尾：没有字可反白，整块是空的蓝（空格宽） --------

(let* ((pattern (draw-with-cursor "abc" 3))
       (block (multiple-value-list (blue-pixels pattern))))
  (destructuring-bind (count x1 y1 x2 y2) block
    (let ((facts (layout-facts "abc")))
      (check "行尾也画一个空格宽的方块"
             (eql (1+ (- x2 x1)) (ceiling (getf facts :cell)))
             (format nil "宽 ~a，期望 ~a"
                     (1+ (- x2 x1)) (ceiling (getf facts :cell))))
      (check "行尾方块左沿在整行文字之后"
             (eql x1 (+ (getf facts :inset) (* 3 (getf facts :cell))))
             (format nil "左沿 ~a，期望 ~a"
                     x1 (+ (getf facts :inset) (* 3 (getf facts :cell)))))
      (check "行尾方块里没有反白字迹（后面没有字）"
             (zerop (white-pixels-in pattern x1 y1 x2 y2))))))

(format t "~&@@@ 失败数 = ~a~%@@@ DONE~%" *failures*)
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
