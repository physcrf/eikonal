;;; check-progress-bar.lisp --- CG1.6: the progress-bar gadget.
;;;
;;;   sbcl --non-interactive --load dev/probes/check-progress-bar.lisp
;;;
;;; Headless: checks the public class, value/range defaults, fraction calculation
;;; and the space requirement (no medium drawing).

(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.clim" :silent t))

(defvar *checks* 0) (defvar *failures* 0)
(defun check (name ok &optional detail)
  (incf *checks*) (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail) ok)

(let ((pane (make-instance 'eikonal.clim:progress-bar-pane
                            :value 5 :min-value 0 :max-value 10)))
  (check "是 progress-bar-pane" (typep pane 'eikonal.clim:progress-bar-pane))
  (check "value/range 保留"
         (and (= 5 (eikonal.clim:gadget-value pane))
              (= 0 (eikonal.clim:gadget-min-value pane))
              (= 10 (eikonal.clim:gadget-max-value pane))))
  (check "fraction = 0.5"
         (= 1/2 (eikonal.clim.internals::progress-bar-fraction pane)))
  (setf (eikonal.clim:gadget-value pane) 20)
  (check "超出范围时 fraction 夹到 1"
         (= 1 (eikonal.clim.internals::progress-bar-fraction pane)))
  (let ((space (eikonal.clim:compose-space pane)))
    (check "space requirement 宽度 fill、固定高度"
           (and (= 8 (eikonal.clim:space-requirement-height space))
                (eq eikonal.clim:+fill+
                    (eikonal.clim:space-requirement-max-width space))))))

(format t "~&@@@ PROGRESS-BAR：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(if (zerop *failures*)
    (progn (format t "~&@@@ PROGRESS-BAR-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ PROGRESS-BAR-FAILED~%") (uiop:quit 1)))
