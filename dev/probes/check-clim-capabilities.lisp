;;; 审计（手动）：CD1 的 CLIM 2D 设备能力。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load check-clim-capabilities.lisp
;;;
;;; 覆盖：离屏 raster 设备的尺寸/scale/背景/alpha/像素读写/快照、dash、cap、
;;; 嵌套裁剪、文字旋转/缩放/剪切、sheet 变换缓存与 medium 裁剪缓存、录制入口。
;;; 只跑离屏 raster；soft/hw 的同一 medium 语义由 render 层共用。
(cl:in-package #:cl-user)

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(load (merge-pathnames "../checks/support.lisp" *load-truename*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.clim.raster-image" :silent t))

;;; ---------------------------------------------------------------------------
;;; helpers
;;; ---------------------------------------------------------------------------

(defun make-device (&rest options)
  (apply #'eikonal.clim.raster-image:make-raster-device options))

(defun device-pixel-array (device)
  (eikonal.clim.extensions:pattern-array (eikonal.clim:device-image device)))

(defun ink-p (device x y)
  (not (eql (eikonal.clim:device-pixel device x y) #xFFFFFFFF)))

(defun ink-bbox (device)
  "Values x0 y0 x1 y1 ink for a white-background device."
  (let* ((array (device-pixel-array device))
         (height (array-dimension array 0))
         (width (array-dimension array 1))
         (xmin width) (ymin height) (xmax -1) (ymax -1) (ink 0))
    (dotimes (y height)
      (dotimes (x width)
        (unless (= (aref array y x) #xFFFFFFFF)
          (incf ink)
          (setf xmin (min xmin x) xmax (max xmax x)
                ymin (min ymin y) ymax (max ymax y)))))
    (values xmin ymin xmax ymax ink)))

(defun row-runs (device row from to)
  (let ((runs 0) (inside nil))
    (loop for x from from below to
          for on = (ink-p device x row)
          do (unless (eq on inside)
               (setf inside on)
               (when on (incf runs))))
    runs))

(defparameter *style* (eikonal.clim:make-text-style :sans-serif :roman 20))

(defun text-bbox (thunk)
  (let ((device (make-device :width 200 :height 100)))
    (unwind-protect
         (progn
           (funcall thunk (eikonal.clim:device-medium device))
           (ink-bbox device))
      (ignore-errors (eikonal.clim:device-end device)))))

(defvar *capability-sheet-counter* 700000)

(defun make-sheet-tree (child-kind)
  (let* ((port (eikonal.clim:find-port
                :server-path (list :raster :num-pages (incf *capability-sheet-counter*)
                                   :width 100 :height 100)))
         (graft (eikonal.clim:find-graft :port port))
         (top (eikonal.clim.raster-image::make-raster-top-level-sheet port))
         (middle (make-instance 'climi::multiple-child-composite-pane :port port))
         (child (ecase child-kind
                  (:stream (eikonal.clim.raster-image::make-raster-image-stream port))
                  (:pane (make-instance 'eikonal.clim:basic-pane :port port)))))
    (eikonal.clim:sheet-adopt-child top middle)
    (eikonal.clim:sheet-adopt-child middle child)
    (eikonal.clim:sheet-adopt-child graft top)
    (setf (eikonal.clim:sheet-region middle) (eikonal.clim:make-rectangle* 0 0 100 100))
    (setf (eikonal.clim:sheet-region child) (eikonal.clim:make-rectangle* 0 0 100 100))
    (values port top middle child)))

;;; ---------------------------------------------------------------------------
;;; 1. device: size / scale / background / alpha / pixels / snapshot
;;; ---------------------------------------------------------------------------

(let ((device (make-device :width 40 :height 30 :scale 2)))
  (unwind-protect
       (progn
         (check "设备逻辑尺寸" (and (= 40 (eikonal.clim:device-width device))
                                    (= 30 (eikonal.clim:device-height device))))
         (check "设备 scale 与像素尺寸"
                (and (= 2 (eikonal.clim:device-scale device))
                     (= 80 (eikonal.clim:device-pixel-width device))
                     (= 60 (eikonal.clim:device-pixel-height device))))
         (check "默认背景是白色"
                (= #xFFFFFF (logand #xFFFFFF (eikonal.clim:device-pixel device 0 0))))
         (eikonal.clim:draw-rectangle* (eikonal.clim:device-medium device)
                                       5 5 15 15 :filled t :ink eikonal.clim:+black+)
         (check "绘制落在物理像素 10..30"
                (and (zerop (logand #xFFFFFF (eikonal.clim:device-pixel device 20 20)))
                     (= #xFFFFFF (logand #xFFFFFF (eikonal.clim:device-pixel device 2 2)))))
         (check "device-pixel 可写"
                (progn (setf (eikonal.clim:device-pixel device 1 1) #xFFFF0000)
                       (= #xFFFF0000 (eikonal.clim:device-pixel device 1 1))))
         (let ((image (eikonal.clim:device-end device)))
           (check "device-end 返回稳定快照"
                  (and (= 80 (eikonal.clim:pattern-width image))
                       (= 60 (eikonal.clim:pattern-height image))))))
    (ignore-errors (eikonal.clim:device-end device))))

(let ((device (make-device :width 8 :height 8
                           :background eikonal.clim:+transparent-ink+)))
  (check "透明背景 alpha = 0"
         (zerop (ldb (byte 8 24) (eikonal.clim:device-pixel device 0 0))))
  (eikonal.clim:draw-rectangle* (eikonal.clim:device-medium device)
                                2 2 4 4 :filled t :ink eikonal.clim:+black+)
  (check "透明底上绘制的像素 alpha = 255"
         (= 255 (ldb (byte 8 24) (eikonal.clim:device-pixel device 3 3))))
  (ignore-errors (eikonal.clim:device-end device)))

;;; ---------------------------------------------------------------------------
;;; 2. line styles: dash / caps
;;; ---------------------------------------------------------------------------

(let ((device (make-device :width 200 :height 20)))
  (eikonal.clim:draw-line* (eikonal.clim:device-medium device) 5 10 195 10
                           :line-style (eikonal.clim:make-line-style
                                        :thickness 2 :dashes '(8 8)))
  (check "dash 切分 >3 段" (> (row-runs device 10 0 200) 3)
         (format nil "~d" (row-runs device 10 0 200)))
  (check "dash 墨量短于整线"
         (< (loop for x below 200 count (ink-p device x 10)) 190))
  (ignore-errors (eikonal.clim:device-end device)))

(flet ((cap-extent (cap)
         (let ((device (make-device :width 100 :height 40)))
           (unwind-protect
                (progn
                  (eikonal.clim:draw-line* (eikonal.clim:device-medium device) 30 20 70 20
                                           :line-style (eikonal.clim:make-line-style
                                                        :thickness 12 :cap-shape cap))
                  (ink-bbox device))
             (ignore-errors (eikonal.clim:device-end device))))))
  (multiple-value-bind (bx0 by0 bx1 by1 bink) (cap-extent :butt)
    (declare (ignore by0 by1))
    (multiple-value-bind (rx0 ry0 rx1 ry1 rink) (cap-extent :round)
      (declare (ignore ry0 ry1))
      (check "round cap 两端都超出 butt"
             (and (plusp bink) (plusp rink)
                  (> bx0 rx0) (< bx1 rx1))
             (format nil "butt=~a..~a round=~a..~a" bx0 bx1 rx0 rx1)))))

;;; ---------------------------------------------------------------------------
;;; 3. nested clipping
;;; ---------------------------------------------------------------------------

(let* ((device (make-device :width 100 :height 100))
       (medium (eikonal.clim:device-medium device)))
  (eikonal.clim:with-drawing-options
      (medium :clipping-region (eikonal.clim:make-rectangle* 0 0 100 100))
    (eikonal.clim:with-drawing-options
        (medium :clipping-region (eikonal.clim:make-rectangle* 20 20 60 60))
      (eikonal.clim:draw-rectangle* medium 0 0 100 100
                                    :filled t :ink eikonal.clim:+black+)))
  (check "嵌套裁剪只保留内层"
         (and (not (ink-p device 5 5))
              (ink-p device 40 40)))
  (ignore-errors (eikonal.clim:device-end device)))

;;; ---------------------------------------------------------------------------
;;; 4. text: affine transformations
;;; ---------------------------------------------------------------------------

(multiple-value-bind (px0 py0 px1 py1 pink)
    (text-bbox (lambda (m)
                 (eikonal.clim:draw-text* m "Ag" 10 60 :text-style *style*)))
  (declare (ignore py0 py1))
  (multiple-value-bind (sx0 sy0 sx1 sy1 sink)
      (text-bbox (lambda (m)
                   (eikonal.clim:with-drawing-options
                       (m :transformation
                          (eikonal.clim:make-scaling-transformation 1.5 1.5))
                     (eikonal.clim:draw-text* m "Ag" 10 60 :transform-glyphs t
                                              :text-style *style*))))
    (declare (ignore sy0 sy1))
    (let ((ratio (/ (float (- sx1 sx0)) (max 1 (- px1 px0)))))
      (check "文字 1.5× 缩放" (and (plusp pink) (plusp sink) (<= 1.25 ratio 1.9))
             (format nil "ratio=~,3f" ratio)))))

(multiple-value-bind (px0 py0 px1 py1 pink)
    (text-bbox (lambda (m)
                 (eikonal.clim:draw-text* m "A" 10 60 :text-style *style*)))
  (declare (ignore py0 py1))
  (multiple-value-bind (sx0 sy0 sx1 sy1 sink)
      (text-bbox (lambda (m)
                   (eikonal.clim:with-drawing-options
                       (m :transformation
                          (eikonal.clim:make-3-point-transformation*
                           0 0 1 0 0 1 0 0 1 0 0.35 1))
                     (eikonal.clim:draw-text* m "A" 10 60 :transform-glyphs t
                                              :text-style *style*))))
    (declare (ignore sy0 sy1))
    (check "文字 3pt 剪切变宽"
           (and (plusp pink) (plusp sink) (> (- sx1 sx0) (- px1 px0)))
           (format nil "plain=~a sheared=~a" (- px1 px0) (- sx1 sx0)))))

(multiple-value-bind (px0 py0 px1 py1 pink)
    (text-bbox (lambda (m)
                 (eikonal.clim:draw-text* m "AAAA" 10 80 :text-style *style*)))
  (declare (ignore px0 py0 pink))
  (multiple-value-bind (rx0 ry0 rx1 ry1 rink)
      (text-bbox (lambda (m)
                   (eikonal.clim:draw-text* m "AAAA" 10 80
                                            :toward-x 40 :toward-y 50
                                            :transform-glyphs t :text-style *style*)))
    (declare (ignore rx0 ry0))
    (check "文字旋转后变高" (and (plusp rink) (> (- ry1 ry0) (- py1 py0)))
           (format nil "plain-h=~a rotated-h=~a" (- py1 py0) (- ry1 ry0)))))

;;; ---------------------------------------------------------------------------
;;; 5. sheet/medium caches
;;; ---------------------------------------------------------------------------

(multiple-value-bind (port top middle child) (make-sheet-tree :stream)
  (unwind-protect
       (progn
         (setf (eikonal.clim:sheet-transformation child)
               (eikonal.clim:make-translation-transformation 10 20))
         (check "子 sheet device transform 初值"
                (multiple-value-bind (x y)
                    (eikonal.clim:transform-position
                     (eikonal.clim:sheet-device-transformation child) 0 0)
                  (and (= 10 x) (= 20 y))))
         (setf (eikonal.clim:sheet-transformation middle)
               (eikonal.clim:make-scaling-transformation 2 2))
         (check "父 sheet 移动后缓存失效"
                (multiple-value-bind (x y)
                    (eikonal.clim:transform-position
                     (eikonal.clim:sheet-device-transformation child) 0 0)
                  (and (= 20 x) (= 40 y)))))
    (ignore-errors (eikonal.clim:destroy-port port))))

(multiple-value-bind (port top middle child) (make-sheet-tree :pane)
  (declare (ignore top))
  (unwind-protect
       (progn
         (eikonal.clim:with-sheet-medium (medium child)
           (setf (eikonal.clim:medium-clipping-region medium)
                 (eikonal.clim:make-rectangle* 0 0 10 10))
           (eikonal.clim:sheet-device-region child)
           (setf (eikonal.clim:medium-clipping-region medium)
                 (eikonal.clim:make-rectangle* 0 0 50 50))
           (check "medium clip 改变后 device region 失效"
                  (eikonal.clim:region-contains-position-p
                   (eikonal.clim:sheet-device-region child) 40 40))))
    (ignore-errors (eikonal.clim:destroy-port port))))

;;; ---------------------------------------------------------------------------
;;; 6. recording is explicitly unsupported (WP6 contract)
;;; ---------------------------------------------------------------------------

(let ((device (make-device :width 4 :height 4)))
  (check "device-recording-p 默认 nil" (null (eikonal.clim:device-recording-p device)))
  (check "device-start-recording 显式报 unsupported"
         (handler-case
             (progn (eikonal.clim:device-start-recording device) nil)
           (eikonal.clim:device-recording-unsupported () t)))
  (ignore-errors (eikonal.clim:device-end device)))

(let ((ok (report-audit :label "CLIM 设备能力")))
  (finish-output)
  (uiop:quit (if ok 0 1)))
