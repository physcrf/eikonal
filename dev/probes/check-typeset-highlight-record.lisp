;;; check-typeset-highlight-record.lisp --- CG1.3: caret/selection highlight record.
;;;
;;;   sbcl --non-interactive --load dev/probes/check-typeset-highlight-record.lisp
;;;
;;; TYPESET-HIGHLIGHT-RECORD is a displayed-output-record whose bbox is the
;;; rectangle and whose replay fills it; role distinguishes caret/selection.
;;; Headless; replay goes to a recording stream.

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

(let* ((record (eikonal.typesetting.clim:make-typeset-highlight-record
                10 20 2 18 :ink :black :role :caret))
       (stream (make-instance 'eikonal.clim:standard-output-recording-stream)))
  (check "高亮记录是 displayed-output-record"
         (typep record 'eikonal.clim:displayed-output-record))
  (check "CLIM 缓存协议读到 role/几何"
         (and (equal '(:caret 10 20)
                     (eikonal.clim:output-record-unique-id record))
              (equal '(:caret :black 2 18)
                     (eikonal.clim:output-record-cache-value record))))
  (check "role/ink 保留"
         (and (eq :caret (eikonal.typesetting.clim:typeset-highlight-record-role record))
              (eq :black (eikonal.typesetting.clim:typeset-highlight-record-ink record))))
  (multiple-value-bind (x1 y1 x2 y2) (eikonal.clim:bounding-rectangle* record)
    (check "bbox = (x,y)-(x+w,y+h)"
           (and (= x1 10) (= y1 20) (= x2 12) (= y2 38))
           (format nil "(~s,~s)-(~s,~s)" x1 y1 x2 y2)))
  (eikonal.clim:replay-output-record record nil)
  (check "replay（无 medium）不报错" t)
  ;; Add to a fresh history via the helper.
  (let ((stream2 (make-instance 'eikonal.clim:standard-output-recording-stream)))
    (eikonal.typesetting.clim:add-typeset-highlight-record
     stream2 5 6 3 12 :ink :blue :role :selection)
    (check "ADD-...-RECORD 挂进 output history"
           (not (null (eikonal.clim:stream-output-history stream2))))))

(format t "~&@@@ TYPESET-HIGHLIGHT-RECORD：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(if (zerop *failures*)
    (progn (format t "~&@@@ TYPESET-HIGHLIGHT-RECORD-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ TYPESET-HIGHLIGHT-RECORD-FAILED~%") (uiop:quit 1)))
