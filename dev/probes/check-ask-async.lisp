;;; check-ask-async.lisp --- CG1.2: ASK-ASYNC from a background thread.
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load dev/probes/check-ask-async.lisp
;;;
;;; The form must be queued to the frame thread (EXECUTE-FRAME-COMMAND, no new
;;; frame) and the caller waits on a condition; :AUTO-SUBMIT keeps the probe
;;; headless.

(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.editor.api" :silent t))

(defvar *checks* 0)
(defvar *failures* 0)

(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail)
  ok)

(defvar *frame* nil)
(defvar *process* nil)
(defvar *result* nil)
(defvar *error* nil)

(defun wait-until (predicate &key (seconds 10))
  (loop repeat (round (* seconds 100))
        until (funcall predicate)
        do (sleep 0.01))
  (funcall predicate))

(unwind-protect
     (progn
       (setf *process*
             (eikonal.clim.sys:make-process
              (lambda ()
                (setf *frame* (eikonal.editor.api:make-editor-frame))
                (eikonal.clim:run-frame-top-level *frame*))
              :name "eikonal ask-async probe"))
       (check "离屏 editor frame 起来"
              (and (wait-until (lambda () (and *frame* (eikonal.editor.api:editor-window *frame*))))
                   (wait-until (lambda () (eikonal.clim:frame-process *frame*)))))
       (flet ((call-async (&rest args)
                (let ((result nil) (error nil))
                  (let ((worker
                          (eikonal.clim.sys:make-process
                           (lambda ()
                             (handler-case
                                 (setf result
                                       (multiple-value-list
                                        (apply #'eikonal.editor.base:ask-async
                                               *frame* args)))
                               (error (condition)
                                 (setf error condition))))
                           :name "ask-async caller")))
                    (wait-until (lambda () (or result error)) :seconds 10)
                    (ignore-errors (eikonal.clim.sys:destroy-process worker)))
                  (if error (error error) result))))
         ;; Call from a worker process, like a background model/tool thread.
         (let ((result (call-async "Async: " :default "async"
                                   :auto-submit t :timeout 5)))
           (check "后台调用 ASK-ASYNC 得到表单结果"
                  (equal '("async" nil nil) result)
                  (format nil "result=~s" result)))
         (let ((result (call-async "Timeout: " :timeout 0.3)))
           (check "ASK-ASYNC 超时返回"
                  (equal '(nil nil t) result)
                  (format nil "result=~s" result)))
         (sleep 0.5)
         (let ((result (call-async "After: " :default "after"
                                   :auto-submit t :timeout 5)))
           (check "超时取消后 frame 仍可再次询问"
                  (equal '("after" nil nil) result)
                  (format nil "result=~s" result)))))
  (ignore-errors (eikonal.clim:frame-exit *frame*))
  (sleep 0.3)
  (ignore-errors (eikonal.clim.sys:destroy-process *process*)))

(format t "~&@@@ ASK-ASYNC：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(if (zerop *failures*)
    (progn (format t "~&@@@ ASK-ASYNC-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ ASK-ASYNC-FAILED~%") (uiop:quit 1)))
