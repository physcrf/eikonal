;;; check-transcript-caret-end-refollow.lisp --- 光标回到文档末尾就自动恢复跟底
;;;
;;;   sbcl --non-interactive --load dev/probes/check-transcript-caret-end-refollow.lisp
;;;
;;; 用户 2026-12-16 报：思考时不动光标，对话区会随流式内容自动下移；光标一动就不再
;;; 自动移动。要求改成「光标回到页面末尾就自动开始跟随」。
;;;
;;; 判据（离屏 editor frame，确定性）：
;;;   A. 光标离开文档末尾后，跟底开关关掉（旧行为不能回退）。
;;;   B. 光标回到文档末尾（document-surface-caret-moved :down）后，跟底开关自动打开。
;;;   C. 恢复跟底后再来一片流式刷新，视图真的滚到底部（滚动量 == 上限）。
;;;
;;; 手动探针，不进 make test。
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
(defvar *out* nil)
(defvar *error* nil)

(defun wait-until (predicate &key (seconds 60))
  (loop repeat (round (* seconds 100)) until (funcall predicate) do (sleep 0.01))
  (funcall predicate))

(cl:in-package #:eikonal.editor.base)

(define-internal-command (com-probe-caret-end-refollow :command-table global-table) ()
  (setf cl-user::*out* nil cl-user::*error* nil)
  (handler-case
      (let* ((frame eikonal.clim:*application-frame*)
             (chat (eikonal.editor.chat::frame-chat-session frame)))
        (eikonal.editor.chat:enable-chat-transcript-surface frame)
        (dotimes (i 60)
          (eikonal.chat:chat-append-message
           chat :assistant
           (format nil "message ~d with enough body text to wrap onto a second line in the chat column" i)))
        (eikonal.editor.chat:refresh-chat-transcript frame :force-follow t)
        (sleep 0.2)
        (let* ((pane (eikonal.editor.chat::frame-chat-transcript-surface-pane frame))
               (session (eikonal.editor.surface:document-surface-session pane))
               (document (base:session-document session))
               (end (eikonal.document:document-end-position document))
               (start (eikonal.document:make-document-position 0 0))
               (follow-p (lambda () (eikonal.editor.chat::chat-transcript-surface-follow-p pane))))
          ;; A: 从末尾走到开头 —— 跟底必须关掉（旧行为）。
          (eikonal.editor.surface:document-surface-set-caret pane start)
          (eikonal.editor.surface:document-surface-caret-moved pane :up)
          (let ((after-leave (funcall follow-p)))
            ;; B: 走回文档末尾 —— 跟底必须自动恢复（本次修复）。
            (eikonal.editor.surface:document-surface-set-caret pane end)
            (eikonal.editor.surface:document-surface-caret-moved pane :down)
            (let ((after-return (funcall follow-p)))
              ;; C: 恢复后再追加一条并刷新，视图必须真的跟到底部。
              (when after-return
                (eikonal.chat:chat-append-message chat :assistant "one more streamed message")
                (eikonal.editor.chat:refresh-chat-transcript frame :follow t))
              (sleep 0.2)
              (let* ((limit (eikonal.editor.surface:document-surface-scroll-limit pane))
                     (state (base:session-view-state session))
                     (scroll (base:view-state-scroll state)))
                (setf cl-user::*out*
                      (list :after-leave after-leave
                            :after-return after-return
                            :scroll scroll
                            :limit limit)))))))
    (error (condition) (setf cl-user::*error* condition))))

(cl:in-package #:cl-user)

(unwind-protect
     (progn
       (setf *process*
             (eikonal.clim.sys:make-process
              (lambda ()
                (setf *frame* (eikonal.editor.api:make-editor-frame))
                (eikonal.clim:run-frame-top-level *frame*))
              :name "caret end refollow probe"))
       (check "离屏 editor frame 起来"
              (and (wait-until (lambda () (and *frame*
                                               (eikonal.editor.api:editor-window *frame*))))
                   (wait-until (lambda () (eikonal.clim:frame-process *frame*)))))
       (eikonal.clim:execute-frame-command *frame*
                                           '(eikonal.editor.base::com-probe-caret-end-refollow))
       (wait-until (lambda () (or *out* *error*)) :seconds 120)
       (check "探针无错误" (null *error*)
              (and *error* (princ-to-string *error*)))
       (check "光标离开末尾后停跟底"
              (and *out* (null (getf *out* :after-leave)))
              (format nil "after-leave=~a" (getf *out* :after-leave)))
       (check "光标回到文档末尾自动恢复跟底"
              (and (getf *out* :after-return) t)
              (format nil "after-return=~a" (getf *out* :after-return)))
       (check "恢复跟底后流式刷新滚到底部"
              (and (getf *out* :after-return)
                   (getf *out* :limit)
                   (<= (- (getf *out* :limit) (getf *out* :scroll)) 1))
              (format nil "scroll=~a limit=~a"
                      (getf *out* :scroll) (getf *out* :limit))))
  (ignore-errors (eikonal.clim:frame-exit *frame*))
  (sleep 0.3)
  (ignore-errors (eikonal.clim.sys:destroy-process *process*)))

(format t "~&@@@ 光标回末尾恢复跟底探针：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
