;;; check-image-render-fast-path.lisp --- RD3.2: renderer image-pattern fast path.
;;;
;;;   sbcl --non-interactive --disable-debugger \
;;;     --load dev/probes/check-image-render-fast-path.lisp
;;;
;;; An IMAGE-PATTERN on a render medium takes the backend's fast path.  A plain
;;; %RGBA-PATTERN with the same array is not an IMAGE-PATTERN, so it always goes
;;; through the old per-pixel design-ink path; comparing the two pixel-for-pixel
;;; is the generic reference.  Cases cover alpha over a background, fractional
;;; positions, rectangular clips and a non-rectangular clip fallback.

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.clim.raster-image" :silent t))

(defvar *checks* 0)
(defvar *failures* 0)
(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail)
  ok)

(defun make-pixel-array (width height &key (opaque nil))
  (let ((array (make-array (list height width) :element-type '(unsigned-byte 32))))
    (dotimes (y height)
      (dotimes (x width)
        (let ((alpha (if opaque
                         #xff
                         (case (mod (+ x y) 4)
                           (0 #x00) (1 #x40) (2 #x80) (t #xff)))))
          (setf (aref array y x)
                (logior (ash alpha 24)
                        (ash (+ 1 (* x 37)) 16)
                        (ash (+ 1 (* y 53)) 8)
                        (mod (+ x y 1) 256))))))
    array))

(defun draw-array (pattern x y &key clip background)
  (let ((canvas
          (eikonal.clim.raster-image:with-output-to-rgba-pattern
              (stream :width 40 :height 30)
            (when background
              (eikonal.clim:draw-rectangle* stream 0 0 40 30
                                             :ink (eikonal.clim:make-rgb-color 0.2 0.4 0.6)))
            (let ((draw (lambda ()
                          (eikonal.clim:draw-pattern* stream pattern x y))))
              (if clip
                  (eikonal.clim:with-drawing-options (stream :clipping-region clip)
                    (funcall draw))
                  (funcall draw))))))
    (eikonal.clim.extensions:pattern-array canvas)))

(defun check-match (name pattern generic x y &key clip background)
  (let ((fast (draw-array pattern x y :clip clip :background background))
        (slow (draw-array generic x y :clip clip :background background)))
    (check name (equalp fast slow))))

(let* ((opaque-array (make-pixel-array 4 3 :opaque t))
       (alpha-array (make-pixel-array 4 3))
       (opaque (make-instance 'clime:image-pattern :array opaque-array))
       (opaque-generic (make-instance 'climi::%rgba-pattern :array opaque-array))
       (alpha (make-instance 'clime:image-pattern :array alpha-array))
       (alpha-generic (make-instance 'climi::%rgba-pattern :array alpha-array))
       (rect-clip (eikonal.clim:make-rectangle* 2.2 1.7 8.6 6.3))
       (union-clip (eikonal.clim:region-union
                    (eikonal.clim:make-rectangle* 1 1 5 5)
                    (eikonal.clim:make-rectangle* 4 4 9 8))))
  (check-match "不透明 image-pattern 直接复制" opaque opaque-generic 3 4
               :background t)
  (check-match "alpha 合成（透明背景）" alpha alpha-generic 0 0)
  (check-match "alpha 合成（深色背景）" alpha alpha-generic 3 4
               :background t)
  (check-match "alpha + 小数坐标" alpha alpha-generic 3.4 4.6
               :background t)
  (check-match "alpha + 小数坐标 + 矩形裁剪" alpha alpha-generic 3.4 4.6
               :clip rect-clip :background t)
  (check-match "alpha + 负坐标 + 矩形裁剪" alpha alpha-generic -2.3 1.2
               :clip (eikonal.clim:make-rectangle* 0 0 5 5) :background t)
  (check-match "不透明 + 小数坐标 + 矩形裁剪" opaque opaque-generic 2.16 -0.4
               :clip rect-clip :background t)
  (check-match "非矩形裁剪回退到通用逐像素路径" alpha alpha-generic 2.4 2.6
               :clip union-clip :background t))

(defun time-draw (pattern)
  (let ((t0 (get-internal-real-time)))
    (eikonal.clim.raster-image:with-output-to-rgba-pattern
        (stream :width 1000 :height 700)
      (eikonal.clim:draw-pattern* stream pattern 20 20))
    (round (* 1000 (- (get-internal-real-time) t0))
           internal-time-units-per-second)))

(let* ((array (make-pixel-array 954 658 :opaque t))
       (pattern (make-instance 'clime:image-pattern :array array))
       (generic (make-instance 'climi::%rgba-pattern :array array)))
  ;; Warm the canvas/compiler paths before timing the steady-state case.
  (time-draw pattern)
  (time-draw generic)
  (format t "~&@@@ 954x658 不透明：fast=~a ms generic=~a ms~%"
          (time-draw pattern) (time-draw generic)))

(format t "~&@@@ image render fast path：检查数 = ~d，失败数 = ~d~%"
        *checks* *failures*)
(if (zerop *failures*)
    (progn (format t "~&@@@ IMAGE-RENDER-FAST-PATH-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ IMAGE-RENDER-FAST-PATH-FAILED~%") (uiop:quit 1)))
