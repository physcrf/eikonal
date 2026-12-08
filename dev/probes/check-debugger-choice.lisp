;;; check-debugger-choice.lisp --- CG1.2: debugger restart choice via choose-one.
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load dev/probes/check-debugger-choice.lisp
;;;
;;; READ-DEBUGGER-CHOICE now builds a label alist and asks with CLIM CHOOSE-ONE
;;; (accepting-values); the probe checks the labels/values and drives one form
;;; with :AUTO-SUBMIT.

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
(defvar *choice* nil)
(defvar *error* nil)

(defun wait-until (predicate &key (seconds 10))
  (loop repeat (round (* seconds 100))
        until (funcall predicate)
        do (sleep 0.01))
  (funcall predicate))

(cl:in-package #:eikonal.editor.base)
(define-internal-command (com-probe-debugger-choice :command-table global-table) ()
  (setf cl-user::*choice* nil
        cl-user::*error* nil)
  (handler-case
      (setf cl-user::*choice*
            (eikonal.editor.platform:read-debugger-choice "Boom"
                                  '((:name "ABORT") (:name "RETRY"))
                                  :auto-submit t))
    (error (condition)
      (setf cl-user::*error* condition))))
(cl:in-package #:cl-user)

(let ((options (eikonal.editor.platform::debugger-choice-options
                '((:name "ABORT") (:name "RETRY")))))
  (check "选项标签含索引/abort/retry"
         (equal '("0: ABORT" "1: RETRY" "q: abort" "R: retry")
                (mapcar #'car options)))
  (check "选项值映射到索引/关键字"
         (equal '(0 1 :abort :retry) (mapcar #'cdr options))))

(unwind-protect
     (progn
       (setf *process*
             (eikonal.clim.sys:make-process
              (lambda ()
                (setf *frame* (eikonal.editor.api:make-editor-frame))
                (eikonal.clim:run-frame-top-level *frame*))
              :name "debugger-choice probe"))
       (check "离屏 editor frame 起来"
              (and (wait-until (lambda () (and *frame* (eikonal.editor.api:editor-window *frame*))))
                   (wait-until (lambda () (eikonal.clim:frame-process *frame*)))))
       (eikonal.clim:execute-frame-command *frame*
                                          '(eikonal.editor.base::com-probe-debugger-choice))
       (wait-until (lambda () (or *choice* *error*)))
       (if *error*
           (check "READ-DEBUGGER-CHOICE 没有报错" nil (princ-to-string *error*))
           (check "默认选择第一个 restart（索引 0）"
                  (eql 0 *choice*) (format nil "choice=~s" *choice*))))
  (ignore-errors (eikonal.clim:frame-exit *frame*))
  (sleep 0.2)
  (ignore-errors (eikonal.clim.sys:destroy-process *process*)))

(format t "~&@@@ DEBUGGER-CHOICE：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(if (zerop *failures*)
    (progn (format t "~&@@@ DEBUGGER-CHOICE-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ DEBUGGER-CHOICE-FAILED~%") (uiop:quit 1)))
