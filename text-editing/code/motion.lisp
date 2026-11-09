;;;; motion.lisp --- Operations for cursor motion.
;;;;
;;;; Copyright (C) 2023, 2024 Jan Moringen
;;;;
;;;; Author: Jan Moringen <jmoringe@techfak.uni-bielefeld.de>

(cl:in-package #:eikonal.text.editing)

;;; Movement primitives

(flet ((move-maybe-keeping-position (cursor new-line preferred-position)
         (let* ((line-number (if (integerp new-line)
                                 new-line
                                 (cursor-line-number new-line)))
                (width       (buffer-line-width (cursor-buffer cursor) line-number))
                (preferred   (when preferred-position
                               (case preferred-position
                                 (:start 0)
                                 (:end width)
                                 (t (min preferred-position width)))))
                (effective (min (or preferred (cursor-column cursor)) width)))
           (move-cursor-to-line cursor line-number effective))))

  (defun move-line-forward (cursor &optional preferred-position)
    (check-type preferred-position (or null position-designator))
    (let ((next-line (next-line cursor)))
      (when (null next-line)
        (error 'buffer-boundary-error :direction :forward))
      (move-maybe-keeping-position cursor next-line preferred-position)))

  (defun move-line-backward (cursor &optional preferred-position)
    (check-type preferred-position (or null position-designator))
    (let ((previous-line (previous-line cursor)))
      (when (null previous-line)
        (error 'buffer-boundary-error :direction :backward))
      (move-maybe-keeping-position cursor previous-line preferred-position))))

;;; Specialized operations

(defun back-to-indentation (cursor)
  (move-cursor-to-line cursor (cursor-line-number cursor) 0)
  (loop while (and (not (cursor-end-of-line-p cursor))
                   (not (not-whitespace-p (cursor-item-after cursor))))
        do (cursor-forward-item cursor))
  cursor)

;;; Site

(defmethod perform :around ((target    preferred-column-tracking-mixin)
                            (operation (eql 'move))
                            &rest operation-arguments)
  (destructuring-bind (unit direction &rest rest) operation-arguments
    (declare (ignore rest))
    (let ((point (point target)))
      (typecase unit
        (line
         ;; The preferred column is never null because a method on
         ;; (setf point) initializes it.
         (let ((preferred-column (preferred-column target)))
           (ecase direction
             (:forward  (move-line-forward point preferred-column))
             (:backward (move-line-backward point preferred-column)))))
        (t
         (call-next-method))))))

;;; Multiple cursors

(defmethod perform :before ((buffer    multiple-site-mixin)
                            (operation (eql 'move))
                            &rest operation-arguments)
  (let ((unit (first operation-arguments)))
    (when (and (typep unit 'buffer-boundary)
               (> (site-count buffer) 1))
      (cerror "Perform the operation anyway"
              'operation-would-collapse-sites-error
              :operation operation
              :arguments operation-arguments))))
