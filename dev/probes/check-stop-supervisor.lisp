;;; B5.2 探针：Stop 的 supervisor 在宽限期后记录「仍在运行」，不强杀。
;;;
;;;   sbcl --non-interactive --load dev/probes/check-stop-supervisor.lisp
;;;   make stop-supervisor
(cl:in-package #:cl-user)
(setf (uiop:getenv "EIKONAL_STATE_DIR")
      (namestring (merge-pathnames "eikonal-stop-supervisor/"
                                   (uiop:temporary-directory))))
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
       (thread (bt:make-thread (lambda () (sleep 3))
                               :name "b5 unkillable turn")))
  (eikonal.chat::%register-chat-session session)
  (setf (eikonal.chat:chat-session-state session) :running
        (eikonal.chat:chat-session-turn-thread session) thread)
  (let ((supervisor (let ((eikonal.chat:*stop-supervisor-grace-seconds* 0.2)
                          (eikonal.chat:*stop-supervisor-dump-backtraces-p* nil))
                      (eikonal.chat:chat-supervise-stop (list session)))))
    (check "supervisor 起得来" (not (null supervisor)))
    (bt:join-thread supervisor)
    (check "会话仍在 running（不假装已停）"
           (eq :running (eikonal.chat:chat-session-state session)))
    (check "回合线程仍活着（没有强杀）"
           (bt:thread-alive-p thread))
    (let ((last (car (last (eikonal.chat:chat-session-messages session)))))
      (check "留了一条可见的『仍在运行』说明"
             (and last
                  (eq :error (ignore-errors
                               (eikonal.chat:chat-message-kind last)))
                  (search "仍在运行" (eikonal.chat:chat-message-text last))))))
  (setf (eikonal.chat:chat-session-state session) :idle
        (eikonal.chat:chat-session-turn-thread session) nil)
  (bt:join-thread thread))

(format t "~&@@@ B5-STOP-SUPERVISOR checks=~d failures=~d~%" *checks* *failures*)
(uiop:quit (if (zerop *failures*) 0 1))
