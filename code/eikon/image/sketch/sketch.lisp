;;;; SKETCH：一帧的状态、生命周期与帧时钟。
;;;;
;;;; 帧时钟由宿主推进：document surface 的动画 tick 对可见对象调
;;;; `SKETCH-TICK'（update 一步 + 帧号/时间前进），随后 `DRAW-INLINE-OBJECT'
;;;; 调 `RENDER-SKETCH-FRAME' 只画当前帧。分开的原因：frame-token 会被绘制、
;;;; 登记、调度多次读取，推进放在 token 里会一帧多步。
(cl:in-package #:eikonal.sketch)

(defclass sketch ()
  ((width :initarg :width :initform 480 :accessor sketch-width)
   (height :initarg :height :initform 320 :accessor sketch-height)
   (fps :initarg :fps :initform 20 :accessor sketch-fps)
   (deterministic :initarg :deterministic :initform nil
                  :accessor sketch-deterministic-p)
   (params :initarg :params :initform nil :accessor sketch-params)
   ;; 帧状态
   (%frame :initform 0 :accessor sketch-frame)
   (%time :initform 0.0d0 :accessor sketch-time)
   (%delta :initform 0.0d0 :accessor sketch-delta)
   (%prepared :initform nil :accessor sketch-prepared-p)
   (%running :initform nil :accessor sketch-running-p)
   (%paused :initform nil :accessor sketch-paused-p)
   (%failure :initform nil :accessor sketch-failure)
   (%last-tick :initform 0 :accessor %last-tick)
   (%render-width :initform 0 :accessor sketch-render-width)
   (%render-height :initform 0 :accessor sketch-render-height)
   (%clear-ink :initarg :background :initform clim:+white+
               :accessor sketch-clear-ink)
   (%random-state :initform (make-random-state t)
                  :accessor sketch-random-state)
   ;; 输入状态（SK1.3/SK1.4 的宿主填）
   (%mouse-x :initform 0.0 :accessor mouse-x)
   (%mouse-y :initform 0.0 :accessor mouse-y)
   (%pmouse-x :initform 0.0 :accessor pmouse-x)
   (%pmouse-y :initform 0.0 :accessor pmouse-y)
   (%mouse-down :initform nil :accessor mouse-down-p)
   (%mouse-button :initform nil :accessor mouse-button)
   (%keys :initform (make-hash-table :test #'eq) :reader %keys)
   (%modifiers :initform nil :accessor %modifiers)
   (%hover :initform nil :accessor %hover))
  (:documentation
   "一句演示的最小状态：盒子尺寸、帧号/时间、运行/暂停/失败，与输入状态。
子类由 DEFSKETCH 生成，body 是 DRAW 方法。"))

(defmethod sketch-p ((object t)) nil)
(defmethod sketch-p ((object sketch)) t)

(defgeneric setup (sketch)
  (:documentation "第一次绘制之前跑一次；默认什么也不做。")
  (:method ((sketch sketch)) (declare (ignore sketch)) nil))

(defgeneric update (sketch)
  (:documentation "每帧绘制之前走一步；默认什么也不做。")
  (:method ((sketch sketch)) (declare (ignore sketch)) nil))

(defgeneric draw (sketch)
  (:documentation "把当前帧画到 `*STREAM*'；DEFSKETCH 的 body 就是它的方法。")
  (:method ((sketch sketch)) (declare (ignore sketch)) nil))

;;; ---------------------------------------------------------------------------
;;; 帧内的动态变量
;;; ---------------------------------------------------------------------------

(defvar *sketch* nil "正在画的演示。")
(defvar *frame* 0 "当前帧号（= 对象自己的 `SKETCH-FRAME'）。")
(defvar *time* 0.0d0 "从开始播放到当前帧的秒数。")
(defvar *delta* 0.0d0 "上一帧到这一帧的秒数。")
(defvar *stream* nil "正在画的 CLIM stream/medium。")
(defvar *canvas-width* 0 "当前盒宽（像素）。")
(defvar *canvas-height* 0 "当前盒高（像素）。")
(defvar *modifiers* nil "当前按键的修饰键关键字表。")

;;; ---------------------------------------------------------------------------
;;; 生命周期
;;; ---------------------------------------------------------------------------

(defun sketch-prepare (sketch)
  "跑一次 SETUP；失败记进 `%failure'，不让宿主崩。"
  (unless (sketch-prepared-p sketch)
    (setf (sketch-prepared-p sketch) t)
    (handler-case (setup sketch)
      (error (condition)
        (%record-failure sketch condition))))
  sketch)

(defun sketch-reset (sketch)
  "回到第 0 帧，重跑 SETUP，并继续播放。"
  (setf (sketch-frame sketch) 0
        (sketch-time sketch) 0.0d0
        (sketch-delta sketch) 0.0d0
        (sketch-prepared-p sketch) nil
        (sketch-failure sketch) nil
        (sketch-paused-p sketch) nil
        (sketch-running-p sketch) t
        (%last-tick sketch) (get-internal-real-time)
        (sketch-random-state sketch) (make-random-state t))
  (sketch-prepare sketch)
  sketch)

(defun sketch-pause (sketch)
  "暂停自动推进；鼠标/键盘仍然响应，点一下只重画一帧。"
  (setf (sketch-paused-p sketch) t)
  sketch)

(defun sketch-resume (sketch)
  (when (sketch-running-p sketch)
    (setf (sketch-paused-p sketch) nil
          (%last-tick sketch) (get-internal-real-time)))
  sketch)

(defun sketch-clear-failure (sketch)
  (setf (sketch-failure sketch) nil)
  sketch)

(defun sketch-set-params (sketch params)
  "把 PARAMS（plist）用 INITIALIZE-INSTANCE 的 initarg 语义设进 SKETCH。
只设对象类真的收的 initarg；不执行代码。"
  (loop for (key value) on params by #'cddr
        when (keywordp key)
          ; swallow-ok: sketch 参数按 initarg 设置，未知/不可设参数被忽略；草图数据不受影响
          do (ignore-errors
               (reinitialize-instance sketch key value)))
  sketch)

(defun sketch-tick (sketch)
  "推进一帧：时间/帧号前进，跑 UPDATE。返回帧号。

暂停/停播/失败时不动；宿主仍然可以画当前帧。"
  (when (and (sketch-running-p sketch)
             (not (sketch-paused-p sketch))
             (null (sketch-failure sketch)))
    (let* ((now (get-internal-real-time))
           (units (float internal-time-units-per-second 1.0))
           (delta (/ (- now (%last-tick sketch)) units)))
      (setf (%last-tick sketch) now)
      ;; 卡顿后不要一次跳几十帧（导出/重排会暂停帧线程）。
      (setf delta (max 0.0 (min delta 0.25)))
      (setf (sketch-delta sketch) delta)
      (incf (sketch-time sketch) delta)
      (incf (sketch-frame sketch))
      (let ((*sketch* sketch)
            (*frame* (sketch-frame sketch))
            (*time* (sketch-time sketch))
            (*delta* delta))
        (handler-case (update sketch)
          (sketch-budget-exceeded (condition)
            (%record-failure sketch condition))
          (error (condition)
            (%record-failure sketch condition))))))
  (sketch-frame sketch))

;;; ---------------------------------------------------------------------------
;;; DEFSKETCH
;;; ---------------------------------------------------------------------------

(defparameter +sketch-base-slot-names+
  '(width height fps deterministic params background)
  "这些槽在 SKETCH 基类上；DEFSKETCH 的绑定只改默认值，不重新定义槽。")

(defun %base-slot-symbol (name)
  "NAME 按名字匹配基类槽时返回 EIKONAL.SKETCH 里的那个符号；否则 NIL。
按名字而不是 EQ：DEFSKETCH 的绑定符号在调用者的包里。"
  (find (symbol-name name) +sketch-base-slot-names+
        :test #'string-equal :key #'symbol-name))

(defstruct (sketch-binding (:constructor %make-sketch-binding (name initform initform-p)))
  (name nil)
  (initform nil)
  (initform-p nil))

(defun %parse-sketch-bindings (bindings)
  (mapcar (lambda (binding)
            (unless (and (consp binding) (symbolp (first binding)))
              (%sketch-error nil "DEFSKETCH 的绑定必须是 (名字 初值)，得到 ~s"
                             binding))
            (let ((name (first binding))
                  (rest (rest binding)))
              (unless (<= (length rest) 1)
                (%sketch-error nil "DEFSKETCH 绑定 ~s 最多一个初值" binding))
              (%make-sketch-binding name
                                    (first rest)
                                    (not (null rest)))))
          bindings))

(defmacro defsketch (name bindings &body body)
  "定义一个 sketch 类；BODY 是每帧的 DRAW。

    (defsketch wave ((width 480) (height 320) (fps 20) (amplitude 80))
      (background (rgb 18 18 24))
      (circle (+ (/ width 2) (* amplitude (sin *time*))) (/ height 2) 40))

BODY 里的未加括号的名字（WIDTH/AMPLITUDE…）是实例槽的 lexical 绑定。
基类已有的槽（width/height/fps/deterministic/params/background）只改
:default-initargs，不重新定义；其余绑定生成带 :initarg 的普通槽。"
  (unless (and (symbolp name) name)
    (%sketch-error nil "DEFSKETCH 的名字必须是符号，得到 ~s" name))
  (let ((parsed (%parse-sketch-bindings bindings))
        (slots '())
        (defaults '())
        (slot-names '()))
    (dolist (binding parsed)
      (let* ((name (sketch-binding-name binding))
             (base (%base-slot-symbol name)))
        (if base
            (progn
              ;; WITH-SLOTS 用调用者的符号当变量名、绑定基类那个槽：
              ;; (WIDTH BASE-WIDTH)，body 里裸写 WIDTH 才解析得到。
              (push (list name base) slot-names)
              (when (sketch-binding-initform-p binding)
                (push (intern (symbol-name base) :keyword) defaults)
                (push (sketch-binding-initform binding) defaults)))
            (progn
              (push name slot-names)
              (push `(,name
                      :initarg ,(intern (symbol-name name) :keyword)
                      :initform ,(sketch-binding-initform binding)
                      :accessor ,name)
                    slots)))))
    `(progn
       (defclass ,name (sketch)
         ,(nreverse slots)
         (:default-initargs ,@(nreverse defaults)))
       (defmethod draw ((sketch ,name))
         (with-slots ,(nreverse slot-names) sketch
           ,@body))
       ',name)))
