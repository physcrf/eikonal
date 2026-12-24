;;; check-restart-shutdown.lisp --- TERM flushes autosave and writes continuation.
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --disable-debugger \
;;;     --load dev/probes/check-restart-shutdown.lisp
;;;
;;; Starts an offscreen editor frame with an unsaved text buffer, installs the
;;; restart lifecycle, and sends the process SIGTERM.  TERM must not kill hard:
;;; the frame must flush the buffer to autosave and leave a continuation record
;;; carrying the pending-restart request.  The frame exits through its normal
;;; top-level exit so the probe can assert the files afterwards.
(cl:in-package #:cl-user)

(defvar *state* (merge-pathnames
                 (format nil "eikonal-restart-shutdown-~d-~d/"
                         (get-universal-time) (random 1000000))
                 (uiop:temporary-directory)))
(defvar *old-env* (mapcar (lambda (name)
                            (cons name (uiop:getenv name)))
                          '("EIKONAL_STATE_DIR" "EIKONAL_AUTOSAVE_DIR"
                            "EIKONAL_RUN" "EIKONAL_AUTOSAVE"
                            "EIKONAL_AGENT_RUNTIME_WRITE")))
(ensure-directories-exist (merge-pathnames "dummy" *state*))
(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen"
      (uiop:getenv "EIKONAL_STATE_DIR") (namestring *state*)
      (uiop:getenv "EIKONAL_AUTOSAVE_DIR") (namestring *state*)
      (uiop:getenv "EIKONAL_RUN") "1"
      (uiop:getenv "EIKONAL_AUTOSAVE") "1"
      (uiop:getenv "EIKONAL_AGENT_RUNTIME_WRITE") "1")
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload (list "eikonal.editor" "eikonal.editor.api") :silent t))

(defvar *checks* 0)
(defvar *failures* 0)
(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail)
  ok)
(defun wait-until (predicate &key (seconds 20))
  (loop repeat (round (* seconds 200))
        until (funcall predicate)
        do (sleep 0.005))
  (funcall predicate))

(defvar *frame* nil)
(defvar *frame-process*
  (eikonal.clim.sys:make-process
   (lambda ()
     (setf *frame* (eikonal.editor.api:make-editor-frame))
     (eikonal.clim:run-frame-top-level *frame*))
   :name "eikonal restart shutdown probe"))
(defun on-frame (thunk)
  (eikonal.editor.platform:editor-call-on-frame *frame* thunk :seconds 15))

(defun cleanup ()
  (when (and *frame* (eikonal.clim:frame-state *frame*))
    (ignore-errors (eikonal.clim:frame-exit *frame*)))
  (ignore-errors (uiop:delete-directory-tree *state* :validate t))
  (dolist (entry *old-env*)
    (if (cdr entry)
        (setf (uiop:getenv (car entry)) (cdr entry))
        (sb-posix:unsetenv (car entry)))))

(unwind-protect
     (progn
       (check "离屏 frame 起来了"
              (wait-until (lambda ()
                            (and *frame*
                                 (eq :enabled (ignore-errors
                                                (eikonal.clim:frame-state *frame*)))
                                 (ignore-errors
                                   (eikonal.editor.api:editor-window *frame*))
                                 (ignore-errors
                                   (eikonal.clim:frame-panes *frame*))))))
       (sleep 0.3)
       (let* ((path (merge-pathnames "unsaved.txt" *state*))
              (buffer nil))
         (with-open-file (out path :direction :output :if-exists :supersede
                                   :external-format :utf-8)
           (write-string "base line\n" out))
         (setf buffer
               (on-frame
                (lambda ()
                  (let ((eikonal.clim:*application-frame* *frame*))
                    (eikonal.editor.base::open-path (namestring path))))))
         (wait-until (lambda ()
                       (let ((description
                               (ignore-errors
                                 (eikonal.editor.chat:editor-page-description
                                  *frame*))))
                         (and description
                              (string= (namestring (getf description :path))
                                       (namestring path))))))
         (sleep 0.2)
         (let* ((description (eikonal.editor.chat:editor-page-description *frame*))
                (revision (getf description :revision)))
           (eikonal.editor.platform:editor-edit-in-frame
            nil revision
            (list (list :op :replace_text
                        :old "base line"
                        :new "UNSAVED base line"
                        :occurrence 1))
            *frame*))
         (check "编辑后的页面未保存"
                (let ((description
                        (eikonal.editor.chat:editor-page-description *frame*)))
                  (getf description :modified)))
         (eikonal.selfmod:selfmod-request-pending-restart
          "probe restart shutdown"
          :operation :restart-required
          :target (namestring path)
          :session-id "chat:shutdown-probe"
          :pending-verification '("check the unsaved buffer after restart"))
         (eikonal.selfmod:selfmod-mark-restart-ready :session-id "chat:shutdown-probe")
         (check "重启前 pending+ready 都在"
                (and (eikonal.selfmod:selfmod-pending-restart-p)
                     (eikonal.selfmod:selfmod-restart-ready-p)))
         (eikonal.editor.base::install-restart-lifecycle *frame*)
         (sb-unix:unix-kill (sb-unix:unix-getpid) sb-unix:sigterm)
         (check "TERM 后 frame 正常退出"
                (wait-until (lambda ()
                              (not (bt:thread-alive-p *frame-process*)))
                            :seconds 20))
         (let* ((record (eikonal.selfmod:selfmod-read-restart-continuation))
                (request (getf record :request))
                (snapshot
                  (merge-pathnames
                   (format nil "~a-~8,'0x.autosave"
                           (eikonal.editor.base::autosave-safe-name path)
                           (eikonal.editor.base::autosave-path-hash
                            (namestring path)))
                   (eikonal.editor.base::autosave-directory))))
           (check "TERM 写了 continuation（含待验请求）"
                  (and record
                       (getf record :at)
                       request
                       (member "check the unsaved buffer after restart"
                               (getf request :pending-verification)
                               :test #'equal))
                  (format nil "~s" record))
           (check "TERM 刷出了未保存文档的 autosave"
                  (probe-file snapshot))
           (check "autosave 快照含未保存文本"
                  (and (probe-file snapshot)
                       (search "UNSAVED"
                               (with-open-file (in snapshot :direction :input
                                                          :external-format :utf-8)
                                 (let ((text (make-string (file-length in))))
                                   (read-sequence text in)
                                   text))))))))
  (cleanup))

(format t "~&@@@ 重启 TERM：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
