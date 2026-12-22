;;; check-clim-tag-input-pane.lisp --- CL2.2b offscreen tag/chip pane probe.
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive \
;;;     --load dev/probes/check-clim-tag-input-pane.lisp
;;;
;;; Exercises the vrack layout, separator/Enter commits, validation retention,
;;; empty-query Backspace removal, and chip-close pointer removal.

(cl:in-package #:cl-user)
(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(setf (uiop:getenv "EIKONAL_STATE_DIR")
      (format nil "/tmp/eikonal-tag-pane-~a/" (random 1000000)))
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.clim" :silent t))

(eikonal.clim:define-application-frame tag-input-probe-frame ()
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

(defun key-event (sheet name &optional character)
  (make-instance 'eikonal.clim:key-press-event
                 :sheet sheet :x 0 :y 0
                 :key-name name
                 :key-character character))

(defun char-key-event (sheet character)
  (key-event sheet
             (intern (string-upcase (string character)) :keyword)
             character))

(defun press-event-local (sheet x y)
  (multiple-value-bind (native-x native-y)
      (eikonal.clim:transform-position
       (eikonal.clim:sheet-native-transformation sheet) x y)
    (make-instance 'eikonal.clim:pointer-button-press-event
                   :sheet sheet :x native-x :y native-y
                   :button eikonal.clim:+pointer-left-button+)))

(defvar *frame* nil)
(defvar *process* nil)
(defvar *done* nil)
(defvar *error* nil)

(defun wait-until (predicate &key (seconds 30))
  (loop repeat (round (* seconds 100)) until (funcall predicate) do (sleep 0.01))
  (funcall predicate))

(defun clear-query-with-backspace (text-pane count)
  (dotimes (i count)
    (declare (ignore i))
    (eikonal.clim:handle-event
     text-pane
     (key-event text-pane :backspace #\Backspace))))

(eikonal.clim:define-command
    (com-probe-tag-input :command-table tag-input-probe-frame) ()
  (handler-case
      (let* ((frame eikonal.clim:*application-frame*)
             (host (eikonal.clim:find-pane-named frame 'host))
             (pane
               (make-instance
                'eikonal.clim:tag-input-pane
                :separators (list #\, #\;)
                :validator (lambda (tag)
                             (values (not (string= tag "bad"))
                                     "invalid tag")))))
        (eikonal.clim:sheet-adopt-child host pane)
        (eikonal.clim:resize-sheet pane 300 60)
        (eikonal.clim:move-sheet pane 20 20)
        (let* ((state (eikonal.clim:tag-input-pane-state pane))
               (chips (eikonal.clim.internals::tag-input-pane-chips-pane pane))
               (text (eikonal.clim.internals::tag-input-pane-text-pane pane)))
          (cl-user::probe-check
           "vrack pane and both children are grafted"
           (and (eikonal.clim:sheet-grafted-p pane)
                (eikonal.clim:sheet-grafted-p chips)
                (eikonal.clim:sheet-grafted-p text)))
          (cl-user::probe-check
           "chip strip is above the query field"
           (let ((chips-pos (cl-user::position-in-parent chips pane))
                 (text-pos (cl-user::position-in-parent text pane)))
             (and (<= (first chips-pos) (first text-pos))
                  (< (second chips-pos) (second text-pos))
                  (>= (third text-pos) (third chips-pos)))))
          (eikonal.clim:activate-sheet-input-focus text)
          (eikonal.clim:handle-event text (cl-user::char-key-event text #\a))
          (eikonal.clim:handle-event text (cl-user::char-key-event text #\,))
          (cl-user::probe-check
           "comma commits the first tag and clears the field"
           (and (equal '("a") (eikonal.clim:tag-input-values state))
                (equal "" (eikonal.clim:tag-input-query state))
                (equal "" (eikonal.clim:gadget-value text)))
           (format nil "values=~s query=~s field=~s"
                   (eikonal.clim:tag-input-values state)
                   (eikonal.clim:tag-input-query state)
                   (eikonal.clim:gadget-value text)))
          (eikonal.clim:handle-event text (cl-user::char-key-event text #\b))
          (eikonal.clim:handle-event text (cl-user::char-key-event text #\;))
          (cl-user::probe-check
           "semicolon commits the second tag"
           (and (equal '("a" "b") (eikonal.clim:tag-input-values state))
                (equal "" (eikonal.clim:gadget-value text))))
          (eikonal.clim:handle-event text (cl-user::char-key-event text #\b))
          (eikonal.clim:handle-event text (cl-user::char-key-event text #\a))
          (eikonal.clim:handle-event text (cl-user::char-key-event text #\d))
          (eikonal.clim:handle-event text (cl-user::key-event text :return nil))
          (cl-user::probe-check
           "invalid tag stays in the query with its error"
           (and (equal '("a" "b") (eikonal.clim:tag-input-values state))
                (equal "bad" (eikonal.clim:tag-input-query state))
                (equal "bad" (eikonal.clim:gadget-value text))
                (equal "invalid tag" (eikonal.clim:tag-input-error state)))
           (format nil "values=~s query=~s field=~s error=~s"
                   (eikonal.clim:tag-input-values state)
                   (eikonal.clim:tag-input-query state)
                   (eikonal.clim:gadget-value text)
                   (eikonal.clim:tag-input-error state)))
          (cl-user::clear-query-with-backspace text 3)
          (cl-user::probe-check
           "ordinary Backspace clears the typed query"
           (and (equal "" (eikonal.clim:tag-input-query state))
                (equal "" (eikonal.clim:gadget-value text)))
           (format nil "query=~s field=~s values=~s"
                   (eikonal.clim:tag-input-query state)
                   (eikonal.clim:gadget-value text)
                   (eikonal.clim:tag-input-values state)))
          (eikonal.clim:handle-event
           text (cl-user::key-event text :backspace #\Backspace))
          (cl-user::probe-check
           "Backspace on an empty query removes the last tag"
           (and (equal '("a") (eikonal.clim:tag-input-values state))
                (equal "" (eikonal.clim:gadget-value text))))
          (let ((layout (eikonal.clim.internals::%tag-input-pane-chip-layout
                         chips)))
            (cl-user::probe-check "chip layout has the remaining chip"
                                  (= 1 (length layout)))
            (destructuring-bind (tag x1 y1 x2 y2 cx1 cy1 cx2 cy2)
                (first layout)
              (declare (ignore tag x1 y1 x2 y2))
              (eikonal.clim:handle-event
               chips
               (cl-user::press-event-local
                chips
                (round (+ cx1 cx2) 2)
                (round (+ cy1 cy2) 2))))
            (cl-user::probe-check
             "clicking the chip close region removes the tag"
             (null (eikonal.clim:tag-input-values state)))))
        (setf cl-user::*done* t))
    (error (condition) (setf cl-user::*error* condition))))

(setf *frame* (eikonal.clim:make-application-frame 'tag-input-probe-frame))
(setf *process*
      (eikonal.clim.sys:make-process
       (lambda () (eikonal.clim:run-frame-top-level *frame*))
       :name "tag input pane probe"))
(wait-until (lambda () (eikonal.clim:frame-process *frame*)))
(wait-until (lambda ()
              (member (ignore-errors (eikonal.clim:frame-state *frame*))
                      '(:enabled :shrunk)))
            :seconds 30)
(sleep 0.5)
(eikonal.clim:execute-frame-command *frame* '(com-probe-tag-input))
(wait-until (lambda () (or *done* *error*)) :seconds 60)

(format t "~&@@@ TAG-INPUT-PANE：检查数 = ~d，失败数 = ~d~%"
        *checks* *failures*)
(when *error*
  (format t "~&@@@ 错误：~a~%" *error*))
(ignore-errors (eikonal.clim:frame-exit *frame*))
(sleep 0.5)
(ignore-errors (eikonal.clim.sys:destroy-process *process*))
(uiop:quit (if (and (zerop *failures*) (null *error*)) 0 1))
