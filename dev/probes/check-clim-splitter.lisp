;;; check-clim-splitter.lisp --- CL2.4b offscreen splitter pane probe.
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive \
;;;     --load dev/probes/check-clim-splitter.lisp
;;;
;;; Exercises ratio allocation, keyboard ratio adjustment, pointer drag with
;;; grab/release, Escape cancel, and the disabled state.

(cl:in-package #:cl-user)
(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(setf (uiop:getenv "EIKONAL_STATE_DIR")
      (format nil "/tmp/eikonal-splitter-pane-~a/" (random 1000000)))
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.clim" :silent t))

(eikonal.clim:define-application-frame splitter-probe-frame ()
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

(defun key-event (sheet name &optional character)
  (make-instance 'eikonal.clim:key-press-event
                 :sheet sheet :x 0 :y 0
                 :key-name name
                 :key-character character))

(defun position-in-parent (sheet parent)
  (multiple-value-list
   (eikonal.clim:bounding-rectangle*
    (eikonal.clim:transform-region
     (eikonal.clim:sheet-delta-transformation sheet parent)
     (eikonal.clim:sheet-region sheet)))))

(defun press-event-local (sheet x y)
  (multiple-value-bind (native-x native-y)
      (eikonal.clim:transform-position
       (eikonal.clim:sheet-native-transformation sheet) x y)
    (make-instance 'eikonal.clim:pointer-button-press-event
                   :sheet sheet :x native-x :y native-y
                   :button eikonal.clim:+pointer-left-button+)))

(defun motion-event-local (sheet x y)
  (multiple-value-bind (native-x native-y)
      (eikonal.clim:transform-position
       (eikonal.clim:sheet-native-transformation sheet) x y)
    (make-instance 'eikonal.clim:pointer-motion-event
                   :sheet sheet :x native-x :y native-y)))

(defun release-event-local (sheet x y)
  (multiple-value-bind (native-x native-y)
      (eikonal.clim:transform-position
       (eikonal.clim:sheet-native-transformation sheet) x y)
    (make-instance 'eikonal.clim:pointer-button-release-event
                   :sheet sheet :x native-x :y native-y
                   :button eikonal.clim:+pointer-left-button+)))

(defun near (a b &optional (epsilon 0.02))
  (< (abs (- a b)) epsilon))

(defvar *frame* nil)
(defvar *process* nil)
(defvar *done* nil)
(defvar *error* nil)

(defun wait-until (predicate &key (seconds 30))
  (loop repeat (round (* seconds 100)) until (funcall predicate) do (sleep 0.01))
  (funcall predicate))

(eikonal.clim:define-command
    (com-probe-splitter :command-table splitter-probe-frame) ()
  (handler-case
      (let* ((frame eikonal.clim:*application-frame*)
             (host (eikonal.clim:find-pane-named frame 'host))
             (first (make-instance 'eikonal.clim:badge-pane
                                   :label "LEFT"))
             (second (make-instance 'eikonal.clim:badge-pane
                                    :label "RIGHT"))
             (splitter (make-instance 'eikonal.clim:splitter-pane
                                      :first first :second second
                                      :orientation :horizontal
                                      :ratio 0.5
                                      :divider-width 6
                                      :min-first 40 :min-second 40
                                      :label "main")))
        (eikonal.clim:sheet-adopt-child host splitter)
        (eikonal.clim:resize-sheet splitter 300 100)
        (eikonal.clim:move-sheet splitter 20 20)
        (eikonal.clim:activate-sheet-input-focus splitter)
        (cl-user::probe-check
         "splitter and both children are grafted"
         (and (eikonal.clim:sheet-grafted-p splitter)
              (eikonal.clim:sheet-grafted-p first)
              (eikonal.clim:sheet-grafted-p second)
              (eq (eikonal.clim:current-input-focus frame) splitter)))
        (cl-user::probe-check
         "ratio 0.5 allocates the first/second panes around the divider"
         (and (cl-user::near
               (first (cl-user::position-in-parent first splitter)) 0)
              (cl-user::near
               (third (cl-user::position-in-parent first splitter)) 147)
              (cl-user::near
               (first (cl-user::position-in-parent second splitter)) 153)
              (cl-user::near
               (third (cl-user::position-in-parent second splitter)) 300))
         (format nil "first=~s second=~s"
                 (cl-user::position-in-parent first splitter)
                 (cl-user::position-in-parent second splitter)))
        (eikonal.clim:handle-event splitter
                                   (cl-user::key-event splitter :right nil))
        (cl-user::probe-check
         "Right increases the ratio"
         (cl-user::near
          (eikonal.clim:splitter-pane-ratio splitter) 0.55)
         (format nil "ratio=~s"
                 (eikonal.clim:splitter-pane-ratio splitter)))
        (eikonal.clim:handle-event splitter
                                   (cl-user::key-event splitter :left nil))
        (eikonal.clim:handle-event splitter
                                   (cl-user::key-event splitter :left nil))
        (cl-user::probe-check
         "Left decreases the ratio"
         (cl-user::near
          (eikonal.clim:splitter-pane-ratio splitter) 0.45))
        (eikonal.clim:handle-event splitter
                                   (cl-user::key-event splitter :home nil))
        (cl-user::probe-check
         "Home clamps to the first minimum"
         (cl-user::near
          (eikonal.clim:splitter-pane-ratio splitter) (/ 40 294) 0.01))
        (eikonal.clim:handle-event splitter
                                   (cl-user::key-event splitter :end nil))
        (cl-user::probe-check
         "End clamps to the second minimum"
         (cl-user::near
          (eikonal.clim:splitter-pane-ratio splitter) (/ 254 294) 0.01))
        (setf (eikonal.clim:splitter-pane-ratio splitter) 0.5)
        (multiple-value-bind (x1 y1 x2 y2)
            (eikonal.clim.internals::%splitter-pane-divider-rectangle splitter)
          (eikonal.clim:handle-event
           splitter
           (cl-user::press-event-local
            splitter (round (+ x1 x2) 2) (round (+ y1 y2) 2)))
          (cl-user::probe-check
           "divider press starts a drag"
           (eikonal.clim:splitter-pane-dragging-p splitter))
          (eikonal.clim:handle-event
           splitter (cl-user::motion-event-local splitter 180 50))
          (cl-user::probe-check
           "pointer motion updates the ratio"
           (cl-user::near
            (eikonal.clim:splitter-pane-ratio splitter) (/ 177 294) 0.01)
           (format nil "ratio=~s"
                   (eikonal.clim:splitter-pane-ratio splitter)))
          (eikonal.clim:handle-event
           splitter (cl-user::release-event-local splitter 180 50))
          (cl-user::probe-check
           "release ends the drag"
           (not (eikonal.clim:splitter-pane-dragging-p splitter))))
        (let ((start-ratio (eikonal.clim:splitter-pane-ratio splitter)))
          (multiple-value-bind (x1 y1 x2 y2)
              (eikonal.clim.internals::%splitter-pane-divider-rectangle
               splitter)
            (eikonal.clim:handle-event
             splitter
             (cl-user::press-event-local
              splitter (round (+ x1 x2) 2) (round (+ y1 y2) 2)))
            (eikonal.clim:handle-event
             splitter (cl-user::motion-event-local splitter 220 50))
            (cl-user::probe-check
             "second drag moves away from its starting ratio"
             (not (cl-user::near
                   (eikonal.clim:splitter-pane-ratio splitter)
                   start-ratio)))
            (eikonal.clim:handle-event
             splitter
             (cl-user::key-event splitter :escape #\Escape))
            (cl-user::probe-check
             "Escape cancels the drag back to its starting ratio"
             (and (cl-user::near
                   (eikonal.clim:splitter-pane-ratio splitter)
                   start-ratio)
                  (not (eikonal.clim:splitter-pane-dragging-p splitter))))))
        (setf (eikonal.clim:splitter-pane-ratio splitter) 0.5)
        (setf (eikonal.clim:splitter-pane-disabled-p splitter) t)
        (multiple-value-bind (x1 y1 x2 y2)
            (eikonal.clim.internals::%splitter-pane-divider-rectangle splitter)
          (eikonal.clim:handle-event
           splitter
           (cl-user::press-event-local
            splitter (round (+ x1 x2) 2) (round (+ y1 y2) 2))))
        (let ((ratio (eikonal.clim:splitter-pane-ratio splitter)))
          (eikonal.clim:handle-event
           splitter (cl-user::key-event splitter :right nil))
          (cl-user::probe-check
           "disabled splitter ignores drag and keyboard changes"
           (and (not (eikonal.clim:splitter-pane-dragging-p splitter))
                (cl-user::near
                 (eikonal.clim:splitter-pane-ratio splitter) ratio))))
        (setf (eikonal.clim:splitter-pane-disabled-p splitter) nil)
        (setf cl-user::*done* t))
    (error (condition) (setf cl-user::*error* condition))))

(setf *frame* (eikonal.clim:make-application-frame 'splitter-probe-frame))
(setf *process*
      (eikonal.clim.sys:make-process
       (lambda () (eikonal.clim:run-frame-top-level *frame*))
       :name "splitter pane probe"))
(wait-until (lambda () (eikonal.clim:frame-process *frame*)))
(wait-until (lambda ()
              (member (ignore-errors (eikonal.clim:frame-state *frame*))
                      '(:enabled :shrunk)))
            :seconds 30)
(sleep 0.5)
(eikonal.clim:execute-frame-command *frame* '(com-probe-splitter))
(wait-until (lambda () (or *done* *error*)) :seconds 60)

(format t "~&@@@ SPLITTER：检查数 = ~d，失败数 = ~d~%"
        *checks* *failures*)
(when *error*
  (format t "~&@@@ 错误：~a~%" *error*))
(ignore-errors (eikonal.clim:frame-exit *frame*))
(sleep 0.5)
(ignore-errors (eikonal.clim.sys:destroy-process *process*))
(uiop:quit (if (and (zerop *failures*) (null *error*)) 0 1))
