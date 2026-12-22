;;; check-chats-detail.lisp --- MD1.2: *Chats* uses the shared bottom detail host.
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load dev/probes/check-chats-detail.lisp
;;;
;;; Manual probe, not part of `make test'.

(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(setf (uiop:getenv "EIKONAL_STATE_DIR")
      (format nil "/tmp/eikonal-chats-detail-~a/" (random 1000000)))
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
  (finish-output)
  ok)

(defvar *frame* nil)
(defvar *process* nil)
(defvar *out* nil)
(defvar *error* nil)

(defun wait-until (predicate &key (seconds 20))
  (loop repeat (round (* seconds 100)) until (funcall predicate) do (sleep 0.01))
  (funcall predicate))

(cl:in-package #:eikonal.editor.base)

(defun probe-chats-detail-body ()
  (let* ((frame eikonal.clim:*application-frame*)
         (anchor (eikonal.editor.chat:frame-chat-anchor frame))
         (result '()))
    (flet ((record (label &rest values)
             (push (list* label values) result))
           (current-key ()
             (let ((buffer (eikonal.editor.chat:find-chats-buffer frame)))
               (and buffer
                    (eikonal.editor.chat:chats-current-session buffer)
                    (eikonal.editor.chat:chats-fold-key
                     (eikonal.editor.chat:chats-current-session buffer))))))
      (record :before
              (detail-pane-attached-p frame)
              (detail-pane-height-for frame 500))
      (eikonal.chat:register-chat-session
       (eikonal.chat:make-chat-session
        :id "detail-a" :anchor anchor :last-active-at 10))
      (eikonal.chat:register-chat-session
       (eikonal.chat:make-chat-session
        :id "detail-b" :anchor anchor :last-active-at 20))
      (eikonal.clim:execute-frame-command
       frame '(eikonal.editor.chat::com-list-chats))
      (sleep 0.1)
      (let* ((buffer (eikonal.editor.chat:find-chats-buffer frame))
             (pane (frame-detail-pane frame))
             (source (frame-detail-source frame))
             (session (and buffer (eikonal.editor.chat:chats-current-session buffer))))
        (record :opened
                (detail-pane-attached-p frame)
                (and pane (typep pane 'detail-pane))
                (and source t)
                (detail-pane-height-for frame 500)
                (default-detail-height 500)
                (and session (eikonal.chat:chat-session-id session))
                (current-key)
                (detail-pane-last-key pane)
                (detail-pane-source pane))
        (when session
          (record :source-selected
                  (multiple-value-list
                   (funcall (detail-source-selected source) frame))))
        ;; Move down to the second session; the caret hook refreshes the key.
        (eikonal.clim:execute-frame-command
         frame '(eikonal.editor.chat::com-chats-next))
        (sleep 0.1)
        (record :moved
                (current-key)
                (and pane (detail-pane-last-key pane)))
        ;; Move to the header line: no selected session, no error.
        (let* ((pane0 (eikonal.editor.surface:document-surface-pane-of-frame frame))
               (session0 (eikonal.editor.surface:document-surface-session pane0))
               (document (and session0 (eikonal.base:session-document session0))))
          (when document
            (eikonal.editor.surface:document-surface-goto-position
             pane0 (eikonal.base:document-line-column-position document 0 0))
            (sleep 0.1)
            (record :header
                    (and buffer (null (eikonal.editor.chat:chats-current-session buffer)))
                    (detail-pane-last-key pane)
                    (and buffer
                         (eikonal.editor.chat::chats-detail-session-signature
                          (eikonal.editor.chat:chats-current-session buffer))))))
        ;; Return to the first session and rename it: the list render must
        ;; force-refresh even though the stable key is unchanged.
        (eikonal.editor.chat:chats-move-heading :down)
        (sleep 0.1)
        (let ((session1 (and buffer (eikonal.editor.chat:chats-current-session buffer))))
          (when session1
            (setf (eikonal.chat:chat-session-title session1) "Probe renamed")
            (eikonal.chat:chat-session-touch session1)
            (eikonal.editor.chat:chats-render buffer)
            (sleep 0.05)
            (record :renamed
                    (eikonal.chat:chat-session-display-title session1)
                    (eikonal.editor.chat::chats-detail-session-signature session1)
                    (base:buffer-local-value buffer :chats-detail-signature)
                    (detail-pane-last-key pane)
                    (detail-pane-refresh frame))))
        ;; Archive the selected session: it leaves the workspace view and the
        ;; detail follows the next selected row (or empty state).
        (let ((session2 (and buffer (eikonal.editor.chat:chats-current-session buffer))))
          (when session2
            (eikonal.editor.chat:chats-archive-current buffer)
            (sleep 0.1)
            (record :archived
                    (eq (eikonal.chat:chat-session-folder session2) :archived)
                    (current-key)
                    (and pane (detail-pane-last-key pane)))))
        ;; Running state changes also refresh the detail via refresh-chat-status.
        (let ((session3 (and buffer (eikonal.editor.chat:chats-current-session buffer))))
          (when session3
            (setf (eikonal.chat:chat-session-state session3) :running)
            (eikonal.editor.chat:refresh-chat-status frame)
            (sleep 0.05)
            (record :running
                    (eikonal.chat:chat-session-state session3)
                    (and buffer
                         (eikonal.editor.chat::chats-detail-session-signature
                          (eikonal.editor.chat:chats-current-session buffer)))
                    (detail-pane-refresh frame))))
        ;; Render the empty state directly; it must not signal.
        (when source
          (funcall (detail-source-render source) pane nil 16 16 300 100))
        (record :render-empty t)
        ;; Close the temporary list: generic detach must remove the host.
        (close-temporary-window buffer frame)
        (sleep 0.1)
        (record :closed
                (detail-pane-attached-p frame)
                (frame-detail-pane frame)
                (frame-detail-source frame)
                (detail-pane-height-for frame 500))
        (eikonal.clim:execute-frame-command
         frame '(eikonal.editor.chat::com-list-chats))
        (sleep 0.1)
        (record :reopened
                (detail-pane-attached-p frame)
                (and (frame-detail-pane frame) t)
                (and (eikonal.editor.chat:find-chats-buffer frame) t))))
    (nreverse result)))

(define-internal-command (com-probe-chats-detail :command-table global-table) ()
  (setf cl-user::*out* nil cl-user::*error* nil)
  (handler-case
      (setf cl-user::*out* (probe-chats-detail-body))
    (error (condition) (setf cl-user::*error* condition))))

(cl:in-package #:cl-user)

(unwind-protect
     (progn
       (setf *process*
             (eikonal.clim.sys:make-process
              (lambda ()
                (setf *frame* (eikonal.editor.api:make-editor-frame))
                (eikonal.clim:run-frame-top-level *frame*))
              :name "chats detail probe"))
       (check "离屏 editor frame 起来"
              (and (wait-until (lambda () (and *frame*
                                               (eikonal.editor.api:editor-window *frame*))))
                   (wait-until (lambda () (eikonal.clim:frame-process *frame*)))))
       (sleep 0.4)
       (eikonal.clim:execute-frame-command
        *frame* '(eikonal.editor.base::com-probe-chats-detail))
       (wait-until (lambda () (or *out* *error*)) :seconds 30)
       (check "对话详情探针无错误" (null *error*)
              (and *error* (princ-to-string *error*)))
       (let* ((before (cdr (assoc :before *out*)))
              (opened (cdr (assoc :opened *out*)))
              (moved (cdr (assoc :moved *out*)))
              (header (cdr (assoc :header *out*)))
              (renamed (cdr (assoc :renamed *out*)))
              (archived (cdr (assoc :archived *out*)))
              (running (cdr (assoc :running *out*)))
              (closed (cdr (assoc :closed *out*)))
              (reopened (cdr (assoc :reopened *out*))))
         (format t "~&@@@ 状态 = ~s~%" *out*)
         (check "打开前无详情、无高度"
                (and before (null (first before)) (eql (second before) 0))
                (format nil "~s" before))
         (check "清单挂上共享详情宿主，选中会话 key 稳定"
                (and opened
                     (first opened) (second opened) (third opened)
                     (eql (fourth opened) (fifth opened))
                     (sixth opened)
                     (equal (sixth opened) (seventh opened))
                     (equal (eighth opened) (seventh opened))
                     (ninth opened))
                (format nil "~s" opened))
         (check "↓ 后详情同步到第二条会话"
                (and moved (second moved) (equal (first moved) (second moved)))
                (format nil "~s" moved))
         (check "表头行给空态且不报错"
                (and header (first header) (null (second header)))
                (format nil "~s" header))
         (check "重命名后同 key 也强制刷新"
                (and renamed
                     (equal (first renamed) "Probe renamed")
                     (equal (second renamed) (third renamed))
                     (fourth renamed)
                     (null (fifth renamed)))
                (format nil "~s" renamed))
         (check "归档后详情跟随下一条/空态"
                (and archived (first archived))
                (format nil "~s" archived))
         (check "运行状态变化被详情签名捕获"
                (and running (eq (first running) :running)
                     (member :running (second running)))
                (format nil "~s" running))
         (check "关闭清单后详情自动摘掉"
                (and closed
                     (null (first closed)) (null (second closed))
                     (null (third closed)) (eql (fourth closed) 0))
                (format nil "~s" closed))
         (check "重开清单仍挂上详情"
                (and reopened (first reopened) (second reopened) (third reopened))
                (format nil "~s" reopened))))
     (ignore-errors (eikonal.clim:frame-exit *frame*))
  (sleep 0.3)
  (ignore-errors (eikonal.clim.sys:destroy-process *process*)))

(format t "~&@@@ 对话详情探针：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
