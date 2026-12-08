;;; check-dired-confirm.lisp --- CG1.2: dired confirmation via CLIM MEMBER accept.
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load dev/probes/check-dired-confirm.lisp
;;;
;;; Types an answer into DIRED-CONFIRM on the real minibuffer: "yes" returns the
;;; member, empty Return takes the default "no", Escape cancels with NIL.  Manual.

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
(define-internal-command (com-probe-dired-confirm :command-table global-table) ()
  (setf cl-user::*result* :unset
        cl-user::*error* nil)
  (handler-case
      (setf cl-user::*result*
            (dired-confirm eikonal.clim:*application-frame* "Probe delete? "))
    (error (condition)
      (setf cl-user::*error* condition))))
(cl:in-package #:cl-user)

(defun wait-until (predicate &key (seconds 5))
  (loop repeat (round (* seconds 100))
        until (funcall predicate)
        do (sleep 0.01))
  (funcall predicate))

(defun push-key (pane key-name char)
  (eikonal.clim:dispatch-event
   pane
   (make-instance 'eikonal.clim:key-press-event
                  :sheet pane :x 0 :y 0 :modifier-state 0
                  :key-name key-name :key-character char))
  (sleep 0.05))

(defun push-text (pane text)
  (loop for char across text
        do (push-key pane (intern (string-upcase (string char)) :keyword) char)))

(defun start-command ()
  (setf *result* :unset *error* nil)
  (eikonal.clim:execute-frame-command *frame*
                                      '(eikonal.editor.base::com-probe-dired-confirm))
  (sleep 0.4)
  (eikonal.clim:frame-standard-input *frame*))

(defun finish ()
  (wait-until (lambda () (not (eq *result* :unset))) :seconds 5)
  (values *result* *error*))

(unwind-protect
     (progn
       (setf *process*
             (eikonal.clim.sys:make-process
              (lambda ()
                (setf *frame* (eikonal.editor.api:make-editor-frame))
                (eikonal.clim:run-frame-top-level *frame*))
              :name "eikonal dired confirm probe"))
       (check "离屏 editor frame 起来"
              (and (wait-until (lambda () (and *frame* (eikonal.editor.api:editor-window *frame*))))
                   (wait-until (lambda () (eikonal.clim:frame-process *frame*)))))
       (let ((pane (start-command)))
         (push-key pane :return #\Return)
         (multiple-value-bind (result error) (finish)
           (check "空 Return 取 default no" (and (null error) (string= "no" result))
                  (format nil "result=~s error=~s" result (and error (type-of error))))))
       (let ((pane (start-command)))
         (push-text pane "yes")
         (push-key pane :return #\Return)
         (multiple-value-bind (result error) (finish)
           (check "输入 yes 返回 yes" (and (null error) (string= "yes" result))
                  (format nil "result=~s error=~s" result (and error (type-of error))))))
       (let ((pane (start-command)))
         (push-key pane :escape #\Escape)
         (multiple-value-bind (result error) (finish)
           (check "Escape 取消返回 NIL" (and (null error) (null result))
                  (format nil "result=~s error=~s" result (and error (type-of error)))))))
  (ignore-errors (eikonal.clim:frame-exit *frame*))
  (sleep 0.3)
  (ignore-errors (eikonal.clim.sys:destroy-process *process*)))

(format t "~&@@@ dired confirm：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(if (zerop *failures*)
    (progn (format t "~&@@@ DIRED-CONFIRM-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ DIRED-CONFIRM-FAILED~%") (uiop:quit 1)))
