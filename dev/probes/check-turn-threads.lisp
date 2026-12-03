;;; B5.1 探针：show-resources 的回合线程清单只读、准确。
;;;
;;;   sbcl --non-interactive --load dev/probes/check-turn-threads.lisp
;;;   make turn-threads
(cl:in-package #:cl-user)
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t))

(defvar *checks* 0)
(defvar *failures* 0)
(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&~:[FAIL~;PASS~] ~a~@[  ~a~]~%" ok name detail))

(let* ((session (eikonal.chat:make-chat-session))
       (thread (bt:make-thread (lambda () (sleep 0.5))
                               :name "b5 fake turn")))
  (eikonal.chat::%register-chat-session session)
  (setf (eikonal.chat:chat-session-turn-thread session) thread)
  (let ((rows (eikonal.editor.base::turn-thread-rows)))
    (check "活着的回合线程出现在清单里"
           (some (lambda (row) (eq thread (getf row :thread))) rows)))
  (bt:join-thread thread)
  ;; 线程死了但槽还没清：清单不应该把死线程算进去（B5.3 自检会据此复位）。
  (let ((rows (eikonal.editor.base::turn-thread-rows)))
    (check "死线程不出现在清单里"
           (not (some (lambda (row) (eq thread (getf row :thread))) rows))))
  (setf (eikonal.chat:chat-session-turn-thread session) nil))

(format t "~&@@@ B5-TURN-THREADS checks=~d failures=~d~%" *checks* *failures*)
(uiop:quit (if (zerop *failures*) 0 1))
