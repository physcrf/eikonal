;;; check-window-close.lisp --- CG1.6: close one / close others.
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load dev/probes/check-window-close.lisp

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

(defparameter *doc* (format nil "/tmp/eikonal-close-~d.md" (random 1000000)))
(with-open-file (o *doc* :direction :output :if-exists :supersede)
  (format o "# close~%~%hello~%~%"))

(defvar *frame* nil) (defvar *process* nil) (defvar *out* nil) (defvar *error* nil)
(defun wait-until (predicate &key (seconds 10))
  (loop repeat (round (* seconds 100)) until (funcall predicate) do (sleep 0.01))
  (funcall predicate))

(cl:in-package #:eikonal.editor.base)
(define-internal-command (com-probe-close :command-table global-table) ()
  (setf cl-user::*error* nil cl-user::*out* nil)
  (handler-case
      (progn
        (eikonal.editor.base::open-path cl-user::*doc*)
        (sleep 0.2)
        (let ((frame eikonal.clim:*application-frame*))
          (eikonal.editor.base::split-window-in-frame frame :horizontal)
          (sleep 0.2)
          (let ((after-split (length (eikonal.clim.esa.frame:windows frame))))
            (eikonal.editor.base::delete-window-in-frame frame)
            (sleep 0.2)
            (let ((after-delete (length (eikonal.clim.esa.frame:windows frame))))
              (eikonal.editor.base::split-window-in-frame frame :vertical)
              (sleep 0.2)
              (eikonal.editor.base::delete-other-windows-in-frame frame)
              (sleep 0.2)
              (setf cl-user::*out*
                    (list :after-split after-split
                          :after-delete after-delete
                          :after-other (length (eikonal.clim.esa.frame:windows frame))))))))
    (error (condition) (setf cl-user::*error* condition))))
(cl:in-package #:cl-user)

(unwind-protect
     (progn
       (setf *process*
             (eikonal.clim.sys:make-process
              (lambda ()
                (setf *frame* (eikonal.editor.api:make-editor-frame))
                (eikonal.clim:run-frame-top-level *frame*))
              :name "window close probe"))
       (check "离屏 editor frame 起来"
              (and (wait-until (lambda () (and *frame* (eikonal.editor.api:editor-window *frame*))))
                   (wait-until (lambda () (eikonal.clim:frame-process *frame*)))))
       (eikonal.clim:execute-frame-command *frame* '(eikonal.editor.base::com-probe-close))
       (wait-until (lambda () (or *out* *error*)) :seconds 8)
       (if *error*
           (check "window close 探测无错误" nil (princ-to-string *error*))
           (progn
             (check "分窗后有 2 个 window" (= 2 (getf *out* :after-split))
                    (format nil "~s" *out*))
             (check "delete-window 后剩 1 个" (= 1 (getf *out* :after-delete))
                    (format nil "~s" *out*))
             (check "delete-other-windows 后仍 1 个" (= 1 (getf *out* :after-other))
                    (format nil "~s" *out*)))))
  (ignore-errors (eikonal.clim:frame-exit *frame*))
  (sleep 0.2)
  (ignore-errors (eikonal.clim.sys:destroy-process *process*))
  (ignore-errors (delete-file *doc*)))

(format t "~&@@@ WINDOW-CLOSE：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(if (zerop *failures*)
    (progn (format t "~&@@@ WINDOW-CLOSE-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ WINDOW-CLOSE-FAILED~%") (uiop:quit 1)))
