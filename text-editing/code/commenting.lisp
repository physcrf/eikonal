;;;; commenting.lisp --- Operations for adding and removing comments.
;;;;
;;;; Copyright (C) 2023, 2024 Jan Moringen
;;;;
;;;; Author: Jan Moringen <jmoringe@techfak.uni-bielefeld.de>

(cl:in-package #:eikonal.text.editing)

;;; Line comments

;; 光标特化写成 C:CURSOR 而不是 T：下面还有一条 (C:CURSOR, T) 的块注释方法，CLOS 先比
;; 第一个参数，写 T 的话它永远被块注释那条盖住（实测 "hello" 被注释成 "# hello #"）。
(defmethod comment ((cursor c:cursor) (unit line) (direction t)
                    &key (comment-syntax ";; "))
  (with-cloned-cursor (cursor cursor)
    (back-to-indentation cursor)
    (insert-items cursor comment-syntax)))

(defmethod uncomment ((cursor t) (unit line) (direction t)
                      &key (comment-syntax ";; "))
  ;; 默认还是 ";; "（旧行为）；调用方可以给别的行注释前缀。逐字符比对，遇到第一个
  ;; 不匹配就停 —— 不会把 ";;; foo" 的第三层也吃掉，也不会误删行首的其他字符。
  (with-cloned-cursor (cursor cursor)
    (back-to-indentation cursor)
    (loop for char across comment-syntax
          for item = (item-after-cursor* cursor)
          while (and (characterp item) (char= char item))
          do (delete-item-forward cursor))))

;;; Other units

(defmethod comment ((cursor c:cursor) (unit t) (direction t)
                    &key (comment-syntax "#|"))
  (let ((open   comment-syntax)
        (close  (reverse comment-syntax))
        (first? t))
    (multiple-value-bind (first second mover)
        (ecase direction
          (:forward  (values open  close #'move-item-forward))
          (:backward (values close open  #'move-item-backward)))
      (apply-from-cursor (lambda (cursor item)
                           (declare (ignore item))
                           (when first?
                             (insert-items cursor first)
                             (setf first? nil))
                           (funcall mover cursor))
                         cursor unit direction)
      (insert-items cursor second))))
