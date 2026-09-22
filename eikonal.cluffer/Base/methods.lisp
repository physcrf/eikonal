(cl:in-package #:eikonal.cluffer.base)

(defmethod print-object ((object eikonal.cluffer:buffer) stream)
  (print-unreadable-object (object stream :type t :identity t)
    (format stream "~D line~:P ~D item~:P"
            (eikonal.cluffer:line-count object)
            (eikonal.cluffer:item-count object))))

;;; This :AFTER method calls the function NOTIFY-ITEM-COUNT-CHANGED in
;;; the internal protocol.
(defmethod eikonal.cluffer:insert-item-at-position :after
    ((line eikonal.cluffer:line) item position)
  (declare (ignore item position))
  (let ((dock (eikonal.cluffer.internal:dock line)))
    (eikonal.cluffer.internal:notify-item-count-changed dock 1)))

;;; This :AFTER method calls the function NOTIFY-ITEM-COUNT-CHANGED in
;;; the internal protocol.
(defmethod eikonal.cluffer:delete-item-at-position :after
    ((line eikonal.cluffer:line) position)
  (declare (ignore position))
  (let ((dock (eikonal.cluffer.internal:dock line)))
    (eikonal.cluffer.internal:notify-item-count-changed dock -1)))

(defmethod print-object ((object eikonal.cluffer:cursor) stream)
  (print-unreadable-object (object stream :type t :identity t)
    (if (eikonal.cluffer:cursor-attached-p object)
        (format stream "~:D:~:D"
                (eikonal.cluffer:line-number object)
                (eikonal.cluffer:cursor-position object))
        (format stream "detached"))))

(declaim (inline check-same-buffer))
(defun check-same-buffer (line1 line2 cursor1 cursor2)
  (unless (eq (eikonal.cluffer:buffer line1) (eikonal.cluffer:buffer line2))
    (error 'eikonal.cluffer:cursors-are-not-comparable :cursor1 cursor1
                                               :cursor2 cursor2)))

(defmethod eikonal.cluffer:cursor</2 ((cursor1 eikonal.cluffer:cursor)
                              (cursor2 eikonal.cluffer:cursor))
  (let ((line1 (eikonal.cluffer:line cursor1))
        (line2 (eikonal.cluffer:line cursor2)))
    (check-same-buffer line1 line2 cursor1 cursor2)
    (or (and (eq line1 line2)
             (< (eikonal.cluffer:cursor-position cursor1)
                (eikonal.cluffer:cursor-position cursor2)))
        (< (eikonal.cluffer:line-number line1) (eikonal.cluffer:line-number line2)))))

(defmethod eikonal.cluffer:cursor<=/2 ((cursor1 eikonal.cluffer:cursor)
                               (cursor2 eikonal.cluffer:cursor))
  (let ((line1 (eikonal.cluffer:line cursor1))
        (line2 (eikonal.cluffer:line cursor2)))
    (check-same-buffer line1 line2 cursor1 cursor2)
    (or (and (eq line1 line2)
             (<= (eikonal.cluffer:cursor-position cursor1)
                 (eikonal.cluffer:cursor-position cursor2)))
        (< (eikonal.cluffer:line-number line1) (eikonal.cluffer:line-number line2)))))

(defmethod eikonal.cluffer:cursor=/2 ((cursor1 eikonal.cluffer:cursor)
                              (cursor2 eikonal.cluffer:cursor))
  (let ((line1 (eikonal.cluffer:line cursor1))
        (line2 (eikonal.cluffer:line cursor2)))
    (check-same-buffer line1 line2 cursor1 cursor2)
    (and (eq line1 line2)
         (= (eikonal.cluffer:cursor-position cursor1)
            (eikonal.cluffer:cursor-position cursor2)))))
