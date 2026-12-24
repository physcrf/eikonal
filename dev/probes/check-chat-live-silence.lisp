;;; check-chat-live-silence.lisp --- the live pane says when the model goes quiet.
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load dev/probes/check-chat-live-silence.lisp
;;;
;;; Drives the live pane with a stale visible-output timestamp: no warning below
;;; the threshold, a minute/second count at and after it, and no warning while a
;;; tool is running.  Also captures the same pane before/after the warning and
;;; while its count changes, so the rendered line is exercised.

(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.editor.api" :silent t))

(defvar *checks* 0) (defvar *failures* 0)
(defun check (name ok &optional detail)
  (incf *checks*) (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail) ok)

(defvar *frame* nil) (defvar *process* nil) (defvar *done* nil)
(defvar *session* nil)
(defun wait-until (predicate &key (seconds 10))
  (loop repeat (round (* seconds 100)) until (funcall predicate) do (sleep 0.01))
  (funcall predicate))

(cl:in-package #:eikonal.editor.base)
(defun probe-pixel-diff (a b)
  (let* ((out (uiop:run-program
               (list "compare" "-metric" "AE" a b "null:")
               :output :string :error-output :output :ignore-error-status t))
         (text (string-trim '(#\Space #\Tab #\Newline) out)))
    (parse-integer (subseq text 0 (or (position #\Space text) (length text))))))

(define-internal-command (com-probe-chat-live-silence :command-table global-table) ()
  (let* ((frame eikonal.clim:*application-frame*)
         (session (eikonal.editor.chat::frame-chat-session frame))
         (pane (eikonal.editor.chat::frame-chat-live-pane frame)))
    (setf (eikonal.chat:chat-session-state session) :running)
    (eikonal.chat:chat-session-note-live-reasoning
     session "模型正在思考，但已经很久没有新分片了。")
    (let ((eikonal.editor.chat::*chat-live-relayout-guard* t))
      (eikonal.editor.chat::chat-live-set-shown frame t))
    (labels ((stale (seconds)
               (setf (eikonal.chat::%chat-session-live-output-at session)
                     (- (get-internal-real-time)
                        (* seconds internal-time-units-per-second))))
             (shot (name)
               (eikonal.clim:redisplay-frame-pane frame pane :force-p t)
               (sleep 0.2)
               (eikonal.editor.platform::frame-screenshot
                frame :path (format nil "/home/crf/.quicklisp/local-projects/.scratch/~a" name)
                :format :png)))
      (shot "chat-live-silence-a.png")
      (stale 126)
      (shot "chat-live-silence-b.png")
      (stale 30)
      (shot "chat-live-silence-c.png")
      (setf cl-user::*session* session
            cl-user::*done* t))))
(cl:in-package #:cl-user)

(unwind-protect
     (progn
       (setf *process*
             (eikonal.clim.sys:make-process
              (lambda ()
                (setf *frame* (eikonal.editor.api:make-editor-frame))
                (eikonal.clim:run-frame-top-level *frame*))
              :name "chat-live-silence probe"))
       (check "离屏 editor frame 起来"
              (and (wait-until (lambda () (and *frame* (eikonal.editor.api:editor-window *frame*))))
                   (wait-until (lambda () (eikonal.clim:frame-process *frame*)))))
       (eikonal.clim:execute-frame-command *frame*
                                          '(eikonal.editor.base::com-probe-chat-live-silence))
       (check "探针命令跑完" (wait-until (lambda () *done*) :seconds 10))
       (flet ((stale (seconds)
                (setf (eikonal.chat::%chat-session-live-output-at *session*)
                      (- (get-internal-real-time)
                         (* seconds internal-time-units-per-second)))))
         (stale 30)
         (check "不到阈值不提示"
                (null (eikonal.editor.chat::chat-live-silence-warning *session* :reasoning)))
         (stale 90)
         (let ((warning (eikonal.editor.chat::chat-live-silence-warning *session* :reasoning)))
           (check "到阈值给分钟/秒提示"
                  (equal "模型已 1 分 30 秒无新输出" warning)
                  warning))
         (check "工具等待期间不提示"
                (null (eikonal.editor.chat::chat-live-silence-warning *session* :tool)))
         (stale 125)
         (let ((warning (eikonal.editor.chat::chat-live-silence-warning *session* :reasoning)))
           (check "秒数按当前时间更新"
                  (equal "模型已 2 分 05 秒无新输出" warning)
                  warning)))
       (let* ((a "/home/crf/.quicklisp/local-projects/.scratch/chat-live-silence-a.png")
              (b "/home/crf/.quicklisp/local-projects/.scratch/chat-live-silence-b.png")
              (c "/home/crf/.quicklisp/local-projects/.scratch/chat-live-silence-c.png")
              (changed (eikonal.editor.base::probe-pixel-diff a b))
              (with-warning (eikonal.editor.base::probe-pixel-diff a c)))
         (check "提示秒数变化使画面变化（AE>0）" (plusp changed)
                (format nil "changed=~s" changed))
         (check "提示行出现使画面变化（AE>0）" (plusp with-warning)
                (format nil "with-warning=~s" with-warning))))
  (ignore-errors (eikonal.clim:frame-exit *frame*))
  (sleep 0.2)
  (ignore-errors (eikonal.clim.sys:destroy-process *process*)))

(format t "~&@@@ CHAT-LIVE-SILENCE：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(if (zerop *failures*)
    (progn (format t "~&@@@ CHAT-LIVE-SILENCE-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ CHAT-LIVE-SILENCE-FAILED~%") (uiop:quit 1)))
