;;; 命令的调用方式（INVOCATION）：决定调用命令时如何得出实参。
;;; 三个子类分别把数字参数原样传入、按数字参数重复执行、把手势作为参数传入。
(cl:in-package #:eikonal.command)

(defclass invocation ()
  ())

(defclass pass-numeric-argument-as-argument (invocation)
  ())

(defclass repeat-according-to-numeric-argument (invocation)
  ())

(defclass pass-gesture-as-argument (invocation)
  ())

(defgeneric invoke (command invocation gesture numeric-arg numeric-arg-p))

(defmethod invoke (command
                   (invocation pass-numeric-argument-as-argument)
                   gesture
                   numeric-arg
                   numeric-arg-p)
  (declare (ignore gesture numeric-arg-p))
  (invoke-command command (list numeric-arg)))

(defmethod invoke (command
                   (invocation repeat-according-to-numeric-argument)
                   gesture
                   numeric-arg
                   numeric-arg-p)
  (declare (ignore gesture numeric-arg-p))
  (loop repeat numeric-arg
        do (invoke-command command '())))

(defmethod invoke (command
                   (invocation pass-gesture-as-argument)
                   gesture
                   numeric-arg
                   numeric-arg-p)
  (declare (ignore numeric-arg numeric-arg-p))
  (invoke-command command (list gesture)))
