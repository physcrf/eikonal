(cl:in-package #:eikonal.cluffer.base)

;;; Default method on ITEM-COUNT specialized to CURSOR.
;;;
;;; This method calls the generic function LINE with the cursor as
;;; argument order to obtain the line to which the cursor is attached.
;;; It then calls ITEM-COUNT on that line.
(defmethod eikonal.cluffer:item-count ((cursor eikonal.cluffer:cursor))
  (eikonal.cluffer:item-count (eikonal.cluffer:line cursor)))

;;; Default method on LINE-NUMBER specialized to CURSOR.
;;;
;;; This method calls the generic function LINE with the cursor as
;;; argument order to obtain the line to which the cursor is attached.
;;; It then calls LINE-NUMBER on that line.
(defmethod eikonal.cluffer:line-number ((cursor eikonal.cluffer:cursor))
  (eikonal.cluffer:line-number (eikonal.cluffer:line cursor)))

;;; Default method on BEGINNING-OF-LINE-P.
;;;
;;; Simple implementations of the line protocol can rely on the
;;; existence of this method.  More sophisticated implementations
;;; might use a more optimized way of determining whether the cursor
;;; is at the beginning of the line.
(defmethod eikonal.cluffer:beginning-of-line-p ((cursor eikonal.cluffer:cursor))
  (zerop (eikonal.cluffer:cursor-position cursor)))

;;; Default method on END-OF-LINE-P.
;;;
;;; Simple implementations of the line protocol can rely on the
;;; existence of this method.  More sophisticated implementations
;;; might use a more optimized way of determining whether the cursor
;;; is at the end of the line.
(defmethod eikonal.cluffer:end-of-line-p ((cursor eikonal.cluffer:cursor))
  (= (eikonal.cluffer:cursor-position cursor)
     (eikonal.cluffer:item-count cursor)))

;;; Default method on BEGINNING-OF-LINE.
;;;
;;; Simple implementations of the line protocol can rely on the
;;; existence of this method.  More sophisticated implementations
;;; might use a more optimized way of positioning the cursor at the
;;; end of the line.

(defmethod eikonal.cluffer:beginning-of-line ((cursor eikonal.cluffer:cursor))
  (setf (eikonal.cluffer:cursor-position cursor) 0))

;;; Default method on END-OF-LINE.
;;;
;;; Simple implementations of the line protocol can rely on the
;;; existence of this method.  More sophisticated implementations
;;; might use a more optimized way of positioning the cursor at the
;;; end of the line.

(defmethod eikonal.cluffer:end-of-line ((cursor eikonal.cluffer:cursor))
  (setf (eikonal.cluffer:cursor-position cursor)
        (eikonal.cluffer:item-count cursor)))

;;; Default method on FIRST-LINE-P.
(defmethod eikonal.cluffer:first-line-p ((line eikonal.cluffer:line))
  (= (eikonal.cluffer:line-number line) 0))

;;; Default method on LAST-LINE-P.
(defmethod eikonal.cluffer:last-line-p ((line eikonal.cluffer:line))
  (= (eikonal.cluffer:line-number line)
     (1- (eikonal.cluffer:line-count (eikonal.cluffer:buffer line)))))

;;; Default method on BEGINNING-OF-BUFFER-P.
(defmethod eikonal.cluffer:beginning-of-buffer-p ((cursor eikonal.cluffer:cursor))
  ;; Check FIRST-LINE-P first, because it is cheap.
  (and (eikonal.cluffer:first-line-p (eikonal.cluffer:line cursor))
       (eikonal.cluffer:beginning-of-line-p cursor)))

;;; Default method on END-OF-BUFFER-P.
(defmethod eikonal.cluffer:end-of-buffer-p ((cursor eikonal.cluffer:cursor))
  ;; Check LAST-LINE-P first, because it is cheap.
  (and (eikonal.cluffer:last-line-p (eikonal.cluffer:line cursor))
       (eikonal.cluffer:end-of-line-p cursor)))

;;; Default method on FORWARD-ITEM.
(defmethod eikonal.cluffer:forward-item ((cursor eikonal.cluffer:cursor))
  (incf (eikonal.cluffer:cursor-position cursor)))

;;; Default method on BACKWARD-ITEM.
(defmethod eikonal.cluffer:backward-item ((cursor eikonal.cluffer:cursor))
  (decf (eikonal.cluffer:cursor-position cursor)))

;;; Default method on ITEMS specialized to CURSOR
;;;
;;; A :BEFORE method has already checked that the cursor is attached,
;;; so there is no need to do that again.
(defmethod eikonal.cluffer:items ((cursor eikonal.cluffer:cursor) &key (start 0) end)
  (eikonal.cluffer:items (eikonal.cluffer:line cursor) :start start :end end))

;;; Default method on ITEM-BEFORE-CURSOR.
;;;
;;; A :BEFORE method has already checked that the cursor is attached,
;;; so there is no need to do that again.
;;;
;;; A :BEFORE method on ITEM-AT-POSITION will check that (1- POSITION)
;;; is a valid item position.
(defmethod eikonal.cluffer:item-before-cursor ((cursor eikonal.cluffer:cursor))
  (let ((line (eikonal.cluffer:line cursor))
        (position (eikonal.cluffer:cursor-position cursor)))
    (eikonal.cluffer:item-at-position line (1- position))))

;;; Default method on ITEM-AFTER-CURSOR.
;;;
;;; A :BEFORE method has already checked that the cursor is attached,
;;; so there is no need to do that again.
;;;
;;; A :BEFORE method on ITEM-AT-POSITION will check that POSITION is a
;;; valid item position.
(defmethod eikonal.cluffer:item-after-cursor ((cursor eikonal.cluffer:cursor))
  (let ((line (eikonal.cluffer:line cursor))
        (position (eikonal.cluffer:cursor-position cursor)))
    (eikonal.cluffer:item-at-position line position)))

;;; Default method on INSERT-ITEM.
;;;
;;; A :BEFORE method has already checked that the cursor is attached,
;;; so there is no need to do that again.
;;;
;;; A :BEFORE method on INSERT-ITEM-AT-POSITION will check that
;;; POSITION is a valid insertion position, although for this
;;; function, that check is redundant since every possible cursor
;;; position is a valid inserition position.
(defmethod eikonal.cluffer:insert-item ((cursor eikonal.cluffer:cursor) item)
  (let ((line (eikonal.cluffer:line cursor))
        (position (eikonal.cluffer:cursor-position cursor)))
    (eikonal.cluffer:insert-item-at-position line item position)))

;;; Default method on DELETE-ITEM.
;;;
;;; A :BEFORE method has already checked that the cursor is attached,
;;; so there is no need to do that again.
;;;
;;; A :BEFORE method on DELETE-ITEM-AT-POSITION will check that
;;; POSITION is a valid position for deletion.
(defmethod eikonal.cluffer:delete-item ((cursor eikonal.cluffer:cursor))
  (let ((line (eikonal.cluffer:line cursor))
        (position (eikonal.cluffer:cursor-position cursor)))
    (eikonal.cluffer:delete-item-at-position line position)))

;;; Default method on ERASE-ITEM.
;;;
;;; A :BEFORE method has already checked that the cursor is attached,
;;; so there is no need to do that again.
;;;
;;; A :BEFORE method on DELETE-ITEM-AT-POSITION will check that
;;; POSITION is a valid position for deletion.
(defmethod eikonal.cluffer:erase-item ((cursor eikonal.cluffer:cursor))
  (let ((line (eikonal.cluffer:line cursor))
        (position (eikonal.cluffer:cursor-position cursor)))
    (eikonal.cluffer:delete-item-at-position line (1- position))))

;;; Default method on SPLIT-LINE.  This method calls
;;; SLIT-LINE-AT-POSITION with the line of the cursor and the position
;;; of the cursor as arguments.
(defmethod eikonal.cluffer:split-line ((cursor eikonal.cluffer:cursor))
  (let ((line (eikonal.cluffer:line cursor))
        (position (eikonal.cluffer:cursor-position cursor)))
    (eikonal.cluffer:split-line-at-position line position)))

;;; Default method on SPLIT-LINE-AT-POSITION.  This method calls the
;;; internal generic function DOCK-SPLIT-LINE with the dock of the
;;; line, the line, and the position.
(defmethod eikonal.cluffer:split-line-at-position ((line eikonal.cluffer:line) position)
  (eikonal.cluffer.internal:dock-split-line
   (eikonal.cluffer.internal:dock line) line position))

;; Default method on JOIN-LINE specialized to CURSOR.  This method
;; calls JOIN-LINE with the line to which the cursor is attached.
(defmethod eikonal.cluffer:join-line ((cursor eikonal.cluffer:cursor))
  (eikonal.cluffer:join-line (eikonal.cluffer:line cursor)))

;; Default method on JOIN-LINE specialized to LINE.  This method calls
;; DOCK-JOIN-LINE with the dock of the line and the line.
(defmethod eikonal.cluffer:join-line ((line eikonal.cluffer:line))
  (eikonal.cluffer.internal:dock-join-line (eikonal.cluffer.internal:dock line) line))

;;; Default method on LINE-NUMBER.  This method calls the internal
;;; generic function DOCK-LINE-NUMBER with the dock of the line and
;;; the line.
(defmethod eikonal.cluffer:line-number ((line eikonal.cluffer:line))
  (eikonal.cluffer.internal:dock-line-number (eikonal.cluffer.internal:dock line) line))

;;; Default method on ITEM-AT-POSITION, invoked when the LINE argument
;;; is not an instance of LINE.
(defmethod eikonal.cluffer:item-at-position (line position)
  (error 'eikonal.cluffer:object-must-be-line
         :object line))

;;; Default method on INSERT-ITEM-AT-POSITION, invoked when the LINE
;;; argument is not an instance of LINE.
(defmethod eikonal.cluffer:insert-item-at-position (line item position)
  (declare (ignore item position))
  (error 'eikonal.cluffer:object-must-be-line
         :object line))

;;; Default method on DELETE-ITEM-AT-POSITION, invoked when the LINE
;;; argument is not an instance of LINE.
(defmethod eikonal.cluffer:delete-item-at-position (line position)
  (declare (ignore position))
  (error 'eikonal.cluffer:object-must-be-line
         :object line))

;;; Default method on LINE-COUNT, invoked when the BUFFER argument is
;;; not an instance of BUFFER.
(defmethod eikonal.cluffer:line-count (buffer)
  (error 'eikonal.cluffer:object-must-be-buffer
         :object buffer))

;;; Default method on FIND-LINE, invoked when the BUFFER argument is
;;; not an instance of BUFFER.
(defmethod eikonal.cluffer:find-line (buffer line-number)
  (declare (ignore line-number))
  (error 'eikonal.cluffer:object-must-be-buffer
         :object buffer))

;;; Default method on BUFFER specialized to CURSOR.
(defmethod eikonal.cluffer:buffer ((entity eikonal.cluffer:cursor))
  (eikonal.cluffer:buffer (eikonal.cluffer:line entity)))

;;; Default method on BUFFER specialized to LINE.
(defmethod eikonal.cluffer:buffer ((entity eikonal.cluffer:line))
  (eikonal.cluffer.internal:buffer (eikonal.cluffer.internal:dock entity)))
