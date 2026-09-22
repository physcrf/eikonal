(cl:in-package #:eikonal.cluffer.test)

(defun check-lines-same (line1 line2)
  (assert (= (eikonal.cluffer:item-count line1) (eikonal.cluffer:item-count line2)))
  (assert (equalp (eikonal.cluffer:items line1) (eikonal.cluffer:items line1))))

(defun check-buffers-probably-same (buffer1 buffer2)
  (assert (= (eikonal.cluffer:line-count buffer1) (eikonal.cluffer:line-count buffer2)))
  (assert (= (eikonal.cluffer:item-count buffer1) (eikonal.cluffer:item-count buffer2)))
  (loop for i from 0 below (eikonal.cluffer:line-count buffer1)
        when (< (random 1.0) 0.1)
          do (check-lines-same (eikonal.cluffer:find-line buffer1 i)
                               (eikonal.cluffer:find-line buffer2 i))))

(defparameter *operations* '())

(defparameter *recording-p* nil)

(defun record (operation)
  (when *recording-p*
    (format t "~s~%" operation)
    (push operation *operations*)))

(defun join (line1 line2 line-number)
  (record `(join ,line-number))
  (eikonal.cluffer:join-line line1)
  (eikonal.cluffer:join-line line2))

(defun split (line1 line2 line-number position)
  (record `(split ,line-number ,position))
  (eikonal.cluffer:split-line-at-position line1 position)
  (eikonal.cluffer:split-line-at-position line2 position))

(defun random-split (line1 line2 line-number)
  (let ((position (random (1+ (eikonal.cluffer:item-count line1)))))
    (split line1 line2 line-number position)))

(defun insert (line1 line2 line-number position item)
  (record `(insert ,line-number ,position ,item))
  (eikonal.cluffer:insert-item-at-position line1 item position)
  (eikonal.cluffer:insert-item-at-position line2 item position))

(defun random-insert (line1 line2 line-number)
  (let ((position (random (1+ (eikonal.cluffer:item-count line1))))
        (item (random 100000)))
    (insert line1 line2 line-number position item)))

(defun delete (line1 line2 line-number position)
  (record `(delete ,line-number ,position))
  (eikonal.cluffer:delete-item-at-position line1 position)
  (eikonal.cluffer:delete-item-at-position line2 position))

(defun random-delete (line1 line2 line-number)
  (let ((position (random (eikonal.cluffer:item-count line1))))
    (delete line1 line2 line-number position)))

(defun random-operation (line1 line2 line-number)
  (cond ((and (not (eikonal.cluffer:last-line-p line1)) (< (random 1.0) 0.001))
         (join line1 line2 line-number)
         (values -1 0))
        ((< (random 1.0) 0.002)
         (random-split line1 line2 line-number)
         (values 1 0))
        ((and (plusp (eikonal.cluffer:item-count line1)) (< (random 1.0) 0.4))
         (random-delete line1 line2 line-number)
         (values 0 -1))
        (t
         (random-insert line1 line2 line-number)
         (values 0 1))))

(defun test-standard-buffer-1 (n)
  (setf *operations* '())
  (let* ((line1 (make-instance 'eikonal.cluffer.simple.line:line))
         (buffer1 (make-instance 'eikonal.cluffer.simple.buffer:buffer
                    :initial-line line1))
         (line2 (make-instance 'eikonal.cluffer.standard.line:open-line))
         (buffer2 (make-instance 'eikonal.cluffer.standard.buffer:buffer
                    :initial-line line2))
         (lc 1)
         (ic 0))
    (loop repeat n
          for line-number = (random (eikonal.cluffer:line-count buffer1))
          do (multiple-value-bind (dl di)
                 (random-operation (eikonal.cluffer:find-line buffer1 line-number)
                                   (eikonal.cluffer:find-line buffer2 line-number)
                                   line-number)
               (incf lc dl)
               (incf ic di)
               (assert (= (eikonal.cluffer:line-count buffer1) lc))
               (assert (= (eikonal.cluffer:line-count buffer2) lc))
               (assert (= (eikonal.cluffer:item-count buffer1) ic))
               (assert (= (eikonal.cluffer:item-count buffer2) ic))))))

(defun replay (operations)
  (let* ((line1 (make-instance 'eikonal.cluffer.simple.line:line))
         (buffer1 (make-instance 'eikonal.cluffer.simple.buffer:buffer
                    :initial-line line1))
         (line2 (make-instance 'eikonal.cluffer.standard.line:open-line))
         (buffer2 (make-instance 'eikonal.cluffer.standard.buffer:buffer
                    :initial-line line2)))
    (loop for (name line-number . arguments) in operations
          for line1 = (eikonal.cluffer:find-line buffer1 line-number)
          for line2 = (eikonal.cluffer:find-line buffer2 line-number)
          do (apply name line1 line2 line-number arguments))
    (values buffer1 buffer2)))

(defun test-standard-buffer ()
  (format *trace-output* "~&; Standard buffer test~%")
  (loop repeat 30
        do (test-standard-buffer-1 30000)))
