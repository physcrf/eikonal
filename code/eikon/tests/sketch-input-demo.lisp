;;;; SK1.3/SK1.4 的测试用演示：鼠标/键盘输入都记到 cl-user 的日志里。
(in-package #:eikonal.sketch.user)

(defvar cl-user::*sketch-input-log* '())

(defsketch input-demo ((width 100) (height 60))
  (background (rgb 255 255 255))
  (with-pen (make-pen :fill (rgb 30 120 220) :stroke nil)
    (rect 10 10 30 20)))

(defmethod on-click ((sketch input-demo))
  (declare (ignore sketch))
  (push :click cl-user::*sketch-input-log*))

(defmethod on-mouse-left ((sketch input-demo) state x y)
  (declare (ignore sketch))
  (push (list :mouse-left state x y) cl-user::*sketch-input-log*))

(defmethod on-key ((sketch input-demo) key &key state modifiers)
  (declare (ignore sketch))
  (push (list :key key state modifiers) cl-user::*sketch-input-log*))

(defmethod on-text ((sketch input-demo) character)
  (declare (ignore sketch))
  (push (list :text character) cl-user::*sketch-input-log*))
