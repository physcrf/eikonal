;;; SK1.1：eikonal.sketch 的离屏套件（raster device；不开窗、不加载 editor）。
;;;
;;;   make 没有对应目标；手动跑：
;;;   sbcl --non-interactive --load dev/probes/check-sketch.lisp
;;;
;;; 断言：defsketch 绑定/默认值、背景擦除、笔的填充/描边、变换、椭圆/多边形/
;;; 正多边形/折线/线、文本、帧时钟（tick/暂停/复位）、setup/update 次数、
;;; 形状预算、draw 异常变失败、CLIM pattern 尺寸。数字以输出为准。
(cl:in-package #:cl-user)

(defparameter *probe-start* (get-internal-real-time))

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.sketch/tests" :silent t))

(let ((ok (eikonal.sketch.tests:run-sketch-tests)))
  (format t "~&@@@ eikonal.sketch 套件：~a（~d ms）~%"
          (if ok "OK" "FAILED")
          (round (* 1000.0 (/ (- (get-internal-real-time) *probe-start*)
                              internal-time-units-per-second))))
  (uiop:quit (if ok 0 1)))
