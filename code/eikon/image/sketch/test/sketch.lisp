;;;; SK1.1 的离屏测试：用 raster device 画一帧，断言尺寸和关键像素。
;;;; 不需要窗口，也不加载 editor/document。
(cl:in-package #:eikonal.sketch.tests)

;;; 颜色辅助

(defun pixel (device x y)
  "DEVICE 在物理像素 (X, Y) 的 #xRRGGBB。"
  (logand #xFFFFFF (clim:device-pixel device x y)))

(defun pixel-alpha (device x y)
  (ldb (byte 8 24) (clim:device-pixel device x y)))

(defun red-p (value)
  (and (= (ldb (byte 8 16) value) #xFF)
       (= (ldb (byte 8 8) value) 0)
       (= (ldb (byte 8 0) value) 0)))

(defun white-p (value)
  (= value #xFFFFFF))

(defmacro with-frame ((device sketch-form &key (width 40) (height 30)) &body body)
  "造一块 WIDTH×HEIGHT 的离屏设备，把 SKETCH-FORM 画进去，再跑 BODY。"
  (let ((object (gensym "SKETCH")))
    `(let* ((,object ,sketch-form)
            (,device (raster:make-raster-device :width ,width :height ,height)))
       (unwind-protect
            (progn
              (sketch:render-sketch-frame ,object (clim:device-medium ,device)
                                           0 0 ,width ,height)
              (clim:device-finish-output ,device)
              ,@body)
         (unless (raster:raster-device-finished-p ,device)
           ; swallow-ok: 测试辅助清理/teardown 或测试探针诊断回落；测试断言结果已确定
           (ignore-errors (clim:device-end ,device)))))))

;;; 测试用的演示

(sketch:defsketch solid-rect ((width 40) (height 30) (fps 20))
  (sketch:background (sketch:rgb 255 255 255))
  (sketch:with-pen (sketch:make-pen :fill (sketch:rgb 255 0 0) :stroke nil)
    (sketch:rect 5 5 20 10)))

(sketch:defsketch translated-rect ((width 40) (height 30))
  (sketch:background (sketch:rgb 255 255 255))
  (sketch:with-pen (sketch:make-pen :fill (sketch:rgb 255 0 0) :stroke nil)
    (sketch:with-translation (10 10)
      (sketch:rect 0 0 10 10))))

(sketch:defsketch stroked-circle ((width 40) (height 30))
  (sketch:background (sketch:rgb 255 255 255))
  (sketch:with-pen (sketch:make-pen :fill nil :stroke (sketch:rgb 0 0 0)
                                    :weight 2)
    (sketch:circle 20 15 8)))

(sketch:defsketch shapes-demo ((width 60) (height 40))
  (sketch:background (sketch:rgb 255 255 255))
  (sketch:with-pen (sketch:make-pen :fill (sketch:rgb 0 0 255) :stroke nil)
    (sketch:ellipse 15 15 8 4)
    (sketch:polygon '(30 10 40 10 35 20))
    (sketch:ngon 50 12 6 4))
  (sketch:with-pen (sketch:make-pen :fill nil :stroke (sketch:rgb 0 0 0))
    (sketch:polyline '(5 30 15 35 25 30))
    (sketch:line 30 30 55 35)))

(sketch:defsketch pen-sketch ((width 20) (height 20))
  (sketch:background (sketch:rgb 255 255 255))
  (sketch:with-pen (sketch:make-pen :fill (sketch:rgb 255 0 0) :stroke nil)
    (sketch:rect 0 0 10 10))
  (sketch:with-fill (sketch:rgb 0 255 0)
    (sketch:rect 10 0 10 10))
  (sketch:no-fill
    (sketch:with-pen (sketch:make-pen :stroke (sketch:rgb 0 0 0) :weight 3)
      (sketch:line 0 18 20 18))))

(sketch:defsketch text-sketch ((width 40) (height 20))
  (sketch:background (sketch:rgb 255 255 255))
  (sketch:with-pen (sketch:make-pen :fill (sketch:rgb 0 0 0))
    (sketch:text "H" 2 15)))

(sketch:defsketch counting-sketch ((width 20) (height 20))
  (sketch:background (sketch:rgb 255 255 255)))

(defvar *setup-count* 0)
(defvar *update-count* 0)

(sketch:defsketch lifecycle-sketch ((width 20) (height 20))
  (sketch:background (sketch:rgb 255 255 255)))

(defmethod sketch:setup ((sketch lifecycle-sketch))
  (declare (ignore sketch))
  (incf *setup-count*))

(defmethod sketch:update ((sketch lifecycle-sketch))
  (declare (ignore sketch))
  (incf *update-count*))

(sketch:defsketch hungry-sketch ((width 20) (height 20))
  (sketch:background (sketch:rgb 255 255 255))
  (loop repeat 3000
        do (sketch:rect 0 0 1 1)))

(sketch:defsketch failing-sketch ((width 20) (height 20))
  (sketch:background (sketch:rgb 255 255 255))
  (error "demo 坏了"))

;;; ---------------------------------------------------------------------------
;;; 测试
;;; ---------------------------------------------------------------------------

(def-suite sketch-tests :description "eikonal.sketch")

(in-suite sketch-tests)

(test defsketch-bindings
  "绑定生成槽/默认值；make-instance 能覆盖。"
  (let ((object (make-instance 'solid-rect)))
    (is (sketch:sketch-p object))
    (is (= 40 (sketch:sketch-width object)))
    (is (= 30 (sketch:sketch-height object)))
    (is (= 20 (sketch:sketch-fps object)))
    (let ((wider (make-instance 'solid-rect :width 80 :height 60 :fps 10)))
      (is (= 80 (sketch:sketch-width wider)))
      (is (= 60 (sketch:sketch-height wider)))
      (is (= 10 (sketch:sketch-fps wider))))
    (is (= 0 (sketch:sketch-frame object)))
    (is (null (sketch:sketch-running-p object)))
    (is (null (sketch:sketch-failure object)))))

(test render-background-clear
  "每帧先擦底：没画到的地方是背景色，画到的是填充色。"
  (with-frame (device (make-instance 'solid-rect))
    (is (white-p (pixel device 0 0)))
    (is (white-p (pixel device 39 29)))
    (is (red-p (pixel device 15 10)))
    (is (= 255 (pixel-alpha device 15 10)))))

(test render-translation
  "with-translation 平移局部坐标。"
  (with-frame (device (make-instance 'translated-rect))
    (is (white-p (pixel device 3 3)))
    (is (red-p (pixel device 12 12)))
    (is (red-p (pixel device 19 19)))
    (is (white-p (pixel device 21 21)))))

(test render-stroke-only
  "no-fill 的圆只在边缘上色，圆心仍是背景。"
  (with-frame (device (make-instance 'stroked-circle))
    (is (white-p (pixel device 20 15)))
    (let ((ring 0))
      (dotimes (x 40)
        (unless (white-p (pixel device x 15))
          (incf ring)))
      ;; 一条水平线穿过圆，左右两段边各占几个像素，远少于整个直径。
      (is (plusp ring))
      (is (< ring 20)))))

(test render-shapes
  "椭圆/多边形/正多边形/折线/线都画得出来。"
  (with-frame (device (make-instance 'shapes-demo)
                      :width 60 :height 40)
    (is (not (white-p (pixel device 15 15))))
    (is (not (white-p (pixel device 35 13))))
    (is (not (white-p (pixel device 50 12))))
    (is (not (white-p (pixel device 15 34))))
    (let ((line-pixels 0))
      (loop for x from 30 to 55
            do (unless (white-p (pixel device x (round (+ 30 (* 5 (/ (- x 30) 25))))))
                 (incf line-pixels)))
      (is (plusp line-pixels)))))

(test render-pen-semantics
  "make-pen / with-fill / no-fill 的填充与描边。"
  (with-frame (device (make-instance 'pen-sketch) :width 20 :height 20)
    (is (red-p (pixel device 5 5)))
    (is (= #x00FF00 (pixel device 15 5)))
    (is (white-p (pixel device 5 12)))
    (is (not (white-p (pixel device 10 18))))))

(test render-text
  "text 在基线上画；有像素被涂黑。"
  (with-frame (device (make-instance 'text-sketch) :width 40 :height 20)
    (let ((painted 0))
      (dotimes (y 20)
        (dotimes (x 40)
          (unless (white-p (pixel device x y))
            (incf painted))))
      (is (plusp painted)))))

(test tick-advances-once
  "tick 一帧只前进一帧，时间/帧号一致；暂停不动。"
  (let ((object (make-instance 'counting-sketch)))
    (setf (sketch:sketch-running-p object) t)
    (sketch:sketch-tick object)
    (is (= 1 (sketch:sketch-frame object)))
    (is (plusp (sketch:sketch-time object)))
    (is (plusp (sketch:sketch-delta object)))
    (sketch:sketch-pause object)
    (sketch:sketch-tick object)
    (is (= 1 (sketch:sketch-frame object)))
    (sketch:sketch-resume object)
    (sketch:sketch-tick object)
    (is (= 2 (sketch:sketch-frame object)))
    (sketch:sketch-reset object)
    (is (= 0 (sketch:sketch-frame object)))
    (is (< (sketch:sketch-time object) 1d-9))))

(test setup-and-update-lifecycle
  "setup 只跑一次；update 每 tick 一次。"
  (let ((*setup-count* 0)
        (*update-count* 0)
        (object (make-instance 'lifecycle-sketch)))
    (with-frame (device object :width 20 :height 20)
      (is (= 1 *setup-count*)))
    (with-frame (device object :width 20 :height 20)
      (is (= 1 *setup-count*)))
    (setf (sketch:sketch-running-p object) t)
    (sketch:sketch-tick object)
    (sketch:sketch-tick object)
    (is (= 2 *update-count*))))

(test shape-budget
  "形状数超上限：停播、记原因、画占位，不把进程拖死。"
  (let ((object (make-instance 'hungry-sketch)))
    (setf (sketch:sketch-running-p object) t)
    (with-frame (device object :width 20 :height 20)
      (is (not (null (sketch:sketch-failure object))))
      (is (null (sketch:sketch-running-p object))))))

(test draw-error-becomes-failure
  "draw 里报错：停播、记原因，下一帧画占位。"
  (let ((object (make-instance 'failing-sketch)))
    (setf (sketch:sketch-running-p object) t)
    (with-frame (device object :width 20 :height 20)
      (is (search "demo 坏了" (sketch:sketch-failure object)))
      (is (null (sketch:sketch-running-p object))))))

(test image-pattern-size
  "CLIM pattern 有固有尺寸。"
  (let ((device (raster:make-raster-device :width 10 :height 12)))
    (unwind-protect
         (multiple-value-bind (width height)
             (sketch:sketch-image-size (clim:device-image device))
           (is (= 10 width))
           (is (= 12 height)))
      ; swallow-ok: 测试辅助清理/teardown 或测试探针诊断回落；测试断言结果已确定
      (ignore-errors (clim:device-end device))))
  (is (null (sketch:sketch-image-size 42))))

(defun run-sketch-tests ()
  "跑 eikonal.sketch 套件；全绿返回 T。"
  (let ((results (run 'sketch-tests)))
    (fiveam:explain! results)
    (fiveam:results-status results)))
