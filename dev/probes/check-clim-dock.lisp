;;; check-clim-dock.lisp --- CL2.4b offscreen dock layout probe.
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive \
;;;     --load dev/probes/check-clim-dock.lisp
;;;
;;; Verifies fixed top/bottom/left/right allocation around the center and
;;; live side-size changes.

(cl:in-package #:cl-user)
(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(setf (uiop:getenv "EIKONAL_STATE_DIR")
      (format nil "/tmp/eikonal-dock-pane-~a/" (random 1000000)))
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.clim" :silent t))

(eikonal.clim:define-application-frame dock-probe-frame ()
  ()
  (:geometry :width 640 :height 480)
  (:panes (host :overlay-pane))
  (:layouts (default host)))

(defvar *checks* 0)
(defvar *failures* 0)
(defun probe-check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail)
  (finish-output)
  ok)

(defun position-in-parent (sheet parent)
  (multiple-value-list
   (eikonal.clim:bounding-rectangle*
    (eikonal.clim:transform-region
     (eikonal.clim:sheet-delta-transformation sheet parent)
     (eikonal.clim:sheet-region sheet)))))

(defun near (a b &optional (epsilon 0.02))
  (< (abs (- a b)) epsilon))

(defun region-is (sheet parent expected)
  (let ((actual (cl-user::position-in-parent sheet parent)))
    (and (= (length actual) 4)
         (every #'cl-user::near actual expected))))

(defvar *frame* nil)
(defvar *process* nil)
(defvar *done* nil)
(defvar *error* nil)

(defun wait-until (predicate &key (seconds 30))
  (loop repeat (round (* seconds 100)) until (funcall predicate) do (sleep 0.01))
  (funcall predicate))

(eikonal.clim:define-command
    (com-probe-dock :command-table dock-probe-frame) ()
  (handler-case
      (let* ((frame eikonal.clim:*application-frame*)
             (host (eikonal.clim:find-pane-named frame 'host))
             (center (make-instance 'eikonal.clim:badge-pane :label "C"))
             (left (make-instance 'eikonal.clim:badge-pane :label "L"))
             (right (make-instance 'eikonal.clim:badge-pane :label "R"))
             (top (make-instance 'eikonal.clim:badge-pane :label "T"))
             (bottom (make-instance 'eikonal.clim:badge-pane :label "B"))
             (dock (make-instance 'eikonal.clim:dock-pane
                                  :center center
                                  :left left :right right
                                  :top top :bottom bottom
                                  :left-width 50 :right-width 50
                                  :top-height 30 :bottom-height 20
                                  :label "main")))
        (eikonal.clim:sheet-adopt-child host dock)
        (eikonal.clim:resize-sheet dock 300 200)
        (eikonal.clim:move-sheet dock 20 20)
        (cl-user::probe-check
         "dock and all five children are grafted"
         (and (eikonal.clim:sheet-grafted-p dock)
              (every #'eikonal.clim:sheet-grafted-p
                     (list center left right top bottom))))
        (cl-user::probe-check
         "fixed sides surround the center"
         (and (cl-user::region-is top dock '(0 0 300 30))
              (cl-user::region-is bottom dock '(0 180 300 200))
              (cl-user::region-is left dock '(0 30 50 180))
              (cl-user::region-is right dock '(250 30 300 180))
              (cl-user::region-is center dock '(50 30 250 180)))
         (format nil "top=~s bottom=~s left=~s right=~s center=~s"
                 (cl-user::position-in-parent top dock)
                 (cl-user::position-in-parent bottom dock)
                 (cl-user::position-in-parent left dock)
                 (cl-user::position-in-parent right dock)
                 (cl-user::position-in-parent center dock)))
        (setf (eikonal.clim:dock-pane-left-width dock) 80)
        (cl-user::probe-check
         "changing the left width reallocates the left/center panes"
         (and (cl-user::region-is left dock '(0 30 80 180))
              (cl-user::region-is center dock '(80 30 250 180))))
        (setf (eikonal.clim:dock-pane-top-height dock) 40)
        (cl-user::probe-check
         "changing the top height reallocates top/center/left"
         (and (cl-user::region-is top dock '(0 0 300 40))
              (cl-user::region-is left dock '(0 40 80 180))
              (cl-user::region-is center dock '(80 40 250 180))))
        (cl-user::probe-check "dock label is accessible"
                              (equal "main"
                                     (eikonal.clim:dock-pane-label dock)))
        (setf cl-user::*done* t))
    (error (condition) (setf cl-user::*error* condition))))

(setf *frame* (eikonal.clim:make-application-frame 'dock-probe-frame))
(setf *process*
      (eikonal.clim.sys:make-process
       (lambda () (eikonal.clim:run-frame-top-level *frame*))
       :name "dock pane probe"))
(wait-until (lambda () (eikonal.clim:frame-process *frame*)))
(wait-until (lambda ()
              (member (ignore-errors (eikonal.clim:frame-state *frame*))
                      '(:enabled :shrunk)))
            :seconds 30)
(sleep 0.5)
(eikonal.clim:execute-frame-command *frame* '(com-probe-dock))
(wait-until (lambda () (or *done* *error*)) :seconds 60)

(format t "~&@@@ DOCK：检查数 = ~d，失败数 = ~d~%"
        *checks* *failures*)
(when *error*
  (format t "~&@@@ 错误：~a~%" *error*))
(ignore-errors (eikonal.clim:frame-exit *frame*))
(sleep 0.5)
(ignore-errors (eikonal.clim.sys:destroy-process *process*))
(uiop:quit (if (and (zerop *failures*) (null *error*)) 0 1))
