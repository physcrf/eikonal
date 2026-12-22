;;; check-clim-feedback.lisp --- CL2.4a offscreen feedback pane probe.
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive \
;;;     --load dev/probes/check-clim-feedback.lisp
;;;
;;; Exercises alert/empty-state keyboard and pointer actions, disabled action
;;; states, and spinner/skeleton animation start/stop across command-loop idle
;;; periods (the same graft/degraft lifecycle an overlay shell uses).

(cl:in-package #:cl-user)
(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(setf (uiop:getenv "EIKONAL_STATE_DIR")
      (format nil "/tmp/eikonal-feedback-pane-~a/" (random 1000000)))
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.clim" :silent t))

(eikonal.clim:define-application-frame feedback-probe-frame ()
  ()
  (:geometry :width 720 :height 560)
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

(defun press-event-local (sheet x y)
  (multiple-value-bind (native-x native-y)
      (eikonal.clim:transform-position
       (eikonal.clim:sheet-native-transformation sheet) x y)
    (make-instance 'eikonal.clim:pointer-button-press-event
                   :sheet sheet :x native-x :y native-y
                   :button eikonal.clim:+pointer-left-button+)))

(defvar *frame* nil)
(defvar *process* nil)
(defvar *setup-done* nil)
(defvar *stop-done* nil)
(defvar *final-done* nil)
(defvar *error* nil)
(defvar *alert* nil)
(defvar *alert-count* 0)
(defvar *empty* nil)
(defvar *empty-count* 0)
(defvar *spinner* nil)
(defvar *skeleton* nil)
(defvar *spinner-phase* 0)
(defvar *skeleton-phase* 0)

(defun wait-until (predicate &key (seconds 30))
  (loop repeat (round (* seconds 100)) until (funcall predicate) do (sleep 0.01))
  (funcall predicate))

(eikonal.clim:define-command
    (com-probe-feedback-setup :command-table feedback-probe-frame) ()
  (handler-case
      (let* ((frame eikonal.clim:*application-frame*)
             (host (eikonal.clim:find-pane-named frame 'host))
             (badge (make-instance 'eikonal.clim:badge-pane
                                   :label "NEW" :tone :success))
             (alert (make-instance
                     'eikonal.clim:alert-pane
                     :title "Heads up"
                     :message "Use the close action"
                     :tone :warning
                     :dismissible-p t
                     :on-dismiss (lambda (pane)
                                   (declare (ignore pane))
                                   (incf *alert-count*))))
             (empty (make-instance
                     'eikonal.clim:empty-state-pane
                     :title "Nothing here"
                     :message "Create the first item."
                     :action-label "Create"
                     :on-action (lambda (pane)
                                  (declare (ignore pane))
                                  (incf *empty-count*))))
             (spinner (make-instance 'eikonal.clim:spinner-pane
                                     :size 28))
             (skeleton (make-instance 'eikonal.clim:skeleton-pane
                                      :lines 3)))
        (setf *alert* alert *empty* empty
              *spinner* spinner *skeleton* skeleton)
        (eikonal.clim:sheet-adopt-child host badge)
        (eikonal.clim:resize-sheet badge 60 22)
        (eikonal.clim:move-sheet badge 20 20)
        (eikonal.clim:sheet-adopt-child host alert)
        (eikonal.clim:resize-sheet alert 360 60)
        (eikonal.clim:move-sheet alert 20 60)
        (eikonal.clim:sheet-adopt-child host empty)
        (eikonal.clim:resize-sheet empty 320 120)
        (eikonal.clim:move-sheet empty 20 140)
        (eikonal.clim:sheet-adopt-child host spinner)
        (eikonal.clim:resize-sheet spinner 28 28)
        (eikonal.clim:move-sheet spinner 420 60)
        (eikonal.clim:sheet-adopt-child host skeleton)
        (eikonal.clim:resize-sheet skeleton 180 42)
        (eikonal.clim:move-sheet skeleton 420 110)
        (cl-user::probe-check
         "feedback panes are grafted and display-only badge/skeleton accepted"
         (and (eikonal.clim:sheet-grafted-p badge)
              (eikonal.clim:sheet-grafted-p alert)
              (eikonal.clim:sheet-grafted-p empty)
              (eikonal.clim:sheet-grafted-p spinner)
              (eikonal.clim:sheet-grafted-p skeleton)))
        (cl-user::probe-check
         "spinner/skeleton animations start when grafted"
         (and (not (null (eikonal.clim.internals::feedback-animation-event
                          spinner)))
              (not (null (eikonal.clim.internals::feedback-animation-event
                          skeleton)))))
        (eikonal.clim:activate-sheet-input-focus alert)
        (eikonal.clim:handle-event alert
                                   (cl-user::key-event alert :escape #\Escape))
        (cl-user::probe-check "alert Escape dismisses"
                              (= 1 *alert-count*))
        (eikonal.clim:handle-event alert
                                   (cl-user::key-event alert :return nil))
        (cl-user::probe-check "alert Enter dismisses"
                              (= 2 *alert-count*))
        (eikonal.clim:handle-event
         alert
         (cl-user::press-event-local alert 339 21))
        (cl-user::probe-check "alert close-region click dismisses"
                              (= 3 *alert-count*))
        (setf (eikonal.clim:alert-pane-dismissible-p alert) nil)
        (eikonal.clim:handle-event alert
                                   (cl-user::key-event alert :escape #\Escape))
        (cl-user::probe-check "non-dismissible alert ignores dismiss keys"
                              (= 3 *alert-count*))
        (setf (eikonal.clim:alert-pane-dismissible-p alert) t)
        (eikonal.clim:activate-sheet-input-focus empty)
        (eikonal.clim:handle-event empty
                                   (cl-user::key-event empty :return nil))
        (cl-user::probe-check "empty-state Enter activates"
                              (= 1 *empty-count*))
        (eikonal.clim:handle-event empty
                                   (cl-user::key-event empty :space #\Space))
        (cl-user::probe-check "empty-state Space activates"
                              (= 2 *empty-count*))
        (eikonal.clim:handle-event
         empty
         (cl-user::press-event-local empty 160 94))
        (cl-user::probe-check "empty-state action click activates"
                              (= 3 *empty-count*))
        (setf (eikonal.clim:empty-state-pane-action-enabled-p empty) nil)
        (eikonal.clim:handle-event empty
                                   (cl-user::key-event empty :return nil))
        (eikonal.clim:handle-event
         empty
         (cl-user::press-event-local empty 160 94))
        (cl-user::probe-check "disabled empty-state action ignores input"
                              (= 3 *empty-count*))
        (setf (eikonal.clim:empty-state-pane-action-enabled-p empty) t)
        (setf cl-user::*setup-done* t))
    (error (condition) (setf cl-user::*error* condition))))

(eikonal.clim:define-command
    (com-probe-feedback-stop :command-table feedback-probe-frame) ()
  (handler-case
      (progn
        (setf *spinner-phase*
              (eikonal.clim.internals::feedback-animation-phase *spinner*)
              *skeleton-phase*
              (eikonal.clim.internals::feedback-animation-phase *skeleton*))
        (cl-user::probe-check
         "timers advance spinner and skeleton phases"
         (and (plusp *spinner-phase*) (plusp *skeleton-phase*))
         (format nil "spinner=~d skeleton=~d"
                 *spinner-phase* *skeleton-phase*))
        (let ((host (eikonal.clim:find-pane-named
                     eikonal.clim:*application-frame* 'host)))
          (eikonal.clim:sheet-disown-child host *spinner*)
          (eikonal.clim:sheet-disown-child host *skeleton*))
        (cl-user::probe-check
         "disowning clears the animation timers"
         (and (null (eikonal.clim.internals::feedback-animation-event
                     *spinner*))
              (null (eikonal.clim.internals::feedback-animation-event
                     *skeleton*))))
        (setf cl-user::*stop-done* t))
    (error (condition) (setf cl-user::*error* condition))))

(eikonal.clim:define-command
    (com-probe-feedback-final :command-table feedback-probe-frame) ()
  (handler-case
      (progn
        (cl-user::probe-check
         "degrafted feedback panes stop animating"
         (and (= *spinner-phase*
                 (eikonal.clim.internals::feedback-animation-phase *spinner*))
              (= *skeleton-phase*
                 (eikonal.clim.internals::feedback-animation-phase
                  *skeleton*))))
        (setf cl-user::*final-done* t))
    (error (condition) (setf cl-user::*error* condition))))

(setf *frame* (eikonal.clim:make-application-frame 'feedback-probe-frame))
(setf *process*
      (eikonal.clim.sys:make-process
       (lambda () (eikonal.clim:run-frame-top-level *frame*))
       :name "feedback pane probe"))
(wait-until (lambda () (eikonal.clim:frame-process *frame*)))
(wait-until (lambda ()
              (member (ignore-errors (eikonal.clim:frame-state *frame*))
                      '(:enabled :shrunk)))
            :seconds 30)
(sleep 0.5)
(eikonal.clim:execute-frame-command *frame* '(com-probe-feedback-setup))
(wait-until (lambda () (or *setup-done* *error*)) :seconds 60)
(unless *error*
  (sleep 0.6)
  (eikonal.clim:execute-frame-command *frame* '(com-probe-feedback-stop))
  (wait-until (lambda () (or *stop-done* *error*)) :seconds 60)
  (unless *error*
    (sleep 0.6)
    (eikonal.clim:execute-frame-command *frame* '(com-probe-feedback-final))
    (wait-until (lambda () (or *final-done* *error*)) :seconds 60)))

(format t "~&@@@ FEEDBACK：检查数 = ~d，失败数 = ~d~%"
        *checks* *failures*)
(when *error*
  (format t "~&@@@ 错误：~a~%" *error*))
(ignore-errors (eikonal.clim:frame-exit *frame*))
(sleep 0.5)
(ignore-errors (eikonal.clim.sys:destroy-process *process*))
(uiop:quit (if (and (zerop *failures*) (null *error*)) 0 1))
