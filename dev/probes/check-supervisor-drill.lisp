;;; B5.4 离屏演练：回合线程被外力杀掉后，frame 还活着，B5.3 能复位会话。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive \
;;;     --load dev/probes/check-supervisor-drill.lisp
;;;   make supervisor-drill
(cl:in-package #:cl-user)
(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen"
      (uiop:getenv "EIKONAL_AUTOSAVE") "0"
      (uiop:getenv "EIKONAL_STATE_DIR")
      (namestring (merge-pathnames "eikonal-supervisor-drill/"
                                   (uiop:temporary-directory))))
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor.api" :silent t))

(defvar *checks* 0)
(defvar *failures* 0)
(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&~:[FAIL~;PASS~] ~a~@[  ~a~]~%" ok name detail))
(defun wait-until (predicate &key (seconds 10))
  (loop repeat (round (* seconds 200)) until (funcall predicate) do (sleep 0.005))
  (funcall predicate))
(defun frame-alive-p ()
  (and *frame*
       (eq :enabled (ignore-errors (eikonal.clim:frame-state *frame*)))
       (ignore-errors (eikonal.clim:frame-panes *frame*))))

(defparameter *frame* nil)
(defparameter *process*
  (eikonal.clim.sys:make-process
   (lambda ()
     (setf *frame* (eikonal.editor.api:make-editor-frame))
     (eikonal.clim:run-frame-top-level *frame*))
   :name "eikonal supervisor drill"))

(unwind-protect
     (let* ((session (eikonal.chat:make-chat-session))
            (thread (bt:make-thread (lambda () (sleep 5))
                                    :name "b5 drill turn")))
       (eikonal.chat::%register-chat-session session)
       (setf (eikonal.chat:chat-session-state session) :running
             (eikonal.chat:chat-session-turn-thread session) thread)
       (check "离屏 frame 起来了" (wait-until #'frame-alive-p))
       ;; 外力杀线程：模拟「不是 unwind 退出」的回合线程。
       (bt:destroy-thread thread)
       (sleep 0.2)
       (check "线程已死" (not (bt:thread-alive-p thread)))
       (check "frame 仍活着" (frame-alive-p))
       (check "会话被判为陈旧"
              (member session (eikonal.chat:chat-stale-turn-sessions)))
       (let ((repaired (eikonal.chat:chat-repair-stale-turns)))
         (check "复位了 1 个会话" (= 1 repaired)))
       (check "会话回到 idle"
              (eq :idle (eikonal.chat:chat-session-state session)))
       (check "frame 复位后仍活着" (frame-alive-p))
       (let ((last (car (last (eikonal.chat:chat-session-messages session)))))
         (check "留了一条可见错误"
                (and last
                     (eq :error (ignore-errors
                                  (eikonal.chat:chat-message-kind last))))))
       (setf (eikonal.chat:chat-session-turn-thread session) nil))
  (when (and *frame* (eikonal.clim:frame-state *frame*))
    (ignore-errors (eikonal.clim:frame-exit *frame*))
    (ignore-errors (wait-until (lambda () (not (eikonal.clim:frame-state *frame*))) :seconds 5))))

(format t "~&@@@ B5-SUPERVISOR-DRILL checks=~d failures=~d~%" *checks* *failures*)
(uiop:quit (if (zerop *failures*) 0 1))
