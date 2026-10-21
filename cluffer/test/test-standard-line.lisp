(cl:in-package #:eikonal.cluffer.test)

(defun random-position (cursor)
  (setf (eikonal.cluffer:cursor-position cursor)
        (random (1+ (eikonal.cluffer:item-count cursor)))))

(defun random-insertions-iteration ()
  (let ((linea (make-instance 'eikonal.cluffer.simple-line:line))
        (lineb (make-instance 'eikonal.cluffer.standard-line:closed-line))
        (cursorla (make-instance
                      'eikonal.cluffer.simple-line:left-sticky-cursor))
        (cursorra (make-instance
                      'eikonal.cluffer.simple-line:right-sticky-cursor))
        (cursorlb (make-instance
                      'eikonal.cluffer.standard-line:left-sticky-cursor))
        (cursorrb (make-instance
                      'eikonal.cluffer.standard-line:right-sticky-cursor)))
    (eikonal.cluffer:attach-cursor cursorla linea)
    (eikonal.cluffer:attach-cursor cursorra linea)
    (eikonal.cluffer:attach-cursor cursorlb lineb)
    (eikonal.cluffer:attach-cursor cursorrb lineb)
    (loop for size from 0 to 1000
          for pos1 = (random (1+ size))
          for pos2 = (random (1+ size))
          for item = (random 100000)
          do (setf (eikonal.cluffer:cursor-position cursorla) pos1)
             (setf (eikonal.cluffer:cursor-position cursorlb) pos1)
             (setf (eikonal.cluffer:cursor-position cursorra) pos2)
             (setf (eikonal.cluffer:cursor-position cursorrb) pos2)
             (if (zerop (random 2))
                 (progn (eikonal.cluffer:insert-item cursorla item)
                        (eikonal.cluffer:insert-item cursorlb item))
                 (progn (eikonal.cluffer:insert-item cursorra item)
                        (eikonal.cluffer:insert-item cursorrb item)))
             (assert (= (eikonal.cluffer:cursor-position cursorla)
                        (eikonal.cluffer:cursor-position cursorlb)))
             (assert (= (eikonal.cluffer:cursor-position cursorra)
                        (eikonal.cluffer:cursor-position cursorrb)))
             (assert (equalp (eikonal.cluffer:items cursorla)
                             (eikonal.cluffer:items cursorlb))))))

(defun random-insertions ()
  (loop repeat 100
        do (random-insertions-iteration)))

(defun random-deletions-iteration ()
  (let ((linea (make-instance 'eikonal.cluffer.simple-line:line))
        (lineb (make-instance 'eikonal.cluffer.standard-line:closed-line))
        (cursorla (make-instance
                      'eikonal.cluffer.simple-line:left-sticky-cursor))
        (cursorra (make-instance
                      'eikonal.cluffer.simple-line:right-sticky-cursor))
        (cursorlb (make-instance
                      'eikonal.cluffer.standard-line:left-sticky-cursor))
        (cursorrb (make-instance
                      'eikonal.cluffer.standard-line:right-sticky-cursor)))
    (eikonal.cluffer:attach-cursor cursorla linea)
    (eikonal.cluffer:attach-cursor cursorra linea)
    (eikonal.cluffer:attach-cursor cursorlb lineb)
    (eikonal.cluffer:attach-cursor cursorrb lineb)
    (loop repeat 1000
          for item = (random 100000)
          do (eikonal.cluffer:insert-item cursorla item)
             (eikonal.cluffer:insert-item cursorlb item))
    (loop for size from 1000 above 0
          for pos1 = (random size)
          for pos2 = (random size)
          do (setf (eikonal.cluffer:cursor-position cursorla) pos1)
             (setf (eikonal.cluffer:cursor-position cursorlb) pos1)
             (setf (eikonal.cluffer:cursor-position cursorra) pos2)
             (setf (eikonal.cluffer:cursor-position cursorrb) pos2)
             (if (zerop (random 2))
                 (progn (eikonal.cluffer:delete-item cursorla)
                        (eikonal.cluffer:delete-item cursorlb))
                 (progn (eikonal.cluffer:delete-item cursorra)
                        (eikonal.cluffer:delete-item cursorrb)))
             (assert (= (eikonal.cluffer:cursor-position cursorla)
                        (eikonal.cluffer:cursor-position cursorlb)))
             (assert (= (eikonal.cluffer:cursor-position cursorra)
                        (eikonal.cluffer:cursor-position cursorrb)))
             (assert (equalp (eikonal.cluffer:items cursorla)
                             (eikonal.cluffer:items cursorlb))))))

(defun random-deletions ()
  (loop repeat 100
        do (random-deletions-iteration)))

(defun test-standard-line ()
  (format *trace-output* "~&; Standard line test~%")
  (random-insertions)
  (random-deletions))
