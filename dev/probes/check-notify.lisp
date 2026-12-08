;;; check-notify.lisp --- CG1.2: non-blocking notify on the editor frame.
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load dev/probes/check-notify.lisp
;;;
;;; NOTIFY must return immediately with the exit-box action, invoke the callback
;;; with that action, and leave the synchronous NOTIFY-USER path alone (the
;;; probe only checks that the async method is the applicable one).  Manual probe.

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

(defvar *frame* nil)
(defvar *process* nil)
(defvar *result* nil)
(defvar *error* nil)

(cl:in-package #:eikonal.editor.base)
(define-internal-command (com-probe-notify :command-table global-table) ()
  (setf cl-user::*result* nil)
  (handler-case
      (let* ((callback-action nil)
             (start (get-internal-real-time))
             (action (notify "probe: hello"
                             :callback (lambda (value)
                                         (setf callback-action value))))
             (elapsed (/ (- (get-internal-real-time) start)
                         internal-time-units-per-second)))
        (setf cl-user::*result* (list action callback-action elapsed)))
    (error (condition)
      (setf cl-user::*error* condition))))
(cl:in-package #:cl-user)

(defun wait-until (predicate &key (seconds 5))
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
              :name "eikonal notify probe"))
       (check "离屏 editor frame 起来"
              (and (wait-until (lambda () (and *frame* (eikonal.editor.api:editor-window *frame*))))
                   (wait-until (lambda () (eikonal.clim:frame-process *frame*)))))
       (check "notify 方法对 editor frame 适用"
              (let ((methods (compute-applicable-methods
                              #'eikonal.clim:notify-user
                              (list *frame* "probe"))))
                (some (lambda (method)
                        (eq (first (sb-mop:method-specializers method))
                            (find-class 'eikonal.editor.base::eikonal)))
                      methods)))
       (eikonal.clim:execute-frame-command *frame*
                                          '(eikonal.editor.base::com-probe-notify))
       (wait-until (lambda () (or *result* *error*)))
       (if *error*
           (check "notify 没有报错" nil (format nil "~a" *error*))
           (destructuring-bind (action callback-action elapsed) *result*
             (check "notify 返回 exit-box action" (eq action :exit)
                    (format nil "action=~s" action))
             (check "回调收到同一个 action" (eq callback-action :exit)
                    (format nil "callback=~s" callback-action))
             (check "notify 不阻塞（< 0.5s）" (< elapsed 0.5)
                    (format nil "elapsed=~,3fs" elapsed)))))
  (ignore-errors (eikonal.clim:frame-exit *frame*))
  (sleep 0.3)
  (ignore-errors (eikonal.clim.sys:destroy-process *process*)))

(format t "~&@@@ notify：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(if (zerop *failures*)
    (progn (format t "~&@@@ NOTIFY-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ NOTIFY-FAILED~%") (uiop:quit 1)))
