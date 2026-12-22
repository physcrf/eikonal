;;; check-clim-data-grid.lisp --- CL2.3b offscreen data-grid pane probe.
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive \
;;;     --load dev/probes/check-clim-data-grid.lisp
;;;
;;; Exercises keyboard selection/scrolling, header-click sorting, row-click
;;; selection, activation, page keys, and pointer-wheel scrolling.

(cl:in-package #:cl-user)
(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(setf (uiop:getenv "EIKONAL_STATE_DIR")
      (format nil "/tmp/eikonal-grid-pane-~a/" (random 1000000)))
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.clim" :silent t))

(eikonal.clim:define-application-frame data-grid-probe-frame ()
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

(defun press-event-local (sheet x y)
  (multiple-value-bind (native-x native-y)
      (eikonal.clim:transform-position
       (eikonal.clim:sheet-native-transformation sheet) x y)
    (make-instance 'eikonal.clim:pointer-button-press-event
                   :sheet sheet :x native-x :y native-y
                   :button eikonal.clim:+pointer-left-button+)))

(defun scroll-event (sheet button)
  (make-instance 'eikonal.clim.extensions:pointer-scroll-event
                 :sheet sheet :x 0 :y 0 :button button))

(defun row-names (grid)
  (mapcar (lambda (row) (getf row :name)) (eikonal.clim:data-grid-rows grid)))

(defvar *frame* nil)
(defvar *process* nil)
(defvar *done* nil)
(defvar *error* nil)

(defun wait-until (predicate &key (seconds 30))
  (loop repeat (round (* seconds 100)) until (funcall predicate) do (sleep 0.01))
  (funcall predicate))

(eikonal.clim:define-command
    (com-probe-data-grid :command-table data-grid-probe-frame) ()
  (handler-case
      (let* ((frame eikonal.clim:*application-frame*)
             (host (eikonal.clim:find-pane-named frame 'host))
             (name (make-instance 'eikonal.clim:data-grid-column
                                  :title "Name" :key :name :width 100))
             (value (make-instance 'eikonal.clim:data-grid-column
                                   :title "Value" :key :value :width 80
                                   :alignment :right))
             (b (list :name "b" :value 2))
             (a (list :name "a" :value 3))
             (c (list :name "c" :value 1))
             (activated nil)
             (grid (make-instance
                    'eikonal.clim:data-grid
                    :columns (list name value)
                    :rows (list b a c)
                    :on-activate (lambda (row)
                                   (setf activated row)
                                   :activated)))
             (pane (make-instance 'eikonal.clim:data-grid-pane
                                  :grid grid
                                  :row-height 20
                                  :header-height 24
                                  :max-visible-rows 2)))
        (eikonal.clim:sheet-adopt-child host pane)
        (eikonal.clim:resize-sheet pane 300 64)
        (eikonal.clim:move-sheet pane 20 20)
        (eikonal.clim:activate-sheet-input-focus pane)
        (cl-user::probe-check
         "pane grafted with three rows"
         (and (eikonal.clim:sheet-grafted-p pane)
              (= 3 (eikonal.clim:data-grid-row-count grid))
              (eq (eikonal.clim:current-input-focus frame) pane)))
        (eikonal.clim:handle-event pane (cl-user::key-event pane :down nil))
        (cl-user::probe-check "Down selects b"
                              (eq b (eikonal.clim:data-grid-selected-row grid)))
        (eikonal.clim:handle-event pane (cl-user::key-event pane :down nil))
        (cl-user::probe-check "Down selects a"
                              (eq a (eikonal.clim:data-grid-selected-row grid)))
        (eikonal.clim:handle-event pane (cl-user::key-event pane :end nil))
        (cl-user::probe-check
         "End selects c and scrolls the two-row viewport"
         (and (eq c (eikonal.clim:data-grid-selected-row grid))
              (= 1 (eikonal.clim:data-grid-pane-scroll-offset pane))))
        (eikonal.clim:handle-event pane (cl-user::key-event pane :home nil))
        (cl-user::probe-check
         "Home selects b and scrolls back"
         (and (eq b (eikonal.clim:data-grid-selected-row grid))
              (zerop (eikonal.clim:data-grid-pane-scroll-offset pane))))
        (eikonal.clim:handle-event
         pane (cl-user::press-event-local pane 50 10))
        (cl-user::probe-check
         "header click sorts Name ascending and keeps the selection"
         (and (equal '("a" "b" "c") (cl-user::row-names grid))
              (eq name (eikonal.clim:data-grid-sort-column grid))
              (eq :ascending (eikonal.clim:data-grid-sort-direction grid))
              (eq b (eikonal.clim:data-grid-selected-row grid))))
        (eikonal.clim:handle-event
         pane (cl-user::press-event-local pane 50 10))
        (cl-user::probe-check
         "second Name click toggles descending"
         (and (equal '("c" "b" "a") (cl-user::row-names grid))
              (eq :descending
                  (eikonal.clim:data-grid-sort-direction grid))))
        (eikonal.clim:handle-event
         pane (cl-user::press-event-local pane 150 10))
        (cl-user::probe-check
         "Value header click sorts a different column ascending"
         (and (equal '("c" "b" "a") (cl-user::row-names grid))
              (eq value (eikonal.clim:data-grid-sort-column grid))
              (eq :ascending (eikonal.clim:data-grid-sort-direction grid))))
        (eikonal.clim:handle-event
         pane (cl-user::press-event-local pane 50 34))
        (cl-user::probe-check
         "row click selects c"
         (eq c (eikonal.clim:data-grid-selected-row grid)))
        (eikonal.clim:handle-event pane (cl-user::key-event pane :return nil))
        (cl-user::probe-check "Enter activates c" (eq c activated))
        (eikonal.clim:handle-event pane (cl-user::key-event pane :page-down nil))
        (cl-user::probe-check
         "PageDown moves to a and scrolls"
         (and (eq a (eikonal.clim:data-grid-selected-row grid))
              (= 1 (eikonal.clim:data-grid-pane-scroll-offset pane))))
        (eikonal.clim:handle-event pane (cl-user::key-event pane :page-up nil))
        (cl-user::probe-check
         "PageUp returns to c and scrolls back"
         (and (eq c (eikonal.clim:data-grid-selected-row grid))
              (zerop (eikonal.clim:data-grid-pane-scroll-offset pane))))
        (eikonal.clim:handle-event
         pane (cl-user::scroll-event pane eikonal.clim:+pointer-wheel-down+))
        (cl-user::probe-check
         "pointer wheel down scrolls the viewport"
         (= 1 (eikonal.clim:data-grid-pane-scroll-offset pane)))
        (eikonal.clim:handle-event
         pane (cl-user::scroll-event pane eikonal.clim:+pointer-wheel-up+))
        (cl-user::probe-check
         "pointer wheel up scrolls back"
         (zerop (eikonal.clim:data-grid-pane-scroll-offset pane)))
        (setf cl-user::*done* t))
    (error (condition) (setf cl-user::*error* condition))))

(setf *frame* (eikonal.clim:make-application-frame 'data-grid-probe-frame))
(setf *process*
      (eikonal.clim.sys:make-process
       (lambda () (eikonal.clim:run-frame-top-level *frame*))
       :name "data grid pane probe"))
(wait-until (lambda () (eikonal.clim:frame-process *frame*)))
(wait-until (lambda ()
              (member (ignore-errors (eikonal.clim:frame-state *frame*))
                      '(:enabled :shrunk)))
            :seconds 30)
(sleep 0.5)
(eikonal.clim:execute-frame-command *frame* '(com-probe-data-grid))
(wait-until (lambda () (or *done* *error*)) :seconds 60)

(format t "~&@@@ DATA-GRID：检查数 = ~d，失败数 = ~d~%"
        *checks* *failures*)
(when *error*
  (format t "~&@@@ 错误：~a~%" *error*))
(ignore-errors (eikonal.clim:frame-exit *frame*))
(sleep 0.5)
(ignore-errors (eikonal.clim.sys:destroy-process *process*))
(uiop:quit (if (and (zerop *failures*) (null *error*)) 0 1))
