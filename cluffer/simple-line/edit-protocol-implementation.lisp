(cl:in-package #:eikonal.cluffer.simple.line)

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;;;
;;; Method on CURSOR-ATTACHED-P.

(defmethod eikonal.cluffer:cursor-attached-p ((cursor cursor))
  (not (null (line cursor))))

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;;;
;;; Method on ITEM-COUNT.

(defmethod eikonal.cluffer:item-count ((line line))
  (length (contents line)))

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;;;
;;; Methods on ITEMS.

;;; When all the items are asked for, we do not allocate a fresh
;;; vector.  This means that client code is not allowed to mutate the
;;; return value of this function
(defmethod eikonal.cluffer:items ((line line) &key (start 0) (end nil))
  (if (and (= start 0) (null end))
      (contents line)
      (subseq (contents line) start end)))

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;;;
;;; Detaching and attaching a cursor.

(defmethod eikonal.cluffer:attach-cursor ((cursor cursor)
                                  line
                                  &optional
                                    (position 0))
  (push cursor (cursors line))
  (setf (line cursor) line)
  (setf (eikonal.cluffer:cursor-position cursor) position)
  nil)

(defmethod eikonal.cluffer:detach-cursor ((cursor cursor))
  (setf (cursors (eikonal.cluffer:line cursor))
        (remove cursor (cursors (eikonal.cluffer:line cursor))))
  (setf (line cursor) nil))

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;;;
;;; Method on INSERT-ITEM-AT-POSITION.

(defmethod eikonal.cluffer:insert-item-at-position ((line line) item position)
  (let ((contents (contents line)))
    (setf (contents line)
          (concatenate 'vector
                       (subseq contents 0 position)
                       (vector item)
                       (subseq contents position)))
    (loop for cursor in (cursors line)
          do (when (or (> (eikonal.cluffer:cursor-position cursor) position)
                       (and (= (eikonal.cluffer:cursor-position cursor) position)
                            (typep cursor 'right-sticky-cursor)))
               (incf (eikonal.cluffer:cursor-position cursor))))))

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;;;
;;; Method on DELETE-ITEM-AT-POSITION.

(defmethod eikonal.cluffer:delete-item-at-position ((line line) position)
  (let ((contents (contents line)))
    (setf (contents line)
          (concatenate 'vector
                       (subseq contents 0 position)
                       (subseq contents (1+ position))))
    (loop for cursor in (cursors line)
          do (when (> (eikonal.cluffer:cursor-position cursor) position)
               (decf (eikonal.cluffer:cursor-position cursor))))))

(defmethod eikonal.cluffer:delete-items-at-position ((line line) position count)
  (let* ((contents (contents line))
         (count (max 0 (min count (- (length contents) position)))))
    (when (plusp count)
      (setf (contents line)
            (concatenate 'vector
                         (subseq contents 0 position)
                         (subseq contents (+ position count))))
      (loop for cursor in (cursors line)
            for cursor-position = (eikonal.cluffer:cursor-position cursor)
            do (when (> cursor-position position)
                 (setf (eikonal.cluffer:cursor-position cursor)
                       (max position (- cursor-position count))))))
  nil))

(defmethod eikonal.cluffer:clear-line ((line line))
  (delete-items-at-position line 0 (eikonal.cluffer:item-count line)))

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;;;
;;; Method on ITEM-AT-POSITION.

(defmethod eikonal.cluffer:item-at-position ((line line) position)
  (aref (contents line) position))

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;;;
;;; Methods on eikonal.cluffer.internal:LINE-SPLIT-LINE.

(defmethod eikonal.cluffer.internal:line-split-line ((line line) position)
  (let* ((contents (contents line))
         (new-contents (subseq contents position))
         (new-line (make-instance 'line
                     :cursors '()
                     :contents new-contents)))
    (setf (contents line)
          (subseq (contents line) 0 position))
    (setf (cursors new-line)
          (loop for cursor in (cursors line)
                when (or (and (typep cursor 'right-sticky-cursor)
                              (>= (eikonal.cluffer:cursor-position cursor) position))
                         (and (typep cursor 'left-sticky-cursor)
                              (> (eikonal.cluffer:cursor-position cursor) position)))
                  collect cursor))
    (loop for cursor in (cursors new-line)
          do (setf (line cursor) new-line)
             (decf (eikonal.cluffer:cursor-position cursor) position))
    (setf (cursors line)
          (set-difference (cursors line) (cursors new-line)))
    new-line))

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;;;
;;; Methods on eikonal.cluffer.internal:LINE-JOIN-LINE.

(defmethod eikonal.cluffer.internal:line-join-line ((line1 line) (line2 line))
  (loop with length = (length (contents line1))
        for cursor in (cursors line2)
        do (setf (line cursor) line1)
           (incf (eikonal.cluffer:cursor-position cursor) length)
           (push cursor (cursors line1)))
  (setf (contents line1)
        (concatenate 'vector (contents line1) (contents line2)))
  nil)
