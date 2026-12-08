;;; check-menu-filter.lisp --- CG1.2: menu-choose :filter.
;;;
;;;   sbcl --non-interactive --load dev/probes/check-menu-filter.lisp
;;;
;;; Headless check of the filter plumbing: MENU-FILTER-ITEMS keeps the items
;;; accepted by the predicate, and both MENU-CHOOSE and
;;; FRAME-MANAGER-MENU-CHOOSE advertise the :FILTER keyword.  Manual probe.

(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.clim" :silent t))

(defvar *checks* 0)
(defvar *failures* 0)

(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail)
  ok)

(defun key-arg-p (function name)
  (let ((lambda-list (sb-introspect:function-lambda-list function)))
    (some (lambda (key)
            (and (symbolp key)
                 (string-equal (symbol-name key) (string name))))
          lambda-list)))

(let* ((items '(:one :two :three))
       (filtered (eikonal.clim.internals::menu-filter-items
                  items (lambda (item) (member item '(:one :three))))))
  (check "filter 保留谓词接受的项" (equal filtered '(:one :three))
         (format nil "~s" filtered))
  (check "filter 为 NIL 时原样返回"
         (equal (eikonal.clim.internals::menu-filter-items items nil) items))
  (check "menu-choose 暴露 :filter"
         (key-arg-p #'eikonal.clim:menu-choose :filter))
  (check "frame-manager-menu-choose 暴露 :filter"
         (key-arg-p #'eikonal.clim.internals::frame-manager-menu-choose :filter))
  (check "menu-choose 暴露 :description"
         (key-arg-p #'eikonal.clim:menu-choose :description))
  (check "frame-manager-menu-choose 暴露 :description"
         (key-arg-p #'eikonal.clim.internals::frame-manager-menu-choose :description)))

(format t "~&@@@ menu filter：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(if (zerop *failures*)
    (progn (format t "~&@@@ MENU-FILTER-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ MENU-FILTER-FAILED~%") (uiop:quit 1)))
