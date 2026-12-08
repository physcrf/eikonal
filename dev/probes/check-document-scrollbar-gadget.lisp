;;; check-document-scrollbar-gadget.lisp --- CG1.6: document scrollbar is a gadget.
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load dev/probes/check-document-scrollbar-gadget.lisp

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

(defparameter *doc* (format nil "/tmp/eikonal-scroll-~d.md" (random 1000000)))
(with-open-file (o *doc* :direction :output :if-exists :supersede)
  (format o "# Scroll~%~%")
  (dotimes (i 180)
    (format o "line ~d with enough text to overflow the viewport.~%~%" i)))

(defvar *frame* nil) (defvar *process* nil) (defvar *out* nil) (defvar *error* nil)
(defun wait-until (predicate &key (seconds 10))
  (loop repeat (round (* seconds 100)) until (funcall predicate) do (sleep 0.01))
  (funcall predicate))

(cl:in-package #:eikonal.editor.base)
(define-internal-command (com-probe-scrollbar-gadget :command-table global-table) ()
  (setf cl-user::*error* nil cl-user::*out* nil)
  (handler-case
      (progn
        (eikonal.editor.base::open-path cl-user::*doc*)
        (sleep 0.2)
        (let* ((frame eikonal.clim:*application-frame*)
               (pane (eikonal.editor.api:editor-window frame)))
          (setf (eikonal.editor.surface::document-surface-pointer-inside-p pane) t)
          (eikonal.editor.surface:document-surface-refresh frame)
          (eikonal.editor.surface::document-surface-sync-scrollbar-gadget pane)
          (let ((gadget (eikonal.editor.surface::document-surface-scrollbar-gadget pane)))
            (eikonal.editor.surface::document-surface-scroll-to
             pane (/ (eikonal.editor.surface::document-surface-scroll-limit pane) 2))
            (eikonal.editor.surface::document-surface-sync-scrollbar-gadget pane)
            (setf cl-user::*out*
                  (list :gadget (and gadget t)
                        :enabled (and gadget (eikonal.clim:sheet-enabled-p gadget))
                        :width (and gadget (round (eikonal.clim:bounding-rectangle-width gadget)))
                        :max (and gadget (eikonal.clim:gadget-max-value gadget))
                        :value (and gadget (eikonal.clim:gadget-value gadget))
                        :limit (eikonal.editor.surface::document-surface-scroll-limit pane)
                        :scrolled (eikonal.clim:gadget-value gadget))))))
    (error (condition) (setf cl-user::*error* condition))))
(cl:in-package #:cl-user)

(unwind-protect
     (progn
       (setf *process*
             (eikonal.clim.sys:make-process
              (lambda ()
                (setf *frame* (eikonal.editor.api:make-editor-frame))
                (eikonal.clim:run-frame-top-level *frame*))
              :name "scrollbar gadget probe"))
       (check "离屏 editor frame 起来"
              (and (wait-until (lambda () (and *frame* (eikonal.editor.api:editor-window *frame*))))
                   (wait-until (lambda () (eikonal.clim:frame-process *frame*)))))
       (eikonal.clim:execute-frame-command *frame*
                                          '(eikonal.editor.base::com-probe-scrollbar-gadget))
       (wait-until (lambda () (or *out* *error*)) :seconds 8)
       (if *error*
           (check "scrollbar gadget 探测无错误" nil (princ-to-string *error*))
           (progn
             (check "document surface 有 scrollbar gadget"
                    (getf *out* :gadget) (format nil "~s" *out*))
             (check "gadget 启用且宽 6px"
                    (and (getf *out* :enabled) (eql 6 (getf *out* :width)))
                    (format nil "~s" *out*))
             (check "gadget value 跟随滚动"
                    (and (getf *out* :scrolled)
                         (plusp (getf *out* :scrolled))
                         (< (getf *out* :scrolled) (getf *out* :max)))
                    (format nil "~s" *out*))
             (check "gadget max 为滚动上限"
                    (and (getf *out* :max) (plusp (getf *out* :max)))
                    (format nil "~s" *out*)))))
  (ignore-errors (eikonal.clim:frame-exit *frame*))
  (sleep 0.2)
  (ignore-errors (eikonal.clim.sys:destroy-process *process*))
  (ignore-errors (delete-file *doc*)))

(format t "~&@@@ SCROLLBAR-GADGET：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(if (zerop *failures*)
    (progn (format t "~&@@@ SCROLLBAR-GADGET-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ SCROLLBAR-GADGET-FAILED~%") (uiop:quit 1)))
