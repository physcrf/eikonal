;;; check-esa-deps.lisp --- CG1.7: ESA systems depend only on eikonal.clim.
;;;
;;;   sbcl --non-interactive --load dev/probes/check-esa-deps.lisp
;;;
;;; The adopted ESA modules must not reach back into eikonal's domain systems;
;;; every eikonal.* dependency must start with eikonal.clim.  This pins the
;;; one-way dependency direction from CG1.7.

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

(defun esa-system-names ()
  (remove-if-not (lambda (name) (uiop:string-prefix-p "eikonal.clim.esa" name))
                 (asdf:registered-systems)))

(let* ((names (esa-system-names))
       (bad '()))
  (dolist (name names)
    (let ((system (asdf:find-system name)))
      (dolist (dep (asdf:system-depends-on system))
        (let ((dependency (dependency-name dep)))
          (when (and dependency
                     (uiop:string-prefix-p "eikonal." dependency)
                     (not (uiop:string-prefix-p "eikonal.clim" dependency)))
            (push (list name dependency) bad))))))
  (check "ESA 系统数量为 13（12 模块 + 伞）" (= 13 (length names))
         (format nil "count=~d" (length names)))
  (check "ESA 只依赖 eikonal.clim*" (null bad)
         (format nil "bad=~s" bad)))

(format t "~&@@@ ESA deps：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(if (zerop *failures*)
    (progn (format t "~&@@@ ESA-DEPS-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ ESA-DEPS-FAILED~%") (uiop:quit 1)))
