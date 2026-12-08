;;; check-pointer-input-context.lisp --- CG1.5: pointer-only input context.
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load dev/probes/check-pointer-input-context.lisp
;;;
;;; CALL-WITH-POINTER-INPUT-CONTEXT must install *INPUT-CONTEXT* and the pointer
;;; handler while leaving *INPUT-WAIT-TEST* untouched (the reason the earlier
;;; WITH-INPUT-CONTEXT wrappers broke ESA's keyboard probes).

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

(defvar *frame* nil) (defvar *process* nil) (defvar *result* nil) (defvar *error* nil)
(defun wait-until (predicate &key (seconds 10))
  (loop repeat (round (* seconds 100)) until (funcall predicate) do (sleep 0.01))
  (funcall predicate))

(cl:in-package #:eikonal.editor.base)
(define-internal-command (com-probe-pointer-context :command-table global-table) ()
  (setf cl-user::*error* nil cl-user::*result* nil)
  (handler-case
      (let ((wait-before eikonal.clim.internals::*input-wait-test*)
            (ctx nil) (handler nil) (wait-inside nil))
        (eikonal.clim:call-with-pointer-input-context
         (lambda ()
           (setf ctx eikonal.clim.internals::*input-context*
                 handler eikonal.clim.internals::*pointer-button-press-handler*
                 wait-inside eikonal.clim.internals::*input-wait-test*)))
        (setf cl-user::*result*
              (list :context (consp ctx)
                    :handler (eq handler
                                 (symbol-function 'eikonal.clim.internals::pointer-input-context-handler))
                    :wait-same (eq wait-before wait-inside))))
    (error (condition) (setf cl-user::*error* condition))))
(cl:in-package #:cl-user)

(unwind-protect
     (progn
       (setf *process*
             (eikonal.clim.sys:make-process
              (lambda ()
                (setf *frame* (eikonal.editor.api:make-editor-frame))
                (eikonal.clim:run-frame-top-level *frame*))
              :name "pointer-context probe"))
       (check "离屏 editor frame 起来"
              (and (wait-until (lambda () (and *frame* (eikonal.editor.api:editor-window *frame*))))
                   (wait-until (lambda () (eikonal.clim:frame-process *frame*)))))
       (eikonal.clim:execute-frame-command *frame*
                                          '(eikonal.editor.base::com-probe-pointer-context))
       (wait-until (lambda () (or *result* *error*)) :seconds 5)
       (if *error*
           (check "pointer context 探测无错误" nil (princ-to-string *error*))
           (progn
             (check "input context 已安装" (getf *result* :context)
                    (format nil "~s" *result*))
             (check "pointer handler 是 pointer-input-context-handler"
                    (getf *result* :handler))
             (check "input-wait-test 没被改写" (getf *result* :wait-same)))))
  (ignore-errors (eikonal.clim:frame-exit *frame*))
  (sleep 0.2)
  (ignore-errors (eikonal.clim.sys:destroy-process *process*)))

(format t "~&@@@ POINTER-CONTEXT：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(if (zerop *failures*)
    (progn (format t "~&@@@ POINTER-CONTEXT-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ POINTER-CONTEXT-FAILED~%") (uiop:quit 1)))
