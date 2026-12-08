;;; check-esa-umbrella.lisp --- CG1.7: the eikonal.clim.esa umbrella.
;;;
;;;   sbcl --non-interactive --load dev/probes/check-esa-umbrella.lisp
;;;
;;; Loading the umbrella system must register and load all 12 moved ESA
;;; modules; this pins the single-system entry point introduced after the
;;; esclados adoption.

(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.clim.esa" :silent t))

(defvar *checks* 0)
(defvar *failures* 0)

(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail)
  ok)

(defparameter *systems*
  '("eikonal.clim.esa.utilities"
    "eikonal.clim.esa.info-pane"
    "eikonal.clim.esa.pane"
    "eikonal.clim.esa.buffer"
    "eikonal.clim.esa.command-table-manipulation"
    "eikonal.clim.esa.minibuffer"
    "eikonal.clim.esa.command-parser"
    "eikonal.clim.esa.command-processing"
    "eikonal.clim.esa.keyboard-macros"
    "eikonal.clim.esa.frame"
    "eikonal.clim.esa.standard-key-bindings"
    "eikonal.clim.esa.top-level"))

(check "伞系统本身已加载" (asdf:component-loaded-p (asdf:find-system "eikonal.clim.esa")))
(dolist (name *systems*)
  (check (format nil "~a 已注册并加载" name)
         (let ((system (asdf:find-system name nil)))
           (and system (asdf:component-loaded-p system)))))

(format t "~&@@@ ESA umbrella：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(if (zerop *failures*)
    (progn (format t "~&@@@ ESA-UMBRELLA-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ ESA-UMBRELLA-FAILED~%") (uiop:quit 1)))
