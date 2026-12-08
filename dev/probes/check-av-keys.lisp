;;; check-av-keys.lisp --- CG1.2: accept-values keyboard submit/cancel restarts.
;;;
;;;   sbcl --non-interactive --load dev/probes/check-av-keys.lisp
;;;
;;; Looks up the C-[ / C-] command-table actions and runs them inside a
;;; RESTART-CASE that mimics ACCEPT-VALUES-TOP-LEVEL; the action must invoke the
;;; submit/cancel restart instead of calling the old undefined placeholder.
;;; No window/focus needed.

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

(defun action-for (gesture)
  (let ((item (eikonal.clim.internals::lookup-keystroke-item
               gesture 'eikonal.clim.extensions:accept-values-pane
               :test #'equal)))
    (and item
         (eq :action (eikonal.clim.internals::command-menu-item-type item))
         (eikonal.clim.internals::command-menu-item-value item))))

(let* ((submit (action-for 'eikonal.clim.internals::av-submit))
       (cancel (action-for 'eikonal.clim.internals::av-cancel))
       (eikonal.clim.internals::*accepting-values-stream* :dummy))
  (check "focused-av-stream 见到绑定的 dummy"
         (eq :dummy (eikonal.clim.internals::focused-av-stream)))
  (check "restart-case 本身可用"
         (eq :submitted (restart-case (invoke-restart 'submit)
                          (submit () :submitted))))
  (check "C-[ 在 accept-values-pane 表里有 :action" (not (null submit)))
  (check "C-] 在 accept-values-pane 表里有 :action" (not (null cancel)))
  (check "C-[ 动作调用 submit restart"
         (and submit
              (eq :submitted
                  (restart-case (funcall submit)
                    (eikonal.clim.internals::submit () :submitted))))
         (format nil "submit=~s" submit))
  (check "C-] 动作调用 cancel restart"
         (and cancel
              (eq :cancelled
                  (restart-case (funcall cancel)
                    (eikonal.clim.internals::cancel () :cancelled))))
         (format nil "cancel=~s" cancel)))

(format t "~&@@@ AV keys：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(if (zerop *failures*)
    (progn (format t "~&@@@ AV-KEYS-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ AV-KEYS-FAILED~%") (uiop:quit 1)))
