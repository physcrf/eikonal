;;; check-clipping-slot.lisp --- CG1.6: public clipping-slot-pane behaviour.
;;;
;;;   sbcl --non-interactive --load dev/probes/check-clipping-slot.lisp
;;;
;;; The pane can be zero-width (min-width 0) while its child keeps its natural
;;; width; a disabled child is not composed/allocated.  Headless, no frame.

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

(defclass probe-fixed-pane (eikonal.clim:basic-pane) ())

(defmethod eikonal.clim:compose-space ((pane probe-fixed-pane) &key width height)
  (declare (ignore pane width height))
  (eikonal.clim:make-space-requirement :width 50 :min-width 50 :max-width 50
                                       :height 10 :min-height 10 :max-height 10))

(let* ((slot (make-instance 'eikonal.clim:clipping-slot-pane))
       (child (make-instance 'probe-fixed-pane)))
  (eikonal.clim:sheet-adopt-child slot child)
  (let ((sr (eikonal.clim:compose-space slot)))
    (check "clipping-slot 的 min-width 是 0"
           (zerop (eikonal.clim:space-requirement-min-width sr))
           (format nil "~s" sr))
    (check "compose-space 取 child 的自然宽"
           (= 50 (eikonal.clim:space-requirement-width sr))
           (format nil "~s" sr)))
  (setf (eikonal.clim:sheet-enabled-p child) nil)
  (check "disabled child 仍能 compose（不报错）"
         (handler-case (progn (eikonal.clim:compose-space slot) t)
           (error () nil))))

(format t "~&@@@ clipping slot：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(if (zerop *failures*)
    (progn (format t "~&@@@ CLIPPING-SLOT-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ CLIPPING-SLOT-FAILED~%") (uiop:quit 1)))
