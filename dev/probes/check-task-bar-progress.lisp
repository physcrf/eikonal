;;; check-task-bar-progress.lisp --- CG1.6: task-bar todo fraction.
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load dev/probes/check-task-bar-progress.lisp
;;;
;;; The task bar now draws a bottom progress bar from :TODO-DONE/:TODO-TOTAL; the
;;; fraction helper is pure, so the probe checks it without a medium.

(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.editor.api" :silent t))

(defvar *checks* 0) (defvar *failures* 0)
(defun check (name ok &optional detail)
  (incf *checks*) (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail) ok)

(let ((fraction (eikonal.editor.chat::chat-task-bar-todo-fraction
                 '(:todo-done 1 :todo-total 4))))
  (check "1/4 -> 1/4" (= 1/4 fraction) (format nil "~s" fraction)))
(check "无待办 -> 0"
       (zerop (eikonal.editor.chat::chat-task-bar-todo-fraction '(:todo-done 2))))
(check "done 超过 total 夹到 1"
       (= 1 (eikonal.editor.chat::chat-task-bar-todo-fraction '(:todo-done 9 :todo-total 4))))

(format t "~&@@@ TASK-BAR-PROGRESS：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(if (zerop *failures*)
    (progn (format t "~&@@@ TASK-BAR-PROGRESS-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ TASK-BAR-PROGRESS-FAILED~%") (uiop:quit 1)))
