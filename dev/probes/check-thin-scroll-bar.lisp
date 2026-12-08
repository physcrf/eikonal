;;; check-thin-scroll-bar.lisp --- CG1.6: thin-scroll-bar-pane gadget.
;;;
;;;   sbcl --non-interactive --load dev/probes/check-thin-scroll-bar.lisp
;;;
;;; Headless: the class exists, is a scroll-bar-pane, and COMPOSE-SPACE uses a
;;; 6px thickness in both orientations.

(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.clim" :silent t))

(defvar *checks* 0) (defvar *failures* 0)
(defun check (name ok &optional detail)
  (incf *checks*) (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail) ok)

(let ((v (make-instance 'eikonal.clim:thin-scroll-bar-pane :orientation :vertical))
      (h (make-instance 'eikonal.clim:thin-scroll-bar-pane :orientation :horizontal)))
  (check "是 thin-scroll-bar-pane"
         (and (typep v 'eikonal.clim:thin-scroll-bar-pane)
              (typep v 'eikonal.clim:scroll-bar-pane)))
  (let ((space (eikonal.clim:compose-space v)))
    (check "竖直厚度 6"
           (and (= 6 (eikonal.clim:space-requirement-width space))
                (= 6 (eikonal.clim:space-requirement-max-width space)))))
  (let ((space (eikonal.clim:compose-space h)))
    (check "水平厚度 6"
           (and (= 6 (eikonal.clim:space-requirement-height space))
                (= 6 (eikonal.clim:space-requirement-max-height space))))))

(format t "~&@@@ THIN-SCROLL-BAR：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(if (zerop *failures*)
    (progn (format t "~&@@@ THIN-SCROLL-BAR-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ THIN-SCROLL-BAR-FAILED~%") (uiop:quit 1)))
