;;;; copying.lisp --- Copy, kill and yank operations.
;;;;
;;;; Copyright (C) 2023, 2024 Jan Moringen
;;;;
;;;; Author: Jan Moringen <jmoringe@techfak.uni-bielefeld.de>

(cl:in-package #:eikonal.text.editing)

;;; Yanking from insertion stack

(defmethod yank ((site site) (direction t) &key pop)
  (let* ((insertion-stack (insertion-stack site))
         (entry           (progn
                            (when pop
                              (pop-entry insertion-stack))
                            (or (top-entry insertion-stack)
                                (error 'insertion-stack-empty-error
                                       :site site))))
         (insertion       (insertion entry))
         (point           (point site)))
    (insert-items point insertion)
    (when (eq direction :backward)
      (loop :repeat (length insertion)
            :do (move-item-backward point)))))
(operates-on-site yank)

;;; Copying into insertion stack

(defmethod copy ((site site) (unit t) (direction t))
  (let ((entry (compute-insertion-stack-entry site 'copy unit direction)))
    (flet ((collect (target unit)
             (map-items (lambda (item)
                          (push item (forward entry)))
                        target unit direction)))
      (multiple-value-bind (new-target new-unit)
          (compute-region-arguments site 'copy unit)
        (cond (new-target
               (collect new-target new-unit)
               (setf (mark-active-p site) nil))
              (t
               (collect (point site) unit)))))
    entry))
(operates-on-site copy)

;;; `recording-cursor'
;;;
;;; A cursor that feeds deleted items into an insertion item.

(defclass recording-cursor ()
  ((%target :initarg :target
            :reader target
            :documentation "The wrapped cursor.")
   (%entry :initarg :entry
           :reader entry
           :documentation
           "The insertion stack entry into which recorded items are stored.")))

(defmethod clone-cursor ((cursor recording-cursor) &rest args &key)
  (make-instance 'recording-cursor
                 :target (apply #'clone-cursor (target cursor) args)
                 :entry  (entry cursor)))

(defmethod clone-initargs append ((cursor recording-cursor))
  (list :target (target cursor) :entry (entry cursor)))

;;; Forward the neutral cursor accessors to the target cursor.

(defmethod cursor-buffer ((cursor recording-cursor))
  (cursor-buffer (target cursor)))

(defmethod cursor-line-number ((cursor recording-cursor))
  (cursor-line-number (target cursor)))

(defmethod cursor-column ((cursor recording-cursor))
  (cursor-column (target cursor)))

(defmethod cursor-at-end-of-buffer-p ((cursor recording-cursor))
  (cursor-at-end-of-buffer-p (target cursor)))

(defmethod cursor-beginning-of-buffer-p ((cursor recording-cursor))
  (cursor-beginning-of-buffer-p (target cursor)))

(defmethod cursor-end-of-line-p ((cursor recording-cursor))
  (cursor-end-of-line-p (target cursor)))

(defmethod cursor-beginning-of-line-p ((cursor recording-cursor))
  (cursor-beginning-of-line-p (target cursor)))

(defmethod cursor-item-after ((cursor recording-cursor))
  (cursor-item-after (target cursor)))

(defmethod cursor-item-before ((cursor recording-cursor))
  (cursor-item-before (target cursor)))

(defmethod cursor-forward-item ((cursor recording-cursor))
  (cursor-forward-item (target cursor))
  cursor)

(defmethod cursor-backward-item ((cursor recording-cursor))
  (cursor-backward-item (target cursor))
  cursor)

(defmethod move-cursor-to-line ((cursor recording-cursor) line &optional position)
  (move-cursor-to-line (target cursor) line position)
  cursor)

(defmethod cursor-same-p ((first recording-cursor) second)
  (cursor-same-p (target first) second))

(defmethod cursor-same-p (first (second recording-cursor))
  (cursor-same-p first (target second)))

(defmethod cursor-before-p ((first recording-cursor) second)
  (cursor-before-p (target first) second))

(defmethod cursor-before-p (first (second recording-cursor))
  (cursor-before-p first (target second)))

;;; Record the deleted item, then delete in the target cursor.

(defmethod delete-item-forward ((cursor recording-cursor))
  (let ((target (target cursor)))
    (unless (cursor-at-end-of-buffer-p target)
      (push (item-after-cursor* target) (forward (entry cursor))))
    (delete-item-forward target)
    cursor))

(defmethod delete-item-backward ((cursor recording-cursor))
  (let ((target (target cursor)))
    (unless (cursor-beginning-of-buffer-p target)
      (push (item-before-cursor* target) (backward (entry cursor))))
    (delete-item-backward target)
    cursor))

;;; Bind `*site*' to the site for which an operation is currently
;;; being invoked.
(defvar *site* nil)
(defmethod perform ((target site) (operation (eql 'delete))
                    &rest operation-arguments)
  (declare (ignore operation-arguments))
  (let ((*site* target))
    (call-next-method)))

(defmethod delete :around ((cursor t) (unit t) (direction t))
  (let ((site *site*))
    (if (or (null site) (typep cursor 'recording-cursor))
        ;; No associated site or CURSOR already is a
        ;; `recording-cursor'.
        (call-next-method)
        ;; Either extend the top entry of the insertion stack or
        ;; create a new entry.
        (let* ((entry            (compute-insertion-stack-entry
                                  site 'delete unit direction))
               (recording-cursor (make-instance 'recording-cursor
                                                :target cursor
                                                :entry  entry)))
          (delete recording-cursor unit direction)))))

;;; These could be become exported protocols later.
(defgeneric compute-insertion-stack-entry (site operation unit direction
                                           &rest operation-arguments)
  (:method ((site t) (operation t) (unit t) (direction t)
            &rest operation-arguments)
    ;; Generally, create a new insertion stack entry if the previous
    ;; operation was not the same as the current operation. Otherwise
    ;; extend the top insertion stack item.
    (let* ((insertion-stack (insertion-stack site))
           (previous-entry  (top-entry insertion-stack)))
      (if (new-insertion-stack-entry-p
           site operation unit direction previous-entry operation-arguments)
          (push-entry insertion-stack)
          previous-entry))))

(defgeneric new-insertion-stack-entry-p (site operation unit direction
                                         previous-entry
                                         &rest operation-arguments)
  (:method ((site t) (operation t) (unit t) (direction t) (previous-entry t)
            &rest operation-arguments)
    (declare (ignore operation-arguments))
    (let ((previous-operation (most-recent-operation site)))
      (not (eq (first previous-operation) operation)))))

(defmethod new-insertion-stack-entry-p ((site t) (operation (eql 'copy))
                                        (unit t) (direction t)
                                        (previous-entry t)
                                        &rest operation-arguments)
  ;; Every copy is a separate kill-ring entry: M-w twice must not concatenate the
  ;; two regions (unlike consecutive kills, which do append).
  (declare (ignore unit direction previous-entry operation-arguments))
  t)
