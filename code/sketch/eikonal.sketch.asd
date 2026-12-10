;;;; eikonal.sketch — Processing/sketch 风格演示动画的编程模型，画到 CLIM。
;;;;
;;;; SK1.1：只依赖 eikonal.clim（图元/变换/字体/颜色），不认识 document、
;;;; 不认识 editor；所以同一份 demo 既能在窗口里逐帧画，也能在离屏 raster
;;;; device 或导出录制流上画一帧。
;;;;
;;;; 这里**不是** vydd/sketch 的依赖包装：没有 SDL2/OpenGL、没有事件循环、
;;;; 没有外挂进程。defsketch/setup/update/draw + pen/形状/变换这套 API 重新
;;;; 实现在 CLIM 上；帧时钟由调用方（document surface 的动画 tick）推进。
(defsystem "eikonal.sketch"
  :version "1.0.0"
  :license "BSD"
  :description "Sketch-style animated drawing on CLIM (no SDL2/GL)"
  :depends-on ("eikonal.clim")
  :serial t
  :in-order-to ((test-op (test-op "eikonal.sketch/tests")))
  :components ((:file "packages")
               (:file "conditions")
               (:file "color")
               (:file "pen")
               (:file "matrix")
               (:file "sketch")
               (:file "shapes")
               (:file "input")
               (:file "render")))

(defsystem "eikonal.sketch/tests"
  :version "1.0.0"
  :license "BSD"
  :description "eikonal.sketch: offscreen raster rendering, pens, shapes, budget"
  :depends-on ("eikonal.sketch"
               "eikonal.clim.raster-image"
               "fiveam")
  :components ((:module "test"
                :serial t
                :components ((:file "packages")
                             (:file "sketch"))))
  :perform (test-op (operation component)
             (declare (ignore operation component))
             (unless (uiop:symbol-call :eikonal.sketch.tests :run-sketch-tests)
               (error "sketch tests failed"))))
