;;;; eikonal.sketch 的条件：演示代码出错 / 超预算时不把 frame 线程拖死。
(cl:in-package #:eikonal.sketch)

(define-condition sketch-error (error)
  ((sketch :initarg :sketch :initform nil :reader sketch-error-sketch)
   (message :initarg :message :initform "" :reader sketch-error-message))
  (:report (lambda (condition stream)
             (format stream "sketch 错误：~a" (sketch-error-message condition)))))

(define-condition sketch-budget-exceeded (sketch-error)
  ((kind :initarg :kind :initform :shapes :reader sketch-budget-exceeded-kind)
   (limit :initarg :limit :initform nil :reader sketch-budget-exceeded-limit))
  (:report (lambda (condition stream)
             (format stream "sketch 超过每帧预算（~(~a~) ~a）"
                     (sketch-budget-exceeded-kind condition)
                     (sketch-budget-exceeded-limit condition)))))

(defun %sketch-error (sketch format-control &rest arguments)
  (error 'sketch-error
         :sketch sketch
         :message (apply #'format nil format-control arguments)))

(defun %record-failure (sketch condition)
  "把 CONDITION 记进 SKETCH 的 `%failure' 并停播；返回 CONDITION。"
  (setf (sketch-failure sketch)
        (if (typep condition 'sketch-budget-exceeded)
            (princ-to-string condition)
            (format nil "~a" condition)))
  (setf (sketch-running-p sketch) nil
        (sketch-paused-p sketch) nil)
  condition)

;;; ---------------------------------------------------------------------------
;;; 每帧预算
;;; ---------------------------------------------------------------------------
;;;
;;; 一条坏 demo 不能把 frame 线程卡死：形状数超上限、或单帧画得太久，就抛
;;; SKETCH-BUDGET-EXCEEDED；render 捕获后只停这一个对象，把原因写进占位框。

(defparameter *max-shapes-per-frame* 2000
  "一帧最多画多少个形状；超过就停。")

(defparameter *max-frame-seconds* 0.25
  "一帧最多画多久（秒）；超过就停。")

(defvar *shape-count* 0
  "本帧已经画了多少个形状（render 每帧绑成 0）。")

(defvar *frame-start* 0
  "本帧开始的内部实时钟；render 每帧绑。")

(defun %check-frame-budget ()
  (when (> *shape-count* *max-shapes-per-frame*)
    (error 'sketch-budget-exceeded
           :kind :shapes
           :limit *max-shapes-per-frame*
           :message (format nil "超过每帧形状上限 ~d" *max-shapes-per-frame*)))
  (when (plusp *frame-start*)
    (let ((elapsed (/ (- (get-internal-real-time) *frame-start*)
                      (float internal-time-units-per-second 1.0))))
      (when (> elapsed *max-frame-seconds*)
        (error 'sketch-budget-exceeded
               :kind :seconds
               :limit *max-frame-seconds*
               :message (format nil "单帧超过 ~,2f 秒" *max-frame-seconds*))))))

