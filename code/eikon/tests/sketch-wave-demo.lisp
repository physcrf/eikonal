;;;; SK1.2 的测试用演示：一个正弦摆动的小球。
;;;;
;;;; 只用于 eikonal.eikon 的 sketch 对象探针；真实演示写法见
;;;; documentation/eikon-mode.md 的 sketch 一节。
(in-package #:eikonal.sketch.user)

(defsketch wave ((width 480) (height 320) (fps 20)
                  (amplitude 80))
  (background (rgb 18 18 24))
  (with-pen (make-pen :fill (rgb 80 200 255) :stroke nil)
    (circle (+ (/ width 2) (* amplitude (sin *time*)))
            (/ height 2)
            40)))
