(cl:in-package #:eikonal.cluffer.test)

;;; Check that moving backward on an empty simple line signals an
;;; error of type BEGINNING-OF-LINE.
(defun test-simple-line-1 ()
  ;;; Run the test for a left-sticky cursor.
  (let ((line (make-instance 'eikonal.cluffer.simple-line:line))
        (cursor (make-instance
                    'eikonal.cluffer.simple-line:left-sticky-cursor)))
    (eikonal.cluffer:attach-cursor cursor line)
    (assert-error (eikonal.cluffer:backward-item cursor)
                  eikonal.cluffer:beginning-of-line))
  ;;; Run the test for a right-sticky cursor.
  (let ((line (make-instance 'eikonal.cluffer.simple-line:line))
        (cursor (make-instance
                    'eikonal.cluffer.simple-line:right-sticky-cursor)))
    (eikonal.cluffer:attach-cursor cursor line)
    (assert-error (eikonal.cluffer:backward-item cursor)
                  eikonal.cluffer:beginning-of-line)))

;;; Check that moving forward on an empty simple line signals an error
;;; of type END-OF-LINE.
(defun test-simple-line-2 ()
  ;;; Run the test for a left-sticky cursor.
  (let ((line (make-instance 'eikonal.cluffer.simple-line:line))
        (cursor (make-instance
                    'eikonal.cluffer.simple-line:left-sticky-cursor)))
    (eikonal.cluffer:attach-cursor cursor line)
    (assert-error (eikonal.cluffer:forward-item cursor)
                   eikonal.cluffer:end-of-line))
  ;;; Run the test for a right-sticky cursor.
  (let ((line (make-instance 'eikonal.cluffer.simple-line:line))
        (cursor (make-instance
                    'eikonal.cluffer.simple-line:right-sticky-cursor)))
    (eikonal.cluffer:attach-cursor cursor line)
    (assert-error (eikonal.cluffer:forward-item cursor)
                   eikonal.cluffer:end-of-line)))

;;; Check that the cursor position of a cursor in an empty line is 0.
(defun test-simple-line-3 ()
  ;;; Run the test for a left-sticky cursor.
  (let ((line (make-instance 'eikonal.cluffer.simple-line:line))
        (cursor (make-instance
                    'eikonal.cluffer.simple-line:left-sticky-cursor)))
    (eikonal.cluffer:attach-cursor cursor line)
    (assert (zerop (eikonal.cluffer:cursor-position cursor))))
  ;;; Run the test for a right-sticky cursor.
  (let ((line (make-instance 'eikonal.cluffer.simple-line:line))
        (cursor (make-instance
                    'eikonal.cluffer.simple-line:right-sticky-cursor)))
    (eikonal.cluffer:attach-cursor cursor line)
    (assert (zerop (eikonal.cluffer:cursor-position cursor)))))

;;; Check that BEGINNING-OF-LINE-P returns true for a cursor in an
;;; empty line.
(defun test-simple-line-4 ()
  ;;; Run the test for a left-sticky cursor.
  (let ((line (make-instance 'eikonal.cluffer.simple-line:line))
        (cursor (make-instance
                    'eikonal.cluffer.simple-line:left-sticky-cursor)))
    (eikonal.cluffer:attach-cursor cursor line)
    (assert (eikonal.cluffer:beginning-of-line-p cursor)))
  ;;; Run the test for a right-sticky cursor.
  (let ((line (make-instance 'eikonal.cluffer.simple-line:line))
        (cursor (make-instance
                    'eikonal.cluffer.simple-line:right-sticky-cursor)))
    (eikonal.cluffer:attach-cursor cursor line)
    (assert (eikonal.cluffer:beginning-of-line-p cursor))))

;;; Check that END-OF-LINE-P returns true for a cursor in an
;;; empty line.
(defun test-simple-line-5 ()
  ;;; Run the test for a left-sticky cursor.
  (let ((line (make-instance 'eikonal.cluffer.simple-line:line))
        (cursor (make-instance
                    'eikonal.cluffer.simple-line:left-sticky-cursor)))
    (eikonal.cluffer:attach-cursor cursor line)
    (assert (eikonal.cluffer:end-of-line-p cursor)))
  ;;; Run the test for a right-sticky cursor.
  (let ((line (make-instance 'eikonal.cluffer.simple-line:line))
        (cursor (make-instance
                    'eikonal.cluffer.simple-line:right-sticky-cursor)))
    (eikonal.cluffer:attach-cursor cursor line)
    (assert (eikonal.cluffer:end-of-line-p cursor))))

;;; Check that ITEM-COUNT returns 0 for an empty line.
(defun test-simple-line-6 ()
  (let ((line (make-instance 'eikonal.cluffer.simple-line:line)))
    (assert (zerop (eikonal.cluffer:item-count line)))))

;;; Check that calling ITEM-BEFORE-CURSOR on an empty simple line
;;; signals an error of type BEGINNING-OF-LINE.
(defun test-simple-line-7 ()
  ;;; Run the test for a left-sticky cursor.
  (let ((line (make-instance 'eikonal.cluffer.simple-line:line))
        (cursor (make-instance
                    'eikonal.cluffer.simple-line:left-sticky-cursor)))
    (eikonal.cluffer:attach-cursor cursor line)
    (assert (typep (nth-value 1 (ignore-errors (eikonal.cluffer:item-before-cursor cursor)))
                   'eikonal.cluffer:beginning-of-line)))
  ;;; Run the test for a right-sticky cursor.
  (let ((line (make-instance 'eikonal.cluffer.simple-line:line))
        (cursor (make-instance
                    'eikonal.cluffer.simple-line:right-sticky-cursor)))
    (eikonal.cluffer:attach-cursor cursor line)
    (assert (typep (nth-value 1 (ignore-errors (eikonal.cluffer:item-before-cursor cursor)))
                   'eikonal.cluffer:beginning-of-line))))

;;; Check that calling ITEM-AFTER-CURSOR on an empty simple line
;;; signals an error of type BEGINNING-OF-LINE.
(defun test-simple-line-8 ()
  ;;; Run the test for a left-sticky cursor.
  (let ((line (make-instance 'eikonal.cluffer.simple-line:line))
        (cursor (make-instance
                    'eikonal.cluffer.simple-line:left-sticky-cursor)))
    (eikonal.cluffer:attach-cursor cursor line)
    (assert (typep (nth-value 1 (ignore-errors (eikonal.cluffer:item-after-cursor cursor)))
                   'eikonal.cluffer:end-of-line)))
  ;;; Run the test for a right-sticky cursor.
  (let ((line (make-instance 'eikonal.cluffer.simple-line:line))
        (cursor (make-instance
                    'eikonal.cluffer.simple-line:right-sticky-cursor)))
    (eikonal.cluffer:attach-cursor cursor line)
    (assert (typep (nth-value 1 (ignore-errors (eikonal.cluffer:item-after-cursor cursor)))
                   'eikonal.cluffer:end-of-line))))

;;; Check that CURSOR-ATTACHED-P returns true if and only if the
;;; cursor is attached.
(defun test-simple-line-9 ()
  ;;; Run the test for a left-sticky cursor.
  (let ((line (make-instance 'eikonal.cluffer.simple-line:line))
        (cursor (make-instance
                    'eikonal.cluffer.simple-line:left-sticky-cursor)))
    (assert (not (eikonal.cluffer:cursor-attached-p cursor)))
    (eikonal.cluffer:attach-cursor cursor line)
    (assert (eikonal.cluffer:cursor-attached-p cursor)))
  ;;; Run the test for a right-sticky cursor.
  (let ((line (make-instance 'eikonal.cluffer.simple-line:line))
        (cursor (make-instance
                    'eikonal.cluffer.simple-line:right-sticky-cursor)))
    (assert (not (eikonal.cluffer:cursor-attached-p cursor)))
    (eikonal.cluffer:attach-cursor cursor line)
    (assert (eikonal.cluffer:cursor-attached-p cursor))))

(defun test-simple-line-10 ()
  (let ((line (make-instance 'eikonal.cluffer.simple-line:line))
        (lc (make-instance 'eikonal.cluffer.simple-line:left-sticky-cursor))
        (rc (make-instance 'eikonal.cluffer.simple-line:right-sticky-cursor)))
    (eikonal.cluffer:attach-cursor lc line)
    (eikonal.cluffer:attach-cursor rc line)
    (eikonal.cluffer:insert-item lc 234)
    (assert (eikonal.cluffer:beginning-of-line-p lc))
    (assert (zerop (eikonal.cluffer:cursor-position lc)))
    (assert (not (eikonal.cluffer:beginning-of-line-p rc)))
    (assert (not (zerop (eikonal.cluffer:cursor-position rc))))
    (assert (eikonal.cluffer:end-of-line-p rc))
    (assert (= (eikonal.cluffer:cursor-position rc) 1))
    (assert (not (eikonal.cluffer:end-of-line-p lc)))
    (assert (eql (eikonal.cluffer:item-after-cursor lc) 234))
    (assert (eql (eikonal.cluffer:item-before-cursor rc) 234))
    (assert (equalp (eikonal.cluffer:items line) #(234)))
    (assert (= (eikonal.cluffer:item-count line) 1))
    (assert (= (eikonal.cluffer:item-count lc) 1))
    (assert (= (eikonal.cluffer:item-count rc) 1))
    (eikonal.cluffer:insert-item lc 123)
    (assert (equalp (eikonal.cluffer:items line :start 0 :end 1) #(123)))
    (assert (equalp (eikonal.cluffer:items line :start 1) #(234)))))

(defun test-simple-line-11 ()
  (let ((line (make-instance 'eikonal.cluffer.simple-line:line))
        (lc (make-instance 'eikonal.cluffer.simple-line:left-sticky-cursor))
        (rc (make-instance 'eikonal.cluffer.simple-line:right-sticky-cursor)))
    (eikonal.cluffer:attach-cursor lc line)
    (eikonal.cluffer:attach-cursor rc line)
    (eikonal.cluffer:insert-item-at-position line 234 0)
    (assert (eikonal.cluffer:beginning-of-line-p lc))
    (assert (zerop (eikonal.cluffer:cursor-position lc)))
    (assert (not (eikonal.cluffer:beginning-of-line-p rc)))
    (assert (not (zerop (eikonal.cluffer:cursor-position rc))))
    (assert (eikonal.cluffer:end-of-line-p rc))
    (assert (= (eikonal.cluffer:cursor-position rc) 1))
    (assert (not (eikonal.cluffer:end-of-line-p lc)))
    (assert (eql (eikonal.cluffer:item-after-cursor lc) 234))
    (assert (eql (eikonal.cluffer:item-before-cursor rc) 234))
    (assert (equalp (eikonal.cluffer:items line) #(234)))
    (assert (= (eikonal.cluffer:item-count line) 1))
    (assert (= (eikonal.cluffer:item-count lc) 1))
    (assert (= (eikonal.cluffer:item-count rc) 1))
    (eikonal.cluffer:delete-item-at-position line 0)
    (assert (eikonal.cluffer:beginning-of-line-p lc))
    (assert (eikonal.cluffer:end-of-line-p lc))
    (assert (zerop (eikonal.cluffer:cursor-position lc)))
    (assert (eikonal.cluffer:beginning-of-line-p rc))
    (assert (eikonal.cluffer:end-of-line-p rc))
    (assert (zerop (eikonal.cluffer:cursor-position rc)))))

(defun test-simple-line-12 ()
  (let ((line (make-instance 'eikonal.cluffer.simple-line:line)))
    (assert-error (eikonal.cluffer:insert-item-at-position line 234 -1)
                  eikonal.cluffer:beginning-of-line)
    (assert-error (eikonal.cluffer:insert-item-at-position line 234 1)
                  eikonal.cluffer:end-of-line)
    (assert-error (eikonal.cluffer:delete-item-at-position line -1)
                  eikonal.cluffer:beginning-of-line)
    (assert-error (eikonal.cluffer:delete-item-at-position line 1)
                  eikonal.cluffer:end-of-line)))

(defun test-simple-line-13 ()
  (let ((line (make-instance 'eikonal.cluffer.simple-line:line))
        (lc (make-instance 'eikonal.cluffer.simple-line:left-sticky-cursor)))
    (eikonal.cluffer:attach-cursor lc line)
    (assert-error (eikonal.cluffer:attach-cursor lc line)
                  eikonal.cluffer:cursor-attached)
    (eikonal.cluffer:detach-cursor lc)
    (assert-error (eikonal.cluffer:detach-cursor lc)
                  eikonal.cluffer:cursor-detached)))

(defun test-simple-line-14 ()
  (let ((line (make-instance 'eikonal.cluffer.simple-line:line)))
    (assert-error (eikonal.cluffer:split-line-at-position line -1)
                  eikonal.cluffer:beginning-of-line)
    (assert-error (eikonal.cluffer:split-line-at-position line 1)
                  eikonal.cluffer:end-of-line)))

(defun test-simple-line-15 ()
  (assert-error (eikonal.cluffer:item-at-position nil 0)
                eikonal.cluffer:object-must-be-line)
  (assert-error (eikonal.cluffer:insert-item-at-position nil 234 0)
                eikonal.cluffer:object-must-be-line)
  (assert-error (eikonal.cluffer:delete-item-at-position nil 0)
                eikonal.cluffer:object-must-be-line))

(defun test-simple-line-16 ()
  (let ((line (make-instance 'eikonal.cluffer.simple-line:line))
        (cursor (make-instance
                    'eikonal.cluffer.simple-line:right-sticky-cursor)))
    (eikonal.cluffer:attach-cursor cursor line)
    (eikonal.cluffer:insert-item cursor 234)
    (assert (= (eikonal.cluffer:cursor-position cursor) 1))
    (eikonal.cluffer:beginning-of-line cursor)
    (assert (= (eikonal.cluffer:cursor-position cursor) 0))
    (eikonal.cluffer:end-of-line cursor)
    (assert (= (eikonal.cluffer:cursor-position cursor) 1))))

(defun test-simple-line-17 ()
  (let ((line (make-instance 'eikonal.cluffer.simple-line:line))
        (rc (make-instance 'eikonal.cluffer.simple-line:right-sticky-cursor)))
    (eikonal.cluffer:attach-cursor rc line)
    (eikonal.cluffer:insert-item-at-position line 234 0)
    (eikonal.cluffer:erase-item rc)
    (assert (zerop (eikonal.cluffer:item-count line)))))

(defun test-simple-line ()
  (format *trace-output* "~&; Simple line test~%")
  (test-simple-line-1)
  (test-simple-line-2)
  (test-simple-line-3)
  (test-simple-line-4)
  (test-simple-line-5)
  (test-simple-line-6)
  (test-simple-line-7)
  (test-simple-line-8)
  (test-simple-line-9)
  (test-simple-line-10)
  (test-simple-line-11)
  (test-simple-line-12)
  (test-simple-line-13)
  (test-simple-line-14)
  (test-simple-line-15)
  (test-simple-line-16)
  (test-simple-line-17))
