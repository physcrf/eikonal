;;; check-split-layout.lisp --- CG1.6: manual split rack owns placement.
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load dev/probes/check-split-layout.lisp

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

(defparameter *doc* (format nil "/tmp/eikonal-split-~d.md" (random 1000000)))
(with-open-file (o *doc* :direction :output :if-exists :supersede)
  (format o "# split~%~%hello record~%~%"))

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
(define-internal-command (com-probe-split-layout :command-table global-table) ()
  (setf cl-user::*error* nil cl-user::*out* nil)
  (handler-case
      (progn
        (eikonal.editor.base::open-path cl-user::*doc*)
        (sleep 0.2)
        (let* ((frame eikonal.clim:*application-frame*)
               (w1 (eikonal.editor.api:editor-window frame)))
          (eikonal.editor.base::split-window-in-frame frame :horizontal)
          (sleep 0.3)
          (let* ((rack (eikonal.editor.base::frame-split-rack frame))
                 (w2 (first (eikonal.editor.base::frame-main-surface-extra-panes frame)))
                 (children (eikonal.clim:sheet-children rack)))
            (setf cl-user::*out*
                  (list :manual (typep rack 'eikonal.clim:manual-hrack-pane)
                        :n (length children)
                        :group-trans
                        (mapcar (lambda (c)
                                  (multiple-value-list
                                   (eikonal.clim:transform-position
                                    (eikonal.clim:sheet-transformation c) 0 0)))
                                children)
                        :r1 (cl-user::abs-region w1)
                        :r2 (cl-user::abs-region w2))))))
    (error (condition) (setf cl-user::*error* condition))))
(cl:in-package #:cl-user)

(unwind-protect
     (progn
       (setf *process*
             (eikonal.clim.sys:make-process
              (lambda ()
                (setf *frame* (eikonal.editor.api:make-editor-frame))
                (eikonal.clim:run-frame-top-level *frame*))
              :name "split layout probe"))
       (check "离屏 editor frame 起来"
              (and (wait-until (lambda () (and *frame* (eikonal.editor.api:editor-window *frame*))))
                   (wait-until (lambda () (eikonal.clim:frame-process *frame*)))))
       (eikonal.clim:execute-frame-command *frame*
                                          '(eikonal.editor.base::com-probe-split-layout))
       (wait-until (lambda () (or *out* *error*)) :seconds 8)
       (if *error*
           (check "split layout 探测无错误" nil (princ-to-string *error*))
           (let ((r1 (getf *out* :r1)) (r2 (getf *out* :r2)))
             (check "split rack 是 manual-hrack" (getf *out* :manual)
                    (format nil "~s" *out*))
             (check "两个 group 变换是 0 / 361"
                    (equal '((0 0) (361 0)) (getf *out* :group-trans))
                    (format nil "~s" *out*))
             (check "两个 surface 横向分开"
                    (and (/= (first r1) (first r2))
                         (= (second r1) (second r2)))
                    (format nil "~s" *out*)))))
  (ignore-errors (eikonal.clim:frame-exit *frame*))
  (sleep 0.2)
  (ignore-errors (eikonal.clim.sys:destroy-process *process*))
  (ignore-errors (delete-file *doc*)))

(format t "~&@@@ SPLIT-LAYOUT：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(if (zerop *failures*)
    (progn (format t "~&@@@ SPLIT-LAYOUT-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ SPLIT-LAYOUT-FAILED~%") (uiop:quit 1)))
