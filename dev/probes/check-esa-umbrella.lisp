;;; check-esa-umbrella.lisp --- CG1.7: the merged eikonal.clim.esa system.
;;;
;;;   sbcl --non-interactive --load dev/probes/check-esa-umbrella.lisp
;;;
;;; The 12 modules are now one system; loading it must define all 12 packages
;;; and depend only on eikonal.clim.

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

(defparameter *packages*
  '("EIKONAL.CLIM.ESA.UTILS"
    "EIKONAL.CLIM.ESA.INFO-PANE"
    "EIKONAL.CLIM.ESA.PANE"
    "EIKONAL.CLIM.ESA.BUFFER"
    "EIKONAL.CLIM.ESA.COMMAND-TABLE-MANIPULATION"
    "EIKONAL.CLIM.ESA.MINIBUFFER"
    "EIKONAL.CLIM.ESA.COMMAND-PARSER"
    "EIKONAL.CLIM.ESA.COMMAND-PROCESSOR"
    "EIKONAL.CLIM.ESA.KEYBOARD-MACROS"
    "EIKONAL.CLIM.ESA.FRAME"
    "EIKONAL.CLIM.ESA.STANDARD-KEY-BINDINGS"
    "EIKONAL.CLIM.ESA.TOP-LEVEL"))

(let ((system (asdf:find-system "eikonal.clim.esa" nil)))
  (check "单一系统已注册并加载"
         (and system (asdf:component-loaded-p system)))
  (check "只依赖 eikonal.clim"
         (equal '("eikonal.clim") (asdf:system-depends-on system))
         (format nil "~s" (and system (asdf:system-depends-on system)))))
(dolist (name *packages*)
  (check (format nil "~a 包存在" name) (not (null (find-package name)))))

(format t "~&@@@ ESA umbrella：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(if (zerop *failures*)
    (progn (format t "~&@@@ ESA-UMBRELLA-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ ESA-UMBRELLA-FAILED~%") (uiop:quit 1)))
