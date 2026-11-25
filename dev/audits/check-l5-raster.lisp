;;; 审计：L5 的 piece 裁剪绘制（用 raster 后端走真实 CLIM medium，不依赖窗口）。
;;;
;;;   sbcl --non-interactive --load check-l5-raster.lisp
(cl:in-package #:cl-user)
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(load (merge-pathnames "audit-support.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.math" :silent t)
  (ql:quickload "eikonal.clim.raster-image" :silent t))

(defun make-formula ()
  (eikonal.math:make-math-formula
   (eikonal.math:seq (eikonal.math:var "a") #\+ (eikonal.math:var "b")
                     #\+ (eikonal.math:var "c") #\+ (eikonal.math:var "d"))))

(defun render-pattern (draw &key (width 220) (height 80))
  (eikonal.clim.extensions:with-output-to-drawing-stream
      (stream :raster :pattern :width width :height height :recording-p nil)
    (eikonal.clim:draw-rectangle* stream 0 0 width height :filled t
                                  :ink eikonal.clim:+white+)
    (funcall draw stream)))

(defun ink-bounds (pattern)
  "非白像素的 (min-x min-y max-x max-y)；没有墨给 NIL。"
  (let* ((array (eikonal.clim.internals::pattern-array pattern))
         (height (array-dimension array 0))
         (width (array-dimension array 1))
         (min-x nil) (min-y nil) (max-x nil) (max-y nil))
    (dotimes (y height)
      (dotimes (x width)
        (unless (= (aref array y x) #xFFFFFFFF)
          (setf min-x (if min-x (min min-x x) x)
                min-y (if min-y (min min-y y) y)
                max-x (if max-x (max max-x x) x)
                max-y (if max-y (max max-y y) y)))))
    (when min-x (list min-x min-y max-x max-y))))

(let* ((formula (make-formula))
       (pieces (eikonal.math:formula-break-pieces formula :max-width 40))
       (first-piece (first pieces))
       (piece (list :x (eikonal.math::formula-piece-x first-piece)
                    :width (eikonal.math::formula-piece-width first-piece)
                    :height (eikonal.math::formula-piece-height first-piece)
                    :depth (eikonal.math::formula-piece-depth first-piece)))
       (x 20)
       (baseline 50)
       (ascent 12)
       (clip-right (+ x (getf piece :width)))
       (piece-pattern (render-pattern
                       (lambda (stream)
                         (eikonal.editor.api:paint-inline-object-piece
                          formula piece stream x baseline ascent))))
       (full-pattern (render-pattern
                      (lambda (stream)
                        (eikonal.editor.api:render-inline-object
                         formula stream x baseline ascent))))
       (piece-bounds (ink-bounds piece-pattern))
       (full-bounds (ink-bounds full-pattern)))
  (check "piece 有墨" (not (null piece-bounds)) piece-bounds)
  (check "piece 的墨不超出裁剪区右缘（容差 3px）"
         (and piece-bounds (<= (third piece-bounds) (+ clip-right 3)))
         (list :bounds piece-bounds :clip-right clip-right :width (getf piece :width)))
  (check "整条公式确实更宽（说明不是公式本来就这么窄）"
         (and full-bounds (> (third full-bounds) (+ clip-right 5)))
         (list :full full-bounds :clip-right clip-right))
  (check "piece 的墨在基线附近（没有画到别处）"
         (and piece-bounds
              (>= (first piece-bounds) (- x 3))
              (<= (fourth piece-bounds) (+ baseline (getf piece :depth) 3)))
         (list :bounds piece-bounds :baseline baseline)))

(report-audit :label "L5 裁剪绘制")
(unless (eq :ok (report-audit :label "L5 裁剪绘制"))
  (uiop:quit 1))
(format t "~&@@@ L5-RASTER-OK~%")
(finish-output)
