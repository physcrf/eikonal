;;;; 输入：sketch 的鼠标/键盘接口与状态。
;;;;
;;;; SK1.3/SK1.4 的宿主（document surface）负责把窗口事件换算成对象局部坐标，
;;;; 然后调 `SKETCH-DELIVER-*'。这里只做状态更新和到 sketch API 的分发：
;;;; 输入方法里只改状态，不直接画；下一帧 `DRAW' 读状态（和 sketch 一样）。
(cl:in-package #:eikonal.sketch)

(defgeneric on-click (sketch)
  (:documentation "左键在对象上松开。")
  (:method ((sketch sketch)) (declare (ignore sketch)) nil))

(defgeneric on-middle-click (sketch)
  (:documentation "中键在对象上松开。")
  (:method ((sketch sketch)) (declare (ignore sketch)) nil))

(defgeneric on-right-click (sketch)
  (:documentation "右键在对象上松开。")
  (:method ((sketch sketch)) (declare (ignore sketch)) nil))

(defgeneric on-mouse-button (sketch button state x y)
  (:documentation
   "鼠标按钮事件：BUTTON 是 :LEFT/:MIDDLE/:RIGHT，STATE 是 :DOWN/:UP/:MOVE。
默认按 BUTTON/STATE 分发到 ON-MOUSE-LEFT 等。")
  (:method ((sketch sketch) button state x y)
    (declare (ignore sketch))
    (ecase button
      (:left (on-mouse-left sketch state x y))
      (:middle (on-mouse-middle sketch state x y))
      (:right (on-mouse-right sketch state x y)))))

(defgeneric on-mouse-left (sketch state x y)
  (:documentation "左键事件；默认分到 -DOWN / -UP。")
  (:method ((sketch sketch) state x y)
    (ecase state
      (:down (on-mouse-left-down sketch x y))
      (:up (on-mouse-left-up sketch x y))
      (:move nil))))

(defgeneric on-mouse-middle (sketch state x y)
  (:method ((sketch sketch) state x y)
    (ecase state
      (:down (on-mouse-middle-down sketch x y))
      (:up (on-mouse-middle-up sketch x y))
      (:move nil))))

(defgeneric on-mouse-right (sketch state x y)
  (:method ((sketch sketch) state x y)
    (ecase state
      (:down (on-mouse-right-down sketch x y))
      (:up (on-mouse-right-up sketch x y))
      (:move nil))))

(defgeneric on-mouse-left-down (sketch x y)
  (:method ((sketch sketch) x y) (declare (ignore sketch x y)) nil))
(defgeneric on-mouse-left-up (sketch x y)
  (:method ((sketch sketch) x y) (declare (ignore sketch x y)) nil))
(defgeneric on-mouse-middle-down (sketch x y)
  (:method ((sketch sketch) x y) (declare (ignore sketch x y)) nil))
(defgeneric on-mouse-middle-up (sketch x y)
  (:method ((sketch sketch) x y) (declare (ignore sketch x y)) nil))
(defgeneric on-mouse-right-down (sketch x y)
  (:method ((sketch sketch) x y) (declare (ignore sketch x y)) nil))
(defgeneric on-mouse-right-up (sketch x y)
  (:method ((sketch sketch) x y) (declare (ignore sketch x y)) nil))

(defgeneric on-hover (sketch x y)
  (:documentation "未按下时指针在对象上移动。")
  (:method ((sketch sketch) x y) (declare (ignore sketch x y)) nil))

(defgeneric on-enter (sketch)
  (:method ((sketch sketch)) (declare (ignore sketch)) nil))

(defgeneric on-leave (sketch)
  (:method ((sketch sketch)) (declare (ignore sketch)) nil))

(defgeneric on-key (sketch key &key state modifiers)
  (:documentation
   "按键：KEY 是关键字（:A … :LEFT/:RETURN/:F1），STATE 是 :PRESS/:RELEASE，
MODIFIERS 是修饰键关键字表。默认什么也不做。")
  (:method ((sketch sketch) key &key state modifiers)
    (declare (ignore sketch key state modifiers))
    nil))

(defgeneric on-text (sketch character)
  (:documentation "可打印字符输入。")
  (:method ((sketch sketch) character)
    (declare (ignore sketch character))
    nil))

(defun key-down-p (sketch key)
  "KEY 现在是否按着。命令表一次按键只给一个动作，所以只适合点按。"
  (and (sketch-p sketch)
       (gethash key (%keys sketch))))

(defun %specialized-method-p (generic-function sketch)
  "SKETCH 的类上真的有这个方法（不只是基类的默认 NIL 方法）？"
  ; swallow-ok: sketch 方法特化探测回落；输入分发仍走通用路径
  (> (length (ignore-errors
               (compute-applicable-methods generic-function (list sketch))))
     1))

(defun sketch-wants-mouse-p (sketch)
  "对象要不要收鼠标：正在运行，且声明了任意鼠标 handler。"
  (and (sketch-p sketch)
       (sketch-running-p sketch)
       (some (lambda (generic-function)
               (%specialized-method-p generic-function sketch))
             (list #'on-mouse-button #'on-mouse-left #'on-mouse-left-down
                   #'on-mouse-left-up #'on-click #'on-middle-click
                   #'on-right-click))))

(defun sketch-wants-hover-p (sketch)
  "对象要不要收 hover：正在运行，且声明了 ON-HOVER（或进入/离开）。"
  (and (sketch-p sketch)
       (sketch-running-p sketch)
       (some (lambda (generic-function)
               (%specialized-method-p generic-function sketch))
             (list #'on-hover #'on-enter #'on-leave))))

(defun sketch-wants-wheel-p (sketch)
  "对象要不要收滚轮；v1 没有滚轮协议，永远 NIL。"
  (declare (ignore sketch))
  nil)

(defun %enter-hover (sketch)
  (unless (%hover sketch)
    (setf (%hover sketch) t)
    (on-enter sketch)))

(defun %leave-hover (sketch)
  (when (%hover sketch)
    (setf (%hover sketch) nil)
    (on-leave sketch)))

(defun %dispatch-mouse (sketch button state x y)
  (setf (mouse-x sketch) (float x 1.0)
        (mouse-y sketch) (float y 1.0))
  (handler-case (on-mouse-button sketch button state x y)
    (error (condition) (%record-failure sketch condition)))
  (when (eq state :up)
    (handler-case
        (ecase button
          (:left (on-click sketch))
          (:middle (on-middle-click sketch))
          (:right (on-right-click sketch)))
      (error (condition) (%record-failure sketch condition))))
  sketch)

(defun sketch-deliver-mouse-down (sketch x y &key (button :left) modifiers)
  "按下：记状态并送到对象。坐标是对象局部像素、y 向下。"
  (declare (ignore modifiers))
  (setf (pmouse-x sketch) (mouse-x sketch)
        (pmouse-y sketch) (mouse-y sketch)
        (mouse-x sketch) (float x 1.0)
        (mouse-y sketch) (float y 1.0)
        (mouse-down-p sketch) t
        (mouse-button sketch) button)
  (%enter-hover sketch)
  (%dispatch-mouse sketch button :down x y))

(defun sketch-deliver-mouse-move (sketch x y &key (button nil) pressed)
  "移动：按下时发按钮的 :MOVE（拖动）；未按下走 hover。"
  (let ((button (or button (mouse-button sketch))))
    (setf (pmouse-x sketch) (mouse-x sketch)
          (pmouse-y sketch) (mouse-y sketch)
          (mouse-x sketch) (float x 1.0)
          (mouse-y sketch) (float y 1.0))
    (if (or pressed (mouse-down-p sketch))
        (%dispatch-mouse sketch (or button :left) :move x y)
        (progn
          (%enter-hover sketch)
          (handler-case (on-hover sketch x y)
            (error (condition) (%record-failure sketch condition))))))
  sketch)

(defun sketch-deliver-mouse-up (sketch x y &key (button :left) modifiers)
  (declare (ignore modifiers))
  (setf (pmouse-x sketch) (mouse-x sketch)
        (pmouse-y sketch) (mouse-y sketch)
        (mouse-x sketch) (float x 1.0)
        (mouse-y sketch) (float y 1.0)
        (mouse-down-p sketch) nil
        (mouse-button sketch) nil)
  (%dispatch-mouse sketch button :up x y))

(defun sketch-deliver-hover (sketch x y &key inside)
  "指针移动；INSIDE 为 NIL 时发 ON-LEAVE。"
  (if inside
      (progn
        (%enter-hover sketch)
        (setf (pmouse-x sketch) (mouse-x sketch)
              (pmouse-y sketch) (mouse-y sketch)
              (mouse-x sketch) (float x 1.0)
              (mouse-y sketch) (float y 1.0))
        (handler-case (on-hover sketch x y)
          (error (condition) (%record-failure sketch condition))))
      (%leave-hover sketch))
  sketch)

(defun sketch-deliver-key (sketch key &key (state :press) modifiers)
  "按键投递：记下按下状态并调 ON-KEY。"
  (setf (%modifiers sketch) modifiers)
  (when (eq state :press)
    (setf (gethash key (%keys sketch)) t))
  (when (eq state :release)
    (remhash key (%keys sketch)))
  (let ((*modifiers* modifiers))
    (handler-case (on-key sketch key :state state :modifiers modifiers)
      (error (condition) (%record-failure sketch condition))))
  sketch)

(defun sketch-deliver-text (sketch character)
  (handler-case (on-text sketch character)
    (error (condition) (%record-failure sketch condition)))
  sketch)

;;; 宿主用的简名（surface 里读起来短一点）。

(defun sketch-handle-down (sketch x y &key (button :left) modifiers)
  (sketch-deliver-mouse-down sketch x y :button button :modifiers modifiers))

(defun sketch-handle-move (sketch x y &key (button nil) pressed)
  (sketch-deliver-mouse-move sketch x y :button button :pressed pressed))

(defun sketch-handle-up (sketch x y &key (button :left) modifiers)
  (sketch-deliver-mouse-up sketch x y :button button :modifiers modifiers))

(defun sketch-handle-hover (sketch x y &key inside)
  (sketch-deliver-hover sketch x y :inside inside))

(defun sketch-handle-key (sketch key &key (state :press) modifiers)
  (sketch-deliver-key sketch key :state state :modifiers modifiers))

(defun sketch-handle-text (sketch character)
  (sketch-deliver-text sketch character))
