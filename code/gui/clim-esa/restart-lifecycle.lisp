;;; restart-lifecycle.lisp --- graceful TERM flush and post-restart continuation.
;;;
;;; The supervisor stops the worker only after restart-ready; the worker then
;;; gets a TERM.  TERM must not be a hard kill: flush autosaves, record the
;;; shutdown request for the next image, then leave through the normal frame
;;; exit path so window/chat cleanup still runs.
;;;
;;; On the next boot the continuation record is taken once.  The user can send
;;; the pending verification back to the interrupted chat session with
;;; M-x resume-restart-verification (or set EIKONAL_RESTART_AUTO_RESUME=1 to do
;;; it on the first idle tick).  The record is deliberately not sent on every
;;; boot: without the one-shot marker a normal start must stay quiet.
(cl:in-package #:eikonal.editor.base)

(defvar *restart-main-frame* nil
  "The eikonal frame whose exit unwinds the process after a restart request.")

(defvar *restart-supervisor-installed-p* nil
  "TERM handler installed in this image; enable-interrupt is process-wide.")

(defvar *restart-shutdown-lock* (bt:make-lock "eikonal restart shutdown")
  "Guards the scheduled/done flags and the continuation record.")

(defvar *restart-shutdown-scheduled-p* nil)
(defvar *restart-shutdown-done-p* nil)

(defvar *restart-continuation-entry* nil
  "One-shot shutdown record read at boot, or NIL.  Consumed by the resume command.")

(defclass restart-shutdown-event (eikonal.clim:timer-event) ())
(defclass restart-continuation-event (eikonal.clim:timer-event) ())

(defun %restart-image-id ()
  (let ((identity
          (eikonal.conditions:with-noted-errors
            ("restart: read image identity")
            (eikonal.editor.platform:image-identity))))
    (and identity (or (getf identity :image-id) identity))))

(defun %restart-editor-frame-p (frame)
  (or (typep frame 'eikonal) (typep frame 'document-editor)))

(defun %restart-autosave-frames (main)
  (let* ((manager
           (eikonal.conditions:with-noted-errors
             ("restart: frame manager lookup")
             (eikonal.clim:frame-manager main)))
         (frames (if manager
                     (eikonal.conditions:with-noted-errors
                       ("restart: frame list lookup")
                       (eikonal.clim:frame-manager-frames manager))
                     '())))
    (remove-if-not #'%restart-editor-frame-p
                   (remove-duplicates (cons main frames) :test #'eq))))

(defun %flush-restart-autosaves (main)
  "Snapshot every writable buffer/page in every editor frame; answer pending count."
  (dolist (frame (%restart-autosave-frames main))
    (eikonal.conditions:with-noted-errors
      ("restart: flush autosaves")
      (autosave-now frame)))
  (eikonal.conditions:with-noted-errors
    ("restart: autosave pending count")
    (autosave-pending-count)))

(defun %perform-restart-shutdown ()
  "Run on the frame thread: flush, record continuation, leave through frame-exit."
  (let ((run nil))
    (bt:with-lock-held (*restart-shutdown-lock*)
      (unless *restart-shutdown-done-p*
        (setf *restart-shutdown-done-p* t run t)))
    (when run
      (let* ((frame *restart-main-frame*)
             (count (eikonal.conditions:with-noted-errors
                      ("restart: flush autosaves at shutdown")
                      (%flush-restart-autosaves frame))))
        (handler-case
            (eikonal.selfmod:selfmod-write-restart-continuation
             :autosave-count count
             :image-id (%restart-image-id))
          (error (condition)
            ; swallow-ok: diagnostic formatting inside the error handler must not mask the original failure
            (ignore-errors
              (format *error-output* "~&restart continuation write failed: ~a~%"
                      condition))))
        (when frame
          (eikonal.clim:frame-exit frame))))))

(defun request-restart-shutdown ()
  "SIGTERM entry point: schedule the flush on the frame thread, once."
  (let ((frame *restart-main-frame*))
    (when frame
      (let ((schedule nil))
        (bt:with-lock-held (*restart-shutdown-lock*)
          (unless *restart-shutdown-scheduled-p*
            (setf *restart-shutdown-scheduled-p* t
                  schedule t)))
        (when schedule
          (handler-case
              (let ((sheet (eikonal.clim:frame-top-level-sheet frame)))
                (eikonal.clim.extensions:schedule-event
                 sheet
                 (make-instance 'restart-shutdown-event :sheet sheet)
                 0))
            (error (condition)
              (warn "restart shutdown event schedule failed: ~a" condition)
              (let ((thread eikonal.base:*editor-thread*))
                (when thread
                  (bt:interrupt-thread thread #'%perform-restart-shutdown))))))))))

(defun %chat-session-for-key (key)
  (find key (eikonal.chat:all-chat-sessions)
        :key (lambda (session)
               (format nil "chat:~a" (eikonal.chat:chat-session-id session)))
        :test #'string=))

(defun %restart-continuation-session (request frame)
  "The interrupted chat session, or the frame's current session as a fallback."
  (or (loop for key in (getf request :session-ids)
            for session = (%chat-session-for-key key)
            when session return session)
      (frame-chat-session frame)))

(defun %restart-verification-message (request)
  (with-output-to-string (out)
    (format out "上次结构改动触发了重启，当前镜像已加载新代码。")
    (let ((targets (getf request :targets)))
      (when targets
        (format out " 目标：~{~a~^, ~}。" targets)))
    (let ((pending (getf request :pending-verification)))
      (when pending
        (format out " 待验证：~{~a~^；~}。" pending)))
    (format out " 请先只做验证（重跑相关探针 / repair-verify），不要先改新代码；验证通过后再调用 editor finish 收口，并更新对应工单。")))

(defun %resume-restart-verification (&optional frame
                                              &key (sender
                                                    #'eikonal.editor.chat:send-chat-message)
                                                   (show
                                                    #'eikonal.editor.chat:show-chat-session))
  (let* ((frame (or frame eikonal.clim:*application-frame*))
         (entry *restart-continuation-entry*)
         (request (and entry (getf entry :request))))
    (cond
      ((null entry)
       (display-message "没有待续验的重启记录")
       nil)
      ((null request)
       (display-message "上次重启没有结构改动待验；未保存文档可用 M-x recover-autosave 恢复")
       nil)
      (t
       (let ((session (%restart-continuation-session request frame)))
         (if (null session)
             (progn (display-message "找不到待续验的对话会话") nil)
             (progn
               (funcall show frame session)
               (when (funcall sender frame (%restart-verification-message request))
                 (setf *restart-continuation-entry* nil)
                 t))))))))

(eikonal.editor.base:define-user-command (resume-restart-verification
                                          :name "Resume restart verification"
                                          :command-table global-table
                                          :safety :write
                                          :approval :never
                                          :undo-group nil
                                          :agent-callable :no)
    ()
  "Send the pending post-restart verification back to the interrupted chat session."
  (%resume-restart-verification eikonal.clim:*application-frame*))

(defmethod eikonal.clim:handle-event ((sheet eikonal.clim:sheet)
                                      (event restart-shutdown-event))
  (declare (ignore event))
  (%perform-restart-shutdown))

(defun %announce-restart-continuation ()
  (handler-case
      (let* ((entry *restart-continuation-entry*)
             (request (getf entry :request))
             (autosaves (getf entry :autosave-count)))
        (cond
          ((and request
                (equal "1" (uiop:getenv "EIKONAL_RESTART_AUTO_RESUME")))
           (%resume-restart-verification eikonal.clim:*application-frame*))
          (request
           (display-message
            "上次重启有待验证项；M-x resume-restart-verification 继续~@[；另有 ~d 个自动保存，M-x recover-autosave 恢复~]"
            (and autosaves (plusp autosaves)) autosaves))
          (t nil)))
    (error (condition)
      ; swallow-ok: diagnostic formatting inside the error handler must not mask the original failure
      (ignore-errors
        (format *error-output* "~&restart announcement failed: ~a~%" condition)))))

(defmethod eikonal.clim:handle-event ((sheet eikonal.clim:sheet)
                                      (event restart-continuation-event))
  (declare (ignore sheet event))
  (%announce-restart-continuation))

(defun reconcile-restart-state-at-startup ()
  "Run before the chat store loads: consume a manual restart's stale request."
  (handler-case
      (eikonal.selfmod:selfmod-boot-reconcile-restart-state)
    (error (condition)
      ; swallow-ok: diagnostic formatting inside the error handler must not mask the original failure
      (ignore-errors
        (format *error-output* "~&restart state reconciliation failed: ~a~%"
                condition))))
  t)

(defun install-restart-lifecycle (frame)
  "Install the TERM handler, take the one-shot continuation record, and arrange
its announcement after the frame's event loop has started."
  (setf *restart-main-frame* frame)
  (unless *restart-supervisor-installed-p*
    (sb-sys:enable-interrupt sb-unix:sigterm
      (lambda (&rest ignore)
        (declare (ignore ignore))
        (request-restart-shutdown)))
    (setf *restart-supervisor-installed-p* t))
  (setf *restart-continuation-entry*
        (eikonal.conditions:with-noted-errors
          ("restart: take continuation record")
          (eikonal.selfmod:selfmod-take-restart-continuation)))
  (when *restart-continuation-entry*
    (let ((sheet ; swallow-ok: missing top-level sheet only skips the optional announcement scheduling
            (ignore-errors (eikonal.clim:frame-top-level-sheet frame))))
      (when sheet
        (handler-case
            (eikonal.clim.extensions:schedule-event
             sheet
             (make-instance 'restart-continuation-event :sheet sheet)
             0.5)
          (error (condition)
            (warn "restart continuation announcement could not be scheduled: ~a"
                  condition))))))
  t)
