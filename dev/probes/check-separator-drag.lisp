;;; check-separator-drag.lisp --- CG1.6: separator drag via direct handlers.
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load dev/probes/check-separator-drag.lisp

(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.editor.api" :silent t))

(defvar *checks* 0) (defvar *failures* 0)
(defun check (name ok &optional detail)
  (incf *checks*) (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail) ok)

(defvar *frame* nil) (defvar *process* nil) (defvar *out* nil) (defvar *error* nil)
(defun wait-until (predicate &key (seconds 10))
  (loop repeat (round (* seconds 100)) until (funcall predicate) do (sleep 0.01))
  (funcall predicate))

(cl:in-package #:eikonal.editor.base)
(define-internal-command (com-probe-sep-start :command-table global-table) ()
  (setf cl-user::*error* nil cl-user::*out* nil)
  (handler-case
      (let* ((frame eikonal.clim:*application-frame*)
             (sep (eikonal.editor.base::frame-panel-separator frame)))
        (eikonal.editor.base::set-editor-visible frame t)
        (eikonal.editor.base::relayout-frame frame)
        (sleep 0.1)
        (let ((before (eikonal.editor.base::current-chat-column-width frame)))
          (eikonal.clim:handle-event
           sep (make-instance 'eikonal.clim:pointer-button-press-event
                              :sheet sep :x 3 :y 100
                              :button eikonal.clim:+pointer-left-button+
                              :modifier-state 0))
          (eikonal.clim:handle-event
           sep (make-instance 'eikonal.clim:pointer-motion-event
                              :sheet sep :x 33 :y 100 :modifier-state 0))
          (setf cl-user::*out* (list :before before :phase :started))))
    (error (condition) (setf cl-user::*error* condition))))
(define-internal-command (com-probe-sep-finish :command-table global-table) ()
  (let* ((frame eikonal.clim:*application-frame*)
         (sep (eikonal.editor.base::frame-panel-separator frame)))
    (eikonal.clim:handle-event
     sep (make-instance 'eikonal.clim:pointer-button-release-event
                        :sheet sep :x 33 :y 100
                        :button eikonal.clim:+pointer-left-button+
                        :modifier-state 0))
    (setf cl-user::*out*
          (append cl-user::*out*
                  (list :phase :done
                        :after (eikonal.editor.base::current-chat-column-width frame))))))
(cl:in-package #:cl-user)

(unwind-protect
     (progn
       (setf *process*
             (eikonal.clim.sys:make-process
              (lambda ()
                (setf *frame* (eikonal.editor.api:make-editor-frame))
                (eikonal.clim:run-frame-top-level *frame*))
              :name "separator probe"))
       (check "离屏 editor frame 起来"
              (and (wait-until (lambda () (and *frame* (eikonal.editor.api:editor-window *frame*))))
                   (wait-until (lambda () (eikonal.clim:frame-process *frame*)))))
       (eikonal.clim:execute-frame-command *frame* '(eikonal.editor.base::com-probe-sep-start))
       (wait-until (lambda () (getf *out* :phase)) :seconds 5)
       (sleep 0.8)
       (eikonal.clim:execute-frame-command *frame* '(eikonal.editor.base::com-probe-sep-finish))
       (wait-until (lambda () (eq :done (getf *out* :phase))) :seconds 5)
       (if *error*
           (check "separator 探测无错误" nil (princ-to-string *error*))
           (progn
             (check "拖动前有聊天列宽" (plusp (getf *out* :before)) (format nil "~s" *out*))
             (check "拖动后聊天列宽变化"
                    (/= (getf *out* :before) (getf *out* :after))
                    (format nil "~s" *out*)))))
  (ignore-errors (eikonal.clim:frame-exit *frame*))
  (sleep 0.2)
  (ignore-errors (eikonal.clim.sys:destroy-process *process*)))

(format t "~&@@@ SEPARATOR：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(if (zerop *failures*)
    (progn (format t "~&@@@ SEPARATOR-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ SEPARATOR-FAILED~%") (uiop:quit 1)))
