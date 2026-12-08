;;; check-typeset-block-record.lisp --- CG1.3: block-level output record.
;;;
;;;   sbcl --non-interactive --load dev/probes/check-typeset-block-record.lisp
;;;
;;; TYPESET-BLOCK-RECORD takes its bounding rectangle from the layout box
;;; (width, height+depth) and REPLAY-OUTPUT-RECORD calls the painter with the
;;; record position and offsets.  Headless; the painter is a recording lambda.

(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.typesetting.clim" :silent t))

(defvar *checks* 0)
(defvar *failures* 0)

(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail)
  ok)

(let* ((box (eikonal.typesetting:make-box :width 120 :height 20 :depth 5))
       (calls '())
       (record (eikonal.typesetting.clim:make-typeset-block-record
                box :x 10 :y 30 :unique-id :probe-block :cache-value :epoch-1
                :painter (lambda (stream layout x y)
                           (push (list stream layout x y) calls)))))
  (check "CLIM 缓存协议读到 unique-id/cache-value"
         (and (eq :probe-block
                  (eikonal.clim:output-record-unique-id record))
              (eq :epoch-1
                  (eikonal.clim:output-record-cache-value record))))
  (check "unique-id / cache-value 保留"
         (and (eq :probe-block (eikonal.typesetting.clim:typeset-block-record-unique-id record))
              (eq :epoch-1 (eikonal.typesetting.clim:typeset-block-record-cache-value record))))
  (check "块记录是 CLIM displayed-output-record"
         (typep record 'eikonal.clim:displayed-output-record))
  (multiple-value-bind (x1 y1 x2 y2) (eikonal.clim:bounding-rectangle* record)
    (check "bbox 来自 layout box"
           (and (= x1 10) (= y1 30) (= x2 130) (= y2 55))
           (format nil "(~s,~s)-(~s,~s)" x1 y1 x2 y2)))
  (eikonal.clim:replay-output-record record nil)
  (destructuring-bind (stream layout x y) (first calls)
    (check "replay 调 painter 并传位置"
           (and (null stream) (eq layout box) (= x 10) (= y 30))
           (format nil "~s" (first calls))))
  (eikonal.clim:replay-output-record record nil eikonal.clim:+everywhere+ 3 4)
  (destructuring-bind (stream layout x y) (first calls)
    (declare (ignore stream layout))
    (check "replay 叠加 x/y offset"
           (and (= x 13) (= y 34))
           (format nil "x=~s y=~s" x y)))
  (setf calls nil)
  (eikonal.clim:replay-output-record
   record nil (eikonal.clim:make-rectangle* 1000 1000 1100 1100))
  (check "region 不相交时跳过 painter" (null calls) (format nil "calls=~s" calls))
  (eikonal.clim:replay-output-record
   record nil (eikonal.clim:make-rectangle* 0 0 200 200))
  (check "region 相交时调 painter" (= 1 (length calls))
         (format nil "calls=~d" (length calls)))
  ;; CLIM 输出历史：块记录能作为普通 output record 挂进去并被遍历。
  (let* ((stream (make-instance 'eikonal.clim:standard-output-recording-stream))
         (history (eikonal.clim:stream-output-history stream))
         (added (eikonal.typesetting.clim:add-typeset-block-record
                 stream box :x 10 :y 30
                 :painter (lambda (stream layout x y)
                            (declare (ignore stream))
                            (push (list layout x y) calls)))))
    (check "add-typeset-block-record 加入记录"
           (= 1 (eikonal.clim:output-record-count history))
           (format nil "count=~s" (eikonal.clim:output-record-count history)))
    (check "记录 parent 是 output history"
           (eq (eikonal.clim:output-record-parent added) history))
    (let ((seen nil))
      (eikonal.clim:map-over-output-records (lambda (child) (setf seen child)) history)
      (check "output history 遍历到块记录" (eq added seen)))))

(format t "~&@@@ typeset block record：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(if (zerop *failures*)
    (progn (format t "~&@@@ TYPESET-BLOCK-RECORD-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ TYPESET-BLOCK-RECORD-FAILED~%") (uiop:quit 1)))
