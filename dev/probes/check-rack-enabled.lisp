;;; check-rack-enabled.lisp --- CG1.6: racks must ignore disabled children.
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load dev/probes/check-rack-enabled.lisp
;;;
;;; A disabled pane must take no major/minor space in a box/rack layout and must
;;; not create spacing.  The probe builds an hrack with two label panes, disables
;;; one and compares COMPOSE-SPACE widths (and restores it).  Manual probe.

(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.editor.api" :silent t))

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

(defvar *frame* nil)
(defvar *process* nil)
(defvar *result* nil)

(defun clients-enabled (rack)
  (mapcar (lambda (client)
            (let ((pane (eikonal.clim.internals::box-client-pane client)))
              (and pane (eikonal.clim:sheet-enabled-p pane))))
          (eikonal.clim.internals::box-layout-mixin-clients rack)))

(defun run-probe ()
  (let ((rack (make-instance 'eikonal.clim:hrack-pane))
        (a (make-instance 'probe-fixed-pane))
        (b (make-instance 'probe-fixed-pane)))
    (eikonal.clim:sheet-adopt-child rack a)
    (eikonal.clim:sheet-adopt-child rack b)
    (let ((w1 (eikonal.clim:space-requirement-width (eikonal.clim:compose-space rack))))
      (setf (eikonal.clim:sheet-enabled-p b) nil)
      (let ((w2 (eikonal.clim:space-requirement-width (eikonal.clim:compose-space rack)))
            (enabled2 (eikonal.clim:sheet-enabled-p b))
            (clients2 (clients-enabled rack)))
        (setf (eikonal.clim:sheet-enabled-p b) t)
        (let ((w3 (eikonal.clim:space-requirement-width (eikonal.clim:compose-space rack))))
          (list w1 w2 w3 enabled2 clients2))))))

(cl:in-package #:eikonal.editor.base)
(eikonal.editor.base:define-internal-command (com-probe-rack-enabled
                                             :command-table eikonal.editor.base:global-table)
    ()
  (handler-case
      (setf cl-user::*result* (cl-user::run-probe))
    (error (condition)
      (setf cl-user::*result* (list :error (format nil "~a" condition))))))
(cl:in-package #:cl-user)

(defun wait-until (predicate &key (seconds 10))
  (loop repeat (round (* seconds 100))
        until (funcall predicate)
        do (sleep 0.01))
  (funcall predicate))

(unwind-protect
     (progn
       (setf *process*
             (eikonal.clim.sys:make-process
              (lambda ()
                (setf *frame* (eikonal.editor.api:make-editor-frame))
                (eikonal.clim:run-frame-top-level *frame*))
              :name "eikonal rack enabled probe"))
       (check "离屏 editor frame 起来"
              (and (wait-until (lambda () (and *frame* (eikonal.editor.api:editor-window *frame*))))
                   (wait-until (lambda () (eikonal.clim:frame-process *frame*)))))
       (eikonal.clim:execute-frame-command *frame*
                                          '(eikonal.editor.base::com-probe-rack-enabled))
       (wait-until (lambda () *result*) :seconds 5)
       (if (eq (first *result*) :error)
           (check "探针命令没有报错" nil (second *result*))
           (destructuring-bind (w1 w2 w3 enabled clients) *result*
             (check "child 确实被禁用" (and (null enabled) (equal clients '(t nil)))
                    (format nil "enabled=~s clients=~s" enabled clients))
             (check "禁用 child 后 rack 宽度变小" (< w2 w1)
                    (format nil "~a -> ~a" w1 w2))
             (check "重新启用后恢复原宽" (= w3 w1)
                    (format nil "~a vs ~a" w3 w1)))))
  (ignore-errors (eikonal.clim:frame-exit *frame*))
  (sleep 0.3)
  (ignore-errors (eikonal.clim.sys:destroy-process *process*)))

(format t "~&@@@ rack enabled：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(if (zerop *failures*)
    (progn (format t "~&@@@ RACK-ENABLED-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ RACK-ENABLED-FAILED~%") (uiop:quit 1)))
