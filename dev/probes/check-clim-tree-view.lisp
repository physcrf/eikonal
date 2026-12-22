;;; check-clim-tree-view.lisp --- CL2.3a offscreen tree-view pane probe.
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive \
;;;     --load dev/probes/check-clim-tree-view.lisp
;;;
;;; Exercises keyboard navigation, lazy expansion, activation, scrolling to
;;; keep the selection visible, and disclosure/row pointer presses.

(cl:in-package #:cl-user)
(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(setf (uiop:getenv "EIKONAL_STATE_DIR")
      (format nil "/tmp/eikonal-tree-pane-~a/" (random 1000000)))
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.clim" :silent t))

(eikonal.clim:define-application-frame tree-view-probe-frame ()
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

(defun row-index (view node)
  (position node (eikonal.clim:tree-view-visible-rows view)
            :key #'eikonal.clim:tree-view-row-node
            :test #'eq))

(defvar *frame* nil)
(defvar *process* nil)
(defvar *done* nil)
(defvar *error* nil)

(defun wait-until (predicate &key (seconds 30))
  (loop repeat (round (* seconds 100)) until (funcall predicate) do (sleep 0.01))
  (funcall predicate))

(eikonal.clim:define-command
    (com-probe-tree-view :command-table tree-view-probe-frame) ()
  (handler-case
      (let* ((frame eikonal.clim:*application-frame*)
             (host (eikonal.clim:find-pane-named frame 'host))
             (a1 (make-instance 'eikonal.clim:tree-node :label "A1"))
             (a2 (make-instance 'eikonal.clim:tree-node
                                :label "A2" :disabled-p t))
             (b1 (make-instance 'eikonal.clim:tree-node :label "B1"))
             (c1 (make-instance 'eikonal.clim:tree-node :label "C1"))
             (c2 (make-instance 'eikonal.clim:tree-node :label "C2"))
             (loads 0)
             (activated nil)
             (a (make-instance 'eikonal.clim:tree-node
                               :label "A" :children (list a1 a2)))
             (b (make-instance 'eikonal.clim:tree-node
                               :label "B" :children (list b1)))
             (c (make-instance
                 'eikonal.clim:tree-node
                 :label "C"
                 :loader (lambda (node)
                           (declare (ignore node))
                           (incf loads)
                           (list c1 c2))))
             (view (make-instance
                    'eikonal.clim:tree-view
                    :roots (list a b c)
                    :on-activate (lambda (node)
                                   (setf activated node)
                                   :activated)))
             (pane (make-instance 'eikonal.clim:tree-view-pane
                                  :view view
                                  :row-height 20
                                  :max-visible-rows 3)))
        (eikonal.clim:sheet-adopt-child host pane)
        (eikonal.clim:resize-sheet pane 300 60)
        (eikonal.clim:move-sheet pane 20 20)
        (eikonal.clim:activate-sheet-input-focus pane)
        (cl-user::probe-check
         "pane grafted with three visible roots"
         (and (eikonal.clim:sheet-grafted-p pane)
              (= 3 (length (eikonal.clim:tree-view-visible-rows view)))
              (eq (eikonal.clim:current-input-focus frame) pane)))
        (eikonal.clim:handle-event pane (cl-user::key-event pane :down nil))
        (cl-user::probe-check "Down selects A"
                              (eq a (eikonal.clim:tree-view-selected-node
                                     view)))
        (eikonal.clim:handle-event pane (cl-user::key-event pane :down nil))
        (eikonal.clim:handle-event pane (cl-user::key-event pane :down nil))
        (cl-user::probe-check "Down selects C"
                              (eq c (eikonal.clim:tree-view-selected-node
                                     view)))
        (eikonal.clim:handle-event pane (cl-user::key-event pane :up nil))
        (eikonal.clim:handle-event pane (cl-user::key-event pane :right nil))
        (cl-user::probe-check
         "Right expands B"
         (and (eq b (eikonal.clim:tree-view-selected-node view))
              (eikonal.clim:tree-view-expanded-p view b)
              (= 4 (length (eikonal.clim:tree-view-visible-rows view)))))
        (eikonal.clim:handle-event pane (cl-user::key-event pane :down nil))
        (eikonal.clim:handle-event pane (cl-user::key-event pane :down nil))
        (cl-user::probe-check
         "selecting C scrolls the three-row viewport"
         (and (eq c (eikonal.clim:tree-view-selected-node view))
              (= 1 (eikonal.clim:tree-view-pane-scroll-offset pane)))
         (format nil "offset=~s"
                 (eikonal.clim:tree-view-pane-scroll-offset pane)))
        (dotimes (i 3)
          (declare (ignore i))
          (eikonal.clim:handle-event pane
                                     (cl-user::key-event pane :up nil)))
        (cl-user::probe-check
         "Up returns to A and scrolls back"
         (and (eq a (eikonal.clim:tree-view-selected-node view))
              (zerop (eikonal.clim:tree-view-pane-scroll-offset pane))))
        (eikonal.clim:handle-event pane (cl-user::key-event pane :down nil))
        (eikonal.clim:handle-event pane (cl-user::key-event pane :left nil))
        (cl-user::probe-check
         "Left collapses B"
         (and (eq b (eikonal.clim:tree-view-selected-node view))
              (not (eikonal.clim:tree-view-expanded-p view b))))
        (eikonal.clim:handle-event pane (cl-user::key-event pane :down nil))
        (eikonal.clim:handle-event pane (cl-user::key-event pane :right nil))
        (cl-user::probe-check
         "Right expands lazy C once"
         (and (eikonal.clim:tree-view-expanded-p view c)
              (= 1 loads)
              (equal (list c1 c2)
                     (eikonal.clim:tree-node-children c))))
        (eikonal.clim:handle-event pane (cl-user::key-event pane :right nil))
        (cl-user::probe-check
         "Right again selects C1"
         (eq c1 (eikonal.clim:tree-view-selected-node view)))
        (eikonal.clim:handle-event pane (cl-user::key-event pane :left nil))
        (cl-user::probe-check
         "Left selects parent C"
         (eq c (eikonal.clim:tree-view-selected-node view)))
        (eikonal.clim:handle-event pane (cl-user::key-event pane :left nil))
        (cl-user::probe-check
         "Left collapses C"
         (and (eq c (eikonal.clim:tree-view-selected-node view))
              (not (eikonal.clim:tree-view-expanded-p view c))))
        (eikonal.clim:handle-event pane (cl-user::key-event pane :return nil))
        (cl-user::probe-check
         "Enter invokes on-activate"
         (eq c activated))
        (eikonal.clim:handle-event pane (cl-user::key-event pane :right nil))
        (cl-user::probe-check
         "C reopens without loading again"
         (and (eikonal.clim:tree-view-expanded-p view c)
              (= 1 loads)))
        (eikonal.clim:handle-event pane (cl-user::key-event pane :left nil))
        ;; All roots are collapsed now; B is at row 1 and A is at row 0.
        (let* ((rows (eikonal.clim:tree-view-visible-rows view))
               (b-index (cl-user::row-index view b)))
          (cl-user::probe-check
           "base rows are A, B, C"
           (and (= 3 (length rows)) (= 1 b-index)))
          (eikonal.clim:handle-event
           pane
           (cl-user::press-event-local
            pane 25 (+ (* b-index (eikonal.clim:tree-view-pane-row-height pane))
                       (round (eikonal.clim:tree-view-pane-row-height pane)
                              2))))
          (cl-user::probe-check
           "pointer press on the label selects B"
           (eq b (eikonal.clim:tree-view-selected-node view))))
        (eikonal.clim:handle-event
         pane (cl-user::press-event-local pane 5 10))
        (cl-user::probe-check
         "pointer press on the marker expands A"
         (eikonal.clim:tree-view-expanded-p view a))
        (setf cl-user::*done* t))
    (error (condition) (setf cl-user::*error* condition))))

(setf *frame* (eikonal.clim:make-application-frame 'tree-view-probe-frame))
(setf *process*
      (eikonal.clim.sys:make-process
       (lambda () (eikonal.clim:run-frame-top-level *frame*))
       :name "tree view pane probe"))
(wait-until (lambda () (eikonal.clim:frame-process *frame*)))
(wait-until (lambda ()
              (member (ignore-errors (eikonal.clim:frame-state *frame*))
                      '(:enabled :shrunk)))
            :seconds 30)
(sleep 0.5)
(eikonal.clim:execute-frame-command *frame* '(com-probe-tree-view))
(wait-until (lambda () (or *done* *error*)) :seconds 60)

(format t "~&@@@ TREE-VIEW：检查数 = ~d，失败数 = ~d~%"
        *checks* *failures*)
(when *error*
  (format t "~&@@@ 错误：~a~%" *error*))
(ignore-errors (eikonal.clim:frame-exit *frame*))
(sleep 0.5)
(ignore-errors (eikonal.clim.sys:destroy-process *process*))
(uiop:quit (if (and (zerop *failures*) (null *error*)) 0 1))
