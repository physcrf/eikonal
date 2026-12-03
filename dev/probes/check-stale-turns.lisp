;;; B5.3 探针：:running 但没有活线程的会话能被发现并显式复位。
;;;
;;;   sbcl --non-interactive --load dev/probes/check-stale-turns.lisp
;;;   make stale-turns
(cl:in-package #:cl-user)
(setf (uiop:getenv "EIKONAL_STATE_DIR")
      (namestring (merge-pathnames "eikonal-stale-turns/"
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

(let* ((session (eikonal.chat:make-chat-session)))
  (eikonal.chat::%register-chat-session session)
  ;; 空闲会话不算陈旧。
  (check "idle 会话不在陈旧清单"
         (not (member session (eikonal.chat:chat-stale-turn-sessions))))
  ;; 线程死了但状态仍 :running —— 这就是要修的。
  (let ((thread (bt:make-thread (lambda () nil) :name "b5 dead turn")))
    (bt:join-thread thread)
    (setf (eikonal.chat:chat-session-state session) :running
          (eikonal.chat:chat-session-turn-thread session) thread)
    (check "死线程 + running 算陈旧"
           (member session (eikonal.chat:chat-stale-turn-sessions))))
  (let ((repaired (eikonal.chat:chat-repair-stale-turns)))
    (check "复位了 1 个会话" (= 1 repaired))
    (check "状态回到 idle"
           (eq :idle (eikonal.chat:chat-session-state session)))
    (let ((message (car (last (eikonal.chat:chat-session-messages session)))))
      (check "留了一条可见错误消息"
             (and message
                  (eq :error (ignore-errors
                               (eikonal.chat:chat-message-kind message)))))))
  ;; 线程还活着的 running 会话不算陈旧。
  (let ((thread (bt:make-thread (lambda () (sleep 0.5)) :name "b5 live turn")))
    (setf (eikonal.chat:chat-session-state session) :running
          (eikonal.chat:chat-session-turn-thread session) thread)
    (check "活线程 + running 不算陈旧"
           (not (member session (eikonal.chat:chat-stale-turn-sessions))))
    (bt:join-thread thread)
    (setf (eikonal.chat:chat-session-state session) :idle
          (eikonal.chat:chat-session-turn-thread session) nil)))

(format t "~&@@@ B5-STALE-TURNS checks=~d failures=~d~%" *checks* *failures*)
(uiop:quit (if (zerop *failures*) 0 1))
