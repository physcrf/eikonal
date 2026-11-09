;;;; cursor-utilities.lisp --- Cursor-related utilities used by text.editing.
;;;;
;;;; Copyright (C) 2023, 2024 Jan Moringen <jmoringe@techfak.uni-bielefeld.de>
;;;;
;;;; Backend-neutral: cursor movement and mapping use the CURSOR-* accessors
;;;; (see accessors.lisp); document cursors provide the implementation.

(cl:in-package #:eikonal.text.editing)

;;; Item utilities

(defun item-after-cursor* (cursor)
  (if (cursor-end-of-line-p cursor)
      #\Newline
      (cursor-item-after cursor)))

(defun item-before-cursor* (cursor)
  (if (cursor-beginning-of-line-p cursor)
      #\Newline
      (cursor-item-before cursor)))

(opposite-pair item-after-cursor* item-before-cursor*)

;;; Primitive cursor movement

(defun move-item-forward (cursor)
  (cond ((cursor-at-end-of-buffer-p cursor)
         (error 'buffer-boundary-error :direction :forward))
        ((cursor-end-of-line-p cursor)
         (move-cursor-to-line cursor (1+ (cursor-line-number cursor))))
        (t
         (cursor-forward-item cursor))))

(defun move-item-backward (cursor)
  (cond ((cursor-beginning-of-buffer-p cursor)
         (error 'buffer-boundary-error :direction :backward))
        ((cursor-beginning-of-line-p cursor)
         (move-cursor-to-line cursor (1- (cursor-line-number cursor)) :end))
        (t
         (cursor-backward-item cursor))))

(opposite-pair move-item-forward move-item-backward)
(opposite-pair delete-item-forward delete-item-backward)

;;; Lines and positions

(defgeneric move-cursor-to-line (cursor line &optional position)
  (:documentation
   "Move CURSOR to LINE (a line number or :first/:last) and POSITION
\(an integer, :start or :end).  Document cursors implement this on
their (line, column) address."))

(defun cursor-location (cursor)
  (values (cursor-line-number cursor) (cursor-column cursor)))

(defsetf cursor-location (cursor) (line position)
  `(move-cursor-to-line ,cursor ,line ,position))

;;; Attaching / temporary cursors

(defun attach-cursor (cursor line &key buffer (position 0))
  (declare (ignore buffer))
  (check-type line line-designator)
  (check-type position position-designator)
  (move-cursor-to-line cursor line position)
  cursor)

(defun call-with-attached-cursor (continuation cursor buffer line position)
  (attach-cursor cursor line :buffer buffer :position position)
  (funcall continuation cursor))

(defmacro with-attached-cursor ((cursor-var buffer &rest args
                                 &key line position)
                                &body body)
  (declare (ignore line position))
  `(call-with-attached-cursor
    (lambda (,cursor-var) ,@body)
    ,buffer ,@args))

(defun call-with-temporary-cursor (continuation buffer
                                   &key (line 0) (position 0) cursor-class)
  (declare (ignore cursor-class))
  (funcall continuation (make-buffer-point buffer :line line :column position)))

(defmacro with-temporary-cursor ((cursor-var buffer &rest args
                                  &key cursor-class line position)
                                 &body body)
  (declare (ignore cursor-class line position))
  (check-type cursor-var symbol)
  `(call-with-temporary-cursor
    (lambda (,cursor-var) ,@body)
    ,buffer ,@args))

;;; Cloning

(defgeneric call-with-cloned-cursor
    (continuation cursor &key buffer cursor-class line position)
  (:documentation
   "Call CONTINUATION with a clone of CURSOR.  Document cursors carry their own
position; the CLUFFER keyword arguments are accepted and ignored."))

(defmacro with-cloned-cursor ((cursor-var cursor &rest args
                               &key cursor-class line position)
                              &body body)
  (declare (ignore cursor-class line position))
  (check-type cursor-var symbol)
  `(call-with-cloned-cursor
    (lambda (,cursor-var) ,@body)
    ,cursor ,@args))

;;; Mapping and ranges

(defun map-to-cursor! (function start-cursor end-cursor)
  (loop :until (cursor-same-p start-cursor end-cursor)
        :do (funcall function start-cursor)))

(defun map-to-cursor (function start-cursor end-cursor)
  (with-cloned-cursor (cursor start-cursor)
    (map-to-cursor! function cursor end-cursor)))

(defun map-range! (function start-cursor end-cursor)
  (map-to-cursor! (lambda (cursor)
                    (funcall function cursor)
                    (move-item-forward cursor))
                  start-cursor end-cursor))

(defun map-range (function start-cursor end-cursor)
  (map-to-cursor (lambda (cursor)
                   (funcall function cursor)
                   (move-item-forward cursor))
                 start-cursor end-cursor))

(defun apply-at-cursor-until (continuation cursor cursor-predicate
                              &optional item-predicate item-key)
  (loop :with cursor-predicate = (a:ensure-function cursor-predicate)
        :with item-predicate = (when item-predicate
                                 (a:ensure-function item-predicate))
        :until (funcall cursor-predicate cursor)
        :do (let ((item (if (null item-key)
                            nil
                            (funcall item-key cursor))))
              (when (and (not (null item-predicate))
                         (funcall item-predicate item))
                (loop-finish))
              (funcall continuation cursor item))))

;;; Deleting ranges

(defun delete-range-forward (start-cursor end-cursor)
  (map-to-cursor! #'delete-item-forward start-cursor end-cursor))

(defun delete-range-backward (start-cursor end-cursor)
  (map-to-cursor! #'delete-item-backward start-cursor end-cursor))

(defun delete-range (start-cursor end-cursor)
  (map-to-cursor #'delete-item-forward start-cursor end-cursor))
