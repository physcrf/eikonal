;;; B5 收尾探针：restart-last-turn 的选择逻辑（不真的发模型请求）。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive \
;;;     --load dev/probes/check-restart-turn.lisp
;;;   make restart-turn
(cl:in-package #:cl-user)
(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen"
      (uiop:getenv "EIKONAL_AUTOSAVE") "0"
      (uiop:getenv "EIKONAL_STATE_DIR")
      (namestring (merge-pathnames "eikonal-restart-turn/"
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

(defparameter *frame* nil)
(defparameter *process*
  (eikonal.clim.sys:make-process
   (lambda ()
     (setf *frame* (eikonal.editor.api:make-editor-frame))
     (eikonal.clim:run-frame-top-level *frame*))
   :name "eikonal restart turn probe"))

(unwind-protect
     (progn
       (check "离屏 frame 起来了"
              (wait-until (lambda () (and *frame* (eikonal.clim:frame-panes *frame*)))))
       (let ((eikonal.clim:*application-frame* *frame*))
         ;; 没有会话。
         (check "没有会话时拒绝"
                (null (eikonal.editor.base::%restart-last-turn *frame*)))
         (let ((session (eikonal.chat:make-chat-session)))
           (setf (eikonal.editor.base::frame-chat-session *frame*) session)
           ;; 没有用户消息。
           (check "没有用户消息时拒绝"
                  (null (eikonal.editor.base::%restart-last-turn *frame*)))
           (eikonal.chat:chat-append-message session :user "hello")
           (eikonal.chat:chat-append-message session :assistant "hi")
           ;; 正常运行：sender 收到最后一条 user 文本。
           (let ((sent nil))
             (check "正常重发最后一条 user 消息"
                    (eikonal.editor.base::%restart-last-turn
                     *frame*
                     :sender (lambda (frame text)
                               (declare (ignore frame))
                               (setf sent text)
                               t)))
             (check "发的是最后一条 user 文本" (equal "hello" sent)))
           ;; 回合忙时拒绝，不调 sender。
           (setf (eikonal.chat:chat-session-state session) :running)
           (let ((called nil))
             (check "回合忙时拒绝"
                    (null (eikonal.editor.base::%restart-last-turn
                           *frame*
                           :sender (lambda (frame text)
                                     (declare (ignore frame text))
                                     (setf called t)
                                     t))))
             (check "拒绝时不调 sender" (null called)))
           (setf (eikonal.chat:chat-session-state session) :idle)
           (setf (eikonal.editor.base::frame-chat-session *frame*) nil))))
  (when (and *frame* (eikonal.clim:frame-state *frame*))
    (ignore-errors (eikonal.clim:frame-exit *frame*))
    (ignore-errors (wait-until (lambda () (not (eikonal.clim:frame-state *frame*))) :seconds 5))))

(format t "~&@@@ B5-RESTART-TURN checks=~d failures=~d~%" *checks* *failures*)
(uiop:quit (if (zerop *failures*) 0 1))
