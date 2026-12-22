;;; check-clim-searchable-input-pane.lisp --- CL2.2b offscreen pane probe.
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive \
;;;     --load dev/probes/check-clim-searchable-input-pane.lisp
;;;
;;; Exercises the real text-field + overlay-dropdown pane: typing opens the
;;; filtered list, Down selects, Enter accepts, Escape restores, a pointer press
;;; chooses a row, focus loss closes the list, and clicking the field reopens it.

(cl:in-package #:cl-user)
(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(setf (uiop:getenv "EIKONAL_STATE_DIR")
      (format nil "/tmp/eikonal-searchable-pane-~a/" (random 1000000)))
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.clim" :silent t))

(eikonal.clim:define-application-frame searchable-input-probe-frame ()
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

(defun close-rectangle-p (actual expected)
  (and (= (length actual) 4)
       (= (length expected) 4)
       (every (lambda (a e)
                (and (numberp a) (numberp e)
                     (< (abs (- a e)) 0.01)))
              actual expected)))

(defun shell-position-in-parent (shell parent)
  (multiple-value-list
   (eikonal.clim:bounding-rectangle*
    (eikonal.clim:transform-region
     (eikonal.clim:sheet-delta-transformation shell parent)
     (eikonal.clim:sheet-region shell)))))

(defun key-event (sheet name &optional character)
  (make-instance 'eikonal.clim:key-press-event
                 :sheet sheet :x 0 :y 0
                 :key-name name
                 :key-character character))

(defun char-key-event (sheet character)
  (key-event sheet
             (intern (string-upcase (string character)) :keyword)
             character))

(defun press-event (sheet x y)
  (make-instance 'eikonal.clim:pointer-button-press-event
                 :sheet sheet :x x :y y
                 :button eikonal.clim:+pointer-left-button+))

(defun press-event-local (sheet x y)
  "Build an event from SHEET-local coordinates (the event stores native ones)."
  (multiple-value-bind (native-x native-y)
      (eikonal.clim:transform-position
       (eikonal.clim:sheet-native-transformation sheet) x y)
    (press-event sheet native-x native-y)))

(defvar *frame* nil)
(defvar *process* nil)
(defvar *done* nil)
(defvar *error* nil)

(defun wait-until (predicate &key (seconds 30))
  (loop repeat (round (* seconds 100)) until (funcall predicate) do (sleep 0.01))
  (funcall predicate))

(eikonal.clim:define-command
    (com-probe-searchable :command-table searchable-input-probe-frame) ()
  (handler-case
      (let* ((frame eikonal.clim:*application-frame*)
             (host (eikonal.clim:find-pane-named frame 'host))
             (source (make-instance
                      'eikonal.clim:candidate-source
                      :items (list "alpha" "beta" "gamma" "delta")))
             (pane (make-instance 'eikonal.clim:searchable-input-pane
                                  :source source
                                  :ncolumns 30
                                  :nlines 1)))
        (eikonal.clim:sheet-adopt-child host pane)
        (eikonal.clim:resize-sheet pane 300 24)
        (eikonal.clim:move-sheet pane 20 20)
        (eikonal.clim:activate-sheet-input-focus pane)
        (let ((state (eikonal.clim:searchable-input-pane-search-state pane)))
          (cl-user::probe-check
           "text-field pane grafted and focused"
           (and (eikonal.clim:sheet-grafted-p pane)
                (eq (eikonal.clim:current-input-focus frame) pane)))
          (eikonal.clim:handle-event pane (cl-user::char-key-event pane #\a))
          (let ((shell (eikonal.clim.internals::searchable-input-pane-shell
                        pane)))
            (cl-user::probe-check
             "typing filters and opens the candidate shell"
             (and (eikonal.clim:searchable-input-open-p state)
                  (equal "a" (eikonal.clim:searchable-input-query state))
                  (= 4 (length (eikonal.clim:searchable-input-candidates
                                state)))
                  shell
                  (eikonal.clim:overlay-shell-active-p shell)
                  (eq (eikonal.clim:sheet-parent shell) host))
             (format nil "query=~s candidates=~s"
                     (eikonal.clim:searchable-input-query state)
                     (eikonal.clim:searchable-input-candidates state)))
            (cl-user::probe-check
             "dropdown sits below the field with the expected size"
             (and shell
                  (close-rectangle-p
                   (cl-user::shell-position-in-parent shell host)
                   '(20 46 320 132)))
             (format nil "~s"
                     (and shell
                          (cl-user::shell-position-in-parent shell host))))
            (cl-user::probe-check
             "first candidate is selected automatically"
             (= 0 (eikonal.clim:searchable-input-selected-index state))))
          (eikonal.clim:handle-event pane (cl-user::key-event pane :down nil))
          (cl-user::probe-check
           "Down selects the next candidate"
           (= 1 (eikonal.clim:searchable-input-selected-index state)))
          (eikonal.clim:handle-event pane (cl-user::key-event pane :return nil))
          (cl-user::probe-check
           "Enter commits beta and closes"
           (and (equal "beta" (eikonal.clim:searchable-input-value state))
                (equal "beta" (eikonal.clim:searchable-input-value-label state))
                (equal "beta" (eikonal.clim:gadget-value pane))
                (null (eikonal.clim:searchable-input-open-p state))
                (null (eikonal.clim.internals::searchable-input-pane-shell
                       pane))))
          (eikonal.clim:searchable-input-pane-open pane :query "a")
          (cl-user::probe-check
           "reopen with an explicit query"
           (and (eikonal.clim:searchable-input-open-p state)
                (equal "a" (eikonal.clim:searchable-input-query state))))
          (eikonal.clim:handle-event pane (cl-user::key-event pane :escape #\Escape))
          (cl-user::probe-check
           "Escape closes and restores the committed label"
           (and (not (eikonal.clim:searchable-input-open-p state))
                (equal "beta" (eikonal.clim:searchable-input-query state))
                (equal "beta" (eikonal.clim:gadget-value pane))
                (null (eikonal.clim.internals::searchable-input-pane-shell
                       pane))))
          (eikonal.clim:searchable-input-pane-open pane :query "a")
          (let* ((content
                   (eikonal.clim.internals::searchable-input-pane-candidates-pane
                    pane))
                 (row-height
                   (eikonal.clim:searchable-input-pane-row-height pane))
                 (y (+ eikonal.clim.internals::*searchable-input-padding*
                       (* 2 row-height))))
            (eikonal.clim:handle-event content
                                       (cl-user::press-event-local content 10 y))
            (cl-user::probe-check
             "pointer press chooses the third candidate"
             (and (equal "gamma"
                         (eikonal.clim:searchable-input-value state))
                  (equal "gamma" (eikonal.clim:gadget-value pane))
                  (null (eikonal.clim:searchable-input-open-p state)))
             (format nil "value=~s gadget=~s open=~s candidates=~s"
                     (eikonal.clim:searchable-input-value state)
                     (eikonal.clim:gadget-value pane)
                     (eikonal.clim:searchable-input-open-p state)
                     (eikonal.clim:searchable-input-candidates state))))
          (eikonal.clim:searchable-input-pane-open pane :query "a")
          (eikonal.clim:activate-sheet-input-focus host)
          (cl-user::probe-check
           "focus loss closes the dropdown and restores the label"
           (and (not (eikonal.clim:searchable-input-open-p state))
                (equal "gamma" (eikonal.clim:gadget-value pane))
                (null (eikonal.clim.internals::searchable-input-pane-shell
                       pane)))
           (format nil "open=~s gadget=~s label=~s query=~s"
                   (eikonal.clim:searchable-input-open-p state)
                   (eikonal.clim:gadget-value pane)
                   (eikonal.clim:searchable-input-value-label state)
                   (eikonal.clim:searchable-input-query state)))
          (eikonal.clim:handle-event pane
                                     (cl-user::press-event-local pane 10 10))
          (cl-user::probe-check
           "clicking the field refocuses and opens"
           (and (eq (eikonal.clim:current-input-focus frame) pane)
                (eikonal.clim:searchable-input-open-p state)))
          (eikonal.clim:searchable-input-pane-close pane)
          (cl-user::probe-check
           "programmatic close hides the dropdown"
           (and (not (eikonal.clim:searchable-input-open-p state))
                (null (eikonal.clim.internals::searchable-input-pane-shell
                       pane)))))
        (setf cl-user::*done* t))
    (error (condition) (setf cl-user::*error* condition))))

(setf *frame*
      (eikonal.clim:make-application-frame 'searchable-input-probe-frame))
(setf *process*
      (eikonal.clim.sys:make-process
       (lambda () (eikonal.clim:run-frame-top-level *frame*))
       :name "searchable input pane probe"))
(wait-until (lambda () (eikonal.clim:frame-process *frame*)))
(wait-until (lambda ()
              (member (ignore-errors (eikonal.clim:frame-state *frame*))
                      '(:enabled :shrunk)))
            :seconds 30)
(sleep 0.5)

(eikonal.clim:execute-frame-command *frame* '(com-probe-searchable))
(wait-until (lambda () (or *done* *error*)) :seconds 60)

(format t "~&@@@ SEARCHABLE-INPUT-PANE：检查数 = ~d，失败数 = ~d~%"
        *checks* *failures*)
(when *error*
  (format t "~&@@@ 错误：~a~%" *error*))
(ignore-errors (eikonal.clim:frame-exit *frame*))
(sleep 0.5)
(ignore-errors (eikonal.clim.sys:destroy-process *process*))
(uiop:quit (if (and (zerop *failures*) (null *error*)) 0 1))
