(cl:in-package #:eikonal.cluffer.simple-buffer)

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;;;
;;; Method on internal generic function NOTIFY-ITEM-COUNT-CHANGED.
;;;
;;; The simple buffer does not register changes in item count for
;;; individual lines, because it recomputes the item count each time
;;; this information is requested, by adding up individual item counts
;;; for every line of the buffer.
;;;
;;; However, for the benefit of the update protocol, we must still
;;; mark the node as being modified and we must increment the
;;; CURRENT-TIME of the buffer.

(defmethod eikonal.cluffer.internal:notify-item-count-changed
    ((dock node) delta)
  (setf (modify-time dock)
        (incf (current-time (eikonal.cluffer.internal:buffer dock))))
  nil)

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;;;
;;; Edit protocol

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;;;
;;; Method on generic function LINE-COUNT.

(defmethod eikonal.cluffer:line-count ((buffer buffer))
  (length (contents buffer)))

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;;;
;;; Method on generic function ITEM-COUNT.

(defmethod eikonal.cluffer:item-count ((buffer buffer))
  (loop for node across (contents buffer)
        sum (eikonal.cluffer:item-count (eikonal.cluffer.internal:line node))))

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;;;
;;; Method on generic function FIND-LINE.

(defmethod eikonal.cluffer:find-line ((buffer buffer) line-number)
  (eikonal.cluffer.internal:line (aref (contents buffer) line-number)))

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;;;
;;; Method on internal generic function BUFFER-LINE-NUMBER.

(defmethod eikonal.cluffer.internal:buffer-line-number
    ((buffer buffer) (dock node) line)
  (position line (contents buffer)
            :test #'eq
            :key #'eikonal.cluffer.internal:line))

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;;;
;;; Method on internal generic function BUFFER-SPLIT-LINE.

(defmethod eikonal.cluffer.internal:buffer-split-line
    ((buffer buffer) (dock node) (line eikonal.cluffer:line) position)
  (let* ((line-number (eikonal.cluffer.internal:buffer-line-number buffer dock line))
         (contents (contents buffer))
         (new-contents (make-array (1+ (length contents)))))
    (replace new-contents contents :start1 0
                                   :start2 0
                                   :end1 (1+ line-number))
    (replace new-contents contents :start1 (+ line-number 2)
                                   :start2 (1+ line-number))
    (setf (modify-time dock) (incf (current-time buffer)))
    (let* ((new-line (eikonal.cluffer.internal:line-split-line line position))
           (time (incf (current-time buffer)))
           (new-node (make-instance 'node
                       :buffer buffer
                       :create-time time
                       :modify-time time
                       :line new-line)))
      (setf (eikonal.cluffer.internal:dock new-line) new-node)
      (setf (aref new-contents (1+ line-number)) new-node))
    (setf (contents buffer) new-contents))
  nil)

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;;;
;;; Method on internal generic function BUFFER-JOIN-LINE.

(defmethod eikonal.cluffer.internal:buffer-join-line
    ((buffer buffer) (dock node) (line eikonal.cluffer:line))
  (let* ((line-number (eikonal.cluffer.internal:buffer-line-number buffer dock line))
         (contents (contents buffer))
         (line-count (length contents)))
    (let ((next-line (eikonal.cluffer:find-line buffer (1+ line-number)))
          (new-contents (make-array (1- line-count))))
      (eikonal.cluffer.internal:line-join-line line next-line)
      (replace new-contents contents :start1 0
                                     :start2 0
                                     :end2 (1+ line-number))
      (replace new-contents contents :start1 (1+ line-number)
                                     :start2 (+ line-number 2))
      (setf (modify-time dock) (incf (current-time buffer)))
      (setf (contents buffer) new-contents)))
  nil)
