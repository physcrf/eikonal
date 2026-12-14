;;;; 一个最小 sketch 演示：正弦摆动的小球。
;;;;
;;;; 用 `eikonal.sketch.user` 包写：形状/画笔/颜色与 *time*/*frame* 都不用限定。
;;;; 只被 demos/wave.eikon 引用；打开文档不会加载它，要 M-x sketch-run-at-point。
(in-package #:eikonal.sketch.user)

(defsketch wave ((width 480) (height 320) (fps 20) (amplitude 80))
  (background (rgb 18 18 24))
  (with-pen (make-pen :fill (rgb 80 200 255) :stroke nil)
    (circle (+ (/ width 2) (* amplitude (sin *time*)))
            (/ height 2)
            40)))
