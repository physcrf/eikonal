;;; check-icon-button.lisp --- CG1.6: icon-button-pane gadget.
;;;
;;;   sbcl --non-interactive --load dev/probes/check-icon-button.lisp
;;;
;;; Headless: the class is a push-button-pane, carries the icon painter and
;;; reports a square space requirement of ICON-SIZE.

(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.clim" :silent t))

(defvar *checks* 0) (defvar *failures* 0)
(defun check (name ok &optional detail)
  (incf *checks*) (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail) ok)

(let* ((called nil)
       (pane (make-instance 'eikonal.clim:icon-button-pane
                            :icon (lambda (stream x1 y1 x2 y2)
                                    (declare (ignore stream x1 y1 x2 y2))
                                    (setf called t))
                            :icon-size 20)))
  (check "是 icon-button-pane / push-button-pane"
         (and (typep pane 'eikonal.clim:icon-button-pane)
              (typep pane 'eikonal.clim:push-button-pane)))
  (check "icon 与 icon-size 保留"
         (and (functionp (eikonal.clim.internals::icon-button-icon pane))
              (= 20 (eikonal.clim.internals::icon-button-icon-size pane))))
  (let ((space (eikonal.clim:compose-space pane)))
    (check "space requirement 为 20×20"
           (and (= 20 (eikonal.clim:space-requirement-width space))
                (= 20 (eikonal.clim:space-requirement-height space)))))
  (funcall (eikonal.clim.internals::icon-button-icon pane) pane 0 0 20 20)
  (check "icon painter 可调用" called))

(format t "~&@@@ ICON-BUTTON：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(if (zerop *failures*)
    (progn (format t "~&@@@ ICON-BUTTON-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ ICON-BUTTON-FAILED~%") (uiop:quit 1)))
