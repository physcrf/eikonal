;;; check-updating-output.lisp --- CG1.3: CLIM updating-output cache select.
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load dev/probes/check-updating-output.lisp
;;;
;;; A pane whose display function draws inside UPDATING-OUTPUT with a
;;; cache-value: a forced redisplay paints once, a non-forced redisplay with the
;;; same cache does not re-run the body (record is selected), and changing the
;;; cache re-runs it.  This is the mechanism the block records will rely on.

(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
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

(defvar *paints* 0)
(defvar *cache* :v1)
(defvar *frame* nil)
(defvar *process* nil)

(defun draw-probe (frame pane)
  (declare (ignore frame))
  (eikonal.clim:updating-output (pane :unique-id 'probe-block
                                      :cache-value *cache*
                                      :cache-test #'equal)
    (incf *paints*)
    (eikonal.clim:draw-rectangle* pane 0 0 80 40 :filled t)))

(eikonal.clim:define-application-frame updating-output-probe () ()
  (:pane (eikonal.clim:make-pane 'eikonal.clim:application-pane
                                 :display-function 'draw-probe
                                 :incremental-redisplay t
                                 :width 200 :height 120)))

(defun wait-until (predicate &key (seconds 10))
  (loop repeat (round (* seconds 100))
        until (funcall predicate)
        do (sleep 0.01))
  (funcall predicate))

(unwind-protect
     (progn
       (setf *process*
             (eikonal.clim.sys:make-process
              (lambda ()
                (setf *frame*
                      (eikonal.clim:make-application-frame 'updating-output-probe))
                (eikonal.clim:run-frame-top-level *frame*))
              :name "updating-output probe"))
       (check "离屏 probe frame 起来"
              (and (wait-until (lambda () (and *frame*
                                               (eikonal.clim:frame-process *frame*))))
                   (progn (sleep 0.5) t)))
       (let ((pane (eikonal.clim:frame-standard-output *frame*)))
         (setf *paints* 0)
         (eikonal.clim:redisplay-frame-pane *frame* pane :force-p t)
         (eikonal.clim:redisplay-frame-pane *frame* pane)
         (check "缓存未变时不重跑 body（:select）"
                (= 1 *paints*) (format nil "paints=~s" *paints*))
         (setf *cache* :v2)
         (eikonal.clim:redisplay-frame-pane *frame* pane)
         (check "缓存变化时重跑 body（:update）"
                (= 2 *paints*) (format nil "paints=~s" *paints*))))
  (ignore-errors (eikonal.clim:frame-exit *frame*))
  (sleep 0.2)
  (ignore-errors (eikonal.clim.sys:destroy-process *process*)))

(format t "~&@@@ updating-output：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(if (zerop *failures*)
    (progn (format t "~&@@@ UPDATING-OUTPUT-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ UPDATING-OUTPUT-FAILED~%") (uiop:quit 1)))
