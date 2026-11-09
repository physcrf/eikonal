;;;; deletion.lisp --- Operations for deleting items.
;;;;
;;;; Copyright (C) 2023, 2024 Jan Moringen
;;;;
;;;; Author: Jan Moringen <jmoringe@techfak.uni-bielefeld.de>

(cl:in-package #:eikonal.text.editing)

;;; `delete' methods for units and directions

(macrolet ((define (direction deleter)
             `(defmethod delete ((cursor    t)
                                 (unit      t)
                                 (direction (eql ,direction)))
                (flet ((delete-one (cursor item)
                         (declare (ignore item))
                         (,deleter cursor)))
                  (declare (dynamic-extent #'delete-one))
                  (apply-from-cursor #'delete-one cursor unit direction)))))
  (define :forward  delete-item-forward)
  (define :backward delete-item-backward))

(defmethod delete ((cursor    t)
                   (unit      semi-line)
                   (direction (eql :forward)))
  ;; At the end of the line. join the line of CURSOR and the next
  ;; line.
  (if (cursor-end-of-line-p cursor)
      (delete-item-forward cursor)
      (call-next-method)))

(defmethod delete ((cursor    t)
                   (unit      semi-line)
                   (direction (eql :backward)))
  ;; At the beginning of the line, join the previous line and the line
  ;; of CURSOR.
  (if (cursor-beginning-of-line-p cursor)
      (delete-item-backward cursor)
      (call-next-method)))

;;; Some of the prose units have complicated predicates that wouldn't
;;; work if predicate calls were interleaved with deleting items.
(macrolet ((define (direction deleter)
             `(defmethod delete ((cursor    t)
                                 (unit      prose-unit)
                                 (direction (eql ,direction)))
                (with-cloned-cursor (end-cursor cursor)
                  (move end-cursor unit direction)
                  (,deleter cursor end-cursor)))))
  (define :forward  delete-range-forward)
  (define :backward delete-range-backward))

;;; Specialized operations

(defun delete-whitespace-forward (cursor)
  (apply-at-cursor-until
   (lambda (cursor item)
     (declare (ignore item))
     (delete-item-forward cursor))
   cursor #'cursor-end-of-line-p #'not-whitespace-p #'cursor-item-after))

(defun delete-whitespace-backward (cursor)
  (apply-at-cursor-until
   (lambda (cursor item)
     (declare (ignore item))
     (delete-item-backward cursor))
   cursor #'cursor-beginning-of-line-p #'not-whitespace-p #'cursor-item-before))

(defmethod delete-indentation ((cursor t))
  ;; Join current and previous lines.
  (move-cursor-to-line cursor (cursor-line-number cursor) 0)
  (unless (cursor-beginning-of-buffer-p cursor)
    (delete-item-backward cursor))
  ;; Replace all whitespace on the joined line before and after the
  ;; cursor with a single space.
  (delete-whitespace-backward cursor)
  (delete-whitespace-forward cursor)
  (unless (or (cursor-beginning-of-line-p cursor) (cursor-end-of-line-p cursor))
    (insert-item cursor #\Space)
    (cursor-backward-item cursor)))

(defmethod delete-trailing-whitespace ((cursor t))
  (with-cloned-cursor (cursor cursor)
    (move-cursor-to-line cursor (cursor-line-number cursor) :end)
    (loop :do (delete-whitespace-backward cursor)
              (if (cursor-at-end-of-buffer-p cursor)
                  (loop-finish)
                  (move-cursor-to-line cursor (1+ (cursor-line-number cursor)) :end)))))

(defmethod fixup-whitespace ((cursor t))
  (delete-whitespace-backward cursor)
  (delete-whitespace-forward cursor)
  (unless (cursor-beginning-of-line-p cursor)
    (insert-item cursor #\Space)
    (cursor-backward-item cursor)))
