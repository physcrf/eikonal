;;; check-esa-deps.lisp --- CG1.7: the merged ESA only depends on eikonal.clim.
;;;
;;;   sbcl --non-interactive --load dev/probes/check-esa-deps.lisp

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

(defun dependency-name (dep)
  (cond ((stringp dep) dep)
        ((symbolp dep) (string dep))
        ((and (consp dep) (stringp (first dep))) (first dep))
        (t nil)))

(let* ((system (asdf:find-system "eikonal.clim.esa"))
       (deps (mapcar #'dependency-name
                     (asdf:system-depends-on system))))
  (check "ESA 系统只有 eikonal.clim 一个依赖"
         (equal '("eikonal.clim") deps)
         (format nil "deps=~s" deps))
  (check "没有 eikonal.* domain 依赖"
         (null (remove-if (lambda (dep)
                            (or (null dep)
                                (not (uiop:string-prefix-p "eikonal." dep))
                                (uiop:string-prefix-p "eikonal.clim" dep)))
                          deps))
         (format nil "deps=~s" deps)))

(format t "~&@@@ ESA deps：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(if (zerop *failures*)
    (progn (format t "~&@@@ ESA-DEPS-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ ESA-DEPS-FAILED~%") (uiop:quit 1)))
