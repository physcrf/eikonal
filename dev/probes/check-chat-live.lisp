;;; check-chat-live.lisp --- CG1.4 baseline: the live pane paints a live answer.
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load dev/probes/check-chat-live.lisp
;;;
;;; Forces the pane shown with *CHAT-LIVE-RELAYOUT-GUARD* bound (so the transcript
;;; refresh does not immediately sync it back to inactive), paints one live
;;; answer, and records the pane height/screenshot for the incremental slice.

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

(defvar *frame* nil) (defvar *process* nil) (defvar *height* 0) (defvar *shown* nil) (defvar *diffs* nil)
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

(define-internal-command (com-probe-chat-live :command-table global-table) ()
  (let* ((frame eikonal.clim:*application-frame*)
         (session (eikonal.editor.chat::frame-chat-session frame))
         (pane (eikonal.editor.chat::frame-chat-live-pane frame))
         (a "/home/crf/.quicklisp/local-projects/.scratch/chat-live-a.png")
         (b "/home/crf/.quicklisp/local-projects/.scratch/chat-live-b.png")
         (c "/home/crf/.quicklisp/local-projects/.scratch/chat-live-c.png"))
    (eikonal.chat:chat-session-note-live-answer session "live answer · 第一行")
    (let ((eikonal.editor.chat::*chat-live-relayout-guard* t))
      (eikonal.editor.chat::chat-live-set-shown frame t))
    (eikonal.clim:redisplay-frame-pane frame pane :force-p t)
    (sleep 0.2)
    (eikonal.editor.platform::frame-screenshot frame :path a :format :png)
    ;; Same content, forced redisplay: updating-output must still select.
    (eikonal.clim:redisplay-frame-pane frame pane :force-p t)
    (sleep 0.2)
    (eikonal.editor.platform::frame-screenshot frame :path b :format :png)
    ;; New content: cache-value changes, so the body reruns.
    (eikonal.chat:chat-session-note-live-answer session " 第二行")
    (eikonal.clim:redisplay-frame-pane frame pane :force-p t)
    (sleep 0.2)
    (eikonal.editor.platform::frame-screenshot frame :path c :format :png)
    (setf cl-user::*height* (eikonal.clim:bounding-rectangle-height pane)
          cl-user::*shown* (eikonal.editor.chat::frame-chat-live-shown-p frame))))
(cl:in-package #:cl-user)

(unwind-protect
     (progn
       (setf *process*
             (eikonal.clim.sys:make-process
              (lambda ()
                (setf *frame* (eikonal.editor.api:make-editor-frame))
                (eikonal.clim:run-frame-top-level *frame*))
              :name "chat-live probe"))
       (check "离屏 editor frame 起来"
              (and (wait-until (lambda () (and *frame* (eikonal.editor.api:editor-window *frame*))))
                   (wait-until (lambda () (eikonal.clim:frame-process *frame*)))))
       (eikonal.clim:execute-frame-command *frame*
                                          '(eikonal.editor.base::com-probe-chat-live))
       (wait-until (lambda () *shown*) :seconds 5)
       (check "实时窗格展开" *shown*)
       (check "实时窗格有非零高度" (and (numberp *height*) (plusp *height*))
              (format nil "height=~s" *height*))
       (let* ((a "/home/crf/.quicklisp/local-projects/.scratch/chat-live-a.png")
              (b "/home/crf/.quicklisp/local-projects/.scratch/chat-live-b.png")
              (c "/home/crf/.quicklisp/local-projects/.scratch/chat-live-c.png")
              (same (eikonal.editor.base::probe-pixel-diff a b))
              (changed (eikonal.editor.base::probe-pixel-diff b c)))
         (check "同一内容强制重画仍选缓存（AE=0）" (= 0 same)
                (format nil "same=~s" same))
         (check "内容变化后非强制重画会更新（AE>0）" (plusp changed)
                (format nil "changed=~s" changed))))
  (ignore-errors (eikonal.clim:frame-exit *frame*))
  (sleep 0.2)
  (ignore-errors (eikonal.clim.sys:destroy-process *process*)))

(format t "~&@@@ CHAT-LIVE：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(if (zerop *failures*)
    (progn (format t "~&@@@ CHAT-LIVE-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ CHAT-LIVE-FAILED~%") (uiop:quit 1)))
