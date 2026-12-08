;;; check-question-ask.lisp --- CG1.2: free-text questions use CLIM ASK.
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load dev/probes/check-question-ask.lisp
;;;
;;; READ-FREE-TEXT-QUESTION now reads through ASK (inline accepting-values)
;;; instead of the minibuffer; :AUTO-SUBMIT keeps the probe headless.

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
(defvar *answer* nil)
(defvar *error* nil)

(defun wait-until (predicate &key (seconds 10))
  (loop repeat (round (* seconds 100))
        until (funcall predicate)
        do (sleep 0.01))
  (funcall predicate))

(cl:in-package #:eikonal.editor.base)
(define-internal-command (com-probe-free-text-question :command-table global-table) ()
  (setf cl-user::*answer* nil
        cl-user::*error* nil)
  (handler-case
      (setf cl-user::*answer*
            (multiple-value-list
             (eikonal.editor.chat::read-free-text-question
              (eikonal.clim:frame-standard-input eikonal.clim:*application-frame*)
              1 1 '(:question "Pick something?" :options #())
              :auto-submit t)))
    (error (condition)
      (setf cl-user::*error* condition))))
(cl:in-package #:cl-user)

(unwind-protect
     (progn
       (setf *process*
             (eikonal.clim.sys:make-process
              (lambda ()
                (setf *frame* (eikonal.editor.api:make-editor-frame))
                (eikonal.clim:run-frame-top-level *frame*))
              :name "question-ask probe"))
       (check "离屏 editor frame 起来"
              (and (wait-until (lambda () (and *frame* (eikonal.editor.api:editor-window *frame*))))
                   (wait-until (lambda () (eikonal.clim:frame-process *frame*)))))
       (eikonal.clim:execute-frame-command *frame*
                                          '(eikonal.editor.base::com-probe-free-text-question))
       (wait-until (lambda () (or *answer* *error*)))
       (if *error*
           (check "自由文本提问没有报错" nil (princ-to-string *error*))
           (check "空答案返回 (NIL NIL NIL)"
                  (equal '(nil nil nil) *answer*)
                  (format nil "answer=~s" *answer*))))
  (ignore-errors (eikonal.clim:frame-exit *frame*))
  (sleep 0.2)
  (ignore-errors (eikonal.clim.sys:destroy-process *process*)))

(format t "~&@@@ QUESTION-ASK：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(if (zerop *failures*)
    (progn (format t "~&@@@ QUESTION-ASK-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ QUESTION-ASK-FAILED~%") (uiop:quit 1)))
