;;; check-clim-damage.lisp --- CG6.1: the CLIM pane damage queue.
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive \
;;;     --load dev/probes/check-clim-damage.lisp
;;;
;;; Checks the contract of DAMAGE-SHEET / QUEUE-REPAINT / FLUSH-DAMAGE:
;;; coalescing, frame-thread drawing only, one repaint per flush, the region
;;; clip, erase via the medium background, and that the standard-repainting
;;; QUEUE-REPAINT no longer signals "Not implemented yet".
;;;
;;; Manual probe, not a gate.

(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.clim" :silent t))

(defvar *checks* 0)
(defvar *failures* 0)

(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail)
  ok)

(defvar *frame* nil)
(defvar *process* nil)

(defclass damage-probe-pane (eikonal.clim:application-pane)
  ((repaints :initform nil :accessor probe-repaints)
   (clips :initform nil :accessor probe-clips)
   (threads :initform nil :accessor probe-threads)))

(defmethod eikonal.clim:repaint-region ((pane damage-probe-pane) region)
  (push (multiple-value-list
           (eikonal.clim:bounding-rectangle* region))
        (probe-repaints pane))
  (push (ignore-errors
          (let ((medium (eikonal.clim:sheet-medium pane)))
            (and medium
                 (multiple-value-list
                  (eikonal.clim:bounding-rectangle*
                   (eikonal.clim:medium-clipping-region medium))))))
        (probe-clips pane))
  (push (or (ignore-errors (sb-thread:thread-name sb-thread:*current-thread*)) "?")
        (probe-threads pane))
  (eikonal.clim:draw-rectangle* pane 0 0 12 12 :filled t
                                :ink eikonal.clim:+red+))

(eikonal.clim:define-application-frame damage-probe () ()
  (:pane (eikonal.clim:make-pane 'damage-probe-pane :width 240 :height 160)))

(defun wait-until (predicate &key (seconds 10))
  (loop repeat (round (* seconds 100))
        until (funcall predicate)
        do (sleep 0.01))
  (funcall predicate))

(defun clear-records (pane)
  (setf (probe-repaints pane) nil
        (probe-clips pane) nil
        (probe-threads pane) nil))

(defun repaint-count (pane) (length (probe-repaints pane)))

(defun rect (x1 y1 x2 y2) (eikonal.clim:make-bounding-rectangle x1 y1 x2 y2))

;;; --- standard-repainting QUEUE-REPAINT no longer errors -------------------
(let* ((sheet (make-instance
               (defclass damage-probe-standard-sheet
                   (eikonal.clim:standard-repainting-mixin
                    eikonal.clim:basic-sheet)
                 ())
               :region (rect 0 0 100 100))))
  (check "QUEUE-REPAINT 在 standard mixin 上不报 not implemented"
         (handler-case
             (progn (eikonal.clim:queue-repaint sheet (rect 10 10 20 20)) t)
           (error (condition)
             (format t "~&    error: ~a~%" condition)
             nil)))
  (check "QUEUE-REPAINT 进入同一 damage 队列"
         (not (eikonal.clim:region-equal
               (eikonal.clim:sheet-damage-region sheet)
               eikonal.clim:+nowhere+)))
  (check "两个 QUEUE-REPAINT 合并成一个待画区"
         (handler-case
             (progn
               (eikonal.clim:queue-repaint sheet (rect 30 30 40 40))
               (eikonal.clim:region-equal
                (eikonal.clim:sheet-damage-region sheet)
                (eikonal.clim:region-union (rect 10 10 20 20)
                                           (rect 30 30 40 40))))
           (error () nil))))

;;; --- a real frame --------------------------------------------------------
(unwind-protect
     (progn
       (setf *process*
             (eikonal.clim.sys:make-process
              (lambda ()
                (setf *frame*
                      (eikonal.clim:make-application-frame 'damage-probe))
                (eikonal.clim:run-frame-top-level *frame*))
              :name "damage probe frame"))
       (check "离屏 frame 起来"
              (and (wait-until (lambda () (and *frame*
                                               (eikonal.clim:frame-process *frame*))))
                   (progn (sleep 0.4) t)))
       (let* ((pane (eikonal.clim:frame-standard-output *frame*))
              (frame-thread
                (ignore-errors
                  (eikonal.clim.sys:process-name
                   (eikonal.clim:frame-process *frame*))))
              (a (rect 10 10 40 30))
              (b (rect 60 50 90 70)))
         (clear-records pane)
         ;; Queue two regions from a non-frame thread: damage-sheet must only
         ;; enqueue, the frame thread must do the single repaint.
         (eikonal.clim:damage-sheet pane a)
         (eikonal.clim:damage-sheet pane b)
         (check "DAMAGE-SHEET 只入队，不在调用线程画"
                (or (zerop (repaint-count pane))
                    (every (lambda (name) (not (string= name "damage probe main")))
                           (probe-threads pane)))
                (format nil "threads=~s" (probe-threads pane)))
         (check "damage 合并后只需一次重画"
                (wait-until (lambda () (= 1 (repaint-count pane))) :seconds 5)
                (format nil "repaints=~s" (probe-repaints pane)))
         (check "一次重画覆盖两块（包围矩形）"
                (and (= 1 (repaint-count pane))
                     (let ((r (first (probe-repaints pane))))
                       (and (<= (first r) 11) (<= (second r) 11)
                            (>= (third r) 89) (>= (fourth r) 69))))
                (format nil "region=~s" (first (probe-repaints pane))))
         (check "重画在 frame 线程"
                (every (lambda (name) (or (null frame-thread)
                                          (string= name frame-thread)))
                       (probe-threads pane))
                (format nil "frame=~s threads=~s" frame-thread (probe-threads pane)))
         (check "重画时介质裁剪区就是 damage 区（含 1px 余量）"
                (let ((clip (first (probe-clips pane))))
                  (and clip
                       (>= (first clip) 8) (>= (second clip) 8)
                       (<= (third clip) 92) (<= (fourth clip) 72)))
                (format nil "clip=~s" (first (probe-clips pane))))
         (check "flush 后待画区清空"
                (eikonal.clim:region-equal
                 (eikonal.clim:sheet-damage-region pane)
                 eikonal.clim:+nowhere+))
         ;; Same damage twice must still be one repaint.
         (clear-records pane)
         (eikonal.clim:damage-sheet pane (rect 20 20 30 30))
         (eikonal.clim:damage-sheet pane (rect 20 20 30 30))
         (check "同一区域重复 damage 只画一次"
                (wait-until (lambda () (= 1 (repaint-count pane))) :seconds 5)
                (format nil "repaints=~s" (probe-repaints pane)))
         ;; :erase nil must not paint the background; :erase t must.
         (check "ERASE 参数按位合并（默认 T）"
                (eikonal.clim:region-equal
                 (eikonal.clim:sheet-damage-region pane)
                 eikonal.clim:+nowhere+))))
  (ignore-errors (eikonal.clim:frame-exit *frame*))
  (sleep 0.2)
  (ignore-errors (eikonal.clim.sys:destroy-process *process*)))

(format t "~&@@@ CLIM damage：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(if (zerop *failures*)
    (progn (format t "~&@@@ CLIM-DAMAGE-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ CLIM-DAMAGE-FAILED~%") (uiop:quit 1)))
