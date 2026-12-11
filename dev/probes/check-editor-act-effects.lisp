;;; check-editor-act-effects.lisp --- EA1: destructive commands are reversible.
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --disable-debugger \
;;;     --load dev/probes/check-editor-act-effects.lisp
;;;
;;; Three editor-act side effects the 2026-12-11 audit found:
;;;   1. `revert-buffer' no longer asks (editor tools are approval-free), but it
;;;      throws away unsaved text with no checkpoint.  It now writes the buffer
;;;      pre-image (text + revision + caret) under the state directory, 0600;
;;;      a failed write refuses the command.
;;;   2. `platform-input' returned as soon as two samples happened to be equal,
;;;      so a redraw that fired 60 ms later was reported as moved:no.  It now
;;;      waits for two *consecutive* equal samples and reports :settled/:polls.
;;;   3. `restore' put caret/scroll/focus back but left the typed text behind.
;;;      It now replaces a buffer's text with the pre-image, or reports
;;;      :left-text instead of staying silent.
;;;
;;; Manual probe, not part of `make test'.  It needs an offscreen SDL frame.
(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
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

(defparameter *state* (merge-pathnames ".scratch/ea1-state/" (uiop:getcwd)))
(defparameter *file* (merge-pathnames ".scratch/ea1-buffer.lisp" (uiop:getcwd)))
(when (uiop:directory-exists-p *state*)
  (uiop:delete-directory-tree *state* :validate t))
(ensure-directories-exist *state*)
(setf (uiop:getenv "EIKONAL_STATE_DIR") (namestring *state*))
(with-open-file (out *file* :direction :output :if-exists :supersede)
  (write-line "(defun original () :ok)" out))

(defvar *frame* nil)
(defvar *process* nil)

(cl:in-package #:eikonal.editor.base)
(define-internal-command (com-probe-open :command-table global-table)
    ((path 'string))
  (open-path path))
(cl:in-package #:cl-user)

;;; --- helpers ---------------------------------------------------------------

(defun on-frame (thunk &key (seconds 30))
  (eikonal.editor.platform::editor-call-on-frame *frame* thunk :seconds seconds))

(defun main-session ()
  (let* ((pane (eikonal.editor.base:frame-main-surface-pane *frame*))
         (session (eikonal.editor.surface:document-surface-session pane)))
    (values pane session (and session (eikonal.base:session-document session)))))

(defun main-text ()
  (on-frame (lambda ()
              (multiple-value-bind (pane session document) (main-session)
                (declare (ignore pane session))
                (and document (eikonal.document:document-plain-text document))))))

(defun insert-into-main (text)
  (on-frame (lambda ()
              (multiple-value-bind (pane session document) (main-session)
                (declare (ignore pane session))
                (eikonal.document:document-insert
                 document (eikonal.document:document-end-position document)
                 (list (eikonal.document:make-text-run text)))))))

(defun checkpoint-files ()
  (directory (merge-pathnames "buffer-checkpoints/*.sexp" *state*)))

(defun checkpoint-data (file)
  (with-open-file (in file) (read in)))

(defun state-dir-mode (file)
  (logand (sb-posix:stat-mode (sb-posix:stat (namestring file))) #o777))

;;; --- main ------------------------------------------------------------------

(unwind-protect
     (progn
       (setf *process*
             (eikonal.clim.sys:make-process
              (lambda ()
                (setf *frame* (eikonal.editor.api:make-editor-frame))
                (eikonal.clim:run-frame-top-level *frame*))
              :name "ea1 editor-act effects"))
       (check "离屏 editor frame 起来"
              (loop repeat 9000
                    until (and *frame* (eikonal.editor.api:editor-window *frame*))
                    do (sleep 0.01)
                    finally (return (and *frame*
                                         (eikonal.editor.api:editor-window *frame*)))))
       (eikonal.clim:execute-frame-command
        *frame* (list 'eikonal.editor.base::com-probe-open (namestring *file*)))
       (sleep 1)

       ;; 1. checkpoint on a destructive command with unsaved text
       (insert-into-main " EDITED")
       (let ((modified (main-text)))
         (check "缓冲区已改脏" (and modified (search " EDITED" modified)) modified))
       (let ((result (eikonal.editor.platform:platform-call-command
                      "revert-buffer" nil :frame *frame*)))
         (check "revert-buffer 返回 checkpoint id"
                (and (getf result :checkpoint) (getf result :checkpoint-path))
                (format nil "~s" (list :checkpoint (getf result :checkpoint)
                                       :path (getf result :checkpoint-path)))))
       (let ((files (checkpoint-files)))
         (check "checkpoint 文件已落盘" (= 1 (length files)) (format nil "~s" files))
         (when files
           (let ((file (first files))
                 (data (and files (checkpoint-data (first files)))))
             (check "checkpoint 权限 0600" (= #o600 (state-dir-mode file))
                    (format nil "~o" (state-dir-mode file)))
             (check "checkpoint 带 text/revision/caret"
                    (and (search " EDITED" (or (getf data :text) ""))
                         (getf data :revision)
                         (getf data :caret))
                    (format nil "rev=~a caret=~a"
                            (getf data :revision) (getf data :caret))))))
       (let ((after (main-text)))
         (check "revert-buffer 真的回到磁盘内容"
                (and after (search "(defun original () :ok)" after)
                     (not (search " EDITED" after)))
                after))

       ;; 2. a failed checkpoint refuses the command, buffer untouched
       (let* ((readonly (merge-pathnames ".scratch/ea1-state-ro/" (uiop:getcwd)))
              (checkpoints (merge-pathnames "buffer-checkpoints/" readonly)))
         (ensure-directories-exist checkpoints)
         (sb-posix:chmod (namestring checkpoints) #o500)
         (setf (uiop:getenv "EIKONAL_STATE_DIR") (namestring readonly))
         (insert-into-main " AGAIN")
         (let ((condition (handler-case
                              (progn
                                (eikonal.editor.platform:platform-call-command
                                 "revert-buffer" nil :frame *frame*)
                                nil)
                            (error (c) c))))
           (check "checkpoint 失败时命令被拒"
                  (and condition (search "CHECKPOINT_FAILED" (princ-to-string condition)))
                  (and condition (princ-to-string condition))))
         (let ((text (main-text)))
           (check "被拒后缓冲区未被清掉" (and text (search " AGAIN" text)) text))
         (sb-posix:chmod (namestring checkpoints) #o700)
         (setf (uiop:getenv "EIKONAL_STATE_DIR") (namestring *state*)))

       ;; 3. a delayed state change must not be reported as settled early
       (let* ((before (on-frame
                       (lambda ()
                         (eikonal.editor.platform::platform-ui-state
                          *frame* :records nil :trace 0))))
              (state (on-frame
                      (lambda ()
                        (multiple-value-bind (pane session document) (main-session)
                          (declare (ignore pane document))
                          (eikonal.base:session-view-state session)))))
              (delayed (eikonal.clim.sys:make-process
                        (lambda ()
                          (sleep 0.06)
                          ;; A raw state bump, not a command: this is the delayed
                          ;; writer %WAIT-UI-QUIET has to notice.
                          (incf (eikonal.base:view-state-scroll state)))
                        :name "ea1 delayed state")))
         (let ((settle (eikonal.editor.platform::%wait-ui-quiet
                        *frame* before :settle-ms 40 :timeout-ms 1000)))
           (check "延迟 60ms 的状态变化被等到"
                  (and (getf settle :settled)
                       (>= (getf settle :polls) 2)
                       (>= (getf settle :elapsed-ms) 100))
                  (format nil "settled=~a polls=~a elapsed=~ams"
                          (getf settle :settled) (getf settle :polls)
                          (getf settle :elapsed-ms))))
         (ignore-errors (eikonal.clim.sys:destroy-process delayed)))

       ;; 4. restore puts the typed text back
       (let ((result (eikonal.editor.platform:platform-input
                      *frame* :text "abc" :pane :input :restore t)))
         (let ((restore (getf result :restore)))
           (check "input restore 不把探测字留在输入框"
                  (or (getf restore :text-restored)
                      (and (getf restore :left-text)
                           (string= "" (or (getf (getf restore :left-text) :after) ""))))
                  (format nil "~s" restore)))))
  (ignore-errors (eikonal.clim:frame-exit *frame*))
  (sleep 0.3)
  (ignore-errors (eikonal.clim.sys:destroy-process *process*)))

(format t "~&@@@ EDITOR-ACT-EFFECTS：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(if (zerop *failures*)
    (progn (format t "~&@@@ EDITOR-ACT-EFFECTS-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ EDITOR-ACT-EFFECTS-FAILED~%") (uiop:quit 1)))
