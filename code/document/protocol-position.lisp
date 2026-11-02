;;; 位置/范围与编辑后的映射。
;;; 节点协议见 PROTOCOL.LISP / PROTOCOL-NODES.LISP。
(cl:in-package #:eikonal.document)

;;; ---------------------------------------------------------------------------
;;; Positions and ranges
;;; ---------------------------------------------------------------------------

(defstruct (document-position
             (:constructor make-document-position (index &optional (offset 0))))
  (index 0 :type (integer 0 *))
  (offset 0 :type (integer 0 *)))

(defmethod print-object ((position document-position) stream)
  (print-unreadable-object (position stream :type t)
    (format stream "~d:~d"
            (document-position-index position)
            (document-position-offset position))))

(defun position= (first second)
  "True when FIRST and SECOND name the same gap."
  (and (= (document-position-index first) (document-position-index second))
       (= (document-position-offset first) (document-position-offset second))))

(defun position< (first second)
  "True when FIRST is strictly before SECOND in document order."
  (let ((first-index (document-position-index first))
        (second-index (document-position-index second)))
    (or (< first-index second-index)
        (and (= first-index second-index)
             (< (document-position-offset first)
                (document-position-offset second))))))

(defun position<= (first second)
  (or (position= first second) (position< first second)))

(defstruct (document-range
             (:constructor make-document-range (start end)))
  (start nil :type (or null document-position))
  (end nil :type (or null document-position)))

(defmethod print-object ((range document-range) stream)
  (print-unreadable-object (range stream :type t)
    (format stream "~s..~s"
            (document-range-start range)
            (document-range-end range))))

(defun range-empty-p (range)
  "True when RANGE covers no content."
  (let ((start (document-range-start range))
        (end (document-range-end range)))
    (or (null start) (null end) (position<= end start))))

;;; Mapping a position through a node edit.  Both functions address whole nodes:
;;; INSERTION is the gap the new nodes were inserted at, RANGE spans the deleted
;;; nodes.  The only choice is what a position exactly at the edit point does;
;;; callers that track a marker-like endpoint pick it with ADVANCE (true = the
;;; position moves past the inserted nodes, false = it stays before them).

(defun map-position-after-insertion (position insertion node-count &key (advance t))
  "Where POSITION ends up after NODE-COUNT nodes are inserted at INSERTION.

A position strictly before the insertion does not move.  A position after it
moves forward by NODE-COUNT.  A position exactly at the insertion point stays
there when ADVANCE is false and moves past the new nodes when it is true."
  (let ((index (document-position-index position))
        (insertion-index (document-position-index insertion)))
    (cond ((< index insertion-index) position)
          ((and (= index insertion-index)
                (zerop (document-position-offset position))
                (not advance))
           position)
          (t (make-document-position (+ index node-count)
                                     (document-position-offset position))))))

(defun map-position-after-deletion (position range)
  "Where POSITION ends up after RANGE is deleted: positions before it stay,
positions after it move back by the number of deleted nodes, and positions
inside it collapse onto the start of the deleted region."
  (let* ((start (document-range-start range))
         (end (document-range-end range))
         (start-index (document-position-index start))
         (end-index (document-position-index end))
         (index (document-position-index position)))
    (cond ((< index start-index) position)
          ((>= index end-index)
           (make-document-position (- index (- end-index start-index))
                                   (document-position-offset position)))
          (t (make-document-position start-index 0)))))

(defun map-range-after-insertion (range insertion node-count
                                  &key (start-advance nil) (end-advance t))
  "Map RANGE through an insertion of NODE-COUNT nodes at INSERTION.

By default the start stays outside the inserted nodes and the end moves past
them, so an insertion at the start of the range grows it; START-ADVANCE moves
the start past the insertion instead."
  (make-document-range
   (map-position-after-insertion (document-range-start range) insertion
                                 node-count :advance start-advance)
   (map-position-after-insertion (document-range-end range) insertion
                                 node-count :advance end-advance)))

(defun map-range-after-deletion (range deleted)
  "Map RANGE through the deletion of DELETED."
  (make-document-range
   (map-position-after-deletion (document-range-start range) deleted)
   (map-position-after-deletion (document-range-end range) deleted)))

