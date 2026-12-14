;;;; 形状：Processing/sketch 的图元，映射到 CLIM 的绘制函数。
;;;;
;;;; 坐标是对象局部坐标（左上角 0,0，y 向下），与 CLIM 的窗口坐标一致。
;;;; 每个形状先按当前笔的 FILL 画填充、再按 STROKE 画描边；两个都 NIL 时
;;;; 只记形状数（demo 里常见 `(with-pen (:fill nil :stroke nil))` 的空拍）。
(cl:in-package #:eikonal.sketch)

(defun background (ink)
  "把整块画布填成 INK，并记住它（下一帧开始也用它擦底）。"
  (let ((*sketch* *sketch*))
    (when *sketch*
      (setf (sketch-clear-ink *sketch*) ink)))
  (clim:draw-rectangle* *stream* 0 0 *canvas-width* *canvas-height*
                        :filled t :ink (%ink ink))
  (incf *shape-count*)
  nil)

(defun rect (x y width height)
  "左上角 (X, Y)、宽 WIDTH、高 HEIGHT 的矩形。"
  (let ((x2 (+ x width))
        (y2 (+ y height)))
    (%draw-shape (lambda ()
                   (clim:draw-rectangle* *stream* x y x2 y2
                                         :filled *fill-pass*)))))

(defun circle (x y radius)
  "圆心 (X, Y)、半径 RADIUS 的圆。"
  (%draw-shape (lambda ()
                 (clim:draw-circle* *stream* x y radius
                                    :filled *fill-pass*))))

(defun ellipse (x y radius-x radius-y)
  "圆心 (X, Y)、两个半径的椭圆。"
  (%draw-shape (lambda ()
                 (clim:draw-ellipse* *stream* x y radius-x 0 0 radius-y
                                     :filled *fill-pass*))))

(defun line (x1 y1 x2 y2)
  "线段（只描边）。"
  (%draw-shape (lambda ()
                 (clim:draw-line* *stream* x1 y1 x2 y2))
               :filled nil))

(defun %coordinate-sequence (points)
  "POINTS 允许 (x y x y …) 的序列，或 ((x . y) …) 的点表；统一成 vector。"
  (let ((coords
          (cond
            ((and (consp points) (consp (first points)))
             (loop for point in points
                   for x = (if (consp point) (first point) (aref point 0))
                   for y = (if (consp point) (rest point) (aref point 1))
                   collect x into xs
                   collect y into ys
                   finally (return (concatenate 'list xs ys))))
            (t (coerce points 'list)))))
    (coerce coords 'vector)))

(defun polyline (points &key closed)
  "折线（只描边）；CLOSED 为真时首尾相接。"
  (let ((coords (%coordinate-sequence points)))
    (when (>= (length coords) 4)
      (%draw-shape (lambda ()
                     (clim:draw-polygon* *stream* coords
                                         :filled nil :closed closed))
                   :filled nil))))

(defun polygon (points)
  "闭合多边形（填充 + 描边）。"
  (let ((coords (%coordinate-sequence points)))
    (when (>= (length coords) 4)
      (%draw-shape (lambda ()
                     (clim:draw-polygon* *stream* coords
                                         :filled *fill-pass* :closed t))))))

(defun ngon (x y radius sides &key (start-angle (- (/ pi 2))) (closed t))
  "正 SIDES 边形；START-ANGLE 是弧度，默认顶点朝上。"
  (let ((sides (max 3 (round sides)))
        (coords '()))
    (loop for index below sides
          for angle = (+ start-angle (* 2 pi (/ index sides)))
          do (push (+ x (* radius (cos angle))) coords)
             (push (+ y (* radius (sin angle))) coords))
    (let ((coords (coerce (nreverse coords) 'vector)))
      (%draw-shape (lambda ()
                     (clim:draw-polygon* *stream* coords
                                         :filled *fill-pass* :closed closed))))))

(defun text (string x y &key (text-style nil text-style-p)
                          (align-x :left) (align-y :baseline))
  "在 (X, Y) 画 STRING；默认 y 是基线（和 sketch 一样）。"
  (let ((ink (or (pen-fill (%current-pen))
                 (pen-stroke (%current-pen))
                 clim:+black+)))
    (clim:with-drawing-options (*stream* :ink (%ink ink))
      (clim:draw-text* *stream* string x y
                       :align-x align-x :align-y align-y
                       :text-style (if text-style-p
                                       text-style
                                       (%current-text-style))))
    (incf *shape-count*)
    (%check-frame-budget)))

;;; ---------------------------------------------------------------------------
;;; image
;;; ---------------------------------------------------------------------------

(defgeneric sketch-image-size (image)
  (:documentation "IMAGE 的固有尺寸 (values width height)；不认识给 NIL。")
  (:method ((image t)) nil))

(defgeneric draw-sketch-image (image stream x y &key width height)
  (:documentation
   "把 IMAGE 画在局部 (X, Y)（左上角），可选缩放到 WIDTH x HEIGHT。
eikonal.sketch 自己只认 CLIM pattern；图片对象由 eikonal.image 加方法。")
  (:method ((image clime:pattern) stream x y &key width height)
    (let ((natural-width (clim:pattern-width image))
          (natural-height (clim:pattern-height image)))
      (if (and width height
               (or (/= width natural-width) (/= height natural-height)))
          (clim:with-drawing-options
              (stream :transformation
                      (clim:make-scaling-transformation*
                       (/ width natural-width) (/ height natural-height)
                       x y))
            (clim:draw-pattern* stream image x y))
          (clim:draw-pattern* stream image x y)))))

(defmethod sketch-image-size ((image clime:pattern))
  (values (clim:pattern-width image) (clim:pattern-height image)))

(defun image (image-object x y &key width height)
  "把 IMAGE-OBJECT 画在 (X, Y)。"
  (multiple-value-bind (natural-width natural-height)
      (sketch-image-size image-object)
    (let ((width (or width natural-width))
          (height (or height natural-height)))
      (unless (and width height)
        (%sketch-error nil "不认识的 image 对象 ~s（没有固有尺寸）" image-object))
      (%draw-shape (lambda ()
                     (draw-sketch-image image-object *stream* x y
                                        :width width :height height))
                   :filled nil))))
