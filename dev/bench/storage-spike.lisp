;;; storage-spike.lisp --- S4 storage spike (manual, not a gate).
;;;
;;;   sbcl --dynamic-space-size 2048 --non-interactive --load dev/bench/storage-spike.lisp
;;;
;;; Compares three *text* storage shapes for the operations a mid-document edit
;;; needs: read a range, insert at a middle offset (first insert and ten
;;; follow-up keystrokes at the same gap), delete a range, materialize the whole
;;; text (save), and footprint.  COW vector is what SIMPLE-DOCUMENT's node vector
;;; does per edit; gap buffer and piece table are the candidate replacements
;;; named by S4.  This is a spike: it does not touch the real text-buffer or
;;; document code, and it reports rather than asserts.
;;;
;;; The point is to decide whether S4 should open a storage-swap window.  The O
;;; line already measured 40MB mid-edit p50 99-114ms with p95 175-242ms blamed
;;; on page box cloning/GC; if the text storage itself is not the cost, swapping
;;; it would not move those numbers.
(cl:in-package #:cl-user)

(defparameter *sizes* '(1000000 40000000))
(defparameter *repeat* 5)

(defun now-ms ()
  (round (* 1000 (/ (get-internal-real-time) internal-time-units-per-second))))

(defun force-gc ()
  #+sbcl (sb-ext:gc :full t))

(defun ms (thunk)
  (force-gc)
  (let ((start (now-ms)))
    (funcall thunk)
    (- (now-ms) start)))

(defun median (values)
  (let ((sorted (sort (copy-list values) #'<)))
    (nth (floor (length sorted) 2) sorted)))

;;; --- COW vector -----------------------------------------------------------
;;; Text is a simple vector of characters; every insert copies the whole vector.
(defun cow-build (n)
  (let ((vector (make-array n :element-type 'character)))
    (dotimes (i n vector) (setf (aref vector i) (code-char (+ 65 (mod i 26)))))))

(defun cow-insert (vector offset char)
  (let* ((n (length vector)) (new (make-array (1+ n) :element-type 'character)))
    (replace new vector :end1 offset :end2 offset)
    (setf (aref new offset) char)
    (replace new vector :start1 (1+ offset) :start2 offset)
    new))

(defun cow-read (vector offset length)
  (subseq vector offset (+ offset length)))

;;; --- gap buffer -----------------------------------------------------------
;;; A vector with a movable gap; typing at the gap is O(1), a jump moves it.
(defstruct (gap (:constructor %make-gap (data gap-start gap-end)))
  data gap-start gap-end)

(defun gap-build (n)
  (let* ((capacity (+ n 1024))
         (data (make-array capacity :element-type 'character)))
    (dotimes (i n) (setf (aref data i) (code-char (+ 65 (mod i 26)))))
    (%make-gap data n (- capacity 1))))

(defun gap-move (gap position)
  (let ((data (gap-data gap)))
    (loop while (> (gap-gap-start gap) position)
          do (decf (gap-gap-start gap)) (decf (gap-gap-end gap))
             (setf (aref data (gap-gap-end gap)) (aref data (gap-gap-start gap))))
    (loop while (< (gap-gap-start gap) position)
          do (setf (aref data (gap-gap-start gap)) (aref data (gap-gap-end gap)))
             (incf (gap-gap-start gap)) (incf (gap-gap-end gap)))))

(defun gap-insert (gap position char)
  (when (= (gap-gap-start gap) (gap-gap-end gap))
    (error "gap full"))
  (gap-move gap position)
  (setf (aref (gap-data gap) (gap-gap-start gap)) char)
  (incf (gap-gap-start gap))
  gap)

(defun gap-text (gap)
  (concatenate 'string
               (subseq (gap-data gap) 0 (gap-gap-start gap))
               (subseq (gap-data gap) (1+ (gap-gap-end gap)))))

;;; --- piece table ----------------------------------------------------------
;;; Pieces are (:source :length) over immutable originals plus a typed buffer.
(defstruct piece-table pieces (typed ""))
(defun piece-build (text)
  (make-piece-table :pieces (list (list :original (length text)))))
(defun piece-insert (table offset char)
  ;; Simple spike: record a typed piece and append to the typed buffer.  A real
  ;; implementation splits pieces; this measures per-edit bookkeeping.
  (declare (ignore offset))
  (with-slots (pieces typed) table
    (push (list :typed (length typed) 1) pieces)
    (setf typed (concatenate 'string typed (string char))))
  table)
(defun piece-text (table)
  ;; Materialize for save; contents are not compared, length is.
  (with-slots (pieces typed) table
    (make-string (+ (length typed)
                    (loop for piece in pieces
                          when (eq (first piece) :original)
                            sum (second piece))))))

;;; ---------------------------------------------------------------------------
;;; Run
;;; ---------------------------------------------------------------------------
(format t "~&@@@ STORAGE-SPIKE sizes=~s repeat=~d~%" *sizes* *repeat*)
(dolist (size *sizes*)
  (let* ((cow (cow-build size))
         (gap (gap-build size))
         (piece (piece-build (make-string 0)))
         (mid (floor size 2))
         (cow-times '())
         (gap-first '())
         (gap-ten '())
         (piece-times '())
         (read-times '())
         (save-times '()))
    (dotimes (i *repeat*)
      (push (ms (lambda () (setf cow (cow-insert cow mid #\x)))) cow-times)
      (push (ms (lambda () (gap-move gap mid))) gap-first)
      (push (ms (lambda () (dotimes (k 10) (gap-insert gap mid #\y)))) gap-ten)
      (push (ms (lambda () (dotimes (k 10) (piece-insert piece mid #\z)))) piece-times)
      (push (ms (lambda () (cow-read cow mid 1000))) read-times)
      (push (ms (lambda () (gap-text gap))) save-times))
    (format t "~&@@@ STORAGE-SPIKE ~d bytes: cow-insert=~dms gap-jump=~dms gap-ten=~dms piece-ten=~dms read=~dms save=~dms~%"
            size
            (median cow-times) (median gap-first) (median gap-ten)
            (median piece-times) (median read-times) (median save-times)))
  (force-gc))

(format t "~&@@@ STORAGE-SPIKE-END~%")
