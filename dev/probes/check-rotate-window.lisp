;;; check-rotate-window.lisp --- CG1.6: rotate split layout.
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load dev/probes/check-rotate-window.lisp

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

(defparameter *doc* (format nil "/tmp/eikonal-rotate-~d.md" (random 1000000)))
(with-open-file (o *doc* :direction :output :if-exists :supersede)
  (format o "# Rotate~%~%hello~%~%"))

(defvar *frame* nil) (defvar *process* nil) (defvar *out* nil) (defvar *error* nil)
(defun wait-until (predicate &key (seconds 10))
  (loop repeat (round (* seconds 100)) until (funcall predicate) do (sleep 0.01))
  (funcall predicate))
(defun abs-region (w)
  (let* ((top (eikonal.clim:frame-top-level-sheet eikonal.clim:*application-frame*))
         (tr (eikonal.clim:sheet-delta-transformation w top)))
    (multiple-value-bind (x1 y1 x2 y2) (eikonal.clim:bounding-rectangle* w)
      (multiple-value-bind (ax1 ay1) (eikonal.clim:transform-position tr x1 y1)
        (multiple-value-bind (ax2 ay2) (eikonal.clim:transform-position tr x2 y2)
          (list ax1 ay1 ax2 ay2))))))

(cl:in-package #:eikonal.editor.base)
(define-internal-command (com-probe-rotate :command-table global-table) ()
  (setf cl-user::*error* nil cl-user::*out* nil)
  (handler-case
      (progn
        (eikonal.editor.base::open-path cl-user::*doc*)
        (sleep 0.2)
        (let* ((frame eikonal.clim:*application-frame*)
               (w1 (eikonal.editor.api:editor-window frame)))
          (eikonal.editor.base::split-window-in-frame frame :horizontal)
          (sleep 0.2)
          (let* ((w2 (first (eikonal.editor.base::frame-main-surface-extra-panes frame)))
                 (before (list (cl-user::abs-region w1) (cl-user::abs-region w2)))
                 (dir-before (eikonal.editor.base::rack-direction
                              (eikonal.editor.base::frame-split-rack frame))))
            (eikonal.editor.base::rotate-window-in-frame frame)
            (sleep 0.2)
            (let* ((after (list (cl-user::abs-region w1) (cl-user::abs-region w2)))
                   (dir-after (eikonal.editor.base::rack-direction
                               (eikonal.editor.base::frame-split-rack frame))))
              (eikonal.editor.base::rotate-window-in-frame frame)
              (sleep 0.2)
              (setf cl-user::*out*
                    (list :before before :after after
                          :dir-before dir-before :dir-after dir-after
                          :dir-back (eikonal.editor.base::rack-direction
                                     (eikonal.editor.base::frame-split-rack frame))
                          :back (list (cl-user::abs-region w1) (cl-user::abs-region w2))))))))
    (error (condition) (setf cl-user::*error* condition))))
(cl:in-package #:cl-user)

(unwind-protect
     (progn
       (setf *process*
             (eikonal.clim.sys:make-process
              (lambda ()
                (setf *frame* (eikonal.editor.api:make-editor-frame))
                (eikonal.clim:run-frame-top-level *frame*))
              :name "rotate probe"))
       (check "离屏 editor frame 起来"
              (and (wait-until (lambda () (and *frame* (eikonal.editor.api:editor-window *frame*))))
                   (wait-until (lambda () (eikonal.clim:frame-process *frame*)))))
       (eikonal.clim:execute-frame-command *frame* '(eikonal.editor.base::com-probe-rotate))
       (wait-until (lambda () (or *out* *error*)) :seconds 8)
       (if *error*
           (check "rotate 探测无错误" nil (princ-to-string *error*))
           (let* ((before (getf *out* :before)) (after (getf *out* :after))
                  (b1 (first before)) (b2 (second before))
                  (a1 (first after)) (a2 (second after)))
             (check "分窗后 horizontal" (eq :horizontal (getf *out* :dir-before)))
             (check "旋转后 vertical" (eq :vertical (getf *out* :dir-after)))
             (check "旋转后窗格上下分开"
                    (and (/= (second a1) (second a2))
                         (= (first a1) (first a2)))
                    (format nil "~s" *out*))
             (check "再旋转回 horizontal" (eq :horizontal (getf *out* :dir-back)))
             (check "横向窗格左右分开"
                    (and (/= (first b1) (first b2))
                         (= (second b1) (second b2)))
                    (format nil "~s" *out*)))))
  (ignore-errors (eikonal.clim:frame-exit *frame*))
  (sleep 0.2)
  (ignore-errors (eikonal.clim.sys:destroy-process *process*))
  (ignore-errors (delete-file *doc*)))

(format t "~&@@@ ROTATE-WINDOW：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(if (zerop *failures*)
    (progn (format t "~&@@@ ROTATE-WINDOW-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ ROTATE-WINDOW-FAILED~%") (uiop:quit 1)))
